-- =====================================================================
-- H19 · Marketing II: clientes frecuentes (R7 análisis, R9 por persona,
-- R10 dimensión «persona»; docs/21 H19, docs/16 §clientes).
--
--   · mkt_person_orders: los pedidos del rango de quienes tienen vigente el
--     consentimiento cliente_frecuente (cuenta web o miembro del local),
--     solo los posteriores a su granted_at (sin perfilamiento hacia atrás;
--     la ventana de DR23 la aplica unlink_old_loyalty). Interna.
--   · mkt_customer_insights, mkt_top_customers_by_item y
--     mkt_customer_weekday_regularity: el análisis por persona, solo para el
--     administrador y con module_clientes encendido; devuelven
--     {ok, data, sample} como las mkt_* de H11.
--   · mkt_frequent_min_orders (Configuración → Marketing): cuántos pedidos
--     en el rango hacen «frecuente» a alguien.
--   · el filtro «person» (mkt_filters_error) y la dimensión «person» del
--     Explorador (mkt_explore), solo con consentimiento y módulo encendido.
-- Nada lee billing_*; el CSV del panel no lleva la cédula (solo el nombre).
-- Idempotente y no destructiva.
-- =====================================================================
insert into public.app_settings (key, value) values ('mkt_frequent_min_orders', '3'::jsonb)
  on conflict (key) do nothing;

-- ---------------------------------------------------------------------
-- 1) Los pedidos con persona: solo con consentimiento vigente y después de
--    darlo. Una persona es «p:<cuenta web>» o «m:<miembro del local>».
-- ---------------------------------------------------------------------
create or replace function public.mkt_person_orders(p_from date, p_to date, p_filters jsonb)
returns table (
  order_id      uuid,
  person_key    text,
  person_name   text,
  person_kind   text,
  person_tag    text,
  person_label  text,
  created_local timestamp,
  weekday       int,
  hour          int,
  total         numeric
)
language sql stable security definer
set search_path = public
as $$
  with consents as (
    select c.profile_id, c.member_id, c.granted_at
      from public.customer_consents c
     where c.tenant_id = public.current_tenant_id()
       and c.purpose = 'cliente_frecuente' and c.withdrawn_at is null),
  base as (
    select mo.order_id, mo.weekday, mo.hour, mo.total, o.created_at, o.customer_id, o.loyalty_member_id,
           case when o.customer_id is not null then 'p:' || o.customer_id
                else 'm:' || o.loyalty_member_id end as person_key,
           coalesce(case when o.customer_id is not null then nullif(btrim(pr.full_name), '') else lm.name end, '—')
             as person_name,
           case when o.customer_id is not null then 'web' else 'local' end as person_kind,
           case when o.customer_id is null then lm.cedula_last3 end as person_tag
      from public.mkt_orders(p_from, p_to, p_filters) mo
      join public.orders o on o.id = mo.order_id
      left join public.profiles pr on pr.id = o.customer_id
      left join public.loyalty_members lm on lm.id = o.loyalty_member_id and lm.withdrawn_at is null
      join consents c
        on (o.customer_id is not null and c.profile_id = o.customer_id)
        or (o.customer_id is null and o.loyalty_member_id is not null and c.member_id = o.loyalty_member_id)
     where o.created_at > c.granted_at)
  select b.order_id, b.person_key, b.person_name, b.person_kind, b.person_tag,
         b.person_name || case when b.person_tag is not null then ' (…' || b.person_tag || ')' else '' end,
         (b.created_at at time zone 'America/Guayaquil'), b.weekday, b.hour, b.total
    from base b
   where p_filters->>'person' is null or p_filters->>'person' = b.person_key;
$$;
revoke all on function public.mkt_person_orders(date, date, jsonb) from public, anon, authenticated;

-- Las guardas de H19: administrador, filtros válidos y el programa encendido.
create or replace function public.mkt_people_guard(p_from text, p_to text, p_filters jsonb)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare v_err text;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador puede ver marketing.');
  end if;
  v_err := public.mkt_filters_error(p_from, p_to, coalesce(p_filters, '{}'::jsonb));
  if v_err is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', v_err);
  end if;
  if not public.is_module_enabled('module_clientes') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'El programa de clientes frecuentes está apagado (Configuración → Módulos).');
  end if;
  return null;
end $$;
revoke all on function public.mkt_people_guard(text, text, jsonb) from public, anon, authenticated;

