-- =====================================================================
-- El pedido guiado, partes A-2 y A-3 (6.1, docs/42) · pruebas como postgres (CI).
-- Cada bloque va en una transacción que se deshace.
--
-- 1) Mesas por sucursal: la mesa no pasa del número de la sucursal, y el
--    público elige el local solo entre los que reciben pedidos de la web.
-- 2) «Agrégale»: la porción es una línea hija con el precio de la carta y la
--    cantidad por la del plato; solo de las categorías marcadas, simple y
--    activa; cuenta para el tope de 50 líneas y de 99 unidades.
-- 3) Las alergias de cada plato: solo las 12 claves, con el permiso de salud,
--    guardadas en la línea y borradas cuando el pedido pierde el permiso.
-- 4) Los especiales para reservas: solo en una reserva desde el número de
--    personas del ajuste, salvo «También en la carta normal».
-- 5) get_guided_config y el ajuste «Reserva grande desde».
-- 6) El panel (A-3): save_branch guarda las mesas (1 a 200) y si el local
--    recibe pedidos de la web; la principal siempre los recibe.
-- 7) El plazo del permiso de salud (F-338, migración 20261029340000):
--    get_guided_config da contact_retention_days, el de Configuración →
--    Datos (90 sin ajuste), para que la casilla no diga una constante.
-- 8) Solo la versión vigente de la política (D81, F-339; migración
--    20261029345000): una que nunca se publicó (2999-12-31) responde
--    consent_outdated y no crea nada, en un pedido y en una reserva; una
--    anterior, como antes; la vigente entra y queda guardada. El perfil
--    (guard_profile) no corre como postgres (session_user): ese caso lo
--    prueba verify:schema §8 con un cliente de verdad.
-- 9) Sin cuenta bancaria no hay transferencia del público (D82, F-349;
--    migración 20261029345000): get_payment_options da transfer = false, y
--    create_order y create_reservation responden payment_not_allowed sin
--    escribir nada; el efectivo en la mesa sigue y el dueño registra una
--    transferencia como siempre; con la cuenta, transfer = true y la
--    transferencia entra con su plazo de captura.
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

-- Una sesión simulada (auth.uid() lee el «sub» de los claims). Null = el público.
create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    case when p_uid is null then ''
         else json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text end, true);
$$;
create or replace function pg_temp.mk_admin() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'guiado-admin-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- Sin límites de intentos dentro de la prueba (como ci:local) y sin sesión.
create or replace function pg_temp.reset() returns void language plpgsql as $$
begin
  insert into public.app_settings (key, value)
  values ('rate_limits_disabled_until', to_jsonb((now() + interval '1 hour')::text))
  on conflict (key) do update set value = excluded.value;
  perform pg_temp.open_all_day();
  perform pg_temp.as_user(null);
end $$;
-- Un pedido del público en la mesa, en efectivo, con la política vigente.
create or replace function pg_temp.web_order(p_extra jsonb, p_items jsonb) returns jsonb language sql as $$
  select public.create_order(
    jsonb_build_object(
      'customer_name', 'CI 6.1', 'customer_phone', '0990000061', 'order_type', 'restaurante',
      'payment_method', 'efectivo', 'table_number', 4, 'billing_type', 'consumidor_final',
      'consent_version', (select value #>> '{}' from public.app_settings where key = 'privacy_version')
    ) || coalesce(p_extra, '{}'::jsonb),
    p_items);
$$;
create or replace function pg_temp.item(p_name text) returns uuid language sql as $$
  select id from public.menu_items where name = p_name and is_active limit 1;
$$;

-- ---------------------------------------------------------------------
-- 1) Mesas por sucursal y el local que elige el público
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_item   uuid := pg_temp.item('Limonada');
  v_main   uuid := (select id from public.branches where is_default limit 1);
  v_other  uuid;
  v_admin  uuid := pg_temp.mk_admin();
  r        jsonb;
