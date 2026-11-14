-- =====================================================================
-- Revisión adversaria de P4b (20-oct, noche) · la devolución en dos pasos
-- =====================================================================
-- Un revisor atacó P4b (migración 20261016047000) con personal de permisos
-- acotados. No halló nada grave en lo nuevo; sí 3 fallas medias y varias
-- bajas, casi todas en rutas laterales (F-29 a F-41 de docs/41):
--   M1. La caja registraba a mano una «devolución» de efectivo sin los dos
--       pasos → register_cash_movement v2 ya no acepta «refund».
--   M3. La alerta de anulaciones caía en quien autoriza (o en nadie, si era
--       el dueño) → cash_voids v3 la pone a nombre de quien pidió, y
--       decide_refund revisa su alerta.
--   M2 (lo mínimo; lo de fondo lo decide el dueño). «Revertir pago» con
--       una devolución pedida → revert_payment v2 lo rechaza.
--   B1. Si el total o la forma de pago cambian mientras se decide, la
--       devolución vence.
--   B3. La pausa no llegaba a las otras pantallas → pedir, rechazar y vencer
--       tocan el pedido (Realtime).
--   B4/B6. La marca de la tarjeta solo para quien ve el pedido, y la nota
--       para quien decide.
--   B5. Quien pidió puede retirar su solicitud (no autorizarla).
--   B8. Un negocio no toca los pedidos de otro (current_tenant_id).
-- Idempotente: se puede correr dos veces.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 0) order_in_my_tenant · interna: el pedido es del negocio de quien llama
-- ---------------------------------------------------------------------
-- Mismo criterio que add_billing_to_order: la sucursal del pedido (o, sin
-- sucursal, el negocio de la sesión).
create or replace function public.order_in_my_tenant(p_order_id uuid)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select exists (select 1 from public.orders o left join public.branches b on b.id = o.branch_id
                  where o.id = p_order_id
                    and coalesce(b.tenant_id, public.current_tenant_id()) = public.current_tenant_id());
