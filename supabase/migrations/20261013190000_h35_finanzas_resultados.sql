-- =====================================================================
-- H35 · Finanzas 2: resultados y proyecciones (docs/17, docs/21 H35,
-- docs/05).
--
--   · finance_guard: el dueño o finance.view leen; el dueño o
--     expenses.manage guardan presupuestos.
--   · finance_pnl: el estado de resultados de gestión por mes (ventas por
--     canal, IVA incluido con el cálculo de H25, ventas netas, costo de
--     ventas desde los movimientos de H34, margen bruto, gastos prorrateados
--     con el gemelo de amountOnDay, compras no inventariadas, mermas,
--     motorizados, resultado operativo). Mira los pedidos por su fecha y
--     con lo no cobrado: para decidir, no para declarar (docs/17).
--   · finance_dish_margin: precio, costo de la receta al promedio, margen,
--     unidades vendidas y contribución de cada plato.
--   · finance_cashflow: entradas por forma de pago y fecha de cobro, salidas
--     por compras, gastos y motorizados, saldo acumulado, por cobrar, por
--     pagar a 30 días y el saldo proyectado.
--   · finance_budgets + save_budget + finance_budget_report: presupuesto vs
--     real por rubro y el punto de equilibrio en dólares y en platos.
--   · finance_projection: la proyección del mes por día de la semana (8
--     semanas) con su banda.
--   · finance_household: el hogar del dueño mes a mes frente al resultado.
-- Todo se calcula en SQL (docs/17 «Arquitectura»); son RPC de solo lectura
-- en vez de vistas porque el permiso finance.view no es RLS de las tablas
-- base (los empleados no leen orders por la API). Idempotente y no
-- destructiva.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) Guardas
-- ---------------------------------------------------------------------
create or replace function public.finance_guard(p_manage boolean default false)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
begin
  if public.is_admin() then
    return null;
  end if;
  if p_manage then
    if public.has_tenant_permission('expenses.manage') then return null; end if;
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño o quien administra los gastos guarda presupuestos.');
  end if;
  if public.has_tenant_permission('finance.view') then
    return null;
  end if;
  return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No tienes permiso para ver las finanzas.');
end $$;
revoke all on function public.finance_guard(boolean) from public, anon, authenticated;

-- Un rango de meses válido: hasta 13 meses, en orden.
create or replace function public.finance_months_error(p_from date, p_to date)
returns text
language sql immutable
as $$
  select case
    when p_from is null or p_to is null then 'Escribe las dos fechas.'
    when p_to < p_from then 'El rango lleva las fechas en orden.'
    when (extract(year from p_to) - extract(year from p_from)) * 12 + extract(month from p_to) - extract(month from p_from) >= 13
      then 'Como mucho 13 meses.'
  end;
$$;
revoke all on function public.finance_months_error(date, date) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 2) El IVA incluido en las ventas de un periodo, con la misma regla que
--    la factura (sri_tax_rate por categoría del plato, día, régimen y
--    turismo; precio sin IVA a 6 decimales, base e IVA por línea a 2).
-- ---------------------------------------------------------------------
create or replace function public.finance_vat_between(p_from date, p_to date)
returns table (day date, tax numeric)
language sql stable security definer
set search_path = public
as $$
  with o as (
    select o.id, o.delivery_fee, (o.created_at at time zone 'America/Guayaquil')::date as day,
           coalesce(b.legal_entity_id, (select b2.legal_entity_id from public.branches b2 where b2.id = public.default_branch_id())) as entity_id
      from public.orders o
      left join public.branches b on b.id = o.branch_id
     where o.status <> 'cancelada'
       and o.created_at >= (p_from::timestamp at time zone 'America/Guayaquil')
       and o.created_at <  ((p_to + 1)::timestamp at time zone 'America/Guayaquil')
  ),
  ent as (
    select le.id, le.regime,
           coalesce(s.tourism_registry, false) as tourism, s.luaf_until
      from public.legal_entities le left join public.sri_issuer_settings s on s.legal_entity_id = le.id
  ),
  lines as (
    select o.day, o.entity_id, coalesce(mi.tax_category, 'general') as category,
           greatest(oi.quantity::numeric, 1) as qty, oi.subtotal
      from o join public.order_items oi on oi.order_id = o.id
      left join public.menu_items mi on mi.id = oi.menu_item_id
    union all
    select o.day, o.entity_id, 'general', 1, o.delivery_fee
      from o where coalesce(o.delivery_fee, 0) > 0
  ),
  rates as (
    select l.day, l.entity_id, l.category, r.rate
      from (select distinct day, entity_id, category from lines) l
      join ent e on e.id = l.entity_id
      cross join lateral public.sri_tax_rate(l.category, l.day, e.regime,
                   e.tourism and (e.luaf_until is null or e.luaf_until >= l.day)) r
  )
  select l.day,
         sum(round(round(l.qty * round(l.subtotal / l.qty / (1 + r.rate / 100), 6), 2) * r.rate / 100, 2)) as tax
    from lines l join rates r on r.day = l.day and r.entity_id = l.entity_id and r.category = l.category
   group by l.day;
