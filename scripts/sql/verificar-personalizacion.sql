-- =====================================================================
-- Personalización por ingredientes · pruebas como postgres (CI, docs/14 y
-- docs/03). Cada bloque va en una transacción que se deshace.
--
-- Una hamburguesa de 8,00 con receta (carne 0,15 kg, lechuga 0,05, queso 1)
-- y tres ingredientes: Lechuga (incluida, se quita, consume 0,05), Huevo
-- (se agrega por 1,00, consume 1) y Queso (incluido, extra por 0,75 hasta 2,
-- consume 1).
--
-- 1) Con el módulo apagado nada se personaliza; encendido, el precio se
--    recalcula en el servidor (lo que manda el cliente se ignora), el pedido
--    guarda sus cambios con nombre y precio congelados y el stock sale por
--    componente (quitar lechuga no la descuenta; agregar huevo sí).
-- 2) Un cambio inválido se rechaza (quitar lo que no se puede, agregar lo
--    incluido, más extras de los permitidos, un ingrediente de otro plato,
--    más de 10 cambios, repetidos).
-- 3) La descripción de la línea de la factura lleva los cambios; el editor
--    reemplaza la lista y rechaza lo inválido; sin menu.manage no se edita.
-- 4) Los alérgenos del plato se guardan de una vez (F-54): sin repetidos,
--    con el antes y el después en la bitácora; lo inválido no borra nada;
--    la tabla solo se escribe con la función.
-- 5) Los cambios sin costo (D127): dentro de un grupo, cada quitar deja
--    gratis un agregar o extra del mismo grupo, el más caro primero (sin
--    tocino y con un queso extra, el precio base; dos extras, se cobra uno;
--    otro grupo se cobra; quitar el pan se puede y no regala nada).
-- 6) El stock se suma por línea (F-488): un ingrediente quitado que pesa más
--    que la receta no le resta a otra línea del pedido. Sin el arreglo de la
--    migración 20261105110000, §6a falla (el pedido no descontaba nada).
-- 7) D129: la piña y el ajo se guardan en el plato y una línea admite los
--    14 alérgenos del tipo (el tope era 12, fijo).
-- 8) F-490: un cambio repetido se rechaza aunque el id venga en mayúsculas
--    (quitar dos veces, pasar max_extra, quitar y pedir extra). Sin la
--    migración 20261105150000, §8a deja dos quesos extra gratis (8,00).
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
$$;
create or replace function pg_temp.mk_admin()
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'h28-admin-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
create or replace function pg_temp.mk_member(p_system_key text)
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'h28-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (tenant_id, user_id, full_name, cedula, email, status, must_change_password)
  values (public.current_tenant_id(), v_id, 'CI personalización', '99' || lpad((floor(random() * 100000000))::text, 8, '0'),
          'h28-' || v_id || '@ci.test', 'active', false);
  insert into public.staff_roles (user_id, role_id)
  values (v_id, (select id from public.roles where system_key = p_system_key limit 1));
  return v_id;
end $$;
-- Un insumo con stock.
create or replace function pg_temp.item(p_name text, p_unit text, p_qty numeric)
returns uuid language plpgsql as $$
declare v_id uuid;
begin
  insert into public.inventory_items (name, unit, quantity, category) values (p_name, p_unit, p_qty, 'ci')
  returning id into v_id;
  return v_id;
end $$;
-- El escenario: {dish, lettuce, egg, cheese, meat, c_lettuce, c_egg, c_cheese}.
create or replace function pg_temp.seed()
returns jsonb language plpgsql as $$
declare
  v_dish uuid; v_meat uuid; v_lettuce uuid; v_egg uuid; v_cheese uuid; v_r jsonb;
begin
  v_meat := pg_temp.item('CI-H28 carne', 'kg', 10);
  v_lettuce := pg_temp.item('CI-H28 lechuga', 'kg', 5);
  v_egg := pg_temp.item('CI-H28 huevo', 'unidad', 30);
  v_cheese := pg_temp.item('CI-H28 queso', 'unidad', 40);
  insert into public.menu_items (name, category, price, is_active, sort_order)
  values ('CI-H28 burger', (select key from public.menu_categories order by key limit 1), 8.00, true, 998)
  returning id into v_dish;
  insert into public.recipes (menu_item_id, inventory_item_id, quantity_needed) values
    (v_dish, v_meat, 0.15), (v_dish, v_lettuce, 0.05), (v_dish, v_cheese, 1);
  v_r := public.save_menu_item_components(jsonb_build_object('menu_item_id', v_dish, 'components', jsonb_build_array(
    jsonb_build_object('name', 'Lechuga', 'default_included', true, 'removable', true, 'addable', false,
                       'extra_price', 0, 'inventory_item_id', v_lettuce, 'quantity_needed', 0.05, 'sort_order', 1,
                       'allergens', jsonb_build_array()),
    jsonb_build_object('name', 'Huevo', 'default_included', false, 'removable', false, 'addable', true,
                       'extra_price', 1.00, 'inventory_item_id', v_egg, 'quantity_needed', 1, 'sort_order', 2,
                       'allergens', jsonb_build_array('huevo')),
    jsonb_build_object('name', 'Queso', 'default_included', true, 'removable', true, 'addable', false,
                       'extra_price', 0.75, 'max_extra', 2, 'inventory_item_id', v_cheese, 'quantity_needed', 1,
                       'sort_order', 3, 'allergens', jsonb_build_array('lacteos')))));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'save_menu_item_components: %', v_r;
  end if;
  return jsonb_build_object('dish', v_dish, 'meat', v_meat, 'lettuce', v_lettuce, 'egg', v_egg, 'cheese', v_cheese,
    'c_lettuce', (select id from public.menu_item_components where menu_item_id = v_dish and name = 'Lechuga'),
    'c_egg', (select id from public.menu_item_components where menu_item_id = v_dish and name = 'Huevo'),
    'c_cheese', (select id from public.menu_item_components where menu_item_id = v_dish and name = 'Queso'));
