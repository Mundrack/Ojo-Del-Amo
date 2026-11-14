-- =====================================================================
-- F-247 · Agregar platos a una orden sin cobrar (el ticket de una mesa)
-- (migración 20261028021000, docs/02 y docs/03) · pruebas como postgres
-- (CI y npm run ci:local). Cada bloque va en una transacción que se
-- deshace: los platos, los insumos, las cuentas, la sucursal y el negocio
-- de prueba también. No usa nada de la carta ni de los pedidos que ya hay.
--
-- Un plato de 11,50 (IVA general) con 1 de carne por plato, un especial
-- de una categoría solo para reservas y el emisor de la sucursal principal
-- con el 10 % de servicio (como verificar-servicio-en-mesa.sql).
-- 1) Permisos: anon y public sin EXECUTE en append_order_items ni en
--    order_accepts_items; nadie de la API en order_items_blocker; las tres,
--    SECURITY DEFINER con search_path = public. Un cliente y un personal
--    sin orders.create reciben forbidden; con orders.create en otra
--    sucursal, el forbidden de la sucursal; sin platos, invalid_input; una
--    orden que no existe o de otro negocio, not_found (y no cambia).
-- 2) Agregar a un ticket en mesa sin cobrar en «preparando»: el total sube
--    por las líneas más su servicio, la línea se suma, el stock baja con el
--    id de la orden y quedan un «ajuste» y una fila orders.items_added sin
--    nombres, en el área de Órdenes de la bitácora. Para llevar, sin
--    servicio.
-- 3) Un ticket en mesa ya servido («entregado») vuelve a «preparando».
-- 4) Cada motivo de order_items_blocker responde invalid_state con su
--    mensaje, la columna calculada dice false y nada cambia.
-- 5) out_of_stock e item_not_available responden ok:false y dejan el
--    total, las líneas, el stock, los eventos y la bitácora como estaban.
-- 6) La columna calculada order_accepts_items: true para el dueño y para
--    quien tiene orders.create en la sucursal del ticket (también como
--    authenticated, lo que hace la API); false si está cobrado, sin el
--    permiso, con el permiso en otra sucursal, para un cliente y en una
--    orden de otro negocio.
-- 7) Regresión: la cuenta de una reserva sigue por add_order_items, y
--    create_order en modo agregar mantiene el mensaje de la cuenta y frena
--    un ticket cobrado y a quien no es del personal (defensa en
--    profundidad).
-- 8) F-249: confirm_payment con el total que vio la caja (expected_total):
--    si mientras tanto se agregaron platos, invalid_state con el total
--    nuevo y sin cobrar; un total que no es un número, invalid_input; con
--    el total nuevo, o sin expected_total, cobra como antes.
-- 9) F-248: una línea agregada con alergias pide el permiso de salud
--    (missing_consent) y, con él, la orden guarda su fecha; al retirarla
--    (como la conservación), las alergias de las líneas se borran.
-- 10) F-261 (D74, migración 20261029300000): al agregar, el servicio es el
--    de todas las líneas de la orden, con un solo redondeo: 6,25 + 6,25 en
--    dos tandas dan 1,09 (por tanda daban 1,08), lo mismo que en una; y una
--    tercera tanda sigue la regla.
-- 11) F-257 (D74): el pedido que el panel registra cobrado con
--    expected_total (el total que mostró «Cobrar», con el servicio que
--    calculó quote_service_charge) se crea si coincide; con el total sin
--    servicio, invalid_state con el total y nada creado ni descontado; con
--    un texto que no es número, invalid_input; sin expected_total, sin
--    cobrar o para llevar sin servicio, como antes.
-- 12) quote_service_charge: anon y public sin EXECUTE, SECURITY DEFINER con
--    search_path = public; un cliente y el personal sin orders.create (o con
--    él en otra sucursal), forbidden; lo que no tiene forma, con los códigos
--    de create_order; da lo mismo que order_lines_service y que el servicio
--    del ticket creado con esas líneas (para llevar, 0).
-- =====================================================================
\set ON_ERROR_STOP on

-- La sucursal principal del negocio de la base.
create or replace function pg_temp.branch() returns uuid language sql stable as $$
  select id from public.branches where is_default and tenant_id = public.current_tenant_id() limit 1;
$$;
-- Claims de una sesión (null = sin sesión: lo que se siembra no lleva autor).
create or replace function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
begin
  if p_uid is null then
    perform set_config('request.jwt.claims', '', true);
  else
    perform set_config('request.jwt.claims',
      json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  end if;
end $$;
create or replace function pg_temp.mk_user() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'f247-' || v_id || '@ci.test');
  return v_id;
end $$;
create or replace function pg_temp.mk_owner() returns uuid language plpgsql as $$
declare v_id uuid := pg_temp.mk_user();
begin
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- Personal con solo esos permisos en esa sucursal (sin decir cuál, la principal).
create or replace function pg_temp.mk_staff(p_keys text[], p_branch uuid default null) returns uuid
language plpgsql as $$
declare v_id uuid := pg_temp.mk_user(); v_role uuid; k text;
begin
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA personal F-247', 'f247-' || v_id || '@ci.test', 'active', false);
  insert into public.roles (name) values ('PRUEBA rol F-247 ' || v_id) returning id into v_role;
  foreach k in array p_keys loop
    insert into public.role_permissions (role_id, permission_key) values (v_role, k);
  end loop;
  insert into public.staff_roles (user_id, role_id, branch_id)
  values (v_id, v_role, coalesce(p_branch, pg_temp.branch()));
  return v_id;
end $$;
-- El plato de 11,50 con 1 de carne (100 en inventario), el especial solo
-- para reservas y el emisor de la sucursal principal con el 10 % de
-- servicio. Se llama sin sesión. Devuelve {dish, special, carne}.
create or replace function pg_temp.setup() returns jsonb language plpgsql as $$
declare
  v_entity  uuid := (select legal_entity_id from public.branches where id = pg_temp.branch());
  v_dish    uuid;
  v_special uuid;
  v_carne   uuid;
begin
  update public.legal_entities set ruc = '1790000000001', regime = 'general' where id = v_entity;
  insert into public.sri_issuer_settings (legal_entity_id, head_office_address, environment, service_charge_pct,
                                          final_consumer_cap)
  values (v_entity, 'Prueba de la CI', 1, 10, 500)
  on conflict (legal_entity_id) do update set environment = 1, service_charge_pct = 10, final_consumer_cap = 500,
    tourism_registry = false;
  insert into public.menu_categories (key, label, sort_order) values ('prueba_ticket', 'PRUEBA F-247', 990);
  insert into public.menu_categories (key, label, sort_order, reservation_only)
  values ('prueba_ticket_reserva', 'PRUEBA F-247 reservas', 991, true);
  insert into public.menu_items (name, category, price, is_active, tax_category)
  values ('PRUEBA F-247 lomo', 'prueba_ticket', 11.50, true, 'general')
  returning id into v_dish;
  insert into public.menu_items (name, category, price, is_active, tax_category)
  values ('PRUEBA F-247 especial', 'prueba_ticket_reserva', 20.00, true, 'general')
  returning id into v_special;
  insert into public.inventory_items (name, unit, quantity, avg_cost)
  values ('PRUEBA F-247 carne', 'u', 100, 1)
  returning id into v_carne;
  insert into public.recipes (menu_item_id, inventory_item_id, quantity_needed) values (v_dish, v_carne, 1);
  return jsonb_build_object('dish', v_dish, 'special', v_special, 'carne', v_carne);
end $$;
-- Un ticket como lo guarda «Nueva orden» sin cobrar (desde F-246 empieza
-- «preparando»), con p_qty del plato; en mesa, la mesa 1. Como quien llama.
create or replace function pg_temp.ticket(p_type text, p_dish uuid, p_qty int default 1) returns uuid
language plpgsql as $$
declare v_r jsonb;
begin
  v_r := public.create_order(
    jsonb_build_object('customer_name', 'PRUEBA F-247 mesa', 'order_type', p_type,
      'payment_method', 'efectivo', 'status', 'preparando', 'payment_status', 'pendiente',
      'branch_id', pg_temp.branch(), 'table_number', case when p_type = 'restaurante' then 1 end),
    jsonb_build_array(jsonb_build_object('menu_item_id', p_dish, 'quantity', p_qty)));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA (preparación): el ticket % no se creó: %', p_type, v_r;
  end if;
  return (v_r->>'order_id')::uuid;
