-- =====================================================================
-- La tarjeta en línea con PayPhone (3b.1) · pruebas como postgres (CI,
-- docs/39 §10). Cada bloque va en una transacción que se deshace.
--
-- 1) El interruptor: sin las claves de PayPhone no se prende (ni por
--    PATCH); get_payment_options lo da solo con las dos cosas.
-- 2) online_payment_prepare: el client_ref, el estado, el interruptor, los
--    montos en centavos que suman el total y el intento que reemplaza.
-- 3) online_payment_confirm: cancelado, monto que no cuadra (anular),
--    aprobado (el pedido queda cobrado, con su referencia), repetido y el
--    pedido cancelado mientras se pagaba (anular); online_payment_voided.
-- 4) La caja no «cobra» con tarjeta un pedido en línea; nadie cambia
--    online_payment por la API; la tarea de vencidos lo anula a los 20
--    minutos; el seguimiento lo muestra; y los permisos.
-- 5) (3b.3) anular en PayPhone: solo quien autorizó la devolución, por el
--    total y el mismo día; si no, por transferencia (manual_refund).
-- 6) (F-140) la anulación debida queda en la base al autorizar la devolución
--    del total de hoy; la tarea la reintenta y la tarjeta dice si está
--    pendiente o si va por transferencia (otro día o 12 intentos).
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
$$;
create or replace function pg_temp.mk_admin()
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'tl-admin-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- Las claves de PayPhone (de prueba) y la cuenta, con el interruptor prendido.
create or replace function pg_temp.switch_on() returns void language plpgsql as $$
begin
  delete from public.integration_secrets where provider = 'payphone';
  insert into public.integration_secrets (provider, secret_id, last4, config)
  values ('payphone', vault.create_secret(repeat('t', 60), 'ci-payphone-' || gen_random_uuid()), 'tttt',
          '{"store_id": "tienda-de-prueba"}');
  insert into public.payment_settings (id, bank, account_type, account_number, holder_name, card_online)
  values (1, 'Banco CI', 'Ahorros', '1234567890', 'CI', true)
  on conflict (id) do update set card_online = true;
end $$;
-- Un pedido de la web con tarjeta en línea, de 17,00 (2 × 8,50 con IVA).
create or replace function pg_temp.online_order(p_ref uuid) returns uuid language plpgsql as $$
declare v_id uuid;
begin
  insert into public.orders (customer_name, order_type, payment_method, subtotal, total, client_ref, online_payment)
  values ('CI tarjeta en línea', 'para_llevar', 'tarjeta', 17, 17, p_ref, true)
  returning id into v_id;
  insert into public.order_items (order_id, name, quantity, unit_price, subtotal)
  values (v_id, 'CI plato', 2, 8.50, 17);
  return v_id;
end $$;

-- 1) El interruptor --------------------------------------------------------
begin;
do $$
declare
  v_err text;
begin
  delete from public.integration_secrets where provider = 'payphone';
  insert into public.payment_settings (id, bank, account_type, account_number, holder_name)
  values (1, 'Banco CI', 'Ahorros', '1234567890', 'CI')
  on conflict (id) do update set card_online = false;
  begin
    update public.payment_settings set card_online = true where id = 1;
    raise exception 'FALLA §1a: sin las claves de PayPhone el interruptor no debió prenderse';
  exception when raise_exception then
    get stacked diagnostics v_err = message_text;
    if v_err not like 'Primero guarda las claves de PayPhone%' then raise; end if;
  end;
  if (public.get_payment_options()->>'card_online') <> 'false' then
    raise exception 'FALLA §1b: apagado, get_payment_options debió dar card_online = false';
  end if;
  perform pg_temp.switch_on();
  if (public.get_payment_options()->>'card_online') <> 'true' then
    raise exception 'FALLA §1c: con las claves y el interruptor, card_online = true';
  end if;
  -- Si se quitan las claves, la web deja de ofrecerla aunque el interruptor siga prendido.
  delete from public.integration_secrets where provider = 'payphone';
  if (public.get_payment_options()->>'card_online') <> 'false' then
    raise exception 'FALLA §1d: sin las claves, card_online = false';
  end if;
  raise notice 'OK §1: el interruptor pide las claves de PayPhone y la web la ofrece solo con las dos cosas';
end $$;
rollback;

-- 2) Preparar un intento ---------------------------------------------------
begin;
do $$
declare
  v_ref   uuid := gen_random_uuid();
  v_order uuid;
  v_r     jsonb;
  v_first text;
