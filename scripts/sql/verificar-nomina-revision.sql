-- =====================================================================
-- Revisión a detalle de la nómina (F-199, F-206) y la nómina como dice la
-- ley (F-293 a F-297) · pruebas como postgres (CI). Cada bloque va en una
-- transacción que se deshace.
--
-- 1) F-199: la tabla del IR 2026 es la oficial (NAC-DGERCGC25-00000043):
--    una base de 50 000 paga 5 821,25 y una de 120 000, 28 288,28; la
--    provisional quedó reemplazada.
-- 2) F-206: una jornada de 38 horas no se guarda (la parcial es de hasta 36);
--    las de 36 y 40, sí.
-- 3) F-293 (D65, migración 20261029250000): una enfermedad de 10 días sin
--    elegir quién paga se reparte (3 días el empleador, desde el 4.º el
--    IESS): 23 días pagados, 369,53 (482 × 23 / 30). Sin el arreglo, el
--    formulario y la base tomaban «Paga el empleador»: 30 días, 482,00.
-- 4) F-294 (D66, 20261029250000): las suspensiones de jornada de 2026 (2-ene,
--    26-jun y 20-nov) están cargadas, aprobadas y provisionales; 8 h el
--    20-nov son extraordinarias (32,13 = 482 × 8 × 2 / 240) y la nómina
--    guarda la versión y pide confirmarla; los plazos no se mueven
--    (is_holiday e is_business_day siguen igual).
-- 5) F-295 (guardia, pasa sin cambios): la marca «enfermedad catastrófica»
--    de la parte sensible, que cubre al trabajador o a una carga (casilla
--    única del formulario SRI-GP), da el tope de 100 canastas: 3 600,00 de
--    rebaja con 20 000 de gastos, frente a 1 331,32 con un hijo sin ella.
-- 6) F-296 (D67, 20261029255000): el salario digno cuenta las utilidades
--    del ejercicio anterior pagadas en el año, no las de la misma corrida
--    (MDT-2026-087, art. 5 e): 7 529,80 de ingreso y 270,20 de compensación
--    (sin el arreglo, 7 379,80 y 420,20); avisa el plazo del 31 de marzo y
--    cuándo no consta ese pago; la huella cambia si se paga después.
-- 6b) F-296 (D67, 20261029258000): la compensación del ejercicio 2025 vence
--    el 31-mar-2026 en el calendario (provisional, sin traslado) y nace solo
--    para el RUC que lleva contabilidad, antes que el pago de las utilidades.
-- 7) F-297 (20261029250000): la nómina avisa de una sucursal con personal y
--    sin cantón cuando su región tiene feriados locales cargados; con el
--    cantón elegido, o en una región sin listas locales, no.
-- 8) a 13) D114 (20261104100000), la nómina confirmada con la ley: el 30-abr
--    (D.E. 354), los fondos confirmados y las citas (8); enero sin retención
--    y el impuesto en 11 (9); las cargas del SRI por año (10, F-202); la
--    protección de quien mantiene a una persona con discapacidad (11,
--    F-204); la última mejor remuneración en la salida (12); el recargo del
--    eventual en la remuneración de la ficha, en la salida y en el IR (12b);
--    el tiempo de espera del IESS en las novedades (13). §4 acepta la lista
--    de D114.
-- 14) D115 (20261104105000): el formulario 107 de quien sale, a 30 días.
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
declare v_sess uuid := gen_random_uuid();
begin
  insert into auth.sessions (id, user_id, created_at, updated_at, aal) values (v_sess, p_uid, now(), now(), 'aal2');
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2', 'session_id', v_sess,
      'amr', jsonb_build_array(jsonb_build_object('method', 'password',
                                                   'timestamp', floor(extract(epoch from now())))))::text, true);
end $$;

-- Ayudantes de §3 a §7 (los de verificar-rrhh.sql; viven solo en esta sesión).
create or replace function pg_temp.mk_admin()
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'nomrev-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
create or replace function pg_temp.mk_emp(p_last text, p_id text, p_birth date, p_hired date, p_salary numeric)
returns uuid language plpgsql as $$
declare v_id uuid;
begin
  insert into public.employees (branch_id, first_names, last_names, id_number, birth_date, hired_on)
  values ((select id from public.branches where is_default limit 1), 'CI', p_last, p_id, p_birth, p_hired)
  returning id into v_id;
  insert into public.employee_payroll (employee_id, base_salary, hours_per_week) values (v_id, p_salary, 40);
  return v_id;
end $$;
-- Una marcación de un día, en hora de Ecuador.
create or replace function pg_temp.day_entry(p_emp uuid, p_day date, p_from time, p_to time)
returns void language sql as $$
  insert into public.time_entries (employee_id, branch_id, clock_in, clock_out, source)
  values (p_emp, (select branch_id from public.employees where id = p_emp),
          (p_day + p_from) at time zone 'America/Guayaquil',
          (case when p_to <= p_from then p_day + 1 else p_day end + p_to) at time zone 'America/Guayaquil', 'manual');
$$;

-- ---------------------------------------------------------------------
-- 1) F-199: la tabla del IR 2026
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_50  numeric := public.payroll_income_tax(50000, date '2026-06-01');
  v_120 numeric := public.payroll_income_tax(120000, date '2026-06-01');
begin
  if v_50 <> 5821.25 or v_120 <> 28288.28 then
    raise exception 'FALLA 1: el IR de 50 000 debía ser 5 821,25 (vino %) y el de 120 000, 28 288,28 (vino %)', v_50, v_120;
  end if;
  if (select count(*) from public.legal_parameter_versions
       where key = 'ir_table' and scope = 'EC' and status = 'approved' and applies_from = date '2026-01-01'
         and not provisional and source_url like 'https://www.sri.gob.ec/%') <> 1 then
    raise exception 'FALLA 1: la versión aprobada debía ser la oficial, con su fuente';
  end if;
  raise notice 'OK 1: la tabla del IR 2026 es la oficial (50 000 → 5 821,25; 120 000 → 28 288,28)';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) F-206: la jornada parcial es de hasta 36 horas
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := gen_random_uuid();
  v_main  uuid := (select id from public.branches where is_default limit 1);
  v_r     jsonb;
  v_hours int;
begin
  insert into auth.users (id, email) values (v_admin, 'nomrev-' || v_admin || '@ci.test');
  update public.profiles set role = 'admin' where id = v_admin;
  update public.module_switches set enabled = true where key = 'module_rrhh';
  perform pg_temp.as_user(v_admin);
  v_r := public.save_employee(jsonb_build_object('branch_id', v_main, 'first_names', 'CI', 'last_names', 'Jornada 38',
           'id_type', 'pasaporte', 'id_number', 'CINOM38', 'birth_date', '1990-01-01', 'hired_on', '2026-01-05',
           'base_salary', 600, 'hours_per_week', 38));
  if v_r->>'error' is distinct from 'invalid_input' or v_r->>'message' not like 'Una jornada parcial es de hasta 36%' then
    raise exception 'FALLA 2: una jornada de 38 horas no debía guardarse: %', v_r;
  end if;
  foreach v_hours in array array[36, 40] loop
    v_r := public.save_employee(jsonb_build_object('branch_id', v_main, 'first_names', 'CI',
             'last_names', 'Jornada ' || v_hours, 'id_type', 'pasaporte', 'id_number', 'CINOM' || v_hours,
             'birth_date', '1990-01-01', 'hired_on', '2026-01-05', 'base_salary', 600, 'hours_per_week', v_hours));
    if v_r->>'ok' is distinct from 'true' then
      raise exception 'FALLA 2: una jornada de % horas debía guardarse: %', v_hours, v_r;
    end if;
  end loop;
  raise notice 'OK 2: la jornada parcial es de hasta 36 horas; la completa, de 40';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) F-293 (D65): la enfermedad se registra repartida por omisión
