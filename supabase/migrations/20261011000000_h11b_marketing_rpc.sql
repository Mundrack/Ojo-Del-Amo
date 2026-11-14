-- =====================================================================
-- H11b · Marketing I: RPC de ventas por plato, días y horas (docs/21, H11)
-- Idempotente y no destructiva. Sin tablas nuevas.
--
-- Qué cuenta como venta (una sola vez, aquí): pedidos con status <> 'cancelada',
-- por fecha de creación en America/Guayaquil (igual que daily_points, docs/05).
-- Canal: «local» si el pedido lo registró el admin (orders.created_by, H11a),
-- «web» si no. Ninguna función lee ni devuelve billing_* (regla 8).
--
-- Todas las mkt_* son SECURITY DEFINER, exigen is_admin() y devuelven jsonb
-- {ok:true, data} o {ok:false, error, message} (regla 5). Validan antes de
-- castear y limitan el rango a 400 días. Revocadas a public y anon; el
-- cliente autenticado recibe {ok:false, error:'forbidden'}.
--
-- La sugerencia de preparación lee su ventana (semanas) y su percentil de
-- app_settings (Configuración → Operación), validados por clave.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 0) Configuración: ventana y percentil de la sugerencia de preparación
-- ---------------------------------------------------------------------
insert into public.app_settings (key, value) values ('prep_window_weeks', '8'::jsonb)
  on conflict (key) do nothing;
insert into public.app_settings (key, value) values ('prep_percentile', '75'::jsonb)
  on conflict (key) do nothing;

create or replace function public.validate_app_setting(p_key text, p_value jsonb)
returns text
language plpgsql stable
set search_path = public
as $$
declare v text := p_value #>> '{}';
begin
  if p_key = 'rate_limits_disabled_until' then
    if p_value is null or jsonb_typeof(p_value) = 'null' or public.try_timestamptz(v) is not null then
      return null;
    end if;
    return 'rate_limits_disabled_until debe ser una fecha y hora, o null.';
  elsif p_key = 'privacy_version' then
    if v ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' and public.try_timestamptz(v) is not null then
      return null;
    end if;
    return 'privacy_version debe ser una fecha AAAA-MM-DD.';
  elsif p_key in ('abandoned_new_days', 'abandoned_other_days') then
    if public.try_int(v) between 1 and 60 then return null; end if;
    return 'Los días para cancelar un pedido abandonado van de 1 a 60.';
  elsif p_key = 'contact_retention_days' then
    if public.try_int(v) between 30 and 3650 then return null; end if;
    return 'El plazo de contacto va de 30 a 3650 días.';
  elsif p_key = 'billing_retention_years' then
    if public.try_int(v) between 1 and 20 then return null; end if;
    return 'El plazo de facturación va de 1 a 20 años.';
  elsif p_key = 'admin_mfa_required' then
    if p_value is not null and jsonb_typeof(p_value) = 'boolean' then return null; end if;
    return 'admin_mfa_required debe ser true o false.';
  elsif p_key = 'prep_window_weeks' then
    if public.try_int(v) between 2 and 26 then return null; end if;
    return 'La ventana de la sugerencia de preparación va de 2 a 26 semanas.';
  elsif p_key = 'prep_percentile' then
    if public.try_int(v) between 50 and 95 then return null; end if;
    return 'El percentil de la sugerencia de preparación va de 50 a 95.';
  end if;
  return 'Clave de configuración desconocida.';
end $$;
revoke all on function public.validate_app_setting(text, jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 1) Helpers internos
-- ---------------------------------------------------------------------
-- try_date(texto) · fecha AAAA-MM-DD o null, sin lanzar (regla B12).
create or replace function public.try_date(p text)
returns date
language plpgsql immutable
set search_path = public
as $$
begin
  if p is null or p !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then return null; end if;
  return p::date;
exception when others then
  return null;
end $$;
revoke all on function public.try_date(text) from public, anon, authenticated;