end $$;
-- Agregar p_qty de un plato a la orden, como el panel.
create or replace function pg_temp.append(p_order uuid, p_dish uuid, p_qty int default 1) returns jsonb
language sql as $$
  select public.append_order_items(jsonb_build_object('order_id', p_order,
    'items', jsonb_build_array(jsonb_build_object('menu_item_id', p_dish, 'quantity', p_qty))));
$$;
-- Deja la orden en el estado que la prueba necesita, sin disparadores (en
-- Supabase, postgres solo cambia session_replication_role con set local
-- dentro de plpgsql, como en verificar-pedidos-del-negocio.sql).
create or replace function pg_temp.force(p_order uuid, p_set text) returns void language plpgsql as $$
begin
  set local session_replication_role = replica;
  execute format('update public.orders set %s where id = %L', p_set, p_order);
  set local session_replication_role = origin;
end $$;
-- Lo que no cambia si se rechaza: los montos, el estado, el cobro, lo
-- descontado, las líneas, los eventos, los movimientos y la bitácora.
create or replace function pg_temp.snap(p_order uuid) returns jsonb language sql as $$
  select jsonb_build_object(
    'subtotal', o.subtotal, 'service', o.service_charge, 'total', o.total, 'status', o.status,
    'payment', o.payment_status, 'stock', o.stock_consumed,
    'items', (select count(*) from public.order_items i where i.order_id = o.id),
    'events', (select count(*) from public.order_events e where e.order_id = o.id),
    'moves', (select count(*) from public.inventory_movements m where m.order_id = o.id),
    'audit', (select count(*) from public.audit_log a
               where a.action = 'orders.items_added' and a.target_id = o.id::text))
    from public.orders o where o.id = p_order;
$$;
-- La columna calculada de la tarjeta, como la lee quien tiene la sesión.
create or replace function pg_temp.accepts(p_order uuid) returns boolean language sql as $$
  select public.order_accepts_items(o) from public.orders o where o.id = p_order;
$$;

-- ---------------------------------------------------------------------
-- 1) Permisos, forma, negocio y sucursal
-- ---------------------------------------------------------------------
begin;
do $$
declare
  s          jsonb := pg_temp.setup();
  v_owner    uuid := pg_temp.mk_owner();
  v_client   uuid := pg_temp.mk_user();
  v_waiter   uuid := pg_temp.mk_staff(array['orders.view']);
  v_other_br uuid;
  v_far      uuid;
  v_tenant   uuid := gen_random_uuid();
  v_entity   uuid := gen_random_uuid();
  v_branch   uuid := gen_random_uuid();
  v_foreign  uuid;
  v_ticket   uuid;
  v_before   jsonb;
  v_foreign0 jsonb;
  v_fn       text;
  r          jsonb;
begin
  -- Lo que ve la API.
  if has_function_privilege('anon', 'public.append_order_items(jsonb)', 'EXECUTE')
     or has_function_privilege('anon', 'public.order_accepts_items(public.orders)', 'EXECUTE')
     or has_function_privilege('anon', 'public.order_items_blocker(public.orders)', 'EXECUTE') then
    raise exception 'FALLA §1a: anon no ejecuta ninguna de las tres funciones de F-247';
  end if;
  if not has_function_privilege('authenticated', 'public.append_order_items(jsonb)', 'EXECUTE')
     or not has_function_privilege('authenticated', 'public.order_accepts_items(public.orders)', 'EXECUTE') then
    raise exception 'FALLA §1a: authenticated ejecuta append_order_items y order_accepts_items (el control va adentro)';
  end if;
  if has_function_privilege('authenticated', 'public.order_items_blocker(public.orders)', 'EXECUTE') then
    raise exception 'FALLA §1a: order_items_blocker es interna (sin EXECUTE para authenticated)';
  end if;
  foreach v_fn in array array['public.append_order_items(jsonb)', 'public.order_accepts_items(public.orders)',
                              'public.order_items_blocker(public.orders)'] loop
    if exists (select 1 from pg_proc p cross join lateral aclexplode(p.proacl) a
                where p.oid = v_fn::regprocedure and a.grantee = 0 and a.privilege_type = 'EXECUTE') then
      raise exception 'FALLA §1a: public no debe tener EXECUTE sobre %', v_fn;
    end if;
    if (select prosecdef from pg_proc where oid = v_fn::regprocedure) is not true
       or not exists (select 1 from pg_proc where oid = v_fn::regprocedure
                         and 'search_path=public' = any(proconfig)) then
      raise exception 'FALLA §1a: % debe ser SECURITY DEFINER con search_path = public', v_fn;
    end if;
  end loop;

  -- Una segunda sucursal del negocio, con un personal que registra pedidos
  -- solo ahí; y otro negocio (más nuevo que el de la base) con un ticket.
  insert into public.branches (tenant_id, legal_entity_id, name)
  values (public.current_tenant_id(), (select legal_entity_id from public.branches where id = pg_temp.branch()),
          'PRUEBA F-247 otra sucursal')
  returning id into v_other_br;
  v_far := pg_temp.mk_staff(array['orders.view', 'orders.create'], v_other_br);
  insert into public.tenants (id, slug, name) values (v_tenant, 'prueba-f247-' || left(v_tenant::text, 8), 'PRUEBA otro negocio');
  insert into public.legal_entities (id, tenant_id, legal_name) values (v_entity, v_tenant, 'PRUEBA otra razón');
  insert into public.branches (id, tenant_id, legal_entity_id, name) values (v_branch, v_tenant, v_entity, 'PRUEBA sucursal ajena');
  if public.current_tenant_id() = v_tenant then
    raise exception 'FALLA §1: la prueba necesita que el negocio de la base sea el más viejo';
  end if;
  insert into public.orders (customer_name, order_type, payment_method, payment_status, status, subtotal, total, branch_id)
  values ('PRUEBA F-247 otro negocio', 'restaurante', 'efectivo', 'pendiente', 'preparando', 9, 9, v_branch)
  returning id into v_foreign;
  v_foreign0 := pg_temp.snap(v_foreign);

  perform pg_temp.as_user(v_owner);
  v_ticket := pg_temp.ticket('restaurante', (s->>'dish')::uuid);
  v_before := pg_temp.snap(v_ticket);

  -- Quién: un cliente y el personal sin orders.create, forbidden.
  perform pg_temp.as_user(v_client);
  r := pg_temp.append(v_ticket, (s->>'dish')::uuid);
  if r->>'ok' is distinct from 'false' or r->>'error' is distinct from 'forbidden'
     or r->>'message' is distinct from 'Solo el personal agrega platos.' then
    raise exception 'FALLA §1b: un cliente recibe forbidden: %', r;
  end if;
  perform pg_temp.as_user(v_waiter);
  r := pg_temp.append(v_ticket, (s->>'dish')::uuid);
  if r->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA §1b: el personal sin orders.create recibe forbidden: %', r;
  end if;
  -- Con orders.create en otra sucursal: el permiso de la sucursal de la orden.
  perform pg_temp.as_user(v_far);
  r := pg_temp.append(v_ticket, (s->>'dish')::uuid);
  if r->>'error' is distinct from 'forbidden'
     or r->>'message' is distinct from 'No tienes permiso para registrar pedidos en esa sucursal.' then
    raise exception 'FALLA §1c: orders.create en otra sucursal no alcanza: %', r;
  end if;

  -- La forma, antes de castear.
  perform pg_temp.as_user(v_owner);
  foreach r in array array[null::jsonb, '{}'::jsonb, '[]'::jsonb,
                           jsonb_build_object('order_id', v_ticket),
                           jsonb_build_object('order_id', v_ticket, 'items', '[]'::jsonb),
                           jsonb_build_object('order_id', v_ticket, 'items', 'x'::text)] loop
    if public.append_order_items(r)->>'error' is distinct from 'invalid_input'
       or public.append_order_items(r)->>'message' is distinct from 'Elige al menos un plato.' then
      raise exception 'FALLA §1d: sin platos (%) es invalid_input: %', r, public.append_order_items(r);
    end if;
  end loop;

  -- Una orden que no existe, un id que no es uuid y la orden de otro negocio.
  r := pg_temp.append(gen_random_uuid(), (s->>'dish')::uuid);
  if r->>'error' is distinct from 'not_found' or r->>'message' is distinct from 'Esa orden no existe.' then
    raise exception 'FALLA §1e: una orden que no existe es not_found: %', r;
  end if;
  r := public.append_order_items(jsonb_build_object('order_id', 'x',
         'items', jsonb_build_array(jsonb_build_object('menu_item_id', s->>'dish'))));
  if r->>'error' is distinct from 'not_found' then
    raise exception 'FALLA §1e: un id que no es uuid es not_found: %', r;
  end if;
  r := pg_temp.append(v_foreign, (s->>'dish')::uuid);
  if r->>'error' is distinct from 'not_found' or pg_temp.snap(v_foreign) is distinct from v_foreign0 then
    raise exception 'FALLA §1f: la orden de otro negocio es not_found y no cambia: % / %', r, pg_temp.snap(v_foreign);
  end if;
  if pg_temp.snap(v_ticket) is distinct from v_before then
    raise exception 'FALLA §1: ningún rechazo cambió el ticket: % → %', v_before, pg_temp.snap(v_ticket);
  end if;
  raise notice 'OK §1: anon y public sin EXECUTE; cliente y personal sin permiso, forbidden; otra sucursal, forbidden; sin platos, invalid_input; inexistente u otro negocio, not_found';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) Agregar a un ticket en mesa en «preparando» (y uno para llevar)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  s        jsonb := pg_temp.setup();
  v_owner  uuid := pg_temp.mk_owner();
  v_carne  uuid;
  v_ticket uuid;
  v_llevar uuid;
  v_before public.orders%rowtype;
  v_after  public.orders%rowtype;
  v_stock  numeric;
  v_items  int;
  v_svc    numeric;
  v_audit  public.audit_log%rowtype;
  r        jsonb;
