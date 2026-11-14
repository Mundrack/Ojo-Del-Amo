-- =====================================================================
-- Sonda nomina-1 · revisión del 29-oct, lente «Nómina (RRHH)»
--
-- Los casos N-1…N-3 y N-5…N-12 del plan maestro (§6.3) contra
-- payroll_calculate_slip, rubro por rubro, con personas sintéticas
-- «PRUEBA …». El valor esperado de cada rubro está calculado a mano en
-- sondas/esperados-nomina.csv (aritmética exacta, centavos por rubro).
--
-- Se corre SOLO con:
--   node ../herramientas-claude/sonda-rollback.mjs docs/dueno/informes/revision-2026-10-29/sondas/nomina-1.sql
-- La transacción se deshace siempre. No muestra datos de la base: solo las
-- personas que crea (sin nombres en la salida).
-- =====================================================================

create temp table res (ord serial, caso text, rubro text, esperado numeric, sistema numeric);

create or replace function pg_temp.mk(p_last text, p_id text, p_birth date, p_hired date, p_salary numeric,
                                      p_hours numeric default 40)
returns uuid language plpgsql as $$
declare v uuid;
begin
  insert into public.employees (branch_id, first_names, last_names, id_number, birth_date, hired_on)
  values ((select id from public.branches where is_default limit 1), 'PRUEBA', p_last, p_id, p_birth, p_hired)
  returning id into v;
  insert into public.employee_payroll (employee_id, base_salary, hours_per_week) values (v, p_salary, p_hours);
  return v;
end $$;

create or replace function pg_temp.day(p_emp uuid, p_day date, p_from time, p_to time)
returns void language sql as $$
  insert into public.time_entries (employee_id, branch_id, clock_in, clock_out, source)
  values (p_emp, (select branch_id from public.employees where id = p_emp),
          (p_day + p_from) at time zone 'America/Guayaquil',
          (case when p_to <= p_from then p_day + 1 else p_day end + p_to) at time zone 'America/Guayaquil', 'manual');
$$;

create or replace function pg_temp.run(p_period date)
returns uuid language plpgsql as $$
declare v uuid;
begin
  select id into v from public.payroll_runs where period = p_period;
  if v is null then
    insert into public.payroll_runs (period) values (p_period) returning id into v;
  end if;
  return v;
end $$;

create or replace function pg_temp.slip(p_run uuid, p_emp uuid)
returns uuid language plpgsql as $$
declare v uuid;
begin
  delete from public.payroll_slips where run_id = p_run and employee_id = p_emp;
  perform public.payroll_calculate_slip(p_run, p_emp);
  select id into v from public.payroll_slips where run_id = p_run and employee_id = p_emp;
  return v;
end $$;

create or replace function pg_temp.ln(p_slip uuid, p_concept text)
returns numeric language sql as $$
  select coalesce(sum(amount), 0) from public.payroll_lines where slip_id = p_slip and concept = p_concept;
$$;

