\set ON_ERROR_STOP 1
-- Revisión de la nómina (2026-10-25). TODO va dentro de una transacción que
-- se deshace al final; cada caso vuelve a su punto (savepoint).
begin;

create or replace function pg_temp.mk_emp(p_last text, p_id text, p_birth date, p_hired date, p_salary numeric,
                                          p_hours numeric default 40)
returns uuid language plpgsql as $$
declare v_id uuid;
begin
  insert into public.employees (branch_id, first_names, last_names, id_number, birth_date, hired_on)
  values ((select id from public.branches where is_default limit 1), 'REV', p_last, p_id, p_birth, p_hired)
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
create or replace function pg_temp.show(p_run uuid, p_emp uuid, p_label text) returns void language plpgsql as $$
declare s public.payroll_slips%rowtype;
begin
  select * into s from public.payroll_slips where run_id = p_run and employee_id = p_emp;
  raise notice '% | días=% R=% base_IR=% IR=% ingresos=% descuentos=% NETO=% COSTO=%', p_label, s.paid_days, s.gross,
    s.taxable, s.income_tax, s.income_total, s.deduction_total, s.net, s.employer_cost;
  raise notice '%   rubros: %', p_label, (select string_agg(concept || '[' || side || ']=' || amount, ', ' order by position)
                                           from public.payroll_lines where slip_id = s.id);
  if jsonb_array_length(s.warnings) > 0 or jsonb_array_length(s.blockers) > 0 then
    raise notice '%   avisos: %  bloqueos: %', p_label, s.warnings, s.blockers;
  end if;
end $$;