begin
  perform pg_temp.reset();
  if (select table_count from public.branches where id = v_main) <> 9
     or not (select web_orders from public.branches where id = v_main) then
    raise exception 'FALLA §1a: la sucursal principal nace con 9 mesas y recibe pedidos de la web';
  end if;
  r := pg_temp.web_order(jsonb_build_object('table_number', 10), jsonb_build_array(jsonb_build_object('menu_item_id', v_item)));
  if r->>'error' <> 'invalid_input' or r->>'message' not like '%del 1 al 9%' then
    raise exception 'FALLA §1b: con 9 mesas, la mesa 10 no existe: %', r;
  end if;
  update public.branches set table_count = 12 where id = v_main;
  r := pg_temp.web_order(jsonb_build_object('table_number', 12), jsonb_build_array(jsonb_build_object('menu_item_id', v_item)));
  if (r->>'ok')::boolean is not true
     or (select table_number from public.orders where id = (r->>'order_id')::uuid) <> 12 then
    raise exception 'FALLA §1c: con 12 mesas, la 12 sí: %', r;
  end if;

  insert into public.branches (tenant_id, legal_entity_id, name, status, is_default)
  select tenant_id, legal_entity_id, 'CI 6.1 Norte', 'active', false
    from public.branches where id = v_main
  returning id into v_other;
  -- D117 (docs/09): cada sucursal lleva su propio stock y una nueva empieza
  -- en 0; lo que prueba este bloque es la elección del local, así que la
  -- sucursal nueva recibe lo que pide la Limonada.
  perform public.inventory_apply(rl.inventory_item_id, 'ajuste', 10, null, null, null,
                                 'CI D117: stock de la sucursal nueva', now(), v_other)
     from (select distinct x.inventory_item_id from public.recipe_lines_for(v_item, null, false) x) rl;
  r := pg_temp.web_order(jsonb_build_object('branch_id', v_other), jsonb_build_array(jsonb_build_object('menu_item_id', v_item)));
  if r->>'error' <> 'invalid_input' then
    raise exception 'FALLA §1d: el público no elige un local que no recibe pedidos de la web: %', r;
  end if;
  update public.branches set web_orders = true where id = v_other;
  r := pg_temp.web_order(jsonb_build_object('branch_id', v_other), jsonb_build_array(jsonb_build_object('menu_item_id', v_item)));
  if (r->>'ok')::boolean is not true
     or (select branch_id from public.orders where id = (r->>'order_id')::uuid) <> v_other then
    raise exception 'FALLA §1e: con web_orders, el público elige ese local: %', r;
  end if;
  update public.branches set web_orders = false where id = v_other;
  perform pg_temp.as_user(v_admin);
  r := public.create_order(
    jsonb_build_object('customer_name', 'CI 6.1', 'order_type', 'para_llevar', 'payment_method', 'efectivo', 'branch_id', v_other),
    jsonb_build_array(jsonb_build_object('menu_item_id', v_item)));
  if (r->>'ok')::boolean is not true then
    raise exception 'FALLA §1f: el dueño registra en cualquier sucursal abierta: %', r;
  end if;
  raise notice 'OK §1: las mesas salen de la sucursal y el público elige solo locales con web_orders';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) «Agrégale»: la porción va como línea hija de su plato
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_dish    uuid := pg_temp.item('Oveja Negra');
  v_avocado uuid := pg_temp.item('Aguacate');
  v_drink   uuid := pg_temp.item('Limonada');
  v_varied  uuid;
  r         jsonb;
  v_parent  record;
  v_child   record;