begin
  v_carne := (s->>'carne')::uuid;
  perform pg_temp.as_user(v_owner);
  v_ticket := pg_temp.ticket('restaurante', (s->>'dish')::uuid, 1);
  select * into v_before from public.orders where id = v_ticket;
  v_stock := (select quantity from public.inventory_items where id = v_carne);
  v_items := (select count(*) from public.order_items where order_id = v_ticket);
  -- El servicio de las líneas nuevas (2 × 11,50), con la regla de create_order.
  v_svc := public.order_lines_service(pg_temp.branch(), 'restaurante',
             jsonb_build_array(jsonb_build_object('menu_item_id', s->>'dish', 'quantity', 2, 'subtotal', 23.00)));
  if v_svc is null or v_svc <= 0 then
    raise exception 'FALLA §2 (preparación): con el 10 %% del emisor, el servicio de 23,00 en mesa no es 0: %', v_svc;
  end if;

  r := pg_temp.append(v_ticket, (s->>'dish')::uuid, 2);
  select * into v_after from public.orders where id = v_ticket;
  if r->>'ok' is distinct from 'true' or (r->>'order_id')::uuid is distinct from v_ticket
     or (r->>'appended')::boolean is not true or (r->>'added')::numeric <> 23.00 or (r->>'items')::int <> 1
     or (r->>'total')::numeric <> v_after.total then
    raise exception 'FALLA §2a: la respuesta es la de create_order al agregar: %', r;
  end if;
  if v_after.subtotal <> v_before.subtotal + 23.00
     or v_after.service_charge <> v_before.service_charge + v_svc
     or v_after.total <> v_before.total + 23.00 + v_svc
     or v_after.status <> 'preparando' or v_after.payment_status <> 'pendiente'
     or v_after.payment_method <> v_before.payment_method then
    raise exception 'FALLA §2b: el total sube por las líneas más su servicio (% + %) y el estado y el cobro no cambian: % → %',
      23.00, v_svc, to_jsonb(v_before) - 'stock_consumed', to_jsonb(v_after) - 'stock_consumed';
  end if;
  if (select count(*) from public.order_items where order_id = v_ticket) <> v_items + 1
     or not exists (select 1 from public.order_items where order_id = v_ticket and quantity = 2
                      and unit_price = 11.50 and subtotal = 23.00 and not preordered) then
    raise exception 'FALLA §2c: la línea nueva (2 × 11,50) se suma a la orden';
  end if;
  if (select quantity from public.inventory_items where id = v_carne) <> v_stock - 2
     or (v_after.stock_consumed->>v_carne::text)::numeric <> 3
     or not exists (select 1 from public.inventory_movements m
                     where m.order_id = v_ticket and m.inventory_item_id = v_carne
                       and m.kind = 'venta' and m.quantity = -2) then
    raise exception 'FALLA §2d: el stock baja 2 con el id de la orden y lo descontado suma 3: %', v_after.stock_consumed;
  end if;
  if (select count(*) from public.order_events where order_id = v_ticket and event = 'ajuste') <> 1
     or not exists (select 1 from public.order_events where order_id = v_ticket and event = 'ajuste'
                       and total = 23.00 and actor = v_owner) then
    raise exception 'FALLA §2e: queda un evento «ajuste» por 23,00 a nombre de quien agregó';
  end if;
  select * into v_audit from public.audit_log
   where action = 'orders.items_added' and target_type = 'order' and target_id = v_ticket::text;
  -- Una acción `orders.*`: la bitácora la pone en el área de Órdenes (no
  -- solo la ve el dueño, como 'order.*', que caía en 'owner').
  if (select count(*) from public.audit_log where action = 'orders.items_added' and target_id = v_ticket::text) <> 1
     or public.audit_action_area(v_audit.action) is distinct from 'orders'
     or v_audit.actor is distinct from v_owner
     or (v_audit.detail->>'items')::int <> 1 or (v_audit.detail->>'added')::numeric <> 23.00
     or (v_audit.detail->>'previous_total')::numeric <> v_before.total
     or (v_audit.detail->>'total')::numeric <> v_after.total
     or v_audit.detail::text like '%PRUEBA F-247 mesa%'
     or (select count(*) from jsonb_object_keys(v_audit.detail)) <> 4 then
    raise exception 'FALLA §2f: una fila orders.items_added, en el área de Órdenes, solo con cuentas y montos: %', v_audit.detail;
  end if;

  -- Para llevar no paga servicio: sube solo por el plato.
  v_llevar := pg_temp.ticket('para_llevar', (s->>'dish')::uuid, 1);
  select * into v_before from public.orders where id = v_llevar;
  r := pg_temp.append(v_llevar, (s->>'dish')::uuid, 1);
  select * into v_after from public.orders where id = v_llevar;
  if r->>'ok' is distinct from 'true' or v_after.service_charge <> 0
     or v_after.total <> v_before.total + 11.50 or v_after.status <> 'preparando' then
    raise exception 'FALLA §2g: para llevar sube 11,50 sin servicio: % · % → %', r, v_before.total, v_after.total;
  end if;
  raise notice 'OK §2: el ticket en mesa suma la línea, su servicio y su stock con su id, con su ajuste y su bitácora sin nombres; para llevar, sin servicio';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) Un ticket en mesa ya servido vuelve a la cocina
-- ---------------------------------------------------------------------
begin;
do $$
declare
  s        jsonb := pg_temp.setup();
  v_owner  uuid := pg_temp.mk_owner();
  v_ticket uuid;
  r        jsonb;
begin
  perform pg_temp.as_user(v_owner);
  v_ticket := pg_temp.ticket('restaurante', (s->>'dish')::uuid, 1);
  -- La mesa ya comió (como lo marca quien la sirve).
  update public.orders set status = 'entregado' where id = v_ticket;
  if pg_temp.accepts(v_ticket) is not true then
    raise exception 'FALLA §3a: un ticket en mesa servido y sin cobrar admite platos';
  end if;
  r := pg_temp.append(v_ticket, (s->>'dish')::uuid, 1);
  if r->>'ok' is distinct from 'true' or (select status from public.orders where id = v_ticket) <> 'preparando'
     or (select payment_status from public.orders where id = v_ticket) <> 'pendiente' then
    raise exception 'FALLA §3b: lo agregado a un ticket servido lo vuelve a «preparando», sin cobrar: %', r;
  end if;
  if not exists (select 1 from public.order_events where order_id = v_ticket and event = 'estado'
                    and from_status = 'entregado' and to_status = 'preparando') then
    raise exception 'FALLA §3c: el historial anota la vuelta a la cocina';
  end if;
  raise notice 'OK §3: lo agregado a un ticket servido vuelve a «preparando» y queda en el historial';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) Cada motivo de order_items_blocker, con su mensaje
