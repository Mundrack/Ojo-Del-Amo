-- =====================================================================
-- Las sucursales, bien separadas (D116, migración 20261104110000, docs/02)
-- · pruebas como postgres (CI). Cada bloque va en una transacción que se
-- deshace. Se arma una segunda sucursal (y, donde hace falta, una segunda
-- entidad legal) dentro de cada bloque: la base del dueño tiene una sola.
--
-- 1) «Nueva orden» elige la sucursal: my_order_branches da a quien tiene
--    orders.create solo en B esa sucursal (y no la principal) y ningún
--    historial, al dueño las dos para registrar y en el historial, y a
--    quien tiene orders.history en la principal y orders.view en B ninguna
--    para registrar y solo la principal en el historial (lo que deja leer
--    la vista order_history); la cotización del servicio con esa sucursal
--    sale y sin ella (como mandaba el panel) es forbidden.
-- 2) La web avisa lo de la sucursal elegida: get_guided_config da el
--    servicio y el tope de cada sucursal (B en otra entidad, 10 % y 80).
-- 3) Con Facturación encendida, save_branch no crea abierta ni abre una
--    sucursal sin establecimiento y punto de emisión de su caja, ni le da
--    la web sin el punto de su caja «Web»; con todo cargado, sí.
-- 4) Cerrarla con una reserva abierta, un pedido sin terminar o un turno
--    de caja abierto responde invalid_state con las cifras; sin nada, se
--    cierra.
-- 5) Moverla a una entidad cuyo establecimiento ya usa su código responde
--    duplicate (antes, un 23505 crudo; se comprueba antes de la
--    reautenticación).
-- 6) Revisar un turno de B o una alerta con finance.view solo en la
--    principal no encuentra el turno (not_found) y la alerta es forbidden;
--    con finance.view de todo el negocio, sí.
-- 7) El costo de ventas del día va a la sucursal del pedido (B en la misma
--    entidad), lo sin pedido y lo de otra entidad a la principal, y el
--    inventario sale de la principal; el asiento cuadra.
-- 8) El 7-dic trabajado en la matriz (cantón quito) por quien hoy está en
--    otra sucursal es descanso obligatorio: 480 min extraordinarios;
--    payroll_month_branches da la sucursal de su historia en diciembre; y
--    calculate_payroll guarda la lista de feriados locales de Quito y no
--    avisa que B no tiene cantón (en diciembre nadie estuvo en B).
-- Sin la migración, 1) a 8) fallan (las funciones nuevas no existen o la
-- respuesta es la de antes).
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
$$;
create or replace function pg_temp.mk_admin() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 's1adm-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- Una persona del personal con un rol propio con esos permisos en una
-- sucursal (null = todo el negocio), con el acuerdo de confidencialidad.
create or replace function pg_temp.mk_member(p_keys text[], p_branch uuid) returns uuid
language plpgsql as $$
declare v_id uuid := gen_random_uuid(); v_role uuid; k text;
begin
  insert into auth.users (id, email) values (v_id, 's1suc-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA S1', 's1suc-' || v_id || '@ci.test', 'active', false);
  insert into public.roles (name) values ('PRUEBA S1 ' || v_id) returning id into v_role;
  foreach k in array p_keys loop
    insert into public.role_permissions (role_id, permission_key) values (v_role, k);
  end loop;
  insert into public.staff_roles (user_id, role_id, branch_id) values (v_id, v_role, p_branch);
  insert into public.confidentiality_agreements (user_id, version)
  values (v_id, (select value #>> '{}' from public.app_settings where key = 'confidentiality_version'));
  return v_id;
end $$;
-- Una sucursal abierta con su caja «pos» activa, en una entidad.
create or replace function pg_temp.mk_branch(p_name text, p_entity uuid, p_web boolean) returns uuid
language plpgsql as $$
declare v_id uuid;
begin
  insert into public.branches (legal_entity_id, name, status, web_orders)
  values (coalesce(p_entity, (select legal_entity_id from public.branches where is_default limit 1)),
          p_name, 'active', p_web)
  returning id into v_id;
  insert into public.cash_registers (branch_id, name, kind, active) values (v_id, p_name || ' caja', 'pos', true);
  return v_id;
end $$;
create or replace function pg_temp.ids(p jsonb) returns text language sql as $$
  select coalesce(string_agg(x->>'id', ',' order by x->>'id'), '') from jsonb_array_elements(p) x;
$$;
create or replace function pg_temp.sorted(variadic p uuid[]) returns text language sql as $$
  select string_agg(x::text, ',' order by x::text) from unnest(p) x;
$$;

-- ---------------------------------------------------------------------
-- 1) «Nueva orden» elige la sucursal.
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_main  uuid := (select id from public.branches where is_default limit 1);
  v_b     uuid;
  v_staff uuid;
  v_hist  uuid;
  v_role  uuid;
  v_r     jsonb;
  v_lines jsonb;
begin
  v_b := pg_temp.mk_branch('PRUEBA S1 Sucursal B', null, false);
  v_staff := pg_temp.mk_member(array['orders.create', 'orders.view'], v_b);
  -- El historial solo en la principal y Órdenes de hoy (orders.view) en B:
  -- la vista order_history no le muestra los pedidos de B.
  v_hist := pg_temp.mk_member(array['orders.history'], v_main);
  insert into public.roles (name) values ('PRUEBA S1 vista ' || v_hist) returning id into v_role;
  insert into public.role_permissions (role_id, permission_key) values (v_role, 'orders.view');
  insert into public.staff_roles (user_id, role_id, branch_id) values (v_hist, v_role, v_b);

  perform pg_temp.as_user(v_staff);
  v_r := public.my_order_branches();
  if v_r->>'ok' is distinct from 'true' or pg_temp.ids(v_r->'branches') <> v_b::text
     or pg_temp.ids(v_r->'history') <> '' then
    raise exception 'FALLA 1a: con orders.create y orders.view solo en B debía registrar solo en B y no tener historial: %', v_r;
  end if;
  v_lines := jsonb_build_array(jsonb_build_object(
    'menu_item_id', (select id from public.menu_items where archived_at is null order by created_at limit 1),
    'quantity', 1, 'subtotal', 7.25));
  if public.quote_service_charge('restaurante', v_lines, v_b)->>'ok' is distinct from 'true'
     or public.quote_service_charge('restaurante', v_lines)->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA 1b: la cotización debía salir con la sucursal B y no sin ella: % / %',
      public.quote_service_charge('restaurante', v_lines, v_b), public.quote_service_charge('restaurante', v_lines);
  end if;

  perform pg_temp.as_user(pg_temp.mk_admin());
  v_r := public.my_order_branches();
  if v_r->'branches'->0->>'id' is distinct from v_main::text
     or pg_temp.ids(v_r->'branches') <> pg_temp.sorted(v_main, v_b)
     or pg_temp.ids(v_r->'history') <> pg_temp.sorted(v_main, v_b) then
    raise exception 'FALLA 1c: el dueño debía tener las dos sucursales, la principal primero, y las dos en el historial: %', v_r;
  end if;

  perform pg_temp.as_user(v_hist);
  v_r := public.my_order_branches();
  if v_r->>'ok' is distinct from 'true' or coalesce(jsonb_array_length(v_r->'branches'), -1) <> 0
     or pg_temp.ids(v_r->'history') <> v_main::text then
    raise exception 'FALLA 1d: con orders.history solo en la principal (y orders.view en B) no registra y su historial es solo la principal: %', v_r;
  end if;
  perform pg_temp.as_user(null);
  if public.my_order_branches()->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA 1e: sin sesión no debía responder las sucursales';
  end if;
  raise notice 'OK 1: «Nueva orden» tiene las sucursales donde la sesión registra pedidos';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) La web avisa el servicio y el tope de la sucursal elegida.
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_main uuid := (select id from public.branches where is_default limit 1);
  v_e2   uuid;
  v_b    uuid;
  v_x    jsonb;
