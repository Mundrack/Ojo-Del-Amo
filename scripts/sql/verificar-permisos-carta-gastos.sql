-- =====================================================================
-- La Carta y los Gastos con permisos (B9.1, DR34, segunda parte; migración
-- 20261027130000) · pruebas como postgres (CI y npm run ci:local). Cada
-- bloque va en una transacción que se deshace. Las llamadas van como el rol
-- authenticated de la API, así que cuentan la RLS y los EXECUTE.
--
-- 1) Quien lleva la carta (menu.manage): ve un plato apagado y un componente
--    apagado, crea un plato, le cambia el precio, cambia una categoría y
--    sube una foto al bucket de la carta.
-- 2) Sin ese permiso (solo ver pedidos): ve lo de siempre (lo activo) y no
--    crea ni cambia nada.
-- 3) Quien administra los gastos (expenses.manage): da de alta un gasto del
--    local, lo cierra y lo anula; registra y anula una compra del local;
--    suma las compras del mes (daily_points). El hogar no existe para él:
--    no lo lee, no lo crea y no lo cambia.
-- 4) Sin ese permiso: no registra compras ni cambia gastos.
-- 5) D90 (F-325; migración 20261030040000): el objetivo de producción
--    (target_batch) es del inventario. Con solo menu.manage, por la API, no
--    se cambia ni nace un plato con objetivo (42501, con su mensaje), pero el
--    precio sí; con inventory.manage o como dueño, sí; una sesión directa
--    sin claims (migraciones, semilla), también. Sin la migración, §5 falla.
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.mk_staff(p_keys text[]) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid(); v_role uuid; k text;
begin
  insert into auth.users (id, email) values (v_id, 'dr34b-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA DR34b', 'dr34b-' || v_id || '@ci.test', 'active', false);
  insert into public.roles (name) values ('PRUEBA DR34b ' || v_id) returning id into v_role;
  foreach k in array p_keys loop
    insert into public.role_permissions (role_id, permission_key) values (v_role, k);
  end loop;
  insert into public.staff_roles (user_id, role_id, branch_id)
  select v_id, v_role, b.id from public.branches b where b.tenant_id = public.current_tenant_id();
  return v_id;
end $$;
create or replace function pg_temp.as_api(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal1')::text, true);
$$;
create or replace function pg_temp.code(p jsonb) returns text language sql as $$
  select case when p->>'ok' = 'true' then 'ok' else coalesce(p->>'error', 'sin_error') end;
$$;
-- La carta sembrada: un plato apagado con un componente apagado.
create or replace function pg_temp.seed_menu() returns uuid language plpgsql as $$
declare v_dish uuid;
begin
  perform set_config('request.jwt.claims', '', true);
  insert into public.menu_items (name, category, price, is_active)
  values ('PRUEBA DR34b apagado', (select key from public.menu_categories order by sort_order limit 1), 5, false)
  returning id into v_dish;
  insert into public.menu_item_components (menu_item_id, name, is_active)
  values (v_dish, 'PRUEBA DR34b componente', false);
  return v_dish;
end $$;
-- Los gastos sembrados: uno del local y uno del hogar, una compra de cada uno.
create or replace function pg_temp.seed_expenses() returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', '', true);
  insert into public.expenses (scope, name, amount, frequency, start_date)
  values ('restaurante', 'PRUEBA DR34b local', 10, 'mensual', current_date - 30),
         ('hogar', 'PRUEBA DR34b hogar', 20, 'mensual', current_date - 30);
  insert into public.purchases (item_name, quantity, unit, unit_price, scope)
  values ('PRUEBA DR34b compra local', 1, 'unidad', 2, 'restaurante'),
         ('PRUEBA DR34b compra hogar', 1, 'unidad', 3, 'hogar');
end $$;

-- ---------------------------------------------------------------------
-- 1) Quien lleva la carta
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_uid  uuid := pg_temp.mk_staff(array['menu.manage']);
  v_dish uuid;
  v_new  uuid;
  v_seen text;
  v_cat  text := (select key from public.menu_categories order by sort_order limit 1);
begin
  v_dish := pg_temp.seed_menu();
  perform pg_temp.as_api(v_uid);
  execute 'set local role authenticated';
  v_seen := (select count(*) from public.menu_items where id = v_dish) || ' '
         || (select count(*) from public.menu_item_components where menu_item_id = v_dish);
  begin
    insert into public.menu_items (name, category, price) values ('PRUEBA DR34b nuevo', v_cat, 7)
    returning id into v_new;
    update public.menu_items set price = 8 where id = v_new;
    update public.menu_categories set sort_order = sort_order where key = v_cat;
    insert into storage.objects (bucket_id, name)
    values ('menu-images', 'platos/' || gen_random_uuid() || '.webp');
  exception when insufficient_privilege then
    execute 'reset role';
    raise exception 'FALLA §1: con menu.manage, la RLS frenó la carta o su foto: %', sqlerrm;
  end;
  execute 'reset role';
  if v_seen <> '1 1' then
    raise exception 'FALLA §1: con menu.manage debía ver el plato y el componente apagados: %', v_seen;
  end if;
  if (select price from public.menu_items where id = v_new) is distinct from 8 then
    raise exception 'FALLA §1: con menu.manage debía crear el plato y cambiarle el precio';
  end if;
  raise notice 'OK §1: quien lleva la carta ve lo apagado, crea y cambia platos, categorías y fotos';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) Sin el permiso de la carta
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_uid  uuid := pg_temp.mk_staff(array['orders.view']);
  v_dish uuid;
  v_seen text;
  v_cat  text := (select key from public.menu_categories order by sort_order limit 1);
  v_n    int;
