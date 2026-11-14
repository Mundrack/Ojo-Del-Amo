-- =====================================================================
-- Finanzas e Inventario con permisos (B9.1, DR34, primera parte; migración
-- 20261027120000) · pruebas como postgres (CI y npm run ci:local). Cada
-- bloque va en una transacción que se deshace. Las llamadas van como el rol
-- authenticated de la API, así que cuentan la RLS y los EXECUTE.
--
-- 1) Quien ve las finanzas (finance.view): las lecturas del negocio
--    responden (no forbidden), y lee gastos, compras, insumos y recetas del
--    local; el hogar no (F-150: ni sus gastos, ni sus compras, ni sus
--    totales por día).
-- 2) Sin ese permiso (solo ver pedidos): forbidden o vacío, y no lee nada.
-- 3) Quien ve el inventario (inventory.view): lee insumos, recetas y las
--    compras del local (no las del hogar, que son del dueño); no crea
--    insumos ni edita recetas.
-- 4) Quien lleva el inventario (inventory.manage): ve el inventario, crea
--    un insumo, cambia su mínimo y edita una receta; la cantidad sigue
--    cambiando solo por movimientos.
-- 5) Un cliente no ve ni cambia nada de esto.
-- 6) El dueño sí lee el hogar: sus gastos, sus compras y los totales.
-- =====================================================================
\set ON_ERROR_STOP on

-- Una persona del personal con esos permisos en todas las sucursales (como
-- un rol de la tabla de docs/25 §6.2), y sus claims de la API.
create or replace function pg_temp.mk_staff(p_keys text[]) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid(); v_role uuid; k text;
begin
  insert into auth.users (id, email) values (v_id, 'dr34-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA DR34', 'dr34-' || v_id || '@ci.test', 'active', false);
  insert into public.roles (name) values ('PRUEBA DR34 ' || v_id) returning id into v_role;
  foreach k in array p_keys loop
    insert into public.role_permissions (role_id, permission_key) values (v_role, k);
  end loop;
  insert into public.staff_roles (user_id, role_id, branch_id)
  select v_id, v_role, b.id from public.branches b where b.tenant_id = public.current_tenant_id();
  return v_id;
end $$;
create or replace function pg_temp.mk_client() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'dr34-cliente-' || v_id || '@ci.test');
  return v_id;
end $$;
create or replace function pg_temp.as_api(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal1')::text, true);
$$;
create or replace function pg_temp.code(p jsonb) returns text language sql as $$
  select case when p->>'ok' = 'true' then 'ok' else coalesce(p->>'error', 'sin_error') end;
$$;
-- El día de Quito: Finanzas cuenta los días en hora de Ecuador (docs/05) y
-- current_date es el de UTC, que desde las 19:00 de Quito ya es el de mañana.
create or replace function pg_temp.today() returns date language sql stable as $$
  select (now() at time zone 'America/Guayaquil')::date;
$$;
-- Lo que se siembra para leer: un gasto del local y uno del hogar, una
-- compra del local y una del hogar, un insumo y la receta de un plato con
-- ese insumo.
create or replace function pg_temp.seed() returns uuid language plpgsql as $$
declare v_item uuid;
begin
  perform set_config('request.jwt.claims', '', true);
  insert into public.expenses (scope, name, amount, frequency, start_date)
  values ('restaurante', 'PRUEBA DR34 gasto', 10, 'mensual', pg_temp.today()),
         ('hogar', 'PRUEBA DR34 gasto hogar', 7, 'mensual', pg_temp.today());
  insert into public.inventory_items (name, unit, quantity) values ('PRUEBA DR34 insumo', 'unidad', 0)
  returning id into v_item;
  insert into public.purchases (item_name, quantity, unit, unit_price, scope)
  values ('PRUEBA DR34 compra', 1, 'unidad', 2, 'restaurante'),
         ('PRUEBA DR34 hogar', 1, 'unidad', 3, 'hogar');
  insert into public.recipes (menu_item_id, inventory_item_id, quantity_needed)
  values ((select id from public.menu_items where is_active order by id limit 1), v_item, 1);
  return v_item;
end $$;
-- Lo que esa persona lee de lo sembrado, como la API: gastos, compras,
-- insumos y recetas.
create or replace function pg_temp.reads() returns text language plpgsql as $$
declare v text;
begin
  execute 'set local role authenticated';
  v := (select count(*) from public.expenses where name = 'PRUEBA DR34 gasto') || ' '
    || (select count(*) from public.purchases where item_name like 'PRUEBA DR34%') || ' '
    || (select count(*) from public.inventory_items where name = 'PRUEBA DR34 insumo') || ' '
    || (select count(*) from public.recipes r join public.inventory_items i on i.id = r.inventory_item_id
         where i.name = 'PRUEBA DR34 insumo');
  execute 'reset role';
  return v;
end $$;
-- Lo del hogar que esa persona lee, como la API: gastos y compras (F-150).
create or replace function pg_temp.household_reads() returns text language plpgsql as $$
declare v text;
begin
  execute 'set local role authenticated';
  v := (select count(*) from public.expenses where name = 'PRUEBA DR34 gasto hogar') || ' '
    || (select count(*) from public.purchases where item_name = 'PRUEBA DR34 hogar');
  execute 'reset role';
  return v;
end $$;
-- Las cinco lecturas de Finanzas que pedían is_admin(), como la API: el
-- código de cada una (las de filas, «ok» si devuelven el día sembrado).
create or replace function pg_temp.finance_codes() returns text language plpgsql as $$
declare v text;
begin
  execute 'set local role authenticated';
  v := (case when (select count(*) from public.daily_points(pg_temp.today() - 2, pg_temp.today())) = 3
             then 'ok' else 'vacio' end) || ' '
    || (case when exists (select 1 from public.household_purchase_totals(pg_temp.today(), pg_temp.today()) where total >= 3)
             then 'ok' else 'vacio' end) || ' '
    || pg_temp.code(public.finance_day_detail(pg_temp.today())) || ' '
    || pg_temp.code(public.finance_range_breakdown(pg_temp.today() - 7, pg_temp.today())) || ' '
    || pg_temp.code(public.delivery_costs(pg_temp.today() - 7, pg_temp.today()));
  execute 'reset role';
  return v;
end $$;

-- ---------------------------------------------------------------------
-- 1) Quien ve las finanzas
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_uid uuid := pg_temp.mk_staff(array['finance.view']);
  v     text;
