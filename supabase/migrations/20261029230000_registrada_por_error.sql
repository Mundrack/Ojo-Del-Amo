-- =====================================================================
-- La orden y el plato registrados por error vuelven al inventario sin
-- merma, y con la cocina empezada solo el dueño lo autoriza; el plato que
-- ya se preparó y el cliente no se queda sale de la cuenta como merma (D61
-- y D62; F-253, F-254 y F-256). Decisiones del dueño: 29-oct, 22:15
-- («cuando sea así una orden por error, solo el admin puede cancelar esa
-- orden creada por error para que los ingredientes vuelvan al stock porque
-- nunca se cocinó») y 30-oct, 08:50 (la orden por error la cancela solo el
-- admin, con sus credenciales; un plato agregado por error a una mesa sin
-- cobrar se edita sin problema si aún no entra a la cocina y, si ya entró y
-- el cliente quiere el plato que pidió, se le agrega ese plato y el que se
-- dio por error queda como merma, guardado en el historial).
--
-- Desde F-246 toda orden de «Nueva orden» nace «preparando». `cancel_order`
-- responde «La cocina ya empezó» aun con «Error al registrar el pedido», y
-- `void_order` → `order_void_waste` manda a merma TODO lo descontado aunque
-- nadie haya cocinado (F-253, sonda `ordenes-dinero-stock-1`). Cobrada al
-- crearla, R1 solo devolvía por «Error del local» o «Pedido duplicado». Y un
-- plato agregado por error a un ticket sin cobrar (F-247) no tenía cómo
-- salir: `request_item_removal` es solo para lo cobrado (F-254, sonda
-- `ordenes-dinero-stock-2`).
--
-- Qué cambia (las firmas y los permisos de las funciones que ya existían,
-- igual):
-- 1) `order_action_reasons`: el código `entry_error` («Error al registrar el
--    pedido», el mismo de `cancel`) también en `void` (5) y en `removal` (4),
--    y `wrong_dish` («Salió otro plato», el mismo de `remake`) en `removal`
--    (5). Va la lista entera: tests/unit/motivos.test.ts lee la última
--    siembra.
-- 2) `order_void_waste` v2 = v1 (20261016047000) con la rama del error:
--    con `entry_error` lo descontado vuelve como `devolucion` al costo con
--    que salió la venta (como al cancelar) y no hay merma.
-- 3) `order_remove_item` v4 = v3 (20261027450000): con `entry_error` el plato
--    vuelve sin merma aunque la cocina haya empezado; su devolución dice
--    «Plato registrado por error». Desde D62 también recibe lo pedido sin
--    solicitud guardada (`p_req.id` nulo, desde `remove_unpaid_item`): sin
--    cobro no se devolvió nada, así que el ajuste guarda `amount` y
--    `service_share` en 0 (son lo devuelto: Finanzas → Pérdidas los suma
--    como dinero devuelto y los libros restan `service_share` de lo
--    devuelto), y el evento dice «sin cobrar».
-- 4) `void_order` v8 = v7 (20261027160000): `entry_error` solo con el dueño
--    (`is_admin()`; el personal recibe `forbidden`), y R1 lo acepta (la
--    falla es del restaurante): cobrado, pide la devolución en dos pasos.
-- 5) `request_refund` v4 = v3 (20261017030000): R1 acepta `entry_error`.
-- 6) `decide_refund` v7 = v6 (20261027460000): aprobar una devolución con
--    `entry_error` y la cocina empezada solo lo hace el dueño; retirarla o
--    rechazarla, como siempre.
-- 7) `remove_unpaid_item(p jsonb)` (nueva, D62): con la contraseña de quien
--    autoriza, quita unidades de un plato de una orden sin cobrar que admite
--    cambios (la regla de «Agregar platos», `order_items_blocker`) por uno de
--    dos motivos: «Error al registrar el pedido» (nadie lo preparó: vuelve
--    sin merma; con la cocina empezada, solo el dueño) o «Salió otro plato»
--    (ya se preparó y el cliente no se lo queda: lo usado queda como merma;
--    el dueño o `orders.adjust`). Bajan el subtotal, el servicio y el total
--    (con `order_remove_item`). Queda al menos un plato. Bitácora
--    `orders.item_removed_unpaid`, con el motivo y si hubo merma.
--
-- Idempotente (create or replace, insert … on conflict, comment on) y no
-- destructiva: no cambia ni borra datos de pedidos.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) Los motivos: «Error al registrar el pedido» también al anular y al
--    quitar un plato (D61), y «Salió otro plato» al quitar un plato (D62)
-- ---------------------------------------------------------------------
-- La lista completa, como la sembró 20261024035000, más las dos filas de D61
-- y la de D62 (tests/unit/motivos.test.ts lee la última siembra).
insert into public.order_action_reasons (action, code, sort_order, needs_note) values
  ('cancel', 'customer_request', 1, false),
  ('cancel', 'duplicate', 2, false),
  ('cancel', 'out_of_stock', 3, false),
  ('cancel', 'payment_not_received', 4, false),
  ('cancel', 'no_show', 5, false),
  ('cancel', 'entry_error', 6, false),
  ('cancel', 'other', 99, true),
  ('revert', 'marked_by_mistake', 1, false),
  ('revert', 'transfer_not_received', 2, false),
  ('revert', 'duplicate_charge', 3, false),
  ('revert', 'wrong_method', 4, false),
  ('revert', 'other', 99, true),
  ('void', 'restaurant_error', 1, false),
  ('void', 'customer_left', 2, false),
  ('void', 'unpaid_left', 3, false),
  ('void', 'duplicate', 4, false),
  ('void', 'entry_error', 5, false),
  ('void', 'other', 99, true),
  ('remake', 'wrong_dish', 1, false),
  ('remake', 'defective', 2, false),
  ('remake', 'quality', 3, false),
  ('remake', 'other', 99, true),
  ('courtesy', 'service_recovery', 1, false),
  ('courtesy', 'regular_customer', 2, false),
  ('courtesy', 'promotion', 3, false),
  ('courtesy', 'guest', 4, false),
  ('courtesy', 'other', 99, true),
  ('removal', 'customer_request', 0, false),
  ('removal', 'rejected_replacement', 1, false),
  ('removal', 'defective_not_replaceable', 2, false),
  ('removal', 'out_of_stock_after_payment', 3, false),
  ('removal', 'entry_error', 4, false),
  ('removal', 'wrong_dish', 5, false),
  ('removal', 'other', 99, true),
  ('reopen', 'status_by_mistake', 1, false),
  ('reopen', 'items_missing', 2, false),
  ('reopen', 'other', 99, true)
