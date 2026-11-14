-- =====================================================================
-- P4b · Devolución en dos pasos (reglas R1, R2 y R3 del dueño, 20-oct)
-- =====================================================================
-- El dueño decidió (docs/39 §6):
--   R1. Pagado y la cocina ya empezó: no se devuelve el dinero si el
--       cliente se arrepiente («ya se usa»). Solo si la falla es del
--       restaurante o el pedido está duplicado (pendiente de la
--       investigación de la ley del consumidor).
--   R2. Pagado y la cocina no empezó: sí se devuelve.
--   R3. Toda devolución va en dos pasos, siempre con un responsable
--       directo: la caja la pide (con su sesión y su turno) y un gerente
--       la autoriza (con su contraseña). Nadie autoriza lo que pidió,
--       salvo el dueño.
--
-- Cierra F-09 (quién pedía la devolución lo mandaba el navegador) y F-16c
-- (cancelar o anular no bloqueaban el turno frente a un cierre de caja)
-- de docs/41.
--
-- Qué cambia:
--   1) refund_requests: cada devolución pedida, con quién la pidió, de qué
--      turno sale el efectivo y quién la decidió.
--   2) order_kitchen_started, order_was_delivered, order_void_waste y
--      order_refund_execute: internas compartidas, para no repetir la regla.
--   3) request_refund (la caja) y decide_refund (el gerente).
--   4) cancel_order v3 y void_order v3: un pedido cobrado ya no se cancela
--      ni se anula de un paso; responden refund_request_required (o la
--      regla R1).
--   5) orders_refund_hold: mientras hay una devolución pedida, el pedido no
--      cambia de estado (salvo a «cancelada» por la decisión).
--   6) order_refund_request(orders): la marca «devolución pedida» para la
--      tarjeta del pedido.
--   7) cash_close v2: bloquea el turno antes de calcular lo esperado.
--   8) Se borran order_refund_record y order_requester (los reemplazan).
-- Idempotente: se puede correr dos veces.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) refund_requests
-- ---------------------------------------------------------------------
create table if not exists public.refund_requests (
  id              uuid primary key default gen_random_uuid(),
  tenant_id       uuid not null default public.current_tenant_id()
                  references public.tenants(id) on delete cascade,
  branch_id       uuid references public.branches(id) on delete set null,
  order_id        uuid not null references public.orders(id) on delete cascade,
  -- cancel: la cocina no empezó (R2); void: empezó y la falla es nuestra (R1).
  kind            text not null check (kind in ('cancel', 'void')),
  amount          numeric(12, 2) not null check (amount > 0),
  method          text not null check (method in ('efectivo', 'transferencia', 'tarjeta', 'pendiente')),
  reason_code     text not null,
  note            text check (note is null or char_length(note) <= 300),
  -- En efectivo, el turno del que sale el dinero: el del cobro si sigue
  -- abierto o, si ya cerró, el turno abierto de quien pide.
  cash_session_id uuid references public.cash_sessions(id) on delete set null,
  requested_by    uuid not null,
  requested_at    timestamptz not null default now(),
  status          text not null default 'pendiente'
                  check (status in ('pendiente', 'autorizada', 'rechazada', 'vencida')),
  decided_by      uuid,
  decided_at      timestamptz,
  decision_note   text check (decision_note is null or char_length(decision_note) <= 300),
  refund_id       uuid references public.order_refunds(id) on delete set null,
  constraint refund_requests_decided check ((status = 'pendiente') = (decided_at is null))
);
create unique index if not exists refund_requests_one_pending_idx
  on public.refund_requests (order_id) where status = 'pendiente';
create index if not exists refund_requests_tenant_idx on public.refund_requests (tenant_id, requested_at desc);
alter table public.refund_requests enable row level security;
revoke all on public.refund_requests from anon;
revoke insert, update, delete, truncate on public.refund_requests from authenticated;
drop policy if exists refund_requests_viewer_select on public.refund_requests;
create policy refund_requests_viewer_select on public.refund_requests
  for select to authenticated
  using ((select public.is_admin())
         or (tenant_id = (select public.current_tenant_id())
             and (requested_by = (select auth.uid())
                  or (select public.has_permission('payments.refund', branch_id))
                  or (select public.has_tenant_permission('finance.view')))));
comment on table public.refund_requests is
  'P4b (R3): cada devolución pedida por la caja y decidida por un gerente. Solo la escriben request_refund y decide_refund.';

-- ---------------------------------------------------------------------
-- 2) Internas compartidas
-- ---------------------------------------------------------------------
-- ¿La cocina empezó alguna vez? Un estado no prueba el pasado (F-06): se
-- mira también el historial.
create or replace function public.order_kitchen_started(p_order public.orders)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select p_order.status <> 'nueva'
      or exists (select 1 from public.order_events e
                  where e.order_id = p_order.id and e.event in ('creado', 'estado')
                    and e.to_status in ('preparando', 'motorizado', 'retirada', 'entregado'));
