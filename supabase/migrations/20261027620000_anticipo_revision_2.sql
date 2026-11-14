-- =====================================================================
-- Segunda revisión independiente de B11.5 (27-oct): F-219 a F-223
--
-- - F-219: un anticipo ya devuelto o retenido se podía volver a usar: la base
--   dejaba reactivar (PATCH) la cuenta cancelada de una reserva «cerrada» y
--   reservation_apply_advance repartía lo verificado bruto (sin restar lo
--   devuelto ni lo retenido). Ahora la cuenta de una reserva que no está
--   abierta no se reactiva y el reparto usa lo que queda.
-- - F-220: la reserva cerrada con saldo del anticipo no la veía nadie más que
--   el dueño (la lista solo trae las abiertas y la RLS escondía las cerradas
--   de días pasados). Quien cobra o autoriza devoluciones en la sucursal ahora
--   la ve; la lista la trae aparte (campo calculado advance_unused).
-- - F-221: después de devolver el saldo, una reserva reabierta no se podía
--   cancelar (cancel_reservation y cancel_reservation_account miraban lo
--   verificado bruto).
-- - F-222: add_order_items reabría la reserva aunque create_order fallara.
-- - F-223: retener el saldo de una reserva atendida quedaba como «No llegó»:
--   ahora la bitácora dice leftover_retained y la cuenta 4.2.04 se llama
--   «Anticipos retenidos de reservas» (si nadie le cambió el nombre).
--
-- Idempotente y no destructiva.
-- =====================================================================

-- F-220: quien cobra o autoriza devoluciones ve la reserva cerrada con saldo.
drop policy if exists reservations_select on public.reservations;
create policy reservations_select on public.reservations
  for select to authenticated
  using (tenant_id = (select public.current_tenant_id())
         and ((select public.is_admin())
              or (branch_id = any ((select public.permission_branches('orders.view'))::uuid[])
                  and (status = 'abierta' or reserved_at >= public.orders_day_start(now())
                       or coalesce(closed_at, cancelled_at, created_at) >= public.orders_day_start(now())))
              or (status = 'cerrada'
                  and (branch_id = any ((select public.permission_branches('payments.refund'))::uuid[])
                       or branch_id = any ((select public.permission_branches('payments.confirm'))::uuid[]))
                  and public.advance_unused(reservations) > 0)));

-- F-223: el nombre de la cuenta 4.2.04, si es el sembrado.
update public.ledger_accounts set name = 'Anticipos retenidos de reservas'
 where code = '4.2.04' and name = 'Anticipos retenidos (reservas no presentadas)';

-- F-219: la cuenta de una reserva que no está abierta no se reactiva.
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
                  where a.id = old.reservation_account_id and r.status <> 'abierta') then
    -- F-219: tampoco la de una reserva cerrada (su anticipo ya se devolvió o retuvo).
    raise exception 'Esta cuenta es de una reserva que ya no está abierta: no se reactiva.' using errcode = '42501';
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

-- F-219: el anticipo se reparte con lo que queda (sin lo devuelto ni lo retenido).
create or replace function public.reservation_apply_advance(p_reservation uuid)
returns void
language plpgsql security definer
set search_path = public
as $$
declare
  v_verified numeric(12,2);
  v_frozen   numeric(12,2);
  v_open     numeric(12,2);
  v_target   numeric(12,2);
  v_f        numeric;
