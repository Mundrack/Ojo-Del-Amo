-- =====================================================================
-- P4c · Los botones del pedido, revertir en dos pasos y «nada se borra»
-- =====================================================================
-- El dueño (20-oct, noche): «integra todo». Se aplican las
-- recomendaciones de docs/dueno/negocio/flujo-del-pedido-y-botones.md §6 y
-- §7, y la decisión abierta F-30 de docs/41:
--   1) «Deshacer cancelación» solo los primeros 30 minutos (antes,
--      «Reactivar» sin límite). Después, un pedido nuevo.
--   2) R6 · los pedidos no se borran por la API, tampoco el dueño (se quita
--      «Eliminar»). La limpieza de datos de prueba va con service_role o
--      SQL, y deja su evento «eliminado».
--   3) F-30 · revertir un cobro también va en dos pasos: la caja lo pide
--      (request_revert) y otra persona lo autoriza (decide_refund, tipo
--      «revert»). revert_payment queda como aviso.
--   4) Las alertas de caja cuentan el cobro revertido en efectivo, a nombre
--      de quien lo pidió (cash_voids v4).
--   5) order_can_undo(orders): la tarjeta sabe si ofrece «Deshacer».
-- Idempotente: se puede correr dos veces.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) orders_action_guard v4 · deshacer una cancelación, 30 minutos
-- ---------------------------------------------------------------------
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

-- ---------------------------------------------------------------------
-- 2) R6 · los pedidos no se borran por la API (tampoco el dueño)
-- ---------------------------------------------------------------------
drop policy if exists "orders_delete_admin" on public.orders;
revoke delete on public.orders from anon, authenticated;
comment on table public.orders is
  'Pedidos. Desde P4c (R6 del dueño) no se borran por la API: se cancelan o se anulan con su motivo. La limpieza de datos de prueba va con service_role o SQL y deja el evento «eliminado».';

-- ---------------------------------------------------------------------
-- 3) refund_requests · el tipo «revert» (revertir un cobro, F-30)
-- ---------------------------------------------------------------------
alter table public.refund_requests drop constraint if exists refund_requests_kind_check;
alter table public.refund_requests
  add constraint refund_requests_kind_check check (kind in ('cancel', 'void', 'revert'));

-- La pausa del pedido es para devolver (cancel/void): revertir un cobro es
-- corregir el registro y la cocina sigue.
create or replace function public.orders_refund_hold()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  if new.status is distinct from old.status and new.status <> 'cancelada'
     and exists (select 1 from public.refund_requests r
                  where r.order_id = old.id and r.status = 'pendiente' and r.kind in ('cancel', 'void')) then
    raise exception 'Hay una devolución pedida para este pedido: espera a que un gerente la autorice o la rechace.';
  end if;
  return new;
end $$;
revoke all on function public.orders_refund_hold() from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 4) request_revert · paso 1 de revertir un cobro
-- ---------------------------------------------------------------------
-- p = {order_id, reason_code, note}. Como request_refund: quien pide es la
-- sesión de la caja. Un pedido con factura no se revierte (se cancela con
-- su devolución).
create or replace function public.request_revert(p jsonb)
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
  v_number   text;
  v_req      uuid;