$$;
revoke all on function public.order_kitchen_started(public.orders) from public, anon, authenticated;

-- ¿Se entregó alguna vez?
create or replace function public.order_was_delivered(p_order public.orders)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select p_order.status = 'entregado'
      or exists (select 1 from public.order_events e
                  where e.order_id = p_order.id and e.event in ('creado', 'estado')
                    and e.to_status = 'entregado');
$$;
revoke all on function public.order_was_delivered(public.orders) from public, anon, authenticated;

-- Lo que la cocina ya usó es merma: vuelve como devolución (al promedio
-- vigente, revisión de P4) y sale como merma, insumo por insumo. El saldo
-- no cambia y el movimiento queda. Quien llama fija stock_restored_at en el
-- mismo UPDATE del pedido, así order_status_guard no devuelve nada.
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

-- La devolución autorizada: su fila en order_refunds y, en efectivo, si el
-- dinero sale de otro turno que el del cobro (el del cobro ya cerró), el
-- movimiento «refund» en el turno de quien pidió: a su nombre, porque lo
-- entrega, y aprobado por quien autoriza. Con el turno del cobro abierto no
-- hace falta: lo esperado baja solo cuando el pedido queda «reembolsada».
create or replace function public.order_refund_execute(p_order public.orders, p_request public.refund_requests)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_reason_max constant int := 200;
  v_movement uuid;
  v_id       uuid;
begin
  if p_order.payment_method = 'efectivo' and p_request.cash_session_id is not null
     and p_request.cash_session_id is distinct from p_order.cash_session_id then
    insert into public.cash_movements (session_id, kind, amount, reason, created_by,
                                       needs_approval, approved_by, approved_at)
    values (p_request.cash_session_id, 'refund', p_order.total,
            left('Devolución del pedido ' || upper(left(p_order.id::text, 8)), c_reason_max),
            p_request.requested_by, false, auth.uid(), now())
    returning id into v_movement;
  end if;
  insert into public.order_refunds (tenant_id, order_id, kind, amount, method, cash_session_id,
                                    cash_movement_id, reason_code, note, authorized_by, requested_by)
  values (p_request.tenant_id, p_order.id, 'full', p_order.total, p_order.payment_method::text,
          p_order.cash_session_id, v_movement, p_request.reason_code, p_request.note,
          auth.uid(), p_request.requested_by)
  returning id into v_id;
  return jsonb_build_object('ok', true, 'refund_id', v_id, 'cash_movement', v_movement is not null);
end $$;
revoke all on function public.order_refund_execute(public.orders, public.refund_requests)
  from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 3a) request_refund · paso 1: la caja pide la devolución
-- ---------------------------------------------------------------------
-- p = {order_id, reason_code, note}. Quien pide es auth.uid(), la sesión del
-- panel de la caja: nunca un dato del navegador (F-09). Sin contraseña: lo
-- que mueve el dinero es la autorización del paso 2, que sí la pide.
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
  if v_id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta el pedido.');
  end if;
  select * into v_order from public.orders where id = v_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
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
  perform public.log_audit('orders.refund_requested', 'order', v_id::text,
    jsonb_build_object('request_id', v_req, 'kind', v_kind, 'reason_code', v_code, 'reason', v_note,
                       'total', v_order.total, 'payment_method', v_order.payment_method));
  return jsonb_build_object('ok', true, 'request_id', v_req, 'kind', v_kind);
end $$;
revoke all on function public.request_refund(jsonb) from public, anon;
grant execute on function public.request_refund(jsonb) to authenticated;
comment on function public.request_refund(jsonb) is
  'P4b (R2, R3): la caja pide la devolución de un pedido cobrado (antes de la cocina, o después si la falla es del restaurante o está duplicado, R1). Quien pide es la sesión; el pedido queda en pausa hasta que un gerente decide (decide_refund).';

