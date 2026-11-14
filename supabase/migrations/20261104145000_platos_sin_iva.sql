-- =====================================================================
-- Lote 6, frente r2 («Finanzas: cada cifra cuadra con la base»), segunda
-- parte de D119 (docs/09): Finanzas → Platos sin IVA, como toda utilidad y
-- todo margen desde D72. Solo cambia lo que se lee: ningún asiento ni monto
-- guardado.
--
-- 1) finance_sale_tax_lines (nueva, interna): cada línea vendida del rango
--    (y el envío de cada pedido) con su base sin IVA y su IVA, con la regla
--    de la factura (order_tax_lines): la de finance_vat_between v3
--    (20261104140000), línea por línea en vez de sumada por día.
-- 2) finance_vat_between v4 = la suma por día de finance_sale_tax_lines: la
--    misma cifra que la v3, con la regla en un solo lugar.
-- 3) finance_dish_margin v5 = v4 (20261027240000:1298) sin IVA. El margen,
--    su % y la contribución salían del precio y del ingreso con IVA: con
--    IVA general, un plato de 10,00 con 3,00 de costo decía 7,00 de margen
--    (70 %) cuando sin IVA vale 8,70 y deja 5,70. Ahora el margen sale del
--    precio sin IVA (la tarifa de hoy del local principal, como
--    inventory_production_possible) y la contribución del ingreso sin IVA
--    (lo de cada línea menos su IVA, como las ventas netas de Resultados). price y revenue siguen con
--    IVA, para quien los lee; price_ex_vat y revenue_ex_vat son nuevos. El
--    costo sigue siendo el de la receta al costo promedio de hoy: los
--    movimientos de inventario no dicen de qué plato salieron.
--
-- Idempotente (create or replace) y no destructiva: no toca datos.
-- Reversible con las versiones anteriores citadas (y drop de la nueva).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) Cada línea vendida con su base y su IVA, la regla de la factura.
-- ---------------------------------------------------------------------
create or replace function public.finance_sale_tax_lines(p_from date, p_to date)
returns table (day date, order_id uuid, order_item_id uuid, menu_item_id uuid, amount numeric, base numeric,
               tax numeric)
language sql stable security definer
set search_path = public
as $$
  with o as (
    select o.id, o.delivery_fee, (public.order_sale_at(o) at time zone 'America/Guayaquil')::date as day,
           coalesce(b.legal_entity_id, (select b2.legal_entity_id from public.branches b2 where b2.id = public.default_branch_id())) as entity_id
      from public.orders o
      left join public.branches b on b.id = o.branch_id
     where o.status <> 'cancelada'
       and public.order_sale_at(o) >= (p_from::timestamp at time zone 'America/Guayaquil')
       and public.order_sale_at(o) <  ((p_to + 1)::timestamp at time zone 'America/Guayaquil')
  ),
  ent as (
    select le.id, le.regime,
           coalesce(s.tourism_registry, false) as tourism, s.luaf_until
      from public.legal_entities le left join public.sri_issuer_settings s on s.legal_entity_id = le.id
  ),
  -- El envío (DR22) es un servicio con IVA general, también con el registro
  -- de turismo, como en la factura (D119).
  lines as (
    select o.day, o.entity_id, o.id as order_id, oi.id as order_item_id, oi.menu_item_id,
           coalesce(mi.tax_category, 'general') as category, false as delivery,
           greatest(oi.quantity::numeric, 1) as qty, oi.subtotal
      from o join public.order_items oi on oi.order_id = o.id
      left join public.menu_items mi on mi.id = oi.menu_item_id
    union all
    select o.day, o.entity_id, o.id, null::uuid, null::uuid, 'general', true, 1, o.delivery_fee
      from o where coalesce(o.delivery_fee, 0) > 0
  ),
  rates as (
    select l.day, l.entity_id, l.category, l.delivery, r.rate
      from (select distinct day, entity_id, category, delivery from lines) l
      join ent e on e.id = l.entity_id
      cross join lateral public.sri_tax_rate(l.category, l.day, e.regime,
                   not l.delivery and e.tourism and (e.luaf_until is null or e.luaf_until >= l.day)) r
  ),
  -- Por línea: precio sin IVA a 6 decimales, base a 2 e IVA a 2 (docs/38 §2).
  based as (
    select l.day, l.order_id, l.order_item_id, l.menu_item_id, l.subtotal, r.rate,
           round(l.qty * round(l.subtotal / l.qty / (1 + r.rate / 100), 6), 2) as base
      from lines l join rates r on r.day = l.day and r.entity_id = l.entity_id and r.category = l.category
                               and r.delivery = l.delivery
  )
  select b.day, b.order_id, b.order_item_id, b.menu_item_id, b.subtotal, b.base,
         round(b.base * b.rate / 100, 2) as tax
    from based b;
