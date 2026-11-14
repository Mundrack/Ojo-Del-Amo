-- =====================================================================
-- Un pedido de otro negocio no existe para quien llama (B9.1 del plan de
-- cierre, F-37, primera tanda: lo que mueve dinero, stock o estados).
--
-- is_admin() vale para todos los negocios y estas funciones saltan la RLS
-- (security definer): con el id de un pedido de otro negocio, su dueño podía
-- cancelarlo, anularlo, cobrarlo, facturarlo, corregirlo, despacharlo o
-- marcar pagado su motorizado. Desde P4b lo miraban solo pedir y decidir
-- devoluciones (order_in_my_tenant); add_billing_to_order,
-- save_push_subscription y dismiss_uninvoiced_sale ya filtraban por su
-- cuenta, y revert_payment ya no toca pedidos.
--
-- Cada función responde not_found (como si no existiera) antes de cualquier
-- cambio: cancel_order, void_order, confirm_payment, add_courtesy_item,
-- correct_order_item, prepare_invoice, dispatch_order, get_charge_rule,
-- reopen_order, close_not_picked_up, attach_order_receipt (la del público),
-- mark_driver_paid y demo_clear_delivery_locations; order_has_invoice
-- responde false. Hoy hay un solo negocio: importa para la plantilla
-- (docs/34). CREATE OR REPLACE conserva los permisos de cada una.
--
-- Idempotente y no destructiva.
-- =====================================================================