begin
  perform pg_temp.reset();
  r := pg_temp.web_order(null, jsonb_build_array(jsonb_build_object(
         'menu_item_id', v_dish, 'variant_label', 'Normal', 'quantity', 2, 'unit_price', 0.01,
         'addons', jsonb_build_array(jsonb_build_object('menu_item_id', v_avocado, 'quantity', 1, 'unit_price', 0)))));
  if (r->>'ok')::boolean is not true or (r->>'items')::int <> 2 then
    raise exception 'FALLA §2a: el plato con aguacate entra con dos líneas: %', r;
  end if;
  select * into v_parent from public.order_items
   where order_id = (r->>'order_id')::uuid and parent_item_id is null;
  select * into v_child from public.order_items
   where order_id = (r->>'order_id')::uuid and parent_item_id is not null;
  if v_child.parent_item_id <> v_parent.id or v_child.quantity <> 2 or v_child.unit_price <> 1.00
     or v_child.name <> 'Aguacate' or (r->>'total')::numeric <> 13.00 then
    raise exception 'FALLA §2b: la hija va con su plato, por cada unidad y al precio de la carta (13 = 2 × 5,50 + 2 × 1): % / %', to_jsonb(v_child), r;
  end if;

  r := pg_temp.web_order(null, jsonb_build_array(jsonb_build_object('menu_item_id', v_dish, 'variant_label', 'Normal',
         'addons', jsonb_build_array(jsonb_build_object('menu_item_id', v_drink)))));
  if r->>'error' <> 'invalid_items' then
    raise exception 'FALLA §2c: una bebida no es de «Agrégale»: %', r;
  end if;
  insert into public.menu_items (name, category, price, variants, is_active, sort_order)
  values ('CI porción con tamaños', 'porciones', null,
          '[{"key":"chica","label":"Chica","price":1},{"key":"grande","label":"Grande","price":2}]'::jsonb, true, 999)
  returning id into v_varied;
  r := pg_temp.web_order(null, jsonb_build_array(jsonb_build_object('menu_item_id', v_dish, 'variant_label', 'Normal',
         'addons', jsonb_build_array(jsonb_build_object('menu_item_id', v_varied)))));
  if r->>'error' <> 'invalid_items' then
    raise exception 'FALLA §2d: una porción con tamaños no se agrega (no sabría el precio): %', r;
  end if;
  r := pg_temp.web_order(null, jsonb_build_array(jsonb_build_object('menu_item_id', v_dish, 'variant_label', 'Normal',
         'addons', jsonb_build_array(jsonb_build_object('menu_item_id', v_avocado, 'quantity', 11)))));
  if r->>'error' <> 'invalid_items' then
    raise exception 'FALLA §2e: más de 10 por unidad no: %', r;
  end if;
  r := pg_temp.web_order(null, jsonb_build_array(jsonb_build_object('menu_item_id', v_dish, 'variant_label', 'Normal', 'quantity', 20,
         'addons', jsonb_build_array(jsonb_build_object('menu_item_id', v_avocado, 'quantity', 5)))));
  if r->>'error' <> 'invalid_quantity' then
    raise exception 'FALLA §2f: 20 platos × 5 aguacates pasa de 99: %', r;
  end if;
  r := pg_temp.web_order(null, (
    select jsonb_agg(jsonb_build_object('menu_item_id', v_dish, 'variant_label', 'Normal', 'notes', 'n' || g,
             'addons', jsonb_build_array(jsonb_build_object('menu_item_id', v_avocado))))
      from generate_series(1, 26) g));
  if r->>'error' <> 'too_many_items' then
    raise exception 'FALLA §2g: 26 platos con su porción son 52 líneas: %', r;
  end if;
  raise notice 'OK §2: «Agrégale» crea la línea hija con el precio de la carta, solo de sus categorías y dentro de los topes';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) Las alergias de cada plato: dato de salud
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_dish uuid := pg_temp.item('Oveja Negra');
  r      jsonb;
  v_line public.allergen[];
begin
  perform pg_temp.reset();
  r := pg_temp.web_order(null, jsonb_build_array(jsonb_build_object('menu_item_id', v_dish, 'variant_label', 'Normal',
         'allergens', jsonb_build_array('huevo'))));
  if r->>'error' <> 'missing_consent' then
    raise exception 'FALLA §3a: sin el permiso de salud no se guardan: %', r;
  end if;
  r := pg_temp.web_order(jsonb_build_object('health_consent', true), jsonb_build_array(jsonb_build_object(
         'menu_item_id', v_dish, 'variant_label', 'Normal', 'allergens', jsonb_build_array('huevo', 'veneno'))));
  if r->>'error' <> 'invalid_input' then
    raise exception 'FALLA §3b: una clave que no es de las 12 no pasa: %', r;
  end if;
  r := pg_temp.web_order(jsonb_build_object('health_consent', true), jsonb_build_array(jsonb_build_object(
         'menu_item_id', v_dish, 'variant_label', 'Normal', 'allergens', jsonb_build_array('huevo', 'lacteos'))));
  select allergens into v_line from public.order_items where order_id = (r->>'order_id')::uuid;
  if (r->>'ok')::boolean is not true or v_line <> array['huevo', 'lacteos']::public.allergen[]
     or (select health_consent_at from public.orders where id = (r->>'order_id')::uuid) is null then
    raise exception 'FALLA §3c: con el permiso se guardan en la línea y queda la hora del permiso: % / %', r, v_line;
  end if;
  update public.orders set health_consent_at = null where id = (r->>'order_id')::uuid;
  if (select allergens from public.order_items where order_id = (r->>'order_id')::uuid) <> '{}' then
    raise exception 'FALLA §3d: sin permiso de salud, la línea pierde sus alergias';
  end if;
  raise notice 'OK §3: las alergias por plato piden permiso, solo valen las 12 y se borran con el permiso';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) Los especiales para reservas
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin   uuid := pg_temp.mk_admin();
  v_special uuid;
  r         jsonb;
  v_resv    jsonb;
