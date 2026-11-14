-- Sonda contabilidad2-8 (R14; D70): un gasto fijo de 100,00 al mes desde el
-- 1-mar-2025, devengado el 31-mar y aprobado; después se anula («fue un
-- error») el 10-abr-2025 con marzo cerrado: la generación lo revierte con la
-- fecha de la anulación, una sola vez. Esperado: el 31-mar Gastos D 100,00 /
-- Gastos por pagar H 100,00; el 10-abr la reversión al revés; generar otra
-- vez no crea otra.
do $$
declare v_x uuid; v_r jsonb;
begin
  perform pg_temp.books(date '2025-03-01');
  insert into public.expenses (scope, name, amount, frequency, start_date, bill_day)
  values ('restaurante', 'PRUEBA · Seguro del local', 100, 'mensual', date '2025-03-01', 31)
  returning id into v_x;
  insert into sonda_ids values ('gasto', v_x);
  -- Clasificado (si no, queda «por clasificar» y marzo no cierra).
  v_r := public.acct_classify_source(jsonb_build_object('source_type', 'expense', 'source_id', v_x,
           'account_id', (select id from public.ledger_accounts where tenant_id = public.current_tenant_id() and code = '5.3.02')));
  v_r := public.acct_generate(jsonb_build_object('from', '2025-03-01', 'to', '2025-03-31'));
  perform pg_temp.approve_all();
  v_r := public.acct_set_period_status(jsonb_build_object('period', '2025-03-01', 'action', 'close'));
  if v_r->>'ok' is distinct from 'true' then raise exception 'marzo no cerró: %', v_r; end if;
  update public.expenses set voided_at = (date '2025-04-10' + time '10:00') at time zone 'America/Guayaquil',
         void_reason = 'PRUEBA fue un error' where id = v_x;
  perform public.acct_generate(jsonb_build_object('from', '2025-04-10', 'to', '2025-04-10'));
  perform public.acct_generate(jsonb_build_object('from', '2025-04-10', 'to', '2025-04-10'));
end $$;
select e.entry_date, e.status, pg_temp.lines_of(e.id) as lineas
  from public.journal_entries e
  join public.journal_source_postings sp on sp.entry_id = e.id
 where sp.source_type = 'expense' and sp.source_id like (select id::text from sonda_ids where k = 'gasto') || ':%'
 order by e.entry_date;
