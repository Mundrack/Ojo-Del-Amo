-- Sonda contabilidad-9 (E4a, C11 con N4): una salida calculada por el sistema
-- (termination_compute) y su asiento. Persona sintética «PRUEBA · Salida»,
-- ingresa el 1-ago-2025 con 482 y décimos acumulados (Sierra), goza sus 15
-- días de vacaciones en junio de 2026 y renuncia el 31-jul-2026. Se cierran
-- sus nóminas de agosto de 2025 a julio de 2026 (julio ya como mes de salida),
-- se calcula la liquidación con save_termination / calculate_termination, se
-- aprueba (como la CI) y se pasa todo a los libros. Se miran las provisiones
-- después de la salida: 2.1.09 (D13), 2.1.10 (D14) y 2.1.11 (vacaciones).
-- Esperado a mano: D13 proporcional = 8 × 482 / 12 = 321,33 (dic-jul); D14
-- proporcional = 482 × 12/12 = 482,00; vacaciones no gozadas = 0 (gozó las 15);
-- provisión de vacaciones acumulada = 12 × 20,08 = 240,96 (nunca se libera).
-- Como en contabilidad-4, la sonda carga dentro de la transacción una copia de
-- la tabla del IR y demás de 2026 con fechas de 2025 (el IR es 0 con 482).
-- Todo se deshace (sonda-rollback.mjs).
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
create or replace function pg_temp.pay_month(p_period date, p_emp uuid)
returns uuid language plpgsql as $$
declare v_run uuid;
begin
  insert into public.payroll_runs (period) values (p_period) returning id into v_run;
  perform public.payroll_calculate_slip(v_run, p_emp);
  update public.payroll_runs set status = 'closed', closed_at = now() where id = v_run;
  return v_run;
end $$;
create temp table sonda_ids (k text primary key, id uuid) on commit drop;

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
insert into public.legal_parameter_versions (key, scope, value, applies_from, applies_to, legal_basis, status, provisional)
select v.key, v.scope, v.value, date '2025-01-01', date '2025-12-31', 'PRUEBA sonda contabilidad-9: copia de 2026', 'approved', true
  from public.legal_parameter_versions v
 where v.status = 'approved' and v.key in ('ir_table', 'ir_basic_fraction', 'family_basket', 'holidays', 'local_holidays')
   and v.applies_from = date '2026-01-01';
insert into sonda_ids values ('admin', pg_temp.mk_admin());
select pg_temp.as_user((select id from sonda_ids where k = 'admin'));

do $$
declare
  v_emp    uuid;
  v_entity uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_m      date;
  v_run    uuid;
  v_r      jsonb;
  v_t      uuid;
begin
  insert into public.employees (branch_id, first_names, last_names, id_number, birth_date, hired_on)
  values ((select id from public.branches where is_default limit 1), 'PRUEBA', 'Salida', '9900002902',
          date '1995-01-01', date '2025-08-01')
  returning id into v_emp;
  insert into public.employee_payroll (employee_id, base_salary, hours_per_week, d13_mode, d14_mode, decimos_request_on)
  values (v_emp, 482, 40, 'accumulated', 'accumulated', date '2025-08-05');
  insert into public.employee_leaves (employee_id, kind, starts_on, ends_on, paid_by, note)
  values (v_emp, 'vacaciones', date '2026-06-01', date '2026-06-15', 'empleador', 'PRUEBA vacaciones de la sonda');
  insert into sonda_ids values ('emp', v_emp);
  -- Agosto de 2025 a junio de 2026.
  for v_m in select g::date from generate_series(date '2025-08-01', date '2026-06-01', interval '1 month') g loop
    v_run := pg_temp.pay_month(v_m, v_emp);
    perform public.acct_sync_one('payroll_run', v_run::text || ':' || v_entity::text);
  end loop;
  -- La salida (renuncia el 31 de julio) antes de la nómina de julio.
  v_r := public.save_termination(jsonb_build_object('employee_id', v_emp, 'terminated_on', '2026-07-31',
           'notice_on', '2026-07-10', 'cause', 'resignation'));
  if v_r->>'ok' is distinct from 'true' then raise exception 'save_termination: %', v_r; end if;
  v_t := (v_r->>'id')::uuid;
  insert into sonda_ids values ('t', v_t);
  -- Julio de 2026, ya como mes de salida; después se recalcula la liquidación.
  v_run := pg_temp.pay_month(date '2026-07-01', v_emp);
  perform public.acct_sync_one('payroll_run', v_run::text || ':' || v_entity::text);
  v_r := public.calculate_termination(jsonb_build_object('termination_id', v_t));
  if v_r->>'ok' is distinct from 'true' then raise exception 'calculate_termination: %', v_r; end if;
  update public.employee_terminations set status = 'reviewed' where id = v_t;
  update public.employee_terminations set status = 'approved' where id = v_t;
  v_r := public.acct_sync_one('termination', v_t::text);
  if v_r->>'result' <> 'synced' then raise exception 'la salida no pasó a los libros: %', v_r; end if;
end $$;

select '1) liquidación' as caso, l.concept, l.side, l.amount, left(l.formula, 70) as formula
  from public.employee_termination_lines l where l.termination_id = (select id from sonda_ids where k = 't')
 order by l.position;
select '1b) neto' as caso, t.income_total, t.deduction_total, t.net, left(t.warnings::text, 300) as avisos
  from public.employee_terminations t where t.id = (select id from sonda_ids where k = 't');
select '2) julio (mes de salida)' as caso, s.paid_days, s.gross,
       (select string_agg(l.concept || ' ' || l.amount, ' · ' order by l.position) from public.payroll_lines l where l.slip_id = s.id) as rubros
  from public.payroll_slips s join public.payroll_runs r on r.id = s.run_id where r.period = date '2026-07-01';
select '3) aprobar' as caso, public.acct_approve_entries(jsonb_build_object('ids',
  (select coalesce(jsonb_agg(id), '[]'::jsonb) from public.journal_entries where status = 'draft'))) - 'rejected' as r;
select '4) asiento de la salida' as caso, e.entry_date,
       string_agg(coalesce(l.role, 'cuenta') || case when l.debit > 0 then ' D ' || l.debit else ' H ' || l.credit end,
                  ' · ' order by l.line_no) as lineas
  from public.journal_entries e join public.journal_lines l on l.entry_id = e.id
 where e.id in (select sp.entry_id from public.journal_source_postings sp where sp.source_type = 'termination')
 group by e.id, e.entry_date;
select '5) provisiones después de la salida (31-jul-2026)' as caso,
       public.acct_role_balance(b.legal_entity_id, 'd13_payable', date '2026-07-31') as d13_2_1_09,
       public.acct_role_balance(b.legal_entity_id, 'd14_payable', date '2026-07-31') as d14_2_1_10,
       public.acct_role_balance(b.legal_entity_id, 'vacation_provision', date '2026-07-31') as vacaciones_2_1_11,
       public.acct_role_balance(b.legal_entity_id, 'salaries_payable', date '2026-07-31') as sueldos_por_pagar
  from public.branches b where b.is_default;
