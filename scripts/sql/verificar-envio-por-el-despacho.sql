-- =====================================================================
-- D118 §1 · Con Envíos encendido, un domicilio sale a «En camino» solo con
-- el despacho (revisión del lote 6, frente de órdenes; migración
-- 20261104130000, docs/02 y docs/03) · pruebas como postgres (CI y npm run
-- ci:local). Cada bloque va en una transacción que se deshace: Envíos
-- encendido o apagado dentro de ella, las cuentas, los motorizados y los
-- pedidos.
--
-- El hallazgo (ensayo J3 del revisor): con Envíos encendido, la tarjeta del
-- personal seguía ofreciendo «Enviar con motorizado» (el PATCH de
-- preparando a motorizado). El domicilio salía sin viaje y después nadie lo
-- podía registrar: dispatch_order respondía invalid_state, mark_driver_paid
-- not_found y delivery_costs no lo contaba.
--
-- 1) Con Envíos encendido, ni la caja (Encargado de caja) ni el dueño pasan
--    un domicilio de «Preparando» a «En camino» por la API: P0001 con el
--    texto para el personal, el pedido no cambia, no queda evento ni viaje.
--    Desde «Nueva», sigue el texto de D52 (es un salto).
-- 2) El despacho sigue: el dueño lo despacha con dispatch_order (el viaje
--    queda registrado), la caja lo marca entregado por la API, el dueño le
--    paga al motorizado y delivery_costs lo cuenta, con lo cobrado por el
--    envío.
-- 3) Con Envíos apagado, la caja sigue pasando el domicilio a «En camino»
--    con el botón de cocina (D52, como antes de D118).
-- 4) Guardia: con Envíos encendido, los otros tipos siguen su paso de
--    cocina, y un PATCH que no cambia el estado de un domicilio en camino
--    pasa.
-- 5) El otro camino (verificación; migración 20261104136000): con Envíos
--    encendido, ni la caja ni el dueño crean con create_order un domicilio
--    que nazca en «En camino», «Lista para retirar» o «Entregada»
--    (internal_error, nada se crea); el disparador frena con su texto el
--    domicilio que registra la sesión (created_by). Sigue igual: nacer
--    «Nueva» o «Preparando», otro tipo en la cocina, la semilla sin sesión
--    o sin autor y, con Envíos apagado, el domicilio en camino. Sin la
--    migración, falla.
-- =====================================================================
\set ON_ERROR_STOP on

-- Claims de una sesión (aal2 por si la base exige MFA al dueño).
create or replace function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    case when p_uid is null then ''
         else json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text end, true);
end $$;
create or replace function pg_temp.mk_admin() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'd118-admin-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- Una cuenta del personal activa con el rol del sistema p_key en la sucursal principal.
create or replace function pg_temp.mk_staff(p_key text) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'd118-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (tenant_id, user_id, full_name, email, status, must_change_password)
  values (public.current_tenant_id(), v_id, 'PRUEBA D118', 'd118-' || v_id || '@ci.test', 'active', false);
  insert into public.staff_roles (user_id, role_id, branch_id)
  values (v_id, (select id from public.roles where system_key = p_key limit 1), public.default_branch_id());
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
-- Un pedido de p_type en p_status, en efectivo y sin cobrar, con un plato
-- que no es de la carta (no mueve stock), sembrado sin sesión. El domicilio,
-- con su dirección y 2 de envío; la mesa, con su número; la reserva, con su
-- fecha y sus personas.
create or replace function pg_temp.mk_order(p_type text, p_status text) returns uuid language plpgsql as $$
declare v_id uuid;
begin
  perform pg_temp.as_user(null);
  insert into public.orders (customer_name, customer_phone, order_type, status, payment_status, payment_method,
                             subtotal, delivery_fee, total, address, branch_id, table_number,
                             reservation_at, people_count)
  values ('PRUEBA D118', '0990000118', p_type::public.order_type, p_status::public.order_status,
          'pendiente', 'efectivo', 10, case when p_type = 'domicilio' then 2 else 0 end,
          case when p_type = 'domicilio' then 12 else 10 end,
          case when p_type = 'domicilio' then 'PRUEBA calle D118' end,
          public.default_branch_id(), case when p_type = 'restaurante' then 1 end,
          case when p_type = 'reserva' then now() + interval '2 hours' end,
          case when p_type = 'reserva' then 2 end)
  returning id into v_id;
  insert into public.order_items (order_id, name, quantity, unit_price, subtotal)
  values (v_id, 'PRUEBA D118 plato', 1, 10, 10);
  return v_id;