-- Guarda «esperado frente a sistema» de cada rubro de la lista: las líneas
-- del rol por su concepto y los totales del rol por su nombre.
create or replace function pg_temp.cmp(p_caso text, p_slip uuid, p_exp jsonb)
returns void language plpgsql as $$
declare r record; s public.payroll_slips%rowtype; v numeric;
begin
  select * into s from public.payroll_slips where id = p_slip;
  for r in select e.key, (e.value #>> '{}')::numeric as val, e.ord
             from jsonb_each(p_exp) with ordinality e(key, value, ord) order by e.ord loop
    v := case r.key when 'dias' then s.paid_days when 'bruto' then s.gross when 'base_ir' then s.taxable
                    when 'ir' then s.income_tax when 'ingresos' then s.income_total
                    when 'descuentos' then s.deduction_total when 'neto' then s.net
                    when 'costo' then s.employer_cost
                    when 'bloqueos' then jsonb_array_length(s.blockers)
                    when 'avisos' then jsonb_array_length(s.warnings)
                    else pg_temp.ln(p_slip, r.key) end;
    insert into res (caso, rubro, esperado, sistema) values (p_caso, r.key, r.val, v);
  end loop;
end $$;

-- Una sesión simulada del dueño (como verificar-rrhh.sql: aal2 con su app).
create or replace function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
declare v_factor uuid; v_session uuid;
begin
  select f.id into v_factor from auth.mfa_factors f where f.user_id = p_uid and f.status = 'verified' limit 1;
  if v_factor is null then
    v_factor := gen_random_uuid();
    insert into auth.mfa_factors (id, user_id, friendly_name, factor_type, status, created_at, updated_at)
    values (v_factor, p_uid, 'PRUEBA ' || v_factor, 'totp', 'verified', now() - interval '48 hours', now());
  end if;
  select s.id into v_session from auth.sessions s where s.user_id = p_uid and s.factor_id = v_factor limit 1;
  if v_session is null then
    v_session := gen_random_uuid();
    insert into auth.sessions (id, user_id, created_at, updated_at, factor_id, aal)
    values (v_session, p_uid, now(), now(), v_factor, 'aal2');
  end if;
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2',
    'session_id', v_session,
    'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', floor(extract(epoch from now()))),
                            json_build_object('method', 'password', 'timestamp', floor(extract(epoch from now())))))::text,
    true);
end $$;

-- N-1 · Mesero de libro (diciembre de 2026): 482, más de 2 años, décimos y
-- fondos mensuales; 10 h suplementarias, 8 h un sábado y 20 h nocturnas.
do $$
declare v_e uuid; v_s uuid; i int;
begin
  v_e := pg_temp.mk('N1 Mesero', '9911100001', date '1995-01-01', date '2024-10-01', 482);
  for i in 0..4 loop perform pg_temp.day(v_e, date '2026-12-07' + i, '08:00', '18:00'); end loop;
  perform pg_temp.day(v_e, date '2026-12-14', '19:00', '03:00');
  perform pg_temp.day(v_e, date '2026-12-15', '19:00', '03:00');
  perform pg_temp.day(v_e, date '2026-12-16', '15:00', '23:00');
  perform pg_temp.day(v_e, date '2026-12-19', '08:00', '16:00');
  v_s := pg_temp.slip(pg_temp.run(date '2026-12-01'), v_e);
  perform pg_temp.cmp('N-1', v_s, '{"dias":30,"salary":482.00,"supplementary":30.13,"extraordinary":32.13,
    "night_surcharge":10.04,"bruto":554.30,"iess_personal":52.38,"d13_monthly":46.19,"d14_monthly":40.17,
    "reserve_fund_monthly":46.17,"ir":0,"neto":634.45,"iess_employer":61.80,"iece":2.77,"secap":2.77,
    "vacation_provision":23.10,"costo":777.27,"bloqueos":0}');
end $$;

-- N-2 · Solo el SBU (octubre de 2026), décimos y fondos mensuales; y con
-- décimos acumulados y fondos al IESS (el mismo costo, otro neto).
do $$
declare v_e uuid; v_s uuid;
begin
  v_e := pg_temp.mk('N2 Basico', '9911100002', date '1995-01-01', date '2024-01-01', 482);
  v_s := pg_temp.slip(pg_temp.run(date '2026-10-01'), v_e);
  perform pg_temp.cmp('N-2', v_s, '{"dias":30,"salary":482.00,"bruto":482.00,"iess_personal":45.55,
    "d13_monthly":40.17,"d14_monthly":40.17,"reserve_fund_monthly":40.15,"ir":0,"neto":556.94,
    "iess_employer":53.74,"iece":2.41,"secap":2.41,"vacation_provision":20.08,"costo":681.13,"bloqueos":0}');
  update public.employee_payroll set d13_mode = 'accumulated', d14_mode = 'accumulated',
         reserve_fund_mode = 'accumulated', decimos_request_on = date '2024-01-10' where employee_id = v_e;
  v_s := pg_temp.slip(pg_temp.run(date '2026-10-01'), v_e);
  perform pg_temp.cmp('N-2b', v_s, '{"d13_provision":40.17,"d14_provision":40.17,"reserve_fund_iess":40.15,
    "neto":436.45,"costo":681.13}');