$$;
revoke all on function public.order_in_my_tenant(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 1) register_cash_movement v2 · sin «refund» a mano (M1)
-- ---------------------------------------------------------------------
create or replace function public.register_cash_movement(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_kind    text := p->>'kind';
  v_amount  numeric := public.try_numeric(p->>'amount');
  v_reason  text := btrim(coalesce(p->>'reason', ''));
  v_session public.cash_sessions%rowtype;
  v_needs   boolean;
  v_id      uuid;
begin
  select * into v_session from public.cash_sessions where opened_by = auth.uid() and status = 'open';
  if not found then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'No tienes un turno abierto.');
  end if;
  if not public.has_permission('cash.operate', v_session.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Ya no tienes permiso de caja en esta sucursal.');
  end if;
  -- P4b (R3): una devolución solo nace de un pedido, en dos pasos.
  if v_kind = 'refund' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Una devolución sale de un pedido: «Cancelar» en el pedido, en dos pasos (la caja pide y un gerente autoriza).');
  end if;
  if v_kind not in ('in', 'out', 'withdrawal') or v_amount is null
     or v_amount <= 0 or v_amount > 100000 or char_length(v_reason) not between 3 and 200 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige el tipo, escribe un monto mayor que cero y el motivo.');
  end if;
  v_needs := round(v_amount, 2) > public.cash_setting('cash_approval_threshold', 50);
  insert into public.cash_movements (session_id, kind, amount, reason, created_by, needs_approval)
  values (v_session.id, v_kind, round(v_amount, 2), v_reason, auth.uid(), v_needs)
  returning id into v_id;
  perform public.log_audit('cash.movement_registered', 'cash_movement', v_id::text,
    jsonb_build_object('kind', v_kind, 'amount', round(v_amount, 2), 'needs_approval', v_needs));
  return jsonb_build_object('ok', true, 'id', v_id, 'needs_approval', v_needs);
end $$;
revoke all on function public.register_cash_movement(jsonb) from public, anon;
grant execute on function public.register_cash_movement(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 2) cash_voids v3 · la devolución, a nombre de quien la pidió (M3)
-- ---------------------------------------------------------------------
-- Con los dos pasos, quien autoriza no es quien entrega el dinero: la
-- alerta de anulaciones mira a quien pidió (order_refunds.requested_by).
create or replace function public.cash_voids(p_since timestamptz)
returns table (at timestamptz, kind text, order_id uuid, person uuid, total numeric,
               branch_id uuid, cash_session_id uuid, note text)
language sql stable security definer
set search_path = public
as $$
  select e.at,
         case when e.event = 'estado' then 'cancelado'
              when e.event = 'pago' then 'reembolsado'
              when e.event = 'eliminado' then 'eliminado'
              else 'cambio_de_pago' end,
         e.order_id,
         case when e.event = 'pago'
              then coalesce((select r.requested_by from public.order_refunds r
                              where r.order_id = e.order_id
                              order by r.created_at desc limit 1), e.actor)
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
-- 3) request_refund v2 · el pedido del propio negocio (B8) y el toque (B3)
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
    -- R1: con la cocina empezada, solo si la falla es del restaurante o el
    -- pedido está duplicado.
    v_kind := 'void';
    if v_code is null or v_code not in ('restaurant_error', 'duplicate') then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'El cliente ya pagó y la cocina empezó: no se devuelve el dinero (regla del negocio). Solo se devuelve si la falla es del restaurante o el pedido está duplicado.');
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
revoke all on function public.request_refund(jsonb) from public, anon;
grant execute on function public.request_refund(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 4) decide_refund v2
-- ---------------------------------------------------------------------
-- Cambios: el pedido del propio negocio (B8); quien pidió puede retirar su
-- solicitud, nunca autorizarla (B5); vence si el total o la forma de pago
-- cambiaron (B1); la alerta de anulaciones mira a quien pidió (M3); y pedir,
-- rechazar o vencer tocan el pedido para Realtime (B3).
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
          'message', 'Quien pidió la devolución no la autoriza: la autoriza otra persona con «Revertir cobros y devolver dinero», o el dueño.');
      end if;
    elsif not public.has_permission('payments.refund', v_order.branch_id)
          or (v_req.kind = 'void' and not public.has_permission('orders.adjust', v_order.branch_id)) then
      return jsonb_build_object('ok', false, 'error', 'forbidden',
        'message', 'Autoriza la devolución el dueño o quien tiene «Revertir cobros y devolver dinero» (y, si la cocina empezó, «Anular, corregir y dar cortesías»).');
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
      jsonb_build_object('request_id', v_id, 'requested_by', v_req.requested_by, 'reason', v_note));
    return jsonb_build_object('ok', true, 'approved', false, 'order_id', v_order.id);
  end if;

  -- ¿Sigue valiendo lo que se pidió?
  v_problem := case
    when v_order.status = 'cancelada' then 'El pedido ya está cancelado.'
    when v_order.payment_status <> 'pagada' then 'El pedido ya no está cobrado.'
    when v_order.total <> v_req.amount then
      'El total del pedido cambió desde que se pidió la devolución: pídela de nuevo.'
    when v_order.payment_method::text is distinct from v_req.method then
      'La forma de pago cambió desde que se pidió la devolución: pídela de nuevo.'
    when v_req.kind = 'cancel' and public.order_kitchen_started(v_order) then
      'La cocina empezó mientras se pedía la devolución: ya no se devuelve. Si la falla es del restaurante, pídela de nuevo con ese motivo.'
    when public.order_was_delivered(v_order) then 'El pedido ya se entregó: no se devuelve desde aquí.'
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
  'P4b (R3): un gerente autoriza (con su contraseña y payments.refund; si la cocina empezó, también orders.adjust) o rechaza con motivo la devolución pedida; quien pidió puede retirarla, nunca autorizarla (salvo el dueño). Autorizada: cancela o anula el pedido con la devolución completa; si ya no vale (cambió el total, la forma de pago, el turno o la cocina), queda vencida.';

