-- =====================================================================
-- Sembrador · tickets (B5 del plan de cierre; docs/43 §6) · pruebas como
-- postgres. Siembra un rango corto (del 24-feb al 8-abr de 2025, a un
-- tercio del volumen, sin libros ni activos) con sembrar-operacion.sql en
-- una transacción que se deshace, y comprueba que lo sembrado es lo que
-- dejaría la app:
-- 1) las marcas y los datos de prueba (sin datos personales, F-20);
-- 2) las fechas: lo cobrado el mismo día de lo pedido, dentro del turno, y
--    el pedido de después de medianoche en su día (orders_day_start);
-- 3) cada turno: esperado = fondo + efectivo − salidas (cash_expected), el
--    fondo de mañana es lo contado hoy, y la revisión sobre el umbral;
-- 4) los eventos de cada pedido en orden y terminando en su estado;
-- 5) el inventario que sacó cada pedido = su stock_consumed;
-- 6) cada destino (impago, cancelado, devuelto, rehecho, cortesía, plato
--    quitado) con las filas de su RPC; los envíos y su pago;
-- 7) las reservas por cuentas y su anticipo;
-- 8) ninguna llave foránea sin su fila (lo histórico va sin disparadores);
-- 9) la misma semilla da los mismos datos y otra semilla, otros;
-- 10) borrar lo sembrado (con libros y activos) deja la base como estaba.
-- =====================================================================
\set ON_ERROR_STOP on
\ir sembrar-operacion.sql

begin;
select pg_temp.sem_suite_preparar() as actor \gset
select pg_temp.sembrar(jsonb_build_object('desde', '2025-02-24', 'hasta', '2025-04-08', 'semilla', 'suite-tickets',
  'actor', :'actor', 'escala', 0.35, 'libros', false, 'activos', false)) is not null as sembrado;

-- 1) Marcas y datos de prueba
do $$
begin
  if (select count(*) from sem_order) < 100 then
    raise exception 'FALLA §1a: el rango corto da al menos cien pedidos (dio %)', (select count(*) from sem_order);
  end if;
  -- F-18: is_demo_order se borró con la semilla R37; «not like …9000-%» ya
  -- deja fuera su marca (8000-).
  if exists (select 1 from public.orders o join sem_order s on s.id = o.id
              where o.client_ref::text not like 'de300000-d3a0-4000-9000-%'
                 or o.customer_name not like 'PRUEBA · %'
                 -- D96 (docs/09): un teléfono de prueba por cliente sembrado,
                 -- 0900002 y tres cifras (antes, el mismo número de ceros para
                 -- todos); sin teléfono (null), como la mesa, también vale. F-20
                 -- sigue: el prefijo 0900 no está asignado.
                 or o.customer_phone !~ '^0900002[0-9]{3}$'
                 or coalesce(o.billing_id, '1790000000001') <> '1790000000001') then
    raise exception 'FALLA §1b: cada pedido lleva la marca 9000 (no la de la semilla R37), un nombre «PRUEBA · …», un teléfono de prueba por cliente (0900002NNN) y, si tiene datos, el RUC de prueba';
  end if;
  if exists (select 1 from public.reservations r join sem_res s on s.id = r.id
              where r.client_ref::text not like 'de300000-d3a0-4000-9000-%' or r.holder_name not like 'PRUEBA · %')
     or exists (select 1 from public.delivery_drivers d join sem_driver s on s.id = d.id
                 where d.alias not like 'PRUEBA · %' or d.phone not like '090000010_') then
    raise exception 'FALLA §1c: las reservas y los motorizados también llevan la marca';
  end if;
  raise notice 'OK §1: marcas y datos de prueba';
end $$;

-- 2) Fechas
do $$
declare
  v_edge date := pg_temp.sem_date('medianoche');
  v_o    public.orders%rowtype;