end $$;

-- N-3 · IR con 2.000 al mes (diciembre, enero a noviembre fuera del
-- sistema): 816,28 al año → 68,02; con 3.000 de gastos, 23,02; con un bono
-- de 1.000 en el mes, 176,68. Y el mismo caso en octubre (3 meses que quedan).
do $$
declare v_e uuid; v_s uuid; v_run uuid := pg_temp.run(date '2026-12-01');
begin
  v_e := pg_temp.mk('N3 Renta', '9911100003', date '1985-01-01', date '2020-01-01', 2000);
  v_s := pg_temp.slip(v_run, v_e);
  perform pg_temp.cmp('N-3a dic', v_s, '{"bruto":2000.00,"iess_personal":189.00,"base_ir":1811.00,"ir":68.02}');
  update public.employee_payroll set ir_personal_expenses = 3000 where employee_id = v_e;
  v_s := pg_temp.slip(v_run, v_e);
  perform pg_temp.cmp('N-3b dic', v_s, '{"ir":23.02}');
  update public.employee_payroll set ir_personal_expenses = 0 where employee_id = v_e;
  insert into public.payroll_adjustments (run_id, employee_id, kind, amount, note) values (v_run, v_e, 'bonus', 1000, 'PRUEBA bono');
  v_s := pg_temp.slip(v_run, v_e);
  perform pg_temp.cmp('N-3c dic', v_s, '{"bonus":1000.00,"ir":176.68}');
  delete from public.payroll_adjustments where run_id = v_run and employee_id = v_e;
  v_s := pg_temp.slip(pg_temp.run(date '2026-10-01'), v_e);
  perform pg_temp.cmp('N-3d oct', v_s, '{"ir":68.02}');
  update public.employee_payroll set ir_personal_expenses = 3000 where employee_id = v_e;
  v_s := pg_temp.slip(pg_temp.run(date '2026-10-01'), v_e);
  perform pg_temp.cmp('N-3e oct', v_s, '{"ir":23.02}');
end $$;

-- N-5 · Jornada parcial de 20 h (241): mínimo y D14 proporcionales.
do $$
declare v_e uuid; v_s uuid;
begin
  v_e := pg_temp.mk('N5 Parcial', '9911100005', date '1995-01-01', date '2024-01-01', 241, 20);
  v_s := pg_temp.slip(pg_temp.run(date '2026-10-01'), v_e);
  perform pg_temp.cmp('N-5', v_s, '{"dias":30,"salary":241.00,"bruto":241.00,"iess_personal":22.77,
    "d13_monthly":20.08,"d14_monthly":20.08,"reserve_fund_monthly":20.08,"neto":278.47,"iess_employer":26.87,
    "iece":1.21,"secap":1.21,"vacation_provision":10.04,"costo":340.57,"bloqueos":0}');
  -- 240 con 20 h: bajo el mínimo proporcional (241) → bloquea.
  update public.employee_payroll set base_salary = 240 where employee_id = v_e;
  v_s := pg_temp.slip(pg_temp.run(date '2026-10-01'), v_e);
  perform pg_temp.cmp('N-5b 240', v_s, '{"bloqueos":1}');
end $$;

-- N-6 · Contrato eventual: SBU + 35 % del SBU (sin fondos: menos de un año).
do $$
declare v_e uuid; v_s uuid;
begin
  v_e := pg_temp.mk('N6 Eventual', '9911100006', date '1995-01-01', date '2026-06-01', 482);
  update public.employee_payroll set contract_type = 'eventual' where employee_id = v_e;
  v_s := pg_temp.slip(pg_temp.run(date '2026-10-01'), v_e);
  perform pg_temp.cmp('N-6', v_s, '{"dias":30,"salary":482.00,"temporary_surcharge":168.70,"bruto":650.70,
    "iess_personal":61.49,"d13_monthly":54.23,"d14_monthly":40.17,"reserve_fund_monthly":0,"ir":0,"neto":683.61,
    "iess_employer":72.55,"iece":3.25,"secap":3.25,"vacation_provision":27.11,"costo":851.26}');
