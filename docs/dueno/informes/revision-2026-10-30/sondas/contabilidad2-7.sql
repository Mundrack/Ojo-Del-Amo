-- Sonda contabilidad2-7 (R26, R27; F-281 y F-282): el cierre del ejercicio y
-- el aviso del asiento que nace en otro mes, ANTES y DESPUÉS de la migración
-- 20261030160000 (D102). Se corre dos veces:
--   antes:   cat contabilidad2-0-ayudantes.sql contabilidad2-7.sql
--   después: cat contabilidad2-0-ayudantes.sql ../../../../../supabase/migrations/20261030160000_cierre_del_ejercicio_completo_y_en_orden.sql contabilidad2-7.sql
-- Pasos: enero a noviembre de 2025 cerrados; una venta de diciembre (14,78 +
-- 2,22) aprobada; el cierre armado y aprobado; DESPUÉS, otra venta igual del
-- 20 de diciembre, aprobada; cerrar diciembre; volver a armar el cierre.
-- Luego la nómina de enero de 2026 cerrada con enero ya cerrado, y enero
-- reabierto (¿pasa el asiento a su fecha?).
create temp table sonda_res (paso int primary key, que text, r jsonb) on commit drop;
do $$
declare v_m date; v_r jsonb;
begin
  perform pg_temp.books(date '2025-01-01');
  for v_m in select g::date from generate_series(date '2025-01-01', date '2025-11-01', interval '1 month') g loop
    v_r := public.acct_set_period_status(jsonb_build_object('period', v_m, 'action', 'close'));
    if v_r->>'ok' is distinct from 'true' then raise exception 'no cerró %: %', v_m, v_r; end if;
  end loop;
  perform public.acct_sync_one('order', pg_temp.sale(date '2025-12-10', 'efectivo', '[[8.50, 2]]')::text);
  perform pg_temp.approve_all();
  insert into sonda_res values (1, 'armar el cierre', public.acct_close_year(jsonb_build_object('year', 2025)));
  perform pg_temp.approve_all();
  perform public.acct_sync_one('order', pg_temp.sale(date '2025-12-20', 'efectivo', '[[8.50, 2]]')::text);
  perform pg_temp.approve_all();
  insert into sonda_res values (2, 'cerrar diciembre con la venta tardía aprobada',
    public.acct_set_period_status(jsonb_build_object('period', '2025-12-01', 'action', 'close')));
  insert into sonda_res values (3, 'volver a armar el cierre', public.acct_close_year(jsonb_build_object('year', 2025)));
  perform pg_temp.approve_all();
  insert into sonda_res values (4, 'cerrar diciembre (otra vez)',
    public.acct_set_period_status(jsonb_build_object('period', '2025-12-01', 'action', 'close')));
end $$;
select paso, que, r - 'id' as respuesta from sonda_res order by paso;
select e.memo, e.status, e.number, pg_temp.lines_of(e.id) as lineas
  from public.journal_entries e where e.family = 'closing' order by e.created_at, e.id;
select a.code, a.name, sum(l.credit - l.debit) as saldo_al_31_dic
  from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
  join public.ledger_accounts a on a.id = l.account_id
 where e.status = 'posted' and a.type in ('income', 'expense') and e.entry_date between '2025-01-01' and '2025-12-31'
 group by a.code, a.name having sum(l.credit - l.debit) <> 0;
select public.acct_statements(jsonb_build_object('from', '2025-01-01', 'to', '2025-12-31'))->'financial_position'
         ->>'open_result' as resultado_sin_cerrar_al_31_dic;

-- F-282: la nómina de enero de 2026 cerrada con enero ya cerrado, y enero reabierto.
do $$
declare
  v_entity uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_emp uuid := pg_temp.pay_emp('Nomina', '9900000471', date '2024-01-01', 482);
  v_run uuid;
begin
  insert into sonda_res values (5, 'cerrar enero de 2026',
    public.acct_set_period_status(jsonb_build_object('period', '2026-01-01', 'action', 'close')));
  v_run := pg_temp.pay_close(date '2026-01-01', v_emp);
  insert into sonda_ids values ('run', v_run);
  perform public.acct_sync_one('payroll_run', v_run::text || ':' || v_entity::text);
end $$;
select 'nómina de enero, cerrada con enero cerrado' as caso, e.entry_date, e.warnings
  from public.journal_entries e
 where e.id = pg_temp.draft_of('payroll_run', (select id::text from sonda_ids where k = 'run') || ':'
                                || (select legal_entity_id from public.branches where is_default limit 1)::text);
do $$
declare v_entity uuid := (select legal_entity_id from public.branches where is_default limit 1);
begin
  insert into sonda_res values (6, 'reabrir enero',
    public.acct_set_period_status(jsonb_build_object('period', '2026-01-01', 'action', 'reopen',
                                                     'reason', 'PRUEBA nómina cerrada tarde')));
  perform public.acct_sync_one('payroll_run', (select id::text from sonda_ids where k = 'run') || ':' || v_entity::text);
end $$;
select paso, que, r from sonda_res where paso in (5, 6) order by paso;
select 'la misma nómina, con enero reabierto y generada otra vez' as caso, e.entry_date, e.warnings,
       (select count(*) from public.journal_entries d where d.status = 'draft' and d.family = 'payroll') as borradores_de_nomina
  from public.journal_entries e
 where e.id = pg_temp.draft_of('payroll_run', (select id::text from sonda_ids where k = 'run') || ':'
                                || (select legal_entity_id from public.branches where is_default limit 1)::text);
