-- =====================================================================
-- D94 · Un domicilio que ya salió no vuelve a la cocina, y un viaje
-- registrado no se pisa (F-268; migración 20261030105000, docs/02 y
-- docs/03) · pruebas como postgres (CI y npm run ci:local). Cada bloque va
-- en una transacción que se deshace: Envíos encendido o apagado dentro de
-- ella, las cuentas, los motorizados y los pedidos.
--
-- Respuesta 6 del dueño (30-oct): un domicilio despachado no vuelve a la
-- cocina; «se entrega lo que piden».
-- 1) Despachar deja orders.dispatched en la bitácora (el motorizado por su
--    id y el costo, sin su alias) y un domicilio «En camino» no vuelve a la
--    cocina, tampoco para el dueño.
-- 2) Entregado, tampoco: ni el dueño ni la caja.
-- 3) Pagar y desmarcar el pago al motorizado dejan orders.driver_paid y
--    orders.driver_unpaid; sin despacho, not_found y sin bitácora.
-- 4) Aunque el domicilio vuelva a «Preparando» por otro camino (lo simula un
--    cambio sin disparadores, como «Corregir un plato»), despacharlo otra vez
--    no pisa el viaje: motorizado, costo, entrega, pago y libros quedan.
-- 5) Con Envíos apagado (sin despacho registrado), un domicilio en camino o
--    entregado tampoco vuelve.
-- 6) Guardia de F-46: un para llevar listo, una mesa y una reserva servidas
--    y un domicilio que no salió («Listo para retirar») siguen volviendo; un
--    cliente sigue recibiendo forbidden (F-94).
-- 7) Guardia: la fila de entrega sin viaje (las coordenadas del pin, H15a)
--    se completa al despachar.
-- 8) Las tres funciones siguen mirando el negocio del pedido
--    (order_in_my_tenant) y con sus permisos.
-- =====================================================================
\set ON_ERROR_STOP on

-- Claims de una sesión (null = sin sesión).
create or replace function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    case when p_uid is null then ''
         else json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text end, true);
end $$;
create or replace function pg_temp.mk_admin() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'd94-admin-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- Una cuenta del personal activa con el rol del sistema p_key en la sucursal principal.
create or replace function pg_temp.mk_staff(p_key text) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'd94-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (tenant_id, user_id, full_name, email, status, must_change_password)
  values (public.current_tenant_id(), v_id, 'PRUEBA D94', 'd94-' || v_id || '@ci.test', 'active', false);
  insert into public.staff_roles (user_id, role_id, branch_id)
  values (v_id, (select id from public.roles where system_key = p_key limit 1), public.default_branch_id());
  return v_id;
end $$;
-- Un cliente con cuenta (handle_new_user le da el rol «cliente»).
create or replace function pg_temp.mk_client() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'd94-cliente-' || v_id || '@ci.test');
  return v_id;
end $$;
-- Un motorizado activo del negocio, con un teléfono al azar.
create or replace function pg_temp.mk_driver(p_alias text) returns uuid language plpgsql as $$
declare v_id uuid;
begin
  insert into public.delivery_drivers (alias, phone)
  values (p_alias, '09' || lpad(floor(random() * 1e8)::bigint::text, 8, '0'))
  returning id into v_id;
  return v_id;
end $$;
-- Envíos encendido o apagado (dentro de la transacción).
create or replace function pg_temp.envios(p_on boolean) returns void language sql as $$
  update public.module_switches set enabled = p_on where key = 'module_envios';
$$;
-- Un pedido de p_type en p_status, cobrado o no, con un plato.
create or replace function pg_temp.mk_order(p_type text, p_status text, p_paid boolean default true)
returns uuid language plpgsql as $$
declare v_id uuid;
begin
  perform pg_temp.as_user(null);
  insert into public.orders (customer_name, customer_phone, order_type, status, payment_status, payment_method,
                             subtotal, total, address, paid_at, branch_id, table_number, reservation_at,
                             people_count)
  values ('PRUEBA D94', '0990000094', p_type::public.order_type, p_status::public.order_status,
          case when p_paid then 'pagada' else 'pendiente' end::public.payment_status, 'efectivo', 15, 15,
          case when p_type = 'domicilio' then 'PRUEBA calle D94' end, case when p_paid then now() end,
          public.default_branch_id(), case when p_type = 'restaurante' then 1 end,
          case when p_type = 'reserva' then now() + interval '2 hours' end,
          case when p_type = 'reserva' then 2 end)
  returning id into v_id;
  insert into public.order_items (order_id, name, quantity, unit_price, subtotal)
  values (v_id, 'PRUEBA D94 plato', 1, 15, 15);
  return v_id;
