-- =====================================================================
-- Finanzas e Inicio con una sola regla (D71, D72, D73; F-258, F-283,
-- F-304, F-305, F-310; 29-oct)
-- =====================================================================
-- Lo que la revisión E3/E4a/E5 encontró en las cifras de Finanzas:
--
-- · F-310 (D71): el «Pendiente» del Inicio (ventas − cobrado de
--   `daily_points`) contaba como por cobrar lo que ya pagó el anticipo de
--   una reserva, mientras el flujo de caja lo resta del por cobrar.
-- · F-304 y F-305 (D72): la utilidad, el margen, la meta y la salud del
--   Resumen y del Inicio usaban las ventas con IVA y no restaban la nómina
--   de RRHH, que Resultados sí resta. `daily_points` no traía ninguna de
--   las dos.
-- · F-258 (D73): `finance_cashflow` borraba hacia atrás lo devuelto de un
--   pedido: solo contaba lo cobrado que sigue «pagada» y no cancelado, y
--   sus devoluciones eran solo las de anticipos. Un pedido devuelto hoy
--   desaparecía de las entradas del día en que se cobró y no salía hoy (el
--   gemelo de F-198; sonda `ordenes-dinero-stock-6`).
-- · F-283 (D73): Resultados no restaba las liquidaciones (desahucio,
--   indemnizaciones) ni las utilidades y el salario digno, que Contabilidad
--   lleva a 5.2.08–5.2.10, y el flujo no tenía ningún sueldo.
--
-- Qué cambia:
-- 1) Tres funciones internas, sin EXECUTE para la API:
--    · `order_refund_service(order_refunds)`: el 10 % de servicio que va
--      dentro de una devolución (la del pedido entero: su `service_charge`,
--      que no cambia al anular; la de un plato: el `service_share` que
--      guardó `order_remove_item`).
--    · `order_service_collected(orders)`: el 10 % que entró con el cobro
--      de un pedido (el de hoy más el de cada plato quitado después).
--    · `order_cash_collected(orders)`: lo que entró a la caja por un pedido
--      el día que se cobró, sin el 10 % y sin lo que ya pagó el anticipo,
--      con lo devuelto después al quitar un plato sumado de vuelta.
-- 2) `daily_points` v9 (cambia el tipo de retorno: drop + create): gana
--    `vat` (`finance_vat_between`, la regla de la factura) y `payroll` (la
--    nómina aprobada o cerrada del mes, la regla de `finance_pnl`,
--    prorrateada por día; solo para quien ve Finanzas); `collected` suma
--    también lo que ya pagó el anticipo de las cuentas sin cobrar (D71).
-- 3) `orders_kpis` v2: «Cobrado hoy» con la suma y el predicado de
--    `finance_cashflow` v7 (D50 sigue valiendo: «Cobrado hoy» − el 10 % =
--    entradas del flujo).
-- 4) `finance_cashflow` v7: lo cobrado queda el día que entró aunque
--    después se devuelva; cada devolución de un pedido sale el día que se
--    autorizó, sin el 10 %; la nómina cerrada sale por su neto el último día
--    de su mes, como estimación (columna `payroll`).
-- 5) `finance_pnl` v8: la línea `settlements` («Salidas y utilidades»),
--    sobre la v7 de D69 (`20261029275000`), que el lote de Contabilidad
--    definió antes (D84).
--
-- Idempotente (create or replace; drop if exists de la única cuyo retorno
-- cambia) y no destructiva: no cambia datos. Se revierte con una migración
-- nueva que vuelva a crear `daily_points` v8 y `orders_kpis` v1
-- (`20261029120000`), `finance_cashflow` v6 (`20261027590000`) y
-- `finance_pnl` v7 (la de D69, `20261029275000`), y borre las tres
-- internas.
-- =====================================================================

-- 1) Las tres internas.

-- El 10 % dentro de una devolución de un pedido.
create or replace function public.order_refund_service(f public.order_refunds)
returns numeric
language sql stable security definer
set search_path = public
as $$
  select case
    -- El pedido entero devuelve su total con el servicio; anularlo no lo cambia.
    when f.kind = 'full' then coalesce((select o.service_charge from public.orders o where o.id = f.order_id), 0)
    -- Un plato quitado: la parte del servicio que guardó order_remove_item.
    else coalesce((select sum(a.service_share) from public.order_adjustments a
                     join public.refund_requests q on q.id = a.refund_request_id
                    where a.order_id = f.order_id and a.kind = 'removal' and q.refund_id = f.id), 0)
  end;
