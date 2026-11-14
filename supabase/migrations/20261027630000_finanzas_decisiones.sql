-- =====================================================================
-- Decisiones del dueño (27-oct) sobre la revisión a detalle de Finanzas
--
-- - F-212 («los sueldos viven solo en RRHH»): Finanzas → Resultados suma el
--   costo del empleador de las nóminas aprobadas o cerradas del mes
--   (`payroll`) y la depreciación de Activos (`depreciation`); aparte, como
--   otros ingresos, los anticipos retenidos de las reservas (`other_income`),
--   y el resultado del mes (`result`). El punto de equilibrio cuenta la
--   nómina y la depreciación con los costos del mes. La meta del Resumen
--   suma la última nómina (finance_payroll_estimate).
-- - F-214 («categorías fijas»): expenses.category (arriendo, servicios,
--   honorarios, publicidad, mantenimiento, impuestos u otros), con una
--   primera clasificación por el nombre; set_expense_category la cambia; el
--   estado de resultados trae el rubro de cada gasto.
--
-- Idempotente y no destructiva.
-- =====================================================================

-- F-214: el rubro de cada gasto.
alter table public.expenses add column if not exists category text not null default 'otros';
alter table public.expenses drop constraint if exists expenses_category_check;
alter table public.expenses add constraint expenses_category_check
  check (category in ('arriendo', 'servicios', 'honorarios', 'publicidad', 'mantenimiento', 'impuestos', 'otros'));
comment on column public.expenses.category is
  'F-214: el rubro del gasto (arriendo, servicios básicos, honorarios, publicidad, mantenimiento, impuestos y permisos, u otros). Los sueldos no van aquí: viven en RRHH (F-212).';
-- La primera clasificación, por el nombre (solo lo que sigue en «otros»).
update public.expenses
   set category = case
     when name ~* '(arriendo|renta|alquiler)' then 'arriendo'
     when name ~* '(luz|agua|gas|internet|tel[eé]fono|celular|electricidad|servicios? b[aá]sicos)' then 'servicios'
     when name ~* '(contador|contadora|abogad|honorario|asesor)' then 'honorarios'
     when name ~* '(publicidad|marketing|anuncio|redes sociales|facebook|instagram|google)' then 'publicidad'
     when name ~* '(mantenimiento|reparaci|limpieza|fumigaci)' then 'mantenimiento'
     when name ~* '(impuesto|permiso|patente|predial|bomberos|municip|tasa)' then 'impuestos'
     else 'otros' end
 where category = 'otros' and scope = 'restaurante';

