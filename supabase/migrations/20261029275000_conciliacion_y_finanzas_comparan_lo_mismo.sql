-- =====================================================================
-- D69 · Lo comparable compara lo mismo (F-277, F-291, F-292; lote 1 de los
-- arreglos del 30-oct, «Contabilidad según la norma»; decisión del dueño:
-- «lo que diga la ley… revisado, contrastado y recontra revisado»).
--
-- 1) acct_reconciliation v5 = v4 (20261027600000) con dos filas que
--    comparan lo mismo de los dos lados (F-277):
--    - Ventas: «Libros» es el dinero (caja, bancos, tarjetas y por
--      identificar) de los asientos de ventas y anticipos (familia «sales»),
--      no el de la apertura, los retiros, los depósitos, los pagos ni los
--      asientos manuales; y un dato nuevo, refund_movements: lo devuelto por
--      la caja en el mes (a pedidos cobrados en otro turno y anticipos en
--      efectivo), que lo cobrado ya resta y los libros sacan por la caja.
--    - Nómina: «Libros» son 5.2.01 a 5.2.07 de los asientos de las nóminas
--      (auto_key «payroll:…»), que con D68 suman el costo del empleador; y
--      un dato nuevo, other_books: los demás gastos de personal (salidas,
--      utilidades, salario digno, lo clasificado a mano).
-- 2) finance_pnl v7 = v6 (20261027630000) con la depreciación por el
--    periodo de Activos en que se reconoció (period_id), como Contabilidad
--    (F-291): en la base del dueño, julio y agosto pasan de 753,74 y 753,74
--    a 742,91 y 764,57, lo mismo que los libros.
-- 3) acct_order_target v7 = v6 (20261027450000) con la rama «cancelada»
--    que acredita «Valores por devolver» por el total menos el anticipo
--    aplicado (F-292): el asiento cuadra.
--
-- Idempotente (create or replace) y no destructiva: no cambia ninguna fila.
-- Los permisos no cambian (las dos de la API, solo authenticated).
-- =====================================================================

