-- Sonda contabilidad-4 (E4a, C10 con N4, N7 y N10): un año de nómina de una
-- persona sintética («PRUEBA · D14 acumulado»), de agosto de 2025 a julio de
-- 2026, con los décimos acumulados (Sierra: el D14 se paga en julio; el D13,
-- en noviembre), 15 días de vacaciones en febrero de 2026 y, en marzo de 2026,
-- un bono, un anticipo, un descuento, una multa y un faltante. Cada nómina se
-- cierra y pasa a los libros con acct_sync_one; al final se aprueba todo y se
-- miran las provisiones (2.1.09, 2.1.10, 2.1.11) y el asiento de marzo.
-- Para poder calcular los meses de 2025, la sonda carga DENTRO de la
-- transacción una copia de la tabla del IR, la fracción básica, la canasta y
-- los feriados de 2026 con fechas de 2025 (para un sueldo de 482 el IR es 0:
-- no cambia ningún rubro de esta prueba). Todo se deshace (sonda-rollback.mjs).
create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
$$;
create or replace function pg_temp.mk_admin()
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'sonda-contab-' || v_id || '@prueba.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- Una nómina del mes con sus ajustes, calculada y cerrada (como pay_close de verificar-contabilidad.sql).
create or replace function pg_temp.pay_month(p_period date, p_emp uuid, p_adj jsonb default '[]'::jsonb)
returns uuid language plpgsql as $$
declare v_run uuid; a jsonb;
begin
  insert into public.payroll_runs (period) values (p_period) returning id into v_run;
  for a in select * from jsonb_array_elements(p_adj) loop
    insert into public.payroll_adjustments (run_id, employee_id, kind, amount, note)
    values (v_run, p_emp, a->>'kind', (a->>'amount')::numeric, 'PRUEBA ajuste de la sonda');
  end loop;
  perform public.payroll_calculate_slip(v_run, p_emp);
  update public.payroll_runs set status = 'closed', closed_at = now() where id = v_run;
  return v_run;
end $$;

-- Libros vacíos dentro de la transacción (como regimen_de_la_ci de la CI) y
-- desde agosto de 2025; la base del dueño no tiene nóminas (payroll_runs = 0).
set local session_replication_role = replica;
delete from public.journal_lines;
delete from public.journal_source_postings;
delete from public.journal_source_accounts;
delete from public.journal_entries;
delete from public.journal_counters;
delete from public.accounting_periods;
set local session_replication_role = origin;
update public.accounting_settings set start_date = date '2025-08-01', last_synced_at = null, last_sync_result = null;
update public.module_switches set enabled = true where key in ('module_contabilidad', 'module_rrhh');
update public.legal_entities set internal_regulation_approved_on = date '2025-01-01';

-- Parámetros de 2025 que la base no tiene (copias de 2026, solo dentro de la transacción).
insert into public.legal_parameter_versions (key, scope, value, applies_from, applies_to, legal_basis, status, provisional)
select v.key, v.scope, v.value, date '2025-01-01', date '2025-12-31', 'PRUEBA sonda contabilidad-4: copia de 2026', 'approved', true
  from public.legal_parameter_versions v
 where v.status = 'approved' and v.key in ('ir_table', 'ir_basic_fraction', 'family_basket', 'holidays', 'local_holidays')
   and v.applies_from = date '2026-01-01';

select pg_temp.as_user(pg_temp.mk_admin());

do $$
declare
  v_emp    uuid;
  v_entity uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_m      date;
  v_run    uuid;
  v_r      jsonb;
begin
  insert into public.employees (branch_id, first_names, last_names, id_number, birth_date, hired_on)
  values ((select id from public.branches where is_default limit 1), 'PRUEBA', 'D14 acumulado', '9900002901',
          date '1995-01-01', date '2024-01-01')
  returning id into v_emp;
  insert into public.employee_payroll (employee_id, base_salary, hours_per_week, d13_mode, d14_mode, decimos_request_on,
                                       reserve_fund_mode)
  values (v_emp, 482, 40, 'accumulated', 'accumulated', date '2024-01-10', 'monthly');
  -- 15 días de vacaciones en febrero de 2026, pagados por el empleador.
  insert into public.employee_leaves (employee_id, kind, starts_on, ends_on, paid_by, note)
  values (v_emp, 'vacaciones', date '2026-02-02', date '2026-02-16', 'empleador', 'PRUEBA vacaciones de la sonda');
  for v_m in select g::date from generate_series(date '2025-08-01', date '2026-07-01', interval '1 month') g loop
    v_run := pg_temp.pay_month(v_m, v_emp,
               case when v_m = date '2026-03-01' then
                 '[{"kind":"bonus","amount":10},{"kind":"advance","amount":20},{"kind":"discount","amount":5},
                   {"kind":"fine","amount":8},{"kind":"shortfall","amount":4}]'::jsonb
               else '[]'::jsonb end);
    v_r := public.acct_sync_one('payroll_run', v_run::text || ':' || v_entity::text);
    if v_r->>'result' <> 'synced' then
      raise exception 'la nómina de % no pasó a los libros: %', v_m, v_r;
    end if;
  end loop;
