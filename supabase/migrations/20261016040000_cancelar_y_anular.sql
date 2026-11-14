-- =====================================================================
-- 3.5 (a)(b) (P4) · Cancelar con motivo y anular con autorización
-- =====================================================================
-- Qué cambia y por qué (docs/39 §3 P4 y §5; R35 del dueño):
--   1) Permiso orders.adjust («Anular, corregir y dar cortesías»). Ningún rol
--      del sistema lo trae: lo tiene el dueño y él lo da (respuesta 5).
--   2) orders: cancel_kind (cancel | void), cancel_reason_code y cancelled_by.
--   3) order_refunds: cada devolución de dinero, con quién la pidió, quién la
--      autorizó, el motivo, la forma y, si salió de otra caja, su movimiento.
--      Solo la escriben las RPC; la leen el dueño, finance.view e invoices.view.
--   4) cancel_order(p): solo en «nueva» (la cocina no empezó). Motivo de la
--      lista y la contraseña de quien autoriza para todos, también el dueño
--      (respuesta 3). Sin cobro: orders.update_status. Cobrado:
--      payments.refund y la devolución completa. El stock vuelve
--      (order_status_guard).
--   5) void_order(p): «Anular con autorización» desde «preparando». Motivo,
--      orders.adjust y la contraseña; cobrado, con la devolución completa y
--      payments.refund. Lo que la cocina ya usó va a merma (devolución más
--      merma por insumo: el saldo del inventario no cambia) y el pedido no
--      se reactiva.
--   6) orders_action_guard v2: nadie cancela por PATCH (tampoco el dueño): el
--      motivo y la contraseña los piden las RPC. Un pedido anulado o con el
--      dinero devuelto no se reactiva.
-- Con factura: la solicitud de nota de crédito la deja el trigger de H27 al
-- cancelar o reembolsar (a consumidor final, bloqueada). La caja: si el
-- turno del cobro sigue abierto, el pedido sale de lo esperado (el cobro pasa
-- a «reembolsada»); si ya cerró, la devolución sale de un turno abierto de
-- quien pide o de quien autoriza, como movimiento «refund».
-- Idempotente y no destructiva: if not exists, create or replace, on conflict.

-- ---------------------------------------------------------------------
-- 1) Permiso orders.adjust
-- ---------------------------------------------------------------------
insert into public.permissions (key, area, sort_order) values ('orders.adjust', 'orders', 32)
on conflict (key) do update set area = excluded.area, sort_order = excluded.sort_order;

-- ---------------------------------------------------------------------
-- 2) Columnas de la cancelación
-- ---------------------------------------------------------------------
alter table public.orders add column if not exists cancel_kind text;
alter table public.orders add column if not exists cancel_reason_code text;
alter table public.orders add column if not exists cancelled_by uuid;
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'orders_cancel_kind_check') then
    alter table public.orders add constraint orders_cancel_kind_check
      check (cancel_kind is null or cancel_kind in ('cancel', 'void'));
  end if;
end $$;
comment on column public.orders.cancel_kind is
  '3.5 (P4): cancel = cancelado antes de la preparación; void = anulado con autorización (lo usado va a merma y no se reactiva). Null en las cancelaciones de antes de P4.';

-- ---------------------------------------------------------------------
-- 3) order_refunds
-- ---------------------------------------------------------------------
create table if not exists public.order_refunds (
  id               uuid primary key default gen_random_uuid(),
  tenant_id        uuid not null default public.current_tenant_id()
                   references public.tenants(id) on delete cascade,
  order_id         uuid not null references public.orders(id) on delete cascade,
  kind             text not null default 'full' check (kind in ('full')),
  amount           numeric(12, 2) not null check (amount > 0),
  method           text not null check (method in ('efectivo', 'transferencia', 'tarjeta', 'pendiente')),
  -- El turno del cobro (si lo hubo) y, si ya había cerrado, el movimiento
  -- «refund» del turno abierto del que salió el efectivo.
  cash_session_id  uuid references public.cash_sessions(id) on delete set null,
  cash_movement_id uuid references public.cash_movements(id) on delete set null,
  reason_code      text not null,
  note             text check (note is null or char_length(note) <= 300),
  authorized_by    uuid not null,
  requested_by     uuid,
  created_at       timestamptz not null default now()
);
comment on table public.order_refunds is
  '3.5 (P4): cada devolución de dinero de un pedido (por ahora completa; P6 suma la parcial), con su motivo, quién la pidió y quién la autorizó. Solo la escriben cancel_order y void_order.';
