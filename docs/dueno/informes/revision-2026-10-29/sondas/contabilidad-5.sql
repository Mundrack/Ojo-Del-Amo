-- Sonda contabilidad-5 (E4a, C2, C3, C4, C5): ventas, anticipo con el 10 %,
-- devolución en efectivo con el turno ya contado y la caja con faltante y
-- retiro, con datos sintéticos «PRUEBA …», en régimen general (15 %) y con los
-- libros vacíos desde mayo de 2025 (como la CI, dentro de la transacción).
-- Casos (calculados a mano antes):
--   P1 anticipo de la reserva, 10,00 por transferencia, verificado el 3-may:
--      Bancos D 10,00 / Anticipos de clientes (2.1.16) H 10,00.
--   O1 la cuenta de la reserva: 2 × 11,50 = 23,00 (base 20,00 + IVA 3,00), 10 %
--      de servicio 2,00 sobre la base, total 25,00; entregada y cobrada el 5-may
--      en efectivo por lo que falta (15,00):
--      Caja D 15,00 + 2.1.16 D 10,00 / Ventas 15 % H 20,00 + IVA H 3,00 +
--      Servicio por distribuir (2.1.17) H 2,00. Redondeo 0.
--   O2 venta 2 × 8,50 = 17,00 en efectivo (14,78 + 2,22), devuelta después de
--      contar el turno; la devolución sale por un movimiento de caja del turno
--      siguiente: al final Caja y «Valores por devolver» (2.1.14) quedan como
--      si no se hubiera vendido.
--   Turno 1 (5-may): fondo 50; entra 15 + 17; salida sin clasificar 5,00; retiro
--      20,00; esperado 57,00; contado 55,50 → faltante 1,50.
--   Turno 2 (6-may): fondo 55,50; devolución 17,00; contado 38,50.
--   Caja al final = 50 + 15 + 17 − 5 − 20 − 1,50 − 17 = 38,50 = contado.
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
create or replace function pg_temp.lines_of(p_type text, p_id uuid)
returns text language sql as $$
  select string_agg(l->>'key' || ' ' || case when (l->>'debit')::numeric > 0 then 'D ' || (l->>'debit') else 'H ' || (l->>'credit') end,
                    ' · ' order by sp.revision, l->>'key')
    from public.journal_source_postings sp cross join jsonb_array_elements(sp.lines) l
   where sp.source_type = p_type and sp.source_id = p_id::text;
$$;
create temp table sonda_ids (k text primary key, id uuid) on commit drop;

-- Libros vacíos, régimen general, método periódico, Facturación apagada (que no se emita nada).
set local session_replication_role = replica;
delete from public.journal_lines;
delete from public.journal_source_postings;
delete from public.journal_source_accounts;
delete from public.journal_entries;
delete from public.journal_counters;
delete from public.accounting_periods;
delete from public.reservation_refund_requests;
delete from public.reservation_payments;
delete from public.reservation_accounts;
delete from public.reservations;
set local session_replication_role = origin;
update public.accounting_settings set start_date = date '2025-05-01', inventory_method = 'periodic',
       last_synced_at = null, last_sync_result = null;
update public.legal_entities set regime = null where regime is not null;
update public.module_switches set enabled = true where key = 'module_contabilidad';
update public.module_switches set enabled = false where key = 'module_facturacion';
insert into sonda_ids values ('admin', pg_temp.mk_admin());
select pg_temp.as_user((select id from sonda_ids where k = 'admin'));

do $$
declare
  v_owner  uuid := (select id from sonda_ids where k = 'admin');
  v_branch uuid := (select id from public.branches where is_default limit 1);
  v_reg    uuid := (select id from public.cash_registers where kind = 'pos' and active order by created_at limit 1);
  v_r      jsonb;
  v_res    uuid; v_acc uuid; v_o1 uuid; v_o2 uuid; v_p1 uuid; v_s1 uuid; v_s2 uuid; v_out uuid; v_wd uuid; v_ref uuid;
  v_at     timestamptz;