begin
  perform pg_temp.reset();
  insert into public.menu_items (name, category, price, is_active, sort_order)
  values ('CI Parrillada de grupo', 'especiales_reserva', 4.5, true, 999) returning id into v_special;
  r := pg_temp.web_order(null, jsonb_build_array(jsonb_build_object('menu_item_id', v_special)));
  if r->>'error' <> 'item_not_available' or r->>'message' not like '%20 personas%' then
    raise exception 'FALLA §4a: en la mesa no se vende un especial de reservas: %', r;
  end if;
  perform pg_temp.as_user(v_admin);
  v_resv := jsonb_build_object('customer_name', 'CI 6.1', 'order_type', 'reserva', 'payment_method', 'transferencia',
              'reservation_at', (now() + interval '3 days')::text);
  r := public.create_order(v_resv || jsonb_build_object('people_count', 12),
         jsonb_build_array(jsonb_build_object('menu_item_id', v_special)));
  if r->>'error' <> 'item_not_available' then
    raise exception 'FALLA §4b: una reserva de 12 no ve los especiales (también para el personal): %', r;
  end if;
  r := public.create_order(v_resv || jsonb_build_object('people_count', 20),
         jsonb_build_array(jsonb_build_object('menu_item_id', v_special, 'quantity', 3)));
  if (r->>'ok')::boolean is not true then
    raise exception 'FALLA §4c: una reserva de 20 sí, sin mínimo de cantidad: %', r;
  end if;
  update public.app_settings set value = '25'::jsonb where key = 'reservation_specials_min_people';
  r := public.create_order(v_resv || jsonb_build_object('people_count', 20),
         jsonb_build_array(jsonb_build_object('menu_item_id', v_special)));
  if r->>'error' <> 'item_not_available' or r->>'message' not like '%25 personas%' then
    raise exception 'FALLA §4d: el número sale del ajuste: %', r;
  end if;
  update public.menu_items set also_regular = true where id = v_special;
  perform pg_temp.as_user(null);
  r := pg_temp.web_order(null, jsonb_build_array(jsonb_build_object('menu_item_id', v_special)));
  if (r->>'ok')::boolean is not true then
    raise exception 'FALLA §4e: con «También en la carta normal» se vende en la mesa: %', r;
  end if;
  raise notice 'OK §4: los especiales solo en reservas grandes (el número del ajuste), salvo also_regular';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 5) La configuración para la web y el ajuste
-- ---------------------------------------------------------------------
begin;
do $$
declare
  c jsonb;