$$;
revoke all on function public.finance_sale_tax_lines(date, date) from public, anon, authenticated;
comment on function public.finance_sale_tax_lines(date, date) is
  'D119 (docs/38 §2): cada línea vendida del rango (pedidos no cancelados, por el día de la venta) y el envío de cada pedido (order_item_id null), con lo cobrado (amount, con IVA), su base sin IVA y su IVA con la regla de la factura (order_tax_lines). Interna: la usan finance_vat_between y finance_dish_margin.';

-- ---------------------------------------------------------------------
-- 2) El IVA de cada día: la suma de sus líneas.
-- ---------------------------------------------------------------------
create or replace function public.finance_vat_between(p_from date, p_to date)
returns table (day date, tax numeric)
language sql stable security definer
set search_path = public
as $$
  select t.day, sum(t.tax) as tax
    from public.finance_sale_tax_lines(p_from, p_to) t
   group by t.day;
$$;
revoke all on function public.finance_vat_between(date, date) from public, anon, authenticated;
comment on function public.finance_vat_between(date, date) is
  'H35 (docs/38 §2): el IVA incluido en las ventas de cada día, con la regla de la factura (order_tax_lines). D119: el envío con la tarifa general sin la de turismo, como la factura; desde la v4, la suma por día de finance_sale_tax_lines (la regla, en un solo lugar). Interna: la usan finance_pnl, daily_points y finance_projection.';

-- ---------------------------------------------------------------------
-- 3) Platos sin IVA.
-- ---------------------------------------------------------------------
create or replace function public.finance_dish_margin(p_from date, p_to date)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_max_days constant int := 400;
  v_guard jsonb := public.finance_guard();
  v_tf timestamptz;
  v_tt timestamptz;
  v_rows jsonb;
  v_today date := (now() at time zone 'America/Guayaquil')::date;
  v_regime text;
  v_tourism boolean;