end $$;

-- N-7 · Ingreso a mitad de mes (16 de octubre: 15 días comerciales); el 31
-- de un mes de 31 días (1 día); y el 16 de febrero (15 días).
do $$
declare v_e uuid; v_s uuid;
begin
  v_e := pg_temp.mk('N7 Mitad', '9911100007', date '1995-01-01', date '2026-10-16', 482);
  v_s := pg_temp.slip(pg_temp.run(date '2026-10-01'), v_e);
  perform pg_temp.cmp('N-7', v_s, '{"dias":15,"salary":241.00,"bruto":241.00,"iess_personal":22.77,
    "d13_monthly":20.08,"d14_monthly":20.08,"reserve_fund_monthly":0,"neto":258.39,"iess_employer":26.87,
    "iece":1.21,"secap":1.21,"vacation_provision":10.04,"costo":320.49}');
  v_e := pg_temp.mk('N7 Treintaiuno', '9911100071', date '1995-01-01', date '2026-10-31', 482);
  v_s := pg_temp.slip(pg_temp.run(date '2026-10-01'), v_e);
  perform pg_temp.cmp('N-7b 31-oct', v_s, '{"dias":1,"salary":16.07,"d14_monthly":1.34,"iess_personal":1.52,
    "d13_monthly":1.34,"neto":17.23}');
  v_e := pg_temp.mk('N7 Febrero', '9911100072', date '1995-01-01', date '2026-02-16', 482);
  v_s := pg_temp.slip(pg_temp.run(date '2026-02-01'), v_e);
  perform pg_temp.cmp('N-7c 16-feb', v_s, '{"dias":15,"salary":241.00,"d14_monthly":20.08}');
end $$;

-- N-8 · Fondos de reserva en el mes del aniversario (ingreso el 11-oct-2025:
-- del 11 al 30 = 20 de 30 días).
do $$
declare v_e uuid; v_s uuid;
begin
  v_e := pg_temp.mk('N8 Aniversario', '9911100008', date '1995-01-01', date '2025-10-11', 482);
  v_s := pg_temp.slip(pg_temp.run(date '2026-10-01'), v_e);
  perform pg_temp.cmp('N-8', v_s, '{"dias":30,"salary":482.00,"bruto":482.00,"iess_personal":45.55,
    "d13_monthly":40.17,"d14_monthly":40.17,"reserve_fund_monthly":26.77,"neto":543.56,"iess_employer":53.74,
    "iece":2.41,"secap":2.41,"vacation_provision":20.08,"costo":667.75}');
end $$;

-- N-9 · Nocturno y feriado: 4 h nocturnas dentro de la jornada (14-oct,
-- 15:00–23:00) y 3 h el feriado del 9-oct (09:00–12:00).
do $$
declare v_e uuid; v_s uuid;
begin
  v_e := pg_temp.mk('N9 Noche', '9911100009', date '1995-01-01', date '2024-01-01', 482);
  perform pg_temp.day(v_e, date '2026-10-14', '15:00', '23:00');
  perform pg_temp.day(v_e, date '2026-10-09', '09:00', '12:00');
  v_s := pg_temp.slip(pg_temp.run(date '2026-10-01'), v_e);
  perform pg_temp.cmp('N-9', v_s, '{"dias":30,"salary":482.00,"night_surcharge":2.01,"extraordinary":12.05,
    "supplementary":0,"bruto":496.06,"iess_personal":46.88,"d13_monthly":41.34,"d14_monthly":40.17,
    "reserve_fund_monthly":41.32,"neto":572.01,"iess_employer":55.31,"iece":2.48,"secap":2.48,
    "vacation_provision":20.67,"costo":699.83}');
end $$;

-- N-10 · Multa de 60 sobre 482 con reglamento aprobado: tope 48,20 (CT 44);
-- multa 30 + faltante 30: 24,10 y 24,10; sin reglamento: bloquea.
do $$
declare v_e uuid; v_s uuid; v_run uuid := pg_temp.run(date '2026-10-01');
        v_le uuid := (select legal_entity_id from public.branches where is_default limit 1);
