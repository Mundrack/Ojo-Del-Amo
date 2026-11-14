-- =====================================================================
-- F-154 · Supervisar la caja es otro permiso (cash.supervise; migración
-- 20261027290000, docs/02) · pruebas como postgres (CI). Cada bloque va en
-- una transacción que se deshace: la caja, el módulo encendido, las
-- cuentas y los turnos.
--
-- Hasta F-154, «dar permisos temporales de caja» (cash.grant_temporary,
-- que tiene RRHH) también autorizaba las salidas grandes, cerraba el turno
-- de otra persona y veía los turnos abiertos.
-- 1) RRHH da el permiso temporal, pero no autoriza ni cierra turnos ajenos
--    ni ve los turnos ni lo que espera autorización.
-- 2) Un rol propio con cash.supervise en la sucursal autoriza y cierra el
--    turno de otra persona (no el suyo).
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
$$;
-- Personal con un rol: el del sistema (p_system_key) o uno propio con esos
-- permisos en la sucursal principal.
create or replace function pg_temp.mk_member(p_system_key text, p_keys text[] default null)
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid(); v_role uuid; k text; v_branch uuid;
begin
  insert into auth.users (id, email) values (v_id, 'f154-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA F-154', 'f154-' || v_id || '@ci.test', 'active', false);
  if p_system_key is not null then
    v_role := (select id from public.roles where system_key = p_system_key limit 1);
  else
    insert into public.roles (name) values ('PRUEBA F-154 ' || v_id) returning id into v_role;
    foreach k in array p_keys loop
      insert into public.role_permissions (role_id, permission_key) values (v_role, k);
    end loop;
    v_branch := (select id from public.branches where is_default);
  end if;
  insert into public.staff_roles (user_id, role_id, branch_id) values (v_id, v_role, v_branch);
  return v_id;
end $$;
-- Una caja nueva en la sucursal principal, con la Caja encendida.
create or replace function pg_temp.mk_register() returns uuid language plpgsql as $$
declare v_id uuid;
begin
  update public.module_switches set enabled = true where key = 'module_caja';
  insert into public.cash_registers (branch_id, name, kind, active)
  values ((select id from public.branches where is_default), 'PRUEBA F-154 ' || gen_random_uuid(), 'pos', true)
  returning id into v_id;
  return v_id;
end $$;
create or replace function pg_temp.code(p jsonb) returns text language sql as $$
  select case when p->>'ok' = 'true' then 'ok' else coalesce(p->>'error', 'sin_error') end;
$$;
-- Un turno abierto con un retiro de 80 que espera autorización: devuelve
-- {session, movement}.
create or replace function pg_temp.pending(p_cashier uuid) returns jsonb language plpgsql as $$
declare v_r jsonb; v_s jsonb;
begin
  delete from public.app_settings where key = 'cash_approval_threshold';
  perform pg_temp.as_user(p_cashier);
  v_s := public.open_cash_session(jsonb_build_object('register_id', pg_temp.mk_register(), 'opening_float', 50));
  v_r := public.register_cash_movement(jsonb_build_object('kind', 'withdrawal', 'amount', 80, 'reason', 'PRUEBA F-154'));
  if v_s->>'ok' is distinct from 'true' or not coalesce((v_r->>'needs_approval')::boolean, false) then
    raise exception 'PREPARACIÓN: no quedó un retiro esperando autorización: % / %', v_s, v_r;
  end if;
  return jsonb_build_object('session', v_s->>'id', 'movement', v_r->>'id');
end $$;

-- ---------------------------------------------------------------------
-- 1) RRHH
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_cash uuid := pg_temp.mk_member(null, array['cash.operate']);
  v_hr   uuid := pg_temp.mk_member('hr');
  v_emp  uuid := pg_temp.mk_member('employee');
  v_p    jsonb := pg_temp.pending(v_cash);
  v      text;
begin
  perform pg_temp.as_user(v_hr);
  v := pg_temp.code(public.grant_temporary_permission(jsonb_build_object('user_id', v_emp,
         'branch_id', (select id from public.branches where is_default), 'permission_key', 'cash.operate',
         'starts_at', now(), 'ends_at', now() + interval '1 day', 'reason', 'cubre un turno')))
    || ' ' || pg_temp.code(public.decide_cash_movement(jsonb_build_object('id', v_p->>'movement', 'approve', true)))
    || ' ' || pg_temp.code(public.close_cash_session(jsonb_build_object('session_id', v_p->>'session',
                'counted', 50, 'note', 'cierre de prueba')))
    || ' ' || pg_temp.code(public.cash_sessions_overview())
    || ' ' || jsonb_array_length(public.my_cash_context()->'approvals');
  if v <> 'ok forbidden forbidden forbidden 0' then
    raise exception 'FALLA 1: RRHH debía dar el permiso temporal y nada más (autorizar, cerrar, ver turnos, pendientes): %', v;
  end if;
  raise notice 'OK 1: RRHH da el permiso temporal, pero no autoriza, no cierra turnos ajenos ni los ve';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) Quien supervisa la caja
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_cash uuid := pg_temp.mk_member(null, array['cash.operate']);
  v_sup  uuid := pg_temp.mk_member(null, array['cash.supervise']);
  v_p    jsonb := pg_temp.pending(v_cash);
  v      text;
begin
  perform pg_temp.as_user(v_sup);
  v := jsonb_array_length(public.my_cash_context()->'approvals') || ' '
    || pg_temp.code(public.cash_sessions_overview()) || ' '
    || pg_temp.code(public.decide_cash_movement(jsonb_build_object('id', v_p->>'movement', 'approve', true))) || ' '
    || pg_temp.code(public.close_cash_session(jsonb_build_object('session_id', v_p->>'session',
         'counted', 50, 'note', 'cierre de prueba')));
  if v <> '1 ok ok ok' then
    raise exception 'FALLA 2: con cash.supervise debía ver lo pendiente y los turnos, autorizar y cerrar el turno ajeno: %', v;
  end if;
  raise notice 'OK 2: quien supervisa la caja ve, autoriza y cierra el turno de otra persona';
end $$;
rollback;
