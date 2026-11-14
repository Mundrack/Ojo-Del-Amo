-- =====================================================================
-- F-136 (2) · Aprobar «quitar un plato» con el servicio en mesa
--
-- Con el 10 % de servicio (20261027450000), lo que se pide devolver al
-- quitar un plato es el plato más su parte del servicio
-- (request_item_removal). decide_refund seguía comparando lo pedido solo
-- con el plato, así que al aprobarlo lo daba por vencido («El plato cambió
-- desde que se pidió quitarlo»). Ahora calcula otra vez el plato y su parte
-- del servicio, con la misma cuenta, y los compara con lo pedido: si el
-- pedido cambió en medio, sigue vencido.
--
-- Idempotente y no destructiva.
-- =====================================================================

create or replace function public.decide_refund(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_note_min constant int := 3;
  c_note_max constant int := 300;
  v_req      public.refund_requests%rowtype;
  v_order    public.orders%rowtype;
  v_id       uuid;
  v_approve  boolean;
  v_note     text;
  v_self     boolean;
  v_session  text;
  v_problem  text;
  v_refund   jsonb;
  v_waste    boolean := false;
  v_removed  jsonb;
begin
  if auth.uid() is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Inicia sesión.');
  end if;
  if not exists (select 1 from public.profiles where id = auth.uid() and role in ('admin', 'personal')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el personal del local autoriza devoluciones.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' or jsonb_typeof(p->'approve') is distinct from 'boolean' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta la decisión.');
  end if;
  v_id := public.try_uuid(p->>'request_id');
  v_approve := (p->>'approve')::boolean;
  v_note := nullif(btrim(coalesce(p->>'note', '')), '');
  if v_id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta la devolución.');
  end if;
  if v_note is not null and char_length(v_note) > c_note_max then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'La nota pasa de 300 caracteres.');
  end if;
  select * into v_req from public.refund_requests where id = v_id for update;
  if not found or v_req.tenant_id is distinct from public.current_tenant_id() then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa devolución no existe.');
  end if;
  if v_req.status <> 'pendiente' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Esa devolución ya se resolvió.');
  end if;
  -- F-69 (B9.1): la reserva de la cuenta se bloquea antes que el pedido, como
  -- en el cobro y en agregar platos. Cancelar la última cuenta sin cobrar
  -- cierra la reserva (trg_orders_close_reservation): tomarla después del
  -- pedido cruzaba los bloqueos con quien ya la tenía.
  perform 1 from public.reservations r
    join public.reservation_accounts a on a.reservation_id = r.id
    join public.orders o on o.reservation_account_id = a.id
   where o.id = v_req.order_id
     for update of r;
  select * into v_order from public.orders where id = v_req.order_id for update;
  v_self := v_req.requested_by = auth.uid();
  if not public.is_admin() then
    if v_self then
      -- Quien pidió puede retirar su solicitud, nunca autorizarla.
      if v_approve then
        return jsonb_build_object('ok', false, 'error', 'forbidden',
          'message', 'Quien lo pidió no lo autoriza: lo autoriza otra persona con «Revertir cobros y devolver dinero», o el dueño.');
      end if;
    elsif not public.has_permission('payments.refund', v_order.branch_id)
          or (v_req.kind in ('void', 'removal') and not public.has_permission('orders.adjust', v_order.branch_id)) then
      return jsonb_build_object('ok', false, 'error', 'forbidden',
        'message', 'Lo autoriza el dueño o quien tiene «Revertir cobros y devolver dinero» (y, si la cocina empezó o se quita un plato, «Anular, corregir y dar cortesías»).');
    end if;
  end if;
  if not public.recent_password_auth() then
    return public.password_reauth_required();
  end if;

  if not v_approve then
    if v_note is null or char_length(v_note) < c_note_min then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Escribe por qué se rechaza (de 3 a 300 caracteres).');
    end if;
    update public.refund_requests
       set status = 'rechazada', decided_by = auth.uid(), decided_at = now(), decision_note = v_note
     where id = v_id;
    update public.orders set status = status where id = v_order.id;
    perform public.log_audit(case when v_self then 'orders.refund_withdrawn' else 'orders.refund_rejected' end,
      'order', v_order.id::text,
      jsonb_build_object('request_id', v_id, 'kind', v_req.kind, 'requested_by', v_req.requested_by,
                         'reason', v_note));
    return jsonb_build_object('ok', true, 'approved', false, 'order_id', v_order.id);
  end if;

  -- ¿Sigue valiendo lo que se pidió?
  v_problem := case
    when v_order.status = 'cancelada' then 'El pedido ya está cancelado.'
    when v_order.payment_status <> 'pagada' then 'El pedido ya no está cobrado.'
    when v_req.kind in ('cancel', 'void') and v_order.total <> v_req.amount then
      'El total del pedido cambió desde que se pidió la devolución: pídela de nuevo.'
    when v_order.payment_method::text is distinct from v_req.method then
      'La forma de pago cambió desde que se pidió: pídelo de nuevo.'
    when v_req.kind = 'revert' and public.order_has_invoice(v_order.id) then
      'El pedido ya tiene factura: el cobro ya no se revierte. Para devolver el dinero, cancela el pedido.'
    when v_req.kind = 'cancel' and public.order_kitchen_started(v_order) then
      'La cocina empezó mientras se pedía la devolución: ya no se devuelve. Si la falla es del restaurante, pídela de nuevo con ese motivo.'
    when v_req.kind in ('cancel', 'void') and public.order_was_delivered(v_order) then
      'El pedido ya se entregó: no se devuelve desde aquí.'
    -- P6a: el plato sigue igual (cantidad y precio) y nada lo impide.
    when v_req.kind = 'removal' and not exists (
           select 1 from public.order_items oi
            where oi.id = v_req.order_item_id and oi.order_id = v_order.id and oi.line_kind = 'normal'
              and oi.quantity >= v_req.quantity
              -- F-136: el plato más su parte del servicio, como en request_item_removal.
              and oi.subtotal - round(oi.unit_price * (oi.quantity - v_req.quantity), 2)
                  + public.order_service_share(v_order.id, oi.menu_item_id, v_req.quantity,
                      oi.subtotal - round(oi.unit_price * (oi.quantity - v_req.quantity), 2)) = v_req.amount) then
      'El plato cambió desde que se pidió quitarlo: pídelo de nuevo.'
    when v_req.kind = 'removal' and v_req.reason_code = 'customer_request'
         and public.order_kitchen_started(v_order) then
      'La cocina empezó mientras se pedía: ya no se devuelve por cambiar de idea. Si la falla es del restaurante, pídelo de nuevo con ese motivo.'
    when v_req.kind = 'removal' then public.order_removal_blocker(v_order)
  end;
  if v_problem is null and v_req.cash_session_id is not null then
    -- F-16c: el turno se bloquea, así un cierre de caja a la vez espera (y
    -- cash_close v2 lo bloquea antes de calcular lo esperado).
    select s.status into v_session from public.cash_sessions s where s.id = v_req.cash_session_id for update;
    if v_session is distinct from 'open' then
      v_problem := 'El turno de caja del que iba a salir el efectivo ya cerró: pide la devolución de nuevo desde un turno abierto.';
    end if;
  end if;
  if v_problem is not null then
    update public.refund_requests
       set status = 'vencida', decided_by = auth.uid(), decided_at = now(), decision_note = left(v_problem, c_note_max)
     where id = v_id;
    update public.orders set status = status where id = v_order.id;
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', v_problem);
  end if;

  -- F-30 · revertir un cobro: el pedido vuelve a «sin cobrar» y sigue.
  if v_req.kind = 'revert' then
    perform set_config('ojo.order_reason', v_req.reason_code, true);
    perform set_config('ojo.order_reason_note', coalesce(v_req.note, ''), true);
    update public.orders set payment_status = 'pendiente' where id = v_order.id and payment_status = 'pagada';
    perform set_config('ojo.order_reason', '', true);
    perform set_config('ojo.order_reason_note', '', true);
    update public.refund_requests
       set status = 'autorizada', decided_by = auth.uid(), decided_at = now(), decision_note = v_note
     where id = v_id;
    if v_order.payment_method = 'efectivo' then
      perform public.cash_alert_check(v_req.requested_by, 'voids');
    end if;
    perform public.log_audit('orders.payment_reverted', 'order', v_order.id::text,
      jsonb_build_object('reason_code', v_req.reason_code, 'reason', v_req.note, 'request_id', v_id,
                         'requested_by', v_req.requested_by, 'total', v_order.total,
                         'payment_method', v_order.payment_method));
    return jsonb_build_object('ok', true, 'approved', true, 'order_id', v_order.id, 'reverted', true);
  end if;

  -- P6a · quitar un plato: el pedido sigue, baja su total y se devuelve lo
  -- del plato (en efectivo, del turno que se fijó al pedirlo).
  if v_req.kind = 'removal' then
    v_removed := public.order_remove_item(v_order, v_req);
    v_refund := public.order_refund_execute(v_order, v_req);
    update public.refund_requests
       set status = 'autorizada', decided_by = auth.uid(), decided_at = now(), decision_note = v_note,
           refund_id = (v_refund->>'refund_id')::uuid
     where id = v_id;
    if v_order.payment_method = 'efectivo' then
      perform public.cash_alert_check(v_req.requested_by, 'voids');
    end if;
    perform public.log_audit('orders.item_removed', 'order', v_order.id::text,
      jsonb_build_object('reason_code', v_req.reason_code, 'reason', v_req.note, 'request_id', v_id,
                         'requested_by', v_req.requested_by, 'item_id', v_req.order_item_id,
                         'quantity', v_req.quantity, 'amount', v_req.amount,
                         'waste', coalesce((v_removed->>'waste')::boolean, false),
                         'payment_method', v_order.payment_method));
    return jsonb_build_object('ok', true, 'approved', true, 'order_id', v_order.id, 'removed', true,
      'amount', v_req.amount, 'waste', coalesce((v_removed->>'waste')::boolean, false),
      'cash_movement', coalesce((v_refund->>'cash_movement')::boolean, false));
  end if;

  v_refund := public.order_refund_execute(v_order, v_req);
  if v_req.kind = 'void' then
    v_waste := public.order_void_waste(v_order, v_req.reason_code);
  end if;
  -- El motivo llega a los eventos por log_order_event v4 (solo las RPC lo ponen).
  perform set_config('ojo.order_reason', v_req.reason_code, true);
  perform set_config('ojo.order_reason_note', coalesce(v_req.note, ''), true);
  update public.orders
     set status = 'cancelada', cancel_kind = v_req.kind, cancel_reason_code = v_req.reason_code,
         cancelled_by = auth.uid(), payment_status = 'reembolsada',
         stock_restored_at = case when v_req.kind = 'void' and stock_consumed is not null
                                  then coalesce(stock_restored_at, now()) else stock_restored_at end
   where id = v_order.id;
  perform set_config('ojo.order_reason', '', true);
  perform set_config('ojo.order_reason_note', '', true);
  update public.refund_requests
     set status = 'autorizada', decided_by = auth.uid(), decided_at = now(), decision_note = v_note,
         refund_id = (v_refund->>'refund_id')::uuid
   where id = v_id;
  -- M3: la alerta de anulaciones es de quien pidió (entregó el dinero).
  perform public.cash_alert_check(v_req.requested_by, 'voids');
  perform public.log_audit(case v_req.kind when 'cancel' then 'orders.cancelled' else 'orders.voided' end,
    'order', v_order.id::text,
    jsonb_build_object('reason_code', v_req.reason_code, 'reason', v_req.note, 'request_id', v_id,
                       'requested_by', v_req.requested_by, 'refund', true, 'waste', v_waste,
                       'from_status', v_order.status, 'total', v_order.total,
                       'payment_method', v_order.payment_method));
  return jsonb_build_object('ok', true, 'approved', true, 'order_id', v_order.id, 'refunded', true,
    'waste', v_waste, 'cash_movement', coalesce((v_refund->>'cash_movement')::boolean, false));
end $$;

revoke all on function public.decide_refund(jsonb) from public, anon;
grant execute on function public.decide_refund(jsonb) to authenticated;