-- =====================================================================
-- A) Rol de septiembre de 2026 (Quito, Sierra)
-- =====================================================================
savepoint a;
do $$
declare v_run uuid; v_e uuid; v_i int;
begin
  update public.legal_entities set internal_regulation_approved_on = date '2026-01-01'
   where id = (select legal_entity_id from public.branches where is_default);
  insert into public.payroll_runs (period) values (date '2026-09-01') returning id into v_run;

  -- A1: 1.000, ingreso hace 3 años, 2 cargas; 10 h suplementarias (lun-vie
  --     8-18), 8 h un sábado; anticipo 100, préstamo 50, multa 150 (tope 10 %).
  v_e := pg_temp.mk_emp('RevA1', '9900000901', date '1990-01-01', date '2023-09-01', 1000);
  insert into public.employee_dependents (employee_id, relationship, birth_date)
  values (v_e, 'conyuge', date '1990-01-01'), (v_e, 'hijo', date '2020-01-01');
  for v_i in 0..4 loop perform pg_temp.day_entry(v_e, date '2026-09-07' + v_i, '08:00', '18:00'); end loop;
  perform pg_temp.day_entry(v_e, date '2026-09-12', '08:00', '16:00');
  insert into public.payroll_adjustments (run_id, employee_id, kind, amount, note) values
    (v_run, v_e, 'advance', 100, 'anticipo de prueba'), (v_run, v_e, 'discount', 50, 'cuota de préstamo'),
    (v_run, v_e, 'fine', 150, 'multa de prueba');
  perform public.payroll_calculate_slip(v_run, v_e);
  perform pg_temp.show(v_run, v_e, 'A1');

  -- A2: IR. 3.000 al mes, 2 cargas SRI, 5.000 de gastos personales (2026),
  --     enero-agosto fuera del sistema.
  v_e := pg_temp.mk_emp('RevA2', '9900000902', date '1985-01-01', date '2023-09-01', 3000);
  insert into public.employee_dependents (employee_id, relationship, birth_date)
  values (v_e, 'conyuge', date '1985-01-01'), (v_e, 'hijo', date '2016-01-01');
  update public.employee_payroll set ir_personal_expenses = 5000, ir_year = 2026 where employee_id = v_e;
  perform public.payroll_calculate_slip(v_run, v_e);
  perform pg_temp.show(v_run, v_e, 'A2');

  -- A3: un turno de 14:00 a 24:00 (lunes): 3 h nocturnas ordinarias y 2 h
  --     suplementarias de 22 a 24.
  v_e := pg_temp.mk_emp('RevA3', '9900000903', date '1990-01-01', date '2023-09-01', 1000);
  perform pg_temp.day_entry(v_e, date '2026-09-14', '14:00', '00:00');
  perform public.payroll_calculate_slip(v_run, v_e);
  perform pg_temp.show(v_run, v_e, 'A3');

  -- B1: jornada parcial 20 h, sueldo 500.
  v_e := pg_temp.mk_emp('RevB1', '9900000904', date '1990-01-01', date '2023-09-01', 500, 20);
  perform pg_temp.day_entry(v_e, date '2026-09-07', '08:00', '14:00');  -- 6 h un lunes (pactadas 4/día)
  perform public.payroll_calculate_slip(v_run, v_e);
  perform pg_temp.show(v_run, v_e, 'B1');

  -- B2: entra el 16 de septiembre de 2026 (15 días).
  v_e := pg_temp.mk_emp('RevB2', '9900000905', date '1990-01-01', date '2026-09-16', 1000);
  perform public.payroll_calculate_slip(v_run, v_e);
  perform pg_temp.show(v_run, v_e, 'B2');

  -- C1: entró el 16-sep-2025: su aniversario cae a mitad de mes.
  v_e := pg_temp.mk_emp('RevC1', '9900000906', date '1990-01-01', date '2025-09-16', 1000);
  perform public.payroll_calculate_slip(v_run, v_e);
  perform pg_temp.show(v_run, v_e, 'C1');

  -- C2: fondos de reserva acumulados en el IESS.
  v_e := pg_temp.mk_emp('RevC2', '9900000907', date '1990-01-01', date '2023-09-01', 1000);
  update public.employee_payroll set reserve_fund_mode = 'accumulated' where employee_id = v_e;
  perform public.payroll_calculate_slip(v_run, v_e);
  perform pg_temp.show(v_run, v_e, 'C2');

  -- G1: licencia sin sueldo de 5 días (21-25).
  v_e := pg_temp.mk_emp('RevG1', '9900000908', date '1990-01-01', date '2023-09-01', 1000);
  insert into public.employee_leaves (employee_id, kind, starts_on, ends_on, paid_by)
  values (v_e, 'licencia_sin_sueldo', date '2026-09-21', date '2026-09-25', 'sin_pago');
  perform public.payroll_calculate_slip(v_run, v_e);
  perform pg_temp.show(v_run, v_e, 'G1');

  -- G2: enfermedad de 10 días (14-23): 3 del empleador y 7 del IESS.
  v_e := pg_temp.mk_emp('RevG2', '9900000909', date '1990-01-01', date '2023-09-01', 1000);
  insert into public.employee_leaves (employee_id, kind, starts_on, ends_on, paid_by) values
    (v_e, 'enfermedad', date '2026-09-14', date '2026-09-16', 'empleador'),
    (v_e, 'enfermedad', date '2026-09-17', date '2026-09-23', 'iess');
  perform public.payroll_calculate_slip(v_run, v_e);
  perform pg_temp.show(v_run, v_e, 'G2');

  -- G3: maternidad todo el mes (mixta, 25 % del empleador).
  v_e := pg_temp.mk_emp('RevG3', '9900000910', date '1990-01-01', date '2023-09-01', 1000);
  insert into public.employee_leaves (employee_id, kind, starts_on, ends_on, paid_by, employer_pct)
  values (v_e, 'maternidad', date '2026-08-20', date '2026-11-11', 'mixto', 25);
  perform public.payroll_calculate_slip(v_run, v_e);
  perform pg_temp.show(v_run, v_e, 'G3');

  -- D2: vacaciones gozadas (1-15 sep) por quien ganó 1.200 cada mes del año
  --     anterior (con horas extra): ¿cobra la 1/24 parte de lo ganado?
  --     (los roles cerrados se crean en otro bloque; aquí basta ver el rol).
  v_e := pg_temp.mk_emp('RevD2', '9900000911', date '1990-01-01', date '2023-09-01', 1000);
  insert into public.employee_leaves (employee_id, kind, starts_on, ends_on, paid_by)
  values (v_e, 'vacaciones', date '2026-09-01', date '2026-09-15', 'empleador');
  perform public.payroll_calculate_slip(v_run, v_e);
  perform pg_temp.show(v_run, v_e, 'D2');
end $$;
rollback to savepoint a;