begin
  if exists (select 1 from public.orders o join sem_order s on s.id = o.id
              where s.reservation_id is null and o.paid_at is not null
                and pg_temp.sem_local(o.paid_at) <> pg_temp.sem_local(o.created_at)) then
    raise exception 'FALLA §2a: lo cobrado se cobra el mismo día en que se pidió';
  end if;
  if exists (select 1 from public.orders o join sem_order s on s.id = o.id join sem_shift t on t.day = s.day
              where s.reservation_id is null
                and (o.created_at < t.opened_at or o.created_at > t.closes_at
                     or o.paid_at < t.opened_at or o.paid_at > t.closes_at)) then
    raise exception 'FALLA §2b: cada pedido se pide y se cobra con su turno abierto';
  end if;
  select o.* into v_o from public.orders o join sem_order s on s.id = o.id where s.ref = pg_temp.sem_ref('o|' || v_edge || '|medianoche');
  if v_o.id is null or pg_temp.sem_local(v_o.created_at) <> v_edge + 1
     or public.orders_day_start(v_o.created_at) <> v_edge::timestamp at time zone 'America/Guayaquil'
     or v_o.cash_session_id <> (select id from sem_shift where day = v_edge) then
    raise exception 'FALLA §2c: el pedido de las 00:35 es del día anterior (orders_day_start) y cae en su turno';
  end if;
  raise notice 'OK §2: fechas y el borde de medianoche (%)', v_edge;
end $$;

-- 3) Caja
do $$
declare
  v_bad int;
begin
  select count(*) into v_bad
    from public.cash_sessions c join sem_shift t on t.id = c.id
   where c.expected_cash <> public.cash_expected(c.id)
      or c.expected_cash <> c.opening_float
           + coalesce((select sum(o.total - public.order_advance_applied(o.id)) from public.orders o
                        where o.cash_session_id = c.id and o.payment_status = 'pagada'), 0)
           + coalesce((select sum(case when m.kind = 'in' then m.amount else -m.amount end) from public.cash_movements m
                        where m.session_id = c.id), 0)
      or c.counted_cash <> c.expected_cash + c.difference
      or c.needs_review <> (abs(c.difference) > 5)
      or c.expected_cash >= 51 or c.counted_cash < 0
      or (select count(*) from public.cash_counts k where k.session_id = c.id and k.counted = c.counted_cash) <> 1;
  if v_bad > 0 then
    raise exception 'FALLA §3a: % turnos no cumplen esperado = fondo + efectivo − salidas, contado = esperado + diferencia, revisión sobre 5 y el retiro que deja el fondo', v_bad;
  end if;
  if exists (select 1 from (select c.opening_float, lag(c.counted_cash) over (order by t.day) as prev, t.day
                              from public.cash_sessions c join sem_shift t on t.id = c.id) x
              where x.opening_float <> coalesce(x.prev, 50)) then
    raise exception 'FALLA §3b: el fondo de cada turno es lo contado al cerrar el anterior (el primero, 50)';
  end if;
  if not exists (select 1 from public.cash_movements m join sem_shift t on t.id = m.session_id where m.kind = 'withdrawal')
     or exists (select 1 from public.cash_sessions c join sem_shift t on t.id = c.id
                 where c.needs_review and (c.reviewed_at is null or c.review_note is null)) then
    raise exception 'FALLA §3c: hay retiros para depositar y lo que pasó del umbral quedó revisado con su nota';
  end if;
  raise notice 'OK §3: % turnos cuadran con cash_expected', (select count(*) from sem_shift);
end $$;

-- 4) Eventos en orden
do $$
declare
  v_bad int;
