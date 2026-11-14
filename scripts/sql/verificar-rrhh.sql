-- =====================================================================
-- RRHH y nómina · pruebas como postgres (CI, docs/21 bloque 11b). Cada
-- bloque va en una transacción que se deshace.
--
-- 1) G07: legal_param resuelve por fecha (pasada y futura) y de lo
--    particular a lo general; dos versiones aprobadas no se cruzan; la
--    consola solo es del desarrollador, exige evidencia, pide confirmar un
--    cambio de más del 20 % y al aprobar cierra la versión anterior y avisa
--    a cada negocio.
-- 2) G09: la región laboral y las cargas.
-- 3) G11: la clasificación de las horas; 3b) lo que agregó la segunda
--    revisión (cruces, abiertas, quién paga, salida, feriados locales…).
-- 4) G12: casos de libro (4a–4d), el flujo (4e), los permisos de todo el
--    negocio (4f) y la segunda revisión: el cálculo (4g), el flujo y lo que
--    vuelve vieja una nómina (4h), los permisos por sucursal y lo propio
--    (4i) y lo que encontró su crítico (4j). Cada regla corregida tiene aquí
--    la prueba que falla si se quita (comprobado con mutantes, docs/10).
-- 5) G13: la liquidación con los casos de libro, el saldo de vacaciones,
--    6) la salida con cuatro ojos y las utilidades con el salario digno, y
--    7) lo aprendido en la revisión de G12 (lo propio, meses revisados o
--    cerrados, la lista de vacaciones, hr.view y el REST).
-- 8) La tercera revisión: el alcance al dar y quitar, la consola, lo propio
--    sin ficha del personal, el reingreso, los décimos desde su último pago,
--    las utilidades por mes y por RUC, la huella de la nómina y lo que
--    agregó su crítico (8a a 8f).
-- 9) G14a: el calendario de obligaciones con las fechas oficiales, la
--    casilla «hecho», el 103 y el cuadre del IESS con cuatro ojos, lo
--    presentado que no cambia y los recordatorios; 9b) lo que encontró su
--    revisión (régimen por ejercicio, reingreso, eventos, fecha de inicio…);
--    9c) lo que encontró su crítico (traslados con fecha, la historia del
--    régimen, lo que revive, las novedades del IESS, pagar o consignar la
--    liquidación y las fechas que faltaban); 9d) lo que encontró la revisión
--    de G14b en la historia (traslados el día 1 y fuera de meses cerrados,
--    corregir su fecha, el reingreso, el régimen con un 103 hecho…).
-- 10) G14b: el anexo RDEP, el 107 y Salarios en Línea (10 y 10b), y lo que
--    encontró su revisión: el anexo, el archivo y lo sensible (10c) y
--    Salarios en Línea (10d).
-- =====================================================================
\set ON_ERROR_STOP on

-- Una sesión simulada (auth.uid() lee el «sub» de los claims). Desde 2.5
-- (migración 20261015100000) trae además una reautenticación fuerte de este
-- momento, como la del panel: aal2 y en `amr` la contraseña y el código de
-- la app de ahora, con un `session_id` que apunta a una sesión sembrada con
-- la app de la persona (un TOTP verificado de hace 48 horas), que
-- recent_strong_auth también exige. La consola la pide para aprobar o
-- rechazar un valor legal, y cambiar el régimen de una entidad legal también
-- (con motivo); que la exijan lo prueba scripts/sql/verificar-automatizaciones.sql
-- §7 y §8. Una cuenta que no existe solo lleva los claims.
create or replace function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
declare
  v_factor  uuid;
  v_session uuid;
begin
  if exists (select 1 from auth.users where id = p_uid) then
    select f.id into v_factor from auth.mfa_factors f
     where f.user_id = p_uid and f.status = 'verified' order by f.created_at, f.id limit 1;
    if v_factor is null then
      v_factor := gen_random_uuid();
      insert into auth.mfa_factors (id, user_id, friendly_name, factor_type, status, created_at, updated_at)
      values (v_factor, p_uid, 'CI ' || v_factor, 'totp', 'verified', now() - interval '48 hours', now());
    end if;
    select s.id into v_session from auth.sessions s
     where s.user_id = p_uid and s.factor_id = v_factor and s.aal = 'aal2' limit 1;
    if v_session is null then
      v_session := gen_random_uuid();
      insert into auth.sessions (id, user_id, created_at, updated_at, factor_id, aal)
      values (v_session, p_uid, now(), now(), v_factor, 'aal2');
    end if;
  end if;
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2',
    'session_id', v_session,
    'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', floor(extract(epoch from now()))),
                            json_build_object('method', 'password', 'timestamp', floor(extract(epoch from now())))))::text,
    true);
end $$;

begin;
do $$
declare
  v_dev    uuid := gen_random_uuid();
  v_other  uuid := gen_random_uuid();
  v_r      jsonb;
  v_id     uuid;
  v_id2    uuid;
begin
  -- Lectura por fecha y ámbito.
  if public.legal_num('sbu', date '2025-06-30') <> 470 or public.legal_num('sbu', date '2026-01-01') <> 482
     or public.legal_num('sbu', date '2030-01-01') <> 482 then
    raise exception 'legal_param no resuelve el SBU por fecha';
  end if;
  if public.legal_num('d14_period_start_month', null, 'EC-insular') <> 3
     or public.legal_num('d14_period_start_month', null, 'EC-sierra') <> 8
     or public.legal_param('iess_personal_pct', null, 'EC-insular') is null then
    raise exception 'legal_param no resuelve de lo particular (EC-insular) a lo general (EC)';
  end if;
  begin
    perform public.legal_num('sbu', date '2010-01-01');
    raise exception 'legal_num devolvió algo sin versión vigente';
  exception when sqlstate 'P0001' then
    if sqlerrm not like 'Falta el parámetro legal sbu%' then raise; end if;
  end;

  -- Dos versiones aprobadas de la misma clave y ámbito no se cruzan.
  begin
    insert into public.legal_parameter_versions (key, scope, value, applies_from, legal_basis, status)
    values ('sbu', 'EC', '999', date '2026-06-01', 'prueba de solape', 'approved');
    raise exception 'entró una versión aprobada que se cruza con otra';
  exception when exclusion_violation then null;
  end;

  -- La consola: nadie más que el desarrollador.
  insert into auth.users (id, email) values (v_dev, 'dev-' || v_dev || '@ci.test'), (v_other, 'otro-' || v_other || '@ci.test');
  insert into public.platform_admins (user_id) values (v_dev);
  perform pg_temp.as_user(v_other);
  v_r := public.platform_param_draft(jsonb_build_object('key', 'sbu', 'value', 500, 'applies_from', '2027-01-01',
           'legal_basis', 'Acuerdo de prueba', 'evidence_excerpt', 'fija en USD 500,00'));
  if v_r->>'error' is distinct from 'forbidden' then raise exception 'otra persona escribió en la consola: %', v_r; end if;

  perform pg_temp.as_user(v_dev);
  v_r := public.platform_param_draft(jsonb_build_object('key', 'sbu', 'value', 500, 'applies_from', '2027-01-01',
           'legal_basis', 'Acuerdo de prueba', 'evidence_excerpt', 'un texto sin el valor'));
  if v_r->>'error' is distinct from 'evidence_required' then raise exception 'aceptó un valor que no está en la evidencia: %', v_r; end if;
  v_r := public.platform_param_draft(jsonb_build_object('key', 'sbu', 'value', 500, 'applies_from', '2027-01-01',
           'legal_basis', 'Acuerdo de prueba', 'evidence_excerpt', 'Fíjase el salario básico unificado en USD 500,00'));
  v_id := (v_r->>'id')::uuid;
  if v_id is null then raise exception 'no se guardó el borrador: %', v_r; end if;
  if public.legal_num('sbu', date '2027-02-01') <> 482 then
    raise exception 'un borrador ya rige';
  end if;
  v_r := public.platform_param_decide(jsonb_build_object('id', v_id, 'approve', true));
  if v_r->>'status' is distinct from 'approved' then raise exception 'no se aprobó el borrador: %', v_r; end if;
  if public.legal_num('sbu', date '2026-12-31') <> 482 or public.legal_num('sbu', date '2027-01-01') <> 500 then
    raise exception 'al aprobar no se cerró la versión anterior en la víspera';
  end if;
  if not exists (select 1 from public.legal_param_notices where version_id = v_id) then
    raise exception 'al aprobar no se avisó a los negocios';
  end if;

  -- Un cambio de más del 20 % pide confirmación.
  v_r := public.platform_param_draft(jsonb_build_object('key', 'sbu', 'value', 700, 'applies_from', '2028-01-01',
           'legal_basis', 'Acuerdo de prueba', 'justification', 'Prueba de un salto grande del SBU para la CI'));
  v_id2 := (v_r->>'id')::uuid;
  v_r := public.platform_param_decide(jsonb_build_object('id', v_id2, 'approve', true));
  if v_r->>'error' is distinct from 'needs_confirmation' then raise exception 'aprobó un salto del 40 %% sin confirmar: %', v_r; end if;
  v_r := public.platform_param_decide(jsonb_build_object('id', v_id2, 'approve', true, 'confirm_big_change', true));
  if v_r->>'status' is distinct from 'approved' or public.legal_num('sbu', date '2028-03-01') <> 700 then
    raise exception 'con la confirmación no se aprobó: %', v_r;
  end if;
  raise notice 'G07 parámetros legales: OK';
end $$;
rollback;

-- 2) G09: la región laboral de la sucursal decide el décimo cuarto, y las
--    cargas se cuentan con las dos definiciones de la ley.
begin;
do $$
declare
  v_tenant uuid := public.current_tenant_id();
  v_entity uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_quito  uuid;
  v_gps    uuid;
  v_emp    uuid;
begin
  insert into public.branches (tenant_id, legal_entity_id, name, labor_region, status)
  values (v_tenant, v_entity, 'CI Quito', 'sierra', 'active') returning id into v_quito;
  insert into public.branches (tenant_id, legal_entity_id, name, labor_region, status)
  values (v_tenant, v_entity, 'CI Galápagos', 'insular', 'active') returning id into v_gps;
  if public.legal_num('d14_period_start_month', date '2026-05-01', public.labor_scope(v_quito)) <> 8
     or public.legal_num('d14_period_start_month', date '2026-05-01', public.labor_scope(v_gps)) <> 3 then
    raise exception 'el décimo cuarto no sigue la región de la sucursal';
  end if;
  if public.legal_num('ipceg_index', date '2026-05-01', public.labor_scope(v_gps)) is null then
    raise exception 'Galápagos no tiene su IPCEG';
  end if;

  insert into public.employees (branch_id, first_names, last_names, id_number, birth_date, hired_on)
  values (v_quito, 'CI', 'Cargas', '9900000001', date '1990-01-01', date '2024-07-01') returning id into v_emp;
  insert into public.employee_dependents (employee_id, relationship, birth_date, disability) values
    (v_emp, 'conyuge', null, false),
    (v_emp, 'hijo', date '2010-01-01', false),   -- 16 años: cuenta para las dos
    (v_emp, 'hijo', date '2006-06-01', false),   -- 20 años: solo SRI
    (v_emp, 'hijo', date '2000-01-01', true),    -- con discapacidad: cuenta para las dos
    (v_emp, 'padre', null, false);               -- solo SRI
  if public.employee_dependents_count(v_emp, 'profit_share', date '2026-06-01') <> 3
     or public.employee_dependents_count(v_emp, 'sri', date '2026-06-01') <> 5 then
    raise exception 'las cargas no siguen las dos definiciones: % / %',
      public.employee_dependents_count(v_emp, 'profit_share', date '2026-06-01'),
      public.employee_dependents_count(v_emp, 'sri', date '2026-06-01');
  end if;
  if public.age_on(date '2010-01-01', date '2026-06-01') <> 16 then
    raise exception 'age_on no cuenta bien los años';
  end if;
  raise notice 'G09 región laboral y cargas: OK';
end $$;
rollback;

-- Ayudantes de las pruebas de G11 y G12 (viven solo en esta sesión).
create or replace function pg_temp.mk_emp(p_last text, p_id text, p_birth date, p_hired date, p_salary numeric,
                                          p_hours numeric default 40)
returns uuid language plpgsql as $$
declare v_id uuid;
begin
  insert into public.employees (branch_id, first_names, last_names, id_number, birth_date, hired_on)
  values ((select id from public.branches where is_default limit 1), 'CI', p_last, p_id, p_birth, p_hired)
  returning id into v_id;
  insert into public.employee_payroll (employee_id, base_salary, hours_per_week) values (v_id, p_salary, p_hours);
  return v_id;
end $$;
create or replace function pg_temp.entry(p_emp uuid, p_in timestamptz, p_out timestamptz)
returns void language sql as $$
  insert into public.time_entries (employee_id, branch_id, clock_in, clock_out, source)
  values (p_emp, (select branch_id from public.employees where id = p_emp), p_in, p_out, 'manual');
$$;
create or replace function pg_temp.day_entry(p_emp uuid, p_day date, p_from time, p_to time)
returns void language sql as $$
  select pg_temp.entry(p_emp, (p_day + p_from) at time zone 'America/Guayaquil',
                       (case when p_to <= p_from then p_day + 1 else p_day end + p_to) at time zone 'America/Guayaquil');
$$;
create or replace function pg_temp.mk_admin()
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'admin-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
create or replace function pg_temp.line(p_slip uuid, p_concept text)
returns numeric language sql as $$
  select amount from public.payroll_lines where slip_id = p_slip and concept = p_concept;
$$;

-- 3) G11: la clasificación de las horas con casos de libro (hora de Ecuador):
--    una marcación sola, y por persona con el día y la semana completos.
begin;
do $$
declare
  v_c     jsonb;
  v_e     uuid;
  v_m     jsonb;
  v_admin uuid;
  v_r     jsonb;
  i       int;
begin
  -- Una noche que cruza la medianoche (8 h): todo ordinario; 7 h nocturnas.
  v_c := public.classify_work_hours('2026-10-14 18:00-05', '2026-10-15 02:00-05');
  if (v_c->>'ordinary')::numeric is distinct from 8 or (v_c->>'night')::numeric is distinct from 7
     or (v_c->>'supplementary')::numeric is distinct from 0 then
    raise exception 'noche que cruza la medianoche: %', v_c;
  end if;
  -- 12 h desde las 14:00: 8 ordinarias (3 nocturnas), 2 suplementarias al 50 % y 2 de 24:00 a 02:00 al 100 %.
  v_c := public.classify_work_hours('2026-10-14 14:00-05', '2026-10-15 02:00-05');
  if (v_c->>'ordinary')::numeric is distinct from 8 or (v_c->>'night')::numeric is distinct from 3
     or (v_c->>'supplementary')::numeric is distinct from 2 or (v_c->>'late_supplementary')::numeric is distinct from 2 then
    raise exception 'jornada larga: %', v_c;
  end if;
  -- Un sábado y un feriado (9 de octubre): extraordinarias al 100 %.
  if (public.classify_work_hours('2026-10-17 08:00-05', '2026-10-17 16:00-05')->>'extraordinary')::numeric is distinct from 8
     or (public.classify_work_hours('2026-10-09 08:00-05', '2026-10-09 16:00-05')->>'extraordinary')::numeric is distinct from 8 then
    raise exception 'sábado o feriado no salen extraordinarios';
  end if;
  -- Con la jornada de 4 días (10 h), 10 horas en un día hábil son ordinarias.
  v_c := public.classify_work_hours('2026-10-14 08:00-05', '2026-10-14 18:00-05', 10);
  if (v_c->>'ordinary')::numeric is distinct from 10 or (v_c->>'supplementary')::numeric is distinct from 0 then
    raise exception 'jornada de 4 días: %', v_c;
  end if;
  -- Con descanso lunes y martes (horario especial), el sábado es ordinario y el lunes extraordinario.
  v_c := public.classify_work_hours('2026-10-17 08:00-05', '2026-10-17 16:00-05', null, '{1,2}');
  if (v_c->>'ordinary')::numeric is distinct from 8 or (v_c->>'extraordinary')::numeric is distinct from 0 then
    raise exception 'sábado de quien descansa lunes y martes: %', v_c;
  end if;
  if (public.classify_work_hours('2026-10-19 08:00-05', '2026-10-19 16:00-05', null, '{1,2}')->>'extraordinary')::numeric
     is distinct from 8 then
    raise exception 'lunes de descanso trabajado';
  end if;

  -- Turno partido (almuerzo y cena): el día suma las dos marcaciones.
  v_e := pg_temp.mk_emp('Partido', '9900000311', date '1990-01-01', date '2024-01-01', 482);
  perform pg_temp.day_entry(v_e, date '2026-07-07', '10:00', '15:00');
  perform pg_temp.day_entry(v_e, date '2026-07-07', '17:00', '23:00');
  v_m := public.employee_month_hours(v_e, date '2026-07-01');
  if (v_m->>'ordinary')::numeric is distinct from 8 or (v_m->>'night')::numeric is distinct from 1
     or (v_m->>'supplementary')::numeric is distinct from 3 then
    raise exception 'turno partido: %', v_m;
  end if;

  -- Seis días de 8 h con un solo día de descanso: pasan de 40 a la semana.
  v_e := pg_temp.mk_emp('Seis', '9900000312', date '1990-01-01', date '2024-01-01', 482);
  update public.employee_payroll set rest_days = '{7}' where employee_id = v_e;
  for i in 0..5 loop
    perform pg_temp.day_entry(v_e, date '2026-07-06' + i, '08:00', '16:00');
  end loop;
  v_m := public.employee_month_hours(v_e, date '2026-07-01');
  if (v_m->>'ordinary')::numeric is distinct from 40 or (v_m->>'supplementary')::numeric is distinct from 8 then
    raise exception 'semana de 48 h: %', v_m;
  end if;

  -- La semana que cruza el mes cuenta con sus días de junio: del lunes 29
  -- de junio al sábado 4 de julio son 48 h, y las 8 del sábado van en julio.
  v_e := pg_temp.mk_emp('Cruce', '9900000313', date '1990-01-01', date '2024-01-01', 482);
  update public.employee_payroll set rest_days = '{7}' where employee_id = v_e;
  for i in 0..5 loop
    perform pg_temp.day_entry(v_e, date '2026-06-29' + i, '08:00', '16:00');
  end loop;
  v_m := public.employee_month_hours(v_e, date '2026-07-01');
  if (v_m->>'ordinary')::numeric is distinct from 24 or (v_m->>'supplementary')::numeric is distinct from 8 then
    raise exception 'semana que cruza el mes: %', v_m;
  end if;

  -- Jornada parcial de 20 h: tres días de 8 h dejan 4 sobre lo pactado.
  v_e := pg_temp.mk_emp('Parcial', '9900000314', date '1990-01-01', date '2024-01-01', 241, 20);
  for i in 0..2 loop
    perform pg_temp.day_entry(v_e, date '2026-07-06' + i, '08:00', '16:00');
  end loop;
  v_m := public.employee_month_hours(v_e, date '2026-07-01');
  if (v_m->>'ordinary')::numeric is distinct from 20 or (v_m->>'supplementary')::numeric is distinct from 4 then
    raise exception 'jornada parcial: %', v_m;
  end if;

  -- Adolescente (16 años): 6 h al día; de 14:00 a 22:00 son 6 ordinarias (1
  -- nocturna) y 2 suplementarias, con los avisos de la ley.
  v_e := pg_temp.mk_emp('Menor', '9900000315', date '2010-06-01', date '2026-01-05', 361.50, 30);
  perform pg_temp.day_entry(v_e, date '2026-07-07', '14:00', '22:00');
  v_m := public.employee_month_hours(v_e, date '2026-07-01');
  if (v_m->>'ordinary')::numeric is distinct from 6 or (v_m->>'supplementary')::numeric is distinct from 2
     or jsonb_array_length(v_m->'warnings') is distinct from 2 then
    raise exception 'adolescente: %', v_m;
  end if;

  -- Lactancia: jornada de 6 h; de 08:00 a 16:00 quedan 2 suplementarias.
  v_e := pg_temp.mk_emp('Lactancia', '9900000316', date '1992-01-01', date '2024-01-01', 482);
  insert into public.employee_leaves (employee_id, kind, starts_on, ends_on, paid_by)
  values (v_e, 'lactancia', date '2026-07-01', date '2026-07-31', 'empleador');
  perform pg_temp.day_entry(v_e, date '2026-07-08', '08:00', '16:00');
  v_m := public.employee_month_hours(v_e, date '2026-07-01');
  if (v_m->>'ordinary')::numeric is distinct from 6 or (v_m->>'supplementary')::numeric is distinct from 2 then
    raise exception 'lactancia: %', v_m;
  end if;

  -- Tres marcaciones de 20 minutos son 1,00 h (se suman minutos, no horas redondeadas).
  v_e := pg_temp.mk_emp('Minutos', '9900000317', date '1990-01-01', date '2024-01-01', 482);
  perform pg_temp.day_entry(v_e, date '2026-07-09', '08:00', '08:20');
  perform pg_temp.day_entry(v_e, date '2026-07-09', '09:00', '09:20');
  perform pg_temp.day_entry(v_e, date '2026-07-09', '10:00', '10:20');
  v_m := public.employee_month_hours(v_e, date '2026-07-01');
  if (v_m->>'ordinary')::numeric is distinct from 1 or (v_m->'minutes'->>'ordinary')::numeric is distinct from 60 then
    raise exception 'suma por minutos: %', v_m;
  end if;

  -- Fuera de la relación laboral o en vacaciones: no se paga y bloquea la nómina.
  v_e := pg_temp.mk_emp('Fuera', '9900000318', date '1990-01-01', date '2026-07-15', 482);
  perform pg_temp.day_entry(v_e, date '2026-07-10', '08:00', '16:00');
  insert into public.employee_leaves (employee_id, kind, starts_on, ends_on, paid_by)
  values (v_e, 'vacaciones', date '2026-07-20', date '2026-07-24', 'empleador');
  perform pg_temp.day_entry(v_e, date '2026-07-21', '08:00', '16:00');
  v_m := public.employee_month_hours(v_e, date '2026-07-01');
  if (v_m->>'ordinary')::numeric is distinct from 8 or jsonb_array_length(v_m->'blockers') is distinct from 2 then
    raise exception 'fuera de la relación o en vacaciones: %', v_m;
  end if;

  -- Más de 4 suplementarias en un día: aviso. Un cargo de confianza: todo ordinario.
  v_e := pg_temp.mk_emp('Largo', '9900000319', date '1990-01-01', date '2024-01-01', 482);
  perform pg_temp.day_entry(v_e, date '2026-07-14', '06:00', '20:00');
  v_m := public.employee_month_hours(v_e, date '2026-07-01');
  if (v_m->>'supplementary')::numeric is distinct from 6 or jsonb_array_length(v_m->'warnings') is distinct from 1 then
    raise exception 'tope diario de suplementarias: %', v_m;
  end if;
  update public.employee_payroll set trusted_position = true where employee_id = v_e;
  v_m := public.employee_month_hours(v_e, date '2026-07-01');
  if (v_m->>'ordinary')::numeric is distinct from 14 or (v_m->>'supplementary')::numeric is distinct from 0 then
    raise exception 'un cargo de confianza generó horas extra: %', v_m;
  end if;

  -- Novedades por la RPC: la enfermedad que paga el IESS se parte sola, la
  -- maternidad mixta toma la parte del empleador, dos novedades no se cruzan.
  v_admin := pg_temp.mk_admin();
  update public.module_switches set enabled = true where key = 'module_rrhh';
  -- F-199: los avisos de cambios legales que ya trae la base (la tabla del IR
  -- corregida) no son de esta prueba; los suyos los crea y confirma ella.
  delete from public.legal_param_notices;
  perform pg_temp.as_user(v_admin);
  v_e := pg_temp.mk_emp('Novedades', '9900000320', date '1990-01-01', date '2024-01-01', 482);
  v_r := public.save_employee_leave(jsonb_build_object('employee_id', v_e, 'kind', 'enfermedad', 'paid_by', 'iess',
           'starts_on', '2026-08-03', 'ends_on', '2026-08-12'));
  if jsonb_array_length(v_r->'ids') is distinct from 2
     or not exists (select 1 from public.employee_leaves where employee_id = v_e and paid_by = 'empleador'
                     and starts_on = date '2026-08-03' and ends_on = date '2026-08-05')
     or not exists (select 1 from public.employee_leaves where employee_id = v_e and paid_by = 'iess'
                     and starts_on = date '2026-08-06' and ends_on = date '2026-08-12') then
    raise exception 'la enfermedad no se partió: %', v_r;
  end if;
  v_r := public.save_employee_leave(jsonb_build_object('employee_id', v_e, 'kind', 'enfermedad', 'paid_by', 'mixto',
           'starts_on', '2026-09-01', 'ends_on', '2026-09-02'));
  if v_r->>'error' is distinct from 'invalid_input' or v_r->>'message' not like '%qué parte de esos días paga el empleador%' then
    raise exception 'una novedad mixta sin porcentaje se aceptó: %', v_r;
  end if;
  v_r := public.save_employee_leave(jsonb_build_object('employee_id', v_e, 'kind', 'maternidad', 'paid_by', 'mixto',
           'starts_on', '2026-09-01', 'ends_on', '2026-11-23'));
  if (select employer_pct from public.employee_leaves where id = (v_r->>'id')::uuid) is distinct from 25 then
    raise exception 'la maternidad mixta no tomó el 25 %% del empleador: %', v_r;
  end if;
  v_r := public.save_employee_leave(jsonb_build_object('employee_id', v_e, 'kind', 'vacaciones',
           'starts_on', '2026-08-10', 'ends_on', '2026-08-14'));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'dos novedades se cruzaron: %', v_r;
  end if;
  v_r := public.save_employee_leave(jsonb_build_object('employee_id', v_e, 'kind', 'lactancia',
           'starts_on', '2026-11-24', 'ends_on', '2027-02-23'));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'la lactancia no se registró: %', v_r;
  end if;
  v_r := public.save_employee_leave(jsonb_build_object('employee_id', v_e, 'kind', 'permiso',
           'starts_on', '2023-12-01', 'ends_on', '2023-12-02'));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'una novedad antes del ingreso se aceptó: %', v_r;
  end if;
  v_r := public.save_time_entry(jsonb_build_object('employee_id', v_e, 'clock_in', '2023-12-01T08:00:00-05:00',
           'clock_out', '2023-12-01T16:00:00-05:00', 'note', 'antes del ingreso'));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'una marcación antes del ingreso se aceptó: %', v_r;
  end if;
  raise notice 'G11 clasificación de horas: OK';
end $$;
rollback;

-- 3b) G11 (segunda revisión): marcaciones que se cruzan, abiertas o
--     atascadas; quién paga cada novedad; el permiso sin sueldo con
--     marcaciones; la salida; el tope semanal de un adolescente; el aviso
--     semanal con la semana entera; la lactancia sobre otra novedad; el
--     documento de respaldo y los feriados locales.
begin;
do $$
declare
  v_e     uuid;
  v_m     jsonb;
  v_admin uuid := pg_temp.mk_admin();
  v_w     uuid := gen_random_uuid();
  v_r     jsonb;
  v_b     uuid := (select id from public.branches where is_default limit 1);
  i       int;
begin
  update public.module_switches set enabled = true where key = 'module_rrhh';
  -- F-199: los avisos de cambios legales que ya trae la base (la tabla del IR
  -- corregida) no son de esta prueba; los suyos los crea y confirma ella.
  delete from public.legal_param_notices;
  perform pg_temp.as_user(v_admin);

  -- Dos marcaciones de la misma persona no se cruzan; una abierta bloquea.
  v_e := pg_temp.mk_emp('Cruces', '9900000331', date '1990-01-01', date '2024-01-01', 482);
  v_r := public.save_time_entry(jsonb_build_object('employee_id', v_e, 'clock_in', '2026-07-08T08:00:00-05:00',
           'clock_out', '2026-07-08T16:00:00-05:00', 'note', 'turno de prueba'));
  if v_r->>'ok' is distinct from 'true' then raise exception 'no se guardó la marcación: %', v_r; end if;
  v_r := public.save_time_entry(jsonb_build_object('employee_id', v_e, 'clock_in', '2026-07-08T09:00:00-05:00',
           'clock_out', '2026-07-08T12:00:00-05:00', 'note', 'se cruza con la otra'));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'se aceptó una marcación que se cruza con otra: %', v_r;
  end if;
  insert into public.time_entries (employee_id, branch_id, clock_in, source)
  values (v_e, v_b, '2026-07-09 08:00-05', 'panel');
  v_m := public.employee_month_hours(v_e, date '2026-07-01');
  if not exists (select 1 from jsonb_array_elements_text(v_m->'blockers') b where b like '%abierta%') then
    raise exception 'una marcación abierta no bloqueó la nómina: %', v_m;
  end if;

  -- Una abierta de más de 24 horas no se cierra sola desde el panel; una
  -- normal sí, y deja la hora en que se marcó la salida.
  insert into auth.users (id, email) values (v_w, 'w-' || v_w || '@ci.test');
  v_e := pg_temp.mk_emp('Atascada', '9900000332', date '1990-01-01', date '2024-01-01', 482);
  update public.employees set user_id = v_w where id = v_e;
  insert into public.time_entries (employee_id, branch_id, clock_in, source)
  values (v_e, v_b, now() - interval '30 hours', 'panel');
  perform pg_temp.as_user(v_w);
  v_r := public.clock_in_out();
  if v_r->>'error' is distinct from 'invalid_state' then
    raise exception 'una marcación abierta de más de 24 h se cerró sola: %', v_r;
  end if;
  update public.time_entries set clock_in = now() - interval '2 hours' where employee_id = v_e and clock_out is null;
  v_r := public.clock_in_out();
  if v_r->>'state' is distinct from 'out'
     or not exists (select 1 from public.time_entries where employee_id = v_e and clocked_out_at is not null) then
    raise exception 'la salida del panel no dejó su hora: %', v_r;
  end if;
  perform pg_temp.as_user(v_admin);

  -- Quién paga depende del tipo; sin elegirlo, el de siempre.
  v_e := pg_temp.mk_emp('Pagos', '9900000333', date '1990-01-01', date '2024-01-01', 482);
  if public.save_employee_leave(jsonb_build_object('employee_id', v_e, 'kind', 'lactancia', 'paid_by', 'iess',
       'starts_on', '2026-07-01', 'ends_on', '2026-07-31'))->>'error' is distinct from 'invalid_input'
     or public.save_employee_leave(jsonb_build_object('employee_id', v_e, 'kind', 'licencia_sin_sueldo',
       'paid_by', 'empleador', 'starts_on', '2026-07-01', 'ends_on', '2026-07-02'))->>'error' is distinct from 'invalid_input'
     or public.save_employee_leave(jsonb_build_object('employee_id', v_e, 'kind', 'permiso', 'paid_by', 'iess',
       'starts_on', '2026-07-01', 'ends_on', '2026-07-01'))->>'error' is distinct from 'invalid_input'
     or public.save_employee_leave(jsonb_build_object('employee_id', v_e, 'kind', 'enfermedad', 'paid_by', 'sin_pago',
       'starts_on', '2026-07-01', 'ends_on', '2026-07-01'))->>'error' is distinct from 'invalid_input' then
    raise exception 'se aceptó un pagador que no corresponde al tipo de novedad';
  end if;
  v_r := public.save_employee_leave(jsonb_build_object('employee_id', v_e, 'kind', 'licencia_sin_sueldo',
           'starts_on', '2026-07-01', 'ends_on', '2026-07-02'));
  if (select paid_by from public.employee_leaves where id = (v_r->>'id')::uuid) is distinct from 'sin_pago' then
    raise exception 'la licencia sin sueldo tomó otro pagador: %', v_r;
  end if;
  -- La lactancia es una jornada más corta: se cruza con otra novedad, en
  -- los dos sentidos.
  v_r := public.save_employee_leave(jsonb_build_object('employee_id', v_e, 'kind', 'vacaciones',
           'starts_on', '2026-08-03', 'ends_on', '2026-08-07'));
  v_r := public.save_employee_leave(jsonb_build_object('employee_id', v_e, 'kind', 'lactancia',
           'starts_on', '2026-08-01', 'ends_on', '2026-12-31'));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'la lactancia no se cruzó con unas vacaciones: %', v_r;
  end if;
  v_r := public.save_employee_leave(jsonb_build_object('employee_id', v_e, 'kind', 'vacaciones',
           'starts_on', '2026-09-07', 'ends_on', '2026-09-11'));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'unas vacaciones no se cruzaron con la lactancia: %', v_r;
  end if;
  -- Un permiso sin sueldo descuenta el día entero: con marcaciones, bloquea.
  v_r := public.save_employee_leave(jsonb_build_object('employee_id', v_e, 'kind', 'permiso', 'paid_by', 'sin_pago',
           'starts_on', '2026-10-07', 'ends_on', '2026-10-07', 'note', 'cuatro horas'));
  perform pg_temp.day_entry(v_e, date '2026-10-07', '12:00', '16:00');
  v_m := public.employee_month_hours(v_e, date '2026-10-01');
  if not exists (select 1 from jsonb_array_elements_text(v_m->'blockers') b where b like '%permiso sin sueldo%') then
    raise exception 'un permiso sin sueldo con marcaciones no bloqueó: %', v_m;
  end if;
  -- El documento de respaldo tiene que ser de esa persona.
  v_r := public.save_employee_leave(jsonb_build_object('employee_id', v_e, 'kind', 'enfermedad',
           'starts_on', '2026-11-02', 'ends_on', '2026-11-02', 'document_id', gen_random_uuid()));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'se aceptó un documento que no es de la persona: %', v_r;
  end if;

  -- Después de la salida no hay marcaciones ni novedades; una que entre
  -- por fuera no se paga y avisa (no bloquea el mes de todos, critic-02);
  -- una de antes del ingreso sí bloquea (la fecha de ingreso está mal).
  v_e := pg_temp.mk_emp('Salio', '9900000334', date '1990-01-01', date '2024-01-01', 482);
  update public.employees set terminated_on = date '2026-07-15', status = 'terminated' where id = v_e;
  if public.save_time_entry(jsonb_build_object('employee_id', v_e, 'clock_in', '2026-07-20T08:00:00-05:00',
       'clock_out', '2026-07-20T16:00:00-05:00', 'note', 'después de salir'))->>'error' is distinct from 'invalid_input'
     or public.save_employee_leave(jsonb_build_object('employee_id', v_e, 'kind', 'permiso',
       'starts_on', '2026-07-20', 'ends_on', '2026-07-20'))->>'error' is distinct from 'invalid_input' then
    raise exception 'se aceptó una marcación o una novedad después de la salida';
  end if;
  perform pg_temp.day_entry(v_e, date '2026-07-20', '08:00', '16:00');
  v_m := public.employee_month_hours(v_e, date '2026-07-01');
  if jsonb_array_length(v_m->'blockers') <> 0 or (v_m->>'ordinary')::numeric <> 0
     or not exists (select 1 from jsonb_array_elements_text(v_m->'warnings') w where w like '%después de la salida%') then
    raise exception 'una marcación después de la salida bloqueó o se pagó: %', v_m;
  end if;
  update public.employees set terminated_on = null, status = 'active', hired_on = date '2026-07-21' where id = v_e;
  v_m := public.employee_month_hours(v_e, date '2026-07-01');
  if not exists (select 1 from jsonb_array_elements_text(v_m->'blockers') b where b like '%antes del ingreso%') then
    raise exception 'una marcación antes del ingreso no bloqueó: %', v_m;
  end if;

  -- Un adolescente con 40 h pactadas (solo por SQL) no pasa de 30 a la
  -- semana: seis días de 6 h son 30 ordinarias y 6 suplementarias.
  v_e := pg_temp.mk_emp('MenorSemana', '9900000335', date '2010-06-01', date '2026-01-05', 482, 40);
  update public.employee_payroll set rest_days = '{7}' where employee_id = v_e;
  for i in 0..5 loop
    perform pg_temp.day_entry(v_e, date '2026-07-06' + i, '08:00', '14:00');
  end loop;
  v_m := public.employee_month_hours(v_e, date '2026-07-01');
  if (v_m->>'ordinary')::numeric is distinct from 30 or (v_m->>'supplementary')::numeric is distinct from 6 then
    raise exception 'tope semanal de un adolescente: %', v_m;
  end if;

  -- 2,6 suplementarias al día de lunes a viernes: 13 en la semana, un solo
  -- aviso (el semanal).
  v_e := pg_temp.mk_emp('Semana', '9900000336', date '1990-01-01', date '2024-01-01', 482);
  for i in 0..4 loop
    perform pg_temp.day_entry(v_e, date '2026-07-13' + i, '08:00', '18:36');
  end loop;
  v_m := public.employee_month_hours(v_e, date '2026-07-01');
  if (v_m->>'supplementary')::numeric is distinct from 13 or jsonb_array_length(v_m->'warnings') is distinct from 1 then
    raise exception 'aviso semanal de suplementarias: %', v_m;
  end if;
  -- La semana que cruza el mes se mira entera: del 29/06 al 02/07, 3,5 al
  -- día son 14 en la semana; julio (7) avisa.
  v_e := pg_temp.mk_emp('SemanaCruce', '9900000337', date '1990-01-01', date '2024-01-01', 482);
  for i in 0..3 loop
    perform pg_temp.day_entry(v_e, date '2026-06-29' + i, '08:00', '19:30');
  end loop;
  v_m := public.employee_month_hours(v_e, date '2026-07-01');
  if (v_m->>'supplementary')::numeric is distinct from 7 or jsonb_array_length(v_m->'warnings') is distinct from 1 then
    raise exception 'la semana que cruza el mes perdió su aviso: %', v_m;
  end if;

  -- Feriados locales: con el cantón de Quito, el 7 de diciembre de 2026 es
  -- feriado y el 25 sigue siéndolo; sin cantón, solo el nacional.
  if public.is_holiday(date '2026-12-07') or not public.is_holiday(date '2026-12-07', 'EC-sierra-quito')
     or not public.is_holiday(date '2026-12-25', 'EC-sierra-quito') then
    raise exception 'el feriado local no se suma al nacional';
  end if;
  v_e := pg_temp.mk_emp('Quito', '9900000338', date '1990-01-01', date '2024-01-01', 482);
  perform pg_temp.day_entry(v_e, date '2026-12-07', '08:00', '16:00');
  if (public.employee_month_hours(v_e, date '2026-12-01')->>'extraordinary')::numeric is distinct from 0 then
    raise exception 'sin cantón, el 7 de diciembre salió feriado';
  end if;
  v_r := public.set_branch_labor_region(jsonb_build_object('branch_id', v_b, 'region', 'sierra', 'holiday_canton', 'quito'));
  if (public.employee_month_hours(v_e, date '2026-12-01')->>'extraordinary')::numeric is distinct from 8 then
    raise exception 'el feriado local no salió extraordinario: %', v_r;
  end if;
  raise notice 'G11 segunda revisión: OK';
end $$;
rollback;

-- 4) G12: los casos de libro de docs/25 §5.3, exactos al centavo; las
--    novedades, el impuesto a la renta, los décimos acumulados, el flujo
--    con cuatro ojos, lo que ve cada persona y una nómina cerrada que no
--    cambia. Todo se deshace al final (las nóminas que hubiera en la base
--    local se apartan dentro de la transacción).
begin;
set local session_replication_role = replica;
delete from public.payroll_lines;
delete from public.payroll_slips;
delete from public.payroll_adjustments;
delete from public.payroll_runs;
set local session_replication_role = origin;
do $$
declare
  v_branch  uuid := (select id from public.branches where is_default limit 1);
  v_e       uuid;
  v_e2      uuid;
  v_run     uuid;
  v_slip    public.payroll_slips%rowtype;
  v_sid     uuid;
  v_i       int;
begin
  -- 4a) Mesero en Quito (diciembre de 2026): 482, 2 años, décimos y fondos
  --     mensuales; 10 suplementarias, 8 horas un sábado y 20 nocturnas.
  insert into public.payroll_runs (period) values (date '2026-12-01') returning id into v_run;
  v_e := pg_temp.mk_emp('Mesero', '9900000401', date '1995-01-01', date '2024-10-01', 482);
  for v_i in 0..4 loop
    perform pg_temp.day_entry(v_e, date '2026-12-07' + v_i, '08:00', '18:00');
  end loop;
  perform pg_temp.day_entry(v_e, date '2026-12-14', '19:00', '03:00');
  perform pg_temp.day_entry(v_e, date '2026-12-15', '19:00', '03:00');
  perform pg_temp.day_entry(v_e, date '2026-12-16', '15:00', '23:00');
  perform pg_temp.day_entry(v_e, date '2026-12-19', '08:00', '16:00');
  perform public.payroll_calculate_slip(v_run, v_e);
  select * into strict v_slip from public.payroll_slips where run_id = v_run and employee_id = v_e;
  if v_slip.gross is distinct from 554.30 or v_slip.net is distinct from 634.45
     or v_slip.employer_cost is distinct from 777.27 or v_slip.income_tax is distinct from 0 then
    raise exception 'mesero: base %, neto %, costo % (esperado 554,30 / 634,45 / 777,27)',
      v_slip.gross, v_slip.net, v_slip.employer_cost;
  end if;
  if pg_temp.line(v_slip.id, 'supplementary') is distinct from 30.13
     or pg_temp.line(v_slip.id, 'extraordinary') is distinct from 32.13
     or pg_temp.line(v_slip.id, 'night_surcharge') is distinct from 10.04
     or pg_temp.line(v_slip.id, 'iess_personal') is distinct from 52.38
     or pg_temp.line(v_slip.id, 'd13_monthly') is distinct from 46.19
     or pg_temp.line(v_slip.id, 'd14_monthly') is distinct from 40.17
     or pg_temp.line(v_slip.id, 'reserve_fund_monthly') is distinct from 46.17
     or pg_temp.line(v_slip.id, 'iess_employer') is distinct from 61.80
     or pg_temp.line(v_slip.id, 'iece') is distinct from 2.77
     or pg_temp.line(v_slip.id, 'secap') is distinct from 2.77
     or pg_temp.line(v_slip.id, 'vacation_provision') is distinct from 23.10 then
    raise exception 'mesero: algún rubro no da el valor de libro: %',
      (select string_agg(concept || '=' || amount, ' ' order by position) from public.payroll_lines where slip_id = v_slip.id);
  end if;

  -- Solo con el SBU: neto 556,94 y costo 681,13; con los décimos
  -- acumulados (con su pedido escrito), neto 476,60 y el mismo costo.
  v_e := pg_temp.mk_emp('Basico', '9900000402', date '1995-01-01', date '2024-01-01', 482);
  perform public.payroll_calculate_slip(v_run, v_e);
  select * into strict v_slip from public.payroll_slips where run_id = v_run and employee_id = v_e;
  if v_slip.net is distinct from 556.94 or v_slip.employer_cost is distinct from 681.13 then
    raise exception 'solo con el SBU: neto %, costo % (esperado 556,94 / 681,13)', v_slip.net, v_slip.employer_cost;
  end if;
  update public.employee_payroll set d13_mode = 'accumulated', d14_mode = 'accumulated',
         decimos_request_on = date '2024-01-10' where employee_id = v_e;
  delete from public.payroll_slips where run_id = v_run and employee_id = v_e;
  perform public.payroll_calculate_slip(v_run, v_e);
  select * into strict v_slip from public.payroll_slips where run_id = v_run and employee_id = v_e;
  if v_slip.net is distinct from 476.60 or v_slip.employer_cost is distinct from 681.13
     or pg_temp.line(v_slip.id, 'd13_provision') is distinct from 40.17 then
    raise exception 'décimos acumulados: neto %, costo % (esperado 476,60 / 681,13)', v_slip.net, v_slip.employer_cost;
  end if;

  -- 4b) Impuesto a la renta (diciembre; enero a noviembre no pasaron por el
  --     sistema). 2.000 al mes: 816,28 al año. Desde D114 (docs/09; RLRTI
  --     art. 104: enero no lleva retención y el año se reparte en 11) lo
  --     presunto de enero a noviembre son 10/11 y no 11/12: 816,28 − 742,07
  --     = 74,21 (antes 68,02); con 3.000 de gastos personales (rebaja 540),
  --     276,28 − 251,16 = 25,12 (antes 23,02); con un bono de 1.000 este mes
  --     (impuesto 924,94; el bono no se proyecta a los otros meses), 924,94 −
  --     742,07 = 182,87 (antes 176,68).
  v_e := pg_temp.mk_emp('Renta', '9900000403', date '1985-01-01', date '2020-01-01', 2000);
  perform public.payroll_calculate_slip(v_run, v_e);
  if (select income_tax from public.payroll_slips where run_id = v_run and employee_id = v_e) is distinct from 74.21 then
    raise exception 'IR sin gastos: % (esperado 74,21)',
      (select income_tax from public.payroll_slips where run_id = v_run and employee_id = v_e);
  end if;
  update public.employee_payroll set ir_personal_expenses = 3000 where employee_id = v_e;
  delete from public.payroll_slips where run_id = v_run and employee_id = v_e;
  perform public.payroll_calculate_slip(v_run, v_e);
  if (select income_tax from public.payroll_slips where run_id = v_run and employee_id = v_e) is distinct from 25.12 then
    raise exception 'IR con gastos personales: % (esperado 25,12)',
      (select income_tax from public.payroll_slips where run_id = v_run and employee_id = v_e);
  end if;
  update public.employee_payroll set ir_personal_expenses = 0 where employee_id = v_e;
  insert into public.payroll_adjustments (run_id, employee_id, kind, amount, note)
  values (v_run, v_e, 'bonus', 1000, 'bono de diciembre');
  delete from public.payroll_slips where run_id = v_run and employee_id = v_e;
  perform public.payroll_calculate_slip(v_run, v_e);
  if (select income_tax from public.payroll_slips where run_id = v_run and employee_id = v_e) is distinct from 182.87 then
    raise exception 'IR con un bono: % (esperado 182,87)',
      (select income_tax from public.payroll_slips where run_id = v_run and employee_id = v_e);
  end if;
  -- Entró en julio: el empleador anterior le pagó 12.000 (con 1.134 de
  -- aporte al IESS) y le retuvo 408,12 → 68,03.
  v_e := pg_temp.mk_emp('Anterior', '9900000404', date '1985-01-01', date '2026-07-01', 2000);
  update public.employee_payroll set ir_other_income = 12000, ir_other_iess = 1134, ir_other_withheld = 408.12
   where employee_id = v_e;
  perform public.payroll_calculate_slip(v_run, v_e);
  if (select income_tax from public.payroll_slips where run_id = v_run and employee_id = v_e) is distinct from 68.03 then
    raise exception 'IR con lo retenido por el empleador anterior: % (esperado 68,03)',
      (select income_tax from public.payroll_slips where run_id = v_run and employee_id = v_e);
  end if;
  -- Otro empleador paga más: aquí no se retiene, con aviso.
  update public.employee_payroll set ir_other_income = 30000, ir_other_withheld = 0, ir_withholding_agent = false
   where employee_id = v_e;
  delete from public.payroll_slips where run_id = v_run and employee_id = v_e;
  perform public.payroll_calculate_slip(v_run, v_e);
  select * into strict v_slip from public.payroll_slips where run_id = v_run and employee_id = v_e;
  if v_slip.income_tax is distinct from 0 or jsonb_array_length(v_slip.warnings) < 1 then
    raise exception 'IR con otro empleador que paga más: % %', v_slip.income_tax, v_slip.warnings;
  end if;

  -- Contrato eventual: recargo del 35 % del SBU (168,70).
  v_e := pg_temp.mk_emp('Eventual', '9900000405', date '1995-01-01', date '2026-01-02', 482);
  update public.employee_payroll set contract_type = 'eventual' where employee_id = v_e;
  perform public.payroll_calculate_slip(v_run, v_e);
  select * into strict v_slip from public.payroll_slips where run_id = v_run and employee_id = v_e;
  if pg_temp.line(v_slip.id, 'temporary_surcharge') is distinct from 168.70 or v_slip.gross is distinct from 650.70 then
    raise exception 'contrato eventual: recargo %, base %', pg_temp.line(v_slip.id, 'temporary_surcharge'), v_slip.gross;
  end if;

  -- Un sueldo bajo el SBU vigente bloquea la revisión.
  v_e := pg_temp.mk_emp('Bajo', '9900000406', date '1995-01-01', date '2025-03-01', 470);
  perform public.payroll_calculate_slip(v_run, v_e);
  if jsonb_array_length((select blockers from public.payroll_slips where run_id = v_run and employee_id = v_e)) is distinct from 1 then
    raise exception 'un sueldo bajo el SBU no bloquea';
  end if;

  -- 4c) Novedades en días comerciales (febrero y marzo de 2026).
  insert into public.payroll_runs (period) values (date '2026-02-01') returning id into v_run;
  v_e := pg_temp.mk_emp('FebSinPago', '9900000411', date '1990-01-01', date '2024-01-01', 482);
  insert into public.employee_leaves (employee_id, kind, starts_on, ends_on, paid_by)
  values (v_e, 'licencia_sin_sueldo', date '2026-02-01', date '2026-02-28', 'sin_pago');
  perform public.payroll_calculate_slip(v_run, v_e);
  select * into strict v_slip from public.payroll_slips where run_id = v_run and employee_id = v_e;
  if v_slip.paid_days is distinct from 0 or pg_temp.line(v_slip.id, 'salary') is distinct from 0 then
    raise exception 'febrero sin sueldo: % días', v_slip.paid_days;
  end if;
  v_e := pg_temp.mk_emp('FebMitad', '9900000412', date '1990-01-01', date '2024-01-01', 482);
  insert into public.employee_leaves (employee_id, kind, starts_on, ends_on, paid_by)
  values (v_e, 'licencia_sin_sueldo', date '2026-02-15', date '2026-02-28', 'sin_pago');
  -- Una novedad duplicada no resta dos veces.
  insert into public.employee_leaves (employee_id, kind, starts_on, ends_on, paid_by)
  values (v_e, 'licencia_sin_sueldo', date '2026-02-20', date '2026-02-25', 'sin_pago');
  perform public.payroll_calculate_slip(v_run, v_e);
  if (select paid_days from public.payroll_slips where run_id = v_run and employee_id = v_e) is distinct from 14 then
    raise exception 'del 15 al 28 de febrero sin sueldo: % días (esperado 14)',
      (select paid_days from public.payroll_slips where run_id = v_run and employee_id = v_e);
  end if;
  v_e := pg_temp.mk_emp('FebMaternidad', '9900000413', date '1990-01-01', date '2024-01-01', 482);
  insert into public.employee_leaves (employee_id, kind, starts_on, ends_on, paid_by, employer_pct)
  values (v_e, 'maternidad', date '2026-02-01', date '2026-02-28', 'mixto', 25);
  perform public.payroll_calculate_slip(v_run, v_e);
  select * into strict v_slip from public.payroll_slips where run_id = v_run and employee_id = v_e;
  if v_slip.paid_days is distinct from 7.50 or pg_temp.line(v_slip.id, 'salary') is distinct from 120.50 then
    raise exception 'maternidad mixta: % días, sueldo %', v_slip.paid_days, pg_temp.line(v_slip.id, 'salary');
  end if;
  insert into public.payroll_runs (period) values (date '2026-03-01') returning id into v_run;
  v_e := pg_temp.mk_emp('MarSinPago', '9900000414', date '1990-01-01', date '2024-01-01', 482);
  insert into public.employee_leaves (employee_id, kind, starts_on, ends_on, paid_by)
  values (v_e, 'licencia_sin_sueldo', date '2026-03-16', date '2026-03-31', 'sin_pago');
  perform public.payroll_calculate_slip(v_run, v_e);
  if (select paid_days from public.payroll_slips where run_id = v_run and employee_id = v_e) is distinct from 15 then
    raise exception 'del 16 al 31 de marzo sin sueldo: % días (esperado 15)',
      (select paid_days from public.payroll_slips where run_id = v_run and employee_id = v_e);
  end if;
  -- Fondos de reserva desde el aniversario (10 de marzo) sin los días de
  -- una licencia posterior: 16 de 25 días → 21,41.
  v_e := pg_temp.mk_emp('Aniversario', '9900000415', date '1990-01-01', date '2025-03-10', 482);
  insert into public.employee_leaves (employee_id, kind, starts_on, ends_on, paid_by)
  values (v_e, 'licencia_sin_sueldo', date '2026-03-20', date '2026-03-24', 'sin_pago');
  perform public.payroll_calculate_slip(v_run, v_e);
  select * into strict v_slip from public.payroll_slips where run_id = v_run and employee_id = v_e;
  if v_slip.paid_days is distinct from 25 or pg_temp.line(v_slip.id, 'reserve_fund_monthly') is distinct from 21.41 then
    raise exception 'fondos del mes del aniversario: % días, %', v_slip.paid_days, pg_temp.line(v_slip.id, 'reserve_fund_monthly');
  end if;

  -- 4d) Décimos acumulados: el D14 de la Sierra se paga en julio y el D13 en
  --     noviembre, con lo acumulado en los roles cerrados (482 cada uno).
  v_e := pg_temp.mk_emp('Acumula', '9900000421', date '1990-01-01', date '2024-01-01', 482);
  update public.employee_payroll set d13_mode = 'accumulated', d14_mode = 'accumulated',
         decimos_request_on = date '2024-01-10' where employee_id = v_e;
  for v_i in 0..10 loop
    insert into public.payroll_runs (period) values ((date '2025-08-01' + make_interval(months => v_i))::date)
    on conflict (tenant_id, period) do nothing;
    select id into v_run from public.payroll_runs where period = (date '2025-08-01' + make_interval(months => v_i))::date;
    insert into public.payroll_slips (run_id, employee_id, branch_id, snapshot, paid_days, gross, taxable,
      income_total, deduction_total, net, employer_cost)
    values (v_run, v_e, v_branch, '{"hours_per_week": 40}', 30, 482, 436.45, 482, 45.55, 436.45, 600)
    returning id into v_sid;
    insert into public.payroll_lines (slip_id, position, concept, side, amount, formula) values
      (v_sid, 1, 'd13_provision', 'employer', 40.17, 'prueba'),
      (v_sid, 2, 'd14_provision', 'employer', 40.17, 'prueba');
    update public.payroll_runs set status = 'closed' where id = v_run;
  end loop;
  insert into public.payroll_runs (period) values (date '2026-07-01') returning id into v_run;
  perform public.payroll_calculate_slip(v_run, v_e);
  select * into strict v_slip from public.payroll_slips where run_id = v_run and employee_id = v_e;
  if pg_temp.line(v_slip.id, 'd14_accumulated') is distinct from 482.00 or pg_temp.line(v_slip.id, 'd14_provision') is not null then
    raise exception 'décimo cuarto acumulado de la Sierra en julio: %', pg_temp.line(v_slip.id, 'd14_accumulated');
  end if;
  update public.payroll_runs set status = 'closed' where id = v_run;
  for v_i in 0..2 loop
    insert into public.payroll_runs (period) values ((date '2026-08-01' + make_interval(months => v_i))::date)
    returning id into v_run;
    perform public.payroll_calculate_slip(v_run, v_e);
    update public.payroll_runs set status = 'closed' where id = v_run;
  end loop;
  insert into public.payroll_runs (period) values (date '2026-11-01') returning id into v_run;
  perform public.payroll_calculate_slip(v_run, v_e);
  select * into strict v_slip from public.payroll_slips where run_id = v_run and employee_id = v_e;
  if pg_temp.line(v_slip.id, 'd13_accumulated') is distinct from 482.00 then
    raise exception 'décimo tercero acumulado en noviembre: %', pg_temp.line(v_slip.id, 'd13_accumulated');
  end if;
  raise notice 'G12 casos de libro, novedades, IR y décimos: OK';
end $$;
rollback;

-- 4e y 4f, aparte: solo con las personas de la prueba en la nómina.
begin;
set local session_replication_role = replica;
delete from public.payroll_lines;
delete from public.payroll_slips;
delete from public.payroll_adjustments;
delete from public.payroll_runs;
set local session_replication_role = origin;
update public.employees set status = 'terminated', terminated_on = hired_on;

-- 4e) El flujo por las RPC, con usuarios simulados: crear calcula y guarda
--     la versión de cada parámetro; cambios después de calcular obligan a
--     recalcular; un mes revisado no acepta marcaciones; quien revisó no
--     aprueba; los avisos legales sin confirmar frenan el cierre; la
--     persona ve su rol solo cerrado; una cerrada no cambia por nada.
do $$
declare
  v_branch uuid := (select id from public.branches where is_default limit 1);
  v_a      uuid := pg_temp.mk_admin();
  v_b      uuid := pg_temp.mk_admin();
  v_w      uuid := gen_random_uuid();
  v_e      uuid;
  v_other  uuid;
  v_run    uuid;
  v_slip   uuid;
  v_r      jsonb;
  v_n      int;
  v_own    int;
  v_ver    uuid;
  v_blocked boolean;
begin
  update public.module_switches set enabled = true where key = 'module_rrhh';
  -- F-199: los avisos de cambios legales que ya trae la base (la tabla del IR
  -- corregida) no son de esta prueba; los suyos los crea y confirma ella.
  delete from public.legal_param_notices;
  insert into auth.users (id, email) values (v_w, 'w-' || v_w || '@ci.test');
  v_e := pg_temp.mk_emp('Flujo', '9900000431', date '1990-01-01', date '2024-01-02', 482);
  update public.employees set user_id = v_w where id = v_e;
  v_other := pg_temp.mk_emp('Otra', '9900000432', date '1990-01-01', date '2024-01-02', 482);

  -- Si falta un parámetro del mes, no queda una nómina sin calcular.
  update public.legal_parameter_versions set applies_to = date '2026-04-30'
   where key = 'family_basket' and applies_from = date '2026-01-01';
  perform pg_temp.as_user(v_a);
  v_r := public.create_payroll_run('{"period": "2026-05"}');
  if v_r->>'error' is distinct from 'not_configured'
     or exists (select 1 from public.payroll_runs where period = date '2026-05-01') then
    raise exception 'una nómina sin parámetros quedó abierta: %', v_r;
  end if;
  update public.legal_parameter_versions set applies_to = date '2026-12-31'
   where key = 'family_basket' and applies_from = date '2026-01-01';

  v_r := public.create_payroll_run('{"period": "2026-06"}');
  v_run := (v_r->>'id')::uuid;
  if v_r->>'ok' is distinct from 'true'
     or (select params->'sbu'->>'value' from public.payroll_runs where id = v_run) is distinct from '482'
     or exists (select 1 from unnest(public.payroll_param_keys()) k
                 where not ((select params from public.payroll_runs where id = v_run) ? k)) then
    raise exception 'crear no guardó la versión de cada parámetro: %', v_r;
  end if;
  select id into strict v_slip from public.payroll_slips where run_id = v_run and employee_id = v_e;

  -- Un ajuste de alguien sin rol, una multa sin reglamento y un neto negativo.
  v_r := public.save_payroll_adjustment(jsonb_build_object('run_id', v_run,
           'employee_id', pg_temp.mk_emp('SinRol', '9900000433', date '1990-01-01', date '2026-07-01', 482),
           'kind', 'bonus', 'amount', 10, 'note', 'no entra en junio'));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'un ajuste de alguien sin rol se aceptó: %', v_r;
  end if;
  v_r := public.save_payroll_adjustment(jsonb_build_object('run_id', v_run, 'employee_id', v_e,
           'kind', 'fine', 'amount', 20, 'note', 'faltante de caja'));
  if v_r->>'error' is distinct from 'invalid_state' then
    raise exception 'una multa sin reglamento interno se aceptó: %', v_r;
  end if;
  v_r := public.save_payroll_adjustment(jsonb_build_object('run_id', v_run, 'employee_id', v_e,
           'kind', 'advance', 'amount', 2000, 'note', 'anticipo de prueba'));
  v_r := public.advance_payroll_run(jsonb_build_object('run_id', v_run, 'action', 'review'));
  if v_r->>'error' is distinct from 'invalid_state' then
    raise exception 'se revisó con un neto negativo: %', v_r;
  end if;
  v_r := public.delete_payroll_adjustment((select id from public.payroll_adjustments where run_id = v_run and kind = 'advance'));

  -- La persona, con la nómina en borrador, no ve su rol (cada cálculo
  -- vuelve a crear los roles: se busca el actual).
  select id into strict v_slip from public.payroll_slips where run_id = v_run and employee_id = v_e;
  perform pg_temp.as_user(v_w);
  if exists (select 1 from jsonb_array_elements(public.my_payslips()->'payslips') s where s->>'period' like '2026-06%')
     or public.payslip_detail(jsonb_build_object('slip_id', v_slip))->>'error' is distinct from 'forbidden' then
    raise exception 'la persona vio su rol en borrador';
  end if;
  set local role authenticated;
  select count(*) into v_n from public.payroll_slips;
  reset role;
  if v_n <> 0 then
    raise exception 'la persona leyó roles en borrador por REST: %', v_n;
  end if;

  -- Un cambio después de calcular obliga a recalcular.
  perform pg_temp.as_user(v_a);
  perform pg_temp.day_entry(v_e, date '2026-06-10', '08:00', '20:00');
  v_r := public.advance_payroll_run(jsonb_build_object('run_id', v_run, 'action', 'review'));
  if v_r->>'error' is distinct from 'invalid_state' then
    raise exception 'se revisó con datos cambiados después de calcular: %', v_r;
  end if;
  v_r := public.calculate_payroll(jsonb_build_object('run_id', v_run));
  v_r := public.advance_payroll_run(jsonb_build_object('run_id', v_run, 'action', 'review'));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'no se revisó tras recalcular: %', v_r;
  end if;
  -- Un mes revisado no acepta marcaciones ni novedades a mano.
  v_r := public.save_time_entry(jsonb_build_object('employee_id', v_e, 'clock_in', '2026-06-11T08:00:00-05:00',
           'clock_out', '2026-06-11T16:00:00-05:00', 'note', 'después de revisar'));
  if v_r->>'error' is distinct from 'invalid_state' then
    raise exception 'un mes revisado aceptó una marcación: %', v_r;
  end if;
  v_r := public.save_employee_leave(jsonb_build_object('employee_id', v_e, 'kind', 'permiso',
           'starts_on', '2026-06-15', 'ends_on', '2026-06-15'));
  if v_r->>'error' is distinct from 'invalid_state' then
    raise exception 'un mes revisado aceptó una novedad: %', v_r;
  end if;

  -- Quien revisó no aprueba; otra persona sí. Un aviso legal sin confirmar
  -- frena el cierre hasta que RRHH y contabilidad lo confirman.
  v_r := public.advance_payroll_run(jsonb_build_object('run_id', v_run, 'action', 'approve'));
  if v_r->>'error' is distinct from 'forbidden' then
    raise exception 'quien revisó aprobó: %', v_r;
  end if;
  perform pg_temp.as_user(v_b);
  v_r := public.advance_payroll_run(jsonb_build_object('run_id', v_run, 'action', 'approve'));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'otra persona no pudo aprobar: %', v_r;
  end if;
  select id into v_ver from public.legal_parameter_versions where key = 'sbu' and applies_from = date '2026-01-01';
  insert into public.legal_param_notices (tenant_id, version_id) values (public.current_tenant_id(), v_ver);
  v_r := public.advance_payroll_run(jsonb_build_object('run_id', v_run, 'action', 'close'));
  if v_r->>'error' is distinct from 'invalid_state' then
    raise exception 'se cerró con un aviso legal sin confirmar: %', v_r;
  end if;
  perform public.confirm_legal_notice(jsonb_build_object('notice_id',
            (select id from public.legal_param_notices where version_id = v_ver), 'as', 'hr'));
  perform public.confirm_legal_notice(jsonb_build_object('notice_id',
            (select id from public.legal_param_notices where version_id = v_ver), 'as', 'accounting'));
  v_r := public.advance_payroll_run(jsonb_build_object('run_id', v_run, 'action', 'close'));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'no se cerró: %', v_r;
  end if;

  -- Cerrada: la persona ve el suyo y ningún otro.
  select id into strict v_slip from public.payroll_slips where run_id = v_run and employee_id = v_e;
  perform pg_temp.as_user(v_w);
  if not exists (select 1 from jsonb_array_elements(public.my_payslips()->'payslips') s where s->>'period' like '2026-06%')
     or public.payslip_detail(jsonb_build_object('slip_id', v_slip))->>'ok' is distinct from 'true'
     or public.payslip_detail(jsonb_build_object('slip_id',
          (select id from public.payroll_slips where run_id = v_run and employee_id = v_other)))->>'error' is distinct from 'forbidden' then
    raise exception 'la persona no ve su rol cerrado o ve el de otra';
  end if;
  set local role authenticated;
  select count(*) into v_n from public.payroll_slips where employee_id <> v_e;
  select count(*) + v_n into v_n from public.payroll_runs;
  select count(*) into v_own from public.payroll_slips where employee_id = v_e and run_id = v_run;
  reset role;
  if v_n <> 0 or v_own <> 1 then
    raise exception 'por REST la persona leyó % roles ajenos o nóminas, y % suyos (esperado 0 y 1)', v_n, v_own;
  end if;

  -- Cerrada: no se recalcula, no se devuelve, no se toca ni se vacía.
  perform pg_temp.as_user(v_a);
  if public.calculate_payroll(jsonb_build_object('run_id', v_run))->>'error' is distinct from 'invalid_state'
     or public.advance_payroll_run(jsonb_build_object('run_id', v_run, 'action', 'return', 'reason', 'intento'))->>'error'
        is distinct from 'invalid_state' then
    raise exception 'una nómina cerrada se recalculó o se devolvió';
  end if;
  v_blocked := false;
  begin
    perform public.payroll_calculate_slip(v_run, v_other);
  exception when check_violation then v_blocked := true;
  end;
  if not v_blocked then raise exception 'se agregó un rol a una nómina cerrada'; end if;
  v_blocked := false;
  begin
    update public.payroll_lines set amount = 0 where slip_id = v_slip;
  exception when check_violation then v_blocked := true;
  end;
  if not v_blocked then raise exception 'se cambió un rubro de una nómina cerrada'; end if;
  v_blocked := false;
  begin
    update public.payroll_runs set status = 'draft' where id = v_run;
  exception when check_violation then v_blocked := true;
  end;
  if not v_blocked then raise exception 'se reabrió una nómina cerrada'; end if;
  v_blocked := false;
  begin
    truncate public.payroll_lines;
  exception when check_violation then v_blocked := true;
  end;
  if not v_blocked then raise exception 'se vació la tabla de rubros'; end if;

  -- Un rubro no se muda de una nómina cerrada a un borrador.
  v_r := public.create_payroll_run('{"period": "2026-04"}');
  v_blocked := false;
  begin
    update public.payroll_lines set slip_id = (select id from public.payroll_slips
                                                where run_id = (v_r->>'id')::uuid limit 1)
     where slip_id = v_slip;
  exception when check_violation then v_blocked := true;
  end;
  if not v_blocked then raise exception 'un rubro se mudó de una nómina cerrada'; end if;
  raise notice 'G12 flujo, permisos y nómina cerrada: OK';
end $$;

-- 4f) Los permisos de nómina son de todo el negocio: un rol asignado solo a
--     una sucursal no los abre (con dos sucursales).
do $$
declare
  v_u      uuid := gen_random_uuid();
  v_hr     uuid := (select id from public.roles where system_key = 'hr' limit 1);
  v_main   uuid := (select id from public.branches where is_default limit 1);
begin
  insert into public.branches (legal_entity_id, name, address, city)
  values ((select id from public.legal_entities where is_default limit 1), 'CI segunda', 'Calle 1', 'Quito');
  insert into auth.users (id, email) values (v_u, 'rrhh-' || v_u || '@ci.test');
  update public.profiles set role = 'personal' where id = v_u;
  insert into public.staff_roles (user_id, role_id, branch_id) values (v_u, v_hr, v_main);
  perform pg_temp.as_user(v_u);
  if not public.has_permission('payroll.review') or public.has_tenant_permission('payroll.review')
     or public.payroll_runs_overview()->>'error' is distinct from 'forbidden' then
    raise exception 'un permiso de nómina de una sola sucursal abrió la nómina';
  end if;
  insert into public.staff_roles (user_id, role_id) values (v_u, v_hr);
  if not public.has_tenant_permission('payroll.review') then
    raise exception 'el permiso de todo el negocio no abrió la nómina';
  end if;
  raise notice 'G12 permisos de todo el negocio: OK';
end $$;
rollback;

-- Un rol cerrado de la historia (para el IR del año y los décimos
-- acumulados): la nómina del mes queda cerrada, con los rubros que se pidan.
create or replace function pg_temp.closed_slip(p_emp uuid, p_period date, p_gross numeric, p_taxable numeric,
                                               p_tax numeric, p_concepts text[])
returns void language plpgsql as $$
declare
  v_run uuid;
  v_sid uuid;
  v_c   text;
  v_i   int := 0;
begin
  execute 'set local session_replication_role = replica';
  insert into public.payroll_runs (period, status) values (p_period, 'closed')
  on conflict (tenant_id, period) do update set status = 'closed'
  returning id into v_run;
  insert into public.payroll_slips (run_id, employee_id, branch_id, snapshot, paid_days, gross, taxable, income_tax,
    income_total, deduction_total, net, employer_cost)
  values (v_run, p_emp, (select branch_id from public.employees where id = p_emp), '{"hours_per_week": 40}', 30,
          p_gross, p_taxable, p_tax, p_gross, p_gross - p_taxable + p_tax, p_taxable - p_tax, p_gross)
  returning id into v_sid;
  foreach v_c in array p_concepts loop
    v_i := v_i + 1;
    insert into public.payroll_lines (slip_id, position, concept, side, amount, formula)
    values (v_sid, v_i, v_c, 'employer', round(p_gross / 12, 2), 'historia de prueba');
  end loop;
  execute 'set local session_replication_role = origin';
end $$;

-- 4g) G12 (segunda revisión), el cálculo: horas por minuto, multas con
--     reglamento y tope, décimos de meses anteriores, el D14 de la Costa en
--     febrero, lo acumulado que se paga aunque la persona pase a mensual,
--     quien sale en el mes de pago, el IR al salir con meses cerrados, las
--     exoneraciones, las novedades mixtas sin porcentaje y la lactancia que
--     no descuenta días.
begin;
set local session_replication_role = replica;
delete from public.payroll_lines;
delete from public.payroll_slips;
delete from public.payroll_adjustments;
delete from public.payroll_runs;
set local session_replication_role = origin;
do $$
declare
  v_entity uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_costa  uuid;
  v_run    uuid;
  v_e      uuid;
  v_e2     uuid;
  v_slip   public.payroll_slips%rowtype;
  v_ir     numeric;
  v_i      int;
begin
  -- 20 minutos suplementarios: 482 × 20/60 × 1,5 / 240 = 1,00 (con horas
  -- redondeadas a 0,33 daría 0,99).
  insert into public.payroll_runs (period) values (date '2026-07-01') returning id into v_run;
  v_e := pg_temp.mk_emp('Veinte', '9900000441', date '1990-01-01', date '2024-01-01', 482);
  perform pg_temp.day_entry(v_e, date '2026-07-08', '08:00', '16:20');
  perform public.payroll_calculate_slip(v_run, v_e);
  select * into strict v_slip from public.payroll_slips where run_id = v_run and employee_id = v_e;
  if pg_temp.line(v_slip.id, 'supplementary') is distinct from 1.00 then
    raise exception '20 minutos suplementarios: % (esperado 1,00)', pg_temp.line(v_slip.id, 'supplementary');
  end if;

  -- Multa con reglamento: 100 sobre 482 se recorta al 10 % (48,20) con
  -- aviso; sin reglamento, bloquea. Décimos de meses anteriores: un ingreso
  -- que no toca la base del IESS.
  update public.legal_entities set internal_regulation_approved_on = date '2026-01-01' where id = v_entity;
  v_e := pg_temp.mk_emp('Multa', '9900000442', date '1990-01-01', date '2024-01-01', 482);
  insert into public.payroll_adjustments (run_id, employee_id, kind, amount, note) values
    (v_run, v_e, 'fine', 100, 'multa de prueba'), (v_run, v_e, 'decimos_prior', 50, 'décimos de 2025');
  perform public.payroll_calculate_slip(v_run, v_e);
  select * into strict v_slip from public.payroll_slips where run_id = v_run and employee_id = v_e;
  if pg_temp.line(v_slip.id, 'fine') is distinct from 48.20 or jsonb_array_length(v_slip.warnings) < 1
     or pg_temp.line(v_slip.id, 'decimos_prior') is distinct from 50.00
     or v_slip.gross is distinct from 482.00 or pg_temp.line(v_slip.id, 'iess_personal') is distinct from 45.55 then
    raise exception 'multa con tope o décimos anteriores: %',
      (select string_agg(concept || '=' || amount, ' ' order by position) from public.payroll_lines where slip_id = v_slip.id);
  end if;
  update public.legal_entities set internal_regulation_approved_on = null where id = v_entity;
  delete from public.payroll_slips where run_id = v_run and employee_id = v_e;
  perform public.payroll_calculate_slip(v_run, v_e);
  if not exists (select 1 from public.payroll_slips s, jsonb_array_elements_text(s.blockers) b
                  where s.run_id = v_run and s.employee_id = v_e and b like '%reglamento interno%') then
    raise exception 'una multa sin reglamento no bloqueó';
  end if;

  -- Una novedad mixta sin porcentaje (entrada por fuera) bloquea; una
  -- lactancia marcada como del IESS no descuenta días.
  v_e := pg_temp.mk_emp('Mixta', '9900000443', date '1990-01-01', date '2024-01-01', 482);
  insert into public.employee_leaves (employee_id, kind, starts_on, ends_on, paid_by)
  values (v_e, 'enfermedad', date '2026-07-06', date '2026-07-10', 'mixto');
  perform public.payroll_calculate_slip(v_run, v_e);
  if not exists (select 1 from public.payroll_slips s, jsonb_array_elements_text(s.blockers) b
                  where s.run_id = v_run and s.employee_id = v_e and b like '%mixta%') then
    raise exception 'una novedad mixta sin porcentaje no bloqueó';
  end if;
  v_e := pg_temp.mk_emp('Lactante', '9900000444', date '1990-01-01', date '2024-01-01', 482);
  insert into public.employee_leaves (employee_id, kind, starts_on, ends_on, paid_by)
  values (v_e, 'lactancia', date '2026-07-01', date '2026-07-31', 'iess');
  perform public.payroll_calculate_slip(v_run, v_e);
  if (select paid_days from public.payroll_slips where run_id = v_run and employee_id = v_e) is distinct from 30 then
    raise exception 'la lactancia descontó días';
  end if;

  -- D14 acumulado en la Costa: se paga en febrero con marzo a enero (482).
  insert into public.branches (legal_entity_id, name, labor_region, status)
  values (v_entity, 'CI Costa', 'costa', 'active') returning id into v_costa;
  v_e := pg_temp.mk_emp('Costa', '9900000445', date '1990-01-01', date '2024-01-01', 482);
  update public.employees set branch_id = v_costa where id = v_e;
  update public.employee_payroll set d14_mode = 'accumulated', decimos_request_on = date '2024-01-10' where employee_id = v_e;
  for v_i in 0..10 loop
    perform pg_temp.closed_slip(v_e, (date '2025-03-01' + make_interval(months => v_i))::date, 482, 436.45, 0,
                                array['d13_monthly', 'd14_provision']);
  end loop;
  insert into public.payroll_runs (period) values (date '2026-02-01') returning id into v_run;
  perform public.payroll_calculate_slip(v_run, v_e);
  select * into strict v_slip from public.payroll_slips where run_id = v_run and employee_id = v_e;
  if pg_temp.line(v_slip.id, 'd14_accumulated') is distinct from 482.00 or pg_temp.line(v_slip.id, 'd14_provision') is not null then
    raise exception 'D14 acumulado de la Costa en febrero: %', pg_temp.line(v_slip.id, 'd14_accumulated');
  end if;

  -- Acumulados de agosto a diciembre de 2025 y mensuales desde enero: julio
  -- paga el D14 de esos 5 meses (200,83) además del mensual, y noviembre el
  -- D13 de diciembre (40,17).
  v_e := pg_temp.mk_emp('Cambia', '9900000446', date '1990-01-01', date '2024-01-01', 482);
  for v_i in 0..4 loop
    perform pg_temp.closed_slip(v_e, (date '2025-08-01' + make_interval(months => v_i))::date, 482, 436.45, 0,
                                array['d13_provision', 'd14_provision']);
  end loop;
  insert into public.payroll_runs (period) values (date '2026-07-01') on conflict (tenant_id, period) do nothing;
  select id into v_run from public.payroll_runs where period = date '2026-07-01';
  perform public.payroll_calculate_slip(v_run, v_e);
  select * into strict v_slip from public.payroll_slips where run_id = v_run and employee_id = v_e;
  if pg_temp.line(v_slip.id, 'd14_accumulated') is distinct from 200.83
     or pg_temp.line(v_slip.id, 'd14_monthly') is distinct from 40.17 then
    raise exception 'lo acumulado del D14 se perdió al pasar a mensual: % / %',
      pg_temp.line(v_slip.id, 'd14_accumulated'), pg_temp.line(v_slip.id, 'd14_monthly');
  end if;
  insert into public.payroll_runs (period) values (date '2026-11-01') returning id into v_run;
  perform public.payroll_calculate_slip(v_run, v_e);
  select * into strict v_slip from public.payroll_slips where run_id = v_run and employee_id = v_e;
  if pg_temp.line(v_slip.id, 'd13_accumulated') is distinct from 40.17
     or pg_temp.line(v_slip.id, 'd13_monthly') is distinct from 40.17 then
    raise exception 'lo acumulado del D13 se perdió al pasar a mensual: %', pg_temp.line(v_slip.id, 'd13_accumulated');
  end if;

  -- Quien sale en julio con el D14 acumulado: el rol no lo paga (va en la
  -- liquidación) y lo avisa.
  v_e := pg_temp.mk_emp('SaleJulio', '9900000447', date '1990-01-01', date '2024-01-01', 482);
  update public.employee_payroll set d14_mode = 'accumulated', decimos_request_on = date '2024-01-10' where employee_id = v_e;
  update public.employees set terminated_on = date '2026-07-20', status = 'terminated' where id = v_e;
  select id into v_run from public.payroll_runs where period = date '2026-07-01';
  perform public.payroll_calculate_slip(v_run, v_e);
  select * into strict v_slip from public.payroll_slips where run_id = v_run and employee_id = v_e;
  if pg_temp.line(v_slip.id, 'd14_accumulated') is not null or pg_temp.line(v_slip.id, 'd14_provision') is null
     or not exists (select 1 from jsonb_array_elements_text(v_slip.warnings) w where w like 'Sale este mes%') then
    raise exception 'quien sale en el mes de pago: %', v_slip.warnings;
  end if;

  -- IR al salir con meses cerrados del año: 5.000 al mes, de enero a mayo
  -- cerrados con 100 retenidos cada uno; sale el 15 de junio. Proyección
  -- 24.901,25 → 1.196,59; ya retenidos 500 → 696,59 en junio. Con 65 años o
  -- con 75 % de discapacidad, la exoneración lo baja a 0.
  insert into public.payroll_runs (period) values (date '2026-06-01') returning id into v_run;
  foreach v_e2 in array array[
      pg_temp.mk_emp('SaleRenta', '9900000448', date '1980-01-01', date '2020-01-01', 5000),
      pg_temp.mk_emp('SaleMayor', '9900000449', date '1960-01-01', date '2020-01-01', 5000),
      pg_temp.mk_emp('SaleDisc', '9900000450', date '1980-01-01', date '2020-01-01', 5000)] loop
    for v_i in 0..4 loop
      perform pg_temp.closed_slip(v_e2, (date '2026-01-01' + make_interval(months => v_i))::date, 5000, 4527.50, 100,
                                  array['d13_monthly']);
    end loop;
    update public.employees set terminated_on = date '2026-06-15', status = 'terminated' where id = v_e2;
  end loop;
  insert into public.employee_sensitive (employee_id, disability, disability_pct)
  values ((select id from public.employees where last_names = 'SaleDisc'), true, 75);
  for v_e2 in select id from public.employees where last_names in ('SaleRenta', 'SaleMayor', 'SaleDisc') loop
    perform public.payroll_calculate_slip(v_run, v_e2);
  end loop;
  select s.income_tax into v_ir from public.payroll_slips s join public.employees e on e.id = s.employee_id
   where s.run_id = v_run and e.last_names = 'SaleRenta';
  if v_ir is distinct from 696.59 then
    raise exception 'IR al salir con meses cerrados: % (esperado 696,59)', v_ir;
  end if;
  if exists (select 1 from public.payroll_slips s join public.employees e on e.id = s.employee_id
              where s.run_id = v_run and e.last_names in ('SaleMayor', 'SaleDisc') and s.income_tax <> 0) then
    raise exception 'la exoneración por edad o discapacidad no bajó el IR';
  end if;
  raise notice 'G12 segunda revisión, cálculo: OK';
end $$;
rollback;

-- 4h) G12 (segunda revisión), el flujo por las RPC con dos usuarios: lo que
--     vuelve vieja una nómina calculada (fichas, sucursales, una nómina
--     anterior que se cierra, un valor legal que empieza a mitad de mes),
--     los avisos legales, el cierre antes de fin de mes, el motivo para
--     devolver, subir al mínimo, el reglamento, borrar una revisada, las
--     novedades y marcaciones de un mes revisado, los feriados del día
--     siguiente y lo que devuelve el detalle.
begin;
set local session_replication_role = replica;
delete from public.payroll_lines;
delete from public.payroll_slips;
delete from public.payroll_adjustments;
delete from public.payroll_runs;
set local session_replication_role = origin;
update public.employees set status = 'terminated', terminated_on = hired_on;
do $$
declare
  v_branch uuid := (select id from public.branches where is_default limit 1);
  v_a      uuid := pg_temp.mk_admin();
  v_b      uuid := pg_temp.mk_admin();
  v_e      uuid;
  v_low    uuid;
  v_run    uuid;
  v_may    uuid;
  v_cur    uuid;
  v_r      jsonb;
  v_d      jsonb;
  v_ver    uuid;
  v_leave  uuid;
  v_entry  uuid;
  v_blocked boolean;
  v_today  date := (now() at time zone 'America/Guayaquil')::date;
begin
  update public.module_switches set enabled = true where key = 'module_rrhh';
  -- F-199: los avisos de cambios legales que ya trae la base (la tabla del IR
  -- corregida) no son de esta prueba; los suyos los crea y confirma ella.
  delete from public.legal_param_notices;
  perform pg_temp.as_user(v_a);
  v_e := pg_temp.mk_emp('Flujo2', '9900000461', date '1990-01-01', date '2024-01-02', 600);
  v_low := pg_temp.mk_emp('Bajo2', '9900000462', date '1990-01-01', date '2024-01-02', 470);

  -- Mayo: un sueldo bajo el mínimo bloquea; el detalle lo cuenta y «subir al
  -- mínimo» lo arregla y recalcula. Sin permiso de nómina no cambia nada.
  v_r := public.create_payroll_run('{"period": "2026-05"}');
  v_may := (v_r->>'id')::uuid;
  v_d := public.payroll_run_detail(jsonb_build_object('run_id', v_may));
  if (v_d->>'below_minimum')::int is distinct from 1 or jsonb_array_length(v_d->'run'->'blockers') is distinct from 1 then
    raise exception 'el detalle no cuenta el sueldo bajo el mínimo: %', v_d->'run'->'blockers';
  end if;
  -- Ajuste de alguien con nombre (aunque luego salga de la nómina) y las
  -- etiquetas de los parámetros por región.
  v_r := public.save_payroll_adjustment(jsonb_build_object('run_id', v_may, 'employee_id', v_e,
           'kind', 'bonus', 'amount', 10, 'note', 'bono de prueba'));
  v_d := public.payroll_run_detail(jsonb_build_object('run_id', v_may));
  if v_d->'adjustments'->0->>'last_names' is distinct from 'Flujo2'
     or not (v_d->'param_labels' ? 'd14_period_start_month') then
    raise exception 'el detalle no trae el nombre del ajuste o la etiqueta del D14: %', v_d->'adjustments';
  end if;
  v_r := public.raise_salaries_to_minimum(jsonb_build_object('run_id', v_may));
  if v_r->>'ok' is distinct from 'true' or (v_r->>'raised')::int is distinct from 1
     or (select base_salary from public.employee_payroll where employee_id = v_low) is distinct from 482.00
     or jsonb_array_length((select blockers from public.payroll_runs where id = v_may)) is distinct from 0 then
    raise exception 'subir al mínimo no arregló ni recalculó: %', v_r;
  end if;
  if public.set_internal_regulation(jsonb_build_object('legal_entity_id',
       (select legal_entity_id from public.branches where id = v_branch), 'approved_on', (v_today + 1)::text))->>'error'
       is distinct from 'invalid_input' then
    raise exception 'se aceptó un reglamento aprobado en el futuro';
  end if;

  -- Revisar y luego cambiar la ficha (algo que mueve el pago): no se
  -- aprueba sin recalcular. Guardarla sin cambios ya no la vuelve vieja (la
  -- huella mira el contenido, revisión de G14a decl-9).
  v_r := public.advance_payroll_run(jsonb_build_object('run_id', v_may, 'action', 'review'));
  if v_r->>'ok' is distinct from 'true' then raise exception 'no se revisó mayo: %', v_r; end if;
  update public.employee_payroll set updated_at = clock_timestamp() where employee_id = v_e;
  if (public.payroll_run_detail(jsonb_build_object('run_id', v_may))->>'stale') is distinct from 'false' then
    raise exception 'guardar la ficha sin cambios volvió vieja la nómina';
  end if;
  update public.employee_payroll set base_salary = base_salary + 1 where employee_id = v_e;
  perform pg_temp.as_user(v_b);
  if public.advance_payroll_run(jsonb_build_object('run_id', v_may, 'action', 'approve'))->>'error' is distinct from 'invalid_state'
     or (public.payroll_run_detail(jsonb_build_object('run_id', v_may))->>'stale') is distinct from 'true' then
    raise exception 'se aprobó una nómina con la ficha cambiada después de revisar';
  end if;
  -- Devolver pide motivo; se recalcula y vuelve a revisar.
  if public.advance_payroll_run(jsonb_build_object('run_id', v_may, 'action', 'return', 'reason', ''))->>'error'
       is distinct from 'invalid_input' then
    raise exception 'se devolvió sin motivo';
  end if;
  v_r := public.advance_payroll_run(jsonb_build_object('run_id', v_may, 'action', 'return', 'reason', 'ficha cambiada'));
  perform pg_temp.as_user(v_a);
  v_r := public.calculate_payroll(jsonb_build_object('run_id', v_may));
  v_r := public.advance_payroll_run(jsonb_build_object('run_id', v_may, 'action', 'review'));
  -- Una novedad o una marcación de un mes revisado no se borra ni se muda.
  set local session_replication_role = replica;
  insert into public.employee_leaves (employee_id, kind, starts_on, ends_on, paid_by)
  values (v_e, 'permiso', date '2026-05-20', date '2026-05-20', 'empleador') returning id into v_leave;
  insert into public.time_entries (employee_id, branch_id, clock_in, clock_out, source)
  values (v_e, v_branch, '2026-05-21 08:00-05', '2026-05-21 12:00-05', 'manual') returning id into v_entry;
  set local session_replication_role = origin;
  if public.delete_employee_leave(v_leave)->>'error' is distinct from 'invalid_state'
     or public.save_time_entry(jsonb_build_object('id', v_entry, 'employee_id', v_e, 'clock_in', '2026-04-21T08:00:00-05:00',
          'clock_out', '2026-04-21T12:00:00-05:00', 'note', 'la paso a abril'))->>'error' is distinct from 'invalid_state' then
    raise exception 'un mes revisado dejó borrar una novedad o mudar una marcación';
  end if;
  delete from public.employee_leaves where id = v_leave;
  delete from public.time_entries where id = v_entry;
  -- Una nómina revisada no se borra, ni por SQL.
  v_blocked := false;
  begin
    delete from public.payroll_runs where id = v_may;
  exception when check_violation then v_blocked := true;
  end;
  if not v_blocked then raise exception 'se borró una nómina revisada'; end if;

  -- Un aviso legal sin confirmar frena la aprobación; confirmado, se aprueba.
  select id into v_ver from public.legal_parameter_versions where key = 'iess_personal_pct' and scope = 'EC';
  insert into public.legal_param_notices (tenant_id, version_id) values (public.current_tenant_id(), v_ver);
  perform pg_temp.as_user(v_b);
  if jsonb_array_length(public.payroll_run_detail(jsonb_build_object('run_id', v_may))->'pending_notices') is distinct from 1
     or public.advance_payroll_run(jsonb_build_object('run_id', v_may, 'action', 'approve'))->>'error' is distinct from 'invalid_state' then
    raise exception 'se aprobó con un aviso legal sin confirmar';
  end if;
  perform public.confirm_legal_notice(jsonb_build_object('notice_id',
            (select id from public.legal_param_notices where version_id = v_ver), 'as', 'hr'));
  perform public.confirm_legal_notice(jsonb_build_object('notice_id',
            (select id from public.legal_param_notices where version_id = v_ver), 'as', 'accounting'));
  v_r := public.advance_payroll_run(jsonb_build_object('run_id', v_may, 'action', 'approve'));
  if v_r->>'ok' is distinct from 'true' then raise exception 'no se aprobó con el aviso confirmado: %', v_r; end if;

  -- Junio se calcula con mayo aprobado; al cerrar mayo, junio pide recalcular.
  perform pg_temp.as_user(v_a);
  v_r := public.create_payroll_run('{"period": "2026-06"}');
  v_run := (v_r->>'id')::uuid;
  if not exists (select 1 from jsonb_array_elements_text((select warnings from public.payroll_runs where id = v_run)) w
                  where w like 'Hay nóminas anteriores sin cerrar%') then
    raise exception 'junio no avisó que mayo sigue sin cerrar';
  end if;
  perform pg_temp.as_user(v_b);
  v_r := public.advance_payroll_run(jsonb_build_object('run_id', v_may, 'action', 'close'));
  if v_r->>'ok' is distinct from 'true'
     or (public.payroll_run_detail(jsonb_build_object('run_id', v_run))->>'stale') is distinct from 'true' then
    raise exception 'cerrar mayo no volvió vieja la nómina de junio: %', v_r;
  end if;
  perform pg_temp.as_user(v_a);
  v_r := public.calculate_payroll(jsonb_build_object('run_id', v_run));
  -- Cambiar la región de la sucursal también la vuelve vieja.
  v_r := public.set_branch_labor_region(jsonb_build_object('branch_id', v_branch, 'region', 'costa'));
  if (public.payroll_run_detail(jsonb_build_object('run_id', v_run))->>'stale') is distinct from 'true' then
    raise exception 'cambiar la región no volvió vieja la nómina';
  end if;
  v_r := public.set_branch_labor_region(jsonb_build_object('branch_id', v_branch, 'region', 'sierra'));
  v_r := public.calculate_payroll(jsonb_build_object('run_id', v_run));
  -- Un valor legal nuevo que empieza a mitad de mes (feriados desde el 15).
  update public.legal_parameter_versions set applies_to = date '2026-06-14'
   where key = 'holidays' and applies_from = date '2026-01-01';
  insert into public.legal_parameter_versions (key, scope, value, applies_from, applies_to, legal_basis, status,
    provisional, justification, approved_at)
  values ('holidays', 'EC', '["2026-06-16", "2026-08-10", "2026-10-09", "2026-11-02", "2026-11-03", "2026-12-25"]'::jsonb,
          date '2026-06-15', date '2026-12-31', 'Prueba', 'approved', false, 'Prueba de la CI', now());
  if (public.payroll_run_detail(jsonb_build_object('run_id', v_run))->>'stale') is distinct from 'true' then
    raise exception 'un valor legal de mitad de mes no volvió vieja la nómina';
  end if;

  -- El mes en curso: aprobada antes de fin de mes, no se cierra.
  v_r := public.create_payroll_run(jsonb_build_object('period', to_char(v_today, 'YYYY-MM')));
  v_cur := (v_r->>'id')::uuid;
  v_r := public.advance_payroll_run(jsonb_build_object('run_id', v_cur, 'action', 'review'));
  perform pg_temp.as_user(v_b);
  v_r := public.advance_payroll_run(jsonb_build_object('run_id', v_cur, 'action', 'approve'));
  if public.advance_payroll_run(jsonb_build_object('run_id', v_cur, 'action', 'close'))->>'error' is distinct from 'invalid_state' then
    raise exception 'se cerró la nómina de un mes que no termina: %', v_r;
  end if;

  -- Diciembre con una noche que pasa al 1 de enero: sin la lista de
  -- feriados del año que viene no se calcula; con ella, ese día es feriado.
  perform pg_temp.as_user(v_a);
  insert into public.payroll_runs (period) values (date '2026-12-01') returning id into v_run;
  perform pg_temp.day_entry(v_e, date '2026-12-31', '20:00', '04:00');
  v_r := public.calculate_payroll(jsonb_build_object('run_id', v_run));
  if v_r->>'error' is distinct from 'not_configured' or v_r->>'message' not like '%01/01/2027%' then
    raise exception 'diciembre se calculó sin los feriados del año que viene: %', v_r;
  end if;
  insert into public.legal_parameter_versions (key, scope, value, applies_from, applies_to, legal_basis, status,
    provisional, justification, approved_at)
  values ('holidays', 'EC', '["2027-01-01"]'::jsonb, date '2027-01-01', date '2027-12-31', 'Prueba', 'approved', false,
          'Prueba de la CI', now());
  v_r := public.calculate_payroll(jsonb_build_object('run_id', v_run));
  if v_r->>'ok' is distinct from 'true' or not ((select params from public.payroll_runs where id = v_run) ? 'holidays@next')
     or pg_temp.line((select id from public.payroll_slips where run_id = v_run and employee_id = v_e), 'extraordinary') is null then
    raise exception 'la noche del 31 al 1 no salió extraordinaria: %', v_r;
  end if;
  -- Un ajuste de alguien que deja de entrar en la nómina la bloquea, y una
  -- sucursal en Galápagos deja su aviso.
  v_r := public.save_payroll_adjustment(jsonb_build_object('run_id', v_run, 'employee_id', v_e,
           'kind', 'bonus', 'amount', 25, 'note', 'bono de diciembre'));
  update public.employees set status = 'terminated', terminated_on = date '2026-11-30' where id = v_e;
  update public.branches set labor_region = 'insular' where id = v_branch;
  v_r := public.calculate_payroll(jsonb_build_object('run_id', v_run));
  if not exists (select 1 from jsonb_array_elements_text((select blockers from public.payroll_runs where id = v_run)) b
                  where b like '%tiene ajustes%')
     or not exists (select 1 from jsonb_array_elements_text((select warnings from public.payroll_runs where id = v_run)) w
                     where w like 'Galápagos%') then
    raise exception 'el ajuste sin rol no bloqueó o faltó el aviso de Galápagos: %',
      (select blockers || warnings from public.payroll_runs where id = v_run);
  end if;
  raise notice 'G12 segunda revisión, flujo: OK';
end $$;
rollback;

-- 4i) Permisos por sucursal y lo propio (segunda revisión), con dos
--     sucursales y el acuerdo de confidencialidad firmado:
--     · un rol de RRHH de una sola sucursal no lee nóminas, sueldos ni
--       novedades por REST ni cambia fichas (D31); para todo el negocio, sí;
--     · hr.view de una sucursal no lee las marcaciones, turnos ni novedades
--       de la otra, ni la ficha del personal;
--     · nadie da permisos en un alcance mayor que el suyo;
--     · lo que mueve el pago propio lo registra otra persona;
--     · subir al mínimo con una nómina pide el permiso de nómina.
begin;
set local session_replication_role = replica;
delete from public.payroll_lines;
delete from public.payroll_slips;
delete from public.payroll_adjustments;
delete from public.payroll_runs;
set local session_replication_role = origin;
create or replace function pg_temp.mk_staff(p_role uuid, p_branch uuid)
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'staff-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_roles (user_id, role_id, branch_id) values (v_id, p_role, p_branch);
  insert into public.confidentiality_agreements (tenant_id, user_id, version)
  values (public.current_tenant_id(), v_id, (select value #>> '{}' from public.app_settings where key = 'confidentiality_version'));
  return v_id;
end $$;
do $$
declare
  v_main   uuid := (select id from public.branches where is_default limit 1);
  v_other  uuid;
  v_admin  uuid := pg_temp.mk_admin();
  v_hr     uuid := (select id from public.roles where system_key = 'hr' limit 1);
  v_view   uuid;
  v_grant  uuid;
  v_pay    uuid;
  v_appr   uuid;
  v_u      uuid;
  v_x      uuid;
  v_y      uuid;
  v_e      uuid;
  v_eb     uuid;
  v_run    uuid;
  v_r      jsonb;
  v_n      int;
begin
  update public.module_switches set enabled = true where key = 'module_rrhh';
  -- F-199: los avisos de cambios legales que ya trae la base (la tabla del IR
  -- corregida) no son de esta prueba; los suyos los crea y confirma ella.
  delete from public.legal_param_notices;
  insert into public.branches (legal_entity_id, name, address, city)
  values ((select legal_entity_id from public.branches where id = v_main), 'CI otra', 'Calle 3', 'Quito')
  returning id into v_other;
  perform pg_temp.as_user(v_admin);
  v_r := public.save_role('{"name": "CI solo ver", "permissions": ["hr.view"]}');
  v_view := (v_r->>'id')::uuid;
  v_r := public.save_role('{"name": "CI da nómina", "permissions": ["staff.manage", "payroll.approve", "hr.view"]}');
  v_grant := (v_r->>'id')::uuid;
  v_r := public.save_role('{"name": "CI aprueba", "permissions": ["payroll.approve"]}');
  v_appr := (v_r->>'id')::uuid;
  v_r := public.save_role('{"name": "CI fichas sin nómina", "permissions": ["hr.manage", "hr.view", "payroll.approve"]}');
  v_pay := (v_r->>'id')::uuid;

  -- Datos de las dos sucursales: una persona en cada una, con su novedad,
  -- su marcación y su turno; una nómina de mayo calculada.
  v_e := pg_temp.mk_emp('Matriz', '9900000471', date '1990-01-01', date '2024-01-01', 482);
  v_eb := pg_temp.mk_emp('OtraSuc', '9900000472', date '1990-01-01', date '2024-01-01', 482);
  update public.employees set branch_id = v_other where id = v_eb;
  insert into public.employee_leaves (employee_id, kind, starts_on, ends_on, paid_by) values
    (v_e, 'enfermedad', date '2026-05-04', date '2026-05-05', 'empleador'),
    (v_eb, 'enfermedad', date '2026-05-04', date '2026-05-05', 'empleador');
  perform pg_temp.day_entry(v_e, date '2026-05-06', '08:00', '16:00');
  perform pg_temp.day_entry(v_eb, date '2026-05-06', '08:00', '16:00');
  insert into public.work_shifts (employee_id, branch_id, starts_at, ends_at) values
    (v_e, v_main, '2026-05-07 08:00-05', '2026-05-07 16:00-05'),
    (v_eb, v_other, '2026-05-07 08:00-05', '2026-05-07 16:00-05');
  v_r := public.create_payroll_run('{"period": "2026-05"}');
  v_run := (v_r->>'id')::uuid;

  -- RRHH de una sola sucursal: nada de nómina, sueldos ni fichas.
  v_u := pg_temp.mk_staff(v_hr, v_main);
  perform pg_temp.as_user(v_u);
  set local role authenticated;
  select (select count(*) from public.payroll_runs) + (select count(*) from public.payroll_slips)
         + (select count(*) from public.employee_payroll) into v_n;
  reset role;
  if v_n <> 0 then raise exception 'un rol de RRHH de una sucursal leyó % filas de nómina o sueldos', v_n; end if;
  if public.save_employee(jsonb_build_object('id', v_e, 'branch_id', v_main, 'first_names', 'CI', 'last_names', 'Matriz',
       'id_type', 'pasaporte', 'id_number', 'CI0471', 'birth_date', '1990-01-01', 'hired_on', '2024-01-01',
       'base_salary', 482))->>'error' is distinct from 'forbidden'
     or public.read_employee_sensitive(jsonb_build_object('employee_id', v_e, 'reason', 'prueba'))->>'error'
        is distinct from 'forbidden' then
    raise exception 'un rol de RRHH de una sucursal cambió una ficha o leyó datos sensibles';
  end if;
  -- Para todo el negocio, sí lee.
  insert into public.staff_roles (user_id, role_id) values (v_u, v_hr);
  set local role authenticated;
  select (select count(*) from public.payroll_runs) + (select count(*) from public.employee_payroll) into v_n;
  reset role;
  if v_n = 0 then raise exception 'el rol de RRHH de todo el negocio no leyó la nómina'; end if;

  -- hr.view de la matriz: ve lo de la matriz y nada de la otra sucursal,
  -- ni la ficha del personal de otros.
  v_x := pg_temp.mk_staff(v_view, v_main);
  insert into public.staff_members (tenant_id, user_id, full_name, cedula, email, status)
  values (public.current_tenant_id(), v_admin, 'CI Dueño', '17' || '10034065', 'dueno-' || v_admin || '@ci.test', 'active');
  perform pg_temp.as_user(v_x);
  set local role authenticated;
  select (select count(*) from public.employee_leaves where employee_id = v_eb)
         + (select count(*) from public.time_entries where employee_id = v_eb)
         + (select count(*) from public.work_shifts where employee_id = v_eb)
         + (select count(*) from public.staff_members where user_id <> v_x) into v_n;
  reset role;
  if v_n <> 0 then
    raise exception 'hr.view de una sucursal leyó % filas de la otra o del personal', v_n;
  end if;
  set local role authenticated;
  select (select count(*) from public.employee_leaves where employee_id = v_e)
         + (select count(*) from public.time_entries where employee_id = v_e) into v_n;
  reset role;
  if v_n <> 2 then raise exception 'hr.view de la matriz no ve lo de la matriz (% filas)', v_n; end if;

  -- Nadie da permisos en un alcance mayor que el suyo.
  v_x := pg_temp.mk_staff(v_grant, v_main);
  v_y := gen_random_uuid();
  insert into auth.users (id, email) values (v_y, 'y-' || v_y || '@ci.test');
  update public.profiles set role = 'personal' where id = v_y;
  perform pg_temp.as_user(v_x);
  if public.save_role('{"name": "CI propio", "permissions": ["payroll.approve"]}')->>'error' is distinct from 'forbidden'
     or public.assign_staff_role(jsonb_build_object('user_id', v_y, 'role_id', v_appr))->>'error' is distinct from 'forbidden'
     or public.assign_staff_role(jsonb_build_object('user_id', v_y, 'role_id', v_appr, 'branch_id', v_other))->>'error'
        is distinct from 'forbidden' then
    raise exception 'alguien de una sucursal dio permisos para todo el negocio u otra sucursal';
  end if;
  if public.assign_staff_role(jsonb_build_object('user_id', v_y, 'role_id', v_appr, 'branch_id', v_main))->>'ok'
       is distinct from 'true' then
    raise exception 'no se pudo dar un permiso en la propia sucursal';
  end if;

  -- Lo propio: RRHH de todo el negocio ligado a su ficha no la cambia, ni
  -- sus marcaciones, novedades o ajustes.
  perform pg_temp.as_user(v_admin);
  update public.employees set user_id = v_u where id = v_e;
  perform pg_temp.as_user(v_u);
  if public.save_employee(jsonb_build_object('id', v_e, 'branch_id', v_main, 'first_names', 'CI', 'last_names', 'Matriz',
       'id_type', 'pasaporte', 'id_number', 'CI0471', 'birth_date', '1990-01-01', 'hired_on', '2024-01-01',
       'base_salary', 900, 'user_id', null))->>'error' is distinct from 'forbidden'
     or public.save_employee_dependents(jsonb_build_object('employee_id', v_e, 'dependents', '[]'::jsonb))->>'error'
        is distinct from 'forbidden'
     or public.save_time_entry(jsonb_build_object('employee_id', v_e, 'clock_in', '2026-10-01T08:00:00-05:00',
          'clock_out', '2026-10-01T20:00:00-05:00', 'note', 'mis horas'))->>'error' is distinct from 'forbidden'
     or public.save_employee_leave(jsonb_build_object('employee_id', v_e, 'kind', 'vacaciones',
          'starts_on', '2026-10-05', 'ends_on', '2026-10-09'))->>'error' is distinct from 'forbidden'
     or public.save_payroll_adjustment(jsonb_build_object('run_id', v_run, 'employee_id', v_e, 'kind', 'bonus',
          'amount', 100, 'note', 'mi bono'))->>'error' is distinct from 'forbidden' then
    raise exception 'alguien de RRHH cambió lo que mueve su propio pago';
  end if;
  if (select base_salary from public.employee_payroll where employee_id = v_e) is distinct from 482.00 then
    raise exception 'el sueldo propio cambió';
  end if;

  -- Subir al mínimo con una nómina, sin permiso de nómina: no cambia nada.
  perform pg_temp.as_user(v_admin);
  update public.employee_payroll set base_salary = 470 where employee_id = v_eb;
  v_x := pg_temp.mk_staff(v_pay, null);
  perform pg_temp.as_user(v_x);
  v_r := public.raise_salaries_to_minimum(jsonb_build_object('run_id', v_run));
  if v_r->>'error' is distinct from 'forbidden'
     or (select base_salary from public.employee_payroll where employee_id = v_eb) is distinct from 470.00 then
    raise exception 'subir al mínimo sin permiso de nómina cambió sueldos: %', v_r;
  end if;
  raise notice 'Permisos por sucursal y lo propio: OK';
end $$;
rollback;

-- 4j) Lo que encontró el crítico de la segunda revisión, con dos sucursales
--     y usuarios simulados: marcar después de revisar el mes; el D14 cuando
--     cambia la región; los datos del IR de otro año; borrar un ajuste
--     propio y la bitácora de lo borrado; la ficha propia sin ligar; el
--     permiso temporal de una sucursal; la bitácora sin datos de nómina
--     para quien no debe verlos; corregir un valor legal desde su mismo
--     día; los faltantes de caja; la jornada de quien ya cumplió 18; la
--     huella que solo mira a quienes entran; los meses sin cerrar antes de
--     pagar décimos; los feriados locales que faltan; los datos de la ficha
--     que se validan con un mensaje y el contrato juvenil.
begin;
set local session_replication_role = replica;
delete from public.payroll_lines;
delete from public.payroll_slips;
delete from public.payroll_adjustments;
delete from public.payroll_runs;
set local session_replication_role = origin;
update public.employees set status = 'terminated', terminated_on = hired_on;
do $$
declare
  v_main   uuid := (select id from public.branches where is_default limit 1);
  v_entity uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_other  uuid;
  v_a      uuid := pg_temp.mk_admin();
  v_b      uuid := pg_temp.mk_admin();
  v_dev    uuid := gen_random_uuid();
  v_hr     uuid := (select id from public.roles where system_key = 'hr' limit 1);
  v_sup    uuid;
  v_aud    uuid;
  v_u      uuid;
  v_x      uuid;
  v_w      uuid := gen_random_uuid();
  v_e      uuid;
  v_e2     uuid;
  v_run    uuid;
  v_cur    uuid;
  v_slip   public.payroll_slips%rowtype;
  v_r      jsonb;
  v_ver    uuid;
  v_draft  uuid;
  v_i      int;
  v_ir1    numeric;
  v_ir2    numeric;
  v_today  date := (now() at time zone 'America/Guayaquil')::date;
  v_id     text;
  -- Un número sintético armado al correr (no es de nadie).
  v_ced    text := '17' || '10034065';
begin
  update public.module_switches set enabled = true where key = 'module_rrhh';
  -- F-199: los avisos de cambios legales que ya trae la base (la tabla del IR
  -- corregida) no son de esta prueba; los suyos los crea y confirma ella.
  delete from public.legal_param_notices;
  insert into public.branches (legal_entity_id, name, address, city)
  values (v_entity, 'CI otra 4j', 'Calle 4', 'Quito') returning id into v_other;

  -- critic-1: el mes revisado antes de terminar: la persona sigue marcando
  -- (entra y sale); la nómina queda vieja y pide recalcular.
  perform pg_temp.as_user(v_a);
  insert into auth.users (id, email) values (v_w, 'w-' || v_w || '@ci.test');
  v_e := pg_temp.mk_emp('Marca4j', '9900000481', date '1990-01-01', date '2024-01-02', 600);
  update public.employees set user_id = v_w where id = v_e;
  v_r := public.create_payroll_run(jsonb_build_object('period', to_char(v_today, 'YYYY-MM')));
  v_cur := (v_r->>'id')::uuid;
  v_r := public.advance_payroll_run(jsonb_build_object('run_id', v_cur, 'action', 'review'));
  perform pg_temp.as_user(v_w);
  if public.clock_in_out()->>'state' is distinct from 'in' or public.clock_in_out()->>'state' is distinct from 'out' then
    raise exception 'después de revisar el mes no se pudo marcar entrada y salida';
  end if;
  perform pg_temp.as_user(v_a);
  if (public.payroll_run_detail(jsonb_build_object('run_id', v_cur))->>'stale') is distinct from 'true' then
    raise exception 'una marcación después de revisar no volvió vieja la nómina';
  end if;
  v_r := public.advance_payroll_run(jsonb_build_object('run_id', v_cur, 'action', 'return', 'reason', 'marcaciones nuevas'));
  v_r := public.delete_payroll_run(v_cur);

  -- critic-11: contratar a alguien después del mes no vuelve vieja una
  -- nómina aprobada (la huella mira solo a quienes entran).
  v_r := public.create_payroll_run('{"period": "2026-05"}');
  v_run := (v_r->>'id')::uuid;
  v_r := public.advance_payroll_run(jsonb_build_object('run_id', v_run, 'action', 'review'));
  perform pg_temp.as_user(v_b);
  v_r := public.advance_payroll_run(jsonb_build_object('run_id', v_run, 'action', 'approve'));
  perform pg_temp.as_user(v_a);
  v_e2 := pg_temp.mk_emp('Nuevo4j', '9900000482', date '1990-01-01', date '2026-09-01', 600);
  if (public.payroll_run_detail(jsonb_build_object('run_id', v_run))->>'stale') is distinct from 'false' then
    raise exception 'contratar a alguien después del mes volvió vieja la nómina de mayo';
  end if;

  -- critic-4: el ajuste propio no se borra; lo borrado queda en la bitácora.
  v_u := gen_random_uuid();
  insert into auth.users (id, email) values (v_u, 'rrhh4j-' || v_u || '@ci.test');
  update public.profiles set role = 'personal' where id = v_u;
  insert into public.staff_roles (user_id, role_id) values (v_u, v_hr);
  insert into public.confidentiality_agreements (tenant_id, user_id, version)
  values (public.current_tenant_id(), v_u, (select value #>> '{}' from public.app_settings where key = 'confidentiality_version'));
  update public.employees set user_id = v_u where id = v_e2;
  v_r := public.create_payroll_run('{"period": "2026-09"}');
  v_run := (v_r->>'id')::uuid;
  v_r := public.save_payroll_adjustment(jsonb_build_object('run_id', v_run, 'employee_id', v_e2, 'kind', 'advance',
           'amount', 100, 'note', 'anticipo de prueba'));
  perform pg_temp.as_user(v_u);
  if public.delete_payroll_adjustment((select id from public.payroll_adjustments where run_id = v_run))->>'error'
       is distinct from 'forbidden' then
    raise exception 'alguien de RRHH borró un ajuste de su propio pago';
  end if;
  perform pg_temp.as_user(v_a);
  v_r := public.delete_payroll_adjustment((select id from public.payroll_adjustments where run_id = v_run));
  if not exists (select 1 from public.audit_log where action = 'payroll.adjustment_deleted'
                  and detail->>'kind' = 'advance' and (detail->>'amount')::numeric = 100) then
    raise exception 'la bitácora no guardó qué ajuste se borró';
  end if;

  -- critic-5: una ficha nueva con la cédula de la propia cuenta es propia.
  insert into public.staff_members (tenant_id, user_id, full_name, cedula, email, status, must_change_password)
  values (public.current_tenant_id(), v_u, 'CI Rrhh 4j', v_ced, 'rrhh4j-' || v_u || '@ci.test', 'active', false);
  perform pg_temp.as_user(v_u);
  v_r := public.save_employee(jsonb_build_object('branch_id', v_main, 'first_names', 'CI', 'last_names', 'Propia',
           'id_type', 'cedula', 'id_number', v_ced, 'birth_date', '1990-01-01', 'hired_on', '2026-01-05',
           'base_salary', 3000));
  if v_r->>'error' is distinct from 'forbidden' or v_r->>'message' not like 'Lo que mueve tu propio pago%' then
    raise exception 'alguien de RRHH creó una ficha con su propia cédula: %', v_r;
  end if;
  perform pg_temp.as_user(v_a);

  -- critic-14 y critic-16: datos que se validan con un mensaje claro.
  if public.save_employee(jsonb_build_object('branch_id', v_main, 'first_names', 'CI', 'last_names', 'Horas',
       'id_type', 'pasaporte', 'id_number', 'CIHORAS1', 'birth_date', '1990-01-01', 'hired_on', '2026-01-05',
       'base_salary', 600, 'hours_per_week', 48))->>'message' not like 'Revisa las horas%'
     or public.save_employee(jsonb_build_object('branch_id', v_main, 'first_names', 'CI', 'last_names', 'Telefono',
       'id_type', 'pasaporte', 'id_number', 'CITELEF1', 'birth_date', '1990-01-01', 'hired_on', '2026-01-05',
       'base_salary', 600, 'phone', '099-123-4567'))->>'error' is distinct from 'invalid_input'
     or public.save_employee(jsonb_build_object('branch_id', v_main, 'first_names', 'CI', 'last_names', 'Juvenil',
       'id_type', 'pasaporte', 'id_number', 'CIJUVEN1', 'birth_date', '1960-03-01', 'hired_on', '2026-01-05',
       'base_salary', 600, 'contract_type', 'juvenil'))->>'error' is distinct from 'invalid_input' then
    raise exception 'la ficha aceptó horas, teléfono o contrato juvenil fuera de la ley, o respondió con un error crudo';
  end if;
  -- critic-10: contratada a los 16 y hoy adulta: la semana completa se acepta.
  v_r := public.save_employee(jsonb_build_object('branch_id', v_main, 'first_names', 'CI', 'last_names', 'Crecio',
           'id_type', 'pasaporte', 'id_number', 'CICRECE1', 'birth_date', '2006-06-15', 'hired_on', '2023-03-01',
           'base_salary', 600, 'hours_per_week', 40));
  if v_r->>'ok' is distinct from 'true'
     or exists (select 1 from jsonb_array_elements_text(v_r->'warnings') w where w like 'Adolescente%') then
    raise exception 'a quien ya cumplió 18 se le aplicó la jornada de adolescente: %', v_r;
  end if;

  -- critic-9: un faltante de caja necesita el reglamento y comparte el tope.
  v_e := pg_temp.mk_emp('Faltante', '9900000483', date '1990-01-01', date '2024-01-02', 482);
  v_r := public.calculate_payroll(jsonb_build_object('run_id', v_run));
  if public.save_payroll_adjustment(jsonb_build_object('run_id', v_run, 'employee_id', v_e, 'kind', 'shortfall',
       'amount', 300, 'note', 'faltante de caja'))->>'error' is distinct from 'invalid_state' then
    raise exception 'se descontó un faltante de caja sin reglamento interno';
  end if;
  update public.legal_entities set internal_regulation_approved_on = date '2026-01-01' where id = v_entity;
  v_r := public.save_payroll_adjustment(jsonb_build_object('run_id', v_run, 'employee_id', v_e, 'kind', 'shortfall',
           'amount', 30, 'note', 'faltante de caja'));
  v_r := public.save_payroll_adjustment(jsonb_build_object('run_id', v_run, 'employee_id', v_e, 'kind', 'fine',
           'amount', 30, 'note', 'multa del reglamento'));
  select * into v_slip from public.payroll_slips where run_id = v_run and employee_id = v_e;
  if coalesce(pg_temp.line(v_slip.id, 'fine'), 0) + coalesce(pg_temp.line(v_slip.id, 'shortfall'), 0) is distinct from 48.20 then
    raise exception 'la multa y el faltante juntos pasaron el tope: % + %',
      pg_temp.line(v_slip.id, 'fine'), pg_temp.line(v_slip.id, 'shortfall');
  end if;

  -- critic-12: el D14 no se paga con un mes del periodo sin cerrar.
  v_e := pg_temp.mk_emp('SinCerrar', '9900000484', date '1990-01-01', date '2024-01-02', 600);
  update public.employee_payroll set d14_mode = 'accumulated', decimos_request_on = date '2024-01-10' where employee_id = v_e;
  insert into public.payroll_runs (period) values (date '2026-07-01') returning id into v_cur;
  insert into public.payroll_runs (period) values (date '2026-06-01');
  perform public.payroll_calculate_slip((select id from public.payroll_runs where period = date '2026-06-01'), v_e);
  perform public.payroll_calculate_slip(v_cur, v_e);
  if not exists (select 1 from public.payroll_slips s, jsonb_array_elements_text(s.blockers) b
                  where s.run_id = v_cur and s.employee_id = v_e and b like 'Décimo cuarto: cierra antes la nómina de 06/2026%') then
    raise exception 'el D14 se pagó con junio sin cerrar';
  end if;

  -- critic-2: el D14 cuando cambia la región: la Costa pagó en febrero lo de
  -- enero; ya en la Sierra, julio paga de marzo a junio y julio (5 meses).
  v_e := pg_temp.mk_emp('Region', '9900000485', date '1990-01-01', date '2024-01-02', 482);
  update public.employee_payroll set d14_mode = 'accumulated', decimos_request_on = date '2024-01-10' where employee_id = v_e;
  perform pg_temp.closed_slip(v_e, date '2026-01-01', 482, 436.45, 0, array['d14_provision']);
  perform pg_temp.closed_slip(v_e, date '2026-02-01', 482, 436.45, 0, array['d14_accumulated']);
  for v_i in 2..5 loop
    perform pg_temp.closed_slip(v_e, (date '2026-01-01' + make_interval(months => v_i))::date, 482, 436.45, 0,
                                array['d14_provision']);
  end loop;
  delete from public.payroll_slips where run_id = v_cur and employee_id = v_e;
  perform public.payroll_calculate_slip(v_cur, v_e);
  select * into v_slip from public.payroll_slips where run_id = v_cur and employee_id = v_e;
  if pg_temp.line(v_slip.id, 'd14_accumulated') is distinct from 200.83 then
    raise exception 'el D14 al cambiar de región: % (esperado 200,83: marzo a julio)', pg_temp.line(v_slip.id, 'd14_accumulated');
  end if;

  -- critic-13: un cantón con personal sin su lista de feriados del año.
  update public.branches set holiday_canton = 'quito' where id = v_main;
  insert into public.payroll_runs (period) values (date '2027-01-01') returning id into v_run;
  insert into public.legal_parameter_versions (key, scope, value, applies_from, applies_to, legal_basis, status,
    provisional, justification, approved_at)
  select key, scope, value, date '2027-01-01', date '2027-12-31', 'Prueba', 'approved', false, 'Prueba de la CI', now()
    from public.legal_parameter_versions
   -- F-199: solo la versión aprobada (la tabla del IR 2026 provisional quedó reemplazada).
   where key in ('ir_table', 'ir_basic_fraction', 'family_basket', 'holidays') and scope = 'EC' and status = 'approved'
     and applies_from = date '2026-01-01';
  v_r := public.calculate_payroll(jsonb_build_object('run_id', v_run));
  if not exists (select 1 from jsonb_array_elements_text((select warnings from public.payroll_runs where id = v_run)) w
                  where w like 'Falta la lista de feriados locales de quito para 2027%') then
    raise exception 'no se avisó que falta la lista de feriados locales de 2027: %', v_r;
  end if;

  -- critic-3: los datos del IR de 2026 no se usan en 2027 (y se avisa).
  v_e := pg_temp.mk_emp('Ir2026', '9900000486', date '1985-01-01', date '2026-07-01', 2000);
  update public.employee_payroll set ir_other_income = 12000, ir_other_iess = 1134, ir_other_withheld = 408.12,
         ir_year = 2026 where employee_id = v_e;
  v_e2 := pg_temp.mk_emp('Ir2027', '9900000487', date '1985-01-01', date '2026-07-01', 2000);
  perform public.payroll_calculate_slip(v_run, v_e);
  perform public.payroll_calculate_slip(v_run, v_e2);
  select income_tax into v_ir1 from public.payroll_slips where run_id = v_run and employee_id = v_e;
  select income_tax into v_ir2 from public.payroll_slips where run_id = v_run and employee_id = v_e2;
  if v_ir1 is distinct from v_ir2
     or not exists (select 1 from public.payroll_slips s, jsonb_array_elements_text(s.warnings) w
                     where s.run_id = v_run and s.employee_id = v_e and w like 'Los datos del IR de la ficha%son de 2026%') then
    raise exception 'en 2027 se usaron los datos del IR de 2026: % / %', v_ir1, v_ir2;
  end if;

  -- critic-6: un permiso temporal de caja en la propia sucursal.
  v_r := public.save_role('{"name": "CI supervisor 4j", "permissions": ["cash.grant_temporary", "cash.operate"]}');
  v_sup := (v_r->>'id')::uuid;
  v_x := gen_random_uuid();
  insert into auth.users (id, email) values (v_x, 'sup-' || v_x || '@ci.test');
  update public.profiles set role = 'personal' where id = v_x;
  insert into public.staff_roles (user_id, role_id, branch_id) values (v_x, v_sup, v_main);
  perform pg_temp.as_user(v_x);
  v_r := public.grant_temporary_permission(jsonb_build_object('user_id', v_w, 'branch_id', v_main,
           'permission_key', 'cash.operate', 'starts_at', now(), 'ends_at', now() + interval '1 day',
           'reason', 'cubre un turno'));
  if v_r->>'ok' is distinct from 'true' then
    update public.profiles set role = 'personal' where id = v_w;
    v_r := public.grant_temporary_permission(jsonb_build_object('user_id', v_w, 'branch_id', v_main,
             'permission_key', 'cash.operate', 'starts_at', now(), 'ends_at', now() + interval '1 day',
             'reason', 'cubre un turno'));
  end if;
  if v_r->>'ok' is distinct from 'true'
     or public.grant_temporary_permission(jsonb_build_object('user_id', v_w, 'branch_id', v_other,
          'permission_key', 'cash.operate', 'starts_at', now(), 'ends_at', now() + interval '1 day',
          'reason', 'cubre un turno'))->>'error' is distinct from 'forbidden' then
    raise exception 'el permiso temporal de la propia sucursal no se pudo dar, o se dio en otra: %', v_r;
  end if;

  -- critic-7: la bitácora no muestra sueldos a quien no puede verlos.
  perform pg_temp.as_user(v_a);
  v_r := public.save_role('{"name": "CI auditor 4j", "permissions": ["audit.view"]}');
  v_aud := (v_r->>'id')::uuid;
  v_x := gen_random_uuid();
  insert into auth.users (id, email) values (v_x, 'aud-' || v_x || '@ci.test');
  update public.profiles set role = 'personal' where id = v_x;
  insert into public.staff_roles (user_id, role_id, branch_id) values (v_x, v_aud, v_other);
  perform pg_temp.as_user(v_x);
  if exists (select 1 from jsonb_array_elements(public.audit_log_list(jsonb_build_object('action', 'hr.employee_saved'))->'rows') r
              where r->'detail' is not null and jsonb_typeof(r->'detail') <> 'null') then
    raise exception 'la bitácora mostró el detalle de RRHH a quien no puede verlo';
  end if;
  perform pg_temp.as_user(v_a);
  if not exists (select 1 from jsonb_array_elements(public.audit_log_list(jsonb_build_object('action', 'hr.employee_saved'))->'rows') r
                  where jsonb_typeof(r->'detail') = 'object') then
    raise exception 'el dueño no vio el detalle de RRHH en la bitácora';
  end if;

  -- critic-8: un valor legal se corrige desde su mismo día (la versión
  -- anterior queda reemplazada).
  insert into auth.users (id, email) values (v_dev, 'dev4j-' || v_dev || '@ci.test');
  insert into public.platform_admins (user_id) values (v_dev);
  perform pg_temp.as_user(v_dev);
  select id into v_ver from public.legal_parameter_versions
   where key = 'maternity_employer_pct' and scope = 'EC' and status = 'approved';
  v_r := public.platform_param_draft(jsonb_build_object('key', 'maternity_employer_pct', 'value', 25,
           'applies_from', (select applies_from from public.legal_parameter_versions where id = v_ver),
           'provisional', false, 'legal_basis', 'Confirmado por el contador',
           'justification', 'Confirmación del valor provisional desde su mismo día'));
  v_draft := (v_r->>'id')::uuid;
  v_r := public.platform_param_decide(jsonb_build_object('id', v_draft, 'approve', true));
  if v_r->>'status' is distinct from 'approved'
     or (select status from public.legal_parameter_versions where id = v_ver) is distinct from 'superseded'
     or (public.legal_param_full('maternity_employer_pct', date '2026-06-01')->>'provisional') is distinct from 'false' then
    raise exception 'no se pudo corregir un valor legal desde su mismo día: %', v_r;
  end if;
  raise notice 'Crítico de la segunda revisión: OK';
end $$;
rollback;

-- 5) G13: la liquidación con los casos de libro de docs/25 §5.3 y de la
--    investigación de nómina, exactos al centavo; el saldo de vacaciones;
--    el flujo con cuatro ojos y el bloqueo. Todo se deshace.
begin;
set local session_replication_role = replica;
delete from public.payroll_lines;
delete from public.payroll_slips;
delete from public.payroll_adjustments;
delete from public.payroll_runs;
set local session_replication_role = origin;
create or replace function pg_temp.tline(p_c jsonb, p_concept text)
returns numeric language sql as $$
  select sum((l->>'amount')::numeric) from jsonb_array_elements(p_c->'lines') l where l->>'concept' = p_concept;
$$;
do $$
declare
  v_e   uuid;
  v_c   jsonb;
  v_b   jsonb;
  v_ver uuid;
begin
  -- Caso de libro: ingreso 2024-07-01, salida 2026-09-30, despido
  -- intempestivo, 482, décimos acumulados, Sierra, 15 días gozados en 2025.
  v_e := pg_temp.mk_emp('Liquida', '9900000501', date '1990-01-01', date '2024-07-01', 482);
  update public.employee_payroll set d13_mode = 'accumulated', d14_mode = 'accumulated',
         decimos_request_on = date '2024-07-10' where employee_id = v_e;
  insert into public.employee_leaves (employee_id, kind, starts_on, ends_on, paid_by)
  values (v_e, 'vacaciones', date '2025-08-01', date '2025-08-15', 'empleador');
  v_c := public.termination_compute(v_e, date '2026-09-30', 'unjustified_dismissal', '{}'::jsonb);
  if pg_temp.tline(v_c, 'd13_proportional') is distinct from 401.67
     or pg_temp.tline(v_c, 'd14_proportional') is distinct from 80.33
     or pg_temp.tline(v_c, 'vacation_unused') is distinct from 241.00
     or pg_temp.tline(v_c, 'vacation_proportional') is distinct from 60.25
     or pg_temp.tline(v_c, 'dismissal_indemnity') is distinct from 1446.00
     or pg_temp.tline(v_c, 'desahucio') is distinct from 241.00
     or (v_c->>'net')::numeric is distinct from 2470.25 then
    raise exception 'liquidación de libro: %', (select string_agg(l->>'concept' || '=' || (l->>'amount'), ' ')
                                                   from jsonb_array_elements(v_c->'lines') l);
  end if;
  if (v_c->'service'->>'days_360')::int is distinct from 810 or (v_c->'service'->>'years')::int is distinct from 2 then
    raise exception 'tiempo de servicio: %', v_c->'service';
  end if;
  -- Saldo de vacaciones a esa fecha: año 1 gozado; año 2, 15 días (241,00); año 3, 3,75 (60,25).
  v_b := public.employee_vacation_balance(v_e, date '2026-09-30');
  if (v_b->'years'->0->>'unused')::numeric is distinct from 0
     or (v_b->'years'->1->>'unused')::numeric is distinct from 15 or (v_b->'years'->1->>'value')::numeric is distinct from 241.00
     or (v_b->'years'->2->>'accrued')::numeric is distinct from 3.75 or (v_b->'years'->2->>'value')::numeric is distinct from 60.25 then
    raise exception 'saldo de vacaciones: %', v_b;
  end if;
  -- Con la fracción proporcional del desahucio: 271,13 y 2.500,38.
  select id into v_ver from public.legal_parameter_versions where key = 'desahucio_year_fraction' and scope = 'EC';
  update public.legal_parameter_versions set value = '"proportional"' where id = v_ver;
  v_c := public.termination_compute(v_e, date '2026-09-30', 'unjustified_dismissal', '{}'::jsonb);
  if pg_temp.tline(v_c, 'desahucio') is distinct from 271.13 or (v_c->>'net')::numeric is distinct from 2500.38 then
    raise exception 'desahucio proporcional: % / %', pg_temp.tline(v_c, 'desahucio'), v_c->>'net';
  end if;
  update public.legal_parameter_versions set value = '"complete_years"' where id = v_ver;
  -- Despido ineficaz: + 12 sueldos (8.254,25). Renuncia: 1.024,25.
  v_c := public.termination_compute(v_e, date '2026-09-30', 'ineffective_dismissal', '{}'::jsonb);
  if (v_c->>'net')::numeric is distinct from 8254.25 then
    raise exception 'despido ineficaz: %', v_c->>'net';
  end if;
  v_c := public.termination_compute(v_e, date '2026-09-30', 'resignation', '{}'::jsonb);
  if (v_c->>'net')::numeric is distinct from 1024.25 then
    raise exception 'renuncia: %', v_c->>'net';
  end if;
  -- Discapacidad: + 18 × la mejor remuneración (11.146,25).
  insert into public.employee_sensitive (employee_id, disability, disability_pct) values (v_e, true, 40);
  v_c := public.termination_compute(v_e, date '2026-09-30', 'disability_dismissal', '{}'::jsonb);
  if (v_c->>'net')::numeric is distinct from 11146.25 then
    raise exception 'despido por discapacidad: %', v_c->>'net';
  end if;

  -- Menos de un año, décimos mensuales, renuncia: solo vacaciones proporcionales (120,50).
  v_e := pg_temp.mk_emp('Corto', '9900000502', date '1990-01-01', date '2026-01-01', 482);
  v_c := public.termination_compute(v_e, date '2026-06-30', 'resignation', '{}'::jsonb);
  if (v_c->>'net')::numeric is distinct from 120.50 or pg_temp.tline(v_c, 'vacation_proportional') is distinct from 120.50 then
    raise exception 'menos de un año: %', v_c;
  end if;

  -- Más de 3 años con días adicionales (600, 108 días gozados): 6.060,00.
  v_e := pg_temp.mk_emp('Largo', '9900000503', date '1985-01-01', date '2019-03-01', 600);
  insert into public.employee_leaves (employee_id, kind, starts_on, ends_on, paid_by)
  values (v_e, 'vacaciones', date '2020-03-01', date '2020-06-16', 'empleador');
  v_c := public.termination_compute(v_e, date '2026-09-30', 'unjustified_dismissal', '{}'::jsonb);
  if pg_temp.tline(v_c, 'dismissal_indemnity') is distinct from 4800.00 or pg_temp.tline(v_c, 'desahucio') is distinct from 1050.00
     or pg_temp.tline(v_c, 'vacation_proportional') is distinct from 210.00 or (v_c->>'net')::numeric is distinct from 6060.00 then
    raise exception 'más de 3 años: %', (select string_agg(l->>'concept' || '=' || (l->>'amount'), ' ')
                                            from jsonb_array_elements(v_c->'lines') l);
  end if;
  -- La frontera de 3 años: 3 sueldos el 30 de septiembre y 4 el 1 de octubre.
  v_e := pg_temp.mk_emp('Frontera', '9900000504', date '1985-01-01', date '2023-10-01', 482);
  if pg_temp.tline(public.termination_compute(v_e, date '2026-09-30', 'unjustified_dismissal', '{}'::jsonb), 'dismissal_indemnity')
       is distinct from 1446.00
     or pg_temp.tline(public.termination_compute(v_e, date '2026-10-01', 'unjustified_dismissal', '{}'::jsonb), 'dismissal_indemnity')
       is distinct from 1928.00 then
    raise exception 'frontera de 3 años';
  end if;
  -- El tope de 25 sueldos (28 años), con el aviso de la jubilación patronal;
  -- sus vacaciones están al día hasta el 31-dic-2025 (antes del sistema), así
  -- que solo cuentan las del año en curso.
  v_e := pg_temp.mk_emp('Tope', '9900000505', date '1960-01-01', date '1998-01-01', 500);
  update public.employee_payroll set vacations_settled_until = date '2025-12-31' where employee_id = v_e;
  v_c := public.termination_compute(v_e, date '2026-09-30', 'unjustified_dismissal', '{}'::jsonb);
  if pg_temp.tline(v_c, 'dismissal_indemnity') is distinct from 12500.00
     or not exists (select 1 from jsonb_array_elements_text(v_c->'warnings') w where w like '%jubilación patronal%')
     or pg_temp.tline(v_c, 'vacation_unused') is not null then
    raise exception 'tope de 25 sueldos o vacaciones al día: % / %', pg_temp.tline(v_c, 'dismissal_indemnity'),
      pg_temp.tline(v_c, 'vacation_unused');
  end if;
  -- Adolescente (15 años al ingresar, 30 h, 361,50): 20 días de vacaciones → 117,82.
  v_e := pg_temp.mk_emp('Menor', '9900000506', date '2010-06-01', date '2026-01-05', 361.50, 30);
  v_c := public.termination_compute(v_e, date '2026-06-30', 'resignation', '{}'::jsonb);
  if pg_temp.tline(v_c, 'vacation_proportional') is distinct from 117.82 then
    raise exception 'vacaciones de un adolescente: %', pg_temp.tline(v_c, 'vacation_proportional');
  end if;
  raise notice 'G13 liquidaciones y vacaciones: OK';
end $$;
rollback;

-- 6) G13: registrar la salida, cuatro ojos, bloqueo y cancelar; y las
--    utilidades con el salario digno. Con usuarios simulados.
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
  v_a     uuid := pg_temp.mk_admin();
  v_b     uuid := pg_temp.mk_admin();
  v_e     uuid;
  v_ea    uuid;
  v_eb    uuid;
  v_ec    uuid;
  v_r     jsonb;
  v_t     uuid;
  v_run   uuid;
  v_le    uuid;
  v_branch uuid;
  v_blocked boolean;
begin
  update public.module_switches set enabled = true where key = 'module_rrhh';
  -- F-199: los avisos de cambios legales que ya trae la base (la tabla del IR
  -- corregida) no son de esta prueba; los suyos los crea y confirma ella.
  delete from public.legal_param_notices;
  perform pg_temp.as_user(v_a);
  v_e := pg_temp.mk_emp('Sale', '9900000511', date '1990-01-01', date '2024-07-01', 482);
  -- Despido por discapacidad sin la protección registrada: no.
  v_r := public.save_termination(jsonb_build_object('employee_id', v_e, 'terminated_on', '2026-09-30',
           'cause', 'disability_dismissal'));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'un despido por discapacidad sin protección se aceptó: %', v_r;
  end if;
  v_r := public.save_termination(jsonb_build_object('employee_id', v_e, 'terminated_on', '2026-09-30',
           'cause', 'unjustified_dismissal'));
  v_t := (v_r->>'id')::uuid;
  if v_r->>'ok' is distinct from 'true'
     or (select status from public.employees where id = v_e) is distinct from 'terminated'
     or (select retention_until from public.employees where id = v_e) is distinct from date '2031-09-30' then
    raise exception 'registrar la salida no cerró la ficha: %', v_r;
  end if;
  -- Si la ficha cambia después de calcular, no se revisa sin recalcular.
  update public.employee_payroll set updated_at = clock_timestamp() where employee_id = v_e;
  v_r := public.advance_termination(jsonb_build_object('termination_id', v_t, 'action', 'review'));
  if v_r->>'error' is distinct from 'invalid_state'
     or (public.termination_detail(jsonb_build_object('termination_id', v_t))->>'stale') is distinct from 'true' then
    raise exception 'se revisó una liquidación con datos cambiados: %', v_r;
  end if;
  v_r := public.calculate_termination(jsonb_build_object('termination_id', v_t));
  if (public.termination_detail(jsonb_build_object('termination_id', v_t))->>'stale') is distinct from 'false' then
    raise exception 'recalcular no quitó el aviso de datos cambiados: %', v_r;
  end if;
  -- Revisa A; A no aprueba; B aprueba y paga; una pagada no cambia.
  v_r := public.advance_termination(jsonb_build_object('termination_id', v_t, 'action', 'review'));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'no se pudo revisar la liquidación: %', v_r;
  end if;
  if public.advance_termination(jsonb_build_object('termination_id', v_t, 'action', 'approve'))->>'error' is distinct from 'forbidden' then
    raise exception 'quien revisó aprobó la liquidación';
  end if;
  v_blocked := false;
  begin
    update public.employee_termination_lines set amount = 0 where termination_id = v_t;
  exception when check_violation then v_blocked := true;
  end;
  if not v_blocked then raise exception 'se cambió un rubro de una liquidación revisada'; end if;
  perform pg_temp.as_user(v_b);
  v_r := public.advance_termination(jsonb_build_object('termination_id', v_t, 'action', 'approve'));
  v_r := public.advance_termination(jsonb_build_object('termination_id', v_t, 'action', 'pay',
           'paid_on', '2026-10-05', 'payment_reference', 'transferencia 1234'));
  if v_r->>'ok' is distinct from 'true'
     or public.cancel_termination(jsonb_build_object('termination_id', v_t, 'reason', 'intento'))->>'error' is distinct from 'invalid_state'
     or public.calculate_termination(jsonb_build_object('termination_id', v_t))->>'error' is distinct from 'invalid_state' then
    raise exception 'una liquidación pagada se canceló o se recalculó: %', v_r;
  end if;
  -- Cancelar una en borrador devuelve la ficha.
  v_e := pg_temp.mk_emp('Vuelve', '9900000512', date '1990-01-01', date '2024-07-01', 482);
  v_r := public.save_termination(jsonb_build_object('employee_id', v_e, 'terminated_on', '2026-09-30',
           'cause', 'resignation'));
  v_r := public.cancel_termination(jsonb_build_object('termination_id', v_r->>'id', 'reason', 'se registró por error'));
  if v_r->>'ok' is distinct from 'true' or (select status from public.employees where id = v_e) is distinct from 'active'
     or (select terminated_on from public.employees where id = v_e) is not null then
    raise exception 'cancelar no devolvió la ficha: %', v_r;
  end if;

  -- Utilidades 2026 de un RUC de prueba (solo con estas personas): A (todo
  -- el año, 2 cargas), B (desde julio, sin cargas), C (hasta marzo, 1
  -- carga); base 10.000.
  v_ea := pg_temp.mk_emp('UtilA', '9900000521', date '1990-01-01', date '2024-01-01', 482);
  insert into public.employee_dependents (employee_id, relationship, birth_date) values
    (v_ea, 'conyuge', date '1990-01-01'), (v_ea, 'hijo', date '2016-01-01');
  v_eb := pg_temp.mk_emp('UtilB', '9900000522', date '1990-01-01', date '2026-07-01', 482);
  v_ec := pg_temp.mk_emp('UtilC', '9900000523', date '1990-01-01', date '2024-01-01', 482);
  insert into public.employee_dependents (employee_id, relationship, birth_date) values (v_ec, 'hijo', date '2015-01-01');
  update public.employees set status = 'terminated', terminated_on = date '2026-03-31' where id = v_ec;
  insert into public.legal_entities (legal_name, keeps_books) values ('CI Utilidades', false) returning id into v_le;
  insert into public.branches (legal_entity_id, name, address, city)
  values (v_le, 'CI utilidades', 'Calle 2', 'Quito') returning id into v_branch;
  update public.employees set branch_id = v_branch where id in (v_ea, v_eb, v_ec);
  -- Sin contabilidad: todo en 0 con la explicación.
  v_r := public.create_profit_sharing_run(jsonb_build_object('legal_entity_id', v_le, 'fiscal_year', 2026,
           'profit_base', 10000, 'profit_source_note', 'formulario 101 de prueba'));
  v_run := (v_r->>'id')::uuid;
  if (select participation_total from public.profit_sharing_runs where id = v_run) is distinct from 0
     or jsonb_array_length((select notes from public.profit_sharing_runs where id = v_run)) <> 1 then
    raise exception 'utilidades sin contabilidad: %', v_r;
  end if;
  -- Con contabilidad: A 1.015,87, B 285,71, C 198,42 (1.500,00).
  update public.legal_entities set keeps_books = true where id = v_le;
  v_r := public.calculate_profit_sharing(jsonb_build_object('run_id', v_run));
  if (select share_total from public.profit_sharing_lines where run_id = v_run and employee_id = v_ea) is distinct from 1015.87
     or (select share_total from public.profit_sharing_lines where run_id = v_run and employee_id = v_eb) is distinct from 285.71
     or (select share_total from public.profit_sharing_lines where run_id = v_run and employee_id = v_ec) is distinct from 198.42
     or (select participation_total from public.profit_sharing_runs where id = v_run) is distinct from 1500.00 then
    raise exception 'utilidades: %', (select string_agg(snapshot->>'last_names' || '=' || share_total, ' ')
                                         from public.profit_sharing_lines where run_id = v_run);
  end if;
  -- Salario digno de prueba (650 en 2026). Cambió con D67 (docs/09, F-296;
  -- migración 20261029255000): el ingreso cuenta las utilidades del
  -- ejercicio anterior pagadas en el año (MDT-2026-087, art. 5 e), no las de
  -- esta corrida; aquí no hay corrida de 2025 pagada en 2026, así que el
  -- ingreso baja y la compensación sube. A (12 meses, fondos 481,80): 7.800 −
  -- 7.229,80 = 570,20; B (desde julio, sin fondos): 3.900 − 3.374,00 = 526,00;
  -- C (hasta marzo, fondos 120,45): 1.950 − 1.807,45 = 142,55. Suman
  -- 1.238,75, bajo el tope de 8.500: sin prorrateo. Antes de D67: B 240,29;
  -- A y C, nada.
  insert into public.legal_parameter_versions (key, scope, value, applies_from, applies_to, legal_basis, status,
    provisional, justification, approved_at)
  values ('dignified_wage', 'EC', '650'::jsonb, date '2026-01-01', date '2026-12-31', 'Prueba', 'approved', false,
    'Prueba de la CI', now());
  v_r := public.calculate_profit_sharing(jsonb_build_object('run_id', v_run));
  if (select sd_compensation from public.profit_sharing_lines where run_id = v_run and employee_id = v_eb) is distinct from 526.00
     or (select sd_compensation from public.profit_sharing_lines where run_id = v_run and employee_id = v_ea) is distinct from 570.20
     or (select sd_compensation from public.profit_sharing_lines where run_id = v_run and employee_id = v_ec) is distinct from 142.55 then
    raise exception 'salario digno: %', (select string_agg(snapshot->>'last_names' || '=' || sd_compensation, ' ')
                                            from public.profit_sharing_lines where run_id = v_run);
  end if;
  -- Una carga nueva después de calcular: no se revisa sin recalcular.
  insert into public.employee_dependents (employee_id, relationship, birth_date) values (v_eb, 'hijo', date '2020-01-01');
  if public.advance_profit_sharing_run(jsonb_build_object('run_id', v_run, 'action', 'review'))->>'error'
       is distinct from 'invalid_state' then
    raise exception 'se revisaron utilidades con datos cambiados';
  end if;
  delete from public.employee_dependents where employee_id = v_eb;
  v_r := public.calculate_profit_sharing(jsonb_build_object('run_id', v_run));
  -- El ejercicio en curso es una simulación: no se revisa (g13sec-9).
  if public.advance_profit_sharing_run(jsonb_build_object('run_id', v_run, 'action', 'review'))->>'error'
       is distinct from 'invalid_state' then
    raise exception 'se revisaron las utilidades del ejercicio en curso';
  end if;
  -- Cuatro ojos con un ejercicio terminado (2025): B revisa y no aprueba; A aprueba.
  v_r := public.create_profit_sharing_run(jsonb_build_object('legal_entity_id', v_le, 'fiscal_year', 2025,
           'profit_base', 10000, 'profit_source_note', 'formulario 101 de prueba'));
  v_run := (v_r->>'id')::uuid;
  v_r := public.advance_profit_sharing_run(jsonb_build_object('run_id', v_run, 'action', 'review'));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'no se pudieron revisar las utilidades: %', v_r;
  end if;
  if public.advance_profit_sharing_run(jsonb_build_object('run_id', v_run, 'action', 'approve'))->>'error' is distinct from 'forbidden' then
    raise exception 'quien revisó aprobó las utilidades';
  end if;
  perform pg_temp.as_user(v_a);
  if public.advance_profit_sharing_run(jsonb_build_object('run_id', v_run, 'action', 'approve'))->>'ok' is distinct from 'true' then
    raise exception 'otra persona no pudo aprobar las utilidades';
  end if;
  raise notice 'G13 salidas, cuatro ojos y utilidades: OK';
end $$;
rollback;

-- 7) G13 con lo aprendido en la revisión de G12: la salida propia no la
--    registra la misma persona; una salida en un mes revisado se devuelve
--    primero y en uno cerrado avisa; la lista de vacaciones no se cae por
--    una persona sin parámetros; hr.view ve los días sin su valor; cada
--    persona ve su saldo; nadie más lee las tablas de G13 por REST.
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
  v_main  uuid := (select id from public.branches where is_default limit 1);
  v_a     uuid := pg_temp.mk_admin();
  v_b     uuid := pg_temp.mk_admin();
  v_hr    uuid := (select id from public.roles where system_key = 'hr' limit 1);
  v_u     uuid := gen_random_uuid();
  v_view  uuid;
  v_x     uuid;
  v_w     uuid := gen_random_uuid();
  v_e     uuid;
  v_own   uuid;
  v_run   uuid;
  v_r     jsonb;
  v_n     int;
begin
  update public.module_switches set enabled = true where key = 'module_rrhh';
  -- F-199: los avisos de cambios legales que ya trae la base (la tabla del IR
  -- corregida) no son de esta prueba; los suyos los crea y confirma ella.
  delete from public.legal_param_notices;
  perform pg_temp.as_user(v_a);

  -- La salida propia: RRHH ligado a su ficha no la registra.
  insert into auth.users (id, email) values (v_u, 'rrhh7-' || v_u || '@ci.test');
  update public.profiles set role = 'personal' where id = v_u;
  insert into public.staff_roles (user_id, role_id) values (v_u, v_hr);
  insert into public.confidentiality_agreements (tenant_id, user_id, version)
  values (public.current_tenant_id(), v_u, (select value #>> '{}' from public.app_settings where key = 'confidentiality_version'));
  v_own := pg_temp.mk_emp('PropiaG13', '9900000601', date '1990-01-01', date '2024-01-02', 600);
  update public.employees set user_id = v_u where id = v_own;
  perform pg_temp.as_user(v_u);
  v_r := public.save_termination(jsonb_build_object('employee_id', v_own, 'terminated_on', '2026-09-30',
           'cause', 'resignation'));
  if v_r->>'error' is distinct from 'forbidden' then
    raise exception 'alguien de RRHH registró su propia salida: %', v_r;
  end if;

  -- Una salida en un mes con la nómina revisada se devuelve primero; en un
  -- mes cerrado, se registra con el aviso de lo pagado de más.
  perform pg_temp.as_user(v_a);
  v_e := pg_temp.mk_emp('SaleRev', '9900000602', date '1990-01-01', date '2024-01-02', 600);
  v_r := public.create_payroll_run('{"period": "2026-08"}');
  v_run := (v_r->>'id')::uuid;
  v_r := public.advance_payroll_run(jsonb_build_object('run_id', v_run, 'action', 'review'));
  v_r := public.save_termination(jsonb_build_object('employee_id', v_e, 'terminated_on', '2026-08-15',
           'cause', 'resignation'));
  if v_r->>'error' is distinct from 'invalid_state' then
    raise exception 'se registró una salida en un mes con la nómina revisada: %', v_r;
  end if;
  perform pg_temp.as_user(v_b);
  v_r := public.advance_payroll_run(jsonb_build_object('run_id', v_run, 'action', 'approve'));
  v_r := public.advance_payroll_run(jsonb_build_object('run_id', v_run, 'action', 'close'));
  perform pg_temp.as_user(v_a);
  v_r := public.save_termination(jsonb_build_object('employee_id', v_e, 'terminated_on', '2026-08-15',
           'cause', 'resignation'));
  if v_r->>'ok' is distinct from 'true'
     or not exists (select 1 from jsonb_array_elements_text(v_r->'warnings') w where w like 'Las nóminas cerradas de 08/2026%') then
    raise exception 'la salida en un mes cerrado no avisó lo pagado de más: %', v_r;
  end if;

  -- La lista de vacaciones no se cae por alguien con años de antes del
  -- sistema sin «al día hasta»: su saldo dice por qué.
  v_e := pg_temp.mk_emp('Antiguo', '9900000603', date '1970-01-01', date '1998-01-02', 600);
  v_r := public.vacation_balances_overview('{}'::jsonb);
  if v_r->>'ok' is distinct from 'true'
     or not exists (select 1 from jsonb_array_elements(v_r->'balances') b
                     where b->>'employee_id' = v_e::text and jsonb_array_length(b->'balance'->'warnings') >= 1) then
    raise exception 'la lista de vacaciones se cayó por una persona sin parámetros: %', v_r->>'error';
  end if;

  -- hr.view (de la matriz) ve los días de vacaciones sin su valor; la
  -- persona ve su propio saldo (con valor).
  v_r := public.save_role('{"name": "CI ver G13", "permissions": ["hr.view"]}');
  v_view := (v_r->>'id')::uuid;
  v_x := gen_random_uuid();
  insert into auth.users (id, email) values (v_x, 'ver7-' || v_x || '@ci.test');
  update public.profiles set role = 'personal' where id = v_x;
  insert into public.staff_roles (user_id, role_id, branch_id) values (v_x, v_view, v_main);
  insert into public.confidentiality_agreements (tenant_id, user_id, version)
  values (public.current_tenant_id(), v_x, (select value #>> '{}' from public.app_settings where key = 'confidentiality_version'));
  v_e := pg_temp.mk_emp('Vacas', '9900000604', date '1990-01-01', date '2024-07-01', 600);
  insert into auth.users (id, email) values (v_w, 'w7-' || v_w || '@ci.test');
  update public.employees set user_id = v_w where id = v_e;
  perform pg_temp.as_user(v_x);
  v_r := public.vacation_balances_overview('{}'::jsonb);
  if v_r->>'ok' is distinct from 'true' or (v_r->>'can_pay') is distinct from 'false'
     or exists (select 1 from jsonb_array_elements(v_r->'balances') b, jsonb_array_elements(b->'balance'->'years') y
                 where y ? 'value' or y ? 'earnings') then
    raise exception 'hr.view vio el valor de las vacaciones: %', v_r->>'error';
  end if;
  perform pg_temp.as_user(v_w);
  v_r := public.my_vacation_balance();
  if v_r->>'enabled' is distinct from 'true' or jsonb_array_length(v_r->'balance'->'years') < 2 then
    raise exception 'la persona no vio su saldo de vacaciones: %', v_r;
  end if;
  -- Por REST, nadie fuera de nómina lee las tablas de G13.
  set local role authenticated;
  select (select count(*) from public.employee_terminations) + (select count(*) from public.employee_termination_lines)
         + (select count(*) from public.profit_sharing_runs) + (select count(*) from public.profit_sharing_lines)
    into v_n;
  reset role;
  if v_n <> 0 then raise exception 'una persona sin nómina leyó % filas de salidas o utilidades', v_n; end if;
  raise notice 'G13 segunda revisión: OK';
end $$;
rollback;

-- 8) Tercera revisión (2026-10-13). Cada corrección con la prueba que falla
--    si se quita. 8a) dar y quitar respeta el alcance; la consola no deja
--    valores a medias ni días sin valor; las cédulas del personal, con el
--    acuerdo.
-- Un rol del personal en una nómina de prueba con el estado pedido: el
-- cálculo real de G12 (sin pasar por el flujo) y la nómina en ese estado.
create or replace function pg_temp.real_month(p_emp uuid, p_period date, p_status text)
returns uuid language plpgsql as $$
declare v_run uuid;
begin
  select id into v_run from public.payroll_runs where period = p_period and tenant_id = public.current_tenant_id();
  execute 'set local session_replication_role = replica';
  if v_run is null then
    insert into public.payroll_runs (period, status) values (p_period, 'draft') returning id into v_run;
  else
    update public.payroll_runs set status = 'draft' where id = v_run;
  end if;
  delete from public.payroll_lines where slip_id in (select id from public.payroll_slips where run_id = v_run and employee_id = p_emp);
  delete from public.payroll_slips where run_id = v_run and employee_id = p_emp;
  execute 'set local session_replication_role = origin';
  perform public.payroll_calculate_slip(v_run, p_emp);
  execute 'set local session_replication_role = replica';
  update public.payroll_runs set status = p_status where id = v_run;
  execute 'set local session_replication_role = origin';
  return v_run;
end $$;
-- El monto de un rubro de una liquidación calculada.
create or replace function pg_temp.r3_tline(p_c jsonb, p_concept text)
returns numeric language sql as $$
  select sum((l->>'amount')::numeric) from jsonb_array_elements(p_c->'lines') l where l->>'concept' = p_concept;
$$;
-- Un rol sintético (meses sin tabla del IR cargada) con las líneas pedidas.
create or replace function pg_temp.fake_slip(p_emp uuid, p_period date, p_status text, p_gross numeric, p_paid numeric,
                                             p_concepts text[], p_hours numeric default 40)
returns uuid language plpgsql as $$
declare v_run uuid; v_sid uuid; v_c text; v_i int := 1;
begin
  execute 'set local session_replication_role = replica';
  insert into public.payroll_runs (period, status) values (p_period, p_status)
  on conflict (tenant_id, period) do update set status = excluded.status
  returning id into v_run;
  insert into public.payroll_slips (run_id, employee_id, branch_id, snapshot, paid_days, gross, taxable, income_tax,
    income_total, deduction_total, net, employer_cost)
  values (v_run, p_emp, (select branch_id from public.employees where id = p_emp),
          jsonb_build_object('hours_per_week', p_hours, 'terminated_on', null), p_paid,
          p_gross, p_gross, 0, p_gross, 0, p_gross, p_gross)
  returning id into v_sid;
  insert into public.payroll_lines (slip_id, position, concept, side, amount, formula)
  values (v_sid, 1, 'salary', 'income', p_gross, 'sintético');
  foreach v_c in array p_concepts loop
    v_i := v_i + 1;
    insert into public.payroll_lines (slip_id, position, concept, side, amount, formula)
    values (v_sid, v_i, v_c, case when v_c like '%provision' then 'employer' else 'income' end,
            round(p_gross / 12, 2), 'sintético');
  end loop;
  execute 'set local session_replication_role = origin';
  return v_sid;
end $$;
-- Un rol con un permiso, en un alcance, con su cuenta del personal (y su
-- cédula sintética, que no es de nadie).
create or replace function pg_temp.mk_role(p_keys text[])
returns uuid language plpgsql as $$
declare v_id uuid;
begin
  insert into public.roles (name) values ('CI r3 ' || gen_random_uuid()) returning id into v_id;
  insert into public.role_permissions (role_id, permission_key) select v_id, unnest(p_keys);
  return v_id;
end $$;
create or replace function pg_temp.mk_member(p_role uuid, p_branch uuid, p_unit uuid, p_ced text, p_confidential boolean)
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'r3-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (tenant_id, user_id, full_name, cedula, email, status, must_change_password)
  values (public.current_tenant_id(), v_id, 'CI r3', p_ced, 'r3-' || v_id || '@ci.test', 'active', false);
  insert into public.staff_roles (user_id, role_id, branch_id, org_unit_id) values (v_id, p_role, p_branch, p_unit);
  if p_confidential then
    insert into public.confidentiality_agreements (tenant_id, user_id, version)
    values (public.current_tenant_id(), v_id, (select value #>> '{}' from public.app_settings where key = 'confidentiality_version'));
  end if;
  return v_id;
end $$;

begin;
do $$
declare
  v_main   uuid := (select id from public.branches where is_default limit 1);
  v_entity uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_other  uuid;
  v_admin  uuid := pg_temp.mk_admin();
  v_dev    uuid := gen_random_uuid();
  v_mgr    uuid;
  v_hr     uuid;
  v_acc    uuid;
  v_z      uuid;
  v_r      jsonb;
  v_n      int;
  v_id     uuid;
  v_unit   uuid;
  v_role   uuid;
begin
  insert into public.branches (legal_entity_id, name, address, city) values (v_entity, 'CI r3 B', 'Calle 3', 'Quito')
  returning id into v_other;
  -- Un encargado de una sola sucursal no toca a quien es de todo el negocio.
  v_mgr := pg_temp.mk_member(pg_temp.mk_role(array['staff.manage', 'staff.reset_password', 'hr.view']),
                             v_other, null, '17' || '10034066', true);
  v_hr := pg_temp.mk_member((select id from public.roles where system_key = 'hr' limit 1), null, null, '17' || '10034067', true);
  v_acc := pg_temp.mk_member((select id from public.roles where system_key = 'accounting' limit 1), null, null, '17' || '10034068', true);
  perform pg_temp.as_user(v_mgr);
  if public.staff_account_authorize('reset_password', jsonb_build_object('member_id',
       (select id from public.staff_members where user_id = v_hr)))->>'error' is distinct from 'forbidden'
     or public.staff_account_authorize('suspend', jsonb_build_object('member_id',
       (select id from public.staff_members where user_id = v_acc)))->>'error' is distinct from 'forbidden'
     or public.staff_account_authorize('terminate', jsonb_build_object('member_id',
       (select id from public.staff_members where user_id = v_hr)))->>'error' is distinct from 'forbidden'
     or public.revoke_staff_role((select id from public.staff_roles where user_id = v_acc limit 1))->>'error'
          is distinct from 'forbidden'
     or public.delete_role(pg_temp.mk_role(array['orders.view']))->>'error' is distinct from 'forbidden' then
    raise exception 'g13sec-1: un encargado de sucursal tocó una cuenta o un rol de todo el negocio';
  end if;
  -- El dueño sí.
  perform pg_temp.as_user(v_admin);
  if public.staff_account_authorize('suspend', jsonb_build_object('member_id',
       (select id from public.staff_members where user_id = v_acc)))->>'ok' is distinct from 'true' then
    raise exception 'g13sec-1: el dueño no pudo suspender';
  end if;

  -- g13sec-8: un permiso temporal no se da como permanente; un nivel sin
  -- sucursales pide tenerlo en todo el negocio.
  v_mgr := pg_temp.mk_member(pg_temp.mk_role(array['staff.manage', 'orders.view', 'hr.view']), v_main, null,
                             '17' || '10034069', true);
  insert into public.temporary_grants (user_id, branch_id, permission_key, starts_at, ends_at, reason, granted_by)
  values (v_mgr, v_main, 'cash.operate', now() - interval '1 hour', now() + interval '1 day', 'prueba de la revisión', v_admin);
  v_z := gen_random_uuid();
  insert into auth.users (id, email) values (v_z, 'r3z-' || v_z || '@ci.test');
  update public.profiles set role = 'personal' where id = v_z;
  perform pg_temp.as_user(v_mgr);
  -- Desde F-153 (docs/25 §6.2) un rol operativo (aquí, operar la caja) lo
  -- da quien administra el personal en esa sucursal aunque no lo tenga: el
  -- permiso temporal ya no importa. En otra sucursal, no.
  v_role := pg_temp.mk_role(array['cash.operate']);
  v_r := public.assign_staff_role(jsonb_build_object('user_id', v_z, 'role_id', v_role, 'branch_id', v_other));
  if v_r->>'error' is distinct from 'forbidden' then
    raise exception 'g13sec-8: un rol operativo se dio en una sucursal ajena: %', v_r;
  end if;
  v_r := public.assign_staff_role(jsonb_build_object('user_id', v_z, 'role_id', v_role, 'branch_id', v_main));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'g13sec-8: quien administra el personal de la sucursal no dio un rol operativo en ella: %', v_r;
  end if;
  -- Un rol que no es operativo sigue pidiendo tener sus permisos (D31).
  v_r := public.assign_staff_role(jsonb_build_object('user_id', v_z, 'role_id', pg_temp.mk_role(array['payments.refund']),
           'branch_id', v_main));
  if v_r->>'error' is distinct from 'forbidden' then
    raise exception 'g13sec-8: se dio un rol con un permiso que quien lo da no tiene: %', v_r;
  end if;
  insert into public.org_units (kind_id, name, parent_id)
  select (select id from public.org_unit_kinds limit 1), 'CI r3 vacío', (select id from public.org_units where parent_id is null limit 1)
  returning id into v_unit;
  v_r := public.assign_staff_role(jsonb_build_object('user_id', v_z, 'role_id', pg_temp.mk_role(array['hr.view']),
           'org_unit_id', v_unit));
  if v_r->>'error' is distinct from 'forbidden' then
    raise exception 'g13sec-8: un nivel sin sucursales se asignó sin tener el permiso en todo el negocio: %', v_r;
  end if;

  -- g13sec-5 / regress-01: la consola no deja nada a medias ni días sin valor.
  insert into auth.users (id, email) values (v_dev, 'dev-' || v_dev || '@ci.test');
  insert into public.platform_admins (user_id) values (v_dev);
  perform pg_temp.as_user(v_dev);
  -- (A) Se cruza con una versión posterior: falla y la anterior queda intacta.
  update public.legal_parameter_versions set applies_to = date '2029-12-31'
   where key = 'probation_days' and scope = 'EC' and applies_from = date '2016-01-01';
  insert into public.legal_parameter_versions (key, scope, value, applies_from, applies_to, legal_basis, status, approved_at)
  values ('probation_days', 'EC', '90'::jsonb, date '2030-01-01', null, 'Prueba r3', 'approved', now());
  v_r := public.platform_param_draft(jsonb_build_object('key', 'probation_days', 'scope', 'EC', 'value', 91,
           'applies_from', '2026-06-01', 'applies_to', '2030-06-30', 'legal_basis', 'Prueba de la revisión',
           'source_url', 'https://example.com/r3', 'justification', 'Corrección de prueba de la tercera revisión'));
  v_id := (v_r->>'id')::uuid;
  v_r := public.platform_param_decide(jsonb_build_object('id', v_id, 'approve', true, 'confirm_big_change', true));
  if v_r->>'error' is distinct from 'overlap'
     or (select applies_to from public.legal_parameter_versions
          where key = 'probation_days' and scope = 'EC' and applies_from = date '2016-01-01') <> date '2029-12-31'
     or public.legal_num('probation_days', date '2026-08-01') <> 90 then
    raise exception 'g13sec-5: la aprobación fallida dejó la versión anterior recortada: %', v_r;
  end if;
  -- (B) Un reemplazo del mismo día que termina antes deja días sin valor: no.
  v_r := public.platform_param_draft(jsonb_build_object('key', 'resignation_notice_days', 'scope', 'EC', 'value', 15,
           'applies_from', '2016-01-01', 'applies_to', '2020-12-31', 'legal_basis', 'Prueba de la revisión',
           'source_url', 'https://example.com/r3', 'justification', 'Corrección de prueba de la tercera revisión'));
  v_id := (v_r->>'id')::uuid;
  v_r := public.platform_param_decide(jsonb_build_object('id', v_id, 'approve', true));
  if v_r->>'error' is distinct from 'gap' or public.legal_num('resignation_notice_days', date '2026-10-13') <> 15
     or (select status from public.legal_parameter_versions where id = v_id) <> 'draft' then
    raise exception 'regress-01: un reemplazo más corto dejó días sin valor: %', v_r;
  end if;

  -- g13sec-13: sin el acuerdo, nadie con staff.reset_password lee cédulas.
  v_mgr := pg_temp.mk_member(pg_temp.mk_role(array['staff.reset_password']), v_other, null, '17' || '10034070', false);
  perform pg_temp.as_user(v_mgr);
  set local role authenticated;
  select count(*) into v_n from public.staff_members where user_id <> v_mgr;
  reset role;
  if v_n <> 0 then raise exception 'g13sec-13: sin el acuerdo se leyeron % fichas del personal', v_n; end if;
  raise notice 'Tercera revisión 8a (alcance, consola, cédulas): OK';
end $$;
rollback;

-- 8b) Lo propio (D35): también sin ficha del personal (con la cédula del
--     perfil), al editar otra ficha con la cédula propia, al borrar una línea
--     o recalcular la propia salida; sin cédula conocida, nada (falla
--     cerrada). Quién registra salidas y el reingreso.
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
  v_b     uuid := pg_temp.mk_admin();
  v_hr    uuid := (select id from public.roles where system_key = 'hr' limit 1);
  v_u     uuid := gen_random_uuid();
  v_v     uuid;
  v_e     uuid;
  v_t     uuid;
  v_line  uuid;
  v_r     jsonb;
  v_ced   text := '17' || '10034065';
begin
  update public.module_switches set enabled = true where key = 'module_rrhh';
  -- F-199: los avisos de cambios legales que ya trae la base (la tabla del IR
  -- corregida) no son de esta prueba; los suyos los crea y confirma ella.
  delete from public.legal_param_notices;
  -- g13sec-2: una cuenta de RRHH asignada por correo (sin ficha del personal),
  -- con su cédula en el perfil: su propia ficha sin ligar es propia. Desde
  -- F-157 la cédula del perfil no cuenta (la persona la cambia): sin cuenta
  -- del personal ni ficha vinculada, todo cuenta como propio y el aviso dice
  -- cómo vincularla.
  insert into auth.users (id, email) values (v_u, 'r3hr-' || v_u || '@ci.test');
  update public.profiles set role = 'personal', cedula = v_ced where id = v_u;
  insert into public.staff_roles (user_id, role_id) values (v_u, v_hr);
  insert into public.confidentiality_agreements (tenant_id, user_id, version)
  values (public.current_tenant_id(), v_u, (select value #>> '{}' from public.app_settings where key = 'confidentiality_version'));
  perform pg_temp.as_user(v_u);
  v_r := public.save_employee(jsonb_build_object('branch_id', (select id from public.branches where is_default limit 1),
           'first_names', 'CI', 'last_names', 'Propia', 'id_type', 'cedula', 'id_number', v_ced,
           'birth_date', '1990-01-01', 'hired_on', '2026-01-02', 'base_salary', 3000));
  if v_r->>'error' is distinct from 'forbidden' or v_r->>'message' not like 'Pide que registren tu cédula%' then
    raise exception 'g13sec-2: una cuenta sin ficha del personal creó su propia ficha (o no se reconoció su cédula): %', v_r;
  end if;
  -- regress-02: tampoco editando otra ficha para ponerle la cédula propia.
  perform pg_temp.as_user(v_admin);
  v_e := pg_temp.mk_emp('Ajena', 'AB12345', date '1990-01-01', date '2026-01-02', 600);
  update public.employees set id_type = 'pasaporte' where id = v_e;
  perform pg_temp.as_user(v_u);
  v_r := public.save_employee(jsonb_build_object('id', v_e, 'branch_id', (select id from public.branches where is_default limit 1),
           'first_names', 'CI', 'last_names', 'Ajena', 'id_type', 'cedula', 'id_number', v_ced,
           'birth_date', '1990-01-01', 'hired_on', '2026-01-02', 'base_salary', 2500));
  if v_r->>'error' is distinct from 'forbidden'
     or (select base_salary from public.employee_payroll where employee_id = v_e) <> 600 then
    raise exception 'regress-02: se puso la cédula propia en otra ficha y su sueldo: %', v_r;
  end if;
  -- Sin ninguna cédula conocida, falla cerrada (no se sabe cuál es la suya).
  update public.profiles set cedula = null where id = v_u;
  v_r := public.save_employee(jsonb_build_object('id', v_e, 'branch_id', (select id from public.branches where is_default limit 1),
           'first_names', 'CI', 'last_names', 'Ajena', 'id_type', 'pasaporte', 'id_number', 'AB12345',
           'birth_date', '1990-01-01', 'hired_on', '2026-01-02', 'base_salary', 700));
  if v_r->>'error' is distinct from 'forbidden' or v_r->>'message' not like 'Pide que registren tu cédula%'
     or public.raise_salaries_to_minimum('{}'::jsonb)->>'error' is distinct from 'forbidden' then
    raise exception 'D35: alguien de RRHH sin cédula conocida cambió una ficha: %', v_r;
  end if;
  update public.profiles set cedula = v_ced where id = v_u;

  -- g13sec-3: su propia salida: no borra una línea ni la recalcula.
  perform pg_temp.as_user(v_admin);
  v_v := pg_temp.mk_emp('Sale', '9900000990', date '1990-01-01', date '2024-01-02', 600);
  update public.employees set user_id = v_u where id = v_v;
  v_r := public.save_termination(jsonb_build_object('employee_id', v_v, 'terminated_on', '2026-09-30', 'cause', 'mutual_agreement'));
  v_t := (v_r->>'id')::uuid;
  v_r := public.save_termination_line(jsonb_build_object('termination_id', v_t, 'kind', 'discount', 'amount', 50,
           'note', 'anticipo no devuelto'));
  v_line := (select id from public.employee_termination_lines where termination_id = v_t and source = 'manual');
  perform pg_temp.as_user(v_u);
  if public.delete_termination_line(v_line)->>'error' is distinct from 'forbidden'
     or public.calculate_termination(jsonb_build_object('termination_id', v_t))->>'error' is distinct from 'forbidden' then
    raise exception 'g13sec-3: alguien de RRHH borró una línea o recalculó su propia salida';
  end if;

  -- uidocs-8: registrar salidas pide fichas y nómina.
  v_r := public.employees_overview();
  if (v_r->>'can_terminate')::boolean is not true then
    raise exception 'uidocs-8: RRHH completo no puede registrar salidas: %', v_r->'can_terminate';
  end if;

  -- g13sec-14: después de una salida pagada, la persona vuelve a entrar.
  perform pg_temp.as_user(v_admin);
  v_e := pg_temp.mk_emp('Temporada', '9900000991', date '1990-01-01', date '2025-01-02', 600);
  v_r := public.save_termination(jsonb_build_object('employee_id', v_e, 'terminated_on', '2026-03-31', 'cause', 'mutual_agreement'));
  v_t := (v_r->>'id')::uuid;
  if public.rehire_employee(jsonb_build_object('employee_id', v_e, 'hired_on', '2026-06-01'))->>'error' is distinct from 'invalid_state' then
    raise exception 'g13sec-14: se reingresó con la salida sin pagar';
  end if;
  v_r := public.advance_termination(jsonb_build_object('termination_id', v_t, 'action', 'review'));
  perform pg_temp.as_user(v_b);
  v_r := public.advance_termination(jsonb_build_object('termination_id', v_t, 'action', 'approve'));
  v_r := public.advance_termination(jsonb_build_object('termination_id', v_t, 'action', 'pay', 'paid_on', '2026-04-10',
           'payment_reference', 'transferencia de prueba'));
  if v_r->>'ok' is distinct from 'true' then raise exception 'g13sec-14: no se pagó la salida: %', v_r; end if;
  perform pg_temp.as_user(v_admin);
  v_r := public.rehire_employee(jsonb_build_object('employee_id', v_e, 'hired_on', '2026-06-01'));
  if v_r->>'ok' is distinct from 'true' or (select status from public.employees where id = v_e) <> 'active'
     or (select hired_on from public.employees where id = v_e) <> date '2026-06-01'
     or (select terminated_on from public.employees where id = v_e) is not null then
    raise exception 'g13sec-14: el reingreso no quedó: %', v_r;
  end if;
  -- Y puede volver a salir (la salida pagada queda en la historia).
  v_r := public.save_termination(jsonb_build_object('employee_id', v_e, 'terminated_on', '2026-09-30', 'cause', 'resignation'));
  if v_r->>'ok' is distinct from 'true'
     or (select count(*) from public.employee_terminations where employee_id = v_e) <> 2 then
    raise exception 'g13sec-14: después del reingreso no se pudo registrar otra salida: %', v_r;
  end if;
  raise notice 'Tercera revisión 8b (lo propio, salidas y reingreso): OK';
end $$;
rollback;

-- 8c) La liquidación: los décimos desde su último pago (aunque la nómina
--     del pago no esté cerrada y aunque cambie la región), las opciones
--     validadas, el bloqueo del flujo, la huella por contenido, la fecha
--     que cruza una nómina cerrada, los avisos sin datos de salud, la
--     maternidad, la mejor remuneración, los días comerciales y los avisos
--     de la pantalla.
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
  v_a     uuid := pg_temp.mk_admin();
  v_b     uuid := pg_temp.mk_admin();
  v_sierra uuid := (select id from public.branches where is_default limit 1);
  v_costa uuid;
  v_e     uuid;
  v_e2    uuid;
  v_t     uuid;
  v_jul   uuid;
  v_r     jsonb;
  v_c     jsonb;
  v_acc   uuid;
  m       int;
  v_ver   uuid;
begin
  update public.module_switches set enabled = true where key = 'module_rrhh';
  -- F-199: los avisos de cambios legales que ya trae la base (la tabla del IR
  -- corregida) no son de esta prueba; los suyos los crea y confirma ella.
  delete from public.legal_param_notices;
  update public.branches set labor_region = 'sierra' where id = v_sierra;
  perform pg_temp.as_user(v_a);

  -- g13calc-01: el D14 acumulado ya pagado en la nómina cerrada de julio no
  -- se paga otra vez si la persona sale el 31 de julio.
  v_e := pg_temp.mk_emp('R3D14', '9900000941', date '1990-01-01', date '2024-07-01', 482);
  update public.employee_payroll set d14_mode = 'accumulated', decimos_request_on = date '2024-07-10' where employee_id = v_e;
  for m in 0..4 loop
    perform pg_temp.fake_slip(v_e, (date '2025-08-01' + make_interval(months => m))::date, 'closed', 482, 30,
                              array['d14_provision', 'd13_monthly']);
  end loop;
  for m in 0..5 loop
    perform pg_temp.real_month(v_e, (date '2026-01-01' + make_interval(months => m))::date, 'closed');
  end loop;
  perform pg_temp.real_month(v_e, date '2026-07-01', 'closed');
  v_c := public.termination_compute(v_e, date '2026-07-31', 'resignation', '{}'::jsonb);
  if coalesce(pg_temp.r3_tline(v_c, 'd14_proportional'), 0) <> 0 or coalesce(pg_temp.r3_tline(v_c, 'd14_previous'), 0) <> 0 then
    raise exception 'g13calc-01: el D14 que pagó julio se volvió a pagar: % / %',
      pg_temp.r3_tline(v_c, 'd14_proportional'), pg_temp.r3_tline(v_c, 'd14_previous');
  end if;

  -- g13calc-02: con julio aprobada (no cerrada) tampoco; y no se revisa
  -- hasta cerrarla.
  v_jul := pg_temp.real_month(v_e, date '2026-07-01', 'approved');
  v_r := public.save_termination(jsonb_build_object('employee_id', v_e, 'terminated_on', '2026-08-10', 'cause', 'resignation'));
  v_t := (v_r->>'id')::uuid;
  if exists (select 1 from public.employee_termination_lines where termination_id = v_t and concept = 'd14_previous') then
    raise exception 'g13calc-02: con julio aprobada se pagó otra vez el D14 anterior';
  end if;
  if public.advance_termination(jsonb_build_object('termination_id', v_t, 'action', 'review'))->>'error'
       is distinct from 'invalid_state' then
    raise exception 'g13calc-02: se revisó la liquidación con la nómina de julio sin cerrar';
  end if;
  set local session_replication_role = replica;
  update public.payroll_runs set status = 'closed' where id = v_jul;
  set local session_replication_role = origin;
  v_r := public.advance_termination(jsonb_build_object('termination_id', v_t, 'action', 'review'));
  if v_r->>'ok' is distinct from 'true' then raise exception 'g13calc-02: no se revisó con julio cerrada: %', v_r; end if;
  -- g13sec-10: el bloqueo no deja saltar pasos ni cambiar montos fuera del borrador.
  begin
    update public.employee_terminations set reference_remuneration = 1 where id = v_t;
    raise exception 'cambió';
  exception when others then
    if sqlerrm = 'cambió' then raise exception 'g13sec-10: cambió un monto de una liquidación revisada'; end if;
  end;
  begin
    update public.employee_terminations set status = 'paid' where id = v_t;
    raise exception 'saltó';
  exception when others then
    if sqlerrm = 'saltó' then raise exception 'g13sec-10: una liquidación revisada pasó directo a pagada'; end if;
  end;
  -- g13sec-11: un ajuste de OTRA persona en la nómina del mes de salida no la
  -- vuelve vieja (la huella mira el contenido de sus roles).
  v_e2 := pg_temp.mk_emp('R3Otro', '9900000942', date '1990-01-01', date '2024-01-02', 600);
  perform pg_temp.real_month(v_e2, date '2026-08-01', 'draft');
  perform pg_temp.real_month(v_e, date '2026-08-01', 'draft');
  if (public.termination_detail(jsonb_build_object('termination_id', v_t))->>'stale') is distinct from 'true' then
    -- Es otro rol suyo (agosto): sí la vuelve vieja; se recalcula y revisa.
    null;
  end if;
  v_r := public.advance_termination(jsonb_build_object('termination_id', v_t, 'action', 'return', 'reason', 'agosto calculado'));
  v_r := public.calculate_termination(jsonb_build_object('termination_id', v_t));
  v_r := public.advance_termination(jsonb_build_object('termination_id', v_t, 'action', 'review'));
  -- Recalcular la nómina de agosto crea de nuevo los roles de todos.
  v_r := public.calculate_payroll(jsonb_build_object('run_id',
           (select id from public.payroll_runs where period = date '2026-08-01')));
  if (public.termination_detail(jsonb_build_object('termination_id', v_t))->>'stale') is distinct from 'false' then
    raise exception 'g13sec-11: recalcular a otra persona volvió vieja la liquidación';
  end if;

  -- g13calc-03: Costa → Sierra después del pago de la Costa: solo marzo a
  -- junio (4 meses), no el periodo entero de la Sierra.
  insert into public.branches (legal_entity_id, name, address, city, labor_region)
  values ((select legal_entity_id from public.branches where id = v_sierra), 'CI Costa r3', 'Malecón 1', 'Guayaquil', 'costa')
  returning id into v_costa;
  v_e := pg_temp.mk_emp('R3Costa', '9900000946', date '1990-01-01', date '2025-03-01', 482);
  update public.employees set branch_id = v_costa where id = v_e;
  update public.employee_payroll set d14_mode = 'accumulated', decimos_request_on = date '2025-03-10' where employee_id = v_e;
  for m in 0..9 loop
    perform pg_temp.fake_slip(v_e, (date '2025-03-01' + make_interval(months => m))::date, 'closed', 482, 30,
                              array['d14_provision', 'd13_monthly']);
  end loop;
  perform pg_temp.real_month(v_e, date '2026-01-01', 'closed');
  perform pg_temp.real_month(v_e, date '2026-02-01', 'closed');
  update public.employees set branch_id = v_sierra where id = v_e;
  for m in 0..3 loop
    perform pg_temp.real_month(v_e, (date '2026-03-01' + make_interval(months => m))::date, 'closed');
  end loop;
  v_c := public.termination_compute(v_e, date '2026-06-30', 'resignation', '{}'::jsonb);
  if pg_temp.r3_tline(v_c, 'd14_proportional') is distinct from 160.67 then
    raise exception 'g13calc-03: con el cambio de región el D14 dio % (esperaba 160,67)', pg_temp.r3_tline(v_c, 'd14_proportional');
  end if;

  -- g13sec-7 / g13calc-07 / uidocs-12: las opciones se validan.
  v_e := pg_temp.mk_emp('R3Opc', '9900000950', date '1990-01-01', date '2024-01-02', 600);
  if public.simulate_termination(jsonb_build_object('employee_id', v_e, 'terminated_on', '2026-10-01',
       'cause', 'unjustified_dismissal', 'options', jsonb_build_object('vacation_art74', 'si')))->>'error' is distinct from 'invalid_input'
     or public.simulate_termination(jsonb_build_object('employee_id', v_e, 'terminated_on', '2026-10-01',
       'cause', 'unjustified_dismissal', 'options', jsonb_build_object('reference_override', -100, 'override_note', 'prueba larga')))->>'error'
       is distinct from 'invalid_input'
     or public.save_termination(jsonb_build_object('employee_id', v_e, 'terminated_on', '2026-10-01',
       'cause', 'mutual_agreement', 'options', jsonb_build_object('reference_override', 900)))->>'error' is distinct from 'invalid_input'
     or public.save_termination(jsonb_build_object('employee_id', v_e, 'terminated_on', '2026-10-01',
       'cause', 'other', 'cause_note', repeat('x', 501)))->>'error' is distinct from 'invalid_input' then
    raise exception 'g13sec-7: una opción inválida pasó o dio un error crudo';
  end if;

  -- g13sec-6: mover la fecha cruzando una nómina cerrada, no.
  v_e := pg_temp.mk_emp('R3Mueve', '9900000951', date '1990-01-01', date '2024-01-02', 600);
  v_r := public.save_termination(jsonb_build_object('employee_id', v_e, 'terminated_on', '2026-05-15', 'cause', 'mutual_agreement'));
  v_t := (v_r->>'id')::uuid;
  perform pg_temp.real_month(v_e, date '2026-05-01', 'closed');
  if public.save_termination(jsonb_build_object('id', v_t, 'terminated_on', '2026-06-10', 'cause', 'mutual_agreement'))->>'error'
       is distinct from 'invalid_state' then
    raise exception 'g13sec-6: la fecha de salida cruzó una nómina cerrada';
  end if;
  -- Cambiar solo la causa sí (la fecha queda).
  if public.save_termination(jsonb_build_object('id', v_t, 'terminated_on', '2026-05-15', 'cause', 'resignation'))->>'ok'
       is distinct from 'true' then
    raise exception 'g13sec-6: no se pudo cambiar la causa sin mover la fecha';
  end if;

  -- g13sec-4 / uidocs-4: contabilidad (sin hr.sensitive) no sabe quién tiene
  -- discapacidad; RRHH con hr.sensitive recibe la pista y deja huella.
  v_e := pg_temp.mk_emp('R3Disc', '9900000952', date '1990-01-01', date '2024-01-02', 600);
  insert into public.employee_sensitive (employee_id, disability, disability_pct) values (v_e, true, 60)
  on conflict (employee_id) do update set disability = true, disability_pct = 60;
  v_e2 := pg_temp.mk_emp('R3NoDisc', '9900000953', date '1990-01-01', date '2024-01-02', 600);
  v_acc := pg_temp.mk_member((select id from public.roles where system_key = 'accounting' limit 1), null, null,
                             '17' || '10034071', true);
  perform pg_temp.as_user(v_acc);
  if (public.simulate_termination(jsonb_build_object('employee_id', v_e, 'terminated_on', '2026-10-01',
        'cause', 'unjustified_dismissal'))->'warnings')
     <> (public.simulate_termination(jsonb_build_object('employee_id', v_e2, 'terminated_on', '2026-10-01',
        'cause', 'unjustified_dismissal'))->'warnings') then
    raise exception 'g13sec-4: los avisos de contabilidad dicen quién tiene discapacidad';
  end if;
  perform pg_temp.as_user(v_a);
  v_r := public.simulate_termination(jsonb_build_object('employee_id', v_e, 'terminated_on', '2026-10-01',
           'cause', 'unjustified_dismissal'));
  if not exists (select 1 from jsonb_array_elements_text(v_r->'warnings') w
                  where w like '%protección de la ley de discapacidad%')
     or not exists (select 1 from public.audit_log where action = 'hr.sensitive_used' and target_id = v_e::text) then
    raise exception 'g13sec-4: con hr.sensitive no llegó la pista o no dejó huella';
  end if;

  -- g13calc-11: un despido durante la maternidad avisa que sería ineficaz.
  insert into public.employee_leaves (employee_id, kind, starts_on, ends_on, paid_by, employer_pct)
  values (v_e2, 'maternidad', date '2026-07-01', date '2026-09-22', 'mixto', 25);
  v_c := public.termination_compute(v_e2, date '2026-08-31', 'unjustified_dismissal', '{}'::jsonb);
  if not exists (select 1 from jsonb_array_elements_text(v_c->'warnings') w where w like '%maternidad%') then
    raise exception 'g13calc-11: un despido en la maternidad no avisó: %', v_c->'warnings';
  end if;

  -- g13calc-12: la mejor remuneración mira todo el tiempo de servicio.
  v_e := pg_temp.mk_emp('R3Mejor', '9900000954', date '1990-01-01', date '2024-01-02', 600);
  insert into public.employee_sensitive (employee_id, disability, disability_pct) values (v_e, true, 60)
  on conflict (employee_id) do update set disability = true, disability_pct = 60;
  perform pg_temp.fake_slip(v_e, date '2024-06-01', 'closed', 1500, 30, array[]::text[]);
  v_c := public.termination_compute(v_e, date '2026-09-30', 'disability_dismissal', '{}'::jsonb);
  if (v_c->>'best_remuneration')::numeric <> 1500 then
    raise exception 'g13calc-12: la mejor remuneración no miró todo el servicio: %', v_c->>'best_remuneration';
  end if;

  -- g13calc-10: días comerciales iguales a los de la nómina.
  if public.days_360(date '2026-01-31', date '2026-02-28') <> 30 or public.days_360(date '2026-01-15', date '2026-02-28') <> 46
     or public.days_360(date '2026-01-31', date '2026-03-31') <> 60 then
    raise exception 'g13calc-10: los días comerciales no son los de la nómina';
  end if;

  -- g13calc-09: con días de calendario, un periodo bisiesto completo es un SBU.
  select id into v_ver from public.legal_parameter_versions where key = 'd14_proration' and scope = 'EC';
  update public.legal_parameter_versions set value = '"calendar_days"' where id = v_ver;
  v_e := pg_temp.mk_emp('R3Bis', '9900000970', date '1990-01-01', date '2023-08-01', 482);
  update public.employee_payroll set d14_mode = 'accumulated', decimos_request_on = date '2023-08-10' where employee_id = v_e;
  v_c := public.termination_compute(v_e, date '2024-07-31', 'resignation', '{}'::jsonb);
  if pg_temp.r3_tline(v_c, 'd14_proportional') <> public.legal_num('sbu', date '2024-07-31') then
    raise exception 'g13calc-09: el periodo bisiesto pagó % (un SBU es %)', pg_temp.r3_tline(v_c, 'd14_proportional'),
      public.legal_num('sbu', date '2024-07-31');
  end if;
  update public.legal_parameter_versions set value = '"commercial_days"' where id = v_ver;

  -- uidocs-7: un saldo que no se puede calcular no es «0 días».
  v_e := pg_temp.mk_emp('R3Viejo', '9900000955', date '1960-01-01', date '2010-03-01', 600);
  v_r := public.employee_vacation_balance_safe(v_e, date '2026-10-13');
  if (v_r->>'unavailable')::boolean is not true or v_r->>'available_days' is not null then
    raise exception 'uidocs-7: un saldo sin calcular se mostró como 0: %', v_r;
  end if;
  -- g13sec-12: la fecha del saldo, acotada.
  if public.vacation_balances_overview(jsonb_build_object('on', '2150-01-01'))->>'error' is distinct from 'invalid_input' then
    raise exception 'g13sec-12: se pidió un saldo a 2150';
  end if;

  -- uidocs-10 / uidocs-11: el plazo del SUT y el de las utilidades salen de la base.
  v_r := public.termination_detail(jsonb_build_object('termination_id', v_t));
  if v_r->>'finiquito_due_on' is null or v_r->>'profit_sharing_due' is null then
    raise exception 'uidocs-11: el detalle no trae los plazos: %', v_r - 'lines';
  end if;
  raise notice 'Tercera revisión 8c (liquidación): OK';
end $$;
rollback;

-- 8d) Las utilidades: por mes y por RUC (quien se muda reparte sus días),
--     con la jornada de cada mes, el salario digno de quien salió, el tope
--     exacto y la simulación del año en curso que no avanza.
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
  v_a    uuid := pg_temp.mk_admin();
  v_b    uuid := pg_temp.mk_admin();
  v_lea  uuid;
  v_leb  uuid;
  v_ba   uuid;
  v_bb   uuid;
  v_p    uuid;
  v_q    uuid;
  v_x    uuid;
  v_m    uuid;
  v_r    jsonb;
  v_run  uuid;
  v_runb uuid;
  m      int;
  i      int;
begin
  update public.module_switches set enabled = true where key = 'module_rrhh';
  -- F-199: los avisos de cambios legales que ya trae la base (la tabla del IR
  -- corregida) no son de esta prueba; los suyos los crea y confirma ella.
  delete from public.legal_param_notices;
  perform pg_temp.as_user(v_a);
  insert into public.legal_entities (legal_name, keeps_books) values ('CI r3 A', true) returning id into v_lea;
  insert into public.legal_entities (legal_name, keeps_books) values ('CI r3 B', true) returning id into v_leb;
  insert into public.branches (legal_entity_id, name, address, city) values (v_lea, 'CI r3 A', 'Calle A', 'Quito') returning id into v_ba;
  insert into public.branches (legal_entity_id, name, address, city) values (v_leb, 'CI r3 B', 'Calle B', 'Quito') returning id into v_bb;

  -- g13calc-05: P trabaja 20 h de enero a junio y 40 h desde julio; Q, 40 h
  -- todo el año: P cuenta 270 días efectivos y Q 360.
  v_q := pg_temp.mk_emp('R3Q', '9900000960', date '1990-01-01', date '2025-01-01', 482);
  v_p := pg_temp.mk_emp('R3P', '9900000961', date '1990-01-01', date '2025-01-01', 241, 20);
  update public.employees set branch_id = v_ba where id in (v_p, v_q);
  for m in 0..5 loop
    perform pg_temp.real_month(v_p, (date '2026-01-01' + make_interval(months => m))::date, 'closed');
    perform pg_temp.real_month(v_q, (date '2026-01-01' + make_interval(months => m))::date, 'closed');
  end loop;
  update public.employee_payroll set hours_per_week = 40, base_salary = 482, updated_at = now() where employee_id = v_p;
  for m in 6..11 loop
    perform pg_temp.real_month(v_p, (date '2026-01-01' + make_interval(months => m))::date, 'closed');
    perform pg_temp.real_month(v_q, (date '2026-01-01' + make_interval(months => m))::date, 'closed');
  end loop;
  -- g13calc-06: M trabaja enero a junio en el RUC A y se muda al B en julio.
  v_m := pg_temp.mk_emp('R3Muda', '9900000962', date '1990-01-01', date '2025-01-01', 482);
  update public.employees set branch_id = v_ba where id = v_m;
  for m in 0..5 loop
    perform pg_temp.real_month(v_m, (date '2026-01-01' + make_interval(months => m))::date, 'closed');
  end loop;
  update public.employees set branch_id = v_bb where id = v_m;
  for m in 6..11 loop
    perform pg_temp.real_month(v_m, (date '2026-01-01' + make_interval(months => m))::date, 'closed');
  end loop;
  v_r := public.create_profit_sharing_run(jsonb_build_object('legal_entity_id', v_lea, 'fiscal_year', 2026,
           'profit_base', 10000, 'profit_source_note', 'formulario 101 de prueba'));
  v_run := (v_r->>'id')::uuid;
  if (select days_effective from public.profit_sharing_lines where run_id = v_run and employee_id = v_p) <> 270
     or (select days_effective from public.profit_sharing_lines where run_id = v_run and employee_id = v_q) <> 360 then
    raise exception 'g13calc-05: la jornada de cada mes no cambió los días efectivos: P % Q %',
      (select days_effective from public.profit_sharing_lines where run_id = v_run and employee_id = v_p),
      (select days_effective from public.profit_sharing_lines where run_id = v_run and employee_id = v_q);
  end if;
  if (select days_worked from public.profit_sharing_lines where run_id = v_run and employee_id = v_m) <> 180 then
    raise exception 'g13calc-06: quien se mudó no tiene sus 180 días en el RUC A';
  end if;
  v_r := public.create_profit_sharing_run(jsonb_build_object('legal_entity_id', v_leb, 'fiscal_year', 2026,
           'profit_base', 10000, 'profit_source_note', 'formulario 101 de prueba'));
  v_runb := (v_r->>'id')::uuid;
  if (select days_worked from public.profit_sharing_lines where run_id = v_runb and employee_id = v_m) <> 180 then
    raise exception 'g13calc-06: quien se mudó no tiene sus 180 días en el RUC B';
  end if;

  -- g13calc-04: quien salió en febrero cuenta solo lo que ganó hasta salir
  -- (y recibe la compensación del salario digno que le toca).
  insert into public.legal_parameter_versions (key, scope, value, applies_from, applies_to, legal_basis, status, provisional,
    justification, approved_at)
  values ('dignified_wage', 'EC', '650'::jsonb, date '2026-01-01', date '2026-12-31', 'Prueba r3', 'approved', false, 'Prueba', now());
  v_x := pg_temp.mk_emp('R3Sale', '9900000963', date '1990-01-01', date '2026-01-01', 482);
  update public.employees set branch_id = v_ba where id = v_x;
  perform pg_temp.real_month(v_x, date '2026-01-01', 'closed');
  perform pg_temp.real_month(v_x, date '2026-02-01', 'closed');
  update public.employees set status = 'terminated', terminated_on = date '2026-02-28' where id = v_x;
  v_r := public.calculate_profit_sharing(jsonb_build_object('run_id', v_run, 'profit_base', 1000));
  if (select (sd_components->>'earnings')::numeric from public.profit_sharing_lines where run_id = v_run and employee_id = v_x) <> 964
     or (select sd_compensation from public.profit_sharing_lines where run_id = v_run and employee_id = v_x) <= 0 then
    raise exception 'g13calc-04: quien salió cuenta meses después de salir: %',
      (select sd_components from public.profit_sharing_lines where run_id = v_run and employee_id = v_x);
  end if;

  -- g13calc-08: prorrateado, el salario digno suma exactamente el tope.
  insert into public.legal_entities (legal_name, keeps_books) values ('CI r3 C', true) returning id into v_lea;
  insert into public.branches (legal_entity_id, name, address, city) values (v_lea, 'CI r3 C', 'Calle C', 'Quito')
  returning id into v_ba;
  for i in 1..3 loop
    v_p := pg_temp.mk_emp('R3Tope' || i, '99000009' || (70 + i), date '1990-01-01', date '2026-01-01', 482);
    update public.employees set branch_id = v_ba where id = v_p;
  end loop;
  v_r := public.create_profit_sharing_run(jsonb_build_object('legal_entity_id', v_lea, 'fiscal_year', 2026,
           'profit_base', 117.66, 'profit_source_note', 'formulario 101 de prueba'));
  v_run := (v_r->>'id')::uuid;
  if (select dignified_total from public.profit_sharing_runs where id = v_run)
     is distinct from (select dignified_cap from public.profit_sharing_runs where id = v_run)
     or not exists (select 1 from jsonb_array_elements_text((select warnings from public.profit_sharing_runs where id = v_run)) w
                     where w like '%prorrateó%') then
    raise exception 'g13calc-08: la compensación prorrateada no suma el tope: % de %',
      (select dignified_total from public.profit_sharing_runs where id = v_run),
      (select dignified_cap from public.profit_sharing_runs where id = v_run);
  end if;

  -- g13sec-9 / uidocs-2: el año en curso es una simulación: avisa y no avanza.
  if not exists (select 1 from jsonb_array_elements_text((select warnings from public.profit_sharing_runs where id = v_run)) w
                  where w like '%simulación%')
     or public.advance_profit_sharing_run(jsonb_build_object('run_id', v_run, 'action', 'review'))->>'error'
          is distinct from 'invalid_state' then
    raise exception 'g13sec-9: la simulación del año en curso no avisa o se pudo revisar';
  end if;
  raise notice 'Tercera revisión 8d (utilidades): OK';
end $$;
rollback;

-- 8e) La nómina (G12): la huella mira la primera semana completa y lo que
--     se imprime; los valores legales y sus avisos, solo los que aplican.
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
  v_a    uuid := pg_temp.mk_admin();
  v_b    uuid := pg_temp.mk_admin();
  v_dev  uuid := gen_random_uuid();
  v_e    uuid;
  v_run  uuid;
  v_r    jsonb;
  v_id   uuid;
  v_main uuid := (select id from public.branches where is_default limit 1);
begin
  update public.module_switches set enabled = true where key = 'module_rrhh';
  -- F-199: los avisos de cambios legales que ya trae la base (la tabla del IR
  -- corregida) no son de esta prueba; los suyos los crea y confirma ella.
  delete from public.legal_param_notices;
  update public.branches set labor_region = 'sierra', holiday_canton = null where tenant_id = public.current_tenant_id();
  perform pg_temp.as_user(v_a);
  v_e := pg_temp.mk_emp('R3Nom', '9900000980', date '1990-01-01', date '2024-01-02', 600);
  v_r := public.create_payroll_run('{"period": "2026-09"}');
  v_run := (v_r->>'id')::uuid;
  -- regress-04: una lactancia del 31 de agosto (primera semana de septiembre)
  -- vuelve vieja la nómina de septiembre.
  insert into public.employee_leaves (employee_id, kind, starts_on, ends_on, paid_by)
  values (v_e, 'lactancia', date '2026-08-31', date '2026-08-31', 'empleador');
  if (public.payroll_run_detail(jsonb_build_object('run_id', v_run))->>'stale') is distinct from 'true' then
    raise exception 'regress-04: una novedad de la primera semana no volvió vieja la nómina';
  end if;
  v_r := public.calculate_payroll(jsonb_build_object('run_id', v_run));
  -- regress-05: cambiar el nombre de la sucursal (que va en el rol) también.
  update public.branches set name = name || ' (nueva)' where id = v_main;
  if (public.payroll_run_detail(jsonb_build_object('run_id', v_run))->>'stale') is distinct from 'true' then
    raise exception 'regress-05: lo que se imprime en el rol cambió sin volver vieja la nómina';
  end if;
  v_r := public.calculate_payroll(jsonb_build_object('run_id', v_run));
  -- regress-06: los feriados de un cantón donde el negocio no está no la vuelven
  -- vieja ni piden confirmación.
  insert into auth.users (id, email) values (v_dev, 'dev-' || v_dev || '@ci.test');
  insert into public.platform_admins (user_id) values (v_dev);
  perform pg_temp.as_user(v_dev);
  v_r := public.platform_param_draft(jsonb_build_object('key', 'local_holidays', 'scope', 'EC-costa-guayaquil',
           'value', jsonb_build_array('2026-07-25'), 'applies_from', '2026-01-01', 'applies_to', '2026-12-31',
           'legal_basis', 'Prueba de la revisión', 'justification', 'Feriado local de prueba en otro cantón'));
  v_id := (v_r->>'id')::uuid;
  v_r := public.platform_param_decide(jsonb_build_object('id', v_id, 'approve', true));
  perform pg_temp.as_user(v_a);
  if (public.payroll_run_detail(jsonb_build_object('run_id', v_run))->>'stale') is distinct from 'false'
     or jsonb_array_length(public.payroll_pending_notices(v_run)) <> 0 then
    raise exception 'regress-06: un feriado de otro cantón volvió vieja la nómina o pidió confirmación';
  end if;
  -- regress-07: el aviso de una versión reemplazada el mismo día no queda pendiente.
  perform pg_temp.as_user(v_dev);
  v_r := public.platform_param_draft(jsonb_build_object('key', 'iece_pct', 'scope', 'EC', 'value', 0.55,
           'applies_from', '2026-09-01', 'legal_basis', 'Prueba de la revisión', 'justification', 'Valor de prueba de la revisión'));
  v_r := public.platform_param_decide(jsonb_build_object('id', (v_r->>'id')::uuid, 'approve', true));
  v_r := public.platform_param_draft(jsonb_build_object('key', 'iece_pct', 'scope', 'EC', 'value', 0.5,
           'applies_from', '2026-09-01', 'legal_basis', 'Prueba de la revisión', 'justification', 'Corrección de la prueba de la revisión'));
  v_r := public.platform_param_decide(jsonb_build_object('id', (v_r->>'id')::uuid, 'approve', true));
  if (select count(*) from jsonb_array_elements(public.payroll_pending_notices(v_run)) n where n->>'key' = 'iece_pct') <> 1 then
    raise exception 'regress-07: quedó pendiente el aviso de una versión reemplazada';
  end if;
  raise notice 'Tercera revisión 8e (nómina): OK';
end $$;
rollback;

-- 8f) Lo que agregó el crítico de la tercera revisión: las cargas (un hijo
--     desde que nace, una sola pareja), la cuenta de quien sale, el «al día
--     hasta» a mitad de año, los avisos legales de una liquidación, el aviso
--     de la renuncia al simular y la conservación del acta y del comprobante.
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
  v_a   uuid := pg_temp.mk_admin();
  v_b   uuid := pg_temp.mk_admin();
  v_dev uuid := gen_random_uuid();
  v_hr  uuid := (select id from public.roles where system_key = 'hr' limit 1);
  v_u   uuid;
  v_e   uuid;
  v_t   uuid;
  v_r   jsonb;
  v_c   jsonb;
  v_y   jsonb;
begin
  update public.module_switches set enabled = true where key = 'module_rrhh';
  -- F-199: los avisos de cambios legales que ya trae la base (la tabla del IR
  -- corregida) no son de esta prueba; los suyos los crea y confirma ella.
  delete from public.legal_param_notices;
  perform pg_temp.as_user(v_a);

  -- critic-01: un hijo nacido después del cierre no cuenta; uno futuro ni se
  -- registra; una sola pareja.
  v_e := pg_temp.mk_emp('R3Cargas', '9900000701', date '1990-01-01', date '2024-01-02', 600);
  v_r := public.save_employee_dependents(jsonb_build_object('employee_id', v_e,
           'dependents', jsonb_build_array(jsonb_build_object('relationship', 'hijo', 'birth_date', '2026-02-10'))));
  if public.employee_dependents_count(v_e, 'profit_share', date '2025-12-31') <> 0
     or public.employee_dependents_count(v_e, 'profit_share', date '2026-12-31') <> 1 then
    raise exception 'critic-01: un hijo nacido después del cierre contó como carga';
  end if;
  if public.save_employee_dependents(jsonb_build_object('employee_id', v_e,
       'dependents', jsonb_build_array(jsonb_build_object('relationship', 'hijo', 'birth_date', '2030-01-01'))))->>'error'
       is distinct from 'invalid_input'
     or public.save_employee_dependents(jsonb_build_object('employee_id', v_e,
       'dependents', jsonb_build_array(jsonb_build_object('relationship', 'conyuge'),
                                       jsonb_build_object('relationship', 'conviviente'))))->>'error'
       is distinct from 'invalid_input' then
    raise exception 'critic-01: se aceptó un hijo por nacer o dos parejas';
  end if;

  -- critic-03: al registrar la salida, la cuenta del panel queda sin permisos;
  -- si la salida se cancela, vuelve.
  v_u := pg_temp.mk_member(v_hr, null, null, '17' || '10034072', true);
  v_e := pg_temp.mk_emp('R3Cuenta', '9900000702', date '1990-01-01', date '2024-01-02', 900);
  update public.employees set user_id = v_u where id = v_e;
  v_r := public.save_termination(jsonb_build_object('employee_id', v_e, 'terminated_on', '2026-10-01', 'cause', 'resignation'));
  v_t := (v_r->>'id')::uuid;
  perform pg_temp.as_user(v_u);
  if public.has_tenant_permission('hr.manage') or public.has_tenant_permission('payroll.review') then
    raise exception 'critic-03: quien salió sigue con los permisos de RRHH';
  end if;
  perform pg_temp.as_user(v_a);
  v_r := public.cancel_termination(jsonb_build_object('termination_id', v_t, 'reason', 'se registró por error'));
  perform pg_temp.as_user(v_u);
  if not public.has_tenant_permission('hr.manage') then
    raise exception 'critic-03: cancelar la salida no devolvió la cuenta';
  end if;
  perform pg_temp.as_user(v_a);

  -- critic-04: con «al día hasta» a mitad del año de servicio, lo gozado en
  -- ese año después sí se descuenta.
  v_e := pg_temp.mk_emp('R3AlDia', '9900000703', date '1985-01-01', date '2020-03-01', 600);
  insert into public.employee_leaves (employee_id, kind, starts_on, ends_on, paid_by)
  values (v_e, 'vacaciones', date '2026-07-01', date '2026-07-15', 'empleador');
  update public.employee_payroll set vacations_settled_until = date '2026-09-30' where employee_id = v_e;
  select y into v_y from jsonb_array_elements(public.employee_vacation_balance(v_e, date '2026-10-13')->'years') y
   where (y->>'year')::int = 7;
  if (v_y->>'taken')::numeric = 0 then
    raise exception 'critic-04: las vacaciones del año en curso se borraron con el «al día hasta»: %', v_y;
  end if;

  -- critic-06: al simular una renuncia, el aviso corto (o la falta de aviso) se dice.
  v_e := pg_temp.mk_emp('R3Aviso', '9900000704', date '1990-01-01', date '2024-01-02', 600);
  v_r := public.simulate_termination(jsonb_build_object('employee_id', v_e, 'terminated_on', '2026-09-30',
           'cause', 'resignation', 'notice_on', '2026-09-25'));
  v_c := public.simulate_termination(jsonb_build_object('employee_id', v_e, 'terminated_on', '2026-09-30',
           'cause', 'resignation'));
  if not exists (select 1 from jsonb_array_elements_text(v_r->'warnings') w where w like '%menos de%días%')
     or not exists (select 1 from jsonb_array_elements_text(v_c->'warnings') w where w like 'Sin fecha de aviso%') then
    raise exception 'critic-06: la simulación no avisó del aviso corto o faltante: % / %', v_r->'warnings', v_c->'warnings';
  end if;

  -- critic-05: un cambio legal de la fecha de salida sin confirmar no deja
  -- aprobar la liquidación.
  insert into auth.users (id, email) values (v_dev, 'dev-' || v_dev || '@ci.test');
  insert into public.platform_admins (user_id) values (v_dev);
  v_r := public.save_termination(jsonb_build_object('employee_id', v_e, 'terminated_on', '2026-09-30',
           'cause', 'mutual_agreement'));
  v_t := (v_r->>'id')::uuid;
  perform pg_temp.as_user(v_dev);
  v_r := public.platform_param_draft(jsonb_build_object('key', 'vacation_divisor', 'scope', 'EC',
           'value', public.legal_num('vacation_divisor', date '2026-09-30'),
           'applies_from', '2026-09-01', 'legal_basis', 'Prueba de la revisión',
           'justification', 'Confirmación de prueba de la tercera revisión'));
  v_r := public.platform_param_decide(jsonb_build_object('id', (v_r->>'id')::uuid, 'approve', true));
  perform pg_temp.as_user(v_a);
  v_r := public.calculate_termination(jsonb_build_object('termination_id', v_t));
  v_r := public.advance_termination(jsonb_build_object('termination_id', v_t, 'action', 'review'));
  if jsonb_array_length(public.termination_detail(jsonb_build_object('termination_id', v_t))->'pending_notices') = 0 then
    raise exception 'critic-05: la liquidación no muestra el aviso legal pendiente';
  end if;
  perform pg_temp.as_user(v_b);
  if public.advance_termination(jsonb_build_object('termination_id', v_t, 'action', 'approve'))->>'error'
       is distinct from 'invalid_state' then
    raise exception 'critic-05: se aprobó una liquidación con un aviso legal sin confirmar';
  end if;

  -- critic-07: el acta y el comprobante se conservan como la nómina.
  if exists (select 1 from public.employee_document_types
              where system and code in ('finiquito', 'comprobante_finiquito') and retention <> 'payroll_7y') then
    raise exception 'critic-07: el acta o el comprobante se borran antes que la liquidación';
  end if;
  raise notice 'Tercera revisión 8f (crítico): OK';
end $$;
rollback;

-- 9) G14a: el calendario con las fechas oficiales (RUC sintéticos de
--    prefijo 99), las obligaciones de los eventos, la ficha y el
--    calendario sincronizados, la casilla «hecho», el 103 y el cuadre del
--    IESS con cuatro ojos, lo presentado que no cambia, los recordatorios y
--    quién no ve nada.
begin;
set local session_replication_role = replica;
delete from public.payroll_lines;
delete from public.payroll_slips;
delete from public.payroll_adjustments;
delete from public.payroll_runs;
set local session_replication_role = origin;
update public.employees set status = 'terminated', terminated_on = hired_on;
do $$
declare
  v_entity uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_a      uuid := pg_temp.mk_admin();
  v_b      uuid := pg_temp.mk_admin();
  v_view   uuid;
  v_x      uuid;
  v_e      uuid;
  v_e2     uuid;
  v_o      uuid;
  v_f      uuid;
  v_f2     uuid;
  v_rcpt   uuid;
  v_r      jsonb;
  v_d      jsonb;
  v_n      int;
  v_n2     int;
  v_today  date := (now() at time zone 'America/Guayaquil')::date;
  v_digit  text;
  v_exp    text;
begin
  update public.module_switches set enabled = true where key in ('module_rrhh', 'module_declaraciones');
  delete from public.sri_issuer_settings where legal_entity_id = v_entity;
  update public.legal_entities set ruc = '9900000010001', regime = 'general', keeps_books = true,
         domicile_region = 'sierra', domicile_canton = 'quito' where id = v_entity;
  update public.branches set labor_region = 'sierra', holiday_canton = 'quito' where legal_entity_id = v_entity;

  -- RDEP del ejercicio 2025 (Res. NAC-DGERCGC24-00000037 y la regla del
  -- calendario: el 31 de enero es sábado y vuelve al viernes 30; el 1 de
  -- febrero es domingo y pasa al lunes 2; el 7 de febrero, al lunes 9).
  foreach v_exp in array array['1:2026-01-21', '6:2026-01-30', '7:2026-02-02', '0:2026-02-09'] loop
    v_digit := split_part(v_exp, ':', 1);
    update public.legal_entities set ruc = '99000000' || v_digit || '0001' where id = v_entity;
    v_d := public.compliance_dates('sri_rdep', v_entity, null, date '2025-01-01');
    if v_d->>'due_on' is distinct from split_part(v_exp, ':', 2) or v_d->>'period_end' <> '2025-12-31' then
      raise exception 'RDEP 2025 con el dígito %: % (esperaba %)', v_digit, v_d->>'due_on', split_part(v_exp, ':', 2);
    end if;
  end loop;

  -- 103: julio de 2026 con el dígito 1 vence el 10 de agosto, feriado: pasa
  -- al 11; octubre con el dígito 0, el sábado 28 de noviembre: pasa al 30.
  update public.legal_entities set ruc = '9900000010001' where id = v_entity;
  v_d := public.compliance_dates('sri_withholding', v_entity, null, date '2026-07-01');
  if v_d->>'nominal_due_on' <> '2026-08-10' or v_d->>'due_on' <> '2026-08-11' or (v_d->'rule'->>'shifted')::boolean is not true then
    raise exception '103 de julio con el dígito 1: %', v_d;
  end if;
  update public.legal_entities set ruc = '9900000000001' where id = v_entity;
  v_d := public.compliance_dates('sri_withholding', v_entity, null, date '2026-10-01');
  if v_d->>'nominal_due_on' <> '2026-11-28' or v_d->>'due_on' <> '2026-11-30' then
    raise exception '103 de octubre con el dígito 0: %', v_d;
  end if;
  -- Contribuyente especial: el día 11; domiciliado en Galápagos: el 28.
  insert into public.sri_issuer_settings (legal_entity_id, special_taxpayer) values (v_entity, '123');
  v_d := public.compliance_dates('sri_withholding', v_entity, null, date '2026-10-01');
  if v_d->>'due_on' <> '2026-11-11' or (v_d->'rule'->>'special')::boolean is not true then
    raise exception '103 de un contribuyente especial: %', v_d;
  end if;
  delete from public.sri_issuer_settings where legal_entity_id = v_entity;
  update public.legal_entities set domicile_region = 'insular', domicile_canton = null where id = v_entity;
  v_d := public.compliance_dates('sri_withholding', v_entity, null, date '2026-07-01');
  if v_d->>'due_on' <> '2026-08-28' or (v_d->'rule'->>'galapagos')::boolean is not true then
    raise exception '103 de un domiciliado en Galápagos: %', v_d;
  end if;
  update public.legal_entities set domicile_region = 'sierra', domicile_canton = 'quito' where id = v_entity;
  -- RIMPE: el primer semestre de 2026 con el dígito 1, el 10 de julio.
  update public.legal_entities set ruc = '9900000010001', regime = 'rimpe_emprendedor' where id = v_entity;
  v_d := public.compliance_dates('sri_withholding', v_entity, null, date '2026-01-01');
  if v_d->>'due_on' <> '2026-07-10' or v_d->>'period_end' <> '2026-06-30' then
    raise exception '103 semestral del RIMPE: %', v_d;
  end if;
  update public.legal_entities set regime = 'general' where id = v_entity;
  -- IESS: la planilla de octubre vence el 15 de noviembre (domingo): lunes 16.
  v_d := public.compliance_dates('iess_contributions', v_entity, null, date '2026-10-01');
  if v_d->>'due_on' <> '2026-11-16' then
    raise exception 'planilla del IESS de octubre: %', v_d;
  end if;
  -- Ministerio: décimo tercero 2026 (dic-2025 a nov-2026) con el dígito 1,
  -- del 5 de enero al 5 de febrero de 2027; con el 6, del 6 de febrero al 6
  -- de marzo; décimo cuarto de la Sierra 2026 con el 7, del 21 de
  -- septiembre al 21 de octubre de 2026.
  v_d := public.compliance_dates('mdt_d13_registration', v_entity, null, date '2025-12-01');
  if v_d->>'opens_on' <> '2027-01-05' or v_d->>'due_on' <> '2027-02-05' or v_d->>'period_end' <> '2026-11-30' then
    raise exception 'registro del décimo tercero con el dígito 1: %', v_d;
  end if;
  update public.legal_entities set ruc = '9900000060001' where id = v_entity;
  v_d := public.compliance_dates('mdt_d13_registration', v_entity, null, date '2025-12-01');
  if v_d->>'opens_on' <> '2027-02-06' or v_d->>'due_on' <> '2027-03-06' then
    raise exception 'registro del décimo tercero con el dígito 6: %', v_d;
  end if;
  update public.legal_entities set ruc = '9900000070001' where id = v_entity;
  v_d := public.compliance_dates('mdt_d14_registration', v_entity, 'sierra', date '2025-08-01');
  if v_d->>'opens_on' <> '2026-09-21' or v_d->>'due_on' <> '2026-10-21' or v_d->>'period_end' <> '2026-07-31' then
    raise exception 'registro del décimo cuarto de la Sierra con el dígito 7: %', v_d;
  end if;
  -- Un aviso de salida o de sueldo: 3 días término (el 9 de octubre es feriado).
  v_d := public.compliance_dates('iess_salary_change', v_entity, null, date '2026-10-08', 'EC-sierra-quito');
  if v_d->>'due_on' <> '2026-10-14' then
    raise exception 'aviso al IESS del 8 de octubre: %', v_d;
  end if;
  -- Sin la lista de feriados del año, la fecha queda provisional.
  v_d := public.compliance_dates('iess_contributions', v_entity, null, date '2027-04-01');
  if (v_d->'rule'->>'holidays_loaded')::boolean is not false then
    raise exception 'una fecha de 2027 sin feriados cargados no quedó provisional: %', v_d;
  end if;

  -- Sin fecha de inicio no se genera nada (D36). (Lo que dejó otra prueba en
  -- la base local no cuenta: se parte de cero.)
  update public.legal_entities set ruc = '9900000010001' where id = v_entity;
  delete from public.compliance_settings;
  update public.compliance_obligations set receipt_id = null;
  delete from public.compliance_receipts;
  delete from public.compliance_obligations;
  perform pg_temp.as_user(v_a);
  v_r := public.compliance_calendar('{"year": 2026}');
  if (v_r->>'needs_start')::boolean is not true or exists (select 1 from public.compliance_obligations) then
    raise exception 'sin fecha de inicio el calendario generó obligaciones: %', v_r;
  end if;
  v_r := public.save_compliance_settings('{"start_on": "2026-01-01", "email_reminders": true}');
  if v_r->>'ok' is distinct from 'true' then raise exception 'no guardó los ajustes: %', v_r; end if;

  -- Los eventos: ingreso el 1 de octubre → aviso de entrada hasta el 15 y
  -- registro en el SUT hasta el 1 de noviembre; salida el 8 de octubre →
  -- aviso de salida hasta el 14 y acta de finiquito hasta el 23.
  v_e := pg_temp.mk_emp('Calendario', '9900000801', date '1990-01-01', date '2026-10-01', 600);
  if (select due_on from public.compliance_obligations where employee_id = v_e and kind = 'iess_entry') <> date '2026-10-15'
     or (select due_on from public.compliance_obligations where employee_id = v_e and kind = 'mdt_worker_registration')
        <> date '2026-11-01' then
    raise exception 'el ingreso no creó sus obligaciones con las fechas de la ley';
  end if;
  update public.employees set terminated_on = date '2026-10-08' where id = v_e;
  if (select due_on from public.compliance_obligations where employee_id = v_e and kind = 'iess_exit') <> date '2026-10-14'
     or (select due_on from public.compliance_obligations where employee_id = v_e and kind = 'mdt_finiquito') <> date '2026-10-23' then
    raise exception 'la salida no creó sus obligaciones con las fechas de la ley';
  end if;
  -- Si la salida se cancela, sus pendientes se van.
  update public.employees set terminated_on = null where id = v_e;
  if exists (select 1 from public.compliance_obligations where employee_id = v_e and kind in ('iess_exit', 'mdt_finiquito')) then
    raise exception 'cancelar la salida dejó sus obligaciones';
  end if;
  -- El cambio de sueldo crea su aviso.
  update public.employee_payroll set base_salary = 650 where employee_id = v_e;
  if not exists (select 1 from public.compliance_obligations where employee_id = v_e and kind = 'iess_salary_change'
                  and period_start = v_today) then
    raise exception 'el cambio de sueldo no creó el aviso al IESS';
  end if;

  -- «Hecho» llena la ficha, y la ficha marca «hecho».
  v_o := (select id from public.compliance_obligations where employee_id = v_e and kind = 'iess_entry');
  v_r := public.compliance_mark_done(jsonb_build_object('id', v_o, 'done_on', '2026-10-02', 'reference', 'AV-123'));
  if v_r->>'ok' is distinct from 'true'
     or (select iess_affiliated_on from public.employee_payroll where employee_id = v_e) is distinct from date '2026-10-02' then
    raise exception 'marcar el aviso de entrada no llenó la ficha: %', v_r;
  end if;
  update public.employee_payroll set mdt_registered_on = date '2026-10-05' where employee_id = v_e;
  if (select status from public.compliance_obligations where employee_id = v_e and kind = 'mdt_worker_registration')
       is distinct from 'done' then
    raise exception 'la fecha del SUT en la ficha no marcó la obligación';
  end if;
  -- Ya hecha no se vuelve a marcar; reabrir y «no aplica» piden motivo.
  if public.compliance_mark_done(jsonb_build_object('id', v_o))->>'error' is distinct from 'invalid_state'
     or public.compliance_set_status(jsonb_build_object('id', v_o, 'action', 'reopen'))->>'error' is distinct from 'invalid_input' then
    raise exception 'se marcó dos veces o se reabrió sin motivo';
  end if;
  v_r := public.compliance_set_status(jsonb_build_object('id', v_o, 'action', 'reopen', 'reason', 'se envió con otro sueldo'));
  if v_r->>'ok' is distinct from 'true' or (select status from public.compliance_obligations where id = v_o) <> 'pending' then
    raise exception 'no se reabrió: %', v_r;
  end if;
  v_r := public.compliance_set_status(jsonb_build_object('id', v_o, 'action', 'not_applicable', 'reason', 'lo hizo el contador antes'));
  if (select status from public.compliance_obligations where id = v_o) <> 'not_applicable' then
    raise exception '«no aplica» no quedó: %', v_r;
  end if;

  -- El calendario del año: idempotente, sin obligaciones de antes del
  -- inicio, con las de la ley para un RUC con personal.
  v_e2 := pg_temp.mk_emp('Anual', '9900000802', date '1990-01-01', date '2025-06-01', 600);
  -- Acumula el décimo cuarto: su pago aparte entra en el calendario (con
  -- todos en mensual no habría pago aparte, revisión de G14a).
  update public.employee_payroll set d14_mode = 'accumulated', decimos_request_on = date '2025-06-05'
   where employee_id = v_e2;
  v_r := public.compliance_calendar('{"year": 2026}');
  select count(*) into v_n from public.compliance_obligations;
  v_r := public.compliance_calendar('{"year": 2026}');
  select count(*) into v_n2 from public.compliance_obligations;
  if v_r->>'ok' is distinct from 'true' or v_n <> v_n2 then
    raise exception 'el calendario no es idempotente (% y %)', v_n, v_n2;
  end if;
  if exists (select 1 from public.compliance_obligations where due_on < date '2026-01-01')
     or not exists (select 1 from public.compliance_obligations where kind = 'sri_rdep' and due_on = date '2026-01-21')
     or not exists (select 1 from public.compliance_obligations where kind = 'd14_payment' and region = 'sierra'
                     and due_on = date '2026-08-15')
     or (select count(*) from public.compliance_obligations where kind = 'sri_withholding'
          and due_on between date '2026-01-01' and date '2026-12-31') <> 12 then
    raise exception 'el calendario de 2026 no tiene lo esperado';
  end if;
  -- Cambiar a RIMPE quita los 103 mensuales pendientes y crea el semestral.
  v_r := public.compliance_calendar('{"from": "2026-10-01", "to": "2027-01-31"}');
  update public.legal_entities set regime = 'rimpe_emprendedor' where id = v_entity;
  v_r := public.compliance_calendar('{"from": "2026-10-01", "to": "2027-01-31"}');
  if exists (select 1 from public.compliance_obligations where kind = 'sri_withholding' and period_start = date '2026-10-01')
     or not exists (select 1 from public.compliance_obligations where kind = 'sri_withholding'
                     and period_start = date '2026-07-01' and period_end = date '2026-12-31') then
    raise exception 'pasar a RIMPE no cambió el 103 a semestral';
  end if;
  -- De vuelta al régimen general, el 103 de julio vuelve a ser mensual.
  update public.legal_entities set regime = 'general' where id = v_entity;
  v_r := public.compliance_calendar('{"year": 2026}');
  if (select period_end from public.compliance_obligations where kind = 'sri_withholding'
        and period_start = date '2026-07-01') <> date '2026-07-31' then
    raise exception 'el 103 de julio no volvió a ser mensual';
  end if;

  -- Comprobante obligatorio: el 103 no se marca hecho sin él.
  v_o := (select id from public.compliance_obligations where kind = 'sri_withholding' and period_start = date '2026-07-01');
  if public.compliance_mark_done(jsonb_build_object('id', v_o, 'note', 'presentado por fuera del sistema'))->>'error'
       is distinct from 'invalid_input' then
    raise exception 'el 103 se marcó hecho sin comprobante';
  end if;

  -- El 103 y el cuadre del IESS de julio, con cuatro ojos.
  perform pg_temp.closed_slip(v_e2, date '2026-07-01', 1000, 905.50, 12.34,
                              array['iess_personal', 'iess_employer', 'iece', 'secap', 'reserve_fund_iess']);
  v_r := public.compliance_filing_calculate(jsonb_build_object('kind', 'iess_contributions',
           'legal_entity_id', v_entity, 'period_start', '2026-07-01'));
  v_f := (v_r->>'id')::uuid;
  if v_r->>'ok' is distinct from 'true'
     or (select (totals->>'contributions')::numeric from public.compliance_filings where id = v_f) <> 333.32
     or (select (totals->>'reserve_fund_iess')::numeric from public.compliance_filings where id = v_f) <> 83.33 then
    raise exception 'el cuadre del IESS no sumó lo esperado: %', v_r;
  end if;
  v_r := public.compliance_filing_calculate(jsonb_build_object('kind', 'sri_withholding',
           'legal_entity_id', v_entity, 'period_start', '2026-07-01'));
  v_f2 := (v_r->>'id')::uuid;
  if (select (totals->>'income_tax')::numeric from public.compliance_filings where id = v_f2) <> 12.34
     or (select (totals->>'taxable')::numeric from public.compliance_filings where id = v_f2) <> 905.50 then
    raise exception 'el resumen del 103 no sumó lo esperado';
  end if;
  -- Algo cambia en la nómina después de calcular: no se revisa.
  set local session_replication_role = replica;
  update public.payroll_slips set income_tax = 20 where employee_id = v_e2;
  set local session_replication_role = origin;
  if public.compliance_filing_advance(jsonb_build_object('id', v_f2, 'action', 'review'))->>'error' is distinct from 'invalid_state' then
    raise exception 'se revisó un 103 con la nómina cambiada';
  end if;
  v_r := public.compliance_filing_calculate(jsonb_build_object('kind', 'sri_withholding',
           'legal_entity_id', v_entity, 'period_start', '2026-07-01'));
  if (select (totals->>'income_tax')::numeric from public.compliance_filings where id = v_f2) <> 20 then
    raise exception 'recalcular no tomó el cambio';
  end if;
  -- Revisa A; A no aprueba; aprueba B; devolver pide motivo.
  v_r := public.compliance_filing_advance(jsonb_build_object('id', v_f, 'action', 'review'));
  if v_r->>'ok' is distinct from 'true' then raise exception 'no se revisó el cuadre: %', v_r; end if;
  if public.compliance_filing_advance(jsonb_build_object('id', v_f, 'action', 'approve'))->>'error' is distinct from 'forbidden' then
    raise exception 'quien revisó aprobó el cuadre';
  end if;
  if public.compliance_filing_advance(jsonb_build_object('id', v_f, 'action', 'return'))->>'error' is distinct from 'invalid_input' then
    raise exception 'se devolvió sin motivo';
  end if;
  perform pg_temp.as_user(v_b);
  v_r := public.compliance_filing_advance(jsonb_build_object('id', v_f, 'action', 'approve'));
  if v_r->>'ok' is distinct from 'true' then raise exception 'no se aprobó el cuadre: %', v_r; end if;
  -- Presentada: con número y comprobante; si no cuadra, con nota.
  if public.compliance_filing_advance(jsonb_build_object('id', v_f, 'action', 'file', 'reference', 'PL-2026-07',
       'filed_on', '2026-08-10', 'declared', jsonb_build_object('contributions', 333.32)))->>'error' is distinct from 'invalid_input' then
    raise exception 'se presentó sin comprobante';
  end if;
  v_r := public.compliance_receipt_prepare(jsonb_build_object('filing_id', v_f, 'file_name', 'planilla.pdf',
           'mime', 'application/pdf', 'size', 1000));
  v_rcpt := (v_r->>'id')::uuid;
  v_r := public.compliance_receipt_finalize(v_rcpt, jsonb_build_object('ok', true, 'sha256', repeat('a', 64), 'size', 1000));
  if public.compliance_filing_advance(jsonb_build_object('id', v_f, 'action', 'file', 'reference', 'PL-2026-07',
       'filed_on', '2026-08-10', 'receipt_id', v_rcpt,
       'declared', jsonb_build_object('contributions', 340, 'reserve_funds', 83.33)))->>'error' is distinct from 'invalid_input' then
    raise exception 'se presentó un cuadre que no cuadra sin explicar la diferencia';
  end if;
  v_r := public.compliance_filing_advance(jsonb_build_object('id', v_f, 'action', 'file', 'reference', 'PL-2026-07',
           'filed_on', '2026-08-10', 'receipt_id', v_rcpt, 'note', 'el IESS cobró un ajuste del mes anterior',
           'declared', jsonb_build_object('contributions', 340, 'reserve_funds', 83.33)));
  if v_r->>'ok' is distinct from 'true'
     or (select (differences->>'contributions')::numeric from public.compliance_filings where id = v_f) <> 6.68
     or (select status from public.compliance_obligations o
          where o.kind = 'iess_contributions' and o.period_start = date '2026-07-01') is distinct from 'done' then
    raise exception 'presentar no guardó la diferencia o no marcó la obligación: %', v_r;
  end if;
  -- Presentada no cambia ni se borra (ni por SQL); se cierra y se corrige
  -- con otra versión.
  begin
    update public.compliance_filings set filed_reference = 'otra' where id = v_f;
    raise exception 'se cambió una declaración presentada';
  exception when others then
    if sqlerrm like 'se cambió%' then raise; end if;
  end;
  begin
    delete from public.compliance_filings where id = v_f;
    raise exception 'se borró una declaración presentada';
  exception when others then
    if sqlerrm like 'se borró%' then raise; end if;
  end;
  v_r := public.compliance_filing_advance(jsonb_build_object('id', v_f, 'action', 'close'));
  if v_r->>'ok' is distinct from 'true' then raise exception 'no se cerró: %', v_r; end if;
  perform pg_temp.as_user(v_a);
  v_r := public.compliance_filing_correct(jsonb_build_object('id', v_f, 'reason', 'faltó una persona'));
  if v_r->>'ok' is distinct from 'true'
     or (select version from public.compliance_filings where id = (v_r->>'id')::uuid) <> 2
     or (select supersedes_id from public.compliance_filings where id = (v_r->>'id')::uuid) <> v_f
     or (select status from public.compliance_filings where id = v_f) <> 'closed' then
    raise exception 'la corrección no creó la versión 2: %', v_r;
  end if;

  -- Recordatorios: uno por umbral y una sola vez.
  v_e := pg_temp.mk_emp('Pronto', '9900000803', date '1990-01-01', v_today - 11, 600);
  v_r := public.compliance_reminders_due(50);
  if not exists (select 1 from jsonb_array_elements(v_r->'items') i
                  where i->>'kind' = 'iess_entry' and (i->>'threshold')::int = 3 and (i->>'per_person')::boolean)
     or jsonb_array_length(v_r->'recipients') = 0 then
    raise exception 'no salió el recordatorio a 3 días: %', v_r;
  end if;
  perform public.compliance_reminders_mark_sent(v_r->'items');
  v_r := public.compliance_reminders_due(50);
  if exists (select 1 from jsonb_array_elements(v_r->'items') i where i->>'kind' = 'iess_entry'
              and (i->>'obligation_id')::uuid = (select id from public.compliance_obligations
                                                  where employee_id = v_e and kind = 'iess_entry')) then
    raise exception 'el mismo recordatorio salió dos veces';
  end if;

  -- Quién no ve nada: una persona sin nómina, por RPC y por REST; con el
  -- módulo apagado, nadie.
  v_view := (select id from public.roles where system_key = 'hr' limit 1);
  v_x := pg_temp.mk_member((select id from public.roles where system_key = 'cashier' limit 1), null, null, null, true);
  perform pg_temp.as_user(v_x);
  if public.compliance_overview()->>'error' is distinct from 'forbidden'
     or public.compliance_calendar('{"year": 2026}')->>'error' is distinct from 'forbidden'
     or public.compliance_filing_detail(jsonb_build_object('id', v_f))->>'error' is distinct from 'forbidden' then
    raise exception 'alguien sin nómina entró a las declaraciones';
  end if;
  set local role authenticated;
  select (select count(*) from public.compliance_obligations) + (select count(*) from public.compliance_filings)
         + (select count(*) from public.compliance_receipts) + (select count(*) from public.compliance_settings)
    into v_n;
  reset role;
  if v_n <> 0 then raise exception 'una persona sin nómina leyó % filas de declaraciones', v_n; end if;
  perform pg_temp.as_user(v_a);
  begin
    set local role authenticated;
    perform count(*) from public.compliance_filing_payloads;
    reset role;
    raise exception 'las filas por persona se leyeron por REST';
  exception when insufficient_privilege then
    reset role;
  end;
  update public.module_switches set enabled = false where key = 'module_declaraciones';
  if public.compliance_overview()->>'error' is distinct from 'module_disabled' then
    raise exception 'con el módulo apagado se entró a las declaraciones';
  end if;
  raise notice 'G14a calendario y declaraciones (9): OK';
end $$;
rollback;

-- 9b) Revisión de G14a: el régimen por ejercicio, el reingreso, los eventos
--     que se recalculan, la regla de la fecha de inicio, la ficha, el
--     traslado provisional, el pedido de décimos, la fecha del sueldo, «no
--     aplica» con comprobante, la fecha de «hecho», la declaración (cuatro
--     ojos, periodo guardado, RUC del rol, utilidades, meses sin personal,
--     correcciones) y los comprobantes y recordatorios.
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
  v_entity uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_main   uuid := (select id from public.branches where is_default limit 1);
  v_a      uuid := pg_temp.mk_admin();
  v_b      uuid := pg_temp.mk_admin();
  v_e      uuid;
  v_t      uuid;
  v_o      uuid;
  v_f      uuid;
  v_r      jsonb;
  v_d      jsonb;
  v_x      uuid;
  v_n      int;
  v_today  date := (now() at time zone 'America/Guayaquil')::date;
begin
  update public.module_switches set enabled = true where key in ('module_rrhh', 'module_declaraciones');
  delete from public.sri_issuer_settings where legal_entity_id = v_entity;
  update public.legal_entities set ruc = '9900000010001', regime = 'general', keeps_books = true,
         domicile_region = 'sierra', domicile_canton = 'quito' where id = v_entity;
  update public.branches set labor_region = 'sierra', holiday_canton = 'quito' where legal_entity_id = v_entity;
  delete from public.legal_entity_tax_history where legal_entity_id = v_entity;
  perform pg_temp.as_user(v_a);

  -- fechas-1 / decl-1: el RIMPE rige por ejercicio. Con la historia, el 103
  -- de un periodo de antes del cambio sigue con el régimen de entonces.
  insert into public.legal_entity_tax_history (legal_entity_id, valid_until, regime, keeps_books)
  values (v_entity, make_date(extract(year from v_today)::int - 1, 12, 31), 'rimpe_emprendedor', true);
  v_d := public.compliance_dates('sri_withholding', v_entity, null, make_date(extract(year from v_today)::int - 1, 7, 1));
  if (v_d->>'period_end')::date <> make_date(extract(year from v_today)::int - 1, 12, 31)
     or (v_d->'rule'->>'semiannual')::boolean is not true then
    raise exception 'fechas-1: el 103 del año pasado no siguió el RIMPE de entonces: %', v_d;
  end if;
  v_d := public.compliance_dates('sri_withholding', v_entity, null, make_date(extract(year from v_today)::int, 7, 1));
  if (v_d->>'period_end')::date <> make_date(extract(year from v_today)::int, 7, 31) then
    raise exception 'fechas-1: el 103 de este año no es mensual (régimen general): %', v_d;
  end if;
  if upper(public.compliance_filing_period('sri_withholding', v_entity, make_date(extract(year from v_today)::int - 1, 7, 1)))
       <> make_date(extract(year from v_today)::int, 1, 1) then
    raise exception 'decl-1: el periodo del 103 de un semestre RIMPE pasado cambió con el régimen de hoy';
  end if;
  -- Cambiar el régimen guarda el anterior hasta el 31 de diciembre pasado.
  delete from public.legal_entity_tax_history where legal_entity_id = v_entity;
  update public.legal_entities set regime = 'rimpe_emprendedor' where id = v_entity;
  if (public.legal_entity_tax_profile(v_entity, make_date(extract(year from v_today)::int - 1, 6, 1))->>'regime') <> 'general'
     or (public.legal_entity_tax_profile(v_entity, v_today)->>'regime') <> 'rimpe_emprendedor' then
    raise exception 'fechas-1: cambiar el régimen no guardó el anterior para los años pasados';
  end if;
  update public.legal_entities set regime = 'general' where id = v_entity;
  delete from public.legal_entity_tax_history where legal_entity_id = v_entity;

  -- fechas-5: el IESS de octubre de 2026 cae en domingo y se mueve con una
  -- regla provisional: la fecha también es provisional.
  v_d := public.compliance_dates('iess_contributions', v_entity, null, date '2026-10-01');
  if (v_d->'rule'->>'shifted')::boolean is not true or (v_d->'rule'->>'provisional')::boolean is not true then
    raise exception 'fechas-5: el traslado provisional del IESS no marcó la fecha provisional: %', v_d->'rule';
  end if;

  -- Ajustes: desde una fecha que ya pasó, desde 2018 (seg-1, ui-4).
  if public.save_compliance_settings(jsonb_build_object('start_on', v_today + 10))->>'error' is distinct from 'invalid_input'
     or public.save_compliance_settings(jsonb_build_object('start_on', '2016-01-01'))->>'error' is distinct from 'invalid_input'
     or public.save_compliance_settings(jsonb_build_object('start_on', '2026-01-01', 'email_reminders', 'x'))->>'error'
          is distinct from 'invalid_input' then
    raise exception 'seg-1/seg-7: se aceptó una fecha futura, anterior a 2018 o un sí/no inválido';
  end if;
  v_r := public.save_compliance_settings(jsonb_build_object('start_on', '2026-01-01'));
  if v_r->>'ok' is distinct from 'true' then raise exception 'ajustes: %', v_r; end if;

  -- fechas-4 y fechas-7: alguien que entró antes del inicio pero cuyo aviso
  -- vence después; con la fecha del IESS en la ficha, nace hecho.
  v_e := pg_temp.mk_emp('R9Ficha', '9900000901', date '1990-01-01', date '2025-12-28', 600);
  update public.employee_payroll set iess_affiliated_on = date '2025-12-29' where employee_id = v_e;
  perform public.compliance_employee_sync(v_e);
  if (select status from public.compliance_obligations where employee_id = v_e and kind = 'iess_entry') is distinct from 'done'
     or not exists (select 1 from public.compliance_obligations where employee_id = v_e and kind = 'mdt_worker_registration'
                                                                    and status = 'pending') then
    raise exception 'fechas-4/7: el aviso que vence después del inicio no salió o no tomó la fecha de la ficha';
  end if;
  -- Corregir el ingreso mueve lo hecho, no lo duplica.
  update public.employees set hired_on = date '2025-12-27' where id = v_e;
  if (select count(*) from public.compliance_obligations where employee_id = v_e and kind = 'iess_entry') <> 1 then
    raise exception 'fechas-7: corregir el ingreso duplicó el aviso de entrada';
  end if;
  -- El pedido de décimos de quien ingresa (fechas-8).
  if not exists (select 1 from public.compliance_obligations where employee_id = v_e and kind = 'decimos_request_hire') then
    raise exception 'fechas-8: no nació el pedido de décimos de quien ingresa';
  end if;

  -- fechas-2: el reingreso conserva lo que se debe de la salida anterior.
  v_e := pg_temp.mk_emp('R9Reingreso', '9900000902', date '1990-01-01', date '2026-09-01', 600);
  v_r := public.save_termination(jsonb_build_object('employee_id', v_e, 'terminated_on', '2026-10-08', 'cause', 'mutual_agreement'));
  v_t := (v_r->>'id')::uuid;
  set local session_replication_role = replica;
  update public.employee_terminations set status = 'paid', paid_on = date '2026-10-09' where id = v_t;
  set local session_replication_role = origin;
  perform public.compliance_employee_sync(v_e);
  update public.employees set status = 'active', hired_on = date '2026-10-12', terminated_on = null where id = v_e;
  if not exists (select 1 from public.compliance_obligations where employee_id = v_e and kind = 'iess_exit'
                                                              and period_start = date '2026-10-08')
     or not exists (select 1 from public.compliance_obligations where employee_id = v_e and kind = 'mdt_finiquito'
                                                                 and period_start = date '2026-10-08') then
    raise exception 'fechas-2: el reingreso borró el aviso de salida o el acta de la salida anterior';
  end if;

  -- fechas-9: el aviso de cambio de sueldo se cuenta desde que rige; uno
  -- que rige desde el ingreso lo lleva el aviso de entrada (revisión de
  -- G14b, hist-3).
  update public.employee_payroll set base_salary = 700, salary_since = date '2026-10-01' where employee_id = v_e;
  if exists (select 1 from public.compliance_obligations where employee_id = v_e and kind = 'iess_salary_change') then
    raise exception 'hist-3: un sueldo que rige desde el ingreso creó un aviso de cambio de sueldo';
  end if;
  update public.employee_payroll set base_salary = 750, salary_since = date '2026-10-13' where employee_id = v_e;
  if (select period_start from public.compliance_obligations
       where employee_id = v_e and kind = 'iess_salary_change') is distinct from date '2026-10-13' then
    raise exception 'fechas-9: el aviso de cambio de sueldo no se contó desde que rige';
  end if;

  -- fechas-10: un evento cancelado con un comprobante queda «no aplica».
  v_e := pg_temp.mk_emp('R9Cancelada', '9900000903', date '1990-01-01', date '2026-09-01', 600);
  v_r := public.save_termination(jsonb_build_object('employee_id', v_e, 'terminated_on', '2026-10-08', 'cause', 'resignation'));
  v_t := (v_r->>'id')::uuid;
  v_o := (select id from public.compliance_obligations where employee_id = v_e and kind = 'iess_exit');
  insert into public.compliance_receipts (obligation_id, file_path, file_name, mime, size_bytes, status, deleted_at)
  values (v_o, 'ci/' || v_o || '/x.pdf', 'x.pdf', 'application/pdf', 10, 'deleted', now());
  v_r := public.cancel_termination(jsonb_build_object('termination_id', v_t, 'reason', 'registrada por error'));
  if (select status from public.compliance_obligations where id = v_o) is distinct from 'not_applicable' then
    raise exception 'fechas-10: la obligación de una salida cancelada con comprobante quedó pendiente';
  end if;

  -- fechas-11 y decl-5: la fecha de «hecho» según el tipo; lo que tiene
  -- declaración pide contabilidad y nota.
  v_d := public.compliance_dates('sri_rdep', v_entity, null, date '2026-01-01');
  perform public.compliance_upsert('sri_rdep', v_entity, null, null, v_d);
  v_o := (select id from public.compliance_obligations where kind = 'sri_rdep' and period_start = date '2026-01-01'
                                                         and legal_entity_id = v_entity);
  insert into public.compliance_receipts (obligation_id, file_path, file_name, mime, size_bytes, status)
  values (v_o, 'ci/' || v_o || '/rdep.pdf', 'rdep.pdf', 'application/pdf', 10, 'clean') returning id into v_x;
  -- (Con G14b el anexo tiene declaración: por fuera, contabilidad con nota.)
  if public.compliance_mark_done(jsonb_build_object('id', v_o, 'done_on', '2026-05-01', 'receipt_id', v_x,
                                                    'note', 'presentado por fuera del sistema'))->>'error'
       is distinct from 'invalid_input' then
    raise exception 'fechas-11: se marcó hecho el RDEP antes de que termine el ejercicio';
  end if;
  v_o := (select id from public.compliance_obligations
           where kind = 'iess_contributions' and legal_entity_id = v_entity and status = 'pending' order by due_on limit 1);
  if v_o is not null
     and public.compliance_mark_done(jsonb_build_object('id', v_o))->>'error' is distinct from 'invalid_state' then
    raise exception 'decl-5: la planilla del IESS se marcó hecha sin su declaración ni nota';
  end if;

  -- decl-13: nada de G14a se vacía con TRUNCATE.
  begin
    truncate public.compliance_filings cascade;
    raise exception 'decl-13: TRUNCATE vació las declaraciones';
  exception when check_violation or raise_exception or insufficient_privilege then
    if sqlerrm like 'decl-13%' then raise; end if;
  end;

  -- seg-3: el aviso llega a quien tiene la nómina por la sucursal (la única).
  v_x := pg_temp.mk_member((select id from public.roles where system_key = 'accounting' limit 1), v_main, null,
                           '17' || '10034080', true);
  update auth.users set email = 'r9-contabilidad-' || v_x || '@ci.test' where id = v_x;
  if not exists (select 1 from jsonb_array_elements_text(public.compliance_reminder_recipients()) r
                  where r = 'r9-contabilidad-' || v_x || '@ci.test')
     and (select count(*) from public.branches where tenant_id = public.current_tenant_id()) = 1 then
    raise exception 'seg-3: quien tiene la nómina por la sucursal no recibe los avisos';
  end if;
  -- Con todos en mensual no hay pago aparte del décimo tercero.
  update public.employee_payroll set d13_mode = 'monthly' where employee_id in
    (select e.id from public.employees e join public.branches b on b.id = e.branch_id where b.legal_entity_id = v_entity);
  delete from public.compliance_obligations where kind = 'd13_payment' and status = 'pending';
  perform public.compliance_sync(date '2026-12-01', date '2026-12-31');
  if exists (select 1 from public.compliance_obligations where kind = 'd13_payment' and due_on = date '2026-12-24') then
    raise exception 'el calendario pidió pagar el décimo tercero aparte aunque todos lo cobran mensual';
  end if;
  raise notice 'G14a revisión (9b): OK';
end $$;
rollback;

-- 9c) El crítico de la revisión de G14a: quién tuvo personal con la
--     historia de sucursales y los roles, no con la ficha de hoy (critic-1),
--     el régimen por ejercicio y su corrección (critic-2), lo retirado que
--     revive (critic-3), las novedades del IESS (critic-4), pagar o
--     consignar la liquidación (critic-5), el calendario sin los datos del
--     evento (critic-6), el régimen de cada ejercicio en el resumen
--     (critic-7) y las fechas que no tenían prueba (critic-8).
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
  v_a      uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_main   uuid := (select id from public.branches where is_default limit 1);
  v_admin  uuid := pg_temp.mk_admin();
  v_a2     uuid;
  v_ab     uuid;
  v_b      uuid;
  v_bb     uuid;
  v_c      uuid;
  v_cb     uuid;
  v_e      uuid;
  v_e2     uuid;
  v_t      uuid;
  v_o      uuid;
  v_run    uuid;
  v_slip   uuid;
  v_r      jsonb;
  v_d      jsonb;
  v_year   int := extract(year from (now() at time zone 'America/Guayaquil'))::int;
  v_ficha  jsonb := jsonb_build_object('first_names', 'CI', 'id_type', 'pasaporte', 'birth_date', '1990-01-01',
                                       'base_salary', 600);
begin
  update public.module_switches set enabled = true where key in ('module_rrhh', 'module_declaraciones');
  delete from public.sri_issuer_settings where legal_entity_id = v_a;
  update public.legal_entities set ruc = '9900000010001', regime = 'general', keeps_books = true,
         domicile_region = 'sierra', domicile_canton = 'quito' where id = v_a;
  update public.branches set labor_region = 'sierra', holiday_canton = 'quito' where legal_entity_id = v_a;
  delete from public.legal_entity_tax_history;
  delete from public.employee_branch_history;
  update public.compliance_obligations set receipt_id = null;
  delete from public.compliance_receipts;
  delete from public.compliance_obligations;
  perform pg_temp.as_user(v_admin);
  v_r := public.save_compliance_settings(jsonb_build_object('start_on', '2026-01-01', 'confirm', true));
  if v_r->>'ok' is distinct from 'true' then raise exception 'ajustes: %', v_r; end if;

  -- critic-1: la única persona del RUC A pasa a una sucursal del RUC B desde
  -- el 1 de octubre. Lo de A hasta septiembre se queda; B no recibe enero;
  -- el traslado es salida en A y entrada en B. (Dos RUC de la prueba: en el
  -- de la matriz puede haber fichas de otras pruebas.)
  insert into public.legal_entities (legal_name, ruc, keeps_books, regime)
  values ('CI 9c A', '9900000040001', true, 'general') returning id into v_a2;
  insert into public.branches (legal_entity_id, name, address, city)
  values (v_a2, 'CI 9c A', 'Calle 8', 'Quito') returning id into v_ab;
  insert into public.legal_entities (legal_name, ruc, keeps_books, regime)
  values ('CI 9c B', '9900000020001', true, 'general') returning id into v_b;
  insert into public.branches (legal_entity_id, name, address, city)
  values (v_b, 'CI 9c B', 'Calle 9', 'Quito') returning id into v_bb;
  v_r := public.save_employee(v_ficha || jsonb_build_object('branch_id', v_ab, 'last_names', 'Traslado',
           'id_number', 'C9C0001', 'hired_on', '2026-01-05'));
  v_e := (v_r->>'id')::uuid;
  if v_e is null then raise exception 'critic-1: no se creó la ficha: %', v_r; end if;
  perform public.compliance_sync(date '2026-01-01', date '2026-12-31');
  if not exists (select 1 from public.compliance_obligations where legal_entity_id = v_a2 and kind = 'iess_contributions'
                                                              and period_start = date '2026-09-01') then
    raise exception 'critic-1: el RUC A no tiene la planilla de septiembre antes del traslado';
  end if;
  -- La fecha del cambio va desde el ingreso y hasta hoy.
  if public.save_employee(v_ficha || jsonb_build_object('id', v_e, 'branch_id', v_bb, 'branch_since', '2025-12-01',
       'last_names', 'Traslado', 'id_number', 'C9C0001', 'hired_on', '2026-01-05'))->>'error' is distinct from 'invalid_input'
     or public.save_employee(v_ficha || jsonb_build_object('id', v_e, 'branch_id', v_bb, 'branch_since', 'ayer',
       'last_names', 'Traslado', 'id_number', 'C9C0001', 'hired_on', '2026-01-05'))->>'error' is distinct from 'invalid_input' then
    raise exception 'critic-1: se aceptó un traslado antes del ingreso o con una fecha inválida';
  end if;
  v_r := public.save_employee(v_ficha || jsonb_build_object('id', v_e, 'branch_id', v_bb, 'branch_since', '2026-10-01',
           'last_names', 'Traslado', 'id_number', 'C9C0001', 'hired_on', '2026-01-05'));
  if v_r->>'ok' is distinct from 'true' then raise exception 'critic-1: el traslado no se guardó: %', v_r; end if;
  perform public.compliance_sync(date '2026-01-01', date '2026-12-31');
  if not exists (select 1 from public.compliance_obligations where legal_entity_id = v_a2 and kind = 'iess_contributions'
                                                              and period_start = date '2026-09-01' and status = 'pending')
     or not exists (select 1 from public.compliance_obligations where legal_entity_id = v_a2 and kind = 'sri_withholding'
                                                                 and period_start = date '2026-09-01' and status = 'pending') then
    raise exception 'critic-1: el traslado borró la planilla o el 103 de septiembre del RUC A';
  end if;
  if exists (select 1 from public.compliance_obligations where legal_entity_id = v_a2 and kind = 'iess_contributions'
                                                          and period_start = date '2026-10-01' and status = 'pending') then
    raise exception 'critic-1: el RUC A tiene planilla de octubre sin personal';
  end if;
  if exists (select 1 from public.compliance_obligations where legal_entity_id = v_b and kind = 'iess_contributions'
                                                          and period_start = date '2026-01-01')
     or not exists (select 1 from public.compliance_obligations where legal_entity_id = v_b and kind = 'iess_contributions'
                                                                 and period_start = date '2026-10-01') then
    raise exception 'critic-1: el RUC B recibió la planilla de enero o le falta la de octubre';
  end if;
  if not exists (select 1 from public.compliance_obligations where employee_id = v_e and legal_entity_id = v_a2
                                                              and kind = 'iess_exit' and period_start = date '2026-09-30')
     or not exists (select 1 from public.compliance_obligations where employee_id = v_e and legal_entity_id = v_b
                                                                 and kind = 'iess_entry' and period_start = date '2026-10-01')
     or not exists (select 1 from public.compliance_obligations where employee_id = v_e and legal_entity_id = v_b
                                                                 and kind = 'mdt_worker_registration'
                                                                 and period_start = date '2026-10-01') then
    raise exception 'critic-1: el traslado no es salida en el RUC A y entrada en el RUC B';
  end if;
  if (select legal_entity_id from public.compliance_obligations
       where employee_id = v_e and kind = 'iess_entry' and period_start = date '2026-01-05') is distinct from v_a2 then
    raise exception 'critic-1: el aviso de entrada del ingreso se fue al RUC de hoy';
  end if;
  -- La hoja de datos del aviso de salida es la de la sucursal de ese día.
  v_r := public.compliance_data_sheet(jsonb_build_object('id',
           (select id from public.compliance_obligations where employee_id = v_e and kind = 'iess_exit')));
  if v_r->'sheet'->'employer'->>'ruc' is distinct from '9900000040001'
     or v_r->'sheet'->>'branch' is distinct from 'CI 9c A' then
    raise exception 'critic-1: la hoja de datos de la salida no es la del RUC y la sucursal de ese día: %', v_r;
  end if;
  -- Un segundo cambio no va antes del último.
  if public.save_employee(v_ficha || jsonb_build_object('id', v_e, 'branch_id', v_ab, 'branch_since', '2026-09-15',
       'last_names', 'Traslado', 'id_number', 'C9C0001', 'hired_on', '2026-01-05'))->>'error' is distinct from 'invalid_input' then
    raise exception 'critic-1: se aceptó un cambio de sucursal anterior al último';
  end if;
  -- Con la fecha de ingreso es una corrección: ni salida ni entrada nuevas, y
  -- el aviso de entrada pasa al RUC correcto.
  v_r := public.save_employee(v_ficha || jsonb_build_object('branch_id', v_ab, 'last_names', 'Correccion',
           'id_number', 'C9C0002', 'hired_on', '2026-02-02'));
  v_e2 := (v_r->>'id')::uuid;
  v_r := public.save_employee(v_ficha || jsonb_build_object('id', v_e2, 'branch_id', v_bb, 'branch_since', '2026-02-02',
           'last_names', 'Correccion', 'id_number', 'C9C0002', 'hired_on', '2026-02-02'));
  if v_r->>'ok' is distinct from 'true'
     or exists (select 1 from public.compliance_obligations where employee_id = v_e2 and kind = 'iess_exit')
     or (select string_agg(legal_entity_id::text, ',') from public.compliance_obligations
          where employee_id = v_e2 and kind = 'iess_entry') is distinct from v_b::text then
    raise exception 'critic-1: corregir la sucursal desde el ingreso dejó una salida o el aviso en el RUC de antes: %', v_r;
  end if;
  -- Una sucursal que cambia de región: quien trabajó ahí estuvo hasta ayer en
  -- la anterior (el décimo cuarto de la Sierra no desaparece).
  update public.branches set labor_region = 'costa' where id = v_bb;
  if not public.entity_has_staff(v_b, date '2026-08-01', date '2027-07-31', 'sierra')
     or not public.entity_has_staff(v_b, date '2026-08-01', date '2999-12-31', 'costa') then
    raise exception 'critic-1: la región de antes de la sucursal se perdió o la nueva no rige';
  end if;
  update public.branches set labor_region = 'sierra' where id = v_bb;

  -- critic-1, reingreso: sale el 31 de marzo y vuelve el 1 de septiembre; lo
  -- de febrero se queda (un RUC C solo con esa persona).
  insert into public.legal_entities (legal_name, ruc, keeps_books, regime)
  values ('CI 9c C', '9900000030001', false, null) returning id into v_c;
  insert into public.branches (legal_entity_id, name, address, city)
  values (v_c, 'CI 9c C', 'Calle 10', 'Quito') returning id into v_cb;
  v_r := public.save_employee(v_ficha || jsonb_build_object('branch_id', v_cb, 'last_names', 'Reingreso',
           'id_number', 'C9C0003', 'hired_on', '2026-01-05'));
  v_e := (v_r->>'id')::uuid;
  v_r := public.save_termination(jsonb_build_object('employee_id', v_e, 'terminated_on', '2026-03-31',
                                                    'cause', 'mutual_agreement'));
  v_t := (v_r->>'id')::uuid;
  set local session_replication_role = replica;
  update public.employee_terminations set status = 'paid', paid_on = date '2026-04-10' where id = v_t;
  set local session_replication_role = origin;
  v_r := public.rehire_employee(jsonb_build_object('employee_id', v_e, 'hired_on', '2026-09-01'));
  if v_r->>'ok' is distinct from 'true' then raise exception 'critic-1: reingreso: %', v_r; end if;
  perform public.compliance_sync(date '2026-01-01', date '2026-12-31');
  if not exists (select 1 from public.compliance_obligations where legal_entity_id = v_c and kind = 'iess_contributions'
                                                              and period_start = date '2026-02-01')
     or exists (select 1 from public.compliance_obligations where legal_entity_id = v_c and kind = 'iess_contributions'
                                                          and period_start = date '2026-05-01') then
    raise exception 'critic-1: el reingreso borró lo de febrero o creó lo de mayo (sin personal)';
  end if;

  -- critic-5: pagar o consignar la liquidación vence a los 30 días de la
  -- salida (8 de octubre → 7 de noviembre) y queda hecho al pagarla.
  v_e := pg_temp.mk_emp('C9Consigna', '9900000955', date '1990-01-01', date '2026-09-01', 600);
  v_r := public.save_termination(jsonb_build_object('employee_id', v_e, 'terminated_on', '2026-10-08',
                                                    'cause', 'mutual_agreement'));
  v_t := (v_r->>'id')::uuid;
  v_o := (select id from public.compliance_obligations where employee_id = v_e and kind = 'liquidation_payment');
  if v_o is null or (select due_on from public.compliance_obligations where id = v_o) <> date '2026-11-07'
     or (select status from public.compliance_obligations where id = v_o) <> 'pending' then
    raise exception 'critic-5: pagar o consignar la liquidación no nació con su fecha';
  end if;
  set local session_replication_role = replica;
  update public.employee_terminations set status = 'approved' where id = v_t;
  set local session_replication_role = origin;
  update public.employee_terminations set status = 'paid', paid_on = date '2026-10-20' where id = v_t;
  if (select status || ':' || done_on from public.compliance_obligations where id = v_o) is distinct from 'done:2026-10-20' then
    raise exception 'critic-5: pagar la liquidación no la marcó hecha';
  end if;

  -- critic-3: una salida cancelada (con una subida a medias) y registrada de
  -- nuevo vuelve a pedir el aviso al IESS; lo que marca una persona, no.
  v_e := pg_temp.mk_emp('C9Revive', '9900000953', date '1990-01-01', date '2026-09-01', 600);
  v_r := public.save_termination(jsonb_build_object('employee_id', v_e, 'terminated_on', '2026-10-08', 'cause', 'resignation'));
  v_t := (v_r->>'id')::uuid;
  v_o := (select id from public.compliance_obligations where employee_id = v_e and kind = 'iess_exit');
  insert into public.compliance_receipts (obligation_id, file_path, file_name, mime, status)
  values (v_o, 'ci/' || v_o || '/subiendo.pdf', 'subiendo.pdf', 'application/pdf', 'uploading');
  v_r := public.cancel_termination(jsonb_build_object('termination_id', v_t, 'reason', 'registrada por error'));
  if (select status || ':' || auto_retired from public.compliance_obligations where id = v_o)
       is distinct from 'not_applicable:true' then
    raise exception 'critic-3: la salida cancelada no dejó el aviso como retiro del sistema';
  end if;
  v_r := public.save_termination(jsonb_build_object('employee_id', v_e, 'terminated_on', '2026-10-08', 'cause', 'resignation'));
  if (select status || ':' || auto_retired from public.compliance_obligations where id = v_o)
       is distinct from 'pending:false' then
    raise exception 'critic-3: la salida registrada de nuevo no revivió el aviso al IESS';
  end if;
  v_r := public.compliance_set_status(jsonb_build_object('id', v_o, 'action', 'not_applicable',
                                                         'reason', 'lo registró el contador por fuera'));
  perform public.compliance_employee_sync(v_e);
  if (select status from public.compliance_obligations where id = v_o) is distinct from 'not_applicable' then
    raise exception 'critic-3: lo que una persona marcó «no aplica» revivió solo';
  end if;

  -- seg-1: mover la fecha de inicio no borra un aviso de cambio de sueldo
  -- (solo nace con el cambio); al volverla atrás, revive con el calendario.
  v_e := pg_temp.mk_emp('C9Sueldo', '9900000957', date '1990-01-01', date '2026-01-05', 600);
  update public.employee_payroll set base_salary = 650, salary_since = date '2026-03-02' where employee_id = v_e;
  v_o := (select id from public.compliance_obligations where employee_id = v_e and kind = 'iess_salary_change');
  if v_o is null then raise exception 'seg-1: el cambio de sueldo no creó su aviso'; end if;
  v_r := public.save_compliance_settings(jsonb_build_object('start_on', '2026-06-01', 'confirm', true));
  if (select status || ':' || auto_retired from public.compliance_obligations where id = v_o)
       is distinct from 'not_applicable:true' then
    raise exception 'seg-1: mover la fecha de inicio borró el aviso de cambio de sueldo: %', v_r;
  end if;
  v_r := public.save_compliance_settings(jsonb_build_object('start_on', '2026-01-01', 'confirm', true));
  perform public.compliance_sync(date '2026-01-01', date '2026-12-31');
  if (select status from public.compliance_obligations where id = v_o) is distinct from 'pending' then
    raise exception 'seg-1: al volver la fecha de inicio, el aviso de cambio de sueldo no revivió';
  end if;

  -- critic-4: la planilla avisa las novedades del mes (horas, recargos o
  -- bonos, y días sin sueldo).
  v_e := pg_temp.mk_emp('C9Novedad', '9900000954', date '1990-01-01', date '2026-01-05', 482);
  insert into public.employee_leaves (employee_id, kind, starts_on, ends_on, paid_by)
  values (v_e, 'licencia_sin_sueldo', date '2026-08-10', date '2026-08-11', 'sin_pago');
  set local session_replication_role = replica;
  insert into public.payroll_runs (period, status) values (date '2026-08-01', 'closed') returning id into v_run;
  insert into public.payroll_slips (run_id, employee_id, branch_id, snapshot, paid_days, gross, taxable, income_tax,
    income_total, deduction_total, net, employer_cost)
  values (v_run, v_e, v_main, jsonb_build_object('legal_entity_id', v_a, 'labor_scope', 'EC-sierra', 'base_salary', 482),
          28, 522.17, 522.17, 0, 522.17, 49.35, 472.82, 522.17)
  returning id into v_slip;
  insert into public.payroll_lines (slip_id, position, concept, side, amount, formula) values
    (v_slip, 1, 'salary', 'income', 449.87, 'CI 9c'),
    (v_slip, 2, 'supplementary', 'income', 72.30, 'CI 9c'),
    (v_slip, 3, 'iess_personal', 'deduction', 49.35, 'CI 9c');
  set local session_replication_role = origin;
  v_d := public.compliance_iess_dataset(v_a, date '2026-08-01');
  if not exists (select 1 from jsonb_array_elements_text(v_d->'warnings') w
                  where w like 'Novedad del IESS de CI C9Novedad: 72.30 pagados además del sueldo%y 2 días sin sueldo%') then
    raise exception 'critic-4: la planilla no avisó la novedad del mes: %', v_d->'warnings';
  end if;

  -- critic-6: el calendario no manda el sueldo ni la causa de cada aviso.
  if exists (select 1 from public.compliance_obligations o
              where o.tenant_id = public.current_tenant_id() and public.compliance_obligation_json(o.id) ? 'event') then
    raise exception 'critic-6: el calendario manda los datos del evento';
  end if;

  -- critic-7: el resumen trae el régimen de cada ejercicio y su historia.
  v_r := public.compliance_overview();
  if not exists (select 1 from jsonb_array_elements(v_r->'entities') x
                  where x->>'id' = v_a::text and (x->'tax_years') ? v_year::text
                    and jsonb_typeof(x->'tax_history') = 'array') then
    raise exception 'critic-7: el resumen no trae el régimen por ejercicio';
  end if;

  -- critic-8: las fechas que no tenían prueba (dígito 1; el 6 en el registro).
  v_d := public.compliance_dates('payroll_payment', v_a, null, date '2026-10-01');
  if v_d->>'due_on' <> '2026-10-31' then raise exception 'critic-8: pago de sueldos de octubre: %', v_d; end if;
  v_d := public.compliance_dates('decimos_request', v_a, null, date '2026-01-01');
  if v_d->>'due_on' <> '2026-01-15' then raise exception 'critic-8: pedido de décimos: %', v_d; end if;
  -- El 31 de enero de 2026 es sábado y vuelve al viernes 30 (regla del SRI).
  v_d := public.compliance_dates('sri_107', v_a, null, date '2025-01-01');
  if v_d->>'due_on' <> '2026-01-30' or v_d->>'period_end' <> '2025-12-31' then
    raise exception 'critic-8: formulario 107 del ejercicio 2025: %', v_d;
  end if;
  v_d := public.compliance_dates('sri_gp_collection', v_a, null, date '2026-01-01');
  if v_d->>'nominal_due_on' <> '2026-02-28' then raise exception 'critic-8: proyección de gastos personales: %', v_d; end if;
  v_d := public.compliance_dates('profit_sharing_payment', v_a, null, date '2025-01-01');
  if v_d->>'due_on' <> '2026-04-15' then raise exception 'critic-8: pago de utilidades del ejercicio 2025: %', v_d; end if;
  v_d := public.compliance_dates('mdt_profit_sharing_registration', v_a, null, date '2025-01-01');
  if v_d->>'opens_on' <> '2026-04-20' or v_d->>'due_on' <> '2026-05-20' then
    raise exception 'critic-8: registro de utilidades con el dígito 1: %', v_d;
  end if;
  update public.legal_entities set ruc = '9900000060001' where id = v_a;
  v_d := public.compliance_dates('mdt_profit_sharing_registration', v_a, null, date '2025-01-01');
  if v_d->>'opens_on' <> '2026-05-21' or v_d->>'due_on' <> '2026-06-21' then
    raise exception 'critic-8: registro de utilidades con el dígito 6: %', v_d;
  end if;
  update public.legal_entities set ruc = '9900000010001' where id = v_a;
  -- Las utilidades nacen solo si ese ejercicio llevaba contabilidad.
  perform pg_temp.mk_emp('C9Utilidades', '9900000956', date '1990-01-01', date '2024-06-03', 600);
  insert into public.legal_entity_tax_history (legal_entity_id, valid_until, regime, keeps_books)
  values (v_a, date '2025-12-31', 'general', false);
  delete from public.compliance_obligations
   where legal_entity_id = v_a and kind in ('profit_sharing_payment', 'mdt_profit_sharing_registration');
  perform public.compliance_sync(date '2026-01-01', date '2026-12-31');
  if exists (select 1 from public.compliance_obligations where legal_entity_id = v_a and period_start = date '2025-01-01'
                                                          and kind in ('profit_sharing_payment', 'mdt_profit_sharing_registration')) then
    raise exception 'critic-8: nacieron las utilidades de un ejercicio sin contabilidad';
  end if;
  delete from public.legal_entity_tax_history where legal_entity_id = v_a;
  perform public.compliance_sync(date '2026-01-01', date '2026-12-31');
  if not exists (select 1 from public.compliance_obligations where legal_entity_id = v_a and period_start = date '2025-01-01'
                                                              and kind = 'profit_sharing_payment') then
    raise exception 'critic-8: no nacieron las utilidades de un ejercicio con contabilidad';
  end if;

  -- critic-2: la primera configuración no deja historia; un cambio, desde el
  -- ejercicio de hoy; «siempre fue así», tampoco; uno futuro, no. Desde 2.5
  -- cambiar el régimen pide además un motivo (y la reautenticación fuerte,
  -- que trae pg_temp.as_user): todas estas llamadas lo llevan.
  v_r := public.save_legal_entity(jsonb_build_object('reason', 'prueba de la CI', 'id', v_c, 'legal_name', 'CI 9c C', 'ruc', '9900000030001',
           'keeps_books', true, 'regime', 'general'));
  if v_r->>'ok' is distinct from 'true' or exists (select 1 from public.legal_entity_tax_history where legal_entity_id = v_c)
     or not public.entity_keeps_books(v_c, 2024) then
    raise exception 'critic-2: la primera configuración dejó historia o no vale para los ejercicios de antes: %', v_r;
  end if;
  if public.save_legal_entity(jsonb_build_object('reason', 'prueba de la CI', 'id', v_c, 'legal_name', 'CI 9c C', 'ruc', '9900000030001',
       'keeps_books', false, 'regime', 'general', 'tax_since', (v_year + 1)::text))->>'error' is distinct from 'invalid_input' then
    raise exception 'critic-2: se anotó un cambio para un ejercicio futuro';
  end if;
  v_r := public.save_legal_entity(jsonb_build_object('reason', 'prueba de la CI', 'id', v_c, 'legal_name', 'CI 9c C', 'ruc', '9900000030001',
           'keeps_books', false, 'regime', 'general'));
  if v_r->>'ok' is distinct from 'true' or public.entity_keeps_books(v_c, v_year - 1) is not true
     or public.entity_keeps_books(v_c, v_year) is not false then
    raise exception 'critic-2: el cambio no rige desde el ejercicio de hoy: %', v_r;
  end if;
  v_r := public.save_legal_entity(jsonb_build_object('reason', 'prueba de la CI', 'id', v_c, 'legal_name', 'CI 9c C', 'ruc', '9900000030001',
           'keeps_books', false, 'regime', 'rimpe_emprendedor', 'tax_since', 'always', 'confirm', true));
  if v_r->>'ok' is distinct from 'true'
     or (select count(*) from public.legal_entity_tax_history where legal_entity_id = v_c) <> 1
     or (public.legal_entity_tax_profile(v_c, make_date(v_year - 1, 6, 1))->>'regime') <> 'general' then
    raise exception 'critic-2: «siempre fue así» dejó historia o pisó la de antes: %', v_r;
  end if;
  -- El dueño corrige la historia, con motivo y en la bitácora.
  if public.save_entity_tax_history(jsonb_build_object('legal_entity_id', v_c, 'until_year', v_year, 'regime', 'general',
       'keeps_books', true, 'reason', 'prueba de la CI'))->>'error' is distinct from 'invalid_input'
     or public.save_entity_tax_history(jsonb_build_object('legal_entity_id', v_c, 'until_year', 2023, 'regime', 'general',
       'keeps_books', true, 'reason', 'x'))->>'error' is distinct from 'invalid_input' then
    raise exception 'critic-2: la historia aceptó el ejercicio en curso o un motivo vacío';
  end if;
  v_r := public.save_entity_tax_history(jsonb_build_object('legal_entity_id', v_c, 'until_year', 2023,
           'regime', 'rimpe_popular', 'keeps_books', false, 'reason', 'el SRI lo notificó así'));
  if v_r->>'ok' is distinct from 'true'
     or (public.legal_entity_tax_profile(v_c, date '2023-06-01')->>'regime') <> 'rimpe_popular'
     or (public.legal_entity_tax_profile(v_c, date '2024-06-01')->>'regime') <> 'general'
     or not exists (select 1 from public.audit_log where action = 'branch.tax_history_saved' and target_id = v_c::text) then
    raise exception 'critic-2: la corrección de la historia no rige o no quedó en la bitácora: %', v_r;
  end if;
  if public.save_entity_tax_history(jsonb_build_object('legal_entity_id', v_c, 'until_year', 2023, 'delete', true,
       'reason', 'era un error de la CI'))->>'ok' is distinct from 'true'
     or public.save_entity_tax_history(jsonb_build_object('legal_entity_id', v_c, 'until_year', 2023, 'delete', true,
       'reason', 'era un error de la CI'))->>'error' is distinct from 'not_found' then
    raise exception 'critic-2: quitar un tramo de la historia no funcionó';
  end if;
  perform pg_temp.as_user(gen_random_uuid());
  if public.save_entity_tax_history(jsonb_build_object('legal_entity_id', v_c, 'until_year', 2023, 'regime', 'general',
       'keeps_books', true, 'reason', 'sin ser el dueño'))->>'error' is distinct from 'forbidden' then
    raise exception 'critic-2: alguien que no es el dueño corrigió la historia del régimen';
  end if;
  perform pg_temp.as_user(v_admin);
  -- Pasar el RUC A al RIMPE con 103 mensuales pendientes pide confirmar.
  v_r := public.save_legal_entity(jsonb_build_object('reason', 'prueba de la CI', 'id', v_a, 'keeps_books', true, 'regime', 'rimpe_emprendedor',
           'tax_since', '2026'));
  if v_r->>'error' is distinct from 'needs_confirmation' then
    raise exception 'critic-2: el paso al RIMPE no pidió confirmar: %', v_r;
  end if;
  v_r := public.save_legal_entity(jsonb_build_object('reason', 'prueba de la CI', 'id', v_a, 'keeps_books', true, 'regime', 'rimpe_emprendedor',
           'tax_since', '2026', 'confirm', true));
  if v_r->>'ok' is distinct from 'true'
     or (public.legal_entity_tax_profile(v_a, date '2025-06-01')->>'regime') <> 'general' then
    raise exception 'critic-2: con la confirmación no rigió desde 2026: %', v_r;
  end if;
  raise notice 'G14a crítico (9c): OK';
end $$;
rollback;

-- 9d) La revisión adversarial de G14b, la historia: el traslado a otro RUC
--     rige el día 1 (hist-1), la fecha de un traslado se corrige (hist-9),
--     un ingreso futuro corrige su sucursal (hist-13), un traslado con
--     fecha anterior a un cambio de la sucursal no se acepta (hist-14), un
--     reingreso no cae dentro del contrato anterior (hist-15), el régimen
--     no se cambia con un 103 hecho (hist-4), las utilidades cuentan para la
--     primera configuración (hist-6), la sucursal que pasa a otro RUC mueve
--     los avisos (hist-2), el aviso de sueldo se pone al día (hist-3) y el
--     panel ofrece las regiones de antes (hist-12).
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
  v_a      uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_admin  uuid := pg_temp.mk_admin();
  v_a2     uuid;
  v_ab     uuid;
  v_ab2    uuid;
  v_xb     uuid;
  v_b      uuid;
  v_bb     uuid;
  v_e      uuid;
  v_e2     uuid;
  v_e3     uuid;
  v_e4     uuid;
  v_r      jsonb;
  v_today  date := (now() at time zone 'America/Guayaquil')::date;
  v_ficha  jsonb := jsonb_build_object('first_names', 'CI', 'id_type', 'pasaporte', 'birth_date', '1990-01-01',
                                       'base_salary', 600);
begin
  update public.module_switches set enabled = true where key in ('module_rrhh', 'module_declaraciones');
  update public.legal_entities set ruc = '9900000010001', regime = 'general', keeps_books = true where id = v_a;
  delete from public.legal_entity_tax_history;
  delete from public.employee_branch_history;
  update public.compliance_obligations set receipt_id = null;
  delete from public.compliance_receipts;
  delete from public.compliance_obligations;
  perform pg_temp.as_user(v_admin);
  v_r := public.save_compliance_settings(jsonb_build_object('start_on', '2026-01-01', 'confirm', true));
  insert into public.legal_entities (legal_name, ruc, keeps_books, regime)
  values ('CI 9d A', '9900000060001', true, 'general') returning id into v_a2;
  insert into public.branches (legal_entity_id, name, address, city) values (v_a2, 'CI 9d A', 'Calle 13', 'Quito')
  returning id into v_ab;
  insert into public.branches (legal_entity_id, name, address, city) values (v_a2, 'CI 9d A2', 'Calle 14', 'Quito')
  returning id into v_ab2;
  insert into public.branches (legal_entity_id, name, address, city) values (v_a2, 'CI 9d X', 'Calle 15', 'Quito')
  returning id into v_xb;
  insert into public.legal_entities (legal_name, ruc, keeps_books, regime)
  values ('CI 9d B', '9900000070001', true, 'general') returning id into v_b;
  insert into public.branches (legal_entity_id, name, address, city) values (v_b, 'CI 9d B', 'Calle 16', 'Quito')
  returning id into v_bb;

  -- hist-1: a otro RUC, desde el día 1 de un mes.
  v_r := public.save_employee(v_ficha || jsonb_build_object('branch_id', v_ab, 'last_names', 'Hist1',
           'id_number', 'H9D0001', 'hired_on', '2026-01-05'));
  v_e := (v_r->>'id')::uuid;
  if public.save_employee(v_ficha || jsonb_build_object('id', v_e, 'branch_id', v_bb, 'branch_since', '2026-03-15',
       'last_names', 'Hist1', 'id_number', 'H9D0001', 'hired_on', '2026-01-05'))->>'error' is distinct from 'invalid_input' then
    raise exception 'hist-1: un traslado a otro RUC a mitad de mes se aceptó';
  end if;
  v_r := public.save_employee(v_ficha || jsonb_build_object('id', v_e, 'branch_id', v_bb, 'branch_since', '2026-04-01',
           'last_names', 'Hist1', 'id_number', 'H9D0001', 'hired_on', '2026-01-05'));
  if v_r->>'ok' is distinct from 'true'
     or (select valid_until from public.employee_branch_history where employee_id = v_e) <> date '2026-03-31' then
    raise exception 'hist-1: el traslado desde el día 1 no se guardó: %', v_r;
  end if;
  -- hist-9: con la misma sucursal y otra fecha se corrige el último traslado.
  v_r := public.save_employee(v_ficha || jsonb_build_object('id', v_e, 'branch_id', v_bb, 'branch_since', '2026-05-01',
           'last_names', 'Hist1', 'id_number', 'H9D0001', 'hired_on', '2026-01-05'));
  if v_r->>'ok' is distinct from 'true'
     or (select valid_until from public.employee_branch_history where employee_id = v_e) <> date '2026-04-30'
     or not exists (select 1 from public.audit_log where action = 'hr.branch_since_corrected' and target_id = v_e::text) then
    raise exception 'hist-9: la fecha del traslado no se corrigió o no dejó huella: %', v_r;
  end if;

  -- critic-1: un traslado (o su corrección) en meses con la nómina ya
  -- revisada o cerrada no se acepta.
  set local session_replication_role = replica;
  insert into public.payroll_runs (period, status) values (date '2026-06-01', 'closed');
  set local session_replication_role = origin;
  if public.save_employee(v_ficha || jsonb_build_object('id', v_e, 'branch_id', v_bb, 'branch_since', '2026-07-01',
       'last_names', 'Hist1', 'id_number', 'H9D0001', 'hired_on', '2026-01-05'))->>'error' is distinct from 'invalid_state' then
    raise exception 'critic-1: la corrección del traslado movió meses con la nómina cerrada';
  end if;
  if public.save_employee(v_ficha || jsonb_build_object('id', v_e, 'branch_id', v_ab, 'branch_since', '2026-06-01',
       'last_names', 'Hist1', 'id_number', 'H9D0001', 'hired_on', '2026-01-05'))->>'error' is distinct from 'invalid_state' then
    raise exception 'critic-1: un traslado cayó en un mes con la nómina cerrada';
  end if;
  set local session_replication_role = replica;
  delete from public.payroll_runs where period = date '2026-06-01';
  set local session_replication_role = origin;

  -- hist-14: la sucursal X cambió de RUC o de región el 1 de junio: un
  -- traslado a ella con fecha anterior no se acepta; uno posterior, sí.
  insert into public.branch_assignment_changes (branch_id, changed_on, legal_entity_id, labor_region)
  values (v_xb, date '2026-06-01', v_b, 'sierra');
  v_r := public.save_employee(v_ficha || jsonb_build_object('branch_id', v_ab, 'last_names', 'Hist14',
           'id_number', 'H9D0002', 'hired_on', '2026-01-05'));
  v_e2 := (v_r->>'id')::uuid;
  if public.save_employee(v_ficha || jsonb_build_object('id', v_e2, 'branch_id', v_xb, 'branch_since', '2026-05-01',
       'last_names', 'Hist14', 'id_number', 'H9D0002', 'hired_on', '2026-01-05'))->>'error' is distinct from 'invalid_input' then
    raise exception 'hist-14: un traslado anterior al cambio de RUC de la sucursal se aceptó';
  end if;
  if public.save_employee(v_ficha || jsonb_build_object('id', v_e2, 'branch_id', v_xb, 'branch_since', '2026-06-15',
       'last_names', 'Hist14', 'id_number', 'H9D0002', 'hired_on', '2026-01-05'))->>'ok' is distinct from 'true' then
    raise exception 'hist-14: un traslado posterior al cambio de la sucursal no se aceptó';
  end if;

  -- hist-13: quien todavía no ingresa corrige su sucursal (vale para todo el contrato).
  v_r := public.save_employee(v_ficha || jsonb_build_object('branch_id', v_ab, 'last_names', 'Hist13',
           'id_number', 'H9D0003', 'hired_on', (v_today + 10)::text));
  v_e3 := (v_r->>'id')::uuid;
  v_r := public.save_employee(v_ficha || jsonb_build_object('id', v_e3, 'branch_id', v_ab2, 'last_names', 'Hist13',
           'id_number', 'H9D0003', 'hired_on', (v_today + 10)::text));
  -- (lo anterior queda hasta el día antes del ingreso: nada dentro del contrato).
  if v_r->>'ok' is distinct from 'true'
     or exists (select 1 from public.employee_branch_history where employee_id = v_e3 and valid_until >= v_today + 10) then
    raise exception 'hist-13: una ficha con ingreso futuro no pudo corregir su sucursal: %', v_r;
  end if;

  -- hist-15: el reingreso va después de la salida anterior.
  v_r := public.save_employee(v_ficha || jsonb_build_object('branch_id', v_ab, 'last_names', 'Hist15',
           'id_number', 'H9D0004', 'hired_on', '2026-05-04'));
  v_e4 := (v_r->>'id')::uuid;
  set local session_replication_role = replica;
  insert into public.employee_terminations (employee_id, terminated_on, cause, status, paid_on, snapshot)
  values (v_e4, date '2026-03-31', 'resignation', 'paid', date '2026-04-10',
          '{"hired_on": "2026-01-05", "base_salary": 500}');
  set local session_replication_role = origin;
  if public.save_employee(v_ficha || jsonb_build_object('id', v_e4, 'branch_id', v_ab, 'last_names', 'Hist15',
       'id_number', 'H9D0004', 'hired_on', '2026-03-15'))->>'error' is distinct from 'invalid_input' then
    raise exception 'hist-15: un reingreso dentro del contrato anterior se aceptó';
  end if;
  -- hist-11: la hoja de datos de la salida anterior es la de su liquidación,
  -- no la del contrato nuevo.
  perform public.compliance_employee_sync(v_e4);
  v_r := public.compliance_data_sheet(jsonb_build_object('id', (select id from public.compliance_obligations
           where employee_id = v_e4 and kind = 'iess_exit' and period_start = date '2026-03-31')));
  if v_r->'sheet'->>'hired_on' is distinct from '2026-01-05' or (v_r->'sheet'->>'base_salary')::numeric <> 500 then
    raise exception 'hist-11: la hoja de datos de la salida anterior trae el contrato nuevo: %', v_r;
  end if;

  -- hist-6: utilidades aprobadas en G13 ya usaron «lleva contabilidad».
  set local session_replication_role = replica;
  insert into public.profit_sharing_runs (legal_entity_id, fiscal_year, profit_base, profit_source_note, status)
  values (v_b, 2025, 1000, 'Formulario 101 de prueba', 'approved');
  set local session_replication_role = origin;
  if public.legal_entity_tax_first_config(v_b, null) then
    raise exception 'hist-6: con utilidades aprobadas, el régimen todavía era «primera configuración»';
  end if;

  -- hist-4: con un 103 de 2026 hecho, el paso al RIMPE desde 2026 no se anota.
  set local session_replication_role = replica;
  insert into public.compliance_obligations (legal_entity_id, kind, period_start, period_end, due_on, nominal_due_on,
                                             rule, status, done_on)
  select v_a2, 'sri_withholding', date '2026-01-01', date '2026-01-31', date '2026-02-20', date '2026-02-20',
         '{}'::jsonb, 'done', date '2026-02-18'
  on conflict on constraint compliance_obligations_key do update set status = 'done', done_on = date '2026-02-18';
  set local session_replication_role = origin;
  v_r := public.save_legal_entity(jsonb_build_object('reason', 'prueba de la CI', 'id', v_a2, 'legal_name', 'CI 9d A', 'ruc', '9900000060001',
           'keeps_books', true, 'regime', 'rimpe_emprendedor', 'tax_since', '2026', 'confirm', true));
  if v_r->>'error' is distinct from 'invalid_state' or v_r->>'message' not like '%pregunta 44%' then
    raise exception 'hist-4: el régimen cambió con un 103 del ejercicio ya hecho: %', v_r;
  end if;

  -- critic-5: «siempre fue así» con historia corrige desde el primer
  -- ejercicio sin historia: lo dice y pide confirmar.
  v_r := public.save_legal_entity(jsonb_build_object('reason', 'prueba de la CI', 'id', v_b, 'legal_name', 'CI 9d B', 'ruc', '9900000070001',
           'keeps_books', false, 'regime', 'general'));
  v_r := public.save_legal_entity(jsonb_build_object('reason', 'prueba de la CI', 'id', v_b, 'legal_name', 'CI 9d B', 'ruc', '9900000070001',
           'keeps_books', true, 'regime', 'general', 'tax_since', 'always'));
  if v_r->>'error' is distinct from 'needs_confirmation' or v_r->>'message' not like '%el primero sin historia%' then
    raise exception 'critic-5: «siempre fue así» con historia no dijo desde cuándo corrige: %', v_r;
  end if;
  if public.save_legal_entity(jsonb_build_object('reason', 'prueba de la CI', 'id', v_b, 'legal_name', 'CI 9d B', 'ruc', '9900000070001',
       'keeps_books', true, 'regime', 'general', 'tax_since', 'always', 'confirm', true))->>'ok' is distinct from 'true' then
    raise exception 'critic-5: con la confirmación no se guardó';
  end if;

  -- hist-2: la sucursal X pasa al RUC B: los avisos de quien trabaja en
  -- ella se recalculan (salida en A y entrada en B desde hoy).
  update public.branches set legal_entity_id = v_b where id = v_xb;
  if not exists (select 1 from public.compliance_obligations where employee_id = v_e2 and legal_entity_id = v_b
                                                              and kind = 'iess_entry') then
    raise exception 'hist-2: la sucursal pasó a otro RUC y no nació la entrada de su personal';
  end if;
  -- hist-12: el panel ofrece la región que el RUC tuvo antes.
  set local session_replication_role = replica;
  insert into public.employee_branch_history (employee_id, branch_id, legal_entity_id, labor_region, valid_until)
  values (v_e3, v_ab, v_a2, 'costa', v_today - 400);
  set local session_replication_role = origin;
  if not exists (select 1 from jsonb_array_elements(public.compliance_overview()->'entities') x,
                               jsonb_array_elements_text(x->'regions') r
                  where (x->>'id')::uuid = v_a2 and r = 'costa') then
    raise exception 'hist-12: el panel no ofreció la región que el RUC tuvo antes';
  end if;

  -- hist-3: dos cambios de sueldo pendientes el mismo día: el aviso lleva el
  -- último sueldo y el anterior al primer cambio.
  update public.employee_payroll set base_salary = 700, salary_since = date '2026-10-01' where employee_id = v_e;
  update public.employee_payroll set base_salary = 750, salary_since = date '2026-10-01' where employee_id = v_e;
  if not exists (select 1 from public.compliance_obligations where employee_id = v_e and kind = 'iess_salary_change'
                    and status = 'pending' and (event->>'base_salary')::numeric = 750
                    and (event->>'previous_salary')::numeric = 600) then
    raise exception 'hist-3: el aviso de cambio de sueldo se quedó con un sueldo viejo: %',
      (select jsonb_agg(event) from public.compliance_obligations where employee_id = v_e and kind = 'iess_salary_change');
  end if;
  raise notice 'G14b revisión: la historia (9d): OK';
end $$;
rollback;

-- 10) G14b: el anexo RDEP con cada casilla (los rubros de la nómina, la
--     liquidación, las utilidades, los saldos de antes del sistema y las
--     reglas del IR de la nómina), sus bloqueos, el archivo con motivo y
--     huella, el 107 de cada quien, y las filas de Salarios en Línea.
-- Un rol cerrado con los rubros exactos (para que cada casilla se pueda
-- sumar a mano).
create or replace function pg_temp.slip_lines(p_emp uuid, p_period date, p_status text, p_lines jsonb)
returns uuid language plpgsql as $$
declare v_run uuid; v_sid uuid; v_l jsonb; v_i int := 0;
begin
  execute 'set local session_replication_role = replica';
  insert into public.payroll_runs (period, status) values (p_period, p_status)
  on conflict (tenant_id, period) do update set status = excluded.status
  returning id into v_run;
  insert into public.payroll_slips (run_id, employee_id, branch_id, snapshot, paid_days, gross, taxable, income_tax,
    income_total, deduction_total, net, employer_cost)
  values (v_run, p_emp, (select branch_id from public.employees where id = p_emp), '{"hours_per_week": 40}', 30,
          0, 0, 0, 0, 0, 0, 0)
  returning id into v_sid;
  for v_l in select * from jsonb_array_elements(p_lines) loop
    v_i := v_i + 1;
    insert into public.payroll_lines (slip_id, position, concept, side, amount, formula)
    values (v_sid, v_i, v_l->>'c', coalesce(v_l->>'s', 'income'), (v_l->>'a')::numeric, 'sintético G14b');
  end loop;
  -- Lo ganado (la base del IESS), como en G12: lo que no son décimos, fondos
  -- ni «décimos de meses anteriores».
  update public.payroll_slips set gross = coalesce((
    select sum(l.amount) from public.payroll_lines l
     where l.slip_id = v_sid and l.side = 'income'
       and l.concept not in ('d13_monthly', 'd13_accumulated', 'd14_monthly', 'd14_accumulated',
                             'reserve_fund_monthly', 'decimos_prior')), 0)
   where id = v_sid;
  execute 'set local session_replication_role = origin';
  return v_sid;
end $$;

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
  v_entity uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_main   uuid := (select id from public.branches where is_default limit 1);
  v_a      uuid := pg_temp.mk_admin();
  v_b      uuid := pg_temp.mk_admin();
  v_e      uuid;
  v_s      uuid;
  v_u      uuid := gen_random_uuid();
  v_x      uuid;
  v_r      jsonb;
  v_d      jsonb;
  v_row    jsonb;
  v_am     jsonb;
  v_m      int;
  v_f      uuid;
  v_tax    numeric;
  v_reb    numeric;
  v_ex     jsonb;
begin
  update public.module_switches set enabled = true where key in ('module_rrhh', 'module_declaraciones');
  update public.legal_entities set ruc = '9900000010001', keeps_books = true where id = v_entity;
  -- La tabla del IR, la fracción básica y la canasta de 2025 (G07 trae las
  -- de 2026): para la prueba, las de 2026 como si rigieran en 2025.
  insert into public.legal_parameter_versions (key, scope, value, applies_from, applies_to, legal_basis, status,
                                               provisional, justification, approved_at)
  select v.key, v.scope, v.value, date '2025-01-01', date '2025-12-31', v.legal_basis, 'approved', true,
         'Prueba de G14b: los valores de 2026 como si fueran de 2025.', now()
    from public.legal_parameter_versions v
   where v.key in ('ir_table', 'ir_basic_fraction', 'family_basket') and v.status = 'approved'
     and v.applies_from = date '2026-01-01'
     and not exists (select 1 from public.legal_parameter_versions o
                      where o.key = v.key and o.scope = v.scope and o.status = 'approved'
                        and o.applies_from <= date '2025-12-31' and coalesce(o.applies_to, date '2025-01-01') >= date '2025-01-01');
  -- El establecimiento del SRI de la Matriz (el que haya, o uno de prueba).
  if not exists (select 1 from public.sri_establishments where branch_id = v_main) then
    insert into public.sri_establishments (branch_id, code, address) values (v_main, '001', 'Matriz de prueba');
  end if;
  perform pg_temp.as_user(v_a);

  -- La persona del caso: 12 meses de 1.500 con aporte, décimos y fondos
  -- mensuales y 20 de IR; en junio, un bono de 300 y 50 de suplementarias.
  v_e := pg_temp.mk_emp('Anexo', '9900001001', date '1990-01-01', date '2024-01-02', 1500);
  update public.employee_payroll set ir_year = 2025, ir_personal_expenses = 3500 where employee_id = v_e;
  for v_m in 1 .. 12 loop
    perform pg_temp.slip_lines(v_e, make_date(2025, v_m, 1), 'closed', jsonb_build_array(
      jsonb_build_object('c', 'salary', 'a', 1500),
      jsonb_build_object('c', 'd13_monthly', 'a', 125),
      jsonb_build_object('c', 'd14_monthly', 'a', 39.50),
      jsonb_build_object('c', 'reserve_fund_monthly', 'a', 124.95),
      jsonb_build_object('c', 'iess_personal', 's', 'deduction', 'a', 141.75),
      jsonb_build_object('c', 'income_tax', 's', 'deduction', 'a', 20))
      || case when v_m = 6 then jsonb_build_array(jsonb_build_object('c', 'bonus', 'a', 300),
                                                  jsonb_build_object('c', 'supplementary', 'a', 50))
              else '[]'::jsonb end);
  end loop;
  -- El desglose del SRI-GP: sin él (con gastos en la ficha) el anexo no sale.
  v_d := public.rdep_dataset(v_entity, 2025);
  if not exists (select 1 from jsonb_array_elements_text(v_d->'blockers') b where b like 'Falta el desglose%') then
    raise exception 'G14b: el anexo salió sin el desglose de los gastos personales: %', v_d->'blockers';
  end if;
  v_r := public.save_employee_tax_year(jsonb_build_object('employee_id', v_e, 'year', 2025,
           'gp_housing', 1000, 'gp_health', 2000, 'gp_food', 500));
  if v_r->>'ok' is distinct from 'true'
     or (select ir_personal_expenses from public.employee_payroll where employee_id = v_e) <> 3500 then
    raise exception 'G14b: no se guardó el desglose: %', v_r;
  end if;
  if public.save_employee_tax_year(jsonb_build_object('employee_id', v_e, 'year', 2025, 'gp_health', -1))->>'error'
       is distinct from 'invalid_input'
     or public.save_employee_tax_year(jsonb_build_object('employee_id', v_e, 'year', 2099))->>'error'
       is distinct from 'invalid_input' then
    raise exception 'G14b: se aceptó un valor negativo o un año que no empezó';
  end if;

  -- Utilidades pagadas en 2025 por este RUC (400). La liquidación y los
  -- saldos de antes del sistema tienen sus casos en §10c.
  set local session_replication_role = replica;
  insert into public.profit_sharing_runs (legal_entity_id, fiscal_year, profit_base, profit_source_note, status, paid_on)
  values (v_entity, 2024, 10000, 'Formulario 101 de prueba', 'paid', date '2025-04-10') returning id into v_x;
  insert into public.profit_sharing_lines (run_id, employee_id, snapshot, share_total, sd_compensation)
  values (v_x, v_e, '{}', 400, 0);
  set local session_replication_role = origin;

  v_d := public.rdep_dataset(v_entity, 2025);
  select r into v_row from jsonb_array_elements(v_d->'rows') r where (r->>'employee_id')::uuid = v_e;
  v_am := v_row->'amounts';
  v_ex := public.ir_exemptions(v_e, date '2025-12-31', date '2025-12-31');
  v_tax := public.payroll_income_tax(18000 + 350 + 400 - 1701, date '2025-12-31');
  v_reb := least(v_tax, (public.ir_personal_expense_rebate(v_e, 3500, date '2025-01-01', date '2025-12-31')->>'rebate')::numeric);
  -- Las horas suplementarias y el bono aportan al IESS: van en sueldos
  -- (revisión de G14b, rdep-6).
  if (v_am->>'suelSal')::numeric <> 18350 or (v_am->>'sobSuelComRemu')::numeric <> 0
     or (v_am->>'partUtil')::numeric <> 400 or (v_am->>'decimTer')::numeric <> 1500
     or (v_am->>'decimCuar')::numeric <> 474 or (v_am->>'fondoReserva')::numeric <> 1499.40
     or (v_am->>'ingGravConEsteEmpl')::numeric <> 18750 or (v_am->>'apoPerIess')::numeric <> 1701
     or (v_am->>'deducVivienda')::numeric <> 1000 or (v_am->>'deducSalud')::numeric <> 2000
     or (v_am->>'deducAliement')::numeric <> 500 or (v_am->>'basImp')::numeric <> 17049
     or (v_am->>'impRentCaus')::numeric <> v_tax or (v_am->>'rebajaGastosPersonales')::numeric <> v_reb
     or (v_am->>'impuestoRentaRebajaGastosPersonales')::numeric <> v_tax - v_reb
     or (v_am->>'valRet')::numeric <> 240 or (v_am->>'exoTerEd')::numeric <> 0
     or v_row->>'establishment' <> (select code from public.sri_establishments where branch_id = v_main)
     or v_row->>'disabilityType' <> '01' then
    raise exception 'G14b: las casillas del anexo no cuadran: %', v_row;
  end if;
  if jsonb_array_length(v_d->'blockers') <> 0 then
    raise exception 'G14b: el anexo tiene bloqueos que no debería: %', v_d->'blockers';
  end if;

  -- Bloqueos: un RUC que no es de la matriz, una sucursal sin
  -- establecimiento y una nómina del año sin cerrar.
  update public.legal_entities set ruc = '9900000010002' where id = v_entity;
  if not exists (select 1 from jsonb_array_elements_text(public.rdep_dataset(v_entity, 2025)->'blockers') b
                  where b like 'El RUC del anexo%') then
    raise exception 'G14b: un RUC que no termina en 001 pasó';
  end if;
  update public.legal_entities set ruc = '9900000010001' where id = v_entity;
  set local session_replication_role = replica;
  update public.payroll_runs set status = 'approved' where period = date '2025-11-01';
  set local session_replication_role = origin;
  if not exists (select 1 from jsonb_array_elements_text(public.rdep_dataset(v_entity, 2025)->'blockers') b
                  where b like '%2025-11 no está cerrada%') then
    raise exception 'G14b: una nómina del año sin cerrar no bloqueó el anexo';
  end if;
  set local session_replication_role = replica;
  update public.payroll_runs set status = 'closed' where period = date '2025-11-01';
  set local session_replication_role = origin;

  -- El flujo: RRHH calcula y revisa, contabilidad aprueba; el archivo pide
  -- motivo y deja huella; la huella del archivo la guarda solo service_role.
  v_r := public.compliance_filing_calculate(jsonb_build_object('kind', 'sri_rdep', 'legal_entity_id', v_entity,
           'period_start', '2025-01-01'));
  v_f := (v_r->>'id')::uuid;
  if v_f is null then raise exception 'G14b: no se calculó el anexo: %', v_r; end if;
  if public.compliance_filing_export(jsonb_build_object('id', v_f, 'reason', 'subirlo al SRI'))->>'error'
       is distinct from 'invalid_state' then
    raise exception 'G14b: se exportó un anexo sin aprobar';
  end if;
  v_r := public.compliance_filing_advance(jsonb_build_object('id', v_f, 'action', 'review'));
  perform pg_temp.as_user(v_b);
  v_r := public.compliance_filing_advance(jsonb_build_object('id', v_f, 'action', 'approve'));
  if v_r->>'ok' is distinct from 'true' then raise exception 'G14b: no se aprobó el anexo: %', v_r; end if;
  if public.compliance_filing_export(jsonb_build_object('id', v_f, 'reason', 'x'))->>'error' is distinct from 'invalid_input' then
    raise exception 'G14b: se exportó sin motivo';
  end if;
  v_r := public.compliance_filing_export(jsonb_build_object('id', v_f, 'reason', 'subirlo al SRI'));
  if v_r->>'ok' is distinct from 'true' or jsonb_array_length(v_r->'rows') <> 1 or v_r->>'ruc' <> '9900000010001'
     or not exists (select 1 from public.audit_log where action = 'payroll.filing.exported' and target_id = v_f::text) then
    raise exception 'G14b: la exportación no devolvió las filas o no dejó huella: %', v_r;
  end if;
  set local role authenticated;
  begin
    perform public.compliance_filing_store_file(v_f, jsonb_build_object('sha256', repeat('a', 64), 'content', '<rdep/>'));
    raise exception 'G14b: alguien del panel guardó el archivo';
  exception when insufficient_privilege then null;
  end;
  reset role;
  v_r := public.compliance_filing_store_file(v_f, jsonb_build_object('sha256', repeat('a', 64), 'content', '<rdep/>'));
  if v_r->>'ok' is distinct from 'true' then raise exception 'G14b: no se guardó la huella: %', v_r; end if;

  -- El 107: la persona ve el suyo (ficha ligada) cuando el anexo está
  -- aprobado; la caja no ve el de nadie.
  insert into auth.users (id, email) values (v_u, 'g14b-' || v_u || '@ci.test');
  update public.employees set user_id = v_u where id = v_e;
  perform pg_temp.as_user(v_u);
  v_r := public.tax_certificate(jsonb_build_object('employee_id', v_e, 'year', 2025));
  if v_r->>'ok' is distinct from 'true'
     or (v_r->'certificates'->0->'row'->'amounts'->>'valRet')::numeric <> 240
     or (public.my_tax_certificates()->'years') <> '[2025]'::jsonb then
    raise exception 'G14b: la persona no ve su 107: %', v_r;
  end if;
  v_x := pg_temp.mk_member((select id from public.roles where system_key = 'cashier' limit 1), null, null, null, true);
  perform pg_temp.as_user(v_x);
  if public.tax_certificate(jsonb_build_object('employee_id', v_e, 'year', 2025))->>'error' is distinct from 'forbidden' then
    raise exception 'G14b: la caja vio un 107 ajeno';
  end if;

  -- Presentado (con su comprobante): el archivo ya no cambia (el mismo sí).
  insert into public.compliance_receipts (filing_id, file_path, file_name, mime, size_bytes, status)
  values (v_f, 'ci/' || v_f || '/rdep.pdf', 'rdep.pdf', 'application/pdf', 10, 'clean') returning id into v_x;
  perform pg_temp.as_user(v_b);
  v_r := public.compliance_filing_advance(jsonb_build_object('id', v_f, 'action', 'file', 'filed_on',
           (now() at time zone 'America/Guayaquil')::date, 'reference', 'CI-RDEP-2025', 'receipt_id', v_x));
  if v_r->>'ok' is distinct from 'true' then raise exception 'G14b: no se marcó presentado: %', v_r; end if;
  if public.compliance_filing_store_file(v_f, jsonb_build_object('sha256', repeat('b', 64), 'content', '<otro/>'))->>'error'
       is distinct from 'invalid_state'
     or public.compliance_filing_store_file(v_f, jsonb_build_object('sha256', repeat('a', 64), 'content', '<rdep/>'))->>'same'
       is distinct from 'true' then
    raise exception 'G14b: el archivo de un anexo presentado cambió';
  end if;
  raise notice 'G14b anexo RDEP y 107 (10): OK';
end $$;
rollback;

-- 10b) G14b: Salarios en Línea (los días y el valor del décimo de cada
--      persona, el encabezado del portal, el género), los datos del IR del
--      año (validación y lo propio) y el periodo de lo anual.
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
  v_entity uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_a      uuid := pg_temp.mk_admin();
  v_e      uuid;
  v_m      int;
  v_d      jsonb;
  v_row    jsonb;
  v_u      uuid := gen_random_uuid();
begin
  update public.module_switches set enabled = true where key in ('module_rrhh', 'module_declaraciones');
  update public.legal_entities set ruc = '9900000010001' where id = v_entity;
  update public.branches set labor_region = 'sierra' where legal_entity_id = v_entity;
  perform pg_temp.as_user(v_a);

  -- El periodo de lo anual sale de los parámetros: el D13 que se paga en
  -- 2026 empieza en diciembre de 2025; el D14 de la Sierra, en agosto.
  if public.compliance_annual_start('mdt_d13_registration', 2026, null) <> date '2025-12-01'
     or public.compliance_annual_start('mdt_d14_registration', 2026, 'sierra') <> date '2025-08-01'
     or public.compliance_annual_start('sri_rdep', 2025, null) <> date '2025-01-01'
     or public.compliance_annual_start('mdt_d14_registration', 2026, null) is not null then
    raise exception 'G14b: el periodo de lo anual no salió de los parámetros';
  end if;

  -- Décimo tercero 2026: 12 meses de 40 mensuales (mensualiza) = 480 y 360 días.
  v_e := pg_temp.mk_emp('R10Salarios', '9900001002', date '1990-01-01', date '2024-01-02', 480);
  for v_m in 0 .. 11 loop
    perform pg_temp.slip_lines(v_e, (date '2025-12-01' + make_interval(months => v_m))::date, 'closed',
      jsonb_build_array(jsonb_build_object('c', 'salary', 'a', 480), jsonb_build_object('c', 'd13_monthly', 'a', 40)));
  end loop;
  v_d := public.mdt_dataset('mdt_d13_registration', v_entity, date '2025-12-01', null);
  if not exists (select 1 from jsonb_array_elements_text(v_d->'blockers') b where b like 'Falta el encabezado%')
     or not exists (select 1 from jsonb_array_elements_text(v_d->'blockers') b where b like 'Falta el género%') then
    raise exception 'G14b: sin encabezado del portal o sin género, el CSV no se bloqueó: %', v_d->'blockers';
  end if;
  if public.save_compliance_template(jsonb_build_object('kind', 'mdt_d13_registration', 'header_line', 'sin comas'))->>'error'
       is distinct from 'invalid_input' then
    raise exception 'G14b: se guardó un encabezado que no es CSV';
  end if;
  perform public.save_compliance_template(jsonb_build_object('kind', 'mdt_d13_registration',
            'header_line', 'Cedula,Nombres,Apellidos,Genero,Dias laborados,Valor', 'file_name', 'ejemplo.csv'));
  update public.employees set gender = 'F' where id = v_e;
  v_d := public.mdt_dataset('mdt_d13_registration', v_entity, date '2025-12-01', null);
  select r into v_row from jsonb_array_elements(v_d->'rows') r where (r->>'employee_id')::uuid = v_e;
  if jsonb_array_length(v_d->'blockers') <> 0 or (v_row->>'days')::numeric <> 360
     or (v_row->>'amount')::numeric <> 480 or (v_row->>'monthly')::boolean is not true or v_row->>'gender' <> 'F'
     or v_row->>'paymentType' <> 'P' then
    raise exception 'G14b: la fila del décimo tercero no cuadra: % / %', v_row, v_d->'blockers';
  end if;

  -- Los datos del IR: lo propio lo registra otra persona (D35).
  insert into auth.users (id, email) values (v_u, 'r10-' || v_u || '@ci.test');
  update public.profiles set role = 'personal', cedula = '99' || '00001002' where id = v_u;
  insert into public.staff_roles (user_id, role_id) values (v_u, (select id from public.roles where system_key = 'hr' limit 1));
  insert into public.confidentiality_agreements (tenant_id, user_id, version)
  values (public.current_tenant_id(), v_u, (select value #>> '{}' from public.app_settings where key = 'confidentiality_version'));
  update public.employees set user_id = v_u where id = v_e;
  perform pg_temp.as_user(v_u);
  if public.save_employee_tax_year(jsonb_build_object('employee_id', v_e, 'year', 2025, 'gp_health', 100))->>'error'
       is distinct from 'forbidden' then
    raise exception 'G14b: alguien de RRHH registró sus propios datos del IR';
  end if;
  raise notice 'G14b Salarios en Línea y datos del IR (10b): OK';
end $$;
rollback;

-- 10c) La revisión adversarial de G14b, el anexo y el archivo: los meses de
--      antes del sistema (rdep-1), lo de otros empleadores por año (rdep-2),
--      una sola fuente de los gastos personales (rdep-3), el traslado entre
--      RUC (rdep-4, rdep-5, rdep-11, rdep-12), Galápagos (rdep-7), corregir
--      después de presentar (rdep-8), el porcentaje de discapacidad
--      (rdep-14), la huella que se borra al devolver o recalcular y
--      presentar solo con el archivo (seg-2, seg-3, mdt-1, rdep-9), lo
--      guardado se entrega tal cual (mdt-8) y lo sensible (seg-1, seg-5).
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
  v_entity uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_main   uuid := (select id from public.branches where is_default limit 1);
  v_a      uuid := pg_temp.mk_admin();
  v_b      uuid := pg_temp.mk_admin();
  v_e      uuid;
  v_e2     uuid;
  v_e3     uuid;
  v_e4     uuid;
  v_le2    uuid;
  v_br2    uuid;
  v_gal    uuid;
  v_m      int;
  v_r      jsonb;
  v_d      jsonb;
  v_row    jsonb;
  v_f      uuid;
  v_x      uuid;
  v_u      uuid;
  v_base   jsonb;
  v_ins    jsonb;
  v_t      public.employee_tax_years%rowtype;
begin
  update public.module_switches set enabled = true where key in ('module_rrhh', 'module_declaraciones');
  update public.legal_entities set ruc = '9900000010001', keeps_books = true where id = v_entity;
  insert into public.legal_parameter_versions (key, scope, value, applies_from, applies_to, legal_basis, status,
                                               provisional, justification, approved_at)
  select v.key, v.scope, v.value, date '2025-01-01', date '2025-12-31', v.legal_basis, 'approved', true,
         'Prueba de G14b: los valores de 2026 como si fueran de 2025.', now()
    from public.legal_parameter_versions v
   where v.key in ('ir_table', 'ir_basic_fraction', 'family_basket') and v.status = 'approved'
     and v.applies_from = date '2026-01-01'
     and not exists (select 1 from public.legal_parameter_versions o
                      where o.key = v.key and o.scope = v.scope and o.status = 'approved'
                        and o.applies_from <= date '2025-12-31' and coalesce(o.applies_to, date '2025-01-01') >= date '2025-01-01');
  if not exists (select 1 from public.sri_establishments where branch_id = v_main) then
    insert into public.sri_establishments (branch_id, code, address) values (v_main, '001', 'Matriz de prueba');
  end if;
  perform pg_temp.as_user(v_a);

  -- rdep-1: ficha desde 2024 y roles solo desde marzo de 2025: el anexo no
  -- sale corto; se bloquea hasta cargar lo de antes del sistema.
  v_e := pg_temp.mk_emp('R10cAntes', '9900001101', date '1990-01-01', date '2024-01-02', 1000);
  for v_m in 3 .. 12 loop
    perform pg_temp.slip_lines(v_e, make_date(2025, v_m, 1), 'closed', jsonb_build_array(
      jsonb_build_object('c', 'salary', 'a', 1000),
      jsonb_build_object('c', 'iess_personal', 's', 'deduction', 'a', 94.50)));
  end loop;
  v_d := public.rdep_dataset(v_entity, 2025);
  if not exists (select 1 from jsonb_array_elements_text(v_d->'blockers') b
                  where b like '%R10cAntes le faltan los meses de antes del sistema%') then
    raise exception 'rdep-1: el anexo salió sin los meses de antes del sistema: %', v_d->'blockers';
  end if;
  v_r := public.save_employee_tax_year(jsonb_build_object('employee_id', v_e, 'year', 2025,
           'opening_gross', 2000, 'opening_iess', 189));
  v_d := public.rdep_dataset(v_entity, 2025);
  select r into v_row from jsonb_array_elements(v_d->'rows') r where (r->>'employee_id')::uuid = v_e;
  if exists (select 1 from jsonb_array_elements_text(v_d->'blockers') b where b like '%R10cAntes%')
     or (v_row->'amounts'->>'suelSal')::numeric <> 12000 or (v_row->'amounts'->>'apoPerIess')::numeric <> 1134 then
    raise exception 'rdep-1: con lo de antes del sistema el anexo no cuadra: % / %', v_row, v_d->'blockers';
  end if;

  -- rdep-2: la ficha pasa a 2026; lo de otros empleadores de 2025 queda en
  -- 2025 y el anexo de 2025 lo lee de ahí, no de la ficha de hoy.
  update public.employee_payroll set ir_year = 2025, ir_other_income = 3000, ir_other_iess = 283.50,
         ir_other_withheld = 50 where employee_id = v_e;
  update public.employee_payroll set ir_year = 2026, ir_other_income = 0, ir_other_iess = 0, ir_other_withheld = 0
   where employee_id = v_e;
  select * into v_t from public.employee_tax_years where employee_id = v_e and year = 2025;
  if v_t.other_income <> 3000 or v_t.other_iess <> 283.50 or v_t.other_withheld <> 50 or v_t.opening_gross <> 2000 then
    raise exception 'rdep-2: lo de otros empleadores de 2025 no se guardó al pasar la ficha a 2026: %', to_jsonb(v_t);
  end if;
  select r into v_row from jsonb_array_elements(public.rdep_dataset(v_entity, 2025)->'rows') r
   where (r->>'employee_id')::uuid = v_e;
  if (v_row->'amounts'->>'intGrabGen')::numeric <> 3000 or (v_row->'amounts'->>'aporPerIessConOtrosEmpls')::numeric <> 283.50
     or (v_row->'amounts'->>'valRetAsuOtrosEmpls')::numeric <> 50 then
    raise exception 'rdep-2: el anexo de 2025 no leyó lo de otros empleadores de 2025: %', v_row->'amounts';
  end if;
  -- Del año en curso de la ficha, lo de otros empleadores es el de la ficha.
  update public.employee_payroll set ir_other_income = 700 where employee_id = v_e;
  v_r := public.save_employee_tax_year(jsonb_build_object('employee_id', v_e, 'year', 2026, 'other_income', 1));
  if (select other_income from public.employee_tax_years where employee_id = v_e and year = 2026) <> 700 then
    raise exception 'rdep-2: guardar el año en curso no copió lo de otros empleadores de la ficha';
  end if;
  -- El formulario lo muestra de la ficha aunque cambie después de guardar.
  update public.employee_payroll set ir_other_income = 800 where employee_id = v_e;
  v_r := public.employee_tax_year_detail(jsonb_build_object('employee_id', v_e, 'year', 2026));
  if (v_r->>'other_from_ficha')::boolean is not true or (v_r->'data'->>'other_income')::numeric <> 800 then
    raise exception 'rdep-2: lo de otros empleadores del año en curso no salió de la ficha: %', v_r;
  end if;

  -- rdep-3: el desglose del SRI-GP y la proyección de la ficha son una sola
  -- fuente. Guardar un desglose vacío no borra la proyección; si no
  -- coinciden, el anexo se bloquea.
  v_e2 := pg_temp.mk_emp('R10cGastos', '9900001102', date '1990-01-01', date '2024-01-02', 1000);
  update public.employee_payroll set ir_year = 2025, ir_personal_expenses = 3000 where employee_id = v_e2;
  for v_m in 1 .. 12 loop
    perform pg_temp.slip_lines(v_e2, make_date(2025, v_m, 1), 'closed', jsonb_build_array(
      jsonb_build_object('c', 'salary', 'a', 1000),
      jsonb_build_object('c', 'iess_personal', 's', 'deduction', 'a', 94.50)));
  end loop;
  v_r := public.save_employee_tax_year(jsonb_build_object('employee_id', v_e2, 'year', 2025));
  if v_r->>'ok' is distinct from 'true'
     or (select ir_personal_expenses from public.employee_payroll where employee_id = v_e2) <> 3000 then
    raise exception 'rdep-3: un desglose vacío borró la proyección de la ficha: %', v_r;
  end if;
  if not exists (select 1 from jsonb_array_elements_text(public.rdep_dataset(v_entity, 2025)->'blockers') b
                  where b like '%R10cGastos%no coincide%') then
    raise exception 'rdep-3: el desglose y la proyección no coinciden y el anexo no se bloqueó';
  end if;
  v_r := public.save_employee_tax_year(jsonb_build_object('employee_id', v_e2, 'year', 2025, 'gp_health', 3000));
  if exists (select 1 from jsonb_array_elements_text(public.rdep_dataset(v_entity, 2025)->'blockers') b
              where b like '%R10cGastos%') then
    raise exception 'rdep-3: con el desglose igual a la proyección el anexo sigue bloqueado';
  end if;

  -- rdep-4, rdep-5, rdep-11 y rdep-12: de enero a junio en el RUC A y de
  -- julio a diciembre en el B. El saldo de antes del sistema va solo en A
  -- (donde empezó el año); el SRI-GP y lo de A como otro empleador, solo en
  -- B (donde terminó, que retuvo con el año completo); el establecimiento
  -- es el de su sucursal en cada RUC, y cada RUC tiene su 001.
  insert into public.legal_entities (legal_name, ruc, keeps_books, regime)
  values ('CI 10c B', '9900000050001', true, 'general') returning id into v_le2;
  insert into public.branches (legal_entity_id, name, address, city, labor_region)
  values (v_le2, 'CI 10c B', 'Calle 10', 'Quito', 'sierra') returning id into v_br2;
  -- El mismo código que la matriz del RUC A: cada RUC numera los suyos.
  insert into public.sri_establishments (branch_id, code, address)
  values (v_br2, (select code from public.sri_establishments where branch_id = v_main), 'Matriz B');
  if (select legal_entity_id from public.sri_establishments where branch_id = v_br2) is distinct from v_le2 then
    raise exception 'rdep-12: el establecimiento no tomó el RUC de su sucursal';
  end if;
  -- Otro código en B, para saber de qué sucursal sale cada anexo (rdep-11).
  update public.sri_establishments set code = '009' where branch_id = v_br2;
  v_e3 := pg_temp.mk_emp('R10cTraslado', '9900001103', date '1990-01-01', date '2024-01-02', 1000);
  update public.employee_payroll set ir_year = 2025, ir_personal_expenses = 2000 where employee_id = v_e3;
  for v_m in 1 .. 6 loop
    perform pg_temp.slip_lines(v_e3, make_date(2025, v_m, 1), 'closed', jsonb_build_array(
      jsonb_build_object('c', 'salary', 'a', 1000),
      jsonb_build_object('c', 'iess_personal', 's', 'deduction', 'a', 94.50),
      jsonb_build_object('c', 'income_tax', 's', 'deduction', 'a', 10)));
  end loop;
  set local session_replication_role = replica;
  insert into public.employee_branch_history (employee_id, branch_id, legal_entity_id, labor_region, valid_until)
  values (v_e3, v_main, v_entity, 'sierra', date '2025-06-30');
  update public.employees set branch_id = v_br2 where id = v_e3;
  set local session_replication_role = origin;
  for v_m in 7 .. 12 loop
    perform pg_temp.slip_lines(v_e3, make_date(2025, v_m, 1), 'closed', jsonb_build_array(
      jsonb_build_object('c', 'salary', 'a', 1000),
      jsonb_build_object('c', 'iess_personal', 's', 'deduction', 'a', 94.50),
      jsonb_build_object('c', 'income_tax', 's', 'deduction', 'a', 10)));
  end loop;
  v_r := public.save_employee_tax_year(jsonb_build_object('employee_id', v_e3, 'year', 2025,
           'opening_gross', 500, 'gp_health', 2000));
  select r into v_row from jsonb_array_elements(public.rdep_dataset(v_entity, 2025)->'rows') r
   where (r->>'employee_id')::uuid = v_e3;
  if (v_row->'amounts'->>'suelSal')::numeric <> 6500 or (v_row->'amounts'->>'deducSalud')::numeric <> 0
     or (v_row->'amounts'->>'intGrabGen')::numeric <> 0 or (v_row->'amounts'->>'valRet')::numeric <> 60
     or v_row->>'establishment' <> (select code from public.sri_establishments where branch_id = v_main) then
    raise exception 'rdep-4: el anexo del RUC A no cuadra: %', v_row;
  end if;
  v_d := public.rdep_dataset(v_le2, 2025);
  select r into v_row from jsonb_array_elements(v_d->'rows') r where (r->>'employee_id')::uuid = v_e3;
  if (v_row->'amounts'->>'suelSal')::numeric <> 6000 or (v_row->'amounts'->>'deducSalud')::numeric <> 2000
     or (v_row->'amounts'->>'intGrabGen')::numeric <> 6000
     or (v_row->'amounts'->>'aporPerIessConOtrosEmpls')::numeric <> 567
     or (v_row->'amounts'->>'valRetAsuOtrosEmpls')::numeric <> 60 or (v_row->'amounts'->>'valRet')::numeric <> 60
     or v_row->>'establishment' <> '009' or jsonb_array_length(v_d->'blockers') <> 0 then
    raise exception 'rdep-5: el anexo del RUC B no consolidó el año: % / %', v_row, v_d->'blockers';
  end if;

  -- rdep-8, seg-2, seg-3, mdt-1, rdep-9 y mdt-8 con el anexo de B: devolver
  -- y recalcular dejan sin archivo; presentar pide el archivo de lo
  -- aprobado; presentado, lo guardado se entrega tal cual; y una corrección
  -- en borrador deja cambiar los datos del IR.
  v_r := public.compliance_filing_calculate(jsonb_build_object('kind', 'sri_rdep', 'legal_entity_id', v_le2,
           'period_start', '2025-01-01'));
  v_f := (v_r->>'id')::uuid;
  if v_f is null then raise exception 'rdep-8: no se calculó el anexo de B: %', v_r; end if;
  v_r := public.compliance_filing_advance(jsonb_build_object('id', v_f, 'action', 'review'));
  perform pg_temp.as_user(v_b);
  v_r := public.compliance_filing_advance(jsonb_build_object('id', v_f, 'action', 'approve'));
  if v_r->>'ok' is distinct from 'true' then raise exception 'seg-2: no se aprobó el anexo de B: %', v_r; end if;
  v_r := public.compliance_filing_store_file(v_f, jsonb_build_object('sha256', repeat('c', 64), 'content', '<viejo/>'));
  v_r := public.compliance_filing_advance(jsonb_build_object('id', v_f, 'action', 'return', 'reason', 'faltó algo'));
  if v_r->>'ok' is distinct from 'true'
     or (select content_sha256 from public.compliance_filing_payloads where filing_id = v_f) is not null then
    raise exception 'seg-2: devolver dejó la huella del archivo viejo: %', v_r;
  end if;
  perform pg_temp.as_user(v_a);
  v_r := public.compliance_filing_advance(jsonb_build_object('id', v_f, 'action', 'review'));
  perform pg_temp.as_user(v_b);
  v_r := public.compliance_filing_advance(jsonb_build_object('id', v_f, 'action', 'approve'));
  v_r := public.compliance_filing_store_file(v_f, jsonb_build_object('sha256', repeat('c', 64), 'content', '<viejo/>'));
  perform pg_temp.as_user(v_a);
  v_r := public.compliance_filing_advance(jsonb_build_object('id', v_f, 'action', 'return', 'reason', 'otra vez'));
  -- Recalcular un borrador con un archivo guardado (por si quedara uno) lo borra.
  update public.compliance_filing_payloads set content = '<viejo/>', content_sha256 = repeat('c', 64)
   where filing_id = v_f;
  v_r := public.compliance_filing_calculate(jsonb_build_object('kind', 'sri_rdep', 'legal_entity_id', v_le2,
           'period_start', '2025-01-01'));
  if (select content from public.compliance_filing_payloads where filing_id = v_f) is not null then
    raise exception 'mdt-1: recalcular dejó el archivo de otros datos';
  end if;
  v_r := public.compliance_filing_advance(jsonb_build_object('id', v_f, 'action', 'review'));
  perform pg_temp.as_user(v_b);
  v_r := public.compliance_filing_advance(jsonb_build_object('id', v_f, 'action', 'approve'));
  insert into public.compliance_receipts (filing_id, file_path, file_name, mime, size_bytes, status)
  values (v_f, 'ci/' || v_f || '/rdep.pdf', 'rdep.pdf', 'application/pdf', 10, 'clean') returning id into v_x;
  v_r := public.compliance_filing_advance(jsonb_build_object('id', v_f, 'action', 'file', 'filed_on',
           (now() at time zone 'America/Guayaquil')::date, 'reference', 'CI-10C', 'receipt_id', v_x));
  if v_r->>'error' is distinct from 'invalid_state' then
    raise exception 'seg-3: se marcó presentado un anexo sin el archivo de lo aprobado: %', v_r;
  end if;
  v_r := public.compliance_filing_store_file(v_f, jsonb_build_object('sha256', repeat('d', 64), 'content', '<nuevo/>'));
  v_r := public.compliance_filing_advance(jsonb_build_object('id', v_f, 'action', 'file', 'filed_on',
           (now() at time zone 'America/Guayaquil')::date, 'reference', 'CI-10C', 'receipt_id', v_x));
  if v_r->>'ok' is distinct from 'true' then raise exception 'seg-3: con el archivo no se presentó: %', v_r; end if;
  v_r := public.compliance_filing_export(jsonb_build_object('id', v_f, 'reason', 'bajar lo presentado'));
  if v_r->>'stored_content' is distinct from '<nuevo/>' or v_r->>'stored_sha256' is distinct from repeat('d', 64) then
    raise exception 'mdt-8: lo presentado no se entregó tal cual: %', v_r;
  end if;
  perform pg_temp.as_user(v_a);
  if public.save_employee_tax_year(jsonb_build_object('employee_id', v_e3, 'year', 2025, 'gp_health', 2000))->>'error'
       is distinct from 'invalid_state' then
    raise exception 'rdep-8: se cambiaron los datos del IR de un anexo presentado';
  end if;
  v_r := public.compliance_filing_correct(jsonb_build_object('id', v_f, 'reason', 'corregir el SRI-GP'));
  if v_r->>'ok' is distinct from 'true' then raise exception 'rdep-8: no se abrió la corrección: %', v_r; end if;
  v_r := public.save_employee_tax_year(jsonb_build_object('employee_id', v_e3, 'year', 2025, 'gp_health', 2000,
           'opening_gross', 500));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'rdep-8: con la corrección en borrador no se pudo cambiar los datos del IR: %', v_r;
  end if;

  -- seg-1 y seg-5: sin hr.sensitive las filas llegan sin lo de salud, y
  -- leerlas deja huella; por REST nada se lee con un módulo apagado.
  set local session_replication_role = replica;
  insert into public.employee_sensitive (employee_id, disability, disability_pct) values (v_e3, true, 40)
  on conflict (employee_id) do update set disability = true, disability_pct = 40;
  set local session_replication_role = origin;
  v_r := public.compliance_filing_calculate(jsonb_build_object('kind', 'sri_rdep', 'legal_entity_id', v_le2,
           'period_start', '2025-01-01'));
  v_x := (v_r->>'id')::uuid;
  v_u := pg_temp.mk_member(pg_temp.mk_role(array['payroll.review']), null, null, '9900001199', true);
  perform pg_temp.as_user(v_u);
  v_r := public.compliance_filing_detail(jsonb_build_object('id', v_x));
  if v_r->>'ok' is distinct from 'true' or (v_r->'rows'->0) ? 'disabilityType' or (v_r->'rows'->0) ? 'disabilityPct'
     or not exists (select 1 from public.audit_log where action = 'payroll.filing.rows_read' and target_id = v_x::text) then
    raise exception 'seg-1: sin hr.sensitive se vio lo de salud o la lectura no dejó huella: %', v_r->'rows';
  end if;
  perform pg_temp.as_user(v_a);
  v_r := public.compliance_filing_detail(jsonb_build_object('id', v_x));
  if (v_r->'rows'->0->>'disabilityType') is distinct from '02' then
    raise exception 'seg-1: con hr.sensitive no se vio el tipo de discapacidad: %', v_r->'rows';
  end if;
  update public.module_switches set enabled = false where key = 'module_declaraciones';
  perform pg_temp.as_user(v_u);
  set local role authenticated;
  select count(*) into v_m from public.compliance_filings;
  reset role;
  if v_m <> 0 then raise exception 'seg-1: con el módulo apagado se leyeron declaraciones por REST'; end if;
  update public.module_switches set enabled = true where key = 'module_declaraciones';

  -- critic-6: «Mis formularios 107» lee la versión vigente del anexo: si la
  -- corrección aprobada ya no trae a la persona, no le ofrece ese año.
  set local session_replication_role = replica;
  update public.compliance_filing_payloads set dataset = jsonb_build_object('rows', '[]'::jsonb) where filing_id = v_x;
  update public.compliance_filings set status = 'approved' where id = v_x;
  set local session_replication_role = origin;
  v_u := gen_random_uuid();
  insert into auth.users (id, email) values (v_u, 'c6-' || v_u || '@ci.test');
  update public.employees set user_id = v_u where id = v_e3;
  perform pg_temp.as_user(v_u);
  if public.my_tax_certificates()->'years' <> '[]'::jsonb then
    raise exception 'critic-6: se ofreció un 107 que la versión vigente del anexo ya no trae: %', public.my_tax_certificates();
  end if;

  -- rdep-14: con discapacidad o como sustituto, el porcentaje del carné va
  -- desde el mínimo de la tabla; si llega por debajo, el anexo se bloquea.
  perform pg_temp.as_user(v_a);
  v_r := public.save_employee_sensitive(jsonb_build_object('employee_id', v_e2, 'disability', true,
           'disability_pct', 10));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'rdep-14: se guardó una discapacidad con 10 %%: %', v_r;
  end if;
  set local session_replication_role = replica;
  insert into public.employee_sensitive (employee_id, disability, disability_pct) values (v_e2, true, 0)
  on conflict (employee_id) do update set disability = true, disability_pct = 0;
  set local session_replication_role = origin;
  if not exists (select 1 from jsonb_array_elements_text(public.rdep_dataset(v_entity, 2025)->'blockers') b
                  where b like '%R10cGastos le falta un dato%') then
    raise exception 'rdep-14: una discapacidad con 0 %% no bloqueó el anexo';
  end if;

  -- rdep-7: en Galápagos el tope de la rebaja se multiplica por el IPCEG.
  insert into public.branches (legal_entity_id, name, address, city, labor_region)
  values (v_entity, 'CI 10c Galápagos', 'Calle 11', 'Puerto Ayora', 'insular') returning id into v_gal;
  v_e4 := pg_temp.mk_emp('R10cIslas', '9900001104', date '1990-01-01', date '2024-01-02', 1000);
  set local session_replication_role = replica;
  update public.employees set branch_id = v_gal where id = v_e4;
  set local session_replication_role = origin;
  v_base := public.ir_personal_expense_rebate(v_e, 1000000, date '2026-01-01', date '2026-12-31');
  v_ins := public.ir_personal_expense_rebate(v_e4, 1000000, date '2026-01-01', date '2026-12-31');
  if (v_ins->>'rebate')::numeric <> round((v_ins->>'baskets')::numeric * public.legal_num('family_basket', date '2026-01-01')
                                         * public.legal_num('ipceg_index', date '2026-01-01', 'EC-insular')
                                         * public.legal_num('ir_personal_expense_rebate_pct', date '2026-01-01') / 100, 2)
     or (v_ins->>'rebate')::numeric <= (v_base->>'rebate')::numeric then
    raise exception 'rdep-7: la rebaja en Galápagos no usó el IPCEG: % / %', v_ins, v_base;
  end if;
  -- critic-3: la liquidación pagada en el año, en sus casillas: los décimos
  -- en los suyos, las vacaciones gravadas y el desahucio como no renta.
  v_e4 := pg_temp.mk_emp('R10cSalida', '9900001105', date '1990-01-01', date '2024-01-02', 1000);
  for v_m in 1 .. 6 loop
    perform pg_temp.slip_lines(v_e4, make_date(2025, v_m, 1), 'closed', jsonb_build_array(
      jsonb_build_object('c', 'salary', 'a', 1000),
      jsonb_build_object('c', 'iess_personal', 's', 'deduction', 'a', 94.50)));
  end loop;
  set local session_replication_role = replica;
  update public.employees set status = 'terminated', terminated_on = date '2025-06-30' where id = v_e4;
  insert into public.employee_terminations (employee_id, terminated_on, cause, status, paid_on, snapshot)
  values (v_e4, date '2025-06-30', 'resignation', 'paid', date '2025-07-05', '{"hired_on": "2024-01-02"}')
  returning id into v_x;
  insert into public.employee_termination_lines (termination_id, position, concept, side, amount, formula)
  values (v_x, 1, 'd13_proportional', 'income', 100, 'sintético'), (v_x, 2, 'd14_proportional', 'income', 50, 'sintético'),
         (v_x, 3, 'vacation_unused', 'income', 200, 'sintético'), (v_x, 4, 'desahucio', 'income', 300, 'sintético');
  set local session_replication_role = origin;
  select r into v_row from jsonb_array_elements(public.rdep_dataset(v_entity, 2025)->'rows') r
   where (r->>'employee_id')::uuid = v_e4;
  if (v_row->'amounts'->>'suelSal')::numeric <> 6000 or (v_row->'amounts'->>'decimTer')::numeric <> 100
     or (v_row->'amounts'->>'decimCuar')::numeric <> 50 or (v_row->'amounts'->>'sobSuelComRemu')::numeric <> 200
     or (v_row->'amounts'->>'otrosIngRenGrav')::numeric <> 300
     or (v_row->'amounts'->>'ingGravConEsteEmpl')::numeric <> 6200 then
    raise exception 'critic-3: la liquidación no quedó en sus casillas del anexo: %', v_row->'amounts';
  end if;
  raise notice 'G14b revisión: anexo, archivo y lo sensible (10c): OK';
end $$;
rollback;

-- 10d) La revisión adversarial de G14b, Salarios en Línea: la jornada del
--      periodo (mdt-5), los meses de antes del sistema y los «décimos de
--      meses anteriores» (mdt-2), los décimos de la liquidación en el
--      periodo de sus fechas y por el RUC del día de la salida (mdt-2,
--      mdt-4), el décimo acumulado que cruzó de región (mdt-3), el código
--      sectorial (mdt-7) y la codificación del encabezado (mdt-6).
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
  v_entity uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_main   uuid := (select id from public.branches where is_default limit 1);
  v_a      uuid := pg_temp.mk_admin();
  v_b      uuid := pg_temp.mk_admin();
  v_le3    uuid;
  v_br3    uuid;
  v_e6     uuid;
  v_f      uuid;
  v_x      uuid;
  v_costa  uuid;
  v_e1     uuid;
  v_e2     uuid;
  v_e3     uuid;
  v_e4     uuid;
  v_e5     uuid;
  v_pos    uuid;
  v_t      uuid;
  v_s      uuid;
  v_m      int;
  v_r      jsonb;
  v_d      jsonb;
  v_row    jsonb;
  v_p      date;
begin
  update public.module_switches set enabled = true where key in ('module_rrhh', 'module_declaraciones');
  update public.legal_entities set ruc = '9900000010001' where id = v_entity;
  update public.branches set labor_region = 'sierra' where legal_entity_id = v_entity;
  perform pg_temp.as_user(v_a);
  perform public.save_compliance_template(jsonb_build_object('kind', 'mdt_d13_registration',
            'header_line', 'Cedula,Nombres,Apellidos,Genero,Dias laborados,Valor'));
  perform public.save_compliance_template(jsonb_build_object('kind', 'mdt_d14_registration',
            'header_line', 'Cedula,Nombres,Apellidos,Genero,Dias laborados,Valor'));

  -- mdt-5: la jornada es la de los roles del periodo (20 h), no la de la
  -- ficha de hoy (40 h); si cambió dentro del periodo, la del último y un aviso.
  v_e1 := pg_temp.mk_emp('R10dJornada', '9900001201', date '1990-01-01', date '2024-01-02', 482, 40);
  update public.employees set gender = 'F' where id = v_e1;
  for v_m in 0 .. 11 loop
    v_s := pg_temp.slip_lines(v_e1, (date '2024-12-01' + make_interval(months => v_m))::date, 'closed',
      jsonb_build_array(jsonb_build_object('c', 'salary', 'a', 241), jsonb_build_object('c', 'd13_monthly', 'a', 20.08)));
    set local session_replication_role = replica;
    update public.payroll_slips set snapshot = snapshot || '{"hours_per_week": 20}' where id = v_s;
    set local session_replication_role = origin;
  end loop;
  v_d := public.mdt_dataset('mdt_d13_registration', v_entity, date '2024-12-01', null);
  select r into v_row from jsonb_array_elements(v_d->'rows') r where (r->>'employee_id')::uuid = v_e1;
  if (v_row->>'partTime')::boolean is not true or (v_row->>'weeklyHours')::numeric <> 20
     or (v_row->>'days')::numeric <> 360 or (v_row->>'amount')::numeric <> 240.96 then
    raise exception 'mdt-5: la jornada no salió de los roles del periodo: %', v_row;
  end if;
  set local session_replication_role = replica;
  update public.payroll_slips set snapshot = snapshot || '{"hours_per_week": 30}'
   where employee_id = v_e1 and run_id in (select id from public.payroll_runs where period = date '2025-11-01');
  set local session_replication_role = origin;
  v_d := public.mdt_dataset('mdt_d13_registration', v_entity, date '2024-12-01', null);
  select r into v_row from jsonb_array_elements(v_d->'rows') r where (r->>'employee_id')::uuid = v_e1;
  if (v_row->>'weeklyHours')::numeric <> 30
     or not exists (select 1 from jsonb_array_elements_text(v_d->'warnings') w where w like '%R10dJornada cambió de jornada%') then
    raise exception 'mdt-5: un cambio de jornada en el periodo no se avisó o no tomó la del último rol: % / %', v_row, v_d->'warnings';
  end if;

  -- mdt-2: con ficha desde 2024 y roles solo desde marzo de 2025, el D13
  -- 2025 (dic-2024 a nov-2025) se bloquea; un rol con «décimos de meses
  -- anteriores» también.
  v_e2 := pg_temp.mk_emp('R10dAntes', '9900001202', date '1990-01-01', date '2024-01-02', 482);
  update public.employees set gender = 'M' where id = v_e2;
  for v_m in 3 .. 11 loop
    perform pg_temp.slip_lines(v_e2, make_date(2025, v_m, 1), 'closed',
      jsonb_build_array(jsonb_build_object('c', 'salary', 'a', 482), jsonb_build_object('c', 'd13_monthly', 'a', 40.17)));
  end loop;
  v_e3 := pg_temp.mk_emp('R10dPrevios', '9900001203', date '1990-01-01', date '2024-12-01', 482);
  update public.employees set gender = 'M' where id = v_e3;
  for v_m in 0 .. 11 loop
    perform pg_temp.slip_lines(v_e3, (date '2024-12-01' + make_interval(months => v_m))::date, 'closed',
      jsonb_build_array(jsonb_build_object('c', 'salary', 'a', 482), jsonb_build_object('c', 'd13_monthly', 'a', 40.17))
      || case when v_m = 11 then jsonb_build_array(jsonb_build_object('c', 'decimos_prior', 'a', 100)) else '[]'::jsonb end);
  end loop;
  v_d := public.mdt_dataset('mdt_d13_registration', v_entity, date '2024-12-01', null);
  if not exists (select 1 from jsonb_array_elements_text(v_d->'blockers') b
                  where b like 'CI R10dAntes trabajó en este periodo antes del sistema%')
     or not exists (select 1 from jsonb_array_elements_text(v_d->'blockers') b
                     where b like '%R10dPrevios%décimos de meses anteriores%') then
    raise exception 'mdt-2: lo de antes del sistema no bloqueó el registro: %', v_d->'blockers';
  end if;

  -- mdt-2 y mdt-4: quien sale el 10-dic-2025 con el D13 del periodo
  -- anterior sin pagar: ese valor va al D13 2025 (sus fechas) y el
  -- proporcional al D13 2026; la liquidación se encuentra por el RUC del día
  -- de la salida aunque su foto no tenga el RUC.
  v_e4 := pg_temp.mk_emp('R10dSalida', '9900001204', date '1990-01-01', date '2024-12-01', 480);
  update public.employees set gender = 'F' where id = v_e4;
  for v_m in 0 .. 12 loop
    v_s := pg_temp.slip_lines(v_e4, (date '2024-12-01' + make_interval(months => v_m))::date, 'closed',
      jsonb_build_array(jsonb_build_object('c', 'salary', 'a', 480),
                        jsonb_build_object('c', 'd13_provision', 's', 'employer', 'a', 40)));
  end loop;
  set local session_replication_role = replica;
  update public.payroll_slips set paid_days = 10 where id = v_s;
  set local session_replication_role = origin;
  set local session_replication_role = replica;
  update public.employees set status = 'terminated', terminated_on = date '2025-12-10' where id = v_e4;
  insert into public.employee_terminations (employee_id, terminated_on, cause, status, paid_on, snapshot)
  values (v_e4, date '2025-12-10', 'resignation', 'paid', date '2025-12-20',
          jsonb_build_object('hired_on', '2024-12-01', 'labor_region', 'sierra'))
  returning id into v_t;
  insert into public.employee_termination_lines (termination_id, position, concept, side, amount, formula, meta)
  values (v_t, 1, 'd13_previous', 'income', 480, 'sintético', '{"from": "2024-12-01", "to": "2025-11-30"}'),
         (v_t, 2, 'd13_proportional', 'income', 13.33, 'sintético', '{"from": "2025-12-01", "to": "2025-12-10"}');
  set local session_replication_role = origin;
  v_d := public.mdt_dataset('mdt_d13_registration', v_entity, date '2024-12-01', null);
  select r into v_row from jsonb_array_elements(v_d->'rows') r where (r->>'employee_id')::uuid = v_e4;
  if (v_row->>'amount')::numeric <> 480 or (v_row->>'days')::numeric <> 360
     or exists (select 1 from jsonb_array_elements_text(v_d->'blockers') b where b like '%R10dSalida%') then
    raise exception 'mdt-2: el D13 del periodo anterior de la liquidación no entró en su periodo: % / %', v_row, v_d->'blockers';
  end if;
  v_d := public.mdt_dataset('mdt_d13_registration', v_entity, date '2025-12-01', null);
  select r into v_row from jsonb_array_elements(v_d->'rows') r where (r->>'employee_id')::uuid = v_e4;
  if (v_row->>'amount')::numeric <> 13.33 or (v_row->>'days')::numeric <> 10
     or exists (select 1 from jsonb_array_elements_text(v_d->'blockers') b where b like '%R10dSalida%') then
    raise exception 'mdt-4: el proporcional de la liquidación no entró en el D13 2026: % / %', v_row, v_d->'blockers';
  end if;

  -- critic-4: un registro del ministerio se presenta desde que abre su
  -- ventana (un RUC limpio, con una persona del D13 completo).
  insert into public.legal_entities (legal_name, ruc, keeps_books, regime)
  values ('CI 10d C', '9900000080001', true, 'general') returning id into v_le3;
  insert into public.branches (legal_entity_id, name, address, city, labor_region)
  values (v_le3, 'CI 10d C', 'Calle 17', 'Quito', 'sierra') returning id into v_br3;
  v_e6 := pg_temp.mk_emp('R10dVentana', '9900001206', date '1990-01-01', date '2024-01-02', 480);
  set local session_replication_role = replica;
  update public.employees set branch_id = v_br3, gender = 'F' where id = v_e6;
  set local session_replication_role = origin;
  for v_m in 0 .. 11 loop
    perform pg_temp.slip_lines(v_e6, (date '2024-12-01' + make_interval(months => v_m))::date, 'closed',
      jsonb_build_array(jsonb_build_object('c', 'salary', 'a', 480), jsonb_build_object('c', 'd13_monthly', 'a', 40)));
  end loop;
  v_r := public.compliance_filing_calculate(jsonb_build_object('kind', 'mdt_d13_registration', 'legal_entity_id', v_le3,
           'year', 2025));
  v_f := (v_r->>'id')::uuid;
  if v_f is null or jsonb_array_length((select blockers from public.compliance_filings where id = v_f)) <> 0 then
    raise exception 'critic-4: no se calculó el D13 limpio de C: % / %', v_r,
      (select blockers from public.compliance_filings where id = v_f);
  end if;
  set local session_replication_role = replica;
  insert into public.compliance_obligations (legal_entity_id, kind, period_start, period_end, due_on, nominal_due_on,
                                             opens_on, rule, status)
  values (v_le3, 'mdt_d13_registration', date '2024-12-01', date '2025-11-30', date '2026-02-20', date '2026-02-20',
          date '2026-01-15', '{}'::jsonb, 'pending')
  on conflict on constraint compliance_obligations_key do update set opens_on = date '2026-01-15', status = 'pending',
    done_on = null;
  set local session_replication_role = origin;
  v_r := public.compliance_filing_advance(jsonb_build_object('id', v_f, 'action', 'review'));
  perform pg_temp.as_user(v_b);
  v_r := public.compliance_filing_advance(jsonb_build_object('id', v_f, 'action', 'approve'));
  v_r := public.compliance_filing_store_file(v_f, jsonb_build_object('sha256', repeat('e', 64), 'content', 'Cedula'));
  insert into public.compliance_receipts (filing_id, file_path, file_name, mime, size_bytes, status)
  values (v_f, 'ci/' || v_f || '/mdt.pdf', 'mdt.pdf', 'application/pdf', 10, 'clean') returning id into v_x;
  if (public.compliance_filing_detail(jsonb_build_object('id', v_f))->'filing'->>'opens_on') is distinct from '2026-01-15' then
    raise exception 'critic-4: el detalle no dice desde cuándo se puede presentar';
  end if;
  v_r := public.compliance_filing_advance(jsonb_build_object('id', v_f, 'action', 'file', 'filed_on', '2025-12-10',
           'reference', 'CI-MDT-1', 'receipt_id', v_x));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'critic-4: se presentó un registro antes de que abra su ventana: %', v_r;
  end if;
  v_r := public.compliance_filing_advance(jsonb_build_object('id', v_f, 'action', 'file', 'filed_on', '2026-01-20',
           'reference', 'CI-MDT-1', 'receipt_id', v_x));
  if v_r->>'ok' is distinct from 'true' then raise exception 'critic-4: dentro de la ventana no se presentó: %', v_r; end if;
  perform pg_temp.as_user(v_a);
  -- hist-8: quien tiene roles en el periodo lo dicen sus roles: con el D13
  -- en cada rol no hay un pago aparte aunque la ficha diga «acumulado».
  set local session_replication_role = replica;
  update public.employee_payroll set d13_mode = 'accumulated', decimos_request_on = date '2024-01-02'
   where employee_id = v_e6;
  set local session_replication_role = origin;
  if public.entity_accumulates(v_le3, 'd13', date '2024-12-01', date '2025-11-30') then
    raise exception 'hist-8: un periodo pagado mes a mes pidió un pago del décimo acumulado';
  end if;

  -- mdt-3: D14 acumulado de agosto de 2024 a febrero de 2025 en la Sierra y
  -- de marzo de 2025 a febrero de 2026 en la Costa, pagado todo en la Costa
  -- en febrero de 2026: ninguno de los dos registros lo registra solo.
  insert into public.branches (legal_entity_id, name, address, city, labor_region)
  values (v_entity, 'CI 10d Costa', 'Calle 12', 'Guayaquil', 'costa') returning id into v_costa;
  v_e5 := pg_temp.mk_emp('R10dRegion', '9900001205', date '1990-01-01', date '2024-08-01', 482);
  update public.employees set gender = 'M' where id = v_e5;
  for v_m in 0 .. 6 loop
    v_s := pg_temp.slip_lines(v_e5, (date '2024-08-01' + make_interval(months => v_m))::date, 'closed',
      jsonb_build_array(jsonb_build_object('c', 'salary', 'a', 482),
                        jsonb_build_object('c', 'd14_provision', 's', 'employer', 'a', 39.50)));
    set local session_replication_role = replica;
    update public.payroll_slips set snapshot = snapshot || '{"labor_scope": "EC-sierra"}' where id = v_s;
    set local session_replication_role = origin;
  end loop;
  set local session_replication_role = replica;
  insert into public.employee_branch_history (employee_id, branch_id, legal_entity_id, labor_region, valid_until)
  values (v_e5, v_main, v_entity, 'sierra', date '2025-02-28');
  update public.employees set branch_id = v_costa where id = v_e5;
  set local session_replication_role = origin;
  for v_m in 0 .. 11 loop
    v_p := (date '2025-03-01' + make_interval(months => v_m))::date;
    v_s := pg_temp.slip_lines(v_e5, v_p, 'closed', jsonb_build_array(jsonb_build_object('c', 'salary', 'a', 482))
      || case when v_m < 11 then jsonb_build_array(jsonb_build_object('c', 'd14_provision', 's', 'employer', 'a', 39.50))
              else jsonb_build_array(jsonb_build_object('c', 'd14_accumulated', 'a', 750.50)) end);
    set local session_replication_role = replica;
    update public.payroll_slips set snapshot = snapshot || '{"labor_scope": "EC-costa"}' where id = v_s;
    set local session_replication_role = origin;
  end loop;
  v_d := public.mdt_dataset('mdt_d14_registration', v_entity, date '2024-08-01', 'sierra');
  if not exists (select 1 from jsonb_array_elements_text(v_d->'blockers') b
                  where b like 'El décimo acumulado de CI R10dRegion se pagó en otro RUC, otra región u otro periodo%') then
    raise exception 'mdt-3: el D14 de la Sierra pagado en la Costa no bloqueó el registro de la Sierra: %', v_d->'blockers';
  end if;
  v_d := public.mdt_dataset('mdt_d14_registration', v_entity, date '2025-03-01', 'costa');
  if not exists (select 1 from jsonb_array_elements_text(v_d->'blockers') b
                  where b like 'El décimo acumulado de CI R10dRegion%') then
    raise exception 'mdt-3: el pago de la Costa con meses de la Sierra no bloqueó el registro de la Costa: %', v_d->'blockers';
  end if;

  -- mdt-7: con la columna de ocupación en el encabezado, el código sectorial
  -- es obligatorio; se pone desde el panel, se valida y no se borra solo.
  v_r := public.save_job_position(jsonb_build_object('name', 'CI Mesero 10d'));
  v_pos := (v_r->>'id')::uuid;
  update public.employees set position_id = v_pos where id = v_e1;
  perform public.save_compliance_template(jsonb_build_object('kind', 'mdt_d13_registration',
            'header_line', 'Cédula,Nombres,Apellidos,Género,Ocupación,Días laborados,Valor', 'encoding', 'utf-8'));
  if (select encoding from public.compliance_templates where kind = 'mdt_d13_registration') <> 'utf-8'
     or public.save_compliance_template(jsonb_build_object('kind', 'mdt_d13_registration',
          'header_line', 'Cedula,Valor', 'encoding', 'latin9'))->>'error' is distinct from 'invalid_input' then
    raise exception 'mdt-6: la codificación del encabezado no se guardó o no se validó';
  end if;
  if not exists (select 1 from jsonb_array_elements_text(
                   public.mdt_dataset('mdt_d13_registration', v_entity, date '2024-12-01', null)->'blockers') b
                  where b like 'Falta el código sectorial%R10dJornada%') then
    raise exception 'mdt-7: sin código sectorial y con la columna de ocupación, el registro no se bloqueó';
  end if;
  if public.save_job_position(jsonb_build_object('id', v_pos, 'sectoral_code', '1101,111111112'))->>'error'
       is distinct from 'invalid_input' then
    raise exception 'mdt-7: se guardó un código sectorial con comas';
  end if;
  v_r := public.save_job_position(jsonb_build_object('id', v_pos, 'sectoral_code', '1101111111123'));
  perform public.save_job_position(jsonb_build_object('name', 'ci mesero 10d'));
  if v_r->>'ok' is distinct from 'true'
     or (select sectoral_code from public.job_positions where id = v_pos) is distinct from '1101111111123'
     or not exists (select 1 from public.audit_log where action = 'hr.job_position_saved' and target_id = v_pos::text
                       and detail->>'sectoral_code_to' = '1101111111123') then
    raise exception 'mdt-7: el código sectorial no se guardó, se borró al repetir el nombre o no dejó huella';
  end if;
  if exists (select 1 from jsonb_array_elements_text(
               public.mdt_dataset('mdt_d13_registration', v_entity, date '2024-12-01', null)->'blockers') b
              where b like 'Falta el código sectorial%R10dJornada%') then
    raise exception 'mdt-7: con el código sectorial el registro sigue bloqueado';
  end if;
  -- critic-3 y mdt-5: las utilidades, con los días, las cargas, el valor y la
  -- jornada de su línea.
  set local session_replication_role = replica;
  insert into public.profit_sharing_runs (legal_entity_id, fiscal_year, profit_base, profit_source_note, status)
  values (v_entity, 2025, 10000, 'Formulario 101 de prueba', 'approved') returning id into v_t;
  insert into public.profit_sharing_lines (run_id, employee_id, snapshot, days_worked, dependents, share_total)
  values (v_t, v_e1, '{"first_names": "CI", "last_names": "R10dJornada", "hours_per_week": 20}', 360, 2, 500);
  set local session_replication_role = origin;
  select r into v_row from jsonb_array_elements(
    public.mdt_dataset('mdt_profit_sharing_registration', v_entity, date '2025-01-01', null)->'rows') r
   where (r->>'employee_id')::uuid = v_e1;
  if (v_row->>'days')::numeric <> 360 or (v_row->>'dependents')::int <> 2 or (v_row->>'amount')::numeric <> 500
     or (v_row->>'weeklyHours')::numeric <> 20 or (v_row->>'partTime')::boolean is not true then
    raise exception 'critic-3: la fila de utilidades no cuadra: %', v_row;
  end if;
  raise notice 'G14b revisión: Salarios en Línea (10d): OK';
end $$;
rollback;