end $$;
create or replace function pg_temp.qty(p_item uuid) returns numeric language sql as $$
  select quantity from public.inventory_items where id = p_item;
$$;
-- Un pedido del dueño con esa línea (para llevar, efectivo).
create or replace function pg_temp.order_with(p_dish uuid, p_qty int, p_mods jsonb)
returns jsonb language sql as $$
  select public.create_order(
    jsonb_build_object('customer_name', 'CI H28', 'order_type', 'para_llevar', 'payment_method', 'efectivo'),
    jsonb_build_array(jsonb_build_object('menu_item_id', p_dish, 'quantity', p_qty, 'unit_price', 1, 'modifiers', p_mods)));
$$;

-- ---------------------------------------------------------------------
-- 1) El módulo, el precio del servidor, lo guardado y el stock por componente
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  s       jsonb;
  v_r     jsonb;
  v_oid   uuid;
  v_label text;
  v_mods  jsonb;
begin
  perform pg_temp.as_user(v_admin);
  s := pg_temp.seed();
  v_mods := jsonb_build_array(
    jsonb_build_object('component_id', s->>'c_lettuce', 'action', 'remove'),
    jsonb_build_object('component_id', s->>'c_egg', 'action', 'add'),
    jsonb_build_object('component_id', s->>'c_cheese', 'action', 'extra'));
  update public.module_switches set enabled = false where key = 'module_personalizacion';
  v_r := pg_temp.order_with((s->>'dish')::uuid, 1, v_mods);
  if v_r->>'error' is distinct from 'invalid_modifier' then
    raise exception 'con el módulo apagado debió rechazarse: %', v_r;
  end if;
  update public.module_switches set enabled = true where key = 'module_personalizacion';
  -- Sin cambios el precio es el del plato.
  v_r := pg_temp.order_with((s->>'dish')::uuid, 1, '[]'::jsonb);
  if v_r->>'ok' is distinct from 'true' or (v_r->>'total')::numeric <> 8.00 then
    raise exception 'sin cambios: %', v_r;
  end if;
  if pg_temp.qty((s->>'meat')::uuid) <> 9.85 or pg_temp.qty((s->>'lettuce')::uuid) <> 4.95
     or pg_temp.qty((s->>'cheese')::uuid) <> 39 then
    raise exception 'la receta sola: carne % lechuga % queso %', pg_temp.qty((s->>'meat')::uuid),
      pg_temp.qty((s->>'lettuce')::uuid), pg_temp.qty((s->>'cheese')::uuid);
  end if;
  -- Dos sin lechuga, con huevo y queso extra: 8 + 1 + 0,75 = 9,75 cada una.
  v_r := pg_temp.order_with((s->>'dish')::uuid, 2, v_mods);
  if v_r->>'ok' is distinct from 'true' or (v_r->>'total')::numeric <> 19.50 then
    raise exception 'con cambios: %', v_r;
  end if;
  v_oid := (v_r->>'order_id')::uuid;
  select modifiers_label into v_label from public.order_items where order_id = v_oid;
  if v_label <> 'sin Lechuga · + Huevo · extra Queso'
     or (select unit_price from public.order_items where order_id = v_oid) <> 9.75 then
    raise exception 'la línea: % %', v_label, (select unit_price from public.order_items where order_id = v_oid);
  end if;
  if (select count(*) from public.order_item_modifiers m join public.order_items oi on oi.id = m.order_item_id
       where oi.order_id = v_oid) <> 3
     or (select price_delta from public.order_item_modifiers m join public.order_items oi on oi.id = m.order_item_id
          where oi.order_id = v_oid and m.action = 'add') <> 1.00
     or (select quantity_delta from public.order_item_modifiers m join public.order_items oi on oi.id = m.order_item_id
          where oi.order_id = v_oid and m.action = 'remove') <> -0.05 then
    raise exception 'los modificadores guardados no cuadran';
  end if;
  -- El stock: carne 0,30 más; la lechuga no baja (quitada); huevo 2; queso 2 de receta + 2 extra.
  if pg_temp.qty((s->>'meat')::uuid) <> 9.55 or pg_temp.qty((s->>'lettuce')::uuid) <> 4.95
     or pg_temp.qty((s->>'egg')::uuid) <> 28 or pg_temp.qty((s->>'cheese')::uuid) <> 35 then
    raise exception 'stock por componente: carne % lechuga % huevo % queso %', pg_temp.qty((s->>'meat')::uuid),
      pg_temp.qty((s->>'lettuce')::uuid), pg_temp.qty((s->>'egg')::uuid), pg_temp.qty((s->>'cheese')::uuid);
  end if;
  if (select stock_consumed->>(s->>'egg') from public.orders where id = v_oid)::numeric <> 2
     or (select stock_consumed ? (s->>'lettuce') from public.orders where id = v_oid) then
    raise exception 'el snapshot stock_consumed debió llevar el huevo y no la lechuga';
  end if;
  -- Cancelar devuelve lo mismo que salió.
  update public.orders set status = 'cancelada' where id = v_oid;
  if pg_temp.qty((s->>'egg')::uuid) <> 30 or pg_temp.qty((s->>'cheese')::uuid) <> 39 then
    raise exception 'cancelar debió devolver huevo y queso';
  end if;
  raise notice '✓ 1) módulo, precio del servidor (9,75 × 2 = 19,50), cambios guardados y stock por componente';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) Lo inválido se rechaza
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  s       jsonb;
  v_r     jsonb;
  v_other uuid;
  v_many  jsonb;
