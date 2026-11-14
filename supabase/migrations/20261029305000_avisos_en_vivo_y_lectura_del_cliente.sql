-- =====================================================================
-- Avisos en vivo y lo que el cliente lee de su pedido (D76; F-270, F-275;
-- 29-oct).
--
-- F-270: el panel en vivo escucha solo `orders` (RealtimeOrders, desde
-- H33). El pago al motorizado (mark_driver_paid) y los pagos del anticipo de
-- una reserva (register_reservation_payment, verify_reservation_payment y la
-- captura que llega por attach_order_receipt) no escriben `orders`: el
-- panel no se enteraba hasta otro cambio o una recarga. Ahora reescriben la
-- fila de la orden sin cambiar ningún valor (orders_touch): Realtime entrega
-- cada UPDATE aunque la fila quede igual, y los tres disparadores de orders
-- sin lista de columnas (orders_staff_guard, orders_state_changed_at y
-- orders_payment_timestamps) la dejan como estaba.
-- F-275: el cliente leía por la API de su propio pedido lo interno:
-- order_adjustments (el costo, la nota del personal y quién autorizó),
-- order_delivery (lo que se le paga al motorizado) y order_item_modifiers
-- (el insumo y la cantidad de la receta). Quedan para el dueño y el personal
-- con orders.view en la sucursal (la regla de order_events); el cliente
-- sigue viendo su pedido y sus platos, y sus coordenadas le llegan por
-- export_my_data.
--
-- 1) orders_touch(p_ids) y reservation_touch_orders(p_reservation) ·
--    internas: sin EXECUTE para public, anon ni authenticated.
-- 2) mark_driver_paid v3, register_reservation_payment v2,
--    verify_reservation_payment v2 y attach_order_receipt v4 · cada una es la
--    vigente con el toque; mismos permisos.
-- 3) Las policies de lectura de order_adjustments, order_delivery y
--    order_item_modifiers.
--
-- Idempotente (create or replace; drop policy if exists + create policy) y
-- no destructiva: no cambia datos ni privilegios de tabla. Se revierte con
-- una migración nueva que recree las tres policies de antes y las versiones
-- anteriores de las cuatro funciones.
-- Pruebas: scripts/sql/verificar-reservas.sql §18,
-- scripts/sql/verificar-ordenes-historial.sql §4 y
-- tests/unit/avisos-en-vivo-y-lectura-del-cliente.test.ts.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) El toque (F-270): internas
-- ---------------------------------------------------------------------
create or replace function public.orders_touch(p_ids uuid[])
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  -- Reescribe cada fila sin cambiar ningún valor: Realtime entrega el UPDATE
  -- aunque la fila quede igual, y orders_state_changed_at reafirma el valor
  -- de antes. state_changed_at no está en la lista de columnas de ningún
  -- disparador de orders.
  update public.orders set state_changed_at = state_changed_at
   where id = any(coalesce(p_ids, '{}'::uuid[]));
end $$;

revoke all on function public.orders_touch(uuid[]) from public, anon, authenticated;

comment on function public.orders_touch(uuid[]) is
  'F-270 (29-oct, D76): reescribe las filas de orders indicadas sin cambiar ningún valor, para que el panel en vivo (RealtimeOrders escucha solo orders) se entere de un cambio que vive en otra tabla (el pago al motorizado, los pagos del anticipo de una reserva). Interna: la llaman mark_driver_paid y reservation_touch_orders.';