end $$;
create or replace function pg_temp.status(p_order uuid) returns text language sql as $$
  select status::text from public.orders where id = p_order;
$$;
create or replace function pg_temp.events(p_order uuid) returns int language sql as $$
  select count(*)::int from public.order_events where order_id = p_order and event = 'estado';
$$;
-- El PATCH de la tarjeta, como quien está en sesión: 'pasa', o el código y el texto del error.
create or replace function pg_temp.patch(p_order uuid, p_to text) returns text language plpgsql as $$
declare v_n int; v_state text; v_msg text;
begin
  set local role authenticated;
  begin
    update public.orders set status = p_to::public.order_status where id = p_order;
    get diagnostics v_n = row_count;
    v_state := case when v_n = 1 then 'pasa' else 'sin fila' end;
  exception
    when insufficient_privilege then
      get stacked diagnostics v_msg = message_text;
      v_state := '42501: ' || v_msg;
    when raise_exception then
      get stacked diagnostics v_msg = message_text;
      v_state := 'P0001: ' || v_msg;
  end;
  reset role;
  return v_state;
end $$;
-- Un plato activo sin receta (no mueve stock), de una categoría que se vende sola.
create or replace function pg_temp.mk_dish() returns uuid language plpgsql as $$
declare v_id uuid;
begin
  insert into public.menu_items (name, category, price, is_active)
  values ('PRUEBA plato D118',
          (select key from public.menu_categories where not is_addon and not reservation_only
            order by sort_order, key limit 1),
          10.00, true)
  returning id into v_id;
  return v_id;
end $$;
-- Un domicilio del panel por create_order, en p_status, como quien está en sesión.
create or replace function pg_temp.create_delivery(p_dish uuid, p_status text) returns jsonb language sql as $$
  select public.create_order(
    jsonb_build_object('customer_name', 'PRUEBA D118 nace', 'order_type', 'domicilio',
      'address', 'Av. Amazonas y Colón', 'payment_method', 'efectivo', 'status', p_status),
    jsonb_build_array(jsonb_build_object('menu_item_id', p_dish, 'quantity', 1)));
$$;
-- Lo que cuenta delivery_costs hoy, como el dueño.
create or replace function pg_temp.costs(p_owner uuid) returns jsonb language plpgsql as $$
declare v_day date := (now() at time zone 'America/Guayaquil')::date; v_r jsonb;
begin
  perform pg_temp.as_user(p_owner);
  v_r := public.delivery_costs(v_day, v_day);
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'PREPARACIÓN: delivery_costs no respondió: %', v_r;
  end if;
  return v_r;
end $$;

-- ---------------------------------------------------------------------
-- 1) Con Envíos encendido, por la API nadie lo pasa a «En camino»
-- ---------------------------------------------------------------------
begin;
do $$
declare
  c_msg constant text := 'P0001: Con Envíos asistidos encendido, un domicilio sale a «En camino» con el panel de envío del administrador, que registra el motorizado y el costo.';
  v_owner   uuid := pg_temp.mk_admin();
  v_cashier uuid := pg_temp.mk_staff('cashier');
  c         record;
  v_o       uuid;
  v_r       text;