begin
  insert into public.legal_entities (legal_name) values ('PRUEBA S1 Entidad 2') returning id into v_e2;
  insert into public.sri_issuer_settings (legal_entity_id, service_charge_pct, final_consumer_cap)
  values (v_e2, 10, 80);
  v_b := pg_temp.mk_branch('PRUEBA S1 Sucursal B', v_e2, true);
  perform pg_temp.as_user(null);
  select b into v_x from jsonb_array_elements(public.get_guided_config()->'branches') b
   where b->>'id' = v_b::text;
  if v_x is null or (v_x->>'service_charge_pct')::numeric is distinct from 10
     or (v_x->>'final_consumer_cap')::numeric is distinct from 80 then
    raise exception 'FALLA 2a: la web debía dar el 10 %% y el tope de 80 de la sucursal B: %', v_x;
  end if;
  select b into v_x from jsonb_array_elements(public.get_guided_config()->'branches') b
   where b->>'id' = v_main::text;
  if (v_x->>'service_charge_pct')::numeric is distinct from public.service_charge_pct(v_main)
     or (v_x->>'final_consumer_cap')::numeric is distinct from public.sri_final_consumer_cap(v_main) then
    raise exception 'FALLA 2b: la principal debía dar su propio servicio y tope: %', v_x;
  end if;
  raise notice 'OK 2: la web da el servicio y el tope de cada sucursal';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) Con Facturación encendida, abrir pide lo que la factura necesita.