$$;
revoke all on function public.order_refund_service(public.order_refunds) from public, anon, authenticated;
comment on function public.order_refund_service(public.order_refunds) is
  'D73 (F-258): el 10 % de servicio dentro de una devolución de un pedido (la completa: el service_charge del pedido; la de un plato: el service_share de su ajuste). Interna: la usan finance_cashflow, order_service_collected y order_cash_collected.';

-- El 10 % que entró con el cobro de un pedido.
create or replace function public.order_service_collected(o public.orders)
returns numeric
language sql stable security definer
set search_path = public
as $$
  select o.service_charge
       + coalesce((select sum(public.order_refund_service(f)) from public.order_refunds f
                    where f.order_id = o.id and f.kind = 'partial'), 0);
$$;
revoke all on function public.order_service_collected(public.orders) from public, anon, authenticated;
comment on function public.order_service_collected(public.orders) is
  'D73 (F-258): el 10 % de servicio que entró con el cobro de un pedido: el de hoy más la parte del servicio de cada plato quitado después. Interna: la usa orders_kpis.';

-- Lo que entró a la caja por un pedido el día que se cobró.
create or replace function public.order_cash_collected(o public.orders)
returns numeric
language sql stable security definer
set search_path = public
as $$
  -- D73 (F-258): sin el 10 % (order_net_sale), sin lo que ya pagó el anticipo
  -- (order_advance_applied) y con lo que después se devolvió al quitar un
  -- plato sumado de vuelta: esa devolución sale el día que salió.
  select public.order_net_sale(o) - public.order_advance_applied(o.id)
       + coalesce((select sum(f.amount - public.order_refund_service(f)) from public.order_refunds f
                    where f.order_id = o.id and f.kind = 'partial'), 0);
$$;
revoke all on function public.order_cash_collected(public.orders) from public, anon, authenticated;
comment on function public.order_cash_collected(public.orders) is
  'D73 (F-258): lo que entró a la caja por un pedido el día que se cobró, sin el 10 % y sin lo que ya pagó el anticipo, con lo devuelto después al quitar un plato sumado de vuelta. Interna: la usan finance_cashflow y orders_kpis (D50: dicen lo mismo).';

-- 2) daily_points v9: la v8 (D50, 20261029120000) con lo cobrado de D71, y el
--    IVA y la nómina de D72. Cambia el tipo de retorno: se borra y se crea.
drop function if exists public.daily_points(date, date);
create function public.daily_points(p_from date, p_to date)
returns table (day date, revenue numeric, collected numeric, purchases numeric, orders_count integer,
               vat numeric, payroll numeric)
language sql stable security definer
set search_path = public
as $$
  with days as (
    select d::date as day from generate_series(p_from, p_to, interval '1 day') d
  ),
  o as (
    select (public.order_sale_at(x) at time zone 'America/Guayaquil')::date as day,
           -- F-136: sin el servicio (se debe al personal); D50: order_net_sale.
           sum(public.order_net_sale(x)) as revenue,
           -- D71 (F-310): lo cobrado de las ventas del día: las cuentas pagadas
           -- enteras y, de las que faltan, lo que ya pagó el anticipo (la regla
           -- del por cobrar de finance_cashflow). Los dos coalesce: un día con
           -- anticipo y sin cobros no da null.
           coalesce(sum(public.order_net_sale(x)) filter (where x.payment_status = 'pagada'), 0)
             + coalesce(sum(public.order_advance_applied(x.id)) filter (where x.payment_status <> 'pagada'), 0)
             as collected,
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
  ),
  -- D72 (F-304): el IVA incluido en las ventas del día, la regla de la factura.
  v as (
    select t.day, t.tax from public.finance_vat_between(p_from, p_to) t
  ),
  -- D72 (F-305): la nómina aprobada o cerrada cuyo periodo es el mes (la regla
  -- de finance_pnl), prorrateada por día: el mes completo suma el costo del
  -- empleador. Solo para quien ve Finanzas: expenses.manage lee esta función
  -- para las compras del mes y no debe ver la nómina.
  pr as (
    select r.period as m_start,
           sum(s.employer_cost) / extract(day from (r.period + interval '1 month - 1 day'))::numeric as per_day
      from public.payroll_runs r
      join public.payroll_slips s on s.run_id = r.id
     where public.finance_guard() is null
       and r.tenant_id = public.current_tenant_id() and r.status in ('approved', 'closed')
       and r.period between date_trunc('month', p_from::timestamp)::date
                        and date_trunc('month', p_to::timestamp)::date
     group by r.period
  )
  select days.day,
         coalesce(o.revenue, 0), coalesce(o.collected, 0), coalesce(p.purchases, 0), coalesce(o.n, 0),
         coalesce(v.tax, 0), coalesce(pr.per_day, 0)
  from days
  left join o on o.day = days.day
  left join p on p.day = days.day
  left join v on v.day = days.day
  left join pr on pr.m_start = date_trunc('month', days.day::timestamp)::date
  -- DR34 (B9.1): el dueño, quien ve las finanzas (finance_guard) o quien
  -- administra los gastos (Gastos suma con esto las compras del mes).
  where (public.finance_guard() is null or public.has_tenant_permission('expenses.manage'))
  order by days.day;