-- ---------------------------------------------------------------------
-- 5) order_refund_request v2 · solo quien ve el pedido (B4); la nota, a
--    quien decide (B6)
-- ---------------------------------------------------------------------
create or replace function public.order_refund_request(o public.orders)
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select jsonb_build_object('id', r.id, 'kind', r.kind, 'reason_code', r.reason_code,
           'note', case when public.is_admin() or public.has_permission('payments.refund', x.branch_id)
                        then r.note end,
           'requested_by', nullif(btrim(pr.full_name), ''),
           'requested_at', r.requested_at, 'mine', r.requested_by = auth.uid())
    from public.refund_requests r
    join public.orders x on x.id = r.order_id
    left join public.profiles pr on pr.id = r.requested_by
   where r.order_id = o.id and r.status = 'pendiente'
     and public.order_in_my_tenant(x.id)
     and (public.is_admin() or public.has_permission('orders.view', x.branch_id))
   limit 1;
$$;
revoke all on function public.order_refund_request(public.orders) from public, anon;
grant execute on function public.order_refund_request(public.orders) to authenticated;

-- ---------------------------------------------------------------------
-- 6) revert_payment v2 · no con una devolución pedida (M2, lo mínimo; B2)
-- ---------------------------------------------------------------------
create or replace function public.revert_payment(p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  c_note_max  constant int := 300;
  v_order     public.orders%rowtype;
  v_id        uuid;
  v_code      text;
  v_note      text;
  v_requester uuid;
  v_number    text;
  v_rows      int;
begin
  if auth.uid() is null or not (public.is_admin() or public.has_permission('payments.refund')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Revertir un cobro lo autoriza el dueño o quien tiene el permiso «Revertir cobros y devolver dinero».');
  end if;
  if not public.recent_password_auth() then
    return public.password_reauth_required();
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
  if not public.order_reason_ok('revert', v_code, v_note) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige el motivo de la lista; con «Otro motivo», escribe una nota de 3 a 300 caracteres.');
  end if;
  select * into v_order from public.orders where id = v_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  if not public.is_admin() and not public.has_permission('payments.refund', v_order.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para revertir cobros en esta sucursal.');
  end if;
  select i.establishment_code || '-' || i.emission_point_code || '-' || lpad(i.sequential::text, 9, '0')
    into v_number
    from public.electronic_invoices i where i.order_id = v_id and i.doc_type = '01';
  if v_number is not null then
    return jsonb_build_object('ok', false, 'error', 'has_invoice', 'number', v_number,
      'message', 'Este pedido ya tiene la factura ' || v_number
                 || ': el cobro ya no se revierte. Para devolver el dinero, cancela el pedido.');
  end if;
  if v_order.payment_status <> 'pagada' or v_order.status = 'cancelada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Este pedido no está cobrado: no hay cobro que revertir.');
  end if;
  -- P4b: con una devolución pedida, primero se decide la devolución.
  if exists (select 1 from public.refund_requests r where r.order_id = v_id and r.status = 'pendiente') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Hay una devolución pedida para este pedido: que un gerente la autorice o la rechace primero.');
  end if;
  v_requester := public.try_uuid(p->>'requested_by');
  if v_requester is not null and not exists (
       select 1 from public.profiles where id = v_requester and role in ('admin', 'personal')) then
    v_requester := null;
  end if;

  -- El motivo llega al evento por log_order_event v4 (solo las RPC lo ponen).
  perform set_config('ojo.order_reason', v_code, true);
  perform set_config('ojo.order_reason_note', coalesce(left(v_note, c_note_max), ''), true);
  update public.orders set payment_status = 'pendiente'
   where id = v_id and payment_status = 'pagada';
  get diagnostics v_rows = row_count;
  perform set_config('ojo.order_reason', '', true);
  perform set_config('ojo.order_reason_note', '', true);
  if v_rows <> 1 then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Este pedido no está cobrado: no hay cobro que revertir.');
  end if;
  perform public.log_audit('orders.payment_reverted', 'order', v_id::text,
    jsonb_build_object('reason_code', v_code, 'reason', v_note, 'requested_by', v_requester,
                       'total', v_order.total, 'payment_method', v_order.payment_method));
  return jsonb_build_object('ok', true, 'order_id', v_id);
end $$;
revoke all on function public.revert_payment(jsonb) from public, anon;
grant execute on function public.revert_payment(jsonb) to authenticated;