end $$;
-- La entrega del pedido: motorizado, costo, despachado, entregado y pagado.
create or replace function pg_temp.delivery(p_order uuid) returns jsonb language sql as $$
  select jsonb_build_object('driver', od.driver_id, 'cost', od.driver_cost,
                            'dispatched', od.dispatched_at is not null, 'delivered', od.delivered_at is not null,
                            'paid', od.driver_paid_at is not null)
    from public.order_delivery od where od.order_id = p_order;
$$;
create or replace function pg_temp.audits(p_action text, p_order uuid) returns int language sql as $$
  select count(*)::int from public.audit_log where action = p_action and target_id = p_order::text;
$$;
create or replace function pg_temp.audit(p_action text, p_order uuid) returns jsonb language sql as $$
  select detail from public.audit_log where action = p_action and target_id = p_order::text
   order by id desc limit 1;
$$;
create or replace function pg_temp.reopen(p_order uuid) returns jsonb language sql as $$
  select public.reopen_order(jsonb_build_object('order_id', p_order, 'reason_code', 'status_by_mistake'));
$$;
create or replace function pg_temp.status(p_order uuid) returns text language sql as $$
  select status::text from public.orders where id = p_order;
$$;

-- Un domicilio cobrado que el dueño despacha con ese motorizado y ese costo.
create or replace function pg_temp.sent(p_owner uuid, p_driver uuid, p_cost numeric)
returns uuid language plpgsql as $$
declare v_o uuid; v_r jsonb;
begin
  perform pg_temp.envios(true);
  v_o := pg_temp.mk_order('domicilio', 'preparando');
  perform pg_temp.as_user(p_owner);
  v_r := public.dispatch_order(v_o, p_driver, p_cost);
  if v_r->>'ok' is distinct from 'true' or pg_temp.status(v_o) <> 'motorizado' then
    raise exception 'PREPARACIÓN: no se despachó: %', v_r;
  end if;
  return v_o;
end $$;
-- Lo entrega quien está en sesión (el paso de la cocina, por la API).
create or replace function pg_temp.deliver(p_order uuid) returns void language plpgsql as $$
begin
  set local role authenticated;
  update public.orders set status = 'entregado' where id = p_order and status = 'motorizado';
  reset role;
  if pg_temp.status(p_order) <> 'entregado' or not (pg_temp.delivery(p_order)->>'delivered')::boolean then
    raise exception 'PREPARACIÓN: el domicilio no quedó entregado: %', pg_temp.delivery(p_order);
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 1) El despacho queda en la bitácora y un domicilio en camino no vuelve
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_owner uuid := pg_temp.mk_admin();
  v_a     uuid := pg_temp.mk_driver('PRUEBA motorizado A');
  v_o     uuid := pg_temp.sent(v_owner, v_a, 3);
  v_r     jsonb;
begin
  v_r := pg_temp.audit('orders.dispatched', v_o);
  if v_r is distinct from jsonb_build_object('driver_id', v_a, 'driver_cost', 3.00) then
    raise exception 'FALLA §1: la bitácora del despacho debía traer el id del motorizado y el costo, y nada más: %', v_r;
  end if;
  v_r := pg_temp.reopen(v_o);
  if v_r->>'error' is distinct from 'invalid_state' or v_r->>'message' not like '%no vuelve a la cocina%'
     or pg_temp.status(v_o) <> 'motorizado' or pg_temp.audits('orders.reopened', v_o) <> 0 then
    raise exception 'FALLA §1: un domicilio en camino volvió a la cocina (el dueño): % (%)', v_r, pg_temp.status(v_o);
  end if;
  raise notice 'OK §1: despachar deja orders.dispatched (el motorizado por su id y el costo) y un domicilio en camino no vuelve a la cocina, tampoco para el dueño';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) Entregado, tampoco: ni el dueño ni la caja
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_owner   uuid := pg_temp.mk_admin();
  v_cashier uuid := pg_temp.mk_staff('cashier');
  v_o       uuid := pg_temp.sent(v_owner, pg_temp.mk_driver('PRUEBA motorizado A'), 3);
  v_uid     uuid;
  v_r       jsonb;