begin
  -- Apertura: el fondo de la caja.
  v_r := public.acct_save_manual_entry(jsonb_build_object('entry_date', '2025-05-01', 'memo', 'PRUEBA apertura',
           'family', 'opening', 'lines', jsonb_build_array(
             jsonb_build_object('account_id', (select id from public.ledger_accounts where code = '1.1.01'), 'debit', 50),
             jsonb_build_object('account_id', (select id from public.ledger_accounts where code = '3.1'), 'credit', 50))));
  perform public.acct_approve_entries(jsonb_build_object('ids', jsonb_build_array(v_r->>'id')));

  -- Turno 1 (cerrado; su esperado se calcula al final, como settle de la CI).
  v_at := (date '2025-05-05' + time '09:00') at time zone 'America/Guayaquil';
  insert into public.cash_sessions (cash_register_id, branch_id, opened_by, opened_at, opening_float, status,
                                    expected_cash, counted_cash, difference, closed_by, closed_at)
  values (v_reg, v_branch, v_owner, v_at, 50, 'closed', 0, 55.50, 0, v_owner, v_at + interval '10 hours')
  returning id into v_s1;

  -- La reserva, su cuenta (O1) y el anticipo verificado (P1).
  insert into public.reservations (branch_id, reserved_at, people_count, holder_name, holder_phone, advance_plan,
                                   status, channel)
  values (v_branch, (date '2025-05-05' + time '13:00') at time zone 'America/Guayaquil', 2, 'PRUEBA reserva',
          '0999990005', 'total', 'abierta', 'panel')
  returning id into v_res;
  insert into public.reservation_accounts (reservation_id, position, name) values (v_res, 1, 'Cuenta 1')
  returning id into v_acc;
  insert into public.orders (customer_name, order_type, payment_method, status, payment_status, subtotal, total,
                             service_charge, reservation_at, reservation_account_id, branch_id, created_at, paid_at,
                             cash_session_id)
  values ('PRUEBA reserva', 'reserva', 'efectivo', 'entregado', 'pagada', 23.00, 25.00, 2.00,
          (date '2025-05-05' + time '13:00') at time zone 'America/Guayaquil', v_acc, v_branch,
          (date '2025-05-03' + time '10:00') at time zone 'America/Guayaquil',
          (date '2025-05-05' + time '14:00') at time zone 'America/Guayaquil', v_s1)
  returning id into v_o1;
  insert into public.order_items (order_id, name, quantity, unit_price, subtotal, preordered, prepaid)
  values (v_o1, 'PRUEBA plato', 2, 11.50, 23.00, true, 10.00);
  insert into public.reservation_payments (reservation_id, amount, method, status, verified_at, created_at)
  values (v_res, 10.00, 'transferencia', 'verificado', (date '2025-05-03' + time '11:00') at time zone 'America/Guayaquil',
          (date '2025-05-03' + time '10:30') at time zone 'America/Guayaquil')
  returning id into v_p1;

  -- O2: venta en efectivo del turno 1.
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal, total,
                             paid_at, created_at, branch_id, cash_session_id)
  values ('PRUEBA venta', 'restaurante', 'entregado', 'pagada', 'efectivo', 17.00, 17.00,
          (date '2025-05-05' + time '15:00') at time zone 'America/Guayaquil',
          (date '2025-05-05' + time '15:00') at time zone 'America/Guayaquil', v_branch, v_s1)
  returning id into v_o2;
  insert into public.order_items (order_id, name, quantity, unit_price, subtotal) values (v_o2, 'PRUEBA plato', 2, 8.50, 17.00);

  -- Salida sin clasificar y retiro al banco en el turno 1; se cuenta el turno.
  insert into public.cash_movements (session_id, kind, amount, reason, created_by, created_at)
  values (v_s1, 'out', 5.00, 'PRUEBA hielo', v_owner, (date '2025-05-05' + time '16:00') at time zone 'America/Guayaquil')
  returning id into v_out;
  insert into public.cash_movements (session_id, kind, amount, reason, created_by, created_at)
  values (v_s1, 'withdrawal', 20.00, 'PRUEBA retiro al banco', v_owner,
          (date '2025-05-05' + time '17:00') at time zone 'America/Guayaquil')
  returning id into v_wd;
  update public.cash_sessions set expected_cash = public.cash_expected(v_s1),
         difference = counted_cash - public.cash_expected(v_s1) where id = v_s1;

  insert into sonda_ids values ('o1', v_o1), ('o2', v_o2), ('p1', v_p1), ('s1', v_s1), ('out', v_out), ('wd', v_wd);
end $$;

select '0) turno 1' as caso, expected_cash as esperado, counted_cash as contado, difference as diferencia
  from public.cash_sessions where id = (select id from sonda_ids where k = 's1');

-- Pasar cada origen a los libros (uno por uno, sin la generación por rango).
select '1) sync ' || k as caso,
       public.acct_sync_one(t, (select id from sonda_ids where sonda_ids.k = x.k)::text)->>'result' as resultado
  from (values ('p1', 'reservation_payment'), ('o1', 'order'), ('o2', 'order'), ('out', 'cash_movement'),
               ('wd', 'cash_movement'), ('s1', 'cash_close')) x(k, t);
select '2) P1 anticipo' as caso, pg_temp.lines_of('reservation_payment', (select id from sonda_ids where k = 'p1')) as lineas;
select '2) O1 cuenta de la reserva con 10 %' as caso, pg_temp.lines_of('order', (select id from sonda_ids where k = 'o1')) as lineas;
select '2) O2 venta' as caso, pg_temp.lines_of('order', (select id from sonda_ids where k = 'o2')) as lineas;
select '2) turno 1: salida, retiro y cierre' as caso,
       pg_temp.lines_of('cash_movement', (select id from sonda_ids where k = 'out')) || ' || '
       || pg_temp.lines_of('cash_movement', (select id from sonda_ids where k = 'wd')) || ' || '
       || pg_temp.lines_of('cash_close', (select id from sonda_ids where k = 's1')) as lineas;
