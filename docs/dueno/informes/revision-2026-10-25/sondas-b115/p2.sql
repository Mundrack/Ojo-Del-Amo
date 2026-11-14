do $$
declare
  v_cash    uuid := pg_temp.mk_staff(array['payments.confirm']);
  v_manager uuid := pg_temp.mk_staff(array['payments.refund']);
  v_res     uuid := pg_temp.reservation(now() + interval '5 days', 'transferencia', null);
  v_past    uuid := pg_temp.reservation(now() - interval '3 hours', 'transferencia', null);
  v_r       jsonb;
  v_req     uuid;
  v_out     jsonb;
  v_day     date := (now() at time zone 'America/Guayaquil')::date;
begin
  perform pg_temp.as_user(v_cash);
  v_r := public.request_reservation_refund(jsonb_build_object('reservation_id', v_res, 'method', 'transferencia', 'reason_code', 'customer_request'));
  v_req := (v_r->>'request_id')::uuid;
  perform pg_temp.as_user(v_manager);
  v_r := public.decide_reservation_refund(jsonb_build_object('request_id', v_req, 'approve', true));
  raise notice 'decide transfer: %', v_r;
  v_r := public.close_no_show_reservation(jsonb_build_object('reservation_id', v_past));
  raise notice 'no_show: %', v_r;
  perform set_config('request.jwt.claims', '', true);
  -- fuentes de pago
  for v_out in select jsonb_build_object('id', p.id) from public.reservation_payments p where p.reservation_id in (v_res, v_past) loop
    perform public.acct_sync_one('reservation_payment', v_out->>'id');
  end loop;
  begin
    v_out := public.acct_sync_one('reservation_refund', v_req::text);
    raise notice 'sync refund: %', v_out;
  exception when others then raise notice 'sync refund ERROR: % %', sqlstate, sqlerrm; end;
  begin
    v_out := public.acct_sync_one('reservation_retained', v_past::text);
    raise notice 'sync retained: %', v_out;
  exception when others then raise notice 'sync retained ERROR: % %', sqlstate, sqlerrm; end;
  -- Y por el motor completo del día (como lo hace accounting-daily):
  v_out := public.acct_generate_core(v_day, v_day);
  raise notice 'acct_generate_core: ok=% synced=% error_count=% errors=%', v_out->>'ok', v_out->>'synced', v_out->>'error_count', v_out->'errors';
end $$;