begin
  perform pg_temp.switch_on();
  v_order := pg_temp.online_order(v_ref);
  v_r := public.online_payment_prepare(jsonb_build_object('order_id', v_order, 'client_ref', gen_random_uuid()));
  if v_r->>'error' is distinct from 'not_found' then
    raise exception 'FALLA §2a: con otro client_ref, el pedido no existe: %', v_r;
  end if;
  v_r := public.online_payment_prepare(jsonb_build_object('order_id', v_order, 'client_ref', v_ref));
  if v_r->>'ok' is distinct from 'true' or (v_r->>'amount')::int <> 1700
     or (v_r->>'amount_with_tax')::int + (v_r->>'tax')::int + (v_r->>'amount_without_tax')::int <> 1700
     or v_r->>'client_tx_id' !~ '^oda-[0-9a-f]{32}$'
     or v_r->>'reference' <> 'Pedido #' || upper(right(v_order::text, 6)) then
    raise exception 'FALLA §2b: el intento con sus montos en centavos: %', v_r;
  end if;
  v_first := v_r->>'client_tx_id';
  v_r := public.online_payment_prepare(jsonb_build_object('order_id', v_order, 'client_ref', v_ref));
  if (select status from public.online_payments where client_tx_id = v_first) <> 'reemplazado'
     or (select count(*) from public.online_payments where order_id = v_order and status = 'preparado') <> 1 then
    raise exception 'FALLA §2c: un intento nuevo reemplaza al anterior sin terminar';
  end if;
  update public.payment_settings set card_online = false where id = 1;
  v_r := public.online_payment_prepare(jsonb_build_object('order_id', v_order, 'client_ref', v_ref));
  if v_r->>'error' is distinct from 'module_disabled' then
    raise exception 'FALLA §2d: con el interruptor apagado, module_disabled: %', v_r;
  end if;
  update public.payment_settings set card_online = true where id = 1;
  update public.orders set online_payment = false where id = v_order;
  v_r := public.online_payment_prepare(jsonb_build_object('order_id', v_order, 'client_ref', v_ref));
  if v_r->>'error' is distinct from 'invalid_state' then
    raise exception 'FALLA §2e: un pedido que no se paga en línea, invalid_state: %', v_r;
  end if;
  raise notice 'OK §2: el intento pide el client_ref, el pedido en línea y pendiente, y el interruptor; los montos suman el total';
end $$;
rollback;

-- 3) Confirmar --------------------------------------------------------------
begin;
do $$
declare
  v_ref   uuid := gen_random_uuid();
  v_order uuid;
  v_tx    text;
  v_r     jsonb;
begin
  perform pg_temp.switch_on();
  v_order := pg_temp.online_order(v_ref);
  -- Cancelado por el cliente.
  v_tx := public.online_payment_prepare(jsonb_build_object('order_id', v_order, 'client_ref', v_ref))->>'client_tx_id';
  v_r := public.online_payment_confirm(jsonb_build_object('client_tx_id', v_tx, 'status_code', 2, 'transaction_id', '17002'));
  if v_r->>'error' is distinct from 'payment_cancelled'
     or (select status from public.online_payments where client_tx_id = v_tx) <> 'cancelado'
     or (select payment_status from public.orders where id = v_order) <> 'pendiente' then
    raise exception 'FALLA §3a: cancelado no cobra: %', v_r;
  end if;
  -- Aprobado con otro monto: no cobra y pide anular.
  v_tx := public.online_payment_prepare(jsonb_build_object('order_id', v_order, 'client_ref', v_ref))->>'client_tx_id';
  v_r := public.online_payment_confirm(jsonb_build_object('client_tx_id', v_tx, 'status_code', 3, 'amount', 100));
  if v_r->>'needs_reverse' is distinct from 'true'
     or (select status from public.online_payments where client_tx_id = v_tx) <> 'error'
     or (select payment_status from public.orders where id = v_order) <> 'pendiente' then
    raise exception 'FALLA §3b: un monto que no cuadra no cobra y pide anular: %', v_r;
  end if;
  v_r := public.online_payment_voided(jsonb_build_object('client_tx_id', v_tx, 'ok', true));
  if (select status from public.online_payments where client_tx_id = v_tx) <> 'anulado' then
    raise exception 'FALLA §3c: anulado en PayPhone queda «anulado»';
  end if;
  -- Aprobado y exacto: el pedido queda cobrado con tarjeta y la referencia de PayPhone.
  v_tx := public.online_payment_prepare(jsonb_build_object('order_id', v_order, 'client_ref', v_ref))->>'client_tx_id';
  v_r := public.online_payment_confirm(jsonb_build_object('client_tx_id', v_tx, 'status_code', 3, 'amount', 1700,
    'currency', 'USD', 'transaction_id', '17003', 'authorization_code', 'A1B2', 'card_brand', 'Visa',
    'card_type', 'Credit', 'last_digits', '4242'));
  if v_r->>'ok' is distinct from 'true'
     or (select payment_status::text || '/' || payment_method::text from public.orders where id = v_order) <> 'pagada/tarjeta'
     or not exists (select 1 from public.online_payments where client_tx_id = v_tx and status = 'aprobado'
                      and provider_tx_id = 17003 and authorization_code = 'A1B2' and last_digits = '4242') then
    raise exception 'FALLA §3d: aprobado y exacto, el pedido queda cobrado: %', v_r;
  end if;
  v_r := public.online_payment_confirm(jsonb_build_object('client_tx_id', v_tx, 'status_code', 3, 'amount', 1700));
  if v_r->>'repeated' is distinct from 'true' or v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA §3e: confirmar dos veces devuelve lo mismo: %', v_r;
  end if;
  raise notice 'OK §3: cancelado, monto que no cuadra (se anula), aprobado (cobrado) y repetido';