begin
  update public.legal_entities set internal_regulation_approved_on = date '2026-01-01' where id = v_le;
  v_e := pg_temp.mk('N10 Multa', '9911100010', date '1995-01-01', date '2024-01-01', 482);
  insert into public.payroll_adjustments (run_id, employee_id, kind, amount, note) values (v_run, v_e, 'fine', 60, 'PRUEBA multa');
  v_s := pg_temp.slip(v_run, v_e);
  perform pg_temp.cmp('N-10', v_s, '{"fine":48.20,"shortfall":0,"neto":508.74,"costo":681.13,"bloqueos":0,"avisos":1}');
  update public.payroll_adjustments set amount = 30 where run_id = v_run and employee_id = v_e;
  insert into public.payroll_adjustments (run_id, employee_id, kind, amount, note) values (v_run, v_e, 'shortfall', 30, 'PRUEBA faltante');
  v_s := pg_temp.slip(v_run, v_e);
  perform pg_temp.cmp('N-10b', v_s, '{"fine":24.10,"shortfall":24.10,"neto":508.74,"costo":681.13}');
  update public.legal_entities set internal_regulation_approved_on = null where id = v_le;
  v_s := pg_temp.slip(v_run, v_e);
  perform pg_temp.cmp('N-10c sin reglamento', v_s, '{"bloqueos":1}');
end $$;

-- N-11 · Exoneraciones del IR (octubre, 3.000 al mes, enero a septiembre
-- fuera del sistema): sin exoneración, tercera edad, discapacidad 40 % y
-- 85 %, y las dos juntas (se toma la mayor, no se suman).
do $$
declare v_e uuid; v_s uuid; v_run uuid := pg_temp.run(date '2026-10-01');
begin
  v_e := pg_temp.mk('N11 Sin', '9911100011', date '1985-01-01', date '2020-01-01', 3000);
  v_s := pg_temp.slip(v_run, v_e);
  perform pg_temp.cmp('N-11a', v_s, '{"bruto":3000.00,"iess_personal":283.50,"base_ir":2716.50,"ir":191.39}');
  v_e := pg_temp.mk('N11 Mayor', '9911100012', date '1960-01-01', date '2020-01-01', 3000);
  v_s := pg_temp.slip(v_run, v_e);
  perform pg_temp.cmp('N-11b 66 años', v_s, '{"ir":54.60}');
  v_e := pg_temp.mk('N11 Disc40', '9911100013', date '1985-01-01', date '2020-01-01', 3000);
  insert into public.employee_sensitive (employee_id, disability, disability_pct) values (v_e, true, 40);
  v_s := pg_temp.slip(v_run, v_e);
  perform pg_temp.cmp('N-11c disc 40', v_s, '{"ir":33.91}');
  v_e := pg_temp.mk('N11 Disc85', '9911100014', date '1985-01-01', date '2020-01-01', 3000);
  insert into public.employee_sensitive (employee_id, disability, disability_pct) values (v_e, true, 85);
  v_s := pg_temp.slip(v_run, v_e);
  perform pg_temp.cmp('N-11d disc 85', v_s, '{"ir":0}');
  v_e := pg_temp.mk('N11 Ambas', '9911100015', date '1960-01-01', date '2020-01-01', 3000);
  insert into public.employee_sensitive (employee_id, disability, disability_pct) values (v_e, true, 40);
  v_s := pg_temp.slip(v_run, v_e);
  perform pg_temp.cmp('N-11e 66 + disc 40', v_s, '{"ir":33.91}');
end $$;

-- N-12 · Enfermedad de 10 días (5 al 14 de octubre) registrada por la RPC
-- como la registra el panel, con el módulo encendido (dentro de esta
-- transacción): «Paga el IESS» la parte en 3 días del empleador y 7 del IESS;
-- «Paga el empleador» (lo que el formulario trae elegido) no la parte; y con
-- el 50 % de la LSS art. 106 en el parámetro, los 3 días salen mixtos.
do $$
declare v_admin uuid := gen_random_uuid(); v_e uuid; v_s uuid; v_r jsonb; v_run uuid := pg_temp.run(date '2026-10-01');
        v_rows text;
