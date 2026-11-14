create or replace function pg_temp.item(p_name text) returns uuid language sql as $$
  select id from public.menu_items where name = p_name and archived_at is null order by created_at limit 1;
$$;
create or replace function pg_temp.receipt() returns text language sql as $$
  select public.app_storage_host() || '/storage/v1/object/public/payment-receipts/2026-10-22/'
         || replace(gen_random_uuid()::text, '-', '') || '.png';
$$;
do $$
declare
  v_cash   uuid := pg_temp.mk_staff(array['payments.confirm', 'orders.create', 'orders.update_status']);
  v_mgr    uuid := pg_temp.mk_staff(array['payments.refund', 'orders.update_status']);
  v_r      jsonb;
  v_res    uuid;
  v_pay    uuid;
  v_req    uuid;
  v_ana    uuid;
  v_luis   uuid;
begin
  perform set_config('request.jwt.claims', '', true);
  v_r := public.create_reservation(jsonb_build_object('client_ref', gen_random_uuid(), 'customer_name', 'CI Reserva', 'customer_phone', '0990000071',
      'reservation_at', now() + interval '3 days', 'people_count', 6, 'advance_plan', 'total', 'payment_method', 'transferencia',
      'payment_receipt_url', pg_temp.receipt(), 'consent_version', (select value #>> '{}' from public.app_settings where key = 'privacy_version')),
    jsonb_build_array(
      jsonb_build_object('name', 'Ana', 'items', jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.item('Rack de Cordero'), 'quantity', 1), jsonb_build_object('menu_item_id', pg_temp.item('Limonada'), 'quantity', 2))),
      jsonb_build_object('name', 'Luis', 'items', jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.item('Limonada'), 'quantity', 1)))));
  raise notice 'create: %', v_r;
  v_res := (v_r->>'reservation_id')::uuid;
  select id into v_pay from public.reservation_payments where reservation_id = v_res;
  perform pg_temp.as_user(v_cash);
  raise notice 'verify: %', public.verify_reservation_payment(jsonb_build_object('payment_id', v_pay, 'approve', true))->>'ok';
  raise notice 'advance net=% ; prepaid per order: %', public.reservation_advance_net(v_res),
    (select jsonb_agg(jsonb_build_object('acc', a.name, 'prepaid', public.order_advance_applied(o.id), 'total', o.total)) from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id where a.reservation_id = v_res);
  v_r := public.request_reservation_refund(jsonb_build_object('reservation_id', v_res, 'method', 'transferencia', 'reason_code', 'customer_request'));
  raise notice 'request: %', v_r;
  v_req := (v_r->>'request_id')::uuid;
  perform pg_temp.as_user(v_mgr);
  raise notice 'decide: %', public.decide_reservation_refund(jsonb_build_object('request_id', v_req, 'approve', true));
  raise notice 'after: reservation=% | orders=% | net=%', (select status from public.reservations where id = v_res),
    (select jsonb_agg(jsonb_build_object('acc', a.name, 'status', o.status, 'pay', o.payment_status, 'prepaid', public.order_advance_applied(o.id), 'can_undo', public.order_can_undo(o))) from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id where a.reservation_id = v_res),
    public.reservation_advance_net(v_res);
  -- el personal intenta reactivar una cuenta cancelada (deshacer) con un UPDATE directo como "authenticated"
  declare v_n int;
  begin
    perform pg_temp.as_user((select id from public.profiles where role = 'admin' order by created_at limit 1));
    set local role authenticated;
    update public.orders set status = 'nueva' where reservation_account_id = (select id from public.reservation_accounts where reservation_id = v_res and name = 'Ana');
    get diagnostics v_n = row_count;
    raise notice 'update rows affected: % ; status now: %', v_n, (select status from public.orders where reservation_account_id = (select id from public.reservation_accounts where reservation_id = v_res and name = 'Ana'));
  exception when others then raise notice 'reactivate blocked: % %', sqlstate, sqlerrm; end;
  reset role;
  -- registrar un pago nuevo en la reserva cancelada
  perform pg_temp.as_user(v_cash);
  raise notice 'register payment on cancelled: %', public.register_reservation_payment(jsonb_build_object('reservation_id', v_res, 'amount', 5, 'method', 'transferencia'))->>'message';
  -- seguimiento público
  perform set_config('request.jwt.claims', '', true);
  raise notice 'track: %', (select jsonb_path_query_array(public.track_orders_v2(array(select o.id from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id where a.reservation_id = v_res)), '$.orders[*].reservation'));
end $$;