$$;
revoke all on function public.finance_vat_between(date, date) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 3) El estado de resultados de gestión, por mes
-- ---------------------------------------------------------------------
create or replace function public.finance_pnl(p_from date, p_to date)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.finance_guard();
  v_err   text := public.finance_months_error(p_from, p_to);
  v_months jsonb;
begin
  if v_guard is not null then return v_guard; end if;
  if v_err is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', v_err);
  end if;
  with months as (
    select g::date as m_start, (g + interval '1 month - 1 day')::date as m_end
      from generate_series(date_trunc('month', p_from::timestamp), date_trunc('month', p_to::timestamp), interval '1 month') g
  ),
  per as (
    select m.m_start, m.m_end,
      m.m_start::timestamp at time zone 'America/Guayaquil' as tf,
      (m.m_end + 1)::timestamp at time zone 'America/Guayaquil' as tt
    from months m
  ),
  calc as (
    select p.m_start, p.m_end,
      (select coalesce(jsonb_object_agg(x.t, x.s), '{}'::jsonb) from (
         select o.order_type::text as t, round(sum(o.total - coalesce(o.delivery_fee, 0)), 2) as s
           from public.orders o where o.status <> 'cancelada' and o.created_at >= p.tf and o.created_at < p.tt
          group by o.order_type) x) as by_channel,
      (select coalesce(round(sum(o.total), 2), 0) from public.orders o
         where o.status <> 'cancelada' and o.created_at >= p.tf and o.created_at < p.tt) as gross,
      (select count(*) from public.orders o
         where o.status <> 'cancelada' and o.created_at >= p.tf and o.created_at < p.tt) as orders,
      (select coalesce(round(sum(o.delivery_fee), 2), 0) from public.orders o
         where o.status <> 'cancelada' and o.created_at >= p.tf and o.created_at < p.tt) as delivery_income,
      (select coalesce(round(sum(v.tax), 2), 0) from public.finance_vat_between(p.m_start, p.m_end) v) as vat,
      (select coalesce(round(-sum(m.total_cost), 2), 0) from public.inventory_movements m
         where m.kind in ('venta', 'devolucion') and m.at >= p.tf and m.at < p.tt) as cogs,
      (select coalesce(round(-sum(m.total_cost), 2), 0) from public.inventory_movements m
         where m.kind = 'merma' and m.at >= p.tf and m.at < p.tt) as waste,
      (select coalesce(round(-sum(m.total_cost), 2), 0) from public.inventory_movements m
         where m.kind = 'ajuste' and m.at >= p.tf and m.at < p.tt) as adjustments,
      (select coalesce(jsonb_agg(jsonb_build_object('name', x.name, 'amount', x.amt) order by x.amt desc), '[]'::jsonb) from (
         select e.name, public.expense_amount_between(e.id, p.m_start, p.m_end) as amt
           from public.expenses e where e.scope = 'restaurante') x where x.amt > 0) as expenses,
      (select coalesce(round(sum(public.expense_amount_between(e.id, p.m_start, p.m_end)), 2), 0)
         from public.expenses e where e.scope = 'restaurante') as expenses_total,
      (select coalesce(round(sum(pu.total), 2), 0) from public.purchases pu
         where pu.scope = 'restaurante' and pu.stock_applied is not true
           and pu.purchased_at >= p.tf and pu.purchased_at < p.tt) as purchases_expensed,
      (select coalesce(round(sum(d.driver_cost), 2), 0) from public.order_delivery d
         where d.dispatched_at >= p.tf and d.dispatched_at < p.tt) as delivery_cost
    from per p
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'month', to_char(c.m_start, 'YYYY-MM'),
           'orders', c.orders,
           'by_channel', c.by_channel,
           'gross_sales', c.gross,
           'delivery_income', c.delivery_income,
           'vat', c.vat,
           'net_sales', round(c.gross - c.vat, 2),
           'cogs', c.cogs,
           'gross_margin', round(c.gross - c.vat - c.cogs, 2),
           'gross_margin_pct', case when c.gross - c.vat > 0 then round((c.gross - c.vat - c.cogs) / (c.gross - c.vat) * 100, 1) else null end,
           'expenses', c.expenses,
           'expenses_total', c.expenses_total,
           'purchases_expensed', c.purchases_expensed,
           'waste', c.waste,
           'adjustments', c.adjustments,
           'delivery_cost', c.delivery_cost,
           'operating_total', round(c.expenses_total + c.purchases_expensed + c.waste + c.adjustments + c.delivery_cost, 2),
           'operating_result', round(c.gross - c.vat - c.cogs - c.expenses_total - c.purchases_expensed - c.waste - c.adjustments - c.delivery_cost, 2)
         ) order by c.m_start), '[]'::jsonb)
    into v_months
    from calc c;
  return jsonb_build_object('ok', true, 'from', p_from, 'to', p_to, 'months', v_months);
