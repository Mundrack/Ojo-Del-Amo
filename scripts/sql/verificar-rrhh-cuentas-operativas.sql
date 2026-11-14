-- =====================================================================
-- RRHH administra las cuentas operativas (B9.3, auditoría final parte 6;
-- docs/25 §6.2) · pruebas como postgres (CI y npm run ci:local). Cada
-- bloque va en una transacción que se deshace.
--
-- La tabla del dueño (DR34) dice que RRHH crea y da de baja las cuentas
-- del personal, restablece las contraseñas de empleados y de encargados de
-- caja y da el permiso temporal de caja. La regla de D31 («nadie da más de
-- lo que tiene») se lo impedía porque RRHH no tiene los permisos de la
-- operación. Ahora un rol operativo (solo ver y crear pedidos, cambiar su
-- estado, confirmar cobros y operar la caja) lo da y lo administra quien
-- tiene staff.manage en ese alcance, sin tener esos permisos; los demás
-- roles siguen con la regla de D31.
--
-- 1) RRHH: crea cuentas de Empleado y de Encargado de caja, asigna esos
--    roles, restablece sus contraseñas y da el permiso temporal de caja;
--    no crea ni asigna Contabilidad ni le restablece la contraseña.
-- 2) Contabilidad: restablece la contraseña de un encargado de caja, no la
--    de un empleado, y no crea cuentas.
-- 3) staff.manage de una sola sucursal: da un rol operativo en esa
--    sucursal, no en todo el negocio.
-- 4) F-159 (migración 20261027340000): revocar un permiso temporal
--    programado lo quita; uno vigente termina ahora.
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
$$;
-- Una cédula válida (módulo 10) que no esté usada.
create or replace function pg_temp.cedula() returns text language plpgsql as $$
declare v text; s int; d int; i int;
begin
  loop
    v := '17' || (floor(random() * 6))::int::text || lpad((floor(random() * 1000000))::text, 6, '0');
    s := 0;
    for i in 1..9 loop
      d := substr(v, i, 1)::int * case when i % 2 = 1 then 2 else 1 end;
      s := s + case when d > 9 then d - 9 else d end;
    end loop;
    v := v || ((10 - s % 10) % 10)::text;
    exit when not exists (select 1 from public.staff_members where cedula = v);
  end loop;
  return v;
end $$;
-- Una persona del personal con un rol del sistema (p_branch null: todo el
-- negocio) o con un rol propio con esos permisos.
create or replace function pg_temp.mk_member(p_system_key text, p_branch uuid default null,
                                             p_keys text[] default null)
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid(); v_role uuid; k text;
begin
  insert into auth.users (id, email) values (v_id, 'cuentas-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (tenant_id, user_id, full_name, cedula, email, status, must_change_password)
  values (public.current_tenant_id(), v_id, 'CI cuentas', pg_temp.cedula(), 'cuentas-' || v_id || '@ci.test',
          'active', false);
  if p_system_key is not null then
    v_role := (select id from public.roles where system_key = p_system_key limit 1);
  else
    insert into public.roles (name) values ('CI cuentas ' || v_id) returning id into v_role;
    foreach k in array p_keys loop
      insert into public.role_permissions (role_id, permission_key) values (v_role, k);
    end loop;
  end if;
  insert into public.staff_roles (user_id, role_id, branch_id) values (v_id, v_role, p_branch);
  return v_id;
end $$;
create or replace function pg_temp.member_of(p_user uuid) returns uuid language sql as $$
  select id from public.staff_members where user_id = p_user;
$$;
create or replace function pg_temp.role_of(p_key text) returns uuid language sql as $$
  select id from public.roles where system_key = p_key limit 1;
$$;
create or replace function pg_temp.code(p jsonb) returns text language sql as $$
  select case when p->>'ok' = 'true' then 'ok' else coalesce(p->>'error', 'sin_error') end;
$$;
-- Lo que responde crear una cuenta con ese rol (en esa sucursal o en todo
-- el negocio).
create or replace function pg_temp.create_with(p_role uuid, p_branch uuid default null) returns text
language sql as $$
  select pg_temp.code(public.staff_account_authorize('create', jsonb_build_object(
    'full_name', 'CI cuenta nueva', 'email', 'nueva-' || gen_random_uuid() || '@ci.test',
    'cedula', pg_temp.cedula(), 'role_id', p_role, 'branch_id', p_branch)));
$$;
create or replace function pg_temp.reset_of(p_user uuid) returns text language sql as $$
  select pg_temp.code(public.staff_account_authorize('reset_password',
    jsonb_build_object('member_id', pg_temp.member_of(p_user))));
$$;

-- ---------------------------------------------------------------------
-- 1) RRHH
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_main uuid := (select id from public.branches where is_default limit 1);
  v_hr   uuid := pg_temp.mk_member('hr');
  v_emp  uuid := pg_temp.mk_member('employee');
  v_cash uuid := pg_temp.mk_member('cashier');
  v_acc  uuid := pg_temp.mk_member('accounting');
  v_new  uuid := gen_random_uuid();
  v      text;
