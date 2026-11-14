-- =====================================================================
-- Sonda nomina-7 · revisión del 29-oct, lente «Nómina (RRHH)»
--
-- P14, lo que faltaba probar con la RPC del panel (save_employee_leave):
--  a) maternidad de un mes entero, mixta sin porcentaje: toma el 25 % del
--     parámetro → 7,5 días del empleador (120,50);
--  b) paternidad de 10 días: el aviso de los 15 días;
--  c) los días del IESS al final del mes en días comerciales: 6 días de
--     calendario (23 al 28 de febrero) frente a 6 días (26 al 31 de marzo).
-- Personas sintéticas «PRUEBA …»; el módulo se enciende dentro de la
-- transacción. Todo se deshace.
--
-- Se corre SOLO con:
--   node ../herramientas-claude/sonda-rollback.mjs docs/dueno/informes/revision-2026-10-29/sondas/nomina-7.sql
-- =====================================================================

create temp table paso (ord serial, paso text, esperado text, obtenido text);
create or replace function pg_temp.p(p_paso text, p_esperado text, p_obtenido text) returns void language sql as $$
  insert into paso (paso, esperado, obtenido) values (p_paso, p_esperado, p_obtenido);
$$;
create or replace function pg_temp.mk(p_last text, p_id text) returns uuid language plpgsql as $$
declare v uuid;
begin
  insert into public.employees (branch_id, first_names, last_names, id_number, birth_date, hired_on)
  values ((select id from public.branches where is_default limit 1), 'PRUEBA', p_last, p_id, date '1992-01-01', date '2024-01-01')
  returning id into v;
  insert into public.employee_payroll (employee_id, base_salary, hours_per_week) values (v, 482, 40);
  return v;
end $$;
create or replace function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
declare v_factor uuid := gen_random_uuid(); v_session uuid := gen_random_uuid();
begin
  insert into auth.mfa_factors (id, user_id, friendly_name, factor_type, status, created_at, updated_at)
  values (v_factor, p_uid, 'PRUEBA ' || v_factor, 'totp', 'verified', now() - interval '48 hours', now());
  insert into auth.sessions (id, user_id, created_at, updated_at, factor_id, aal)
  values (v_session, p_uid, now(), now(), v_factor, 'aal2');
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2',
    'session_id', v_session,
    'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', floor(extract(epoch from now()))),
                            json_build_object('method', 'password', 'timestamp', floor(extract(epoch from now())))))::text,
    true);
end $$;

update public.module_switches set enabled = true where key = 'module_rrhh';

do $$
declare v_admin uuid := gen_random_uuid(); v_e uuid; v_r jsonb; v_run uuid; v_s uuid;
begin
  insert into auth.users (id, email) values (v_admin, 'prueba-nomina-' || v_admin || '@ci.test');
  update public.profiles set role = 'admin' where id = v_admin;
  perform pg_temp.as_user(v_admin);

  -- a) Maternidad de octubre entero (mixta, sin porcentaje).
  v_e := pg_temp.mk('P14 Maternidad', '9911100701');
  v_r := public.save_employee_leave(jsonb_build_object('employee_id', v_e, 'kind', 'maternidad',
           'starts_on', '2026-10-01', 'ends_on', '2026-10-31', 'paid_by', 'mixto'));
  perform pg_temp.p('a1 maternidad sin porcentaje', 'ok, mixto 25 %',
    (v_r->>'ok') || ', ' || (select paid_by || ' ' || trim_scale(employer_pct) || ' %' from public.employee_leaves where employee_id = v_e));
  insert into public.payroll_runs (period) values (date '2026-10-01') returning id into v_run;
  perform public.payroll_calculate_slip(v_run, v_e);
  select id into v_s from public.payroll_slips where run_id = v_run and employee_id = v_e;
  perform pg_temp.p('a2 rol de octubre: días y sueldo', '7.50 días, 120.50',
    (select paid_days::text || ' días, ' || gross::text from public.payroll_slips where id = v_s));

  -- b) Paternidad de 10 días.
  v_e := pg_temp.mk('P14 Paternidad', '9911100702');
  v_r := public.save_employee_leave(jsonb_build_object('employee_id', v_e, 'kind', 'paternidad',
           'starts_on', '2026-10-05', 'ends_on', '2026-10-14'));
  perform pg_temp.p('b paternidad de 10 días: aviso', 'aviso de 15 días', v_r->>'warnings');

  -- c) Enfermedad pagada por el IESS al final del mes (días comerciales).
  perform set_config('request.jwt.claims', '', true);
  v_e := pg_temp.mk('P14 IESS febrero', '9911100703');
  insert into public.employee_leaves (employee_id, kind, starts_on, ends_on, paid_by)
  values (v_e, 'enfermedad', date '2026-02-23', date '2026-02-28', 'iess');
  perform pg_temp.p('c1 IESS del 23 al 28 de febrero (6 días de calendario)', 'resta 8 días comerciales (el 28 vale 3)',
    'resta ' || trim_scale(30 - public.payroll_paid_units(v_e, date '2026-02-01', date '2026-02-28')) || ' días');
  v_e := pg_temp.mk('P14 IESS marzo', '9911100704');
  insert into public.employee_leaves (employee_id, kind, starts_on, ends_on, paid_by)
  values (v_e, 'enfermedad', date '2026-03-26', date '2026-03-31', 'iess');
  perform pg_temp.p('c2 IESS del 26 al 31 de marzo (6 días de calendario)', 'resta 5 días comerciales (el 31 vale 0)',
    'resta ' || trim_scale(30 - public.payroll_paid_units(v_e, date '2026-03-01', date '2026-03-31')) || ' días');
end $$;

select ord, paso, esperado, obtenido from paso order by ord;
