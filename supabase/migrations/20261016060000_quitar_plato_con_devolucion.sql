-- =====================================================================
-- P6a · 3.5 (f) Quitar un plato con devolución, en dos pasos · F-24
-- =====================================================================
-- Diseño en docs/39 §3 (P6), con las reglas del dueño del 20-oct (§6):
-- - R3: toda devolución va en dos pasos. La caja pide quitar el plato con su
--   sesión (request_item_removal) y otra persona lo autoriza con su
--   contraseña (decide_refund v4, tipo «removal»).
-- - R1 y R2: antes de la cocina, por cualquier motivo de la lista (también
--   «el cliente lo pidió»); después, solo si la falla es del restaurante.
-- - R6: una línea quitada entera no se borra: queda «quitada», a 0.
-- - R5: lo que ya se había preparado es merma (pérdidas de servicio).
-- - F-24: con factura autorizada en producción, la venta y el IVA se quedan
--   declarados; lo devuelto a consumidor final es pérdida.
-- La nota de crédito parcial (facturas con datos) es P6b: hasta entonces,
-- quitar un plato de un pedido con factura con datos se bloquea con un aviso.
-- Idempotente.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) Lo que guarda una línea quitada, la devolución parcial y su ajuste
-- ---------------------------------------------------------------------
-- R6: una línea que se quita entera no se borra: queda «quitada», a 0.
alter table public.order_items drop constraint if exists order_items_line_kind_check;
alter table public.order_items add constraint order_items_line_kind_check
  check (line_kind in ('normal', 'cortesia', 'quitada'));
comment on column public.order_items.line_kind is
  'P5/P6a: «cortesia» es un plato regalado (a 0) y «quitada» una línea que se quitó entera con devolución (a 0, se queda por R6). Solo «normal» se factura y cuenta como venta.';

alter table public.refund_requests add column if not exists order_item_id uuid
  references public.order_items(id) on delete set null;
alter table public.refund_requests add column if not exists quantity int
  check (quantity is null or quantity between 1 and 99);
alter table public.refund_requests drop constraint if exists refund_requests_kind_check;
alter table public.refund_requests add constraint refund_requests_kind_check
  check (kind in ('cancel', 'void', 'revert', 'removal'));
alter table public.refund_requests drop constraint if exists refund_requests_removal_check;
alter table public.refund_requests add constraint refund_requests_removal_check
  check (kind <> 'removal' or (order_item_id is not null and quantity is not null));

alter table public.order_refunds drop constraint if exists order_refunds_kind_check;
alter table public.order_refunds add constraint order_refunds_kind_check
  check (kind in ('full', 'partial'));

alter table public.order_adjustments add column if not exists amount numeric(12, 2) not null default 0
  check (amount >= 0);
alter table public.order_adjustments add column if not exists refund_request_id uuid
  references public.refund_requests(id) on delete set null;
alter table public.order_adjustments drop constraint if exists order_adjustments_kind_check;
alter table public.order_adjustments add constraint order_adjustments_kind_check
  check (kind in ('remake', 'courtesy', 'removal'));
alter table public.order_adjustments drop constraint if exists order_adjustments_status_check;
alter table public.order_adjustments add constraint order_adjustments_status_check
  check (status in ('pendiente', 'entregado', 'cancelado', 'aplicado'));
comment on column public.order_adjustments.amount is
  'P6a: lo que se devolvió al quitar el plato (removal); 0 en rehacer y cortesía.';

-- R2: antes de la cocina, el cliente puede pedir que se quite un plato
-- («customer_request» en «removal»). La lista completa, como la sembró
-- 20261016020000 (tests/unit/motivos.test.ts lee la última siembra).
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
  ('removal', 'other', 99, true)
on conflict (action, code) do update
  set sort_order = excluded.sort_order, needs_note = excluded.needs_note;

