-- =====================================================================
-- P5 · 3.5 (d)(e) Corregir un plato y dar una cortesía · pruebas como
-- postgres (CI; migración 20261016050000). Cada bloque va en una
-- transacción que se deshace.
--
-- 1) Rehacer: lo que usa una línea es lo mismo que descontó create_order
--    (C2); en «nueva» no se rehace; personal sin permiso, no; contraseña
--    vieja, no. Rehacer 1 de 2 deja la merma de una receta, el pedido en
--    preparación, el total igual y el ajuste pendiente; entregar lo cierra;
--    rehacer lo entregado lo devuelve a la cocina. Sin stock, no cambia nada.
-- 2) Cortesía: en «nueva» no; desde la preparación, línea a 0 «cortesia»,
--    el insumo sale como «cortesia», no se factura y Finanzas la muestra
--    aparte; un domicilio entregado ya no; en el local, ya servido, sí (y
--    vuelve a la cocina). Pérdidas de servicio en el asiento del día.
-- 3) F-45: nadie cambia ni borra las líneas de un pedido por la API.
-- 4) F-47: los montos de un pedido tampoco (el estado sí).
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_owner(p_uid uuid, p_session uuid, p_age int) returns void
language sql as $$
  select set_config('request.jwt.claims',
    jsonb_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal1', 'session_id', p_session,
      'amr', jsonb_build_array(jsonb_build_object('method', 'password',
                                                   'timestamp', floor(extract(epoch from now())) - p_age)))::text,
    true);
$$;
create or replace function pg_temp.nobody() returns void language sql as $$
  select set_config('request.jwt.claims', '', true);
$$;
create or replace function pg_temp.mk_owner() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'ajustes-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
create or replace function pg_temp.mk_staff(p_keys text[]) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid(); v_role uuid; k text;
begin
  insert into auth.users (id, email) values (v_id, 'ajustes-staff-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA personal', 'ajustes-staff-' || v_id || '@ci.test', 'active', false);
  insert into public.roles (name) values ('PRUEBA rol ' || v_id) returning id into v_role;
  foreach k in array p_keys loop
    insert into public.role_permissions (role_id, permission_key) values (v_role, k);
  end loop;
  insert into public.staff_roles (user_id, role_id, branch_id)
  values (v_id, v_role, (select id from public.branches where is_default));
  return v_id;
end $$;
create or replace function pg_temp.sess(p_uid uuid) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.sessions (id, user_id, created_at, updated_at, aal) values (v_id, p_uid, now(), now(), 'aal1');
  return v_id;
end $$;
-- Un plato activo con precio y sin receta, al que se le pone una receta de
-- prueba (0,5 de un insumo con 10 en stock a 2,00).
create or replace function pg_temp.dish_with_recipe() returns jsonb language plpgsql as $$
declare v_dish uuid; v_item uuid;
begin
  select m.id into v_dish from public.menu_items m
   where m.is_active and m.price > 0
     and not exists (select 1 from public.recipes r where r.menu_item_id = m.id)
   order by m.price, m.id limit 1;
  if v_dish is null then
    -- La siembra de B5 pone recetas a toda la carta: uno de prueba, que se deshace.
    insert into public.menu_items (name, category, price, is_active)
    values ('PRUEBA plato P5', (select category from public.menu_items where is_active order by id limit 1), 4.50, true)
    returning id into v_dish;
  end if;
  insert into public.inventory_items (name, unit, quantity, avg_cost)
  values ('PRUEBA insumo P5', 'kg', 10, 2) returning id into v_item;
  insert into public.recipes (menu_item_id, inventory_item_id, quantity_needed) values (v_dish, v_item, 0.5);
  return jsonb_build_object('dish', v_dish, 'item', v_item);
end $$;
create or replace function pg_temp.correct(p_order uuid, p_line uuid, p_qty int, p_code text default 'wrong_dish')
returns jsonb language sql as $$
  select public.correct_order_item(jsonb_build_object('order_id', p_order, 'item_id', p_line,
                                                     'quantity', p_qty, 'reason_code', p_code));