create index if not exists order_refunds_order_idx on public.order_refunds (order_id);
create index if not exists order_refunds_tenant_idx on public.order_refunds (tenant_id, created_at);
alter table public.order_refunds enable row level security;
revoke all on public.order_refunds from anon;
revoke insert, update, delete, truncate on public.order_refunds from authenticated;
drop policy if exists order_refunds_viewer_select on public.order_refunds;
create policy order_refunds_viewer_select on public.order_refunds
  for select to authenticated
  using ((select public.is_admin())
         or (tenant_id = (select public.current_tenant_id())
             and ((select public.has_tenant_permission('finance.view'))
                  or (select public.has_tenant_permission('invoices.view')))));

-- ---------------------------------------------------------------------
-- 3b) order_refund_record · interna: la devolución completa de un pedido
-- ---------------------------------------------------------------------
-- La llaman cancel_order y void_order con el pedido ya bloqueado, antes de
-- pasarlo a «reembolsada». En efectivo, si el turno del cobro ya cerró, el
-- dinero sale de un turno abierto (de quien pide o de quien autoriza) en la
-- misma sucursal; sin uno, no se devuelve (responde el error). Devuelve
-- {ok, refund_id, cash_movement} o el error para la RPC.
create or replace function public.order_refund_record(
  p_order public.orders, p_reason text, p_note text, p_requester uuid)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_reason_max constant int := 200;
  v_closed   boolean;
  v_session  uuid;
  v_movement uuid;
  v_id       uuid;
begin
  if p_order.payment_method = 'efectivo' and p_order.cash_session_id is not null then
    select s.status = 'closed' into v_closed from public.cash_sessions s where s.id = p_order.cash_session_id;
    if coalesce(v_closed, false) then
      select s.id into v_session from public.cash_sessions s
       where s.status = 'open' and s.branch_id = p_order.branch_id
         and s.opened_by in (p_requester, auth.uid())
       order by (s.opened_by = p_requester) desc, s.opened_at desc
       limit 1;
      if v_session is null then
        return jsonb_build_object('ok', false, 'error', 'invalid_state',
          'message', 'El turno de caja del cobro ya cerró: abre un turno en esta sucursal para devolver el efectivo.');
      end if;
      insert into public.cash_movements (session_id, kind, amount, reason, created_by,
                                         needs_approval, approved_by, approved_at)
      values (v_session, 'refund', p_order.total,
              left('Devolución del pedido ' || upper(left(p_order.id::text, 8)), c_reason_max),
              coalesce(p_requester, auth.uid()), false, auth.uid(), now())
      returning id into v_movement;
    end if;
  end if;
  insert into public.order_refunds (tenant_id, order_id, kind, amount, method, cash_session_id,
                                    cash_movement_id, reason_code, note, authorized_by, requested_by)
  values (coalesce((select b.tenant_id from public.branches b where b.id = p_order.branch_id),
                   public.current_tenant_id()),
          p_order.id, 'full', p_order.total, p_order.payment_method::text, p_order.cash_session_id,
          v_movement, p_reason, p_note, auth.uid(), p_requester)
  returning id into v_id;
  return jsonb_build_object('ok', true, 'refund_id', v_id, 'cash_movement', v_movement is not null);
end $$;

comment on function public.order_refund_record(public.orders, text, text, uuid) is
  '3.5 (P4): registra la devolución completa de un pedido (order_refunds) y, en efectivo con el turno del cobro cerrado, su movimiento «refund» en un turno abierto. Interna: la usan cancel_order y void_order.';
revoke all on function public.order_refund_record(public.orders, text, text, uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 3c) La persona que pidió la acción (solo como dato) · interna
-- ---------------------------------------------------------------------
create or replace function public.order_requester(p jsonb)
returns uuid
language sql stable security definer
set search_path = public
as $$
  select p2.id from public.profiles p2
   where p2.id = public.try_uuid(p->>'requested_by') and p2.role in ('admin', 'personal');
