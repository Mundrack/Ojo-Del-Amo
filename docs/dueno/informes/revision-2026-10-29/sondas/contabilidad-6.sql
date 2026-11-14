-- Sonda contabilidad-6 (E4a, C6 y C8): una compra y un gasto fijo, los dos
-- «PRUEBA …», pasan a los libros y se aprueban; después se anulan («fue un
-- error») y se vuelve a pasar cada origen. Compara lo que queda en los libros
-- con lo que muestra Finanzas (expense_amount_between, que ya ignora lo
-- anulado). Libros vacíos desde marzo de 2025, método periódico, régimen
-- general (como la CI, dentro de la transacción). Todo se deshace.
-- Esperado a mano: compra 30,00 → Costo A&B (5.1.01) D 30,00 / Compras por
-- conciliar (2.1.02) H 30,00; gasto fijo mensual de 100,00 sin día de cobro,
-- de marzo de 2025 → Gastos por clasificar (5.3.01) D 100,00 / Gastos por
-- pagar (2.1.03) H 100,00 el 31-mar.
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
create temp table sonda_ids (k text primary key, id uuid) on commit drop;

set local session_replication_role = replica;
delete from public.journal_lines;
delete from public.journal_source_postings;
delete from public.journal_source_accounts;
delete from public.journal_entries;
delete from public.journal_counters;
delete from public.accounting_periods;
set local session_replication_role = origin;
update public.accounting_settings set start_date = date '2025-03-01', inventory_method = 'periodic',
       last_synced_at = null, last_sync_result = null;
update public.legal_entities set regime = null where regime is not null;
update public.module_switches set enabled = true where key = 'module_contabilidad';
insert into sonda_ids values ('admin', pg_temp.mk_admin());
select pg_temp.as_user((select id from sonda_ids where k = 'admin'));

do $$
declare v_p uuid; v_e uuid;
begin
  insert into public.purchases (item_name, quantity, unit, unit_price, purchased_at, scope)
  values ('PRUEBA compra', 2, 'unidad', 15, (date '2025-03-13' + time '10:00') at time zone 'America/Guayaquil', 'restaurante')
  returning id into v_p;
  insert into public.expenses (scope, name, amount, frequency, start_date)
  values ('restaurante', 'PRUEBA gasto fijo', 100, 'mensual', date '2025-03-01')
  returning id into v_e;
  insert into sonda_ids values ('compra', v_p), ('gasto', v_e);
end $$;

select '1) sync compra' as caso, public.acct_sync_one('purchase', (select id from sonda_ids where k = 'compra')::text)->>'result' as r;
select '1) sync gasto de marzo' as caso,
       public.acct_sync_one('expense', (select id from sonda_ids where k = 'gasto')::text || ':2025-03')->>'result' as r;
select '1) borradores' as caso, e.family, e.entry_date,
       (select string_agg(coalesce(l.role, 'cuenta') || case when l.debit > 0 then ' D ' || l.debit else ' H ' || l.credit end,
                          ' · ' order by l.line_no) from public.journal_lines l where l.entry_id = e.id) as lineas
  from public.journal_entries e where e.status = 'draft' order by e.family;
select '2) aprobar' as caso, public.acct_approve_entries(jsonb_build_object('ids',
  (select coalesce(jsonb_agg(id), '[]'::jsonb) from public.journal_entries where status = 'draft'))) - 'rejected' as r;

-- 3) Se anulan los dos («fue un error»), como el panel (void_purchase / void_expense).
select '3) anular compra' as caso,
       public.void_purchase((select id from sonda_ids where k = 'compra'), 'PRUEBA se registró por error') as r;
select '3) anular gasto' as caso,
       public.void_expense((select id from sonda_ids where k = 'gasto'), 'PRUEBA se registró por error') as r;

-- 4) Se vuelve a pasar cada origen (como «Generar borradores»).
select '4) sync compra anulada' as caso,
       public.acct_sync_one('purchase', (select id from sonda_ids where k = 'compra')::text)->>'result' as r;
select '4) sync gasto anulado' as caso,
       public.acct_sync_one('expense', (select id from sonda_ids where k = 'gasto')::text || ':2025-03')->>'result' as r;
select '4) borradores nuevos' as caso, e.family, e.entry_date,
       (select string_agg(coalesce(l.role, 'cuenta') || case when l.debit > 0 then ' D ' || l.debit else ' H ' || l.credit end,
                          ' · ' order by l.line_no) from public.journal_lines l where l.entry_id = e.id) as lineas
  from public.journal_entries e where e.status = 'draft' order by e.family;

-- 5) Libros frente a Finanzas: lo que queda del gasto de marzo en cada lado.
select '5) gasto de marzo' as caso,
       (select public.acct_role_balance(b.legal_entity_id, 'expense_unclassified', date '2025-03-31')
          from public.branches b where b.is_default) as en_los_libros,
       public.expense_amount_between((select id from sonda_ids where k = 'gasto'), date '2025-03-01', date '2025-03-31') as en_finanzas;
select '5) compra de marzo' as caso,
       (select public.acct_role_balance(b.legal_entity_id, 'cost_of_sales_food', date '2026-12-31')
          from public.branches b where b.is_default) as costo_en_libros_tras_reversion_si_se_aprueba_no,
       (select count(*) from public.journal_entries where status = 'draft' and family = 'purchases') as borrador_de_reversion;