end $$;

-- Los roles de cada mes: bruto, provisiones y pagos de los décimos, vacaciones y costo.
select '1) rol ' || to_char(r.period, 'YYYY-MM') as caso, s.paid_days as dias, s.gross as bruto,
       coalesce(sum(l.amount) filter (where l.concept = 'd14_provision'), 0) as d14_prov,
       coalesce(sum(l.amount) filter (where l.concept = 'd14_accumulated'), 0) as d14_pagado,
       coalesce(sum(l.amount) filter (where l.concept = 'd13_provision'), 0) as d13_prov,
       coalesce(sum(l.amount) filter (where l.concept = 'd13_accumulated'), 0) as d13_pagado,
       coalesce(sum(l.amount) filter (where l.concept = 'vacation_provision'), 0) as vac_prov,
       s.net as neto, s.employer_cost as costo, jsonb_array_length(s.blockers) as bloqueos
  from public.payroll_runs r join public.payroll_slips s on s.run_id = r.id
  left join public.payroll_lines l on l.slip_id = s.id
 group by r.period, s.id order by r.period;

-- Aprobar todo y mirar las provisiones y el gasto del ciclo.
select '2) aprobar' as caso, public.acct_approve_entries(jsonb_build_object('ids',
  (select coalesce(jsonb_agg(id), '[]'::jsonb) from public.journal_entries where status = 'draft')))->>'approved' as aprobados;
select '3) saldos al 31-jul-2026' as caso,
       public.acct_role_balance(le.id, 'd14_payable', date '2026-07-31') as d14_por_pagar_2_1_10,
       public.acct_role_balance(le.id, 'd13_payable', date '2026-07-31') as d13_por_pagar_2_1_09,
       public.acct_role_balance(le.id, 'vacation_provision', date '2026-07-31') as provision_vacaciones_2_1_11,
       public.acct_role_movement(le.id, 'payroll_d14', date '2025-08-01', date '2026-07-31') as gasto_d14_5_2_05,
       public.acct_role_movement(le.id, 'payroll_vacation', date '2025-08-01', date '2026-07-31') as gasto_vac_5_2_07,
       public.acct_role_movement(le.id, 'payroll_salaries', date '2026-02-01', date '2026-02-28') as sueldos_feb_5_2_01
  from public.legal_entities le join public.branches b on b.legal_entity_id = le.id and b.is_default;
select '3b) D14 pagado en julio frente a lo provisionado + el gasto de julio' as caso,
       (select sum(l.amount) from public.payroll_lines l where l.concept = 'd14_accumulated') as pagado,
       (select sum(l.amount) from public.payroll_lines l where l.concept = 'd14_provision') as provisionado,
       (select sum(s.employer_cost) from public.payroll_slips s) as suma_costo_empleador;

-- El asiento de marzo de 2026 (bono, anticipo, descuento, multa y faltante).
select '4) asiento de marzo' as caso,
       string_agg(coalesce(l.role, 'cuenta') || ' ' || a.code || case when l.debit > 0 then ' D ' || l.debit else ' H ' || l.credit end,
                  ' · ' order by l.line_no) as lineas,
       sum(l.debit) as debe, sum(l.credit) as haber
  from public.journal_entries e join public.journal_lines l on l.entry_id = e.id
  join public.ledger_accounts a on a.id = l.account_id
 where e.family = 'payroll' and e.entry_date = date '2026-03-31'
 group by e.id;
-- El asiento de julio (pago del D14 acumulado) y el de noviembre (pago del D13 acumulado).
select '5) asiento ' || to_char(e.entry_date, 'YYYY-MM') as caso,
       string_agg(coalesce(l.role, 'cuenta') || case when l.debit > 0 then ' D ' || l.debit else ' H ' || l.credit end,
                  ' · ' order by l.line_no) as lineas
  from public.journal_entries e join public.journal_lines l on l.entry_id = e.id
 where e.family = 'payroll' and e.entry_date in (date '2025-11-30', date '2026-07-31')
 group by e.id, e.entry_date order by e.entry_date;
-- La conciliación de julio de 2026: ¿lo ve?
select '6) conciliación nómina jul-2026' as caso, r->'payroll' as nomina
  from (select public.acct_reconciliation(jsonb_build_object('month', '2026-07')) as r) q;
