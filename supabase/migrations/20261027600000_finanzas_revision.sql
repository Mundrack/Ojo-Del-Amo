-- =====================================================================
-- Revisión a detalle de Finanzas (pedido del dueño, 25-oct; arreglos del
-- 27-oct): F-209, F-210, F-211 y F-213 (F-208 está en TypeScript)
--
-- - F-209: los «platos necesarios» del punto de equilibrio dividían la venta
--   neta necesaria (sin IVA) para el precio promedio CON IVA: en régimen
--   general salían de menos (el caso de docs/38: 46 en vez de 53). Ahora el
--   precio va sin IVA con la misma proporción que el estado de resultados.
-- - F-213: el punto de equilibrio no contaba las mermas, las cortesías ni los
--   ajustes del inventario: a la venta «necesaria» el resultado quedaba en
--   negativo. Ahora entran con los costos del mes.
-- - F-210: la proyección del mes sumaba el 10 % de servicio (F-136 lo quitó
--   de las ventas, no de la proyección).
-- - F-211: una reserva contaba en el Resumen y el Diario el día que se hizo
--   (created_at) y en Resultados y Proyección el día de la reserva
--   (order_sale_at). Ahora todas las pantallas usan order_sale_at; el detalle
--   del día y la conciliación (Finanzas frente a los libros) también, y sin
--   el servicio.
--
-- Idempotente y no destructiva.
-- =====================================================================

-- F-211: el día de la venta es el de la reserva (order_sale_at), como en Resultados.
create or replace function public.daily_points(p_from date, p_to date)
returns table (day date, revenue numeric, collected numeric, purchases numeric, orders_count integer)
language sql stable security definer
set search_path = public
as $$
  with days as (
    select d::date as day from generate_series(p_from, p_to, interval '1 day') d
  ),
  o as (
    select (public.order_sale_at(x) at time zone 'America/Guayaquil')::date as day,
           -- F-136: sin el servicio (se debe al personal).
           sum(x.total - x.service_charge) as revenue,
           sum(x.total - x.service_charge) filter (where x.payment_status = 'pagada') as collected,
           count(*)::int as n
    from public.orders x
    where x.status <> 'cancelada'
      and public.order_sale_at(x) >= (p_from::timestamp at time zone 'America/Guayaquil')
      and public.order_sale_at(x) <  ((p_to + 1)::timestamp at time zone 'America/Guayaquil')
    group by 1
  ),
  p as (
    select (purchased_at at time zone 'America/Guayaquil')::date as day, sum(total) as purchases
    from public.purchases
    where scope = 'restaurante' and voided_at is null
      and purchased_at >= (p_from::timestamp at time zone 'America/Guayaquil')
      and purchased_at <  ((p_to + 1)::timestamp at time zone 'America/Guayaquil')
    group by 1
  )
  select days.day,
         coalesce(o.revenue, 0), coalesce(o.collected, 0), coalesce(p.purchases, 0), coalesce(o.n, 0)
  from days
  left join o on o.day = days.day
  left join p on p.day = days.day
  -- DR34 (B9.1): el dueño, quien ve las finanzas (finance_guard) o quien
  -- administra los gastos (Gastos suma con esto las compras del mes).
  where (public.finance_guard() is null or public.has_tenant_permission('expenses.manage'))
  order by days.day;
$$;
revoke all on function public.daily_points(date, date) from public, anon;
grant execute on function public.daily_points(date, date) to authenticated;

-- F-211: el desglose de un rango, con el mismo día de venta.
create or replace function public.finance_range_breakdown(p_from date, p_to date)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  -- Igual que MAX_RANGE_DAYS de lib/validation.ts: 400 días contando ambos extremos.
  c_max_days constant int := 400;
  v_from timestamptz;
  v_to   timestamptz;
  v_out  jsonb;
begin
  -- DR34 (B9.1): el dueño o quien ve las finanzas (finance_guard).
  if public.finance_guard() is not null then
    return public.finance_guard();
  end if;
  if p_from is null or p_to is null or p_from > p_to or p_to - p_from + 1 > c_max_days then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El rango de fechas no es válido (máximo 400 días).');
  end if;
  v_from := p_from::timestamp at time zone 'America/Guayaquil';
  v_to := (p_to + 1)::timestamp at time zone 'America/Guayaquil';
  with o as (
    -- F-136: sin el servicio (se debe al personal).
    select x.order_type::text as type, coalesce(x.payment_method::text, 'pendiente') as payment,
           x.total - x.service_charge as total
      from public.orders x
     -- F-211: por el día de la venta (la reserva, por su fecha).
     where x.status <> 'cancelada' and public.order_sale_at(x) >= v_from and public.order_sale_at(x) < v_to
  ),
  p as (
    select total from public.purchases
     where scope = 'restaurante' and voided_at is null and purchased_at >= v_from and purchased_at < v_to
  )
  select jsonb_build_object(
    'ok', true,
    'revenue', coalesce((select sum(total) from o), 0),
    'orders', (select count(*) from o),
    'by_type', coalesce((
      select jsonb_agg(jsonb_build_object('key', type, 'orders', n, 'total', t) order by t desc)
        from (select type, count(*) as n, sum(total) as t from o group by type) g
    ), '[]'::jsonb),
    'by_payment', coalesce((
      select jsonb_agg(jsonb_build_object('key', payment, 'orders', n, 'total', t) order by t desc)
        from (select payment, count(*) as n, sum(total) as t from o group by payment) g
    ), '[]'::jsonb),
    'stock', coalesce((select sum(total) from p), 0),
    'purchases', (select count(*) from p)
  ) into v_out;
  return v_out;
