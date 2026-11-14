-- =====================================================================
-- Los restos de las reservas por cuentas (B6.7 del plan de cierre,
-- 2026-10-24; docs/42, «Queda para después de B»).
--
-- 1. reschedule_reservation: cambiar la fecha de una reserva abierta que la
--    cocina no empezó (4.4: su stock se descuenta el día que empieza).
-- 2. cancel_reservation_account: cancelar una cuenta sola, con un motivo de
--    la lista y la contraseña de quien autoriza (R35). Lo que el anticipo
--    había dejado en sus platos se reparte en las otras cuentas
--    (reservation_apply_advance); si no alcanza lo pedido al reservar en
--    ellas, primero se devuelve (la devolución del anticipo llega en B11.5).
-- 3. merge_reservation_accounts: juntar dos cuentas en la misma etapa de
--    cocina (como move_reservation_item): los platos pasan con lo que pagó
--    el anticipo y lo descontado; la que se junta queda cancelada con el
--    motivo account_merged.
-- 4. finance_cashflow v3: el anticipo entra el día que se verifica y la
--    cuenta suma solo lo que falta el día que se cobra (docs/38 §4); lo
--    por cobrar ya no cuenta lo pagado con el anticipo.
-- 5. orders_push_notify v3: juntar una cuenta no le avisa «Cancelado».
-- 6. La revisión (F-100): reservation_defer_stock y move_reservation_item
--    v2: dos cuentas sin empezar con distinto estado del stock (una descuenta
--    al momento, otra el día de la reserva) pasan las dos a aplazar antes de
--    pasar o juntar platos; antes el descuento aplazado se saltaba o se
--    hacía dos veces.
-- 7. La revisión (F-101, F-102): la cuenta juntada no se reactiva
--    (order_can_undo v2, orders_action_guard v7); un «juntar» rechazado no
--    cambia el stock; cambiar la fecha llega también a las cuentas
--    canceladas; los insumos de dos cuentas se bloquean juntos y en orden.
-- Idempotente: funciones con create or replace.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 0) Revisión de B6.7 (F-100): el stock de dos cuentas que se mezclan
-- ---------------------------------------------------------------------
-- Una cuenta de reserva aplaza su stock al día de la reserva solo si nació
-- con platos con receta (create_order, 4.4); si nació sin ellos (agua
-- embotellada), lo que se le agrega se descuenta al momento. Al pasar platos
-- entre dos cuentas sin empezar con distinto estado, el descuento aplazado
-- se saltaba (stock_consumed ya no era null) o se hacía dos veces. Esta
-- función pasa una cuenta sin empezar a descontar el día de la reserva:
-- devuelve lo que ya descontó y la deja aplazada.
create or replace function public.reservation_defer_stock(p_order uuid)
returns void
language plpgsql security definer
set search_path = public
as $$
declare
  v_o public.orders%rowtype;
  k   text;
  v   numeric;
  v_r jsonb;