-- ---------------------------------------------------------------------
begin;
do $$
declare
  s        jsonb := pg_temp.setup();
  v_owner  uuid := pg_temp.mk_owner();
  v_stock  numeric;
  v_ticket uuid;
  v_before jsonb;
  v_type   text;
  v_set    text;
  v_msg    text;
  v_cases  int := 0;
  r        jsonb;
begin
  perform pg_temp.as_user(v_owner);
  for v_type, v_set, v_msg in
    select c.t, c.s, c.m from (values
      ('restaurante', 'status = ''cancelada''',
       'Esta orden está cancelada: ya no se le agregan platos.'),
      ('restaurante', 'payment_status = ''pagada''',
       'Esta orden ya está cobrada: lo nuevo va en otra orden.'),
      ('restaurante', 'order_type = ''domicilio'', table_number = null, address = ''PRUEBA dirección''',
       'Solo se agregan platos a una orden en mesa o para llevar.'),
      ('restaurante', 'order_type = ''reserva'', table_number = null, people_count = 2, '
                      'reservation_at = now() + interval ''1 day''',
       'Solo se agregan platos a una orden en mesa o para llevar.'),
      ('restaurante', 'status = ''retirada''',
       'Esta orden ya salió de la cocina: lo nuevo va en otra orden.'),
      ('restaurante', 'status = ''motorizado''',
       'Esta orden ya salió de la cocina: lo nuevo va en otra orden.'),
      ('para_llevar', 'status = ''entregado''',
       'Esta orden ya salió de la cocina: lo nuevo va en otra orden.'),
      ('para_llevar', 'status = ''retirada''',
       'Esta orden ya salió de la cocina: lo nuevo va en otra orden.'),
      ('restaurante', 'online_payment = true, payment_method = ''tarjeta''',
       'Esta orden se paga con tarjeta en línea: lo nuevo va en otra orden.'),
      ('restaurante', 'payment_method = ''transferencia'', receipt_deadline_at = now() + interval ''2 hours''',
       'Esta orden espera o ya tiene su comprobante de transferencia: lo nuevo va en otra orden.'),
      ('restaurante', format('payment_method = ''transferencia'', payment_receipt_url = %L',
                             public.app_storage_host() || '/storage/v1/object/public/payment-receipts/2026-10-28/'
                             || md5('F-247') || '.png'),
       'Esta orden espera o ya tiene su comprobante de transferencia: lo nuevo va en otra orden.'),
      ('restaurante', 'anonymized_at = now()',
       'Esta orden ya no se puede cambiar.')
    ) as c(t, s, m)
  loop
    v_ticket := pg_temp.ticket(v_type, (s->>'dish')::uuid, 1);
    perform pg_temp.force(v_ticket, v_set);
    v_before := pg_temp.snap(v_ticket);
    v_stock := (select quantity from public.inventory_items where id = (s->>'carne')::uuid);
    if pg_temp.accepts(v_ticket) is not false then
      raise exception 'FALLA §4: con «%» la tarjeta no ofrece agregar platos', v_set;
    end if;
    r := pg_temp.append(v_ticket, (s->>'dish')::uuid, 1);
    if r->>'ok' is distinct from 'false' or r->>'error' is distinct from 'invalid_state'
       or r->>'message' is distinct from v_msg then
      raise exception 'FALLA §4: con «%» (%) se esperaba invalid_state «%»: %', v_set, v_type, v_msg, r;
    end if;
    if pg_temp.snap(v_ticket) is distinct from v_before
       or (select quantity from public.inventory_items where id = (s->>'carne')::uuid) <> v_stock then
      raise exception 'FALLA §4: con «%» el rechazo no cambia nada: % → %', v_set, v_before, pg_temp.snap(v_ticket);
    end if;
    v_cases := v_cases + 1;
  end loop;
  if v_cases <> 12 then
    raise exception 'FALLA §4: se esperaban 12 casos, corrieron %', v_cases;
  end if;
  raise notice 'OK §4: los 8 motivos de order_items_blocker (12 casos) responden invalid_state con su mensaje y no cambian nada';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 5) out_of_stock e item_not_available no dejan nada a medias
-- ---------------------------------------------------------------------
begin;
do $$
declare
  s        jsonb := pg_temp.setup();
  v_owner  uuid := pg_temp.mk_owner();
  v_scarce uuid;
  v_inv    uuid;
  v_ticket uuid;
  v_before jsonb;
  v_carne  numeric;
  r        jsonb;
begin
  -- Un plato con solo 3 porciones de su insumo.
  insert into public.menu_items (name, category, price, is_active, tax_category)
  values ('PRUEBA F-247 escaso', 'prueba_ticket', 9.00, true, 'general')
  returning id into v_scarce;
  insert into public.inventory_items (name, unit, quantity, avg_cost)
  values ('PRUEBA F-247 escaso insumo', 'u', 3, 1)
  returning id into v_inv;
  insert into public.recipes (menu_item_id, inventory_item_id, quantity_needed) values (v_scarce, v_inv, 1);

  perform pg_temp.as_user(v_owner);
  v_ticket := pg_temp.ticket('restaurante', v_scarce, 1);
  v_before := pg_temp.snap(v_ticket);
  v_carne := (select quantity from public.inventory_items where id = (s->>'carne')::uuid);
  -- Quedan 2 del escaso: 1 lomo y 3 del escaso no alcanzan, y no se
  -- descuenta nada, tampoco la carne del lomo.
  r := public.append_order_items(jsonb_build_object('order_id', v_ticket, 'items', jsonb_build_array(
         jsonb_build_object('menu_item_id', s->>'dish', 'quantity', 1),
         jsonb_build_object('menu_item_id', v_scarce, 'quantity', 3))));
  if r->>'ok' is distinct from 'false' or r->>'error' is distinct from 'out_of_stock'
     or coalesce(r->>'message', '') = '' then
    raise exception 'FALLA §5a: sin stock responde out_of_stock con su mensaje: %', r;
  end if;
  if pg_temp.snap(v_ticket) is distinct from v_before
     or (select quantity from public.inventory_items where id = v_inv) <> 2
     or (select quantity from public.inventory_items where id = (s->>'carne')::uuid) <> v_carne then
    raise exception 'FALLA §5b: out_of_stock no cambia el total, las líneas ni el stock: % → %', v_before, pg_temp.snap(v_ticket);
  end if;
  -- Un especial solo para reservas no entra a un ticket (la regla de create_order).
  r := pg_temp.append(v_ticket, (s->>'special')::uuid, 1);
  if r->>'ok' is distinct from 'false' or r->>'error' is distinct from 'item_not_available' then
    raise exception 'FALLA §5c: un especial de reservas en un ticket es item_not_available: %', r;
  end if;
  if pg_temp.snap(v_ticket) is distinct from v_before then
    raise exception 'FALLA §5d: item_not_available no cambia nada: % → %', v_before, pg_temp.snap(v_ticket);
  end if;
  raise notice 'OK §5: out_of_stock e item_not_available responden ok:false y no dejan nada a medias';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 6) La columna calculada de la tarjeta
-- ---------------------------------------------------------------------
begin;
do $$
declare
  s          jsonb := pg_temp.setup();
  v_owner    uuid := pg_temp.mk_owner();
  v_client   uuid := pg_temp.mk_user();
  v_cashier  uuid := pg_temp.mk_staff(array['orders.view', 'orders.create']);
  v_waiter   uuid := pg_temp.mk_staff(array['orders.view']);
  v_other_br uuid;
  v_far      uuid;
  v_tenant   uuid := gen_random_uuid();
  v_entity   uuid := gen_random_uuid();
  v_branch   uuid := gen_random_uuid();
  v_foreign  uuid;
  v_ticket   uuid;
  v_paid     uuid;
  v_b        boolean;