begin
  perform pg_temp.deliver(v_o);
  foreach v_uid in array array[v_owner, v_cashier] loop
    perform pg_temp.as_user(v_uid);
    v_r := pg_temp.reopen(v_o);
    if v_r->>'error' is distinct from 'invalid_state' or pg_temp.status(v_o) <> 'entregado' then
      raise exception 'FALLA §2: un domicilio entregado volvió a la cocina (%): %', v_uid, v_r;
    end if;
  end loop;
  raise notice 'OK §2: un domicilio entregado no vuelve a la cocina, ni con el dueño ni con la caja';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) El pago al motorizado queda en la bitácora; sin despacho, nada
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_owner uuid := pg_temp.mk_admin();
  v_o     uuid := pg_temp.sent(v_owner, pg_temp.mk_driver('PRUEBA motorizado A'), 3);
  v_plain uuid;
  v_r     jsonb;
begin
  v_r := public.mark_driver_paid(v_o, true);
  if v_r->>'ok' is distinct from 'true' or not (pg_temp.delivery(v_o)->>'paid')::boolean
     or pg_temp.audit('orders.driver_paid', v_o) is distinct from jsonb_build_object('paid', true) then
    raise exception 'FALLA §3: pagar al motorizado debía dejar orders.driver_paid: % / %', v_r, pg_temp.audit('orders.driver_paid', v_o);
  end if;
  v_r := public.mark_driver_paid(v_o, false);
  if v_r->>'ok' is distinct from 'true' or (pg_temp.delivery(v_o)->>'paid')::boolean
     or pg_temp.audit('orders.driver_unpaid', v_o) is distinct from jsonb_build_object('paid', false) then
    raise exception 'FALLA §3: desmarcar el pago debía dejar orders.driver_unpaid: %', v_r;
  end if;
  v_plain := pg_temp.mk_order('para_llevar', 'entregado');
  perform pg_temp.as_user(v_owner);
  v_r := public.mark_driver_paid(v_plain, true);
  if v_r->>'error' is distinct from 'not_found' or pg_temp.audits('orders.driver_paid', v_plain) <> 0 then
    raise exception 'FALLA §3: sin despacho, el pago al motorizado debía ser not_found y sin bitácora: %', v_r;
  end if;
  raise notice 'OK §3: pagar y desmarcar el pago al motorizado dejan orders.driver_paid y orders.driver_unpaid; sin despacho, not_found y nada en la bitácora';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) Vuelto a «Preparando» por otro camino (sin disparadores, como
--    «Corregir un plato»), despacharlo otra vez no pisa el viaje
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_owner uuid := pg_temp.mk_admin();
  v_o     uuid := pg_temp.sent(v_owner, pg_temp.mk_driver('PRUEBA motorizado A'), 3);
  v_r     jsonb;
  v_trip  jsonb;
  v_books jsonb;
begin
  perform pg_temp.deliver(v_o);
  v_r := public.mark_driver_paid(v_o, true);
  v_trip := pg_temp.delivery(v_o);
  v_books := public.acct_driver_cost_target(v_o);
  if not ((v_trip->>'delivered')::boolean and (v_trip->>'paid')::boolean) then
    raise exception 'PREPARACIÓN §4: el viaje debía estar entregado y pagado: %', v_trip;
  end if;
  perform pg_temp.as_user(null);
  set local session_replication_role = replica;
  update public.orders set status = 'preparando' where id = v_o;
  set local session_replication_role = origin;
  perform pg_temp.as_user(v_owner);
  v_r := public.dispatch_order(v_o, pg_temp.mk_driver('PRUEBA motorizado B'), 4);
  if v_r->>'error' is distinct from 'invalid_state' or v_r->>'message' not like '%«PRUEBA motorizado A»%' then
    raise exception 'FALLA §4: despachar otra vez debía responder invalid_state con el motorizado del viaje: %', v_r;
  end if;
  if pg_temp.delivery(v_o) is distinct from v_trip or pg_temp.status(v_o) <> 'preparando'
     or public.acct_driver_cost_target(v_o)->'lines' is distinct from v_books->'lines'
     or public.acct_driver_cost_target(v_o)->'state' is distinct from v_books->'state'
     or pg_temp.audits('orders.dispatched', v_o) <> 1 then
    raise exception 'FALLA §4: el viaje cambió: % → % (libros % → %)', v_trip, pg_temp.delivery(v_o),
      v_books->'lines', public.acct_driver_cost_target(v_o)->'lines';
  end if;
  raise notice 'OK §4: un domicilio que volvió a «Preparando» por otro camino no se despacha otra vez: el motorizado, el costo, la entrega, el pago y los libros quedan';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 5) Con Envíos apagado, tampoco vuelve
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_owner uuid := pg_temp.mk_admin();
  v_o     uuid;
  c       text;