-- ---------------------------------------------------------------------
-- 2) Lo que impide quitar un plato por la factura (P6b hará la nota parcial)
-- ---------------------------------------------------------------------
create or replace function public.order_removal_blocker(p_order public.orders)
returns text
language sql stable security definer
set search_path = public
as $$
  select case
    when exists (select 1 from public.electronic_invoices i
                  where i.order_id = p_order.id and i.doc_type = '01'
                    and i.status in ('pendiente', 'firmada', 'recibida', 'devuelta')) then
      'La factura de este pedido todavía no está autorizada por el SRI: espera a que la autorice para quitar un plato.'
    when exists (select 1 from public.electronic_invoices i
                  where i.order_id = p_order.id and i.doc_type = '01' and i.status = 'autorizada'
                    and i.buyer_id_type <> '07') then
      'Este pedido tiene factura con los datos del cliente: quitar un plato necesita la nota de crédito parcial, que todavía no está. Por ahora, cancela el pedido con su devolución.'
  end;
$$;
revoke all on function public.order_removal_blocker(public.orders) from public, anon, authenticated;
comment on function public.order_removal_blocker(public.orders) is
  'P6a: por qué no se puede quitar un plato de un pedido por su factura (sin autorizar, o con datos del cliente: falta la nota de crédito parcial de P6b); null si se puede. A consumidor final sí: lo devuelto es pérdida (F-24).';

-- ---------------------------------------------------------------------
-- 3) Paso 1: la caja pide quitar un plato con su devolución (R3)
-- ---------------------------------------------------------------------
create or replace function public.request_item_removal(p jsonb)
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
  v_left     int;
  v_amount   numeric;
  v_problem  text;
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
  v_line_id := public.try_uuid(p->>'item_id');
  v_qty := public.try_int(p->>'quantity');
  v_code := nullif(p->>'reason_code', '');
  v_note := nullif(btrim(coalesce(p->>'note', '')), '');
  if v_id is null or not public.order_in_my_tenant(v_id) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  select * into v_order from public.orders where id = v_id for update;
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
      'message', 'Ese pedido no está cobrado: quitar un plato con devolución es para pedidos cobrados.');
  end if;
  if exists (select 1 from public.refund_requests r where r.order_id = v_id and r.status = 'pendiente') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ya hay una devolución pedida para este pedido: la autoriza o la rechaza un gerente.');
  end if;
  select * into v_line from public.order_items where id = v_line_id and order_id = v_id for update;
  if not found or v_line.line_kind <> 'normal' then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese plato no está en la cuenta del pedido.');
  end if;
  if v_qty is null or v_qty < 1 or v_qty > v_line.quantity then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('Elige cuántos quitar: de 1 a %s.', v_line.quantity));
  end if;
  -- Quitar todo es cancelar el pedido (con su devolución completa).
  v_left := (select coalesce(sum(oi.quantity), 0) from public.order_items oi
              where oi.order_id = v_id and oi.line_kind = 'normal') - v_qty;
  if v_left < 1 then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Quitar todos los platos es cancelar el pedido: usa «Cancelar pedido».');
  end if;
  -- R1: con la cocina empezada, no por arrepentimiento del cliente.
  if v_code = 'customer_request' and public.order_kitchen_started(v_order) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'El cliente ya pagó y la cocina empezó: no se devuelve el dinero por cambiar de idea (regla del negocio). Solo si la falla es del restaurante.');
  end if;
  if not public.order_reason_ok('removal', v_code, v_note) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige el motivo de la lista; con «Otro motivo», escribe una nota de 3 a 300 caracteres.');
  end if;
  v_problem := public.order_removal_blocker(v_order);
  if v_problem is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', v_problem);
  end if;
  -- Lo que baja la línea, sin redondeos acumulados.
  v_amount := v_line.subtotal - round(v_line.unit_price * (v_line.quantity - v_qty), 2);
  if v_amount <= 0 then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese plato no tiene un monto que devolver.');
  end if;
  -- De qué turno sale el efectivo: el del cobro si sigue abierto; si cerró,
  -- el turno abierto de quien pide en esta sucursal (como request_refund).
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
                                      note, cash_session_id, requested_by, order_item_id, quantity)
  values (coalesce((select b.tenant_id from public.branches b where b.id = v_order.branch_id),
                   public.current_tenant_id()),
          v_order.branch_id, v_id, 'removal', v_amount, v_order.payment_method::text, v_code,
          left(v_note, c_note_max), v_session, auth.uid(), v_line_id, v_qty)
  returning id into v_req;
  -- Un toque sin cambios para que las otras pantallas (Realtime) lo vean.
  update public.orders set status = status where id = v_id;
  perform public.log_audit('orders.item_removal_requested', 'order', v_id::text,
    jsonb_build_object('request_id', v_req, 'item_id', v_line_id, 'name', v_line.name, 'quantity', v_qty,
                       'amount', v_amount, 'reason_code', v_code, 'reason', v_note,
                       'payment_method', v_order.payment_method));
  return jsonb_build_object('ok', true, 'request_id', v_req, 'kind', 'removal', 'amount', v_amount);