-- =====================================================================
-- A4) Cargas del SRI: el hijo que cumple 22 a mitad de año, el de 21 años
--     y medio, la exoneración por discapacidad y la tabla del IR.
-- =====================================================================
savepoint a4;
do $$
declare v_e uuid; v_e2 uuid; v_e3 uuid;
begin
  v_e := pg_temp.mk_emp('RevA4', '9900000921', date '1980-01-01', date '2023-09-01', 3000);
  insert into public.employee_dependents (employee_id, relationship, birth_date) values (v_e, 'hijo', date '2004-07-15');
  raise notice 'A4 hijo nacido 15-07-2004: cargas SRI al 30-jun=% al 30-sep=%; rebaja con 7.000 de gastos: junio=% septiembre=%',
    public.employee_dependents_count(v_e, 'sri', date '2026-06-30'), public.employee_dependents_count(v_e, 'sri', date '2026-09-30'),
    public.ir_personal_expense_rebate(v_e, 7000, date '2026-06-01', date '2026-06-30'),
    public.ir_personal_expense_rebate(v_e, 7000, date '2026-09-01', date '2026-09-30');
  v_e2 := pg_temp.mk_emp('RevA4b', '9900000922', date '1980-01-01', date '2023-09-01', 3000);
  insert into public.employee_dependents (employee_id, relationship, birth_date) values (v_e2, 'hijo', date '2005-03-01');
  raise notice 'A4b hijo de 21 años y 7 meses al 30-sep-2026: cargas SRI=%, utilidades=%',
    public.employee_dependents_count(v_e2, 'sri', date '2026-09-30'),
    public.employee_dependents_count(v_e2, 'profit_share', date '2026-09-30');
  -- Padre con ingresos propios: no hay dónde decirlo; cuenta igual para el SRI.
  insert into public.employee_dependents (employee_id, relationship, birth_date) values (v_e2, 'padre', date '1950-01-01');
  raise notice 'A4c + un padre (sin datos de ingresos ni dependencia): cargas SRI=%', public.employee_dependents_count(v_e2, 'sri', date '2026-09-30');
  v_e3 := pg_temp.mk_emp('RevA4d', '9900000923', date '1980-01-01', date '2023-09-01', 3000);
  insert into public.employee_sensitive (employee_id, disability, disability_pct) values (v_e3, true, 50);
  raise notice 'A4d discapacidad 50 %%: exoneraciones=% (esperado 2 × 12.208 × 70 %% = 17.091,20)',
    public.ir_exemptions(v_e3, date '2026-09-30', date '2026-09-01');
  raise notice 'A4e tabla del IR: base 50.000 → % (tabla oficial: 4.965 + 3.425 × 25 %% = 5.821,25); base 120.000 → % (oficial: 24.572 + 10.044 × 37 %% = 28.288,28)',
    public.payroll_income_tax(50000, date '2026-06-01'), public.payroll_income_tax(120000, date '2026-06-01');
end $$;
rollback to savepoint a4;

-- =====================================================================
-- B3) Décimo tercero acumulado, pagado en noviembre de 2026: 10 meses de
--     1.000, uno de 1.200 (horas extra) y noviembre.
-- =====================================================================
savepoint b3;
do $$
declare v_run uuid; v_e uuid; v_m date;
begin
  v_e := pg_temp.mk_emp('RevB3', '9900000931', date '1990-01-01', date '2023-09-01', 1000);
  update public.employee_payroll set d13_mode = 'accumulated', d14_mode = 'accumulated', decimos_request_on = date '2024-01-10'
   where employee_id = v_e;
  for v_m in select g::date from generate_series(date '2025-12-01', date '2026-10-01', interval '1 month') g loop
    perform pg_temp.closed_slip(v_e, v_m, case when v_m = date '2026-03-01' then 1200 else 1000 end,
                                case when v_m = date '2026-03-01' then 1086.60 else 905.50 end, 0,
                                array['d13_provision', 'd14_provision']);
  end loop;
  insert into public.payroll_runs (period) values (date '2026-11-01') returning id into v_run;
  perform public.payroll_calculate_slip(v_run, v_e);
  perform pg_temp.show(v_run, v_e, 'B3 (nov)');
end $$;
rollback to savepoint b3;