-- ---------------------------------------------------------------------
begin;
insert into public.module_switches (key, enabled) values ('module_sucursales', true), ('module_facturacion', true)
on conflict (tenant_id, key) do update set enabled = true;
do $$
declare
  v_e2    uuid;
  v_new   uuid;
  v_pos   uuid;
  v_web   uuid;
  v_estab uuid;
  v_r     jsonb;
  v_base  jsonb;
begin
  insert into public.legal_entities (legal_name, ruc) values ('PRUEBA S1 Entidad 2', '1799999999001')
  returning id into v_e2;
  insert into public.sri_issuer_settings (legal_entity_id, environment) values (v_e2, 1);
  perform pg_temp.as_user(pg_temp.mk_admin());
  -- a) abierta de una vez, no
  v_r := public.save_branch(jsonb_build_object('name', 'PRUEBA S1 Nueva', 'status', 'active',
                                               'legal_entity_id', v_e2));
  if v_r->>'error' is distinct from 'invalid_state' or v_r->>'message' not like '%«por abrir»%' then
    raise exception 'FALLA 3a: con Facturación encendida una sucursal no debía nacer abierta: %', v_r;
  end if;
  -- b) «por abrir» sí; abrirla sin establecimiento, no
  v_r := public.save_branch(jsonb_build_object('name', 'PRUEBA S1 Nueva', 'status', 'planned',
                                               'legal_entity_id', v_e2));
  v_new := (v_r->>'id')::uuid;
  select id into v_pos from public.cash_registers where branch_id = v_new and kind = 'pos';
  select id into v_web from public.cash_registers where branch_id = v_new and kind = 'web';
  v_base := jsonb_build_object('id', v_new, 'name', 'PRUEBA S1 Nueva');
  v_r := public.save_branch(v_base || jsonb_build_object('status', 'active'));
  if v_r->>'error' is distinct from 'invalid_state' or v_r->>'message' not like '%establecimiento%'
     or (select status from public.branches where id = v_new) <> 'planned' then
    raise exception 'FALLA 3b: se abrió sin establecimiento del SRI: %', v_r;
  end if;
  -- c) con el establecimiento y sin el punto de su caja, tampoco
  insert into public.sri_establishments (branch_id, code, address)
  values (v_new, '009', 'Dirección de prueba S1') returning id into v_estab;
  v_r := public.save_branch(v_base || jsonb_build_object('status', 'active'));
  if v_r->>'error' is distinct from 'invalid_state' or v_r->>'message' not like '%punto de emisión%' then
    raise exception 'FALLA 3c: se abrió sin el punto de emisión de su caja: %', v_r;
  end if;
  -- d) con el punto de la caja, se abre; la web pide el de su caja «Web»
  insert into public.sri_emission_points (establishment_id, cash_register_id, code, environment, doc_type)
  values (v_estab, v_pos, '001', 1, '01');
  v_r := public.save_branch(v_base || jsonb_build_object('status', 'active'));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA 3d: con el establecimiento y el punto de su caja no se abrió: %', v_r;
  end if;
  v_r := public.save_branch(v_base || jsonb_build_object('status', 'active', 'web_orders', true));
  if v_r->>'error' is distinct from 'invalid_state' or v_r->>'message' not like '%«Web»%'
     or (select web_orders from public.branches where id = v_new) then
    raise exception 'FALLA 3e: recibió la web sin el punto de emisión de su caja Web: %', v_r;
  end if;
  insert into public.sri_emission_points (establishment_id, cash_register_id, code, environment, doc_type)
  values (v_estab, v_web, '002', 1, '01');
  v_r := public.save_branch(v_base || jsonb_build_object('status', 'active', 'web_orders', true));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA 3f: con el punto de la caja Web no recibió la web: %', v_r;
  end if;
  raise notice 'OK 3: con Facturación encendida, una sucursal se abre con su establecimiento y sus puntos de emisión';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) Cerrar una sucursal con algo abierto en ella.
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_b      uuid;
  v_reg    uuid;
  v_order  uuid;
  v_resv   uuid;
  v_shift  uuid;
  v_admin  uuid := pg_temp.mk_admin();
  v_r      jsonb;
  v_base   jsonb;