begin
  perform pg_temp.as_user(v_admin);
  s := pg_temp.seed();
  update public.module_switches set enabled = true where key = 'module_personalizacion';
  v_r := pg_temp.order_with((s->>'dish')::uuid, 1, jsonb_build_array(jsonb_build_object('component_id', s->>'c_egg', 'action', 'remove')));
  if v_r->>'error' is distinct from 'invalid_modifier' or v_r->>'message' not like '%no se puede quitar%' then
    raise exception 'quitar el huevo (no incluido): %', v_r;
  end if;
  v_r := pg_temp.order_with((s->>'dish')::uuid, 1, jsonb_build_array(jsonb_build_object('component_id', s->>'c_lettuce', 'action', 'add')));
  if v_r->>'error' is distinct from 'invalid_modifier' or v_r->>'message' not like '%no se puede agregar%' then
    raise exception 'agregar la lechuga (incluida): %', v_r;
  end if;
  v_r := pg_temp.order_with((s->>'dish')::uuid, 1, jsonb_build_array(
    jsonb_build_object('component_id', s->>'c_cheese', 'action', 'extra'),
    jsonb_build_object('component_id', s->>'c_cheese', 'action', 'extra'),
    jsonb_build_object('component_id', s->>'c_cheese', 'action', 'extra')));
  if v_r->>'error' is distinct from 'invalid_modifier' or v_r->>'message' not like '%Demasiados extras%' then
    raise exception 'tres extras de queso (máximo 2): %', v_r;
  end if;
  v_r := pg_temp.order_with((s->>'dish')::uuid, 1, jsonb_build_array(
    jsonb_build_object('component_id', s->>'c_lettuce', 'action', 'remove'),
    jsonb_build_object('component_id', s->>'c_lettuce', 'action', 'remove')));
  if v_r->>'error' is distinct from 'invalid_modifier' or v_r->>'message' not like '%repetido%' then
    raise exception 'quitar dos veces: %', v_r;
  end if;
  v_r := pg_temp.order_with((s->>'dish')::uuid, 1, jsonb_build_array(
    jsonb_build_object('component_id', s->>'c_cheese', 'action', 'remove'),
    jsonb_build_object('component_id', s->>'c_cheese', 'action', 'extra')));
  if v_r->>'error' is distinct from 'invalid_modifier' or v_r->>'message' not like '%quitar y pedir extra%' then
    raise exception 'quitar y extra a la vez: %', v_r;
  end if;
  v_r := pg_temp.order_with((s->>'dish')::uuid, 1, jsonb_build_array(jsonb_build_object('component_id', gen_random_uuid(), 'action', 'remove')));
  if v_r->>'error' is distinct from 'invalid_modifier' or v_r->>'message' not like '%ya no existe%' then
    raise exception 'un ingrediente de otro plato: %', v_r;
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('component_id', s->>'c_cheese', 'action', 'extra')), '[]'::jsonb)
    into v_many from generate_series(1, 11);
  v_r := pg_temp.order_with((s->>'dish')::uuid, 1, v_many);
  if v_r->>'error' is distinct from 'invalid_modifier' or v_r->>'message' not like '%Como mucho 10%' then
    raise exception 'once cambios: %', v_r;
  end if;
  v_r := pg_temp.order_with((s->>'dish')::uuid, 1, '"x"'::jsonb);
  if v_r->>'ok' is distinct from 'true' or (v_r->>'total')::numeric <> 8.00 then
    raise exception 'un modifiers que no es lista se ignora: %', v_r;
  end if;
  raise notice '✓ 2) quitar lo no incluido, agregar lo incluido, extras de más, repetidos, de otro plato y más de 10 se rechazan';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) La factura, el editor y los permisos
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_emp   uuid := pg_temp.mk_member('employee');
  s       jsonb;
  v_r     jsonb;
  v_oid   uuid;
  v_desc  text;
