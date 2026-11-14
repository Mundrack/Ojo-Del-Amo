do $$
declare
  v_cash    uuid := pg_temp.mk_staff(array['payments.confirm']);
  v_mgr     uuid := pg_temp.mk_staff(array['payments.refund']);
  v_sess    uuid := pg_temp.open_session(v_cash, 50);
  v_sess2   uuid;
  v_a       uuid := pg_temp.reservation(now() + interval '5 days', 'efectivo', v_sess);
  v_b       uuid := pg_temp.reservation(now() + interval '5 days', 'transferencia', null);
  v_r       jsonb;
  v_req_a   uuid; v_req_b uuid;
begin
  raise notice 'expected before refunds (float 50 + cash advance 20): %', public.cash_expected(v_sess);
  perform pg_temp.as_user(v_cash);
  -- A: pagado en efectivo, devuelto por TRANSFERENCIA (el efectivo se queda en el cajón)
  v_r := public.request_reservation_refund(jsonb_build_object('reservation_id', v_a, 'method', 'transferencia', 'reason_code', 'customer_request'));
  v_req_a := (v_r->>'request_id')::uuid;
  -- B: pagado por transferencia, devuelto en EFECTIVO (sale del cajón)
  v_r := public.request_reservation_refund(jsonb_build_object('reservation_id', v_b, 'method', 'efectivo', 'reason_code', 'customer_request'));
  v_req_b := (v_r->>'request_id')::uuid;
  perform pg_temp.as_user(v_mgr);
  raise notice 'A decide: %', (public.decide_reservation_refund(jsonb_build_object('request_id', v_req_a, 'approve', true)))->>'ok';
  raise notice 'B decide: %', (public.decide_reservation_refund(jsonb_build_object('request_id', v_req_b, 'approve', true)))->>'ok';
  raise notice 'expected after (A cash stays in drawer, B pays 20 out): % (physical: 50 + 20 - 20 = 50)', public.cash_expected(v_sess);
  perform set_config('request.jwt.claims', '', true);
  raise notice 'cash_close(counted 50): %', public.cash_close(v_sess, 50, false);
end $$;