end $$;
revoke all on function public.finance_pnl(date, date) from public, anon;
grant execute on function public.finance_pnl(date, date) to authenticated;

-- ---------------------------------------------------------------------
-- 4) Margen por plato (food cost): precio, costo de la receta al promedio,
--    margen, unidades vendidas en el rango y contribución.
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
begin
  if v_guard is not null then return v_guard; end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from + 1 > c_max_days then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El rango de fechas no es válido (máximo 400 días).');
  end if;
  v_tf := p_from::timestamp at time zone 'America/Guayaquil';
  v_tt := (p_to + 1)::timestamp at time zone 'America/Guayaquil';
  with sold as (
    select oi.menu_item_id, sum(oi.quantity)::int as units, round(sum(oi.subtotal), 2) as revenue
      from public.orders o join public.order_items oi on oi.order_id = o.id
     where o.status <> 'cancelada' and o.created_at >= v_tf and o.created_at < v_tt and oi.menu_item_id is not null
     group by oi.menu_item_id
  ),
  recipe as (
    select r.menu_item_id,
           round(sum(r.quantity_needed * i.avg_cost), 4) as cost,
           count(*) as lines,
           count(*) filter (where i.avg_cost = 0) as without_cost
      from public.recipes r join public.inventory_items i on i.id = r.inventory_item_id
     group by r.menu_item_id
  ),
  dish as (
    select mi.id, mi.name, mi.category, mi.is_active,
           case when jsonb_typeof(mi.variants) = 'array' and jsonb_array_length(mi.variants) > 0
                then (select round(avg((v->>'price')::numeric), 2) from jsonb_array_elements(mi.variants) v where v->>'price' ~ '^[0-9.]+$')
                else mi.price end as price,
           rc.cost, rc.lines, rc.without_cost,
           coalesce(s.units, 0) as units, coalesce(s.revenue, 0) as revenue
      from public.menu_items mi
      left join recipe rc on rc.menu_item_id = mi.id
      left join sold s on s.menu_item_id = mi.id
     where mi.is_active or s.units > 0
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', d.id, 'name', d.name, 'category', d.category, 'active', d.is_active,
           'price', d.price,
           'has_recipe', d.cost is not null,
           'cost_incomplete', coalesce(d.without_cost, 0) > 0,
           'recipe_cost', d.cost,
           'margin', case when d.cost is not null and d.price is not null then round(d.price - d.cost, 2) end,
           'margin_pct', case when d.cost is not null and coalesce(d.price, 0) > 0 then round((d.price - d.cost) / d.price * 100, 1) end,
           'units', d.units, 'revenue', d.revenue,
           'cogs', case when d.cost is not null then round(d.units * d.cost, 2) end,
           'contribution', case when d.cost is not null then round(d.revenue - d.units * d.cost, 2) end
         ) order by case when d.cost is not null then d.revenue - d.units * d.cost end desc nulls last, d.revenue desc), '[]'::jsonb)
    into v_rows
    from dish d;
  return jsonb_build_object('ok', true, 'from', p_from, 'to', p_to, 'data', v_rows,
    'units', (select coalesce(sum((r->>'units')::int), 0) from jsonb_array_elements(v_rows) r),
    'revenue', (select coalesce(round(sum((r->>'revenue')::numeric), 2), 0) from jsonb_array_elements(v_rows) r),
    'contribution', (select coalesce(round(sum((r->>'contribution')::numeric), 2), 0) from jsonb_array_elements(v_rows) r),
    'without_recipe', (select count(*) from jsonb_array_elements(v_rows) r where (r->>'has_recipe') = 'false' and (r->>'units')::int > 0));
