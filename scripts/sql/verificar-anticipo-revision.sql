-- =====================================================================
-- Revisión adversaria de B11.5 (F-187 a F-198) · pruebas como postgres
-- (CI). Cada bloque va en una transacción que se deshace.
--
-- 1) F-187: la devolución en efectivo y lo retenido llegan a los libros
--    (Caja, Anticipos de clientes y Valores por devolver quedan en cero) y
--    la conciliación no cuenta el anticipo devuelto como cobrado.
-- 2) F-188: la devolución por transferencia sale del banco.
-- 3) F-189: en una reserva usada a medias (Ana pagó, Luis no llegó) «No
--    llegó» retiene solo lo de Luis y la reserva queda cerrada; también se
--    puede devolver ese saldo.
-- 4) F-190: la cuenta de quien pidió una devolución se puede borrar.
-- 5) F-191: reprogramar ya sin devolución no la reabre.
-- 6) F-193: approve se valida y quien pidió puede retirar su pedido.
-- 7) F-194: el seguimiento dice «devuelto» o «retenido» y no se ofrece
--    reactivar la cuenta.
-- 8) F-195: el cierre diario no deja ventas sin comprobante con
--    Facturación apagada fuera de producción.
-- 9) F-197: las notas de las devoluciones se van con «Eliminar mi cuenta»
--    y con la conservación.
-- 10) F-198: el flujo de caja muestra el anticipo el día que entró y la
--    devolución el día que salió.
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
declare v_sess uuid := gen_random_uuid();
begin
  insert into auth.sessions (id, user_id, created_at, updated_at, aal) values (v_sess, p_uid, now(), now(), 'aal2');
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2', 'session_id', v_sess,
      'amr', jsonb_build_array(jsonb_build_object('method', 'password',
                                                   'timestamp', floor(extract(epoch from now())))))::text, true);
end $$;
create or replace function pg_temp.mk_owner() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'b115r-owner-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
create or replace function pg_temp.mk_staff(p_keys text[]) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid(); v_role uuid; k text;
begin
  insert into auth.users (id, email) values (v_id, 'b115r-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA personal B11.5r', 'b115r-' || v_id || '@ci.test', 'active', false);
  insert into public.roles (name) values ('PRUEBA rol B11.5r ' || v_id) returning id into v_role;
  foreach k in array p_keys loop
    insert into public.role_permissions (role_id, permission_key) values (v_role, k);
  end loop;
  insert into public.staff_roles (user_id, role_id, branch_id)
  values (v_id, v_role, (select id from public.branches where is_default));
  return v_id;
end $$;
create or replace function pg_temp.open_session(p_user uuid) returns uuid language plpgsql as $$
declare v_sess uuid;
begin
  insert into public.cash_sessions (cash_register_id, branch_id, opened_by, opening_float, status)
  select r.id, b.id, p_user, 50, 'open'
    from public.branches b join public.cash_registers r on r.branch_id = b.id and r.kind = 'pos'
   where b.is_default order by r.created_at limit 1
  returning id into v_sess;
  return v_sess;
end $$;
-- Una reserva con una cuenta sin cobrar (20) y su anticipo verificado (20).
create or replace function pg_temp.reservation(p_at timestamptz, p_method text, p_session uuid) returns uuid
language plpgsql as $$
declare
  v_branch uuid := (select id from public.branches where is_default limit 1);
  v_res    uuid;
  v_acc    uuid;
  v_order  uuid;
begin
  insert into public.reservations (branch_id, reserved_at, people_count, holder_name, holder_phone, advance_plan,
                                   status, channel)
  values (v_branch, p_at, 2, 'PRUEBA B11.5r', '0999991151', 'total', 'abierta', 'panel')
  returning id into v_res;
  insert into public.reservation_accounts (reservation_id, position, name) values (v_res, 1, 'Cuenta 1')
  returning id into v_acc;
  insert into public.orders (customer_name, order_type, payment_method, status, subtotal, total, reservation_at,
                             reservation_account_id, branch_id)
  values ('PRUEBA B11.5r', 'reserva', 'transferencia', 'nueva', 20, 20, p_at, v_acc, v_branch)
  returning id into v_order;
  insert into public.order_items (order_id, name, quantity, unit_price, subtotal, preordered)
  values (v_order, 'PRUEBA plato', 1, 20, 20, true);
  insert into public.reservation_payments (reservation_id, amount, method, status, verified_at, cash_session_id)
  values (v_res, 20, p_method::public.payment_method, 'verificado', now(), p_session);
  perform public.reservation_apply_advance(v_res);
  return v_res;
end $$;
-- Ana (20,50, cobrada con el anticipo) y Luis (2,00, sin cobrar); anticipo 22,50.
create or replace function pg_temp.two_accounts(p_at timestamptz) returns uuid language plpgsql as $$
declare
  v_branch uuid := (select id from public.branches where is_default limit 1);
  v_res    uuid;
  v_a1     uuid;
  v_a2     uuid;
  v_o1     uuid;
  v_o2     uuid;