begin
  perform pg_temp.as_user(null);
  c := public.get_guided_config();
  if (c->>'ok')::boolean is not true
     or jsonb_array_length(c->'branches') <> 1
     or (c->'branches'->0->>'table_count')::int <> 9
     or (c->>'specials_min_people')::int <> 20 then
    raise exception 'FALLA §5a: la configuración pública: %', c;
  end if;
  -- La web lee las marcas de cada categoría junto con la carta.
  if not has_column_privilege('anon', 'public.menu_categories', 'is_addon', 'SELECT')
     or not has_column_privilege('anon', 'public.menu_categories', 'reservation_only', 'SELECT')
     or (select count(*) from public.menu_categories where is_addon) <> 2
     or (select count(*) from public.menu_categories where reservation_only) <> 1 then
    raise exception 'FALLA §5a: el público no lee las marcas de las categorías';
  end if;
  if public.validate_app_setting('reservation_specials_min_people', '1'::jsonb) is null
     or public.validate_app_setting('reservation_specials_min_people', '20'::jsonb) is not null then
    raise exception 'FALLA §5b: «Reserva grande desde» va de 2 a 50';
  end if;
  if not has_function_privilege('anon', 'public.get_guided_config()', 'EXECUTE')
     or has_function_privilege('anon', 'public.orders_clear_line_allergens()', 'EXECUTE')
     or has_function_privilege('authenticated', 'public.orders_clear_line_allergens()', 'EXECUTE') then
    raise exception 'FALLA §5c: la web lee la configuración; el disparador no se llama por la API';
  end if;
  raise notice 'OK §5: get_guided_config da lo público y el ajuste se valida';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 6) El panel (A-3): save_branch guarda las mesas y la web de cada local
-- ---------------------------------------------------------------------
begin;
-- D116 (4-nov): con Facturación encendida, dar la web a una sucursal pide
-- además el punto de emisión de su caja «Web» (verificar-sucursales-separadas.sql
-- §3). Este bloque prueba las mesas y la web: Facturación, apagada como en una
-- base nueva (como verificar-cajas-y-arbol.sql §5).
update public.module_switches set enabled = false where key = 'module_facturacion';
do $$
declare
  v_main   uuid := (select id from public.branches where is_default limit 1);
  v_other  uuid;
  v_admin  uuid := pg_temp.mk_admin();
  v_name   text := (select name from public.branches where is_default limit 1);
  r        jsonb;
begin
  perform pg_temp.as_user(v_admin);
  r := public.save_branch(jsonb_build_object('id', v_main, 'name', v_name, 'table_count', 14));
  if (r->>'ok')::boolean is not true or (select table_count from public.branches where id = v_main) <> 14 then
    raise exception 'FALLA §6a: el dueño cambia las mesas del local: %', r;
  end if;
  r := public.save_branch(jsonb_build_object('id', v_main, 'name', v_name));
  if (select table_count from public.branches where id = v_main) <> 14 then
    raise exception 'FALLA §6b: sin table_count, las mesas no cambian';
  end if;
  r := public.save_branch(jsonb_build_object('id', v_main, 'name', v_name, 'table_count', 201));
  if r->>'error' <> 'invalid_input' then
    raise exception 'FALLA §6c: más de 200 mesas no: %', r;
  end if;
  r := public.save_branch(jsonb_build_object('id', v_main, 'name', v_name, 'table_count', 'muchas'));
  if r->>'error' <> 'invalid_input' then
    raise exception 'FALLA §6c: las mesas son un número: %', r;
  end if;
  r := public.save_branch(jsonb_build_object('id', v_main, 'name', v_name, 'web_orders', 'si'));
  if r->>'error' <> 'invalid_input' then
    raise exception 'FALLA §6d: «Recibe pedidos de la web» es sí o no: %', r;
  end if;
  r := public.save_branch(jsonb_build_object('id', v_main, 'name', v_name, 'web_orders', false));
  if r->>'error' <> 'invalid_state' or not (select web_orders from public.branches where id = v_main) then
    raise exception 'FALLA §6e: la principal siempre recibe los pedidos de la web: %', r;
  end if;

  insert into public.branches (tenant_id, legal_entity_id, name, status, is_default)
  select tenant_id, legal_entity_id, 'CI 6.1 Sur', 'active', false
    from public.branches where id = v_main
  returning id into v_other;
  r := public.save_branch(jsonb_build_object('id', v_other, 'name', 'CI 6.1 Sur', 'web_orders', true, 'table_count', 5));
  if (r->>'ok')::boolean is not true
     or not (select web_orders and table_count = 5 from public.branches where id = v_other) then
    raise exception 'FALLA §6f: otro local se abre a la web con sus mesas: %', r;
  end if;
  if not exists (select 1 from public.audit_log
                  where target_id = v_other::text and detail->>'table_count' = '5'
                    and detail->>'web_orders' = 'true') then
    raise exception 'FALLA §6g: la bitácora anota las mesas y la web';
  end if;

  perform pg_temp.as_user(null);
  r := public.save_branch(jsonb_build_object('id', v_main, 'name', v_name, 'table_count', 3));
  if r->>'error' <> 'forbidden' then
    raise exception 'FALLA §6h: el público no cambia las mesas: %', r;
  end if;
  raise notice 'OK §6: save_branch guarda las mesas y la web, y la principal siempre la recibe';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 7) El plazo del permiso de salud sale de la base (F-338)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  c        jsonb;
  v_stored int := coalesce((select public.try_int(value #>> '{}') from public.app_settings
                             where key = 'contact_retention_days'), 90);
begin
  perform pg_temp.as_user(null);
  c := public.get_guided_config();
  if (c->>'contact_retention_days')::int is distinct from v_stored then
    raise exception 'FALLA §7a: el plazo es el de Configuración → Datos (%): %', v_stored, c;
  end if;
  insert into public.app_settings (key, value) values ('contact_retention_days', '120'::jsonb)
  on conflict (key) do update set value = excluded.value;
  c := public.get_guided_config();
  if (c->>'contact_retention_days')::int is distinct from 120 then
    raise exception 'FALLA §7b: con 120 días la web dice 120: %', c;
  end if;
  delete from public.app_settings where key = 'contact_retention_days';
  c := public.get_guided_config();
  if (c->>'contact_retention_days')::int is distinct from 90 then
    raise exception 'FALLA §7c: sin el ajuste, 90 (como get_public_business_profile): %', c;
  end if;
  raise notice 'OK §7: el permiso de salud de la web dice el plazo de Configuración → Datos (90 sin ajuste)';
end $$;
rollback;

-- Una reserva de la web sin captura (6.4) con una cuenta y un plato.
create or replace function pg_temp.web_reservation(p_extra jsonb) returns jsonb language sql as $$
  select public.create_reservation(
    jsonb_build_object(
      'client_ref', gen_random_uuid(),
      'customer_name', 'CI 6.1 Reserva', 'customer_phone', '0990000062',
      'reservation_at', now() + interval '3 days', 'people_count', 4,
      'advance_plan', 'total', 'payment_method', 'transferencia',
      'consent_version', (select value #>> '{}' from public.app_settings where key = 'privacy_version')
    ) || coalesce(p_extra, '{}'::jsonb),
    jsonb_build_array(jsonb_build_object('name', 'Ana', 'items',
      jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.item('Limonada'), 'quantity', 1)))));