create or replace function public.reservation_touch_orders(p_reservation uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.orders_touch(array(
    select o.id from public.orders o
      join public.reservation_accounts a on a.id = o.reservation_account_id
     where a.reservation_id = p_reservation));
end $$;

revoke all on function public.reservation_touch_orders(uuid) from public, anon, authenticated;

comment on function public.reservation_touch_orders(uuid) is
  'F-270 (29-oct, D76): orders_touch sobre los pedidos de las cuentas de una reserva. Interna: la llaman register_reservation_payment, verify_reservation_payment y attach_order_receipt (rama de reservas), que cambian lo pagado del anticipo sin tocar la orden. Quien la llama ya tiene la reserva bloqueada (F-69: la reserva antes que el pedido).';

-- ---------------------------------------------------------------------
-- 2) Las cuatro funciones con el toque
-- ---------------------------------------------------------------------
-- mark_driver_paid v3: la v2 (20261027080000) con el toque antes de la entrega.
create or replace function public.mark_driver_paid(p_order_id uuid, p_paid boolean)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador registra pagos a motorizados.');
  end if;
  if p_order_id is null or p_paid is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Datos no válidos.');
  end if;
  -- F-37 (B9.1): un pedido de otro negocio no existe para quien llama.
  if not public.order_in_my_tenant(p_order_id) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no tiene un despacho registrado.');
  end if;
  -- F-270 (29-oct, D76): el panel en vivo escucha solo orders; el pago al
  -- motorizado vive en order_delivery. Se reescribe la orden sin cambiar
  -- nada (Realtime avisa) y antes de la entrega: el cambio de estado toma
  -- la orden y después la entrega (mark_delivery_delivered), y al revés se
  -- cruzarían los candados.
  perform public.orders_touch(array[p_order_id]);
  update public.order_delivery
     set driver_paid_at = case when p_paid then coalesce(driver_paid_at, now()) end
   where order_id = p_order_id and dispatched_at is not null;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no tiene un despacho registrado.');
  end if;
  return jsonb_build_object('ok', true, 'order_id', p_order_id, 'paid', p_paid);
end $$;

revoke all on function public.mark_driver_paid(uuid, boolean) from public, anon;
grant execute on function public.mark_driver_paid(uuid, boolean) to authenticated;

comment on function public.mark_driver_paid(uuid, boolean) is
  'H17: el dueño marca (o desmarca) el pago al motorizado de un pedido despachado (order_delivery.driver_paid_at); un pedido sin despacho o de otro negocio es not_found. Desde F-270 (29-oct, D76) reescribe sin cambiar valores la orden que toca (orders_touch), para que el panel en vivo, que escucha orders, se entere.';