begin
  v_dish := pg_temp.seed_menu();
  perform pg_temp.as_api(v_uid);
  execute 'set local role authenticated';
  v_seen := (select count(*) from public.menu_items where id = v_dish) || ' '
         || (select count(*) from public.menu_item_components where menu_item_id = v_dish);
  begin
    insert into public.menu_items (name, category, price) values ('PRUEBA DR34b ajeno', v_cat, 7);
    execute 'reset role';
    raise exception 'FALLA §2: sin menu.manage no debía crear un plato';
  exception when insufficient_privilege then
    null;
  end;
  update public.menu_items set price = 99 where name = 'PRUEBA DR34b apagado';
  get diagnostics v_n = row_count;
  begin
    insert into storage.objects (bucket_id, name)
    values ('menu-images', 'platos/' || gen_random_uuid() || '.webp');
    execute 'reset role';
    raise exception 'FALLA §2: sin menu.manage no debía subir una foto de la carta';
  exception when insufficient_privilege then
    null;
  end;
  execute 'reset role';
  if v_seen <> '0 0' or v_n <> 0 then
    raise exception 'FALLA §2: sin menu.manage no debía ver lo apagado ni cambiar precios: % / %', v_seen, v_n;
  end if;
  raise notice 'OK §2: sin el permiso, la carta se ve como siempre y no se cambia';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) Quien administra los gastos
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_uid     uuid := pg_temp.mk_staff(array['expenses.manage']);
  v_local   uuid;
  v_home    uuid;
  v_plocal  uuid;
  v_phome   uuid;
  v_seen    text;
  v_r       jsonb;
  v_codes   text := '';
  v_days    int;
begin
  perform pg_temp.seed_expenses();
  v_home := (select id from public.expenses where name = 'PRUEBA DR34b hogar');
  v_plocal := (select id from public.purchases where item_name = 'PRUEBA DR34b compra local');
  v_phome := (select id from public.purchases where item_name = 'PRUEBA DR34b compra hogar');
  perform pg_temp.as_api(v_uid);
  execute 'set local role authenticated';
  v_seen := (select count(*) from public.expenses where name like 'PRUEBA DR34b%') || ' '
         || (select count(*) from public.purchases where item_name like 'PRUEBA DR34b%');
  begin
    insert into public.expenses (scope, name, amount, frequency, start_date)
    values ('restaurante', 'PRUEBA DR34b nuevo', 5, 'mensual', current_date - 10)
    returning id into v_local;
  exception when insufficient_privilege then
    execute 'reset role';
    raise exception 'FALLA §3: con expenses.manage debía dar de alta un gasto del local';
  end;
  begin
    insert into public.expenses (scope, name, amount, frequency, start_date)
    values ('hogar', 'PRUEBA DR34b hogar nuevo', 5, 'mensual', current_date);
    execute 'reset role';
    raise exception 'FALLA §3: con expenses.manage no debía dar de alta un gasto del hogar';
  exception when insufficient_privilege then
    null;
  end;
  v_codes := pg_temp.code(public.end_expense(v_local, current_date)) || ' '
          || pg_temp.code(public.void_expense(v_local, 'PRUEBA motivo')) || ' '
          || pg_temp.code(public.end_expense(v_home, current_date)) || ' '
          || pg_temp.code(public.void_expense(v_home, 'PRUEBA motivo')) || ' '
          || pg_temp.code(public.register_purchase(jsonb_build_object('item_name', 'PRUEBA DR34b registrada',
               'quantity', 1, 'unit', 'unidad', 'unit_price', 1, 'scope', 'restaurante'), false)) || ' '
          || pg_temp.code(public.register_purchase(jsonb_build_object('item_name', 'PRUEBA DR34b registrada hogar',
               'quantity', 1, 'unit', 'unidad', 'unit_price', 1, 'scope', 'hogar'), false)) || ' '
          || pg_temp.code(public.void_purchase(v_plocal, 'PRUEBA motivo')) || ' '
          || pg_temp.code(public.void_purchase(v_phome, 'PRUEBA motivo'));
  v_days := (select count(*) from public.daily_points(current_date - 2, current_date));
  execute 'reset role';
  if v_seen <> '1 1' then
    raise exception 'FALLA §3: con expenses.manage debía ver el gasto y la compra del local, no los del hogar: %', v_seen;
  end if;
  if v_codes <> 'ok ok not_found not_found ok forbidden ok not_found' then
    raise exception 'FALLA §3: los gastos y compras del local sí, los del hogar no (cerrar, anular, registrar, anular compra): %', v_codes;
  end if;
  if v_days <> 3 then
    raise exception 'FALLA §3: con expenses.manage, daily_points debía devolver los tres días: %', v_days;
  end if;
  if (select voided_at from public.expenses where id = v_home) is not null
     or (select voided_at from public.purchases where id = v_phome) is not null then
    raise exception 'FALLA §3: el hogar no debía cambiar';
  end if;
  raise notice 'OK §3: quien administra los gastos lleva los del local; el hogar no existe para él';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) Sin el permiso de los gastos
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_uid   uuid := pg_temp.mk_staff(array['orders.view']);
  v_local uuid;
  v_codes text;