$$;
-- La cuenta para transferir (D82): sin ella, la web no ofrece transferencia.
create or replace function pg_temp.bank_account() returns void language sql as $$
  insert into public.payment_settings (id, bank, account_type, account_number, holder_name)
  values (1, 'PRUEBA Banco 6.1', 'Ahorros', '0000006100', 'PRUEBA Titular 6.1')
  on conflict (id) do nothing;
$$;

-- ---------------------------------------------------------------------
-- 8) Solo la versión vigente de la política (D81, F-339)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_items  jsonb := jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.item('Limonada')));
  v_policy text := (select value #>> '{}' from public.app_settings where key = 'privacy_version');
  v_orders bigint := (select count(*) from public.orders);
  v_res    bigint := (select count(*) from public.reservations);
  r        jsonb;
begin
  perform pg_temp.reset();
  -- La reserva debe llegar a create_order: con la cuenta para el anticipo (D82).
  perform pg_temp.bank_account();
  r := pg_temp.web_order(jsonb_build_object('consent_version', '2999-12-31'), v_items);
  if r->>'error' is distinct from 'consent_outdated' or r->>'message' not like '%no es la vigente%'
     or (select count(*) from public.orders) <> v_orders then
    raise exception 'FALLA §8a: una versión que no se publicó responde consent_outdated y no crea el pedido: %', r;
  end if;
  r := pg_temp.web_reservation(jsonb_build_object('consent_version', '2999-12-31'));
  if r->>'error' is distinct from 'consent_outdated'
     or (select count(*) from public.reservations) <> v_res
     or (select count(*) from public.orders) <> v_orders then
    raise exception 'FALLA §8b: la reserva tampoco la acepta (pasa por create_order) y no crea nada: %', r;
  end if;
  r := pg_temp.web_order(jsonb_build_object('consent_version', '2020-01-01'), v_items);
  if r->>'error' is distinct from 'consent_outdated' or r->>'message' not like '%cambió%' then
    raise exception 'FALLA §8c: una versión anterior sigue sin valer, con su mensaje: %', r;
  end if;
  r := pg_temp.web_order(null, v_items);
  if (r->>'ok')::boolean is not true
     or (select consent_version from public.orders where id = (r->>'order_id')::uuid) is distinct from v_policy then
    raise exception 'FALLA §8d: la vigente entra y queda guardada tal cual: %', r;
  end if;
  raise notice 'OK §8: el público acepta solo la versión vigente de la política, en pedidos y reservas';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 9) Sin cuenta bancaria no hay transferencia del público (D82, F-349)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_items  jsonb := jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.item('Limonada')));
  v_pickup jsonb := jsonb_build_object('order_type', 'para_llevar', 'payment_method', 'transferencia',
                                       'table_number', null);
  v_admin  uuid := pg_temp.mk_admin();
  v_orders bigint;
  v_res    bigint;
  r        jsonb;
