-- =====================================================================
-- Lote 6, frente r2 («Finanzas: cada cifra cuadra con la base»), sobre la
-- revisión de Finanzas del 4-nov-2026 con un escenario de 16 pedidos en
-- ensayos con rollback (D119 de docs/09). Solo cambia lo que se lee: ningún
-- asiento ni monto guardado.
--
-- 1) finance_vat_between v3 = v2 (20261016070000:954) con el envío a la
--    tarifa general SIN la de turismo, como la factura (order_tax_lines,
--    20261016120000:153). Con el registro de turismo y una tarifa de turismo
--    vigente, Finanzas le cobraba al envío la de turismo: un domicilio de
--    10,00 + 2,00 daba 0,89 de IVA y la factura 1,00.
-- 2) finance_pnl v10 = v9 (20261103124000:114) con el costo de ventas por la
--    fecha de la venta del pedido (order_sale_at), también su devolución.
--    Devolver o anular en noviembre un pedido vendido en octubre lo sacaba
--    de las ventas de octubre, pero su costo se quedaba en octubre y la
--    devolución del costo bajaba el de noviembre. La devolución sale del mes
--    de la venta al costo con que salió la venta; si volvió a otro costo (al
--    anular con merma o quitar un plato ya preparado vuelve al promedio del
--    día, que pudo cambiar), la diferencia queda en el mes de la devolución:
--    el mes de la venta queda con el costo de lo que sigue vendido.
-- 3) finance_cashflow v8 = v7 (20261029290000:263) con dos cambios:
--    a) los gastos del restaurante se reparten por día sin redondear cada
--       día por su lado (100 al mes daba 99,90 en noviembre y 100,13 en
--       octubre; Resultados, 100,00);
--    b) el ritmo diario del saldo proyectado no lleva los gastos del
--       restaurante, que ya van enteros en «Por pagar a 30 días»: un gasto de
--       100 al mes sin ventas proyectaba −196,90 (−3,24 × 30 − 99,57) y lo
--       que de verdad sale es 99,57. trend_days dice cuántos días promedia.
-- 4) finance_losses v2 = v1 (20261016080000:28) con lo devuelto sin el 10 %
--    de servicio, como el flujo de caja (D73): un plato de 10,00 con 1,00 de
--    servicio salía «Devuelto 11,00» en Pérdidas y 10,00 en el flujo.
--
-- Idempotente (create or replace) y no destructiva: no toca datos.
-- Reversible con las versiones anteriores citadas.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) El IVA de Finanzas, el de la factura también en el envío.
-- ---------------------------------------------------------------------
create or replace function public.finance_vat_between(p_from date, p_to date)
returns table (day date, tax numeric)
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
  -- D119: el envío (DR22) es un servicio con IVA general, también con el
  -- registro de turismo, como en la factura (order_tax_lines).
  lines as (
    select o.day, o.entity_id, coalesce(mi.tax_category, 'general') as category, false as delivery,
           greatest(oi.quantity::numeric, 1) as qty, oi.subtotal
      from o join public.order_items oi on oi.order_id = o.id
      left join public.menu_items mi on mi.id = oi.menu_item_id
    union all
    select o.day, o.entity_id, 'general', true, 1, o.delivery_fee
      from o where coalesce(o.delivery_fee, 0) > 0
  ),
  rates as (
    select l.day, l.entity_id, l.category, l.delivery, r.rate
      from (select distinct day, entity_id, category, delivery from lines) l
      join ent e on e.id = l.entity_id
      cross join lateral public.sri_tax_rate(l.category, l.day, e.regime,
                   not l.delivery and e.tourism and (e.luaf_until is null or e.luaf_until >= l.day)) r
  )
  select l.day,
         sum(round(round(l.qty * round(l.subtotal / l.qty / (1 + r.rate / 100), 6), 2) * r.rate / 100, 2)) as tax
    from lines l join rates r on r.day = l.day and r.entity_id = l.entity_id and r.category = l.category
                             and r.delivery = l.delivery
   group by l.day;
$$;
revoke all on function public.finance_vat_between(date, date) from public, anon, authenticated;
comment on function public.finance_vat_between(date, date) is
  'H35 (docs/38 §2): el IVA incluido en las ventas de cada día, con la regla de la factura (order_tax_lines): por línea, la tarifa de sri_tax_rate del día de la venta. D119: el envío con la tarifa general sin la de turismo, como la factura. Interna: la usan finance_pnl, daily_points y finance_projection.';