-- =====================================================================
-- G4) Feriado trabajado: lunes 2-nov-2026, de 8 a 16.
-- =====================================================================
savepoint g4;
do $$
declare v_run uuid; v_e uuid;
begin
  insert into public.payroll_runs (period) values (date '2026-11-01') returning id into v_run;
  v_e := pg_temp.mk_emp('RevG4', '9900000941', date '1990-01-01', date '2023-09-01', 1000);
  perform pg_temp.day_entry(v_e, date '2026-11-02', '08:00', '16:00');
  perform public.payroll_calculate_slip(v_run, v_e);
  perform pg_temp.show(v_run, v_e, 'G4');
end $$;
rollback to savepoint g4;

-- =====================================================================
-- D) Vacaciones: ingreso 1-sep-2020 (6.º y 7.º año), al día hasta el
--    31-ago-2025; y lo que vale lo gozado con horas extra en el año.
-- =====================================================================
savepoint d;
do $$
declare v_e uuid; v_b jsonb; v_m date;
begin
  v_e := pg_temp.mk_emp('RevD1', '9900000951', date '1985-01-01', date '2020-09-01', 1000);
  update public.employee_payroll set vacations_settled_until = date '2025-08-31' where employee_id = v_e;
  v_b := public.employee_vacation_balance(v_e, date '2026-10-15');
  raise notice 'D1 sin gozar: %', (select string_agg(format('año %s: derecho %s, devengado %s, gozado %s, saldo %s, ganado %s, valor %s',
             y->>'year', y->>'entitled', y->>'accrued', y->>'taken', y->>'unused', y->>'earnings', y->>'value'), ' | ')
             from jsonb_array_elements(v_b->'years') y where (y->>'year')::int >= 6);
  insert into public.employee_leaves (employee_id, kind, starts_on, ends_on, paid_by)
  values (v_e, 'vacaciones', date '2026-03-02', date '2026-03-16', 'empleador');
  v_b := public.employee_vacation_balance(v_e, date '2026-10-15');
  raise notice 'D1 tras gozar 15 días en marzo: %', (select string_agg(format('año %s: saldo %s, valor %s', y->>'year', y->>'unused', y->>'value'), ' | ')
             from jsonb_array_elements(v_b->'years') y where (y->>'year')::int >= 6);
  -- D3: 12 roles cerrados de 1.200 (sep-2025 a ago-2026): el año vale 1.200 × 12 / 24 = 600 por 15 días.
  v_e := pg_temp.mk_emp('RevD3', '9900000952', date '1985-01-01', date '2023-09-01', 1000);
  update public.employee_payroll set vacations_settled_until = date '2025-08-31' where employee_id = v_e;
  for v_m in select g::date from generate_series(date '2025-09-01', date '2026-08-01', interval '1 month') g loop
    perform pg_temp.closed_slip(v_e, v_m, 1200, 1086.60, 0, array[]::text[]);
  end loop;
  v_b := public.employee_vacation_balance(v_e, date '2026-09-01');
  raise notice 'D3 año 3 (sep-25 a ago-26) con 1.200 al mes: %', (select string_agg(format('año %s: saldo %s días, ganado %s, valor %s',
             y->>'year', y->>'unused', y->>'earnings', y->>'value'), ' | ') from jsonb_array_elements(v_b->'years') y where (y->>'year')::int = 3);
end $$;
rollback to savepoint d;