on conflict (action, code) do update
  set sort_order = excluded.sort_order, needs_note = excluded.needs_note;

-- ---------------------------------------------------------------------
-- 2) order_void_waste v2: registrada por error, sin merma (D61)
-- ---------------------------------------------------------------------
create or replace function public.order_void_waste(p_order public.orders, p_code text)
returns boolean
language plpgsql security definer
set search_path = public
as $$
declare
  k       text;
  v       numeric;
  v_r     jsonb;
  v_waste boolean := false;
begin
  if p_order.stock_consumed is null or p_order.stock_restored_at is not null then
    return false;
  end if;
  for k, v in select key, (value #>> '{}')::numeric from jsonb_each(p_order.stock_consumed) loop
    if v > 0 then
      -- D61: registrada por error, nadie la cocinó (lo afirma el dueño, el
      -- único que puede usar este motivo con la cocina empezada): lo
      -- descontado vuelve al costo con que salió la venta, como al cancelar,
      -- y no hay merma.
      if p_code is not distinct from 'entry_error' then
        v_r := public.inventory_apply(k::uuid, 'devolucion', v, null, p_order.id, null,
                                      'Pedido registrado por error', now());
        continue;
      end if;
      v_r := public.inventory_apply(k::uuid, 'devolucion', v,
                                    (select i.avg_cost from public.inventory_items i where i.id = k::uuid),
                                    p_order.id, null, 'Pedido anulado', now());
      if coalesce(v_r->>'ok', 'false') = 'true' then
        v_r := public.inventory_apply(k::uuid, 'merma', -v, null, p_order.id, null,
                                      left('Merma: pedido anulado (' || p_code || ')', 200), now());
        v_waste := true;
      end if;
    end if;
  end loop;
  return v_waste;
end $$;
revoke all on function public.order_void_waste(public.orders, text) from public, anon, authenticated;
comment on function public.order_void_waste(public.orders, text) is
  'P4b: lo descontado de un pedido anulado (stock_consumed, si no se devolvió) vuelve al inventario y sale como merma por insumo, al costo promedio (el valor del inventario no cambia); devuelve true si hubo merma. Desde D61, con el motivo entry_error («Error al registrar el pedido») vuelve solo como devolución, al costo de la venta, sin merma (nadie lo cocinó; con la cocina empezada lo autoriza solo el dueño), y devuelve false. La usan void_order y decide_refund. Interna.';

-- ---------------------------------------------------------------------
-- 3) order_remove_item v4: el plato registrado por error vuelve sin merma
--    (D61) y lo pedido puede venir sin solicitud guardada, sin cobro (D62)
-- ---------------------------------------------------------------------
create or replace function public.order_remove_item(p_order public.orders, p_req public.refund_requests)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_line     public.order_items%rowtype;
  -- D61: registrado por error, nadie lo cocinó: vuelve sin merma aunque la
  -- cocina haya empezado (con la cocina empezada lo autoriza solo el dueño).
  v_started  boolean := public.order_kitchen_started(p_order) and p_req.reason_code is distinct from 'entry_error';
  v_needs    jsonb;
  v_consumed jsonb := p_order.stock_consumed;
  v_ids      uuid[];
  v_take     numeric;
  v_r        jsonb;
  v_waste    boolean := false;
  k          text;
  v          numeric;
  v_inv      public.electronic_invoices%rowtype;
  -- F-136: lo del plato y su parte del servicio (la solicitud trae los dos).
  v_dish     numeric;
  v_share    numeric;