-- mkt_filters_error · null si fechas y filtros son válidos; si no, el mensaje.
--   Filtros admitidos: weekday (0 = domingo … 6 = sábado), hour_from y
--   hour_to (0–23, inclusive), order_type, channel ('web' | 'local'),
--   category (texto) y menu_item_id (uuid).
create or replace function public.mkt_filters_error(p_from text, p_to text, p_filters jsonb)
returns text
language plpgsql stable
set search_path = public
as $$
declare
  v_from date := public.try_date(p_from);
  v_to   date := public.try_date(p_to);
  f      jsonb := coalesce(p_filters, '{}'::jsonb);
  k      text;
begin
  if v_from is null or v_to is null then
    return 'Las fechas deben tener el formato AAAA-MM-DD.';
  end if;
  if v_to < v_from then
    return 'La fecha final no puede ser anterior a la inicial.';
  end if;
  if v_to - v_from > 400 then
    return 'El rango no puede pasar de 400 días.';
  end if;
  if jsonb_typeof(f) <> 'object' then
    return 'Los filtros no tienen el formato esperado.';
  end if;
  for k in select jsonb_object_keys(f) loop
    if k not in ('weekday', 'hour_from', 'hour_to', 'order_type', 'channel', 'category', 'menu_item_id') then
      return 'Filtro desconocido: ' || left(k, 40);
    end if;
  end loop;
  if f->>'weekday' is not null and not coalesce(public.try_int(f->>'weekday') between 0 and 6, false) then
    return 'El día de la semana va de 0 (domingo) a 6 (sábado).';
  end if;
  if f->>'hour_from' is not null and not coalesce(public.try_int(f->>'hour_from') between 0 and 23, false) then
    return 'La hora inicial va de 0 a 23.';
  end if;
  if f->>'hour_to' is not null and not coalesce(public.try_int(f->>'hour_to') between 0 and 23, false) then
    return 'La hora final va de 0 a 23.';
  end if;
  if f->>'hour_from' is not null and f->>'hour_to' is not null
     and public.try_int(f->>'hour_from') > public.try_int(f->>'hour_to') then
    return 'La hora inicial no puede ser mayor que la final.';
  end if;
  if f->>'order_type' is not null
     and f->>'order_type' not in ('restaurante', 'domicilio', 'reserva', 'para_llevar') then
    return 'El tipo de pedido no es válido.';
  end if;
  if f->>'channel' is not null and f->>'channel' not in ('web', 'local') then
    return 'El canal debe ser web o local.';
  end if;
  if f->>'category' is not null and char_length(f->>'category') not between 1 and 40 then
    return 'La categoría no es válida.';
  end if;
  if f->>'menu_item_id' is not null and public.try_uuid(f->>'menu_item_id') is null then
    return 'El plato no es válido.';
  end if;
  return null;
end $$;
revoke all on function public.mkt_filters_error(text, text, jsonb) from public, anon, authenticated;

-- mkt_orders · los pedidos que cuentan como venta en el rango, ya en hora de
-- Ecuador y con los filtros de pedido aplicados (los de plato van aparte).
-- Interna: la llaman las mkt_* (SECURITY DEFINER), nunca la API.
create or replace function public.mkt_orders(p_from date, p_to date, p_filters jsonb)
returns table (
  order_id   uuid,
  weekday    int,
  hour       int,
  order_type text,
  channel    text,
  total      numeric
)
language sql stable
set search_path = public
as $$
  select o.id,
         extract(dow from l.created_local)::int,
         extract(hour from l.created_local)::int,
         o.order_type::text,
         case when o.created_by is not null then 'local' else 'web' end,
         o.total
  from public.orders o
  cross join lateral (select (o.created_at at time zone 'America/Guayaquil') as created_local) l
  where o.status <> 'cancelada'
    and o.created_at >= (p_from::timestamp at time zone 'America/Guayaquil')
    and o.created_at <  ((p_to + 1)::timestamp at time zone 'America/Guayaquil')
    and (p_filters->>'weekday' is null
         or extract(dow from l.created_local)::int = public.try_int(p_filters->>'weekday'))
    and (p_filters->>'hour_from' is null
         or extract(hour from l.created_local)::int >= public.try_int(p_filters->>'hour_from'))
    and (p_filters->>'hour_to' is null
         or extract(hour from l.created_local)::int <= public.try_int(p_filters->>'hour_to'))
    and (p_filters->>'order_type' is null or o.order_type::text = p_filters->>'order_type')
    and (p_filters->>'channel' is null
         or (case when o.created_by is not null then 'local' else 'web' end) = p_filters->>'channel');