$$;
revoke all on function public.order_requester(jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 4) cancel_order · cancelar antes de la preparación
-- ---------------------------------------------------------------------
-- p: {order_id, reason_code, note, requested_by}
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
  v_requester uuid;
  v_refund    jsonb;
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
  if v_order.status <> 'nueva' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La cocina ya empezó: usa «Anular con autorización».');
  end if;
  v_paid := v_order.payment_status = 'pagada';
  if not public.is_admin()
     and not public.has_permission(case when v_paid then 'payments.refund' else 'orders.update_status' end,
                                   v_order.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', case when v_paid
        then 'Cancelar un pedido cobrado lo autoriza el dueño o quien tiene «Revertir cobros y devolver dinero».'
        else 'Cancelar lo autoriza quien cambia el estado de los pedidos en esta sucursal, o el dueño.' end);
  end if;
  -- Todos dejan rastro con su contraseña, también el dueño (R35, respuesta 3).
  if not public.recent_password_auth() then
    return public.password_reauth_required();
  end if;
  v_requester := public.order_requester(p);
  if v_paid then
    v_refund := public.order_refund_record(v_order, v_code, left(v_note, c_note_max), v_requester);
    if not coalesce((v_refund->>'ok')::boolean, false) then
      return v_refund;
    end if;
  end if;

  -- El motivo llega a los eventos por log_order_event v4 (solo las RPC lo ponen).
  perform set_config('ojo.order_reason', v_code, true);
  perform set_config('ojo.order_reason_note', coalesce(left(v_note, c_note_max), ''), true);
  update public.orders
     set status = 'cancelada', cancel_kind = 'cancel', cancel_reason_code = v_code, cancelled_by = auth.uid(),
         payment_status = case when v_paid then 'reembolsada'::public.payment_status else payment_status end
   where id = v_id;
  perform set_config('ojo.order_reason', '', true);
  perform set_config('ojo.order_reason_note', '', true);
  perform public.log_audit('orders.cancelled', 'order', v_id::text,
    jsonb_build_object('reason_code', v_code, 'reason', v_note, 'requested_by', v_requester,
                       'refund', v_paid, 'total', v_order.total, 'payment_method', v_order.payment_method));
  return jsonb_build_object('ok', true, 'order_id', v_id, 'refunded', v_paid,
    'cash_movement', coalesce((v_refund->>'cash_movement')::boolean, false));
end $$;

comment on function public.cancel_order(jsonb) is
  '3.5 (P4, R35): cancela un pedido que la cocina no empezó, con un motivo de la lista y la contraseña de quien autoriza (todos, también el dueño). Sin cobro: orders.update_status; cobrado: payments.refund y la devolución completa (order_refunds). El stock vuelve.';