-- ---------------------------------------------------------------------
begin;
set local session_replication_role = replica;
delete from public.payroll_lines;
delete from public.payroll_slips;
delete from public.payroll_adjustments;
delete from public.payroll_runs;
set local session_replication_role = origin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_e     uuid;
  v_r     jsonb;
  v_run   uuid;
  v_slip  public.payroll_slips%rowtype;
begin
  -- El reparto de la ley va primero (es la omisión) y las tres opciones siguen.
  if public.leave_payers()->'enfermedad' is distinct from '["iess", "empleador", "mixto"]'::jsonb then
    raise exception 'FALLA 3: para la enfermedad, el reparto («iess») debía ir primero: %',
      public.leave_payers()->'enfermedad';
  end if;
  update public.module_switches set enabled = true where key = 'module_rrhh';
  perform pg_temp.as_user(v_admin);
  v_e := pg_temp.mk_emp('Enfermedad F293', '9900002931', date '1990-01-01', date '2024-01-01', 482);
  -- Lo que trae el formulario: sin elegir quién paga.
  v_r := public.save_employee_leave(jsonb_build_object('employee_id', v_e, 'kind', 'enfermedad',
           'starts_on', '2026-10-05', 'ends_on', '2026-10-14'));
  if v_r->>'ok' is distinct from 'true' or jsonb_array_length(v_r->'ids') is distinct from 2
     or not exists (select 1 from public.employee_leaves where employee_id = v_e and paid_by = 'empleador'
                     and starts_on = date '2026-10-05' and ends_on = date '2026-10-07')
     or not exists (select 1 from public.employee_leaves where employee_id = v_e and paid_by = 'iess'
                     and starts_on = date '2026-10-08' and ends_on = date '2026-10-14')
     or not (v_r->'warnings')
            ? 'Los primeros 3 días de enfermedad los paga el empleador (100 %); desde el día 4, el IESS.' then
    raise exception 'FALLA 3: sin elegir quién paga, la enfermedad de 10 días no se repartió: %', v_r;
  end if;
  insert into public.payroll_runs (period) values (date '2026-10-01') returning id into v_run;
  perform public.payroll_calculate_slip(v_run, v_e);
  select * into strict v_slip from public.payroll_slips where run_id = v_run and employee_id = v_e;
  if v_slip.paid_days is distinct from 23 or v_slip.gross is distinct from 369.53 then
    raise exception 'FALLA 3: la enfermedad repartida debía pagar 23 días (369,53); pagó % días (%)',
      v_slip.paid_days, v_slip.gross;
  end if;
  -- La pantalla recibe los días y la parte del empleador para la etiqueta.
  v_r := public.employee_schedule_overview(jsonb_build_object('employee_id', v_e, 'month', '2026-10-01'));
  if v_r->>'ok' is distinct from 'true' or (v_r->>'sick_employer_days')::numeric is distinct from 3
     or (v_r->>'sick_employer_pct')::numeric is distinct from 100 then
    raise exception 'FALLA 3: los horarios no mandan los días de enfermedad del empleador: %', v_r - 'entries';
  end if;
  raise notice 'OK 3: la enfermedad se reparte por omisión (3 días el empleador; 23 días pagados, 369,53)';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) F-294 (D66): las suspensiones de jornada de 2026
-- ---------------------------------------------------------------------
begin;
set local session_replication_role = replica;
delete from public.payroll_lines;
delete from public.payroll_slips;
delete from public.payroll_adjustments;
delete from public.payroll_runs;
set local session_replication_role = origin;
update public.employees set status = 'terminated', terminated_on = hired_on where status = 'active';
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_v     public.legal_parameter_versions%rowtype;
  v_c     jsonb;
  v_e     uuid;
  v_r     jsonb;
  v_run   uuid;
begin
  -- La versión 2026: aprobada, provisional y con su fuente oficial. Desde
  -- D114 (20261104100000) la lista también trae el 30-abr (D.E. 354; lo
  -- prueba §8): aquí basta que tenga los tres días de D66.
  select * into v_v from public.legal_parameter_versions
   where key = 'work_suspension_days' and scope = 'EC' and status = 'approved' and applies_from = date '2026-01-01';
  if v_v.id is null or not v_v.provisional or v_v.source_url not like 'https://%'
     or not (v_v.value @> '["2026-01-02", "2026-06-26", "2026-11-20"]'::jsonb)
     or public.legal_param('work_suspension_days', date '2026-11-20') is distinct from v_v.value then
    raise exception 'FALLA 4: falta la versión 2026 de las suspensiones de jornada (aprobada, provisional y con fuente): %',
      to_jsonb(v_v);
  end if;
  -- Los plazos no se mueven: para el calendario, el 20-nov sigue siendo hábil.
  if public.is_holiday(date '2026-11-20') or not public.is_business_day(date '2026-11-20') then
    raise exception 'FALLA 4: la suspensión movió los plazos (is_holiday o is_business_day cambiaron)';
  end if;
  -- Para las horas, los tres días son no laborables; el 19-nov, no.
  if not public.is_non_working_day(date '2026-11-20', 'EC-sierra')
     or not public.is_non_working_day(date '2026-01-02', 'EC')
     or not public.is_non_working_day(date '2026-06-26', 'EC-costa')
     or public.is_non_working_day(date '2026-11-19', 'EC') then
    raise exception 'FALLA 4: is_non_working_day no reconoce las suspensiones de 2026';
  end if;
  v_c := public.classify_work_hours('2026-11-20 08:00-05', '2026-11-20 16:00-05', null, '{6,7}', 'EC-sierra');
  if (v_c->>'extraordinary')::numeric is distinct from 8 or (v_c->>'ordinary')::numeric is distinct from 0 then
    raise exception 'FALLA 4: 8 h el 20-nov-2026 debían ser extraordinarias: %', v_c;
  end if;
  update public.module_switches set enabled = true where key = 'module_rrhh';
  perform pg_temp.as_user(v_admin);
  v_e := pg_temp.mk_emp('Suspension F294', '9900002941', date '1990-01-01', date '2024-01-01', 482);
  perform pg_temp.day_entry(v_e, date '2026-11-20', '08:00', '16:00');
  v_r := public.employee_month_hours(v_e, date '2026-11-01');
  if (v_r->>'extraordinary')::numeric is distinct from 8 or (v_r->>'ordinary')::numeric is distinct from 0 then
    raise exception 'FALLA 4: la marcación del 20-nov no salió extraordinaria: %', v_r;
  end if;
  -- La nómina de noviembre (aún no empieza: se abre directo y se calcula).
  insert into public.payroll_runs (period) values (date '2026-11-01') returning id into v_run;
  v_r := public.calculate_payroll(jsonb_build_object('run_id', v_run));
  if v_r->>'ok' is distinct from 'true'
     or (select params->'work_suspension_days@EC'->>'id' from public.payroll_runs where id = v_run)
        is distinct from v_v.id::text then
    raise exception 'FALLA 4: la nómina no guardó la versión de las suspensiones: %', v_r;
  end if;
  if (select l.amount from public.payroll_lines l join public.payroll_slips s on s.id = l.slip_id
       where s.run_id = v_run and s.employee_id = v_e and l.concept = 'extraordinary') is distinct from 32.13 then
    raise exception 'FALLA 4: las 8 h del 20-nov debían pagar 32,13 de horas extraordinarias';
  end if;
  if not exists (select 1 from jsonb_array_elements(public.payroll_pending_notices(v_run)) n
                  where n->>'key' = 'work_suspension_days') then
    raise exception 'FALLA 4: la nómina de noviembre no pide confirmar las suspensiones: %',
      public.payroll_pending_notices(v_run);
  end if;
  raise notice 'OK 4: el 20-nov-2026 es no laborable para las horas (32,13) y hábil para los plazos';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 5) F-295: la enfermedad catastrófica del trabajador o de una carga.
