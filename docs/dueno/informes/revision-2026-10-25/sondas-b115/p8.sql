do $$
declare
  v_cash uuid := pg_temp.mk_staff(array['payments.confirm']);
  v_res  uuid := pg_temp.reservation(now() + interval '5 days', 'transferencia', null);
  v_r    jsonb;
begin
  perform pg_temp.as_user(v_cash);
  v_r := public.request_reservation_refund(jsonb_build_object('reservation_id', v_res, 'method', 'transferencia', 'reason_code', 'customer_request'));
  perform set_config('request.jwt.claims', '', true);
  begin
    delete from auth.users where id = v_cash;
    raise notice 'user deleted OK';
  exception when others then raise notice 'DELETE auth.users ERROR: % %', sqlstate, left(sqlerrm, 200); end;
end $$;