-- =====================================================================
-- E) Liquidación: 1.000, ingreso 1-sep-2023, salida 15-oct-2026,
--    vacaciones al día hasta el 31-ago-2025; décimos mensuales.
-- =====================================================================
savepoint e;
do $$
declare v_e uuid; v_r jsonb; v_c text; v_e2 uuid;
begin
  v_e := pg_temp.mk_emp('RevE1', '9900000961', date '1985-01-01', date '2023-09-01', 1000);
  update public.employee_payroll set vacations_settled_until = date '2025-08-31' where employee_id = v_e;
  foreach v_c in array array['unjustified_dismissal', 'resignation', 'mutual_agreement', 'ineffective_dismissal', 'disability_dismissal'] loop
    v_r := public.termination_compute(v_e, date '2026-10-15', v_c,
             case when v_c = 'resignation' then '{"notice_on": "2026-09-20"}'::jsonb else '{}'::jsonb end);
    raise notice 'E1 % | servicio=% años (% días) R=% mejor=% TOTAL=%', v_c, v_r->'service'->>'years_decimal',
      v_r->'service'->>'days_360', v_r->>'reference_remuneration', v_r->>'best_remuneration', v_r->>'net';
    raise notice 'E1 %   rubros: %', v_c, (select string_agg((l->>'concept') || '=' || (l->>'amount'), ', ')
                                          from jsonb_array_elements(v_r->'lines') l);
  end loop;
  raise notice 'E1 avisos (despido): %', (public.termination_compute(v_e, date '2026-10-15', 'unjustified_dismissal', '{}'))->'warnings';
  -- E2: un rol cerrado de septiembre de 1.500 (1.000 + un bono único de 500).
  perform pg_temp.closed_slip(v_e, date '2026-09-01', 1500, 1358.25, 0, array[]::text[]);
  v_r := public.termination_compute(v_e, date '2026-10-15', 'unjustified_dismissal', '{}');
  raise notice 'E2 con un bono único en el último mes completo: R=% TOTAL=% rubros: %', v_r->>'reference_remuneration', v_r->>'net',
    (select string_agg((l->>'concept') || '=' || (l->>'amount'), ', ') from jsonb_array_elements(v_r->'lines') l);
  -- E3: tiene un hijo con discapacidad (carga) y no está marcado como sustituto.
  v_e2 := pg_temp.mk_emp('RevE3', '9900000962', date '1985-01-01', date '2023-09-01', 1000);
  insert into public.employee_dependents (employee_id, relationship, birth_date, disability) values (v_e2, 'hijo', date '2015-01-01', true);
  raise notice 'E3 con un hijo con discapacidad a su cargo: ¿protegido? %', public.employee_protected_status(v_e2);
end $$;
rollback to savepoint e;

-- =====================================================================
-- F) Utilidades 2025 de un RUC nuevo que lleva contabilidad: U1 todo el
--    año con 2 cargas, U2 desde julio sin cargas; utilidad 10.000.
--    Luego U2 registra hoy (2026) una cónyuge: ¿cambia el reparto de 2025?
-- =====================================================================
savepoint f;
do $$
declare v_le uuid; v_branch uuid; v_u1 uuid; v_u2 uuid; v_run uuid;
begin
  insert into public.legal_entities (legal_name, keeps_books) values ('REV Utilidades', true) returning id into v_le;
  insert into public.branches (legal_entity_id, name, address, city) values (v_le, 'REV utilidades', 'Calle 1', 'Quito')
  returning id into v_branch;
  v_u1 := pg_temp.mk_emp('RevU1', '9900000971', date '1985-01-01', date '2025-01-01', 1000);
  insert into public.employee_dependents (employee_id, relationship, birth_date)
  values (v_u1, 'conyuge', date '1985-01-01'), (v_u1, 'hijo', date '2015-01-01');
  v_u2 := pg_temp.mk_emp('RevU2', '9900000972', date '1985-01-01', date '2025-07-01', 1000);
  update public.employees set branch_id = v_branch where id in (v_u1, v_u2);
  insert into public.profit_sharing_runs (legal_entity_id, fiscal_year, profit_base, profit_source_note)
  values (v_le, 2025, 10000, 'prueba de revisión') returning id into v_run;
  perform public.profit_sharing_compute(v_run);
  raise notice 'F1 2025: %', (select string_agg(format('%s días=%s cargas=%s 10%%=%s 5%%=%s total=%s SD=%s',
             snapshot->>'last_names', days_effective, dependents, share_days, share_dependents, share_total, sd_compensation), ' | ')
             from public.profit_sharing_lines where run_id = v_run);
  insert into public.employee_dependents (employee_id, relationship, birth_date) values (v_u2, 'conyuge', date '1990-01-01');
  perform public.profit_sharing_compute(v_run);
  raise notice 'F2 2025 recalculado tras registrar en 2026 una cónyuge de U2: %', (select string_agg(format('%s cargas=%s 5%%=%s total=%s',
             snapshot->>'last_names', dependents, share_dependents, share_total), ' | ')
             from public.profit_sharing_lines where run_id = v_run);
end $$;
rollback to savepoint f;

rollback;
