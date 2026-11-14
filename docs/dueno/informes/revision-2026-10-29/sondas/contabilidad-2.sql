-- Sonda contabilidad-2 (E4a, C13 y C15): «Generar borradores» de octubre de
-- 2026 (mes abierto) sobre los libros que ya tiene la base del dueño, como lo
-- haría el botón (tandas de 150 con su cursor). Después: generar otra vez no
-- cambia nada, aprobar todo y mirar la conciliación del mes. Actúa un dueño
-- sintético; todo se deshace (sonda-rollback.mjs).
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
-- Generar un rango entero, tanda por tanda, como GeneratePanel.
create or replace function pg_temp.gen_all(p_from date, p_to date)
returns jsonb language plpgsql as $$
declare
  v_r jsonb; v_after text; v_synced int := 0; v_unch int := 0; v_skip int := 0; v_err int := 0;
  v_errors jsonb := '[]'::jsonb; v_rounds int := 0;
begin
  loop
    v_r := public.acct_generate(jsonb_build_object('from', p_from, 'to', p_to, 'after', v_after));
    if v_r->>'ok' is distinct from 'true' then return v_r; end if;
    v_rounds := v_rounds + 1;
    v_synced := v_synced + (v_r->>'synced')::int;
    v_unch := v_unch + (v_r->>'unchanged')::int;
    v_skip := v_skip + (v_r->>'skipped')::int;
    v_err := v_err + (v_r->>'error_count')::int;
    v_errors := v_errors || coalesce(v_r->'errors', '[]'::jsonb);
    v_after := v_r->>'next';
    exit when v_after is null or v_rounds > 40;
  end loop;
  return jsonb_build_object('tandas', v_rounds, 'synced', v_synced, 'unchanged', v_unch, 'skipped', v_skip,
                            'errors', v_err, 'detalle_errores', v_errors,
                            'drafts', (select count(*) from public.journal_entries where status = 'draft'));
end $$;

update public.module_switches set enabled = true where key = 'module_contabilidad';
select pg_temp.as_user(pg_temp.mk_admin());

select 'antes: borradores' as caso, count(*) from public.journal_entries where status = 'draft';

-- 1) Generar octubre.
select '1) generar octubre' as caso, pg_temp.gen_all(date '2026-10-01', date '2026-10-31') as resultado;

-- Lo que dejó: borradores por familia, con su fecha, cuántas líneas y si cuadran.
select '1b) borrador ' || e.family || ' ' || e.entry_date as caso,
       (select count(*) from public.journal_lines l where l.entry_id = e.id) as lineas,
       (select sum(l.debit) from public.journal_lines l where l.entry_id = e.id) as debe,
       (select sum(l.credit) from public.journal_lines l where l.entry_id = e.id) as haber,
       (select count(*) from public.journal_source_postings sp where sp.entry_id = e.id) as origenes,
       left(e.warnings::text, 160) as avisos
  from public.journal_entries e where e.status = 'draft' order by e.entry_date, e.family;

-- 2) Generar otra vez: nada nuevo.
select '2) generar otra vez' as caso, pg_temp.gen_all(date '2026-10-01', date '2026-10-31') as resultado;

-- 3) Aprobar todo (como el dueño) y ver lo rechazado.
select '3) aprobar' as caso,
       public.acct_approve_entries(jsonb_build_object('ids',
         (select coalesce(jsonb_agg(id), '[]'::jsonb) from public.journal_entries where status = 'draft'))) as r;

-- 4) La conciliación de octubre ya con todo aprobado.
select '4) oct ' || fila as caso, libros, lo_que_paso, round(libros - lo_que_paso, 2) as diferencia
  from (select public.acct_reconciliation(jsonb_build_object('month', '2026-10')) as r) q
  cross join lateral (values
    ('1 ventas: cobrado (4 cuentas)', (r->'sales'->>'books')::numeric, (r->'sales'->>'paid')::numeric),
    ('2 ventas+IVA', (r->'sales'->>'revenue')::numeric + (r->'sales'->>'vat')::numeric,
       (r->'sales'->>'paid')::numeric - (r->'sales'->>'cancelled_paid')::numeric),
    ('3 caja', (r->'cash'->>'books')::numeric, (r->'cash'->>'counted_total')::numeric),
    ('5 nómina', (r->'payroll'->>'books')::numeric, (r->'payroll'->>'employer_cost')::numeric),
    ('6 motorizados', (r->'drivers'->>'payable')::numeric, (r->'drivers'->>'unpaid')::numeric)
  ) f(fila, libros, lo_que_paso);
select '4b) oct suspense' as caso, r->'suspense' as por_clasificar, r->>'drafts' as borradores, r->>'sync_errors' as errores
  from (select public.acct_reconciliation(jsonb_build_object('month', '2026-10')) as r) q;

-- 5) De dónde sale la Caja de octubre: líneas de Caja por familia y si llevan la marca de la caja.
select '5) caja oct · ' || e.family || case when l.cash_register_id is null then ' (sin marca)' else '' end as caso,
       sum(l.debit - l.credit) as movimiento, count(*) as lineas
  from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
  join public.ledger_accounts a on a.id = l.account_id
 where e.status = 'posted' and a.code = '1.1.01' and e.entry_date between '2026-10-01' and '2026-10-31'
 group by 1 order by 1;
-- El último turno de octubre y lo que había esperado vs. contado.
select '5b) turno' as caso, s.opened_at, s.closed_at, s.opening_float, s.expected_cash, s.counted_cash, s.difference
  from public.cash_sessions s where s.closed_at >= '2026-10-20' order by s.closed_at;
