-- Sonda verif-contabilidad-1 (verificador adversario de la lente Contabilidad,
-- E4a): la parte de contabilidad-6 que el revisor NO probó: una nómina cerrada
-- cuyo mes ya está cerrado en Contabilidad. Pasos, con datos sintéticos
-- «PRUEBA …» y libros vacíos desde julio de 2026 (dentro de la transacción):
--   1) una persona con 482 y décimos mensuales; la nómina de julio calculada
--      pero todavía sin cerrar;
--   2) el dueño cierra julio en Contabilidad: ¿lo deja aunque la nómina del
--      mes no esté cerrada? (acct_set_period_status);
--   3) RRHH cierra la nómina y pasa a los libros: ¿con qué fecha y qué aviso
--      nace el borrador? (esperado por el código: 2026-08-01, primer día
--      abierto, sin aviso).
-- Esperado a mano de la nómina (N-2): bruto 482; IESS 45,55; D13 40,17; D14
-- 40,17; fondos 40,15 (ingresó el 1-ene-2025, ya más de un año); neto 556,94;
-- costo 681,13. Todo se deshace (sonda-rollback.mjs).
create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
$$;
create or replace function pg_temp.mk_admin()
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'sonda-verif-' || v_id || '@prueba.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
create temp table sonda_ids (k text primary key, id uuid) on commit drop;

set local session_replication_role = replica;
-- (se conserva journal_source_accounts: la clasificación de los gastos y de
-- la caja del dueño, para que el cierre de julio no tope con «por clasificar»)
delete from public.journal_lines;
delete from public.journal_source_postings;
delete from public.journal_entries;
delete from public.journal_counters;
delete from public.accounting_periods;
set local session_replication_role = origin;
update public.accounting_settings set start_date = date '2026-07-01', last_synced_at = null, last_sync_result = null;
update public.module_switches set enabled = true where key in ('module_contabilidad', 'module_rrhh');
insert into sonda_ids values ('admin', pg_temp.mk_admin());
select pg_temp.as_user((select id from sonda_ids where k = 'admin'));

do $$
declare v_emp uuid; v_run uuid;
begin
  insert into public.employees (branch_id, first_names, last_names, id_number, birth_date, hired_on)
  values ((select id from public.branches where is_default limit 1), 'PRUEBA', 'Mes cerrado', '9900002921',
          date '1995-01-01', date '2025-01-01')
  returning id into v_emp;
  insert into public.employee_payroll (employee_id, base_salary, hours_per_week, d13_mode, d14_mode)
  values (v_emp, 482, 40, 'monthly', 'monthly');
  insert into public.payroll_runs (period) values (date '2026-07-01') returning id into v_run;
  perform public.payroll_calculate_slip(v_run, v_emp);
  insert into sonda_ids values ('emp', v_emp), ('run', v_run);
end $$;

select '1) rol de julio (sin cerrar)' as caso, r.status, s.gross as bruto, s.net as neto, s.employer_cost as costo,
       (select string_agg(l.concept || ' ' || l.amount, ' · ' order by l.position) from public.payroll_lines l where l.slip_id = s.id) as rubros
  from public.payroll_runs r join public.payroll_slips s on s.run_id = r.id where r.id = (select id from sonda_ids where k = 'run');

-- 2) Contabilidad cierra julio con la nómina del mes todavía sin cerrar. El
--    cierre genera primero los borradores de la operación de julio que ya
--    tiene la base del dueño (acct_before_close): se aprueban y se reintenta.
select '2) cerrar julio, intento 1' as caso,
       public.acct_set_period_status(jsonb_build_object('period', '2026-07-01', 'action', 'close')) as r;
select '2) aprobar lo que generó el cierre' as caso, public.acct_approve_entries(jsonb_build_object('ids',
  (select coalesce(jsonb_agg(id), '[]'::jsonb) from public.journal_entries where status = 'draft'))) - 'rejected' as r,
  (select count(*) from public.journal_entries where family = 'payroll') as borradores_de_nomina;
select '2) cerrar julio, intento 2' as caso,
       public.acct_set_period_status(jsonb_build_object('period', '2026-07-01', 'action', 'close')) as r;
select '2b) julio cerrado?' as caso, public.acct_period_closed(b.legal_entity_id, date '2026-07-31') as cerrado
  from public.branches b where b.is_default;

-- 3) RRHH cierra la nómina y la pasa a los libros.
update public.payroll_runs set status = 'closed', closed_at = now() where id = (select id from sonda_ids where k = 'run');
select '3) sync nómina' as caso,
       public.acct_sync_one('payroll_run', (select id from sonda_ids where k = 'run')::text || ':'
         || (select legal_entity_id from public.branches where is_default limit 1)::text) as r;
select '3b) borrador de la nómina de julio' as caso, e.entry_date, e.fiscal_year, e.status, e.warnings,
       (select string_agg(coalesce(l.role, 'cuenta') || case when l.debit > 0 then ' D ' || l.debit else ' H ' || l.credit end,
                          ' · ' order by l.line_no) from public.journal_lines l where l.entry_id = e.id) as lineas,
       (select sum(l.debit) from public.journal_lines l where l.entry_id = e.id) as debe
  from public.journal_entries e where e.family = 'payroll';
-- La conciliación de nómina de julio y de agosto: ¿dónde queda el costo?
select '4) conciliación ' || m as caso, r->'payroll' as nomina
  from (values ('2026-07'), ('2026-08')) x(m)
  cross join lateral (select public.acct_reconciliation(jsonb_build_object('month', x.m)) as r) q;
