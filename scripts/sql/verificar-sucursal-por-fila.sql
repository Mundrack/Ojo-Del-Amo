-- =====================================================================
-- F-158 · Un permiso de una sucursal no abre las otras (migración
-- 20261027330000, docs/02) · pruebas como postgres (CI). Cada bloque va en
-- una transacción que se deshace. Hoy hay una sola sucursal (el módulo de
-- sucursales está apagado): la falla era latente.
--
-- Se arma una segunda sucursal con su caja, un turno abierto por su
-- encargada y una alerta de caja de ella, y un rol propio con finance.view
-- y staff.manage solo en la matriz.
-- 1) Ese rol no ve el turno de la otra sucursal (ni en la tabla ni en el
--    resumen de turnos), ni la alerta (es de todo el negocio), ni la
--    asignación de rol ni la cuenta del personal de la otra sucursal; sí
--    las de la matriz.
-- 2) Contabilidad (finance.view en todo el negocio) sí ve el turno y la
--    alerta.
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
$$;
-- Una persona del personal con un rol: el del sistema o uno propio con esos
-- permisos en una sucursal; con el acuerdo de confidencialidad.
create or replace function pg_temp.mk_member(p_system_key text, p_keys text[], p_branch uuid) returns uuid
language plpgsql as $$
declare v_id uuid := gen_random_uuid(); v_role uuid; k text;
begin
  insert into auth.users (id, email) values (v_id, 'f158-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA F-158', 'f158-' || v_id || '@ci.test', 'active', false);
  if p_system_key is not null then
    v_role := (select id from public.roles where system_key = p_system_key limit 1);
  else
    insert into public.roles (name) values ('PRUEBA F-158 ' || v_id) returning id into v_role;
    foreach k in array p_keys loop
      insert into public.role_permissions (role_id, permission_key) values (v_role, k);
    end loop;
  end if;
  insert into public.staff_roles (user_id, role_id, branch_id) values (v_id, v_role, p_branch);
  insert into public.confidentiality_agreements (user_id, version)
  values (v_id, (select value #>> '{}' from public.app_settings where key = 'confidentiality_version'));
  return v_id;
end $$;
-- Lo que esa persona ve de la otra sucursal (p_other) y de la matriz:
-- turnos de la tabla, turnos del resumen, alertas, asignaciones y cuentas.
create or replace function pg_temp.seen(p_other uuid, p_other_cashier uuid, p_main_member uuid) returns text
language plpgsql as $$
declare v text;
begin
  v := (select count(*) from jsonb_array_elements(public.cash_sessions_overview()->'sessions') s
         where s->>'branch_name' = (select name from public.branches where id = p_other))::text || ' '
    || (select count(*) from jsonb_array_elements(public.cash_voids_report('{}'::jsonb)->'alerts') a
         where a->>'person' = (select coalesce(nullif(full_name, ''), email) from public.profiles
                                where id = p_other_cashier))::text || ' '
    || (select count(*) from jsonb_array_elements(public.staff_access_overview()->'assignments') a
         where a->>'user_id' = p_other_cashier::text)::text || ' '
    || (select count(*) from jsonb_array_elements(public.staff_access_overview()->'assignments') a
         where a->>'user_id' = p_main_member::text)::text;
  execute 'set local role authenticated';
  v := (select count(*) from public.cash_sessions where branch_id = p_other)::text || ' ' || v || ' '
    || (select count(*) from public.staff_members where user_id = p_other_cashier)::text || ' '
    || (select count(*) from public.staff_members where user_id = p_main_member)::text;
  execute 'reset role';
  return v;
end $$;

-- ---------------------------------------------------------------------
-- 1) y 2)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_main   uuid := (select id from public.branches where is_default limit 1);
  v_other  uuid;
  v_reg    uuid;
  v_cash   uuid;
  v_viewer uuid;
  v_member uuid;
  v_acc    uuid;
  v_r      jsonb;
  v        text;
begin
  insert into public.branches (legal_entity_id, name)
  select legal_entity_id, 'PRUEBA F-158 sucursal' from public.branches where id = v_main
  returning id into v_other;
  update public.module_switches set enabled = true where key = 'module_caja';
  insert into public.cash_registers (branch_id, name, kind, active)
  values (v_other, 'PRUEBA F-158 caja', 'pos', true) returning id into v_reg;
  v_cash := pg_temp.mk_member(null, array['cash.operate'], v_other);
  v_viewer := pg_temp.mk_member(null, array['finance.view', 'staff.manage'], v_main);
  v_member := pg_temp.mk_member('employee', null, v_main);
  v_acc := pg_temp.mk_member('accounting', null, null);
  perform pg_temp.as_user(v_cash);
  v_r := public.open_cash_session(jsonb_build_object('register_id', v_reg, 'opening_float', 50));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'PREPARACIÓN: no se abrió el turno en la otra sucursal: %', v_r;
  end if;
  insert into public.cash_alerts (kind, person_id, window_days, threshold, events, amount)
  values ('voids', v_cash, 7, 3, 4, 40);

  -- tabla · resumen · alerta · asignación ajena · asignación propia · cuenta ajena · cuenta propia
  perform pg_temp.as_user(v_viewer);
  v := pg_temp.seen(v_other, v_cash, v_member);
  if v <> '0 0 0 0 1 0 1' then
    raise exception 'FALLA 1: con permisos solo en la matriz debía ver lo de la matriz y nada de la otra sucursal: %', v;
  end if;
  raise notice 'OK 1: un permiso de la matriz no abre los turnos, las alertas ni el personal de otra sucursal';

  perform pg_temp.as_user(v_acc);
  v := split_part(pg_temp.seen(v_other, v_cash, v_member), ' ', 1) || ' '
    || split_part(pg_temp.seen(v_other, v_cash, v_member), ' ', 2) || ' '
    || split_part(pg_temp.seen(v_other, v_cash, v_member), ' ', 3);
  if v <> '1 1 1' then
    raise exception 'FALLA 2: Contabilidad (todo el negocio) debía ver el turno y la alerta de la otra sucursal: %', v;
  end if;
  raise notice 'OK 2: con finance.view de todo el negocio se ve el turno y la alerta de la otra sucursal';
end $$;
rollback;