--    GUARDIA: pasa sin cambios en la base, y así se escribió. La revisión
--    creyó que faltaba el tope de 100 canastas; ya salía con la marca de la
--    parte sensible, que es la casilla única del formulario SRI-GP
--    («trabajador o sus cargas familiares»). Lo que se corrigió es la
--    etiqueta y la guía del panel (docs/41, F-295).
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_e uuid;
  v_r jsonb;
begin
  v_e := pg_temp.mk_emp('Catastrofica F295', '9900002951', date '1985-01-01', date '2020-01-01', 3000);
  insert into public.employee_dependents (employee_id, relationship, birth_date) values (v_e, 'hijo', date '2016-05-01');
  -- Un hijo: 9 canastas (9 × 821,80 = 7 396,20; el 18 %, 1 331,32).
  v_r := public.ir_personal_expense_rebate(v_e, 20000, date '2026-10-01', date '2026-10-31');
  if (v_r->>'rebate')::numeric is distinct from 1331.32 or (v_r->>'baskets')::numeric is distinct from 9 then
    raise exception 'FALLA 5: un hijo y 20 000 de gastos debían dar 9 canastas (1 331,32): %', v_r;
  end if;
  -- Con la marca: 100 canastas (82 180 > 20 000; el 18 % de 20 000, 3 600,00).
  insert into public.employee_sensitive (employee_id, catastrophic_illness) values (v_e, true);
  v_r := public.ir_personal_expense_rebate(v_e, 20000, date '2026-10-01', date '2026-10-31');
  if (v_r->>'rebate')::numeric is distinct from 3600.00 or (v_r->>'baskets')::numeric is distinct from 100
     or v_r->>'special' is distinct from 'true' then
    raise exception 'FALLA 5: la enfermedad catastrófica (del trabajador o de una carga) debía dar 100 canastas: %', v_r;
  end if;
  raise notice 'OK 5: la marca de enfermedad catastrófica da las 100 canastas (3 600,00)';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 6) F-296 (D67): el salario digno con las utilidades del ejercicio anterior
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_le    uuid;
  v_le2   uuid;
  v_b     uuid;
  v_x     uuid;
  v_y     uuid;
  v_prev  uuid;
  v_run   uuid;
  v_run2  uuid;
  v_r     jsonb;
  v_l     public.profit_sharing_lines%rowtype;
  v_pr    public.profit_sharing_runs%rowtype;
begin
  update public.module_switches set enabled = true where key = 'module_rrhh';
  perform pg_temp.as_user(v_admin);
  -- Salario digno de prueba para 2026 (650), como las pruebas de G13.
  insert into public.legal_parameter_versions (key, scope, value, applies_from, applies_to, legal_basis, status,
    provisional, justification, approved_at)
  values ('dignified_wage', 'EC', '650'::jsonb, date '2026-01-01', date '2026-12-31', 'Prueba', 'approved', false,
    'Prueba de la CI', now());
  -- Un RUC que lleva contabilidad, con X todo 2026 (482, desde 2024, sin cargas).
  insert into public.legal_entities (legal_name, keeps_books) values ('CI F-296 A', true) returning id into v_le;
  insert into public.branches (legal_entity_id, name, address, city)
  values (v_le, 'CI F-296 A', 'Calle 6', 'Quito') returning id into v_b;
  v_x := pg_temp.mk_emp('SalarioDigno X', '9900002961', date '1990-01-01', date '2024-01-01', 482);
  update public.employees set branch_id = v_b where id = v_x;
  -- Sus utilidades de 2025, pagadas el 10-abr-2026 (300 a X).
  set local session_replication_role = replica;
  insert into public.profit_sharing_runs (legal_entity_id, fiscal_year, profit_base, profit_source_note, status, paid_on)
  values (v_le, 2025, 2000, 'Formulario 101 de prueba', 'paid', date '2026-04-10') returning id into v_prev;
  insert into public.profit_sharing_lines (run_id, employee_id, snapshot, share_total, sd_compensation)
  values (v_prev, v_x, '{}', 300, 0);
  set local session_replication_role = origin;
  -- Las de 2026 (base 1 000: X recibe 150). Ganado 5 784,00 + D13 482,00 +
  -- D14 482,00 + fondos 481,80 + utilidades de 2025 300,00 = 7 529,80; meta
  -- 650 × 12 = 7 800,00; compensación 270,20 (con las de la misma corrida,
  -- como antes de D67: 7 379,80 y 420,20).
  v_r := public.create_profit_sharing_run(jsonb_build_object('legal_entity_id', v_le, 'fiscal_year', 2026,
           'profit_base', 1000, 'profit_source_note', 'formulario 101 de prueba'));
  v_run := (v_r->>'id')::uuid;
  select * into strict v_l from public.profit_sharing_lines where run_id = v_run and employee_id = v_x;
  if v_r->>'ok' is distinct from 'true' or v_l.share_total is distinct from 150.00
     or v_l.sd_income is distinct from 7529.80 or v_l.sd_target is distinct from 7800.00
     or v_l.sd_compensation is distinct from 270.20
     or (v_l.sd_components->>'profit_share')::numeric is distinct from 300
     or (v_l.sd_components->>'profit_share_year')::int is distinct from 2025 then
    raise exception 'FALLA 6: el ingreso debía llevar las utilidades de 2025 pagadas en 2026 (7 529,80; 270,20): %',
      to_jsonb(v_l) - 'snapshot';
  end if;
  select * into v_pr from public.profit_sharing_runs where id = v_run;
  if not v_pr.params ? 'dignified_wage_payment_deadline'
     or not exists (select 1 from jsonb_array_elements_text(v_pr.warnings) w
                     where w like 'La compensación del salario digno se paga hasta el 31/03/2027%')
     or exists (select 1 from jsonb_array_elements_text(v_pr.warnings) w where w like 'Salario digno: no consta%') then
    raise exception 'FALLA 6: faltó el plazo del 31 de marzo o sobró el aviso de utilidades: % / %',
      v_pr.params ? 'dignified_wage_payment_deadline', v_pr.warnings;
  end if;
  -- Si esas utilidades de 2025 no constan pagadas, la corrida queda vieja y,
  -- al recalcular, el ingreso no las lleva (570,20) y lo avisa.
  set local session_replication_role = replica;
  update public.profit_sharing_runs set status = 'approved', paid_on = null where id = v_prev;
  set local session_replication_role = origin;
  if v_pr.inputs_fingerprint = public.profit_sharing_inputs_fingerprint(v_run) then
    raise exception 'FALLA 6: cambiar el pago de las utilidades anteriores no cambió la huella';
  end if;
  v_r := public.calculate_profit_sharing(jsonb_build_object('run_id', v_run));
  select * into strict v_l from public.profit_sharing_lines where run_id = v_run and employee_id = v_x;
  select * into v_pr from public.profit_sharing_runs where id = v_run;
  if v_r->>'ok' is distinct from 'true' or v_l.sd_compensation is distinct from 570.20
     or not exists (select 1 from jsonb_array_elements_text(v_pr.warnings) w
                     where w like 'Salario digno: no consta un pago de utilidades de 2025 hecho en 2026 por este RUC%') then
    raise exception 'FALLA 6: sin el pago de 2025, debía dar 570,20 y avisar: % / %', v_l.sd_compensation, v_pr.warnings;
  end if;
  -- Unas utilidades de 2025 pagadas el 20-dic-2025 no son «pagadas en 2026».
  set local session_replication_role = replica;
  update public.profit_sharing_runs set status = 'paid', paid_on = date '2025-12-20' where id = v_prev;
  set local session_replication_role = origin;
  v_r := public.calculate_profit_sharing(jsonb_build_object('run_id', v_run));
  if (select sd_compensation from public.profit_sharing_lines where run_id = v_run and employee_id = v_x)
     is distinct from 570.20 then
    raise exception 'FALLA 6: contó utilidades pagadas fuera del año';
  end if;
  -- Otro RUC sin utilidades de 2025: avisa que no consta su pago.
  insert into public.legal_entities (legal_name, keeps_books) values ('CI F-296 B', true) returning id into v_le2;
  insert into public.branches (legal_entity_id, name, address, city)
  values (v_le2, 'CI F-296 B', 'Calle 6B', 'Quito') returning id into v_b;
  v_y := pg_temp.mk_emp('SalarioDigno Y', '9900002962', date '1990-01-01', date '2024-01-01', 482);
  update public.employees set branch_id = v_b where id = v_y;
  v_r := public.create_profit_sharing_run(jsonb_build_object('legal_entity_id', v_le2, 'fiscal_year', 2026,
           'profit_base', 1000, 'profit_source_note', 'formulario 101 de prueba'));
  v_run2 := (v_r->>'id')::uuid;
  if (select sd_compensation from public.profit_sharing_lines where run_id = v_run2 and employee_id = v_y)
       is distinct from 570.20
     or not exists (select 1 from jsonb_array_elements_text((select warnings from public.profit_sharing_runs
                                                               where id = v_run2)) w
                     where w like 'Salario digno: no consta un pago de utilidades de 2025 hecho en 2026 por este RUC%') then
    raise exception 'FALLA 6: el RUC sin utilidades de 2025 debía dar 570,20 y avisar: %',
      (select warnings from public.profit_sharing_runs where id = v_run2);
  end if;
  raise notice 'OK 6: el salario digno cuenta las utilidades de 2025 pagadas en 2026 (270,20) y avisa el 31 de marzo';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 6b) F-296 (D67, 20261029258000): la compensación del salario digno en el
