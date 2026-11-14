-- =====================================================================
-- F-156 · Contabilidad ve de la ficha solo los datos de nómina (docs/25
-- §6.2; migración 20261027310000, docs/02) · pruebas como postgres (CI).
-- Cada bloque va en una transacción que se deshace.
--
-- La tabla del dueño dice «Ficha del empleado: Contabilidad, solo datos de
-- nómina», pero su rol traía hr.view y las policies abrían las fichas, las
-- cargas y los permisos a payroll.*: leía la dirección, el teléfono, el
-- correo, el estado civil y la fecha de nacimiento de cada uno, la
-- discapacidad de sus cargas, la nota de cada permiso y la cédula y el
-- teléfono de todo el personal.
-- 1) Contabilidad: employees_overview trae la nómina (sueldo, cargas
--    contadas, edad) y no los datos personales; por la API no lee fichas,
--    cargas ni permisos; del personal ve solo a los encargados de caja (a
--    quienes restablece la contraseña) y a sí misma.
-- 2) RRHH: todo, como antes.
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
$$;
-- Una persona del personal con un rol del sistema, para todo el negocio, con
-- el acuerdo de confidencialidad aceptado.
create or replace function pg_temp.mk_member(p_system_key text) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'f156-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, cedula, email, phone, status, must_change_password)
  values (v_id, 'PRUEBA F-156 ' || p_system_key, '99' || lpad((floor(random() * 100000000))::text, 8, '0'),
          'f156-' || v_id || '@ci.test', '0990000000', 'active', false);
  insert into public.staff_roles (user_id, role_id)
  values (v_id, (select id from public.roles where system_key = p_system_key limit 1));
  insert into public.confidentiality_agreements (user_id, version)
  values (v_id, (select value #>> '{}' from public.app_settings where key = 'confidentiality_version'));
  return v_id;
end $$;
-- Una ficha con datos personales, una carga con discapacidad y un permiso
-- con nota.
create or replace function pg_temp.seed() returns uuid language plpgsql as $$
declare v_emp uuid;
begin
  update public.module_switches set enabled = true where key = 'module_rrhh';
  insert into public.employees (branch_id, first_names, last_names, id_number, birth_date, hired_on,
                                address, email, phone, marital_status, origin)
  values ((select id from public.branches where is_default), 'PRUEBA', 'F-156', '1710034065', date '1990-05-01',
          date '2024-01-02', 'Calle de prueba 1', 'f156-ficha@ci.test', '0991111111', 'casado', 'Quito')
  returning id into v_emp;
  insert into public.employee_payroll (employee_id, base_salary, hours_per_week) values (v_emp, 600, 40);
  insert into public.employee_dependents (employee_id, relationship, birth_date, disability)
  values (v_emp, 'hijo', date '2015-03-03', true);
  insert into public.employee_leaves (employee_id, kind, starts_on, ends_on, note)
  values (v_emp, 'enfermedad', date '2026-02-02', date '2026-02-03', 'PRUEBA F-156 nota');
  return v_emp;
end $$;
-- Lo que esa persona ve de la ficha sembrada en employees_overview.
create or replace function pg_temp.overview(p_emp uuid) returns jsonb language sql as $$
  select e from jsonb_array_elements(public.employees_overview()->'employees') e where e->>'id' = p_emp::text;
$$;
-- Lo que lee por la API: fichas, cargas y permisos sembrados, y personal.
create or replace function pg_temp.reads(p_emp uuid) returns text language plpgsql as $$
declare v text;
begin
  execute 'set local role authenticated';
  v := (select count(*) from public.employees where id = p_emp) || ' '
    || (select count(*) from public.employee_dependents where employee_id = p_emp) || ' '
    || (select count(*) from public.employee_leaves where employee_id = p_emp) || ' '
    || (select count(*) from public.staff_members where full_name like 'PRUEBA F-156%');
  execute 'reset role';
  return v;
end $$;

-- ---------------------------------------------------------------------
-- 1) y 2)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_acc  uuid := pg_temp.mk_member('accounting');
  v_hr   uuid := pg_temp.mk_member('hr');
  v_cash uuid := pg_temp.mk_member('cashier');
  v_emp  uuid := pg_temp.seed();
  v_row  jsonb;
  v      text;
begin
  perform pg_temp.mk_member('employee');

  perform pg_temp.as_user(v_acc);
  v_row := pg_temp.overview(v_emp);
  if v_row is null or (v_row->'payroll'->>'base_salary')::numeric is distinct from 600
     or (v_row->>'age')::int < 18 or v_row->>'id_number' is null
     or (v_row->>'dependents_profit_share')::int <> 1 then
    raise exception 'FALLA 1: Contabilidad debía ver la ficha con su nómina, la edad, la cédula y las cargas contadas: %', v_row;
  end if;
  if coalesce(v_row->>'address', v_row->>'phone', v_row->>'email', v_row->>'birth_date',
              v_row->>'marital_status', v_row->>'origin', v_row->>'gender') is not null then
    raise exception 'FALLA 1: Contabilidad no debía ver los datos personales de la ficha: %', v_row;
  end if;
  v := pg_temp.reads(v_emp);
  -- Del personal: la encargada de caja y ella misma (no RRHH ni el empleado).
  if v <> '0 0 0 2' then
    raise exception 'FALLA 1: por la API Contabilidad no debía leer fichas, cargas ni permisos, y del personal solo a quien atiende: %', v;
  end if;
  raise notice 'OK 1: Contabilidad ve la nómina de la ficha, no los datos personales; por la API, solo a quien atiende';

  perform pg_temp.as_user(v_hr);
  v_row := pg_temp.overview(v_emp);
  if v_row->>'address' is distinct from 'Calle de prueba 1' or v_row->>'birth_date' is null
     or v_row->>'phone' is null then
    raise exception 'FALLA 2: RRHH debía ver la ficha completa: %', v_row;
  end if;
  v := pg_temp.reads(v_emp);
  if v <> '1 1 1 4' then
    raise exception 'FALLA 2: RRHH debía leer la ficha, la carga, el permiso y a todo el personal: %', v;
  end if;
  raise notice 'OK 2: RRHH ve la ficha completa, como antes';
end $$;
rollback;