begin
  perform 1 from public.reservations where id = p_reservation for update;
  -- F-219: lo verificado menos lo devuelto y lo retenido.
  v_verified := greatest(0, public.reservation_advance_net(p_reservation)
                          - coalesce((select r.advance_retained from public.reservations r
                                       where r.id = p_reservation), 0));
  select coalesce(sum(i.prepaid), 0) into v_frozen
    from public.order_items i
    join public.orders o on o.id = i.order_id
    join public.reservation_accounts a on a.id = o.reservation_account_id
   where a.reservation_id = p_reservation and o.payment_status <> 'pendiente';
  update public.order_items i
     set prepaid = 0
    from public.orders o
    join public.reservation_accounts a on a.id = o.reservation_account_id
   where i.order_id = o.id and a.reservation_id = p_reservation
     and o.payment_status = 'pendiente' and i.prepaid <> 0;
  select coalesce(sum(i.subtotal), 0) into v_open
    from public.order_items i
    join public.orders o on o.id = i.order_id
    join public.reservation_accounts a on a.id = o.reservation_account_id
   where a.reservation_id = p_reservation and o.payment_status = 'pendiente'
     and o.status <> 'cancelada' and i.preordered and i.line_kind = 'normal';
  v_target := least(greatest(v_verified - v_frozen, 0), v_open);
  if v_target <= 0 or v_open <= 0 then
    return;
  end if;
  v_f := v_target / v_open;
  with lines as (
    select i.id, i.subtotal, round(i.subtotal * v_f, 2) as share,
           row_number() over (order by i.subtotal desc, i.id) as rn
      from public.order_items i
      join public.orders o on o.id = i.order_id
      join public.reservation_accounts a on a.id = o.reservation_account_id
     where a.reservation_id = p_reservation and o.payment_status = 'pendiente'
       and o.status <> 'cancelada' and i.preordered and i.line_kind = 'normal'),
  tot as (select coalesce(sum(share), 0) as s from lines)
  update public.order_items i
     set prepaid = greatest(0, least(l.subtotal,
                    l.share + case when l.rn = 1 then v_target - (select s from tot) else 0 end))
    from lines l
   where i.id = l.id;
end $$;
revoke all on function public.reservation_apply_advance(uuid) from public, anon, authenticated;

