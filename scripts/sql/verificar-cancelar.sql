-- =====================================================================
-- 3.5 (P4) y P4b · Cancelar, anular y devolver en dos pasos · pruebas como
-- postgres (CI, docs/03 «Cancelar y anular», migraciones 20261016040000,
-- 20261016046000 y 20261016047000). Cada bloque va en una transacción que
-- se deshace: las cuentas, las sesiones, los turnos y los pedidos de prueba
-- también.
--
-- Lo que verify:schema §8w no alcanza por la API: el efectivo, los turnos y
-- el personal con permisos acotados (F-17 de docs/41).
-- 1) Turno del cobro abierto: la devolución autorizada no deja movimiento y
--    el pedido sale de lo esperado del turno.
-- 2) Turno del cobro cerrado y quien pide sin turno abierto: invalid_state,
--    nada cambia.
-- 3) La caja pide desde su turno abierto y el dueño autoriza: «refund» en el
--    turno de la caja, a nombre de la caja (lo entrega) y aprobado por el
--    dueño; cuenta una vez en cash_voids.
-- 4) Contraseña vieja → password_required; un cobrado no se cancela de un
--    paso; por la API el UPDATE a «cancelada» da 42501, también al dueño.
-- 5) Revisión adversaria: el personal no regresa a «nueva» ni toca el stock
--    del pedido; «Cancelar» mira el historial.
-- 6) P4b: quien pide no autoriza (salvo el dueño); otro gerente sí.
-- 7) P4b: R1 con la cocina empezada, la pausa del pedido y el rechazo.
-- 8) P4b: si el turno de la caja cierra antes de autorizar, la devolución
--    queda vencida; cash_close no cierra dos veces (F-16c).
-- 11) B9.1 (F-35): lo que nadie decide vence solo a las 72 horas.
-- =====================================================================
\set ON_ERROR_STOP on

-- Claims de una sesión con la contraseña de hace p_age segundos.
create or replace function pg_temp.as_owner(p_uid uuid, p_session uuid, p_age int) returns void
language sql as $$
  select set_config('request.jwt.claims',
    jsonb_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal1', 'session_id', p_session,
      'amr', jsonb_build_array(jsonb_build_object('method', 'password',
                                                   'timestamp', floor(extract(epoch from now())) - p_age)))::text,
    true);
$$;
-- Sin sesión: los triggers que miran auth.uid() no tocan lo que se siembra.
create or replace function pg_temp.nobody() returns void language sql as $$
  select set_config('request.jwt.claims', '', true);
$$;
-- Un dueño de prueba con su sesión viva (como la deja signInWithPassword).
create or replace function pg_temp.mk_owner() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'cancelar-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- Personal con solo esos permisos en la sucursal principal.
create or replace function pg_temp.mk_staff(p_keys text[]) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid(); v_role uuid; k text;
begin
  insert into auth.users (id, email) values (v_id, 'cancelar-staff-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA personal', 'cancelar-staff-' || v_id || '@ci.test', 'active', false);
  insert into public.roles (name) values ('PRUEBA rol ' || v_id) returning id into v_role;
  foreach k in array p_keys loop
    insert into public.role_permissions (role_id, permission_key) values (v_role, k);
  end loop;
  insert into public.staff_roles (user_id, role_id, branch_id)
  values (v_id, v_role, (select id from public.branches where is_default));
  return v_id;
end $$;
create or replace function pg_temp.sess(p_uid uuid) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.sessions (id, user_id, created_at, updated_at, aal) values (v_id, p_uid, now(), now(), 'aal1');
  return v_id;
end $$;
-- Un turno de la caja principal de la sucursal principal (abierto o cerrado).
create or replace function pg_temp.shift(p_owner uuid, p_open boolean) returns uuid language plpgsql as $$
declare v_id uuid;
begin
  insert into public.cash_sessions (cash_register_id, branch_id, opened_by, opening_float, status,
                                    expected_cash, counted_cash, closed_at, closed_by)
  select r.id, b.id, p_owner, 10,
         case when p_open then 'open' else 'closed' end,
         case when p_open then null else 0 end, case when p_open then null else 0 end,
         case when p_open then null else now() end, case when p_open then null else p_owner end
    from public.branches b join public.cash_registers r on r.branch_id = b.id and r.kind = 'pos'
   where b.is_default
   order by r.created_at limit 1
  returning id into v_id;
  return v_id;
end $$;
-- Un pedido nuevo, cobrado en efectivo en ese turno.
create or replace function pg_temp.cash_order(p_shift uuid, p_total numeric) returns uuid language plpgsql as $$
declare v_id uuid;
begin
  insert into public.orders (customer_name, order_type, payment_method, payment_status, status,
                             subtotal, total, branch_id, cash_session_id)
  select 'PRUEBA cancelar', 'para_llevar', 'efectivo', 'pagada', 'nueva', p_total, p_total,
         s.branch_id, s.id
    from public.cash_sessions s where s.id = p_shift
  returning id into v_id;
  return v_id;