$$;
create or replace function pg_temp.courtesy(p_order uuid, p_dish uuid, p_qty int default 1)
returns jsonb language sql as $$
  select public.add_courtesy_item(jsonb_build_object('order_id', p_order, 'menu_item_id', p_dish,
                                                     'quantity', p_qty, 'reason_code', 'regular_customer'));
$$;
create or replace function pg_temp.stock(p_item uuid) returns numeric language sql as $$
  select quantity from public.inventory_items where id = p_item;
$$;

-- 1) Rehacer un plato
begin;
do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  v_sess  uuid := pg_temp.sess(v_owner);
  v_staff uuid := pg_temp.mk_staff(array['orders.view', 'orders.update_status']);
  v_staff_sess uuid;
  v_set   jsonb := pg_temp.dish_with_recipe();
  v_item  uuid := (v_set->>'item')::uuid;
  v_order uuid;
  v_line  uuid;
  v_total numeric;
  v_r     jsonb;
begin
  v_staff_sess := pg_temp.sess(v_staff);
  perform pg_temp.as_owner(v_owner, v_sess, 0);
  v_r := public.create_order(jsonb_build_object('customer_name', 'PRUEBA ajustes', 'order_type', 'para_llevar',
           'payment_method', 'efectivo'),
         jsonb_build_array(jsonb_build_object('menu_item_id', v_set->>'dish', 'quantity', 2)));
  v_order := (v_r->>'order_id')::uuid;
  if v_order is null then raise exception '1) no se creó el pedido: %', v_r; end if;
  select id into v_line from public.order_items where order_id = v_order;
  v_total := (select total from public.orders where id = v_order);

  -- C2: la regla de order_line_stock_needs es la de create_order.
  if (select (stock_consumed->>v_item::text)::numeric from public.orders where id = v_order)
     is distinct from (select needed from public.order_line_stock_needs(v_line, 2) where inventory_item_id = v_item) then
    raise exception '1) C2: lo de la línea no coincide con lo que descontó create_order';
  end if;
  raise notice '1) C2: lo que usa una línea es lo que descontó create_order · ok';

  v_r := pg_temp.correct(v_order, v_line, 1);
  if v_r->>'error' <> 'invalid_state' then raise exception '1) en «nueva» no se rehace: %', v_r; end if;
  perform pg_temp.nobody();
  update public.orders set status = 'preparando' where id = v_order;

  perform pg_temp.as_owner(v_staff, v_staff_sess, 0);
  v_r := pg_temp.correct(v_order, v_line, 1);
  if v_r->>'error' <> 'forbidden' then raise exception '1) sin orders.adjust no se rehace: %', v_r; end if;
  perform pg_temp.as_owner(v_owner, v_sess, 900);
  v_r := pg_temp.correct(v_order, v_line, 1);
  if v_r->>'error' <> 'password_required' then raise exception '1) con contraseña vieja no: %', v_r; end if;
  perform pg_temp.as_owner(v_owner, v_sess, 0);
  v_r := pg_temp.correct(v_order, v_line, 3);
  if v_r->>'error' <> 'invalid_input' then raise exception '1) no se rehacen más de los que hay: %', v_r; end if;
  raise notice '1) en «nueva», sin permiso, con contraseña vieja o de más: no · ok';

  v_r := pg_temp.correct(v_order, v_line, 1);
  if v_r->>'ok' <> 'true' then raise exception '1) rehacer 1 de 2: %', v_r; end if;
  if pg_temp.stock(v_item) <> 10 - 1.0 - 0.5
     or not exists (select 1 from public.inventory_movements m where m.order_id = v_order
                     and m.inventory_item_id = v_item and m.kind = 'merma' and m.quantity = -0.5)
     or (select status from public.orders where id = v_order) <> 'preparando'
     or (select total from public.orders where id = v_order) <> v_total
     or (select count(*) from public.order_adjustments
          where order_id = v_order and kind = 'remake' and status = 'pendiente' and cost = 1.00 and quantity = 1) <> 1
     or not exists (select 1 from public.order_events where order_id = v_order and event = 'ajuste'
                     and reason_code = 'wrong_dish') then
    raise exception '1) rehacer 1 de 2: la merma de una receta, en preparación, el total igual, el ajuste';
  end if;
  raise notice '1) rehacer 1 de 2: merma de una receta, el pedido en preparación y el total igual · ok';

  perform pg_temp.nobody();
  update public.orders set status = 'retirada' where id = v_order;
  update public.orders set status = 'entregado' where id = v_order;
  if exists (select 1 from public.order_adjustments where order_id = v_order and status = 'pendiente') then
    raise exception '1) al salir el pedido, el rehacer se cierra';
  end if;
  perform pg_temp.as_owner(v_owner, v_sess, 0);
  v_r := pg_temp.correct(v_order, v_line, 2, 'quality');
  if v_r->>'ok' <> 'true' or (select status from public.orders where id = v_order) <> 'preparando' then
    raise exception '1) rehacer lo entregado lo devuelve a la cocina: %', v_r;
  end if;
  raise notice '1) al salir se cierra; rehacer lo entregado lo devuelve a la cocina · ok';

  -- El stock solo cambia por movimientos (inventory_quantity_guard): la
  -- prueba abre esa llave para dejarlo casi en cero.
  perform set_config('ojo.stock_move', 'on', true);
  update public.inventory_items set quantity = 0.1 where id = v_item;
  perform set_config('ojo.stock_move', 'off', true);
  v_r := pg_temp.correct(v_order, v_line, 1);
  if v_r->>'error' <> 'out_of_stock'
     or (select count(*) from public.order_adjustments where order_id = v_order) <> 2 then
    raise exception '1) sin stock no se rehace ni deja ajuste: %', v_r;
  end if;
  raise notice '1) sin stock no se rehace y no cambia nada · ok';
