-- Simula el arreglo del CHECK (solo dentro de esta transacción) para ver los libros completos
alter table public.journal_source_postings drop constraint journal_source_postings_source_type_check;
alter table public.journal_source_postings add constraint journal_source_postings_source_type_check
  check (source_type = any (array['order','cash_movement','cash_close','purchase','expense','driver_cost','payroll_run',
   'depreciation_period','asset_event','inventory_day','termination','profit_sharing','reservation_payment',
   'reservation_refund','reservation_retained']));
do $$
declare
  v_cash    uuid := pg_temp.mk_staff(array['payments.confirm']);
  v_manager uuid := pg_temp.mk_staff(array['payments.refund']);
  v_sess    uuid := pg_temp.open_session(v_cash, 50);
  -- A: pagado en efectivo, devuelto en efectivo
  v_a       uuid := pg_temp.reservation(now() + interval '5 days', 'efectivo', v_sess);
  -- B: pagado por transferencia, devuelto por transferencia
  v_b       uuid := pg_temp.reservation(now() + interval '5 days', 'transferencia', null);
  -- C: pagado por transferencia, "No llegó"
  v_c       uuid := pg_temp.reservation(now() - interval '3 hours', 'transferencia', null);
  v_r       jsonb;
  v_req_a   uuid; v_req_b uuid;
  v_out     jsonb;
  v_day     date := (now() at time zone 'America/Guayaquil')::date;
  v_n       int;
begin
  perform pg_temp.as_user(v_cash);
  v_r := public.request_reservation_refund(jsonb_build_object('reservation_id', v_a, 'method', 'efectivo', 'reason_code', 'customer_request'));
  v_req_a := (v_r->>'request_id')::uuid;
  v_r := public.request_reservation_refund(jsonb_build_object('reservation_id', v_b, 'method', 'transferencia', 'reason_code', 'customer_request'));
  v_req_b := (v_r->>'request_id')::uuid;
  perform pg_temp.as_user(v_manager);
  raise notice 'A: %', public.decide_reservation_refund(jsonb_build_object('request_id', v_req_a, 'approve', true));
  raise notice 'B: %', public.decide_reservation_refund(jsonb_build_object('request_id', v_req_b, 'approve', true));
  raise notice 'C: %', public.close_no_show_reservation(jsonb_build_object('reservation_id', v_c));
  perform set_config('request.jwt.claims', '', true);
  -- Solo estas fuentes: todos los pagos de las 3 reservas, las 2 devoluciones, el movimiento de caja y lo retenido
  for v_out in select jsonb_build_object('t', 'reservation_payment', 'id', p.id::text) from public.reservation_payments p where p.reservation_id in (v_a, v_b, v_c)
    union all select jsonb_build_object('t', 'reservation_refund', 'id', q.id::text) from public.reservation_refund_requests q where q.reservation_id in (v_a, v_b)
    union all select jsonb_build_object('t', 'cash_movement', 'id', q.cash_movement_id::text) from public.reservation_refund_requests q where q.reservation_id in (v_a, v_b) and q.cash_movement_id is not null
    union all select jsonb_build_object('t', 'reservation_retained', 'id', v_c::text) loop
    perform public.acct_sync_one(v_out->>'t', v_out->>'id');
  end loop;
end $$;
-- Saldos por rol SOLO de las fuentes creadas aquí (desde el JSON de cada posting)
select sp.source_type, l->>'key' as role, sum(coalesce((l->>'debit')::numeric,0)) as debit, sum(coalesce((l->>'credit')::numeric,0)) as credit
  from public.journal_source_postings sp cross join jsonb_array_elements(sp.lines) l
 where sp.created_at >= transaction_timestamp()
 group by 1,2 order by 1,2;
select l->>'key' as role, sum(coalesce((l->>'debit')::numeric,0) - coalesce((l->>'credit')::numeric,0)) as net
  from public.journal_source_postings sp cross join jsonb_array_elements(sp.lines) l
 where sp.created_at >= transaction_timestamp()
 group by 1 order by 1;
