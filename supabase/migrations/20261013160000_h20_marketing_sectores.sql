-- =====================================================================
-- H20 · Marketing III: sectores y mapa coloreado (R8, R12; la dimensión
-- «sector» de R10; docs/21 H20, docs/15).
--
--   · zone_daily_stats: vista materializada por día y sector (pedidos,
--     ingreso, minutos hasta la entrega, costo del motorizado y tarifa
--     cobrada), refrescada cada madrugada (pg_cron zone-stats-daily) y a
--     pedido del administrador (mkt_refresh_zone_stats). No admite RLS: sin
--     SELECT para anon ni authenticated; solo la lee la RPC de admin.
--   · mkt_sales_by_zone(desde, hasta, filtros): el mapa, en vivo y con los
--     filtros de Marketing: un GeoJSON simplificado de cada sector con sus
--     métricas (ingreso, pedidos, ticket, unidades, minutos hasta la
--     entrega, costo del motorizado frente a la tarifa, platos más pedidos
--     y hora pico). Un sector con menos de k pedidos (mkt_k_min) sale sin
--     cifras; nunca hay puntos individuales.
--   · mkt_zone_stats(desde, hasta): la comparativa por sector desde la vista
--     materializada (misma regla k).
--   · el filtro «zone» y la dimensión «zone» del Explorador (con k por sector).
-- Idempotente y no destructiva.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) La vista materializada y su refresco
-- ---------------------------------------------------------------------
create materialized view if not exists public.zone_daily_stats as
  select od.tenant_id,
         (o.created_at at time zone 'America/Guayaquil')::date as day,
         od.zone_id,
         count(*)::int as orders,
         round(sum(o.total), 2) as revenue,
         round(avg(extract(epoch from (od.delivered_at - o.created_at)) / 60)
                 filter (where od.delivered_at is not null and od.delivered_at > o.created_at), 1) as delivery_minutes,
         round(coalesce(sum(od.driver_cost), 0), 2) as driver_cost,
         round(coalesce(sum(o.delivery_fee), 0), 2) as delivery_fee
    from public.order_delivery od
    join public.orders o on o.id = od.order_id
   where od.zone_id is not null and o.status <> 'cancelada'
   group by od.tenant_id, (o.created_at at time zone 'America/Guayaquil')::date, od.zone_id
with data;
create unique index if not exists zone_daily_stats_uidx on public.zone_daily_stats (tenant_id, day, zone_id);
revoke all on public.zone_daily_stats from public, anon, authenticated;
comment on materialized view public.zone_daily_stats is
  'H20: agregados por día y sector (nunca pedidos individuales). Sin RLS posible: sin SELECT para la API; solo la lee mkt_zone_stats. La refresca zone-stats-daily y mkt_refresh_zone_stats.';

insert into public.app_settings (key, value) values ('zone_stats_refreshed_at', 'null'::jsonb)
  on conflict (key) do nothing;

create or replace function public.refresh_zone_daily_stats()
returns void
language plpgsql security definer
set search_path = public
as $$
begin
  refresh materialized view concurrently public.zone_daily_stats;
  update public.app_settings set value = to_jsonb(now()) where key = 'zone_stats_refreshed_at';
end $$;
revoke all on function public.refresh_zone_daily_stats() from public, anon, authenticated;

-- El administrador puede refrescar a pedido (los agregados de la noche no traen lo de hoy).
create or replace function public.mkt_refresh_zone_stats()
returns jsonb
language plpgsql security definer
set search_path = public
as $$
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador puede ver marketing.');
  end if;
  perform public.refresh_zone_daily_stats();
  return jsonb_build_object('ok', true,
    'refreshed_at', (select value from public.app_settings where key = 'zone_stats_refreshed_at'));
end $$;
revoke all on function public.mkt_refresh_zone_stats() from public, anon;
grant execute on function public.mkt_refresh_zone_stats() to authenticated;

do $$
begin
  perform cron.unschedule(jobid) from cron.job where jobname = 'zone-stats-daily';
  -- 04:00 de Ecuador (pg_cron trabaja en UTC).
  perform cron.schedule('zone-stats-daily', '0 9 * * *',
    $job$select public.refresh_zone_daily_stats()$job$);