-- register_reservation_payment v2: la v1 (20261017030000) con el toque.
create or replace function public.register_reservation_payment(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_uid     uuid := auth.uid();
  v_res     public.reservations%rowtype;
  v_amount  numeric;
  v_method  text := nullif(p->>'method', '');
  v_receipt text := nullif(p->>'receipt_url', '');
  v_session uuid;
  v_room    numeric(12,2);
  v_id      uuid;
begin
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos del pago.');
  end if;
  if not public.has_permission('payments.confirm') then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No tienes permiso para registrar cobros.');
  end if;
  select * into v_res from public.reservations
   where id = public.try_uuid(p->>'reservation_id') and tenant_id = public.current_tenant_id() for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa reserva no existe.');
  end if;
  if not public.is_admin() and not public.has_permission('payments.confirm', v_res.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para registrar cobros en esta sucursal.');
  end if;
  if v_res.status <> 'abierta' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Esa reserva ya no está abierta.');
  end if;
  v_amount := round(public.try_numeric(p->>'amount'), 2);
  if v_amount is null or v_amount <= 0 or v_method is null
     or v_method not in ('efectivo', 'tarjeta', 'transferencia')
     or (v_receipt is not null and not public.is_receipt_url(v_receipt))
     or char_length(coalesce(p->>'note', '')) > 300 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Indica el monto y cómo se pagó (efectivo, tarjeta o transferencia).');
  end if;
  -- Lo que falta del anticipo: lo pedido al reservar de las cuentas sin
  -- cobrar menos lo ya pagado o por verificar.
  select coalesce(sum(i.subtotal - i.prepaid), 0) into v_room
    from public.order_items i
    join public.orders o on o.id = i.order_id
    join public.reservation_accounts a on a.id = o.reservation_account_id
   where a.reservation_id = v_res.id and o.payment_status = 'pendiente' and o.status <> 'cancelada'
     and i.preordered and i.line_kind = 'normal';
  v_room := v_room - coalesce((select sum(amount) from public.reservation_payments
                                where reservation_id = v_res.id and status = 'por_verificar'), 0);
  if v_amount > v_room then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('A esta reserva le faltan %s de anticipo: lo que pidan en el local se cobra en su cuenta.',
                        greatest(v_room, 0)));
  end if;
  if v_method = 'efectivo' and public.is_module_enabled('module_caja') then
    select id into v_session from public.cash_sessions
     where opened_by = v_uid and status = 'open' and branch_id = v_res.branch_id
     order by opened_at desc limit 1;
    if v_session is null and not public.is_admin() then
      return jsonb_build_object('ok', false, 'error', 'cash_session_required',
        'message', 'Abre tu turno de caja en esta sucursal antes de cobrar en efectivo.');
    end if;
  end if;
  insert into public.reservation_payments (reservation_id, amount, method, receipt_url, status, cash_session_id,
                                           note, created_by, verified_by, verified_at)
  values (v_res.id, v_amount, v_method::public.payment_method, v_receipt, 'verificado', v_session,
          nullif(btrim(coalesce(p->>'note', '')), ''), v_uid, v_uid, now())
  returning id into v_id;
  perform public.reservation_apply_advance(v_res.id);
  -- F-270 (29-oct, D76): el anticipo cambia order_items.prepaid y no la
  -- orden; se reescriben sus pedidos sin cambiar nada para que el panel en
  -- vivo (que escucha orders) se entere.
  perform public.reservation_touch_orders(v_res.id);
  perform public.log_audit('reservation.payment_registered', 'reservation', v_res.id::text,
    jsonb_build_object('payment_id', v_id, 'amount', v_amount, 'method', v_method));
  return jsonb_build_object('ok', true, 'payment_id', v_id);
end $$;

revoke all on function public.register_reservation_payment(jsonb) from public, anon;
grant execute on function public.register_reservation_payment(jsonb) to authenticated;

comment on function public.register_reservation_payment(jsonb) is
  '6.1 B: el personal con payments.confirm registra un pago de la reserva hecho en el local (efectivo con el turno abierto, tarjeta o transferencia), hasta lo que falta del anticipo; queda verificado y se reparte en los platos pedidos al reservar. Desde F-270 (29-oct, D76) reescribe sin cambiar valores los pedidos de las cuentas de la reserva (reservation_touch_orders), para que el panel en vivo, que escucha orders, se entere.';

-- verify_reservation_payment v2: la v1 (20261017030000) con el toque.
create or replace function public.verify_reservation_payment(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_pay  public.reservation_payments%rowtype;
  v_res  public.reservations%rowtype;
  v_ok   boolean;
  v_why  text := nullif(btrim(coalesce(p->>'reason', '')), '');
begin
  if not public.has_permission('payments.confirm') then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No tienes permiso para verificar pagos.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' or jsonb_typeof(p->'approve') is distinct from 'boolean' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos.');
  end if;
  v_ok := (p->>'approve')::boolean;
  select * into v_res from public.reservations
   where id = (select x.reservation_id from public.reservation_payments x
                where x.id = public.try_uuid(p->>'payment_id'))
   for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pago no existe.');
  end if;
  select * into v_pay from public.reservation_payments where id = public.try_uuid(p->>'payment_id') for update;
  if v_res.tenant_id is distinct from public.current_tenant_id()
     or (not public.is_admin() and not public.has_permission('payments.confirm', v_res.branch_id)) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para verificar pagos en esta sucursal.');
  end if;
  if v_pay.status <> 'por_verificar' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese pago ya se revisó.');
  end if;
  if not v_ok and (v_why is null or char_length(v_why) not between 3 and 300) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Para rechazarlo escribe por qué (de 3 a 300 caracteres).');
  end if;
  update public.reservation_payments
     set status = case when v_ok then 'verificado' else 'rechazado' end,
         verified_by = auth.uid(), verified_at = now(),
         rejected_reason = case when v_ok then null else v_why end
   where id = v_pay.id;
  perform public.reservation_apply_advance(v_res.id);
  -- F-270 (29-oct, D76): el anticipo cambia order_items.prepaid y no la
  -- orden; se reescriben sus pedidos sin cambiar nada para que el panel en
  -- vivo (que escucha orders) se entere.
  perform public.reservation_touch_orders(v_res.id);
  perform public.log_audit(case when v_ok then 'reservation.payment_verified' else 'reservation.payment_rejected' end,
    'reservation', v_res.id::text, jsonb_build_object('payment_id', v_pay.id, 'amount', v_pay.amount, 'reason', v_why));
  return jsonb_build_object('ok', true, 'payment_id', v_pay.id, 'status', case when v_ok then 'verificado' else 'rechazado' end);
end $$;

revoke all on function public.verify_reservation_payment(jsonb) from public, anon;
grant execute on function public.verify_reservation_payment(jsonb) to authenticated;

comment on function public.verify_reservation_payment(jsonb) is
  '6.1 B: el personal con payments.confirm verifica (se reparte en los platos) o rechaza, con el motivo, una transferencia de la reserva que mandó la web. Desde F-270 (29-oct, D76) reescribe sin cambiar valores los pedidos de las cuentas de la reserva (reservation_touch_orders), para que el panel en vivo, que escucha orders, se entere.';

-- attach_order_receipt v4: la v3 (20261028010000) con el toque en la rama de reservas.
create or replace function public.attach_order_receipt(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  -- El tope de un pago de la reserva (reservation_payments_amount_range).
  c_max_payment   constant numeric := 100000;
  v_id    uuid;
  v_url   text;
  v_order public.orders%rowtype;
  v_res   public.reservations%rowtype;
  v_pay   public.reservation_payments%rowtype;
  v_due   numeric(12,2);
  -- F-85: el rechazo de receipt_claim (null si el archivo sirve).
  v_claim jsonb;
begin
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos.');
  end if;
  v_id := public.try_uuid(p->>'order_id');
  v_url := nullif(p->>'receipt_url', '');
  if v_id is null or v_url is null or not public.is_receipt_url(v_url) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Falta el pedido o la captura no tiene una dirección válida.');
  end if;
  -- Los intentos: por conexión y por pedido (la llave es el id del pedido).
  if not public.is_admin()
     and (public.rate_limit_hit('receipt_ip_min', public.client_ip(), 10, 60)
          or public.rate_limit_hit('receipt_order_hour', v_id::text, 5, 3600)) then
    return jsonb_build_object('ok', false, 'error', 'rate_limited',
      'message', 'Hiciste muchos intentos seguidos. Espera un rato y vuelve a intentar.');
  end if;
  -- El archivo existe, es de la última hora y no es de otro pedido.
  -- F-85: la regla vive en receipt_claim y receipt_in_use (también las usan
  -- create_order y create_reservation); receipt_claim toma el candado del
  -- archivo, así el «de nadie más» de abajo no se adelanta entre dos
  -- llamadas a la vez.
  v_claim := public.receipt_claim(v_url);
  if v_claim is not null then
    return v_claim;
  end if;

  select * into v_order from public.orders where id = v_id;
  -- F-37 (B9.1): un pedido de otro negocio no existe para quien llama.
  if not found or v_order.anonymized_at is not null or not public.order_in_my_tenant(v_id) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'No encontramos ese pedido.');
  end if;

  -- La cuenta de una reserva: la captura es la del anticipo de la reserva.
  -- F-88: se bloquea la reserva (como confirm_payment y la tarea de
  -- vencidos); el pedido de la cuenta no se toca.
  if v_order.reservation_account_id is not null then
    select r.* into v_res from public.reservations r
      join public.reservation_accounts a on a.reservation_id = r.id
     where a.id = v_order.reservation_account_id
       for update of r;
    if not found or v_res.status <> 'abierta' then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Esta reserva ya no está abierta: si ya hiciste la transferencia, escríbenos.');
    end if;
    if v_res.channel <> 'web' or v_res.advance_plan not in ('total', 'mitad') then
      return jsonb_build_object('ok', false, 'error', 'no_advance',
        'message', 'Esta reserva no tiene un anticipo por transferencia: se paga en el local.');
    end if;
    select * into v_pay from public.reservation_payments
     where reservation_id = v_res.id and status in ('por_verificar', 'verificado')
     order by (status = 'verificado') desc, created_at desc limit 1;
    if found then
      if v_pay.status = 'por_verificar' and v_pay.receipt_url = v_url then
        return jsonb_build_object('ok', true, 'reservation_id', v_res.id, 'amount', v_pay.amount, 'duplicate', true);
      end if;
      return jsonb_build_object('ok', false,
        'error', case when v_pay.status = 'verificado' then 'already_paid' else 'receipt_exists' end,
        'message', case when v_pay.status = 'verificado'
          then 'El anticipo de esta reserva ya está verificado: no hace falta otra captura.'
          else 'Esta reserva ya tiene la captura de su anticipo y el local la está revisando. Si te equivocaste de archivo, escríbenos.' end);
    end if;
    if public.receipt_in_use(v_url) then
      return jsonb_build_object('ok', false, 'error', 'in_use',
        'message', 'Esa captura ya está en otro pedido: sube la de esta reserva.');
    end if;
    -- Lo que se paga ahora: todo o la mitad de las cuentas sin cancelar (como
    -- create_reservation), con lo que tengan en este momento.
    v_due := public.reservation_advance_expected(v_res.id);
    if v_due <= 0 or v_due > c_max_payment then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'No pudimos calcular el anticipo de esta reserva: escríbenos y te ayudamos.');
    end if;
    insert into public.reservation_payments (reservation_id, amount, method, receipt_url, status, created_by)
    values (v_res.id, v_due, 'transferencia', v_url, 'por_verificar', auth.uid());
    perform public.log_audit('reservation.receipt_attached', 'reservation', v_res.id::text,
      jsonb_build_object('amount', v_due, 'plan', v_res.advance_plan, 'order_id', v_id));
    -- F-270 (29-oct, D76): el pago por verificar no toca la orden; se
    -- reescriben los pedidos de la reserva para que el panel en vivo lo vea.
    perform public.reservation_touch_orders(v_res.id);
    return jsonb_build_object('ok', true, 'reservation_id', v_res.id, 'amount', v_due);
  end if;

  -- Un pedido: por transferencia, sin cobrar, sin cancelar y sin captura;
  -- ahora sí bloqueado (y leído otra vez) para ligarle la captura.
  select * into v_order from public.orders where id = v_id for update;
  if v_order.payment_receipt_url = v_url then
    return jsonb_build_object('ok', true, 'order_id', v_id, 'duplicate', true);
  end if;
  if v_order.payment_method is distinct from 'transferencia' then
    return jsonb_build_object('ok', false, 'error', 'not_transfer',
      'message', 'Este pedido no se paga por transferencia.');
  end if;
  if v_order.status = 'cancelada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Este pedido está cancelado: si ya hiciste la transferencia, escríbenos.');
  end if;
  if v_order.payment_status <> 'pendiente' then
    return jsonb_build_object('ok', false, 'error', 'already_paid',
      'message', 'Este pedido ya está pagado: no hace falta otra captura.');
  end if;
  -- Una captura subida no se cambia desde la web: quien tiene el enlace no
  -- puede reemplazar la buena (si el cliente se equivocó, escribe al local).
  if v_order.payment_receipt_url is not null then
    return jsonb_build_object('ok', false, 'error', 'receipt_exists',
      'message', 'Este pedido ya tiene su captura y el local la está revisando. Si te equivocaste de archivo, escríbenos.');
  end if;
  if public.receipt_in_use(v_url) then
    return jsonb_build_object('ok', false, 'error', 'in_use',
      'message', 'Esa captura ya está en otro pedido: sube la de este pedido.');
  end if;
  update public.orders set payment_receipt_url = v_url where id = v_id;
  insert into public.order_events (order_id, actor, event, payment_method, total, note)
  values (v_id, auth.uid(), 'comprobante', 'transferencia', v_order.total,
          'El cliente subió la captura de la transferencia desde el seguimiento.');
  return jsonb_build_object('ok', true, 'order_id', v_id);