end $$;
rollback;

-- 3f) El pedido se canceló mientras se pagaba: el pago se anula.
begin;
do $$
declare
  v_ref   uuid := gen_random_uuid();
  v_order uuid;
  v_tx    text;
  v_r     jsonb;
begin
  perform pg_temp.switch_on();
  v_order := pg_temp.online_order(v_ref);
  v_tx := public.online_payment_prepare(jsonb_build_object('order_id', v_order, 'client_ref', v_ref))->>'client_tx_id';
  update public.orders set status = 'cancelada', cancel_kind = 'cancel', cancel_reason_code = 'payment_not_received'
   where id = v_order;
  v_r := public.online_payment_confirm(jsonb_build_object('client_tx_id', v_tx, 'status_code', 3, 'amount', 1700));
  if v_r->>'needs_reverse' is distinct from 'true'
     or (select payment_status from public.orders where id = v_order) <> 'pendiente' then
    raise exception 'FALLA §3f: un pedido cancelado no se cobra y el pago se anula: %', v_r;
  end if;
  raise notice 'OK §3f: el pedido cancelado mientras se pagaba no se cobra y pide anular el pago';
end $$;
rollback;

-- 4) La caja, la API, los vencidos, el seguimiento y los permisos ----------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_ref   uuid := gen_random_uuid();
  v_order uuid;
  v_old   uuid;
  v_r     jsonb;
  v_track jsonb;
begin
  perform pg_temp.switch_on();
  v_order := pg_temp.online_order(v_ref);
  perform pg_temp.as_user(v_admin);
  v_r := public.confirm_payment(jsonb_build_object('order_id', v_order, 'payment_method', 'tarjeta'));
  if v_r->>'error' is distinct from 'invalid_state' or v_r->>'message' not like '%lo confirma PayPhone%' then
    raise exception 'FALLA §4a: la caja no cobra con tarjeta un pedido en línea: %', v_r;
  end if;
  set local role authenticated;
  begin
    update public.orders set online_payment = false where id = v_order;
    raise exception 'FALLA §4b: online_payment no se cambia por la API';
  exception when insufficient_privilege then null;
  end;
  reset role;
  -- La tarea de vencidos: uno de hace 25 minutos se anula; uno de ahora, no.
  v_old := pg_temp.online_order(gen_random_uuid());
  update public.orders set created_at = now() - interval '25 minutes' where id = v_old;
  -- La tarea va de a 25 por corrida (los más viejos primero): se repite hasta llegar al nuestro.
  for i in 1..20 loop
    exit when (select status from public.orders where id = v_old) = 'cancelada';
    exit when public.cancel_expired_unpaid() = 0;
  end loop;
  if (select status from public.orders where id = v_old) <> 'cancelada'
     or (select status from public.orders where id = v_order) <> 'nueva' then
    raise exception 'FALLA §4c: a los 20 minutos sin pago se anula; antes, no';
  end if;
  perform public.online_payment_prepare(jsonb_build_object('order_id', v_order, 'client_ref', v_ref));
  v_track := public.track_orders_v2(array[v_order])->'orders'->0;
  if v_track->>'online_payment' is distinct from 'true' or v_track->>'online_status' is distinct from 'preparado' then
    raise exception 'FALLA §4d: el seguimiento sabe que se paga en línea y cómo va: %', v_track;
  end if;
  if has_function_privilege('anon', 'public.online_payment_prepare(jsonb)', 'EXECUTE')
     or has_function_privilege('authenticated', 'public.online_payment_confirm(jsonb)', 'EXECUTE')
     or has_function_privilege('authenticated', 'public.online_payment_voided(jsonb)', 'EXECUTE')
     or has_table_privilege('authenticated', 'public.online_payments', 'INSERT')
     or has_table_privilege('anon', 'public.online_payments', 'SELECT') then
    raise exception 'FALLA §4e: las funciones del pago en línea son solo de service_role';
  end if;
  raise notice 'OK §4: la caja no la cobra, la API no la cambia, vence a los 20 minutos, el seguimiento la ve y los permisos';