end $$;
revoke all on function public.finance_range_breakdown(date, date) from public, anon;
grant execute on function public.finance_range_breakdown(date, date) to authenticated;

-- F-211: el detalle de un día, con el mismo día de venta y sin el servicio (como la tarjeta).
create or replace function public.finance_day_detail(p_day date)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_from timestamptz;
  v_to   timestamptz;
begin
  -- DR34 (B9.1): el dueño o quien ve las finanzas (finance_guard).
  if public.finance_guard() is not null then
    return public.finance_guard();
  end if;
  if p_day is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta el día.');
  end if;
  v_from := p_day::timestamp at time zone 'America/Guayaquil';
  v_to := (p_day + 1)::timestamp at time zone 'America/Guayaquil';
  return jsonb_build_object(
    'ok', true,
    -- Sin teléfono, dirección, factura ni alergias: no hacen falta para cuadrar el día.
    'orders', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', x.id, 'created_at', x.created_at, 'customer_name', x.customer_name,
               'table_number', x.table_number, 'order_type', x.order_type,
               'payment_status', x.payment_status, 'payment_method', x.payment_method,
               'status', x.status, 'total', x.total - x.service_charge) order by x.created_at)
        from public.orders x
       where x.status <> 'cancelada' and public.order_sale_at(x) >= v_from and public.order_sale_at(x) < v_to
    ), '[]'::jsonb),
    'purchases', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', id, 'item_name', item_name, 'quantity', quantity, 'unit', unit,
               'total', total, 'purchased_at', purchased_at) order by purchased_at)
        from public.purchases
       where scope = 'restaurante' and voided_at is null and purchased_at >= v_from and purchased_at < v_to
    ), '[]'::jsonb)
  );
end $$;
revoke all on function public.finance_day_detail(date) from public, anon;
grant execute on function public.finance_day_detail(date) to authenticated;

-- F-209 y F-213: el punto de equilibrio con todos los costos del mes y el plato sin IVA.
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
           + (v_row->>'delivery_cost')::numeric + v_losses;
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

-- F-210: la proyección sin el 10 % de servicio.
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
  -- F-210: sin el servicio (se debe al personal), como las ventas.
  select coalesce(round(sum(o.total - o.service_charge), 2), 0) into v_actual
    from public.orders o
   where o.status <> 'cancelada'
     and public.order_sale_at(o) >= (v_m::timestamp at time zone 'America/Guayaquil')
     and public.order_sale_at(o) <  ((v_cut + 1)::timestamp at time zone 'America/Guayaquil');
  -- El patrón: cada día de las últimas 8 semanas antes del corte (con los días en 0).
  with days as (
    select g::date as day from generate_series((v_cut - c_weeks * 7 + 1)::timestamp, v_cut::timestamp, interval '1 day') g
  ),
  daily as (
    select d.day, extract(dow from d.day)::int as dow,
           coalesce((select sum(o.total - o.service_charge) from public.orders o
                      where o.status <> 'cancelada'
                        and public.order_sale_at(o) >= (d.day::timestamp at time zone 'America/Guayaquil')
                        and public.order_sale_at(o) <  ((d.day + 1)::timestamp at time zone 'America/Guayaquil')), 0) as revenue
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

-- F-211: en la conciliación, Finanzas con el día de la venta y sin el servicio.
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
      'books', public.acct_role_movement(v_entity, 'cash_on_hand', v_month, v_end)
             + public.acct_role_movement(v_entity, 'bank', v_month, v_end)
             + public.acct_role_movement(v_entity, 'card_receivables', v_month, v_end)
             + public.acct_role_movement(v_entity, 'unidentified_receipts', v_month, v_end),
      'revenue', -(public.acct_role_movement(v_entity, 'sales_revenue_taxed', v_month, v_end)
                   + public.acct_role_movement(v_entity, 'sales_revenue_zero', v_month, v_end)
                   + public.acct_role_movement(v_entity, 'sales_revenue_exempt', v_month, v_end)
                   + public.acct_role_movement(v_entity, 'delivery_revenue', v_month, v_end)),
      'vat', -public.acct_role_movement(v_entity, 'vat_payable', v_month, v_end)),
    'cash', v_cash,
    'vat', jsonb_build_object('books', -public.acct_role_movement(v_entity, 'vat_payable', v_month, v_end),
      'invoiced', v_vat.invoiced, 'invoices', v_vat.invoices, 'credit_notes', v_vat.credit_notes),
    'payroll', jsonb_build_object('employer_cost', v_pay.employer_cost, 'runs', v_pay.runs,
      'books', (select coalesce(sum(public.acct_role_movement(v_entity, r.key, v_month, v_end)), 0)
                  from public.ledger_roles r where r.family = 'payroll' and r.expected_type = 'expense')),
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