begin
  perform pg_temp.seed();
  perform pg_temp.as_api(v_uid);
  v := pg_temp.finance_codes();
  if v <> 'ok vacio ok ok ok' then
    raise exception 'FALLA §1: con finance.view, las lecturas del negocio debían responder (diario, día, desglose, envíos) y el hogar por día quedar vacío (F-150): %', v;
  end if;
  v := pg_temp.reads();
  if v <> '1 1 1 1' then
    raise exception 'FALLA §1: con finance.view debía leer el gasto, la compra del local, el insumo y su receta: %', v;
  end if;
  v := pg_temp.household_reads();
  if v <> '0 0' then
    raise exception 'FALLA §1: con finance.view no debía leer el gasto ni la compra del hogar (F-150): %', v;
  end if;
  raise notice 'OK §1: quien ve las finanzas abre las lecturas del negocio y lee lo del local; el hogar no (F-150)';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) Sin el permiso
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_uid uuid := pg_temp.mk_staff(array['orders.view']);
  v     text;
begin
  perform pg_temp.seed();
  perform pg_temp.as_api(v_uid);
  v := pg_temp.finance_codes();
  if v <> 'vacio vacio forbidden forbidden forbidden' then
    raise exception 'FALLA §2: sin finance.view, Finanzas debía quedar cerrada: %', v;
  end if;
  v := pg_temp.reads();
  if v <> '0 0 0 0' then
    raise exception 'FALLA §2: sin permiso no debía leer gastos, compras, insumos ni recetas: %', v;
  end if;
  raise notice 'OK §2: sin el permiso, Finanzas responde forbidden o vacío y no se lee nada';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) Quien ve el inventario
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_uid  uuid := pg_temp.mk_staff(array['inventory.view']);
  v_item uuid;
  v      text;
  v_r    jsonb;