begin
  perform pg_temp.envios(true);
  for c in select * from (values (v_cashier, 'la caja'), (v_owner, 'el dueño')) as t(uid, who) loop
    v_o := pg_temp.mk_order('domicilio', 'preparando');
    perform pg_temp.as_user(c.uid);
    v_r := pg_temp.patch(v_o, 'motorizado');
    if v_r is distinct from c_msg or pg_temp.status(v_o) <> 'preparando' or pg_temp.events(v_o) <> 0
       or exists (select 1 from public.order_delivery where order_id = v_o) then
      raise exception 'FALLA §1 (%): debía rechazarse con su texto y quedar igual: % (queda %)',
        c.who, v_r, pg_temp.status(v_o);
    end if;
    -- Desde «Nueva» es un salto: el texto de D52, como antes.
    v_o := pg_temp.mk_order('domicilio', 'nueva');
    perform pg_temp.as_user(c.uid);
    v_r := pg_temp.patch(v_o, 'motorizado');
    if v_r not like 'P0001: La cocina va en orden: un pedido a domicilio pasa de «Nueva» a «Preparando», no a «En camino».%'
       or pg_temp.status(v_o) <> 'nueva' then
      raise exception 'FALLA §1 (%, desde «Nueva»): debía seguir el texto de D52: %', c.who, v_r;
    end if;
  end loop;
  raise notice 'OK §1: con Envíos encendido, ni la caja ni el dueño pasan un domicilio de «Preparando» a «En camino» por la API: P0001 con su texto, sin cambio, evento ni viaje; desde «Nueva», el texto de D52';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) El despacho sigue y el viaje se cuenta
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_owner   uuid := pg_temp.mk_admin();
  v_cashier uuid := pg_temp.mk_staff('cashier');
  v_driver  uuid := pg_temp.mk_driver('PRUEBA motorizado D118');
  v_before  jsonb;
  v_after   jsonb;
  v_o       uuid;
  v_r       jsonb;
  v_p       text;
begin
  perform pg_temp.envios(true);
  v_before := pg_temp.costs(v_owner);
  v_o := pg_temp.mk_order('domicilio', 'preparando');
  -- La caja no despacha (solo el dueño, H17): lo de siempre.
  perform pg_temp.as_user(v_cashier);
  v_r := public.dispatch_order(v_o, v_driver, 1.5);
  if v_r->>'error' is distinct from 'forbidden' or pg_temp.status(v_o) <> 'preparando' then
    raise exception 'FALLA §2: la caja no debía despachar: %', v_r;
  end if;
  perform pg_temp.as_user(v_owner);
  v_r := public.dispatch_order(v_o, v_driver, 1.5);
  if v_r->>'ok' is distinct from 'true' or pg_temp.status(v_o) <> 'motorizado'
     or (select dispatched_at from public.order_delivery where order_id = v_o) is null then
    raise exception 'FALLA §2: el dueño debía despachar y dejar el viaje: %', v_r;
  end if;
  -- En camino → entregado sigue por la API (el botón de la cocina).
  perform pg_temp.as_user(v_cashier);
  v_p := pg_temp.patch(v_o, 'entregado');
  if v_p <> 'pasa' or (select delivered_at from public.order_delivery where order_id = v_o) is null then
    raise exception 'FALLA §2: la caja debía marcarlo entregado: %', v_p;
  end if;
  perform pg_temp.as_user(v_owner);
  v_r := public.mark_driver_paid(v_o, true);
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA §2: el pago al motorizado: %', v_r;
  end if;
  v_after := pg_temp.costs(v_owner);
  if (v_after->>'deliveries')::int - (v_before->>'deliveries')::int <> 1
     or (v_after->>'cost')::numeric - (v_before->>'cost')::numeric <> 1.5
     or (v_after->>'paid')::numeric - (v_before->>'paid')::numeric <> 1.5
     or (v_after->>'charged')::numeric - (v_before->>'charged')::numeric <> 2 then
    raise exception 'FALLA §2: delivery_costs debía sumar el viaje (1 envío, 1,50 de costo pagado y 2 cobrados): % → %',
      v_before, v_after;
  end if;
  raise notice 'OK §2: el dueño despacha con dispatch_order, la caja lo entrega, el pago al motorizado se registra y delivery_costs cuenta el viaje y lo cobrado';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) Con Envíos apagado, el botón de cocina sigue
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_cashier uuid := pg_temp.mk_staff('cashier');
  v_o       uuid;
  v_r       text;