end $$;
rollback;

-- 5) Anular el cobro en línea (3b.3): solo quien autorizó, el total y el mismo día --
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_other uuid := pg_temp.mk_admin();
  v_ref   uuid := gen_random_uuid();
  v_order uuid;
  v_tx    text;
  v_req   uuid;
  v_r     jsonb;
begin
  perform pg_temp.switch_on();
  v_order := pg_temp.online_order(v_ref);
  v_tx := public.online_payment_prepare(jsonb_build_object('order_id', v_order, 'client_ref', v_ref))->>'client_tx_id';
  perform public.online_payment_confirm(jsonb_build_object('client_tx_id', v_tx, 'status_code', 3,
    'amount', 1700, 'transaction_id', '17003', 'card_type', 'Credit'));
  insert into public.refund_requests (order_id, kind, amount, method, reason_code, requested_by,
                                      status, decided_by, decided_at)
  values (v_order, 'cancel', 17, 'tarjeta', 'customer_request', v_other, 'autorizada', v_admin, now())
  returning id into v_req;
  perform pg_temp.as_user(v_admin);
  v_r := public.online_payment_reverse_info(jsonb_build_object('request_id', v_req));
  if v_r->>'ok' is distinct from 'true' or v_r->>'client_tx_id' <> v_tx or (v_r->>'provider_tx_id')::bigint <> 17003 then
    raise exception 'FALLA §5a: quien autorizó el total de hoy recibe el cobro para anular: %', v_r;
  end if;
  perform pg_temp.as_user(v_other);
  v_r := public.online_payment_reverse_info(jsonb_build_object('request_id', v_req));
  if v_r->>'error' is distinct from 'not_found' then
    raise exception 'FALLA §5b: otra persona no lo recibe: %', v_r;
  end if;
  perform pg_temp.as_user(v_admin);
  update public.refund_requests set amount = 8.50 where id = v_req;
  v_r := public.online_payment_reverse_info(jsonb_build_object('request_id', v_req));
  if v_r->>'error' is distinct from 'manual_refund' then
    raise exception 'FALLA §5c: una parte del total va por transferencia: %', v_r;
  end if;
  update public.refund_requests set amount = 17 where id = v_req;
  update public.online_payments set confirmed_at = now() - interval '2 days' where client_tx_id = v_tx;
  v_r := public.online_payment_reverse_info(jsonb_build_object('request_id', v_req));
  if v_r->>'error' is distinct from 'manual_refund' then
    raise exception 'FALLA §5d: un cobro de otro día va por transferencia: %', v_r;
  end if;
  if has_function_privilege('anon', 'public.online_payment_reverse_info(jsonb)', 'EXECUTE') then
    raise exception 'FALLA §5e: anon no la ejecuta';
  end if;
  raise notice 'OK §5: anular en PayPhone es solo para quien autorizó, por el total y el mismo día';
end $$;
rollback;

-- 6) F-140: la anulación debida queda en la base y la reintenta la tarea --------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_other uuid := pg_temp.mk_admin();
  v_ref   uuid := gen_random_uuid();
  v_order uuid;
  v_tx    text;
  v_req   uuid;
  v_r     jsonb;
  v_pay   public.online_payments%rowtype;