begin
  insert into public.branches (tenant_id, legal_entity_id, name)
  values (public.current_tenant_id(), (select legal_entity_id from public.branches where id = pg_temp.branch()),
          'PRUEBA F-247 otra sucursal')
  returning id into v_other_br;
  v_far := pg_temp.mk_staff(array['orders.view', 'orders.create'], v_other_br);
  insert into public.tenants (id, slug, name) values (v_tenant, 'prueba-f247-' || left(v_tenant::text, 8), 'PRUEBA otro negocio');
  insert into public.legal_entities (id, tenant_id, legal_name) values (v_entity, v_tenant, 'PRUEBA otra razón');
  insert into public.branches (id, tenant_id, legal_entity_id, name) values (v_branch, v_tenant, v_entity, 'PRUEBA sucursal ajena');
  insert into public.orders (customer_name, order_type, payment_method, payment_status, status, subtotal, total, branch_id)
  values ('PRUEBA F-247 otro negocio', 'restaurante', 'efectivo', 'pendiente', 'preparando', 9, 9, v_branch)
  returning id into v_foreign;

  perform pg_temp.as_user(v_owner);
  v_ticket := pg_temp.ticket('restaurante', (s->>'dish')::uuid, 1);
  v_paid := pg_temp.ticket('restaurante', (s->>'dish')::uuid, 1);
  perform pg_temp.force(v_paid, 'payment_status = ''pagada''');

  if pg_temp.accepts(v_ticket) is not true then
    raise exception 'FALLA §6a: el dueño ve «Agregar platos» en un ticket sin cobrar';
  end if;
  if pg_temp.accepts(v_paid) is not false then
    raise exception 'FALLA §6b: un ticket cobrado no admite platos';
  end if;
  if pg_temp.accepts(v_foreign) is not false then
    raise exception 'FALLA §6c: una orden de otro negocio no admite platos';
  end if;
  -- Como authenticated, lo que hace la API (la RLS de orders y el EXECUTE).
  set local role authenticated;
  select public.order_accepts_items(o) into v_b from public.orders o where o.id = v_ticket;
  reset role;
  if v_b is not true then
    raise exception 'FALLA §6d: como authenticated, el dueño lee true: %', v_b;
  end if;

  perform pg_temp.as_user(v_cashier);
  if pg_temp.accepts(v_ticket) is not true then
    raise exception 'FALLA §6e: quien tiene orders.create en la sucursal ve «Agregar platos»';
  end if;
  perform pg_temp.as_user(v_waiter);
  if pg_temp.accepts(v_ticket) is not false then
    raise exception 'FALLA §6f: sin orders.create, false';
  end if;
  perform pg_temp.as_user(v_far);
  if pg_temp.accepts(v_ticket) is not false then
    raise exception 'FALLA §6g: con orders.create en otra sucursal, false';
  end if;
  perform pg_temp.as_user(v_client);
  if pg_temp.accepts(v_ticket) is not false then
    raise exception 'FALLA §6h: un cliente lee false';
  end if;
  raise notice 'OK §6: true para el dueño y para orders.create en la sucursal (también como authenticated); false cobrado, sin permiso, en otra sucursal, para un cliente y de otro negocio';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 7) Regresión: la cuenta de una reserva y create_order en modo agregar
-- ---------------------------------------------------------------------
begin;
do $$
declare
  s         jsonb := pg_temp.setup();
  v_owner   uuid := pg_temp.mk_owner();
  v_client  uuid := pg_temp.mk_user();
  v_res     uuid;
  v_account uuid;
  v_acc     uuid;
  v_ticket  uuid;
  v_before  jsonb;
  v_total   numeric;
  v_items   int;
  v_svc     numeric;
  v_line    jsonb := jsonb_build_array(jsonb_build_object('menu_item_id', s->>'dish', 'quantity', 1));
  v_p       jsonb := jsonb_build_object('customer_name', 'PRUEBA F-247 directo', 'order_type', 'restaurante',
                                        'payment_method', 'efectivo', 'branch_id', pg_temp.branch());
  r         jsonb;
begin
  perform pg_temp.as_user(v_owner);
  r := public.create_reservation(
    jsonb_build_object('client_ref', gen_random_uuid(), 'customer_name', 'PRUEBA F-247 reserva',
                       'reservation_at', now() + interval '2 hours', 'people_count', 2, 'advance_plan', 'ninguno'),
    jsonb_build_array(jsonb_build_object('name', 'Cuenta uno', 'items', v_line)));
  if r->>'ok' is distinct from 'true' then
    raise exception 'FALLA §7 (preparación): la reserva del panel no se creó: %', r;
  end if;
  v_res := (r->>'reservation_id')::uuid;
  select a.id, o.id into v_account, v_acc
    from public.reservation_accounts a join public.orders o on o.reservation_account_id = a.id
   where a.reservation_id = v_res;

  -- a) La cuenta de una reserva no va por append_order_items.
  v_before := pg_temp.snap(v_acc);
  r := pg_temp.append(v_acc, (s->>'dish')::uuid, 1);
  if r->>'error' is distinct from 'invalid_state'
     or r->>'message' is distinct from 'Es la cuenta de una reserva: agrega los platos desde la reserva.'
     or pg_temp.accepts(v_acc) is not false or pg_temp.snap(v_acc) is distinct from v_before then
    raise exception 'FALLA §7a: la cuenta de una reserva se agrega desde la reserva: %', r;
  end if;

  -- b) add_order_items sigue igual: se suma al pedido de la cuenta con el
  -- servicio de la reserva.
  select total into v_total from public.orders where id = v_acc;
  v_items := (select count(*) from public.order_items where order_id = v_acc);
  v_svc := public.order_lines_service(pg_temp.branch(), 'reserva',
             jsonb_build_array(jsonb_build_object('menu_item_id', s->>'dish', 'quantity', 1, 'subtotal', 11.50)));
  r := public.add_order_items(jsonb_build_object('account_id', v_account, 'items', v_line));
  if r->>'ok' is distinct from 'true' or (r->>'order_id')::uuid is distinct from v_acc
     or (r->>'appended')::boolean is not true or (r->>'added')::numeric <> 11.50
     or (select total from public.orders where id = v_acc) <> v_total + 11.50 + v_svc
     or (select count(*) from public.order_items where order_id = v_acc) <> v_items + 1 then
    raise exception 'FALLA §7b: add_order_items suma a la cuenta como antes: %', r;
  end if;

  -- c) create_order en modo agregar: la cuenta cobrada y una que no existe
  -- responden el mensaje de siempre.
  perform pg_temp.force(v_acc, 'payment_status = ''pagada'', payment_method = ''efectivo''');
  perform set_config('ojo.append_order', v_acc::text, true);
  r := public.create_order(v_p, v_line);
  perform set_config('ojo.append_order', gen_random_uuid()::text, true);
  if r->>'error' is distinct from 'invalid_state'
     or r->>'message' is distinct from 'A esta cuenta ya no se le pueden agregar platos: está cobrada o cancelada.'
     or public.create_order(v_p, v_line)->>'message'
          is distinct from 'A esta cuenta ya no se le pueden agregar platos: está cobrada o cancelada.' then
    perform set_config('ojo.append_order', '', true);
    raise exception 'FALLA §7c: la cuenta cobrada (o que no existe) mantiene su mensaje: %', r;
  end if;
  -- Sin el ajuste, el ticket de abajo nace como cualquier orden.
  perform set_config('ojo.append_order', '', true);

  -- d) Defensa en profundidad: un ticket cobrado se frena con su regla y un
  -- ticket que sí admite platos, si quien llama no es del personal.
  v_ticket := pg_temp.ticket('restaurante', (s->>'dish')::uuid, 1);
  v_before := pg_temp.snap(v_ticket);
  perform set_config('ojo.append_order', v_ticket::text, true);
  perform pg_temp.as_user(v_client);
  r := public.create_order(v_p, v_line);
  if r->>'error' is distinct from 'forbidden' or r->>'message' is distinct from 'Solo el personal agrega platos.' then
    perform set_config('ojo.append_order', '', true);
    raise exception 'FALLA §7d: create_order no deja agregar a quien no es del personal: %', r;
  end if;
  perform pg_temp.as_user(v_owner);
  perform pg_temp.force(v_ticket, 'payment_status = ''pagada''');
  r := public.create_order(v_p, v_line);
  perform set_config('ojo.append_order', '', true);
  if r->>'error' is distinct from 'invalid_state'
     or r->>'message' is distinct from 'Esta orden ya está cobrada: lo nuevo va en otra orden.' then
    raise exception 'FALLA §7e: create_order frena un ticket cobrado con la regla de order_items_blocker: %', r;
  end if;
  if (pg_temp.snap(v_ticket) - 'payment') is distinct from (v_before - 'payment') then
    raise exception 'FALLA §7f: los rechazos de create_order no cambian el ticket: % → %', v_before, pg_temp.snap(v_ticket);
  end if;
  raise notice 'OK §7: la cuenta de una reserva sigue por add_order_items; create_order en modo agregar mantiene su mensaje y frena el ticket cobrado y a quien no es del personal';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 8) Cobrar con el total que vio la caja (F-249)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  s        jsonb := pg_temp.setup();
  v_owner  uuid := pg_temp.mk_owner();
  v_ticket uuid;
  v_other  uuid;
  v_seen   numeric;
  r        jsonb;