$$;
revoke all on function public.daily_points(date, date) from public, anon;
grant execute on function public.daily_points(date, date) to authenticated;
comment on function public.daily_points(date, date) is
  'Por día (zona Ecuador): ventas sin el 10 % por el día de la venta (D50, order_net_sale), lo cobrado de ellas con lo que ya pagó el anticipo de las cuentas sin cobrar (D71), las compras del restaurante, los pedidos, el IVA incluido (D72, finance_vat_between) y la nómina aprobada o cerrada del mes prorrateada por día (D72; solo con finance_guard). El dueño, finance.view o expenses.manage; los demás, vacía.';

-- 3) orders_kpis v2: la v1 (D50, 20261029120000) con lo cobrado de D73.
create or replace function public.orders_kpis()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_day      date := (now() at time zone 'America/Guayaquil')::date;
  v_from     timestamptz := v_day::timestamp at time zone 'America/Guayaquil';
  v_to       timestamptz := (v_day + 1)::timestamp at time zone 'America/Guayaquil';
  v_admin    boolean;
  v_branches uuid[];
  v_active   int;
  v_unpaid   int;
  v_paid     int;
  v_sales    numeric;
  v_charged  numeric;
  v_service  numeric;
  v_advances numeric;
begin
  -- Lo que abre la pantalla: el dueño o orders.view en alguna sucursal.
  if not public.has_permission('orders.view') then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para ver las órdenes.');
  end if;
  v_admin := public.is_admin();
  if not v_admin then
    v_branches := public.permission_branches('orders.view');
  end if;
  -- Los conteos, de lo que la lista le deja ver a quien llama (la policy
  -- orders_select_own_admin_or_staff sin el brazo del cliente). «Activa» y
  -- «sin pagar» son las pestañas (ACTIVE_OR, KITCHEN_OPEN).
  select count(*) filter (where o.status <> 'cancelada'
                            and (o.status = any ('{nueva,preparando,motorizado,retirada}'::public.order_status[])
                                 or o.payment_status <> 'pagada')),
         count(*) filter (where o.status <> 'cancelada' and o.payment_status <> 'pagada'),
         count(*) filter (where o.status <> 'cancelada' and o.payment_status = 'pagada'
                            and coalesce(o.paid_at, o.created_at) >= v_from
                            and coalesce(o.paid_at, o.created_at) <  v_to)
    into v_active, v_unpaid, v_paid
    from public.orders o
   where v_admin
      or (o.branch_id = any (v_branches) and public.order_visible_without_history(o));
  -- El dinero, como Finanzas y solo para quien ve Finanzas.
  if public.finance_guard() is null then
    -- Lo vendido hoy: la expresión de daily_points.
    select coalesce(sum(public.order_net_sale(o)), 0) into v_sales
      from public.orders o
     where o.status <> 'cancelada'
       and public.order_sale_at(o) >= v_from and public.order_sale_at(o) < v_to;
    -- Lo cobrado hoy: los cobros y los anticipos de finance_cashflow, con el
    -- 10 %. D73 (F-258): la misma suma y el mismo predicado que charged de
    -- finance_cashflow (también lo devuelto después, que sale el día que sale),
    -- más el 10 % que entró con cada cobro.
    select coalesce(sum(public.order_cash_collected(o) + public.order_service_collected(o)), 0),
           coalesce(sum(public.order_service_collected(o)), 0)
      into v_charged, v_service
      from public.orders o
     where ((o.status <> 'cancelada' and o.payment_status = 'pagada') or o.payment_status = 'reembolsada')
       and coalesce(o.paid_at, o.created_at) >= v_from and coalesce(o.paid_at, o.created_at) < v_to;
    select coalesce(sum(rp.amount), 0) into v_advances
      from public.reservation_payments rp
     where rp.status = 'verificado'
       and coalesce(rp.verified_at, rp.created_at) >= v_from
       and coalesce(rp.verified_at, rp.created_at) <  v_to;
  end if;
  return jsonb_build_object('ok', true, 'day', v_day,
    'active', v_active, 'unpaid', v_unpaid, 'paid_count_today', v_paid,
    'sales_today', round(v_sales, 2),
    'collected_today', round(v_charged + v_advances, 2),
    'service_collected_today', round(v_service, 2));