begin
  perform pg_temp.envios(false);
  v_o := pg_temp.mk_order('domicilio', 'preparando');
  perform pg_temp.as_user(v_cashier);
  v_r := pg_temp.patch(v_o, 'motorizado');
  if v_r <> 'pasa' or pg_temp.status(v_o) <> 'motorizado' or pg_temp.events(v_o) <> 1 then
    raise exception 'FALLA §3: con Envíos apagado la caja debía pasarlo a «En camino»: % (queda %)', v_r, pg_temp.status(v_o);
  end if;
  raise notice 'OK §3: con Envíos apagado, la caja pasa el domicilio a «En camino» con el botón de cocina (D52)';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) Guardia: los otros tipos y un PATCH sin cambio de estado
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_cashier uuid := pg_temp.mk_staff('cashier');
  v_owner   uuid := pg_temp.mk_admin();
  v_driver  uuid := pg_temp.mk_driver('PRUEBA motorizado D118 guardia');
  c         record;
  v_o       uuid;
  v_r       text;
begin
  perform pg_temp.envios(true);
  for c in select * from (values ('para_llevar', 'retirada'), ('restaurante', 'entregado'),
                                 ('reserva', 'entregado')) as t(kind, next) loop
    v_o := pg_temp.mk_order(c.kind, 'preparando');
    perform pg_temp.as_user(v_cashier);
    v_r := pg_temp.patch(v_o, c.next);
    if v_r <> 'pasa' or pg_temp.status(v_o) <> c.next then
      raise exception 'FALLA §4 (%): debía seguir su paso de cocina: %', c.kind, v_r;
    end if;
  end loop;
  -- Un domicilio ya despachado: reescribir el mismo estado pasa.
  v_o := pg_temp.mk_order('domicilio', 'preparando');
  perform pg_temp.as_user(v_owner);
  if public.dispatch_order(v_o, v_driver, 1)->>'ok' is distinct from 'true' then
    raise exception 'PREPARACIÓN §4: no se despachó';
  end if;
  perform pg_temp.as_user(v_cashier);
  v_r := pg_temp.patch(v_o, 'motorizado');
  if v_r <> 'pasa' or pg_temp.status(v_o) <> 'motorizado' then
    raise exception 'FALLA §4: un PATCH sin cambio de estado debía pasar: %', v_r;
  end if;
  raise notice 'OK §4: con Envíos encendido, para llevar, mesa y reserva siguen su paso de cocina, y un PATCH sin cambio de estado de un domicilio en camino pasa';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 5) Con Envíos encendido, un domicilio tampoco nace en camino
-- ---------------------------------------------------------------------
begin;
do $$
declare
  c_msg constant text := 'Con Envíos asistidos encendido, un domicilio nace «Nueva» o «Preparando»: sale a «En camino» con el panel de envío del administrador, que registra el motorizado y el costo.';
  v_owner   uuid := pg_temp.mk_admin();
  v_cashier uuid := pg_temp.mk_staff('cashier');
  v_dish    uuid := pg_temp.mk_dish();
  c         record;
  v_status  text;
  v_r       jsonb;
  v_msg     text;
