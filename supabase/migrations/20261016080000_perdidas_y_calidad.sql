-- =====================================================================
-- P5b · Las pérdidas por plato, motivo y turno, y la calidad por plato
-- =====================================================================
-- Respuesta 6 del dueño (15-oct, docs/39 §5): lo que sale mal tiene que
-- llegar a Finanzas (el costo por día, plato y motivo), a RRHH (los errores
-- por turno, como información y NUNCA como descuento del sueldo) y a
-- Marketing (los platos con más correcciones, solo agregados).
-- - finance_losses: los platos rehechos, las cortesías, los platos quitados
--   con devolución y la merma de los pedidos anulados, por tipo, plato,
--   motivo y turno (Finanzas → Pérdidas).
-- - mkt_dish_quality: cuántas veces se rehízo o se quitó cada plato
--   (Marketing → Platos).
-- - order_items_sold: las líneas vendidas (sin cortesías ni platos
--   quitados); Marketing las usa para no contarlos como venta (pendiente de
--   P5, docs/03).
-- Idempotente.
-- =====================================================================

create or replace view public.order_items_sold with (security_invoker = true) as
  select * from public.order_items where line_kind = 'normal';
revoke all on public.order_items_sold from public, anon, authenticated;
comment on view public.order_items_sold is
  'P5b: las líneas vendidas de un pedido (sin cortesías ni platos quitados). La usan las funciones de Marketing.';

-- ---------------------------------------------------------------------
-- 1) Finanzas → Pérdidas
-- ---------------------------------------------------------------------
create or replace function public.finance_losses(p_from date, p_to date)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_max_days constant int := 400;
  -- Los turnos para RRHH, por la hora de Quito: mañana, tarde y noche.
  c_morning  constant int := 6;
  c_evening  constant int := 18;
  c_noon     constant int := 12;
  v_guard    jsonb := public.finance_guard();
  v_tf       timestamptz;
  v_tt       timestamptz;
  v_tenant   uuid := public.current_tenant_id();
  v_kinds    jsonb;
  v_dishes   jsonb;
  v_reasons  jsonb;
  v_shifts   jsonb;
  v_voids    jsonb;