begin
  select * into v_o from public.orders where id = p_order for update;
  if not found or v_o.status <> 'nueva' or v_o.stock_deferred then
    return;
  end if;
  if v_o.stock_consumed is not null and v_o.stock_restored_at is null then
    for k, v in select key, (value #>> '{}')::numeric from jsonb_each(v_o.stock_consumed) loop
      if v > 0 then
        -- Un insumo que ya no existe no tiene a dónde volver (como al cancelar).
        v_r := public.inventory_apply(k::uuid, 'devolucion', v, null, v_o.id, null,
                                      'Reserva: se descuenta el día de la reserva', now());
      end if;
    end loop;
  end if;
  update public.orders set stock_consumed = null, stock_deferred = true where id = p_order;
end $$;
revoke all on function public.reservation_defer_stock(uuid) from public, anon, authenticated;
comment on function public.reservation_defer_stock(uuid) is
  'Revisión de B6.7 (F-100): pasa la cuenta sin empezar de una reserva a descontar su stock el día de la reserva (4.4): devuelve lo que ya había descontado y la deja aplazada. La usan move_reservation_item y merge_reservation_accounts cuando dos cuentas con distinto estado se mezclan. Interna.';

-- move_reservation_item v2 (revisión de B6.7, F-100): con dos cuentas sin
-- empezar de distinto estado, las dos pasan a aplazar; y lo descontado al
-- momento viaja con el plato también antes de que la cocina empiece.
create or replace function public.move_reservation_item(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_line    public.order_items%rowtype;
  v_src     public.reservation_accounts%rowtype;
  v_dst     public.reservation_accounts%rowtype;
  v_res     public.reservations%rowtype;
  v_from    public.orders%rowtype;
  v_to      public.orders%rowtype;
  v_qty     int;
  v_whole   boolean;
  v_started boolean;
  v_amount  numeric(12,2);
  v_paid    numeric(12,2);
  v_item    uuid;
  v_needs   jsonb := '{}'::jsonb;
  v_allergy text;
  v_consent timestamptz;
  v_note    text;
begin
  if not (public.is_admin() or public.has_permission('orders.create')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el personal pasa platos entre cuentas.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos del plato.');
  end if;
  v_qty := public.try_int(p->>'quantity');
  if v_qty is null or v_qty not between 1 and 99 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige cuántas porciones pasar.');
  end if;
  select * into v_line from public.order_items where id = public.try_uuid(p->>'item_id');
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese plato no existe.');
  end if;
  select a.* into v_src from public.reservation_accounts a
    join public.orders o on o.reservation_account_id = a.id
   where o.id = v_line.order_id;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Ese plato no es de una cuenta de una reserva.');
  end if;
  select * into v_dst from public.reservation_accounts where id = public.try_uuid(p->>'account_id');
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa cuenta no existe.');
  end if;
  if v_dst.reservation_id <> v_src.reservation_id then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Las dos cuentas tienen que ser de la misma reserva.');
  end if;
  if v_dst.id = v_src.id then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El plato ya está en esa cuenta.');
  end if;

  -- Primero la reserva y después los pedidos, en orden (como el cobro, F-69).
  select * into v_res from public.reservations
   where id = v_src.reservation_id and tenant_id = public.current_tenant_id()
     for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa reserva no existe.');
  end if;
  if not public.is_admin() and not public.has_permission('orders.create', v_res.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para registrar pedidos en esa sucursal.');
  end if;
  if v_res.status = 'cancelada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Esa reserva está cancelada.');
  end if;
  perform 1 from public.orders
   where reservation_account_id in (v_src.id, v_dst.id) order by id for update;
  select * into v_from from public.orders where reservation_account_id = v_src.id;
  select * into v_to from public.orders where reservation_account_id = v_dst.id;
  select * into v_line from public.order_items where id = v_line.id for update;
  if v_line.order_id is distinct from v_from.id then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ese plato acaba de cambiar: vuelve a abrir la reserva.');
  end if;
  if v_from.status = 'cancelada' or v_from.payment_status <> 'pendiente' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', format('La cuenta de %s ya está cobrada o cancelada: sus platos no se mueven.', v_src.name));
  end if;
  if v_to.id is not null and (v_to.status = 'cancelada' or v_to.payment_status <> 'pendiente') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', format('La cuenta de %s ya está cobrada o cancelada: no recibe platos.', v_dst.name));
  end if;
  if v_line.line_kind <> 'normal' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Solo se pasan platos pedidos, no una cortesía ni un plato quitado.');
  end if;
  if exists (select 1 from public.order_items c where c.parent_item_id = v_line.id)
     or exists (select 1 from public.order_adjustments j where j.order_item_id = v_line.id)
     or exists (select 1 from public.refund_requests r where r.order_item_id = v_line.id) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ese plato tiene una cortesía, un cambio o una devolución: no se pasa a otra cuenta.');
  end if;
  if v_qty > v_line.quantity then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('De ese plato hay %s.', v_line.quantity));
  end if;
  v_whole := v_qty = v_line.quantity;
  if v_whole and not exists (select 1 from public.order_items o
                              where o.order_id = v_from.id and o.id <> v_line.id and o.line_kind = 'normal') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', format('La cuenta de %s se quedaría sin platos: si lo suyo es de otra persona, cámbiale el nombre a la cuenta.',
                        v_src.name));
  end if;
  v_started := v_from.status <> 'nueva';
  if v_to.id is not null and (v_to.status <> 'nueva') <> v_started then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Una de las dos cuentas ya está en la cocina y la otra no: pasa el plato antes de empezar o cuando las dos estén en la cocina.');
  end if;
  -- Revisión de B6.7 (F-100): sin empezar, una cuenta puede descontar al
  -- momento (nació sin platos con receta) y otra el día de la reserva (4.4).
  -- Si son distintas, las dos pasan a descontar el día de la reserva: lo ya
  -- descontado vuelve al inventario y la cocina lo descuenta al empezar.
  if not v_started and v_to.id is not null
     and v_from.stock_deferred is distinct from v_to.stock_deferred then
    perform 1 from public.inventory_items
     where id::text in (select jsonb_object_keys(coalesce(v_from.stock_consumed, '{}'::jsonb))
                        union select jsonb_object_keys(coalesce(v_to.stock_consumed, '{}'::jsonb)))
     order by id for update;
    perform public.reservation_defer_stock(v_from.id);
    perform public.reservation_defer_stock(v_to.id);
    select * into v_from from public.orders where id = v_from.id;
    select * into v_to from public.orders where id = v_to.id;
  end if;

  -- Lo que se pasa: el dinero en proporción a las porciones y, si ya se
  -- descontó (la cocina empezó o la cuenta descuenta al momento, F-100), lo
  -- que se descontó de ese plato (sin pasar de lo descontado).
  v_amount := case when v_whole then v_line.subtotal
                   else round(v_line.subtotal * v_qty / v_line.quantity, 2) end;
  v_paid := case when v_whole then v_line.prepaid
                 else least(round(v_line.prepaid * v_qty / v_line.quantity, 2), v_amount) end;
  if v_from.stock_consumed is not null and not v_from.stock_deferred then
    select coalesce(jsonb_object_agg(n.inventory_item_id::text,
             least(n.needed, coalesce((v_from.stock_consumed->>(n.inventory_item_id::text))::numeric, 0))),
           '{}'::jsonb)
      into v_needs
      from public.order_line_stock_needs(v_line.id, v_qty) n;
  end if;

  -- La cuenta que recibe y no tenía pedido: nace en la misma etapa de cocina,
  -- con las alergias del grupo (como add_order_items).
  if v_to.id is null then
    select o.allergy_notes, o.health_consent_at into v_allergy, v_consent
      from public.orders o
      join public.reservation_accounts a on a.id = o.reservation_account_id
     where a.reservation_id = v_res.id and o.allergy_notes is not null and o.health_consent_at is not null
     order by o.created_at
     limit 1;
    insert into public.orders (
      customer_name, customer_phone, created_by, order_type, status, payment_status, payment_method,
      subtotal, total, reservation_at, people_count, table_number, branch_id, channel, billing_type,
      consent_version, consent_at, allergy_notes, health_consent_at, stock_deferred, stock_consumed,
      reservation_account_id)
    values (
      v_dst.name, v_res.holder_phone, auth.uid(), 'reserva', v_from.status, 'pendiente', 'pendiente',
      0, 0, v_from.reservation_at, v_from.people_count, v_from.table_number, v_from.branch_id,
      v_from.channel, 'consumidor_final', v_from.consent_version, v_from.consent_at, v_allergy, v_consent,
      v_from.stock_deferred, case when v_started then '{}'::jsonb end, v_dst.id)
    returning * into v_to;
  end if;

  if v_whole then
    update public.order_items set order_id = v_to.id where id = v_line.id;
    v_item := v_line.id;
  else
    insert into public.order_items (
      order_id, menu_item_id, name, variant_label, quantity, unit_price, subtotal, combo, notes,
      modifiers_label, line_kind, allergens, preordered, prepaid)
    values (
      v_to.id, v_line.menu_item_id, v_line.name, v_line.variant_label, v_qty, v_line.unit_price, v_amount,
      v_line.combo, v_line.notes, v_line.modifiers_label, 'normal', v_line.allergens, v_line.preordered, v_paid)
    returning id into v_item;
    insert into public.order_item_modifiers (
      order_item_id, component_id, name, action, price_delta, inventory_item_id, quantity_delta)
    select v_item, m.component_id, m.name, m.action, m.price_delta, m.inventory_item_id, m.quantity_delta
      from public.order_item_modifiers m
     where m.order_item_id = v_line.id;
    update public.order_items
       set quantity = quantity - v_qty, subtotal = subtotal - v_amount, prepaid = prepaid - v_paid
     where id = v_line.id;
  end if;

  update public.orders o
     set subtotal = o.subtotal - v_amount,
         total = o.total - v_amount,
         stock_consumed = case when v_needs = '{}'::jsonb or o.stock_consumed is null then o.stock_consumed
           else (select coalesce(jsonb_object_agg(k, round(
                          coalesce((o.stock_consumed->>k)::numeric, 0) - coalesce((v_needs->>k)::numeric, 0), 3)),
                        '{}'::jsonb)
                   from jsonb_object_keys(o.stock_consumed) as k) end
   where o.id = v_from.id;
  -- Un plato que todavía no se sirvió vuelve a abrir en la cocina la cuenta
  -- que ya estaba servida (como al agregar platos).
  update public.orders o
     set subtotal = o.subtotal + v_amount,
         total = o.total + v_amount,
         stock_consumed = case when v_needs = '{}'::jsonb then o.stock_consumed
           else (select coalesce(jsonb_object_agg(k, round(
                          coalesce((o.stock_consumed->>k)::numeric, 0) + coalesce((v_needs->>k)::numeric, 0), 3)),
                        '{}'::jsonb)
                   from (select jsonb_object_keys(coalesce(o.stock_consumed, '{}'::jsonb)) as k
                         union select jsonb_object_keys(v_needs)) ks) end,
         status = case when o.status = 'entregado' and v_from.status <> 'entregado'
                       then 'preparando'::public.order_status else o.status end
   where o.id = v_to.id;

  v_note := left(format('%s × %s pasó de la cuenta de %s a la de %s', v_qty, v_line.name, v_src.name, v_dst.name), 300);
  insert into public.order_events (order_id, event, actor, note, total)
  values (v_from.id, 'ajuste', auth.uid(), v_note, -v_amount),
         (v_to.id, 'ajuste', auth.uid(), v_note, v_amount);
  perform public.log_audit('reservation.item_moved', 'reservation', v_res.id::text,
    jsonb_build_object('from', v_src.name, 'to', v_dst.name, 'item', v_line.name, 'quantity', v_qty,
      'amount', v_amount, 'prepaid', v_paid, 'from_order', v_from.id, 'to_order', v_to.id));
  return jsonb_build_object('ok', true, 'from_order_id', v_from.id, 'to_order_id', v_to.id,
    'item_id', v_item, 'amount', v_amount, 'prepaid', v_paid);