begin
  with st as (
    select e.order_id, e.at, e.id, e.event, e.from_status, e.to_status,
           lag(e.to_status) over (partition by e.order_id order by e.at, e.id) as prev,
           lag(e.at) over (partition by e.order_id order by e.at, e.id) as prev_at,
           row_number() over (partition by e.order_id order by e.at, e.id) as n
      from public.order_events e join sem_order s on s.id = e.order_id
     where e.event in ('creado', 'estado'))
  select count(*) into v_bad from st
   where (st.n = 1 and st.event <> 'creado') or (st.n > 1 and st.from_status is distinct from st.prev);
  if v_bad > 0 then
    raise exception 'FALLA §4a: % eventos de estado no siguen al anterior (o el primero no es «creado»)', v_bad;
  end if;
  if exists (select 1 from public.orders o join sem_order s on s.id = o.id
              where o.status <> (select e.to_status from public.order_events e
                                  where e.order_id = o.id and e.event in ('creado', 'estado')
                                  order by e.at desc, e.id desc limit 1)
                 or o.payment_status <> (select e.to_payment from public.order_events e
                                          where e.order_id = o.id and e.to_payment is not null
                                          order by e.at desc, e.id desc limit 1)
                 or (select min(e.at) from public.order_events e where e.order_id = o.id) <> o.created_at) then
    raise exception 'FALLA §4b: el último estado y el último pago de los eventos son los del pedido, y el primero es al crearse';
  end if;
  raise notice 'OK §4: eventos en orden';
end $$;

-- 5) Inventario
do $$
declare
  v_bad int;
begin
  with mov as (
    select m.order_id, m.inventory_item_id, sum(-m.quantity) filter (where m.kind = 'venta') as sold,
           coalesce(sum(m.quantity) filter (where m.kind = 'devolucion'), 0) as back
      from public.inventory_movements m join sem_order s on s.id = m.order_id
     group by 1, 2)
  select count(*) into v_bad
    from mov join public.orders o on o.id = mov.order_id
   where coalesce(mov.sold, 0) - mov.back
         <> case when o.stock_restored_at is not null then 0
                 else coalesce((o.stock_consumed->>mov.inventory_item_id::text)::numeric, 0) end;
  if v_bad > 0 then
    raise exception 'FALLA §5a: % insumos de pedidos no cuadran: lo vendido menos lo devuelto es su stock_consumed', v_bad;
  end if;
  if exists (select 1 from public.inventory_items i
              where i.quantity <> coalesce((select m.balance_after from public.inventory_movements m
                                             where m.inventory_item_id = i.id order by m.id desc limit 1), i.quantity)) then
    raise exception 'FALLA §5b: el stock de cada insumo es el saldo de su último movimiento';
  end if;
  if not exists (select 1 from public.purchases where notes like pg_temp.sem_note() || '%' and stock_applied)
     or not exists (select 1 from public.purchases where notes like pg_temp.sem_note() || '%' and not stock_applied)
     or not exists (select 1 from public.purchases where notes like pg_temp.sem_note() || '%' and scope = 'hogar') then
    raise exception 'FALLA §5c: hay compras de inventario, compras que no son inventario y compras de la casa';
  end if;
  raise notice 'OK §5: inventario de cada pedido';
end $$;

-- 6) Cada destino con sus filas; los envíos y su pago
do $$
declare
  v_f record;