end $$;
-- Paso 1 (como quien pide) y paso 2 (como quien autoriza).
create or replace function pg_temp.ask(p_order uuid, p_code text) returns jsonb language sql as $$
  select public.request_refund(jsonb_build_object('order_id', p_order, 'reason_code', p_code));
$$;
create or replace function pg_temp.decide(p_request jsonb, p_approve boolean, p_note text default null)
returns jsonb language sql as $$
  select public.decide_refund(jsonb_build_object('request_id', p_request->>'request_id',
                                                 'approve', p_approve, 'note', p_note));
$$;

-- 1) Turno del cobro abierto: sin movimiento, sale de lo esperado.
begin;
do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  v_sess  uuid := pg_temp.sess(v_owner);
  v_shift uuid;
  v_order uuid;
  v_before numeric;
  v_req   jsonb;
  v_r     jsonb;
begin
  perform pg_temp.nobody();
  v_shift := pg_temp.shift(v_owner, true);
  v_order := pg_temp.cash_order(v_shift, 7);
  v_before := public.cash_expected(v_shift);
  perform pg_temp.as_owner(v_owner, v_sess, 30);
  v_req := pg_temp.ask(v_order, 'customer_request');
  v_r := pg_temp.decide(v_req, true);
  if v_req->>'kind' <> 'cancel' or v_r->>'ok' <> 'true' or (v_r->>'cash_movement')::boolean then
    raise exception '1) con el turno abierto la devolución debía salir sin movimiento: % / %', v_req, v_r;
  end if;
  if public.cash_expected(v_shift) <> v_before - 7 then
    raise exception '1) lo esperado del turno debía bajar 7: % → %', v_before, public.cash_expected(v_shift);
  end if;
  if exists (select 1 from public.cash_movements where session_id = v_shift) then
    raise exception '1) con el turno abierto no hay movimiento de caja';
  end if;
  if (select payment_status::text || '/' || status::text || '/' || cancel_kind from public.orders where id = v_order)
       <> 'reembolsada/cancelada/cancel'
     or (select status from public.refund_requests where id = (v_req->>'request_id')::uuid) <> 'autorizada'
     or not exists (select 1 from public.refund_requests r join public.order_refunds f on f.id = r.refund_id
                     where r.id = (v_req->>'request_id')::uuid and f.amount = 7) then
    raise exception '1) el pedido debía quedar reembolsada/cancelada y la solicitud autorizada con su devolución';
  end if;
  raise notice '1) turno abierto: sin movimiento y lo esperado baja 7 · ok';
end $$;
rollback;

-- 2) Turno del cobro cerrado y quien pide sin turno abierto.
begin;
do $$
declare
  v_owner  uuid := pg_temp.mk_owner();
  v_sess   uuid := pg_temp.sess(v_owner);
  v_order  uuid;
  v_r      jsonb;
begin
  perform pg_temp.nobody();
  v_order := pg_temp.cash_order(pg_temp.shift(v_owner, false), 9);
  perform pg_temp.as_owner(v_owner, v_sess, 30);
  v_r := pg_temp.ask(v_order, 'duplicate');
  if v_r->>'error' is distinct from 'invalid_state' or v_r->>'message' not like '%abre tu turno%' then
    raise exception '2) sin turno abierto debía ser invalid_state con el porqué: %', v_r;
  end if;
  if (select payment_status::text || '/' || status::text from public.orders where id = v_order) <> 'pagada/nueva'
     or exists (select 1 from public.refund_requests where order_id = v_order) then
    raise exception '2) el pedido no debía cambiar ni dejar solicitud';
  end if;
  raise notice '2) turno del cobro cerrado y sin turno abierto: invalid_state, nada cambia · ok';
end $$;
rollback;

-- 3) La caja pide desde su turno y el dueño autoriza.
begin;
create temp table t_two (owner uuid, osess uuid, cashier uuid, csess uuid, open_shift uuid, ord uuid);
do $$
declare
  v_owner   uuid := pg_temp.mk_owner();
  v_cashier uuid := pg_temp.mk_staff(array['orders.view', 'payments.confirm', 'cash.operate']);
begin
  perform pg_temp.nobody();
  insert into t_two
  select v_owner, pg_temp.sess(v_owner), v_cashier, pg_temp.sess(v_cashier),
         pg_temp.shift(v_cashier, true), pg_temp.cash_order(pg_temp.shift(v_owner, false), 9);
end $$;
do $$
declare
  t      t_two%rowtype;
  v_req  jsonb;
  v_r    jsonb;
  v_ref  public.order_refunds%rowtype;
  v_mov  public.cash_movements%rowtype;
  v_kinds text;
