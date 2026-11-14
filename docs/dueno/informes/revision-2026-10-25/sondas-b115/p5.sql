create or replace function pg_temp.mk_client() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'b115c-' || v_id || '@ci.test');
  return v_id;
end $$;
do $$
declare
  v_admin   uuid := (select id from public.profiles where role = 'admin' order by created_at limit 1);
  v_client  uuid := pg_temp.mk_client();
  v_nope    uuid := pg_temp.mk_staff(array['orders.update_status']);
  v_cash    uuid := pg_temp.mk_staff(array['payments.confirm']);
  v_manager uuid := pg_temp.mk_staff(array['payments.refund']);
  v_manager2 uuid := pg_temp.mk_staff(array['payments.refund']);
  v_res     uuid := pg_temp.reservation(now() + interval '5 days', 'transferencia', null);
  v_res2    uuid := pg_temp.reservation(now() + interval '5 days', 'transferencia', null);
  v_r       jsonb;
  v_req     uuid;
begin
  raise notice 'client role=%', (select role from public.profiles where id = v_client);
  -- A. cliente
  perform pg_temp.as_user(v_client);
  raise notice 'A request(client): %', public.request_reservation_refund(jsonb_build_object('reservation_id', v_res, 'method', 'transferencia', 'reason_code', 'customer_request'))->>'error';
  raise notice 'A no_show(client): %', public.close_no_show_reservation(jsonb_build_object('reservation_id', v_res))->>'error';
  -- B. personal sin permisos
  perform pg_temp.as_user(v_nope);
  raise notice 'B request(no perm): %', public.request_reservation_refund(jsonb_build_object('reservation_id', v_res, 'method', 'transferencia', 'reason_code', 'customer_request'))->>'error';
  raise notice 'B no_show(no perm): %', public.close_no_show_reservation(jsonb_build_object('reservation_id', v_res))->>'error';
  -- Pedir como caja
  perform pg_temp.as_user(v_cash);
  v_r := public.request_reservation_refund(jsonb_build_object('reservation_id', v_res, 'method', 'transferencia', 'reason_code', 'customer_request'));
  v_req := (v_r->>'request_id')::uuid;
  raise notice 'request(cash): %', v_r;
  -- doble pedido
  raise notice 'second request same res: %', public.request_reservation_refund(jsonb_build_object('reservation_id', v_res, 'method', 'transferencia', 'reason_code', 'customer_request'))->>'message';
  -- la caja no puede ni rechazar su pedido
  raise notice 'requester reject own: %', public.decide_reservation_refund(jsonb_build_object('request_id', v_req, 'approve', false, 'note', 'me equivoque'))->>'error';
  -- D. approve inválido
  perform pg_temp.as_user(v_manager);
  begin
    v_r := public.decide_reservation_refund(jsonb_build_object('request_id', v_req, 'approve', 'maybe'));
    raise notice 'D approve=maybe: %', v_r;
  exception when others then raise notice 'D approve=maybe RAW ERROR: % %', sqlstate, sqlerrm; end;
  begin
    v_r := public.decide_reservation_refund(jsonb_build_object('request_id', v_req, 'approve', 1));
    raise notice 'D approve=1 (number): % (approved? %)', v_r->>'ok', v_r->>'approved';
  exception when others then raise notice 'D approve=1 RAW ERROR: % %', sqlstate, sqlerrm; end;
  -- E. dueño pide y se autoriza a sí mismo
  perform pg_temp.as_user(v_admin);
  v_r := public.request_reservation_refund(jsonb_build_object('reservation_id', v_res2, 'method', 'transferencia', 'reason_code', 'customer_request'));
  v_req := (v_r->>'request_id')::uuid;
  v_r := public.decide_reservation_refund(jsonb_build_object('request_id', v_req, 'approve', true));
  raise notice 'E admin self-approve: %', v_r;
end $$;
