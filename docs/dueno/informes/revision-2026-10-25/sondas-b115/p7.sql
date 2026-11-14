do $$
declare
  v_cash    uuid := pg_temp.mk_staff(array['payments.confirm', 'orders.create']);
  v_mgr     uuid := pg_temp.mk_staff(array['payments.refund']);
  v_res     uuid;
  v_r       jsonb;
  v_req     uuid;
  v_sess    uuid;
  v_ord     uuid;
begin
  -- G. después de pedir, entra otro pago verificado -> la devolución vence
  v_res := pg_temp.reservation(now() + interval '5 days', 'transferencia', null);
  -- hace falta "room": un plato pedido al reservar para que register_reservation_payment acepte más; lo forzamos con SQL directo
  perform pg_temp.as_user(v_cash);
  v_r := public.request_reservation_refund(jsonb_build_object('reservation_id', v_res, 'method', 'transferencia', 'reason_code', 'customer_request'));
  v_req := (v_r->>'request_id')::uuid;
  perform set_config('request.jwt.claims', '', true);
  insert into public.reservation_payments (reservation_id, amount, method, status, verified_at)
  values (v_res, 5, 'transferencia', 'verificado', now());
  perform pg_temp.as_user(v_mgr);
  v_r := public.decide_reservation_refund(jsonb_build_object('request_id', v_req, 'approve', true));
  raise notice 'G new verified payment -> %: % | req status=%', v_r->>'ok', v_r->>'message', (select status from public.reservation_refund_requests where id = v_req);

  -- H. por_verificar después de pedir
  v_res := pg_temp.reservation(now() + interval '5 days', 'transferencia', null);
  perform pg_temp.as_user(v_cash);
  v_r := public.request_reservation_refund(jsonb_build_object('reservation_id', v_res, 'method', 'transferencia', 'reason_code', 'customer_request'));
  v_req := (v_r->>'request_id')::uuid;
  perform set_config('request.jwt.claims', '', true);
  insert into public.reservation_payments (reservation_id, amount, method, status) values (v_res, 5, 'transferencia', 'por_verificar');
  perform pg_temp.as_user(v_mgr);
  v_r := public.decide_reservation_refund(jsonb_build_object('request_id', v_req, 'approve', true));
  raise notice 'H por_verificar -> %: % | req status=%', v_r->>'ok', v_r->>'message', (select status from public.reservation_refund_requests where id = v_req);

  -- I. cuenta cobrada
  v_res := pg_temp.reservation(now() + interval '5 days', 'transferencia', null);
  perform set_config('request.jwt.claims', '', true);
  update public.orders set payment_status = 'pagada', paid_at = now() where reservation_account_id in (select id from public.reservation_accounts where reservation_id = v_res);
  perform pg_temp.as_user(v_cash);
  raise notice 'I paid account request: %', public.request_reservation_refund(jsonb_build_object('reservation_id', v_res, 'method', 'transferencia', 'reason_code', 'customer_request'))->>'message';

  -- J. pendiente bloquea No llegó
  v_res := pg_temp.reservation(now() - interval '2 hours', 'transferencia', null);
  perform pg_temp.as_user(v_cash);
  v_r := public.request_reservation_refund(jsonb_build_object('reservation_id', v_res, 'method', 'transferencia', 'reason_code', 'out_of_stock'));
  raise notice 'J past reservation refund w/ out_of_stock: ok=% (reservation already past)', v_r->>'ok';
  perform pg_temp.as_user(v_mgr);
  raise notice 'J no_show with pending refund: %', public.close_no_show_reservation(jsonb_build_object('reservation_id', v_res))->>'message';
  -- K. la misma reserva pasada con 'customer_request' (política)
  v_res := pg_temp.reservation(now() - interval '2 hours', 'transferencia', null);
  perform pg_temp.as_user(v_cash);
  raise notice 'K past reservation customer_request: %', public.request_reservation_refund(jsonb_build_object('reservation_id', v_res, 'method', 'transferencia', 'reason_code', 'customer_request'))->>'error';
  raise notice 'K past reservation duplicate: %', public.request_reservation_refund(jsonb_build_object('reservation_id', v_res, 'method', 'transferencia', 'reason_code', 'duplicate'))->>'ok';

  -- L. límite de 48 h
  v_res := pg_temp.reservation(now() + interval '47 hours 59 minutes', 'transferencia', null);
  raise notice 'L 47h59 customer_request: %', public.request_reservation_refund(jsonb_build_object('reservation_id', v_res, 'method', 'transferencia', 'reason_code', 'customer_request'))->>'error';
  v_res := pg_temp.reservation(now() + interval '48 hours 1 minute', 'transferencia', null);
  raise notice 'L 48h01 customer_request: %', public.request_reservation_refund(jsonb_build_object('reservation_id', v_res, 'method', 'transferencia', 'reason_code', 'customer_request'))->>'ok';

  -- M. no llegó con por_verificar
  v_res := pg_temp.reservation(now() - interval '2 hours', 'transferencia', null);
  perform set_config('request.jwt.claims', '', true);
  insert into public.reservation_payments (reservation_id, amount, method, status) values (v_res, 5, 'transferencia', 'por_verificar');
  perform pg_temp.as_user(v_mgr);
  raise notice 'M no_show with por_verificar: %', public.close_no_show_reservation(jsonb_build_object('reservation_id', v_res))->>'message';
end $$;