begin
  for v_f in select fate, count(*) as n from sem_order where reservation_id is null group by fate loop
    raise notice '   destino %: %', v_f.fate, v_f.n;
  end loop;
  if (select count(distinct fate) from sem_order
       where fate in ('impaga', 'cancelada', 'devuelta', 'rehecho', 'cortesia', 'quitado', 'sin_comprobante')) <> 7 then
    raise exception 'FALLA §6a: cada destino sale al menos una vez';
  end if;
  if exists (select 1 from public.orders o join sem_order s on s.id = o.id where s.fate = 'impaga'
              and (o.status, o.payment_status, o.payment_method) <> ('entregado', 'pendiente', 'pendiente'))
     or exists (select 1 from public.orders o join sem_order s on s.id = o.id where s.fate = 'cancelada'
                 and (o.status <> 'cancelada' or o.payment_status <> 'pendiente' or o.cancel_kind <> 'cancel'
                      or o.cancel_reason_code is null or o.stock_consumed is not null)) then
    raise exception 'FALLA §6b: lo impago queda entregado sin cobrar; lo cancelado sin cobrar, cancelado con motivo y sin stock';
  end if;
  if exists (select 1 from public.orders o join sem_order s on s.id = o.id where s.fate = 'devuelta'
              and (o.status <> 'cancelada' or o.payment_status <> 'reembolsada'
                   or (select count(*) from public.order_refunds r where r.order_id = o.id and r.kind = 'full'
                         and r.amount = o.total and r.cash_movement_id is null) <> 1
                   or (select count(*) from public.refund_requests q where q.order_id = o.id and q.kind = 'cancel'
                         and q.status = 'autorizada' and q.refund_id is not null) <> 1)) then
    raise exception 'FALLA §6c: lo devuelto queda cancelado y reembolsado, con su solicitud autorizada y la devolución completa del mismo turno';
  end if;
  if exists (select 1 from sem_order s where s.fate = 'rehecho'
              and not exists (select 1 from public.order_adjustments a where a.order_id = s.id and a.kind = 'remake'
                                and a.status = 'entregado' and a.cost >= 0))
     or exists (select 1 from sem_order s where s.fate = 'cortesia'
                 and not exists (select 1 from public.order_adjustments a join public.order_items i on i.id = a.order_item_id
                                  where a.order_id = s.id and a.kind = 'courtesy' and i.line_kind = 'cortesia'
                                    and i.subtotal = 0)) then
    raise exception 'FALLA §6d: el plato rehecho y la cortesía dejan su ajuste (y la cortesía, su línea a 0)';
  end if;
  if exists (select 1 from public.orders o join sem_order s on s.id = o.id where s.fate = 'quitado'
              and (o.total <> (select sum(l.qty * l.price) from sem_line l where l.order_id = o.id)
                              - (select sum(r.amount) from public.order_refunds r where r.order_id = o.id and r.kind = 'partial')
                   or not exists (select 1 from public.order_adjustments a where a.order_id = o.id and a.kind = 'removal'
                                    and a.status = 'aplicado' and a.amount > 0)
                   or not exists (select 1 from public.inventory_movements m where m.order_id = o.id and m.kind = 'merma'))) then
    raise exception 'FALLA §6e: el plato quitado baja el total en lo devuelto, deja su ajuste y lo preparado va a merma';
  end if;
  if exists (select 1 from public.order_delivery d join sem_order s on s.id = d.order_id
              where d.driver_id not in (select id from sem_driver) or d.dispatched_at >= d.delivered_at
                 or d.driver_paid_at is null)
     or exists (select 1 from sem_shift t
                 where coalesce((select sum(d.driver_cost) from public.order_delivery d join sem_order s on s.id = d.order_id
                                  where s.day = t.day), 0)
                       <> coalesce((select m.amount from public.cash_movements m
                                     where m.session_id = t.id and m.reason = 'PRUEBA · Pago a motorizados del día'), 0)) then
    raise exception 'FALLA §6f: cada envío tiene su motorizado y se le paga al cerrar el turno, por la caja';
  end if;
  raise notice 'OK §6: cada destino con sus filas';
end $$;

-- 7) Reservas por cuentas
do $$
begin
  if (select count(*) from sem_res) = 0 or not exists (select 1 from sem_res where cancelled) then
    raise exception 'FALLA §7a: hay reservas y una cancelada';
  end if;
  if exists (select 1 from public.reservations r join sem_res s on s.id = r.id
              where not s.cancelled
                and (r.status <> 'cerrada'
                     or r.closed_at <> (select max(o.paid_at) from public.orders o join public.reservation_accounts a
                                          on a.id = o.reservation_account_id where a.reservation_id = r.id)
                     or (select coalesce(sum(public.order_advance_applied(o.id)), 0) from public.orders o
                           join public.reservation_accounts a on a.id = o.reservation_account_id where a.reservation_id = r.id)
                        <> (select coalesce(sum(p.amount), 0) from public.reservation_payments p
                             where p.reservation_id = r.id and p.status = 'verificado')
                     or exists (select 1 from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
                                 where a.reservation_id = r.id
                                   and (o.status <> 'entregado' or o.payment_status <> 'pagada' or o.stock_consumed is null)))) then
    raise exception 'FALLA §7b: cada reserva cerrada tiene sus cuentas entregadas y cobradas, el anticipo repartido entero y cierra con el último cobro';
  end if;
  if exists (select 1 from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
               join sem_res s on s.id = a.reservation_id
              where s.cancelled and (o.status <> 'cancelada' or o.stock_consumed is not null)) then
    raise exception 'FALLA §7c: la reserva cancelada cancela sus cuentas sin sacar stock (lo de una reserva se descuenta el día)';
  end if;
  raise notice 'OK §7: % reservas', (select count(*) from sem_res);