begin
  select * into t from t_two;
  perform pg_temp.as_owner(t.cashier, t.csess, 30);
  v_req := pg_temp.ask(t.ord, 'duplicate');
  if v_req->>'ok' <> 'true'
     or (select cash_session_id from public.refund_requests where id = (v_req->>'request_id')::uuid)
          is distinct from t.open_shift then
    raise exception '3) la caja debía pedir desde su turno abierto: %', v_req;
  end if;
  perform pg_temp.as_owner(t.owner, t.osess, 30);
  v_r := pg_temp.decide(v_req, true);
  select * into v_ref from public.order_refunds where order_id = t.ord;
  select * into v_mov from public.cash_movements where id = v_ref.cash_movement_id;
  if v_r->>'ok' <> 'true' or not (v_r->>'cash_movement')::boolean
     or v_mov.session_id is distinct from t.open_shift or v_mov.kind <> 'refund' or v_mov.amount <> 9
     or v_mov.created_by is distinct from t.cashier or v_mov.approved_by is distinct from t.owner
     or v_ref.authorized_by <> t.owner or v_ref.requested_by is distinct from t.cashier then
    raise exception '3) el «refund» debía salir del turno de la caja, a su nombre y aprobado por el dueño: % / % / %',
      v_r, row_to_json(v_ref), row_to_json(v_mov);
  end if;
  if public.cash_expected(t.open_shift) <> 10 - 9 then
    raise exception '3) lo esperado del turno de la caja debía ser 10 - 9: %', public.cash_expected(t.open_shift);
  end if;
  select string_agg(v.kind, ',' order by v.kind) into v_kinds
    from public.cash_voids(now() - interval '1 minute') v
   where v.order_id = t.ord or v.cash_session_id = t.open_shift;
  if v_kinds is distinct from 'reembolsado' then
    raise exception '3) una devolución debía contar una vez en cash_voids: %', v_kinds;
  end if;
  raise notice '3) la caja pide desde su turno y el dueño autoriza: refund de 9 a nombre de la caja, una vez en cash_voids · ok';
end $$;
rollback;

-- 4) La contraseña vieja, el cobrado de un paso y el UPDATE por la API.
begin;
do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  v_sess  uuid := pg_temp.sess(v_owner);
  v_order uuid;
  v_req   jsonb;
  v_r     jsonb;
begin
  perform pg_temp.nobody();
  v_order := pg_temp.cash_order(pg_temp.shift(v_owner, true), 5);
  perform pg_temp.as_owner(v_owner, v_sess, 30);
  v_r := public.cancel_order(jsonb_build_object('order_id', v_order, 'reason_code', 'customer_request'));
  if v_r->>'error' is distinct from 'refund_request_required' then
    raise exception '4) un cobrado no se cancela de un paso: %', v_r;
  end if;
  v_req := pg_temp.ask(v_order, 'customer_request');
  perform pg_temp.as_owner(v_owner, v_sess, 900);
  v_r := pg_temp.decide(v_req, true);
  if v_r->>'error' is distinct from 'password_required' then
    raise exception '4) con la contraseña de hace 15 minutos debía ser password_required: %', v_r;
  end if;
  raise notice '4) un cobrado va en dos pasos; contraseña vieja: password_required · ok';
end $$;
rollback;

begin;
create temp table t_cancel (owner uuid, sess uuid, ord uuid);
do $$
declare
  v_owner uuid := pg_temp.mk_owner();
begin
  perform pg_temp.nobody();
  insert into t_cancel values (v_owner, pg_temp.sess(v_owner), pg_temp.cash_order(pg_temp.shift(v_owner, true), 5));
end $$;
grant select on t_cancel to authenticated;
select pg_temp.as_owner(owner, sess, 30) from t_cancel;
set local role authenticated;
do $$
begin
  update public.orders set status = 'cancelada' where id = (select ord from t_cancel);
  raise exception '4) el UPDATE a «cancelada» por la API debía dar 42501';
exception when insufficient_privilege then
  raise notice '4) por la API el UPDATE a «cancelada» da 42501, también al dueño · ok';
end $$;
reset role;
rollback;

-- 5) Revisión adversaria (migración 20261016046000), con personal de permisos
--    acotados: quien solo cambia estados no regresa un pedido de la cocina a
--    «nueva» ni toca su stock por la API (42501), y «Cancelar» no lo deja
--    aunque esté en «nueva» si la cocina empezó alguna vez.
begin;
create temp table t_rev (staff uuid, sess uuid, ord uuid);
do $$
declare
  v_staff uuid := pg_temp.mk_staff(array['orders.view', 'orders.update_status']);
  v_ord   uuid;
begin
  perform pg_temp.nobody();
  v_ord := pg_temp.cash_order(pg_temp.shift(pg_temp.mk_owner(), true), 6);
  update public.orders set status = 'preparando' where id = v_ord;
  insert into t_rev values (v_staff, pg_temp.sess(v_staff), v_ord);
end $$;
grant select on t_rev to authenticated;
select pg_temp.as_owner(staff, sess, 30) from t_rev;
set local role authenticated;
do $$
declare v_ord uuid := (select ord from t_rev);
begin
  begin
    update public.orders set status = 'nueva' where id = v_ord;
    raise exception '5) el personal regresó un pedido de la cocina a «nueva»';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.orders set stock_restored_at = now() where id = v_ord;
    raise exception '5) el personal escribió stock_restored_at por la API';
  exception when insufficient_privilege then null;
  end;
  raise notice '5) el personal no regresa a «nueva» ni toca el stock del pedido (42501) · ok';