--     calendario de obligaciones
-- ---------------------------------------------------------------------
begin;
delete from public.compliance_settings;
update public.compliance_obligations set receipt_id = null;
delete from public.compliance_receipts;
delete from public.compliance_obligations;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_le    uuid;
  v_le2   uuid;
  v_b     uuid;
  v_e     uuid;
  v_d     jsonb;
begin
  update public.module_switches set enabled = true where key in ('module_rrhh', 'module_declaraciones');
  perform pg_temp.as_user(v_admin);
  -- Un RUC que lleva contabilidad y otro que no, cada uno con una persona
  -- desde 2024.
  insert into public.legal_entities (legal_name, ruc, keeps_books) values ('CI F-296 calendario A', '9900002961001', true)
  returning id into v_le;
  insert into public.branches (legal_entity_id, name, address, city)
  values (v_le, 'CI F-296 calendario A', 'Calle 6c', 'Quito') returning id into v_b;
  v_e := pg_temp.mk_emp('Calendario F296 A', '9900002963', date '1990-01-01', date '2024-01-01', 482);
  update public.employees set branch_id = v_b where id = v_e;
  insert into public.legal_entities (legal_name, ruc, keeps_books) values ('CI F-296 calendario B', '9900002962001', false)
  returning id into v_le2;
  insert into public.branches (legal_entity_id, name, address, city)
  values (v_le2, 'CI F-296 calendario B', 'Calle 6d', 'Quito') returning id into v_b;
  v_e := pg_temp.mk_emp('Calendario F296 B', '9900002964', date '1990-01-01', date '2024-01-01', 482);
  update public.employees set branch_id = v_b where id = v_e;
  -- El ejercicio 2025 vence el 31-mar-2026, provisional (el acuerdo de cada
  -- año confirma la fecha) y sin traslado, como el pago de las utilidades.
  v_d := public.compliance_dates('dignified_wage_payment', v_le, null, date '2025-01-01');
  if v_d->>'period_start' is distinct from '2025-01-01' or v_d->>'period_end' is distinct from '2025-12-31'
     or v_d->>'nominal_due_on' is distinct from '2026-03-31' or v_d->>'due_on' is distinct from '2026-03-31'
     or v_d->'rule'->>'param' is distinct from 'dignified_wage_payment_deadline'
     or (v_d->'rule'->>'provisional')::boolean is distinct from true then
    raise exception 'FALLA 6b: la compensación del ejercicio 2025 debía vencer el 31-mar-2026 (provisional): %', v_d;
  end if;
  -- El calendario de 2026: la obligación nace para el RUC con contabilidad,
  -- no para el otro, y antes que el pago de las utilidades (15-abr).
  insert into public.compliance_settings (tenant_id, start_on, email_reminders)
  values (public.current_tenant_id(), date '2026-01-01', false);
  perform public.compliance_sync(date '2026-01-01', date '2026-12-31');
  if not exists (select 1 from public.compliance_obligations
                  where legal_entity_id = v_le and kind = 'dignified_wage_payment' and period_start = date '2025-01-01'
                    and due_on = date '2026-03-31' and status = 'pending')
     or exists (select 1 from public.compliance_obligations
                 where legal_entity_id = v_le2 and kind = 'dignified_wage_payment')
     or (select due_on from public.compliance_obligations
          where legal_entity_id = v_le and kind = 'profit_sharing_payment' and period_start = date '2025-01-01')
        is distinct from date '2026-04-15' then
    raise exception 'FALLA 6b: el calendario de 2026 debía tener la compensación (31-mar) solo del RUC con contabilidad: %',
      (select jsonb_agg(jsonb_build_object('kind', kind, 'ruc', legal_entity_id = v_le, 'due_on', due_on))
         from public.compliance_obligations
        where legal_entity_id in (v_le, v_le2) and kind in ('dignified_wage_payment', 'profit_sharing_payment'));
  end if;
  raise notice 'OK 6b: la compensación del salario digno vence el 31-mar en el calendario, solo si el RUC lleva contabilidad';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 7) F-297: la sucursal con personal y sin cantón de feriados locales
