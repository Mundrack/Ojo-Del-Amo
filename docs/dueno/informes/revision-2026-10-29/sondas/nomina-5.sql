-- =====================================================================
-- Sonda nomina-5 · revisión del 29-oct, lente «Nómina (RRHH)»
--
-- Las provisiones de los décimos acumulados con el SBU sin cambios (todo
-- en 2026): ingreso el 1-ene-2026, décimos acumulados, Sierra. G12
-- provisiona cada mes round(x/12, 2) y paga round(suma/12, 2): ¿la cuenta
-- por pagar (2.1.09 D13, 2.1.10 D14) vuelve a cero en los asientos de las
-- nóminas cerradas (acct_payroll_target)? D14: enero a julio (pago en julio);
-- D13: enero a noviembre (pago en noviembre). Persona sintética «PRUEBA …».
--
-- Se corre SOLO con:
--   node ../herramientas-claude/sonda-rollback.mjs docs/dueno/informes/revision-2026-10-29/sondas/nomina-5.sql
-- =====================================================================

create temp table libro (period date, payroll_d13 numeric, d13_payable numeric, d13_pagado numeric,
                         payroll_d14 numeric, d14_payable numeric, d14_pagado numeric);

create or replace function pg_temp.run(p_period date) returns uuid language plpgsql as $$
declare v uuid;
begin
  select id into v from public.payroll_runs where period = p_period;
  if v is null then insert into public.payroll_runs (period) values (p_period) returning id into v; end if;
  return v;
end $$;

create or replace function pg_temp.k(p_t jsonb, p_key text) returns numeric language sql as $$
  select coalesce(sum((l->>'amt')::numeric), 0) from jsonb_array_elements(p_t->'lines') l where l->>'key' = p_key;
$$;

do $$
declare
  v_branch uuid := (select id from public.branches where is_default limit 1);
  v_entity uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_e      uuid;
  v_run    uuid;
  v_t      jsonb;
  v_m      date;
  i        int;
begin
  insert into public.employees (branch_id, first_names, last_names, id_number, birth_date, hired_on)
  values (v_branch, 'PRUEBA', 'N5b Decimos acumulados', '9911100501', date '1995-01-01', date '2026-01-01')
  returning id into v_e;
  insert into public.employee_payroll (employee_id, base_salary, hours_per_week, d13_mode, d14_mode, decimos_request_on)
  values (v_e, 482, 40, 'accumulated', 'accumulated', date '2026-01-10');

  for i in 0..10 loop
    v_m := (date '2026-01-01' + make_interval(months => i))::date;
    v_run := pg_temp.run(v_m);
    perform public.payroll_calculate_slip(v_run, v_e);
    update public.payroll_runs set status = 'closed', closed_at = now() where id = v_run;
    v_t := public.acct_payroll_target(v_run::text || ':' || v_entity::text);
    insert into libro
    select v_m, pg_temp.k(v_t, 'payroll_d13'), pg_temp.k(v_t, 'd13_payable'),
           (select coalesce(sum(pl.amount), 0) from public.payroll_lines pl join public.payroll_slips s on s.id = pl.slip_id
             where s.run_id = v_run and pl.concept = 'd13_accumulated'),
           pg_temp.k(v_t, 'payroll_d14'), pg_temp.k(v_t, 'd14_payable'),
           (select coalesce(sum(pl.amount), 0) from public.payroll_lines pl join public.payroll_slips s on s.id = pl.slip_id
             where s.run_id = v_run and pl.concept = 'd14_accumulated');
  end loop;
end $$;

select * from libro order by period;

select 'D14 (ene-jul)' as decimo, sum(payroll_d14) filter (where period <= date '2026-07-01') as gasto,
       sum(d14_pagado) as pagado, sum(d14_payable) filter (where period <= date '2026-07-01') as saldo_por_pagar
  from libro
union all
select 'D13 (ene-nov)', sum(payroll_d13), sum(d13_pagado), sum(d13_payable) from libro;