begin
  if auth.uid() is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Inicia sesión.');
  end if;
  if not exists (select 1 from public.profiles where id = auth.uid() and role in ('admin', 'personal')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el personal del local revierte cobros.');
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
  if not public.is_admin()
     and not public.has_permission('payments.confirm', v_order.branch_id)
     and not public.has_permission('payments.refund', v_order.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Pide revertir un cobro quien cobra en esta sucursal, o el dueño.');
  end if;
  if not public.order_reason_ok('revert', v_code, v_note) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige el motivo de la lista; con «Otro motivo», escribe una nota de 3 a 300 caracteres.');
  end if;
  if v_order.payment_status <> 'pagada' or v_order.status = 'cancelada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Este pedido no está cobrado: no hay cobro que revertir.');
  end if;
  select i.establishment_code || '-' || i.emission_point_code || '-' || lpad(i.sequential::text, 9, '0')
    into v_number
    from public.electronic_invoices i where i.order_id = v_id and i.doc_type = '01';
  if v_number is not null then
    return jsonb_build_object('ok', false, 'error', 'has_invoice', 'number', v_number,
      'message', 'Este pedido ya tiene la factura ' || v_number
                 || ': el cobro ya no se revierte. Para devolver el dinero, cancela el pedido.');
  end if;
  if exists (select 1 from public.refund_requests r where r.order_id = v_id and r.status = 'pendiente') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ya hay una solicitud pendiente para este pedido: la autoriza o la rechaza un gerente.');
  end if;
  insert into public.refund_requests (tenant_id, branch_id, order_id, kind, amount, method, reason_code,
                                      note, cash_session_id, requested_by)
  values (coalesce((select b.tenant_id from public.branches b where b.id = v_order.branch_id),
                   public.current_tenant_id()),
          v_order.branch_id, v_id, 'revert', greatest(v_order.total, 0.01), v_order.payment_method::text,
          v_code, left(v_note, c_note_max), null, auth.uid())
  returning id into v_req;
  update public.orders set status = status where id = v_id;
  perform public.log_audit('orders.revert_requested', 'order', v_id::text,
    jsonb_build_object('request_id', v_req, 'reason_code', v_code, 'reason', v_note,
                       'total', v_order.total, 'payment_method', v_order.payment_method));
  return jsonb_build_object('ok', true, 'request_id', v_req, 'kind', 'revert');
end $$;
revoke all on function public.request_revert(jsonb) from public, anon;
grant execute on function public.request_revert(jsonb) to authenticated;
comment on function public.request_revert(jsonb) is
  'P4c (F-30): la caja pide con su sesión revertir el cobro de un pedido sin factura; lo autoriza otra persona con decide_refund (tipo revert).';

-- ---------------------------------------------------------------------
-- 5) decide_refund v3 · también decide revertir un cobro (tipo «revert»)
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
          or (v_req.kind = 'void' and not public.has_permission('orders.adjust', v_order.branch_id)) then
      return jsonb_build_object('ok', false, 'error', 'forbidden',
        'message', 'Lo autoriza el dueño o quien tiene «Revertir cobros y devolver dinero» (y, si la cocina empezó, «Anular, corregir y dar cortesías»).');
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
    when v_req.kind <> 'revert' and v_order.total <> v_req.amount then
      'El total del pedido cambió desde que se pidió la devolución: pídela de nuevo.'
    when v_order.payment_method::text is distinct from v_req.method then
      'La forma de pago cambió desde que se pidió: pídelo de nuevo.'
    when v_req.kind = 'revert' and public.order_has_invoice(v_order.id) then
      'El pedido ya tiene factura: el cobro ya no se revierte. Para devolver el dinero, cancela el pedido.'
    when v_req.kind = 'cancel' and public.order_kitchen_started(v_order) then
      'La cocina empezó mientras se pedía la devolución: ya no se devuelve. Si la falla es del restaurante, pídela de nuevo con ese motivo.'
    when v_req.kind <> 'revert' and public.order_was_delivered(v_order) then
      'El pedido ya se entregó: no se devuelve desde aquí.'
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
comment on function public.decide_refund(jsonb) is
  'P4b/P4c (R3, F-30): un gerente autoriza (con su contraseña y payments.refund; si la cocina empezó, también orders.adjust) o rechaza con motivo lo pedido: una devolución (cancel o void) o revertir un cobro (revert). Quien pidió puede retirarlo, nunca autorizarlo (salvo el dueño). Si ya no vale, queda vencido.';

-- ---------------------------------------------------------------------
-- 6) revert_payment v3 · ya no revierte de un paso (queda como aviso)
-- ---------------------------------------------------------------------
create or replace function public.revert_payment(p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  return jsonb_build_object('ok', false, 'error', 'revert_request_required',
    'message', 'Revertir un cobro va en dos pasos: la caja lo pide y un gerente lo autoriza.');
end $$;
revoke all on function public.revert_payment(jsonb) from public, anon;
grant execute on function public.revert_payment(jsonb) to authenticated;
comment on function public.revert_payment(jsonb) is
  'P4c (F-30): ya no revierte; responde revert_request_required. Revertir un cobro va por request_revert y decide_refund.';

-- ---------------------------------------------------------------------
-- 7) cash_voids v4 · el cobro revertido en efectivo, a nombre de quien
--    lo pidió
-- ---------------------------------------------------------------------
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
     and not exists (select 1 from public.order_refunds r where r.cash_movement_id = m.id);
$$;
revoke all on function public.cash_voids(timestamptz) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 8) order_can_undo(orders) · ¿la tarjeta ofrece «Deshacer cancelación»?
-- ---------------------------------------------------------------------
-- La misma regla que orders_action_guard v4: cancelado (no anulado ni
-- devuelto) hace menos de 30 minutos.
create or replace function public.order_can_undo(o public.orders)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select o.status = 'cancelada' and o.cancel_kind is distinct from 'void'
     and o.payment_status is distinct from 'reembolsada'
     and o.state_changed_at >= now() - interval '30 minutes'
     and exists (select 1 from public.profiles me where me.id = auth.uid() and me.role in ('admin', 'personal'));
$$;
revoke all on function public.order_can_undo(public.orders) from public, anon;
grant execute on function public.order_can_undo(public.orders) to authenticated;
comment on function public.order_can_undo(public.orders) is
  'P4c: si un pedido cancelado todavía se puede reactivar (los primeros 30 minutos; ni anulado ni devuelto), para la tarjeta; solo al personal.';