begin
  perform pg_temp.as_user(v_admin);
  s := pg_temp.seed();
  update public.module_switches set enabled = true where key = 'module_personalizacion';
  v_r := pg_temp.order_with((s->>'dish')::uuid, 1, jsonb_build_array(jsonb_build_object('component_id', s->>'c_egg', 'action', 'add')));
  v_oid := (v_r->>'order_id')::uuid;
  select description into v_desc from public.order_tax_lines(v_oid, current_date) limit 1;
  if v_desc <> 'CI-H28 burger · + Huevo' then
    raise exception 'la descripción de la factura: %', v_desc;
  end if;
  -- El editor reemplaza la lista: quedan dos; el nombre corto se rechaza.
  v_r := public.save_menu_item_components(jsonb_build_object('menu_item_id', s->>'dish', 'components', jsonb_build_array(
    jsonb_build_object('id', s->>'c_lettuce', 'name', 'Lechuga fresca', 'default_included', true, 'removable', true),
    jsonb_build_object('name', 'Tocino', 'default_included', false, 'addable', true, 'extra_price', 1.50))));
  if v_r->>'ok' is distinct from 'true' or (v_r->>'count')::int <> 2
     or (select count(*) from public.menu_item_components where menu_item_id = (s->>'dish')::uuid) <> 2
     or not exists (select 1 from public.menu_item_components where id = (s->>'c_lettuce')::uuid and name = 'Lechuga fresca')
     or exists (select 1 from public.menu_item_components where id = (s->>'c_egg')::uuid) then
    raise exception 'el editor no reemplazó la lista: %', v_r;
  end if;
  v_r := public.save_menu_item_components(jsonb_build_object('menu_item_id', s->>'dish', 'components', jsonb_build_array(
    jsonb_build_object('name', 'X'))));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'un nombre de una letra debió rechazarse: %', v_r;
  end if;
  v_r := public.save_menu_item_components(jsonb_build_object('menu_item_id', s->>'dish', 'components', jsonb_build_array(
    jsonb_build_object('name', 'Salsa', 'allergens', jsonb_build_array('kriptonita')))));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'un alérgeno inexistente debió rechazarse: %', v_r;
  end if;
  -- El pedido conserva sus cambios aunque el ingrediente se haya borrado.
  if (select count(*) from public.order_item_modifiers m join public.order_items oi on oi.id = m.order_item_id
       where oi.order_id = v_oid and m.name = 'Huevo' and m.component_id is null) <> 1 then
    raise exception 'el modificador del pedido debió sobrevivir al borrado del ingrediente';
  end if;
  perform pg_temp.as_user(v_emp);
  v_r := public.save_menu_item_components(jsonb_build_object('menu_item_id', s->>'dish', 'components', '[]'::jsonb));
  if v_r->>'error' is distinct from 'forbidden' then
    raise exception 'un empleado sin menu.manage no debería editar: %', v_r;
  end if;
  raise notice '✓ 3) la factura lleva los cambios; el editor reemplaza y valida; sin menu.manage no se edita';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) Los alérgenos del plato, de una vez (F-54)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_emp   uuid := pg_temp.mk_member('employee');
  s       jsonb;
  v_r     jsonb;
  v_dish  uuid;
