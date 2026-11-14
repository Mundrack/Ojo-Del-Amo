-- =====================================================================
-- B11.5 + F-162 · El anticipo de una reserva: devolverlo en dos pasos,
-- retenerlo si el cliente no llega y no dejar reservas sin cerrar
-- (migración 20261027580000, docs/02 y docs/03) · pruebas como postgres
-- (CI). Cada bloque va en una transacción que se deshace.
--
-- 1) La caja pide devolver todo el anticipo; ella misma no lo autoriza;
--    otra persona con payments.refund sí: la reserva y sus cuentas se
--    cancelan y en los libros el anticipo sale de Bancos (por transferencia,
--    F-188; en efectivo pasa a «Valores por devolver» y la caja lo salda).
-- 2) La política: a menos de 48 horas, solo con una causa del restaurante.
-- 3) En efectivo: sin turno abierto no se pide; autorizada, sale del turno.
-- 4) «No llegó»: pasada la hora, el anticipo se retiene y va a «Anticipos
--    retenidos».
-- 5) El cierre diario: la cuenta cobrada sin entregar va a «Ventas sin
--    comprobante», queda un aviso y una devolución vieja vence.
-- 6) Finanzas (F-198): el anticipo sigue entrando el día que se verificó y
--    lo devuelto sale el día que se devolvió (no se borra hacia atrás).
-- Las personas son sintéticas.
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
create or replace function pg_temp.mk_staff(p_keys text[]) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid(); v_role uuid; k text;
begin
  insert into auth.users (id, email) values (v_id, 'b115-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA personal B11.5', 'b115-' || v_id || '@ci.test', 'active', false);
  insert into public.roles (name) values ('PRUEBA rol B11.5 ' || v_id) returning id into v_role;
  foreach k in array p_keys loop
    insert into public.role_permissions (role_id, permission_key) values (v_role, k);
  end loop;
  insert into public.staff_roles (user_id, role_id, branch_id) values (v_id, v_role, (select id from public.branches where is_default));
  return v_id;
end $$;
-- Una reserva con su cuenta (sin cobrar) y un anticipo verificado.
create or replace function pg_temp.reservation(p_at timestamptz, p_method text, p_session uuid) returns uuid
language plpgsql as $$
declare
  v_branch uuid := (select id from public.branches where is_default limit 1);
  v_res    uuid;
  v_acc    uuid;
begin
  insert into public.reservations (branch_id, reserved_at, people_count, holder_name, holder_phone, advance_plan,
                                   status, channel)
  values (v_branch, p_at, 2, 'PRUEBA B11.5', '0999991150', 'total', 'abierta', 'web')
  returning id into v_res;
  insert into public.reservation_accounts (reservation_id, position, name) values (v_res, 1, 'Cuenta 1')
  returning id into v_acc;
  insert into public.orders (customer_name, order_type, payment_method, status, subtotal, total, reservation_at,
                             reservation_account_id, branch_id)
  values ('PRUEBA B11.5', 'reserva', 'transferencia', 'nueva', 20, 20, p_at, v_acc, v_branch);
  insert into public.reservation_payments (reservation_id, amount, method, status, verified_at, cash_session_id)
  values (v_res, 20, p_method::public.payment_method, 'verificado', now(), p_session);
  return v_res;
end $$;
create or replace function pg_temp.lines_sum(p jsonb) returns numeric language sql as $$
  select coalesce(round(sum((l->>'amt')::numeric), 2), 0) from jsonb_array_elements(p->'lines') l;
$$;

-- ---------------------------------------------------------------------
-- 1) y 6) Pedir y autorizar
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_cash    uuid := pg_temp.mk_staff(array['payments.confirm']);
  v_manager uuid := pg_temp.mk_staff(array['payments.refund']);
  v_res     uuid := pg_temp.reservation(now() + interval '5 days', 'transferencia', null);
  v_r       jsonb;
  v_req     uuid;
  v_t       jsonb;
  v_day     date := (now() at time zone 'America/Guayaquil')::date;
  v_before  jsonb;
  v_after   jsonb;