begin
  insert into public.reservations (branch_id, reserved_at, people_count, holder_name, holder_phone, advance_plan,
                                   status, channel)
  values (v_branch, p_at, 2, 'PRUEBA F-189', '0999991189', 'total', 'abierta', 'panel')
  returning id into v_res;
  insert into public.reservation_accounts (reservation_id, position, name) values (v_res, 1, 'Ana') returning id into v_a1;
  insert into public.reservation_accounts (reservation_id, position, name) values (v_res, 2, 'Luis') returning id into v_a2;
  insert into public.orders (customer_name, order_type, payment_method, status, payment_status, subtotal, total,
                             reservation_at, reservation_account_id, branch_id)
  values ('PRUEBA F-189', 'reserva', 'transferencia', 'nueva', 'pagada', 20.50, 20.50, p_at, v_a1, v_branch)
  returning id into v_o1;
  insert into public.order_items (order_id, name, quantity, unit_price, subtotal, preordered, prepaid)
  values (v_o1, 'PRUEBA plato de Ana', 1, 20.50, 20.50, true, 20.50);
  insert into public.orders (customer_name, order_type, payment_method, status, subtotal, total, reservation_at,
                             reservation_account_id, branch_id)
  values ('PRUEBA F-189', 'reserva', 'transferencia', 'nueva', 2, 2, p_at, v_a2, v_branch)
  returning id into v_o2;
  insert into public.order_items (order_id, name, quantity, unit_price, subtotal, preordered)
  values (v_o2, 'PRUEBA bebida de Luis', 1, 2, 2, true);
  insert into public.reservation_payments (reservation_id, amount, method, status, verified_at)
  values (v_res, 22.50, 'transferencia', 'verificado', now());
  perform public.reservation_apply_advance(v_res);
  return v_res;
end $$;
create or replace function pg_temp.account_order(p_res uuid, p_name text) returns uuid language sql as $$
  select o.id from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
   where a.reservation_id = p_res and (p_name is null or a.name = p_name) order by a.position limit 1;
$$;
-- Los libros listos: fecha de inicio y el módulo encendido.
create or replace function pg_temp.books() returns void language sql as $$
  update public.module_switches set enabled = true where key = 'module_contabilidad';
  -- El inicio de los libros es un primer día de mes (accounting_settings_start_date_check):
  -- en una base nueva no hay inicio y current_date - 40 casi nunca lo es.
  update public.accounting_settings
     set start_date = least(coalesce(start_date, current_date), date_trunc('month', current_date - 40)::date)
   where tenant_id = public.current_tenant_id();
$$;
-- Debe − haber de un rol en los asientos de esos orígenes (tipo:id) hechos en esta transacción.
create or replace function pg_temp.net(p_sources text[], p_key text) returns numeric language sql as $$
  select coalesce(sum(coalesce((l->>'debit')::numeric, 0) - coalesce((l->>'credit')::numeric, 0)), 0)
    from public.journal_source_postings sp cross join jsonb_array_elements(sp.lines) l
   where sp.created_at >= transaction_timestamp()
     and (sp.source_type || ':' || sp.source_id) = any(p_sources)
     and l->>'key' = p_key;
$$;
create or replace function pg_temp.sync(p_type text, p_id text) returns void language plpgsql as $$
begin
  perform public.acct_sync_one(p_type, p_id);
exception when others then
  raise exception 'FALLA: acct_sync_one(%, %) no pasó a los libros: % %', p_type, p_id, sqlstate, sqlerrm;
end $$;

-- ---------------------------------------------------------------------
-- 1) F-187: efectivo y «No llegó» en los libros; la conciliación
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_owner   uuid := pg_temp.mk_owner();
  v_cash    uuid := pg_temp.mk_staff(array['payments.confirm']);
  v_manager uuid := pg_temp.mk_staff(array['payments.refund']);
  v_sess    uuid := pg_temp.open_session(v_cash);
  v_res     uuid;
  v_past    uuid;
  v_pay     uuid;
  v_pay2    uuid;
  v_req     uuid;
  v_mov     uuid;
  v_r       jsonb;
  v_before  numeric;
  v_after   numeric;
  v_src     text[];
  v_month   text := to_char(now() at time zone 'America/Guayaquil', 'YYYY-MM');