begin
  perform pg_temp.as_user(v_admin);
  s := pg_temp.seed();
  v_dish := (s->>'dish')::uuid;
  v_r := public.save_menu_item_allergens(v_dish, array['huevo', 'gluten', 'huevo']);
  if v_r->>'ok' is distinct from 'true' or (v_r->>'count')::int <> 2 or v_r->>'changed' is distinct from 'true'
     or (select array_agg(allergen::text order by allergen::text) from public.menu_item_allergens
          where menu_item_id = v_dish) is distinct from array['gluten', 'huevo'] then
    raise exception 'debió guardar gluten y huevo una sola vez: %', v_r;
  end if;
  if (select count(*) from public.audit_log
       where action = 'menu_items.allergens_saved' and target_id = v_dish::text
         and detail->'before' = '[]'::jsonb and detail->'after' = '["gluten", "huevo"]'::jsonb) <> 1 then
    raise exception 'la bitácora debió guardar el antes y el después';
  end if;
  -- La misma lista otra vez no cambia nada ni deja otra entrada.
  v_r := public.save_menu_item_allergens(v_dish, array['gluten', 'huevo']);
  if v_r->>'changed' is distinct from 'false'
     or (select count(*) from public.audit_log
          where action = 'menu_items.allergens_saved' and target_id = v_dish::text) <> 1 then
    raise exception 'sin cambios no debió escribir: %', v_r;
  end if;
  -- Un alérgeno que no existe (o un null) se rechaza y los de antes se quedan.
  v_r := public.save_menu_item_allergens(v_dish, array['gluten', 'kriptonita']);
  if v_r->>'error' is distinct from 'invalid_input'
     or (select count(*) from public.menu_item_allergens where menu_item_id = v_dish) <> 2 then
    raise exception 'un alérgeno inexistente debió rechazarse sin tocar los de antes: %', v_r;
  end if;
  v_r := public.save_menu_item_allergens(v_dish, array[null]::text[]);
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'un null debió rechazarse: %', v_r;
  end if;
  -- Vaciar la lista vale: un plato sin alérgenos.
  v_r := public.save_menu_item_allergens(v_dish, '{}'::text[]);
  if v_r->>'ok' is distinct from 'true'
     or exists (select 1 from public.menu_item_allergens where menu_item_id = v_dish) then
    raise exception 'vaciar la lista: %', v_r;
  end if;
  v_r := public.save_menu_item_allergens(gen_random_uuid(), array['gluten']);
  if v_r->>'error' is distinct from 'not_found' then
    raise exception 'un plato que no existe: %', v_r;
  end if;
  -- La tabla solo se escribe con la función; la carta la sigue leyendo.
  if has_table_privilege('authenticated', 'public.menu_item_allergens', 'INSERT')
     or has_table_privilege('authenticated', 'public.menu_item_allergens', 'UPDATE')
     or has_table_privilege('authenticated', 'public.menu_item_allergens', 'DELETE')
     or has_table_privilege('anon', 'public.menu_item_allergens', 'INSERT')
     or not has_table_privilege('anon', 'public.menu_item_allergens', 'SELECT') then
    raise exception 'la tabla de alérgenos solo se escribe con save_menu_item_allergens';
  end if;
  perform pg_temp.as_user(v_emp);
  v_r := public.save_menu_item_allergens(v_dish, array['gluten']);
  if v_r->>'error' is distinct from 'forbidden' then
    raise exception 'un empleado sin menu.manage no debería editar: %', v_r;
  end if;
  raise notice '✓ 4) los alérgenos se guardan de una vez y con su registro; lo inválido no borra nada; sin menu.manage no se edita';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 5) Los cambios sin costo dentro de un grupo (D127, migración 20261105110000)
-- ---------------------------------------------------------------------
-- Una hamburguesa de 8,00 con Pan (incluido, se quita, sin grupo), Tocino
-- (incluido, extra 0,90, grupo tocino_queso), Queso (incluido, extra 0,80
-- hasta 2, grupo tocino_queso), Aguacate (se agrega por 1,50, grupo
-- tocino_queso) y Huevo (se agrega por 1,00, sin grupo).
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_dish  uuid;
  v_r     jsonb;
  v_oid   uuid;
  c_pan   text; c_tocino text; c_queso text; c_aguacate text; c_huevo text;
