-- =====================================================================
-- «Ventas de hoy» y «Cobrado hoy» en la cabecera de Órdenes (D50; F-260;
-- 29-oct).
--
-- «Ingresos hoy» de Órdenes no era la cifra de Inicio ni la de Finanzas:
-- `loadOrdersKpis` sumaba `total` (con el 10 % de servicio) de lo pagado
-- desde las 00:00 por `paid_at`, por PostgREST (tope de 1 000 filas),
-- mientras Finanzas cuenta `total − service_charge` por el día de la venta
-- (`order_sale_at`). El 28-oct, en la base del dueño: Órdenes 933,50 (37
-- cobros, 27 de ventas de julio a septiembre) y Finanzas 134,35 (sonda
-- `revision-2026-10-29/sondas/ordenes-dinero-stock-4.sql`).
--
-- Qué cambia:
-- 1) `order_net_sale(orders)` (interna): lo vendido de un pedido sin el
--    servicio (`total − service_charge`, F-136), la regla de Finanzas en un
--    solo lugar. `daily_points` v8 la usa en sus dos sumas; por lo demás es
--    la v7 (`20261027600000`) sin cambios.
-- 2) `orders_kpis()` (authenticated): las cifras de la cabecera en una
--    sola llamada, sin el tope de PostgREST. Día = día calendario de Quito
--    (00:00 a 00:00), como hasta ahora y como Finanzas; la lista corta a
--    las 06:00 (`orders_day_start`) y su pista lo dice.
--    - Quién: el dueño o quien tiene `orders.view` en alguna sucursal
--      (`has_permission`, lo mismo que abre la pantalla y la policy de
--      lectura); el cliente y los demás reciben `forbidden`.
--    - `active`, `unpaid` y `paid_count_today` cuentan lo que la lista le
--      deja ver a quien llama: la policy `orders_select_own_admin_or_staff`
--      sin el brazo del cliente (el dueño, todo; el personal, su sucursal
--      con `order_visible_without_history`). `active` y `unpaid` son las
--      pestañas «Activas» y «Sin pagar» (`ACTIVE_OR`, `KITCHEN_OPEN` de
--      `lib/admin-orders-pure.ts`; una unitaria lo compara).
--    - El dinero, solo con `finance_guard()` (el dueño o `finance.view` en
--      todo el negocio, quien ya ve Finanzas entera) y como Finanzas, sobre
--      todos los pedidos: `sales_today` = Σ `order_net_sale` de lo no
--      cancelado con `order_sale_at` hoy (`daily_points`);
--      `collected_today` = lo cobrado hoy por `coalesce(paid_at,
--      created_at)` menos lo que ya pagó el anticipo
--      (`order_advance_applied`), más los anticipos verificados hoy
--      (`finance_cashflow`), **con** el 10 % (la caja lo recibe);
--      `service_collected_today` = ese 10 %, para la invariante
--      `collected_today − service_collected_today = finance_cashflow.inflow`.
--      Sin `finance_guard()`, los tres son null. No se filtran por la regla
--      de la lista: esa regla corta a las 06:00 y el día de Finanzas a las
--      00:00, y la pista de la cifra dice «igual que Finanzas».
--
-- Idempotente (create or replace, revoke y grant) y no destructiva: no
-- cambia datos. Se revierte volviendo a crear `daily_points` como en
-- `20261027600000` y con `drop function` de las dos nuevas en una migración
-- nueva (y la cabecera de Órdenes vuelve a contar por PostgREST).
-- =====================================================================

-- 1) Lo vendido de un pedido sin el 10 % de servicio (F-136).
create or replace function public.order_net_sale(o public.orders)
returns numeric
language sql immutable
set search_path = public
as $$
  select o.total - o.service_charge;
$$;
revoke all on function public.order_net_sale(public.orders) from public, anon, authenticated;
comment on function public.order_net_sale(public.orders) is
  'D50 (F-260): lo vendido de un pedido sin el 10 % de servicio (total − service_charge, F-136), la regla de Finanzas en un solo lugar. Interna: la usan daily_points y orders_kpis.';

-- daily_points v8: la v7 (F-211, 20261027600000) con order_net_sale.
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
           -- F-136: sin el servicio (se debe al personal); D50: order_net_sale.
           sum(public.order_net_sale(x)) as revenue,
           sum(public.order_net_sale(x)) filter (where x.payment_status = 'pagada') as collected,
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

-- 2) Las cifras de la cabecera de Órdenes.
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
    -- Lo cobrado hoy: los cobros y los anticipos de finance_cashflow, con el 10 %.
    select coalesce(sum(o.total - public.order_advance_applied(o.id)), 0),
           coalesce(sum(o.service_charge), 0)
      into v_charged, v_service
      from public.orders o
     where o.status <> 'cancelada' and o.payment_status = 'pagada'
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
  'D50 (F-260): las cifras de la cabecera de Órdenes, día calendario de Quito. Conteos (active, unpaid, paid_count_today) de lo que la lista deja ver a quien llama; con finance_guard, sales_today (daily_points) y collected_today (finance_cashflow más el 10 %, con service_collected_today), si no null. El dueño o orders.view; los demás, forbidden.';