-- ---------------------------------------------------------------------
begin;
set local session_replication_role = replica;
delete from public.payroll_lines;
delete from public.payroll_slips;
delete from public.payroll_adjustments;
delete from public.payroll_runs;
set local session_replication_role = origin;
update public.employees set status = 'terminated', terminated_on = hired_on where status = 'active';
do $$
declare
  c_warn  constant text := 'La sucursal CI F-297 no tiene cantón de feriados locales%';
  v_admin uuid := pg_temp.mk_admin();
  v_le    uuid;
  v_b     uuid;
  v_e     uuid;
  v_run   uuid;
  v_r     jsonb;
begin
  -- Lo que la prueba supone de la base: la sierra tiene feriados locales en
  -- octubre de 2026 (Quito) y la costa no.
  if not exists (select 1 from public.legal_parameter_versions v
                  where v.key = 'local_holidays' and v.status = 'approved' and v.scope like 'EC-sierra-%'
                    and v.applies_from <= date '2026-10-31' and coalesce(v.applies_to, 'infinity'::date) >= date '2026-10-01')
     or exists (select 1 from public.legal_parameter_versions v
                 where v.key = 'local_holidays' and v.status = 'approved' and v.scope like 'EC-costa-%'
                   and v.applies_from <= date '2026-10-31' and coalesce(v.applies_to, 'infinity'::date) >= date '2026-10-01') then
    raise exception 'FALLA 7 (lo que supone): la sierra debía tener feriados locales en octubre de 2026 y la costa no';
  end if;
  update public.module_switches set enabled = true where key = 'module_rrhh';
  perform pg_temp.as_user(v_admin);
  insert into public.legal_entities (legal_name) values ('CI F-297') returning id into v_le;
  insert into public.branches (legal_entity_id, name, address, city)
  values (v_le, 'CI F-297', 'Calle 7', 'Quito') returning id into v_b;
  v_e := pg_temp.mk_emp('Canton F297', '9900002971', date '1990-01-01', date '2024-01-01', 482);
  update public.employees set branch_id = v_b where id = v_e;
  insert into public.payroll_runs (period) values (date '2026-10-01') returning id into v_run;
  v_r := public.calculate_payroll(jsonb_build_object('run_id', v_run));
  if v_r->>'ok' is distinct from 'true'
     or not exists (select 1 from jsonb_array_elements_text((select warnings from public.payroll_runs where id = v_run)) w
                     where w like c_warn) then
    raise exception 'FALLA 7: la sucursal sin cantón en la sierra no avisó: % / %', v_r,
      (select warnings from public.payroll_runs where id = v_run);
  end if;
  -- Con el cantón elegido, no avisa.
  update public.branches set holiday_canton = 'quito' where id = v_b;
  v_r := public.calculate_payroll(jsonb_build_object('run_id', v_run));
  if v_r->>'ok' is distinct from 'true'
     or exists (select 1 from jsonb_array_elements_text((select warnings from public.payroll_runs where id = v_run)) w
                 where w like c_warn) then
    raise exception 'FALLA 7: con el cantón elegido siguió el aviso';
  end if;
  -- En una región sin listas de feriados locales (la costa), tampoco.
  update public.branches set holiday_canton = null, labor_region = 'costa' where id = v_b;
  v_r := public.calculate_payroll(jsonb_build_object('run_id', v_run));
  if v_r->>'ok' is distinct from 'true'
     or exists (select 1 from jsonb_array_elements_text((select warnings from public.payroll_runs where id = v_run)) w
                 where w like c_warn) then
    raise exception 'FALLA 7: una sucursal de la costa (sin listas locales) avisó';
  end if;
  raise notice 'OK 7: la nómina avisa de la sucursal sin cantón cuando hay feriados locales que elegir';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 8) D114 (20261104100000): los parámetros confirmados con la ley. La
--    lista de 2026 tiene el jueves 30-abr (D.E. 354, RO 3.er Supl. 258):
--    8 h ese día son extraordinarias (32,13 = 482 × 8 × 2 / 240) y la
--    nómina de abril pide confirmar la versión; el plazo no se mueve. Los
--    fondos de reserva (8,33 %) ya no son provisionales y las citas son las
--    de la ley vigente. Sin la migración, el 30-abr eran 8 h ordinarias.
-- ---------------------------------------------------------------------
begin;
set local session_replication_role = replica;
delete from public.payroll_lines;
delete from public.payroll_slips;
delete from public.payroll_adjustments;
delete from public.payroll_runs;
set local session_replication_role = origin;
update public.employees set status = 'terminated', terminated_on = hired_on where status = 'active';
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_v     public.legal_parameter_versions%rowtype;
  v_e     uuid;
  v_r     jsonb;
  v_run   uuid;