-- El umbral de «frecuente» (Configuración → Marketing), nunca menor que 2.
create or replace function public.mkt_frequent_min()
returns int
language sql stable security definer
set search_path = public
as $$
  select greatest(coalesce(public.try_int((select value #>> '{}' from public.app_settings
                                             where key = 'mkt_frequent_min_orders')), 3), 2);
$$;
revoke all on function public.mkt_frequent_min() from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 2) Quién pide qué, cada cuánto y qué día: por persona, con su ticket, su
--    frecuencia por mes, su día y hora preferidos y sus platos (hasta 100
--    personas, de más a menos pedidos). Con un plato o una categoría en los
--    filtros, solo los pedidos que los traen.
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
        or exists (select 1 from public.order_items oi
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
      join public.order_items oi on oi.order_id = po.order_id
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

-- ---------------------------------------------------------------------
-- 3) Los clientes que más compran cada plato: los diez platos más pedidos
--    (o el plato o la categoría de los filtros) con sus tres compradores.
-- ---------------------------------------------------------------------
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
      join public.order_items oi on oi.order_id = po.order_id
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

-- ---------------------------------------------------------------------
-- 4) «Viene casi todos los viernes»: por persona, su día de la semana
--    preferido, qué parte de sus pedidos cae ahí y en cuántas semanas del
--    rango vino. Regular = frecuente y con el 60 % o más en ese día.
-- ---------------------------------------------------------------------
create or replace function public.mkt_customer_weekday_regularity(p_from text, p_to text, p_filters jsonb default '{}'::jsonb)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_max   constant int := 100;
  c_share constant numeric := 60;
  c_week  constant numeric := 7;
  f       jsonb := coalesce(p_filters, '{}'::jsonb);
  v_guard jsonb := public.mkt_people_guard(p_from, p_to, f);
  v_from  date;
  v_to    date;
  v_min   int := public.mkt_frequent_min();
  v_data  jsonb;
  v_orders int;
begin
  if v_guard is not null then return v_guard; end if;
  v_from := p_from::date;
  v_to := p_to::date;
  with po as (select x.* from public.mkt_person_orders(v_from, v_to, f) x),
  per as (
    select person_key, min(person_name) as name, min(person_kind) as kind, min(person_tag) as tag,
           count(*)::int as orders, count(distinct date_trunc('week', created_local))::int as weeks_present
      from po group by person_key),
  wd as (
    select person_key, weekday, count(*)::int as n,
           row_number() over (partition by person_key order by count(*) desc, weekday) as rn
      from po group by person_key, weekday),
  ranked as (
    select per.*, wd.weekday, wd.n, round(wd.n * 100.0 / per.orders) as share,
           (per.orders >= v_min and wd.n * 100.0 / per.orders >= c_share) as regular,
           row_number() over (order by (per.orders >= v_min and wd.n * 100.0 / per.orders >= c_share) desc,
                                       per.orders desc, per.name) as rn
      from per join wd on wd.person_key = per.person_key and wd.rn = 1)
  select coalesce(jsonb_agg(jsonb_build_object(
           'person', r.person_key, 'name', r.name, 'kind', r.kind, 'tag', r.tag, 'orders', r.orders,
           'weekday', r.weekday, 'share', r.share, 'weeks_present', r.weeks_present,
           'weeks_total', ceil((v_to - v_from + 1) / c_week)::int, 'regular', r.regular)
         order by r.rn), '[]'::jsonb), (select count(*) from po)
    into v_data, v_orders
    from ranked r
   where r.rn <= c_max;
  return jsonb_build_object('ok', true, 'data', v_data,
    'sample', jsonb_build_object('orders', v_orders, 'days', v_to - v_from + 1), 'frequent_min', v_min);