-- ---------------------------------------------------------------------
-- 3b) decide_refund · paso 2: el gerente autoriza o rechaza
-- ---------------------------------------------------------------------
-- p = {request_id, approve, note}. Va con el cliente de QUIEN AUTORIZA
-- (withAuthorizer): su contraseña de ahora y su permiso, también el dueño.
-- Nadie decide lo que pidió, salvo el dueño. Si la devolución ya no vale
-- (la cocina empezó, cerró el turno del efectivo), queda «vencida» con el
-- porqué y responde invalid_state.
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
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa devolución no existe.');
  end if;
  if v_req.status <> 'pendiente' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Esa devolución ya se resolvió.');
  end if;
  select * into v_order from public.orders where id = v_req.order_id for update;
  if not public.is_admin()
     and (not public.has_permission('payments.refund', v_order.branch_id)
          or (v_req.kind = 'void' and not public.has_permission('orders.adjust', v_order.branch_id))) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Autoriza la devolución el dueño o quien tiene «Revertir cobros y devolver dinero» (y, si la cocina empezó, «Anular, corregir y dar cortesías»).');
  end if;
  if not public.is_admin() and v_req.requested_by = auth.uid() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Quien pidió la devolución no la autoriza: la autoriza otra persona con «Revertir cobros y devolver dinero», o el dueño.');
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
    perform public.log_audit('orders.refund_rejected', 'order', v_order.id::text,
      jsonb_build_object('request_id', v_id, 'requested_by', v_req.requested_by, 'reason', v_note));
    return jsonb_build_object('ok', true, 'approved', false, 'order_id', v_order.id);
  end if;

  -- ¿Sigue valiendo lo que se pidió?
  v_problem := case
    when v_order.status = 'cancelada' then 'El pedido ya está cancelado.'
    when v_order.payment_status <> 'pagada' then 'El pedido ya no está cobrado.'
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
  'P4b (R3): un gerente autoriza (con su contraseña y payments.refund; si la cocina empezó, también orders.adjust) o rechaza con motivo la devolución pedida. Nadie decide lo que pidió, salvo el dueño. Autorizada: cancela o anula el pedido con la devolución completa; si ya no vale, queda vencida.';

-- ---------------------------------------------------------------------
-- 4a) cancel_order v3 · sin cobro (o en 0); lo cobrado va en dos pasos
-- ---------------------------------------------------------------------
create or replace function public.cancel_order(p jsonb)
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
begin
  if auth.uid() is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Inicia sesión.');
  end if;
  if not exists (select 1 from public.profiles where id = auth.uid() and role in ('admin', 'personal')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el personal del local cancela pedidos.');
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
  if not public.order_reason_ok('cancel', v_code, v_note) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige el motivo de la lista; con «Otro motivo», escribe una nota de 3 a 300 caracteres.');
  end if;
  select * into v_order from public.orders where id = v_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  if v_order.status = 'cancelada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese pedido ya está cancelado.');
  end if;
  if public.order_kitchen_started(v_order) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La cocina ya empezó: usa «Anular con autorización».');
  end if;
  v_paid := v_order.payment_status = 'pagada';
  -- R3: lo cobrado se devuelve en dos pasos (request_refund y decide_refund).
  if v_paid and v_order.total > 0 then
    return jsonb_build_object('ok', false, 'error', 'refund_request_required',
      'message', 'Este pedido está cobrado: la caja pide la devolución y la autoriza un gerente.');
  end if;
  if not public.is_admin()
     and not public.has_permission(case when v_paid then 'payments.refund' else 'orders.update_status' end,
                                   v_order.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Cancelar lo autoriza quien cambia el estado de los pedidos en esta sucursal, o el dueño.');
  end if;
  -- Todos dejan rastro con su contraseña, también el dueño (R35, respuesta 3).
  if not public.recent_password_auth() then
    return public.password_reauth_required();
  end if;

  perform set_config('ojo.order_reason', v_code, true);
  perform set_config('ojo.order_reason_note', coalesce(left(v_note, c_note_max), ''), true);
  update public.orders
     set status = 'cancelada', cancel_kind = 'cancel', cancel_reason_code = v_code, cancelled_by = auth.uid()
   where id = v_id;
  perform set_config('ojo.order_reason', '', true);
  perform set_config('ojo.order_reason_note', '', true);
  perform public.log_audit('orders.cancelled', 'order', v_id::text,
    jsonb_build_object('reason_code', v_code, 'reason', v_note, 'refund', false,
                       'total', v_order.total, 'payment_method', v_order.payment_method));
  return jsonb_build_object('ok', true, 'order_id', v_id, 'refunded', false, 'cash_movement', false);
end $$;
revoke all on function public.cancel_order(jsonb) from public, anon;
grant execute on function public.cancel_order(jsonb) to authenticated;
comment on function public.cancel_order(jsonb) is
  '3.5 (P4, R35; P4b): cancela un pedido sin cobrar que la cocina no empezó, con un motivo de la lista y la contraseña de quien autoriza (todos, también el dueño). El stock vuelve. Un pedido cobrado responde refund_request_required: va por request_refund y decide_refund (R3).';

-- ---------------------------------------------------------------------
-- 4b) void_order v3 · sin cobro (o en 0); lo cobrado, R1 o dos pasos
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
  select * into v_order from public.orders where id = v_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  v_paid := v_order.payment_status = 'pagada';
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
    -- R1: con la cocina empezada no se devuelve, salvo falla nuestra o
    -- pedido duplicado; eso va en dos pasos (R3).
    if v_code in ('restaurant_error', 'duplicate') then
      return jsonb_build_object('ok', false, 'error', 'refund_request_required',
        'message', 'Este pedido está cobrado: la caja pide la devolución y la autoriza un gerente.');
    end if;
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'El cliente ya pagó y la cocina empezó: no se devuelve el dinero (regla del negocio). Solo se devuelve si la falla es del restaurante o el pedido está duplicado.');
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
revoke all on function public.void_order(jsonb) from public, anon;
grant execute on function public.void_order(jsonb) to authenticated;
comment on function public.void_order(jsonb) is
  '3.5 (P4, R35; P4b): anula un pedido sin cobrar desde la preparación con un motivo de la lista, orders.adjust y la contraseña de quien autoriza; lo usado va a merma por insumo y el pedido no se reactiva. Cobrado: R1 (no se devuelve si el cliente se arrepiente) o, si la falla es nuestra o está duplicado, refund_request_required (R3).';