exception when others then
  raise warning 'No se pudo programar zone-stats-daily: % / %', sqlstate, sqlerrm;
end $$;

-- ---------------------------------------------------------------------
-- 2) El mapa en vivo, con los filtros de Marketing
-- ---------------------------------------------------------------------
create or replace function public.mkt_sales_by_zone(p_from text, p_to text, p_filters jsonb default '{}'::jsonb)
returns jsonb
language plpgsql stable security definer
set search_path = public, extensions
as $$
declare
  -- ~50 m en Quito: los polígonos pesan poco y el mapa se ve igual.
  c_simplify  constant float8 := 0.0005;
  c_decimals  constant int := 5;
  c_top_items constant int := 3;
  c_minutes   constant numeric := 60;
  f        jsonb := coalesce(p_filters, '{}'::jsonb);
  v_err    text;
  v_from   date;
  v_to     date;
  v_k      int := greatest(coalesce(public.try_int((select value #>> '{}' from public.app_settings where key = 'mkt_k_min')), 3), 3);
  v_feats  jsonb;
  v_hidden int;
  v_orders int;
  v_totals jsonb;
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
  v_to := p_to::date;
  with mo as (
    select m.order_id, m.hour, m.total, od.zone_id, od.delivered_at, od.driver_cost, o.created_at, o.delivery_fee
      from public.mkt_orders(v_from, v_to, f) m
      join public.orders o on o.id = m.order_id
      join public.order_delivery od on od.order_id = m.order_id
     where od.zone_id is not null
       and (f->>'zone' is null or od.zone_id = public.try_uuid(f->>'zone'))
       and (f->>'person' is null or exists (select 1 from public.mkt_person_orders(v_from, v_to, f) po
                                             where po.order_id = m.order_id))
       and ((f->>'category' is null and f->>'menu_item_id' is null)
            or exists (select 1 from public.order_items oi
                         left join public.menu_items mi on mi.id = oi.menu_item_id
                        where oi.order_id = m.order_id
                          and (f->>'menu_item_id' is null or oi.menu_item_id = public.try_uuid(f->>'menu_item_id'))
                          and (f->>'category' is null or mi.category::text = f->>'category')))),
  per_zone as (
    select zone_id, count(*)::int as orders, round(sum(total), 2) as revenue,
           round(sum(total) / count(*), 2) as avg_ticket,
           round(avg(extract(epoch from (delivered_at - created_at)) / c_minutes)
                   filter (where delivered_at is not null and delivered_at > created_at), 1) as delivery_minutes,
           round(coalesce(sum(driver_cost), 0), 2) as driver_cost,
           round(coalesce(sum(delivery_fee), 0), 2) as delivery_fee
      from mo group by zone_id),
  hours as (
    select zone_id, hour, count(*) as n, row_number() over (partition by zone_id order by count(*) desc, hour) as rn
      from mo group by zone_id, hour),
  items as (
    select mo.zone_id, coalesce(mi.name, oi.name) as item, sum(oi.quantity)::int as units,
           row_number() over (partition by mo.zone_id order by sum(oi.quantity) desc, coalesce(mi.name, oi.name)) as rn
      from mo join public.order_items oi on oi.order_id = mo.order_id
      left join public.menu_items mi on mi.id = oi.menu_item_id
     group by mo.zone_id, coalesce(mi.name, oi.name))
  select coalesce(jsonb_agg(jsonb_build_object(
           'type', 'Feature', 'id', z.id,
           'geometry', ST_AsGeoJSON(ST_Simplify(z.geom, c_simplify), c_decimals)::jsonb,
           'properties', jsonb_build_object('zone_id', z.id, 'name', z.name, 'kind', z.kind,
             'shown', coalesce(pz.orders, 0) >= v_k,
             'orders', case when coalesce(pz.orders, 0) >= v_k then pz.orders end,
             'revenue', case when coalesce(pz.orders, 0) >= v_k then pz.revenue end,
             'avg_ticket', case when coalesce(pz.orders, 0) >= v_k then pz.avg_ticket end,
             'delivery_minutes', case when coalesce(pz.orders, 0) >= v_k then pz.delivery_minutes end,
             'driver_cost', case when coalesce(pz.orders, 0) >= v_k then pz.driver_cost end,
             'delivery_fee', case when coalesce(pz.orders, 0) >= v_k then pz.delivery_fee end,
             'peak_hour', case when coalesce(pz.orders, 0) >= v_k
                               then (select h.hour from hours h where h.zone_id = z.id and h.rn = 1) end,
             'top_items', case when coalesce(pz.orders, 0) >= v_k
                               then (select coalesce(jsonb_agg(jsonb_build_object('item', i.item, 'units', i.units)
                                                               order by i.rn), '[]'::jsonb)
                                       from items i where i.zone_id = z.id and i.rn <= c_top_items)
                               else '[]'::jsonb end))
           order by z.name), '[]'::jsonb),
         count(*) filter (where pz.orders is not null and pz.orders < v_k),
         (select count(*) from mo),
         jsonb_build_object('orders', (select count(*) from mo), 'revenue', (select round(coalesce(sum(total), 0), 2) from mo),
                            'zones_shown', count(*) filter (where coalesce(pz.orders, 0) >= v_k))
    into v_feats, v_hidden, v_orders, v_totals
    from public.delivery_zones z
    left join per_zone pz on pz.zone_id = z.id
   where z.tenant_id = public.current_tenant_id();
  return jsonb_build_object('ok', true,
    'data', jsonb_build_object('type', 'FeatureCollection', 'features', v_feats),
    'totals', v_totals, 'hidden', v_hidden, 'k', v_k,
    'sample', jsonb_build_object('orders', v_orders, 'days', v_to - v_from + 1));
end $$;
revoke all on function public.mkt_sales_by_zone(text, text, jsonb) from public, anon;
grant execute on function public.mkt_sales_by_zone(text, text, jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 3) La comparativa por sector desde la vista materializada
-- ---------------------------------------------------------------------
create or replace function public.mkt_zone_stats(p_from text, p_to text)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_err  text;
  v_from date;
  v_to   date;
  v_k    int := greatest(coalesce(public.try_int((select value #>> '{}' from public.app_settings where key = 'mkt_k_min')), 3), 3);
  v_data jsonb;
  v_hidden int;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador puede ver marketing.');
  end if;
  v_err := public.mkt_filters_error(p_from, p_to, '{}'::jsonb);
  if v_err is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', v_err);
  end if;
  v_from := p_from::date;
  v_to := p_to::date;
  with s as (
    select z.id, z.name, sum(d.orders)::int as orders, round(sum(d.revenue), 2) as revenue,
           round(sum(d.revenue) / sum(d.orders), 2) as avg_ticket,
           round(sum(d.delivery_minutes * d.orders) filter (where d.delivery_minutes is not null)
                   / nullif(sum(d.orders) filter (where d.delivery_minutes is not null), 0), 1) as delivery_minutes,
           round(sum(d.driver_cost), 2) as driver_cost, round(sum(d.delivery_fee), 2) as delivery_fee,
           count(distinct d.day)::int as days
      from public.zone_daily_stats d
      join public.delivery_zones z on z.id = d.zone_id
     where d.tenant_id = public.current_tenant_id() and d.day between v_from and v_to
     group by z.id, z.name)
  select coalesce(jsonb_agg(jsonb_build_object('zone_id', s.id, 'name', s.name, 'orders', s.orders,
           'revenue', s.revenue, 'avg_ticket', s.avg_ticket, 'delivery_minutes', s.delivery_minutes,
           'driver_cost', s.driver_cost, 'delivery_fee', s.delivery_fee, 'days', s.days)
           order by s.revenue desc, s.name) filter (where s.orders >= v_k), '[]'::jsonb),
         count(*) filter (where s.orders < v_k)
    into v_data, v_hidden
    from s;
  return jsonb_build_object('ok', true, 'data', v_data, 'hidden', v_hidden, 'k', v_k,
    'refreshed_at', (select value from public.app_settings where key = 'zone_stats_refreshed_at'),
    'sample', jsonb_build_object('days', v_to - v_from + 1));
end $$;
revoke all on function public.mkt_zone_stats(text, text) from public, anon;
grant execute on function public.mkt_zone_stats(text, text) to authenticated;

-- ---------------------------------------------------------------------
-- 4) Lo redefinido de H11/H12/H19: el filtro «zone», la dimensión «zone»
--    del Explorador (solo pedidos con sector; un sector con menos de k
--    pedidos no sale) y nada más. El cuerpo es el vigente.
-- ---------------------------------------------------------------------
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
    if k not in ('weekday', 'hour_from', 'hour_to', 'order_type', 'channel', 'category', 'menu_item_id', 'person', 'zone') then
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
  -- H19: una persona es «p:<cuenta>» o «m:<miembro del local>».
  if f->>'person' is not null and f->>'person' !~ '^[pm]:[0-9a-f-]{36}$' then
    return 'La persona no es válida.';
  end if;
  -- H20: un sector es un id de delivery_zones.
  if f->>'zone' is not null and public.try_uuid(f->>'zone') is null then
    return 'El sector no es válido.';
  end if;
  return null;
end $$;
revoke all on function public.mkt_filters_error(text, text, jsonb) from public, anon, authenticated;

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
    if d is null or d not in ('day', 'week', 'month', 'weekday', 'hour', 'item', 'category', 'order_type', 'channel', 'person', 'zone') then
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
  -- H20: un sector con menos de k pedidos no se muestra (mkt_k_min).
  v_k         int := greatest(coalesce(public.try_int((select value #>> '{}' from public.app_settings
                                                         where key = 'mkt_k_min')), 3), 3);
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
  -- H19: la dimensión «persona» solo existe con el programa encendido y
  -- solo cuenta a quienes dieron el consentimiento (mkt_person_orders).
  if ('person' = any (p_dimensions) or f->>'person' is not null)
     and not public.is_module_enabled('module_clientes') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'El programa de clientes frecuentes está apagado (Configuración → Módulos).');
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
        when 'person'     then 'b.person'
        when 'zone'       then 'b.zone'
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
              oi.quantity, oi.subtotal,
              po.person_label as person,
              z.name as zone
       from public.mkt_orders($1, $2, $3) mo
       join public.orders o on o.id = mo.order_id
       join public.order_items oi on oi.order_id = mo.order_id
       left join public.menu_items m on m.id = oi.menu_item_id
       left join public.mkt_person_orders($1, $2, $3) po on po.order_id = mo.order_id
       left join public.order_delivery od on od.order_id = mo.order_id
       left join public.delivery_zones z on z.id = od.zone_id
       where ($3->>''category'' is null or m.category::text = $3->>''category'')
         and ($3->>''menu_item_id'' is null or oi.menu_item_id = public.try_uuid($3->>''menu_item_id''))
         and ($4 is false or po.person_key is not null)
         and ($3->>''zone'' is null or od.zone_id = public.try_uuid($3->>''zone''))
         and ($5 is false or z.id is not null)
     )
     select ' || v_select || ' from b group by ' || v_group
     || case when 'zone' = any (p_dimensions) then ' having count(distinct b.order_id) >= $6' else '' end
     || ' order by ' || v_order || ' limit ' || (c_max_rows + 1)::text;

  execute 'select coalesce(jsonb_agg(to_jsonb(t)), ''[]''::jsonb) from (' || v_sql || ') t'
    into v_data using v_from, v_to, f, ('person' = any (p_dimensions) or f->>'person' is not null),
                          ('zone' = any (p_dimensions)), v_k;

  if jsonb_array_length(v_data) > c_max_rows then
    select jsonb_agg(e order by n) into v_data
    from jsonb_array_elements(v_data) with ordinality as x(e, n)
    where n <= c_max_rows;
    v_truncated := true;
  end if;

  if 'person' = any (p_dimensions) or f->>'person' is not null then
    select count(*) into v_orders from public.mkt_person_orders(v_from, v_to, f);
  else
    select count(*) into v_orders from public.mkt_orders(v_from, v_to, f);
  end if;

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