begin
  select * into v_line from public.order_items where id = p_req.order_item_id for update;
  v_dish := v_line.subtotal - round(v_line.unit_price * (v_line.quantity - p_req.quantity), 2);
  v_share := greatest(p_req.amount - v_dish, 0);
  select coalesce(jsonb_object_agg(n.inventory_item_id, n.needed), '{}'::jsonb) into v_needs
    from public.order_line_stock_needs(v_line.id, p_req.quantity) n;
  if v_consumed is not null and p_order.stock_restored_at is null then
    select array_agg(e.key::uuid order by e.key::uuid) into v_ids from jsonb_each(v_needs) e;
    perform 1 from public.inventory_items where id = any(coalesce(v_ids, '{}'::uuid[])) order by id for update;
    for k, v in select e.key, (e.value #>> '{}')::numeric from jsonb_each(v_needs) e order by e.key::uuid loop
      -- Solo lo que el pedido de verdad descontó.
      v_take := least(v, coalesce((v_consumed->>k)::numeric, 0));
      continue when v_take <= 0;
      if v_started then
        v_r := public.inventory_apply(k::uuid, 'devolucion', v_take,
                                      (select i.avg_cost from public.inventory_items i where i.id = k::uuid),
                                      p_order.id, null, 'Plato quitado', now());
        if coalesce(v_r->>'ok', 'false') = 'true' then
          v_r := public.inventory_apply(k::uuid, 'merma', -v_take, null, p_order.id, null,
                                        'Merma: plato quitado ya preparado', now());
          v_waste := true;
        end if;
      else
        v_r := public.inventory_apply(k::uuid, 'devolucion', v_take, null, p_order.id, null,
                                      case when p_req.reason_code = 'entry_error' then 'Plato registrado por error'
                                           else 'Plato quitado' end, now());
      end if;
      v_consumed := jsonb_set(v_consumed, array[k],
                              to_jsonb(round(coalesce((v_consumed->>k)::numeric, 0) - v_take, 3)));
    end loop;
  end if;

  if v_line.quantity - p_req.quantity > 0 then
    update public.order_items
       set quantity = quantity - p_req.quantity,
           subtotal = round(unit_price * (quantity - p_req.quantity), 2)
     where id = v_line.id;
  else
    update public.order_items set line_kind = 'quitada', subtotal = 0 where id = v_line.id;
  end if;
  update public.orders
     set subtotal = subtotal - v_dish, service_charge = greatest(service_charge - v_share, 0),
         total = total - p_req.amount,
         stock_consumed = v_consumed
   where id = p_order.id;
  -- D62: sin cobrar (lo pedido sin solicitud guardada, p_req.id nulo) no se
  -- devolvió nada: `amount` y `service_share` son lo devuelto y quedan en 0
  -- (Finanzas → Pérdidas los suma como dinero devuelto y acct_order_target
  -- resta `service_share` de lo devuelto). Lo que bajó el total queda en el
  -- evento y en la bitácora; el motivo, en las dos.
  insert into public.order_adjustments (tenant_id, order_id, order_item_id, kind, item_snapshot, quantity, cost,
                                        amount, refund_request_id, reason_code, note, authorized_by, status,
                                        closed_at, service_share)
  values (p_req.tenant_id, p_order.id, v_line.id, 'removal',
          jsonb_build_object('menu_item_id', v_line.menu_item_id, 'name', v_line.name,
                             'variant_label', v_line.variant_label, 'modifiers_label', v_line.modifiers_label,
                             'unit_price', v_line.unit_price, 'quantity', v_line.quantity),
          p_req.quantity, 0, case when p_req.id is null then 0 else p_req.amount end, p_req.id, p_req.reason_code,
          p_req.note, auth.uid(), 'aplicado', now(),
          case when p_req.id is null then 0 else v_share end);
  insert into public.order_events (order_id, event, actor, note, reason_code, total, payment_method)
  values (p_order.id, 'ajuste', auth.uid(),
          left(case when p_req.id is null
                    then format('Quitado %s× %s (sin cobrar)', p_req.quantity, v_line.name)
                    else format('Quitado %s× %s (devolución de %s)', p_req.quantity, v_line.name, p_req.amount) end
               || coalesce(': ' || p_req.note, ''), 300),
          p_req.reason_code, p_req.amount, p_order.payment_method::text);
  -- P6b: con factura con los datos del cliente, lo quitado pide su nota de
  -- crédito parcial (Gerencia → Facturación la emite).
  select * into v_inv from public.electronic_invoices
   where order_id = p_order.id and doc_type = '01' and status = 'autorizada' and buyer_id_type <> '07'
   order by created_at desc limit 1;
  if found then
    insert into public.credit_note_requests (tenant_id, invoice_id, order_id, cause, status, note, amount, lines,
                                             refund_request_id)
    values (v_inv.tenant_id, v_inv.id, p_order.id, 'item_removed', 'pendiente',
            left(format('Quitado %s× %s', p_req.quantity, v_line.name), 300), v_dish,
            jsonb_build_array(jsonb_build_object('order_item_id', v_line.id, 'quantity', p_req.quantity)),
            p_req.id);
  end if;
  return jsonb_build_object('ok', true, 'waste', v_waste, 'credit_note_requested', v_inv.id is not null);
end $$;
revoke all on function public.order_remove_item(public.orders, public.refund_requests) from public, anon, authenticated;
comment on function public.order_remove_item(public.orders, public.refund_requests) is
  'P6a: quita las unidades de lo pedido (p_req): el stock que el pedido descontó vuelve (con la cocina empezada, como merma; desde D61, con entry_error vuelve sin merma), la línea baja o queda quitada a 0, bajan subtotal, servicio y total, y quedan el ajuste removal y el evento ajuste; con factura con datos autorizada, la nota de crédito parcial. Desde D62 p_req puede venir sin guardar (id nulo, remove_unpaid_item): sin cobro, el ajuste guarda amount y service_share en 0 (no se devolvió nada) y el evento dice «sin cobrar». La usan decide_refund y remove_unpaid_item. Interna.';

-- ---------------------------------------------------------------------
-- 4) void_order v8: el error de registro lo anula solo el dueño y R1 lo
--    acepta (D61)
-- ---------------------------------------------------------------------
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
  -- D61: registrada por error, lo descontado vuelve al inventario sin merma
  -- (order_void_waste v2). Que nadie la cocinó solo lo afirma el dueño: aquí
  -- la cocina siempre empezó (en «nueva» se cancela).
  if v_code = 'entry_error' and not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Una orden registrada por error la anula solo el dueño: sus ingredientes vuelven al inventario sin merma.');
  end if;
  -- F-69 (B9.1): la reserva de la cuenta se bloquea antes que el pedido, como
  -- en el cobro y en agregar platos. Cancelar la última cuenta sin cobrar
  -- cierra la reserva (trg_orders_close_reservation): tomarla después del
  -- pedido cruzaba los bloqueos con quien ya la tenía.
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
  -- 6.1 B: una cuenta con platos pedidos al reservar, de una reserva con un
  -- anticipo verificado o por verificar, se resuelve desde la reserva (su
  -- devolución en dos pasos llega en B-2): si no, el anticipo quedaría sin
  -- platos donde repartirse (revisión de B, #3).
  if public.order_reservation_locked(v_order.id) then
    return jsonb_build_object('ok', false, 'error', 'reservation_advance',
      'message', 'Esta cuenta tiene platos pagados (o por pagar) con el anticipo de su reserva: se resuelve desde la reserva.');
  end if;
  v_paid := v_order.payment_status = 'pagada';
  -- F-134 (B9.3): como al cancelar (F-40), una transferencia con su captura
  -- sin verificar puede ser dinero que ya llegó: se anula sin cobrar solo
  -- diciendo que no llegó (revisado el banco); si llegó, se cobra y se
  -- devuelve (R3).
  if not v_paid and v_order.payment_method = 'transferencia'
     and v_order.payment_receipt_url is not null
     and v_code is distinct from 'unpaid_left' then
    return jsonb_build_object('ok', false, 'error', 'receipt_unverified',
      'message', 'Este pedido tiene la captura de una transferencia sin verificar: revisa el banco. Si el dinero llegó, cóbralo y pide la devolución; si no llegó, anula con el motivo «Se fue sin pagar».');
  end if;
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
    -- R1: con la cocina empezada no se devuelve, salvo falla nuestra, pedido
    -- duplicado o, desde D61, registrado por error (la autoriza el dueño en
    -- decide_refund); eso va en dos pasos (R3).
    if v_code in ('restaurant_error', 'duplicate', 'entry_error') then
      return jsonb_build_object('ok', false, 'error', 'refund_request_required',
        'message', 'Este pedido está cobrado: la caja pide la devolución y la autoriza un gerente.');
    end if;
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'El cliente ya pagó y la cocina empezó: no se devuelve el dinero (regla del negocio). Solo se devuelve si la falla es del restaurante, el pedido está duplicado o se registró por error.');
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
revoke all on function public.void_order(jsonb) from public, anon, authenticated;
grant execute on function public.void_order(jsonb) to authenticated;
comment on function public.void_order(jsonb) is
  '3.5 (P4, R35; P4b): anula un pedido sin cobrar desde la preparación con un motivo de la lista, orders.adjust y la contraseña de quien autoriza; lo usado va a merma por insumo y el pedido no se reactiva. Cobrado: R1 (no se devuelve si el cliente se arrepiente) o, si la falla es nuestra o está duplicado, refund_request_required (R3). Desde D61, con «Error al registrar el pedido» (entry_error) solo el dueño: lo descontado vuelve sin merma (nadie lo cocinó) y, cobrado, R1 lo acepta y pide la devolución en dos pasos.';

