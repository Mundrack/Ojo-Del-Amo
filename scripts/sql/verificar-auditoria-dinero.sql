-- =====================================================================
-- Auditoría final, parte 2: dinero (B9.3; informe en
-- docs/historial/auditoria-final-2-dinero.md) · pruebas como postgres (CI y
-- npm run ci:local). Cada bloque va en una transacción que se deshace.
--
-- 1) F-129 (migración 20261027160000): al registrar un pedido, «reembolsada»
--    no entra (queda pendiente) y «pagada» pide su forma de pago.
-- 2) F-135: con el mapa encendido y tramos de tarifa, el público manda su
--    ubicación a domicilio; el personal, no; sin tramos, como antes.
-- 3) F-134: anular sin cobrar una transferencia con su captura pide el
--    motivo «Se fue sin pagar».
-- 4) F-130 (migración 20261027170000): la forma de pago de un pedido
--    cobrado no cambia por la API. Desde D51 (migración 20261029110000, por
--    la API solo se cambia el estado) tampoco la de uno sin cobrar: se
--    elige al cobrar, en «Cobrar».
-- 5) F-138: una reserva para otro día y la cuenta de una reserva no dejan
--    el turno de la caja con «pedidos sin cobrar»; un pedido de mesa, sí.
-- 6) F-132 (migración 20261027180000): el anticipo que falta usa la base
--    que lo reparte: con una cuenta cobrada en el local, la captura pide
--    solo lo de las demás; en una reserva recién hecha, lo de siempre; y
--    con la mitad ya verificada, nada más.
-- 7) F-131 (migración 20261027190000): un intento de PayPhone reemplazado
--    que llega aprobado cobra el pedido si sigue sin cobrar (el otro queda
--    reemplazado); si el pedido ya está cobrado, pide la anulación.
-- =====================================================================
\set ON_ERROR_STOP on

-- D123 (docs/09): el público pide solo dentro del horario, y esta suite corre
-- a cualquier hora. Lo que prueba no es el horario (eso es
-- verificar-horario-de-pedidos.sql): cada bloque que crea pedidos o reservas
-- de la web abre el local todo el día (00:00 a 00:00) dentro de su
-- transacción, que se deshace.
create or replace function pg_temp.open_all_day() returns void language sql as $$
  update public.business_hours set opens_at = '00:00', closes_at = '00:00', closed = false
   where tenant_id = public.current_tenant_id();
  delete from public.app_settings where key = 'closed_on_holidays';
  -- D125: ni la decisión de un feriado (la base nueva no trae ninguna).
  delete from public.business_hours_exceptions where tenant_id = public.current_tenant_id();
$$;

-- Claims de una sesión con la contraseña de recién (R35) en aal2.
create or replace function pg_temp.as_user(p_uid uuid, p_session uuid default null) returns void
language sql as $$
  select set_config('request.jwt.claims',
    case when p_uid is null then ''
         else jsonb_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2',
                'session_id', p_session,
                'amr', jsonb_build_array(jsonb_build_object('method', 'password',
                                                            'timestamp', floor(extract(epoch from now())))))::text
    end, true);
$$;
create or replace function pg_temp.sess(p_uid uuid) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.sessions (id, user_id, created_at, updated_at, aal) values (v_id, p_uid, now(), now(), 'aal2');
  return v_id;
end $$;
create or replace function pg_temp.mk_owner() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'dinero-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- Personal con esos permisos en todas las sucursales (la caja: orders.create y payments.confirm).
create or replace function pg_temp.mk_staff(p_keys text[]) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid(); v_role uuid; k text;
begin
  insert into auth.users (id, email) values (v_id, 'dinero-staff-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA dinero', 'dinero-staff-' || v_id || '@ci.test', 'active', false);
  insert into public.roles (name) values ('PRUEBA dinero ' || v_id) returning id into v_role;
  foreach k in array p_keys loop
    insert into public.role_permissions (role_id, permission_key) values (v_role, k);
  end loop;
  insert into public.staff_roles (user_id, role_id, branch_id)
  select v_id, v_role, b.id from public.branches b where b.tenant_id = public.current_tenant_id();
  return v_id;
