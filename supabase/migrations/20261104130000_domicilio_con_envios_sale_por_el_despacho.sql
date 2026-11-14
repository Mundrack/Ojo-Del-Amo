-- =====================================================================
-- Con Envíos encendido, un domicilio sale a «En camino» solo con el
-- despacho (D118 §1; revisión del lote 6, frente de órdenes; 4-nov).
--
-- El problema: con module_envios encendido, la tarjeta del dueño cambia el
-- botón de cocina por el panel de envío (dispatch_order, que registra el
-- motorizado, el costo y la hora), pero el personal no recibe ese panel
-- (dispatch_order es solo del dueño) y su tarjeta seguía ofreciendo «Enviar
-- con motorizado», el PATCH de preparando a motorizado. El domicilio salía
-- sin viaje: después dispatch_order respondía invalid_state (ya no está en
-- nueva ni preparando), mark_driver_paid not_found, y delivery_costs no
-- contaba ese envío (ni el costo ni lo cobrado). Ensayo con rollback del
-- revisor: scratchpad/lote6/r1-ordenes/j-permisos-y-despacho.sql (J3).
--
-- orders_action_guard v12 · la v11 (20261030110000) con un bloque más,
-- antes del de D52: por la API, con Envíos encendido, un domicilio no pasa
-- de «preparando» a «motorizado» (P0001 con un texto para el personal,
-- también el dueño: F-18). Los demás cambios de estado siguen con las
-- reglas de la v11 (un salto a «motorizado» desde otro estado lo rechaza
-- D52 con su texto). dispatch_order es SECURITY DEFINER y el guardián no la mira, así
-- que el despacho sigue igual. Con Envíos apagado, nada cambia: «En camino»
-- lo da el botón de cocina, como siempre. El interruptor se lee con
-- get_module_switches(), que authenticated ya ejecuta (is_module_enabled es
-- interna y el guardián es SECURITY INVOKER: corre como quien manda el
-- PATCH). La tarjeta deja de ofrecer el botón al personal en el mismo
-- cambio (OrderCard, cardKitchenStep). El disparador trg_orders_action_guard
-- no cambia (las mismas columnas).
--
-- Idempotente (create or replace) y no destructiva: no cambia datos ni
-- privilegios. Se revierte con una migración nueva que vuelva a la v11.
-- Pruebas: scripts/sql/verificar-envio-por-el-despacho.sql y
-- tests/unit/envio-por-el-despacho.test.ts.
-- =====================================================================

create or replace function public.orders_action_guard()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
declare
  -- D52 (F-263): cómo ve el personal cada estado y cada tipo, para el mensaje.
  c_labels constant jsonb := '{"nueva": "Nueva", "preparando": "Preparando", "motorizado": "En camino", "retirada": "Lista para retirar", "entregado": "Entregada"}';
  c_types  constant jsonb := '{"restaurante": "en mesa", "para_llevar": "para llevar", "domicilio": "a domicilio", "reserva": "de reserva"}';
  v_next   public.order_status;