-- cancel_order
create or replace function public.cancel_order(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_note_max  constant int := 300;
  v_order     public.orders%rowtype;
  v_id        uuid;
  v_code      text;
  v_note      text;
  v_paid      boolean;
begin
  if auth.uid() is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Inicia sesión.');
  end if;
  if not exists (select 1 from public.profiles where id = auth.uid() and role in ('admin', 'personal')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el personal del local cancela pedidos.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos.');
  end if;
  v_id := public.try_uuid(p->>'order_id');
  v_code := nullif(p->>'reason_code', '');
  v_note := nullif(btrim(coalesce(p->>'note', '')), '');
  if v_id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta el pedido.');
  end if;
  if not public.order_reason_ok('cancel', v_code, v_note) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige el motivo de la lista; con «Otro motivo», escribe una nota de 3 a 300 caracteres.');
  end if;
  select * into v_order from public.orders where id = v_id for update;
  -- F-37 (B9.1): un pedido de otro negocio no existe para quien llama.
  if not found or not public.order_in_my_tenant(v_id) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  -- 6.1 B: una cuenta con platos pedidos al reservar, de una reserva con un
  -- anticipo verificado o por verificar, se resuelve desde la reserva (su
  -- devolución en dos pasos llega en B-2): si no, el anticipo quedaría sin
  -- platos donde repartirse (revisión de B, #3).
  if public.order_reservation_locked(v_order.id) then
    return jsonb_build_object('ok', false, 'error', 'reservation_advance',
      'message', 'Esta cuenta tiene platos pagados (o por pagar) con el anticipo de su reserva: se resuelve desde la reserva.');
  end if;
  if v_order.status = 'cancelada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese pedido ya está cancelado.');
  end if;
  if public.order_kitchen_started(v_order) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La cocina ya empezó: usa «Anular con autorización».');
  end if;
  v_paid := v_order.payment_status = 'pagada';
  -- R3: lo cobrado se devuelve en dos pasos (request_refund y decide_refund).
  if v_paid and v_order.total > 0 then
    return jsonb_build_object('ok', false, 'error', 'refund_request_required',
      'message', 'Este pedido está cobrado: la caja pide la devolución y la autoriza un gerente.');
  end if;
  -- F-40 (6.4, B6.1): una transferencia con su captura sin verificar puede
  -- ser dinero que ya llegó. Se cancela sin cobrar solo diciendo que no
  -- llegó (revisado el banco); si llegó, se cobra y se devuelve (R3).
  if not v_paid and v_order.payment_method = 'transferencia'
     and v_order.payment_receipt_url is not null
     and v_code is distinct from 'payment_not_received' then
    return jsonb_build_object('ok', false, 'error', 'receipt_unverified',
      'message', 'Este pedido tiene la captura de una transferencia sin verificar: revisa el banco. Si el dinero llegó, cóbralo y pide la devolución; si no llegó, cancela con el motivo «No llegó el pago».');
  end if;
  if not public.is_admin()
     and not public.has_permission(case when v_paid then 'payments.refund' else 'orders.update_status' end,
                                   v_order.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Cancelar lo autoriza quien cambia el estado de los pedidos en esta sucursal, o el dueño.');
  end if;
  -- Todos dejan rastro con su contraseña, también el dueño (R35, respuesta 3).
  if not public.recent_password_auth() then
    return public.password_reauth_required();
  end if;

  perform set_config('ojo.order_reason', v_code, true);
  perform set_config('ojo.order_reason_note', coalesce(left(v_note, c_note_max), ''), true);
  update public.orders
     set status = 'cancelada', cancel_kind = 'cancel', cancel_reason_code = v_code, cancelled_by = auth.uid()
   where id = v_id;
  perform set_config('ojo.order_reason', '', true);
  perform set_config('ojo.order_reason_note', '', true);
  perform public.log_audit('orders.cancelled', 'order', v_id::text,
    jsonb_build_object('reason_code', v_code, 'reason', v_note, 'refund', false,
                       'total', v_order.total, 'payment_method', v_order.payment_method));
  return jsonb_build_object('ok', true, 'order_id', v_id, 'refunded', false, 'cash_movement', false);
end $$;
revoke all on function public.cancel_order(jsonb) from public, anon;
grant execute on function public.cancel_order(jsonb) to authenticated;

-- void_order
create or replace function public.void_order(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_note_max  constant int := 300;
  v_order     public.orders%rowtype;
  v_id        uuid;
  v_code      text;
  v_note      text;
  v_paid      boolean;
  v_waste     boolean;
begin
  if auth.uid() is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Inicia sesión.');
  end if;
  if not exists (select 1 from public.profiles where id = auth.uid() and role in ('admin', 'personal')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el personal del local anula pedidos.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos.');
  end if;
  v_id := public.try_uuid(p->>'order_id');
  v_code := nullif(p->>'reason_code', '');
  v_note := nullif(btrim(coalesce(p->>'note', '')), '');
  if v_id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta el pedido.');
  end if;
  if not public.order_reason_ok('void', v_code, v_note) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige el motivo de la lista; con «Otro motivo», escribe una nota de 3 a 300 caracteres.');
  end if;
  select * into v_order from public.orders where id = v_id for update;
  -- F-37 (B9.1): un pedido de otro negocio no existe para quien llama.
  if not found or not public.order_in_my_tenant(v_id) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  -- 6.1 B: una cuenta con platos pedidos al reservar, de una reserva con un
  -- anticipo verificado o por verificar, se resuelve desde la reserva (su
  -- devolución en dos pasos llega en B-2): si no, el anticipo quedaría sin
  -- platos donde repartirse (revisión de B, #3).
  if public.order_reservation_locked(v_order.id) then
    return jsonb_build_object('ok', false, 'error', 'reservation_advance',
      'message', 'Esta cuenta tiene platos pagados (o por pagar) con el anticipo de su reserva: se resuelve desde la reserva.');
  end if;
  v_paid := v_order.payment_status = 'pagada';
  if not public.is_admin() and (not public.has_permission('orders.adjust', v_order.branch_id)
       or (v_paid and not public.has_permission('payments.refund', v_order.branch_id))) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Anular lo autoriza el dueño o quien tiene «Anular, corregir y dar cortesías» (y, si está cobrado, «Revertir cobros y devolver dinero»).');
  end if;
  if v_order.status = 'cancelada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese pedido ya está cancelado.');
  end if;
  if v_order.status = 'nueva' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La cocina todavía no empezó: usa «Cancelar».');
  end if;
  if v_paid and public.order_was_delivered(v_order) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Un pedido entregado y cobrado no se anula.');
  end if;
  if v_paid and v_order.total > 0 then
    -- R1: con la cocina empezada no se devuelve, salvo falla nuestra o
    -- pedido duplicado; eso va en dos pasos (R3).
    if v_code in ('restaurant_error', 'duplicate') then
      return jsonb_build_object('ok', false, 'error', 'refund_request_required',
        'message', 'Este pedido está cobrado: la caja pide la devolución y la autoriza un gerente.');
    end if;
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'El cliente ya pagó y la cocina empezó: no se devuelve el dinero (regla del negocio). Solo se devuelve si la falla es del restaurante o el pedido está duplicado.');
  end if;
  if not public.recent_password_auth() then
    return public.password_reauth_required();
  end if;

  v_waste := public.order_void_waste(v_order, v_code);
  perform set_config('ojo.order_reason', v_code, true);
  perform set_config('ojo.order_reason_note', coalesce(left(v_note, c_note_max), ''), true);
  -- stock_restored_at en el mismo UPDATE: order_status_guard no devuelve nada.
  update public.orders
     set status = 'cancelada', cancel_kind = 'void', cancel_reason_code = v_code, cancelled_by = auth.uid(),
         stock_restored_at = case when stock_consumed is not null then coalesce(stock_restored_at, now())
                                  else stock_restored_at end
   where id = v_id;
  perform set_config('ojo.order_reason', '', true);
  perform set_config('ojo.order_reason_note', '', true);
  perform public.log_audit('orders.voided', 'order', v_id::text,
    jsonb_build_object('reason_code', v_code, 'reason', v_note, 'from_status', v_order.status,
                       'refund', false, 'waste', v_waste, 'total', v_order.total,
                       'payment_method', v_order.payment_method));
  return jsonb_build_object('ok', true, 'order_id', v_id, 'refunded', false, 'waste', v_waste,
    'cash_movement', false);
end $$;
revoke all on function public.void_order(jsonb) from public, anon;
grant execute on function public.void_order(jsonb) to authenticated;

-- confirm_payment
create or replace function public.confirm_payment(p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  c_name_max    constant int := 120;
  c_email_max   constant int := 254;
  c_address_max constant int := 300;
  v_order       public.orders%rowtype;
  v_id          uuid;
  v_method      text;
  v_billing     jsonb;
  v_type        text;
  v_bid         text;
  v_bname       text;
  v_bemail      text;
  v_baddr       text;
  v_invoiced    boolean;
  v_number      text;
  v_status      text;
  v_pending_msg text;
begin
  if auth.uid() is null or not (public.is_admin() or public.has_permission('payments.confirm')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para registrar cobros.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos del cobro.');
  end if;
  v_id := public.try_uuid(p->>'order_id');
  if v_id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta el pedido.');
  end if;
  -- 6.1 B: la reserva de la cuenta se bloquea primero (el mismo orden que
  -- add_order_items y el cierre automático).
  perform 1 from public.reservations r
    join public.reservation_accounts a on a.reservation_id = r.id
    join public.orders o on o.reservation_account_id = a.id
   where o.id = v_id
     for update of r;
  select * into v_order from public.orders where id = v_id for update;
  -- F-37 (B9.1): un pedido de otro negocio no existe para quien llama.
  if not found or not public.order_in_my_tenant(v_id) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  if not public.is_admin() and not public.has_permission('payments.confirm', v_order.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para registrar cobros en esta sucursal.');
  end if;
  if v_order.status = 'cancelada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Un pedido cancelado no se cobra.');
  end if;
  if v_order.reservation_account_id is not null and exists (
       select 1 from public.reservation_payments rp
         join public.reservation_accounts ra on ra.reservation_id = rp.reservation_id
        where ra.id = v_order.reservation_account_id and rp.status = 'por_verificar') then
    return jsonb_build_object('ok', false, 'error', 'reservation_payment_pending',
      'message', 'Esta reserva tiene una transferencia por verificar: verifícala o recházala en «Pagos de la reserva» antes de cobrar la cuenta.');
  end if;
  -- `from` es lo que vio la tarjeta: si otra pantalla ya lo cobró, se avisa.
  if v_order.payment_status <> 'pendiente'
     or coalesce(p->>'from', 'pendiente') <> 'pendiente' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', case when v_order.payment_status = 'reembolsada'
                      then 'Este pedido ya se devolvió: no se vuelve a cobrar.'
                      else 'Este pedido ya está cobrado: cambió en otra pantalla.' end);
  end if;

  -- La forma de pago: la que llega o la del pedido; «pendiente» no cobra.
  v_method := coalesce(nullif(p->>'payment_method', ''), v_order.payment_method::text);
  if v_method is null or v_method not in ('efectivo', 'tarjeta', 'transferencia') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige cómo pagó el cliente: efectivo, tarjeta o transferencia.');
  end if;
  -- 3b: un pago en línea lo confirma PayPhone (online_payment_confirm), no la
  -- caja; si el cliente terminó pagando de otra forma, se cobra con esa.
  if v_order.online_payment and v_method = 'tarjeta' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Este pedido se paga con tarjeta en línea: el cobro lo confirma PayPhone. Si el cliente pagó de otra forma, elige esa forma.');
  end if;

  -- El comprobante: el que llega o el que ya tiene el pedido.
  v_billing := p->'billing';
  if v_billing is not null and jsonb_typeof(v_billing) not in ('object', 'null') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige el comprobante.');
  end if;
  if jsonb_typeof(v_billing) = 'null' then
    v_billing := null;
  end if;
  v_invoiced := exists (select 1 from public.electronic_invoices where order_id = v_id and doc_type = '01');
  if v_billing is null then
    v_type := coalesce(v_order.billing_type::text, 'consumidor_final');
    v_bid := v_order.billing_id;
    v_bname := v_order.billing_name;
    v_bemail := v_order.billing_email;
    v_baddr := v_order.billing_address;
  else
    v_type := coalesce(nullif(v_billing->>'type', ''), 'consumidor_final');
    v_bid := nullif(regexp_replace(coalesce(v_billing->>'id', ''), '\D', '', 'g'), '');
    v_bname := nullif(btrim(coalesce(v_billing->>'name', '')), '');
    v_bemail := nullif(lower(btrim(coalesce(v_billing->>'email', ''))), '');
    v_baddr := nullif(btrim(coalesce(v_billing->>'address', '')), '');
  end if;
  if v_type not in ('consumidor_final', 'factura') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Tipo de comprobante no válido.');
  end if;
  -- Con factura ya emitida, el comprobante no cambia (se corrige con nota de crédito).
  if not v_invoiced then
    if v_type = 'factura' and (v_bid is null or not public.is_valid_billing_id(v_bid) or v_bname is null
       or char_length(v_bname) > c_name_max
       or char_length(coalesce(v_bemail, '')) > c_email_max
       or (v_bemail is not null and v_bemail !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$')
       or char_length(coalesce(v_baddr, '')) > c_address_max) then
      return jsonb_build_object('ok', false, 'error', 'invalid_billing_id',
        'message', 'Revisa la cédula o el RUC, el nombre y el correo de la factura.');
    end if;
    -- Sin excepción para la semilla: un cobro con «Cobrar» siempre se factura
    -- (orders_auto_invoice solo la exime con la fecha real en el mismo cambio).
    -- El tope se mide con el importe de la factura, el mismo que compara
    -- prepare_invoice (revisión de P2): el recargo de servicio cuenta.
    if v_type = 'consumidor_final'
       and public.sri_buyer_required(v_order.branch_id, public.sri_order_invoice_amount(v_id)) then
      return public.billing_required_response(v_order.branch_id, false);
    end if;
  end if;
  -- G05: con turnos de caja, el efectivo del personal entra en su turno abierto.
  if v_method = 'efectivo' and not public.is_admin() and public.is_module_enabled('module_caja')
     and not exists (select 1 from public.cash_sessions
                      where opened_by = auth.uid() and status = 'open' and branch_id = v_order.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'cash_session_required',
      'message', 'Abre tu turno de caja en esta sucursal antes de cobrar en efectivo.');
  end if;

  if not v_invoiced and v_billing is not null then
    update public.orders set
      billing_type = v_type::public.billing_type,
      billing_id = case when v_type = 'factura' then v_bid end,
      billing_name = case when v_type = 'factura' then v_bname end,
      billing_email = case when v_type = 'factura' then v_bemail end,
      billing_address = case when v_type = 'factura' then v_baddr end
    where id = v_id;
  end if;
  if not public.order_mark_paid(v_id, v_method, null) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Este pedido ya está cobrado: cambió en otra pantalla.');
  end if;

  -- La factura del cobro (3.1) sale ahora y no al final de la transacción:
  -- así se devuelve su número. Mismo disparador, mismas reglas.
  set constraints public.trg_orders_auto_invoice immediate;
  set constraints public.trg_orders_auto_invoice deferred;
  select i.establishment_code || '-' || i.emission_point_code || '-' || lpad(i.sequential::text, 9, '0'), i.status
    into v_number, v_status
    from public.electronic_invoices i where i.order_id = v_id and i.doc_type = '01';
  select u.message into v_pending_msg from public.uninvoiced_sales u
   where u.order_id = v_id and u.resolved_at is null;
  return jsonb_build_object('ok', true, 'order_id', v_id, 'payment_method', v_method,
    'billing_type', v_type, 'number', v_number, 'invoice_status', v_status,
    'invoice_message', v_pending_msg);
end $$;
revoke all on function public.confirm_payment(jsonb) from public, anon;
grant execute on function public.confirm_payment(jsonb) to authenticated;

-- add_courtesy_item
create or replace function public.add_courtesy_item(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_note_max constant int := 300;
  c_qty_max  constant int := 20;
  v_order    public.orders%rowtype;
  v_menu     public.menu_items%rowtype;
  v_id       uuid;
  v_menu_id  uuid;
  v_qty      int;
  v_variant  text;
  v_vlabel   text;
  v_code     text;
  v_note     text;
  v_label    text;
  v_take     jsonb;
  v_line_id  uuid;
  v_adj      uuid;
begin
  if auth.uid() is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Inicia sesión.');
  end if;
  if not exists (select 1 from public.profiles where id = auth.uid() and role in ('admin', 'personal')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el personal del local da cortesías.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos.');
  end if;
  v_id := public.try_uuid(p->>'order_id');
  v_menu_id := public.try_uuid(p->>'menu_item_id');
  v_qty := public.try_int(p->>'quantity');
  v_variant := nullif(btrim(coalesce(p->>'variant', '')), '');
  v_code := nullif(p->>'reason_code', '');
  v_note := nullif(btrim(coalesce(p->>'note', '')), '');
  if v_id is null or v_menu_id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta el pedido o el plato.');
  end if;
  if v_qty is null or v_qty < 1 or v_qty > c_qty_max then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('Elige la cantidad: de 1 a %s.', c_qty_max));
  end if;
  if not public.order_reason_ok('courtesy', v_code, v_note) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige el motivo de la lista; con «Otro motivo», escribe una nota de 3 a 300 caracteres.');
  end if;
  select * into v_order from public.orders where id = v_id for update;
  -- F-37 (B9.1): un pedido de otro negocio no existe para quien llama.
  if not found or not public.order_in_my_tenant(v_id) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  if not public.is_admin() and not public.has_permission('orders.adjust', v_order.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Una cortesía la autoriza el dueño o quien tiene «Anular, corregir y dar cortesías».');
  end if;
  -- Sale con la cocina: desde la preparación. En el local, también después
  -- de servir (el postre de la casa); el pedido vuelve a la cocina. Antes de
  -- la preparación no, para que una cancelación no tenga que devolverla.
  if v_order.status = 'cancelada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese pedido está cancelado.');
  end if;
  if v_order.status = 'nueva' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Pasa primero el pedido a preparación: la cortesía sale con la cocina.');
  end if;
  if v_order.status in ('motorizado', 'retirada')
     or (v_order.status = 'entregado' and v_order.order_type not in ('restaurante', 'reserva')) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ese pedido ya salió del local: la cortesía va en el próximo.');
  end if;
  if exists (select 1 from public.refund_requests r
              where r.order_id = v_id and r.status = 'pendiente' and r.kind in ('cancel', 'void')) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Este pedido tiene una devolución por decidir: primero que se autorice o se rechace.');
  end if;
  select * into v_menu from public.menu_items where id = v_menu_id and is_active;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese plato no está en la carta.');
  end if;
  if v_variant is not null then
    select e->>'label' into v_vlabel
      from jsonb_array_elements(coalesce(v_menu.variants, '[]'::jsonb)) e
     where e->>'key' = v_variant or e->>'label' = v_variant
     limit 1;
    if v_vlabel is null then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Esa variante no es de ese plato.');
    end if;
  end if;
  if not public.recent_password_auth() then
    return public.password_reauth_required();
  end if;

  -- Lo que usa la cocina, como «cortesia» (Cortesías y pérdidas de servicio,
  -- R5). No entra en stock_consumed: si después se anula, la cortesía ya se
  -- hizo y sigue siendo pérdida.
  v_label := format('Cortesía %s× %s', v_qty, v_menu.name);
  v_take := public.order_take_stock(v_id, 'cortesia',
    (select coalesce(jsonb_object_agg(rc.inventory_item_id, round(rc.quantity_needed * v_qty, 3)), '{}'::jsonb)
       from public.recipes rc where rc.menu_item_id = v_menu.id and rc.quantity_needed > 0),
    v_label);
  if coalesce(v_take->>'ok', 'false') <> 'true' then
    return v_take;
  end if;
  insert into public.order_items (order_id, menu_item_id, name, variant_label, quantity, unit_price, subtotal, line_kind)
  values (v_id, v_menu.id, left(v_menu.name, 140), left(v_vlabel, 40), v_qty, 0, 0, 'cortesia')
  returning id into v_line_id;
  insert into public.order_adjustments (tenant_id, order_id, order_item_id, kind, item_snapshot, quantity, cost,
                                        reason_code, note, authorized_by)
  values (coalesce((select b.tenant_id from public.branches b where b.id = v_order.branch_id),
                   public.current_tenant_id()), v_id, v_line_id, 'courtesy',
          jsonb_build_object('menu_item_id', v_menu.id, 'name', v_menu.name, 'variant_label', v_vlabel,
                             'menu_price', v_menu.price),
          v_qty, (v_take->>'cost')::numeric, v_code, left(v_note, c_note_max), auth.uid())
  returning id into v_adj;
  insert into public.order_events (order_id, event, actor, note, reason_code)
  values (v_id, 'ajuste', auth.uid(), left(v_label || coalesce(': ' || v_note, ''), 300), v_code);

  perform set_config('ojo.order_reason', v_code, true);
  perform set_config('ojo.order_reason_note', coalesce(left(v_note, c_note_max), ''), true);
  update public.orders set status = 'preparando' where id = v_id;
  perform set_config('ojo.order_reason', '', true);
  perform set_config('ojo.order_reason_note', '', true);
  perform public.log_audit('orders.courtesy_added', 'order', v_id::text,
    jsonb_build_object('item_id', v_line_id, 'menu_item_id', v_menu.id, 'name', v_menu.name, 'quantity', v_qty,
                       'reason_code', v_code, 'reason', v_note, 'from_status', v_order.status,
                       'cost', (v_take->>'cost')::numeric));
  return jsonb_build_object('ok', true, 'order_id', v_id, 'item_id', v_line_id, 'adjustment_id', v_adj,
    'cost', (v_take->>'cost')::numeric);
end $$;
revoke all on function public.add_courtesy_item(jsonb) from public, anon;
grant execute on function public.add_courtesy_item(jsonb) to authenticated;

-- correct_order_item
create or replace function public.correct_order_item(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_note_max constant int := 300;
  v_order    public.orders%rowtype;
  v_line     public.order_items%rowtype;
  v_id       uuid;
  v_line_id  uuid;
  v_qty      int;
  v_code     text;
  v_note     text;
  v_label    text;
  v_take     jsonb;
  v_adj      uuid;
begin
  if auth.uid() is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Inicia sesión.');
  end if;
  if not exists (select 1 from public.profiles where id = auth.uid() and role in ('admin', 'personal')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el personal del local corrige pedidos.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos.');
  end if;
  v_id := public.try_uuid(p->>'order_id');
  v_line_id := public.try_uuid(p->>'item_id');
  v_qty := public.try_int(p->>'quantity');
  v_code := nullif(p->>'reason_code', '');
  v_note := nullif(btrim(coalesce(p->>'note', '')), '');
  if v_id is null or v_line_id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta el pedido o el plato.');
  end if;
  if not public.order_reason_ok('remake', v_code, v_note) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige el motivo de la lista; con «Otro motivo», escribe una nota de 3 a 300 caracteres.');
  end if;
  select * into v_order from public.orders where id = v_id for update;
  -- F-37 (B9.1): un pedido de otro negocio no existe para quien llama.
  if not found or not public.order_in_my_tenant(v_id) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  if not public.is_admin() and not public.has_permission('orders.adjust', v_order.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Corregir un plato lo autoriza el dueño o quien tiene «Anular, corregir y dar cortesías».');
  end if;
  select * into v_line from public.order_items where id = v_line_id and order_id = v_id;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese plato no está en el pedido.');
  end if;
  if v_qty is null or v_qty < 1 or v_qty > v_line.quantity then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('Elige cuántos rehacer: de 1 a %s.', v_line.quantity));
  end if;
  if v_order.status = 'cancelada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese pedido está cancelado.');
  end if;
  if v_order.status = 'nueva' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La cocina todavía no empezó: no hay nada que rehacer.');
  end if;
  if exists (select 1 from public.refund_requests r
              where r.order_id = v_id and r.status = 'pendiente' and r.kind in ('cancel', 'void')) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Este pedido tiene una devolución por decidir: primero que se autorice o se rechace.');
  end if;
  if not public.recent_password_auth() then
    return public.password_reauth_required();
  end if;

  -- La merma: lo que la cocina vuelve a usar para las unidades a rehacer. La
  -- factura y el total no cambian (es el mismo plato).
  v_label := format('Rehacer %s× %s', v_qty, v_line.name);
  v_take := public.order_take_stock(v_id, 'merma',
    (select coalesce(jsonb_object_agg(n.inventory_item_id, n.needed), '{}'::jsonb)
       from public.order_line_stock_needs(v_line_id, v_qty) n),
    v_label);
  if coalesce(v_take->>'ok', 'false') <> 'true' then
    return v_take;
  end if;
  insert into public.order_adjustments (tenant_id, order_id, order_item_id, kind, item_snapshot, quantity, cost,
                                        reason_code, note, authorized_by)
  values (coalesce((select b.tenant_id from public.branches b where b.id = v_order.branch_id),
                   public.current_tenant_id()), v_id, v_line_id, 'remake',
          jsonb_build_object('menu_item_id', v_line.menu_item_id, 'name', v_line.name,
                             'variant_label', v_line.variant_label, 'modifiers_label', v_line.modifiers_label,
                             'unit_price', v_line.unit_price, 'quantity', v_line.quantity,
                             'line_kind', v_line.line_kind),
          v_qty, (v_take->>'cost')::numeric, v_code, left(v_note, c_note_max), auth.uid())
  returning id into v_adj;
  insert into public.order_events (order_id, event, actor, note, reason_code)
  values (v_id, 'ajuste', auth.uid(), left(v_label || coalesce(': ' || v_note, ''), 300), v_code);

  -- Vuelve a la cocina. Si ya estaba ahí, el «toque» avisa a la tarjeta en
  -- vivo (Realtime solo mira orders).
  perform set_config('ojo.order_reason', v_code, true);
  perform set_config('ojo.order_reason_note', coalesce(left(v_note, c_note_max), ''), true);
  update public.orders set status = 'preparando' where id = v_id;
  perform set_config('ojo.order_reason', '', true);
  perform set_config('ojo.order_reason_note', '', true);
  perform public.log_audit('orders.item_remade', 'order', v_id::text,
    jsonb_build_object('item_id', v_line_id, 'name', v_line.name, 'quantity', v_qty, 'reason_code', v_code,
                       'reason', v_note, 'from_status', v_order.status, 'cost', (v_take->>'cost')::numeric));
  return jsonb_build_object('ok', true, 'order_id', v_id, 'adjustment_id', v_adj,
    'cost', (v_take->>'cost')::numeric);
end $$;
revoke all on function public.correct_order_item(jsonb) from public, anon;
grant execute on function public.correct_order_item(jsonb) to authenticated;

-- prepare_invoice
create or replace function public.prepare_invoice(p_order uuid)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_order    public.orders%rowtype;
  v_entity   public.legal_entities%rowtype;
  v_cfg      public.sri_issuer_settings%rowtype;
  v_estab    public.sri_establishments%rowtype;
  v_point    public.sri_emission_points%rowtype;
  v_register uuid;
  v_today    date := (now() at time zone 'America/Guayaquil')::date;
  v_type     text;
  v_bid      text;
  v_bname    text;
  v_payment  text;
  -- 6.1 B: el anticipo de la reserva y las formas de pago de la factura.
  v_adv      numeric;
  v_pays     jsonb;
  v_single   text;
  v_fix      text;
  v_numeric  text;
  v_key48    text;
  v_key      text;
  v_id       uuid;
  v_line     int := 0;
  v_l        record;
  v_subtotal numeric := 0;
  v_taxsum   numeric := 0;
  v_tip      numeric := 0;
  v_rates    jsonb := '{}'::jsonb;
begin
  -- H26: también la factura automática del cobro (orders_auto_invoice
  -- marca la transacción con ojo.invoice_auto; un cliente no puede fijarla
  -- por la API). 3.1: y quien tiene «enviar facturas» sin cobrar ni caja.
  if not public.is_admin() and coalesce(current_setting('ojo.invoice_auto', true), '') <> '1'
     and not public.invoice_send_allowed() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el dueño o quien envía facturas prepara facturas.');
  end if;
  if not public.is_module_enabled('module_facturacion') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'La facturación electrónica está apagada (Configuración → Módulos).');
  end if;
  -- El pedido se bloquea antes de mirarlo, como en confirm_payment y
  -- revert_payment (revisión de P2, P2-08): si alguien revierte el cobro a la
  -- vez, una de las dos espera a la otra. Así nunca queda un pedido pendiente
  -- con factura (la reversión ve la factura y responde has_invoice, o esta ve
  -- el pedido pendiente y responde invalid_state). En el cobro, el pedido ya
  -- está bloqueado por la misma transacción.
  select * into v_order from public.orders where id = p_order for update;
  -- F-37 (B9.1): un pedido de otro negocio no existe para quien llama.
  if not found or not public.order_in_my_tenant(p_order) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  if v_order.payment_status <> 'pagada' or v_order.status = 'cancelada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Solo se factura un pedido cobrado: una factura a consumidor final ya no se anula.');
  end if;
  if exists (select 1 from public.electronic_invoices where order_id = p_order) then
    return jsonb_build_object('ok', false, 'error', 'duplicate', 'message', 'Ese pedido ya tiene factura.');
  end if;

  -- Emisor, establecimiento y punto de emisión del pedido.
  select le.* into v_entity from public.branches b join public.legal_entities le on le.id = b.legal_entity_id
   where b.id = v_order.branch_id;
  select * into v_cfg from public.sri_issuer_settings where legal_entity_id = v_entity.id;
  select * into v_estab from public.sri_establishments where branch_id = v_order.branch_id;
  if v_entity.ruc is null or v_cfg.legal_entity_id is null or v_estab.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', 'Completa el RUC, los datos del emisor y el establecimiento en Configuración → Facturación.');
  end if;
  -- La caja del cobro en efectivo; la web, su caja propia; si no, la principal.
  v_register := coalesce(
    (select cash_register_id from public.cash_sessions where id = v_order.cash_session_id),
    case when v_order.channel = 'web' then
      (select id from public.cash_registers where branch_id = v_order.branch_id and kind = 'web' limit 1) end,
    (select id from public.cash_registers where branch_id = v_order.branch_id and kind = 'pos' and active
      order by created_at limit 1));
  -- Un bloqueo por punto de emisión: numeración sin huecos.
  select * into v_point from public.sri_emission_points
   where cash_register_id = v_register and environment = v_cfg.environment and doc_type = '01'
   for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', 'La caja de este pedido no tiene punto de emisión (Configuración → Facturación).');
  end if;

  -- Comprador: RUC (04), cédula (05) o consumidor final (07).
  v_bid := nullif(regexp_replace(coalesce(v_order.billing_id, ''), '\D', '', 'g'), '');
  if v_order.billing_type = 'factura' and v_bid ~ '^[0-9]{13}$' then
    v_type := '04';
  elsif v_order.billing_type = 'factura' and v_bid ~ '^[0-9]{10}$' then
    v_type := '05';
  else
    v_type := '07';
    v_bid := '9999999999999';
  end if;
  v_bname := case when v_type = '07' then 'CONSUMIDOR FINAL'
                  else left(btrim(coalesce(v_order.billing_name, v_order.customer_name)), 300) end;
  v_payment := case v_order.payment_method
    when 'efectivo' then '01' when 'transferencia' then '20'
    -- 3b.3: con tarjeta en línea, el tipo de la tarjeta que aprobó PayPhone.
    when 'tarjeta' then coalesce(
      (select case when op.card_type ilike 'deb%' then '16' when op.card_type ilike 'cred%' then '19' end
         from public.online_payments op
        where op.order_id = v_order.id and op.status = 'aprobado'
        order by op.confirmed_at desc limit 1),
      v_cfg.card_payment_code) end;
  if v_payment is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'El pedido no tiene una forma de pago válida.');
  end if;

  -- Numeración y clave de acceso (una sola vez, en esta transacción).
  v_numeric := lpad(floor(random() * 100000000)::bigint::text, 8, '0');
  v_key48 := to_char(v_today, 'DDMMYYYY') || '01' || v_entity.ruc || v_cfg.environment::text
          || v_estab.code || v_point.code || lpad(v_point.next_sequential::text, 9, '0')
          || v_numeric || '1';
  v_key := v_key48 || public.sri_access_key_check_digit(v_key48)::text;
  update public.sri_emission_points set next_sequential = next_sequential + 1 where id = v_point.id;

  insert into public.electronic_invoices (
    order_id, customer_id, legal_entity_id, emission_point_id, environment, establishment_code,
    emission_point_code, sequential, access_key, issue_date, issuer, buyer_id_type, buyer_id,
    buyer_name, buyer_address, buyer_email, subtotal, tax_total, total, payment_code,
    totals_by_rate, keep_until, created_by)
  values (
    p_order, v_order.customer_id, v_entity.id, v_point.id, v_cfg.environment, v_estab.code,
    v_point.code, v_point.next_sequential, v_key, v_today,
    jsonb_build_object(
      'ruc', v_entity.ruc, 'legal_name', v_entity.legal_name, 'trade_name', v_cfg.trade_name,
      'head_office_address', v_cfg.head_office_address, 'establishment_address', v_estab.address,
      'keeps_books', v_entity.keeps_books, 'regime', v_entity.regime,
      'rimpe_legend', public.sri_rimpe_legend(v_entity.regime),
      'special_taxpayer', v_cfg.special_taxpayer, 'withholding_agent', v_cfg.withholding_agent,
      'provider_ruc', v_cfg.provider_ruc),
    v_type, v_bid, v_bname,
    case when v_type <> '07' then left(v_order.billing_address, 300) end,
    case when v_type <> '07' then left(v_order.billing_email, 254) end,
    0, 0, 0, v_payment, '[]'::jsonb,
    case when v_cfg.environment = 2 then v_today + interval '7 years' end, auth.uid())
  returning id into v_id;

  -- Líneas (docs/22 §3.9): las de order_tax_lines; los totales son la suma
  -- exacta de las líneas.
  for v_l in select * from public.order_tax_lines(p_order, v_today) loop
    if v_l.rate is null then
      raise exception 'No hay una tarifa de IVA vigente el %: revísala en Configuración → Facturación.',
        to_char(v_today, 'DD/MM/YYYY') using errcode = 'P0001';
    end if;
    insert into public.electronic_invoice_lines (invoice_id, line_no, main_code, description, quantity,
      unit_price, subtotal, rate_code, rate, tax_base, tax_value, order_item_id)
    values (v_id, v_l.line_no, v_l.main_code, v_l.description, v_l.quantity, v_l.unit_price, v_l.base,
            v_l.rate_code, v_l.rate, v_l.base, v_l.tax, v_l.order_item_id);
    v_line := v_l.line_no;
    v_subtotal := v_subtotal + v_l.base;
    v_taxsum := v_taxsum + v_l.tax;
    v_rates := jsonb_set(v_rates, array[v_l.rate_code], jsonb_build_object(
      'code', v_l.rate_code, 'rate', v_l.rate,
      'base', coalesce((v_rates->v_l.rate_code->>'base')::numeric, 0) + v_l.base,
      'value', coalesce((v_rates->v_l.rate_code->>'value')::numeric, 0) + v_l.tax));
  end loop;
  if v_line = 0 then
    raise exception 'El pedido no tiene platos que facturar.' using errcode = 'P0001';
  end if;
  v_tip := round(v_subtotal * v_cfg.service_charge_pct / 100, 2);

  -- Consumidor final: tope del importe total (docs/22 §2.4).
  if v_type = '07' and v_subtotal + v_taxsum + v_tip > v_cfg.final_consumer_cap then
    raise exception 'A consumidor final se factura hasta % dólares: pide los datos del comprador.',
      v_cfg.final_consumer_cap using errcode = 'P0001';
  end if;

  -- 6.1 B: lo pagado por el anticipo de la reserva, con la forma de sus
  -- pagos verificados (en proporción), y el resto con la del cobro.
  v_adv := public.order_advance_applied(p_order);
  if v_adv > 0 then
    select coalesce(jsonb_agg(jsonb_build_object('code', x.code, 'total', x.total) order by x.code), '[]'::jsonb)
      into v_pays
      from (select y.code, sum(y.total)::numeric(12,2) as total
              from (select case p.method when 'efectivo' then '01' when 'transferencia' then '20'
                                         else v_cfg.card_payment_code end as code,
                           round(v_adv * p.amount / sum(p.amount) over (), 2) as total
                      from public.reservation_payments p
                      join public.reservation_accounts a on a.reservation_id = p.reservation_id
                     where a.id = v_order.reservation_account_id and p.status = 'verificado'
                    union all
                    select v_payment, v_subtotal + v_taxsum + v_tip - v_adv) y
             where y.total > 0
             group by y.code) x;
    if jsonb_array_length(v_pays) < 2 then
      -- Una sola forma (el anticipo cubrió todo, o todo fue de la misma):
      -- la factura va por ella, no por la que se eligió al cobrar.
      v_single := v_pays->0->>'code';
      v_pays := null;
    else
      -- El centavo del reparto va a la forma de ahora (si no quedó nada por
      -- cobrar, a la última): así la suma cuadra con el total.
      v_fix := coalesce((select e->>'code' from jsonb_array_elements(v_pays) e where e->>'code' = v_payment),
                        v_pays->(jsonb_array_length(v_pays) - 1)->>'code');
      v_pays := (select jsonb_agg(case when e.v->>'code' = v_fix
                                       then jsonb_set(e.v, '{total}', to_jsonb(round((e.v->>'total')::numeric
                                         + (v_subtotal + v_taxsum + v_tip)
                                         - (select sum((z->>'total')::numeric) from jsonb_array_elements(v_pays) z), 2)))
                                       else e.v end order by e.ord)
                   from jsonb_array_elements(v_pays) with ordinality e(v, ord));
    end if;
  end if;
  update public.electronic_invoices
     set subtotal = v_subtotal, tax_total = v_taxsum, tip = v_tip,
         payments = v_pays,
         payment_code = coalesce(v_single, payment_code),
         total = v_subtotal + v_taxsum + v_tip,
         totals_by_rate = (select coalesce(jsonb_agg(value order by key), '[]'::jsonb) from jsonb_each(v_rates))
   where id = v_id;
  perform public.log_audit('sri.invoice_prepared', 'electronic_invoice', v_id::text,
    jsonb_build_object('number', v_estab.code || '-' || v_point.code || '-' || lpad(v_point.next_sequential::text, 9, '0'),
                       'environment', v_cfg.environment));
  return jsonb_build_object('ok', true, 'invoice_id', v_id, 'access_key', v_key,
    'number', v_estab.code || '-' || v_point.code || '-' || lpad(v_point.next_sequential::text, 9, '0'),
    'total', v_subtotal + v_taxsum + v_tip);
exception when sqlstate 'P0001' then
  return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', sqlerrm);
end $$;
revoke all on function public.prepare_invoice(uuid) from public, anon;
grant execute on function public.prepare_invoice(uuid) to authenticated;

-- dispatch_order
create or replace function public.dispatch_order(
  p_order_id uuid, p_driver_id uuid, p_driver_cost numeric
)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_order  record;
  v_driver record;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador despacha pedidos.');
  end if;
  if not public.is_module_enabled('module_envios') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'Los envíos asistidos todavía no están disponibles.');
  end if;
  if p_order_id is null or p_driver_id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige el pedido y el motorizado.');
  end if;
  if p_driver_cost is null or p_driver_cost < 0 or p_driver_cost > 1000 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El costo del motorizado va de 0 a 1000 dólares.');
  end if;
  -- El pedido se bloquea: dos pantallas no lo despachan a la vez.
  select id, status, order_type into v_order from public.orders where id = p_order_id for update;
  -- F-37 (B9.1): un pedido de otro negocio no existe para quien llama.
  if not found or not public.order_in_my_tenant(p_order_id) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  if v_order.order_type <> 'domicilio' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Solo se despachan pedidos a domicilio.');
  end if;
  -- Misma condición que el botón de cocina: se despacha desde «nueva» o «preparando».
  if v_order.status not in ('nueva', 'preparando') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Este pedido ya no se puede despachar: cambió en otra pantalla. Se actualizó la lista.');
  end if;
  select id, alias, active into v_driver from public.delivery_drivers
   where id = p_driver_id and tenant_id = public.current_tenant_id();
  if not found or not v_driver.active then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige un motorizado activo.');
  end if;
  insert into public.order_delivery (order_id, driver_id, driver_cost, dispatched_at)
  values (p_order_id, p_driver_id, round(p_driver_cost, 2), now())
  on conflict (order_id) do update
     set driver_id = excluded.driver_id,
         driver_cost = excluded.driver_cost,
         dispatched_at = excluded.dispatched_at,
         delivered_at = null,
         driver_paid_at = null;
  update public.orders set status = 'motorizado' where id = p_order_id;
  return jsonb_build_object('ok', true, 'order_id', p_order_id, 'status', 'motorizado',
    'driver', v_driver.alias);
end $$;
revoke all on function public.dispatch_order(uuid, uuid, numeric) from public, anon;
grant execute on function public.dispatch_order(uuid, uuid, numeric) to authenticated;

-- get_charge_rule
create or replace function public.get_charge_rule(p_order uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_branch uuid;
  v_amount numeric;
  v_total  numeric;
  v_paid   numeric;
  v_res    uuid;
begin
  if auth.uid() is null or not (public.is_admin() or public.has_permission('payments.confirm')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para registrar cobros.');
  end if;
  if p_order is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta el pedido.');
  end if;
  select branch_id, total, reservation_account_id into v_branch, v_total, v_res
    from public.orders where id = p_order;
  -- F-37 (B9.1): un pedido de otro negocio no existe para quien llama.
  if not found or not public.order_in_my_tenant(p_order) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  if not public.is_admin() and not public.has_permission('payments.confirm', v_branch) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para registrar cobros en esta sucursal.');
  end if;
  v_amount := public.sri_order_invoice_amount(p_order);
  v_paid := public.order_advance_applied(p_order);
  return jsonb_build_object('ok', true, 'order_id', p_order,
    'invoicing_on', public.is_module_enabled('module_facturacion'),
    'final_consumer_cap', public.sri_final_consumer_cap(v_branch),
    'invoice_amount', v_amount,
    'buyer_required', public.sri_buyer_required(v_branch, v_amount),
    'advance_applied', v_paid,
    'amount_due', v_total - v_paid,
    'advance_pending', v_res is not null and exists (
       select 1 from public.reservation_payments rp
         join public.reservation_accounts ra on ra.reservation_id = rp.reservation_id
        where ra.id = v_res and rp.status = 'por_verificar'));
end $$;
revoke all on function public.get_charge_rule(uuid) from public, anon;
grant execute on function public.get_charge_rule(uuid) to authenticated;

-- reopen_order
create or replace function public.reopen_order(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_note_max constant int := 300;
  v_id    uuid;
  v_code  text;
  v_note  text;
  v_order public.orders%rowtype;
begin
  if auth.uid() is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Inicia sesión.');
  end if;
  -- Revisión de B6.6 (F-94): el permiso antes de buscar el pedido, como
  -- cancel_order: a quien no cambia estados, un pedido que existe y uno que
  -- no responden lo mismo, y no se bloquea ninguna fila.
  if not public.is_admin() and not public.has_permission('orders.update_status') then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Vuelve un pedido a la cocina quien cambia el estado de los pedidos, o el dueño.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos.');
  end if;
  v_id := public.try_uuid(p->>'order_id');
  v_code := nullif(p->>'reason_code', '');
  v_note := nullif(btrim(coalesce(p->>'note', '')), '');
  if v_id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta el pedido.');
  end if;
  if not public.order_reason_ok('reopen', v_code, v_note) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige el motivo de la lista; con «Otro motivo», escribe una nota de 3 a 300 caracteres.');
  end if;
  select * into v_order from public.orders where id = v_id for update;
  -- F-94: el personal actúa sobre lo que ve en Órdenes (la regla del día de
  -- 2.3); un pedido cerrado de días anteriores lo vuelve a abrir el dueño.
  -- F-37 (B9.1): un pedido de otro negocio no existe para quien llama.
  if not found or not public.order_in_my_tenant(v_id)
     or (not public.is_admin() and not public.order_visible_without_history(v_order)) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  if not public.is_admin() and not public.has_permission('orders.update_status', v_order.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Vuelve un pedido a la cocina quien cambia el estado de los pedidos en esta sucursal, o el dueño.');
  end if;
  if v_order.status not in ('entregado', 'retirada', 'motorizado') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Solo vuelve a la cocina un pedido entregado, listo para retirar o en camino.');
  end if;
  if v_order.not_picked_up_at is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Este pedido se cerró como «No retirado»: no vuelve a la cocina.');
  end if;
  -- El motivo llega al evento por log_order_event (como cancel_order).
  perform set_config('ojo.order_reason', v_code, true);
  perform set_config('ojo.order_reason_note', coalesce(left(v_note, c_note_max), ''), true);
  update public.orders set status = 'preparando' where id = v_id;
  perform set_config('ojo.order_reason', '', true);
  perform set_config('ojo.order_reason_note', '', true);
  perform public.log_audit('orders.reopened', 'order', v_id::text,
    jsonb_build_object('reason_code', v_code, 'reason', v_note, 'from', v_order.status));
  return jsonb_build_object('ok', true, 'order_id', v_id);
end $$;
revoke all on function public.reopen_order(jsonb) from public, anon;
grant execute on function public.reopen_order(jsonb) to authenticated;

-- close_not_picked_up
create or replace function public.close_not_picked_up(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_id    uuid;
  v_order public.orders%rowtype;
begin
  if auth.uid() is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Inicia sesión.');
  end if;
  -- F-94: el permiso antes de buscar el pedido (como reopen_order).
  if not public.is_admin() and not public.has_permission('orders.update_status') then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Cierra un pedido quien cambia el estado de los pedidos, o el dueño.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta el pedido.');
  end if;
  v_id := public.try_uuid(p->>'order_id');
  if v_id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta el pedido.');
  end if;
  select * into v_order from public.orders where id = v_id for update;
  -- F-37 (B9.1): un pedido de otro negocio no existe para quien llama.
  if not found or not public.order_in_my_tenant(v_id)
     or (not public.is_admin() and not public.order_visible_without_history(v_order)) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  if not public.is_admin() and not public.has_permission('orders.update_status', v_order.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Cierra un pedido quien cambia el estado de los pedidos en esta sucursal, o el dueño.');
  end if;
  if v_order.order_type <> 'para_llevar' or v_order.status not in ('preparando', 'retirada') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Solo se cierra como «No retirado» un pedido para retirar, en preparación o listo.');
  end if;
  -- R1: lo pagado se queda (la venta cuenta). Sin cobrar, se cancela con su motivo.
  if v_order.payment_status <> 'pagada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Sin cobrar no se cierra como «No retirado»: cancélalo con su motivo.');
  end if;
  if exists (select 1 from public.refund_requests r where r.order_id = v_id and r.status = 'pendiente') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Este pedido tiene una devolución pedida: resuélvela primero.');
  end if;
  perform set_config('ojo.order_reason', 'not_picked_up', true);
  perform set_config('ojo.order_reason_note', 'No retirado: el cliente no lo retiró; cuenta como venta (R1).', true);
  update public.orders set status = 'entregado', not_picked_up_at = now() where id = v_id;
  perform set_config('ojo.order_reason', '', true);
  perform set_config('ojo.order_reason_note', '', true);
  perform public.log_audit('orders.not_picked_up', 'order', v_id::text,
    jsonb_build_object('total', v_order.total));
  return jsonb_build_object('ok', true, 'order_id', v_id);
end $$;
revoke all on function public.close_not_picked_up(jsonb) from public, anon;
grant execute on function public.close_not_picked_up(jsonb) to authenticated;

-- attach_order_receipt
create or replace function public.attach_order_receipt(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  -- La captura se sube y se liga en el mismo momento: un archivo de hace
  -- más de una hora no se acepta (no se reusa uno viejo del bucket).
  c_fresh_minutes constant int := 60;
  -- El tope de un pago de la reserva (reservation_payments_amount_range).
  c_max_payment   constant numeric := 100000;
  v_id    uuid;
  v_url   text;
  v_order public.orders%rowtype;
  v_res   public.reservations%rowtype;
  v_pay   public.reservation_payments%rowtype;
  v_due   numeric(12,2);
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
  if not exists (select 1 from storage.objects o
                  where o.bucket_id = 'payment-receipts' and o.name = public.receipt_path(v_url)
                    and o.created_at > now() - make_interval(mins => c_fresh_minutes)) then
    return jsonb_build_object('ok', false, 'error', 'receipt_not_found',
      'message', 'No encontramos la captura que subiste: vuelve a subirla.');
  end if;

  -- F-85: dos llamadas a la vez con el mismo archivo se turnan; así el
  -- «de nadie más» de abajo no se adelanta entre las dos.
  perform pg_advisory_xact_lock(hashtext('attach_order_receipt:' || public.receipt_path(v_url)));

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
    if exists (select 1 from public.orders where payment_receipt_url = v_url)
       or exists (select 1 from public.reservation_payments where receipt_url = v_url) then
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
  if exists (select 1 from public.orders where payment_receipt_url = v_url)
     or exists (select 1 from public.reservation_payments where receipt_url = v_url) then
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

-- order_has_invoice
create or replace function public.order_has_invoice(p_order uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  -- F-37 (B9.1): de un pedido de otro negocio no se sabe nada.
  select public.order_in_my_tenant(p_order) and exists (select 1 from public.electronic_invoices
                  where order_id = p_order and doc_type = '01');
$$;
revoke all on function public.order_has_invoice(uuid) from public, anon;
grant execute on function public.order_has_invoice(uuid) to authenticated;

-- mark_driver_paid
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

-- demo_clear_delivery_locations
create or replace function public.demo_clear_delivery_locations(p_order_ids uuid[] default null)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_demo_min constant uuid := 'de300000-d3a0-4000-8000-000000000000';
  c_demo_max constant uuid := 'de300000-d3a0-4000-8000-ffffffffffff';
  c_max_ids  constant int := 5000;
  v_deleted  int;
  v_cleared  int;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador quita ubicaciones de demostración.');
  end if;
  -- Siempre por id (regla B13): el script manda los que reconoce como de
  -- demostración con las mismas reglas que al ponerlas.
  if p_order_ids is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Indica los pedidos de demostración a los que se les quita la ubicación.');
  end if;
  if coalesce(array_length(p_order_ids, 1), 0) > c_max_ids then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Como máximo 5000 pedidos por llamada.');
  end if;
  -- Sin despacho (H17), la fila es solo la ubicación: se borra.
  delete from public.order_delivery d
   using public.orders o
   where o.id = d.order_id
     and d.order_id = any (p_order_ids)
     and public.order_in_my_tenant(o.id)
     and o.client_ref between c_demo_min and c_demo_max
     and o.order_type = 'domicilio' and o.customer_id is null
     and d.driver_id is null and d.dispatched_at is null and d.delivered_at is null
     and d.driver_cost is null and d.driver_paid_at is null;
  get diagnostics v_deleted = row_count;
  -- Con despacho, la fila se queda y pierde solo la ubicación.
  update public.order_delivery d
     set lat = null, lng = null, source = null, accuracy_m = null, zone_id = null,
         cell_id = null, distance_km = null, coords_cleared_at = null
    from public.orders o
   where o.id = d.order_id
     and d.order_id = any (p_order_ids)
     and public.order_in_my_tenant(o.id)
     and o.client_ref between c_demo_min and c_demo_max
     and o.order_type = 'domicilio' and o.customer_id is null
     and (d.zone_id is not null or d.lat is not null or d.cell_id is not null);
  get diagnostics v_cleared = row_count;
  return jsonb_build_object('ok', true, 'deleted', v_deleted, 'cleared', v_cleared);
end $$;
revoke all on function public.demo_clear_delivery_locations(uuid[]) from public, anon;
grant execute on function public.demo_clear_delivery_locations(uuid[]) to authenticated;