revoke all on function public.cancel_order(jsonb) from public, anon;
grant execute on function public.cancel_order(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 5) void_order · anular con autorización desde la preparación
-- ---------------------------------------------------------------------
-- p: {order_id, reason_code, note, refund, requested_by}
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
  v_refund    boolean;
  v_paid      boolean;
  v_requester uuid;
  v_record    jsonb;
  v_r         jsonb;
  k           text;
  v           numeric;
  v_waste     boolean := false;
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
  v_refund := coalesce(p->>'refund', '') = 'true';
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
  if v_order.status = 'entregado' and v_paid then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Un pedido entregado y cobrado no se anula.');
  end if;
  -- Cobrado, se anula con la devolución completa: anular sin devolver
  -- dejaría el dinero sin venta.
  if v_paid and not v_refund then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Este pedido está cobrado: se anula con la devolución del dinero.');
  end if;
  if not public.recent_password_auth() then
    return public.password_reauth_required();
  end if;
  v_requester := public.order_requester(p);
  if v_paid then
    v_record := public.order_refund_record(v_order, v_code, left(v_note, c_note_max), v_requester);
    if not coalesce((v_record->>'ok')::boolean, false) then
      return v_record;
    end if;
  end if;

  -- Lo que la cocina ya usó es merma: vuelve como devolución y sale como
  -- merma, insumo por insumo (el saldo no cambia, el movimiento queda).
  if v_order.stock_consumed is not null and v_order.stock_restored_at is null then
    for k, v in select key, (value #>> '{}')::numeric from jsonb_each(v_order.stock_consumed) loop
      if v > 0 then
        v_r := public.inventory_apply(k::uuid, 'devolucion', v, null, v_id, null, 'Pedido anulado', now());
        if coalesce(v_r->>'ok', 'false') = 'true' then
          v_r := public.inventory_apply(k::uuid, 'merma', -v, null, v_id, null,
                                        left('Merma: pedido anulado (' || v_code || ')', 200), now());
          v_waste := true;
        end if;
      end if;
    end loop;
  end if;

  perform set_config('ojo.order_reason', v_code, true);
  perform set_config('ojo.order_reason_note', coalesce(left(v_note, c_note_max), ''), true);
  -- stock_restored_at en el mismo UPDATE: order_status_guard no devuelve nada.
  update public.orders
     set status = 'cancelada', cancel_kind = 'void', cancel_reason_code = v_code, cancelled_by = auth.uid(),
         stock_restored_at = case when stock_consumed is not null then coalesce(stock_restored_at, now())
                                  else stock_restored_at end,
         payment_status = case when v_paid then 'reembolsada'::public.payment_status else payment_status end
   where id = v_id;
  perform set_config('ojo.order_reason', '', true);
  perform set_config('ojo.order_reason_note', '', true);
  perform public.log_audit('orders.voided', 'order', v_id::text,
    jsonb_build_object('reason_code', v_code, 'reason', v_note, 'requested_by', v_requester,
                       'from_status', v_order.status, 'refund', v_paid, 'waste', v_waste,
                       'total', v_order.total, 'payment_method', v_order.payment_method));
  return jsonb_build_object('ok', true, 'order_id', v_id, 'refunded', v_paid, 'waste', v_waste,
    'cash_movement', coalesce((v_record->>'cash_movement')::boolean, false));
end $$;

comment on function public.void_order(jsonb) is
  '3.5 (P4, R35): anula un pedido desde la preparación con un motivo de la lista, orders.adjust y la contraseña de quien autoriza; cobrado, con la devolución completa (payments.refund). Lo usado va a merma por insumo y el pedido no se reactiva. Entregado, solo sin cobro.';
revoke all on function public.void_order(jsonb) from public, anon;
grant execute on function public.void_order(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 6) orders_action_guard v2 · nadie cancela por PATCH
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
  -- Es la misma regla de orders_auto_invoice, que así tampoco la factura. Un
  -- pedido con factura nunca queda exento (invariante 10 de docs/03): un
  -- pedido de la semilla cobrado con «Cobrar» se facturó y ya no se revierte
  -- por PATCH.
  if public.is_admin() and public.is_demo_order(old.client_ref)
     and new.created_at is distinct from old.created_at
     and not public.order_has_invoice(old.id) then
    return new;
  end if;
  -- 3.5 (P4): cancelar pide el motivo y la contraseña (cancel_order o
  -- void_order); también al dueño (R35). La columna de la cancelación no se
  -- cambia a mano.
  if new.status = 'cancelada' and old.status is distinct from 'cancelada' then
    raise exception 'Cancelar pide el motivo y la contraseña: usa «Cancelar» o «Anular con autorización».'
      using errcode = '42501';
  end if;
  if new.cancel_kind is distinct from old.cancel_kind
     or new.cancel_reason_code is distinct from old.cancel_reason_code
     or new.cancelled_by is distinct from old.cancelled_by then
    raise exception 'La cancelación solo la registran «Cancelar» y «Anular con autorización».'
      using errcode = '42501';
  end if;
  -- Un pedido anulado o con el dinero devuelto no se reactiva: se crea otro.
  if old.status = 'cancelada' and new.status is distinct from 'cancelada'
     and (old.cancel_kind = 'void' or old.payment_status = 'reembolsada') then
    raise exception 'Un pedido anulado o con el dinero devuelto no se reactiva: crea un pedido nuevo.'
      using errcode = '42501';
  end if;
  if new.payment_status is distinct from old.payment_status then
    if new.payment_status = 'pagada' then
      raise exception 'El cobro se registra con «Cobrar», que pide el comprobante.' using errcode = '42501';
    elsif old.payment_status = 'pagada' and new.payment_status = 'pendiente' then
      raise exception 'Revertir un cobro pide el motivo y la contraseña de quien autoriza: usa «Revertir pago».'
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

-- El guardián mira también las columnas de la cancelación (antes solo el
-- estado, el cobro, la forma de pago y la marca).
drop trigger if exists trg_orders_action_guard on public.orders;
create trigger trg_orders_action_guard
  before update of status, payment_status, payment_method, client_ref,
                   cancel_kind, cancel_reason_code, cancelled_by
  on public.orders
  for each row execute function public.orders_action_guard();