begin
  perform pg_temp.switch_on();
  v_order := pg_temp.online_order(v_ref);
  v_tx := public.online_payment_prepare(jsonb_build_object('order_id', v_order, 'client_ref', v_ref))->>'client_tx_id';
  perform public.online_payment_confirm(jsonb_build_object('client_tx_id', v_tx, 'status_code', 3,
    'amount', 1700, 'transaction_id', '17004', 'card_type', 'Credit'));
  -- Una devolución por una parte del total no se anula en PayPhone (va por transferencia).
  insert into public.refund_requests (order_id, kind, amount, method, reason_code, requested_by)
  values (v_order, 'cancel', 8.50, 'tarjeta', 'customer_request', v_other) returning id into v_req;
  update public.refund_requests set status = 'autorizada', decided_by = v_admin, decided_at = now() where id = v_req;
  if (select reverse_due_at from public.online_payments where client_tx_id = v_tx) is not null then
    raise exception 'FALLA §6a: una devolución parcial no deja una anulación debida';
  end if;
  -- El total, autorizado hoy: la anulación queda debida, aunque la pestaña se cierre.
  insert into public.refund_requests (order_id, kind, amount, method, reason_code, requested_by)
  values (v_order, 'revert', 17, 'tarjeta', 'customer_request', v_other) returning id into v_req;
  update public.refund_requests set status = 'autorizada', decided_by = v_admin, decided_at = now() where id = v_req;
  if (select reverse_due_at from public.online_payments where client_tx_id = v_tx) is null
     or not (public.online_payments_reverse_due(10) @> jsonb_build_array(jsonb_build_object('client_tx_id', v_tx))) then
    raise exception 'FALLA §6b: la devolución del total de hoy deja la anulación debida y en la cola';
  end if;
  perform pg_temp.as_user(v_admin);
  if (select public.order_online_reverse(o) from public.orders o where o.id = v_order) is distinct from 'pending' then
    raise exception 'FALLA §6c: la tarjeta del dueño dice «pendiente»';
  end if;
  perform set_config('request.jwt.claims', '', true);
  if (select public.order_online_reverse(o) from public.orders o where o.id = v_order) is not null then
    raise exception 'FALLA §6d: el público no lee la columna del personal';
  end if;
  -- El despertador no falla sin los secretos de Vault (así está la pila local).
  perform public.jobs_dispatch('payphone');
  -- Un intento fallido queda contado; el bueno la da por hecha y la saca de la cola.
  perform public.online_payment_voided(jsonb_build_object('client_tx_id', v_tx, 'ok', false, 'message', 'sin red'));
  select * into v_pay from public.online_payments where client_tx_id = v_tx;
  if v_pay.reverse_attempts <> 1 or v_pay.reverse_error <> 'sin red' or v_pay.reverse_due_at is null or v_pay.status <> 'aprobado' then
    raise exception 'FALLA §6e: el intento fallido queda contado y la anulación sigue debida: %', row_to_json(v_pay);
  end if;
  perform public.online_payment_voided(jsonb_build_object('client_tx_id', v_tx, 'ok', true));
  select * into v_pay from public.online_payments where client_tx_id = v_tx;
  if v_pay.status <> 'anulado' or v_pay.reverse_due_at is not null
     or jsonb_array_length(public.online_payments_reverse_due(10)) <> 0 then
    raise exception 'FALLA §6f: anulada, sale de la cola: %', row_to_json(v_pay);
  end if;
  -- Otro día, o con 12 intentos, ya no se reintenta: la tarjeta dice que va por transferencia.
  update public.online_payments
     set status = 'aprobado', reverse_due_at = now(), confirmed_at = now() - interval '2 days'
   where client_tx_id = v_tx;
  perform pg_temp.as_user(v_admin);
  if jsonb_array_length(public.online_payments_reverse_due(10)) <> 0
     or (select public.order_online_reverse(o) from public.orders o where o.id = v_order) is distinct from 'failed' then
    raise exception 'FALLA §6g: un cobro de otro día no se reintenta y la tarjeta lo dice';
  end if;
  update public.online_payments set confirmed_at = now(), reverse_attempts = public.online_reverse_max_attempts()
   where client_tx_id = v_tx;
  if jsonb_array_length(public.online_payments_reverse_due(10)) <> 0
     or (select public.order_online_reverse(o) from public.orders o where o.id = v_order) is distinct from 'failed' then
    raise exception 'FALLA §6h: con los intentos agotados no se reintenta y la tarjeta lo dice';
  end if;
  if has_function_privilege('authenticated', 'public.online_payments_reverse_due(int)', 'EXECUTE')
     or has_function_privilege('anon', 'public.order_online_reverse(public.orders)', 'EXECUTE')
     or not has_function_privilege('authenticated', 'public.order_online_reverse(public.orders)', 'EXECUTE') then
    raise exception 'FALLA §6i: la cola es de service_role y la columna, del personal';
  end if;
  raise notice 'OK §6: la anulación debida queda en la base, la tarea la reintenta el mismo día y la tarjeta dice si está pendiente o va por transferencia';
end $$;
rollback;
