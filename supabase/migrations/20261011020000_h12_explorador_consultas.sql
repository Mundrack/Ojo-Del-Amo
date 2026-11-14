-- =====================================================================
-- H12 · Explorador de consultas sin IA (docs/21, H12)
-- Idempotente y no destructiva. Expand: una tabla y tres funciones.
--
-- mkt_explore arma la consulta con una LISTA BLANCA: cada dimensión y cada
-- métrica se traduce a una expresión SQL fija escrita en esta función; el
-- texto del usuario nunca entra en el SQL (se compara contra la lista y, si
-- no está, se rechaza con invalid_input). Los filtros pasan por
-- mkt_filters_error (H11b) y los parámetros viajan con USING, no
-- concatenados. Límites: 3 dimensiones, 4 métricas, 400 días y 500 filas
-- (si hay más, truncated = true). «persona» y «sector» no están en la lista
-- (llegan en H19 y H20); los datos de facturación y de contacto no estarán
-- nunca.
--
-- mkt_saved_queries guarda consultas con nombre, solo para el admin (RLS).
-- Se insertan por mkt_save_query, que valida igual que mkt_explore (regla
-- B12), y se borran por REST bajo la policy del admin.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) mkt_saved_queries · consultas guardadas con nombre
-- ---------------------------------------------------------------------
create table if not exists public.mkt_saved_queries (
  id          uuid primary key default gen_random_uuid(),
  tenant_id   uuid not null default public.current_tenant_id()
              references public.tenants(id) on delete cascade,
  name        text not null check (char_length(name) between 1 and 80),
  date_from   date,
  date_to     date,
  dimensions  text[] not null check (array_length(dimensions, 1) between 1 and 3),
  metrics     text[] not null check (array_length(metrics, 1) between 1 and 4),
  filters     jsonb not null default '{}'::jsonb check (jsonb_typeof(filters) = 'object'),
  created_by  uuid references auth.users(id) on delete set null,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  constraint mkt_saved_queries_dates_chk
    check (date_from is null or date_to is null or date_from <= date_to)
);
create unique index if not exists mkt_saved_queries_name_key
  on public.mkt_saved_queries (tenant_id, lower(name));
create index if not exists mkt_saved_queries_tenant_idx
  on public.mkt_saved_queries (tenant_id, created_at desc);

alter table public.mkt_saved_queries enable row level security;
revoke all on public.mkt_saved_queries from anon;
-- Insertar y editar solo por mkt_save_query (valida la lista blanca); borrar
-- sí por REST, con la policy del admin.
revoke insert, update on public.mkt_saved_queries from authenticated;
drop policy if exists mkt_saved_queries_admin_select on public.mkt_saved_queries;
create policy mkt_saved_queries_admin_select on public.mkt_saved_queries
  for select to authenticated using ((select public.is_admin()));
drop policy if exists mkt_saved_queries_admin_delete on public.mkt_saved_queries;
create policy mkt_saved_queries_admin_delete on public.mkt_saved_queries
  for delete to authenticated using ((select public.is_admin()));
drop trigger if exists trg_mkt_saved_queries_updated_at on public.mkt_saved_queries;
create trigger trg_mkt_saved_queries_updated_at
  before update on public.mkt_saved_queries
  for each row execute function public.set_updated_at();
comment on table public.mkt_saved_queries is
  'Consultas guardadas del explorador de marketing (H12): dimensiones y métricas de la lista blanca, filtros y rango; solo el admin. Se insertan por mkt_save_query.';

-- ---------------------------------------------------------------------
-- 2) mkt_explore_error · null si dimensiones y métricas están en la lista
--    blanca; si no, el mensaje. Interna (la usan mkt_explore y
--    mkt_save_query). No repite lo que mandó el usuario en el mensaje.
-- ---------------------------------------------------------------------
create or replace function public.mkt_explore_error(p_dimensions text[], p_metrics text[])
returns text
language plpgsql immutable
set search_path = public
as $$
declare
  d text;
  m text;