end $$;
revoke all on function public.request_item_removal(jsonb) from public, anon;
grant execute on function public.request_item_removal(jsonb) to authenticated;
comment on function public.request_item_removal(jsonb) is
  'P6a (3.5 f; R1 a R3): la caja pide con su sesión quitar unidades de un plato de un pedido cobrado y devolver su precio. Antes de la cocina, por cualquier motivo de la lista; después, no por arrepentimiento (R1). Lo autoriza otra persona con decide_refund (tipo removal).';

-- ---------------------------------------------------------------------
-- 4) Paso 2 (lo hace decide_refund): quitar el plato
-- ---------------------------------------------------------------------
-- El stock de las unidades quitadas: si la cocina no empezó, vuelve; si
-- empezó, vuelve y sale como merma (lo hecho se pierde: Cortesías y pérdidas
-- de servicio, R5). stock_consumed baja, para que una cancelación posterior
-- no lo devuelva dos veces. La línea baja o, entera, queda «quitada» (R6).
create or replace function public.order_remove_item(p_order public.orders, p_req public.refund_requests)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_line     public.order_items%rowtype;
  v_started  boolean := public.order_kitchen_started(p_order);
  v_needs    jsonb;
  v_consumed jsonb := p_order.stock_consumed;
  v_ids      uuid[];
  v_take     numeric;
  v_r        jsonb;
  v_waste    boolean := false;
  k          text;
  v          numeric;
begin
  select * into v_line from public.order_items where id = p_req.order_item_id for update;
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
        v_r := public.inventory_apply(k::uuid, 'devolucion', v_take, null, p_order.id, null, 'Plato quitado', now());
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
     set subtotal = subtotal - p_req.amount, total = total - p_req.amount,
         stock_consumed = v_consumed
   where id = p_order.id;
  insert into public.order_adjustments (tenant_id, order_id, order_item_id, kind, item_snapshot, quantity, cost,
                                        amount, refund_request_id, reason_code, note, authorized_by, status,
                                        closed_at)
  values (p_req.tenant_id, p_order.id, v_line.id, 'removal',
          jsonb_build_object('menu_item_id', v_line.menu_item_id, 'name', v_line.name,
                             'variant_label', v_line.variant_label, 'modifiers_label', v_line.modifiers_label,
                             'unit_price', v_line.unit_price, 'quantity', v_line.quantity),
          p_req.quantity, 0, p_req.amount, p_req.id, p_req.reason_code, p_req.note, auth.uid(), 'aplicado', now());
  insert into public.order_events (order_id, event, actor, note, reason_code, total, payment_method)
  values (p_order.id, 'ajuste', auth.uid(),
          left(format('Quitado %s× %s (devolución de %s)', p_req.quantity, v_line.name, p_req.amount)
               || coalesce(': ' || p_req.note, ''), 300),
          p_req.reason_code, p_req.amount, p_order.payment_method::text);
  return jsonb_build_object('ok', true, 'waste', v_waste);