begin
  select * into v_v from public.legal_parameter_versions
   where key = 'work_suspension_days' and scope = 'EC' and status = 'approved' and applies_from = date '2026-01-01';
  if v_v.id is null or not v_v.provisional or v_v.source_url not like 'https://esacc.corteconstitucional.gob.ec/%'
     or v_v.value is distinct from '["2026-01-02", "2026-04-30", "2026-06-26", "2026-11-20"]'::jsonb
     or v_v.legal_basis not like '%354 (4-abr-2026; RO 3.er Supl. 258)%' then
    raise exception 'FALLA 8: la versión 2026 de las suspensiones debía traer el 30-abr (D.E. 354): %', to_jsonb(v_v);
  end if;
  if not exists (select 1 from public.legal_parameter_versions
                  where key = 'work_suspension_days' and status = 'superseded'
                    and value = '["2026-01-02", "2026-06-26", "2026-11-20"]'::jsonb) then
    raise exception 'FALLA 8: la versión con tres días debía quedar reemplazada (superseded), no borrada';
  end if;
  if not public.is_non_working_day(date '2026-04-30', 'EC-sierra') or public.is_holiday(date '2026-04-30')
     or not public.is_business_day(date '2026-04-30') then
    raise exception 'FALLA 8: el 30-abr-2026 debía ser no laborable para las horas y hábil para los plazos';
  end if;
  update public.module_switches set enabled = true where key = 'module_rrhh';
  perform pg_temp.as_user(v_admin);
  v_e := pg_temp.mk_emp('Suspension D114', '9900011401', date '1990-01-01', date '2024-01-01', 482);
  perform pg_temp.day_entry(v_e, date '2026-04-30', '08:00', '16:00');
  insert into public.payroll_runs (period) values (date '2026-04-01') returning id into v_run;
  v_r := public.calculate_payroll(jsonb_build_object('run_id', v_run));
  if v_r->>'ok' is distinct from 'true'
     or (select l.amount from public.payroll_lines l join public.payroll_slips s on s.id = l.slip_id
          where s.run_id = v_run and s.employee_id = v_e and l.concept = 'extraordinary') is distinct from 32.13
     or not exists (select 1 from jsonb_array_elements(public.payroll_pending_notices(v_run)) n
                     where n->>'key' = 'work_suspension_days') then
    raise exception 'FALLA 8: las 8 h del 30-abr-2026 debían pagar 32,13 de extraordinarias y pedir el aviso: % / %', v_r,
      public.payroll_pending_notices(v_run);
  end if;
  -- Fondos de reserva: el mismo 8,33, ya no provisional, con la página del IESS.
  if not exists (select 1 from public.legal_parameter_versions
                  where key = 'reserve_fund_pct' and status = 'approved' and value = '8.33'::jsonb
                    and not provisional and source_url = 'https://www.iess.gob.ec/en/web/afiliado/fondos-de-reserva') then
    raise exception 'FALLA 8: el 8,33 %% de los fondos de reserva debía quedar confirmado (no provisional)';
  end if;
  -- Las citas: el CT art. 65 para los feriados, no la LOSEP; el art. 50 para
  -- los cinco días; la LRTI para los gastos personales.
  if (select legal_basis from public.legal_parameter_versions
       where key = 'holidays' and scope = 'EC' and status = 'approved' and applies_from = date '2026-01-01')
       not like 'Código del Trabajo, art. 65%'
     or (select legal_basis from public.legal_parameter_versions
          where key = 'max_consecutive_work_days' and status = 'approved') not like 'Código del Trabajo, art. 50%'
     or (select legal_basis from public.legal_parameter_versions
          where key = 'ir_personal_expense_caps' and status = 'approved') not like 'LRTI, art. innumerado tras el art. 10%'
     or (select legal_basis from public.legal_parameter_versions
          where key = 'temporary_contract_surcharge_pct' and status = 'approved') not like '%RO Supl. 351, 29-dic-2010%'
     or (select decision_note from public.legal_parameter_versions
          where key = 'holidays' and scope = 'EC' and status = 'approved' and applies_from = date '2026-01-01')
        not like '%antes «Ley Orgánica de Servicio Público, art. 25%' then
    raise exception 'FALLA 8: las citas de los parámetros no se corrigieron (o se perdió la anterior)';
  end if;
  raise notice 'OK 8: el 30-abr-2026 es no laborable (32,13), los fondos confirmados y las citas de la ley vigente';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 9) D114 (RLRTI art. 104): enero no lleva retención del IR. 2 000 al mes
--    (base 1 811, impuesto del año 816,28; F-199): en enero, 0 con aviso
--    (sin la migración, 68,02 = 816,28 / 12); en febrero, con enero en el
--    sistema, 74,21 (816,28 / 11). Con enero a noviembre fuera del sistema,
--    diciembre presume retenidos 10/11 (742,07): 74,21 (sin la migración,
--    68,02, con 11/12 presumidos).
-- ---------------------------------------------------------------------
begin;
set local session_replication_role = replica;
delete from public.payroll_lines;
delete from public.payroll_slips;
delete from public.payroll_adjustments;
delete from public.payroll_runs;
set local session_replication_role = origin;
do $$
declare
  v_e    uuid;
  v_e2   uuid;
  v_run  uuid;
  v_slip public.payroll_slips%rowtype;
begin
  v_e := pg_temp.mk_emp('Enero D114', '9900011402', date '1985-01-01', date '2020-01-01', 2000);
  insert into public.payroll_runs (period) values (date '2026-01-01') returning id into v_run;
  perform public.payroll_calculate_slip(v_run, v_e);
  select * into strict v_slip from public.payroll_slips where run_id = v_run and employee_id = v_e;
  if v_slip.income_tax is distinct from 0 or v_slip.taxable is distinct from 1811.00
     or not (v_slip.warnings ? 'Enero no lleva retención del impuesto a la renta (RLRTI art. 104): el impuesto del año se reparte desde febrero.') then
    raise exception 'FALLA 9: en enero no se retiene el IR (y se avisa): % %', v_slip.income_tax, v_slip.warnings;
  end if;
  -- Enero cerrado sin retención: febrero reparte el año en 11.
  set local session_replication_role = replica;
  update public.payroll_runs set status = 'closed' where id = v_run;
  set local session_replication_role = origin;
  insert into public.payroll_runs (period) values (date '2026-02-01') returning id into v_run;
  perform public.payroll_calculate_slip(v_run, v_e);
  if (select income_tax from public.payroll_slips where run_id = v_run and employee_id = v_e) is distinct from 74.21 then
    raise exception 'FALLA 9: febrero debía retener 816,28 / 11 = 74,21: %',
      (select income_tax from public.payroll_slips where run_id = v_run and employee_id = v_e);
  end if;
  -- Enero a noviembre fuera del sistema: lo presunto no cuenta enero.
  v_e2 := pg_temp.mk_emp('Diciembre D114', '9900011403', date '1985-01-01', date '2020-01-01', 2000);
  insert into public.payroll_runs (period) values (date '2026-12-01') returning id into v_run;
  perform public.payroll_calculate_slip(v_run, v_e2);
  if (select income_tax from public.payroll_slips where run_id = v_run and employee_id = v_e2) is distinct from 74.21 then
    raise exception 'FALLA 9: diciembre, con enero a noviembre fuera del sistema, debía retener 816,28 − 742,07 = 74,21: %',
      (select income_tax from public.payroll_slips where run_id = v_run and employee_id = v_e2);
  end if;
  raise notice 'OK 9: enero no retiene (0) y el impuesto del año se reparte en 11 (74,21)';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 10) D114 (RLRTI art. 34; F-202): para el SRI, un hijo sin discapacidad
--     cuenta hasta el año en que cumple 21. Nacido el 15-jul-2004, cumple 22
--     en julio de 2026: no cuenta en ningún mes de 2026 (sin la migración,
--     contaba hasta junio). En 2025 (cumplió 21), todo el año. Con 10 000 de
--     gastos en marzo de 2026, 7 canastas: 1 035,47 (sin la migración, 9:
--     1 331,32).
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_e uuid;
  v_r jsonb;
begin
  v_e := pg_temp.mk_emp('Hijo22 D114', '9900011404', date '1975-01-01', date '2020-01-01', 2000);
  insert into public.employee_dependents (employee_id, relationship, birth_date) values (v_e, 'hijo', date '2004-07-15');
  if public.employee_dependents_count(v_e, 'sri', date '2026-03-31') <> 0
     or public.employee_dependents_count(v_e, 'sri', date '2026-12-31') <> 0
     or public.employee_dependents_count(v_e, 'sri', date '2025-01-31') <> 1
     or public.employee_dependents_count(v_e, 'sri', date '2025-12-31') <> 1 then
    raise exception 'FALLA 10: el hijo que cumple 22 en 2026 no debía contar en 2026 y sí en todo 2025: % % % %',
      public.employee_dependents_count(v_e, 'sri', date '2026-03-31'),
      public.employee_dependents_count(v_e, 'sri', date '2026-12-31'),
      public.employee_dependents_count(v_e, 'sri', date '2025-01-31'),
      public.employee_dependents_count(v_e, 'sri', date '2025-12-31');
  end if;
  v_r := public.ir_personal_expense_rebate(v_e, 10000, date '2026-03-01', date '2026-03-31');
  if (v_r->>'rebate')::numeric is distinct from 1035.47 or (v_r->>'baskets')::numeric is distinct from 7 then
    raise exception 'FALLA 10: sin la carga, 7 canastas (5 752,60; el 18 %%, 1 035,47): %', v_r;
  end if;
  -- Las utilidades no cambian: un hijo con 18 cumplidos no cuenta.
  if public.employee_dependents_count(v_e, 'profit_share', date '2025-12-31') <> 0 then
    raise exception 'FALLA 10: para las utilidades, un hijo de 21 años no cuenta';
  end if;
  raise notice 'OK 10: el hijo cuenta para el SRI hasta el año en que cumple 21 (2026: 7 canastas, 1 035,47)';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 11) D114 (LOPD art. 56; F-204): quien tiene a su cargo a una persona con
