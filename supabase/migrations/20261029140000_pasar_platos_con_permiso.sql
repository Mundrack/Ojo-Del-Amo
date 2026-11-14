-- =====================================================================
-- «Pasar platos» lleva el permiso de salud con las alergias (F-272; 29-oct).
--
-- `move_reservation_item` v3 (`20261027450000`) pasa un plato, o algunas
-- porciones, a otra cuenta de la misma reserva con sus alergias
-- (`order_items.allergens`), pero la fecha del permiso de salud
-- (`orders.health_consent_at`) solo la ponía cuando el pedido de la cuenta
-- que recibe nacía ahí, y la tomaba de una cuenta del grupo con notas de
-- alergias Y permiso. Si la cuenta que recibe ya tenía pedido sin permiso, o
-- su pedido nacía en un grupo sin notas (las alergias solo en los platos,
-- como las pide la web), el plato llegaba con sus alergias a un pedido sin
-- permiso. Y como `trg_orders_clear_line_allergens` solo borra las alergias
-- de un pedido cuyo permiso se retira, la conservación y «Borrar mi cuenta»
-- ya no las borraban (gemela de F-248; sonda
-- `revision-2026-10-29/sondas/ordenes-permisos-datos-6.sql`). Latente: en la
-- base del dueño no hay líneas con alergias sin permiso.
--
-- Qué cambia: `move_reservation_item` v4, idéntica a la v3 salvo un bloque
-- antes de mover el plato y la línea entera que se mueve con sus alergias.
-- Si el plato trae alergias y la cuenta que lo recibe no tiene permiso, toma
-- el de la cuenta que lo pasa, con sus notas (`coalesce`, la regla de
-- `merge_reservation_accounts`). Si tampoco la que lo pasa lo tiene (no
-- debería: `create_order` no guarda alergias sin permiso), el plato pasa sin
-- sus alergias y la cuenta que lo recibe anota un evento `ajuste`, como el
-- aviso de la cocina cuando falta stock (`order_status_guard`, 4.4). Un
-- plato sin alergias no lleva el permiso a ninguna parte.
--
-- Distinto del plan: el plan lo ponía solo para la cuenta que ya tenía
-- pedido; el bloque va después de crear el de la cuenta vacía, así cubre
-- también el grupo sin notas. La restricción en `order_items` que proponía
-- la fila («con alergias, el pedido debe tener permiso») no va aquí y queda
-- en E6b: `merge_reservation_accounts` mueve las líneas antes de copiar el
-- permiso, así que tendría que ser un disparador diferido, y eso pide la
-- corrida completa.
--
-- Idempotente (create or replace; los permisos se repiten tal cual) y no
-- destructiva: no cambia datos. Se revierte volviendo a crear la v3 en una
-- migración nueva.
-- =====================================================================

-- move_reservation_item v4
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
  -- F-136: la parte del servicio que pasa con el plato.
  v_share   numeric(12,2) := 0;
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
  -- F-136: su parte del servicio pasa con el plato.
  v_share := public.order_service_share(v_from.id, v_line.menu_item_id, v_qty, v_amount);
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

  -- F-272: las alergias de un plato solo viajan con el permiso de salud. Si
  -- la cuenta que lo recibe no lo tiene (ya tenía pedido, o el suyo acaba de
  -- nacer en un grupo sin notas de alergias), toma el de la cuenta que lo
  -- pasa, con sus notas, como al juntar cuentas. Si tampoco la que lo pasa lo
  -- tiene (no debería: create_order no guarda alergias sin permiso), el plato
  -- pasa sin sus alergias y la cuenta que lo recibe anota el aviso.
  if cardinality(v_line.allergens) > 0 and v_to.health_consent_at is null then
    if v_from.health_consent_at is not null then
      update public.orders
         set health_consent_at = coalesce(health_consent_at, v_from.health_consent_at),
             allergy_notes = coalesce(allergy_notes, v_from.allergy_notes)
       where id = v_to.id;
    else
      v_line.allergens := '{}';
      insert into public.order_events (order_id, event, actor, note)
      values (v_to.id, 'ajuste', auth.uid(),
              left(format('%s pasó sin sus alergias: ninguna de las dos cuentas tiene el permiso de salud.',
                          v_line.name), 300));
    end if;
  end if;

  if v_whole then
    update public.order_items set order_id = v_to.id, allergens = v_line.allergens where id = v_line.id;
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
         service_charge = greatest(o.service_charge - v_share, 0),
         total = o.total - v_amount - v_share,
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
         service_charge = o.service_charge + v_share,
         total = o.total + v_amount + v_share,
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

comment on function public.move_reservation_item(jsonb) is
  '6.1 B (dividir al llegar, 22-oct): el personal pasa un plato, o algunas porciones, a otra cuenta sin cobrar de la misma reserva. Lo pagado por el anticipo y el stock ya descontado van con el plato; el pedido de una cuenta vacía nace en la misma etapa de cocina; una cuenta no se queda sin platos y las dos cuentas tienen que estar en la misma etapa. Desde F-272 (29-oct), un plato con alergias lleva a la cuenta que lo recibe, si no lo tenía, el permiso de salud de la que lo pasa (como al juntar cuentas); si ninguna lo tiene, pasa sin sus alergias y queda un evento.';