begin
  update public.module_switches set enabled = false where key = 'module_facturacion';
  v_b := pg_temp.mk_branch('PRUEBA S1 Sucursal B', null, false);
  select id into v_reg from public.cash_registers where branch_id = v_b and kind = 'pos';
  v_base := jsonb_build_object('id', v_b, 'name', 'PRUEBA S1 Sucursal B');
  insert into public.orders (customer_name, order_type, payment_method, payment_status, status, subtotal, total, branch_id)
  values ('PRUEBA S1', 'para_llevar', 'efectivo', 'pendiente', 'nueva', 10, 10, v_b) returning id into v_order;
  insert into public.reservations (branch_id, reserved_at, people_count, holder_name, advance_plan, channel)
  values (v_b, now() + interval '3 days', 2, 'PRUEBA S1', 'ninguno', 'panel') returning id into v_resv;
  insert into public.cash_sessions (cash_register_id, branch_id, opened_by, opening_float)
  values (v_reg, v_b, v_admin, 50) returning id into v_shift;
  perform pg_temp.as_user(v_admin);
  v_r := public.save_branch(v_base || jsonb_build_object('status', 'closed'));
  if v_r->>'error' is distinct from 'invalid_state' or (v_r->>'open_reservations')::int is distinct from 1
     or (v_r->>'open_orders')::int is distinct from 1 or (v_r->>'open_shifts')::int is distinct from 1
     or (select status from public.branches where id = v_b) <> 'active' then
    raise exception 'FALLA 4a: se cerró con una reserva, un pedido y un turno abiertos: %', v_r;
  end if;
  -- El pedido entregado pero sin cobrar también cuenta; cobrado, no.
  update public.orders set status = 'entregado' where id = v_order;
  update public.reservations set status = 'cancelada', cancelled_at = now() where id = v_resv;
  update public.cash_sessions set status = 'closed', closed_at = now(), expected_cash = 50, counted_cash = 50
   where id = v_shift;
  v_r := public.save_branch(v_base || jsonb_build_object('status', 'temporarily_closed'));
  if v_r->>'error' is distinct from 'invalid_state' or (v_r->>'open_orders')::int is distinct from 1
     or (v_r->>'open_reservations')::int is distinct from 0 or (v_r->>'open_shifts')::int is distinct from 0 then
    raise exception 'FALLA 4b: se cerró con un pedido entregado sin cobrar: %', v_r;
  end if;
  update public.orders set payment_status = 'pagada', paid_at = now() where id = v_order;
  v_r := public.save_branch(v_base || jsonb_build_object('status', 'temporarily_closed'));
  if v_r->>'ok' is distinct from 'true'
     or (select status from public.branches where id = v_b) <> 'temporarily_closed' then
    raise exception 'FALLA 4c: sin nada abierto no se cerró: %', v_r;
  end if;
  raise notice 'OK 4: una sucursal no se cierra con reservas, pedidos o turnos de caja abiertos';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 5) Mover de entidad con el código del establecimiento ya usado allá.
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_e1 uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_e2 uuid;
  v_c  uuid;
  v_d  uuid;
  v_r  jsonb;
