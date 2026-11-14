do $$
declare
  v_cash uuid := pg_temp.mk_staff(array['payments.confirm', 'orders.create']);
  v_res  uuid := pg_temp.reservation(now() + interval '10 hours', 'transferencia', null);
  v_r    jsonb;
begin
  perform pg_temp.as_user(v_cash);
  raise notice 'before reschedule: %', public.request_reservation_refund(jsonb_build_object('reservation_id', v_res, 'method', 'transferencia', 'reason_code', 'customer_request'))->>'error';
  v_r := public.reschedule_reservation(jsonb_build_object('reservation_id', v_res, 'reservation_at', now() + interval '5 days'));
  raise notice 'reschedule: %', v_r;
  raise notice 'after reschedule: ok=%', public.request_reservation_refund(jsonb_build_object('reservation_id', v_res, 'method', 'transferencia', 'reason_code', 'customer_request'))->>'ok';
end $$;