begin
  perform pg_temp.books();
  perform pg_temp.as_user(v_owner);
  v_before := (public.acct_reconciliation(jsonb_build_object('month', v_month))->'sales'->>'paid')::numeric;
  v_res := pg_temp.reservation(now() + interval '5 days', 'efectivo', v_sess);
  v_past := pg_temp.reservation(now() - interval '3 hours', 'transferencia', null);
  select id into v_pay from public.reservation_payments where reservation_id = v_res;
  select id into v_pay2 from public.reservation_payments where reservation_id = v_past;
  perform pg_temp.as_user(v_cash);
  v_r := public.request_reservation_refund(jsonb_build_object('reservation_id', v_res, 'method', 'efectivo',
           'reason_code', 'customer_request'));
  v_req := (v_r->>'request_id')::uuid;
  perform pg_temp.as_user(v_manager);
  v_r := public.decide_reservation_refund(jsonb_build_object('request_id', v_req, 'approve', true));
  if v_r->>'ok' is distinct from 'true' then raise exception 'FALLA 1: autorizar: %', v_r; end if;
  v_r := public.close_no_show_reservation(jsonb_build_object('reservation_id', v_past));
  if v_r->>'ok' is distinct from 'true' then raise exception 'FALLA 1: «No llegó»: %', v_r; end if;
  select cash_movement_id into v_mov from public.reservation_refund_requests where id = v_req;
  perform pg_temp.as_user(v_owner);
  v_after := (public.acct_reconciliation(jsonb_build_object('month', v_month))->'sales'->>'paid')::numeric;
  perform set_config('request.jwt.claims', '', true);
  perform pg_temp.sync('reservation_payment', v_pay::text);
  perform pg_temp.sync('reservation_refund', v_req::text);
  perform pg_temp.sync('cash_movement', v_mov::text);
  perform pg_temp.sync('reservation_payment', v_pay2::text);
  perform pg_temp.sync('reservation_retained', v_past::text);
  v_src := array['reservation_payment:' || v_pay, 'reservation_refund:' || v_req, 'cash_movement:' || v_mov];
  if pg_temp.net(v_src, 'cash_on_hand') <> 0 or pg_temp.net(v_src, 'customer_advances') <> 0
     or pg_temp.net(v_src, 'customer_refunds_payable') <> 0 then
    raise exception 'FALLA 1: la devolución en efectivo no deja en cero caja (%), anticipos (%) y por devolver (%)',
      pg_temp.net(v_src, 'cash_on_hand'), pg_temp.net(v_src, 'customer_advances'),
      pg_temp.net(v_src, 'customer_refunds_payable');
  end if;
  v_src := array['reservation_payment:' || v_pay2, 'reservation_retained:' || v_past];
  if pg_temp.net(v_src, 'customer_advances') <> 0 or pg_temp.net(v_src, 'retained_advances') <> -20 then
    raise exception 'FALLA 1: lo retenido no pasa de anticipos (%) a anticipos retenidos (%)',
      pg_temp.net(v_src, 'customer_advances'), pg_temp.net(v_src, 'retained_advances');
  end if;
  -- La conciliación: el anticipo retenido entró (+20) y el devuelto, no.
  if v_after - v_before <> 20 then
    raise exception 'FALLA 1: la conciliación cuenta % de cobrado (esperado 20: el devuelto no cuenta)', v_after - v_before;
  end if;
  raise notice 'OK 1: devolución en efectivo y «No llegó» en los libros; la conciliación sin lo devuelto';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) F-188: por transferencia, sale del banco
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_cash    uuid := pg_temp.mk_staff(array['payments.confirm']);
  v_manager uuid := pg_temp.mk_staff(array['payments.refund']);
  v_res     uuid := pg_temp.reservation(now() + interval '5 days', 'transferencia', null);
  v_pay     uuid;
  v_req     uuid;
  v_src     text[];
begin
  perform pg_temp.books();
  select id into v_pay from public.reservation_payments where reservation_id = v_res;
  perform pg_temp.as_user(v_cash);
  v_req := (public.request_reservation_refund(jsonb_build_object('reservation_id', v_res, 'method', 'transferencia',
              'reason_code', 'customer_request'))->>'request_id')::uuid;
  perform pg_temp.as_user(v_manager);
  perform public.decide_reservation_refund(jsonb_build_object('request_id', v_req, 'approve', true));
  perform set_config('request.jwt.claims', '', true);
  perform pg_temp.sync('reservation_payment', v_pay::text);
  perform pg_temp.sync('reservation_refund', v_req::text);
  v_src := array['reservation_payment:' || v_pay, 'reservation_refund:' || v_req];
  if pg_temp.net(v_src, 'bank') <> 0 or pg_temp.net(v_src, 'customer_advances') <> 0
     or pg_temp.net(v_src, 'customer_refunds_payable') <> 0 then
    raise exception 'FALLA 2: por transferencia: bancos %, anticipos %, por devolver %',
      pg_temp.net(v_src, 'bank'), pg_temp.net(v_src, 'customer_advances'), pg_temp.net(v_src, 'customer_refunds_payable');
  end if;
  raise notice 'OK 2: la devolución por transferencia sale del banco';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) F-189: la reserva usada a medias
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_cash    uuid := pg_temp.mk_staff(array['payments.confirm']);
  v_manager uuid := pg_temp.mk_staff(array['payments.refund']);
  v_res     uuid := pg_temp.two_accounts(now() - interval '3 hours');
  v_res2    uuid := pg_temp.two_accounts(now() - interval '3 hours');
  v_luis    uuid := pg_temp.account_order(v_res, 'Luis');
  v_ana     uuid := pg_temp.account_order(v_res, 'Ana');
  v_r       jsonb;
  v_req     uuid;