-- ---------------------------------------------------------------------
-- 2) Resultados: el costo de una venta va al mes de la venta.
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
  -- D119: el costo de ventas va al mes de la venta del pedido
  -- (order_sale_at), también su devolución, al costo con que salió la venta
  -- (la última «venta» de ese pedido e insumo: la regla de inventory_apply).
  -- Si la devolución volvió a otro costo (order_void_waste y
  -- order_remove_item la devuelven al promedio del día y la sacan a merma a
  -- ese promedio), la diferencia queda en el mes de la devolución. Sin
  -- pedido (o sin la venta de ese insumo), todo por la fecha del movimiento.
  cogs_parts as materialized (
    select x.at, x.cost
      from public.inventory_movements m
      left join public.orders so on so.id = m.order_id
      left join lateral (
        select v.unit_cost from public.inventory_movements v
         where m.kind = 'devolucion' and so.id is not null
           and v.order_id = m.order_id and v.inventory_item_id = m.inventory_item_id
           and v.kind = 'venta' and v.id < m.id
         order by v.id desc limit 1) vs on true
      cross join lateral (
        select coalesce(public.order_sale_at(so), m.at) as at,
               case when m.kind = 'devolucion' and so.id is not null
                    then round(m.quantity * coalesce(vs.unit_cost, 0), 4) else m.total_cost end as cost
        union all
        select m.at, m.total_cost - round(m.quantity * coalesce(vs.unit_cost, 0), 4)
         where m.kind = 'devolucion' and so.id is not null) x
     where m.kind in ('venta', 'devolucion')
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
      -- D119: anular o devolver en noviembre un pedido de octubre lo saca de
      -- las ventas de octubre y su costo sale con él (cogs_parts).
      (select coalesce(round(-sum(c.cost), 2), 0) from cogs_parts c
         where c.at >= p.tf and c.at < p.tt) as cogs,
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
      -- D73 (F-283): las salidas y las utilidades que Contabilidad lleva a
      -- 5.2.08–5.2.10: el desahucio y las indemnizaciones de las liquidaciones
      -- aprobadas o pagadas, por la fecha de salida (la lista de conceptos de
      -- acct_termination_target), y la participación de utilidades y el
      -- salario digno aprobados o pagados, al 31-dic de su ejercicio
      -- (acct_profit_sharing_target). Los décimos y las vacaciones de una
      -- liquidación salen de sus provisiones, ya contadas en el costo del
      -- empleador de cada nómina: no se cuentan dos veces. Desde D68, lo que
      -- la provisión no cubre va en los libros a los roles payroll_d13,
      -- payroll_d14 y payroll_vacation y aquí no se resta, como el sueldo
      -- pendiente de D73: lo decide el contador (D84).
      (select coalesce(round(sum(l.amount), 2), 0)
         from public.employee_terminations t
         join public.employee_termination_lines l on l.termination_id = t.id
        where t.tenant_id = public.current_tenant_id() and t.status in ('approved', 'paid')
          and t.terminated_on between p.m_start and p.m_end
          and l.concept in ('desahucio', 'dismissal_indemnity', 'ineffective_dismissal_indemnity',
                            'disability_indemnity', 'vacation_art74_surcharge'))
      + (select coalesce(round(sum(r.participation_total + r.dignified_total), 2), 0)
           from public.profit_sharing_runs r
          where r.tenant_id = public.current_tenant_id() and r.status in ('approved', 'paid')
            and make_date(r.fiscal_year, 12, 31) between p.m_start and p.m_end) as settlements,
      -- F-212: la depreciación de Activos del mes. D69 (F-291): por el
      -- periodo de Activos en que se reconoció (period_id), como Contabilidad
      -- (acct_depreciation_target), y no por el mes programado: un mes cerrado
      -- no admite líneas tardías y la del mes pasado entra en el siguiente.
      (select coalesce(round(sum(l.book_amount), 2), 0) from public.asset_depreciation_lines l
         join public.depreciation_periods dp on dp.id = l.period_id
        where l.tenant_id = public.current_tenant_id() and dp.period = p.m_start) as depreciation,
      -- F-212: otros ingresos, los anticipos retenidos de las reservas.
      (select coalesce(round(sum(r.advance_retained), 2), 0) from public.reservations r
        where r.tenant_id = public.current_tenant_id() and r.advance_retained > 0
          and r.advance_retained_at >= p.tf and r.advance_retained_at < p.tt) as other_income,
      -- Lote 4 (p3): el mes ya terminó, Activos deprecia desde ese mes
      -- o antes, tiene un bien que no es terreno en uso ese mes y la
      -- depreciación del mes no está cerrada: `depreciation` todavía no la
      -- trae (va por el periodo cerrado, D69) y la pantalla lo avisa. No
      -- cambia ninguna cifra.
      (p.m_end < (now() at time zone 'America/Guayaquil')::date
        and exists (select 1 from public.asset_settings s
                     where s.tenant_id = public.current_tenant_id()
                       and s.start_period is not null and s.start_period <= p.m_start)
        and exists (select 1 from public.fixed_assets a
                      join public.asset_categories ac on ac.id = a.category_id
                     where a.tenant_id = public.current_tenant_id() and ac.fiscal_class <> 'land'
                       and a.available_for_use_on <= p.m_end
                       and (a.disposed_on is null or a.disposed_on >= p.m_start))
        and not exists (select 1 from public.depreciation_periods dp
                         where dp.tenant_id = public.current_tenant_id() and dp.period = p.m_start))
        as depreciation_pending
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
           'settlements', c.settlements,
           'depreciation', c.depreciation,
           'depreciation_pending', c.depreciation_pending,
           'operating_total', round(c.expenses_total + c.purchases_expensed + c.waste + c.adjustments + c.courtesies
                                    + c.delivery_cost + c.payroll + c.settlements + c.depreciation, 2),
           'operating_result', round(c.gross - c.vat - c.cogs - c.expenses_total - c.purchases_expensed - c.waste
                                     - c.adjustments - c.courtesies - c.delivery_cost - c.payroll - c.settlements
                                     - c.depreciation, 2),
           'other_income', c.other_income,
           'result', round(c.gross - c.vat - c.cogs - c.expenses_total - c.purchases_expensed - c.waste
                           - c.adjustments - c.courtesies - c.delivery_cost - c.payroll - c.settlements
                           - c.depreciation + c.other_income, 2)
         ) order by c.m_start), '[]'::jsonb)
    into v_months
    from calc c;
  return jsonb_build_object('ok', true, 'from', p_from, 'to', p_to, 'months', v_months);
