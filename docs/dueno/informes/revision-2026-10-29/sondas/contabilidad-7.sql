-- Sonda contabilidad-7 (E4a, C11 y C13): el cierre del ejercicio 2025 con
-- datos sintéticos «PRUEBA …» y libros vacíos (como la CI, dentro de la
-- transacción). Pasos:
--   a) apertura y una venta de marzo; se cierran enero a noviembre en orden
--      (numeración sin huecos);
--   b) Contabilidad A arma el cierre: A no lo aprueba (cuatro ojos), B sí;
--   c) DESPUÉS de aprobar el cierre entra una venta del 20 de diciembre: se
--      aprueba y diciembre cierra; ¿quedan resultados de 2025 sin pasar a 3.3?
--      ¿se puede rehacer el cierre?
--   d) las utilidades de 2025 aprobadas con diciembre ya cerrado: ¿en qué
--      fecha (y en qué ejercicio) entra su gasto?
-- Esperado a mano: venta de 17,00 = 14,78 + 2,22 (dos veces: marzo y
-- diciembre). Todo se deshace (sonda-rollback.mjs).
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
-- Una persona de Contabilidad (rol del sistema) con el acuerdo de confidencialidad.
create or replace function pg_temp.mk_member(p_ced text)
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'sonda-contab-' || v_id || '@prueba.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (tenant_id, user_id, full_name, cedula, email, status, must_change_password)
  values (public.current_tenant_id(), v_id, 'PRUEBA contabilidad', p_ced, 'sonda-contab-' || v_id || '@prueba.test',
          'active', false);
  insert into public.staff_roles (user_id, role_id)
  values (v_id, (select id from public.roles where system_key = 'accounting' limit 1));
  insert into public.confidentiality_agreements (tenant_id, user_id, version)
  values (public.current_tenant_id(), v_id, (select value #>> '{}' from public.app_settings where key = 'confidentiality_version'));
  return v_id;
end $$;
create or replace function pg_temp.sale(p_day date)
returns uuid language plpgsql as $$
declare v_id uuid; v_at timestamptz := (p_day + time '12:00') at time zone 'America/Guayaquil';
begin
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal, total,
                             paid_at, created_at, branch_id)
  values ('PRUEBA venta', 'restaurante', 'entregado', 'pagada', 'transferencia', 17, 17, v_at, v_at,
          (select id from public.branches where is_default limit 1))
  returning id into v_id;
  insert into public.order_items (order_id, name, quantity, unit_price, subtotal) values (v_id, 'PRUEBA plato', 2, 8.50, 17);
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
delete from public.asset_depreciation_lines;
delete from public.depreciation_periods;
delete from public.asset_disposals;
delete from public.asset_year_closes;
set local session_replication_role = origin;
update public.accounting_settings set start_date = date '2025-01-01', inventory_method = 'periodic',
       last_synced_at = null, last_sync_result = null;
update public.legal_entities set regime = null where regime is not null;
update public.module_switches set enabled = true where key = 'module_contabilidad';
update public.module_switches set enabled = false where key = 'module_facturacion';
insert into sonda_ids values ('owner', pg_temp.mk_admin()), ('a', pg_temp.mk_member('9900002911')),
                             ('b', pg_temp.mk_member('9900002912'));

-- a) Apertura, venta de marzo, meses de enero a noviembre cerrados.
select pg_temp.as_user((select id from sonda_ids where k = 'owner'));
do $$
declare v_r jsonb; v_o uuid; v_m date;
begin
  v_r := public.acct_save_manual_entry(jsonb_build_object('entry_date', '2025-01-01', 'memo', 'PRUEBA apertura',
           'family', 'opening', 'lines', jsonb_build_array(
             jsonb_build_object('account_id', (select id from public.ledger_accounts where code = '1.1.03'), 'debit', 100),
             jsonb_build_object('account_id', (select id from public.ledger_accounts where code = '3.1'), 'credit', 100))));
  perform public.acct_approve_entries(jsonb_build_object('ids', jsonb_build_array(v_r->>'id')));
  v_o := pg_temp.sale(date '2025-03-10');
  perform public.acct_sync_one('order', v_o::text);
  perform public.acct_approve_entries(jsonb_build_object('ids',
    (select jsonb_agg(id) from public.journal_entries where status = 'draft')));
  for v_m in select g::date from generate_series(date '2025-01-01', date '2025-11-01', interval '1 month') g loop
    v_r := public.acct_set_period_status(jsonb_build_object('period', v_m, 'action', 'close'));
    if v_r->>'ok' is distinct from 'true' then raise exception 'no cerró %: %', v_m, v_r; end if;
  end loop;
end $$;
select 'a) numeración 2025' as caso, array_agg(number order by number) as numeros, count(*) as asientos
  from public.journal_entries where fiscal_year = 2025 and status = 'posted';