end $$;
revoke all on function public.finance_dish_margin(date, date) from public, anon;
grant execute on function public.finance_dish_margin(date, date) to authenticated;

-- ---------------------------------------------------------------------
-- 5) Flujo de caja: entradas por forma de pago y fecha de cobro, salidas
--    por compras, gastos (el día de cobro o prorrateados) y motorizados
--    pagados; saldo acumulado; por cobrar, por pagar a 30 días y el saldo
--    proyectado a 30 días con el ritmo de las últimas 4 semanas.
-- ---------------------------------------------------------------------
create or replace function public.finance_cashflow(p_from date, p_to date)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_max_days   constant int := 400;
  c_trend_days constant int := 28;
  c_horizon    constant int := 30;
  v_guard jsonb := public.finance_guard();
  v_tf timestamptz;
  v_tt timestamptz;
  v_today date := (now() at time zone 'America/Guayaquil')::date;
  v_days jsonb;
  v_receivable numeric;
  v_payable numeric;
  v_trend numeric;
begin
  if v_guard is not null then return v_guard; end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from + 1 > c_max_days then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El rango de fechas no es válido (máximo 400 días).');
  end if;
  v_tf := p_from::timestamp at time zone 'America/Guayaquil';
  v_tt := (p_to + 1)::timestamp at time zone 'America/Guayaquil';
  with days as (
    select g::date as day from generate_series(p_from::timestamp, p_to::timestamp, interval '1 day') g
  ),
  inflow as (
    select (coalesce(o.paid_at, o.created_at) at time zone 'America/Guayaquil')::date as day,
           coalesce(o.payment_method::text, 'otro') as method, sum(o.total) as amount
      from public.orders o
     where o.status <> 'cancelada' and o.payment_status = 'pagada'
       and coalesce(o.paid_at, o.created_at) >= v_tf and coalesce(o.paid_at, o.created_at) < v_tt
     group by 1, 2
  ),
  purchases as (
    select (pu.purchased_at at time zone 'America/Guayaquil')::date as day, sum(pu.total) as amount
      from public.purchases pu
     where pu.scope = 'restaurante' and pu.purchased_at >= v_tf and pu.purchased_at < v_tt
     group by 1
  ),
  expenses as (
    select d.day, sum(public.expense_amount_between(e.id, d.day, d.day)) as amount
      from days d cross join public.expenses e
     where e.scope = 'restaurante'
     group by d.day
  ),
  drivers as (
    select (dl.driver_paid_at at time zone 'America/Guayaquil')::date as day, sum(dl.driver_cost) as amount
      from public.order_delivery dl
     where dl.driver_paid_at >= v_tf and dl.driver_paid_at < v_tt
     group by 1
  ),
  rows_ as (
    select d.day,
      coalesce((select jsonb_object_agg(i.method, round(i.amount, 2)) from inflow i where i.day = d.day), '{}'::jsonb) as by_method,
      coalesce((select sum(i.amount) from inflow i where i.day = d.day), 0) as inflow,
      coalesce((select pu.amount from purchases pu where pu.day = d.day), 0) as purchases,
      coalesce((select ex.amount from expenses ex where ex.day = d.day), 0) as expenses,
      coalesce((select dr.amount from drivers dr where dr.day = d.day), 0) as drivers
    from days d
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'day', x.day, 'by_method', x.by_method, 'inflow', round(x.inflow, 2),
           'purchases', round(x.purchases, 2), 'expenses', round(x.expenses, 2), 'drivers', round(x.drivers, 2),
           'outflow', round(x.purchases + x.expenses + x.drivers, 2),
           'net', round(x.inflow - x.purchases - x.expenses - x.drivers, 2),
           'balance', round(x.balance, 2)
         ) order by x.day), '[]'::jsonb)
    into v_days
    from (select r.*, sum(r.inflow - r.purchases - r.expenses - r.drivers) over (order by r.day) as balance
            from rows_ r) x;
  -- Por cobrar: pedidos vivos sin cobrar (transferencias por verificar).
  select coalesce(round(sum(o.total), 2), 0) into v_receivable
    from public.orders o where o.status <> 'cancelada' and o.payment_status <> 'pagada';
  -- Por pagar a 30 días: los gastos del restaurante que vencen y los motorizados sin pagar.
  select coalesce(round(sum(public.expense_amount_between(e.id, v_today + 1, v_today + c_horizon)), 2), 0)
    + coalesce((select round(sum(dl.driver_cost), 2) from public.order_delivery dl
                 where dl.dispatched_at is not null and dl.driver_paid_at is null and dl.driver_cost > 0), 0)
    into v_payable
    from public.expenses e where e.scope = 'restaurante';
  -- El ritmo: el neto diario promedio de los últimos 28 días del rango.
  select coalesce(avg((r->>'net')::numeric), 0) into v_trend
    from (select r from jsonb_array_elements(v_days) r order by (r->>'day') desc limit c_trend_days) x;
  return jsonb_build_object('ok', true, 'from', p_from, 'to', p_to, 'data', v_days,
    'inflow', (select coalesce(round(sum((r->>'inflow')::numeric), 2), 0) from jsonb_array_elements(v_days) r),
    'outflow', (select coalesce(round(sum((r->>'outflow')::numeric), 2), 0) from jsonb_array_elements(v_days) r),
    'net', (select coalesce(round(sum((r->>'net')::numeric), 2), 0) from jsonb_array_elements(v_days) r),
    'receivable', v_receivable, 'payable_30', v_payable,
    'daily_trend', round(v_trend, 2),
    'projected_30', round(v_trend * c_horizon + v_receivable - v_payable, 2));