begin
  perform pg_temp.envios(false);
  foreach c in array array['motorizado', 'entregado'] loop
    v_o := pg_temp.mk_order('domicilio', c, false);
    perform pg_temp.as_user(v_owner);
    if pg_temp.reopen(v_o)->>'error' is distinct from 'invalid_state' or pg_temp.status(v_o) <> c
       or exists (select 1 from public.order_delivery where order_id = v_o) then
      raise exception 'FALLA §5: con Envíos apagado, un domicilio % volvió a la cocina', c;
    end if;
  end loop;
  raise notice 'OK §5: con Envíos apagado (sin despacho registrado), un domicilio en camino o entregado tampoco vuelve';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 6) Guardia de F-46: lo demás sigue volviendo
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_cashier uuid := pg_temp.mk_staff('cashier');
  v_o       uuid;
  v_r       jsonb;
  c         record;
begin
  for c in select * from (values ('para_llevar', 'retirada'), ('restaurante', 'entregado'),
                                 ('reserva', 'entregado'), ('domicilio', 'retirada')) as t(kind, status) loop
    v_o := pg_temp.mk_order(c.kind, c.status);
    perform pg_temp.as_user(v_cashier);
    v_r := pg_temp.reopen(v_o);
    if v_r->>'ok' is distinct from 'true' or pg_temp.status(v_o) <> 'preparando' then
      raise exception 'FALLA §6 (% %): debía volver a la cocina: %', c.kind, c.status, v_r;
    end if;
  end loop;
  -- F-94: a un cliente, forbidden antes de buscar el pedido.
  v_o := pg_temp.mk_order('domicilio', 'motorizado');
  perform pg_temp.as_user(pg_temp.mk_client());
  v_r := pg_temp.reopen(v_o);
  if v_r->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA §6: a un cliente le debía responder forbidden: %', v_r;
  end if;
  raise notice 'OK §6: un para llevar listo, una mesa y una reserva servidas y un domicilio que no salió siguen volviendo a la cocina; un cliente, forbidden';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 7) Guardia: la fila de entrega sin viaje se completa al despachar
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_owner uuid := pg_temp.mk_admin();
  v_a     uuid := pg_temp.mk_driver('PRUEBA motorizado C');
  v_o     uuid;
  v_r     jsonb;
begin
  perform pg_temp.envios(true);
  v_o := pg_temp.mk_order('domicilio', 'nueva', false);
  insert into public.order_delivery (order_id, lat, lng, source, accuracy_m)
  values (v_o, -0.1, -78.5, 'pin', 10);
  perform pg_temp.as_user(v_owner);
  v_r := public.dispatch_order(v_o, v_a, 2.5);
  if v_r->>'ok' is distinct from 'true' or pg_temp.status(v_o) <> 'motorizado'
     or (select driver_id from public.order_delivery where order_id = v_o) is distinct from v_a
     or (select driver_cost from public.order_delivery where order_id = v_o) <> 2.5
     or (select lat from public.order_delivery where order_id = v_o) <> -0.1 then
    raise exception 'FALLA §7: la fila con el pin debía completarse con el viaje: % / %', v_r, pg_temp.delivery(v_o);
  end if;
  raise notice 'OK §7: la fila de entrega con el pin y sin viaje se completa al despachar (las coordenadas quedan)';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 8) Las tres funciones, con el negocio del pedido y sus permisos
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_bad text;
begin
  select string_agg(f, ', ') into v_bad
    from unnest(array['reopen_order(jsonb)', 'dispatch_order(uuid, uuid, numeric)',
                      'mark_driver_paid(uuid, boolean)']) f
   where position('order_in_my_tenant' in pg_get_functiondef(('public.' || f)::regprocedure)) = 0
      or has_function_privilege('anon', 'public.' || f, 'execute')
      or not has_function_privilege('authenticated', 'public.' || f, 'execute');
  if v_bad is not null then
    raise exception 'FALLA §8: sin order_in_my_tenant o con otros permisos: %', v_bad;
  end if;
  raise notice 'OK §8: reopen_order, dispatch_order y mark_driver_paid miran el negocio del pedido; anon no las ejecuta y authenticated sí';
end $$;
rollback;