begin
  if v_guard is not null then return v_guard; end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from + 1 > c_max_days then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El rango de fechas no es válido (máximo 400 días).');
  end if;
  v_tf := p_from::timestamp at time zone 'America/Guayaquil';
  v_tt := (p_to + 1)::timestamp at time zone 'America/Guayaquil';

  with adj as (
    select a.kind, a.reason_code, a.quantity, a.cost, a.amount,
           public.try_uuid(a.item_snapshot->>'menu_item_id') as menu_item_id,
           coalesce(nullif(a.item_snapshot->>'name', ''), '—') as name,
           extract(hour from a.created_at at time zone 'America/Guayaquil')::int as hour
      from public.order_adjustments a
     where a.tenant_id = v_tenant and a.created_at >= v_tf and a.created_at < v_tt
  ),
  kinds as (
    select kind, count(*) as n, sum(quantity) as units, round(sum(cost), 2) as cost,
           round(sum(amount), 2) as refunded
      from adj group by kind
  ),
  dishes as (
    select menu_item_id, min(name) as name,
           coalesce(sum(quantity) filter (where kind = 'remake'), 0) as remakes,
           coalesce(sum(quantity) filter (where kind = 'courtesy'), 0) as courtesies,
           coalesce(sum(quantity) filter (where kind = 'removal'), 0) as removals,
           round(coalesce(sum(cost), 0), 2) as cost,
           round(coalesce(sum(amount), 0), 2) as refunded
      from adj group by menu_item_id
  ),
  reasons as (
    select kind, reason_code, count(*) as n, round(sum(cost), 2) as cost,
           round(sum(amount), 2) as refunded
      from adj group by kind, reason_code
  ),
  -- RRHH: los errores (platos rehechos y quitados) por turno; las cortesías
  -- no son errores.
  shifts as (
    select case when hour >= c_morning and hour < c_noon then 'morning'
                when hour >= c_noon and hour < c_evening then 'afternoon'
                else 'night' end as shift,
           case when hour >= c_morning and hour < c_noon then 1
                when hour >= c_noon and hour < c_evening then 2
                else 3 end as ord,
           count(*) as n, sum(quantity) as units, round(sum(cost + amount), 2) as cost
      from adj where kind in ('remake', 'removal')
     group by 1, 2
  )
  select
    (select coalesce(jsonb_object_agg(k.kind, jsonb_build_object(
              'count', k.n, 'units', k.units, 'cost', k.cost, 'refunded', k.refunded)), '{}'::jsonb)
       from kinds k),
    (select coalesce(jsonb_agg(jsonb_build_object(
              'menu_item_id', d.menu_item_id, 'name', d.name,
              'remakes', d.remakes, 'courtesies', d.courtesies, 'removals', d.removals,
              'cost', d.cost, 'refunded', d.refunded)
              order by d.cost + d.refunded desc, d.name), '[]'::jsonb)
       from dishes d),
    (select coalesce(jsonb_agg(jsonb_build_object(
              'kind', r.kind, 'reason_code', r.reason_code, 'count', r.n,
              'cost', r.cost, 'refunded', r.refunded)
              order by r.kind, r.n desc, r.reason_code), '[]'::jsonb)
       from reasons r),
    (select coalesce(jsonb_agg(jsonb_build_object(
              'shift', s.shift, 'errors', s.n, 'units', s.units, 'cost', s.cost)
              order by s.ord), '[]'::jsonb)
       from shifts s)
    into v_kinds, v_dishes, v_reasons, v_shifts;

  -- La merma de los pedidos anulados (P4), por motivo.
  select coalesce(jsonb_agg(jsonb_build_object('reason_code', v.reason_code, 'orders', v.orders, 'cost', v.cost)
           order by v.cost desc), '[]'::jsonb)
    into v_voids
    from (select o.cancel_reason_code as reason_code, count(distinct o.id) as orders,
                 round(-sum(m.total_cost), 2) as cost
            from public.inventory_movements m
            join public.orders o on o.id = m.order_id
           where m.tenant_id = v_tenant and m.kind = 'merma' and m.at >= v_tf and m.at < v_tt
             and o.status = 'cancelada' and o.cancel_kind = 'void'
           group by o.cancel_reason_code) v;

  return jsonb_build_object('ok', true, 'from', p_from, 'to', p_to,
    'kinds', v_kinds, 'dishes', v_dishes, 'reasons', v_reasons, 'shifts', v_shifts, 'voids', v_voids);
end $$;
revoke all on function public.finance_losses(date, date) from public, anon;
grant execute on function public.finance_losses(date, date) to authenticated;
comment on function public.finance_losses(date, date) is
  'P5b: las pérdidas del rango (platos rehechos, cortesías, platos quitados con devolución y la merma de los pedidos anulados) por tipo, plato, motivo y turno; dueño o finance.view.';

-- ---------------------------------------------------------------------
-- 2) Marketing → Platos: la calidad por plato
-- ---------------------------------------------------------------------
create or replace function public.mkt_dish_quality(p_from text, p_to text, p_filters jsonb default '{}'::jsonb)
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
  -- Solo agregados: cuántas veces se rehízo o se quitó cada plato (respuesta
  -- 6 del dueño), sin pedidos ni personas.
  select coalesce(jsonb_agg(jsonb_build_object(
           'menu_item_id', q.menu_item_id, 'name', q.name,
           'remakes', q.remakes, 'removals', q.removals)
           order by q.remakes + q.removals desc, q.name), '[]'::jsonb)
    into v_data
    from (select public.try_uuid(a.item_snapshot->>'menu_item_id') as menu_item_id,
                 min(coalesce(m.name, a.item_snapshot->>'name')) as name,
                 coalesce(sum(a.quantity) filter (where a.kind = 'remake'), 0)::int as remakes,
                 coalesce(sum(a.quantity) filter (where a.kind = 'removal'), 0)::int as removals
            from public.order_adjustments a
            left join public.menu_items m on m.id = public.try_uuid(a.item_snapshot->>'menu_item_id')
           where a.tenant_id = public.current_tenant_id()
             and a.kind in ('remake', 'removal')
             and a.created_at >= (v_from::timestamp at time zone 'America/Guayaquil')
             and a.created_at < ((v_to + 1)::timestamp at time zone 'America/Guayaquil')
             and (f->>'category' is null or m.category::text = f->>'category')
             and (f->>'menu_item_id' is null
                  or public.try_uuid(a.item_snapshot->>'menu_item_id') = public.try_uuid(f->>'menu_item_id'))
           group by 1) q;
  return jsonb_build_object('ok', true, 'data', v_data,
    'sample', jsonb_build_object('days', v_to - v_from + 1));