end $$;
revoke all on function public.finance_cashflow(date, date) from public, anon;
grant execute on function public.finance_cashflow(date, date) to authenticated;

-- ---------------------------------------------------------------------
-- 6) Presupuesto mensual por rubro, presupuesto vs real y punto de
--    equilibrio
-- ---------------------------------------------------------------------
create table if not exists public.finance_budgets (
  id         uuid primary key default gen_random_uuid(),
  tenant_id  uuid not null default public.current_tenant_id() references public.tenants(id) on delete cascade,
  month      date not null check (month = date_trunc('month', month)::date),
  kind       text not null check (kind in ('sales', 'cogs', 'expenses', 'purchases', 'delivery', 'waste')),
  amount     numeric(12,2) not null check (amount >= 0),
  notes      text check (notes is null or char_length(notes) <= 300),
  updated_by uuid,
  updated_at timestamptz not null default now(),
  unique (tenant_id, month, kind)
);
comment on table public.finance_budgets is
  'H35: el presupuesto mensual del restaurante por rubro (ventas netas, costo de ventas, gastos, compras no inventariadas, motorizados, mermas).';
alter table public.finance_budgets enable row level security;
revoke all on public.finance_budgets from anon;
revoke insert, update, delete, truncate on public.finance_budgets from authenticated;
drop policy if exists finance_budgets_read on public.finance_budgets;
create policy finance_budgets_read on public.finance_budgets for select to authenticated
  using (tenant_id = public.current_tenant_id()
         and ((select public.is_admin()) or (select public.has_tenant_permission('finance.view'))));