end $$;
revoke all on function public.move_reservation_item(jsonb) from public, anon;
grant execute on function public.move_reservation_item(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 1) Cambiar la fecha
-- ---------------------------------------------------------------------
create or replace function public.reschedule_reservation(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_zone   constant text := 'America/Guayaquil';
  v_res    public.reservations%rowtype;
  v_at     timestamptz;
  v_note   text;
  v_orders int;
begin
  if not public.is_admin() and not public.has_permission('orders.create') then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Cambia la fecha de una reserva quien registra pedidos, o el dueño.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos de la reserva.');
  end if;
  -- La misma ventana que create_reservation.
  v_at := public.try_timestamptz(p->>'reservation_at');
  if v_at is null or not isfinite(v_at)
     or v_at < now() - interval '5 minutes' or v_at > now() + interval '90 days' then
    return jsonb_build_object('ok', false, 'error', 'invalid_reservation',
      'message', 'La reserva necesita una fecha y hora futuras, dentro de los próximos 90 días.');
  end if;
  select * into v_res from public.reservations
   where id = public.try_uuid(p->>'reservation_id') and tenant_id = public.current_tenant_id()
     for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa reserva no existe.');
  end if;
  if not public.is_admin() and not public.has_permission('orders.create', v_res.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para registrar pedidos en esa sucursal.');
  end if;
  if v_res.status <> 'abierta' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Esa reserva ya no está abierta.');
  end if;
  if v_at = v_res.reserved_at then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'La reserva ya es a esa hora.');
  end if;
  -- 4.4: una cuenta que la cocina empezó ya descontó su stock para ese día.
  perform 1 from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
   where a.reservation_id = v_res.id order by o.id for update of o;
  if exists (select 1 from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
              where a.reservation_id = v_res.id and o.status <> 'cancelada'
                and public.order_kitchen_started(o)) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La cocina ya empezó una cuenta de esta reserva: ya no cambia de fecha.');
  end if;

  update public.reservations set reserved_at = v_at, updated_at = now() where id = v_res.id;
  -- Todas las cuentas, también las canceladas: si se deshace la cancelación
  -- (30 minutos), no vuelven con la fecha vieja (revisión de B6.7).
  update public.orders o
     set reservation_at = v_at
    from public.reservation_accounts a
   where a.id = o.reservation_account_id and a.reservation_id = v_res.id;
  select count(*) into v_orders
    from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
   where a.reservation_id = v_res.id and o.status <> 'cancelada';
  v_note := left(format('La reserva pasó del %s al %s.',
                        to_char(v_res.reserved_at at time zone c_zone, 'DD/MM/YYYY HH24:MI'),
                        to_char(v_at at time zone c_zone, 'DD/MM/YYYY HH24:MI')), 300);
  insert into public.order_events (order_id, event, actor, note)
  select o.id, 'ajuste', auth.uid(), v_note
    from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
   where a.reservation_id = v_res.id and o.status <> 'cancelada';
  -- «from» y «to» en hora de Quito para leerlos en la bitácora; la hora exacta, aparte.
  perform public.log_audit('reservation.rescheduled', 'reservation', v_res.id::text,
    jsonb_build_object('from', to_char(v_res.reserved_at at time zone c_zone, 'DD/MM/YYYY HH24:MI'),
                       'to', to_char(v_at at time zone c_zone, 'DD/MM/YYYY HH24:MI'),
                       'from_at', v_res.reserved_at, 'to_at', v_at, 'orders', v_orders));
  return jsonb_build_object('ok', true, 'reservation_id', v_res.id, 'reserved_at', v_at, 'orders', v_orders);
end $$;
revoke all on function public.reschedule_reservation(jsonb) from public, anon;
grant execute on function public.reschedule_reservation(jsonb) to authenticated;
comment on function public.reschedule_reservation(jsonb) is
  'B6.7: cambia la fecha y hora de una reserva abierta (la misma ventana que create_reservation) y la de los pedidos de sus cuentas, si la cocina no empezó ninguna (4.4: el stock se descuenta el día que empieza); orders.create en la sucursal o el dueño. Deja un evento en cada pedido y la bitácora.';

-- ---------------------------------------------------------------------
-- 2) Cancelar una cuenta sola
-- ---------------------------------------------------------------------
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
  select coalesce(sum(amount), 0) into v_verified
    from public.reservation_payments where reservation_id = v_res.id and status = 'verificado';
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
comment on function public.cancel_reservation_account(jsonb) is
  'B6.7: cancela una cuenta de una reserva abierta (sin cobrar y sin empezar en la cocina), con un motivo de la lista y la contraseña de quien autoriza (R35); lo que el anticipo dejó en sus platos se reparte en las otras cuentas. No la última cuenta (se cancela la reserva), ni con una transferencia por verificar, ni si el anticipo verificado pasa lo pedido al reservar en las otras cuentas (refund_request_required).';

