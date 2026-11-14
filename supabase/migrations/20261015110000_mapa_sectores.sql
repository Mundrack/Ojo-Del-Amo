-- =====================================================================
-- Mapa por sectores (pedido del dueño del 15-oct; docs/15, H20, docs/31).
--
-- «No me sale el mapa por sectores… veo el mapa pero no muestra la
-- información». Según el diagnóstico del 15-oct, en producción había 326
-- domicilios de la semilla de demostración (R37) y ninguna fila en
-- order_delivery: la semilla nunca mandó el pin, así que el mapa no tenía
-- nada que pintar y la página no lo explicaba. Esta migración:
--
--   · mkt_sales_by_zone (cuerpo vigente de H20, 20261013160000, más):
--       - regla k sobre personas: un sector muestra cifras solo con k
--         pedidos de k clientes distintos. El cliente se reconoce por su
--         cuenta web, su ficha del programa del local o su teléfono en
--         dígitos (sin ninguno, el pedido cuenta como una persona). Ese
--         reconocimiento solo sirve de umbral: ni la clave ni el número de
--         personas salen de la función. Con H20 bastaban k pedidos, y un
--         sector con 3 pedidos de un solo cliente mostraba lo que gastó, qué
--         pidió y a qué hora;
--       - no acepta los filtros «persona» ni «sector»: con la persona, el
--         mapa diría en qué sector vive alguien (el checkout promete usar la
--         ubicación solo para entregar); con el sector, los totales daban la
--         cifra exacta de un sector con menos de k. El detalle de cada
--         sector ya viene en la misma respuesta;
--       - totals y sample cuentan solo los sectores con cifras;
--       - delivery_orders: los domicilios del rango con los filtros, con o
--         sin ubicación, para que la página distinga «no hubo domicilios» de
--         «ninguno con ubicación»;
--       - por sector, customers_frequent y customers_occasional: los
--         clientes DEL PROGRAMA (consentimiento cliente_frecuente vigente y
--         solo sus pedidos posteriores a darlo, mkt_person_orders de H19)
--         con mkt_frequent_min() pedidos o más en el rango, frente a los
--         demás del programa. Solo con module_clientes encendido
--         (program_on) y solo si cada grupo tiene 0 o al menos k personas y
--         entre los dos llegan a k. Un invitado o una cuenta sin
--         consentimiento no se cuenta nunca (R3 de docs/31).
--   · mkt_zone_stats (cuerpo vigente de H20): la misma regla k sobre
--     personas, contadas en vivo sobre los pedidos que la vista
--     materializada tenía al refrescarse.
--   · mkt_explore (cuerpo vigente de H20): con la dimensión o el filtro
--     «sector», cada fila necesita k pedidos de k clientes distintos; con
--     el filtro «sector», antes no había regla k. Persona y sector no se
--     cruzan.
--   · demo_set_delivery_locations(filas) y demo_clear_delivery_locations
--     (pedidos): ubicaciones para los domicilios de la semilla de
--     demostración, que el script scripts/demo-ubicaciones.mjs calcula. Solo
--     el administrador, y solo pedidos con la marca de la semilla (client_ref
--     con el prefijo de lib/demo/plan.ts), de invitado y a domicilio: un
--     pedido real no la lleva (su clave la genera el navegador al azar).
--     Quitar exige la lista de pedidos (el script la arma con las mismas
--     reglas que al poner). La zona, la celda y la distancia las pone
--     delivery_location_info, la misma función que usa create_order, y un
--     pedido anonimizado o más viejo que el plazo de contacto queda sin
--     coordenadas, como lo dejaría la conservación (H15a).
-- Idempotente y no destructiva.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) El mapa en vivo: regla k sobre personas y clientes del programa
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
  f          jsonb := coalesce(p_filters, '{}'::jsonb);
  v_err      text;
  v_from     date;
  v_to       date;
  v_min      int := public.mkt_frequent_min();
  v_k        int := greatest(coalesce(public.try_int((select value #>> '{}' from public.app_settings where key = 'mkt_k_min')), 3), 3);
  v_program  boolean := public.is_module_enabled('module_clientes');
  v_feats    jsonb;
  v_hidden   int;
  v_totals   jsonb;
  v_delivery int;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador puede ver marketing.');
  end if;
  v_err := public.mkt_filters_error(p_from, p_to, f);
  if v_err is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', v_err);
  end if;
  -- El mapa no se filtra por persona ni por sector (docs/31): con la persona
  -- diría en qué sector vive alguien, y con el sector los totales serían los
  -- de un solo sector, aunque tenga menos de k pedidos.
  if f->>'person' is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El mapa no se filtra por persona: mostraría dónde vive alguien.');
  end if;
  if f->>'zone' is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El mapa muestra todos los sectores: toca uno para ver su detalle.');
  end if;
  v_from := p_from::date;
  v_to := p_to::date;
  with base as (
    -- Los pedidos del rango con los filtros. person_key solo cuenta personas
    -- distintas para la regla k: nunca sale de la función.
    select m.order_id, m.hour, m.total, m.order_type, o.created_at, o.delivery_fee,
           coalesce('p:' || o.customer_id::text, 'm:' || o.loyalty_member_id::text,
                    't:' || public.digits_only(o.customer_phone), 'o:' || m.order_id::text) as person_key
      from public.mkt_orders(v_from, v_to, f) m
      join public.orders o on o.id = m.order_id
     where (f->>'category' is null and f->>'menu_item_id' is null)
        or exists (select 1 from public.order_items oi
                     left join public.menu_items mi on mi.id = oi.menu_item_id
                    where oi.order_id = m.order_id
                      and (f->>'menu_item_id' is null or oi.menu_item_id = public.try_uuid(f->>'menu_item_id'))
                      and (f->>'category' is null or mi.category::text = f->>'category'))),
  mo as (
    select b.order_id, b.hour, b.total, b.created_at, b.delivery_fee, b.person_key,
           od.zone_id, od.delivered_at, od.driver_cost
      from base b
      join public.order_delivery od on od.order_id = b.order_id
     where od.zone_id is not null),
  per_zone as (
    select zone_id, count(*)::int as orders, count(distinct person_key)::int as persons,
           round(sum(total), 2) as revenue,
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
     group by mo.zone_id, coalesce(mi.name, oi.name)),
  -- H19: solo los clientes del programa, con el consentimiento vigente y sus
  -- pedidos posteriores a darlo; con el programa apagado, ninguno. Frecuente
  -- es lo mismo que en Marketing → Clientes: v_min pedidos o más en el rango.
  program as (
    select b.order_id, po.person_key
      from base b
      join public.mkt_person_orders(v_from, v_to, f) po on po.order_id = b.order_id
     where v_program),
  freq as (
    select person_key, count(*)::int as n from program group by person_key),
  customers as (
    select mo.zone_id,
           (count(distinct pr.person_key) filter (where fq.n >= v_min))::int as frequent,
           (count(distinct pr.person_key) filter (where fq.n < v_min))::int as occasional
      from mo
      join program pr on pr.order_id = mo.order_id
      join freq fq on fq.person_key = pr.person_key
     group by mo.zone_id),
  zs as (
    -- Regla k: k pedidos de k personas distintas. El reparto del programa,
    -- además, con cada grupo en 0 o en k o más.
    select z.id, z.name, z.kind, z.geom, pz.orders, pz.revenue, pz.avg_ticket,
           pz.delivery_minutes, pz.driver_cost, pz.delivery_fee,
           coalesce(pz.orders >= v_k and pz.persons >= v_k, false) as shown,
           coalesce(c.frequent, 0) as frequent, coalesce(c.occasional, 0) as occasional
      from public.delivery_zones z
      left join per_zone pz on pz.zone_id = z.id
      left join customers c on c.zone_id = z.id
     where z.tenant_id = public.current_tenant_id()),
  zv as (
    select zs.*,
           zs.shown and v_program and zs.frequent + zs.occasional >= v_k
             and (zs.frequent = 0 or zs.frequent >= v_k)
             and (zs.occasional = 0 or zs.occasional >= v_k) as split
      from zs)
  select coalesce(jsonb_agg(jsonb_build_object(
           'type', 'Feature', 'id', zv.id,
           'geometry', ST_AsGeoJSON(ST_Simplify(zv.geom, c_simplify), c_decimals)::jsonb,
           'properties', jsonb_build_object('zone_id', zv.id, 'name', zv.name, 'kind', zv.kind,
             'shown', zv.shown,
             'orders', case when zv.shown then zv.orders end,
             'revenue', case when zv.shown then zv.revenue end,
             'avg_ticket', case when zv.shown then zv.avg_ticket end,
             'delivery_minutes', case when zv.shown then zv.delivery_minutes end,
             'driver_cost', case when zv.shown then zv.driver_cost end,
             'delivery_fee', case when zv.shown then zv.delivery_fee end,
             'peak_hour', case when zv.shown
                               then (select h.hour from hours h where h.zone_id = zv.id and h.rn = 1) end,
             'top_items', case when zv.shown
                               then (select coalesce(jsonb_agg(jsonb_build_object('item', i.item, 'units', i.units)
                                                               order by i.rn), '[]'::jsonb)
                                       from items i where i.zone_id = zv.id and i.rn <= c_top_items)
                               else '[]'::jsonb end,
             'customers_frequent', case when zv.split then zv.frequent end,
             'customers_occasional', case when zv.split then zv.occasional end))
           order by zv.name), '[]'::jsonb),
         (count(*) filter (where zv.orders is not null and not zv.shown))::int,
         jsonb_build_object(
           'orders', (coalesce(sum(zv.orders) filter (where zv.shown), 0))::int,
           'revenue', coalesce(round(sum(zv.revenue) filter (where zv.shown), 2), 0),
           'zones_shown', (count(*) filter (where zv.shown))::int),
         (select count(*) from base where base.order_type = 'domicilio')::int
    into v_feats, v_hidden, v_totals, v_delivery
    from zv;
  return jsonb_build_object('ok', true,
    'data', jsonb_build_object('type', 'FeatureCollection', 'features', v_feats),
    'totals', v_totals, 'hidden', v_hidden, 'k', v_k,
    'delivery_orders', v_delivery, 'frequent_min', v_min, 'program_on', v_program,
    'sample', jsonb_build_object('orders', v_totals->'orders', 'days', v_to - v_from + 1));
end $$;
revoke all on function public.mkt_sales_by_zone(text, text, jsonb) from public, anon;
grant execute on function public.mkt_sales_by_zone(text, text, jsonb) to authenticated;
comment on function public.mkt_sales_by_zone(text, text, jsonb) is
  'H20 + mapa por sectores (2026-10-15): GeoJSON de los sectores con sus cifras y los filtros de Marketing (sin persona ni sector). Regla k sobre personas: un sector muestra cifras con k pedidos de k clientes distintos; totals solo de esos sectores; delivery_orders (domicilios con o sin ubicación) y, con el programa encendido, los clientes del programa (consentimiento vigente, H19) frecuentes frente a ocasionales, cada grupo en 0 o en k o más. Nunca puntos ni datos de una persona. Solo el administrador.';

-- ---------------------------------------------------------------------
-- 2) La comparativa por sector: la misma regla k sobre personas
-- ---------------------------------------------------------------------
create or replace function public.mkt_zone_stats(p_from text, p_to text)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_err       text;
  v_from      date;
  v_to        date;
  v_k         int := greatest(coalesce(public.try_int((select value #>> '{}' from public.app_settings where key = 'mkt_k_min')), 3), 3);
  v_refreshed jsonb := (select value from public.app_settings where key = 'zone_stats_refreshed_at');
  v_until     timestamptz;
  v_data      jsonb;
  v_hidden    int;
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
  -- Las personas se cuentan sobre los pedidos que la vista tenía al
  -- refrescarse: uno de hoy no suma personas a cifras que todavía no lo
  -- incluyen. La fecha se valida antes de castear.
  if jsonb_typeof(v_refreshed) = 'string'
     and (v_refreshed #>> '{}') ~ '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}' then
    v_until := (v_refreshed #>> '{}')::timestamptz;
  end if;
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
     group by z.id, z.name),
  persons as (
    -- Solo el umbral: ni la clave ni el número salen de la función.
    select od.zone_id,
           count(distinct coalesce('p:' || o.customer_id::text, 'm:' || o.loyalty_member_id::text,
                                   't:' || public.digits_only(o.customer_phone), 'o:' || o.id::text))::int as n
      from public.order_delivery od
      join public.orders o on o.id = od.order_id
     where od.tenant_id = public.current_tenant_id()
       and od.zone_id is not null and o.status <> 'cancelada'
       and o.created_at >= (v_from::timestamp at time zone 'America/Guayaquil')
       and o.created_at < ((v_to + 1)::timestamp at time zone 'America/Guayaquil')
       and (v_until is null or o.created_at <= v_until)
     group by od.zone_id),
  sk as (
    select s.*, s.orders >= v_k and coalesce(p.n, 0) >= v_k as shown
      from s left join persons p on p.zone_id = s.id)
  select coalesce(jsonb_agg(jsonb_build_object('zone_id', sk.id, 'name', sk.name, 'orders', sk.orders,
           'revenue', sk.revenue, 'avg_ticket', sk.avg_ticket, 'delivery_minutes', sk.delivery_minutes,
           'driver_cost', sk.driver_cost, 'delivery_fee', sk.delivery_fee, 'days', sk.days)
           order by sk.revenue desc, sk.name) filter (where sk.shown), '[]'::jsonb),
         (count(*) filter (where not sk.shown))::int
    into v_data, v_hidden
    from sk;
  return jsonb_build_object('ok', true, 'data', v_data, 'hidden', v_hidden, 'k', v_k,
    'refreshed_at', v_refreshed,
    'sample', jsonb_build_object('days', v_to - v_from + 1));
end $$;
revoke all on function public.mkt_zone_stats(text, text) from public, anon;
grant execute on function public.mkt_zone_stats(text, text) to authenticated;
comment on function public.mkt_zone_stats(text, text) is
  'H20 + mapa por sectores (2026-10-15): la comparativa por sector desde zone_daily_stats. Un sector sale con k pedidos de k clientes distintos (contados en vivo sobre los pedidos que la vista tenía al refrescarse); nunca datos de una persona. Solo el administrador.';

-- ---------------------------------------------------------------------
-- 3) El Explorador: regla k sobre personas con el sector, y persona y
--    sector no se cruzan. El cuerpo es el vigente (H20) con esos dos
--    cambios.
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
  -- H20: un sector con menos de k pedidos de k clientes no se muestra (mkt_k_min).
  v_k         int := greatest(coalesce(public.try_int((select value #>> '{}' from public.app_settings
                                                         where key = 'mkt_k_min')), 3), 3);
  v_by_zone   boolean := 'zone' = any (p_dimensions) or f->>'zone' is not null;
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
  -- Mapa por sectores (docs/31): el sector de una persona con nombre es dónde
  -- vive; persona y sector no se cruzan, ni como dimensión ni como filtro.
  if ('person' = any (p_dimensions) or f->>'person' is not null) and v_by_zone then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Persona y sector no se cruzan: mostraría dónde vive alguien.');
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
  -- person_key solo cuenta personas distintas para la regla k del sector.
  v_sql :=
    'with b as (
       select mo.order_id, mo.weekday, mo.hour, mo.order_type, mo.channel,
              (o.created_at at time zone ''America/Guayaquil'')::date as day,
              coalesce(m.name, oi.name) as item_name,
              m.category::text as category,
              oi.quantity, oi.subtotal,
              po.person_label as person,
              z.name as zone,
              coalesce(''p:'' || o.customer_id::text, ''m:'' || o.loyalty_member_id::text,
                       ''t:'' || public.digits_only(o.customer_phone), ''o:'' || mo.order_id::text) as person_key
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
     || case when v_by_zone
             then ' having count(distinct b.order_id) >= $6 and count(distinct b.person_key) >= $6'
             else '' end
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

-- ---------------------------------------------------------------------
-- 4) Ubicaciones para los domicilios de la semilla de demostración
-- ---------------------------------------------------------------------
create or replace function public.demo_set_delivery_locations(p_rows jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  -- La marca de la semilla (DEMO_CLIENT_REF_PREFIX de lib/demo/plan.ts).
  c_demo_min constant uuid := 'de300000-d3a0-4000-8000-000000000000';
  c_demo_max constant uuid := 'de300000-d3a0-4000-8000-ffffffffffff';
  c_max_rows constant int := 500;
  c_decimals constant int := 4;
  v_days     int;
  v_row      jsonb;
  v_id       uuid;
  v_lat      numeric;
  v_lng      numeric;
  v_order    record;
  v_info     jsonb;
  v_clear    boolean;
  v_n        int;
  v_inserted int := 0;
  v_skipped  int := 0;
  v_rejected int := 0;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador carga ubicaciones de demostración.');
  end if;
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Las ubicaciones llegan como una lista.');
  end if;
  if jsonb_array_length(p_rows) > c_max_rows then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Como máximo 500 ubicaciones por llamada.');
  end if;
  v_days := coalesce((select public.try_int(value #>> '{}') from public.app_settings
                       where key = 'contact_retention_days'), 90);
  for v_row in select e.value from jsonb_array_elements(p_rows) as e(value) loop
    -- Se valida cada fila antes de castear: lo que no se lee, se rechaza.
    v_id := null; v_lat := null; v_lng := null;
    if jsonb_typeof(v_row) = 'object' then
      v_id  := public.try_uuid(v_row->>'order_id');
      v_lat := round(public.try_numeric(v_row->>'lat'), c_decimals);
      v_lng := round(public.try_numeric(v_row->>'lng'), c_decimals);
    end if;
    if v_id is null or v_lat is null or v_lng is null then
      v_rejected := v_rejected + 1;
      continue;
    end if;
    -- Solo un domicilio de la semilla, hecho como invitado y todavía sin
    -- ubicación (una fila del despacho de H17 sin sector cuenta como sin).
    select o.id, o.created_at, o.anonymized_at into v_order
      from public.orders o
     where o.id = v_id
       and o.client_ref between c_demo_min and c_demo_max
       and o.order_type = 'domicilio'
       and o.customer_id is null
       and not exists (select 1 from public.order_delivery d
                        where d.order_id = o.id and (d.zone_id is not null or d.lat is not null));
    if not found then
      v_skipped := v_skipped + 1;
      continue;
    end if;
    v_info := public.delivery_location_info(v_lat, v_lng);
    if not coalesce((v_info->>'ok')::boolean, false) then
      v_rejected := v_rejected + 1;
      continue;
    end if;
    -- Como la conservación (H15a): anonimizado o más viejo que el plazo de
    -- contacto, solo sector y celda.
    v_clear := v_order.anonymized_at is not null
               or v_order.created_at < now() - make_interval(days => v_days);
    insert into public.order_delivery (order_id, lat, lng, source, zone_id, cell_id, distance_km, coords_cleared_at)
    values (v_id,
            case when v_clear then null else v_lat end,
            case when v_clear then null else v_lng end,
            'pin',
            (v_info->>'zone_id')::uuid,
            v_info->>'cell_id',
            (v_info->>'distance_km')::numeric,
            case when v_clear then now() end)
    on conflict (order_id) do update
       set lat = excluded.lat, lng = excluded.lng, source = excluded.source,
           zone_id = excluded.zone_id, cell_id = excluded.cell_id,
           distance_km = excluded.distance_km, coords_cleared_at = excluded.coords_cleared_at
     where order_delivery.zone_id is null and order_delivery.lat is null;
    get diagnostics v_n = row_count;
    if v_n > 0 then
      v_inserted := v_inserted + 1;
    else
      v_skipped := v_skipped + 1;
    end if;
  end loop;
  return jsonb_build_object('ok', true, 'inserted', v_inserted, 'skipped', v_skipped,
    'rejected', v_rejected);
end $$;
revoke all on function public.demo_set_delivery_locations(jsonb) from public, anon;
grant execute on function public.demo_set_delivery_locations(jsonb) to authenticated;
comment on function public.demo_set_delivery_locations(jsonb) is
  'Mapa por sectores (2026-10-15): pone la ubicación de demostración (lat, lng, sector y celda con delivery_location_info) a los domicilios de la semilla R37 que no la tienen. Solo el administrador y solo pedidos con la client_ref de la semilla, de invitado y a domicilio. La llama scripts/demo-ubicaciones.mjs.';

create or replace function public.demo_clear_delivery_locations(p_order_ids uuid[] default null)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_demo_min constant uuid := 'de300000-d3a0-4000-8000-000000000000';
  c_demo_max constant uuid := 'de300000-d3a0-4000-8000-ffffffffffff';
  c_max_ids  constant int := 5000;
  v_deleted  int;
  v_cleared  int;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador quita ubicaciones de demostración.');
  end if;
  -- Siempre por id (regla B13): el script manda los que reconoce como de
  -- demostración con las mismas reglas que al ponerlas.
  if p_order_ids is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Indica los pedidos de demostración a los que se les quita la ubicación.');
  end if;
  if coalesce(array_length(p_order_ids, 1), 0) > c_max_ids then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Como máximo 5000 pedidos por llamada.');
  end if;
  -- Sin despacho (H17), la fila es solo la ubicación: se borra.
  delete from public.order_delivery d
   using public.orders o
   where o.id = d.order_id
     and d.order_id = any (p_order_ids)
     and o.client_ref between c_demo_min and c_demo_max
     and o.order_type = 'domicilio' and o.customer_id is null
     and d.driver_id is null and d.dispatched_at is null and d.delivered_at is null
     and d.driver_cost is null and d.driver_paid_at is null;
  get diagnostics v_deleted = row_count;
  -- Con despacho, la fila se queda y pierde solo la ubicación.
  update public.order_delivery d
     set lat = null, lng = null, source = null, accuracy_m = null, zone_id = null,
         cell_id = null, distance_km = null, coords_cleared_at = null
    from public.orders o
   where o.id = d.order_id
     and d.order_id = any (p_order_ids)
     and o.client_ref between c_demo_min and c_demo_max
     and o.order_type = 'domicilio' and o.customer_id is null
     and (d.zone_id is not null or d.lat is not null or d.cell_id is not null);
  get diagnostics v_cleared = row_count;
  return jsonb_build_object('ok', true, 'deleted', v_deleted, 'cleared', v_cleared);
end $$;
revoke all on function public.demo_clear_delivery_locations(uuid[]) from public, anon;
grant execute on function public.demo_clear_delivery_locations(uuid[]) to authenticated;
comment on function public.demo_clear_delivery_locations(uuid[]) is
  'Mapa por sectores (2026-10-15): quita la ubicación de los domicilios de la semilla R37 dados por id (la lista es obligatoria). Solo el administrador y solo pedidos con la client_ref de la semilla, de invitado y a domicilio. La llama scripts/demo-ubicaciones.mjs --deshacer.';