begin
  perform pg_temp.as_user(v_manager);
  v_r := public.close_no_show_reservation(jsonb_build_object('reservation_id', v_res));
  if v_r->>'ok' is distinct from 'true' or (v_r->>'advance_retained')::numeric <> 2 then
    raise exception 'FALLA 3: «No llegó» con Ana cobrada debía retener 2,00 de Luis: %', v_r;
  end if;
  if (select status from public.reservations where id = v_res) <> 'cerrada'
     or (select status from public.orders where id = v_luis) <> 'cancelada'
     or (select cancel_reason_code from public.orders where id = v_luis) <> 'no_show'
     or (select payment_status from public.orders where id = v_ana) <> 'pagada'
     or (select status from public.orders where id = v_ana) = 'cancelada'
     or public.order_advance_applied(v_luis) <> 0 then
    raise exception 'FALLA 3: la reserva debía quedar cerrada, Luis cancelado sin anticipo y Ana cobrada';
  end if;
  if public.close_no_show_reservation(jsonb_build_object('reservation_id', v_res))->>'error' is distinct from 'invalid_state' then
    raise exception 'FALLA 3: retener dos veces';
  end if;
  -- El mismo saldo se puede devolver si la causa es del restaurante.
  perform pg_temp.as_user(v_cash);
  v_r := public.request_reservation_refund(jsonb_build_object('reservation_id', v_res2, 'method', 'transferencia',
           'reason_code', 'out_of_stock'));
  if v_r->>'ok' is distinct from 'true' or (v_r->>'amount')::numeric <> 2 then
    raise exception 'FALLA 3: pedir devolver el saldo de Luis: %', v_r;
  end if;
  v_req := (v_r->>'request_id')::uuid;
  perform pg_temp.as_user(v_manager);
  v_r := public.decide_reservation_refund(jsonb_build_object('request_id', v_req, 'approve', true));
  if v_r->>'ok' is distinct from 'true' or (select status from public.reservations where id = v_res2) <> 'cerrada' then
    raise exception 'FALLA 3: devolver el saldo debía cerrar la reserva: %', v_r;
  end if;
  raise notice 'OK 3: la reserva usada a medias retiene o devuelve solo el saldo de quien no llegó';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) F-190: la cuenta de quien pidió se puede borrar
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_cash uuid := pg_temp.mk_staff(array['payments.confirm']);
  v_res  uuid := pg_temp.reservation(now() + interval '5 days', 'transferencia', null);
  v_req  uuid;
begin
  perform pg_temp.as_user(v_cash);
  v_req := (public.request_reservation_refund(jsonb_build_object('reservation_id', v_res, 'method', 'transferencia',
              'reason_code', 'customer_request'))->>'request_id')::uuid;
  perform set_config('request.jwt.claims', '', true);
  begin
    delete from auth.users where id = v_cash;
  exception when others then
    raise exception 'FALLA 4: no se pudo borrar la cuenta de quien pidió: % %', sqlstate, sqlerrm;
  end;
  if (select requested_by from public.reservation_refund_requests where id = v_req) is not null then
    raise exception 'FALLA 4: requested_by debía quedar vacío';
  end if;
  raise notice 'OK 4: borrar la cuenta de quien pidió deja la devolución sin su nombre';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 5) F-191: reprogramar ya sin devolución no la reabre
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_cash uuid := pg_temp.mk_staff(array['payments.confirm', 'orders.create']);
  v_late uuid := pg_temp.reservation(now() + interval '10 hours', 'transferencia', null);
  v_ok   uuid := pg_temp.reservation(now() + interval '5 days', 'transferencia', null);
  v_r    jsonb;
begin
  perform pg_temp.as_user(v_cash);
  if public.request_reservation_refund(jsonb_build_object('reservation_id', v_late, 'method', 'transferencia',
       'reason_code', 'customer_request'))->>'error' is distinct from 'policy' then
    raise exception 'FALLA 5: a 10 horas la devolución no corresponde';
  end if;
  v_r := public.reschedule_reservation(jsonb_build_object('reservation_id', v_late,
           'reservation_at', now() + interval '5 days'));
  if v_r->>'ok' is distinct from 'true' then raise exception 'FALLA 5: reprogramar: %', v_r; end if;
  v_r := public.request_reservation_refund(jsonb_build_object('reservation_id', v_late, 'method', 'transferencia',
           'reason_code', 'customer_request'));
  if v_r->>'error' is distinct from 'policy' then
    raise exception 'FALLA 5: reprogramar ya sin devolución la reabrió: %', v_r;
  end if;
  -- Con tiempo de sobra, reprogramar no la cierra.
  perform public.reschedule_reservation(jsonb_build_object('reservation_id', v_ok, 'reservation_at', now() + interval '6 days'));
  v_r := public.request_reservation_refund(jsonb_build_object('reservation_id', v_ok, 'method', 'transferencia',
           'reason_code', 'customer_request'));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA 5: reprogramar con tiempo no debía cerrar la devolución: %', v_r;
  end if;
  raise notice 'OK 5: la regla de las 48 horas no se esquiva reprogramando';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 6) F-193: approve se valida; quien pidió puede retirar su pedido
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_cash    uuid := pg_temp.mk_staff(array['payments.confirm']);
  v_manager uuid := pg_temp.mk_staff(array['payments.refund']);
  v_res     uuid := pg_temp.reservation(now() + interval '5 days', 'transferencia', null);
  v_req     uuid;
  v_r       jsonb;