-- ---------------------------------------------------------------------
-- 3) Juntar dos cuentas
-- ---------------------------------------------------------------------
create or replace function public.merge_reservation_accounts(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_reason constant text := 'account_merged';
  v_src     public.reservation_accounts%rowtype;
  v_dst     public.reservation_accounts%rowtype;
  v_res     public.reservations%rowtype;
  v_from    public.orders%rowtype;
  v_to      public.orders%rowtype;
  v_lines   int;
  v_note    text;
begin
  if not public.is_admin() and not public.has_permission('orders.create') then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el personal junta cuentas.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan las cuentas.');
  end if;
  select * into v_src from public.reservation_accounts where id = public.try_uuid(p->>'from_account_id');
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa cuenta no existe.');
  end if;
  select * into v_dst from public.reservation_accounts where id = public.try_uuid(p->>'to_account_id');
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa cuenta no existe.');
  end if;
  if v_dst.reservation_id <> v_src.reservation_id then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Las dos cuentas tienen que ser de la misma reserva.');
  end if;
  if v_dst.id = v_src.id then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige otra cuenta.');
  end if;

  -- Primero la reserva y después los pedidos, en orden (como move_reservation_item).
  select * into v_res from public.reservations
   where id = v_src.reservation_id and tenant_id = public.current_tenant_id()
     for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa reserva no existe.');
  end if;
  if not public.is_admin() and not public.has_permission('orders.create', v_res.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para registrar pedidos en esa sucursal.');
  end if;
  if v_res.status = 'cancelada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Esa reserva está cancelada.');
  end if;
  perform 1 from public.orders
   where reservation_account_id in (v_src.id, v_dst.id) order by id for update;
  select * into v_from from public.orders where reservation_account_id = v_src.id;
  select * into v_to from public.orders where reservation_account_id = v_dst.id;
  if v_from.id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', format('La cuenta de %s no tiene platos: no hay nada que juntar.', v_src.name));
  end if;
  if v_to.id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', format('La cuenta de %s no tiene platos: si todo es de esa persona, cámbiale el nombre a la cuenta de %s.',
                        v_dst.name, v_src.name));
  end if;
  if v_from.status = 'cancelada' or v_from.payment_status <> 'pendiente' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', format('La cuenta de %s ya está cobrada o cancelada: no se junta.', v_src.name));
  end if;
  if v_to.status = 'cancelada' or v_to.payment_status <> 'pendiente' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', format('La cuenta de %s ya está cobrada o cancelada: no recibe platos.', v_dst.name));
  end if;
  if (v_to.status <> 'nueva') <> (v_from.status <> 'nueva') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Una de las dos cuentas ya está en la cocina y la otra no: júntalas antes de empezar o cuando las dos estén en la cocina.');
  end if;
  -- Como pasar un plato: una cortesía, un cambio o una devolución se resuelven en su cuenta.
  if exists (select 1 from public.order_items i where i.order_id = v_from.id and i.line_kind <> 'normal')
     or exists (select 1 from public.order_adjustments j where j.order_id = v_from.id)
     or exists (select 1 from public.refund_requests r where r.order_id = v_from.id) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', format('La cuenta de %s tiene una cortesía, un cambio o una devolución: pasa sus platos uno por uno.',
                        v_src.name));
  end if;
  -- F-100: sin empezar, si una descuenta al momento y la otra el día de la
  -- reserva, las dos pasan a descontar el día de la reserva. Va después de
  -- todo lo que puede rechazar (revisión, F-102): una respuesta de error no
  -- cambia nada. Los insumos de las dos se bloquean juntos y en orden.
  if v_from.status = 'nueva' and v_from.stock_deferred is distinct from v_to.stock_deferred then
    perform 1 from public.inventory_items
     where id::text in (select jsonb_object_keys(coalesce(v_from.stock_consumed, '{}'::jsonb))
                        union select jsonb_object_keys(coalesce(v_to.stock_consumed, '{}'::jsonb)))
     order by id for update;
    perform public.reservation_defer_stock(v_from.id);
    perform public.reservation_defer_stock(v_to.id);
    select * into v_from from public.orders where id = v_from.id;
    select * into v_to from public.orders where id = v_to.id;
  end if;

  -- Todos los platos pasan, con lo que pagó el anticipo (prepaid), sus
  -- cambios y lo que ya se descontó del stock: el dinero de la reserva no cambia.
  update public.order_items set order_id = v_to.id where order_id = v_from.id;
  get diagnostics v_lines = row_count;
  update public.orders o
     set subtotal = o.subtotal + v_from.subtotal,
         total = o.total + v_from.total,
         stock_consumed = case when v_from.stock_consumed is null or v_from.stock_consumed = '{}'::jsonb
                                 then o.stock_consumed
           else (select coalesce(jsonb_object_agg(k, round(
                          coalesce((o.stock_consumed->>k)::numeric, 0) + coalesce((v_from.stock_consumed->>k)::numeric, 0), 3)),
                        '{}'::jsonb)
                   from (select jsonb_object_keys(coalesce(o.stock_consumed, '{}'::jsonb)) as k
                         union select jsonb_object_keys(v_from.stock_consumed)) ks) end,
         -- Las alergias del grupo: si la que recibe no tenía, toma las de la otra (con su permiso).
         allergy_notes = coalesce(o.allergy_notes, v_from.allergy_notes),
         health_consent_at = coalesce(o.health_consent_at, v_from.health_consent_at),
         -- Un plato que todavía no se sirvió vuelve a abrir la cuenta servida (como al pasar un plato).
         status = case when o.status = 'entregado' and v_from.status <> 'entregado'
                       then 'preparando'::public.order_status else o.status end
   where o.id = v_to.id;
  -- La cuenta que se juntó queda vacía y cancelada: su stock pasó con los
  -- platos, así que no hay nada que devolver.
  update public.orders
     set subtotal = 0, total = 0,
         stock_consumed = case when stock_consumed is null then null else '{}'::jsonb end
   where id = v_from.id;
  v_note := left(format('La cuenta de %s se juntó con la de %s (%s platos).', v_src.name, v_dst.name, v_lines), 300);
  perform set_config('ojo.order_reason', c_reason, true);
  perform set_config('ojo.order_reason_note', v_note, true);
  update public.orders
     set status = 'cancelada', cancel_kind = 'cancel', cancel_reason_code = c_reason, cancelled_by = auth.uid()
   where id = v_from.id;
  perform set_config('ojo.order_reason', '', true);
  perform set_config('ojo.order_reason_note', '', true);
  insert into public.order_events (order_id, event, actor, note, total)
  values (v_to.id, 'ajuste', auth.uid(), v_note, v_from.total);
  update public.reservations set updated_at = now() where id = v_res.id;
  perform public.log_audit('reservation.accounts_merged', 'reservation', v_res.id::text,
    jsonb_build_object('from', v_src.name, 'to', v_dst.name, 'lines', v_lines, 'amount', v_from.total,
      'from_order', v_from.id, 'to_order', v_to.id));
  return jsonb_build_object('ok', true, 'from_order_id', v_from.id, 'to_order_id', v_to.id, 'lines', v_lines);