end $$;
revoke all on function public.order_remove_item(public.orders, public.refund_requests) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 5) decide_refund v4, la devolución parcial, las alertas y la tarjeta
-- ---------------------------------------------------------------------
-- decide_refund v4: el tipo «removal» (P6a). Lo autoriza quien tiene
-- payments.refund y orders.adjust (o el dueño), nunca quien lo pidió.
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
              and oi.subtotal - round(oi.unit_price * (oi.quantity - v_req.quantity), 2) = v_req.amount) then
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

-- order_refund_execute v2: al quitar un plato, la devolución es parcial.
create or replace function public.order_refund_execute(p_order public.orders, p_request public.refund_requests)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_reason_max constant int := 200;
  v_movement uuid;
  v_id       uuid;
  -- P6a: al quitar un plato se devuelve lo pedido (parcial); si no, el total.
  v_amount   numeric := case when p_request.kind = 'removal' then p_request.amount else p_order.total end;
  v_kind     text := case when p_request.kind = 'removal' then 'partial' else 'full' end;
begin
  if p_order.payment_method = 'efectivo' and p_request.cash_session_id is not null
     and p_request.cash_session_id is distinct from p_order.cash_session_id then
    insert into public.cash_movements (session_id, kind, amount, reason, created_by,
                                       needs_approval, approved_by, approved_at)
    values (p_request.cash_session_id, 'refund', v_amount,
            left(case when v_kind = 'partial' then 'Devolución parcial del pedido ' else 'Devolución del pedido ' end
                 || upper(left(p_order.id::text, 8)), c_reason_max),
            p_request.requested_by, false, auth.uid(), now())
    returning id into v_movement;
  end if;
  insert into public.order_refunds (tenant_id, order_id, kind, amount, method, cash_session_id,
                                    cash_movement_id, reason_code, note, authorized_by, requested_by)
  values (p_request.tenant_id, p_order.id, v_kind, v_amount, p_order.payment_method::text,
          p_order.cash_session_id, v_movement, p_request.reason_code, p_request.note,
          auth.uid(), p_request.requested_by)
  returning id into v_id;
  return jsonb_build_object('ok', true, 'refund_id', v_id, 'cash_movement', v_movement is not null);
end $$;
revoke all on function public.order_refund_execute(public.orders, public.refund_requests) from public, anon, authenticated;

-- cash_voids v5: lo devuelto en efectivo al quitar un plato cuenta en las
-- alertas de caja de quien lo pidió.
create or replace function public.cash_voids(p_since timestamptz)
returns table (at timestamptz, kind text, order_id uuid, person uuid, total numeric,
               branch_id uuid, cash_session_id uuid, note text)