--     discapacidad está protegido. Sin la migración, solo la propia
--     discapacidad o el sustituto.
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_e  uuid;
  v_e2 uuid;
begin
  v_e := pg_temp.mk_emp('Cuida D114', '9900011405', date '1985-01-01', date '2020-01-01', 482);
  v_e2 := pg_temp.mk_emp('SinCarga D114', '9900011406', date '1985-01-01', date '2020-01-01', 482);
  insert into public.employee_dependents (employee_id, relationship, birth_date, disability)
  values (v_e, 'hijo', date '2015-03-01', true), (v_e2, 'hijo', date '2015-03-01', false);
  if not public.employee_protected_status(v_e) or public.employee_protected_status(v_e2) then
    raise exception 'FALLA 11: la carga con discapacidad debía proteger a quien la mantiene (y una sin ella, no): % %',
      public.employee_protected_status(v_e), public.employee_protected_status(v_e2);
  end if;
  raise notice 'OK 11: quien mantiene a una persona con discapacidad tiene la protección (LOPD art. 56)';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 12) D114 (precedente de la Corte Nacional, RO Supl. 745, 17-feb-2025):
--     la salida usa la última mejor remuneración. Septiembre completo con
--     482; en octubre el sueldo sube a 600 y el despido es el 15-oct: la
--     referencia es 600 (sin la migración, 482) y el despido, 3 × 600 =
--     1 800,00 (antes 1 446,00), con la nota.
-- ---------------------------------------------------------------------
begin;
set local session_replication_role = replica;
delete from public.payroll_lines;
delete from public.payroll_slips;
delete from public.payroll_adjustments;
delete from public.payroll_runs;
set local session_replication_role = origin;
do $$
declare
  v_e   uuid;
  v_run uuid;
  v_c   jsonb;
begin
  v_e := pg_temp.mk_emp('Despido D114', '9900011407', date '1985-01-01', date '2024-01-01', 482);
  insert into public.payroll_runs (period) values (date '2026-09-01') returning id into v_run;
  perform public.payroll_calculate_slip(v_run, v_e);
  set local session_replication_role = replica;
  update public.payroll_runs set status = 'closed' where id = v_run;
  set local session_replication_role = origin;
  update public.employee_payroll set base_salary = 600 where employee_id = v_e;
  v_c := public.termination_compute(v_e, date '2026-10-15', 'unjustified_dismissal', '{}'::jsonb);
  if v_c->>'ok' is distinct from 'true' or (v_c->>'reference_remuneration')::numeric is distinct from 600
     or v_c->>'reference_source' is distinct from 'record'
     or (select (l->>'amount')::numeric from jsonb_array_elements(v_c->'lines') l
          where l->>'concept' = 'dismissal_indemnity') is distinct from 1800.00
     or not exists (select 1 from jsonb_array_elements_text(v_c->'notes') n
                     where n like 'Remuneración de referencia: la del mes de la salida (600%') then
    raise exception 'FALLA 12: la referencia debía ser la del mes de la salida (600; despido 1 800,00): %', v_c - 'params';
  end if;
  -- Sin subida, la del último mes completo con rol (482) y sin la nota.
  update public.employee_payroll set base_salary = 482 where employee_id = v_e;
  v_c := public.termination_compute(v_e, date '2026-10-15', 'unjustified_dismissal', '{}'::jsonb);
  if (v_c->>'reference_remuneration')::numeric is distinct from 482 or v_c->>'reference_source' is distinct from 'slip'
     or exists (select 1 from jsonb_array_elements_text(v_c->'notes') n where n like 'Remuneración de referencia:%') then
    raise exception 'FALLA 12: sin subida, la referencia es el último mes completo con rol (482): %', v_c - 'params';
  end if;
  raise notice 'OK 12: la salida toma la última mejor remuneración (600 el mes del despido; 1 800,00)';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 12b) D114 (CT art. 17; payroll_monthly_remuneration): el recargo del
--     eventual es parte de la remuneración de la ficha, en la salida y en la
--     proyección del IR. Un eventual de 482 y 40 h, sin roles, despedido el
--     15-oct-2026: referencia 482 + round(482 × 40 / 40 × 35 / 100, 2) =
--     482 + 168,70 = 650,70 (sin la migración, 482) y el despido, 3 × 650,70
--     = 1 952,10. En marzo, un eventual de 2 000 (2 000 + 168,70 = 2 168,70
--     de ingreso) retiene lo mismo que un indefinido de 2 168,70; con el
--     recargo fuera de la proyección, menos. Los dos: base del mes 2 168,70
--     − 204,94 = 1 963,76; del año, × 12 = 23 565,12; impuesto 631 + 12 % ×
--     3 377,12 = 1 036,25; febrero presunto 1 036,25 / 11 = 94,20; marzo
--     (1 036,25 − 94,20) / 10 = 94,21.
-- ---------------------------------------------------------------------
begin;
set local session_replication_role = replica;
delete from public.payroll_lines;
delete from public.payroll_slips;
delete from public.payroll_adjustments;
delete from public.payroll_runs;
set local session_replication_role = origin;
do $$
declare
  v_e   uuid;
  v_i   uuid;
  v_run uuid;
  v_c   jsonb;
  v_se  public.payroll_slips%rowtype;
  v_si  public.payroll_slips%rowtype;
begin
  v_e := pg_temp.mk_emp('Eventual D114', '9900011411', date '1985-01-01', date '2024-01-01', 482);
  update public.employee_payroll set contract_type = 'eventual' where employee_id = v_e;
  v_c := public.termination_compute(v_e, date '2026-10-15', 'unjustified_dismissal', '{}'::jsonb);
  if v_c->>'ok' is distinct from 'true' or (v_c->>'reference_remuneration')::numeric is distinct from 650.70
     or v_c->>'reference_source' is distinct from 'record'
     or (select (l->>'amount')::numeric from jsonb_array_elements(v_c->'lines') l
          where l->>'concept' = 'dismissal_indemnity') is distinct from 1952.10 then
    raise exception 'FALLA 12b: la referencia del eventual sin roles debía ser 482 + 168,70 = 650,70 (despido 1 952,10): %',
      v_c - 'params';
  end if;
  -- La proyección del IR: el mismo ingreso, con o sin recargo, retiene igual.
  update public.employee_payroll set base_salary = 2000 where employee_id = v_e;
  v_i := pg_temp.mk_emp('Indefinido D114', '9900011412', date '1985-01-01', date '2024-01-01', 2168.70);
  insert into public.payroll_runs (period) values (date '2026-03-01') returning id into v_run;
  perform public.payroll_calculate_slip(v_run, v_e);
  perform public.payroll_calculate_slip(v_run, v_i);
  select * into strict v_se from public.payroll_slips where run_id = v_run and employee_id = v_e;
  select * into strict v_si from public.payroll_slips where run_id = v_run and employee_id = v_i;
  if v_se.gross is distinct from 2168.70 or v_si.gross is distinct from 2168.70
     or v_si.income_tax is distinct from 94.21 or v_se.income_tax is distinct from v_si.income_tax then
    raise exception 'FALLA 12b: con 2 168,70 de ingreso, el eventual y el indefinido debían retener 94,21 los dos: % % / % %',
      v_se.gross, v_se.income_tax, v_si.gross, v_si.income_tax;
  end if;
  raise notice 'OK 12b: el recargo del eventual entra en la salida (650,70; 1 952,10) y en la proyección del IR (94,21)';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 13) D114 (LSS arts. 106 y 107): la novedad avisa del tiempo de espera del