-- F-214: cambiar el rubro de un gasto (quien administra los gastos; el hogar, solo el dueño).
create or replace function public.set_expense_category(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_e        public.expenses%rowtype;
  v_category text := p->>'category';
begin
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos.');
  end if;
  if not (public.is_admin() or public.has_tenant_permission('expenses.manage')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No tienes permiso para cambiar gastos.');
  end if;
  if v_category is null
     or v_category not in ('arriendo', 'servicios', 'honorarios', 'publicidad', 'mantenimiento', 'impuestos', 'otros') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige una categoría de la lista.');
  end if;
  select * into v_e from public.expenses where id = public.try_uuid(p->>'expense_id') for update;
  if not found or (v_e.scope = 'hogar' and not public.is_admin()) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese gasto no existe.');
  end if;
  update public.expenses set category = v_category where id = v_e.id;
  perform public.log_audit('expense.category_changed', 'expense', v_e.id::text,
    jsonb_build_object('from', v_e.category, 'to', v_category));
  return jsonb_build_object('ok', true, 'id', v_e.id, 'category', v_category);
end $$;
revoke all on function public.set_expense_category(jsonb) from public, anon;
grant execute on function public.set_expense_category(jsonb) to authenticated;
comment on function public.set_expense_category(jsonb) is
  'F-214: cambia el rubro de un gasto fijo (expenses.manage o el dueño; el hogar, solo el dueño), con huella en la bitácora.';

-- F-212: la última nómina aprobada o cerrada, para la meta del Resumen.
create or replace function public.finance_payroll_estimate()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.finance_guard();
  v_run   record;
begin
  if v_guard is not null then return v_guard; end if;
  select r.id, r.period into v_run from public.payroll_runs r
   where r.tenant_id = public.current_tenant_id() and r.status in ('approved', 'closed')
   order by r.period desc limit 1;
  if v_run.id is null then
    return jsonb_build_object('ok', true, 'period', null, 'employer_cost', 0);
  end if;
  return jsonb_build_object('ok', true, 'period', to_char(v_run.period, 'YYYY-MM'),
    'employer_cost', coalesce((select round(sum(s.employer_cost), 2) from public.payroll_slips s
                                where s.run_id = v_run.id), 0));
end $$;
revoke all on function public.finance_payroll_estimate() from public, anon;
grant execute on function public.finance_payroll_estimate() to authenticated;
comment on function public.finance_payroll_estimate() is
  'F-212: el costo del empleador de la última nómina aprobada o cerrada (para la meta del mes del Resumen); quien ve las finanzas.';

-- F-212 y F-214: el estado de resultados con la nómina, la depreciación, los otros ingresos y el rubro.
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
         select o.order_type::text as t, round(sum(o.total - coalesce(o.delivery_fee, 0) - o.service_charge), 2) as s
           from public.orders o where o.status <> 'cancelada' and public.order_sale_at(o) >= p.tf and public.order_sale_at(o) < p.tt
          group by o.order_type) x) as by_channel,
      (select coalesce(round(sum(o.total - o.service_charge), 2), 0) from public.orders o
         where o.status <> 'cancelada' and public.order_sale_at(o) >= p.tf and public.order_sale_at(o) < p.tt) as gross,
      (select count(*) from public.orders o
         where o.status <> 'cancelada' and public.order_sale_at(o) >= p.tf and public.order_sale_at(o) < p.tt) as orders,
      (select coalesce(round(sum(o.delivery_fee), 2), 0) from public.orders o
         where o.status <> 'cancelada' and public.order_sale_at(o) >= p.tf and public.order_sale_at(o) < p.tt) as delivery_income,
      (select coalesce(round(sum(v.tax), 2), 0) from public.finance_vat_between(p.m_start, p.m_end) v) as vat,
      (select coalesce(round(-sum(m.total_cost), 2), 0) from public.inventory_movements m
         where m.kind in ('venta', 'devolucion') and m.at >= p.tf and m.at < p.tt) as cogs,
      (select coalesce(round(-sum(m.total_cost), 2), 0) from public.inventory_movements m
         where m.kind = 'merma' and m.at >= p.tf and m.at < p.tt) as waste,
      (select coalesce(round(-sum(m.total_cost), 2), 0) from public.inventory_movements m
         where m.kind = 'ajuste' and m.at >= p.tf and m.at < p.tt) as adjustments,
      -- P5: las cortesías, aparte (al costo de sus insumos).
      (select coalesce(round(-sum(m.total_cost), 2), 0) from public.inventory_movements m
         where m.kind = 'cortesia' and m.at >= p.tf and m.at < p.tt) as courtesies,
      (select coalesce(jsonb_agg(jsonb_build_object('name', x.name, 'amount', x.amt, 'category', x.category)
                                 order by x.amt desc), '[]'::jsonb) from (
         select e.name, e.category, public.expense_amount_between(e.id, p.m_start, p.m_end) as amt
           from public.expenses e where e.scope = 'restaurante') x where x.amt > 0) as expenses,
      (select coalesce(round(sum(public.expense_amount_between(e.id, p.m_start, p.m_end)), 2), 0)
         from public.expenses e where e.scope = 'restaurante') as expenses_total,
      (select coalesce(round(sum(pu.total), 2), 0) from public.purchases pu
         where pu.scope = 'restaurante' and pu.stock_applied is not true and pu.voided_at is null
           and pu.purchased_at >= p.tf and pu.purchased_at < p.tt) as purchases_expensed,
      (select coalesce(round(sum(d.driver_cost), 2), 0) from public.order_delivery d
         where d.dispatched_at >= p.tf and d.dispatched_at < p.tt) as delivery_cost,
      -- F-212: el costo del empleador de las nóminas aprobadas o cerradas del mes.
      (select coalesce(round(sum(s.employer_cost), 2), 0)
         from public.payroll_slips s join public.payroll_runs r on r.id = s.run_id
        where r.tenant_id = public.current_tenant_id() and r.status in ('approved', 'closed')
          and r.period = p.m_start) as payroll,
      -- F-212: la depreciación de Activos del mes.
      (select coalesce(round(sum(l.book_amount), 2), 0) from public.asset_depreciation_lines l
        where l.tenant_id = public.current_tenant_id() and l.schedule_period = p.m_start) as depreciation,
      -- F-212: otros ingresos, los anticipos retenidos de las reservas.
      (select coalesce(round(sum(r.advance_retained), 2), 0) from public.reservations r
        where r.tenant_id = public.current_tenant_id() and r.advance_retained > 0
          and r.advance_retained_at >= p.tf and r.advance_retained_at < p.tt) as other_income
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
           'courtesies', c.courtesies,
           'delivery_cost', c.delivery_cost,
           'payroll', c.payroll,
           'depreciation', c.depreciation,
           'operating_total', round(c.expenses_total + c.purchases_expensed + c.waste + c.adjustments + c.courtesies
                                    + c.delivery_cost + c.payroll + c.depreciation, 2),
           'operating_result', round(c.gross - c.vat - c.cogs - c.expenses_total - c.purchases_expensed - c.waste
                                     - c.adjustments - c.courtesies - c.delivery_cost - c.payroll - c.depreciation, 2),
           'other_income', c.other_income,
           'result', round(c.gross - c.vat - c.cogs - c.expenses_total - c.purchases_expensed - c.waste
                           - c.adjustments - c.courtesies - c.delivery_cost - c.payroll - c.depreciation
                           + c.other_income, 2)
         ) order by c.m_start), '[]'::jsonb)
    into v_months
    from calc c;
  return jsonb_build_object('ok', true, 'from', p_from, 'to', p_to, 'months', v_months);
