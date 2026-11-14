-- Segunda revisión de la contabilidad (3-nov-2026) · ayudantes de las sondas.
-- No es una sonda: cada sonda N se corre con este archivo delante, en una
-- transacción que siempre se deshace:
--   cat contabilidad2-0-ayudantes.sql contabilidad2-N.sql > /tmp/sonda.sql
--   node ../herramientas-claude/sonda-rollback.mjs /tmp/sonda.sql
-- (las de «antes y después» llevan además la migración delante: ver cada una).
-- Datos sintéticos «PRUEBA …», sin datos personales. Copia los ayudantes de
-- scripts/sql/verificar-contabilidad.sql.

-- Régimen general, método periódico, sucursal de la Sierra sin cantón, caja
-- apagada y libros vacíos (como la CI), dentro de la transacción.
create or replace function pg_temp.preparar() returns void language plpgsql as $$
begin
  update public.legal_entities set regime = null where regime is not null;
  update public.accounting_settings set inventory_method = 'periodic' where inventory_method <> 'periodic';
  update public.branches set holiday_canton = null where holiday_canton is not null;
  update public.branches set labor_region = 'sierra' where labor_region <> 'sierra';
  update public.module_switches set enabled = false where key = 'module_caja' and enabled;
  update public.module_switches set enabled = true where key = 'module_contabilidad';
  set local session_replication_role = replica;
  delete from public.journal_lines;
  delete from public.journal_source_postings;
  delete from public.journal_source_accounts;
  delete from public.journal_entries;
  delete from public.journal_counters;
  delete from public.accounting_periods;
  update public.accounting_settings set start_date = null, last_synced_at = null, last_sync_result = null;
  delete from public.reservation_payments;
  delete from public.reservation_accounts;
  delete from public.reservations;
  delete from public.asset_depreciation_lines;
  delete from public.depreciation_periods;
  delete from public.asset_disposals;
  delete from public.asset_year_closes;
  delete from public.payroll_lines;
  delete from public.payroll_slips;
  delete from public.payroll_adjustments;
  delete from public.payroll_runs;
  delete from public.employee_termination_lines;
  delete from public.employee_terminations;
  delete from public.profit_sharing_lines;
  delete from public.profit_sharing_runs;
  delete from public.order_delivery;
  delete from public.order_events;
  delete from public.order_items;
  delete from public.orders;
  delete from public.cash_movements;
  delete from public.cash_sessions;
  delete from public.purchases;
  delete from public.expenses;
  delete from public.inventory_movements;
  delete from public.legal_entity_tax_history;
  set local session_replication_role = origin;
end $$;
create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
$$;
create or replace function pg_temp.mk_admin() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'sonda2-' || v_id || '@prueba.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
create or replace function pg_temp.books(p_start date) returns void language sql as $$
  update public.accounting_settings set start_date = p_start where tenant_id = public.current_tenant_id();
$$;
-- Un pedido cobrado: platos [[precio, cantidad], …], forma de pago, envío y servicio.
create or replace function pg_temp.sale(p_day date, p_method text, p_items jsonb, p_fee numeric default 0,
                                       p_service numeric default 0)
returns uuid language plpgsql as $$
declare
  v_id  uuid;
  v_at  timestamptz := (p_day + time '12:00') at time zone 'America/Guayaquil';
  v_sub numeric := (select sum((i->>0)::numeric * (i->>1)::numeric) from jsonb_array_elements(p_items) i);
begin
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal, total,
                             delivery_fee, service_charge, address, paid_at, created_at, branch_id)
  values ('PRUEBA venta', (case when p_fee > 0 then 'domicilio' else 'restaurante' end)::public.order_type, 'entregado',
          'pagada', p_method::public.payment_method, v_sub, v_sub + p_fee + p_service, p_fee, p_service,
          case when p_fee > 0 then 'PRUEBA' end, v_at, v_at, (select id from public.branches where is_default limit 1))
  returning id into v_id;
  insert into public.order_items (order_id, name, quantity, unit_price, subtotal)
  select v_id, 'PRUEBA plato', (i->>1)::int, (i->>0)::numeric, (i->>0)::numeric * (i->>1)::numeric
    from jsonb_array_elements(p_items) i;
  return v_id;
end $$;
create or replace function pg_temp.lines_of(p_entry uuid) returns text language sql as $$
  select string_agg(coalesce(l.role, 'account:' || a.code) || case when l.debit > 0 then ' D ' || l.debit else ' H ' || l.credit end,
                    ' · ' order by l.line_no)
    from public.journal_lines l join public.ledger_accounts a on a.id = l.account_id where l.entry_id = p_entry;
$$;
create or replace function pg_temp.draft_of(p_type text, p_id text) returns uuid language sql as $$
  select sp.entry_id from public.journal_source_postings sp join public.journal_entries e on e.id = sp.entry_id
   where sp.source_type = p_type and sp.source_id = p_id and e.status = 'draft' limit 1;
$$;
create or replace function pg_temp.approve_all() returns int language plpgsql as $$
declare v_r jsonb;
begin
  if not exists (select 1 from public.journal_entries where status = 'draft') then
    return 0;
  end if;
  v_r := public.acct_approve_entries(jsonb_build_object('ids',
           (select coalesce(jsonb_agg(id), '[]'::jsonb) from public.journal_entries where status = 'draft')));
  if v_r->>'ok' is distinct from 'true' or jsonb_array_length(v_r->'rejected') > 0 then
    raise exception 'no se aprobó todo: %', v_r;
  end if;
  return (v_r->>'approved')::int;
end $$;
create or replace function pg_temp.pay_emp(p_last text, p_id text, p_hired date, p_salary numeric)
returns uuid language plpgsql as $$
declare v_id uuid;
begin
  insert into public.employees (branch_id, first_names, last_names, id_number, birth_date, hired_on)
  values ((select id from public.branches where is_default limit 1), 'PRUEBA', p_last, p_id, date '1995-01-01', p_hired)
  returning id into v_id;
  insert into public.employee_payroll (employee_id, base_salary, hours_per_week) values (v_id, p_salary, 40);
  return v_id;
end $$;
create or replace function pg_temp.pay_close(p_period date, p_emp uuid) returns uuid language plpgsql as $$
declare v_run uuid;
begin
  insert into public.payroll_runs (period) values (p_period) returning id into v_run;
  perform public.payroll_calculate_slip(v_run, p_emp);
  update public.payroll_runs set status = 'closed', closed_at = now() where id = v_run;
  return v_run;
end $$;
create temp table sonda_ids (k text primary key, id uuid) on commit drop;
select pg_temp.preparar();
insert into sonda_ids values ('owner', pg_temp.mk_admin());
select pg_temp.as_user((select id from sonda_ids where k = 'owner'));
