-- =====================================================================
-- Traducción al guardar el plato (fila 2.4, migración 20261015120000) ·
-- pruebas como postgres (CI y npm run ci:local, docs/20). Cada bloque va en
-- una transacción que se deshace.
--
-- 1) Guardar los ingredientes ya no borra sus traducciones: sin
--    `translations` se conservan (por id con el mismo nombre y por nombre
--    sin id); renombrar las quita; un objeto las reemplaza; null también
--    conserva; una forma mala o una casilla «x» se rechazan con
--    invalid_input (antes del ::boolean). Todo o nada (revisión TR-08):
--    una fila mala no deja escritas las anteriores. Sin error 500 (TR-09):
--    alérgenos que no son lista, clave de capa fuera del check; null y los
--    repetidos en los alérgenos valen.
-- 2) translation_pending: la base marca el plato al crearlo con español
--    traducible y cuando ese español cambia por la API; cambiar solo las
--    traducciones o el nombre no lo marca; desmarcarlo sin tocar el español
--    queda; una sesión directa sin claims (semilla) no marca.
--    translations_auto valida su forma con is_translations.
-- 3) La condición de versión (revisión TR-12): guardar con el updated_at
--    leído escribe una fila; con uno viejo, ninguna. Es lo que usan el
--    editor, el traductor del panel y i18n:carta para no pisarse.
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
$$;
create or replace function pg_temp.mk_admin()
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'tr24-admin-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
create or replace function pg_temp.dish(p_name text, p_desc text)
returns uuid language plpgsql as $$
declare v_id uuid;
begin
  insert into public.menu_items (name, category, price, description, is_active, sort_order)
  values (p_name, (select key from public.menu_categories order by key limit 1), 5.00, p_desc, false, 997)
  returning id into v_id;
  return v_id;
end $$;
create or replace function pg_temp.comp_tr(p_dish uuid, p_name text) returns jsonb language sql as $$
  select translations from public.menu_item_components where menu_item_id = p_dish and name = p_name;
$$;

-- ---------------------------------------------------------------------
-- 1) Las traducciones de los ingredientes sobreviven al guardado
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin   uuid := pg_temp.mk_admin();
  v_dish    uuid;
  v_r       jsonb;
  v_lettuce uuid;
  v_egg     uuid;