end $$;
rollback;

-- 2) Dar una cortesía
begin;
do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  v_sess  uuid := pg_temp.sess(v_owner);
  v_set   jsonb := pg_temp.dish_with_recipe();
  v_item  uuid := (v_set->>'item')::uuid;
  v_dish  uuid := (v_set->>'dish')::uuid;
  v_order uuid;
  v_far   uuid;
  v_local uuid;
  v_total numeric;
  v_r     jsonb;
  v_month date := date_trunc('month', (now() at time zone 'America/Guayaquil'))::date;
  v_day   jsonb;
begin
  perform pg_temp.nobody();
  insert into public.orders (customer_name, order_type, payment_method, status, subtotal, total)
  values ('PRUEBA cortesía', 'para_llevar', 'efectivo', 'nueva', 5, 5) returning id into v_order;
  insert into public.order_items (order_id, menu_item_id, name, quantity, unit_price, subtotal)
  values (v_order, v_dish, 'PRUEBA plato', 1, 5, 5);
  v_total := 5;
  perform pg_temp.as_owner(v_owner, v_sess, 0);
  v_r := pg_temp.courtesy(v_order, v_dish);
  if v_r->>'error' <> 'invalid_state' then raise exception '2) en «nueva» no hay cortesía: %', v_r; end if;

  perform pg_temp.nobody();
  update public.orders set status = 'preparando' where id = v_order;
  perform pg_temp.as_owner(v_owner, v_sess, 0);
  v_r := pg_temp.courtesy(v_order, v_dish);
  if v_r->>'ok' <> 'true' then raise exception '2) la cortesía: %', v_r; end if;
  if not exists (select 1 from public.order_items where order_id = v_order and line_kind = 'cortesia'
                  and subtotal = 0 and unit_price = 0 and quantity = 1)
     or not exists (select 1 from public.inventory_movements m where m.order_id = v_order
                     and m.inventory_item_id = v_item and m.kind = 'cortesia' and m.quantity = -0.5)
     or (select total from public.orders where id = v_order) <> v_total
     or (select count(*) from public.order_tax_lines(v_order, (now() at time zone 'America/Guayaquil')::date)) <> 1
     or (select count(*) from public.order_adjustments where order_id = v_order and kind = 'courtesy' and cost = 1.00) <> 1 then
    raise exception '2) cortesía: línea a 0, insumo «cortesia», sin factura, el ajuste';
  end if;
  raise notice '2) la cortesía: línea a 0, su insumo como «cortesia», no se factura · ok';

  v_r := public.finance_pnl(v_month, (v_month + interval '1 month - 1 day')::date);
  if coalesce((v_r->'months'->0->>'courtesies')::numeric, 0) < 1.00 then
    raise exception '2) Finanzas debía mostrar las cortesías aparte: %', v_r->'months'->0;
  end if;
  -- El asiento del costo del día existe solo con inventario perpetuo.
  update public.accounting_settings set inventory_method = 'perpetual'
   where tenant_id = public.current_tenant_id();
  v_day := public.acct_inventory_day_target((now() at time zone 'America/Guayaquil')::date::text);
  perform pg_temp.nobody();
  if (select coalesce(sum((l->>'amt')::numeric), 0) from jsonb_array_elements(v_day->'lines') l
       where l->>'key' = 'service_losses') < 1.00 then
    raise exception '2) la cortesía va a pérdidas de servicio en el asiento del día: %', v_day->'lines';
  end if;
  raise notice '2) Finanzas la muestra aparte y el asiento la manda a pérdidas de servicio · ok';

  insert into public.orders (customer_name, order_type, payment_method, status, subtotal, total, address)
  values ('PRUEBA cortesía', 'domicilio', 'efectivo', 'entregado', 5, 5, 'PRUEBA calle') returning id into v_far;
  insert into public.orders (customer_name, order_type, payment_method, status, subtotal, total)
  values ('PRUEBA cortesía', 'restaurante', 'efectivo', 'entregado', 5, 5) returning id into v_local;
  perform pg_temp.as_owner(v_owner, v_sess, 0);
  v_r := pg_temp.courtesy(v_far, v_dish);
  if v_r->>'error' <> 'invalid_state' then raise exception '2) un domicilio entregado ya no: %', v_r; end if;
  v_r := pg_temp.courtesy(v_local, v_dish);
  if v_r->>'ok' <> 'true' or (select status from public.orders where id = v_local) <> 'preparando' then
    raise exception '2) en el local, ya servido, sí y vuelve a la cocina: %', v_r;
  end if;
  raise notice '2) un domicilio entregado no; en el local ya servido sí (vuelve a la cocina) · ok';