end $$;
revoke all on function public.finance_pnl(date, date) from public, anon;
grant execute on function public.finance_pnl(date, date) to authenticated;

-- F-212: el punto de equilibrio con la nómina y la depreciación entre los costos del mes.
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
  v_losses numeric;
  v_ratio  numeric;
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
    -- P5: las cortesías cuentan con las pérdidas en el presupuesto.
    'waste', (v_row->>'waste')::numeric + coalesce((v_row->>'courtesies')::numeric, 0));
  select coalesce(jsonb_object_agg(b.kind, b.amount), '{}'::jsonb) into v_budget
    from public.finance_budgets b where b.tenant_id = public.current_tenant_id() and b.month = v_m;
  -- Punto de equilibrio: los costos del mes ÷ margen bruto %, en dólares y en
  -- platos. F-213: con las pérdidas (mermas, cortesías y ajustes), para que a la
  -- venta necesaria el resultado operativo sea 0.
  v_losses := (v_row->>'waste')::numeric + coalesce((v_row->>'courtesies')::numeric, 0)
            + (v_row->>'adjustments')::numeric;
  v_fixed := (v_row->>'expenses_total')::numeric + (v_row->>'purchases_expensed')::numeric
           + (v_row->>'delivery_cost')::numeric + v_losses
           -- F-212: la nómina de RRHH y la depreciación también son costos del mes.
           + coalesce((v_row->>'payroll')::numeric, 0) + coalesce((v_row->>'depreciation')::numeric, 0);
  -- F-209: la parte sin IVA de lo vendido (la misma proporción del estado de resultados).
  v_ratio := case when (v_row->>'gross_sales')::numeric > 0
                  then (v_row->>'net_sales')::numeric / (v_row->>'gross_sales')::numeric else 1 end;
  v_margin := case when (v_row->>'net_sales')::numeric > 0
                   then ((v_row->>'net_sales')::numeric - (v_row->>'cogs')::numeric) / (v_row->>'net_sales')::numeric end;
  select coalesce(sum(oi.quantity), 0), coalesce(sum(oi.subtotal), 0) into v_units, v_rev
    from public.orders o join public.order_items oi on oi.order_id = o.id
   where o.status <> 'cancelada' and oi.line_kind = 'normal'
     and public.order_sale_at(o) >= (v_m::timestamp at time zone 'America/Guayaquil')
     and public.order_sale_at(o) <  ((v_m + interval '1 month')::timestamp at time zone 'America/Guayaquil');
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
      'losses', round(v_losses, 2),
      'payroll', coalesce((v_row->>'payroll')::numeric, 0),
      'depreciation', coalesce((v_row->>'depreciation')::numeric, 0),
      'gross_margin_pct', case when v_margin is not null then round(v_margin * 100, 1) end,
      'sales_needed', case when v_margin > 0 then round(v_fixed / v_margin, 2) end,
      -- El precio promedio como lo cobra la carta (con IVA) y, para los platos, sin IVA.
      'avg_unit_price', case when v_units > 0 then round(v_rev / v_units, 2) end,
      'avg_unit_price_net', case when v_units > 0 then round(v_rev * v_ratio / v_units, 2) end,
      'dishes_needed', case when v_margin > 0 and v_units > 0 and v_rev > 0
                            then ceil(v_fixed / v_margin / (v_rev * v_ratio / v_units)) end,
      'net_sales', (v_row->>'net_sales')::numeric,
      'reached', case when v_margin > 0 then (v_row->>'net_sales')::numeric >= v_fixed / v_margin end));
end $$;
revoke all on function public.finance_budget_report(date) from public, anon;
grant execute on function public.finance_budget_report(date) to authenticated;
