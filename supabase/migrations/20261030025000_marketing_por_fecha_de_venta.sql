-- =====================================================================
-- Marketing → Platos y el lote semanal de la IA cuentan lo vendido por la
-- fecha de venta, como Finanzas, y el lote solo lo vendido (D86; F-341,
-- F-342; pregunta 47 con su recomendación; 30-oct).
--
-- Hasta aquí Marketing (mkt_orders) contaba los pedidos por la hora en que
-- se hicieron (created_at) y Finanzas → Platos (finance_dish_margin, desde
-- F-211) por order_sale_at: una reserva cuenta el día de la reserva. Para el
-- 1 al 28 de octubre el dueño veía 1 115 platos y 7 056,65 en Marketing y
-- 1 105 y 7 055,65 en Finanzas (verificado en su base el 30-oct). Además
-- ai_week_input sumaba order_items entero (cortesías y platos quitados),
-- mientras Marketing y `npm run ai:week` usan order_items_sold.
--
-- Qué cambia:
-- 1) mkt_orders_by_sale (nueva, interna): el cuerpo de mkt_orders con
--    public.order_sale_at(o) en lugar de o.created_at en los dos cortes del
--    rango y en el día y la hora de los filtros (los de la venta).
-- 2) mkt_sales_by_item v3 = v2 (20261016080000) con mkt_orders_by_sale en el
--    ranking y en la muestra (sample.orders).
-- 3) ai_week_input v4 = v3 (20261015060000) con mkt_orders_by_sale y
--    order_items_sold: lo que recibe la IA es lo mismo que Marketing →
--    Platos y que `npm run ai:week`.
--
-- mkt_orders no cambia: «Días y horas» sigue por la hora en que se hizo el
-- pedido (pregunta 47), y también el Explorador, la afinidad, la calidad
-- por plato, los clientes y los sectores. Las firmas y los permisos de cada
-- función, igual.
--
-- Idempotente (create or replace, comment on) y no destructiva: no cambia
-- ni borra ninguna fila.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) mkt_orders_by_sale: los pedidos del rango por su fecha de venta
-- ---------------------------------------------------------------------
create or replace function public.mkt_orders_by_sale(p_from date, p_to date, p_filters jsonb)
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
         extract(dow from l.sale_local)::int,
         extract(hour from l.sale_local)::int,
         o.order_type::text,
         case when o.created_by is not null then 'local' else 'web' end,
         o.total
  from public.orders o
  cross join lateral (select public.order_sale_at(o) as sale_at) s
  cross join lateral (select (s.sale_at at time zone 'America/Guayaquil') as sale_local) l
  where o.status <> 'cancelada'
    and s.sale_at >= (p_from::timestamp at time zone 'America/Guayaquil')
    and s.sale_at <  ((p_to + 1)::timestamp at time zone 'America/Guayaquil')
    and (p_filters->>'weekday' is null
         or extract(dow from l.sale_local)::int = public.try_int(p_filters->>'weekday'))
    and (p_filters->>'hour_from' is null
         or extract(hour from l.sale_local)::int >= public.try_int(p_filters->>'hour_from'))
    and (p_filters->>'hour_to' is null
         or extract(hour from l.sale_local)::int <= public.try_int(p_filters->>'hour_to'))
    and (p_filters->>'order_type' is null or o.order_type::text = p_filters->>'order_type')
    and (p_filters->>'channel' is null
         or (case when o.created_by is not null then 'local' else 'web' end) = p_filters->>'channel');
$$;
revoke all on function public.mkt_orders_by_sale(date, date, jsonb) from public, anon, authenticated;
comment on function public.mkt_orders_by_sale(date, date, jsonb) is
  'D86 (F-342): los pedidos que cuentan como venta en el rango por su fecha de venta (order_sale_at: una reserva, el día de la reserva; lo demás, cuando se hizo), como Finanzas, en hora de Ecuador y con los filtros de pedido (el día y la hora, los de la venta). Interna: la usan mkt_sales_by_item y ai_week_input.';
comment on function public.mkt_orders(date, date, jsonb) is
  'H11: los pedidos que cuentan como venta en el rango por la hora en que se hicieron (created_at), en hora de Ecuador y con los filtros de pedido. D86: la siguen usando Días y horas, el Explorador, la afinidad, la calidad por plato, los clientes y los sectores; Platos y el lote de la IA usan mkt_orders_by_sale. Interna: la llaman las mkt_*.';