begin
  perform pg_temp.as_user(v_admin);
  v_dish := pg_temp.dish('CI-2.4 ingredientes', null);
  v_r := public.save_menu_item_components(jsonb_build_object('menu_item_id', v_dish, 'components', jsonb_build_array(
    jsonb_build_object('name', 'Lechuga', 'translations', jsonb_build_object('en', jsonb_build_object('name', 'Lettuce'))),
    jsonb_build_object('name', 'Huevo', 'default_included', false, 'addable', true,
                       'translations', jsonb_build_object('en', jsonb_build_object('name', 'Egg'))),
    jsonb_build_object('name', 'Queso', 'translations', jsonb_build_object('fr', jsonb_build_object('name', 'Fromage'))))));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'primer guardado: %', v_r;
  end if;
  v_lettuce := (v_r->'ids'->>0)::uuid;
  v_egg := (v_r->'ids'->>1)::uuid;
  -- Como el editor: con ids y sin traducciones; el huevo cambia de nombre;
  -- el queso vuelve sin id (con el mismo nombre, en mayúsculas y con espacios).
  v_r := public.save_menu_item_components(jsonb_build_object('menu_item_id', v_dish, 'components', jsonb_build_array(
    jsonb_build_object('id', v_lettuce, 'name', 'Lechuga', 'extra_price', 0.25),
    jsonb_build_object('id', v_egg, 'name', 'Huevo frito', 'default_included', false, 'addable', true),
    jsonb_build_object('name', '  QUESO  '))));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'segundo guardado: %', v_r;
  end if;
  if pg_temp.comp_tr(v_dish, 'Lechuga') is distinct from '{"en": {"name": "Lettuce"}}'::jsonb then
    raise exception 'la lechuga perdió su traducción: %', pg_temp.comp_tr(v_dish, 'Lechuga');
  end if;
  if pg_temp.comp_tr(v_dish, 'Huevo frito') is distinct from '{}'::jsonb then
    raise exception 'el huevo renombrado conservó la traducción del nombre viejo: %', pg_temp.comp_tr(v_dish, 'Huevo frito');
  end if;
  if pg_temp.comp_tr(v_dish, 'QUESO') is distinct from '{"fr": {"name": "Fromage"}}'::jsonb then
    raise exception 'el queso sin id no recuperó su traducción por nombre: %', pg_temp.comp_tr(v_dish, 'QUESO');
  end if;
  if (select count(*) from public.menu_item_components where menu_item_id = v_dish) <> 3 then
    raise exception 'debían quedar tres ingredientes';
  end if;
  -- null conserva; un objeto reemplaza; {} borra.
  v_r := public.save_menu_item_components(jsonb_build_object('menu_item_id', v_dish, 'components', jsonb_build_array(
    jsonb_build_object('id', v_lettuce, 'name', 'Lechuga', 'translations', 'null'::jsonb),
    jsonb_build_object('id', v_egg, 'name', 'Huevo frito', 'translations', jsonb_build_object('en', jsonb_build_object('name', 'Fried egg'))),
    jsonb_build_object('name', 'Queso', 'translations', '{}'::jsonb))));
  if v_r->>'ok' is distinct from 'true'
     or pg_temp.comp_tr(v_dish, 'Lechuga') is distinct from '{"en": {"name": "Lettuce"}}'::jsonb
     or pg_temp.comp_tr(v_dish, 'Huevo frito') is distinct from '{"en": {"name": "Fried egg"}}'::jsonb
     or pg_temp.comp_tr(v_dish, 'Queso') is distinct from '{}'::jsonb then
    raise exception 'null conserva, un objeto reemplaza y {} borra: % / % / % / %', v_r,
      pg_temp.comp_tr(v_dish, 'Lechuga'), pg_temp.comp_tr(v_dish, 'Huevo frito'), pg_temp.comp_tr(v_dish, 'Queso');
  end if;
  -- Todo o nada: la primera fila (renombrar la lechuga) no queda escrita si
  -- la segunda es inválida.
  v_r := public.save_menu_item_components(jsonb_build_object('menu_item_id', v_dish, 'components', jsonb_build_array(
    jsonb_build_object('id', v_lettuce, 'name', 'Lechuga nueva'),
    jsonb_build_object('name', 'Salsa', 'removable', 'x'))));
  if v_r->>'error' is distinct from 'invalid_input'
     or not exists (select 1 from public.menu_item_components where id = v_lettuce and name = 'Lechuga')
     or pg_temp.comp_tr(v_dish, 'Lechuga') is distinct from '{"en": {"name": "Lettuce"}}'::jsonb then
    raise exception 'una fila inválida dejó escrita la anterior: % / %', v_r, pg_temp.comp_tr(v_dish, 'Lechuga');
  end if;
  -- Forma mala y casilla que no es booleana: invalid_input, sin error 500.
  v_r := public.save_menu_item_components(jsonb_build_object('menu_item_id', v_dish, 'components', jsonb_build_array(
    jsonb_build_object('name', 'Salsa', 'translations', jsonb_build_object('en', 'Sauce')))));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'una traducción con forma mala debió rechazarse: %', v_r;
  end if;
  v_r := public.save_menu_item_components(jsonb_build_object('menu_item_id', v_dish, 'components', jsonb_build_array(
    jsonb_build_object('name', 'Salsa', 'removable', 'x'))));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'una casilla «x» debió rechazarse antes del ::boolean: %', v_r;
  end if;
  v_r := public.save_menu_item_components(jsonb_build_object('menu_item_id', v_dish, 'components', jsonb_build_array(
    jsonb_build_object('name', 'Salsa', 'removable', 'false', 'addable', true))));
  if v_r->>'ok' is distinct from 'true'
     or (select removable from public.menu_item_components where menu_item_id = v_dish and name = 'Salsa') then
    raise exception 'las casillas como texto «false» siguen valiendo: %', v_r;
  end if;
  -- Sin error 500: alérgenos que no son lista y clave de capa fuera del check.
  v_r := public.save_menu_item_components(jsonb_build_object('menu_item_id', v_dish, 'components', jsonb_build_array(
    jsonb_build_object('name', 'Queso', 'allergens', 'lacteos'))));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'alérgenos que no son lista debieron rechazarse: %', v_r;
  end if;
  v_r := public.save_menu_item_components(jsonb_build_object('menu_item_id', v_dish, 'components', jsonb_build_array(
    jsonb_build_object('name', 'Queso', 'allergens', jsonb_build_array(1)))));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'un alérgeno que no es texto debió rechazarse: %', v_r;
  end if;
  v_r := public.save_menu_item_components(jsonb_build_object('menu_item_id', v_dish, 'components', jsonb_build_array(
    jsonb_build_object('name', 'Queso', 'layer_key', 'Queso-1'))));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'una clave de capa fuera del check debió rechazarse: %', v_r;
  end if;
  -- null es una lista vacía; un alérgeno repetido cuenta una vez.
  v_r := public.save_menu_item_components(jsonb_build_object('menu_item_id', v_dish, 'components', jsonb_build_array(
    jsonb_build_object('name', 'Queso', 'layer_key', 'queso_1', 'allergens', jsonb_build_array('lacteos', 'lacteos')),
    jsonb_build_object('name', 'Pan', 'allergens', 'null'::jsonb))));
  if v_r->>'ok' is distinct from 'true'
     or (select count(*) from public.component_allergens ca
           join public.menu_item_components c on c.id = ca.component_id
          where c.menu_item_id = v_dish) <> 1 then
    raise exception 'alérgenos null o repetidos debieron valer: %', v_r;
  end if;
  raise notice '✓ 1) guardar los ingredientes conserva sus traducciones; renombrar las quita; {} borra; lo inválido se rechaza sin escribir nada y sin error 500';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) La base marca el plato pendiente de traducir
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_plain uuid;
  v_dish  uuid;
  v_seed  uuid;