end $$;
revoke all on function public.finance_pnl(date, date) from public, anon;
grant execute on function public.finance_pnl(date, date) to authenticated;
comment on function public.finance_pnl(date, date) is
  'H35 (docs/38 §2): el estado de resultados de gestión por mes, por la fecha de la venta y con lo no cobrado. F-212: la nómina (costo del empleador de las nóminas aprobadas o cerradas del mes), la depreciación y aparte los anticipos retenidos. D69 (F-291): la depreciación va por el periodo de Activos en que se reconoció (period_id), como Contabilidad. D73 (F-283): settlements, el desahucio y las indemnizaciones de las liquidaciones aprobadas o pagadas y la participación de utilidades y el salario digno aprobados o pagados (al 31-dic de su ejercicio). Lote 4 (p3): depreciation_pending, el mes terminó con bienes que deprecian y su periodo de Activos sin cerrar. D119: el costo de ventas de un pedido (su venta y su devolución) va al mes de su venta, como la venta; la devolución, al costo de la venta, y si volvió a otro costo (el promedio del día al anular con merma o quitar un plato ya preparado), la diferencia en el mes de la devolución. El dueño o finance.view.';

-- ---------------------------------------------------------------------
-- 3) Flujo de caja: los gastos sin perder centavos y el saldo proyectado
--    sin contarlos dos veces.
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
  v_trend_days int;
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
  -- B6.7: un pedido cobrado suma lo que pagó ese día (sin el 10 % y sin lo que
  -- ya había pagado el anticipo de su reserva)... D73 (F-258): lo cobrado
  -- queda el día que entró, también si después se devolvió entero
  -- («reembolsada») o se quitó un plato (order_cash_collected); la devolución
  -- sale el día que salió (refunds).
  charged as (
    select (coalesce(o.paid_at, o.created_at) at time zone 'America/Guayaquil')::date as day,
           coalesce(o.payment_method::text, 'otro') as method,
           public.order_cash_collected(o) as amount,
           0::numeric as advance
      from public.orders o
     where ((o.status <> 'cancelada' and o.payment_status = 'pagada') or o.payment_status = 'reembolsada')
       and coalesce(o.paid_at, o.created_at) >= v_tf and coalesce(o.paid_at, o.created_at) < v_tt
  ),
  -- ... y el anticipo entra el día que se verifica (también si después se
  -- devuelve: F-198, la devolución sale el día que sale).
  advances as (
    select (coalesce(rp.verified_at, rp.created_at) at time zone 'America/Guayaquil')::date as day,
           rp.method::text as method, rp.amount, rp.amount as advance
      from public.reservation_payments rp
     where rp.status = 'verificado'
       and coalesce(rp.verified_at, rp.created_at) >= v_tf and coalesce(rp.verified_at, rp.created_at) < v_tt
  ),
  inflow as (
    select x.day, x.method, sum(x.amount) as amount, sum(x.advance) as advance
      from (select * from charged union all select * from advances) x
     group by 1, 2
  ),
  purchases as (
    select (pu.purchased_at at time zone 'America/Guayaquil')::date as day, sum(pu.total) as amount
      from public.purchases pu
     where pu.scope = 'restaurante' and pu.voided_at is null and pu.purchased_at >= v_tf and pu.purchased_at < v_tt
     group by 1
  ),
  -- D119: cada gasto se reparte por día sin perder centavos. El día lleva lo
  -- acumulado en su mes (desde el primer día del rango) hasta ese día, menos
  -- lo acumulado hasta el día anterior: el mes suma lo mismo que
  -- expense_amount_between en Resultados (100,00 y no 3,33 × 30 = 99,90).
  expense_cum as (
    select e.id, d.day,
           public.expense_amount_between(e.id, greatest(p_from, date_trunc('month', d.day)::date), d.day) as cum
      from days d cross join public.expenses e
     where e.scope = 'restaurante'
  ),
  expenses as (
    select y.day, sum(y.amount) as amount
      from (select c.day,
                   c.cum - coalesce(lag(c.cum) over (partition by c.id, date_trunc('month', c.day) order by c.day), 0)
                     as amount
              from expense_cum c) y
     group by y.day
  ),
  drivers as (
    select (dl.driver_paid_at at time zone 'America/Guayaquil')::date as day, sum(dl.driver_cost) as amount
      from public.order_delivery dl
     where dl.driver_paid_at >= v_tf and dl.driver_paid_at < v_tt
     group by 1
  ),
  -- F-198: lo devuelto del anticipo, el día que se autorizó (efectivo o
  -- transferencia). D73 (F-258): y lo devuelto de un pedido (order_refunds),
  -- el día que salió, sin el 10 % que nunca entró como ingreso
  -- (order_refund_service).
  refunds as (
    select x.day, sum(x.amount) as amount
      from (select (q.decided_at at time zone 'America/Guayaquil')::date as day, q.amount
              from public.reservation_refund_requests q
             where q.status = 'autorizada' and q.decided_at >= v_tf and q.decided_at < v_tt
            union all
            select (f.created_at at time zone 'America/Guayaquil')::date, f.amount - public.order_refund_service(f)
              from public.order_refunds f
             where f.created_at >= v_tf and f.created_at < v_tt) x
     group by x.day
  ),
  -- D73 (F-283): la nómina cerrada en RRHH sale por su neto el último día de
  -- su mes (la fecha del asiento de acct_payroll_target), como estimación: el
  -- pago real, el IESS y las retenciones no se registran (F-216).
  payroll as (
    select (r.period + interval '1 month - 1 day')::date as day, sum(s.net) as amount
      from public.payroll_runs r
      join public.payroll_slips s on s.run_id = r.id
     where r.tenant_id = public.current_tenant_id() and r.status = 'closed'
       and (r.period + interval '1 month - 1 day')::date between p_from and p_to
     group by 1
  ),
  rows_ as (
    select d.day,
      coalesce((select jsonb_object_agg(i.method, round(i.amount, 2)) from inflow i where i.day = d.day), '{}'::jsonb) as by_method,
      coalesce((select sum(i.amount) from inflow i where i.day = d.day), 0) as inflow,
      coalesce((select sum(i.advance) from inflow i where i.day = d.day), 0) as advances,
      coalesce((select pu.amount from purchases pu where pu.day = d.day), 0) as purchases,
      coalesce((select ex.amount from expenses ex where ex.day = d.day), 0) as expenses,
      coalesce((select dr.amount from drivers dr where dr.day = d.day), 0) as drivers,
      coalesce((select rf.amount from refunds rf where rf.day = d.day), 0) as refunds,
      coalesce((select py.amount from payroll py where py.day = d.day), 0) as payroll
    from days d
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'day', x.day, 'by_method', x.by_method, 'inflow', round(x.inflow, 2), 'advances', round(x.advances, 2),
           'purchases', round(x.purchases, 2), 'expenses', round(x.expenses, 2), 'drivers', round(x.drivers, 2),
           'refunds', round(x.refunds, 2), 'payroll', round(x.payroll, 2),
           'outflow', round(x.purchases + x.expenses + x.drivers + x.refunds + x.payroll, 2),
           'net', round(x.inflow - x.purchases - x.expenses - x.drivers - x.refunds - x.payroll, 2),
           'balance', round(x.balance, 2)
         ) order by x.day), '[]'::jsonb)
    into v_days
    from (select r.*, sum(r.inflow - r.purchases - r.expenses - r.drivers - r.refunds - r.payroll)
                        over (order by r.day) as balance
            from rows_ r) x;
  -- Por cobrar: pedidos vivos sin cobrar (transferencias por verificar),
  -- menos lo que ya pagó el anticipo de su reserva (B6.7).
  select coalesce(round(sum(o.total - o.service_charge - coalesce((select sum(i.prepaid) from public.order_items i
                                                 where i.order_id = o.id and i.line_kind = 'normal'), 0)), 2), 0)
    into v_receivable
    from public.orders o where o.status <> 'cancelada' and o.payment_status <> 'pagada';
  -- Por pagar a 30 días: los gastos del restaurante que vencen y los motorizados sin pagar.
  select coalesce(round(sum(public.expense_amount_between(e.id, v_today + 1, v_today + c_horizon)), 2), 0)
    + coalesce((select round(sum(dl.driver_cost), 2) from public.order_delivery dl
                 where dl.dispatched_at is not null and dl.driver_paid_at is null and dl.driver_cost > 0), 0)
    into v_payable
    from public.expenses e where e.scope = 'restaurante';
  -- D119: el ritmo es el neto diario sin los gastos del restaurante,
  -- promedio de los últimos 28 días del rango (o de los que tenga). Los
  -- gastos tienen fecha conocida y van enteros en el por pagar: contarlos
  -- también en el ritmo los restaba dos veces en el saldo proyectado.
  select coalesce(avg((r->>'net')::numeric + (r->>'expenses')::numeric), 0), count(*)
    into v_trend, v_trend_days
    from (select r from jsonb_array_elements(v_days) r order by (r->>'day') desc limit c_trend_days) x;
  return jsonb_build_object('ok', true, 'from', p_from, 'to', p_to, 'data', v_days,
    'inflow', (select coalesce(round(sum((r->>'inflow')::numeric), 2), 0) from jsonb_array_elements(v_days) r),
    'advances', (select coalesce(round(sum((r->>'advances')::numeric), 2), 0) from jsonb_array_elements(v_days) r),
    'refunds', (select coalesce(round(sum((r->>'refunds')::numeric), 2), 0) from jsonb_array_elements(v_days) r),
    'payroll', (select coalesce(round(sum((r->>'payroll')::numeric), 2), 0) from jsonb_array_elements(v_days) r),
    'outflow', (select coalesce(round(sum((r->>'outflow')::numeric), 2), 0) from jsonb_array_elements(v_days) r),
    'net', (select coalesce(round(sum((r->>'net')::numeric), 2), 0) from jsonb_array_elements(v_days) r),
    'receivable', v_receivable, 'payable_30', v_payable,
    'daily_trend', round(v_trend, 2), 'trend_days', v_trend_days,
    'projected_30', round(v_trend * c_horizon + v_receivable - v_payable, 2));