end $$;
rollback;

-- 3) F-45: las líneas de un pedido no se cambian ni se borran por la API
begin;
do $$
begin
  if has_table_privilege('authenticated', 'public.order_items', 'UPDATE')
     or has_table_privilege('authenticated', 'public.order_items', 'DELETE')
     or has_table_privilege('authenticated', 'public.order_adjustments', 'INSERT')
     or has_table_privilege('authenticated', 'public.order_adjustments', 'UPDATE')
     or has_table_privilege('authenticated', 'public.order_adjustments', 'DELETE')
     or has_table_privilege('anon', 'public.order_adjustments', 'SELECT') then
    raise exception '3) F-45: la API no cambia líneas ni ajustes';
  end if;
  raise notice '3) F-45: nadie cambia ni borra las líneas ni los ajustes por la API · ok';
end $$;
rollback;

-- 4) F-47: los montos de un pedido no se cambian por la API, tampoco el
--    dueño (42501); el estado sí (la cocina lo avanza por la API).
begin;
create temp table t_amounts (owner uuid, sess uuid, ord uuid);
do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  v_order uuid;
begin
  perform pg_temp.nobody();
  insert into public.orders (customer_name, order_type, payment_method, status, subtotal, total)
  values ('PRUEBA montos', 'para_llevar', 'efectivo', 'nueva', 5, 5) returning id into v_order;
  insert into t_amounts values (v_owner, pg_temp.sess(v_owner), v_order);
end $$;
grant select on t_amounts to authenticated;
select pg_temp.as_owner(owner, sess, 30) from t_amounts;
set local role authenticated;
do $$
begin
  update public.orders set total = 0.01, subtotal = 0.01 where id = (select ord from t_amounts);
  raise exception '4) F-47: cambiar el total por la API debía dar 42501';
exception when insufficient_privilege then
  raise notice '4) F-47: el dueño no cambia los montos de un pedido por la API (42501) · ok';
end $$;
do $$
begin
  update public.orders set status = 'preparando' where id = (select ord from t_amounts);
  if (select status from public.orders where id = (select ord from t_amounts)) <> 'preparando' then
    raise exception '4) el estado sí se avanza por la API';
  end if;
  raise notice '4) el estado sí se avanza por la API · ok';
end $$;
reset role;
rollback;
