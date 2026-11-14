-- Sonda contabilidad2-5 (R22): las utilidades del ejercicio 2025 con una
-- utilidad líquida de 1 000,00, una persona «PRUEBA» que trabajó todo el año
-- y el RUC que lleva contabilidad (dentro de la transacción). Lo que calcula
-- profit_sharing_compute hoy y su asiento. Esperado a mano (CT art. 97):
-- 10 % = 100,00 por días y 5 % = 50,00 por cargas (sin cargas, también por
-- días, PROBABLE); total 150,00 al 31-dic-2025 a 5.2.09 contra 2.1.15.
-- Solo se muestran totales (sin nombres).
set local session_replication_role = replica;
update public.legal_entities set keeps_books = true;
set local session_replication_role = origin;
insert into public.legal_parameter_versions (key, scope, value, applies_from, applies_to, legal_basis, status, provisional)
select v.key, v.scope, v.value, date '2025-01-01', date '2025-12-31', 'PRUEBA sonda: copia de 2026', 'approved', true
  from public.legal_parameter_versions v
 where v.status = 'approved' and v.key in ('ir_table', 'ir_basic_fraction', 'family_basket', 'holidays', 'local_holidays')
   and v.applies_from = date '2026-01-01'
   and not exists (select 1 from public.legal_parameter_versions w
                    where w.key = v.key and w.scope = v.scope and w.status = 'approved'
                      and w.applies_from <= date '2025-12-31' and coalesce(w.applies_to, date '2025-01-01') >= date '2025-01-01');
do $$
declare
  v_entity uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_emp uuid := pg_temp.pay_emp('Utilidades', '9900000451', date '2024-01-01', 482);
  v_m date;
  v_run uuid;
  v_ps uuid;
begin
  perform pg_temp.books(date '2025-01-01');
  -- Sus doce nóminas de 2025, cerradas (las utilidades cuentan los días del año).
  for v_m in select g::date from generate_series(date '2025-01-01', date '2025-12-01', interval '1 month') g loop
    v_run := pg_temp.pay_close(v_m, v_emp);
  end loop;
  insert into public.profit_sharing_runs (legal_entity_id, fiscal_year, profit_base, profit_source_note)
  values (v_entity, 2025, 1000, 'PRUEBA sonda') returning id into v_ps;
  perform public.profit_sharing_compute(v_ps);
  insert into sonda_ids values ('ps', v_ps);
  update public.profit_sharing_runs set status = 'reviewed' where id = v_ps;
  update public.profit_sharing_runs set status = 'approved' where id = v_ps;
  perform public.acct_sync_one('profit_sharing', v_ps::text);
end $$;
select r.profit_base, r.participation_total, r.dignified_total,
       (select count(*) from public.profit_sharing_lines l where l.run_id = r.id) as personas,
       (select sum(l.share_days) from public.profit_sharing_lines l where l.run_id = r.id) as diez_por_ciento,
       (select sum(l.share_dependents) from public.profit_sharing_lines l where l.run_id = r.id) as cinco_por_ciento
  from public.profit_sharing_runs r where r.id = (select id from sonda_ids where k = 'ps');
select e.entry_date, pg_temp.lines_of(e.id) as asiento
  from public.journal_entries e where e.id = pg_temp.draft_of('profit_sharing', (select id::text from sonda_ids where k = 'ps'));
