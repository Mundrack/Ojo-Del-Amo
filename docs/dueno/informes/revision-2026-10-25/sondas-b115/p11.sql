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
  v_mgr    uuid := pg_temp.mk_staff(array['payments.refund', 'orders.update_status', 'payments.confirm']);
  v_r      jsonb;
  v_res    uuid;
  v_pay    uuid;
  v_ana    uuid;
  v_luis_acc uuid;
begin
  perform set_config('request.jwt.claims', '', true);
  v_r := public.create_reservation(jsonb_build_object('client_ref', gen_random_uuid(), 'customer_name', 'CI Reserva', 'customer_phone', '0990000071',
      'reservation_at', now() + interval '3 days', 'people_count', 6, 'advance_plan', 'total', 'payment_method', 'transferencia',
      'payment_receipt_url', pg_temp.receipt(), 'consent_version', (select value #>> '{}' from public.app_settings where key = 'privacy_version')),
    jsonb_build_array(
      jsonb_build_object('name', 'Ana', 'items', jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.item('Rack de Cordero'), 'quantity', 1), jsonb_build_object('menu_item_id', pg_temp.item('Limonada'), 'quantity', 2))),
      jsonb_build_object('name', 'Luis', 'items', jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.item('Limonada'), 'quantity', 1)))));
  v_res := (v_r->>'reservation_id')::uuid;
  select id into v_pay from public.reservation_payments where reservation_id = v_res;
  perform pg_temp.as_user(v_cash);
  perform public.verify_reservation_payment(jsonb_build_object('payment_id', v_pay, 'approve', true));
  -- Ana llega y se cobra su cuenta (todo estaba prepagado: por cobrar 0)
  select o.id into v_ana from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id where a.reservation_id = v_res and a.name = 'Ana';
  v_r := public.confirm_payment(jsonb_build_object('order_id', v_ana, 'payment_method', 'transferencia', 'billing', jsonb_build_object('type', 'consumidor_final')));
  raise notice 'confirm Ana: ok=% % %', v_r->>'ok', v_r->>'error', v_r->>'message';
  -- Luis no llega. La hora de la reserva pasa.
  perform set_config('request.jwt.claims', '', true);
  update public.reservations set reserved_at = now() - interval '3 hours' where id = v_res;
  raise notice 'reservation status now: %, net advance=%', (select status from public.reservations where id = v_res), public.reservation_advance_net(v_res);
  perform pg_temp.as_user(v_mgr);
  raise notice 'no_show: %', public.close_no_show_reservation(jsonb_build_object('reservation_id', v_res))->>'message';
  perform pg_temp.as_user(v_cash);
  raise notice 'request refund: %', public.request_reservation_refund(jsonb_build_object('reservation_id', v_res, 'method', 'transferencia', 'reason_code', 'out_of_stock'))->>'message';
  select a.id into v_luis_acc from public.reservation_accounts a where a.reservation_id = v_res and a.name = 'Luis';
  perform pg_temp.as_user(v_mgr);
  raise notice 'cancel Luis account: %', public.cancel_reservation_account(jsonb_build_object('account_id', v_luis_acc, 'reason_code', 'customer_request'))->>'message';
end $$;