end $$;
revoke all on function public.merge_reservation_accounts(jsonb) from public, anon;
grant execute on function public.merge_reservation_accounts(jsonb) to authenticated;
comment on function public.merge_reservation_accounts(jsonb) is
  'B6.7: junta dos cuentas sin cobrar de la misma reserva y en la misma etapa de cocina: todos los platos de la primera pasan a la segunda con lo que pagó el anticipo, sus cambios y el stock descontado; la primera queda vacía y cancelada con el motivo account_merged. Como move_reservation_item: orders.create en la sucursal o el dueño, y no con una cortesía, un cambio o una devolución.';

-- ---------------------------------------------------------------------
-- 4) El flujo de caja con los anticipos (docs/38 §4)
-- ---------------------------------------------------------------------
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
  -- B6.7: un pedido cobrado suma lo que pagó ese día (su total menos lo que
  -- ya había pagado el anticipo de su reserva)...
  charged as (
    select (coalesce(o.paid_at, o.created_at) at time zone 'America/Guayaquil')::date as day,
           coalesce(o.payment_method::text, 'otro') as method,
           o.total - coalesce((select sum(i.prepaid) from public.order_items i
                                where i.order_id = o.id and i.line_kind = 'normal'), 0) as amount,
           0::numeric as advance
      from public.orders o
     where o.status <> 'cancelada' and o.payment_status = 'pagada'
       and coalesce(o.paid_at, o.created_at) >= v_tf and coalesce(o.paid_at, o.created_at) < v_tt
  ),
  -- ... y el anticipo entra el día que se verifica.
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
  rows_ as (
    select d.day,
      coalesce((select jsonb_object_agg(i.method, round(i.amount, 2)) from inflow i where i.day = d.day), '{}'::jsonb) as by_method,
      coalesce((select sum(i.amount) from inflow i where i.day = d.day), 0) as inflow,
      coalesce((select sum(i.advance) from inflow i where i.day = d.day), 0) as advances,
      coalesce((select pu.amount from purchases pu where pu.day = d.day), 0) as purchases,
      coalesce((select ex.amount from expenses ex where ex.day = d.day), 0) as expenses,
      coalesce((select dr.amount from drivers dr where dr.day = d.day), 0) as drivers
    from days d
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'day', x.day, 'by_method', x.by_method, 'inflow', round(x.inflow, 2), 'advances', round(x.advances, 2),
           'purchases', round(x.purchases, 2), 'expenses', round(x.expenses, 2), 'drivers', round(x.drivers, 2),
           'outflow', round(x.purchases + x.expenses + x.drivers, 2),
           'net', round(x.inflow - x.purchases - x.expenses - x.drivers, 2),
           'balance', round(x.balance, 2)
         ) order by x.day), '[]'::jsonb)
    into v_days
    from (select r.*, sum(r.inflow - r.purchases - r.expenses - r.drivers) over (order by r.day) as balance
            from rows_ r) x;
  -- Por cobrar: pedidos vivos sin cobrar (transferencias por verificar),
  -- menos lo que ya pagó el anticipo de su reserva (B6.7).
  select coalesce(round(sum(o.total - coalesce((select sum(i.prepaid) from public.order_items i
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
    'outflow', (select coalesce(round(sum((r->>'outflow')::numeric), 2), 0) from jsonb_array_elements(v_days) r),
    'net', (select coalesce(round(sum((r->>'net')::numeric), 2), 0) from jsonb_array_elements(v_days) r),
    'receivable', v_receivable, 'payable_30', v_payable,
    'daily_trend', round(v_trend, 2),
    'projected_30', round(v_trend * c_horizon + v_receivable - v_payable, 2));
end $$;
revoke all on function public.finance_cashflow(date, date) from public, anon;
grant execute on function public.finance_cashflow(date, date) to authenticated;
comment on function public.finance_cashflow(date, date) is
  'H35 (docs/38 §4): el flujo de caja por día. Desde B6.7 el anticipo de una reserva entra el día que se verifica (advances) y la cuenta cobrada suma solo lo que faltaba; lo por cobrar resta lo que ya pagó el anticipo.';

-- ---------------------------------------------------------------------
-- 5) Juntar una cuenta no avisa «Cancelado»
-- ---------------------------------------------------------------------
create or replace function public.orders_push_notify()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  if (new.status is distinct from old.status or new.payment_status is distinct from old.payment_status)
     -- B6.6 (F-95): «No retirado» no avisa «Entregado».
     and not (new.not_picked_up_at is not null and old.not_picked_up_at is null)
     -- B6.7: la cuenta que se juntó con otra no avisa «Cancelado».
     and not (new.status = 'cancelada' and new.cancel_reason_code is not distinct from 'account_merged')
     and exists (select 1 from public.push_subscriptions s where s.order_id = new.id and s.ended_at is null)
     and public.push_enabled_for((select b.tenant_id from public.branches b where b.id = new.branch_id)) then
    -- pg_net la manda al confirmar la transacción; si se deshace, no sale.
    perform public.jobs_post('push-order', jsonb_build_object(
      'action', 'notify', 'order_id', new.id,
      'status', new.status, 'previous_status', old.status,
      'payment_status', new.payment_status, 'previous_payment_status', old.payment_status));
  end if;
  return null;
end $$;
revoke all on function public.orders_push_notify() from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 7) La revisión (F-101): la cuenta juntada no se reactiva
-- ---------------------------------------------------------------------
-- «Deshacer cancelación» no se ofrece para la cuenta que se juntó con otra
-- (quedaría una cuenta vacía viva que no deja cerrar la reserva) y por la API
-- tampoco se reactiva (orders_action_guard v7).
create or replace function public.order_can_undo(o public.orders)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select o.status = 'cancelada' and o.cancel_kind is distinct from 'void'
     and o.payment_status is distinct from 'reembolsada'
     and o.cancel_reason_code is distinct from 'account_merged'
     and o.state_changed_at >= now() - interval '30 minutes'
     and exists (select 1 from public.profiles me where me.id = auth.uid() and me.role in ('admin', 'personal'));
$$;
revoke all on function public.order_can_undo(public.orders) from public, anon;
grant execute on function public.order_can_undo(public.orders) to authenticated;
comment on function public.order_can_undo(public.orders) is
  'P4c: si un pedido cancelado todavía se puede reactivar (los primeros 30 minutos; ni anulado, ni devuelto, ni la cuenta de una reserva que se juntó con otra, B6.7), para la tarjeta; solo al personal.';

-- orders_action_guard v7: la v6 de B6.6 más la cuenta juntada.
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
  return new;
end $$;
revoke all on function public.orders_action_guard() from public, anon, authenticated;