end $$;

revoke all on function public.attach_order_receipt(jsonb) from public;
grant execute on function public.attach_order_receipt(jsonb) to anon, authenticated;

comment on function public.attach_order_receipt(jsonb) is
  '6.4 (B6.1, Q-B6.9): liga la captura de una transferencia subida después. {order_id, receipt_url}: la llave es el id del pedido (como track_orders_v2); el archivo debe existir en payment-receipts, ser de la última hora y no estar en otro pedido ni pago. Un pedido: por transferencia, sin cobrar, sin cancelar y sin captura (no se reemplaza desde la web); deja el evento «comprobante». La cuenta de una reserva de la web: crea el pago del anticipo por verificar (todo o la mitad de lo que tienen sus cuentas). 10 intentos por minuto por conexión y 5 por hora por pedido. Devuelve {ok, order_id | reservation_id, amount} o {ok:false, error, message}. Desde F-270 (29-oct, D76), en la cuenta de una reserva reescribe sin cambiar valores los pedidos de sus cuentas (reservation_touch_orders), para que el panel en vivo vea el pago por verificar.';

-- ---------------------------------------------------------------------
-- 3) Lo interno del pedido, solo para el dueño y el personal (F-275)
-- ---------------------------------------------------------------------
-- La regla de order_events_select_admin_or_staff: el dueño, o orders.view
-- en la sucursal del pedido y lo que Órdenes muestra hoy. El cliente ya no
-- lee los ajustes (costo, nota, quién autorizó), la entrega (lo que se paga
-- al motorizado) ni los cambios de sus platos (insumo y cantidad).
-- order_adjustments tiene tenant_id: el dueño lee los de su negocio, como
-- toda lectura del dueño desde F-127 (verificar-policies-del-negocio.sql §1).
drop policy if exists order_adjustments_select on public.order_adjustments;
create policy order_adjustments_select on public.order_adjustments
  for select to authenticated
  using (((select public.is_admin()) and tenant_id = (select public.current_tenant_id()))
         or exists (select 1 from public.orders o
                     where o.id = order_adjustments.order_id
                       and o.branch_id = any((select public.permission_branches('orders.view'))::uuid[])
                       and public.order_visible_without_history(o)));

-- Quedan order_delivery_admin_select y order_delivery_staff_select; el
-- titular recibe sus coordenadas con export_my_data.
drop policy if exists order_delivery_owner_select on public.order_delivery;

drop policy if exists order_item_modifiers_read on public.order_item_modifiers;
create policy order_item_modifiers_read on public.order_item_modifiers
  for select to authenticated
  using ((select public.is_admin())
         or exists (select 1 from public.order_items oi
                      join public.orders o on o.id = oi.order_id
                     where oi.id = order_item_modifiers.order_item_id
                       and o.branch_id = any((select public.permission_branches('orders.view'))::uuid[])
                       and public.order_visible_without_history(o)));
