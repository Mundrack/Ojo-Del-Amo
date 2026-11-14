-- =====================================================================
-- Sonda excel-descargables-2 (lente «El Excel del contador y lo
-- descargable», E4a, 29-oct-2026). Datos sintéticos «PRUEBA …».
-- Se corre SOLO con:  node ../herramientas-claude/sonda-rollback.mjs <este archivo>
--
-- Décimos ACUMULADOS a lo largo de su periodo: ¿lo provisionado en los
-- libros (2.1.09 y 2.1.10) queda en cero cuando se paga el acumulado?
-- Una persona sintética entra el 1-ene-2026 con el SBU (482), Sierra, con
-- el D13 y el D14 acumulados (pedido escrito). Se calculan y cierran las
-- nóminas de enero a noviembre de 2026 y se suma, mes a mes, lo que
-- acct_payroll_target lleva a d13_payable, d14_payable, payroll_d13 y
-- payroll_d14 (acct_payroll_target solo lee; no se escribe ningún asiento).
-- Esperado a mano (redondeo por rubro, como G12):
--   D13: provisión mensual round(482/12,2) = 40,17 × 10 (ene-oct) = 401,70;
--        pago de noviembre round(11 × 482 / 12, 2) = 441,83; el gasto de
--        noviembre es otra vez 40,17 → la cuenta 2.1.09 recibe 441,83 − 40,17
--        = 401,66 al debe y queda con 0,04 al haber que nadie debe.
--   D14 (Sierra, pago en julio): 6 × 40,17 = 241,02 (ene-jun); pago de julio
--        round(482 × 7 / 12, 2) = 281,17; 281,17 − 40,17 = 241,00 → quedan
--        0,02 en 2.1.10.
-- =====================================================================

update public.module_switches set enabled = true where key in ('module_rrhh', 'module_contabilidad');

create or replace function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
end $$;

create or replace function pg_temp.mk_admin()
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'prueba-admin-' || v_id || '@sonda.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;

create temp table sonda_mes (
  period date primary key,
  run_id uuid,
  gross numeric,
  d13_line text,
  d13_amount numeric,
  d14_line text,
  d14_amount numeric,
  employer_cost numeric,
  net numeric,
  books_d13_expense numeric,
  books_d13_payable numeric,
  books_d14_expense numeric,
  books_d14_payable numeric
) on commit drop;

do $$
declare
  v_admin  uuid := pg_temp.mk_admin();
  v_branch uuid := (select id from public.branches where is_default limit 1);
  v_entity uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_emp    uuid;
  v_run    uuid;
  v_m      date;
  v_t      jsonb;
begin
  perform pg_temp.as_user(v_admin);
  insert into public.employees (branch_id, first_names, last_names, id_number, birth_date, hired_on)
  values (v_branch, 'PRUEBA', 'PRUEBA Decimos Acumulados', '9900000952', date '1995-01-01', date '2026-01-01')
  returning id into v_emp;
  insert into public.employee_payroll (employee_id, base_salary, hours_per_week, d13_mode, d14_mode, decimos_request_on)
  values (v_emp, 482, 40, 'accumulated', 'accumulated', date '2026-01-05');
  for v_m in select g::date from generate_series(date '2026-01-01', date '2026-11-01', interval '1 month') g loop
    insert into public.payroll_runs (period) values (v_m) returning id into v_run;
    perform public.payroll_calculate_slip(v_run, v_emp);
    update public.payroll_runs set status = 'closed', closed_at = now() where id = v_run;
    v_t := public.acct_payroll_target(v_run::text || ':' || v_entity::text);
    insert into sonda_mes
    select v_m, v_run, s.gross,
           (select string_agg(l.concept, ',') from public.payroll_lines l where l.slip_id = s.id and l.concept like 'd13%'),
           (select sum(l.amount) from public.payroll_lines l where l.slip_id = s.id and l.concept like 'd13%'),
           (select string_agg(l.concept, ',') from public.payroll_lines l where l.slip_id = s.id and l.concept like 'd14%'),
           (select sum(l.amount) from public.payroll_lines l where l.slip_id = s.id and l.concept like 'd14%'),
           s.employer_cost, s.net,
           coalesce((select sum((x->>'amt')::numeric) from jsonb_array_elements(v_t->'lines') x where x->>'key' = 'payroll_d13'), 0),
           coalesce((select sum((x->>'amt')::numeric) from jsonb_array_elements(v_t->'lines') x where x->>'key' = 'd13_payable'), 0),
           coalesce((select sum((x->>'amt')::numeric) from jsonb_array_elements(v_t->'lines') x where x->>'key' = 'payroll_d14'), 0),
           coalesce((select sum((x->>'amt')::numeric) from jsonb_array_elements(v_t->'lines') x where x->>'key' = 'd14_payable'), 0)
      from public.payroll_slips s where s.run_id = v_run and s.employee_id = v_emp;
  end loop;
end $$;

select '(1) mes a mes: rubros del rol y lo que va a los libros (+ debe, − haber)' as seccion;
select to_char(period, 'YYYY-MM') as mes, gross, d13_line, d13_amount, d14_line, d14_amount, employer_cost, net,
       books_d13_expense, books_d13_payable, books_d14_expense, books_d14_payable
  from sonda_mes order by period;

select '(2) saldos que quedan en 2.1.09 (D13) y 2.1.10 (D14) tras pagar el acumulado (− = al haber)' as seccion;
select sum(books_d13_payable) as saldo_2_1_09_d13,
       sum(books_d13_expense) as gasto_d13_del_periodo,
       sum(d13_amount) filter (where d13_line like '%accumulated%') as d13_pagado,
       sum(books_d14_payable) filter (where period <= date '2026-07-01') as saldo_2_1_10_d14_hasta_julio,
       sum(books_d14_expense) filter (where period <= date '2026-07-01') as gasto_d14_ene_jul,
       sum(d14_amount) filter (where d14_line like '%accumulated%') as d14_pagado
  from sonda_mes;