--     IESS. Quien entró el 1-ago-2026 se enferma el 5-oct (menos de 6
--     meses): aviso del 50 % hasta 2 meses; quien entró el 1-mar-2026 empieza
--     la maternidad el 1-oct (menos de 12 meses): aviso del 100 %. Quien
--     está desde 2024, sin aviso. Sin la migración, ningún aviso.
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_e     uuid;
  v_r     jsonb;
begin
  update public.module_switches set enabled = true where key = 'module_rrhh';
  perform pg_temp.as_user(v_admin);
  v_e := pg_temp.mk_emp('Espera D114', '9900011408', date '1990-01-01', date '2026-08-01', 482);
  v_r := public.save_employee_leave(jsonb_build_object('employee_id', v_e, 'kind', 'enfermedad',
           'starts_on', '2026-10-05', 'ends_on', '2026-10-14'));
  if v_r->>'ok' is distinct from 'true' or not exists (
       select 1 from jsonb_array_elements_text(v_r->'warnings') w
        where w like 'Empieza antes de 6 meses de aportes al IESS%el empleador paga el 50 % de la remuneración, hasta 2 meses al año%«Mixto» con 50 %.') then
    raise exception 'FALLA 13: la enfermedad antes de 6 meses debía avisar del tiempo de espera: %', v_r;
  end if;
  v_e := pg_temp.mk_emp('Maternidad D114', '9900011409', date '1990-01-01', date '2026-03-01', 482);
  v_r := public.save_employee_leave(jsonb_build_object('employee_id', v_e, 'kind', 'maternidad', 'paid_by', 'mixto',
           'starts_on', '2026-10-01', 'ends_on', '2026-12-23'));
  if v_r->>'ok' is distinct from 'true' or not exists (
       select 1 from jsonb_array_elements_text(v_r->'warnings') w
        where w like 'Empieza antes de 12 meses de aportes al IESS%remuneración completa%100 % para el empleador.') then
    raise exception 'FALLA 13: la maternidad antes de 12 meses debía avisar del tiempo de espera: %', v_r;
  end if;
  v_e := pg_temp.mk_emp('Antiguo D114', '9900011410', date '1990-01-01', date '2024-01-01', 482);
  v_r := public.save_employee_leave(jsonb_build_object('employee_id', v_e, 'kind', 'enfermedad',
           'starts_on', '2026-10-05', 'ends_on', '2026-10-14'));
  if v_r->>'ok' is distinct from 'true' or exists (
       select 1 from jsonb_array_elements_text(v_r->'warnings') w where w like 'Empieza antes de%') then
    raise exception 'FALLA 13: con más de 6 meses no debía avisar: %', v_r;
  end if;
  raise notice 'OK 13: la novedad avisa del tiempo de espera del IESS (enfermedad 6 meses, maternidad 12)';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 14) D115 (20261104105000; RLRTI art. 96): quien sale el 15-oct-2026
--     recibe su formulario 107 hasta el 14-nov-2026 (30 días calendario,
--     sin traslado); el 107 anual sigue en enero y cita la LRTI art. 50. Sin
--     la migración, el calendario no tenía esa obligación.
-- ---------------------------------------------------------------------
begin;
delete from public.compliance_settings;
update public.compliance_obligations set receipt_id = null;
delete from public.compliance_receipts;
delete from public.compliance_obligations;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_le    uuid;
  v_b     uuid;
  v_e     uuid;
  v_d     jsonb;
  v_o     public.compliance_obligations%rowtype;
begin
  update public.module_switches set enabled = true where key in ('module_rrhh', 'module_declaraciones');
  perform pg_temp.as_user(v_admin);
  insert into public.legal_entities (legal_name, ruc) values ('CI D115', '9900011501001') returning id into v_le;
  insert into public.branches (legal_entity_id, name, address, city)
  values (v_le, 'CI D115', 'Calle 14', 'Quito') returning id into v_b;
  v_e := pg_temp.mk_emp('Sale D115', '9900011502', date '1990-01-01', date '2024-01-01', 482);
  update public.employees set branch_id = v_b where id = v_e;
  v_d := public.compliance_dates('sri_107_exit', v_le, null, date '2026-10-15');
  if v_d->>'due_on' is distinct from '2026-11-14' or v_d->>'nominal_due_on' is distinct from '2026-11-14'
     or v_d->'rule'->>'param' is distinct from 'sri_107_exit_days' or (v_d->'rule'->>'provisional')::boolean
     or (v_d->'rule'->>'shifted')::boolean then
    raise exception 'FALLA 14: el 107 de quien sale el 15-oct debía vencer el 14-nov-2026 (sin traslado): %', v_d;
  end if;
  insert into public.compliance_settings (tenant_id, start_on, email_reminders)
  values (public.current_tenant_id(), date '2026-01-01', false);
  update public.employees set terminated_on = date '2026-10-15', status = 'terminated' where id = v_e;
  perform public.compliance_employee_sync(v_e);
  select * into v_o from public.compliance_obligations
   where employee_id = v_e and kind = 'sri_107_exit' and legal_entity_id = v_le;
  if v_o.id is null or v_o.period_start is distinct from date '2026-10-15' or v_o.due_on is distinct from date '2026-11-14'
     or v_o.status is distinct from 'pending' then
    raise exception 'FALLA 14: la salida debía crear el 107 de quien sale (14-nov-2026): %',
      (select jsonb_agg(jsonb_build_object('kind', kind, 'due_on', due_on, 'status', status))
         from public.compliance_obligations where employee_id = v_e);
  end if;
  -- El 107 anual: en enero, con la cita de la LRTI art. 50.
  v_d := public.compliance_dates('sri_107', v_le, null, date '2026-01-01');
  if v_d->>'nominal_due_on' is distinct from '2027-01-31'
     or (select legal_basis from public.legal_parameter_versions
          where key = 'sri_107_deadline' and status = 'approved') not like 'LRTI art. 50%' then
    raise exception 'FALLA 14: el 107 anual sigue el 31 de enero y cita la LRTI art. 50: %', v_d;
  end if;
  raise notice 'OK 14: el 107 de quien sale vence a los 30 días (14-nov-2026); el anual sigue en enero (LRTI art. 50)';
end $$;
rollback;