begin
  -- Sin facturación ni turnos de caja: aquí solo cuenta el total.
  update public.module_switches set enabled = false
   where key in ('module_facturacion', 'module_caja') and tenant_id = public.current_tenant_id();
  perform pg_temp.as_user(v_owner);
  v_ticket := pg_temp.ticket('restaurante', (s->>'dish')::uuid, 1);
  -- La caja abre «Cobrar» con este total y, mientras, otro agrega un plato.
  v_seen := (select total from public.orders where id = v_ticket);
  r := pg_temp.append(v_ticket, (s->>'dish')::uuid, 1);
  if r->>'ok' is distinct from 'true' or (r->>'total')::numeric <= v_seen then
    raise exception 'FALLA §8 (preparación): el plato no se agregó: %', r;
  end if;
  r := public.confirm_payment(jsonb_build_object('order_id', v_ticket, 'from', 'pendiente',
         'payment_method', 'efectivo', 'expected_total', v_seen));
  if r->>'ok' is distinct from 'false' or r->>'error' is distinct from 'invalid_state'
     or r->>'message' not like 'El total cambió mientras cobrabas: ahora suma % USD. Revísalo y vuelve a cobrar.'
     or (select payment_status from public.orders where id = v_ticket) <> 'pendiente' then
    raise exception 'FALLA §8a: con el total viejo no se cobra (invalid_state con el total nuevo): %', r;
  end if;
  -- Un total que no es un número: invalid_input, y tampoco cobra.
  r := public.confirm_payment(jsonb_build_object('order_id', v_ticket, 'payment_method', 'efectivo',
         'expected_total', 'veinte'));
  if r->>'error' is distinct from 'invalid_input'
     or (select payment_status from public.orders where id = v_ticket) <> 'pendiente' then
    raise exception 'FALLA §8b: un expected_total que no es un número es invalid_input: %', r;
  end if;
  -- Con el total nuevo, en texto con dos decimales como lo manda el panel, cobra.
  r := public.confirm_payment(jsonb_build_object('order_id', v_ticket, 'from', 'pendiente',
         'payment_method', 'efectivo',
         'expected_total', to_char((select total from public.orders where id = v_ticket), 'FM999999990.00')));
  if r->>'ok' is distinct from 'true'
     or (select payment_status from public.orders where id = v_ticket) <> 'pagada' then
    raise exception 'FALLA §8c: con el total que suma la orden, cobra: %', r;
  end if;
  -- Sin expected_total, como antes (la API y las pruebas).
  v_other := pg_temp.ticket('para_llevar', (s->>'dish')::uuid, 1);
  r := public.confirm_payment(jsonb_build_object('order_id', v_other, 'payment_method', 'efectivo'));
  if r->>'ok' is distinct from 'true' then
    raise exception 'FALLA §8d: sin expected_total cobra como antes: %', r;
  end if;
  raise notice 'OK §8: con el total viejo no cobra (invalid_state con el nuevo); un total que no es un número, invalid_input; con el total nuevo o sin él, cobra';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 9) Las alergias de lo agregado se borran con el permiso de salud (F-248)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  s        jsonb := pg_temp.setup();
  v_owner  uuid := pg_temp.mk_owner();
  v_ticket uuid;
  v_line   jsonb;
  r        jsonb;
begin
  v_line := jsonb_build_array(jsonb_build_object('menu_item_id', s->>'dish', 'quantity', 1,
                                                 'allergens', jsonb_build_array('mani')));
  perform pg_temp.as_user(v_owner);
  -- Un ticket sin alergias nace sin permiso de salud.
  v_ticket := pg_temp.ticket('restaurante', (s->>'dish')::uuid, 1);
  if (select health_consent_at from public.orders where id = v_ticket) is not null then
    raise exception 'FALLA §9 (preparación): un ticket sin alergias nace sin permiso de salud';
  end if;
  -- Sin el permiso, la línea con alergias no entra (la regla de create_order).
  r := public.append_order_items(jsonb_build_object('order_id', v_ticket, 'items', v_line));
  if r->>'error' is distinct from 'missing_consent' then
    raise exception 'FALLA §9a: sin el permiso de salud, una línea con alergias es missing_consent: %', r;
  end if;
  -- Con el permiso, entra y la orden guarda la fecha del permiso.
  r := public.append_order_items(jsonb_build_object('order_id', v_ticket, 'items', v_line,
         'health_consent', true));
  if r->>'ok' is distinct from 'true'
     or (select health_consent_at from public.orders where id = v_ticket) is null
     or not exists (select 1 from public.order_items where order_id = v_ticket and allergens = '{mani}') then
    raise exception 'FALLA §9b: la línea con alergias entra y la orden guarda la fecha del permiso: %', r;
  end if;
  -- Al retirar el permiso (como la conservación o «Borrar mi cuenta»), las
  -- alergias de las líneas se borran (trg_orders_clear_line_allergens).
  update public.orders set health_consent_at = null where id = v_ticket;
  if exists (select 1 from public.order_items where order_id = v_ticket and allergens <> '{}') then
    raise exception 'FALLA §9c: sin el permiso de salud, las alergias de lo agregado se borran';
  end if;
  raise notice 'OK §9: lo agregado con alergias pide el permiso, la orden guarda su fecha y, al retirarlo, se borran (F-248)';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 10) Al agregar, el servicio de todas las líneas (F-261, D74)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  s        jsonb := pg_temp.setup();
  v_owner  uuid := pg_temp.mk_owner();
  v_dish   uuid;
  v_line   jsonb;
  v_tanda  numeric;
  v_all    numeric;
  v_three  numeric;
  v_ticket uuid;
  v_once   uuid;
  v_order  public.orders%rowtype;
  r        jsonb;