end $$;

-- 8) Integridad
select coalesce(pg_temp.sem_falla('§8: llaves sin su fila: ' || pg_temp.sem_huerfanos()), 'OK §8: sin huérfanos')
 where pg_temp.sem_huerfanos() is not null
union all select 'OK §8: sin huérfanos' where pg_temp.sem_huerfanos() is null;
rollback;

-- 9) La misma semilla da los mismos datos; otra semilla, otros (diez días)
begin;
select pg_temp.sem_suite_preparar() as actor \gset
select pg_temp.sembrar(jsonb_build_object('desde', '2025-03-03', 'hasta', '2025-03-12', 'semilla', 'suite-huella',
  'actor', :'actor', 'escala', 0.5, 'libros', false, 'activos', false)) is not null as sembrado;
select pg_temp.sem_huella() as huella \gset
rollback;
begin;
select pg_temp.sem_suite_preparar() as actor \gset
select pg_temp.sembrar(jsonb_build_object('desde', '2025-03-03', 'hasta', '2025-03-12', 'semilla', 'suite-huella',
  'actor', :'actor', 'escala', 0.5, 'libros', false, 'activos', false)) is not null as sembrado;
select case when pg_temp.sem_huella() = :'huella' then 'OK §9a: la misma semilla, la misma huella'
            else pg_temp.sem_falla('§9a: la misma semilla dio otros datos') end;
rollback;
begin;
select pg_temp.sem_suite_preparar() as actor \gset
select pg_temp.sembrar(jsonb_build_object('desde', '2025-03-03', 'hasta', '2025-03-12', 'semilla', 'suite-otra',
  'actor', :'actor', 'escala', 0.5, 'libros', false, 'activos', false)) is not null as sembrado;
select case when pg_temp.sem_huella() <> :'huella' then 'OK §9b: otra semilla, otra huella'
            else pg_temp.sem_falla('§9b: otra semilla dio los mismos datos') end;
rollback;

-- 10) Borrar lo sembrado deja la base como estaba (con libros y activos).
-- Si la base ya tiene un lote (la siembra del dueño), se saca antes, dentro
-- de esta transacción: el borrado borra todo lo que lleva la marca.
begin;
select pg_temp.sem_borrar() is not null as lote_anterior_fuera
 where exists (select 1 from public.app_settings where key = 'demo_operacion_lote');
select pg_temp.sem_suite_preparar() as actor \gset
select pg_temp.sem_conteos()::text as antes \gset
select pg_temp.sembrar(jsonb_build_object('desde', '2025-03-24', 'hasta', '2025-04-08', 'semilla', 'suite-borrar',
  'actor', :'actor', 'escala', 0.3, 'libros', true, 'activos', true, 'lote', true)) is not null as sembrado;
select case when pg_temp.sem_conteos() <> :'antes'::jsonb
              and (select value from public.app_settings where key = 'demo_operacion_lote') is not null
            then 'OK §10a: la siembra escribió y dejó su lote'
            else pg_temp.sem_falla('§10a: la siembra no dejó nada o no guardó su lote') end;
select pg_temp.sem_borrar() is not null as borrado;
select case when pg_temp.sem_conteos() = :'antes'::jsonb
              and (select value from public.app_settings where key = 'demo_operacion_lote') is null
            then 'OK §10b: borrar deja la base como estaba'
            else pg_temp.sem_falla('§10b: borrar no dejó la base como estaba: ' ||
                   (select string_agg(a.key || ' ' || a.value || ' → ' || coalesce(d.value::text, 'null'), ', ')
                      from jsonb_each(:'antes'::jsonb) a left join jsonb_each(pg_temp.sem_conteos()) d on d.key = a.key
                     where a.value is distinct from d.value)) end;
rollback;