begin
  perform pg_temp.as_user(v_cash);
  v_r := public.request_reservation_refund(jsonb_build_object('reservation_id', v_res, 'method', 'transferencia',
           'reason_code', 'customer_request'));
  if v_r->>'ok' is distinct from 'true' or (v_r->>'amount')::numeric <> 20 then
    raise exception 'FALLA 1: la caja debía poder pedir la devolución de los 20: %', v_r;
  end if;
  v_req := (v_r->>'request_id')::uuid;
  v_r := public.decide_reservation_refund(jsonb_build_object('request_id', v_req, 'approve', true));
  if v_r->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA 1: quien pidió no autoriza: %', v_r;
  end if;
  -- Finanzas antes de autorizar (como el dueño).
  perform pg_temp.as_user((select id from public.profiles where role = 'admin' order by created_at limit 1));
  v_before := public.finance_cashflow(v_day, v_day);
  perform pg_temp.as_user(v_manager);
  v_r := public.decide_reservation_refund(jsonb_build_object('request_id', v_req, 'approve', true));
  if v_r->>'ok' is distinct from 'true'
     or (select status from public.reservations where id = v_res) <> 'cancelada'
     or exists (select 1 from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
                 where a.reservation_id = v_res and o.status <> 'cancelada')
     or public.reservation_advance_net(v_res) <> 0 then
    raise exception 'FALLA 1: autorizada, la reserva y su cuenta debían quedar canceladas y sin anticipo: %', v_r;
  end if;
  v_t := public.acct_reservation_refund_target(v_req);
  if pg_temp.lines_sum(v_t) <> 0
     or not exists (select 1 from jsonb_array_elements(v_t->'lines') l
                     where l->>'key' = 'customer_advances' and (l->>'amt')::numeric = 20)
     or not exists (select 1 from jsonb_array_elements(v_t->'lines') l
                     where l->>'key' = 'bank' and (l->>'amt')::numeric = -20) then
    raise exception 'FALLA 1: en los libros el anticipo devuelto por transferencia debía salir de Bancos (F-188): %', v_t->'lines';
  end if;
  raise notice 'OK 1: la caja pide, otra persona autoriza; se cancela y el anticipo sale de Bancos';

  perform pg_temp.as_user((select id from public.profiles where role = 'admin' order by created_at limit 1));
  v_after := public.finance_cashflow(v_day, v_day);
  if (v_after->>'advances')::numeric <> (v_before->>'advances')::numeric
     or coalesce((v_after->>'refunds')::numeric, 0) - coalesce((v_before->>'refunds')::numeric, 0) <> 20 then
    raise exception 'FALLA 6: el anticipo debía seguir entrando y la devolución salir hoy (F-198): % → %', v_before, v_after;
  end if;
  raise notice 'OK 6: Finanzas muestra el anticipo y, aparte, lo devuelto el día que sale';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) La política de las 48 horas
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_cash uuid := pg_temp.mk_staff(array['payments.confirm']);
  v_res  uuid := pg_temp.reservation(now() + interval '10 hours', 'transferencia', null);
  v_r    jsonb;
begin
  perform pg_temp.as_user(v_cash);
  v_r := public.request_reservation_refund(jsonb_build_object('reservation_id', v_res, 'method', 'transferencia',
           'reason_code', 'customer_request'));
  if v_r->>'error' is distinct from 'policy' then
    raise exception 'FALLA 2: a menos de 48 horas, por pedido del cliente, no se devuelve: %', v_r;
  end if;
  v_r := public.request_reservation_refund(jsonb_build_object('reservation_id', v_res, 'method', 'transferencia',
           'reason_code', 'out_of_stock'));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA 2: con una causa del restaurante sí se pide: %', v_r;
  end if;
  raise notice 'OK 2: a menos de 48 horas solo con una causa del restaurante';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) En efectivo
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_cash    uuid := pg_temp.mk_staff(array['payments.confirm']);
  v_manager uuid := pg_temp.mk_staff(array['payments.refund']);
  v_res     uuid;
  v_sess    uuid;
  v_r       jsonb;
  v_req     uuid;
  v_exp     numeric;
begin
  perform pg_temp.as_user(v_cash);
  v_res := pg_temp.reservation(now() + interval '5 days', 'transferencia', null);
  v_r := public.request_reservation_refund(jsonb_build_object('reservation_id', v_res, 'method', 'efectivo',
           'reason_code', 'customer_request'));
  if v_r->>'error' is distinct from 'invalid_state' then
    raise exception 'FALLA 3: sin turno abierto no se pide en efectivo: %', v_r;
  end if;
  insert into public.cash_sessions (cash_register_id, branch_id, opened_by, opening_float, status)
  select r.id, b.id, v_cash, 50, 'open'
    from public.branches b join public.cash_registers r on r.branch_id = b.id and r.kind = 'pos'
   where b.is_default order by r.created_at limit 1
  returning id into v_sess;
  v_r := public.request_reservation_refund(jsonb_build_object('reservation_id', v_res, 'method', 'efectivo',
           'reason_code', 'customer_request'));
  v_req := (v_r->>'request_id')::uuid;
  v_exp := public.cash_expected(v_sess);
  perform pg_temp.as_user(v_manager);
  v_r := public.decide_reservation_refund(jsonb_build_object('request_id', v_req, 'approve', true));
  if v_r->>'ok' is distinct from 'true'
     or not exists (select 1 from public.cash_movements where session_id = v_sess and kind = 'refund' and amount = 20)
     or public.cash_expected(v_sess) <> v_exp - 20 then
    raise exception 'FALLA 3: autorizada, los 20 debían salir del turno: % · % → %', v_r, v_exp, public.cash_expected(v_sess);
  end if;
  raise notice 'OK 3: en efectivo pide un turno abierto y, autorizada, el dinero sale de ese turno';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) «No llegó»
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_manager uuid := pg_temp.mk_staff(array['payments.refund']);
  v_future  uuid := pg_temp.reservation(now() + interval '2 days', 'transferencia', null);
  v_past    uuid := pg_temp.reservation(now() - interval '3 hours', 'transferencia', null);
  v_r       jsonb;
  v_t       jsonb;