create or replace function public.save_budget(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard  jsonb := public.finance_guard(true);
  v_month  date := public.try_date(p->>'month');
  v_kind   text := p->>'kind';
  v_amount numeric := public.try_numeric(p->>'amount');
  v_id     uuid;
begin
  if v_guard is not null then return v_guard; end if;
  if v_month is null or v_kind not in ('sales', 'cogs', 'expenses', 'purchases', 'delivery', 'waste') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe el mes y el rubro.');
  end if;
  if v_amount is null or v_amount < 0 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El monto del presupuesto es 0 o más.');
  end if;
  v_month := date_trunc('month', v_month)::date;
  insert into public.finance_budgets (month, kind, amount, notes, updated_by, updated_at)
  values (v_month, v_kind, round(v_amount, 2), nullif(left(btrim(coalesce(p->>'notes', '')), 300), ''), auth.uid(), now())
  on conflict (tenant_id, month, kind) do update
    set amount = excluded.amount, notes = excluded.notes, updated_by = excluded.updated_by, updated_at = now()
  returning id into v_id;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.save_budget(jsonb) from public, anon;
grant execute on function public.save_budget(jsonb) to authenticated;

create or replace function public.finance_budget_report(p_month date)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_guard  jsonb := public.finance_guard();
  v_m      date := date_trunc('month', coalesce(p_month, (now() at time zone 'America/Guayaquil')::date))::date;
  v_pnl    jsonb;
  v_row    jsonb;
  v_actual jsonb;
  v_budget jsonb;
  v_fixed  numeric;
  v_margin numeric;
  v_units  int;
  v_rev    numeric;
begin
  if v_guard is not null then return v_guard; end if;
  v_pnl := public.finance_pnl(v_m, (v_m + interval '1 month - 1 day')::date);
  if v_pnl->>'ok' is distinct from 'true' then return v_pnl; end if;
  v_row := v_pnl->'months'->0;
  v_actual := jsonb_build_object(
    'sales', (v_row->>'net_sales')::numeric,
    'cogs', (v_row->>'cogs')::numeric,
    'expenses', (v_row->>'expenses_total')::numeric,
    'purchases', (v_row->>'purchases_expensed')::numeric,
    'delivery', (v_row->>'delivery_cost')::numeric,
    'waste', (v_row->>'waste')::numeric);
  select coalesce(jsonb_object_agg(b.kind, b.amount), '{}'::jsonb) into v_budget
    from public.finance_budgets b where b.tenant_id = public.current_tenant_id() and b.month = v_m;
  -- Punto de equilibrio: costos fijos ÷ margen bruto %, en dólares y en platos.
  v_fixed := (v_row->>'expenses_total')::numeric + (v_row->>'purchases_expensed')::numeric + (v_row->>'delivery_cost')::numeric;
  v_margin := case when (v_row->>'net_sales')::numeric > 0
                   then ((v_row->>'net_sales')::numeric - (v_row->>'cogs')::numeric) / (v_row->>'net_sales')::numeric end;
  select coalesce(sum(oi.quantity), 0), coalesce(sum(oi.subtotal), 0) into v_units, v_rev
    from public.orders o join public.order_items oi on oi.order_id = o.id
   where o.status <> 'cancelada'
     and o.created_at >= (v_m::timestamp at time zone 'America/Guayaquil')
     and o.created_at <  ((v_m + interval '1 month')::timestamp at time zone 'America/Guayaquil');
  return jsonb_build_object('ok', true, 'month', to_char(v_m, 'YYYY-MM'),
    'actual', v_actual, 'budget', v_budget,
    'lines', (select coalesce(jsonb_agg(jsonb_build_object('kind', k.kind,
                'budget', (v_budget->>k.kind)::numeric, 'actual', (v_actual->>k.kind)::numeric,
                'diff', case when v_budget ? k.kind then round((v_actual->>k.kind)::numeric - (v_budget->>k.kind)::numeric, 2) end,
                'diff_pct', case when (v_budget->>k.kind)::numeric > 0
                                 then round(((v_actual->>k.kind)::numeric - (v_budget->>k.kind)::numeric) / (v_budget->>k.kind)::numeric * 100, 1) end)
                order by k.ord), '[]'::jsonb)
              from (values ('sales', 1), ('cogs', 2), ('expenses', 3), ('purchases', 4), ('delivery', 5), ('waste', 6)) k(kind, ord)),
    'break_even', jsonb_build_object(
      'fixed_costs', round(v_fixed, 2),
      'gross_margin_pct', case when v_margin is not null then round(v_margin * 100, 1) end,
      'sales_needed', case when v_margin > 0 then round(v_fixed / v_margin, 2) end,
      'avg_unit_price', case when v_units > 0 then round(v_rev / v_units, 2) end,
      'dishes_needed', case when v_margin > 0 and v_units > 0 then ceil(v_fixed / v_margin / (v_rev / v_units)) end,
      'net_sales', (v_row->>'net_sales')::numeric,
      'reached', case when v_margin > 0 then (v_row->>'net_sales')::numeric >= v_fixed / v_margin end));
end $$;
revoke all on function public.finance_budget_report(date) from public, anon;
grant execute on function public.finance_budget_report(date) to authenticated;

-- ---------------------------------------------------------------------
-- 7) Proyección del mes con estacionalidad: promedio por día de la semana
--    de las últimas 8 semanas × días que faltan, con banda de ± 1 desviación
-- ---------------------------------------------------------------------
create or replace function public.finance_projection(p_month date default null)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_weeks   constant int := 8;
  v_guard   jsonb := public.finance_guard();
  v_today   date := (now() at time zone 'America/Guayaquil')::date;
  v_m       date := date_trunc('month', coalesce(p_month, v_today))::date;
  v_m_end   date := (v_m + interval '1 month - 1 day')::date;
  v_cut     date;                      -- el último día con cifras reales
  v_actual  numeric;
  v_by_dow  jsonb;
  v_rest    numeric := 0;
  v_sd      numeric := 0;
  v_days_left int;