language sql stable security definer
set search_path = public
as $$
  select e.at,
         case when e.event = 'estado' then 'cancelado'
              when e.event = 'pago' and e.to_payment = 'reembolsada' then 'reembolsado'
              when e.event = 'pago' then 'cobro_revertido'
              when e.event = 'eliminado' then 'eliminado'
              else 'cambio_de_pago' end,
         e.order_id,
         case when e.event = 'pago' and e.to_payment = 'reembolsada'
              then coalesce((select r.requested_by from public.order_refunds r
                              where r.order_id = e.order_id
                              order by r.created_at desc limit 1), e.actor)
              when e.event = 'pago'
              then coalesce((select q.requested_by from public.refund_requests q
                              where q.order_id = e.order_id and q.kind = 'revert' and q.status = 'autorizada'
                              order by q.decided_at desc limit 1), e.actor)
              else e.actor end,
         coalesce(e.total, o.total),
         o.branch_id, coalesce(e.cash_session_id, o.cash_session_id), e.note
    from public.order_events e
    left join public.orders o on o.id = e.order_id
   where e.at >= p_since and e.actor is not null
     and ((e.event = 'estado' and e.to_status = 'cancelada'
           and coalesce(e.payment_method, o.payment_method::text) = 'efectivo'
           and not exists (select 1 from public.order_events r
                            where r.order_id = e.order_id and r.event = 'pago'
                              and r.to_payment = 'reembolsada' and r.at = e.at))
       or (e.event = 'pago' and e.to_payment = 'reembolsada'
           and coalesce(e.payment_method, o.payment_method::text) = 'efectivo')
       or (e.event = 'pago' and e.from_payment = 'pagada' and e.to_payment = 'pendiente'
           and coalesce(e.payment_method, o.payment_method::text) = 'efectivo')
       or (e.event = 'eliminado' and e.payment_method = 'efectivo')
       or (e.event = 'metodo' and e.note like 'efectivo →%'))
  union all
  select m.created_at, 'devolucion_caja', null, m.created_by, m.amount, s.branch_id, m.session_id, m.reason
    from public.cash_movements m join public.cash_sessions s on s.id = m.session_id
   where m.created_at >= p_since and m.kind = 'refund' and m.rejected_at is null
     and not exists (select 1 from public.order_refunds r where r.cash_movement_id = m.id)
  union all
  -- P6a: lo devuelto en efectivo al quitar un plato, a nombre de quien lo
  -- pidió (lo entregó), en el turno del que salió.
  select r.created_at, 'plato_quitado', r.order_id, r.requested_by, r.amount, o.branch_id,
         coalesce(m.session_id, r.cash_session_id), r.note
    from public.order_refunds r
    join public.orders o on o.id = r.order_id
    left join public.cash_movements m on m.id = r.cash_movement_id
   where r.created_at >= p_since and r.kind = 'partial' and r.method = 'efectivo';
$$;
revoke all on function public.cash_voids(timestamptz) from public, anon, authenticated;

-- order_refund_request v3: la tarjeta muestra qué plato se pidió quitar.
create or replace function public.order_refund_request(o public.orders)
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select jsonb_build_object('id', r.id, 'kind', r.kind, 'reason_code', r.reason_code,
           'note', case when public.is_admin() or public.has_permission('payments.refund', x.branch_id)
                        then r.note end,
           'requested_by', nullif(btrim(pr.full_name), ''),
           'requested_at', r.requested_at, 'mine', r.requested_by = auth.uid(),
           -- P6a: qué plato y cuántos (sin montos, como lo demás).
           'item', case when r.kind = 'removal'
                        then jsonb_build_object('name', oi.name, 'quantity', r.quantity) end)
    from public.refund_requests r
    join public.orders x on x.id = r.order_id
    left join public.profiles pr on pr.id = r.requested_by
    left join public.order_items oi on oi.id = r.order_item_id
   where r.order_id = o.id and r.status = 'pendiente'
     and public.order_in_my_tenant(x.id)
     and (public.is_admin() or public.has_permission('orders.view', x.branch_id))
   limit 1;
$$;
revoke all on function public.order_refund_request(public.orders) from public, anon;
grant execute on function public.order_refund_request(public.orders) to authenticated;

-- ---------------------------------------------------------------------
-- 6) Contabilidad: la devolución parcial y F-24
-- ---------------------------------------------------------------------
-- acct_order_target v4:
-- - lo devuelto al quitar un plato baja la venta (los platos de hoy); lo que
--   salió por un movimiento de caja de otro turno salda «valores por
--   devolver»;
-- - F-24: con factura autorizada en producción, la venta y el IVA se quedan
--   (menos sus notas de crédito autorizadas); lo devuelto sin nota es
--   «Cortesías y pérdidas de servicio» a consumidor final, o devolución en
--   ventas con datos mientras la nota no se autoriza.
create or replace function public.acct_order_target(p_order uuid)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_tolerance constant numeric := 0.05;
  v_o      public.orders%rowtype;
  v_inv    public.electronic_invoices%rowtype;
  v_branch uuid;
  v_bname  text;
  v_entity uuid;
  v_date   date;
  v_code   text;
  v_money  text;
  v_reg    uuid;
  v_lines  jsonb := '[]'::jsonb;
  v_warn   jsonb := '[]'::jsonb;
  v_l      record;
  v_ref    record;
  v_sum    numeric := 0;
  v_tax    numeric := 0;
  v_diff   numeric;
  -- P6a: lo devuelto al quitar platos (todo y lo que salió por un movimiento
  -- de caja de otro turno) y, con factura, lo que cubren sus notas de crédito.
  v_refunded  numeric := 0;
  v_mov       numeric := 0;
  v_nc_total  numeric := 0;
  v_uncovered numeric := 0;
  v_full_mov  boolean := false;
  v_loss_key  text;