end $$;
revoke all on function public.orders_kpis() from public, anon;
grant execute on function public.orders_kpis() to authenticated;
comment on function public.orders_kpis() is
  'D50 (F-260): las cifras de la cabecera de Órdenes, día calendario de Quito. Conteos (active, unpaid, paid_count_today) de lo que la lista deja ver a quien llama; con finance_guard, sales_today (daily_points) y collected_today (finance_cashflow más el 10 %, con service_collected_today; desde D73 con lo cobrado hoy que después se devolvió), si no null. El dueño o orders.view; los demás, forbidden.';

-- 4) finance_cashflow v7: la v6 (F-198, 20261027590000) con D73.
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
  -- El ritmo: el neto diario promedio de los últimos 28 días del rango.
  select coalesce(avg((r->>'net')::numeric), 0) into v_trend
    from (select r from jsonb_array_elements(v_days) r order by (r->>'day') desc limit c_trend_days) x;
  return jsonb_build_object('ok', true, 'from', p_from, 'to', p_to, 'data', v_days,
    'inflow', (select coalesce(round(sum((r->>'inflow')::numeric), 2), 0) from jsonb_array_elements(v_days) r),
    'advances', (select coalesce(round(sum((r->>'advances')::numeric), 2), 0) from jsonb_array_elements(v_days) r),
    'refunds', (select coalesce(round(sum((r->>'refunds')::numeric), 2), 0) from jsonb_array_elements(v_days) r),
    'payroll', (select coalesce(round(sum((r->>'payroll')::numeric), 2), 0) from jsonb_array_elements(v_days) r),
    'outflow', (select coalesce(round(sum((r->>'outflow')::numeric), 2), 0) from jsonb_array_elements(v_days) r),
    'net', (select coalesce(round(sum((r->>'net')::numeric), 2), 0) from jsonb_array_elements(v_days) r),
    'receivable', v_receivable, 'payable_30', v_payable,
    'daily_trend', round(v_trend, 2),
    'projected_30', round(v_trend * c_horizon + v_receivable - v_payable, 2));
end $$;
revoke all on function public.finance_cashflow(date, date) from public, anon;
grant execute on function public.finance_cashflow(date, date) to authenticated;
comment on function public.finance_cashflow(date, date) is
  'H35 (docs/38 §4): el flujo de caja por día. Desde B6.7 el anticipo de una reserva entra el día que se verifica (advances) y la cuenta cobrada suma solo lo que faltaba; lo por cobrar resta lo que ya pagó el anticipo. F-198: el anticipo devuelto sale el día que se autorizó la devolución (refunds), sin borrar su entrada. D73 (F-258, F-283): lo cobrado de un pedido queda el día que entró aunque después se devuelva, y su devolución sale el día que salió sin el 10 %; la nómina cerrada sale por su neto el último día de su mes (payroll), como estimación.';

-- 5) finance_pnl v8: la v7 de D69 (F-291, 20261029275000) con «Salidas y
--    utilidades». D84: dos frentes del lote 1 la redefinen; esta va encima de
--    la de Contabilidad para no deshacer la depreciación por periodo.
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
           'settlements', c.settlements,
           'depreciation', c.depreciation,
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
  'H35 (docs/38 §2): el estado de resultados de gestión por mes, por la fecha de la venta y con lo no cobrado. F-212: la nómina (costo del empleador de las nóminas aprobadas o cerradas del mes), la depreciación y aparte los anticipos retenidos. D69 (F-291): la depreciación va por el periodo de Activos en que se reconoció (period_id), como Contabilidad. D73 (F-283): settlements, el desahucio y las indemnizaciones de las liquidaciones aprobadas o pagadas y la participación de utilidades y el salario digno aprobados o pagados (al 31-dic de su ejercicio). El dueño o finance.view.';