begin
  update public.module_switches set enabled = false where key = 'module_facturacion';
  insert into public.legal_entities (legal_name) values ('PRUEBA S1 Entidad 2') returning id into v_e2;
  insert into public.branches (legal_entity_id, name, status) values (v_e2, 'PRUEBA S1 C', 'planned') returning id into v_c;
  insert into public.branches (legal_entity_id, name, status) values (v_e1, 'PRUEBA S1 D', 'planned') returning id into v_d;
  insert into public.sri_establishments (branch_id, code, address) values (v_c, '008', 'Dirección de prueba C');
  insert into public.sri_establishments (branch_id, code, address) values (v_d, '008', 'Dirección de prueba D');
  perform pg_temp.as_user(pg_temp.mk_admin());
  v_r := public.save_branch(jsonb_build_object('id', v_d, 'name', 'PRUEBA S1 D', 'status', 'planned',
                                               'legal_entity_id', v_e2, 'reason', 'prueba de cambio de RUC'));
  if v_r->>'error' is distinct from 'duplicate' or v_r->>'message' not like '%establecimiento 008%'
     or (select legal_entity_id from public.branches where id = v_d) <> v_e1 then
    raise exception 'FALLA 5: mover a una entidad con el mismo código debía responder duplicate: %', v_r;
  end if;
  raise notice 'OK 5: mover de entidad con el código ya usado responde duplicate con su mensaje';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 6) Revisar el turno y la alerta de B con finance.view solo en la
--    principal.
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_main   uuid := (select id from public.branches where is_default limit 1);
  v_b      uuid;
  v_reg    uuid;
  v_cash   uuid;
  v_viewer uuid;
  v_all    uuid;
  v_shift  uuid;
  v_alert  uuid;
  v_r      jsonb;
begin
  v_b := pg_temp.mk_branch('PRUEBA S1 Sucursal B', null, false);
  select id into v_reg from public.cash_registers where branch_id = v_b and kind = 'pos';
  v_cash := pg_temp.mk_member(array['cash.operate'], v_b);
  v_viewer := pg_temp.mk_member(array['finance.view'], v_main);
  v_all := pg_temp.mk_member(array['finance.view'], null);
  insert into public.cash_sessions (cash_register_id, branch_id, opened_by, opening_float, status,
                                    closed_at, expected_cash, counted_cash)
  values (v_reg, v_b, v_cash, 50, 'closed', now(), 50, 50) returning id into v_shift;
  insert into public.cash_alerts (kind, person_id, window_days, threshold, events, amount)
  values ('voids', v_cash, 7, 3, 4, 40) returning id into v_alert;

  perform pg_temp.as_user(v_viewer);
  v_r := public.review_cash_session(jsonb_build_object('session_id', v_shift, 'note', 'revisado por prueba'));
  if v_r->>'error' is distinct from 'not_found'
     or (select reviewed_by from public.cash_sessions where id = v_shift) is not null then
    raise exception 'FALLA 6a: con finance.view solo en la principal revisó el turno de B: %', v_r;
  end if;
  v_r := public.review_cash_alert(jsonb_build_object('alert_id', v_alert, 'note', 'revisada por prueba'));
  if v_r->>'error' is distinct from 'forbidden'
     or (select reviewed_by from public.cash_alerts where id = v_alert) is not null then
    raise exception 'FALLA 6b: con finance.view solo en la principal revisó una alerta del negocio: %', v_r;
  end if;

  perform pg_temp.as_user(v_all);
  if public.review_cash_session(jsonb_build_object('session_id', v_shift, 'note', 'revisado por prueba'))->>'ok'
       is distinct from 'true'
     or public.review_cash_alert(jsonb_build_object('alert_id', v_alert, 'note', 'revisada por prueba'))->>'ok'
       is distinct from 'true' then
    raise exception 'FALLA 6c: con finance.view de todo el negocio debía revisar el turno y la alerta de B';
  end if;
  raise notice 'OK 6: revisar un turno o una alerta pide el permiso donde está la fila';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 7) El costo de ventas del día, por la sucursal del pedido.
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_main  uuid := (select id from public.branches where is_default limit 1);
  v_e2    uuid;
  v_b     uuid;
  v_c     uuid;
  v_item  uuid;
  v_om    uuid;
  v_ob    uuid;
  v_oc    uuid;
  v_t     jsonb;
  v_day   constant date := date '2020-01-15';
  v_at    constant timestamptz := timestamptz '2020-01-15 12:00-05';