end $$;
reset role;
do $$
declare v_r jsonb;
begin
  -- Como lo dejaba un PATCH antes del arreglo: de nuevo en «nueva».
  perform pg_temp.nobody();
  update public.orders set status = 'nueva' where id = (select ord from t_rev);
  perform pg_temp.as_owner((select staff from t_rev), (select sess from t_rev), 30);
  v_r := public.cancel_order(jsonb_build_object('order_id', (select ord from t_rev), 'reason_code', 'customer_request'));
  if v_r->>'error' is distinct from 'invalid_state' then
    raise exception '5) cancelar uno que la cocina empezó debía ser invalid_state: %', v_r;
  end if;
  raise notice '5) «Cancelar» de uno que la cocina empezó (aunque esté en «nueva») → invalid_state · ok';
end $$;
rollback;

-- 6) Quien pide no autoriza (salvo el dueño); otro gerente sí.
begin;
do $$
declare
  v_both    uuid := pg_temp.mk_staff(array['orders.view', 'payments.confirm', 'payments.refund']);
  v_bsess   uuid := pg_temp.sess(v_both);
  v_manager uuid := pg_temp.mk_staff(array['orders.view', 'payments.refund']);
  v_msess   uuid := pg_temp.sess(v_manager);
  v_cook    uuid := pg_temp.mk_staff(array['orders.view', 'orders.update_status']);
  v_csess   uuid := pg_temp.sess(v_cook);
  v_order   uuid;
  v_req     jsonb;
  v_r       jsonb;
begin
  perform pg_temp.nobody();
  v_order := pg_temp.cash_order(pg_temp.shift(pg_temp.mk_owner(), true), 4);
  perform pg_temp.as_owner(v_cook, v_csess, 30);
  v_r := pg_temp.ask(v_order, 'customer_request');
  if v_r->>'error' is distinct from 'forbidden' then
    raise exception '6) quien solo cambia estados no pide devoluciones: %', v_r;
  end if;
  perform pg_temp.as_owner(v_both, v_bsess, 30);
  v_req := pg_temp.ask(v_order, 'customer_request');
  v_r := pg_temp.decide(v_req, true);
  if v_r->>'error' is distinct from 'forbidden' or v_r->>'message' not like '%Quien lo pidió%' then
    raise exception '6) quien pidió no autoriza, aunque tenga el permiso: %', v_r;
  end if;
  perform pg_temp.as_owner(v_manager, v_msess, 30);
  v_r := pg_temp.decide(v_req, true);
  if v_r->>'ok' <> 'true'
     or (select decided_by from public.refund_requests where id = (v_req->>'request_id')::uuid) <> v_manager then
    raise exception '6) otro gerente debía autorizarla: %', v_r;
  end if;
  raise notice '6) la cocina no pide; quien pide no autoriza; otro gerente sí · ok';
end $$;
rollback;

-- 7) R1 con la cocina empezada, la pausa del pedido y el rechazo.
begin;
do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  v_sess  uuid := pg_temp.sess(v_owner);
  v_order uuid;
  v_req   jsonb;
  v_r     jsonb;
begin
  perform pg_temp.nobody();
  v_order := pg_temp.cash_order(pg_temp.shift(v_owner, true), 6);
  update public.orders set status = 'preparando' where id = v_order;
  perform pg_temp.as_owner(v_owner, v_sess, 30);
  v_r := public.void_order(jsonb_build_object('order_id', v_order, 'reason_code', 'customer_left'));
  if v_r->>'error' is distinct from 'invalid_state' or v_r->>'message' not like '%no se devuelve el dinero%' then
    raise exception '7) R1: un cobrado en la cocina no se anula si el cliente se va: %', v_r;
  end if;
  v_r := pg_temp.ask(v_order, 'customer_left');
  if v_r->>'error' is distinct from 'invalid_state' then
    raise exception '7) R1: tampoco se pide la devolución por el cliente: %', v_r;
  end if;
  v_req := pg_temp.ask(v_order, 'restaurant_error');
  if v_req->>'kind' is distinct from 'void' then
    raise exception '7) con la falla nuestra se pide la devolución (void): %', v_req;
  end if;
  begin
    update public.orders set status = 'motorizado' where id = v_order;
    raise exception '7) con la devolución pedida el pedido no debía avanzar';
  exception when raise_exception then
    if sqlerrm not like 'Hay una devolución pedida%' then
      raise;
    end if;
  end;
  v_r := pg_temp.decide(v_req, false);
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception '7) rechazar sin nota debía ser invalid_input: %', v_r;
  end if;
  v_r := pg_temp.decide(v_req, false, 'El cliente prefirió esperar');
  if v_r->>'ok' <> 'true'
     or (select status from public.refund_requests where id = (v_req->>'request_id')::uuid) <> 'rechazada'
     or (select payment_status::text || '/' || status::text from public.orders where id = v_order) <> 'pagada/preparando' then
    raise exception '7) el rechazo debía dejar el pedido igual: %', v_r;
  end if;
  update public.orders set status = 'motorizado' where id = v_order;
  v_req := pg_temp.ask(v_order, 'restaurant_error');
  v_r := pg_temp.decide(v_req, true);
  -- La merma por insumo la prueba verify:schema §8w con una receta real.
  if v_r->>'ok' <> 'true'
     or (select payment_status::text || '/' || status::text || '/' || cancel_kind from public.orders where id = v_order)
          <> 'reembolsada/cancelada/void' then
    raise exception '7) autorizada la falla nuestra: anulado y devuelto: %', v_r;
  end if;
  raise notice '7) R1 (el cliente no; la falla nuestra sí), la pausa, el rechazo con nota y la anulación devuelta · ok';