begin
  -- Un plato de 6,25 con IVA general: su base es 5,43 y el 10 % de una tanda
  -- redondea a 0,54; dos líneas suman 10,86 de base y 1,09 de servicio.
  insert into public.menu_items (name, category, price, is_active, tax_category)
  values ('PRUEBA F-261 entrada', 'prueba_ticket', 6.25, true, 'general')
  returning id into v_dish;
  v_line := jsonb_build_object('menu_item_id', v_dish, 'quantity', 1, 'subtotal', 6.25);
  v_tanda := public.order_lines_service(pg_temp.branch(), 'restaurante', jsonb_build_array(v_line));
  v_all := public.order_lines_service(pg_temp.branch(), 'restaurante', jsonb_build_array(v_line, v_line));
  v_three := public.order_lines_service(pg_temp.branch(), 'restaurante', jsonb_build_array(v_line, v_line, v_line));
  if v_tanda is null or v_all is null or 2 * v_tanda = v_all then
    raise exception 'FALLA §10 (preparación): el caso no distingue el redondeo por tanda (una: %, dos: %)', v_tanda, v_all;
  end if;
  perform pg_temp.as_user(v_owner);
  v_ticket := pg_temp.ticket('restaurante', v_dish, 1);
  if (select service_charge from public.orders where id = v_ticket) <> v_tanda then
    raise exception 'FALLA §10 (preparación): el ticket de una entrada lleva % de servicio', v_tanda;
  end if;

  -- a) La segunda tanda deja el servicio de las dos líneas, no la suma de
  -- dos redondeos.
  r := pg_temp.append(v_ticket, v_dish, 1);
  select * into v_order from public.orders where id = v_ticket;
  if r->>'ok' is distinct from 'true' or v_order.service_charge <> v_all
     or v_order.total <> v_order.subtotal + v_order.service_charge
     or (r->>'total')::numeric <> v_order.total then
    raise exception 'FALLA §10a: al agregar, el servicio es el de todas las líneas (%, no % + %): servicio %, total %, respuesta %',
      v_all, v_tanda, v_tanda, v_order.service_charge, v_order.total, r;
  end if;
  -- b) Lo mismo que si la mesa lo hubiera pedido de una vez.
  v_once := pg_temp.ticket('restaurante', v_dish, 2);
  if (select service_charge from public.orders where id = v_once) <> v_order.service_charge then
    raise exception 'FALLA §10b: dos tandas dan el servicio de una sola (% y %)',
      v_order.service_charge, (select service_charge from public.orders where id = v_once);
  end if;
  -- c) Una tercera tanda sigue la regla: el servicio de las tres líneas.
  r := pg_temp.append(v_ticket, v_dish, 1);
  select * into v_order from public.orders where id = v_ticket;
  if r->>'ok' is distinct from 'true' or v_order.service_charge <> v_three
     or v_order.total <> v_order.subtotal + v_order.service_charge then
    raise exception 'FALLA §10c: la tercera tanda deja el servicio de las tres líneas (%): servicio %, respuesta %',
      v_three, v_order.service_charge, r;
  end if;
  raise notice 'OK §10: al agregar, el servicio es el de todas las líneas, con un solo redondeo (% en dos tandas, igual que en una; % con tres) (F-261)', v_all, v_three;
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 11) «Nueva orden» cobrada con el total que vio la caja (F-257, D74)
-- ---------------------------------------------------------------------
-- El p_order que arma buildAdminOrderPayload al cobrar en caja: en mesa 1 o
-- para llevar, en efectivo, a consumidor final y, si llega, expected_total.
create or replace function pg_temp.panel_order(p_name text, p_type text, p_paid boolean, p_expected jsonb)
returns jsonb language sql as $$
  select jsonb_build_object('customer_name', p_name, 'order_type', p_type, 'status', 'preparando',
           'payment_status', case when p_paid then 'pagada' else 'pendiente' end,
           'payment_method', 'efectivo', 'billing_type', 'consumidor_final',
           'table_number', case when p_type = 'restaurante' then 1 end)
         || case when p_expected is null then '{}'::jsonb
                 else jsonb_build_object('expected_total', p_expected) end;
$$;

begin;
do $$
declare
  s        jsonb := pg_temp.setup();
  v_owner  uuid := pg_temp.mk_owner();
  v_carne  uuid;
  v_stock  numeric;
  v_items  jsonb;
  v_quote  jsonb;
  v_sum    numeric;
  v_text   text;
  v_order  public.orders%rowtype;
  r        jsonb;
begin
  -- Sin facturación ni turnos de caja: aquí solo cuenta el total.
  update public.module_switches set enabled = false
   where key in ('module_facturacion', 'module_caja') and tenant_id = public.current_tenant_id();
  v_carne := (s->>'carne')::uuid;
  v_items := jsonb_build_array(jsonb_build_object('menu_item_id', s->>'dish', 'quantity', 2));
  perform pg_temp.as_user(v_owner);
  -- Lo que hace «Cobrar y guardar»: pide a la base el servicio de sus líneas.
  v_quote := public.quote_service_charge('restaurante',
               jsonb_build_array(jsonb_build_object('menu_item_id', s->>'dish', 'quantity', 2, 'subtotal', 23.00)));
  v_sum := 23.00 + (v_quote->>'service_charge')::numeric;
  v_text := case when v_sum = trunc(v_sum) then trunc(v_sum)::text
                 else replace(to_char(v_sum, 'FM999999990.00'), '.', ',') end;
  if v_quote->>'ok' is distinct from 'true' or (v_quote->>'service_charge')::numeric <= 0 then
    raise exception 'FALLA §11 (preparación): con el 10 %% del emisor, el servicio de 23,00 en mesa no es 0: %', v_quote;
  end if;
  v_stock := (select quantity from public.inventory_items where id = v_carne);

  -- b) Con el total sin el servicio (lo que mostraba el cuadro antes de
  -- F-257): no se crea ni se descuenta nada, y la base dice el total.
  r := public.create_order(pg_temp.panel_order('PRUEBA F-257 b', 'restaurante', true, '"23.00"'), v_items);
  if r->>'ok' is distinct from 'false' or r->>'error' is distinct from 'invalid_state'
     or r->>'message' is distinct from
          'El total cambió mientras cobrabas: ahora suma ' || v_text || ' USD. Revísalo y vuelve a cobrar.'
     or exists (select 1 from public.orders where customer_name = 'PRUEBA F-257 b')
     or (select quantity from public.inventory_items where id = v_carne) <> v_stock then
    raise exception 'FALLA §11b: con el total sin servicio no se crea cobrado (invalid_state con %): %', v_text, r;
  end if;
  -- c) Un total que no es un número: invalid_input, y nada creado.
  r := public.create_order(pg_temp.panel_order('PRUEBA F-257 c', 'restaurante', true, '"veinte"'), v_items);
  if r->>'error' is distinct from 'invalid_input'
     or r->>'message' is distinct from 'El total del cobro no tiene el formato esperado.'
     or exists (select 1 from public.orders where customer_name = 'PRUEBA F-257 c')
     or (select quantity from public.inventory_items where id = v_carne) <> v_stock then
    raise exception 'FALLA §11c: un expected_total que no es un número es invalid_input: %', r;
  end if;
  -- a) Con el total que mostró el cuadro (con el servicio), en texto con dos
  -- decimales como lo manda el panel: se crea cobrado por ese total.
  r := public.create_order(pg_temp.panel_order('PRUEBA F-257 a', 'restaurante', true,
         to_jsonb(to_char(v_sum, 'FM999999990.00'))), v_items);
  select * into v_order from public.orders where id = (r->>'order_id')::uuid;
  if r->>'ok' is distinct from 'true' or v_order.payment_status <> 'pagada' or v_order.total <> v_sum
     or v_order.service_charge <> (v_quote->>'service_charge')::numeric
     or (r->>'total')::numeric <> v_sum
     or (select quantity from public.inventory_items where id = v_carne) <> v_stock - 2 then
    raise exception 'FALLA §11a: con el total que vio la caja se crea cobrado por % (y descuenta): % / %', v_sum, r, to_jsonb(v_order);
  end if;
  -- d) Sin expected_total (la API y las pruebas), como antes.
  r := public.create_order(pg_temp.panel_order('PRUEBA F-257 d', 'restaurante', true, null), v_items);
  if r->>'ok' is distinct from 'true'
     or (select payment_status from public.orders where id = (r->>'order_id')::uuid) <> 'pagada' then
    raise exception 'FALLA §11d: sin expected_total se crea cobrado como antes: %', r;
  end if;
  -- e) Sin cobrar, expected_total no cuenta (no hay cobro que comparar).
  r := public.create_order(pg_temp.panel_order('PRUEBA F-257 e', 'restaurante', false, '"1.00"'), v_items);
  if r->>'ok' is distinct from 'true'
     or (select payment_status from public.orders where id = (r->>'order_id')::uuid) <> 'pendiente' then
    raise exception 'FALLA §11e: sin cobrar, expected_total no se compara: %', r;
  end if;
  -- f) Para llevar no paga servicio: 23,00 es su total y se crea cobrado.
  r := public.create_order(pg_temp.panel_order('PRUEBA F-257 f', 'para_llevar', true, '"23.00"'), v_items);
  if r->>'ok' is distinct from 'true' or (r->>'total')::numeric <> 23.00
     or (select service_charge from public.orders where id = (r->>'order_id')::uuid) <> 0 then
    raise exception 'FALLA §11f: para llevar, 23,00 sin servicio se crea cobrado: %', r;
  end if;
  raise notice 'OK §11: «Nueva orden» cobrada con el total que vio la caja (%) se crea; con el total sin servicio, invalid_state y nada creado ni descontado; un texto, invalid_input; sin expected_total, sin cobrar o para llevar, como antes (F-257)', v_sum;
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 12) quote_service_charge: quién, la forma y la misma regla (F-257)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  s          jsonb := pg_temp.setup();
  v_owner    uuid := pg_temp.mk_owner();
  v_client   uuid := pg_temp.mk_user();
  v_waiter   uuid := pg_temp.mk_staff(array['orders.view']);
  v_cashier  uuid := pg_temp.mk_staff(array['orders.view', 'orders.create']);
  v_other_br uuid;
  v_far      uuid;
  v_tenant   uuid := gen_random_uuid();
  v_entity   uuid := gen_random_uuid();
  v_alien_br uuid := gen_random_uuid();
  v_fn       text := 'public.quote_service_charge(text, jsonb, uuid)';
  v_line     jsonb;
  v_many     jsonb;
  v_ticket   uuid;
  v_llevar   uuid;
  c          record;
  r          jsonb;
