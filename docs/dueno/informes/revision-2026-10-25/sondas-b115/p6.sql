create or replace function pg_temp.mk_staff_in(p_keys text[], p_branch uuid) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid(); v_role uuid; k text;
begin
  insert into auth.users (id, email) values (v_id, 'b115b-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA personal B11.5', 'b115b-' || v_id || '@ci.test', 'active', false);
  insert into public.roles (name) values ('PRUEBA rol B11.5b ' || v_id) returning id into v_role;
  foreach k in array p_keys loop
    insert into public.role_permissions (role_id, permission_key) values (v_role, k);
  end loop;
  insert into public.staff_roles (user_id, role_id, branch_id) values (v_id, v_role, p_branch);
  return v_id;
end $$;
do $$
declare
  v_b2      uuid;
  v_cash2   uuid;
  v_mgr2    uuid;
  v_cash    uuid := pg_temp.mk_staff(array['payments.confirm']);
  v_mgr     uuid := pg_temp.mk_staff(array['payments.refund']);
  v_res     uuid := pg_temp.reservation(now() + interval '5 days', 'transferencia', null);
  v_past    uuid := pg_temp.reservation(now() - interval '2 hours', 'transferencia', null);
  v_r       jsonb;
  v_req     uuid;
begin
  insert into public.branches (legal_entity_id, name) select legal_entity_id, 'PRUEBA sucursal 2' from public.branches where is_default returning id into v_b2;
  v_cash2 := pg_temp.mk_staff_in(array['payments.confirm'], v_b2);
  v_mgr2 := pg_temp.mk_staff_in(array['payments.refund'], v_b2);
  -- caja de la otra sucursal intenta pedir
  perform pg_temp.as_user(v_cash2);
  raise notice 'other-branch request: %', public.request_reservation_refund(jsonb_build_object('reservation_id', v_res, 'method', 'transferencia', 'reason_code', 'customer_request'))->>'error';
  -- request legit then other-branch manager decides
  perform pg_temp.as_user(v_cash);
  v_r := public.request_reservation_refund(jsonb_build_object('reservation_id', v_res, 'method', 'transferencia', 'reason_code', 'customer_request'));
  v_req := (v_r->>'request_id')::uuid;
  perform pg_temp.as_user(v_mgr2);
  raise notice 'other-branch decide: %', public.decide_reservation_refund(jsonb_build_object('request_id', v_req, 'approve', true))->>'error';
  raise notice 'other-branch no_show: %', public.close_no_show_reservation(jsonb_build_object('reservation_id', v_past))->>'error';
  -- el que solo tiene payments.confirm (cash) no decide (aunque no sea quien pidió: otro cajero)
  perform pg_temp.as_user((select pg_temp.mk_staff(array['payments.confirm'])));
  raise notice 'other cashier (confirm only) decide: %', public.decide_reservation_refund(jsonb_build_object('request_id', v_req, 'approve', true))->>'error';
end $$;