-- b) Contabilidad A arma el cierre; A no lo aprueba; B sí.
select pg_temp.as_user((select id from sonda_ids where k = 'a'));
select 'b) A arma el cierre' as caso, public.acct_close_year(jsonb_build_object('year', 2025)) as r;
select 'b) A lo aprueba' as caso, public.acct_approve_entries(jsonb_build_object('ids',
  (select jsonb_agg(id) from public.journal_entries where family = 'closing'))) as r;
select pg_temp.as_user((select id from sonda_ids where k = 'b'));
select 'b) B lo aprueba' as caso, public.acct_approve_entries(jsonb_build_object('ids',
  (select jsonb_agg(id) from public.journal_entries where family = 'closing'))) - 'rejected' as r;
select 'b) líneas del cierre' as caso,
       (select string_agg(a.code || case when l.debit > 0 then ' D ' || l.debit else ' H ' || l.credit end, ' · ' order by l.line_no)
          from public.journal_lines l join public.ledger_accounts a on a.id = l.account_id where l.entry_id = e.id) as lineas
  from public.journal_entries e where e.family = 'closing';

-- c) Una venta del 20 de diciembre llega DESPUÉS del cierre aprobado.
select pg_temp.as_user((select id from sonda_ids where k = 'owner'));
do $$
declare v_o uuid := pg_temp.sale(date '2025-12-20');
begin
  insert into sonda_ids values ('venta_dic', v_o);
  perform public.acct_sync_one('order', v_o::text);
end $$;
select 'c) aprobar la venta de diciembre' as caso, public.acct_approve_entries(jsonb_build_object('ids',
  (select jsonb_agg(id) from public.journal_entries where status = 'draft'))) - 'rejected' as r;
select 'c) cerrar diciembre' as caso,
       public.acct_set_period_status(jsonb_build_object('period', '2025-12-01', 'action', 'close')) as r;
select 'c) resultados de 2025 que quedaron sin cerrar (al 31-dic)' as caso, a.code, a.name,
       sum(l.credit - l.debit) as saldo
  from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
  join public.ledger_accounts a on a.id = l.account_id
 where e.status = 'posted' and a.type in ('income', 'expense') and e.entry_date between '2025-01-01' and '2025-12-31'
 group by a.code, a.name having sum(l.credit - l.debit) <> 0;
select 'c) 3.3 resultado del ejercicio' as caso,
       (select public.acct_role_balance(b.legal_entity_id, 'current_year_result', date '2025-12-31')
          from public.branches b where b.is_default) as saldo_3_3;
select 'c) rehacer el cierre (diciembre cerrado)' as caso, public.acct_close_year(jsonb_build_object('year', 2025)) as r;
select 'c) reabrir diciembre' as caso,
       public.acct_set_period_status(jsonb_build_object('period', '2025-12-01', 'action', 'reopen',
                                                        'reason', 'PRUEBA rehacer el cierre')) as r;
select 'c) rehacer el cierre (diciembre abierto)' as caso, public.acct_close_year(jsonb_build_object('year', 2025)) as r;
select 'c) estados de enero de 2026' as caso,
       r->'income_statement'->>'ytd_result' as resultado_del_anio, r->'financial_position'->>'open_result' as resultado_abierto,
       r->'financial_position'->>'balanced' as cuadra
  from (select public.acct_statements(jsonb_build_object('from', '2026-01-01', 'to', '2026-01-31')) as r) q;

-- d) Utilidades de 2025 aprobadas con diciembre cerrado.
select 'd) cerrar diciembre otra vez' as caso,
       public.acct_set_period_status(jsonb_build_object('period', '2025-12-01', 'action', 'close')) ->> 'ok' as ok;
do $$
declare v_ps uuid;
begin
  insert into public.profit_sharing_runs (legal_entity_id, fiscal_year, profit_base, profit_source_note, status,
                                          participation_total, dignified_total)
  values ((select legal_entity_id from public.branches where is_default limit 1), 2025, 100, 'PRUEBA utilidades',
          'approved', 15, 0)
  returning id into v_ps;
  insert into sonda_ids values ('utilidades', v_ps);
  perform public.acct_sync_one('profit_sharing', v_ps::text);
end $$;
select 'd) borrador de las utilidades de 2025' as caso, e.entry_date, e.fiscal_year,
       (select string_agg(coalesce(l.role, 'cuenta') || case when l.debit > 0 then ' D ' || l.debit else ' H ' || l.credit end,
                          ' · ' order by l.line_no) from public.journal_lines l where l.entry_id = e.id) as lineas,
       left(e.warnings::text, 200) as avisos
  from public.journal_entries e
 where e.id in (select sp.entry_id from public.journal_source_postings sp
                 where sp.source_type = 'profit_sharing' and sp.source_id = (select id::text from sonda_ids where k = 'utilidades'));