begin
  perform pg_temp.as_user(v_cash);
  v_req := (public.request_reservation_refund(jsonb_build_object('reservation_id', v_res, 'method', 'transferencia',
              'reason_code', 'customer_request'))->>'request_id')::uuid;
  perform pg_temp.as_user(v_manager);
  begin
    v_r := public.decide_reservation_refund(jsonb_build_object('request_id', v_req, 'approve', 'maybe'));
  exception when others then
    raise exception 'FALLA 6: approve = «maybe» rompió la función: % %', sqlstate, sqlerrm;
  end;
  if v_r->>'error' is distinct from 'invalid_input' then raise exception 'FALLA 6: approve = «maybe»: %', v_r; end if;
  v_r := public.decide_reservation_refund(jsonb_build_object('request_id', v_req, 'approve', 1));
  if v_r->>'error' is distinct from 'invalid_input' then raise exception 'FALLA 6: approve = 1 se tomó como sí: %', v_r; end if;
  perform pg_temp.as_user(v_cash);
  if public.decide_reservation_refund(jsonb_build_object('request_id', v_req, 'approve', true))->>'error'
     is distinct from 'forbidden' then
    raise exception 'FALLA 6: quien pidió no autoriza';
  end if;
  v_r := public.decide_reservation_refund(jsonb_build_object('request_id', v_req, 'approve', false,
           'note', 'Me equivoqué de reserva'));
  if v_r->>'ok' is distinct from 'true'
     or (select status from public.reservation_refund_requests where id = v_req) <> 'rechazada' then
    raise exception 'FALLA 6: quien pidió debía poder retirarla: %', v_r;
  end if;
  raise notice 'OK 6: approve validado y quien pidió retira su pedido';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 7) F-194: el seguimiento y «Deshacer»
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_cash    uuid := pg_temp.mk_staff(array['payments.confirm', 'orders.update_status']);
  v_manager uuid := pg_temp.mk_staff(array['payments.refund']);
  v_res     uuid := pg_temp.reservation(now() + interval '5 days', 'transferencia', null);
  v_past    uuid := pg_temp.reservation(now() - interval '3 hours', 'transferencia', null);
  v_order   uuid := pg_temp.account_order(v_res, null);
  v_order2  uuid := pg_temp.account_order(v_past, null);
  v_req     uuid;
  v_t       jsonb;
begin
  delete from public.rate_limits;
  perform pg_temp.as_user(v_cash);
  v_req := (public.request_reservation_refund(jsonb_build_object('reservation_id', v_res, 'method', 'transferencia',
              'reason_code', 'customer_request'))->>'request_id')::uuid;
  perform pg_temp.as_user(v_manager);
  perform public.decide_reservation_refund(jsonb_build_object('request_id', v_req, 'approve', true));
  perform public.close_no_show_reservation(jsonb_build_object('reservation_id', v_past));
  perform pg_temp.as_user(v_cash);
  if (select public.order_can_undo(o) from public.orders o where o.id = v_order) then
    raise exception 'FALLA 7: se ofrece reactivar la cuenta de una reserva devuelta';
  end if;
  perform set_config('request.jwt.claims', '', true);
  v_t := public.track_orders_v2(array[v_order])->'orders'->0->'reservation';
  if v_t->>'advance' is distinct from 'devuelto' or (v_t->>'paid')::numeric <> 0 then
    raise exception 'FALLA 7: el seguimiento de la cuenta devuelta: %', v_t;
  end if;
  v_t := public.track_orders_v2(array[v_order2])->'orders'->0->'reservation';
  if v_t->>'advance' is distinct from 'retenido' then
    raise exception 'FALLA 7: el seguimiento de «No llegó»: %', v_t;
  end if;
  raise notice 'OK 7: el seguimiento dice devuelto o retenido y no se ofrece reactivar';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 8) F-195: el cierre diario mira Facturación
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_branch uuid := (select id from public.branches where is_default limit 1);
  v_res    uuid;
  v_acc    uuid;
  v_order  uuid;