end $$;
-- El plato de las pruebas, con 1 de un insumo con stock de sobra.
create or replace function pg_temp.dish() returns uuid language plpgsql as $$
declare v_dish uuid; v_inv uuid;
begin
  select id into v_dish from public.menu_items where name = 'PRUEBA plato dinero';
  if v_dish is null then
    insert into public.menu_items (name, category, price, is_active)
    values ('PRUEBA plato dinero', (select category from public.menu_items where is_active order by id limit 1), 5.00, true)
    returning id into v_dish;
    insert into public.inventory_items (name, unit, quantity, avg_cost) values ('PRUEBA insumo dinero', 'kg', 1000, 2)
    returning id into v_inv;
    insert into public.recipes (menu_item_id, inventory_item_id, quantity_needed) values (v_dish, v_inv, 1);
  end if;
  return v_dish;
end $$;
create or replace function pg_temp.consent() returns text language sql as $$
  select value #>> '{}' from public.app_settings where key = 'privacy_version';
$$;
create or replace function pg_temp.code(p jsonb) returns text language sql as $$
  select case when p->>'ok' = 'true' then 'ok' else coalesce(p->>'error', 'sin_error') end;
$$;
-- Un pedido del panel para llevar, con lo que se pida.
create or replace function pg_temp.panel_order(p_extra jsonb) returns jsonb language sql as $$
  select public.create_order(
    jsonb_build_object('customer_name', 'CI dinero', 'order_type', 'para_llevar') || p_extra,
    jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', 1)));
$$;

-- ---------------------------------------------------------------------
-- 1) F-129: lo que se registra cobrado
-- ---------------------------------------------------------------------
begin;
update public.app_settings set value = 'false'::jsonb where key = 'admin_mfa_required';
do $$
declare
  v_cashier uuid := pg_temp.mk_staff(array['orders.view', 'orders.create', 'orders.update_status', 'payments.confirm']);
  v_owner   uuid := pg_temp.mk_owner();
  v_who     uuid;
  r         jsonb;
  v_codes   text := '';
begin
  delete from public.rate_limits;
  foreach v_who in array array[v_cashier, v_owner] loop
    perform pg_temp.as_user(v_who);
    r := pg_temp.panel_order(jsonb_build_object('payment_method', 'tarjeta', 'payment_status', 'reembolsada',
                                                'status', 'preparando'));
    v_codes := v_codes || pg_temp.code(r) || ':'
            || coalesce((select payment_status::text from public.orders where id = (r->>'order_id')::uuid), '-') || ' ';
    r := pg_temp.panel_order(jsonb_build_object('payment_status', 'pagada', 'status', 'entregado'));
    v_codes := v_codes || pg_temp.code(r) || ' ';
    r := pg_temp.panel_order(jsonb_build_object('payment_method', 'tarjeta', 'payment_status', 'pagada',
                                                'status', 'entregado'));
    v_codes := v_codes || pg_temp.code(r) || ':'
            || coalesce((select payment_status::text from public.orders where id = (r->>'order_id')::uuid), '-') || ' ';
  end loop;
  perform pg_temp.as_user(null);
  if v_codes <> 'ok:pendiente invalid_input ok:pagada ok:pendiente invalid_input ok:pagada ' then
    raise exception 'FALLA §1: «reembolsada» debía quedar pendiente y «pagada» pedir su forma de pago (caja, dueño): %', v_codes;
  end if;
  raise notice 'OK §1: al registrar, «reembolsada» queda pendiente y «pagada» pide su forma de pago (caja y dueño)';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) F-135: la ubicación del domicilio del público
-- ---------------------------------------------------------------------
begin;
select pg_temp.open_all_day();
update public.app_settings set value = 'false'::jsonb where key = 'admin_mfa_required';
insert into public.module_switches (key, enabled) values ('module_mapa', true)
on conflict (tenant_id, key) do update set enabled = true;
do $$
declare
  v_staff uuid := pg_temp.mk_staff(array['orders.view', 'orders.create']);
  v_web   jsonb;
  v_codes text;
