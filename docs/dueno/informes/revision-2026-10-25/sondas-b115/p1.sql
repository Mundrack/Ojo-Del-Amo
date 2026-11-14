do $$
declare
  v_cash    uuid := pg_temp.mk_staff(array['payments.confirm']);
  v_manager uuid := pg_temp.mk_staff(array['payments.refund']);
  v_sess    uuid := pg_temp.open_session(v_cash, 50);
  v_res     uuid := pg_temp.reservation(now() + interval '5 days', 'efectivo', v_sess);
  v_pay     uuid := (select id from public.reservation_payments where reservation_id = v_res);
  v_r       jsonb;
  v_req     uuid;
  v_mov     uuid;
  v_out     jsonb;
begin
  perform pg_temp.as_user(v_cash);
  v_r := public.request_reservation_refund(jsonb_build_object('reservation_id', v_res, 'method', 'efectivo', 'reason_code', 'customer_request'));
  raise notice 'request: %', v_r;
  v_req := (v_r->>'request_id')::uuid;
  perform pg_temp.as_user(v_manager);
  v_r := public.decide_reservation_refund(jsonb_build_object('request_id', v_req, 'approve', true));
  raise notice 'decide: %', v_r;
  select cash_movement_id into v_mov from public.reservation_refund_requests where id = v_req;
  perform set_config('request.jwt.claims', '', true);
  begin
    v_out := public.acct_sync_one('reservation_payment', v_pay::text);
    raise notice 'sync payment: %', v_out;
  exception when others then raise notice 'sync payment ERROR: % %', sqlstate, sqlerrm; end;
  begin
    v_out := public.acct_sync_one('reservation_refund', v_req::text);
    raise notice 'sync refund: %', v_out;
  exception when others then raise notice 'sync refund ERROR: % %', sqlstate, sqlerrm; end;
  begin
    v_out := public.acct_sync_one('cash_movement', v_mov::text);
    raise notice 'sync cash movement: %', v_out;
  exception when others then raise notice 'sync cash movement ERROR: % %', sqlstate, sqlerrm; end;
end $$;
select * from pg_temp.role_balances();