begin
  -- a) Lo que ve la API.
  if has_function_privilege('anon', v_fn, 'EXECUTE')
     or not has_function_privilege('authenticated', v_fn, 'EXECUTE') then
    raise exception 'FALLA §12a: anon no la ejecuta y authenticated sí (el control va adentro)';
  end if;
  if exists (select 1 from pg_proc p cross join lateral aclexplode(p.proacl) a
              where p.oid = v_fn::regprocedure and a.grantee = 0 and a.privilege_type = 'EXECUTE') then
    raise exception 'FALLA §12a: public no debe tener EXECUTE sobre %', v_fn;
  end if;
  if (select prosecdef from pg_proc where oid = v_fn::regprocedure) is not true
     or not exists (select 1 from pg_proc where oid = v_fn::regprocedure and 'search_path=public' = any(proconfig)) then
    raise exception 'FALLA §12a: % debe ser SECURITY DEFINER con search_path = public', v_fn;
  end if;

  -- b) Quién: un cliente y el personal sin orders.create, forbidden; con
  -- orders.create en otra sucursal, el forbidden de la sucursal (y en la
  -- suya, sí).
  v_line := jsonb_build_object('menu_item_id', s->>'dish', 'quantity', 2, 'subtotal', 23.00);
  perform pg_temp.as_user(v_client);
  r := public.quote_service_charge('restaurante', jsonb_build_array(v_line));
  if r->>'error' is distinct from 'forbidden'
     or r->>'message' is distinct from 'Solo el personal calcula el servicio de una orden.' then
    raise exception 'FALLA §12b: un cliente recibe forbidden: %', r;
  end if;
  perform pg_temp.as_user(v_waiter);
  if public.quote_service_charge('restaurante', jsonb_build_array(v_line))->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA §12b: el personal sin orders.create recibe forbidden';
  end if;
  insert into public.branches (tenant_id, legal_entity_id, name)
  values (public.current_tenant_id(), (select legal_entity_id from public.branches where id = pg_temp.branch()),
          'PRUEBA F-257 otra sucursal')
  returning id into v_other_br;
  v_far := pg_temp.mk_staff(array['orders.view', 'orders.create'], v_other_br);
  perform pg_temp.as_user(v_far);
  r := public.quote_service_charge('restaurante', jsonb_build_array(v_line));
  if r->>'error' is distinct from 'forbidden'
     or r->>'message' is distinct from 'No tienes permiso para registrar pedidos en esa sucursal.' then
    raise exception 'FALLA §12c: con orders.create en otra sucursal no cotiza la principal: %', r;
  end if;
  r := public.quote_service_charge('restaurante', jsonb_build_array(v_line), v_other_br);
  if r->>'ok' is distinct from 'true' or (r->>'branch_id')::uuid is distinct from v_other_br then
    raise exception 'FALLA §12c: en su sucursal sí cotiza: %', r;
  end if;
  perform pg_temp.as_user(v_cashier);
  r := public.quote_service_charge('restaurante', jsonb_build_array(v_line));
  if r->>'ok' is distinct from 'true' or (r->>'branch_id')::uuid is distinct from pg_temp.branch()
     or (r->>'service_charge_pct')::numeric <> 10 or r->>'order_type' is distinct from 'restaurante' then
    raise exception 'FALLA §12d: quien tiene orders.create en la principal cotiza en ella, con el 10 %%: %', r;
  end if;

  -- e) La forma, antes de castear, con los códigos de create_order.
  perform pg_temp.as_user(v_owner);
  v_many := (select jsonb_agg(v_line) from generate_series(1, 51));
  for c in
    select * from (values
      ('[] vacío', 'restaurante', '[]'::jsonb, 'empty_cart'),
      ('un objeto', 'restaurante', '{}'::jsonb, 'empty_cart'),
      ('null', 'restaurante', null::jsonb, 'empty_cart'),
      ('51 líneas', 'restaurante', v_many, 'too_many_items'),
      ('cantidad 0', 'restaurante', jsonb_build_array(v_line || '{"quantity": 0}'), 'invalid_quantity'),
      ('cantidad 100', 'restaurante', jsonb_build_array(v_line || '{"quantity": 100}'), 'invalid_quantity'),
      ('cantidad en texto', 'restaurante', jsonb_build_array(v_line || '{"quantity": "dos"}'), 'invalid_quantity'),
      ('sin cantidad', 'restaurante', jsonb_build_array(v_line - 'quantity'), 'invalid_quantity'),
      ('plato que no es uuid', 'restaurante', jsonb_build_array(v_line || '{"menu_item_id": "x"}'), 'invalid_input'),
      ('subtotal negativo', 'restaurante', jsonb_build_array(v_line || '{"subtotal": -1}'), 'invalid_input'),
      ('subtotal en texto', 'restaurante', jsonb_build_array(v_line || '{"subtotal": "diez"}'), 'invalid_input'),
      ('una línea que no es objeto', 'restaurante', '[5]'::jsonb, 'invalid_input'),
      ('tipo que no existe', 'x', jsonb_build_array(v_line), 'invalid_order_type'),
      ('sin tipo', null, jsonb_build_array(v_line), 'invalid_order_type')
    ) as t(label, kind, lines, code)
  loop
    r := public.quote_service_charge(c.kind, c.lines);
    if r->>'ok' is distinct from 'false' or r->>'error' is distinct from c.code or r->>'message' is null then
      raise exception 'FALLA §12e (%): se esperaba %: %', c.label, c.code, r;
    end if;
  end loop;
  -- f) Una sucursal de otro negocio o que no existe.
  insert into public.tenants (id, slug, name) values (v_tenant, 'prueba-f257-' || left(v_tenant::text, 8), 'PRUEBA otro negocio');
  insert into public.legal_entities (id, tenant_id, legal_name) values (v_entity, v_tenant, 'PRUEBA otra razón');
  insert into public.branches (id, tenant_id, legal_entity_id, name) values (v_alien_br, v_tenant, v_entity, 'PRUEBA sucursal ajena');
  foreach r in array array[public.quote_service_charge('restaurante', jsonb_build_array(v_line), v_alien_br),
                           public.quote_service_charge('restaurante', jsonb_build_array(v_line), gen_random_uuid())] loop
    if r->>'error' is distinct from 'invalid_input'
       or r->>'message' is distinct from 'Esa sucursal no existe o no está abierta.' then
      raise exception 'FALLA §12f: una sucursal de otro negocio o que no existe es invalid_input: %', r;
    end if;
  end loop;

  -- g) La misma regla que create_order: el servicio de order_lines_service y
  -- el del ticket creado con esas líneas; para llevar, 0.
  r := public.quote_service_charge('restaurante', jsonb_build_array(v_line));
  v_ticket := pg_temp.ticket('restaurante', (s->>'dish')::uuid, 2);
  if (r->>'service_charge')::numeric <= 0
     or (r->>'service_charge')::numeric
          is distinct from public.order_lines_service(pg_temp.branch(), 'restaurante', jsonb_build_array(v_line))
     or (r->>'service_charge')::numeric
          is distinct from (select service_charge from public.orders where id = v_ticket) then
    raise exception 'FALLA §12g: la cotización da el servicio de create_order: % y el ticket %',
      r, (select service_charge from public.orders where id = v_ticket);
  end if;
  r := public.quote_service_charge('para_llevar', jsonb_build_array(v_line));
  v_llevar := pg_temp.ticket('para_llevar', (s->>'dish')::uuid, 2);
  if r->>'ok' is distinct from 'true' or (r->>'service_charge')::numeric <> 0
     or (select service_charge from public.orders where id = v_llevar) <> 0 then
    raise exception 'FALLA §12g: para llevar no paga servicio: %', r;
  end if;
  raise notice 'OK §12: quote_service_charge sin EXECUTE para anon ni public; cliente y personal sin permiso, forbidden; otra sucursal, la suya; la forma con los códigos de create_order; da el servicio de create_order (para llevar, 0)';
end $$;
rollback;