begin
  -- Sin claims (como la semilla): no se marca.
  v_seed := pg_temp.dish('CI-2.4 semilla', 'Con descripción');
  if (select translation_pending from public.menu_items where id = v_seed) then
    raise exception 'una sesión sin claims no debería marcar el plato';
  end if;
  perform pg_temp.as_user(v_admin);
  v_plain := pg_temp.dish('CI-2.4 sin texto', null);
  v_dish := pg_temp.dish('CI-2.4 con texto', 'Cordero con piña');
  if (select translation_pending from public.menu_items where id = v_plain) then
    raise exception 'un plato sin descripción, combo ni aviso no tiene nada que traducir';
  end if;
  if not (select translation_pending from public.menu_items where id = v_dish) then
    raise exception 'un plato nuevo con descripción nace pendiente';
  end if;
  -- El panel lo traduce y lo desmarca sin tocar el español: queda desmarcado.
  update public.menu_items
     set translations = '{"en": {"description": "Lamb with pineapple"}}'::jsonb,
         translations_auto = '{"en": {"description": "0a1b2c3d"}}'::jsonb,
         translation_pending = false
   where id = v_dish;
  if (select translation_pending from public.menu_items where id = v_dish) then
    raise exception 'desmarcar sin cambiar el español debió quedar';
  end if;
  -- Cambiar el nombre o el precio no marca (el nombre queda en español).
  update public.menu_items set name = 'CI-2.4 con texto (nuevo)', price = 6 where id = v_dish;
  if (select translation_pending from public.menu_items where id = v_dish) then
    raise exception 'el nombre y el precio no se traducen';
  end if;
  -- Reescribir el mismo español tampoco (el editor manda todo el plato).
  update public.menu_items set description = 'Cordero con piña', availability_note = null where id = v_dish;
  if (select translation_pending from public.menu_items where id = v_dish) then
    raise exception 'el mismo español no es un cambio';
  end if;
  -- Cambiar el aviso sí, aunque el cliente mande false en la misma escritura.
  update public.menu_items set availability_note = 'Solo fines de semana', translation_pending = false where id = v_dish;
  if not (select translation_pending from public.menu_items where id = v_dish) then
    raise exception 'un aviso nuevo deja el plato pendiente';
  end if;
  -- La forma de translations_auto la valida is_translations.
  begin
    update public.menu_items set translations_auto = '{"en": "x"}'::jsonb where id = v_dish;
    raise exception 'translations_auto con forma mala debió rechazarse';
  exception when check_violation then
    null;
  end;
  raise notice '✓ 2) el plato queda pendiente cuando cambia su español por la API; el nombre, el precio y la semilla no marcan';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) La condición de versión que evita pisarse (updated_at)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_dish  uuid;
  v_seen  timestamptz;
  v_rows  int;
begin
  perform pg_temp.as_user(v_admin);
  -- Una versión anterior a esta transacción: now() no cambia dentro de ella
  -- y el disparador de updated_at solo corre al actualizar, no al insertar.
  insert into public.menu_items (name, category, price, description, is_active, sort_order, updated_at)
  values ('CI-2.4 versión', (select key from public.menu_categories order by key limit 1), 5.00,
          'Cordero con piña', false, 997, now() - interval '1 hour')
  returning id, updated_at into v_dish, v_seen;
  -- Como el traductor: guarda con la versión que leyó.
  update public.menu_items
     set translations = '{"en": {"description": "Lamb with pineapple"}}'::jsonb, translation_pending = false
   where id = v_dish and updated_at = v_seen;
  get diagnostics v_rows = row_count;
  if v_rows <> 1 then
    raise exception 'con la versión leída debió escribir una fila y escribió %', v_rows;
  end if;
  if (select updated_at from public.menu_items where id = v_dish) = v_seen then
    raise exception 'guardar debió cambiar updated_at';
  end if;
  -- Otra pestaña con la versión vieja: no escribe nada.
  update public.menu_items
     set translations = '{"en": {"description": "Old lamb"}}'::jsonb
   where id = v_dish and updated_at = v_seen;
  get diagnostics v_rows = row_count;
  if v_rows <> 0
     or (select translations->'en'->>'description' from public.menu_items where id = v_dish) <> 'Lamb with pineapple' then
    raise exception 'con una versión vieja no debió escribir nada (% filas)', v_rows;
  end if;
  raise notice '✓ 3) guardar con la versión leída escribe; con una vieja, no (la condición de updated_at)';
end $$;
rollback;