end $$;
revoke all on function public.mkt_customer_weekday_regularity(text, text, jsonb) from public, anon;
grant execute on function public.mkt_customer_weekday_regularity(text, text, jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 5) Lo redefinido de H11/H12: el filtro «person», la dimensión «person»
--    del Explorador (solo con consentimiento y el módulo encendido) y el
--    umbral de cliente frecuente en validate_app_setting. El cuerpo es el
--    vigente; solo cambian las líneas marcadas H19.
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
    if k not in ('weekday', 'hour_from', 'hour_to', 'order_type', 'channel', 'category', 'menu_item_id', 'person') then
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
    if d is null or d not in ('day', 'week', 'month', 'weekday', 'hour', 'item', 'category', 'order_type', 'channel', 'person') then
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
              po.person_label as person
       from public.mkt_orders($1, $2, $3) mo
       join public.orders o on o.id = mo.order_id
       join public.order_items oi on oi.order_id = mo.order_id
       left join public.menu_items m on m.id = oi.menu_item_id
       left join public.mkt_person_orders($1, $2, $3) po on po.order_id = mo.order_id
       where ($3->>''category'' is null or m.category::text = $3->>''category'')
         and ($3->>''menu_item_id'' is null or oi.menu_item_id = public.try_uuid($3->>''menu_item_id''))
         and ($4 is false or po.person_key is not null)
     )
     select ' || v_select || ' from b group by ' || v_group
     || ' order by ' || v_order || ' limit ' || (c_max_rows + 1)::text;

  execute 'select coalesce(jsonb_agg(to_jsonb(t)), ''[]''::jsonb) from (' || v_sql || ') t'
    into v_data using v_from, v_to, f, ('person' = any (p_dimensions) or f->>'person' is not null);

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
  elsif p_key = 'loyalty_consent_version' then
    if v ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' and public.try_timestamptz(v) is not null then
      return null;
    end if;
    return 'La versión del consentimiento debe ser una fecha AAAA-MM-DD.';
  elsif p_key = 'loyalty_window_months' then
    if public.try_int(v) between 6 and 36 then return null; end if;
    return 'La ventana del programa va de 6 a 36 meses.';
  elsif p_key = 'mkt_k_min' then
    if public.try_int(v) between 3 and 20 then return null; end if;
    return 'El umbral k (mínimo de personas para mostrar un número) va de 3 a 20.';
  elsif p_key = 'mkt_frequent_min_orders' then
    if public.try_int(v) between 2 and 50 then return null; end if;
    return 'El umbral de cliente frecuente (pedidos en el rango) va de 2 a 50.';
  elsif p_key = 'ai_weekly_budget_usd' then
    if jsonb_typeof(p_value) = 'number' and public.try_numeric(v) between 0 and 50 then return null; end if;
    return 'El tope semanal de la IA va de 0 a 50 dólares.';
  elsif p_key = 'purchase_lead_days' then
    if public.try_int(v) between 1 and 30 then return null; end if;
    return 'El plazo de reposición va de 1 a 30 días.';
  elsif p_key = 'purchase_safety_days' then
    if public.try_int(v) between 0 and 30 then return null; end if;
    return 'El margen de seguridad va de 0 a 30 días.';
  elsif p_key = 'driver_retention_days' then
    if public.try_int(v) between 7 and 365 then return null; end if;
    return 'El plazo de los motorizados desactivados va de 7 a 365 días.';
  elsif p_key = 'delivery_message_template' then
    -- Solo los marcadores conocidos; nada de cédula, alergias ni factura.
    if jsonb_typeof(p_value) = 'string' and char_length(v) between 10 and 500
       and regexp_replace(v, '[{](codigo|direccion|referencia|mapa|monto|pago)[}]', '', 'g') !~ '[{}]' then
      return null;
    end if;
    return 'El mensaje va de 10 a 500 caracteres y solo usa {codigo}, {direccion}, {referencia}, {mapa}, {monto} y {pago}.';
  elsif p_key = 'delivery_fee_tiers' then
    return public.delivery_fee_tiers_error(p_value);
  elsif p_key = 'staff_mfa_required' then
    if p_value is not null and jsonb_typeof(p_value) = 'boolean' then return null; end if;
    return 'staff_mfa_required debe ser true o false.';
  elsif p_key in ('cash_default_float', 'cash_approval_threshold', 'cash_difference_threshold') then
    if jsonb_typeof(p_value) = 'number' and public.try_numeric(v) between 0 and 10000 then return null; end if;
    return 'Los montos de la caja van de 0 a 10 000 dólares.';
  elsif p_key = 'cash_alert_count' then
    if jsonb_typeof(p_value) = 'number' and public.try_int(v) between 1 and 50 then return null; end if;
    return 'La alerta de caja se dispara desde 1 hasta 50 casos.';
  elsif p_key = 'cash_alert_days' then
    if jsonb_typeof(p_value) = 'number' and public.try_int(v) between 1 and 90 then return null; end if;
    return 'La ventana de la alerta de caja va de 1 a 90 días.';
  elsif p_key = 'delivery_fee_beyond' then
    if v in ('whatsapp', 'reject') then return null; end if;
    return 'Fuera del último tramo: «whatsapp» (se acuerda por WhatsApp) o «reject» (no se entrega).';
  end if;
  return 'Clave de configuración desconocida.';
end $$;