begin
  perform pg_temp.reset();
  delete from public.payment_settings;
  if public.get_payment_options()->>'transfer' is distinct from 'false' then
    raise exception 'FALLA §9a: sin cuenta, get_payment_options da transfer = false: %', public.get_payment_options();
  end if;
  v_orders := (select count(*) from public.orders);
  v_res := (select count(*) from public.reservations);
  r := pg_temp.web_order(v_pickup, v_items);
  if r->>'error' is distinct from 'payment_not_allowed'
     or r->>'message' not like 'Por ahora no recibimos transferencias por la web%' then
    raise exception 'FALLA §9b: sin cuenta, la transferencia del público responde payment_not_allowed: %', r;
  end if;
  r := pg_temp.web_order(jsonb_build_object('order_type', 'reserva', 'payment_method', 'transferencia',
         'table_number', null, 'people_count', 4, 'reservation_at', now() + interval '3 days'), v_items);
  if r->>'error' is distinct from 'payment_not_allowed' or r->>'message' not like '%falta la cuenta para el anticipo%' then
    raise exception 'FALLA §9c: una reserva por create_order dice que falta la cuenta del anticipo: %', r;
  end if;
  r := pg_temp.web_reservation(null);
  if r->>'error' is distinct from 'payment_not_allowed' or r->>'message' not like '%falta la cuenta para el anticipo%' then
    raise exception 'FALLA §9d: sin cuenta, create_reservation del público responde payment_not_allowed: %', r;
  end if;
  if (select count(*) from public.orders) <> v_orders or (select count(*) from public.reservations) <> v_res then
    raise exception 'FALLA §9e: los rechazos no escriben ni pedidos ni reservas';
  end if;
  r := pg_temp.web_order(null, v_items);
  if (r->>'ok')::boolean is not true then
    raise exception 'FALLA §9f: el efectivo en la mesa sigue sin cuenta: %', r;
  end if;
  perform pg_temp.as_user(v_admin);
  r := public.create_order(
    jsonb_build_object('customer_name', 'CI 6.1', 'order_type', 'para_llevar', 'payment_method', 'transferencia'),
    v_items);
  if (r->>'ok')::boolean is not true then
    raise exception 'FALLA §9g: el dueño registra una transferencia aunque no haya cuenta, como siempre: %', r;
  end if;
  perform pg_temp.as_user(null);
  perform pg_temp.bank_account();
  if public.get_payment_options()->>'transfer' is distinct from 'true' then
    raise exception 'FALLA §9h: con la cuenta guardada, transfer = true';
  end if;
  r := pg_temp.web_order(v_pickup, v_items);
  if (r->>'ok')::boolean is not true or not (r ? 'receipt_deadline_at') then
    raise exception 'FALLA §9i: con la cuenta, la transferencia del público entra con su plazo de captura: %', r;
  end if;
  raise notice 'OK §9: sin cuenta no hay transferencia del público (pedido ni reserva) y nada se escribe; con la cuenta, sí';
end $$;
rollback;