begin
  perform pg_temp.as_user(v_admin);
  update public.module_switches set enabled = true where key = 'module_personalizacion';
  insert into public.menu_items (name, category, price, is_active, sort_order)
  values ('CI-D127 burger', (select key from public.menu_categories order by key limit 1), 8.00, true, 998)
  returning id into v_dish;
  v_r := public.save_menu_item_components(jsonb_build_object('menu_item_id', v_dish, 'components', jsonb_build_array(
    jsonb_build_object('name', 'Pan', 'default_included', true, 'removable', true, 'sort_order', 1),
    jsonb_build_object('name', 'Tocino', 'default_included', true, 'removable', true, 'extra_price', 0.90,
                       'max_extra', 1, 'swap_group', 'tocino_queso', 'sort_order', 2),
    jsonb_build_object('name', 'Queso', 'default_included', true, 'removable', true, 'extra_price', 0.80,
                       'max_extra', 2, 'swap_group', ' Tocino_Queso ', 'sort_order', 3),
    jsonb_build_object('name', 'Aguacate', 'default_included', false, 'removable', false, 'addable', true,
                       'extra_price', 1.50, 'swap_group', 'tocino_queso', 'sort_order', 4),
    jsonb_build_object('name', 'Huevo', 'default_included', false, 'removable', false, 'addable', true,
                       'extra_price', 1.00, 'sort_order', 5))));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA §5a: el editor guarda el grupo de cambio: %', v_r;
  end if;
  -- El grupo se guarda en minúsculas y sin espacios de más.
  if (select count(*) from public.menu_item_components
       where menu_item_id = v_dish and swap_group = 'tocino_queso') <> 3
     or (select swap_group from public.menu_item_components where menu_item_id = v_dish and name = 'Pan') is not null then
    raise exception 'FALLA §5b: tres ingredientes en tocino_queso y el pan sin grupo';
  end if;
  select id::text into c_pan from public.menu_item_components where menu_item_id = v_dish and name = 'Pan';
  select id::text into c_tocino from public.menu_item_components where menu_item_id = v_dish and name = 'Tocino';
  select id::text into c_queso from public.menu_item_components where menu_item_id = v_dish and name = 'Queso';
  select id::text into c_aguacate from public.menu_item_components where menu_item_id = v_dish and name = 'Aguacate';
  select id::text into c_huevo from public.menu_item_components where menu_item_id = v_dish and name = 'Huevo';

  -- Sin tocino y con un queso extra: el queso sale gratis (el precio base).
  v_r := pg_temp.order_with(v_dish, 1, jsonb_build_array(
    jsonb_build_object('component_id', c_tocino, 'action', 'remove'),
    jsonb_build_object('component_id', c_queso, 'action', 'extra')));
  v_oid := (v_r->>'order_id')::uuid;
  if v_r->>'ok' is distinct from 'true' or (v_r->>'total')::numeric <> 8.00
     or (select price_delta from public.order_item_modifiers m join public.order_items oi on oi.id = m.order_item_id
          where oi.order_id = v_oid and m.action = 'extra') <> 0
     or (select modifiers_label from public.order_items where order_id = v_oid) <> 'sin Tocino · extra Queso' then
    raise exception 'FALLA §5c: sin tocino y con un queso extra cuesta 8,00 y el extra queda en 0: %', v_r;
  end if;
  -- Al revés: sin queso y con tocino extra, también.
  v_r := pg_temp.order_with(v_dish, 1, jsonb_build_array(
    jsonb_build_object('component_id', c_queso, 'action', 'remove'),
    jsonb_build_object('component_id', c_tocino, 'action', 'extra')));
  if (v_r->>'total')::numeric is distinct from 8.00 then
    raise exception 'FALLA §5d: sin queso y con tocino extra cuesta 8,00: %', v_r;
  end if;
  -- Dos extras por un solo quitar: se cobra uno (8 + 0,80).
  v_r := pg_temp.order_with(v_dish, 1, jsonb_build_array(
    jsonb_build_object('component_id', c_tocino, 'action', 'remove'),
    jsonb_build_object('component_id', c_queso, 'action', 'extra'),
    jsonb_build_object('component_id', c_queso, 'action', 'extra')));
  if (v_r->>'total')::numeric is distinct from 8.80 then
    raise exception 'FALLA §5e: con dos quesos extra por un tocino se cobra uno: %', v_r;
  end if;
  -- El más caro primero: sin tocino, con aguacate (1,50) y un queso (0,80): se cobra el queso.
  v_r := pg_temp.order_with(v_dish, 1, jsonb_build_array(
    jsonb_build_object('component_id', c_tocino, 'action', 'remove'),
    jsonb_build_object('component_id', c_queso, 'action', 'extra'),
    jsonb_build_object('component_id', c_aguacate, 'action', 'add')));
  v_oid := (v_r->>'order_id')::uuid;
  if (v_r->>'total')::numeric is distinct from 8.80
     or (select price_delta from public.order_item_modifiers m join public.order_items oi on oi.id = m.order_item_id
          where oi.order_id = v_oid and m.action = 'add') <> 0 then
    raise exception 'FALLA §5f: el gratis es el más caro (el aguacate): %', v_r;
  end if;
  -- Otro grupo (o sin grupo) se cobra: sin tocino y con huevo, 9,00.
  v_r := pg_temp.order_with(v_dish, 1, jsonb_build_array(
    jsonb_build_object('component_id', c_tocino, 'action', 'remove'),
    jsonb_build_object('component_id', c_huevo, 'action', 'add')));
  if (v_r->>'total')::numeric is distinct from 9.00 then
    raise exception 'FALLA §5g: el huevo no es del grupo y se cobra: %', v_r;
  end if;
  -- Quitar el pan vale (sin grupo): el precio base, y no deja nada gratis.
  v_r := pg_temp.order_with(v_dish, 1, jsonb_build_array(
    jsonb_build_object('component_id', c_pan, 'action', 'remove'),
    jsonb_build_object('component_id', c_queso, 'action', 'extra')));
  if (v_r->>'total')::numeric is distinct from 8.80 then
    raise exception 'FALLA §5h: quitar el pan se puede y no deja un queso gratis: %', v_r;
  end if;
  -- Sin quitar nada, el extra se cobra (2 × (8 + 0,80) = 17,60).
  v_r := pg_temp.order_with(v_dish, 2, jsonb_build_array(
    jsonb_build_object('component_id', c_queso, 'action', 'extra')));
  if (v_r->>'total')::numeric is distinct from 17.60 then
    raise exception 'FALLA §5i: sin quitar nada, el extra se cobra: %', v_r;
  end if;
  -- Un grupo con letras raras no se guarda.
  v_r := public.save_menu_item_components(jsonb_build_object('menu_item_id', v_dish, 'components', jsonb_build_array(
    jsonb_build_object('name', 'Pan', 'swap_group', 'tocino y queso'))));
  if v_r->>'error' is distinct from 'invalid_input' or v_r->>'message' not like '%grupo de cambio%' then
    raise exception 'FALLA §5j: el grupo «tocino y queso» se rechaza: %', v_r;
  end if;
  raise notice '✓ 5) los cambios sin costo: un quitar deja gratis un agregar o extra del grupo, el más caro; otro grupo se cobra';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 6) El stock se suma por línea (F-488, migración 20261105110000)
