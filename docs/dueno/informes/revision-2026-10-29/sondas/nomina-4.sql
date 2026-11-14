-- =====================================================================
-- Sonda nomina-4 · revisión del 29-oct, lente «Nómina (RRHH)»
--
-- El décimo cuarto acumulado cuando el SBU cambia dentro de su periodo
-- (Sierra: agosto de 2025 a julio de 2026; SBU 470 en 2025 y 482 en 2026).
-- Lo provisionado cada mes (G12) sale con el SBU de ese mes; lo pagado en
-- julio, con el SBU vigente (482 × 12/12). ¿Qué le pasa a la cuenta 2.1.10
-- (D14 por pagar) y al gasto 5.2.05 en los asientos de las 12 nóminas
-- (acct_payroll_target)?
--
-- Agosto a diciembre de 2025 se insertan como roles cerrados con lo que
-- G12 habría calculado con el SBU de 2025 (39,17 = round(470/12, 2)),
-- porque la base no tiene la tabla del IR ni los feriados de 2025 (como
-- verificar-rrhh.sql §4d). Enero a julio de 2026 los calcula
-- payroll_calculate_slip. Persona sintética «PRUEBA …».
--
-- Se corre SOLO con:
--   node ../herramientas-claude/sonda-rollback.mjs docs/dueno/informes/revision-2026-10-29/sondas/nomina-4.sql
-- =====================================================================

create temp table libro (period date, payroll_d14 numeric, d14_payable numeric, d14_pagado numeric, d14_prov numeric);

create or replace function pg_temp.run(p_period date) returns uuid language plpgsql as $$
declare v uuid;
begin
  select id into v from public.payroll_runs where period = p_period;
  if v is null then insert into public.payroll_runs (period) values (p_period) returning id into v; end if;
  return v;
end $$;

do $$
declare
  v_branch uuid := (select id from public.branches where is_default limit 1);
  v_entity uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_e      uuid;
  v_run    uuid;
  v_sid    uuid;
  v_t      jsonb;
  v_m      date;
  i        int;
begin
  insert into public.employees (branch_id, first_names, last_names, id_number, birth_date, hired_on)
  values (v_branch, 'PRUEBA', 'N4b D14 acumulado', '9911100401', date '1995-01-01', date '2025-08-01')
  returning id into v_e;
  insert into public.employee_payroll (employee_id, base_salary, hours_per_week, d14_mode, decimos_request_on)
  values (v_e, 482, 40, 'accumulated', date '2025-08-10');

  -- Agosto a diciembre de 2025: lo que G12 habría dado con el SBU 470.
  for i in 0..4 loop
    v_m := (date '2025-08-01' + make_interval(months => i))::date;
    v_run := pg_temp.run(v_m);
    insert into public.payroll_slips (run_id, employee_id, branch_id, snapshot, paid_days, gross, taxable,
      income_tax, income_total, deduction_total, net, employer_cost)
    values (v_run, v_e, v_branch, jsonb_build_object('hours_per_week', 40, 'legal_entity_id', v_entity), 30, 482, 436.45,
            0, 522.17, 45.55, 476.62, 639.98)
    returning id into v_sid;
    insert into public.payroll_lines (slip_id, position, concept, side, amount, formula) values
      (v_sid, 1, 'salary', 'income', 482.00, 'PRUEBA'),
      (v_sid, 2, 'iess_personal', 'deduction', 45.55, 'PRUEBA'),
      (v_sid, 3, 'd13_monthly', 'income', 40.17, 'PRUEBA'),
      (v_sid, 4, 'd14_provision', 'employer', 39.17, 'PRUEBA: round(470 × 30/30 / 12, 2)'),
      (v_sid, 5, 'iess_employer', 'employer', 53.74, 'PRUEBA'),
      (v_sid, 6, 'iece', 'employer', 2.41, 'PRUEBA'),
      (v_sid, 7, 'secap', 'employer', 2.41, 'PRUEBA'),
      (v_sid, 8, 'vacation_provision', 'employer', 20.08, 'PRUEBA');
    update public.payroll_runs set status = 'closed', closed_at = now() where id = v_run;
  end loop;

  -- Enero a julio de 2026: los calcula G12 y se cierran.
  for i in 0..6 loop
    v_m := (date '2026-01-01' + make_interval(months => i))::date;
    v_run := pg_temp.run(v_m);
    perform public.payroll_calculate_slip(v_run, v_e);
    update public.payroll_runs set status = 'closed', closed_at = now() where id = v_run;
  end loop;

  -- El asiento de cada mes (lo que haría Contabilidad al pasar la nómina cerrada).
  for v_run, v_m in select id, period from public.payroll_runs
                     where period between date '2025-08-01' and date '2026-07-01' order by period loop
    v_t := public.acct_payroll_target(v_run::text || ':' || v_entity::text);
    insert into libro
    select v_m,
           (select coalesce(sum((l->>'amt')::numeric), 0) from jsonb_array_elements(v_t->'lines') l where l->>'key' = 'payroll_d14'),
           (select coalesce(sum((l->>'amt')::numeric), 0) from jsonb_array_elements(v_t->'lines') l where l->>'key' = 'd14_payable'),
           (select coalesce(sum(pl.amount), 0) from public.payroll_lines pl join public.payroll_slips s on s.id = pl.slip_id
             where s.run_id = v_run and s.employee_id = v_e and pl.concept = 'd14_accumulated'),
           (select coalesce(sum(pl.amount), 0) from public.payroll_lines pl join public.payroll_slips s on s.id = pl.slip_id
             where s.run_id = v_run and s.employee_id = v_e and pl.concept = 'd14_provision');
  end loop;
end $$;

-- Mes por mes: gasto 5.2.05 (payroll_d14), movimiento de 2.1.10 (d14_payable:
-- − haber, + debe), lo provisionado y lo pagado a la persona.
select period, payroll_d14 as gasto_5_2_05, d14_payable as mov_2_1_10, d14_prov as provision_rol, d14_pagado as pagado
  from libro order by period;

select sum(payroll_d14) as gasto_total_5_2_05,
       sum(d14_pagado) as pagado_a_la_persona,
       sum(d14_payable) as saldo_2_1_10_al_cerrar_el_periodo,
       sum(d14_pagado) - sum(payroll_d14) as gasto_que_nunca_se_reconoce,
       case when sum(d14_payable) = 0 then 'cuadra' else 'NO CUADRA: 2.1.10 queda con saldo' end as resultado
  from libro;