-- ---------------------------------------------------------------------
-- 5) request_refund v4: R1 acepta el error de registro (D61)
-- ---------------------------------------------------------------------
create or replace function public.request_refund(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_note_max constant int := 300;
  v_order    public.orders%rowtype;
  v_id       uuid;
  v_code     text;
  v_note     text;
  v_kind     text;
  v_session  uuid;
  v_req      uuid;
begin
  if auth.uid() is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Inicia sesión.');
  end if;
  if not exists (select 1 from public.profiles where id = auth.uid() and role in ('admin', 'personal')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el personal del local pide devoluciones.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos.');
  end if;
  v_id := public.try_uuid(p->>'order_id');
  v_code := nullif(p->>'reason_code', '');
  v_note := nullif(btrim(coalesce(p->>'note', '')), '');
  if v_id is null or not public.order_in_my_tenant(v_id) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  select * into v_order from public.orders where id = v_id for update;
  if found and public.order_advance_applied(v_order.id) > 0 then
    return jsonb_build_object('ok', false, 'error', 'reservation_advance',
      'message', 'Esta cuenta tiene una parte pagada con el anticipo de su reserva: se resuelve desde la reserva.');
  end if;
  if not public.is_admin()
     and not public.has_permission('payments.confirm', v_order.branch_id)
     and not public.has_permission('payments.refund', v_order.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Pide la devolución quien cobra en esta sucursal, o el dueño.');
  end if;
  if v_order.status = 'cancelada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese pedido ya está cancelado.');
  end if;
  if v_order.payment_status <> 'pagada' or v_order.total <= 0 then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ese pedido no tiene un cobro que devolver: cancélalo o anúlalo sin devolución.');
  end if;
  if public.order_was_delivered(v_order) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Un pedido entregado y cobrado no se devuelve desde aquí.');
  end if;
  if exists (select 1 from public.refund_requests r where r.order_id = v_id and r.status = 'pendiente') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ya hay una devolución pedida para este pedido: la autoriza o la rechaza un gerente.');
  end if;
  if public.order_kitchen_started(v_order) then
    -- R1: con la cocina empezada, solo si la falla es del restaurante, el
    -- pedido está duplicado o, desde D61, se registró por error (esa la
    -- autoriza solo el dueño en decide_refund).
    v_kind := 'void';
    if v_code is null or v_code not in ('restaurant_error', 'duplicate', 'entry_error') then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'El cliente ya pagó y la cocina empezó: no se devuelve el dinero (regla del negocio). Solo se devuelve si la falla es del restaurante, el pedido está duplicado o se registró por error.');
    end if;
  else
    v_kind := 'cancel';
    if v_code = 'payment_not_received' then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', '«No llegó el pago» no aplica: el pedido está cobrado.');
    end if;
  end if;
  if not public.order_reason_ok(v_kind, v_code, v_note) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige el motivo de la lista; con «Otro motivo», escribe una nota de 3 a 300 caracteres.');
  end if;
  -- De qué turno sale el efectivo: el del cobro si sigue abierto; si cerró,
  -- el turno abierto de quien pide en esta sucursal.
  if v_order.payment_method = 'efectivo' and v_order.cash_session_id is not null then
    if exists (select 1 from public.cash_sessions s
                where s.id = v_order.cash_session_id and s.status = 'open') then
      v_session := v_order.cash_session_id;
    else
      select s.id into v_session from public.cash_sessions s
       where s.status = 'open' and s.branch_id = v_order.branch_id and s.opened_by = auth.uid()
       order by s.opened_at desc
       limit 1;
      if v_session is null then
        return jsonb_build_object('ok', false, 'error', 'invalid_state',
          'message', 'El turno de caja del cobro ya cerró: abre tu turno en esta sucursal para devolver el efectivo.');
      end if;
    end if;
  end if;

  insert into public.refund_requests (tenant_id, branch_id, order_id, kind, amount, method, reason_code,
                                      note, cash_session_id, requested_by)
  values (coalesce((select b.tenant_id from public.branches b where b.id = v_order.branch_id),
                   public.current_tenant_id()),
          v_order.branch_id, v_id, v_kind, v_order.total, v_order.payment_method::text, v_code,
          left(v_note, c_note_max), v_session, auth.uid())
  returning id into v_req;
  -- B3: un toque sin cambios para que las otras pantallas (Realtime) vean la pausa.
  update public.orders set status = status where id = v_id;
  perform public.log_audit('orders.refund_requested', 'order', v_id::text,
    jsonb_build_object('request_id', v_req, 'kind', v_kind, 'reason_code', v_code, 'reason', v_note,
                       'total', v_order.total, 'payment_method', v_order.payment_method));
  return jsonb_build_object('ok', true, 'request_id', v_req, 'kind', v_kind);
end $$;
revoke all on function public.request_refund(jsonb) from public, anon, authenticated;
grant execute on function public.request_refund(jsonb) to authenticated;
comment on function public.request_refund(jsonb) is
  'P4b (R2, R3): la caja pide la devolución de un pedido cobrado (antes de la cocina, o después si la falla es del restaurante o está duplicado, R1; desde D61, también si se registró por error, que autoriza solo el dueño). Quien pide es la sesión; el pedido queda en pausa hasta que un gerente decide (decide_refund).';

-- ---------------------------------------------------------------------
-- 6) decide_refund v7: el error de registro con la cocina empezada lo
--    autoriza solo el dueño (D61)
-- ---------------------------------------------------------------------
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
    -- D61: con la cocina empezada, «Error al registrar el pedido» devuelve lo
    -- descontado sin merma (nadie lo cocinó), y eso solo lo afirma el dueño:
    -- aprobarla es solo suyo. Retirarla o rechazarla sigue como siempre.
    if v_approve and v_req.reason_code = 'entry_error' and public.order_kitchen_started(v_order) then
      return jsonb_build_object('ok', false, 'error', 'forbidden',
        'message', 'Una devolución por «Error al registrar el pedido» con la cocina empezada la autoriza solo el dueño.');
    end if;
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
revoke all on function public.decide_refund(jsonb) from public, anon, authenticated;
grant execute on function public.decide_refund(jsonb) to authenticated;
comment on function public.decide_refund(jsonb) is
  'P4b/P4c (R3, F-30): un gerente autoriza (con su contraseña y payments.refund; si la cocina empezó, también orders.adjust) o rechaza con motivo lo pedido: una devolución (cancel o void) o revertir un cobro (revert). Quien pidió puede retirarlo, nunca autorizarlo (salvo el dueño). Si ya no vale, queda vencido. Desde D61, una devolución o un plato quitado por «Error al registrar el pedido» (entry_error) con la cocina empezada lo autoriza solo el dueño, y lo descontado vuelve sin merma.';