-- ---------------------------------------------------------------------
-- El plato X lleva 1 queso en su receta, pero su ingrediente «Queso» pesa
-- 2 (más que la receta). El plato Y lleva 1 queso. Un pedido con «X sin
-- queso» e Y descuenta 1 (el de Y). Sumando todo el pedido junto (la v31),
-- X dejaba −1 y se comía el de Y: el pedido no descontaba nada.
begin;
do $$
declare
  v_admin  uuid := pg_temp.mk_admin();
  v_cheese uuid := pg_temp.item('CI-F488 queso', 'unidad', 10);
  v_x      uuid;
  v_y      uuid;
  v_c      text;
  v_r      jsonb;
  v_oid    uuid;
  v_lines  numeric;
begin
  perform pg_temp.as_user(v_admin);
  update public.module_switches set enabled = true where key = 'module_personalizacion';
  insert into public.menu_items (name, category, price, is_active, sort_order)
  values ('CI-F488 X', (select key from public.menu_categories order by key limit 1), 6.00, true, 998)
  returning id into v_x;
  insert into public.menu_items (name, category, price, is_active, sort_order)
  values ('CI-F488 Y', (select key from public.menu_categories order by key limit 1), 5.00, true, 999)
  returning id into v_y;
  insert into public.recipes (menu_item_id, inventory_item_id, quantity_needed) values (v_x, v_cheese, 1), (v_y, v_cheese, 1);
  v_r := public.save_menu_item_components(jsonb_build_object('menu_item_id', v_x, 'components', jsonb_build_array(
    jsonb_build_object('name', 'Queso', 'default_included', true, 'removable', true,
                       'inventory_item_id', v_cheese, 'quantity_needed', 2))));
  select id::text into v_c from public.menu_item_components where menu_item_id = v_x;
  v_r := public.create_order(
    jsonb_build_object('customer_name', 'CI F488', 'order_type', 'para_llevar', 'payment_method', 'efectivo'),
    jsonb_build_array(
      jsonb_build_object('menu_item_id', v_x, 'quantity', 1,
                         'modifiers', jsonb_build_array(jsonb_build_object('component_id', v_c, 'action', 'remove'))),
      jsonb_build_object('menu_item_id', v_y, 'quantity', 1)));
  v_oid := (v_r->>'order_id')::uuid;
  if v_r->>'ok' is distinct from 'true' or pg_temp.qty(v_cheese) <> 9
     or (select (stock_consumed->>v_cheese::text)::numeric from public.orders where id = v_oid) is distinct from 1 then
    raise exception 'FALLA §6a: «X sin queso» no le resta a Y: el pedido descuenta 1 queso (quedan %): %',
      pg_temp.qty(v_cheese), v_r;
  end if;
  -- Lo que sale es lo que dice cada línea (order_line_stock_needs, la regla
  -- de quitar un plato y de la reserva el día de la cocina).
  select coalesce(sum(n.needed), 0) into v_lines
    from public.order_items oi
    cross join lateral public.order_line_stock_needs(oi.id, oi.quantity) n
   where oi.order_id = v_oid and n.inventory_item_id = v_cheese;
  if v_lines <> 1 then
    raise exception 'FALLA §6b: la suma de las líneas (%) es lo que salió (1)', v_lines;
  end if;
  -- Cancelar devuelve lo mismo.
  update public.orders set status = 'cancelada' where id = v_oid;
  if pg_temp.qty(v_cheese) <> 10 then
    raise exception 'FALLA §6c: cancelar devuelve el queso de Y (hay %)', pg_temp.qty(v_cheese);
  end if;
  raise notice '✓ 6) el stock se suma por línea: un ingrediente quitado no le resta a otra línea (F-488)';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 7) D129: la piña y el ajo (migración 20261105130000)
-- ---------------------------------------------------------------------
-- Los dos valores nuevos se guardan en el plato y en un ingrediente, y una
-- línea admite las 14 alergias del tipo (el tope era 12, fijo).
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  s       jsonb;
  v_r     jsonb;
  v_all   jsonb := (select jsonb_agg(a order by a) from unnest(enum_range(null::public.allergen)) a);
begin
  perform pg_temp.as_user(v_admin);
  s := pg_temp.seed();
  if jsonb_array_length(v_all) <> 14 or not (v_all ? 'pina' and v_all ? 'ajo' and v_all ? 'mostaza') then
    raise exception 'FALLA §7a: el tipo trae 14 alérgenos, con la piña, el ajo y la mostaza: %', v_all;
  end if;
  v_r := public.save_menu_item_allergens((s->>'dish')::uuid, array['pina', 'ajo']);
  if v_r->>'ok' is distinct from 'true'
     or (select count(*) from public.menu_item_allergens
          where menu_item_id = (s->>'dish')::uuid and allergen::text in ('pina', 'ajo')) <> 2 then
    raise exception 'FALLA §7b: el plato guarda la piña y el ajo: %', v_r;
  end if;
  v_r := public.create_order(
    jsonb_build_object('customer_name', 'CI D129', 'order_type', 'para_llevar', 'payment_method', 'efectivo',
                       'health_consent', true),
    jsonb_build_array(jsonb_build_object('menu_item_id', s->>'dish', 'quantity', 1, 'allergens', v_all)));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA §7c: una línea admite las 14 alergias: %', v_r;
  end if;
  v_r := public.create_order(
    jsonb_build_object('customer_name', 'CI D129', 'order_type', 'para_llevar', 'payment_method', 'efectivo',
                       'health_consent', true),
    jsonb_build_array(jsonb_build_object('menu_item_id', s->>'dish', 'quantity', 1,
                                         'allergens', v_all || '["gluten"]'::jsonb)));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §7d: más de las que tiene el tipo no: %', v_r;
  end if;
  raise notice '✓ 7) la piña y el ajo se guardan y una línea admite los 14 alérgenos';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 8) F-490: un cambio repetido se rechaza escrito como sea (migración 20261105150000)