begin
  update public.module_switches set enabled = false where key = 'module_facturacion';
  update public.sri_issuer_settings set environment = 1
   where legal_entity_id = (select legal_entity_id from public.branches where id = v_branch);
  insert into public.reservations (branch_id, reserved_at, people_count, holder_name, advance_plan, status, channel)
  values (v_branch, now() - interval '2 days', 2, 'PRUEBA F-195', 'ninguno', 'abierta', 'panel') returning id into v_res;
  insert into public.reservation_accounts (reservation_id, position, name) values (v_res, 1, 'Cuenta 1') returning id into v_acc;
  insert into public.orders (customer_name, order_type, payment_method, status, payment_status, subtotal, total,
                             reservation_at, reservation_account_id, branch_id)
  values ('PRUEBA F-195', 'reserva', 'efectivo', 'nueva', 'pagada', 10, 10, now() - interval '2 days', v_acc, v_branch)
  returning id into v_order;
  perform public.reservations_closeout_daily();
  if exists (select 1 from public.uninvoiced_sales where order_id = v_order) then
    raise exception 'FALLA 8: con Facturación apagada en pruebas no debía quedar venta sin comprobante';
  end if;
  update public.module_switches set enabled = true where key = 'module_facturacion';
  perform public.reservations_closeout_daily();
  if not exists (select 1 from public.uninvoiced_sales where order_id = v_order) then
    raise exception 'FALLA 8: con Facturación encendida sí queda a la vista';
  end if;
  raise notice 'OK 8: el cierre diario solo deja a la vista lo que se va a facturar';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 9) F-197: las notas se van con «Eliminar mi cuenta» y la conservación
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_branch uuid := (select id from public.branches where is_default limit 1);
  v_client uuid := gen_random_uuid();
  v_staff  uuid := pg_temp.mk_staff(array['payments.confirm']);
  v_res    uuid;
  v_old    uuid;
  v_q1     uuid;
  v_q2     uuid;
  v_r      jsonb;
begin
  insert into auth.users (id, email) values (v_client, 'b115r-cliente-' || v_client || '@ci.test');
  insert into public.reservations (branch_id, reserved_at, people_count, holder_name, advance_plan, status, channel,
                                   customer_id)
  values (v_branch, now() + interval '5 days', 2, 'PRUEBA F-197', 'ninguno', 'abierta', 'web', v_client)
  returning id into v_res;
  insert into public.reservation_refund_requests (branch_id, reservation_id, amount, method, reason_code, note, requested_by)
  values (v_branch, v_res, 5, 'transferencia', 'customer_request', 'Devolver a la cuenta de PRUEBA', v_staff)
  returning id into v_q1;
  perform pg_temp.as_user(v_client);
  v_r := public.delete_my_account();
  if v_r->>'ok' is distinct from 'true' then raise exception 'FALLA 9: delete_my_account: %', v_r; end if;
  if (select note from public.reservation_refund_requests where id = v_q1) is not null then
    raise exception 'FALLA 9: «Eliminar mi cuenta» dejó la nota de la devolución';
  end if;
  perform set_config('request.jwt.claims', '', true);
  insert into public.reservations (branch_id, reserved_at, people_count, holder_name, holder_phone, advance_plan,
                                   status, channel)
  values (v_branch, now() - interval '100 days', 2, 'PRUEBA F-197 vieja', '0999991197', 'ninguno', 'cerrada', 'panel')
  returning id into v_old;
  insert into public.reservation_refund_requests (branch_id, reservation_id, amount, method, reason_code, note,
                                                  requested_by, status, decided_at, decision_note)
  values (v_branch, v_old, 5, 'transferencia', 'customer_request', 'Cuenta de PRUEBA', v_staff, 'rechazada',
          now() - interval '99 days', 'No corresponde, PRUEBA')
  returning id into v_q2;
  perform public.run_scheduled_retention('manual', 90, 7);
  if (select note is not null or decision_note is not null from public.reservation_refund_requests where id = v_q2) then
    raise exception 'FALLA 9: la conservación dejó las notas de la devolución';
  end if;
  raise notice 'OK 9: las notas de las devoluciones se van con el contacto';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 10) F-198: el flujo de caja con un anticipo devuelto
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_owner  uuid := pg_temp.mk_owner();
  v_branch uuid := (select id from public.branches where is_default limit 1);
  v_res    uuid;
  v_r      jsonb;
  d3       jsonb;
  d10      jsonb;
begin
  insert into public.reservations (branch_id, reserved_at, people_count, holder_name, advance_plan, status, channel)
  values (v_branch, '2025-03-15T20:00:00-05:00', 2, 'PRUEBA F-198', 'total', 'cancelada', 'panel') returning id into v_res;
  insert into public.reservation_payments (reservation_id, amount, method, status, verified_at, created_at)
  values (v_res, 20, 'transferencia', 'verificado', '2025-03-03T12:00:00-05:00', '2025-03-03T11:00:00-05:00');
  insert into public.reservation_refund_requests (branch_id, reservation_id, amount, method, reason_code, requested_by,
                                                  requested_at, status, decided_by, decided_at)
  values (v_branch, v_res, 20, 'transferencia', 'customer_request', v_owner, '2025-03-09T12:00:00-05:00', 'autorizada',
          v_owner, '2025-03-10T12:00:00-05:00');
  perform pg_temp.as_user(v_owner);
  v_r := public.finance_cashflow(date '2025-03-01', date '2025-03-31');
  select x into d3 from jsonb_array_elements(v_r->'data') x where x->>'day' = '2025-03-03';
  select x into d10 from jsonb_array_elements(v_r->'data') x where x->>'day' = '2025-03-10';
  if (d3->>'advances')::numeric is distinct from 20 or (d10->>'refunds')::numeric is distinct from 20
     or (v_r->>'refunds')::numeric is distinct from 20 or (d10->>'outflow')::numeric < 20 then
    raise exception 'FALLA 10: el anticipo debía entrar el 3 (%) y salir el 10 (%)', d3->>'advances', d10->>'refunds';
  end if;
  raise notice 'OK 10: el flujo de caja muestra la entrada y la salida del anticipo devuelto';