begin
  perform pg_temp.seed_expenses();
  v_local := (select id from public.expenses where name = 'PRUEBA DR34b local');
  perform pg_temp.as_api(v_uid);
  execute 'set local role authenticated';
  v_codes := pg_temp.code(public.end_expense(v_local, current_date)) || ' '
          || pg_temp.code(public.register_purchase(jsonb_build_object('item_name', 'PRUEBA DR34b ajena',
               'quantity', 1, 'unit', 'unidad', 'unit_price', 1, 'scope', 'restaurante'), false)) || ' '
          || (select count(*) from public.daily_points(current_date - 2, current_date))::text;
  execute 'reset role';
  if v_codes <> 'forbidden forbidden 0' then
    raise exception 'FALLA §4: sin expenses.manage no debía cambiar gastos, registrar compras ni sumarlas: %', v_codes;
  end if;
  raise notice 'OK §4: sin el permiso, los gastos no se tocan';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 5) D90 (F-325): el objetivo de producción es del inventario
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_menu  uuid := pg_temp.mk_staff(array['menu.manage']);
  v_inv   uuid := pg_temp.mk_staff(array['menu.manage', 'inventory.manage']);
  v_owner uuid := gen_random_uuid();
  v_dish  uuid;
  v_cat   text := (select key from public.menu_categories order by sort_order limit 1);
  v_msgs  text := '';
  v_msg   text;
begin
  insert into auth.users (id, email) values (v_owner, 'dr34b-dueno-' || v_owner || '@ci.test');
  update public.profiles set role = 'admin' where id = v_owner;
  v_dish := pg_temp.seed_menu();
  -- a) Sesión directa sin claims (la deja seed_menu): pasa.
  update public.menu_items set target_batch = 3 where id = v_dish;
  -- b) Solo menu.manage, como la API: el objetivo no (ni al crear un plato); el precio sí.
  perform pg_temp.as_api(v_menu);
  execute 'set local role authenticated';
  begin
    update public.menu_items set target_batch = 500 where id = v_dish;
    v_msgs := v_msgs || 'cambió ';
  exception when insufficient_privilege then
    get stacked diagnostics v_msg = message_text;
    v_msgs := v_msgs || case when v_msg like 'El objetivo de producción se cambia en Inventario%'
                             then 'objetivo ' else 'otro: ' || v_msg || ' ' end;
  end;
  begin
    insert into public.menu_items (name, category, price, target_batch) values ('PRUEBA D90 con objetivo', v_cat, 5, 10);
    v_msgs := v_msgs || 'nació';
  exception when insufficient_privilege then
    get stacked diagnostics v_msg = message_text;
    v_msgs := v_msgs || case when v_msg like 'El objetivo de producción se cambia en Inventario%'
                             then 'objetivo' else 'otro: ' || v_msg end;
  end;
  update public.menu_items set price = 9 where id = v_dish;
  insert into public.menu_items (name, category, price) values ('PRUEBA D90 sin objetivo', v_cat, 5);
  execute 'reset role';
  if v_msgs <> 'objetivo objetivo'
     or (select target_batch from public.menu_items where id = v_dish) <> 3
     or (select price from public.menu_items where id = v_dish) <> 9
     or not exists (select 1 from public.menu_items where name = 'PRUEBA D90 sin objetivo')
     or exists (select 1 from public.menu_items where name = 'PRUEBA D90 con objetivo') then
    raise exception 'FALLA §5b: con solo menu.manage, el objetivo no cambia y el precio sí: % (objetivo %, precio %)',
      v_msgs, (select target_batch from public.menu_items where id = v_dish),
      (select price from public.menu_items where id = v_dish);
  end if;
  -- c) Con inventory.manage, y como dueño, por la API: sí.
  perform pg_temp.as_api(v_inv);
  execute 'set local role authenticated';
  update public.menu_items set target_batch = 20 where id = v_dish;
  execute 'reset role';
  if (select target_batch from public.menu_items where id = v_dish) <> 20 then
    raise exception 'FALLA §5c: con inventory.manage el objetivo debía cambiar';
  end if;
  perform pg_temp.as_api(v_owner);
  execute 'set local role authenticated';
  update public.menu_items set target_batch = 25 where id = v_dish;
  execute 'reset role';
  if (select target_batch from public.menu_items where id = v_dish) <> 25 then
    raise exception 'FALLA §5c: el dueño cambia el objetivo';
  end if;
  raise notice 'OK §5: el objetivo de producción lo cambia quien lleva el inventario o el dueño; la carta, el precio';
end $$;
rollback;