end $$;
rollback;

-- 8) El turno de la caja cierra antes de autorizar; cash_close no cierra dos veces.
begin;
create temp table t_late (owner uuid, osess uuid, cashier uuid, csess uuid, open_shift uuid, ord uuid);
do $$
declare
  v_owner   uuid := pg_temp.mk_owner();
  v_cashier uuid := pg_temp.mk_staff(array['orders.view', 'payments.confirm', 'cash.operate']);
begin
  perform pg_temp.nobody();
  insert into t_late
  select v_owner, pg_temp.sess(v_owner), v_cashier, pg_temp.sess(v_cashier),
         pg_temp.shift(v_cashier, true), pg_temp.cash_order(pg_temp.shift(v_owner, false), 3);
end $$;
do $$
declare
  t     t_late%rowtype;
  v_req jsonb;
  v_r   jsonb;
begin
  select * into t from t_late;
  perform pg_temp.as_owner(t.cashier, t.csess, 30);
  v_req := pg_temp.ask(t.ord, 'customer_request');
  v_r := public.cash_close(t.open_shift, 10, false);
  if v_r->>'ok' <> 'true' or (public.cash_close(t.open_shift, 10, false))->>'error' <> 'invalid_state' then
    raise exception '8) el turno debía cerrar una sola vez: %', v_r;
  end if;
  perform pg_temp.as_owner(t.owner, t.osess, 30);
  v_r := pg_temp.decide(v_req, true);
  if v_r->>'error' is distinct from 'invalid_state'
     or (select status from public.refund_requests where id = (v_req->>'request_id')::uuid) <> 'vencida'
     or (select payment_status::text from public.orders where id = t.ord) <> 'pagada' then
    raise exception '8) con el turno cerrado la devolución debía quedar vencida y el pedido cobrado: %', v_r;
  end if;
  raise notice '8) el turno de la caja cerró antes: la devolución queda vencida; cash_close no cierra dos veces · ok';
end $$;
rollback;

-- 9) Revisión adversaria de P4b (migración 20261016048000):
--    a) la caja no registra una «devolución» a mano (M1);
--    b) la devolución cuenta en las alertas a nombre de quien pidió (M3);
--    c) si el total cambia mientras se decide, vence (B1);
--    d) no se revierte el cobro con una devolución pedida (B2);
--    e) quien pidió la retira, pero no la autoriza (B5);
--    f) personal de otra sucursal no ve la marca de la tarjeta (B4);
--    g) un negocio no pide devoluciones de otro (B8).
create or replace function pg_temp.mk_staff_at(p_keys text[], p_branch uuid) returns uuid language plpgsql as $$
declare v_id uuid := pg_temp.mk_staff(array['orders.view']); v_role uuid; k text;
begin
  delete from public.staff_roles where user_id = v_id;
  insert into public.roles (name) values ('PRUEBA rol otra ' || v_id) returning id into v_role;
  foreach k in array p_keys loop
    insert into public.role_permissions (role_id, permission_key) values (v_role, k);
  end loop;
  insert into public.staff_roles (user_id, role_id, branch_id) values (v_id, v_role, p_branch);
  return v_id;
end $$;

begin;
create temp table t_rv (owner uuid, osess uuid, cashier uuid, csess uuid, manager uuid, msess uuid,
                        cshift uuid, closed uuid);
do $$
declare
  v_owner   uuid := pg_temp.mk_owner();
  v_cashier uuid := pg_temp.mk_staff(array['orders.view', 'payments.confirm', 'cash.operate']);
  v_manager uuid := pg_temp.mk_staff(array['orders.view', 'payments.refund']);
begin
  perform pg_temp.nobody();
  insert into t_rv
  select v_owner, pg_temp.sess(v_owner), v_cashier, pg_temp.sess(v_cashier), v_manager, pg_temp.sess(v_manager),
         pg_temp.shift(v_cashier, true), pg_temp.shift(v_owner, false);
end $$;
do $$
declare
  t       t_rv%rowtype;
  v_order uuid;
  v_req   jsonb;
  v_r     jsonb;
  v_who   uuid;