-- 1) Conciliaciones.
create or replace function public.acct_reconciliation(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard  jsonb := public.acct_guard('accounting.view');
  v_month  date := public.try_date(coalesce(p->>'month', '') || '-01');
  v_entity uuid := public.acct_entity(public.try_uuid(p->>'legal_entity_id'));
  v_end    date;
  v_tf     timestamptz;
  v_tt     timestamptz;
  v_sales  record;
  v_cash   jsonb;
  v_vat    record;
  v_pay    record;
  v_drv    record;
  v_fin    record;
  v_pending int;
  v_drafts  int;
  -- D69 (F-277): lo devuelto por la caja y los gastos de personal de las
  -- nóminas frente a los demás.
  v_refunds   numeric;
  v_pay_books numeric;
  v_pay_all   numeric;
begin
  if v_guard is not null then return v_guard; end if;
  if v_month is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige el mes (AAAA-MM).');
  end if;
  v_end := (v_month + interval '1 month')::date - 1;
  v_tf := v_month::timestamp at time zone 'America/Guayaquil';
  v_tt := (v_end + 1)::timestamp at time zone 'America/Guayaquil';
  -- Ventas: lo cobrado en el mes (pedidos de las sucursales del RUC) frente
  -- a lo que entró a caja, banco y tarjetas por ventas.
  -- 6.1 B: de una cuenta solo entra lo que faltaba del anticipo; el
  -- anticipo entra el día que se verifica su pago.
  select coalesce(sum(o.total - public.order_advance_applied(o.id)), 0)
         + coalesce((select sum(p.amount) from public.reservation_payments p
                       join public.reservations r on r.id = p.reservation_id
                       join public.branches b2 on b2.id = r.branch_id
                      where b2.legal_entity_id = v_entity and p.status = 'verificado'
                        and p.verified_at >= v_tf and p.verified_at < v_tt), 0)
         -- F-187: lo devuelto del anticipo en el mes salió por la caja o el banco.
         - coalesce((select sum(q.amount) from public.reservation_refund_requests q
                       join public.branches b3 on b3.id = q.branch_id
                      where b3.legal_entity_id = v_entity and q.status = 'autorizada'
                        and q.decided_at >= v_tf and q.decided_at < v_tt), 0) as paid,
         count(*) as orders,
         coalesce(sum(o.total) filter (where o.status = 'cancelada'), 0) as cancelled
    into v_sales
    from public.orders o join public.branches b on b.id = coalesce(o.branch_id, public.default_branch_id())
   where b.legal_entity_id = v_entity and o.payment_status = 'pagada'
     and coalesce(o.paid_at, o.created_at) >= v_tf and coalesce(o.paid_at, o.created_at) < v_tt;
  -- D69 (F-277): lo devuelto por la caja en el mes, a pedidos cobrados en
  -- otro turno (con su movimiento de caja) y anticipos devueltos en
  -- efectivo. Lo cobrado ya lo resta; en los libros sale por los asientos de
  -- caja y no por los de ventas: es la diferencia esperada de esa fila.
  v_refunds := coalesce((select sum(f.amount) from public.order_refunds f
                           join public.cash_movements cm on cm.id = f.cash_movement_id
                           join public.orders o on o.id = f.order_id
                           join public.branches b on b.id = coalesce(o.branch_id, public.default_branch_id())
                          where b.legal_entity_id = v_entity and cm.created_at >= v_tf and cm.created_at < v_tt), 0)
             + coalesce((select sum(q.amount) from public.reservation_refund_requests q
                           join public.branches b on b.id = q.branch_id
                          where b.legal_entity_id = v_entity and q.status = 'autorizada' and q.method = 'efectivo'
                            and q.decided_at >= v_tf and q.decided_at < v_tt), 0);
  -- Caja: la cuenta Caja del RUC según los libros frente a la suma del
  -- último conteo de cada caja registradora; por caja, lo que lleva su
  -- marca (la apertura y los asientos manuales no la llevan).
  select jsonb_build_object(
           'books', public.acct_role_balance(v_entity, 'cash_on_hand', v_end),
           'counted_total', coalesce(sum(x.counted), 0),
           'registers', coalesce(jsonb_agg(jsonb_build_object('register_id', x.id, 'register', x.name, 'branch', x.branch,
                                                              'books', x.books, 'counted', x.counted,
                                                              'counted_at', x.counted_at)
                                           order by x.branch, x.name), '[]'::jsonb))
    into v_cash
    from (select r.id, r.name, b.name as branch,
                 coalesce((select sum(l.debit - l.credit) from public.journal_lines l
                             join public.journal_entries e on e.id = l.entry_id
                             join public.ledger_role_accounts m on m.account_id = l.account_id and m.tenant_id = e.tenant_id
                            where m.role = 'cash_on_hand' and l.cash_register_id = r.id and e.status = 'posted'
                              and e.legal_entity_id = v_entity and e.entry_date <= v_end), 0) as books,
                 (select s.counted_cash from public.cash_sessions s
                   where s.cash_register_id = r.id and s.status = 'closed' and s.closed_at < v_tt
                   order by s.closed_at desc limit 1) as counted,
                 (select s.closed_at from public.cash_sessions s
                   where s.cash_register_id = r.id and s.status = 'closed' and s.closed_at < v_tt
                   order by s.closed_at desc limit 1) as counted_at
            from public.cash_registers r join public.branches b on b.id = r.branch_id
           where b.legal_entity_id = v_entity and r.kind = 'pos') x;
  -- IVA: lo que dicen los libros frente a las facturas autorizadas menos las notas de crédito.
  select coalesce(sum(case when i.doc_type = '01' then i.tax_total else -i.tax_total end), 0) as invoiced,
         count(*) filter (where i.doc_type = '01') as invoices,
         count(*) filter (where i.doc_type = '04') as credit_notes
    into v_vat
    from public.electronic_invoices i
   where i.legal_entity_id = v_entity and i.environment = 2 and i.status = 'autorizada'
     and i.issue_date between v_month and v_end;
  -- Nómina: el gasto de personal de los libros frente al costo del empleador de las nóminas cerradas.
  select coalesce(sum(s.employer_cost), 0) as employer_cost, count(distinct r.id) as runs
    into v_pay
    from public.payroll_runs r join public.payroll_slips s on s.run_id = r.id join public.branches b on b.id = s.branch_id
   where r.tenant_id = public.current_tenant_id() and r.status = 'closed' and r.period = v_month
     and coalesce(public.try_uuid(s.snapshot->>'legal_entity_id'), b.legal_entity_id) = v_entity;
  -- D69 (F-277): de los gastos de personal de los libros (la familia de la
  -- nómina), los de 5.2.01 a 5.2.07 de los asientos de las nóminas
  -- (auto_key «payroll:<nómina>:<fecha>») son los que se comparan con el
  -- costo del empleador; las salidas, las utilidades, el salario digno y lo
  -- clasificado a mano van aparte. Por cuenta, como acct_role_movement, y
  -- sin contar dos veces una cuenta con dos roles.
  select coalesce(sum(x.amt) filter (where x.of_run), 0), coalesce(sum(x.amt), 0)
    into v_pay_books, v_pay_all
    from (select l.debit - l.credit as amt,
                 e.family = 'payroll' and e.auto_key like 'payroll:%'
                 and exists (select 1 from public.ledger_role_accounts m2
                              where m2.tenant_id = e.tenant_id and m2.account_id = l.account_id
                                and m2.role in ('payroll_salaries', 'payroll_employer_iess', 'payroll_iece_secap', 'payroll_d13',
                                    'payroll_d14', 'payroll_reserve_fund', 'payroll_vacation')) as of_run
            from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
           where e.status = 'posted' and e.legal_entity_id = v_entity and e.entry_date between v_month and v_end
             and exists (select 1 from public.ledger_role_accounts m join public.ledger_roles r on r.key = m.role
                          where m.tenant_id = e.tenant_id and m.account_id = l.account_id
                            and r.family = 'payroll' and r.expected_type = 'expense')) x;
  -- Motorizados: lo que se les debe según los libros frente a lo despachado y no pagado.
  select coalesce(sum(d.driver_cost), 0) as unpaid
    into v_drv
    from public.order_delivery d join public.orders o on o.id = d.order_id
    join public.branches b on b.id = coalesce(o.branch_id, public.default_branch_id())
   where b.legal_entity_id = v_entity and d.dispatched_at is not null and d.dispatched_at < v_tt
     and d.driver_paid_at is null and coalesce(d.driver_cost, 0) > 0;
  -- Finanzas (gestión): ingresos por fecha del pedido, con lo no cobrado, con IVA.
  select coalesce(sum(o.total - o.service_charge), 0) as revenue,
         coalesce(sum(o.total - o.service_charge) filter (where o.payment_status <> 'pagada'), 0) as unpaid,
         coalesce(sum(o.delivery_fee), 0) as delivery_fees
    into v_fin
    from public.orders o join public.branches b on b.id = coalesce(o.branch_id, public.default_branch_id())
   where b.legal_entity_id = v_entity and o.status <> 'cancelada'
     and public.order_sale_at(o) >= v_tf and public.order_sale_at(o) < v_tt;
  select count(*) into v_drafts from public.journal_entries
   where legal_entity_id = v_entity and status = 'draft' and entry_date between v_month and v_end;
  v_pending := coalesce((select (last_sync_result->>'error_count')::int from public.accounting_settings
                          where tenant_id = public.current_tenant_id()), 0);
  return jsonb_build_object('ok', true, 'legal_entity_id', v_entity, 'month', to_char(v_month, 'YYYY-MM'),
    'drafts', v_drafts, 'sync_errors', v_pending,
    'sales', jsonb_build_object('paid', v_sales.paid, 'orders', v_sales.orders, 'cancelled_paid', v_sales.cancelled,
      -- D69 (F-277): el dinero (caja, bancos, tarjetas, por identificar) de
      -- los asientos de ventas y anticipos (familia «sales»), no el de la
      -- apertura, los retiros, los depósitos ni los asientos manuales.
      'books', (select coalesce(sum(l.debit - l.credit), 0)
                  from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
                 where e.status = 'posted' and e.legal_entity_id = v_entity and e.family = 'sales'
                   and e.entry_date between v_month and v_end
                   and exists (select 1 from public.ledger_role_accounts m
                                where m.tenant_id = e.tenant_id and m.account_id = l.account_id
                                  and m.role in ('cash_on_hand', 'bank', 'card_receivables', 'unidentified_receipts'))),
      'refund_movements', v_refunds,
      'revenue', -(public.acct_role_movement(v_entity, 'sales_revenue_taxed', v_month, v_end)
                   + public.acct_role_movement(v_entity, 'sales_revenue_zero', v_month, v_end)
                   + public.acct_role_movement(v_entity, 'sales_revenue_exempt', v_month, v_end)
                   + public.acct_role_movement(v_entity, 'delivery_revenue', v_month, v_end)),
      'vat', -public.acct_role_movement(v_entity, 'vat_payable', v_month, v_end)),
    'cash', v_cash,
    'vat', jsonb_build_object('books', -public.acct_role_movement(v_entity, 'vat_payable', v_month, v_end),
      'invoiced', v_vat.invoiced, 'invoices', v_vat.invoices, 'credit_notes', v_vat.credit_notes),
    'payroll', jsonb_build_object('employer_cost', v_pay.employer_cost, 'runs', v_pay.runs,
      'books', v_pay_books, 'other_books', v_pay_all - v_pay_books),
    'drivers', jsonb_build_object('unpaid', v_drv.unpaid,
      'payable', public.acct_role_balance(v_entity, 'drivers_payable', v_end)),
    'finance', jsonb_build_object('revenue', v_fin.revenue, 'unpaid', v_fin.unpaid, 'delivery_fees', v_fin.delivery_fees,
      'books_revenue', -(public.acct_role_movement(v_entity, 'sales_revenue_taxed', v_month, v_end)
                         + public.acct_role_movement(v_entity, 'sales_revenue_zero', v_month, v_end)
                         + public.acct_role_movement(v_entity, 'sales_revenue_exempt', v_month, v_end)
                         + public.acct_role_movement(v_entity, 'delivery_revenue', v_month, v_end)),
      'books_vat', -public.acct_role_movement(v_entity, 'vat_payable', v_month, v_end),
      'books_returns', public.acct_role_movement(v_entity, 'sales_returns', v_month, v_end)),
    'suspense', jsonb_build_object(
      'cash_unclassified', public.acct_role_balance(v_entity, 'cash_unclassified', v_end),
      'expense_unclassified', public.acct_role_balance(v_entity, 'expense_unclassified', v_end),
      'unidentified_receipts', public.acct_role_balance(v_entity, 'unidentified_receipts', v_end)));
end $$;
revoke all on function public.acct_reconciliation(jsonb) from public, anon;
grant execute on function public.acct_reconciliation(jsonb) to authenticated;
comment on function public.acct_reconciliation(jsonb) is
  'G16b v5 (D69; F-277): los libros frente a lo que pasó en un mes de un RUC. Ventas: el dinero de los asientos de ventas y anticipos frente a lo cobrado, con lo devuelto por la caja aparte (refund_movements); nómina: 5.2.01 a 5.2.07 de los asientos de las nóminas frente al costo del empleador, con los demás gastos de personal aparte (other_books). Pide accounting.view.';

-- 2) Finanzas → Resultados.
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
comment on function public.finance_pnl(date, date) is
  'H35 v7 (D69; F-291): el estado de resultados de gestión por mes. La depreciación va por el periodo de Activos en que se reconoció (period_id), como Contabilidad. Pide permiso de Finanzas (finance_guard).';