begin
  if v_guard is not null then return v_guard; end if;
  v_cut := least(v_today, v_m_end);
  if v_cut < v_m then
    v_cut := v_m - 1;
  end if;
  select coalesce(round(sum(o.total), 2), 0) into v_actual
    from public.orders o
   where o.status <> 'cancelada'
     and o.created_at >= (v_m::timestamp at time zone 'America/Guayaquil')
     and o.created_at <  ((v_cut + 1)::timestamp at time zone 'America/Guayaquil');
  -- El patrón: cada día de las últimas 8 semanas antes del corte (con los días en 0).
  with days as (
    select g::date as day from generate_series((v_cut - c_weeks * 7 + 1)::timestamp, v_cut::timestamp, interval '1 day') g
  ),
  daily as (
    select d.day, extract(dow from d.day)::int as dow,
           coalesce((select sum(o.total) from public.orders o
                      where o.status <> 'cancelada'
                        and o.created_at >= (d.day::timestamp at time zone 'America/Guayaquil')
                        and o.created_at <  ((d.day + 1)::timestamp at time zone 'America/Guayaquil')), 0) as revenue
      from days d
  )
  select coalesce(jsonb_object_agg(x.dow, jsonb_build_object('avg', round(x.a, 2), 'sd', round(x.s, 2), 'n', x.n)), '{}'::jsonb)
    into v_by_dow
    from (select dow, avg(revenue) as a, coalesce(stddev_samp(revenue), 0) as s, count(*) as n from daily group by dow) x;
  v_days_left := greatest(v_m_end - v_cut, 0);
  select coalesce(sum((v_by_dow->(extract(dow from g)::int)::text->>'avg')::numeric), 0),
         coalesce(sum((v_by_dow->(extract(dow from g)::int)::text->>'sd')::numeric), 0)
    into v_rest, v_sd
    from generate_series((v_cut + 1)::timestamp, v_m_end::timestamp, interval '1 day') g;
  return jsonb_build_object('ok', true, 'month', to_char(v_m, 'YYYY-MM'), 'cut', v_cut,
    'days_elapsed', greatest(v_cut - v_m + 1, 0), 'days_left', v_days_left,
    'actual', v_actual, 'projected', round(v_actual + v_rest, 2),
    'low', round(greatest(v_actual + v_rest - v_sd, v_actual), 2), 'high', round(v_actual + v_rest + v_sd, 2),
    'by_weekday', v_by_dow, 'weeks', c_weeks);