begin
  update public.accounting_settings set inventory_method = 'perpetual';
  if not found then
    insert into public.accounting_settings (inventory_method) values ('perpetual');
  end if;
  insert into public.legal_entities (legal_name) values ('PRUEBA S1 Entidad 2') returning id into v_e2;
  v_b := pg_temp.mk_branch('PRUEBA S1 Sucursal B', null, false);
  v_c := pg_temp.mk_branch('PRUEBA S1 Sucursal C', v_e2, false);
  insert into public.inventory_items (name, unit) values ('PRUEBA S1 insumo', 'unidad') returning id into v_item;
  insert into public.orders (customer_name, order_type, payment_method, payment_status, status, subtotal, total, branch_id)
  values ('PRUEBA S1', 'para_llevar', 'efectivo', 'pendiente', 'nueva', 10, 10, v_main) returning id into v_om;
  insert into public.orders (customer_name, order_type, payment_method, payment_status, status, subtotal, total, branch_id)
  values ('PRUEBA S1', 'para_llevar', 'efectivo', 'pendiente', 'nueva', 10, 10, v_b) returning id into v_ob;
  insert into public.orders (customer_name, order_type, payment_method, payment_status, status, subtotal, total, branch_id)
  values ('PRUEBA S1', 'para_llevar', 'efectivo', 'pendiente', 'nueva', 10, 10, v_c) returning id into v_oc;
  -- La venta de la principal (2,00), la de B (3,00) con una cortesía (0,50),
  -- la de C en otra entidad (4,00) y un ajuste sin pedido (1,00).
  insert into public.inventory_movements (inventory_item_id, kind, quantity, unit_cost, total_cost,
                                          balance_after, avg_cost_after, order_id, at)
  values (v_item, 'venta', -2, 1, -2.00, 0, 1, v_om, v_at),
         (v_item, 'venta', -3, 1, -3.00, 0, 1, v_ob, v_at),
         (v_item, 'cortesia', -0.5, 1, -0.50, 0, 1, v_ob, v_at),
         (v_item, 'venta', -4, 1, -4.00, 0, 1, v_oc, v_at),
         (v_item, 'ajuste', -1, 1, -1.00, 0, 1, null, v_at);
  v_t := public.acct_inventory_day_target(v_day::text);
  if (v_t->>'branch')::uuid is distinct from v_main
     or (select sum((l->>'amt')::numeric) from jsonb_array_elements(v_t->'lines') l
          where l->>'key' = 'cost_of_sales_food' and (l->>'branch_id')::uuid = v_b) is distinct from 3.00
     or (select sum((l->>'amt')::numeric) from jsonb_array_elements(v_t->'lines') l
          where l->>'key' = 'service_losses' and (l->>'branch_id')::uuid = v_b) is distinct from 0.50
     or (select sum((l->>'amt')::numeric) from jsonb_array_elements(v_t->'lines') l
          where l->>'key' = 'cost_of_sales_food' and (l->>'branch_id')::uuid = v_main) is distinct from 7.00
     or exists (select 1 from jsonb_array_elements(v_t->'lines') l where (l->>'branch_id')::uuid = v_c)
     or (select sum((l->>'amt')::numeric) from jsonb_array_elements(v_t->'lines') l
          where l->>'key' = 'food_inventory' and (l->>'branch_id')::uuid = v_main) is distinct from -10.50
     or (select sum((l->>'amt')::numeric) from jsonb_array_elements(v_t->'lines') l) is distinct from 0
     or (v_t->'state'->>'cogs')::numeric is distinct from 10.00 or (v_t->'state'->>'loss')::numeric is distinct from 0.50 then
    raise exception 'FALLA 7: el costo de ventas debía ir a B (3,00 y 0,50) y lo demás a la principal (7,00), con el inventario en la principal: %', v_t;
  end if;
  raise notice 'OK 7: el costo de ventas del día va a la sucursal del pedido, dentro de la entidad del stock';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 8) Los feriados locales, con la sucursal de cada día.