begin
  select * into t from t_rv;
  -- a) M1
  perform pg_temp.as_owner(t.cashier, t.csess, 30);
  v_r := public.register_cash_movement(jsonb_build_object('kind', 'refund', 'amount', 5, 'reason', 'PRUEBA a mano'));
  if v_r->>'error' is distinct from 'invalid_input' or v_r->>'message' not like '%sale de un pedido%' then
    raise exception '9a) la caja no registra una devolución a mano: %', v_r;
  end if;
  -- b) M3
  perform pg_temp.nobody();
  v_order := pg_temp.cash_order(t.closed, 4);
  perform pg_temp.as_owner(t.cashier, t.csess, 30);
  v_req := pg_temp.ask(v_order, 'customer_request');
  perform pg_temp.as_owner(t.manager, t.msess, 30);
  v_r := pg_temp.decide(v_req, true);
  select v.person into v_who from public.cash_voids(now() - interval '1 minute') v
   where v.order_id = v_order and v.kind = 'reembolsado';
  if v_r->>'ok' <> 'true' or v_who is distinct from t.cashier then
    raise exception '9b) la devolución debía contar a nombre de la caja que la pidió: % / %', v_r, v_who;
  end if;
  -- c) B1
  perform pg_temp.nobody();
  v_order := pg_temp.cash_order(t.closed, 6);
  perform pg_temp.as_owner(t.cashier, t.csess, 30);
  v_req := pg_temp.ask(v_order, 'customer_request');
  perform pg_temp.nobody();
  update public.orders set total = 9, subtotal = 9 where id = v_order;
  perform pg_temp.as_owner(t.manager, t.msess, 30);
  v_r := pg_temp.decide(v_req, true);
  if v_r->>'error' is distinct from 'invalid_state' or v_r->>'message' not like '%total%'
     or (select status from public.refund_requests where id = (v_req->>'request_id')::uuid) <> 'vencida' then
    raise exception '9c) con el total cambiado la devolución debía vencer: %', v_r;
  end if;
  -- d) B2 y e) B5
  perform pg_temp.nobody();
  v_order := pg_temp.cash_order(t.closed, 3);
  perform pg_temp.as_owner(t.cashier, t.csess, 30);
  v_req := pg_temp.ask(v_order, 'customer_request');
  perform pg_temp.as_owner(t.owner, t.osess, 30);
  -- Desde P4c revertir también va en dos pasos: no se pide con otra solicitud pendiente.
  v_r := public.request_revert(jsonb_build_object('order_id', v_order, 'reason_code', 'marked_by_mistake'));
  if v_r->>'error' is distinct from 'invalid_state' or v_r->>'message' not like 'Ya hay una solicitud pendiente%' then
    raise exception '9d) no se revierte el cobro con una devolución pedida: %', v_r;
  end if;
  perform pg_temp.as_owner(t.cashier, t.csess, 30);
  v_r := pg_temp.decide(v_req, true);
  if v_r->>'error' is distinct from 'forbidden' then
    raise exception '9e) quien pidió no autoriza: %', v_r;
  end if;
  v_r := pg_temp.decide(v_req, false, 'El cliente se quedó con el pedido');
  if v_r->>'ok' <> 'true'
     or (select decided_by from public.refund_requests where id = (v_req->>'request_id')::uuid) <> t.cashier then
    raise exception '9e) quien pidió debía poder retirarla: %', v_r;
  end if;
  raise notice '9a-e) sin devolución a mano; la alerta a nombre de quien pidió; vence si cambia el total; sin revertir con una pedida; quien pidió la retira · ok';
end $$;
rollback;

-- f) B4 · personal de otra sucursal no ve la marca de la tarjeta.
begin;
do $$
declare
  v_owner  uuid := pg_temp.mk_owner();
  v_osess  uuid := pg_temp.sess(v_owner);
  v_branch uuid;
  v_other  uuid;
  v_order  uuid;
  v_row    public.orders%rowtype;
begin
  perform pg_temp.nobody();
  insert into public.branches (tenant_id, legal_entity_id, name)
  select b.tenant_id, b.legal_entity_id, 'PRUEBA otra sucursal ' || left(gen_random_uuid()::text, 8)
    from public.branches b where b.is_default
  returning id into v_branch;
  v_other := pg_temp.mk_staff_at(array['orders.view', 'payments.refund'], v_branch);
  v_order := pg_temp.cash_order(pg_temp.shift(v_owner, true), 5);
  perform pg_temp.as_owner(v_owner, v_osess, 30);
  perform pg_temp.ask(v_order, 'customer_request');
  select * into v_row from public.orders where id = v_order;
  if public.order_refund_request(v_row) is null then
    raise exception '9f) el dueño debía ver la marca';
  end if;
  perform pg_temp.as_owner(v_other, pg_temp.sess(v_other), 30);
  if public.order_refund_request(v_row) is not null then
    raise exception '9f) el personal de otra sucursal no debía ver la marca: %', public.order_refund_request(v_row);
  end if;
  raise notice '9f) la marca de la tarjeta solo para quien ve el pedido · ok';
end $$;
rollback;

-- g) B8 · un negocio no pide devoluciones de otro.
begin;
do $$
declare
  v_owner  uuid := pg_temp.mk_owner();
  v_osess  uuid := pg_temp.sess(v_owner);
  v_tenant uuid := gen_random_uuid();
  v_entity uuid := gen_random_uuid();
  v_branch uuid := gen_random_uuid();
  v_order  uuid;
  v_r      jsonb;