$$;
revoke all on function public.mkt_orders(date, date, jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 2) mkt_sales_by_item · ranking por unidades e ingreso
-- ---------------------------------------------------------------------
create or replace function public.mkt_sales_by_item(p_from text, p_to text, p_filters jsonb default '{}'::jsonb)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  f        jsonb := coalesce(p_filters, '{}'::jsonb);
  v_err    text;
  v_from   date;
  v_to     date;
  v_data   jsonb;
  v_orders int;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador puede ver marketing.');
  end if;
  v_err := public.mkt_filters_error(p_from, p_to, f);
  if v_err is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', v_err);
  end if;
  v_from := p_from::date;
  v_to   := p_to::date;

  select coalesce(jsonb_agg(jsonb_build_object(
           'menu_item_id', t.menu_item_id, 'name', t.name, 'category', t.category,
           'units', t.units, 'revenue', t.revenue, 'orders', t.orders
         ) order by t.units desc, t.revenue desc, t.name), '[]'::jsonb)
    into v_data
  from (
    select oi.menu_item_id,
           min(coalesce(m.name, oi.name))  as name,
           min(m.category::text)           as category,
           sum(oi.quantity)::int           as units,
           round(sum(oi.subtotal), 2)      as revenue,
           count(distinct oi.order_id)::int as orders
    from public.mkt_orders(v_from, v_to, f) mo
    join public.order_items oi on oi.order_id = mo.order_id
    left join public.menu_items m on m.id = oi.menu_item_id
    where (f->>'category' is null or m.category::text = f->>'category')
      and (f->>'menu_item_id' is null or oi.menu_item_id = public.try_uuid(f->>'menu_item_id'))
    group by oi.menu_item_id
  ) t;

  select count(*) into v_orders from public.mkt_orders(v_from, v_to, f);

  return jsonb_build_object('ok', true, 'data', v_data,
    'sample', jsonb_build_object('orders', v_orders, 'days', v_to - v_from + 1));
end $$;
revoke all on function public.mkt_sales_by_item(text, text, jsonb) from public, anon;
grant execute on function public.mkt_sales_by_item(text, text, jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 3) mkt_sales_heatmap · unidades y pedidos por día de la semana × hora
-- ---------------------------------------------------------------------
create or replace function public.mkt_sales_heatmap(p_from text, p_to text, p_filters jsonb default '{}'::jsonb)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  f      jsonb := coalesce(p_filters, '{}'::jsonb);
  v_err  text;
  v_from date;
  v_to   date;
  v_data jsonb;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador puede ver marketing.');
  end if;
  v_err := public.mkt_filters_error(p_from, p_to, f);
  if v_err is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', v_err);
  end if;
  v_from := p_from::date;
  v_to   := p_to::date;

  select coalesce(jsonb_agg(jsonb_build_object(
           'weekday', t.weekday, 'hour', t.hour, 'units', t.units, 'orders', t.orders
         ) order by t.weekday, t.hour), '[]'::jsonb)
    into v_data
  from (
    select mo.weekday, mo.hour,
           sum(oi.quantity)::int            as units,
           count(distinct mo.order_id)::int as orders
    from public.mkt_orders(v_from, v_to, f) mo
    join public.order_items oi on oi.order_id = mo.order_id
    left join public.menu_items m on m.id = oi.menu_item_id
    where (f->>'category' is null or m.category::text = f->>'category')
      and (f->>'menu_item_id' is null or oi.menu_item_id = public.try_uuid(f->>'menu_item_id'))
    group by mo.weekday, mo.hour
  ) t;

  return jsonb_build_object('ok', true, 'data', v_data,
    'sample', jsonb_build_object('days', v_to - v_from + 1));