-- ---------------------------------------------------------------------
-- El mismo ingrediente con su id en mayúsculas es el mismo ingrediente: no
-- sirve para quitar dos veces (y llevarse dos extras gratis en un grupo de
-- cambio), ni para pasar max_extra, ni para quitar y pedir extra a la vez.
-- Con la v1 de order_item_modifiers_error, §8a deja los dos quesos en 0.
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_dish  uuid;
  v_r     jsonb;
  c_tocino text; c_queso text;
begin
  perform pg_temp.as_user(v_admin);
  update public.module_switches set enabled = true where key = 'module_personalizacion';
  insert into public.menu_items (name, category, price, is_active, sort_order)
  values ('CI-F490 burger', (select key from public.menu_categories order by key limit 1), 8.00, true, 998)
  returning id into v_dish;
  v_r := public.save_menu_item_components(jsonb_build_object('menu_item_id', v_dish, 'components', jsonb_build_array(
    jsonb_build_object('name', 'Tocino', 'default_included', true, 'removable', true, 'extra_price', 0.90,
                       'max_extra', 1, 'swap_group', 'tocino_queso', 'sort_order', 1),
    jsonb_build_object('name', 'Queso', 'default_included', true, 'removable', true, 'extra_price', 0.80,
                       'max_extra', 2, 'swap_group', 'tocino_queso', 'sort_order', 2))));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA §8 (preparación): %', v_r;
  end if;
  select id::text into c_tocino from public.menu_item_components where menu_item_id = v_dish and name = 'Tocino';
  select id::text into c_queso from public.menu_item_components where menu_item_id = v_dish and name = 'Queso';

  -- a) Quitar el tocino dos veces (una en mayúsculas) con dos quesos extra.
  v_r := pg_temp.order_with(v_dish, 1, jsonb_build_array(
    jsonb_build_object('component_id', c_tocino, 'action', 'remove'),
    jsonb_build_object('component_id', upper(c_tocino), 'action', 'remove'),
    jsonb_build_object('component_id', c_queso, 'action', 'extra'),
    jsonb_build_object('component_id', upper(c_queso), 'action', 'extra')));
  if v_r->>'error' is distinct from 'invalid_modifier' or v_r->>'message' not like '%repetido%' then
    raise exception 'FALLA §8a: quitar dos veces el mismo ingrediente en mayúsculas se rechaza: %', v_r;
  end if;
  -- b) Tres quesos extra (máximo 2), uno en mayúsculas.
  v_r := pg_temp.order_with(v_dish, 1, jsonb_build_array(
    jsonb_build_object('component_id', c_queso, 'action', 'extra'),
    jsonb_build_object('component_id', c_queso, 'action', 'extra'),
    jsonb_build_object('component_id', upper(c_queso), 'action', 'extra')));
  if v_r->>'error' is distinct from 'invalid_modifier' or v_r->>'message' not like '%Demasiados extras%' then
    raise exception 'FALLA §8b: el tope de extras no se salta con mayúsculas: %', v_r;
  end if;
  -- c) Quitar el queso y pedirlo extra en mayúsculas.
  v_r := pg_temp.order_with(v_dish, 1, jsonb_build_array(
    jsonb_build_object('component_id', c_queso, 'action', 'remove'),
    jsonb_build_object('component_id', upper(c_queso), 'action', 'extra')));
  if v_r->>'error' is distinct from 'invalid_modifier' or v_r->>'message' not like '%quitar y pedir extra%' then
    raise exception 'FALLA §8c: quitar y pedir extra del mismo, en mayúsculas, se rechaza: %', v_r;
  end if;
  -- d) Un id en mayúsculas, solo, sigue valiendo (es el mismo ingrediente).
  v_r := pg_temp.order_with(v_dish, 1, jsonb_build_array(
    jsonb_build_object('component_id', upper(c_tocino), 'action', 'remove'),
    jsonb_build_object('component_id', c_queso, 'action', 'extra')));
  if v_r->>'ok' is distinct from 'true' or (v_r->>'total')::numeric <> 8.00 then
    raise exception 'FALLA §8d: un solo cambio en mayúsculas vale como siempre: %', v_r;
  end if;
  raise notice '✓ 8) un cambio repetido se rechaza aunque venga en mayúsculas (F-490)';
end $$;
rollback;