begin
  perform pg_temp.as_user(v_manager);
  v_r := public.close_no_show_reservation(jsonb_build_object('reservation_id', v_future));
  if v_r->>'error' is distinct from 'invalid_state' then
    raise exception 'FALLA 4: antes de la hora no se marca «No llegó»: %', v_r;
  end if;
  v_r := public.close_no_show_reservation(jsonb_build_object('reservation_id', v_past));
  if v_r->>'ok' is distinct from 'true'
     or (select advance_retained from public.reservations where id = v_past) <> 20
     or (select cancel_reason_code from public.reservations where id = v_past) <> 'no_show' then
    raise exception 'FALLA 4: pasada la hora, el anticipo debía retenerse: %', v_r;
  end if;
  v_t := public.acct_reservation_retained_target(v_past);
  if pg_temp.lines_sum(v_t) <> 0
     or not exists (select 1 from jsonb_array_elements(v_t->'lines') l
                     where l->>'key' = 'retained_advances' and (l->>'amt')::numeric = -20) then
    raise exception 'FALLA 4: lo retenido debía ir a «Anticipos retenidos»: %', v_t->'lines';
  end if;
  raise notice 'OK 4: «No llegó» retiene el anticipo y va a «Anticipos retenidos»';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 5) El cierre diario
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_cash  uuid := pg_temp.mk_staff(array['payments.confirm']);
  v_paid  uuid := pg_temp.reservation(now() - interval '2 days', 'transferencia', null);
  v_old   uuid := pg_temp.reservation(now() + interval '5 days', 'transferencia', null);
  v_order uuid;
  v_req   uuid;
  v_r     jsonb;
begin
  -- La cuenta de la primera se cobró y nadie la marcó «Entregado».
  select o.id into v_order from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
   where a.reservation_id = v_paid;
  update public.orders set payment_status = 'pagada', paid_at = now() - interval '2 days' where id = v_order;
  -- Una devolución pedida hace 4 días.
  perform pg_temp.as_user(v_cash);
  v_r := public.request_reservation_refund(jsonb_build_object('reservation_id', v_old, 'method', 'transferencia',
           'reason_code', 'customer_request'));
  v_req := (v_r->>'request_id')::uuid;
  perform set_config('request.jwt.claims', '', true);
  update public.reservation_refund_requests set requested_at = now() - interval '4 days' where id = v_req;
  delete from public.automation_notices where jobname = 'reservations-closeout-daily';
  -- F-195 (20261027590000): la cuenta va a «Ventas sin comprobante» solo si se
  -- va a facturar (Facturación encendida o el emisor en producción).
  insert into public.module_switches (key, enabled) values ('module_facturacion', true)
  on conflict (tenant_id, key) do update set enabled = true;

  v_r := public.reservations_closeout_daily();
  if not exists (select 1 from public.uninvoiced_sales where order_id = v_order and error = 'reserva_sin_entregar')
     or (select status from public.reservation_refund_requests where id = v_req) <> 'vencida'
     or not exists (select 1 from public.automation_notices where jobname = 'reservations-closeout-daily') then
    raise exception 'FALLA 5: el cierre diario debía mandar la cuenta a «Ventas sin comprobante», vencer la devolución y avisar: %', v_r;
  end if;
  v_r := public.reservations_closeout_daily();
  if (select count(*) from public.automation_notices where jobname = 'reservations-closeout-daily') <> 1 then
    raise exception 'FALLA 5: un aviso al día, no uno por corrida';
  end if;
  raise notice 'OK 5: el cierre diario lleva la cuenta cobrada a «Ventas sin comprobante», avisa una vez y vence lo viejo';
end $$;
rollback;