end $$;
rollback;

-- =====================================================================
-- Segunda revisión (27-oct): F-219 a F-223
-- =====================================================================

-- Una reserva de Ana (cobrada con el anticipo) y Luis, en 5 días, a la que
-- ya se le devolvió el saldo de Luis: queda cerrada y Luis cancelado.
create or replace function pg_temp.refunded_two(p_cash uuid, p_manager uuid) returns uuid language plpgsql as $$
declare
  v_res uuid := pg_temp.two_accounts(now() + interval '5 days');
  v_req uuid;
begin
  perform pg_temp.as_user(p_cash);
  v_req := (public.request_reservation_refund(jsonb_build_object('reservation_id', v_res, 'method', 'transferencia',
              'reason_code', 'customer_request'))->>'request_id')::uuid;
  perform pg_temp.as_user(p_manager);
  perform public.decide_reservation_refund(jsonb_build_object('request_id', v_req, 'approve', true));
  if (select status from public.reservations where id = v_res) <> 'cerrada' then
    raise exception 'preparación: la reserva devuelta debía quedar cerrada';
  end if;
  return v_res;
end $$;

-- ---------------------------------------------------------------------
-- 11) F-219: la cuenta de una reserva cerrada no se reactiva y el anticipo
--     devuelto no se vuelve a repartir
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_cash    uuid := pg_temp.mk_staff(array['payments.confirm', 'orders.update_status', 'orders.view']);
  v_manager uuid := pg_temp.mk_staff(array['payments.refund']);
  v_res     uuid := pg_temp.refunded_two(v_cash, v_manager);
  v_acc     uuid;
  v_order   uuid;
begin
  perform set_config('rv.luis', pg_temp.account_order(v_res, 'Luis')::text, true);
  -- Una cuenta nueva sin cobrar (como si alguien agregara platos): el anticipo devuelto no le toca.
  insert into public.reservation_accounts (reservation_id, position, name) values (v_res, 3, 'Pedro') returning id into v_acc;
  insert into public.orders (customer_name, order_type, payment_method, status, subtotal, total, reservation_at,
                             reservation_account_id, branch_id)
  values ('PRUEBA F-219', 'reserva', 'transferencia', 'nueva', 5, 5, now() + interval '5 days', v_acc,
          (select id from public.branches where is_default))
  returning id into v_order;
  insert into public.order_items (order_id, name, quantity, unit_price, subtotal, preordered)
  values (v_order, 'PRUEBA plato de Pedro', 1, 5, 5, true);
  perform public.reservation_apply_advance(v_res);
  if public.order_advance_applied(v_order) <> 0 then
    raise exception 'FALLA 11: el anticipo devuelto se volvió a repartir (%)', public.order_advance_applied(v_order);
  end if;
  perform pg_temp.as_user(v_cash);
end $$;
set local role authenticated;
do $$
begin
  begin
    update public.orders set status = 'nueva' where id = current_setting('rv.luis')::uuid;
    perform set_config('rv.patch', 'pasó', true);
  exception when insufficient_privilege then
    perform set_config('rv.patch', '42501', true);
  end;
end $$;
reset role;
do $$
begin
  if current_setting('rv.patch') <> '42501' then
    raise exception 'FALLA 11: la base dejó reactivar la cuenta de una reserva cerrada';
  end if;
  raise notice 'OK 11: la cuenta de una reserva cerrada no se reactiva y lo devuelto no se reparte otra vez';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 12) F-221: después de devolver, una reserva reabierta se puede cancelar
-- 13) F-222: si agregar platos falla, la reserva cerrada sigue cerrada
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_cash    uuid := pg_temp.mk_staff(array['payments.confirm', 'orders.update_status', 'orders.create', 'orders.view']);
  v_manager uuid := pg_temp.mk_staff(array['payments.refund']);
  v_res     uuid := pg_temp.refunded_two(v_cash, v_manager);
  v_res2    uuid := pg_temp.refunded_two(v_cash, v_manager);
  v_acc     uuid;
  v_order   uuid;
  v_r       jsonb;