select '3) aprobar' as caso, public.acct_approve_entries(jsonb_build_object('ids',
  (select coalesce(jsonb_agg(id), '[]'::jsonb) from public.journal_entries where status = 'draft'))) - 'rejected' as r;

-- La devolución de O2 después de contar el turno: turno 2 y su movimiento de devolución.
do $$
declare
  v_owner  uuid := (select id from sonda_ids where k = 'admin');
  v_branch uuid := (select id from public.branches where is_default limit 1);
  v_reg    uuid := (select id from public.cash_registers where kind = 'pos' and active order by created_at limit 1);
  v_s2 uuid; v_ref uuid; v_at timestamptz := (date '2025-05-06' + time '09:00') at time zone 'America/Guayaquil';
begin
  insert into public.cash_sessions (cash_register_id, branch_id, opened_by, opened_at, opening_float, status,
                                    expected_cash, counted_cash, difference, closed_by, closed_at)
  values (v_reg, v_branch, v_owner, v_at, 55.50, 'closed', 0, 38.50, 0, v_owner, v_at + interval '10 hours')
  returning id into v_s2;
  update public.orders set payment_status = 'reembolsada' where id = (select id from sonda_ids where k = 'o2');
  insert into public.cash_movements (session_id, kind, amount, reason, created_by, created_at)
  values (v_s2, 'refund', 17.00, 'PRUEBA devolución del pedido', v_owner, v_at + interval '1 hour')
  returning id into v_ref;
  update public.cash_sessions set expected_cash = public.cash_expected(v_s2),
         difference = counted_cash - public.cash_expected(v_s2) where id = v_s2;
  insert into sonda_ids values ('s2', v_s2), ('ref', v_ref);
end $$;
select '4) turno 2' as caso, expected_cash, counted_cash, difference
  from public.cash_sessions where id = (select id from sonda_ids where k = 's2');
select '4) sync ' || k as caso,
       public.acct_sync_one(t, (select id from sonda_ids where sonda_ids.k = x.k)::text)->>'result' as resultado
  from (values ('o2', 'order'), ('ref', 'cash_movement'), ('s2', 'cash_close')) x(k, t);
select '4) O2 tras la devolución (todas sus revisiones)' as caso,
       pg_temp.lines_of('order', (select id from sonda_ids where k = 'o2')) as lineas;
select '4) movimiento de devolución' as caso, pg_temp.lines_of('cash_movement', (select id from sonda_ids where k = 'ref')) as lineas;
select '5) aprobar' as caso, public.acct_approve_entries(jsonb_build_object('ids',
  (select coalesce(jsonb_agg(id), '[]'::jsonb) from public.journal_entries where status = 'draft'))) - 'rejected' as r;

-- Cada asiento cuadra; los saldos al final.
select '6) asientos que no cuadran' as caso, count(*) from public.journal_entries e
 where (select sum(debit) - sum(credit) from public.journal_lines l where l.entry_id = e.id) <> 0;
select '6) saldos al ' || d as caso,
       public.acct_role_balance(le.id, 'cash_on_hand', d) as caja,
       public.acct_role_balance(le.id, 'cash_in_transit', d) as por_depositar,
       public.acct_role_balance(le.id, 'bank', d) as bancos,
       public.acct_role_balance(le.id, 'customer_advances', d) as anticipos_2_1_16,
       public.acct_role_balance(le.id, 'customer_refunds_payable', d) as por_devolver_2_1_14,
       public.acct_role_balance(le.id, 'service_charge_payable', d) as servicio_2_1_17,
       public.acct_role_balance(le.id, 'sales_revenue_taxed', d) as ventas_15,
       public.acct_role_balance(le.id, 'vat_payable', d) as iva,
       public.acct_role_balance(le.id, 'cash_shortage', d) as faltantes,
       public.acct_role_balance(le.id, 'cash_unclassified', d) as caja_por_clasificar
  from public.legal_entities le join public.branches b on b.legal_entity_id = le.id and b.is_default
  cross join (values (date '2025-05-31'), (date '2026-10-31')) x(d);
-- Fecha de los asientos de la devolución (el cambio lleva la fecha del cambio).
select '7) fechas' as caso, sp.source_type, sp.revision, sp.effective_date
  from public.journal_source_postings sp
 where sp.source_id in (select id::text from sonda_ids where k in ('o2', 'ref')) order by sp.source_type, sp.revision;
-- La conciliación de mayo de 2025 (fila de ventas «Lo cobrado» y caja).
select '8) conciliación may-2025' as caso, r->'sales' as ventas, r->'cash'->>'books' as caja_libros,
       r->'cash'->>'counted_total' as caja_contada
  from (select public.acct_reconciliation(jsonb_build_object('month', '2025-05')) as r) q;