-- 3) El asiento de un pedido.
create or replace function public.acct_order_target(p_order uuid)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_tolerance constant numeric := 0.05;
  v_o      public.orders%rowtype;
  v_inv    public.electronic_invoices%rowtype;
  v_branch uuid;
  v_bname  text;
  v_entity uuid;
  v_date   date;
  v_code   text;
  v_money  text;
  v_reg    uuid;
  v_lines  jsonb := '[]'::jsonb;
  v_warn   jsonb := '[]'::jsonb;
  v_l      record;
  v_ref    record;
  v_sum    numeric := 0;
  v_tax    numeric := 0;
  v_diff   numeric;
  -- P6a: lo devuelto al quitar platos (todo y lo que salió por un movimiento
  -- de caja de otro turno) y, con factura, lo que cubren sus notas de crédito.
  v_refunded  numeric := 0;
  v_mov       numeric := 0;
  v_nc_total  numeric := 0;
  v_uncovered numeric := 0;
  v_full_mov  boolean := false;
  v_loss_key  text;
  -- 6.1 B: lo que el anticipo de la reserva ya pagó (entró antes, por su pago).
  v_adv       numeric := public.order_advance_applied(p_order);
  -- F-136: la parte del servicio devuelta al quitar platos (no la cubre una
  -- nota de crédito: la nota no lleva propina).
  v_shares    numeric := 0;