end $$;
revoke all on function public.mkt_sales_heatmap(text, text, jsonb) from public, anon;
grant execute on function public.mkt_sales_heatmap(text, text, jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 4) mkt_weekday_patterns · «los viernes se vende un X % más de …»
--    Por plato y día de la semana: promedio diario de ese día frente al
--    promedio diario de todo el rango. Ignora el filtro weekday (no tendría
--    sentido). `weeks` = cuántas veces aparece ese día en el rango.
-- ---------------------------------------------------------------------
create or replace function public.mkt_weekday_patterns(p_from text, p_to text, p_filters jsonb default '{}'::jsonb)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  f      jsonb := coalesce(p_filters, '{}'::jsonb) - 'weekday';
  v_err  text;
  v_from date;
  v_to   date;
  v_days int;
  v_data jsonb;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador puede ver marketing.');
  end if;
  v_err := public.mkt_filters_error(p_from, p_to, f);
  if v_err is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', v_err);
  end if;
  v_from := p_from::date;
  v_to   := p_to::date;
  v_days := v_to - v_from + 1;

  with days as (
    select extract(dow from d)::int as weekday, count(*)::int as n
    from generate_series(v_from, v_to, interval '1 day') d
    group by 1
  ),
  li as (
    select mo.weekday, oi.menu_item_id, coalesce(m.name, oi.name) as name, oi.quantity
    from public.mkt_orders(v_from, v_to, f) mo
    join public.order_items oi on oi.order_id = mo.order_id
    left join public.menu_items m on m.id = oi.menu_item_id
    where oi.menu_item_id is not null
      and (f->>'category' is null or m.category::text = f->>'category')
      and (f->>'menu_item_id' is null or oi.menu_item_id = public.try_uuid(f->>'menu_item_id'))
  ),
  per_item as (
    select menu_item_id, min(name) as name, sum(quantity)::numeric as total_units
    from li group by menu_item_id
  ),
  per_wd as (
    select menu_item_id, weekday, sum(quantity)::numeric as units
    from li group by menu_item_id, weekday
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'menu_item_id', w.menu_item_id, 'name', p.name, 'weekday', w.weekday,
           'weekday_avg', round(w.units / d.n, 2),
           'overall_avg', round(p.total_units / v_days, 2),
           'pct_above', round((w.units / d.n) / (p.total_units / v_days) * 100 - 100, 1),
           'weeks', d.n
         ) order by (w.units / d.n) / (p.total_units / v_days) desc, p.name), '[]'::jsonb)
    into v_data
  from per_wd w
  join per_item p on p.menu_item_id = w.menu_item_id
  join days d on d.weekday = w.weekday
  where p.total_units > 0;

  return jsonb_build_object('ok', true, 'data', v_data,
    'sample', jsonb_build_object('days', v_days, 'weeks', v_days / 7, 'enough', v_days >= 21));
end $$;
revoke all on function public.mkt_weekday_patterns(text, text, jsonb) from public, anon;
grant execute on function public.mkt_weekday_patterns(text, text, jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 5) mkt_item_affinity · platos que salen juntos en el mismo pedido
-- ---------------------------------------------------------------------
create or replace function public.mkt_item_affinity(p_from text, p_to text, p_filters jsonb default '{}'::jsonb)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  f      jsonb := coalesce(p_filters, '{}'::jsonb);
  v_err  text;
  v_from date;
  v_to   date;
  v_data jsonb;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador puede ver marketing.');
  end if;
  v_err := public.mkt_filters_error(p_from, p_to, f);
  if v_err is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', v_err);
  end if;
  v_from := p_from::date;
  v_to   := p_to::date;

  select coalesce(jsonb_agg(jsonb_build_object(
           'a_id', t.a_id, 'a_name', t.a_name, 'b_id', t.b_id, 'b_name', t.b_name, 'orders', t.n
         ) order by t.n desc, t.a_name, t.b_name), '[]'::jsonb)
    into v_data
  from (
    select a.menu_item_id as a_id, min(a.name) as a_name,
           b.menu_item_id as b_id, min(b.name) as b_name,
           count(distinct a.order_id)::int as n
    from public.mkt_orders(v_from, v_to, f) mo
    join public.order_items a on a.order_id = mo.order_id
    join public.order_items b on b.order_id = mo.order_id and a.menu_item_id < b.menu_item_id
    where a.menu_item_id is not null and b.menu_item_id is not null
    group by a.menu_item_id, b.menu_item_id
    order by n desc
    limit 20
  ) t;

  return jsonb_build_object('ok', true, 'data', v_data);