end $$;
revoke all on function public.finance_cashflow(date, date) from public, anon;
grant execute on function public.finance_cashflow(date, date) to authenticated;
comment on function public.finance_cashflow(date, date) is
  'H35 (docs/38 §4): el flujo de caja por día. Desde B6.7 el anticipo de una reserva entra el día que se verifica (advances) y la cuenta cobrada suma solo lo que faltaba; lo por cobrar resta lo que ya pagó el anticipo. F-198: el anticipo devuelto sale el día que se autorizó la devolución (refunds), sin borrar su entrada. D73 (F-258, F-283): lo cobrado de un pedido queda el día que entró aunque después se devuelva, y su devolución sale el día que salió sin el 10 %; la nómina cerrada sale por su neto el último día de su mes (payroll), como estimación. D119: los gastos del mes suman lo de Resultados (sin redondear día por día); el ritmo diario no lleva los gastos del restaurante, que van enteros en el por pagar (trend_days, los días que promedia).';

-- ---------------------------------------------------------------------
-- 4) Pérdidas: lo devuelto, sin el 10 % de servicio.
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

  -- D119: lo devuelto va sin el 10 % de servicio (service_share), que nunca
  -- fue ingreso del restaurante: la misma cifra que sale en el flujo de caja
  -- (order_refund_service) y en los libros.
  with adj as (
    select a.kind, a.reason_code, a.quantity, a.cost, a.amount - coalesce(a.service_share, 0) as amount,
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
  'P5b: las pérdidas del rango (platos rehechos, cortesías, platos quitados con devolución y la merma de los pedidos anulados) por tipo, plato, motivo y turno; dueño o finance.view. D119: lo devuelto, sin el 10 % de servicio (como el flujo de caja).';