-- ---------------------------------------------------------------------
begin;
-- calculate_payroll responde module_disabled con RRHH apagado, y una base
-- nueva lo trae apagado (la primera corrida completa del 4-nov, sobre db
-- reset, cayó en 8c por eso). Se enciende dentro de la transacción, como
-- las suites de la nómina; el rollback lo deja como estaba.
insert into public.module_switches (key, enabled) values ('module_rrhh', true)
on conflict (tenant_id, key) do update set enabled = true;
do $$
declare
  v_main uuid := (select id from public.branches where is_default limit 1);
  v_e1   uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_b    uuid;
  v_emp  uuid;
  v_h    record;
  v_run  uuid;
  v_admin uuid;
  v_r    jsonb;
  v_p    jsonb;
  v_w    jsonb;
begin
  update public.branches set labor_region = 'sierra', holiday_canton = 'quito' where id = v_main;
  if not public.is_non_working_day(date '2026-12-07', public.holiday_scope(v_main)) then
    raise exception 'PREPARACIÓN 8: la base no tiene la fundación de Quito (7-dic-2026) en los feriados locales';
  end if;
  insert into public.branches (legal_entity_id, name, status, labor_region)
  values (v_e1, 'PRUEBA S1 Sucursal B', 'active', 'sierra') returning id into v_b;
  insert into public.employees (branch_id, first_names, last_names, id_number, birth_date, hired_on)
  values (v_b, 'PRUEBA', 'S1', '1700000001', '1990-01-01', '2026-01-05') returning id into v_emp;
  -- Pasó de la matriz a B el 4-ene-2027: la historia guarda la matriz hasta el 3-ene.
  insert into public.employee_branch_history (employee_id, branch_id, legal_entity_id, labor_region, valid_until)
  values (v_emp, v_main, v_e1, 'sierra', '2027-01-03');
  insert into public.time_entries (employee_id, branch_id, clock_in, clock_out)
  values (v_emp, v_main, '2026-12-07 09:00-05', '2026-12-07 17:00-05');
  select * into v_h from public.employee_hours_detail(v_emp, '2026-12-01', '2026-12-31') where work_day = '2026-12-07';
  if v_h.ordinary is distinct from 0 or v_h.extraordinary is distinct from 480 then
    raise exception 'FALLA 8a: el 7-dic en la matriz debía ser descanso obligatorio (0 ordinarias y 480 extraordinarias): % / %',
      v_h.ordinary, v_h.extraordinary;
  end if;
  if (select string_agg(branch_id::text, ',') from public.payroll_month_branches(
        (select tenant_id from public.employees where id = v_emp), '2026-12-01', '2026-12-31')
       where branch_id in (v_main, v_b)) is distinct from v_main::text then
    raise exception 'FALLA 8b: en diciembre su sucursal era la matriz (la de su historia)';
  end if;
  -- 8c) La nómina de diciembre guarda la lista de feriados locales de Quito
  -- (la versión con que se calculó: si se aprueba otra, pide recalcular) y no
  -- avisa que B no tiene cantón: en diciembre nadie estuvo en B. La v2 miraba
  -- la sucursal de hoy (B): sin esa clave y con el aviso equivocado (F-297).
  insert into public.employee_payroll (employee_id, base_salary) values (v_emp, 600);
  insert into public.payroll_runs (period) values ('2026-12-01') returning id into v_run;
  v_admin := pg_temp.mk_admin();
  insert into public.confidentiality_agreements (user_id, version)
  values (v_admin, (select value #>> '{}' from public.app_settings where key = 'confidentiality_version'));
  perform pg_temp.as_user(v_admin);
  v_r := public.calculate_payroll(jsonb_build_object('run_id', v_run));
  perform pg_temp.as_user(null);
  select params, warnings into v_p, v_w from public.payroll_runs where id = v_run;
  if v_r->>'ok' is distinct from 'true'
     or not coalesce(v_p ? ('local_holidays@' || public.holiday_scope(v_main)), false)
     or exists (select 1 from jsonb_array_elements_text(coalesce(v_w, '[]'::jsonb)) w
                 where position('PRUEBA S1 Sucursal B' in w) > 0) then
    raise exception 'FALLA 8c: la nómina de diciembre debía guardar local_holidays@% y no avisar de B: % · claves: % · avisos: %',
      public.holiday_scope(v_main), v_r,
      (select string_agg(k, ',' order by k) from jsonb_object_keys(coalesce(v_p, '{}'::jsonb)) k where k like '%@%'), v_w;
  end if;
  raise notice 'OK 8: un feriado local se clasifica con la sucursal de ese día, en las horas y en la nómina';
end $$;
rollback;