end $$;
revoke all on function public.mkt_item_affinity(text, text, jsonb) from public, anon;
grant execute on function public.mkt_item_affinity(text, text, jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 6) mkt_prep_suggestion · cuánto preparar para una fecha
--    Promedio y percentil (Configuración → Operación) de las unidades
--    vendidas por plato en las últimas N semanas del mismo día de la
--    semana, contando los días sin venta como cero.
-- ---------------------------------------------------------------------
create or replace function public.mkt_prep_suggestion(p_date text default null)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_date  date;
  v_weeks int;
  v_pct   int;
  v_data  jsonb;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador puede ver marketing.');
  end if;
  if p_date is not null and public.try_date(p_date) is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'La fecha debe tener el formato AAAA-MM-DD.');
  end if;
  v_date := coalesce(public.try_date(p_date), (now() at time zone 'America/Guayaquil')::date + 1);

  select public.try_int(value #>> '{}') into v_weeks from public.app_settings where key = 'prep_window_weeks';
  select public.try_int(value #>> '{}') into v_pct   from public.app_settings where key = 'prep_percentile';
  v_weeks := coalesce(v_weeks, 8);
  v_pct   := coalesce(v_pct, 75);

  with occ as (
    select (v_date - 7 * g)::date as day from generate_series(1, v_weeks) g
  ),
  sales as (
    select (o.created_at at time zone 'America/Guayaquil')::date as day,
           oi.menu_item_id, coalesce(m.name, oi.name) as name, oi.quantity
    from public.orders o
    join public.order_items oi on oi.order_id = o.id
    left join public.menu_items m on m.id = oi.menu_item_id
    where o.status <> 'cancelada'
      and oi.menu_item_id is not null
      and o.created_at >= ((v_date - 7 * v_weeks)::timestamp at time zone 'America/Guayaquil')
      and o.created_at <  (v_date::timestamp at time zone 'America/Guayaquil')
      and (o.created_at at time zone 'America/Guayaquil')::date in (select day from occ)
  ),
  items as (
    select menu_item_id, min(name) as name from sales group by menu_item_id
  ),
  grid as (
    select i.menu_item_id, i.name, o.day, coalesce(sum(s.quantity), 0)::numeric as units
    from items i
    cross join occ o
    left join sales s on s.menu_item_id = i.menu_item_id and s.day = o.day
    group by i.menu_item_id, i.name, o.day
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'menu_item_id', t.menu_item_id, 'name', t.name,
           'avg_units', round(t.avg_units, 1),
           'suggested_units', ceil(t.pct_units)::int,
           'weeks', v_weeks
         ) order by t.pct_units desc, t.avg_units desc, t.name), '[]'::jsonb)
    into v_data
  from (
    select menu_item_id, name,
           avg(units) as avg_units,
           percentile_cont(v_pct / 100.0) within group (order by units) as pct_units
    from grid
    group by menu_item_id, name
  ) t;

  return jsonb_build_object('ok', true, 'date', v_date, 'weekday', extract(dow from v_date)::int,
    'window_weeks', v_weeks, 'percentile', v_pct, 'data', v_data);
end $$;
revoke all on function public.mkt_prep_suggestion(text) from public, anon;
grant execute on function public.mkt_prep_suggestion(text) to authenticated;

comment on function public.mkt_sales_by_item(text, text, jsonb) is 'Marketing (H11): ranking de platos por unidades e ingreso en un rango, con filtros; solo admin; {ok,data,sample}.';
comment on function public.mkt_sales_heatmap(text, text, jsonb) is 'Marketing (H11): unidades y pedidos por día de la semana × hora; solo admin.';
comment on function public.mkt_weekday_patterns(text, text, jsonb) is 'Marketing (H11): promedio diario por plato y día de la semana frente al promedio del rango; solo admin.';
comment on function public.mkt_item_affinity(text, text, jsonb) is 'Marketing (H11): pares de platos que salen juntos en el mismo pedido; solo admin.';
comment on function public.mkt_prep_suggestion(text) is 'Marketing (H11): promedio y percentil de unidades por plato en las últimas N semanas del mismo día; ventana y percentil en app_settings; solo admin.';