begin
  -- 13) Una cuenta sin pedido y un plato que no existe.
  insert into public.reservation_accounts (reservation_id, position, name) values (v_res2, 3, 'Pedro') returning id into v_acc;
  perform pg_temp.as_user(v_cash);
  v_r := public.add_order_items(jsonb_build_object('account_id', v_acc,
           'items', jsonb_build_array(jsonb_build_object('menu_item_id', gen_random_uuid(), 'quantity', 1))));
  if v_r->>'ok' = 'true' or (select status from public.reservations where id = v_res2) <> 'cerrada' then
    raise exception 'FALLA 13: agregar un plato que no existe reabrió la reserva: % / %', v_r,
      (select status from public.reservations where id = v_res2);
  end if;
  -- 12) Pedro con un pedido sin cobrar, y la reserva abierta otra vez.
  insert into public.reservation_accounts (reservation_id, position, name) values (v_res, 3, 'Pedro') returning id into v_acc;
  insert into public.orders (customer_name, order_type, payment_method, status, subtotal, total, reservation_at,
                             reservation_account_id, branch_id)
  values ('PRUEBA F-221', 'reserva', 'transferencia', 'nueva', 5, 5, now() + interval '5 days', v_acc,
          (select id from public.branches where is_default))
  returning id into v_order;
  insert into public.order_items (order_id, name, quantity, unit_price, subtotal, preordered)
  values (v_order, 'PRUEBA plato de Pedro', 1, 5, 5, true);
  update public.reservations set status = 'abierta', closed_at = null where id = v_res;
  v_r := public.cancel_reservation_account(jsonb_build_object('account_id', v_acc, 'reason_code', 'customer_request'));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA 12: la cuenta nueva de una reserva ya devuelta no se pudo cancelar: %', v_r;
  end if;
  v_r := public.cancel_reservation(jsonb_build_object('reservation_id', v_res, 'reason_code', 'customer_request'));
  if v_r->>'error' = 'refund_request_required' then
    raise exception 'FALLA 12: cancelar la reserva pidió devolver un anticipo ya devuelto: %', v_r;
  end if;
  raise notice 'OK 12-13: la reserva ya devuelta se cancela, y agregar un plato que falla no la reabre';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 14) F-220: quien autoriza devoluciones ve la reserva cerrada con saldo
-- 15) F-223: retener ese saldo no queda como «No llegó»
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_owner   uuid := pg_temp.mk_owner();
  v_manager uuid := pg_temp.mk_staff(array['payments.refund']);
  v_branch  uuid := (select id from public.branches where is_default limit 1);
  v_res     uuid;
  v_acc     uuid;
  v_order   uuid;
begin
  insert into public.reservations (branch_id, reserved_at, people_count, holder_name, advance_plan, status, channel,
                                   closed_at)
  values (v_branch, now() - interval '2 days', 2, 'PRUEBA F-220', 'total', 'cerrada', 'panel', now() - interval '2 days')
  returning id into v_res;
  insert into public.reservation_accounts (reservation_id, position, name) values (v_res, 1, 'Cuenta 1') returning id into v_acc;
  insert into public.orders (customer_name, order_type, payment_method, status, payment_status, subtotal, total,
                             reservation_at, reservation_account_id, branch_id)
  values ('PRUEBA F-220', 'reserva', 'transferencia', 'entregado', 'pagada', 18, 18, now() - interval '2 days', v_acc,
          v_branch)
  returning id into v_order;
  insert into public.order_items (order_id, name, quantity, unit_price, subtotal, preordered, prepaid)
  values (v_order, 'PRUEBA plato', 1, 18, 18, true, 18);
  insert into public.reservation_payments (reservation_id, amount, method, status, verified_at)
  values (v_res, 20, 'transferencia', 'verificado', now() - interval '3 days');
  perform set_config('rv.res', v_res::text, true);
  perform set_config('rv.owner', v_owner::text, true);
  perform pg_temp.as_user(v_manager);
end $$;
set local role authenticated;
do $$
begin
  perform set_config('rv.seen',
    (select count(*) from public.reservations where id = current_setting('rv.res')::uuid)::text, true);
end $$;
reset role;
do $$
declare
  v_res uuid := current_setting('rv.res')::uuid;
  v_r   jsonb;
begin
  if current_setting('rv.seen') <> '1' then
    raise exception 'FALLA 14: quien autoriza devoluciones no ve la reserva cerrada con saldo';
  end if;
  perform pg_temp.as_user(current_setting('rv.owner')::uuid);
  v_r := public.close_no_show_reservation(jsonb_build_object('reservation_id', v_res));
  if v_r->>'ok' is distinct from 'true' or (v_r->>'advance_retained')::numeric <> 2
     or not exists (select 1 from public.audit_log where action = 'reservation.leftover_retained'
                     and target_id = v_res::text)
     or exists (select 1 from public.audit_log where action = 'reservation.no_show' and target_id = v_res::text)
     or exists (select 1 from public.ledger_accounts where code = '4.2.04'
                 and name = 'Anticipos retenidos (reservas no presentadas)') then
    raise exception 'FALLA 15: retener el saldo de una reserva atendida: %', v_r;
  end if;
  raise notice 'OK 14-15: la reserva cerrada con saldo se ve y retenerlo no queda como «No llegó»';
end $$;
rollback;