begin
  perform pg_temp.nobody();
  insert into public.tenants (id, slug, name) values (v_tenant, 'prueba-' || left(v_tenant::text, 8), 'PRUEBA otro negocio');
  insert into public.legal_entities (id, tenant_id, legal_name) values (v_entity, v_tenant, 'PRUEBA otra razón');
  insert into public.branches (id, tenant_id, legal_entity_id, name) values (v_branch, v_tenant, v_entity, 'PRUEBA sucursal B');
  insert into public.orders (customer_name, order_type, payment_method, payment_status, status, subtotal, total, branch_id)
  values ('PRUEBA otro negocio', 'para_llevar', 'transferencia', 'pagada', 'nueva', 9, 9, v_branch)
  returning id into v_order;
  perform pg_temp.as_owner(v_owner, v_osess, 30);
  v_r := pg_temp.ask(v_order, 'customer_request');
  if v_r->>'error' is distinct from 'not_found' then
    raise exception '9g) el dueño de un negocio no pide devoluciones de otro: %', v_r;
  end if;
  raise notice '9g) un negocio no pide devoluciones de otro · ok';
end $$;
rollback;

-- 10) P4c y P4d (migraciones 20261016049000 y 20261016049500):
--    a) deshacer una cancelación solo los primeros 30 minutos (42501 después);
--    b) por la API nadie borra pedidos, tampoco el dueño (R6);
--    c) revertir un cobro en efectivo va en dos pasos, no pausa la cocina y
--       cuenta en las alertas de caja a nombre de quien lo pidió;
--    d) borrar un gasto deja su foto en la bitácora (expenses.deleted).
begin;
create temp table t_p4c (owner uuid, osess uuid, cashier uuid, csess uuid, fresh uuid, stale uuid, rev uuid);
do $$
declare
  v_owner   uuid := pg_temp.mk_owner();
  v_cashier uuid := pg_temp.mk_staff(array['orders.view', 'orders.update_status', 'payments.confirm', 'cash.operate']);
  v_shift   uuid;
  v_fresh   uuid;
  v_stale   uuid;
  v_rev     uuid;
begin
  perform pg_temp.nobody();
  v_shift := pg_temp.shift(v_owner, true);
  -- Dos cancelados sin cobro: uno de recién y otro de hace 31 minutos.
  insert into public.orders (customer_name, order_type, payment_method, status, subtotal, total, branch_id,
                             cancel_kind, cancel_reason_code, state_changed_at)
  values ('PRUEBA deshacer', 'para_llevar', 'efectivo', 'cancelada', 3, 3, public.default_branch_id(),
          'cancel', 'customer_request', now())
  returning id into v_fresh;
  insert into public.orders (customer_name, order_type, payment_method, status, subtotal, total, branch_id,
                             cancel_kind, cancel_reason_code, state_changed_at)
  values ('PRUEBA deshacer tarde', 'para_llevar', 'efectivo', 'cancelada', 3, 3, public.default_branch_id(),
          'cancel', 'customer_request', now() - interval '31 minutes')
  returning id into v_stale;
  v_rev := pg_temp.cash_order(v_shift, 8);
  insert into t_p4c values (v_owner, pg_temp.sess(v_owner), v_cashier, pg_temp.sess(v_cashier), v_fresh, v_stale, v_rev);
end $$;
grant select on t_p4c to authenticated;
select pg_temp.as_owner(cashier, csess, 30) from t_p4c;
set local role authenticated;
do $$
declare t record;
begin
  select * into t from t_p4c;
  update public.orders set status = 'preparando' where id = t.fresh;
  begin
    update public.orders set status = 'preparando' where id = t.stale;
    raise exception '10a) se deshizo una cancelación de hace 31 minutos';
  exception when insufficient_privilege then null;
  end;
  if (select status from public.orders where id = t.fresh) <> 'preparando' then
    raise exception '10a) la cancelación de recién debía deshacerse';
  end if;
  raise notice '10a) deshacer una cancelación: sí a los pocos minutos, no después de 30 · ok';
end $$;
reset role;
select pg_temp.as_owner(owner, osess, 30) from t_p4c;
set local role authenticated;
do $$
declare t record; v_n int;
begin
  select * into t from t_p4c;
  begin
    delete from public.orders where id = t.rev;
    get diagnostics v_n = row_count;
    if v_n > 0 then
      raise exception '10b) el dueño borró un pedido por la API';
    end if;
  exception when insufficient_privilege then null;
  end;
  raise notice '10b) por la API nadie borra pedidos, tampoco el dueño · ok';