begin
  update public.module_switches set enabled = true where key = 'module_rrhh';
  insert into auth.users (id, email) values (v_admin, 'prueba-nomina-' || v_admin || '@ci.test');
  update public.profiles set role = 'admin' where id = v_admin;
  perform pg_temp.as_user(v_admin);

  v_e := pg_temp.mk('N12 Enfermedad', '9911100016', date '1995-01-01', date '2024-01-01', 482);
  v_r := public.save_employee_leave(jsonb_build_object('employee_id', v_e, 'kind', 'enfermedad',
           'starts_on', '2026-10-05', 'ends_on', '2026-10-14', 'paid_by', 'iess'));
  select string_agg(paid_by || ' ' || to_char(starts_on, 'DD') || '-' || to_char(ends_on, 'DD'), ' · ' order by starts_on)
    into v_rows from public.employee_leaves where employee_id = v_e;
  raise notice 'N-12 «Paga el IESS»: ok=% · filas: % · avisos: %', v_r->>'ok', v_rows, v_r->'warnings';
  v_s := pg_temp.slip(v_run, v_e);
  perform pg_temp.cmp('N-12', v_s, '{"dias":23,"salary":369.53,"bruto":369.53,"iess_personal":34.92,
    "d13_monthly":30.79,"d14_monthly":30.79,"reserve_fund_monthly":30.78,"neto":426.97,"iess_employer":41.20,
    "iece":1.85,"secap":1.85,"vacation_provision":15.40,"costo":522.19}');

  v_e := pg_temp.mk('N12 Omision', '9911100017', date '1995-01-01', date '2024-01-01', 482);
  v_r := public.save_employee_leave(jsonb_build_object('employee_id', v_e, 'kind', 'enfermedad',
           'starts_on', '2026-10-05', 'ends_on', '2026-10-14', 'paid_by', 'empleador'));
  select string_agg(paid_by || ' ' || to_char(starts_on, 'DD') || '-' || to_char(ends_on, 'DD'), ' · ' order by starts_on)
    into v_rows from public.employee_leaves where employee_id = v_e;
  raise notice 'N-12b «Paga el empleador» (la opción que el formulario trae elegida): ok=% · filas: % · avisos: %',
    v_r->>'ok', v_rows, v_r->'warnings';
  v_s := pg_temp.slip(v_run, v_e);
  perform pg_temp.cmp('N-12b empleador', v_s, '{"dias":30,"salary":482.00}');

  update public.legal_parameter_versions set value = '50'
   where key = 'sick_employer_pct' and scope = 'EC' and status = 'approved';
  v_e := pg_temp.mk('N12 Cincuenta', '9911100018', date '1995-01-01', date '2024-01-01', 482);
  v_r := public.save_employee_leave(jsonb_build_object('employee_id', v_e, 'kind', 'enfermedad',
           'starts_on', '2026-10-05', 'ends_on', '2026-10-14', 'paid_by', 'iess'));
  select string_agg(paid_by || coalesce(' ' || trim_scale(employer_pct) || '%', '') || ' '
                    || to_char(starts_on, 'DD') || '-' || to_char(ends_on, 'DD'), ' · ' order by starts_on)
    into v_rows from public.employee_leaves where employee_id = v_e;
  raise notice 'N-12c con 50 %% (LSS art. 106): ok=% · filas: %', v_r->>'ok', v_rows;
  v_s := pg_temp.slip(v_run, v_e);
  perform pg_temp.cmp('N-12c 50 %', v_s, '{"dias":21.5,"salary":345.43,"d14_monthly":28.79}');
  perform set_config('request.jwt.claims', '', true);
end $$;

select caso, rubro, esperado, sistema,
       case when esperado = sistema then 'ok' else 'DIFERENCIA' end as resultado
  from res order by ord;

select count(*) as rubros, count(*) filter (where esperado = sistema) as iguales,
       count(*) filter (where esperado is distinct from sistema) as diferencias
  from res;