begin
  if v_guard is not null then return v_guard; end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from + 1 > c_max_days then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El rango de fechas no es válido (máximo 400 días).');
  end if;
  v_tf := p_from::timestamp at time zone 'America/Guayaquil';
  v_tt := (p_to + 1)::timestamp at time zone 'America/Guayaquil';
  -- D119: el IVA del local principal hoy, para el precio sin IVA (la regla de
  -- inventory_production_possible).
  select le.regime,
         coalesce(s.tourism_registry, false) and (s.luaf_until is null or s.luaf_until >= v_today)
    into v_regime, v_tourism
    from public.branches b
    join public.legal_entities le on le.id = b.legal_entity_id
    left join public.sri_issuer_settings s on s.legal_entity_id = le.id
   where b.id = public.default_branch_id();
  -- F-133: cada línea vendida cuesta la receta de su variante (si no tiene,
  -- la del plato) más la del combo, al costo promedio vigente.
  -- D119: y su ingreso sin IVA, lo de cada línea menos su IVA con la regla
  -- de la factura (finance_sale_tax_lines): las ventas netas de Resultados.
  with tax_lines as (
    select t.order_item_id, t.amount - t.tax as net from public.finance_sale_tax_lines(p_from, p_to) t
     where t.order_item_id is not null
  ),
  sold as (
    select oi.menu_item_id, sum(oi.quantity)::int as units, round(sum(oi.subtotal), 2) as revenue,
           round(sum(coalesce(tl.net, oi.subtotal)), 2) as revenue_ex_vat,
           round(sum(oi.quantity * lc.cost), 2) as cogs
      from public.orders o join public.order_items oi on oi.order_id = o.id
      left join tax_lines tl on tl.order_item_id = oi.id
      left join lateral (
        select sum(rl.quantity_needed * i.avg_cost) as cost
          from public.recipe_lines_for(oi.menu_item_id,
                 public.menu_variant_key(oi.menu_item_id, oi.variant_key, oi.variant_label), oi.combo) rl
          join public.inventory_items i on i.id = rl.inventory_item_id
      ) lc on true
     where o.status <> 'cancelada' and public.order_sale_at(o) >= v_tf and public.order_sale_at(o) < v_tt and oi.menu_item_id is not null
       and oi.line_kind = 'normal'
     group by oi.menu_item_id
  ),
  -- El costo de una unidad: el promedio de sus variantes, como el precio (sin combo).
  recipe as (
    select k.menu_item_id,
           round(avg(k.cost), 4) as cost,
           max(k.lines) as lines,
           max(k.without_cost) as without_cost
      from (
        select mi.id as menu_item_id, vk.key,
               sum(rl.quantity_needed * i.avg_cost) as cost,
               count(*) as lines,
               count(*) filter (where i.avg_cost = 0) as without_cost
          from public.menu_items mi
          cross join lateral (
            select e->>'key' as key
              from jsonb_array_elements(case when jsonb_typeof(mi.variants) = 'array' and jsonb_array_length(mi.variants) > 0
                                             then mi.variants else '[{}]'::jsonb end) e
          ) vk
          cross join lateral public.recipe_lines_for(mi.id, vk.key, false) rl
          join public.inventory_items i on i.id = rl.inventory_item_id
         group by mi.id, vk.key
      ) k
     group by k.menu_item_id
  ),
  dish as (
    select mi.id, mi.name, mi.category, mi.is_active,
           case when jsonb_typeof(mi.variants) = 'array' and jsonb_array_length(mi.variants) > 0
                then (select round(avg((v->>'price')::numeric), 2) from jsonb_array_elements(mi.variants) v where v->>'price' ~ '^[0-9.]+$')
                else mi.price end as price,
           rc.cost, rc.lines, rc.without_cost,
           coalesce(s.units, 0) as units, coalesce(s.revenue, 0) as revenue,
           coalesce(s.revenue_ex_vat, 0) as revenue_ex_vat, s.cogs,
           coalesce(px.rate, 0) as rate
      from public.menu_items mi
      left join recipe rc on rc.menu_item_id = mi.id
      left join sold s on s.menu_item_id = mi.id
      left join lateral (
        select r.rate from public.sri_tax_rate(coalesce(mi.tax_category, 'general'), v_today, v_regime, v_tourism) r
      ) px on true
     where mi.is_active or s.units > 0
  ),
  -- D119 (D72): el margen y la contribución, sin IVA.
  dish_net as (
    select d.*, case when d.price is not null then round(d.price / (1 + d.rate / 100), 2) end as price_ex_vat
      from dish d
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', d.id, 'name', d.name, 'category', d.category, 'active', d.is_active,
           'price', d.price, 'price_ex_vat', d.price_ex_vat,
           'has_recipe', d.cost is not null,
           'cost_incomplete', coalesce(d.without_cost, 0) > 0,
           'recipe_cost', d.cost,
           'margin', case when d.cost is not null and d.price_ex_vat is not null then round(d.price_ex_vat - d.cost, 2) end,
           'margin_pct', case when d.cost is not null and coalesce(d.price_ex_vat, 0) > 0
                              then round((d.price_ex_vat - d.cost) / d.price_ex_vat * 100, 1) end,
           'units', d.units, 'revenue', d.revenue, 'revenue_ex_vat', d.revenue_ex_vat,
           'cogs', case when d.cost is not null then coalesce(d.cogs, 0) end,
           'contribution', case when d.cost is not null then round(d.revenue_ex_vat - coalesce(d.cogs, 0), 2) end
         ) order by case when d.cost is not null then d.revenue_ex_vat - coalesce(d.cogs, 0) end desc nulls last,
                    d.revenue_ex_vat desc), '[]'::jsonb)
    into v_rows
    from dish_net d;
  return jsonb_build_object('ok', true, 'from', p_from, 'to', p_to, 'data', v_rows,
    'units', (select coalesce(sum((r->>'units')::int), 0) from jsonb_array_elements(v_rows) r),
    'revenue', (select coalesce(round(sum((r->>'revenue')::numeric), 2), 0) from jsonb_array_elements(v_rows) r),
    'revenue_ex_vat', (select coalesce(round(sum((r->>'revenue_ex_vat')::numeric), 2), 0) from jsonb_array_elements(v_rows) r),
    'contribution', (select coalesce(round(sum((r->>'contribution')::numeric), 2), 0) from jsonb_array_elements(v_rows) r),
    'without_recipe', (select count(*) from jsonb_array_elements(v_rows) r where (r->>'has_recipe') = 'false' and (r->>'units')::int > 0));
end $$;

revoke all on function public.finance_dish_margin(date, date) from public, anon;
grant execute on function public.finance_dish_margin(date, date) to authenticated;
comment on function public.finance_dish_margin(date, date) is
  'H35 (docs/38 §3): el margen por plato del rango. F-133: cada línea cuesta la receta de su variante y su combo, al costo promedio de hoy. D119 (D72): el margen y su % salen del precio sin IVA (price_ex_vat, la tarifa de hoy del local principal) y la contribución del ingreso sin IVA (revenue_ex_vat, lo de cada línea menos su IVA de finance_sale_tax_lines, como las ventas netas de Resultados); price y revenue siguen con IVA. El dueño o finance.view.';