end $$;
reset role;
do $$
declare t record; v_req jsonb; v_r jsonb; v_who uuid;
begin
  select * into t from t_p4c;
  perform pg_temp.as_owner(t.cashier, t.csess, 30);
  v_req := public.request_revert(jsonb_build_object('order_id', t.rev, 'reason_code', 'marked_by_mistake'));
  if v_req->>'ok' <> 'true' then raise exception '10c) la caja no pudo pedir revertir: %', v_req; end if;
  -- La cocina sigue: revertir no pausa el pedido.
  perform pg_temp.nobody();
  update public.orders set status = 'preparando' where id = t.rev;
  perform pg_temp.as_owner(t.owner, t.osess, 30);
  v_r := pg_temp.decide(v_req, true);
  select v.person into v_who from public.cash_voids(now() - interval '1 minute') v
   where v.order_id = t.rev and v.kind = 'cobro_revertido';
  if v_r->>'ok' <> 'true' or (select payment_status from public.orders where id = t.rev) <> 'pendiente'
     or v_who is distinct from t.cashier then
    raise exception '10c) revertir en dos pasos: % / % / %', v_r, (select payment_status from public.orders where id = t.rev), v_who;
  end if;
  raise notice '10c) revertir en dos pasos: la cocina sigue y la alerta queda a nombre de quien lo pidió · ok';
end $$;
do $$
declare t record; v_exp uuid; v_audit jsonb;
begin
  select * into t from t_p4c;
  perform pg_temp.nobody();
  insert into public.expenses (scope, name, amount)
  values ('restaurante', 'PRUEBA gasto borrado', 12.5)
  returning id into v_exp;
  perform pg_temp.as_owner(t.owner, t.osess, 30);
  delete from public.expenses where id = v_exp;
  select detail into v_audit from public.audit_log
   where action = 'expenses.deleted' and target_id = v_exp::text order by id desc limit 1;
  if v_audit->'row'->>'name' is distinct from 'PRUEBA gasto borrado' then
    raise exception '10d) el gasto borrado debía quedar en la bitácora: %', v_audit;
  end if;
  raise notice '10d) borrar un gasto deja su foto en la bitácora · ok';
end $$;
rollback;

-- 11) F-35 (B9.1, migración 20261027020000): una devolución que nadie decide
--    vence sola a las 72 horas y libera su pedido; la reciente sigue
--    esperando; lo vencido ya no se decide y queda en la bitácora; por la API
--    nadie llama a la tarea.
begin;
do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  v_sess  uuid := pg_temp.sess(v_owner);
  v_shift uuid;
  v_old   uuid;
  v_new   uuid;
  v_req   jsonb;
  v_req2  jsonb;
  v_r     jsonb;
begin
  perform pg_temp.nobody();
  v_shift := pg_temp.shift(v_owner, true);
  v_old := pg_temp.cash_order(v_shift, 7);
  v_new := pg_temp.cash_order(v_shift, 5);
  perform pg_temp.as_owner(v_owner, v_sess, 30);
  v_req := pg_temp.ask(v_old, 'customer_request');
  v_req2 := pg_temp.ask(v_new, 'customer_request');
  if v_req->>'ok' <> 'true' or v_req2->>'ok' <> 'true' then
    raise exception '11) pedir las dos devoluciones: % / %', v_req, v_req2;
  end if;
  -- Como la tarea: sin sesión. La primera, pedida hace 73 horas.
  perform pg_temp.nobody();
  update public.refund_requests set requested_at = now() - interval '73 hours'
   where id = (v_req->>'request_id')::uuid;
  if public.refund_requests_expire() < 1 then
    raise exception '11) la tarea no venció nada';
  end if;
  if (select (status, decided_by is null, decided_at is not null, decision_note like 'Venció sin decisión%')
        from public.refund_requests where id = (v_req->>'request_id')::uuid)
       is distinct from ('vencida'::text, true, true, true)
     or (select status from public.refund_requests where id = (v_req2->>'request_id')::uuid) <> 'pendiente' then
    raise exception '11) la de 73 horas vence y la reciente sigue esperando';
  end if;
  if not exists (select 1 from public.audit_log where action = 'orders.refund_expired'
                  and target_id = v_old::text and actor is null
                  and detail->>'request_id' = v_req->>'request_id') then
    raise exception '11) el vencimiento no quedó en la bitácora';
  end if;
  -- El pedido queda libre: lo vencido ya no se decide y se puede pedir de nuevo.
  perform pg_temp.as_owner(v_owner, v_sess, 30);
  v_r := pg_temp.decide(v_req, true);
  if v_r->>'error' is distinct from 'invalid_state' then
    raise exception '11) decidir una devolución vencida debía ser invalid_state: %', v_r;
  end if;
  v_r := pg_temp.ask(v_old, 'customer_request');
  if v_r->>'ok' <> 'true' then
    raise exception '11) después de vencer, la devolución se pide de nuevo: %', v_r;
  end if;
  -- Por la API nadie la llama (solo la tarea, como postgres).
  set local role authenticated;
  begin
    perform public.refund_requests_expire();
    reset role;
    raise exception '11) el dueño llamó a la tarea por la API';
  exception when insufficient_privilege then
    reset role;
  end;
  raise notice '11) OK: lo pendiente de más de 72 horas vence y libera el pedido; lo reciente espera';
end $$;
rollback;