end $$;
revoke all on function public.mkt_dish_quality(text, text, jsonb) from public, anon;
grant execute on function public.mkt_dish_quality(text, text, jsonb) to authenticated;
comment on function public.mkt_dish_quality(text, text, jsonb) is
  'P5b: cuántas veces se rehízo o se quitó cada plato en el rango, solo agregados; solo admin; {ok,data,sample}.';

-- ---------------------------------------------------------------------
-- 3) Marketing cuenta solo lo vendido (sin cortesías ni platos quitados)
-- ---------------------------------------------------------------------
create or replace function public.mkt_customer_insights(p_from text, p_to text, p_filters jsonb default '{}'::jsonb)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_max       constant int := 100;
  c_top_items constant int := 3;
  c_month     constant numeric := 30;
  f         jsonb := coalesce(p_filters, '{}'::jsonb);
  v_guard   jsonb := public.mkt_people_guard(p_from, p_to, f);
  v_from    date;
  v_to      date;
  v_min     int := public.mkt_frequent_min();
  v_data    jsonb;
  v_orders  int;
  v_persons int;
begin
  if v_guard is not null then return v_guard; end if;
  v_from := p_from::date;
  v_to := p_to::date;
  with po as (
    select x.* from public.mkt_person_orders(v_from, v_to, f) x
     where (f->>'menu_item_id' is null and f->>'category' is null)
        or exists (select 1 from public.order_items_sold oi
                     left join public.menu_items m on m.id = oi.menu_item_id
                    where oi.order_id = x.order_id
                      and (f->>'menu_item_id' is null or oi.menu_item_id = public.try_uuid(f->>'menu_item_id'))
                      and (f->>'category' is null or m.category::text = f->>'category'))),
  per as (
    select person_key, min(person_name) as name, min(person_kind) as kind, min(person_tag) as tag,
           count(*)::int as orders, sum(total) as revenue, max(created_local) as last_at, min(created_local) as first_at
      from po group by person_key),
  wd as (
    select person_key, weekday, count(*)::int as n,
           row_number() over (partition by person_key order by count(*) desc, weekday) as rn
      from po group by person_key, weekday),
  hr as (
    select person_key, hour, count(*)::int as n,
           row_number() over (partition by person_key order by count(*) desc, hour) as rn
      from po group by person_key, hour),
  it as (
    select po.person_key, coalesce(m.name, oi.name) as item, sum(oi.quantity)::int as units,
           row_number() over (partition by po.person_key
                              order by sum(oi.quantity) desc, coalesce(m.name, oi.name)) as rn
      from po
      join public.order_items_sold oi on oi.order_id = po.order_id
      left join public.menu_items m on m.id = oi.menu_item_id
     group by po.person_key, coalesce(m.name, oi.name)),
  ranked as (
    select per.*, row_number() over (order by per.orders desc, per.revenue desc, per.name) as rn from per)
  select coalesce(jsonb_agg(jsonb_build_object(
           'person', r.person_key, 'name', r.name, 'kind', r.kind, 'tag', r.tag,
           'orders', r.orders, 'revenue', round(r.revenue, 2), 'avg_ticket', round(r.revenue / r.orders, 2),
           'first_order', r.first_at::date, 'last_order', r.last_at::date,
           'per_month', round(r.orders * c_month / (v_to - v_from + 1), 2),
           'frequent', r.orders >= v_min,
           'weekday', (select wd.weekday from wd where wd.person_key = r.person_key and wd.rn = 1),
           'weekday_share', (select round(wd.n * 100.0 / r.orders) from wd
                              where wd.person_key = r.person_key and wd.rn = 1),
           'hour', (select hr.hour from hr where hr.person_key = r.person_key and hr.rn = 1),
           'top_items', (select coalesce(jsonb_agg(jsonb_build_object('item', it.item, 'units', it.units)
                                                   order by it.rn), '[]'::jsonb)
                           from it where it.person_key = r.person_key and it.rn <= c_top_items))
         order by r.rn), '[]'::jsonb),
         (select count(*) from po), (select count(*) from per)
    into v_data, v_orders, v_persons
    from ranked r
   where r.rn <= c_max;
  return jsonb_build_object('ok', true, 'data', v_data,
    'sample', jsonb_build_object('orders', v_orders, 'persons', v_persons, 'days', v_to - v_from + 1),
    'frequent_min', v_min, 'truncated', v_persons > c_max);
