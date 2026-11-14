-- Sonda contabilidad-1 (E4a, lente Contabilidad, C15): los reportes y las
-- conciliaciones sobre los libros que YA tiene la base local del dueño
-- (julio-octubre de 2026, sembrados con «PRUEBA · …»). No crea operación:
-- solo enciende el módulo y actúa como un dueño sintético para poder llamar a
-- las RPC de lectura. Todo se deshace (sonda-rollback.mjs).
-- Qué mira:
--   a) balance de comprobación: debe = haber y saldos deudores = acreedores;
--   b) estados: Activo = Pasivo + Patrimonio + resultado sin cerrar;
--   c) libro diario: numerado en los meses cerrados, provisional en octubre;
--   d) conciliaciones de jul, ago, sep y oct: cada fila (libros, lo que pasó,
--      diferencia) tal como la muestra ReconciliationPanel.tsx.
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

update public.module_switches set enabled = true where key = 'module_contabilidad';
select pg_temp.as_user(pg_temp.mk_admin());

-- a) Balance de comprobación de julio a septiembre y de julio a octubre.
select 'a) balance ' || x.rango as caso,
       r->'totals'->>'debit' as debe, r->'totals'->>'credit' as haber,
       r->'totals'->>'closing_debit' as saldo_deudor, r->'totals'->>'closing_credit' as saldo_acreedor,
       (r->'totals'->>'debit')::numeric = (r->'totals'->>'credit')::numeric
         and (r->'totals'->>'closing_debit')::numeric = (r->'totals'->>'closing_credit')::numeric as cuadra
  from (values ('jul-sep', '2026-07-01', '2026-09-30'), ('jul-oct', '2026-07-01', '2026-10-31')) x(rango, f, t)
  cross join lateral (select public.acct_trial_balance(jsonb_build_object('from', x.f, 'to', x.t)) as r) q;

-- b) Estados financieros: A = P + Pat + resultado sin cerrar.
select 'b) estados ' || x.rango as caso,
       r->'income_statement'->>'income' as ingresos, r->'income_statement'->>'expenses' as gastos,
       r->'income_statement'->>'result' as resultado,
       r->'financial_position'->>'assets' as activo, r->'financial_position'->>'liabilities' as pasivo,
       r->'financial_position'->>'equity' as patrimonio, r->'financial_position'->>'open_result' as resultado_abierto,
       r->'financial_position'->>'balanced' as cuadra
  from (values ('sep', '2026-09-01', '2026-09-30'), ('jul-oct', '2026-07-01', '2026-10-31')) x(rango, f, t)
  cross join lateral (select public.acct_statements(jsonb_build_object('from', x.f, 'to', x.t)) as r) q;

-- c) Libro diario: cuántos numerados y cuántos provisionales por mes.
select 'c) diario ' || to_char((e->>'entry_date')::date, 'YYYY-MM') as caso,
       count(*) filter (where e->>'number' is not null) as numerados,
       count(*) filter (where (e->>'provisional')::boolean) as provisionales,
       min((e->>'number')::int) as primero, max((e->>'number')::int) as ultimo
  from jsonb_array_elements(public.acct_journal(jsonb_build_object('from', '2026-07-01', 'to', '2026-10-31',
                                                                   'limit', 1000))->'entries') e
 group by 1 order by 1;

-- d) Conciliaciones: las filas de ReconciliationPanel.tsx (libros, lo que pasó, diferencia).
select 'd) ' || m || ' ' || fila as caso, libros, lo_que_paso, round(libros - lo_que_paso, 2) as diferencia
  from (values ('2026-07'), ('2026-08'), ('2026-09'), ('2026-10')) mm(m)
  cross join lateral (select public.acct_reconciliation(jsonb_build_object('month', mm.m)) as r) q
  cross join lateral (values
    ('1 ventas: cobrado (caja+bancos+tarjetas+por identificar)', (r->'sales'->>'books')::numeric, (r->'sales'->>'paid')::numeric),
    ('2 ventas+IVA frente a cobrado no cancelado', (r->'sales'->>'revenue')::numeric + (r->'sales'->>'vat')::numeric,
       (r->'sales'->>'paid')::numeric - (r->'sales'->>'cancelled_paid')::numeric),
    ('3 caja: libros frente al último conteo', (r->'cash'->>'books')::numeric, (r->'cash'->>'counted_total')::numeric),
    ('4 IVA', (r->'vat'->>'books')::numeric, (r->'vat'->>'invoiced')::numeric),
    ('5 nómina: gastos de personal frente al costo del empleador', (r->'payroll'->>'books')::numeric,
       (r->'payroll'->>'employer_cost')::numeric),
    ('6 motorizados', (r->'drivers'->>'payable')::numeric, (r->'drivers'->>'unpaid')::numeric),
    ('7 finanzas frente a contabilidad', (r->'finance'->>'books_revenue')::numeric + (r->'finance'->>'books_vat')::numeric
       - (r->'finance'->>'books_returns')::numeric, (r->'finance'->>'revenue')::numeric)
  ) f(fila, libros, lo_que_paso)
 order by m, fila;

-- d2) Lo que explica la fila 1 en septiembre (mes cerrado, todo aprobado): el
-- movimiento de las cuatro cuentas por familia del asiento.
select 'd2) sep · ' || e.family || ' · ' || coalesce(l.role, 'manual:' || a.code) as caso,
       sum(l.debit - l.credit) as movimiento
  from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
  join public.ledger_accounts a on a.id = l.account_id
 where e.status = 'posted' and e.entry_date between '2026-09-01' and '2026-09-30'
   and a.code in ('1.1.01', '1.1.03', '1.1.04', '1.1.90')
 group by e.family, coalesce(l.role, 'manual:' || a.code) order by 1;