begin
  select * into v_o from public.orders where id = p_order;
  if not found then
    return null;
  end if;
  v_branch := coalesce(v_o.branch_id, public.default_branch_id());
  select b.legal_entity_id, b.name into v_entity, v_bname from public.branches b where b.id = v_branch;
  v_date := (coalesce(v_o.paid_at, v_o.created_at) at time zone 'America/Guayaquil')::date;
  v_code := upper(left(v_o.id::text, 8));
  select coalesce(sum(r.amount), 0), coalesce(sum(r.amount) filter (where r.cash_movement_id is not null), 0)
    into v_refunded, v_mov
    from public.order_refunds r where r.order_id = p_order and r.kind = 'partial';
  -- F-24: con una factura autorizada en producción, la venta y su IVA se
  -- quedan declarados aunque se devuelva el dinero; lo devuelto sin nota de
  -- crédito es pérdida (consumidor final) o devolución en ventas (con datos,
  -- mientras la nota no se autoriza).
  select * into v_inv from public.electronic_invoices i
   where i.order_id = p_order and i.doc_type = '01' and i.environment = 2 and i.status = 'autorizada'
   order by i.created_at desc limit 1;
  if v_inv.id is not null then
    v_nc_total := coalesce((select sum(n.total) from public.electronic_invoices n
                             where n.modifies_invoice_id = v_inv.id and n.doc_type = '04'
                               and n.environment = 2 and n.status = 'autorizada'), 0);
    v_loss_key := case when v_inv.buyer_id_type = '07' then 'service_losses' else 'sales_returns' end;
  end if;
  if v_o.payment_status = 'pagada' then
    v_money := case when v_o.cash_session_id is not null or v_o.payment_method = 'efectivo' then 'cash_on_hand'
                    when v_o.payment_method = 'transferencia' then 'bank'
                    when v_o.payment_method = 'tarjeta' then 'card_receivables'
                    else 'unidentified_receipts' end;
    v_reg := case when v_money = 'cash_on_hand'
                  then (select s.cash_register_id from public.cash_sessions s where s.id = v_o.cash_session_id) end;
    if v_o.cash_session_id is not null and v_o.payment_method <> 'efectivo' then
      v_warn := v_warn || to_jsonb(format(
        'El pedido %s se cobró en efectivo en un turno y después cambió a %s: la caja lo sigue esperando; si el dinero llegó por otro medio, reclasifica la diferencia del cierre.',
        v_code, v_o.payment_method));
    elsif v_money = 'unidentified_receipts' then
      v_warn := v_warn || to_jsonb(format('El pedido %s está cobrado sin forma de pago: queda en «cobros por identificar».', v_code));
    end if;
    -- Lo que entró: el total de hoy más lo que se devolvió desde otro turno
    -- (ese movimiento salda «valores por devolver»).
    v_lines := v_lines || jsonb_build_object('key', v_money, 'branch_id', v_branch, 'register_id', v_reg,
                                             'amt', v_o.total + v_mov);
    if v_mov > 0 then
      v_lines := v_lines || jsonb_build_object('key', 'customer_refunds_payable', 'branch_id', v_branch, 'amt', -v_mov);
    end if;
    if v_o.status = 'cancelada' then
      v_lines := v_lines || jsonb_build_object('key', 'customer_refunds_payable', 'branch_id', v_branch, 'amt', -v_o.total);
    elsif v_o.order_type = 'reserva' and not public.order_was_delivered(v_o) then
      -- R4 (21-oct): el anticipo de una reserva que todavía no se consume es un
      -- pasivo; no hay venta ni IVA hasta que se entrega y se factura. Al
      -- entregarla, el motor deja la diferencia el día del cambio: el anticipo
      -- pasa a ventas e IVA, con la fecha de la factura. P5: «entregada» es
      -- que alguna vez se entregó; un plato rehecho (vuelve a preparación) no
      -- la regresa a anticipo.
      v_lines := v_lines || jsonb_build_object('key', 'customer_advances', 'branch_id', v_branch, 'amt', -v_o.total);
    else
      -- Con una factura autorizada en producción, sus cifras (los libros = lo
      -- declarado), menos sus notas de crédito autorizadas.
      if v_inv.id is not null then
        for v_l in select l.main_code, l.rate_code, l.tax_base, l.tax_value
                     from public.electronic_invoice_lines l where l.invoice_id = v_inv.id loop
          v_lines := v_lines || jsonb_build_object(
            'key', public.acct_revenue_role(case when v_l.main_code = 'ENVIO' then 'delivery' else 'item' end, v_l.rate_code),
            'branch_id', v_branch, 'amt', -v_l.tax_base);
          v_sum := v_sum + v_l.tax_base;
          v_tax := v_tax + v_l.tax_value;
        end loop;
        for v_l in select l.main_code, l.rate_code, l.tax_base, l.tax_value
                     from public.electronic_invoice_lines l
                     join public.electronic_invoices n on n.id = l.invoice_id
                    where n.modifies_invoice_id = v_inv.id and n.doc_type = '04'
                      and n.environment = 2 and n.status = 'autorizada' loop
          v_lines := v_lines || jsonb_build_object(
            'key', public.acct_revenue_role(case when v_l.main_code = 'ENVIO' then 'delivery' else 'item' end, v_l.rate_code),
            'branch_id', v_branch, 'amt', v_l.tax_base);
          v_sum := v_sum - v_l.tax_base;
          v_tax := v_tax - v_l.tax_value;
        end loop;
        v_uncovered := greatest(v_refunded - v_nc_total, 0);
        if v_uncovered > 0 then
          v_lines := v_lines || jsonb_build_object('key', v_loss_key, 'branch_id', v_branch, 'amt', v_uncovered);
          if v_loss_key = 'sales_returns' then
            v_warn := v_warn || to_jsonb(format(
              'El pedido %s devolvió %s y su nota de crédito no está autorizada: el IVA se ajusta al autorizarla.',
              v_code, v_uncovered));
          end if;
        end if;
        if v_inv.tip > 0 then
          v_warn := v_warn || to_jsonb(format(
            'La factura del pedido %s lleva %s de servicio que no está en el total del pedido: revísalo con el contador.',
            v_code, v_inv.tip));
        end if;
      else
        for v_l in select * from public.order_tax_lines(p_order, v_date) loop
          if v_l.rate is null then
            raise exception 'No hay una tarifa de IVA vigente el % para el pedido %.', to_char(v_date, 'DD/MM/YYYY'), v_code
              using errcode = 'P0001';
          end if;
          v_lines := v_lines || jsonb_build_object('key', public.acct_revenue_role(v_l.kind, v_l.rate_code),
                                                   'branch_id', v_branch, 'amt', -v_l.base);
          v_sum := v_sum + v_l.base;
          v_tax := v_tax + v_l.tax;
        end loop;
      end if;
      if v_tax <> 0 then
        v_lines := v_lines || jsonb_build_object('key', 'vat_payable', 'branch_id', v_branch, 'amt', -v_tax);
      end if;
      -- El centavo: lo cobrado menos la suma de las líneas (docs/22 §3.9).
      v_diff := v_o.total + v_uncovered - v_sum - v_tax;
      if v_diff <> 0 then
        v_lines := v_lines || jsonb_build_object('key', 'rounding_differences', 'branch_id', v_branch, 'amt', -v_diff);
        if abs(v_diff) > c_tolerance then
          v_warn := v_warn || to_jsonb(format('El pedido %s no cuadra con sus platos por %s: revísalo.', v_code, v_diff));
        end if;
      end if;
    end if;
  elsif v_o.payment_status = 'reembolsada' then
    if v_o.payment_method = 'efectivo' then
      select e.cash_session_id, e.at into v_ref from public.order_events e
       where e.order_id = p_order and e.event = 'pago' and e.to_payment = 'reembolsada'
       order by e.at desc limit 1;
      v_full_mov := v_ref.cash_session_id is not null
        and exists (select 1 from public.cash_sessions s
                     where s.id = v_ref.cash_session_id and s.status = 'closed' and s.closed_at <= v_ref.at);
      if v_full_mov or v_mov > 0 then
        v_reg := (select s.cash_register_id from public.cash_sessions s
                   where s.id = coalesce(v_ref.cash_session_id, v_o.cash_session_id));
        v_lines := jsonb_build_array(
          jsonb_build_object('key', 'cash_on_hand', 'branch_id', v_branch, 'register_id', v_reg,
                             'amt', case when v_full_mov then v_o.total else 0 end + v_mov),
          jsonb_build_object('key', 'customer_refunds_payable', 'branch_id', v_branch,
                             'amt', -(case when v_full_mov then v_o.total else 0 end + v_mov)));
      end if;
    end if;
    -- F-24: lo facturado en producción se queda; lo que su nota de crédito
    -- no cubre es pérdida (consumidor final) o devolución en ventas.
    if v_inv.id is not null then
      for v_l in select l.main_code, l.rate_code, sum(l.tax_base * l.sg) as tax_base,
                        sum(l.tax_value * l.sg) as tax_value
                   from (select x.main_code, x.rate_code, x.tax_base, x.tax_value,
                                case when x.invoice_id = v_inv.id then 1 else -1 end as sg
                           from public.electronic_invoice_lines x
                          where x.invoice_id = v_inv.id
                             or x.invoice_id in (select n.id from public.electronic_invoices n
                                                  where n.modifies_invoice_id = v_inv.id and n.doc_type = '04'
                                                    and n.environment = 2 and n.status = 'autorizada')) l
                  group by l.main_code, l.rate_code loop
        continue when v_l.tax_base = 0 and v_l.tax_value = 0;
        v_lines := v_lines || jsonb_build_object(
          'key', public.acct_revenue_role(case when v_l.main_code = 'ENVIO' then 'delivery' else 'item' end, v_l.rate_code),
          'branch_id', v_branch, 'amt', -v_l.tax_base);
        v_sum := v_sum + v_l.tax_base;
        v_tax := v_tax + v_l.tax_value;
      end loop;
      if v_tax <> 0 then
        v_lines := v_lines || jsonb_build_object('key', 'vat_payable', 'branch_id', v_branch, 'amt', -v_tax);
      end if;
      if v_sum + v_tax <> 0 then
        v_lines := v_lines || jsonb_build_object('key', v_loss_key, 'branch_id', v_branch, 'amt', v_sum + v_tax);
        if v_loss_key = 'sales_returns' then
          v_warn := v_warn || to_jsonb(format(
            'El pedido %s se devolvió y su nota de crédito no está autorizada: el IVA se ajusta al autorizarla.', v_code));
        end if;
      end if;
    end if;
  end if;
  return jsonb_build_object('entity', v_entity, 'branch', v_branch, 'family', 'sales', 'group', 'sales:' || v_branch,
    'memo', 'Ventas cobradas y cambios del {date} · ' || coalesce(v_bname, ''), 'date', v_date,
    'change_date', (select (max(e.at) at time zone 'America/Guayaquil')::date from public.order_events e
                     where e.order_id = p_order),
    'lines', v_lines,
    'state', jsonb_build_object('code', v_code, 'total', v_o.total, 'method', v_o.payment_method,
                                'payment_status', v_o.payment_status, 'status', v_o.status,
                                'paid_at', v_o.paid_at, 'warnings', v_warn));
end $$;
revoke all on function public.acct_order_target(uuid) from public, anon, authenticated;