begin
  select * into v_o from public.orders where id = p_order;
  if not found then
    return null;
  end if;
  v_branch := coalesce(v_o.branch_id, public.default_branch_id());
  select b.legal_entity_id, b.name into v_entity, v_bname from public.branches b where b.id = v_branch;
  v_date := (coalesce(v_o.paid_at, v_o.created_at) at time zone 'America/Guayaquil')::date;
  v_code := upper(left(v_o.id::text, 8));
  select coalesce(sum(r.amount), 0), coalesce(sum(r.amount) filter (where r.cash_movement_id is not null), 0)
    into v_refunded, v_mov
    from public.order_refunds r where r.order_id = p_order and r.kind = 'partial';
  select coalesce(sum(a.service_share), 0) into v_shares
    from public.order_adjustments a where a.order_id = p_order and a.kind = 'removal' and a.status = 'aplicado';
  -- F-24: con una factura autorizada en producción, la venta y su IVA se
  -- quedan declarados aunque se devuelva el dinero; lo devuelto sin nota de
  -- crédito es pérdida (consumidor final) o devolución en ventas (con datos,
  -- mientras la nota no se autoriza).
  select * into v_inv from public.electronic_invoices i
   where i.order_id = p_order and i.doc_type = '01' and i.environment = 2 and i.status = 'autorizada'
   order by i.created_at desc limit 1;
  if v_inv.id is not null then
    v_nc_total := coalesce((select sum(n.total) from public.electronic_invoices n
                             where n.modifies_invoice_id = v_inv.id and n.doc_type = '04'
                               and n.environment = 2 and n.status = 'autorizada'), 0);
    v_loss_key := case when v_inv.buyer_id_type = '07' then 'service_losses' else 'sales_returns' end;
  end if;
  if v_o.payment_status = 'pagada' then
    v_money := case when v_o.cash_session_id is not null or v_o.payment_method = 'efectivo' then 'cash_on_hand'
                    when v_o.payment_method = 'transferencia' then 'bank'
                    when v_o.payment_method = 'tarjeta' then 'card_receivables'
                    else 'unidentified_receipts' end;
    v_reg := case when v_money = 'cash_on_hand'
                  then (select s.cash_register_id from public.cash_sessions s where s.id = v_o.cash_session_id) end;
    if v_o.cash_session_id is not null and v_o.payment_method <> 'efectivo' then
      v_warn := v_warn || to_jsonb(format(
        'El pedido %s se cobró en efectivo en un turno y después cambió a %s: la caja lo sigue esperando; si el dinero llegó por otro medio, reclasifica la diferencia del cierre.',
        v_code, v_o.payment_method));
    elsif v_money = 'unidentified_receipts' then
      v_warn := v_warn || to_jsonb(format('El pedido %s está cobrado sin forma de pago: queda en «cobros por identificar».', v_code));
    end if;
    -- Lo que entró: el total de hoy más lo que se devolvió desde otro turno
    -- (ese movimiento salda «valores por devolver»).
    v_lines := v_lines || jsonb_build_object('key', v_money, 'branch_id', v_branch, 'register_id', v_reg,
                                             'amt', v_o.total + v_mov - v_adv);
    if v_mov > 0 then
      v_lines := v_lines || jsonb_build_object('key', 'customer_refunds_payable', 'branch_id', v_branch, 'amt', -v_mov);
    end if;
    if v_o.status = 'cancelada' then
      -- F-292 (D69): el anticipo aplicado sigue en «Anticipos de clientes»
      -- (2.1.16; lo mueven la devolución o lo retenido de la reserva): aquí se
      -- debe solo lo que cobró el pedido, lo mismo que entró arriba.
      v_lines := v_lines || jsonb_build_object('key', 'customer_refunds_payable', 'branch_id', v_branch,
                                               'amt', -(v_o.total - v_adv));
    elsif v_o.order_type = 'reserva' and not public.order_was_delivered(v_o) then
      -- R4 (21-oct): el anticipo de una reserva que todavía no se consume es un
      -- pasivo; no hay venta ni IVA hasta que se entrega y se factura. Al
      -- entregarla, el motor deja la diferencia el día del cambio: el anticipo
      -- pasa a ventas e IVA, con la fecha de la factura. P5: «entregada» es
      -- que alguna vez se entregó; un plato rehecho (vuelve a preparación) no
      -- la regresa a anticipo.
      v_lines := v_lines || jsonb_build_object('key', 'customer_advances', 'branch_id', v_branch,
                                               'amt', -(v_o.total - v_adv));
    else
      -- 6.1 B: lo que pagó el anticipo sale de «Anticipos de clientes».
      if v_adv > 0 then
        v_lines := v_lines || jsonb_build_object('key', 'customer_advances', 'branch_id', v_branch, 'amt', v_adv);
      end if;
      -- Con una factura autorizada en producción, sus cifras (los libros = lo
      -- declarado), menos sus notas de crédito autorizadas.
      if v_inv.id is not null then
        for v_l in select l.main_code, l.rate_code, l.tax_base, l.tax_value
                     from public.electronic_invoice_lines l where l.invoice_id = v_inv.id loop
          v_lines := v_lines || jsonb_build_object(
            'key', public.acct_revenue_role(case when v_l.main_code = 'ENVIO' then 'delivery' else 'item' end, v_l.rate_code),
            'branch_id', v_branch, 'amt', -v_l.tax_base);
          v_sum := v_sum + v_l.tax_base;
          v_tax := v_tax + v_l.tax_value;
        end loop;
        for v_l in select l.main_code, l.rate_code, l.tax_base, l.tax_value
                     from public.electronic_invoice_lines l
                     join public.electronic_invoices n on n.id = l.invoice_id
                    where n.modifies_invoice_id = v_inv.id and n.doc_type = '04'
                      and n.environment = 2 and n.status = 'autorizada' loop
          v_lines := v_lines || jsonb_build_object(
            'key', public.acct_revenue_role(case when v_l.main_code = 'ENVIO' then 'delivery' else 'item' end, v_l.rate_code),
            'branch_id', v_branch, 'amt', v_l.tax_base);
          v_sum := v_sum - v_l.tax_base;
          v_tax := v_tax - v_l.tax_value;
        end loop;
        v_uncovered := greatest(v_refunded - v_shares - v_nc_total, 0);
        if v_uncovered > 0 then
          v_lines := v_lines || jsonb_build_object('key', v_loss_key, 'branch_id', v_branch, 'amt', v_uncovered);
          if v_loss_key = 'sales_returns' then
            v_warn := v_warn || to_jsonb(format(
              'El pedido %s devolvió %s y su nota de crédito no está autorizada: el IVA se ajusta al autorizarla.',
              v_code, v_uncovered));
          end if;
        end if;
        if v_inv.tip is distinct from v_o.service_charge
           and v_inv.tip is distinct from v_o.service_charge + v_shares then
          v_warn := v_warn || to_jsonb(format(
            'La factura del pedido %s lleva %s de servicio y el pedido %s: revísalo con el contador.',
            v_code, v_inv.tip, v_o.service_charge));
        end if;
      else
        for v_l in select * from public.order_tax_lines(p_order, v_date) loop
          if v_l.rate is null then
            raise exception 'No hay una tarifa de IVA vigente el % para el pedido %.', to_char(v_date, 'DD/MM/YYYY'), v_code
              using errcode = 'P0001';
          end if;
          v_lines := v_lines || jsonb_build_object('key', public.acct_revenue_role(v_l.kind, v_l.rate_code),
                                                   'branch_id', v_branch, 'amt', -v_l.base);
          v_sum := v_sum + v_l.base;
          v_tax := v_tax + v_l.tax;
        end loop;
      end if;
      if v_tax <> 0 then
        v_lines := v_lines || jsonb_build_object('key', 'vat_payable', 'branch_id', v_branch, 'amt', -v_tax);
      end if;
      -- F-136: el servicio no es venta: se debe al personal.
      if v_o.service_charge > 0 then
        v_lines := v_lines || jsonb_build_object('key', 'service_charge_payable', 'branch_id', v_branch,
                                                 'amt', -v_o.service_charge);
      end if;
      -- El centavo: lo cobrado menos la suma de las líneas (docs/22 §3.9).
      v_diff := v_o.total - v_o.service_charge + v_uncovered - v_sum - v_tax;
      if v_diff <> 0 then
        v_lines := v_lines || jsonb_build_object('key', 'rounding_differences', 'branch_id', v_branch, 'amt', -v_diff);
        if abs(v_diff) > c_tolerance then
          v_warn := v_warn || to_jsonb(format('El pedido %s no cuadra con sus platos por %s: revísalo.', v_code, v_diff));
        end if;
      end if;
    end if;
  elsif v_o.payment_status = 'reembolsada' then
    if v_o.payment_method = 'efectivo' then
      select e.cash_session_id, e.at into v_ref from public.order_events e
       where e.order_id = p_order and e.event = 'pago' and e.to_payment = 'reembolsada'
       order by e.at desc limit 1;
      v_full_mov := v_ref.cash_session_id is not null
        and exists (select 1 from public.cash_sessions s
                     where s.id = v_ref.cash_session_id and s.status = 'closed' and s.closed_at <= v_ref.at);
      if v_full_mov or v_mov > 0 then
        v_reg := (select s.cash_register_id from public.cash_sessions s
                   where s.id = coalesce(v_ref.cash_session_id, v_o.cash_session_id));
        v_lines := jsonb_build_array(
          jsonb_build_object('key', 'cash_on_hand', 'branch_id', v_branch, 'register_id', v_reg,
                             'amt', case when v_full_mov then v_o.total else 0 end + v_mov),
          jsonb_build_object('key', 'customer_refunds_payable', 'branch_id', v_branch,
                             'amt', -(case when v_full_mov then v_o.total else 0 end + v_mov)));
      end if;
    end if;
    -- F-24: lo facturado en producción se queda; lo que su nota de crédito
    -- no cubre es pérdida (consumidor final) o devolución en ventas.
    if v_inv.id is not null then
      for v_l in select l.main_code, l.rate_code, sum(l.tax_base * l.sg) as tax_base,
                        sum(l.tax_value * l.sg) as tax_value
                   from (select x.main_code, x.rate_code, x.tax_base, x.tax_value,
                                case when x.invoice_id = v_inv.id then 1 else -1 end as sg
                           from public.electronic_invoice_lines x
                          where x.invoice_id = v_inv.id
                             or x.invoice_id in (select n.id from public.electronic_invoices n
                                                  where n.modifies_invoice_id = v_inv.id and n.doc_type = '04'
                                                    and n.environment = 2 and n.status = 'autorizada')) l
                  group by l.main_code, l.rate_code loop
        continue when v_l.tax_base = 0 and v_l.tax_value = 0;
        v_lines := v_lines || jsonb_build_object(
          'key', public.acct_revenue_role(case when v_l.main_code = 'ENVIO' then 'delivery' else 'item' end, v_l.rate_code),
          'branch_id', v_branch, 'amt', -v_l.tax_base);
        v_sum := v_sum + v_l.tax_base;
        v_tax := v_tax + v_l.tax_value;
      end loop;
      if v_tax <> 0 then
        v_lines := v_lines || jsonb_build_object('key', 'vat_payable', 'branch_id', v_branch, 'amt', -v_tax);
      end if;
      if v_sum + v_tax <> 0 then
        v_lines := v_lines || jsonb_build_object('key', v_loss_key, 'branch_id', v_branch, 'amt', v_sum + v_tax);
        if v_loss_key = 'sales_returns' then
          v_warn := v_warn || to_jsonb(format(
            'El pedido %s se devolvió y su nota de crédito no está autorizada: el IVA se ajusta al autorizarla.', v_code));
        end if;
      end if;
    end if;
  end if;
  return jsonb_build_object('entity', v_entity, 'branch', v_branch, 'family', 'sales', 'group', 'sales:' || v_branch,
    'memo', 'Ventas cobradas y cambios del {date} · ' || coalesce(v_bname, ''), 'date', v_date,
    'change_date', (select (max(e.at) at time zone 'America/Guayaquil')::date from public.order_events e
                     where e.order_id = p_order),
    'lines', v_lines,
    'state', jsonb_build_object('code', v_code, 'total', v_o.total, 'advance', v_adv, 'method', v_o.payment_method,
                                'payment_status', v_o.payment_status, 'status', v_o.status,
                                'paid_at', v_o.paid_at, 'warnings', v_warn));
end $$;
revoke all on function public.acct_order_target(uuid) from public, anon, authenticated;
comment on function public.acct_order_target(uuid) is
  'G16b v7 (D69; F-292): el asiento de un pedido cobrado, cancelado o devuelto. Cancelado con anticipo aplicado: «Valores por devolver» por el total menos el anticipo (el anticipo sigue en 2.1.16). Interna.';