begin
  perform pg_temp.envios(true);
  -- a) Por create_order, ni la caja ni el dueño: responde internal_error y
  --    no se crea nada (lo que el verificador creó en «motorizado»).
  for c in select * from (values (v_cashier, 'la caja'), (v_owner, 'el dueño')) as t(uid, who) loop
    foreach v_status in array array['motorizado', 'retirada', 'entregado'] loop
      perform pg_temp.as_user(c.uid);
      v_r := pg_temp.create_delivery(v_dish, v_status);
      if v_r->>'ok' is distinct from 'false' or v_r->>'error' is distinct from 'internal_error'
         or exists (select 1 from public.orders where customer_name = 'PRUEBA D118 nace') then
        raise exception 'FALLA §5a (%, %): un domicilio no debía nacer ahí: %', c.who, v_status, v_r;
      end if;
    end loop;
  end loop;
  -- b) El disparador rechaza con su texto (lo que create_order deja en su
  --    WARNING) el domicilio que registra la sesión (created_by, como lo
  --    pone create_order).
  perform pg_temp.as_user(v_cashier);
  begin
    insert into public.orders (customer_name, order_type, status, payment_method, subtotal, total,
                               address, branch_id, created_by)
    values ('PRUEBA D118 directo', 'domicilio', 'motorizado', 'efectivo', 10, 10,
            'PRUEBA calle D118', public.default_branch_id(), v_cashier);
    raise exception 'FALLA §5b: con claims, un domicilio nació en camino';
  exception when raise_exception then
    get stacked diagnostics v_msg = message_text;
    if v_msg is distinct from c_msg then
      raise exception 'FALLA §5b: lo frenó otra regla: %', v_msg;
    end if;
  end;
  -- c) Lo que sigue igual: nacer «Nueva» o «Preparando» y, en otro tipo, en
  --    la cocina.
  foreach v_status in array array['nueva', 'preparando'] loop
    perform pg_temp.as_user(v_cashier);
    v_r := pg_temp.create_delivery(v_dish, v_status);
    if v_r->>'ok' is distinct from 'true' or pg_temp.status((v_r->>'order_id')::uuid) <> v_status then
      raise exception 'FALLA §5c: un domicilio en «%» debía nacer: %', v_status, v_r;
    end if;
  end loop;
  perform pg_temp.as_user(v_cashier);
  v_r := public.create_order(
    jsonb_build_object('customer_name', 'PRUEBA D118 llevar', 'order_type', 'para_llevar',
      'payment_method', 'efectivo', 'status', 'retirada'),
    jsonb_build_array(jsonb_build_object('menu_item_id', v_dish, 'quantity', 1)));
  if v_r->>'ok' is distinct from 'true' or pg_temp.status((v_r->>'order_id')::uuid) <> 'retirada' then
    raise exception 'FALLA §5c: un pedido para llevar debía nacer listo para retirar: %', v_r;
  end if;
  -- d) Sin sesión (una semilla o la restauración, aunque traiga su autor) o
  --    sin autor (lo que otras suites siembran como postgres con una sesión
  --    puesta), no lo mira.
  perform pg_temp.as_user(null);
  insert into public.orders (customer_name, order_type, status, payment_method, subtotal, total,
                             address, branch_id, created_by)
  values ('PRUEBA D118 semilla', 'domicilio', 'entregado', 'efectivo', 10, 10,
          'PRUEBA calle D118', public.default_branch_id(), v_cashier);
  perform pg_temp.as_user(v_owner);
  insert into public.orders (customer_name, order_type, status, payment_method, subtotal, total,
                             address, branch_id)
  values ('PRUEBA D118 semilla', 'domicilio', 'entregado', 'efectivo', 10, 10,
          'PRUEBA calle D118', public.default_branch_id());
  -- e) Con Envíos apagado, como antes: la caja lo registra en camino.
  perform pg_temp.envios(false);
  perform pg_temp.as_user(v_cashier);
  v_r := pg_temp.create_delivery(v_dish, 'motorizado');
  if v_r->>'ok' is distinct from 'true' or pg_temp.status((v_r->>'order_id')::uuid) <> 'motorizado' then
    raise exception 'FALLA §5e: con Envíos apagado, el domicilio debía nacer en camino: %', v_r;
  end if;
  raise notice 'OK §5: con Envíos encendido, ni la caja ni el dueño crean un domicilio en camino, listo ni entregado (internal_error, nada se crea; el disparador con su texto); nacer «Nueva» o «Preparando», otro tipo, la semilla y Envíos apagado, como antes';
end $$;
rollback;