end $$;
revoke all on function public.finance_projection(date) from public, anon;
grant execute on function public.finance_projection(date) to authenticated;

-- ---------------------------------------------------------------------
-- 8) El hogar del dueño mes a mes frente al resultado del restaurante
--    (ETI-07: nunca resta de la utilidad; aquí se ve cuánto queda)
-- ---------------------------------------------------------------------
create or replace function public.finance_household(p_from date, p_to date)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.finance_guard();
  v_err   text := public.finance_months_error(p_from, p_to);
  v_pnl   jsonb;
  v_rows  jsonb;
begin
  if v_guard is not null then return v_guard; end if;
  if v_err is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', v_err);
  end if;
  v_pnl := public.finance_pnl(p_from, p_to);
  if v_pnl->>'ok' is distinct from 'true' then return v_pnl; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
           'month', m->>'month',
           'operating_result', (m->>'operating_result')::numeric,
           'household_expenses', x.exp, 'household_purchases', x.pur,
           'household_total', round(x.exp + x.pur, 2),
           'after_household', round((m->>'operating_result')::numeric - x.exp - x.pur, 2)
         ) order by m->>'month'), '[]'::jsonb)
    into v_rows
    from jsonb_array_elements(v_pnl->'months') m
    cross join lateral (
      select coalesce(round(sum(public.expense_amount_between(e.id, to_date(m->>'month', 'YYYY-MM'),
               (to_date(m->>'month', 'YYYY-MM') + interval '1 month - 1 day')::date)), 2), 0) as exp
        from public.expenses e where e.scope = 'hogar') h1
    cross join lateral (
      select coalesce(round(sum(pu.total), 2), 0) as pur from public.purchases pu
       where pu.scope = 'hogar'
         and pu.purchased_at >= (to_date(m->>'month', 'YYYY-MM')::timestamp at time zone 'America/Guayaquil')
         and pu.purchased_at <  ((to_date(m->>'month', 'YYYY-MM') + interval '1 month')::timestamp at time zone 'America/Guayaquil')) h2
    cross join lateral (select h1.exp, h2.pur) x;
  return jsonb_build_object('ok', true, 'from', p_from, 'to', p_to, 'months', v_rows);
end $$;
revoke all on function public.finance_household(date, date) from public, anon;
grant execute on function public.finance_household(date, date) to authenticated;