-- ---------------------------------------------------------------------
-- 5) orders_refund_hold · el pedido queda en pausa mientras se decide
-- ---------------------------------------------------------------------
-- Si la cocina empezara mientras el gerente decide, la devolución pedida
-- antes de la cocina (R2) se perdería por una demora del local. Vale para
-- todos (también las RPC); solo deja pasar «cancelada», que es la decisión.
create or replace function public.orders_refund_hold()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  if new.status is distinct from old.status and new.status <> 'cancelada'
     and exists (select 1 from public.refund_requests r where r.order_id = old.id and r.status = 'pendiente') then
    raise exception 'Hay una devolución pedida para este pedido: espera a que un gerente la autorice o la rechace.';
  end if;
  return new;
end $$;
revoke all on function public.orders_refund_hold() from public, anon, authenticated;
drop trigger if exists trg_orders_refund_hold on public.orders;
create trigger trg_orders_refund_hold
  before update of status on public.orders
  for each row execute function public.orders_refund_hold();

-- ---------------------------------------------------------------------
-- 6) order_refund_request(orders) · la marca de la tarjeta del pedido
-- ---------------------------------------------------------------------
-- Como order_invoice_badge: la ve todo el personal que ve el pedido (la
-- cocina tiene que saber que está en pausa), sin montos.
create or replace function public.order_refund_request(o public.orders)
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select jsonb_build_object('id', r.id, 'kind', r.kind, 'reason_code', r.reason_code,
           'requested_by', nullif(btrim(pr.full_name), ''),
           'requested_at', r.requested_at, 'mine', r.requested_by = auth.uid())
    from public.refund_requests r
    left join public.profiles pr on pr.id = r.requested_by
   where r.order_id = o.id and r.status = 'pendiente'
     and exists (select 1 from public.profiles me where me.id = auth.uid() and me.role in ('admin', 'personal'))
   limit 1;
$$;
revoke all on function public.order_refund_request(public.orders) from public, anon;
grant execute on function public.order_refund_request(public.orders) to authenticated;
comment on function public.order_refund_request(public.orders) is
  'P4b: la devolución pedida y pendiente de un pedido (sin montos), para la tarjeta; solo al personal.';

-- ---------------------------------------------------------------------
-- 7) cash_close v2 · bloquea el turno antes de calcular lo esperado (F-16c)
-- ---------------------------------------------------------------------
create or replace function public.cash_close(p_session uuid, p_counted numeric, p_forced boolean)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_status   text;
  v_expected numeric;
  v_diff     numeric;
  v_review   boolean;
begin
  -- Una devolución que se autoriza a la vez bloquea el mismo turno: el
  -- cierre espera y la cuenta (o la devolución ve el turno cerrado).
  select s.status into v_status from public.cash_sessions s where s.id = p_session for update;
  if v_status is distinct from 'open' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese turno ya está cerrado.');
  end if;
  v_expected := round(public.cash_expected(p_session), 2);
  v_diff := round(p_counted - v_expected, 2);
  v_review := p_forced or abs(v_diff) > public.cash_setting('cash_difference_threshold', 5);
  update public.cash_sessions
     set status = 'closed', expected_cash = v_expected, counted_cash = round(p_counted, 2),
         difference = v_diff, closed_by = auth.uid(), closed_at = now(), forced = p_forced,
         needs_review = v_review
   where id = p_session;
  perform public.log_audit(case when p_forced then 'cash.session_forced' else 'cash.session_closed' end,
    'cash_session', p_session::text, jsonb_build_object('difference', v_diff, 'needs_review', v_review));
  return jsonb_build_object('ok', true, 'closed', true, 'difference', v_diff, 'needs_review', v_review);
end $$;
revoke all on function public.cash_close(uuid, numeric, boolean) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 8) Lo que reemplazan request_refund, decide_refund y order_refund_execute
-- ---------------------------------------------------------------------
drop function if exists public.order_refund_record(public.orders, text, text, uuid);
drop function if exists public.order_requester(jsonb);