begin
  if p_dimensions is null or coalesce(array_length(p_dimensions, 1), 0) = 0 then
    return 'Elige al menos una dimensión.';
  end if;
  if array_length(p_dimensions, 1) > 3 then
    return 'Como mucho tres dimensiones.';
  end if;
  if p_metrics is null or coalesce(array_length(p_metrics, 1), 0) = 0 then
    return 'Elige al menos una métrica.';
  end if;
  if array_length(p_metrics, 1) > 4 then
    return 'Como mucho cuatro métricas.';
  end if;
  foreach d in array p_dimensions loop
    if d is null or d not in ('day', 'week', 'month', 'weekday', 'hour', 'item', 'category', 'order_type', 'channel') then
      return 'Una de las dimensiones no existe.';
    end if;
  end loop;
  foreach m in array p_metrics loop
    if m is null or m not in ('orders', 'units', 'revenue', 'avg_ticket') then
      return 'Una de las métricas no existe.';
    end if;
  end loop;
  if (select count(distinct x) from unnest(p_dimensions) x) <> array_length(p_dimensions, 1) then
    return 'Hay una dimensión repetida.';
  end if;
  if (select count(distinct x) from unnest(p_metrics) x) <> array_length(p_metrics, 1) then
    return 'Hay una métrica repetida.';
  end if;
  return null;
end $$;
revoke all on function public.mkt_explore_error(text[], text[]) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 3) mkt_explore · la consulta armada con la lista blanca
--    Devuelve {ok, data:[{<dimensión>: valor, <métrica>: número}], dimensions,
--    metrics, truncated, sample}. Las filas se ordenan por la primera
--    dimensión si es de tiempo (day, week, month, weekday, hour) y, si no,
--    por la primera métrica de mayor a menor.
-- ---------------------------------------------------------------------
create or replace function public.mkt_explore(
  p_from text, p_to text, p_dimensions text[], p_metrics text[], p_filters jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_max_rows constant int := 500;
  f           jsonb := coalesce(p_filters, '{}'::jsonb);
  v_err       text;
  v_from      date;
  v_to        date;
  v_select    text := '';
  v_group     text := '';
  v_order     text;
  v_sql       text;
  v_data      jsonb;
  v_truncated boolean := false;
  v_orders    int;
  v_n_dims    int;
  d           text;
  m           text;
  i           int := 0;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador puede ver marketing.');
  end if;
  v_err := public.mkt_filters_error(p_from, p_to, f);
  if v_err is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', v_err);
  end if;
  v_err := public.mkt_explore_error(p_dimensions, p_metrics);
  if v_err is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', v_err);
  end if;
  v_from := p_from::date;
  v_to   := p_to::date;
  v_n_dims := array_length(p_dimensions, 1);

  -- Dimensiones: solo expresiones de esta lista; el alias es la clave (%I).
  foreach d in array p_dimensions loop
    i := i + 1;
    v_select := v_select || format('%s as %I, ',
      case d
        when 'day'        then 'b.day'
        when 'week'       then 'date_trunc(''week'', b.day)::date'
        when 'month'      then 'to_char(b.day, ''YYYY-MM'')'
        when 'weekday'    then 'b.weekday'
        when 'hour'       then 'b.hour'
        when 'item'       then 'b.item_name'
        when 'category'   then 'b.category'
        when 'order_type' then 'b.order_type'
        when 'channel'    then 'b.channel'
      end, d);
    v_group := v_group || case when i = 1 then '' else ', ' end || i::text;
  end loop;

  -- Métricas: idem.
  i := 0;
  foreach m in array p_metrics loop
    i := i + 1;
    v_select := v_select || format('%s as %I',
      case m
        when 'orders'     then 'count(distinct b.order_id)::int'
        when 'units'      then 'sum(b.quantity)::int'
        when 'revenue'    then 'round(sum(b.subtotal), 2)'
        when 'avg_ticket' then 'round(sum(b.subtotal) / nullif(count(distinct b.order_id), 0), 2)'
      end, m)
      || case when i < array_length(p_metrics, 1) then ', ' else '' end;
  end loop;

  v_order := case
    when p_dimensions[1] in ('day', 'week', 'month', 'weekday', 'hour') then v_group
    else (v_n_dims + 1)::text || ' desc, ' || v_group
  end;

  -- La base: una fila por línea de pedido que cuenta como venta (mkt_orders),
  -- con la fecha en hora de Ecuador. $1 y $2 son fechas, $3 los filtros.
  v_sql :=
    'with b as (
       select mo.order_id, mo.weekday, mo.hour, mo.order_type, mo.channel,
              (o.created_at at time zone ''America/Guayaquil'')::date as day,
              coalesce(m.name, oi.name) as item_name,
              m.category::text as category,
              oi.quantity, oi.subtotal
       from public.mkt_orders($1, $2, $3) mo
       join public.orders o on o.id = mo.order_id
       join public.order_items oi on oi.order_id = mo.order_id
       left join public.menu_items m on m.id = oi.menu_item_id
       where ($3->>''category'' is null or m.category::text = $3->>''category'')
         and ($3->>''menu_item_id'' is null or oi.menu_item_id = public.try_uuid($3->>''menu_item_id''))
     )
     select ' || v_select || ' from b group by ' || v_group
     || ' order by ' || v_order || ' limit ' || (c_max_rows + 1)::text;

  execute 'select coalesce(jsonb_agg(to_jsonb(t)), ''[]''::jsonb) from (' || v_sql || ') t'
    into v_data using v_from, v_to, f;

  if jsonb_array_length(v_data) > c_max_rows then
    select jsonb_agg(e order by n) into v_data
    from jsonb_array_elements(v_data) with ordinality as x(e, n)
    where n <= c_max_rows;
    v_truncated := true;
  end if;

  select count(*) into v_orders from public.mkt_orders(v_from, v_to, f);

  return jsonb_build_object(
    'ok', true,
    'data', v_data,
    'dimensions', to_jsonb(p_dimensions),
    'metrics', to_jsonb(p_metrics),
    'truncated', v_truncated,
    'sample', jsonb_build_object('orders', v_orders, 'days', v_to - v_from + 1)
  );