-- ---------------------------------------------------------------------
-- 7) remove_unpaid_item: quitar sin cobrar un plato registrado por error o
--    que salió y el cliente no se queda (D62)
-- ---------------------------------------------------------------------
create or replace function public.remove_unpaid_item(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_note_max constant int := 300;
  v_order    public.orders%rowtype;
  v_line     public.order_items%rowtype;
  v_req      public.refund_requests%rowtype;
  v_id       uuid;
  v_line_id  uuid;
  v_qty      int;
  v_code     text;
  v_note     text;
  v_left     int;
  v_blocker  text;
  v_dish     numeric;
  v_amount   numeric;
  v_removed  jsonb;
  v_waste    boolean;
begin
  if auth.uid() is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Inicia sesión.');
  end if;
  if not exists (select 1 from public.profiles where id = auth.uid() and role in ('admin', 'personal')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el personal del local quita platos.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos.');
  end if;
  v_id := public.try_uuid(p->>'order_id');
  v_line_id := public.try_uuid(p->>'item_id');
  v_qty := public.try_int(p->>'quantity');
  v_code := nullif(p->>'reason_code', '');
  v_note := nullif(btrim(coalesce(p->>'note', '')), '');
  if v_id is null or not public.order_in_my_tenant(v_id) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  -- D62 (respuesta del dueño del 30-oct): sin cobrar, un plato sale porque
  -- se registró por error y nadie lo preparó, o porque ya salió y el cliente
  -- no se lo queda (pidió otro). Si se lo queda, se cobra como está.
  if v_code is null or v_code not in ('entry_error', 'wrong_dish')
     or not public.order_reason_ok('removal', v_code, v_note) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Sin cobrar, un plato se quita por «Error al registrar el pedido» (nadie lo preparó) o por «Salió otro plato» (ya se preparó); la nota, hasta 300 caracteres.');
  end if;
  -- La orden primero y después la línea; los insumos, por id, dentro de
  -- order_remove_item (el orden de «Agregar platos», F-247).
  select * into v_order from public.orders where id = v_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  -- D61 y D62: con la cocina empezada, que nadie lo preparó (vuelve sin
  -- merma) lo afirma solo el dueño, como al anular la orden entera. Lo demás
  -- lo autoriza quien anula (R35).
  if v_code = 'entry_error' and public.order_kitchen_started(v_order) and not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Con la cocina empezada, un plato registrado por error lo quita solo el dueño: es quien afirma que nadie lo preparó. Si ya se preparó, elige «Salió otro plato» (queda como merma).');
  end if;
  if not public.is_admin() and not public.has_permission('orders.adjust', v_order.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Quitar un plato sin cobrar lo autoriza el dueño o quien tiene «Anular, corregir y dar cortesías».');
  end if;
  if v_order.status = 'cancelada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese pedido ya está cancelado.');
  end if;
  if v_order.payment_status <> 'pendiente' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Esta orden ya está cobrada: usa «Quitar un plato» con devolución.');
  end if;
  -- C2: qué orden admite cambios sin cobrar lo decide una sola regla, la de
  -- «Agregar platos» (F-247): en mesa o para llevar, en la cocina, sin
  -- reserva, tarjeta en línea ni comprobante, sin anonimizar.
  v_blocker := public.order_items_blocker(v_order);
  if v_blocker is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', v_blocker);
  end if;
  -- «Salió otro plato» es de lo que la cocina ya preparó.
  if v_code = 'wrong_dish' and not public.order_kitchen_started(v_order) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La cocina todavía no empezó esta orden: no salió ningún plato. Si se registró por error, elige «Error al registrar el pedido».');
  end if;
  select * into v_line from public.order_items where id = v_line_id and order_id = v_id for update;
  if not found or v_line.line_kind <> 'normal' then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese plato no está en la cuenta del pedido.');
  end if;
  if v_qty is null or v_qty < 1 or v_qty > v_line.quantity then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('Elige cuántos quitar: de 1 a %s.', v_line.quantity));
  end if;
  -- Queda al menos un plato: el que el cliente sí quiere se agrega antes;
  -- quitarlo todo es cancelar la orden.
  v_left := (select coalesce(sum(oi.quantity), 0) from public.order_items oi
              where oi.order_id = v_id and oi.line_kind = 'normal') - v_qty;
  if v_left < 1 then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La orden se quedaría sin platos: si el cliente quiere otro, agrégalo primero con «Agregar platos»; si ya no va nada, usa «Cancelar pedido».');
  end if;
  if not public.recent_password_auth() then
    return public.password_reauth_required();
  end if;

  -- Lo que baja la línea, sin redondeos acumulados (como request_item_removal),
  -- y su parte del servicio (F-136).
  v_dish := v_line.subtotal - round(v_line.unit_price * (v_line.quantity - v_qty), 2);
  v_amount := v_dish + public.order_service_share(v_order.id, v_line.menu_item_id, v_qty, v_dish);
  -- Lo pedido, como lo guardaría una solicitud pero sin guardarla (id nulo):
  -- no hay dinero que devolver, ni caja, ni factura (C2: la línea, el stock,
  -- el servicio, el total, el ajuste y el evento los hace order_remove_item).
  v_req.tenant_id := coalesce((select b.tenant_id from public.branches b where b.id = v_order.branch_id),
                              public.current_tenant_id());
  v_req.branch_id := v_order.branch_id;
  v_req.order_id := v_id;
  v_req.kind := 'removal';
  v_req.amount := v_amount;
  v_req.method := v_order.payment_method::text;
  v_req.reason_code := v_code;
  v_req.note := left(v_note, c_note_max);
  v_req.requested_by := auth.uid();
  v_req.order_item_id := v_line_id;
  v_req.quantity := v_qty;
  -- Con «Salió otro plato» lo usado queda como merma (la cocina empezó); con
  -- el error de registro vuelve sin merma (order_remove_item v4, D61).
  v_removed := public.order_remove_item(v_order, v_req);
  v_waste := coalesce((v_removed->>'waste')::boolean, false);
  perform public.log_audit('orders.item_removed_unpaid', 'order', v_id::text,
    jsonb_build_object('item_id', v_line_id, 'name', v_line.name, 'quantity', v_qty, 'amount', v_amount,
                       'reason_code', v_code, 'reason', v_note, 'waste', v_waste,
                       'total_before', v_order.total, 'total_after', v_order.total - v_amount));
  return jsonb_build_object('ok', true, 'order_id', v_id, 'removed', true, 'amount', v_amount,
    'waste', v_waste);
end $$;
revoke all on function public.remove_unpaid_item(jsonb) from public, anon, authenticated;
grant execute on function public.remove_unpaid_item(jsonb) to authenticated;
comment on function public.remove_unpaid_item(jsonb) is
  'D62 (F-254; respuesta del dueño del 30-oct): quita unidades de un plato de una orden sin cobrar, con la contraseña de quien autoriza (de hace menos de 5 minutos). p = {order_id, item_id, quantity, reason_code, note?}. Dos motivos: entry_error («Error al registrar el pedido»: nadie lo preparó, vuelve sin merma; con la cocina empezada lo autoriza solo el dueño) y wrong_dish («Salió otro plato»: ya se preparó y el cliente no se lo queda; lo usado queda como merma; el dueño o orders.adjust; solo con la cocina empezada). La orden tiene que admitir cambios con la regla de «Agregar platos» (order_items_blocker) y quedarse con al menos un plato. Llama a order_remove_item con lo pedido sin guardarlo: la línea baja o queda quitada a 0 y bajan subtotal, servicio y total; sin solicitud, devolución, caja ni factura. Bitácora orders.item_removed_unpaid (con el motivo y waste). Responde {ok, order_id, removed, amount, waste} o {ok:false, error, message}.';
