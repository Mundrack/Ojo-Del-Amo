-- =====================================================================
-- La forma de pago de un pedido cobrado y lo que deja abierto un turno
-- (B9.3 del plan de cierre, auditoría final parte 2: dinero).
--
-- * orders_action_guard v8 · F-130: la forma de pago de un pedido cobrado
--   se podía cambiar por la API (solo se frenaba con factura). Cobrado en
--   efectivo, pasado a «tarjeta» y devuelto, el turno dejaba de esperar ese
--   dinero sin que saliera del cajón. Ahora no cambia: se revierte el cobro
--   en dos pasos y se cobra de nuevo.
-- * cash_open_tabs v2 · F-138: contaba como «sin cobrar» las reservas
--   futuras y las cuentas de una reserva que registró la caja: no podía
--   cerrar su turno sin un cierre forzado.
--
-- CREATE OR REPLACE conserva los permisos (se repiten tal cual).
-- Idempotente y no destructiva.
-- =====================================================================

-- orders_action_guard v8
create or replace function public.orders_action_guard()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
begin
  if current_user <> 'authenticated' then
    return new;
  end if;
  -- La marca de la semilla (y la clave de idempotencia, DR42) la pone
  -- create_order al crear el pedido; después no cambia. Antes de la exención.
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
                  where a.id = old.reservation_account_id and r.status = 'cancelada') then
    raise exception 'Esta cuenta es de una reserva cancelada: no se reactiva.' using errcode = '42501';
  end if;
  -- La semilla de demostración (R37): el dueño fija el estado, el cobro y la
  -- fecha real de SUS pedidos sembrados en el mismo PATCH (finalPatch de
  -- lib/demo/order-payload.ts). La marca sola no basta (la manda el
  -- navegador): hace falta también la fecha nueva, que solo el dueño cambia.
  -- Un pedido con factura nunca queda exento (invariante 10 de docs/03).
  -- Revisión de P4: la exención no cancela un pedido cobrado ni devuelve
  -- dinero (la semilla solo cancela pedidos sin cobrar).
  if public.is_admin() and public.is_demo_order(old.client_ref)
     and new.created_at is distinct from old.created_at
     and not public.order_has_invoice(old.id)
     and new.payment_status is distinct from 'reembolsada'
     and (new.status is distinct from 'cancelada' or new.payment_status = 'pendiente') then
    return new;
  end if;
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

-- cash_open_tabs v2
create or replace function public.cash_open_tabs(p_session uuid)
returns int
language sql stable security definer
set search_path = public
as $$
  select count(*)::int
    from public.orders o join public.cash_sessions s on s.id = p_session
   where o.created_by = s.opened_by and o.branch_id = s.branch_id
     and o.created_at >= s.opened_at
     and o.status <> 'cancelada' and o.payment_status = 'pendiente'
     -- F-138 (B9.3): las cuentas de una reserva y las reservas para otro
     -- momento se cobran el día de la reserva, no en este turno.
     and o.reservation_account_id is null
     and not (o.order_type = 'reserva' and o.reservation_at > now());
$$;
revoke all on function public.cash_open_tabs(uuid) from public, anon, authenticated;