begin
  delete from public.rate_limits;
  v_web := jsonb_build_object('client_ref', gen_random_uuid(), 'customer_name', 'CI dinero domicilio',
    'customer_phone', '0990000091', 'order_type', 'domicilio', 'address', 'Av. Amazonas y Colón',
    'payment_method', 'transferencia', 'consent_version', pg_temp.consent());
  -- Con tramos de tarifa: el público sin ubicación no entra; el personal, sí.
  insert into public.app_settings (key, value)
  values ('delivery_fee_tiers', '[{"up_to_m": 1000, "fee": 1}, {"up_to_m": 6000, "fee": 3}]'::jsonb)
  on conflict (key) do update set value = excluded.value;
  perform pg_temp.as_user(null);
  v_codes := pg_temp.code(public.create_order(v_web,
               jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', 1))));
  perform pg_temp.as_user(v_staff);
  v_codes := v_codes || ' ' || pg_temp.code(public.create_order(
               jsonb_build_object('customer_name', 'CI dinero teléfono', 'order_type', 'domicilio',
                                  'address', 'Av. Amazonas y Colón', 'payment_method', 'efectivo'),
               jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', 1))));
  -- Sin tramos, como antes: se acuerda por WhatsApp.
  delete from public.app_settings where key = 'delivery_fee_tiers';
  perform pg_temp.as_user(null);
  v_codes := v_codes || ' ' || pg_temp.code(public.create_order(v_web || jsonb_build_object('client_ref', gen_random_uuid()),
               jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', 1))));
  if v_codes <> 'invalid_location ok ok' then
    raise exception 'FALLA §2: con tramos, el público sin ubicación no entra (el personal sí); sin tramos, sí: %', v_codes;
  end if;
  raise notice 'OK §2: con el mapa y tramos, el público manda su ubicación a domicilio; el personal y sin tramos, como antes';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) F-134: anular una transferencia con su captura sin verificar
-- ---------------------------------------------------------------------
begin;
update public.app_settings set value = 'false'::jsonb where key = 'admin_mfa_required';
do $$
declare
  v_owner   uuid := pg_temp.mk_owner();
  v_session uuid := pg_temp.sess(v_owner);
  v_order   uuid;
  v_codes   text;
begin
  perform pg_temp.as_user(null);
  -- Tal cual, sin disparadores: en la cocina, sin cobrar, por transferencia y con su captura.
  set local session_replication_role = replica;
  insert into public.orders (customer_name, order_type, payment_method, payment_status, status, subtotal, total,
                             branch_id, payment_receipt_url)
  values ('CI dinero anular', 'para_llevar', 'transferencia', 'pendiente', 'preparando', 5, 5,
          public.default_branch_id(),
          public.app_storage_host() || '/storage/v1/object/public/payment-receipts/2026-10-25/' || replace(gen_random_uuid()::text, '-', '') || '.png')
  returning id into v_order;
  set local session_replication_role = origin;
  perform pg_temp.as_user(v_owner, v_session);
  v_codes := pg_temp.code(public.void_order(jsonb_build_object('order_id', v_order, 'reason_code', 'customer_left')));
  v_codes := v_codes || ' ' || pg_temp.code(public.void_order(jsonb_build_object('order_id', v_order, 'reason_code', 'unpaid_left')));
  perform pg_temp.as_user(null);
  if v_codes <> 'receipt_unverified ok' or (select status from public.orders where id = v_order) <> 'cancelada' then
    raise exception 'FALLA §3: con la captura sin verificar, anular pide «Se fue sin pagar»: %', v_codes;
  end if;
  raise notice 'OK §3: anular una transferencia con su captura sin verificar pide el motivo «Se fue sin pagar»';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) F-130: la forma de pago de un pedido cobrado
-- ---------------------------------------------------------------------
begin;
update public.app_settings set value = 'false'::jsonb where key = 'admin_mfa_required';
do $$
declare
  v_owner   uuid := pg_temp.mk_owner();
  v_paid    uuid;
  v_pending uuid;
  v_codes   text := '';
begin
  perform pg_temp.as_user(null);
  set local session_replication_role = replica;
  insert into public.orders (customer_name, order_type, payment_method, payment_status, status, subtotal, total, branch_id)
  values ('CI dinero cobrado', 'para_llevar', 'efectivo', 'pagada', 'entregado', 25, 25, public.default_branch_id())
  returning id into v_paid;
  insert into public.orders (customer_name, order_type, payment_method, payment_status, status, subtotal, total, branch_id)
  values ('CI dinero sin cobrar', 'para_llevar', 'efectivo', 'pendiente', 'nueva', 25, 25, public.default_branch_id())
  returning id into v_pending;
  set local session_replication_role = origin;
  perform pg_temp.as_user(v_owner);
  execute 'set local role authenticated';
  begin
    update public.orders set payment_method = 'tarjeta' where id = v_paid;
    v_codes := 'cambió';
  exception when insufficient_privilege then
    v_codes := 'frenado';
  end;
  -- D51 (20261029110000): la de uno sin cobrar tampoco (antes pasaba). Las
  -- dos las frena el privilegio por columna, antes que orders_action_guard.
  begin
    update public.orders set payment_method = 'tarjeta' where id = v_pending;
    v_codes := v_codes || ' cambió';
  exception when insufficient_privilege then
    v_codes := v_codes || ' frenado';
  end;
  execute 'reset role';
  perform pg_temp.as_user(null);
  v_codes := v_codes || ' ' || (select payment_method::text from public.orders where id = v_paid)
          || ' ' || (select payment_method::text from public.orders where id = v_pending);
  if v_codes <> 'frenado frenado efectivo efectivo' then
    raise exception 'FALLA §4: por la API no cambia la forma de pago, ni la de un cobrado ni la de uno sin cobrar (D51): %', v_codes;
  end if;
  raise notice 'OK §4: por la API no cambia la forma de pago, ni la de un pedido cobrado ni la de uno sin cobrar (D51)';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 5) F-138: lo que deja abierto el turno de la caja
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_cashier uuid := pg_temp.mk_staff(array['orders.view', 'orders.create', 'payments.confirm', 'cash.operate']);
  v_session uuid;
  v_before  int;
  v_after   int;
begin
  perform pg_temp.as_user(null);
  set local session_replication_role = replica;
  insert into public.cash_sessions (cash_register_id, branch_id, opened_by, opened_at, opening_float, status)
  values ((select id from public.cash_registers where branch_id = public.default_branch_id() order by id limit 1),
          public.default_branch_id(), v_cashier, now() - interval '1 hour', 10, 'open')
  returning id into v_session;
  -- Una reserva para dentro de 10 días, sin anticipo: se cobra ese día.
  insert into public.orders (customer_name, order_type, payment_method, payment_status, status, subtotal, total,
                             branch_id, created_by, reservation_at, people_count)
  values ('CI dinero reserva', 'reserva', 'transferencia', 'pendiente', 'nueva', 30, 30,
          public.default_branch_id(), v_cashier, now() + interval '10 days', 2);
  set local session_replication_role = origin;
  v_before := public.cash_open_tabs(v_session);
  -- Un pedido de mesa sin cobrar, sí lo deja abierto.
  set local session_replication_role = replica;
  insert into public.orders (customer_name, order_type, payment_method, payment_status, status, subtotal, total,
                             branch_id, created_by, table_number)
  values ('CI dinero mesa', 'restaurante', 'efectivo', 'pendiente', 'preparando', 12, 12,
          public.default_branch_id(), v_cashier, 3);
  set local session_replication_role = origin;
  v_after := public.cash_open_tabs(v_session);
  if v_before <> 0 or v_after <> 1 then
    raise exception 'FALLA §5: la reserva futura no deja el turno abierto y la mesa sí (antes %, después %)', v_before, v_after;
  end if;
  raise notice 'OK §5: una reserva para otro día no deja el turno con pedidos sin cobrar; una mesa, sí';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 6) F-132: el anticipo que falta
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_res    uuid;
  v_ana    uuid;
  v_luis   uuid;
  v_ana_o  uuid;
  v_luis_o uuid;
  v_fresh  numeric;
  v_after  numeric;
  v_half   numeric;
begin
  perform pg_temp.as_user(null);
  set local session_replication_role = replica;
  insert into public.reservations (branch_id, reserved_at, people_count, holder_name, advance_plan, channel)
  values (public.default_branch_id(), now() + interval '3 days', 2, 'CI dinero anticipo', 'total', 'web')
  returning id into v_res;
  insert into public.reservation_accounts (reservation_id, position, name)
  values (v_res, 1, 'Ana') returning id into v_ana;
  insert into public.reservation_accounts (reservation_id, position, name)
  values (v_res, 2, 'Luis') returning id into v_luis;
  insert into public.orders (customer_name, order_type, payment_method, payment_status, status, subtotal, total,
                             branch_id, reservation_account_id, reservation_at, people_count)
  values ('Ana', 'reserva', 'transferencia', 'pendiente', 'nueva', 60, 60, public.default_branch_id(), v_ana,
          now() + interval '3 days', 2) returning id into v_ana_o;
  insert into public.orders (customer_name, order_type, payment_method, payment_status, status, subtotal, total,
                             branch_id, reservation_account_id, reservation_at, people_count)
  values ('Luis', 'reserva', 'transferencia', 'pendiente', 'nueva', 40, 40, public.default_branch_id(), v_luis,
          now() + interval '3 days', 2) returning id into v_luis_o;
  insert into public.order_items (order_id, menu_item_id, name, quantity, unit_price, subtotal, preordered, line_kind)
  values (v_ana_o, pg_temp.dish(), 'PRUEBA plato dinero', 1, 60, 60, true, 'normal'),
         (v_luis_o, pg_temp.dish(), 'PRUEBA plato dinero', 1, 40, 40, true, 'normal');
  set local session_replication_role = origin;
  v_fresh := public.reservation_advance_expected(v_res);
  -- Ana paga en el local: su cuenta ya no entra en el anticipo.
  set local session_replication_role = replica;
  update public.orders set payment_status = 'pagada', payment_method = 'efectivo' where id = v_ana_o;
  set local session_replication_role = origin;
  v_after := public.reservation_advance_expected(v_res);
  -- Con la mitad y la mitad de Luis ya pagada por el anticipo, no falta nada.
  set local session_replication_role = replica;
  update public.reservations set advance_plan = 'mitad' where id = v_res;
  update public.order_items set prepaid = 20 where order_id = v_luis_o;
  set local session_replication_role = origin;
  v_half := public.reservation_advance_expected(v_res);
  if v_fresh <> 100 or v_after <> 40 or v_half <> 0 then
    raise exception 'FALLA §6: el anticipo que falta (recién hecha 100, con Ana cobrada 40, la mitad ya pagada 0): % / % / %',
      v_fresh, v_after, v_half;
  end if;
  if position('reservation_advance_expected' in pg_get_functiondef('public.attach_order_receipt(jsonb)'::regprocedure)) = 0 then
    raise exception 'FALLA §6: attach_order_receipt debía pedir el anticipo con reservation_advance_expected';
  end if;
  raise notice 'OK §6: el anticipo que falta deja fuera la cuenta cobrada en el local y lo ya pagado (100, 40 y 0)';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 7) F-131: el intento reemplazado que se pagó igual
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_open   uuid;
  v_paid   uuid;
  v_tx1    text := 'ci-f131-' || substr(md5(random()::text), 1, 12);
  v_tx2    text := 'ci-f131-' || substr(md5(random()::text), 1, 12);
  v_tx3    text := 'ci-f131-' || substr(md5(random()::text), 1, 12);
  r1       jsonb;
  r2       jsonb;
begin
  perform pg_temp.as_user(null);
  set local session_replication_role = replica;
  insert into public.orders (customer_name, order_type, payment_method, payment_status, status, subtotal, total,
                             branch_id, online_payment)
  values ('CI dinero en línea', 'para_llevar', 'tarjeta', 'pendiente', 'nueva', 30, 30, public.default_branch_id(), true)
  returning id into v_open;
  insert into public.orders (customer_name, order_type, payment_method, payment_status, status, subtotal, total,
                             branch_id, online_payment)
  values ('CI dinero en línea cobrado', 'para_llevar', 'tarjeta', 'pagada', 'nueva', 30, 30, public.default_branch_id(), true)
  returning id into v_paid;
  insert into public.online_payments (order_id, provider, client_tx_id, amount_cents, status)
  values (v_open, 'payphone', v_tx1, 3000, 'reemplazado'),
         (v_open, 'payphone', v_tx2, 3000, 'preparado'),
         (v_paid, 'payphone', v_tx3, 3000, 'reemplazado');
  set local session_replication_role = origin;
  r1 := public.online_payment_confirm(jsonb_build_object('client_tx_id', v_tx1, 'status_code', 3, 'amount', 3000,
          'currency', 'USD', 'transaction_id', '123456', 'authorization_code', 'A1'));
  r2 := public.online_payment_confirm(jsonb_build_object('client_tx_id', v_tx3, 'status_code', 3, 'amount', 3000,
          'currency', 'USD', 'transaction_id', '123457', 'authorization_code', 'A2'));
  if (r1->>'ok')::boolean is not true
     or (select payment_status from public.orders where id = v_open) <> 'pagada'
     or (select status from public.online_payments where client_tx_id = v_tx1) <> 'aprobado'
     or (select status from public.online_payments where client_tx_id = v_tx2) <> 'reemplazado' then
    raise exception 'FALLA §7: el intento reemplazado y aprobado debía cobrar el pedido abierto: %', r1;
  end if;
  if (r2->>'needs_reverse')::boolean is not true
     or (select status from public.online_payments where client_tx_id = v_tx3) <> 'error' then
    raise exception 'FALLA §7: con el pedido ya cobrado, el intento reemplazado y aprobado debía pedir la anulación: %', r2;
  end if;
  raise notice 'OK §7: el intento reemplazado que se pagó igual cobra el pedido abierto o pide la anulación';
end $$;
rollback;