begin
  v_item := pg_temp.seed();
  perform pg_temp.as_api(v_uid);
  v := pg_temp.reads();
  if v <> '0 1 1 1' then
    raise exception 'FALLA §3: con inventory.view debía leer la compra del local (no la del hogar), el insumo y su receta, y no los gastos: %', v;
  end if;
  execute 'set local role authenticated';
  begin
    insert into public.inventory_items (name, unit) values ('PRUEBA DR34 nuevo', 'unidad');
    raise exception 'FALLA §3: con inventory.view no debía crear un insumo';
  exception when insufficient_privilege then
    null;
  end;
  v_r := public.set_recipe((select id from public.menu_items where is_active order by id limit 1), 0,
                           jsonb_build_array(jsonb_build_object('inventory_item_id', v_item, 'quantity_needed', 2)));
  execute 'reset role';
  if pg_temp.code(v_r) <> 'forbidden' then
    raise exception 'FALLA §3: con inventory.view no debía editar recetas: %', v_r;
  end if;
  raise notice 'OK §3: quien ve el inventario lo lee (y las compras del local, no las del hogar), sin crear insumos ni editar recetas';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) Quien lleva el inventario
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_uid  uuid := pg_temp.mk_staff(array['inventory.manage']);
  v_item uuid;
  v_new  uuid;
  v_dish uuid := (select id from public.menu_items where is_active order by id limit 1);
  v_val  jsonb;
  v_list jsonb;
  v_r    jsonb;
begin
  v_item := pg_temp.seed();
  perform pg_temp.as_api(v_uid);
  execute 'set local role authenticated';
  v_val := public.inventory_valuation();
  v_list := public.inventory_movements_list('{}'::jsonb);
  begin
    insert into public.inventory_items (name, unit) values ('PRUEBA DR34 nuevo', 'unidad') returning id into v_new;
  exception when insufficient_privilege then
    raise exception 'FALLA §4: con inventory.manage debía crear un insumo (la RLS lo frenó)';
  end;
  update public.inventory_items set min_quantity = 5 where id = v_new;
  begin
    update public.inventory_items set quantity = 99 where id = v_new;
    raise exception 'FALLA §4: la cantidad no debía cambiar sin un movimiento';
  exception when check_violation then
    null;
  end;
  v_r := public.set_recipe(v_dish, 0,
           jsonb_build_array(jsonb_build_object('inventory_item_id', v_item, 'quantity_needed', 2)));
  execute 'reset role';
  if pg_temp.code(v_val) <> 'ok' or pg_temp.code(v_list) <> 'ok' then
    raise exception 'FALLA §4: con inventory.manage debía ver el inventario y sus movimientos: % / %',
      pg_temp.code(v_val), pg_temp.code(v_list);
  end if;
  if (select min_quantity from public.inventory_items where id = v_new) is distinct from 5
     or (select quantity from public.inventory_items where id = v_new) <> 0 then
    raise exception 'FALLA §4: con inventory.manage debía crear el insumo y cambiar su mínimo (sin tocar la cantidad)';
  end if;
  if pg_temp.code(v_r) <> 'ok'
     or not exists (select 1 from public.recipes where menu_item_id = v_dish and inventory_item_id = v_item
                     and quantity_needed = 2) then
    raise exception 'FALLA §4: con inventory.manage debía editar la receta: %', v_r;
  end if;
  raise notice 'OK §4: quien lleva el inventario lo ve, crea insumos, cambia el mínimo y edita recetas; la cantidad, solo por movimientos';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 5) Un cliente
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_uid uuid := pg_temp.mk_client();
  v     text;
  v_r   jsonb;
begin
  perform pg_temp.seed();
  perform pg_temp.as_api(v_uid);
  v := pg_temp.finance_codes() || ' ' || pg_temp.reads();
  execute 'set local role authenticated';
  v_r := public.inventory_valuation();
  execute 'reset role';
  if v <> 'vacio vacio forbidden forbidden forbidden 0 0 0 0' or pg_temp.code(v_r) <> 'forbidden' then
    raise exception 'FALLA §5: un cliente no debía ver nada de Finanzas ni del inventario: % / %', v, v_r;
  end if;
  raise notice 'OK §5: un cliente no ve nada de Finanzas ni del inventario';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 6) El dueño
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_uid uuid := gen_random_uuid();
  v     text;
begin
  insert into auth.users (id, email) values (v_uid, 'dr34-dueno-' || v_uid || '@ci.test');
  update public.profiles set role = 'admin' where id = v_uid;
  perform pg_temp.seed();
  perform pg_temp.as_api(v_uid);
  v := pg_temp.household_reads() || ' ' || split_part(pg_temp.finance_codes(), ' ', 2);
  if v <> '1 1 ok' then
    raise exception 'FALLA §6: el dueño debía leer el gasto, la compra y el total por día del hogar: %', v;
  end if;
  raise notice 'OK §6: el dueño lee el hogar (gastos, compras y totales por día)';
end $$;
rollback;