begin
  if current_user <> 'authenticated' then
    return new;
  end if;
  -- La clave de idempotencia (DR42) la pone create_order al crear el pedido;
  -- después no cambia.
  if new.client_ref is distinct from old.client_ref then
    raise exception 'La referencia del pedido no cambia después de crearlo.' using errcode = '42501';
  end if;
  -- 6.1 B: la cuenta de la reserva la pone create_order; después no cambia.
  if new.reservation_account_id is distinct from old.reservation_account_id then
    raise exception 'La cuenta de la reserva de un pedido no cambia.' using errcode = '42501';
  end if;
  if old.status = 'cancelada' and new.status is distinct from 'cancelada'
     and old.reservation_account_id is not null
     and exists (select 1 from public.reservation_accounts a
                   join public.reservations r on r.id = a.reservation_id
                  where a.id = old.reservation_account_id and r.status <> 'abierta') then
    -- F-219: tampoco la de una reserva cerrada (su anticipo ya se devolvió o retuvo).
    raise exception 'Esta cuenta es de una reserva que ya no está abierta: no se reactiva.' using errcode = '42501';
  end if;
  -- F-18: ninguna semilla queda exenta; todo lo de abajo vale también para
  -- el dueño.
  -- 3.5 (P4): cancelar pide el motivo y la contraseña (cancel_order o
  -- void_order); también al dueño (R35). La columna de la cancelación no se
  -- cambia a mano.
  if new.status = 'cancelada' and old.status is distinct from 'cancelada' then
    raise exception 'Cancelar pide el motivo y la contraseña: usa «Cancelar pedido».'
      using errcode = '42501';
  end if;
  if new.cancel_kind is distinct from old.cancel_kind
     or new.cancel_reason_code is distinct from old.cancel_reason_code
     or new.cancelled_by is distinct from old.cancelled_by then
    raise exception 'La cancelación solo la registra «Cancelar pedido».'
      using errcode = '42501';
  end if;
  -- Revisión de B6.7 (F-101): la cuenta de una reserva que se juntó con otra
  -- no se reactiva: sus platos ya están en la otra cuenta.
  if old.status = 'cancelada' and new.status is distinct from 'cancelada'
     and old.cancel_reason_code is not distinct from 'account_merged' then
    raise exception 'Esta cuenta se juntó con otra de la reserva: no se reactiva (sus platos están en la otra cuenta).'
      using errcode = '42501';
  end if;
  -- Un pedido anulado o con el dinero devuelto no se reactiva: se crea otro.
  if old.status = 'cancelada' and new.status is distinct from 'cancelada'
     and (old.cancel_kind = 'void' or old.payment_status = 'reembolsada') then
    raise exception 'Un pedido anulado o con el dinero devuelto no se reactiva: crea un pedido nuevo.'
      using errcode = '42501';
  end if;
  -- P4c: deshacer una cancelación vale los primeros 30 minutos; después el
  -- stock y las cuentas de ese rato ya se movieron: un pedido nuevo.
  if old.status = 'cancelada' and new.status is distinct from 'cancelada'
     and old.state_changed_at < now() - interval '30 minutes' then
    raise exception 'Pasaron más de 30 minutos desde que se canceló: crea un pedido nuevo.'
      using errcode = '42501';
  end if;
  -- Revisión de P4: la cocina no «des-empieza». Por la API un pedido no vuelve
  -- a «nueva» (salvo deshacer una cancelación).
  if new.status = 'nueva' and old.status not in ('nueva', 'cancelada') then
    raise exception 'Un pedido que la cocina ya empezó no vuelve a «Nueva».' using errcode = '42501';
  end if;
  -- F-46 (B6.6, Q-B6.4): volver a la cocina un pedido entregado, listo o en
  -- camino pide el motivo: «Volver a la cocina» (reopen_order), no un PATCH.
  if new.status = 'preparando' and old.status in ('entregado', 'retirada', 'motorizado') then
    raise exception 'Volver un pedido a la cocina pide el motivo: usa «Más» → «Volver a la cocina».'
      using errcode = '42501';
  end if;
  -- D118 (lote 6): con Envíos encendido, el paso de la cocina de un
  -- domicilio («Preparando» → «En camino») lo da solo dispatch_order (el
  -- panel de envío del dueño), que registra el motorizado, el costo y la
  -- hora: sin ese viaje el envío no se le paga al motorizado ni se cuenta en
  -- delivery_costs. Por la API, nadie (tampoco el dueño, F-18). Con Envíos
  -- apagado sigue el paso de la cocina; los saltos los rechaza D52, abajo,
  -- con su texto. Es P0001: el panel muestra el texto tal cual. El
  -- interruptor se lee con get_module_switches (is_module_enabled es
  -- interna: este guardián corre como authenticated).
  if new.status = 'motorizado' and old.status = 'preparando' and old.order_type = 'domicilio' then
    if (public.get_module_switches() -> 'data' -> 'module_envios') = 'true'::jsonb then
      raise exception 'Con Envíos asistidos encendido, un domicilio sale a «En camino» con el panel de envío del administrador, que registra el motorizado y el costo.'
        using errcode = 'P0001';
    end if;
  end if;
  -- D52 (F-263): por la API la cocina avanza solo al paso que la tarjeta
  -- ofrece para su tipo (order_kitchen_next, la misma tabla que nextKitchen
  -- del panel). Cancelar, volver a la cocina, despachar y «No retirado» van
  -- por sus RPC (las reglas de arriba dicen cuál); deshacer una cancelación
  -- lo decide order_status_guard. Es P0001 y no 42501: no falta un permiso,
  -- es el orden de la cocina, y el panel muestra este texto tal cual
  -- (friendlyError deja pasar solo P0001).
  if new.status is distinct from old.status and old.status <> 'cancelada' then
    v_next := public.order_kitchen_next(old.status, old.order_type);
    if new.status is distinct from v_next then
      if v_next is null then
        raise exception 'Un pedido entregado ya no cambia de estado desde aquí. Si falta entregar algo, usa «Más» → «Volver a la cocina».'
          using errcode = 'P0001';
      end if;
      raise exception 'La cocina va en orden: un pedido % pasa de «%» a «%», no a «%». Para lo demás (cancelar, volver a la cocina, despachar o «No lo retiraron») usa «Más».',
        c_types ->> old.order_type::text, c_labels ->> old.status::text,
        c_labels ->> v_next::text, c_labels ->> new.status::text
        using errcode = 'P0001';
    end if;
  end if;
  -- B6.6 (R1): «No retirado» lo marca solo close_not_picked_up.
  if new.not_picked_up_at is distinct from old.not_picked_up_at then
    raise exception '«No retirado» se marca con «Más» → «No lo retiraron».' using errcode = '42501';
  end if;
  if new.payment_status is distinct from old.payment_status then
    if new.payment_status = 'pagada' then
      raise exception 'El cobro se registra con «Cobrar», que pide el comprobante.' using errcode = '42501';
    elsif old.payment_status = 'pagada' and new.payment_status = 'pendiente' then
      raise exception 'Revertir un cobro va en dos pasos: la caja lo pide y un gerente lo autoriza.'
        using errcode = '42501';
    end if;
    raise exception 'El estado del cobro solo lo cambian las acciones del panel.' using errcode = '42501';
  end if;
  if new.payment_method is distinct from old.payment_method and public.order_has_invoice(old.id) then
    raise exception 'Este pedido ya tiene factura: su forma de pago ya no cambia.' using errcode = '42501';
  end if;
  -- F-130 (B9.3): la forma de pago de un pedido cobrado no cambia por la API:
  -- de ella dependen lo que espera el turno de caja y si una devolución sale
  -- del cajón. Si se registró mal, se revierte el cobro en dos pasos («Me
  -- equivoqué de forma de pago») y se cobra de nuevo.
  if new.payment_method is distinct from old.payment_method and old.payment_status = 'pagada' then
    raise exception 'Este pedido ya está cobrado: su forma de pago no cambia. Si se registró mal, revierte el cobro y cóbralo de nuevo.'
      using errcode = '42501';
  end if;
  return new;
end $$;

revoke all on function public.orders_action_guard() from public, anon, authenticated;

comment on function public.orders_action_guard() is
  'Guardián del PATCH de orders (SECURITY INVOKER: solo mira a authenticated, también al dueño). Rechaza lo que solo hacen las RPC: cambiar client_ref o la cuenta de la reserva, cobrar y revertir, cancelar y anular, escribir la cancelación a mano, reactivar lo anulado, devuelto, juntado, de una reserva cerrada o cancelado hace más de 30 minutos, volver a «nueva», volver a la cocina (F-46), «No retirado» y la forma de pago de un pedido cobrado o facturado (42501). D52 (F-263, 30-oct): por la API la cocina avanza solo al paso siguiente de su tipo (order_kitchen_next); lo demás da P0001 con un texto para el personal. D118 (lote 6, 4-nov): con module_envios encendido, un domicilio no pasa de «preparando» a «motorizado» por la API (P0001): sale con dispatch_order, que registra el viaje.';