end $$;
revoke all on function public.mkt_customer_insights(text, text, jsonb) from public, anon;
grant execute on function public.mkt_customer_insights(text, text, jsonb) to authenticated;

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
       join public.order_items_sold oi on oi.order_id = mo.order_id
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
    join public.order_items_sold a on a.order_id = mo.order_id
    join public.order_items_sold b on b.order_id = mo.order_id and a.menu_item_id < b.menu_item_id
    where a.menu_item_id is not null and b.menu_item_id is not null
    group by a.menu_item_id, b.menu_item_id
    order by n desc
    limit 20
  ) t;

  return jsonb_build_object('ok', true, 'data', v_data);
end $$;
revoke all on function public.mkt_item_affinity(text, text, jsonb) from public, anon;
grant execute on function public.mkt_item_affinity(text, text, jsonb) to authenticated;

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
    join public.order_items_sold oi on oi.order_id = mo.order_id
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
        or exists (select 1 from public.order_items_sold oi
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
      from mo join public.order_items_sold oi on oi.order_id = mo.order_id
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
    join public.order_items_sold oi on oi.order_id = mo.order_id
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

create or replace function public.mkt_top_customers_by_item(p_from text, p_to text, p_filters jsonb default '{}'::jsonb)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_items  constant int := 10;
  c_buyers constant int := 3;
  f        jsonb := coalesce(p_filters, '{}'::jsonb);
  v_guard  jsonb := public.mkt_people_guard(p_from, p_to, f);
  v_from   date;
  v_to     date;
  v_data   jsonb;
  v_orders int;
begin
  if v_guard is not null then return v_guard; end if;
  v_from := p_from::date;
  v_to := p_to::date;
  with po as (select x.* from public.mkt_person_orders(v_from, v_to, f) x),
  lines as (
    select po.person_key, min(po.person_name) as name, min(po.person_kind) as kind, min(po.person_tag) as tag,
           coalesce(m.id::text, oi.name) as item_key, min(coalesce(m.name, oi.name)) as item,
           min(oi.menu_item_id::text) as menu_item_id,
           sum(oi.quantity)::int as units, count(distinct po.order_id)::int as orders
      from po
      join public.order_items_sold oi on oi.order_id = po.order_id
      left join public.menu_items m on m.id = oi.menu_item_id
     where (f->>'menu_item_id' is null or oi.menu_item_id = public.try_uuid(f->>'menu_item_id'))
       and (f->>'category' is null or m.category::text = f->>'category')
     group by po.person_key, coalesce(m.id::text, oi.name)),
  items as (
    select item_key, min(item) as item, min(menu_item_id) as menu_item_id, sum(units)::int as units,
           count(*)::int as buyers, row_number() over (order by sum(units) desc, min(item)) as rn
      from lines group by item_key),
  ranked as (
    select l.*, row_number() over (partition by l.item_key order by l.units desc, l.orders desc, l.name) as rn
      from lines l)
  select coalesce(jsonb_agg(jsonb_build_object(
           'menu_item_id', i.menu_item_id, 'item', i.item, 'units', i.units, 'buyers', i.buyers,
           'top', (select coalesce(jsonb_agg(jsonb_build_object('person', r.person_key, 'name', r.name,
                                                               'kind', r.kind, 'tag', r.tag, 'units', r.units,
                                                               'orders', r.orders) order by r.rn), '[]'::jsonb)
                     from ranked r where r.item_key = i.item_key and r.rn <= c_buyers))
         order by i.rn), '[]'::jsonb), (select count(*) from po)
    into v_data, v_orders
    from items i
   where i.rn <= c_items;
  return jsonb_build_object('ok', true, 'data', v_data,
    'sample', jsonb_build_object('orders', v_orders, 'days', v_to - v_from + 1));
end $$;
revoke all on function public.mkt_top_customers_by_item(text, text, jsonb) from public, anon;
grant execute on function public.mkt_top_customers_by_item(text, text, jsonb) to authenticated;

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
    join public.order_items_sold oi on oi.order_id = mo.order_id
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