-- F-221: cancelar mira lo que queda del anticipo, no lo verificado bruto.
create or replace function public.cancel_reservation(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_note_max constant int := 300;
  v_res  public.reservations%rowtype;
  v_code text := nullif(p->>'reason_code', '');
  v_note text := nullif(btrim(coalesce(p->>'note', '')), '');
  v_o    public.orders%rowtype;
  v_n    int := 0;
begin
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos.');
  end if;
  if not public.has_permission('orders.update_status') then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No tienes permiso para cancelar reservas.');
  end if;
  select * into v_res from public.reservations
   where id = public.try_uuid(p->>'reservation_id') and tenant_id = public.current_tenant_id() for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa reserva no existe.');
  end if;
  if not public.is_admin() and not public.has_permission('orders.update_status', v_res.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Cancelar lo autoriza quien cambia el estado de los pedidos en esta sucursal, o el dueño.');
  end if;
  if v_res.status <> 'abierta' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Esa reserva ya no está abierta.');
  end if;
  if not public.order_reason_ok('cancel', v_code, v_note) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige el motivo de la lista; con «Otro motivo», escribe una nota de 3 a 300 caracteres.');
  end if;
  -- F-221: lo que queda del anticipo (lo devuelto o retenido ya no cuenta).
  if public.reservation_advance_unused(v_res.id) > 0 then
    return jsonb_build_object('ok', false, 'error', 'refund_request_required',
      'message', 'Esta reserva tiene un anticipo verificado: primero se devuelve (la caja lo pide y lo autoriza un gerente).');
  end if;
  if exists (select 1 from public.reservation_payments where reservation_id = v_res.id and status = 'por_verificar') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Esta reserva tiene una transferencia por verificar: verifícala o recházala en «Pagos de la reserva» antes de cancelarla.');
  end if;
  if exists (select 1 from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
              where a.reservation_id = v_res.id and o.status <> 'cancelada'
                and (o.payment_status <> 'pendiente' or public.order_kitchen_started(o))) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Una cuenta ya se cobró o la cocina ya la empezó: resuélvela desde su tarjeta.');
  end if;
  if not public.recent_password_auth() then
    return public.password_reauth_required();
  end if;
  perform set_config('ojo.order_reason', v_code, true);
  perform set_config('ojo.order_reason_note', coalesce(left(v_note, c_note_max), ''), true);
  for v_o in select o.* from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
              where a.reservation_id = v_res.id and o.status <> 'cancelada' for update of o loop
    update public.orders
       set status = 'cancelada', cancel_kind = 'cancel', cancel_reason_code = v_code, cancelled_by = auth.uid()
     where id = v_o.id;
    v_n := v_n + 1;
  end loop;
  perform set_config('ojo.order_reason', '', true);
  perform set_config('ojo.order_reason_note', '', true);
  update public.reservations
     set status = 'cancelada', cancelled_at = now(), cancelled_by = auth.uid(), cancel_reason_code = v_code,
         updated_at = now()
   where id = v_res.id;
  perform public.log_audit('reservation.cancelled', 'reservation', v_res.id::text,
    jsonb_build_object('reason_code', v_code, 'reason', v_note, 'orders', v_n));
  return jsonb_build_object('ok', true, 'reservation_id', v_res.id, 'orders', v_n);
end $$;
revoke all on function public.cancel_reservation(jsonb) from public, anon;
grant execute on function public.cancel_reservation(jsonb) to authenticated;
create or replace function public.cancel_reservation_account(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_note_max constant int := 300;
  v_acc      public.reservation_accounts%rowtype;
  v_res      public.reservations%rowtype;
  v_o        public.orders%rowtype;
  v_code     text;
  v_note     text;
  v_verified numeric(12,2);
  v_frozen   numeric(12,2);
  v_room     numeric(12,2);
begin
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos.');
  end if;
  if not public.is_admin() and not public.has_permission('orders.update_status') then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No tienes permiso para cancelar cuentas.');
  end if;
  v_code := nullif(p->>'reason_code', '');
  v_note := nullif(btrim(coalesce(p->>'note', '')), '');
  select * into v_acc from public.reservation_accounts where id = public.try_uuid(p->>'account_id');
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa cuenta no existe.');
  end if;
  select * into v_res from public.reservations
   where id = v_acc.reservation_id and tenant_id = public.current_tenant_id() for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa cuenta no existe.');
  end if;
  if not public.is_admin() and not public.has_permission('orders.update_status', v_res.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Cancelar lo autoriza quien cambia el estado de los pedidos en esta sucursal, o el dueño.');
  end if;
  if v_res.status <> 'abierta' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Esa reserva ya no está abierta.');
  end if;
  if not public.order_reason_ok('cancel', v_code, v_note) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige el motivo de la lista; con «Otro motivo», escribe una nota de 3 a 300 caracteres.');
  end if;
  -- Como cancel_reservation: una transferencia por verificar se resuelve antes.
  if exists (select 1 from public.reservation_payments where reservation_id = v_res.id and status = 'por_verificar') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Esta reserva tiene una transferencia por verificar: verifícala o recházala en «Pagos de la reserva» antes de cancelar una cuenta.');
  end if;
  -- Primero la reserva y después los pedidos, en orden (como el cobro, F-69).
  perform 1 from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
   where a.reservation_id = v_res.id order by o.id for update of o;
  select * into v_o from public.orders where reservation_account_id = v_acc.id;
  if v_o.id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', format('La cuenta de %s no tiene platos: no hay nada que cancelar.', v_acc.name));
  end if;
  if v_o.status = 'cancelada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Esa cuenta ya está cancelada.');
  end if;
  if v_o.payment_status <> 'pendiente' or public.order_kitchen_started(v_o) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Esa cuenta ya se cobró o la cocina ya la empezó: resuélvela desde su tarjeta.');
  end if;
  if not exists (select 1 from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
                  where a.reservation_id = v_res.id and o.id <> v_o.id and o.status <> 'cancelada') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Es la única cuenta con pedido de esta reserva: cancela la reserva entera.');
  end if;
  -- Lo verificado que no está en cuentas cobradas se reparte en lo pedido al
  -- reservar de las otras cuentas sin cobrar; si no alcanza, quedaría dinero
  -- sin platos: primero se devuelve la diferencia (o se pasan los platos).
  -- F-221: lo verificado menos lo devuelto y lo retenido.
  v_verified := greatest(0, public.reservation_advance_net(v_res.id) - v_res.advance_retained);
  select coalesce(sum(i.prepaid), 0) into v_frozen
    from public.order_items i
    join public.orders o on o.id = i.order_id
    join public.reservation_accounts a on a.id = o.reservation_account_id
   where a.reservation_id = v_res.id and o.payment_status <> 'pendiente';
  select coalesce(sum(i.subtotal), 0) into v_room
    from public.order_items i
    join public.orders o on o.id = i.order_id
    join public.reservation_accounts a on a.id = o.reservation_account_id
   where a.reservation_id = v_res.id and o.id <> v_o.id and o.payment_status = 'pendiente'
     and o.status <> 'cancelada' and i.preordered and i.line_kind = 'normal';
  if v_verified - v_frozen > v_room then
    return jsonb_build_object('ok', false, 'error', 'refund_request_required',
      'message', format('El anticipo pagado (%s) pasa lo pedido al reservar en las otras cuentas (%s): pasa sus platos a otra cuenta o devuelve primero la diferencia.',
                        v_verified - v_frozen, v_room));
  end if;
  if not public.recent_password_auth() then
    return public.password_reauth_required();
  end if;

  perform set_config('ojo.order_reason', v_code, true);
  perform set_config('ojo.order_reason_note', coalesce(left(v_note, c_note_max), ''), true);
  update public.orders
     set status = 'cancelada', cancel_kind = 'cancel', cancel_reason_code = v_code, cancelled_by = auth.uid()
   where id = v_o.id;
  perform set_config('ojo.order_reason', '', true);
  perform set_config('ojo.order_reason_note', '', true);
  perform public.reservation_apply_advance(v_res.id);
  update public.reservations set updated_at = now() where id = v_res.id;
  perform public.log_audit('reservation.account_cancelled', 'reservation', v_res.id::text,
    jsonb_build_object('account', v_acc.name, 'order', v_o.id, 'reason_code', v_code, 'reason', v_note));
  return jsonb_build_object('ok', true, 'reservation_id', v_res.id, 'order_id', v_o.id);
end $$;
revoke all on function public.cancel_reservation_account(jsonb) from public, anon;
grant execute on function public.cancel_reservation_account(jsonb) to authenticated;

-- F-222: si create_order falla, la reserva cerrada sigue cerrada.
create or replace function public.add_order_items(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_account public.reservation_accounts%rowtype;
  v_res     public.reservations%rowtype;
  v_order   public.orders%rowtype;
  v_p       jsonb;
  v_r       jsonb;
  v_allergy text;
begin
  if not (public.is_admin() or public.has_permission('orders.create')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el personal agrega platos.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' or jsonb_typeof(p->'items') is distinct from 'array'
     or jsonb_array_length(p->'items') = 0 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige al menos un plato.');
  end if;
  select * into v_account from public.reservation_accounts where id = public.try_uuid(p->>'account_id');
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa cuenta no existe.');
  end if;
  select * into v_res from public.reservations where id = v_account.reservation_id for update;
  -- F-37 (B9.1): la cuenta de una reserva de otro negocio no existe para quien llama.
  if v_res.tenant_id is distinct from public.current_tenant_id() then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa cuenta no existe.');
  end if;
  if v_res.status = 'cancelada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Esa reserva está cancelada.');
  end if;
  if not public.is_admin() and not public.has_permission('orders.create', v_res.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para registrar pedidos en esa sucursal.');
  end if;
  select * into v_order from public.orders where reservation_account_id = v_account.id;
  if found and (v_order.status = 'cancelada' or v_order.payment_status <> 'pendiente') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'A esta cuenta ya no se le pueden agregar platos: está cobrada o cancelada.');
  end if;
  -- Revisión de B (#4): una reserva que se cerró porque sus cuentas pagaron
  -- vuelve a abrirse si alguien de una cuenta sin cobrar pide algo más.
  if v_res.status = 'cerrada' then
    update public.reservations set status = 'abierta', closed_at = null, updated_at = now()
     where id = v_res.id;
  end if;
  if v_order.id is not null then
    v_p := jsonb_build_object('customer_name', v_order.customer_name, 'customer_phone', v_order.customer_phone,
      'order_type', 'reserva', 'payment_method', v_order.payment_method,
      'reservation_at', v_order.reservation_at, 'people_count', v_order.people_count,
      'branch_id', v_order.branch_id, 'billing_type', v_order.billing_type,
      'billing_id', v_order.billing_id, 'billing_name', v_order.billing_name,
      'billing_email', v_order.billing_email, 'billing_address', v_order.billing_address,
      'health_consent', p->'health_consent');
    perform set_config('ojo.append_order', v_order.id::text, true);
  else
    -- Revisión de B (#1): la cuenta nueva lleva las alergias del grupo, con el
    -- permiso de salud que se dio al reservar.
    select o.allergy_notes into v_allergy
      from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
     where a.reservation_id = v_res.id and o.allergy_notes is not null and o.health_consent_at is not null
     order by o.created_at limit 1;
    v_p := jsonb_build_object('customer_name', case
             when (select count(*) from public.reservation_accounts x where x.reservation_id = v_res.id) = 1
             then v_res.holder_name else v_account.name end,
      'customer_phone', v_res.holder_phone, 'order_type', 'reserva', 'payment_method', 'transferencia',
      'reservation_at', v_res.reserved_at, 'people_count', v_res.people_count, 'branch_id', v_res.branch_id,
      'billing_type', 'consumidor_final', 'allergy_notes', v_allergy,
      'health_consent', coalesce(p->>'health_consent', '') = 'true' or v_allergy is not null);
    perform set_config('ojo.reservation_account', v_account.id::text, true);
  end if;
  v_r := public.create_order(v_p, p->'items');
  perform set_config('ojo.append_order', '', true);
  perform set_config('ojo.reservation_account', '', true);
  -- F-222: create_order responde ok:false sin deshacer: se vuelve a cerrar.
  if coalesce(v_r->>'ok', 'false') <> 'true' and v_res.status = 'cerrada' then
    update public.reservations set status = 'cerrada', closed_at = v_res.closed_at, updated_at = now()
     where id = v_res.id;
  end if;
  if coalesce(v_r->>'ok', 'false') = 'true' then
    perform public.log_audit('reservation.items_added', 'reservation', v_res.id::text,
      jsonb_build_object('account', v_account.name, 'order_id', v_r->>'order_id', 'added', v_r->'added'));
  end if;
  return v_r;
end $$;
revoke all on function public.add_order_items(jsonb) from public, anon;
grant execute on function public.add_order_items(jsonb) to authenticated;

-- F-223: retener el saldo de una reserva atendida no es «No llegó» en la bitácora.
create or replace function public.close_no_show_reservation(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_note_max constant int := 300;
  v_res     public.reservations%rowtype;
  v_note    text := nullif(btrim(coalesce(p->>'note', '')), '');
  v_problem text;
  v_amount  numeric(12,2);
  v_n       int;
  v_paid    boolean;
begin
  if auth.uid() is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Inicia sesión.');
  end if;
  if not exists (select 1 from public.profiles where id = auth.uid() and role in ('admin', 'personal')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el personal del local cierra reservas.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos.');
  end if;
  select * into v_res from public.reservations
   where id = public.try_uuid(p->>'reservation_id') and tenant_id = public.current_tenant_id() for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa reserva no existe.');
  end if;
  if not public.is_admin() and not public.has_permission('payments.refund', v_res.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Cierra una reserva como «No llegó» quien autoriza devoluciones en esta sucursal, o el dueño.');
  end if;
  if v_res.status not in ('abierta', 'cerrada') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Esa reserva está cancelada.');
  end if;
  if v_res.reserved_at > now() then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La hora de la reserva todavía no llega: «No llegó» se marca después.');
  end if;
  perform public.reservation_lock_accounts(v_res.id);
  v_problem := public.reservation_money_blocker(v_res.id);
  if v_problem is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', v_problem);
  end if;
  if exists (select 1 from public.reservation_refund_requests where reservation_id = v_res.id and status = 'pendiente') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Hay una devolución pedida para esta reserva: primero se autoriza o se rechaza.');
  end if;
  v_amount := public.reservation_advance_unused(v_res.id);
  if v_res.status = 'cerrada' and v_amount <= 0 then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Esa reserva ya se cerró y no le queda anticipo por retener.');
  end if;
  if not public.recent_password_auth() then
    return public.password_reauth_required();
  end if;
  v_n := public.reservation_cancel_accounts(v_res.id, 'no_show', v_note);
  -- F-189: si alguien llegó y pagó, la reserva se usó (cerrada) y se retiene
  -- solo lo que no usaron las cuentas cobradas; si nadie llegó, cancelada.
  v_paid := exists (select 1 from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
                     where a.reservation_id = v_res.id and o.status <> 'cancelada' and o.payment_status <> 'pendiente');
  update public.reservations
     set status = case when v_paid then 'cerrada' else 'cancelada' end,
         closed_at = case when v_paid then coalesce(closed_at, now()) else closed_at end,
         cancelled_at = case when v_paid then cancelled_at else now() end,
         cancelled_by = case when v_paid then cancelled_by else auth.uid() end,
         cancel_reason_code = case when v_paid then cancel_reason_code else 'no_show' end,
         advance_retained = advance_retained + v_amount,
         advance_retained_at = case when v_amount > 0 then now() else advance_retained_at end,
         updated_at = now()
   where id = v_res.id;
  perform public.log_audit(case when v_res.status = 'cerrada' then 'reservation.leftover_retained'
                                else 'reservation.no_show' end, 'reservation', v_res.id::text,
    jsonb_build_object('advance_retained', v_amount, 'orders', v_n, 'partial', v_paid, 'reason', left(v_note, c_note_max)));
  return jsonb_build_object('ok', true, 'reservation_id', v_res.id, 'advance_retained', v_amount, 'orders', v_n,
                            'partial', v_paid);
end $$;
revoke all on function public.close_no_show_reservation(jsonb) from public, anon;
grant execute on function public.close_no_show_reservation(jsonb) to authenticated;

-- F-223: el nombre de la cuenta en el plan que se siembra.
create or replace function public.acct_seed_chart(p_tenant uuid)
returns void
language plpgsql security definer
set search_path = public
as $$
declare
  v_a record;
  v_id uuid;
begin
  insert into public.accounting_settings (tenant_id) values (p_tenant) on conflict (tenant_id) do nothing;
  -- Agrega solo lo que falta: una cuenta cuyo código ya existe no se toca
  -- (el contador puede haberla cambiado) y un rol ya asignado tampoco. Así
  -- una migración posterior suma sus cuentas nuevas a los planes de siempre.
  for v_a in
    select * from (values
      ('1', 'Activo', null, 'asset', 'current', false, null),
      ('1.1', 'Activo corriente', '1', 'asset', 'current', false, null),
      ('1.1.01', 'Caja', '1.1', 'asset', 'current', true, 'cash_on_hand'),
      ('1.1.02', 'Efectivo por depositar', '1.1', 'asset', 'current', true, 'cash_in_transit'),
      ('1.1.03', 'Bancos', '1.1', 'asset', 'current', true, 'bank'),
      ('1.1.04', 'Tarjetas por cobrar', '1.1', 'asset', 'current', true, 'card_receivables'),
      ('1.1.05', 'Anticipos a empleados', '1.1', 'asset', 'current', true, 'employee_advances'),
      ('1.1.06', 'Inventario de alimentos y bebidas', '1.1', 'asset', 'current', true, 'food_inventory'),
      ('1.1.07', 'IVA en compras (crédito tributario)', '1.1', 'asset', 'current', true, 'vat_credit'),
      ('1.1.90', 'Cobros por identificar', '1.1', 'asset', 'current', true, 'unidentified_receipts'),
      ('1.1.91', 'Movimientos de caja por clasificar', '1.1', 'asset', 'current', true, 'cash_unclassified'),
      ('1.2', 'Activo no corriente', '1', 'asset', 'non_current', false, null),
      ('1.2.01', 'Propiedad, planta y equipo', '1.2', 'asset', 'non_current', true, null),
      ('1.2.02', 'Activo por impuesto diferido', '1.2', 'asset', 'non_current', true, 'deferred_tax_asset'),
      ('2', 'Pasivo', null, 'liability', 'current', false, null),
      ('2.1', 'Pasivo corriente', '2', 'liability', 'current', false, null),
      ('2.1.01', 'Proveedores por pagar', '2.1', 'liability', 'current', true, 'suppliers_payable'),
      ('2.1.02', 'Compras por conciliar', '2.1', 'liability', 'current', true, 'purchases_clearing'),
      ('2.1.03', 'Gastos por pagar', '2.1', 'liability', 'current', true, 'expenses_payable'),
      ('2.1.04', 'Motorizados por pagar', '2.1', 'liability', 'current', true, 'drivers_payable'),
      ('2.1.05', 'IVA en ventas por pagar', '2.1', 'liability', 'current', true, 'vat_payable'),
      ('2.1.06', 'Retenciones del IR en relación de dependencia por pagar', '2.1', 'liability', 'current', true,
       'ir_withholding_payable'),
      ('2.1.07', 'IESS por pagar', '2.1', 'liability', 'current', true, 'iess_payable'),
      ('2.1.08', 'Sueldos por pagar', '2.1', 'liability', 'current', true, 'salaries_payable'),
      ('2.1.09', 'Décimo tercero por pagar', '2.1', 'liability', 'current', true, 'd13_payable'),
      ('2.1.10', 'Décimo cuarto por pagar', '2.1', 'liability', 'current', true, 'd14_payable'),
      ('2.1.11', 'Provisión de vacaciones', '2.1', 'liability', 'current', true, 'vacation_provision'),
      ('2.1.12', 'Descuentos de nómina por pagar', '2.1', 'liability', 'current', true, 'payroll_other_payable'),
      ('2.1.13', 'Propinas y 10 % por distribuir', '2.1', 'liability', 'current', true, 'tips_payable'),
      ('2.1.14', 'Valores por devolver a clientes', '2.1', 'liability', 'current', true, 'customer_refunds_payable'),
      ('2.1.15', 'Participación de trabajadores por pagar', '2.1', 'liability', 'current', true,
       'profit_sharing_payable'),
      ('2.1.16', 'Anticipos de clientes', '2.1', 'liability', 'current', true, 'customer_advances'),
      ('2.1.17', 'Servicio por distribuir al personal', '2.1', 'liability', 'current', true, 'service_charge_payable'),
      ('3', 'Patrimonio', null, 'equity', 'equity', false, null),
      ('3.1', 'Capital o patrimonio del propietario', '3', 'equity', 'equity', true, 'opening_balance_equity'),
      ('3.2', 'Resultados acumulados', '3', 'equity', 'equity', true, 'retained_earnings'),
      ('3.3', 'Resultado del ejercicio', '3', 'equity', 'equity', true, 'current_year_result'),
      ('4', 'Ingresos', null, 'income', 'operating_income', false, null),
      ('4.1', 'Ingresos de actividades ordinarias', '4', 'income', 'operating_income', false, null),
      ('4.1.01', 'Ventas con tarifa general de IVA', '4.1', 'income', 'operating_income', true, 'sales_revenue_taxed'),
      ('4.1.02', 'Ventas con tarifa 0 %', '4.1', 'income', 'operating_income', true, 'sales_revenue_zero'),
      ('4.1.03', 'Ventas no objeto o exentas de IVA', '4.1', 'income', 'operating_income', true, 'sales_revenue_exempt'),
      ('4.1.04', 'Ingresos por servicio de entrega', '4.1', 'income', 'operating_income', true, 'delivery_revenue'),
      ('4.1.09', '(−) Devoluciones en ventas', '4.1', 'income', 'operating_income', true, 'sales_returns'),
      ('4.2', 'Otros ingresos', '4', 'income', 'other_income', false, null),
      ('4.2.01', 'Sobrantes de caja', '4.2', 'income', 'other_income', true, 'cash_overage'),
      ('4.2.02', 'Ingreso por impuesto diferido', '4.2', 'income', 'other_income', true, 'deferred_tax_income'),
      ('4.2.03', 'Multas del reglamento interno', '4.2', 'income', 'other_income', true, 'other_income_fines'),
      ('4.2.04', 'Anticipos retenidos de reservas', '4.2', 'income', 'other_income', true, 'retained_advances'),
      ('5', 'Costos y gastos', null, 'expense', 'operating_expense', false, null),
      ('5.1', 'Costo de ventas', '5', 'expense', 'cost_of_sales', false, null),
      ('5.1.01', 'Costo de alimentos y bebidas', '5.1', 'expense', 'cost_of_sales', true, 'cost_of_sales_food'),
      ('5.2', 'Gastos de personal', '5', 'expense', 'operating_expense', false, null),
      ('5.2.01', 'Sueldos y salarios', '5.2', 'expense', 'operating_expense', true, 'payroll_salaries'),
      ('5.2.02', 'Aporte patronal al IESS', '5.2', 'expense', 'operating_expense', true, 'payroll_employer_iess'),
      ('5.2.03', 'IECE y SECAP', '5.2', 'expense', 'operating_expense', true, 'payroll_iece_secap'),
      ('5.2.04', 'Décimo tercero', '5.2', 'expense', 'operating_expense', true, 'payroll_d13'),
      ('5.2.05', 'Décimo cuarto', '5.2', 'expense', 'operating_expense', true, 'payroll_d14'),
      ('5.2.06', 'Fondos de reserva', '5.2', 'expense', 'operating_expense', true, 'payroll_reserve_fund'),
      ('5.2.07', 'Vacaciones', '5.2', 'expense', 'operating_expense', true, 'payroll_vacation'),
      ('5.2.08', 'Indemnizaciones y desahucio', '5.2', 'expense', 'operating_expense', true, 'severance_expense'),
      ('5.2.09', 'Participación de trabajadores en las utilidades', '5.2', 'expense', 'operating_expense', true,
       'profit_sharing_expense'),
      ('5.2.10', 'Compensación del salario digno', '5.2', 'expense', 'operating_expense', true,
       'dignified_wage_expense'),
      ('5.3', 'Otros gastos de operación', '5', 'expense', 'operating_expense', false, null),
      ('5.3.01', 'Gastos por clasificar', '5.3', 'expense', 'operating_expense', true, 'expense_unclassified'),
      ('5.3.02', 'Envíos a domicilio', '5.3', 'expense', 'operating_expense', true, 'delivery_expense'),
      ('5.3.03', 'Faltantes de caja', '5.3', 'expense', 'operating_expense', true, 'cash_shortage'),
      ('5.3.04', 'Diferencias de redondeo', '5.3', 'expense', 'operating_expense', true, 'rounding_differences'),
      ('5.3.05', 'Cortesías y pérdidas de servicio', '5.3', 'expense', 'operating_expense', true,
       'service_losses'),
      ('5.5', 'Otros gastos', '5', 'expense', 'other_expense', false, null),
      ('5.5.01', 'Pérdida o ganancia en venta de activos', '5.5', 'expense', 'other_expense', true, 'gain_loss_ppe')
    ) as x(code, name, parent_code, type, section, postable, role)
  loop
    select id into v_id from public.ledger_accounts where tenant_id = p_tenant and code = v_a.code;
    if v_id is null then
      continue when v_a.parent_code is not null
                    and not exists (select 1 from public.ledger_accounts
                                     where tenant_id = p_tenant and code = v_a.parent_code and not is_postable);
      insert into public.ledger_accounts (tenant_id, code, name, parent_id, type, section, is_postable, is_suspense, seeded)
      values (p_tenant, v_a.code, v_a.name,
              (select id from public.ledger_accounts where tenant_id = p_tenant and code = v_a.parent_code),
              v_a.type, v_a.section, v_a.postable,
              coalesce((select is_suspense from public.ledger_roles where key = v_a.role), false), true)
      returning id into v_id;
    end if;
    if v_a.role is not null then
      insert into public.ledger_role_accounts (tenant_id, role, account_id)
      select p_tenant, v_a.role, v_id
       where exists (select 1 from public.ledger_accounts a join public.ledger_roles r on r.key = v_a.role
                      where a.id = v_id and a.type = r.expected_type and a.is_postable and a.active)
      on conflict (tenant_id, role) do nothing;
    end if;
  end loop;
end $$;
revoke all on function public.acct_seed_chart(uuid) from public, anon, authenticated;