end $$;
revoke all on function public.mkt_explore(text, text, text[], text[], jsonb) from public, anon;
grant execute on function public.mkt_explore(text, text, text[], text[], jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 4) mkt_save_query · guarda una consulta con nombre (valida como mkt_explore)
--    Fechas opcionales: sin ellas, la pantalla usa su rango por defecto.
-- ---------------------------------------------------------------------
create or replace function public.mkt_save_query(
  p_name text, p_from text, p_to text, p_dimensions text[], p_metrics text[], p_filters jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max_saved constant int := 50;
  v_name text := nullif(trim(coalesce(p_name, '')), '');
  f      jsonb := coalesce(p_filters, '{}'::jsonb);
  v_err  text;
  v_from date;
  v_to   date;
  v_id   uuid;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador guarda consultas.');
  end if;
  if v_name is null or char_length(v_name) > 80 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El nombre de la consulta va de 1 a 80 caracteres.');
  end if;
  if nullif(p_from, '') is not null or nullif(p_to, '') is not null then
    v_err := public.mkt_filters_error(p_from, p_to, f);
    if v_err is not null then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', v_err);
    end if;
    v_from := p_from::date;
    v_to   := p_to::date;
  else
    -- Solo los filtros: las fechas de hoy valen para validar la forma.
    v_err := public.mkt_filters_error(to_char(current_date, 'YYYY-MM-DD'), to_char(current_date, 'YYYY-MM-DD'), f);
    if v_err is not null then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', v_err);
    end if;
  end if;
  v_err := public.mkt_explore_error(p_dimensions, p_metrics);
  if v_err is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', v_err);
  end if;
  if (select count(*) from public.mkt_saved_queries where tenant_id = public.current_tenant_id()) >= c_max_saved then
    return jsonb_build_object('ok', false, 'error', 'too_many',
      'message', 'Como mucho 50 consultas guardadas. Borra alguna para guardar otra.');
  end if;
  if exists (
    select 1 from public.mkt_saved_queries
    where tenant_id = public.current_tenant_id() and lower(name) = lower(v_name)
  ) then
    return jsonb_build_object('ok', false, 'error', 'duplicate_name',
      'message', 'Ya hay una consulta con ese nombre.');
  end if;

  insert into public.mkt_saved_queries (name, date_from, date_to, dimensions, metrics, filters, created_by)
  values (v_name, v_from, v_to, p_dimensions, p_metrics, f, auth.uid())
  returning id into v_id;

  return jsonb_build_object('ok', true, 'id', v_id);
exception when others then
  raise warning 'mkt_save_query falló: % / %', sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error',
    'message', 'No se pudo guardar la consulta.');
end $$;
revoke all on function public.mkt_save_query(text, text, text, text[], text[], jsonb) from public, anon;
grant execute on function public.mkt_save_query(text, text, text, text[], text[], jsonb) to authenticated;