-- ---------------------------------------------------------------------
-- 2) mkt_sales_by_item v3: el ranking de Platos por la fecha de venta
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
    from public.mkt_orders_by_sale(v_from, v_to, f) mo
    join public.order_items_sold oi on oi.order_id = mo.order_id
    left join public.menu_items m on m.id = oi.menu_item_id
    where (f->>'category' is null or m.category::text = f->>'category')
      and (f->>'menu_item_id' is null or oi.menu_item_id = public.try_uuid(f->>'menu_item_id'))
    group by oi.menu_item_id
  ) t;

  select count(*) into v_orders from public.mkt_orders_by_sale(v_from, v_to, f);

  return jsonb_build_object('ok', true, 'data', v_data,
    'sample', jsonb_build_object('orders', v_orders, 'days', v_to - v_from + 1));
end $$;
revoke all on function public.mkt_sales_by_item(text, text, jsonb) from public, anon;
grant execute on function public.mkt_sales_by_item(text, text, jsonb) to authenticated;
comment on function public.mkt_sales_by_item(text, text, jsonb) is
  'Marketing (H11); v3 (D86, F-342, 20261030025000): ranking de platos por unidades e ingreso en un rango, por la fecha de venta (una reserva, el día de la reserva, como Finanzas → Platos), solo lo vendido (order_items_sold) y con filtros; solo admin; {ok,data,sample}.';

-- ---------------------------------------------------------------------
-- 3) ai_week_input v4: lo vendido, por la fecha de venta
-- ---------------------------------------------------------------------
create or replace function public.ai_week_input(p_week_start date)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_coverage_weeks constant integer := 4;
  v_from   date;
  v_to     date;
  v_tenant uuid := public.current_tenant_id();
  v_brief  record;
begin
  if p_week_start is null or extract(isodow from p_week_start) <> 1 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'La semana empieza un lunes (AAAA-MM-DD).');
  end if;
  v_from := p_week_start - 7;
  v_to := p_week_start - 1;
  select id, status into v_brief from public.weekly_briefs
   where tenant_id = v_tenant and week_start = p_week_start;
  return jsonb_build_object(
    'ok', true,
    'week_start', p_week_start,
    'from', v_from,
    'to', v_to,
    'posts', coalesce((
      select jsonb_agg(to_jsonb(r) || jsonb_build_object('caption_public', cp.caption_public))
        from public.competitor_board_rows(v_from, v_to) r
        join public.competitor_posts cp on cp.id = r.id), '[]'::jsonb),
    'sales', coalesce((
      select jsonb_agg(jsonb_build_object(
               'menu_item_id', t.menu_item_id, 'name', t.name, 'units', t.units, 'revenue', t.revenue
             ) order by t.units desc, t.revenue desc, t.name)
        from (
          select oi.menu_item_id,
                 min(coalesce(m.name, oi.name)) as name,
                 sum(oi.quantity)::int          as units,
                 round(sum(oi.subtotal), 2)     as revenue
            from public.mkt_orders_by_sale(v_from, v_to, '{}'::jsonb) mo
            join public.order_items_sold oi on oi.order_id = mo.order_id
            left join public.menu_items m on m.id = oi.menu_item_id
           group by oi.menu_item_id
        ) t), '[]'::jsonb),
    'coverage', coalesce((
      select jsonb_agg(to_jsonb(r)) from public.inventory_coverage_rows(c_coverage_weeks) r), '[]'::jsonb),
    'profile', (select to_jsonb(mp) - 'tenant_id' - 'updated_at' - 'updated_by'
                  from public.marketing_profile mp where mp.tenant_id = v_tenant),
    'cap', public.ai_weekly_cap(),
    'spent', public.ai_spent_this_week(),
    'month_cap', public.ai_monthly_cap(),
    'month_spent', public.ai_spent_this_month(),
    'existing', case when v_brief.id is null then null
                     else jsonb_build_object('brief_id', v_brief.id, 'status', v_brief.status) end,
    'scripts_used', (select count(*) from public.proposal_scripts ps
                       join public.marketing_proposals mp on mp.id = ps.proposal_id
                      where mp.brief_id = v_brief.id),
    'variants_used', (select count(*) from public.marketing_proposals
                       where brief_id = v_brief.id and variant_of is not null),
    'quotas', public.ai_quotas(),
    'notify_email', nullif(coalesce((select value #>> '{}' from public.app_settings
                                      where key = 'ai_notify_email'), ''), ''),
    'business', coalesce((select trade_name from public.business_profile
                           where tenant_id = v_tenant), 'El negocio')
  );
end $$;
revoke all on function public.ai_week_input(date) from public, anon, authenticated;
grant execute on function public.ai_week_input(date) to service_role;
comment on function public.ai_week_input(date) is
  'H23b; v4 (D86, F-341, F-342, 20261030025000): lo que necesita el lote semanal de la IA para una semana (lunes): el tablero, los platos vendidos de la semana anterior por la fecha de venta y solo lo vendido (como Marketing → Platos y npm run ai:week), la cobertura, el perfil, los topes y lo gastado. Solo service_role (la Edge Function ai-weekly).';