begin
  insert into auth.users (id, email) values (v_new, 'cuentas-nueva-' || v_new || '@ci.test');
  update public.profiles set role = 'personal' where id = v_new;
  perform pg_temp.as_user(v_hr);
  v := pg_temp.create_with(pg_temp.role_of('employee')) || ' '
    || pg_temp.create_with(pg_temp.role_of('cashier')) || ' '
    || pg_temp.create_with(pg_temp.role_of('accounting'));
  if v <> 'ok ok forbidden' then
    raise exception 'FALLA 1: RRHH debía crear cuentas de Empleado y de Encargado de caja, no de Contabilidad: %', v;
  end if;
  v := pg_temp.code(public.assign_staff_role(jsonb_build_object('user_id', v_new, 'role_id', pg_temp.role_of('cashier'))))
    || ' ' || pg_temp.code(public.assign_staff_role(jsonb_build_object('user_id', v_new, 'role_id', pg_temp.role_of('accounting'))));
  if v <> 'ok forbidden' then
    raise exception 'FALLA 1: RRHH debía asignar Encargado de caja y no Contabilidad: %', v;
  end if;
  v := pg_temp.reset_of(v_emp) || ' ' || pg_temp.reset_of(v_cash) || ' ' || pg_temp.reset_of(v_acc);
  if v <> 'ok ok forbidden' then
    raise exception 'FALLA 1: RRHH debía restablecer la contraseña de un empleado y de un encargado de caja, no la de Contabilidad: %', v;
  end if;
  v := pg_temp.code(public.grant_temporary_permission(jsonb_build_object('user_id', v_emp, 'branch_id', v_main,
         'permission_key', 'cash.operate', 'starts_at', now(), 'ends_at', now() + interval '1 day',
         'reason', 'cubre un turno')));
  if v <> 'ok' then
    raise exception 'FALLA 1: RRHH debía dar el permiso temporal de caja: %', v;
  end if;
  raise notice 'OK 1: RRHH crea, asigna y restablece cuentas operativas y da el permiso temporal de caja; Contabilidad no';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) Contabilidad
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_acc  uuid := pg_temp.mk_member('accounting');
  v_emp  uuid := pg_temp.mk_member('employee');
  v_cash uuid := pg_temp.mk_member('cashier');
  v      text;
begin
  perform pg_temp.as_user(v_acc);
  v := pg_temp.reset_of(v_cash) || ' ' || pg_temp.reset_of(v_emp) || ' '
    || pg_temp.create_with(pg_temp.role_of('employee'));
  if v <> 'ok forbidden forbidden' then
    raise exception 'FALLA 2: Contabilidad debía restablecer solo la contraseña del encargado de caja y no crear cuentas: %', v;
  end if;
  raise notice 'OK 2: Contabilidad restablece la contraseña de un encargado de caja; no la de un empleado ni crea cuentas';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) staff.manage de una sola sucursal
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_main  uuid := (select id from public.branches where is_default limit 1);
  v_other uuid;
  v_boss  uuid;
  v       text;
begin
  insert into public.branches (legal_entity_id, name)
  select legal_entity_id, 'CI cuentas sucursal' from public.branches where id = v_main
  returning id into v_other;
  v_boss := pg_temp.mk_member(null, v_main, array['staff.manage', 'staff.reset_password']);
  perform pg_temp.as_user(v_boss);
  v := pg_temp.create_with(pg_temp.role_of('employee'), v_main) || ' '
    || pg_temp.create_with(pg_temp.role_of('employee'), v_other) || ' '
    || pg_temp.create_with(pg_temp.role_of('employee'));
  if v <> 'ok forbidden forbidden' then
    raise exception 'FALLA 3: con staff.manage de una sucursal debía dar un rol operativo solo en ella: %', v;
  end if;
  raise notice 'OK 3: staff.manage de una sucursal da roles operativos en ella, no en otra ni en todo el negocio';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) F-159: un permiso temporal programado y revocado no llega a valer
--    (antes le quedaba un segundo al llegar su inicio); uno vigente
--    termina al revocarlo.
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_main  uuid := (select id from public.branches where is_default limit 1);
  v_hr    uuid := pg_temp.mk_member('hr');
  v_emp   uuid := pg_temp.mk_member('employee');
  v_later uuid;
  v_now   uuid;
  v       text;
begin
  perform pg_temp.as_user(v_hr);
  v_later := (public.grant_temporary_permission(jsonb_build_object('user_id', v_emp, 'branch_id', v_main,
                'permission_key', 'cash.operate', 'starts_at', now() + interval '2 hours',
                'ends_at', now() + interval '1 day', 'reason', 'turno de mañana'))->>'id')::uuid;
  v_now := (public.grant_temporary_permission(jsonb_build_object('user_id', v_emp, 'branch_id', v_main,
              'permission_key', 'orders.create', 'starts_at', now() - interval '1 minute',
              'ends_at', now() + interval '1 day', 'reason', 'turno de hoy'))->>'id')::uuid;
  -- Las cuentas van en otra sentencia: la misma no ve lo que cambian sus funciones.
  v := pg_temp.code(public.revoke_temporary_permission(v_later)) || ' '
    || pg_temp.code(public.revoke_temporary_permission(v_now));
  v := v || ' ' || (select count(*) from public.temporary_grants where id = v_later) || ' '
    || (select count(*) from public.temporary_grants where id = v_now and ends_at <= now());
  if v <> 'ok ok 0 1' then
    raise exception 'FALLA 4: el permiso programado debía desaparecer y el vigente terminar ahora: %', v;
  end if;
  raise notice 'OK 4: revocar un permiso programado lo quita; uno vigente termina ahora';
end $$;
rollback;
