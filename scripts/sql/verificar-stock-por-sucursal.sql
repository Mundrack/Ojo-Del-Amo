-- =====================================================================
-- Stock por sucursal (D117, migraciones 20261104120000 y 20261104125000,
-- docs/02) · pruebas como postgres (CI). Cada bloque va en una transacción
-- que se deshace. Se arma una segunda sucursal (y, donde hace falta, una
-- segunda entidad legal) dentro de cada bloque: la base del dueño tiene una.
--
-- 0) La migración: cada insumo tiene su saldo (la suma de sus sucursales es
--    su cantidad y su promedio ponderado es el de la caché), cada
--    movimiento tiene sucursal y la RLS de los saldos está encendida.
-- 1) Con una sola sucursal, lo de antes: dos compras (2,00 y 3,00 dan
--    2,50), una venta, cancelar y reactivar, anular con merma, una cortesía,
--    un plato rehecho, una reserva aplazada que pasa a cocina, un ajuste, una
--    merma y anular una compra dejan las cifras de la v3; el asiento del día
--    es el de la v4 y la valoración, la de la v3.
-- 2) Con dos sucursales: la venta en B sin stock da out_of_stock aunque la
--    principal tenga; trasladar 5 deja el total igual, B en 5 al promedio de
--    la principal y dos patas «traslado» con el mismo transfer_id; la venta
--    en B sale de B y su cancelación vuelve a B; una compra en B a 4,00 no
--    mueve el promedio de la principal; el ajuste a lo contado en B se mide
--    contra B; anular la compra de B baja B; al agregar platos manda la
--    sucursal de la orden (parte 20).
-- 3) Las lecturas: agotado y porciones por sucursal; la valoración, el
--    libro, la producción posible y la compra sugerida por sucursal.
-- 4) El asiento del día por sucursal y por entidad: cada sucursal saca su
--    inventario, el traslado suma 0 y la otra entidad tiene su propio
--    asiento (con su id «fecha:entidad»).
-- 5) Las reglas del traslado: entre dos RUC invalid_state, sin permiso en
--    el destino forbidden, motivo corto o la misma sucursal invalid_input,
--    destino cerrado o insumo archivado invalid_state.
-- 6) Los permisos por sucursal: con inventory.manage solo en B ajusta B, la
--    principal le da forbidden y la RLS y las lecturas le muestran solo B;
--    con expenses.manage solo en B compra en B y no en la principal.
-- 7) No se cierra una sucursal con stock.
-- 8) La puerta de mantenimiento (ojo.stock_move) mueve la principal y no
--    deja el total por debajo de lo que tienen las demás.
-- 9) El mínimo de una sucursal se valida antes de guardar (el tope de
--    numeric(12,3) y la sucursal cerrada, invalid_input) y «Nueva compra»
--    ofrece las sucursales donde la sesión puede comprar
--    (my_purchase_branches).
-- Sin las migraciones, 0) a 9) fallan (la tabla y las funciones nuevas no
-- existen o la respuesta es la de antes).
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
$$;
create or replace function pg_temp.mk_admin() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'k1adm-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- Una persona del personal con un rol propio con esos permisos en una
-- sucursal (null = todo el negocio), con el acuerdo de confidencialidad.
create or replace function pg_temp.mk_member(p_keys text[], p_branch uuid) returns uuid
language plpgsql as $$
declare v_id uuid := gen_random_uuid(); v_role uuid; k text;
begin
  insert into auth.users (id, email) values (v_id, 'k1suc-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA K1', 'k1suc-' || v_id || '@ci.test', 'active', false);
  insert into public.roles (name) values ('PRUEBA K1 ' || v_id) returning id into v_role;
  foreach k in array p_keys loop
    insert into public.role_permissions (role_id, permission_key) values (v_role, k);
  end loop;
  insert into public.staff_roles (user_id, role_id, branch_id) values (v_id, v_role, p_branch);
  insert into public.confidentiality_agreements (user_id, version)
  values (v_id, (select value #>> '{}' from public.app_settings where key = 'confidentiality_version'));
  return v_id;
end $$;
-- Una sucursal abierta con su caja «pos» activa, en una entidad (null = la de la principal).
create or replace function pg_temp.mk_branch(p_name text, p_entity uuid) returns uuid
language plpgsql as $$
declare v_id uuid;
begin
  insert into public.branches (legal_entity_id, name, status, web_orders)
  values (coalesce(p_entity, (select legal_entity_id from public.branches where is_default limit 1)),
          p_name, 'active', true)
  returning id into v_id;
  insert into public.cash_registers (branch_id, name, kind, active) values (v_id, p_name || ' caja', 'pos', true);
  return v_id;
end $$;
-- Un insumo con ese stock y ese costo (la apertura lo deja en la principal)
-- y un plato de la carta que lleva 1 de él.
create or replace function pg_temp.mk_item(p_name text, p_qty numeric, p_cost numeric) returns uuid
language plpgsql as $$
declare v_id uuid;
begin
  insert into public.inventory_items (name, unit, quantity, avg_cost, category)
  values (p_name, 'kg', p_qty, p_cost, 'otros') returning id into v_id;
  return v_id;
end $$;
create or replace function pg_temp.mk_dish(p_item uuid) returns uuid language plpgsql as $$
declare v_id uuid;
begin
  insert into public.menu_items (name, category, price, is_active)
  values ('PRUEBA K1 plato ' || left(p_item::text, 8),
          (select c.key from public.menu_categories c where not c.is_addon and not c.reservation_only
            order by c.sort_order, c.key limit 1), 6.00, true)
  returning id into v_id;
  insert into public.recipes (menu_item_id, inventory_item_id, quantity_needed) values (v_id, p_item, 1);
  return v_id;
end $$;
create or replace function pg_temp.order_in(p_branch uuid, p_dish uuid, p_qty int) returns jsonb
language sql as $$
  select public.create_order(
    jsonb_build_object('customer_name', 'PRUEBA K1', 'order_type', 'para_llevar', 'payment_method', 'efectivo')
      || case when p_branch is null then '{}'::jsonb else jsonb_build_object('branch_id', p_branch) end,
    jsonb_build_array(jsonb_build_object('menu_item_id', p_dish, 'quantity', p_qty)));
$$;
create or replace function pg_temp.qty(p_item uuid, p_branch uuid) returns numeric language sql as $$
  select coalesce((select quantity from public.inventory_stock
                    where inventory_item_id = p_item and branch_id = p_branch), 0);
$$;
create or replace function pg_temp.avg(p_item uuid, p_branch uuid) returns numeric language sql as $$
  select avg_cost from public.inventory_stock where inventory_item_id = p_item and branch_id = p_branch;
$$;
create or replace function pg_temp.main() returns uuid language sql as $$
  select id from public.branches where is_default limit 1;
$$;

-- ---------------------------------------------------------------------
-- 0) La migración.
-- ---------------------------------------------------------------------
begin;
do $$
declare v_bad int;
begin
  select count(*) into v_bad
    from public.inventory_items i
    left join lateral (select sum(s.quantity) as q,
                              round(sum(s.quantity * s.avg_cost) / nullif(sum(s.quantity), 0), 4) as a
                         from public.inventory_stock s where s.inventory_item_id = i.id) t on true
   where coalesce(t.q, 0) <> i.quantity or (t.q > 0 and t.a <> i.avg_cost);
  if v_bad > 0 then
    raise exception 'FALLA 0a: % insumo(s) cuyo total o promedio no es la suma de sus sucursales', v_bad;
  end if;
  if exists (select 1 from public.inventory_movements where branch_id is null)
     or exists (select 1 from public.inventory_movements where (kind = 'traslado') <> (transfer_id is not null)) then
    raise exception 'FALLA 0b: un movimiento sin sucursal o un traslado sin su transfer_id';
  end if;
  if not (select relrowsecurity from pg_class where oid = 'public.inventory_stock'::regclass)
     or has_table_privilege('authenticated', 'public.inventory_stock', 'insert')
     or has_table_privilege('authenticated', 'public.inventory_stock', 'update')
     or has_table_privilege('anon', 'public.inventory_stock', 'select') then
    raise exception 'FALLA 0c: inventory_stock nace con RLS y solo lectura para authenticated';
  end if;
  if (select count(*) from pg_proc where proname = 'inventory_apply' and pronamespace = 'public'::regnamespace) <> 1 then
    raise exception 'FALLA 0d: debía quedar una sola inventory_apply';
  end if;
  raise notice 'OK 0: cada insumo tiene sus saldos por sucursal y cada movimiento su sucursal';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 1) Con una sola sucursal, las cifras de antes.
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_main  uuid := pg_temp.main();
  v_item  uuid;
  v_dish  uuid;
  v_p1    jsonb;
  v_p2    jsonb;
  v_o1    uuid;
  v_o2    uuid;
  v_o3    uuid;
  v_res   uuid;
  v_r     jsonb;
  v_got   text;
  v_want  text;
begin
  perform pg_temp.as_user(pg_temp.mk_admin());
  v_item := pg_temp.mk_item('PRUEBA K1 uno', 0, 0);
  v_dish := pg_temp.mk_dish(v_item);
  v_p1 := public.register_purchase(jsonb_build_object('item_name', 'PRUEBA K1 uno', 'inventory_item_id', v_item,
            'quantity', 10, 'unit', 'kg', 'unit_price', 2));
  v_p2 := public.register_purchase(jsonb_build_object('item_name', 'PRUEBA K1 uno', 'inventory_item_id', v_item,
            'quantity', 10, 'unit', 'kg', 'unit_price', 3));
  if (v_p2->>'avg_cost')::numeric <> 2.5 then
    raise exception 'FALLA 1a: dos compras de 10 a 2,00 y 3,00 debían dar 2,50: %', v_p2;
  end if;
  v_o1 := (pg_temp.order_in(null, v_dish, 2)->>'order_id')::uuid;
  update public.orders set status = 'cancelada' where id = v_o1;
  update public.orders set status = 'nueva' where id = v_o1;
  v_o2 := (pg_temp.order_in(null, v_dish, 1)->>'order_id')::uuid;
  update public.orders set status = 'preparando' where id = v_o2;
  perform public.order_void_waste(o, 'other') from public.orders o where o.id = v_o2;
  v_o3 := (pg_temp.order_in(null, v_dish, 1)->>'order_id')::uuid;
  perform public.order_take_stock(v_o3, 'cortesia', jsonb_build_object(v_item::text, 1), 'Cortesía K1');
  perform public.order_take_stock(v_o3, 'merma', jsonb_build_object(v_item::text, 0.5), 'Rehecho K1');
  v_r := public.create_order(jsonb_build_object('customer_name', 'PRUEBA K1 reserva', 'order_type', 'reserva',
           'payment_method', 'transferencia', 'reservation_at', now() + interval '20 days', 'people_count', 2),
         jsonb_build_array(jsonb_build_object('menu_item_id', v_dish, 'quantity', 3)));
  v_res := (v_r->>'order_id')::uuid;
  update public.orders set status = 'preparando' where id = v_res;
  perform public.adjust_stock(jsonb_build_object('id', v_item, 'quantity', 10, 'reason', 'Conteo K1'));
  perform public.adjust_stock(jsonb_build_object('id', v_item, 'kind', 'merma', 'quantity', 1, 'reason', 'Se dañó K1'));
  v_r := public.void_purchase((v_p1->>'purchase_id')::uuid, 'Anulación K1');
  -- Las cifras de la v3 (ensayadas sin las migraciones el 4-nov).
  select string_agg(format('%s %s %s %s %s', m.kind, m.quantity, m.unit_cost, m.balance_after, m.avg_cost_after),
                    ' | ' order by m.id)
    into v_got
    from public.inventory_movements m where m.inventory_item_id = v_item;
  v_want := 'compra 10.000 2.0000 10.000 2.0000 | compra 10.000 3.0000 20.000 2.5000 | '
         || 'venta -2.000 2.5000 18.000 2.5000 | devolucion 2.000 2.5000 20.000 2.5000 | '
         || 'venta -2.000 2.5000 18.000 2.5000 | venta -1.000 2.5000 17.000 2.5000 | '
         || 'devolucion 1.000 2.5000 18.000 2.5000 | merma -1.000 2.5000 17.000 2.5000 | '
         || 'venta -1.000 2.5000 16.000 2.5000 | cortesia -1.000 2.5000 15.000 2.5000 | '
         || 'merma -0.500 2.5000 14.500 2.5000 | venta -3.000 2.5000 11.500 2.5000 | '
         || 'ajuste -1.500 2.5000 10.000 2.5000 | merma -1.000 2.5000 9.000 2.5000 | '
         || 'compra -9.000 2.0000 0.000 2.5000';
  if v_got is distinct from v_want then
    raise exception 'FALLA 1b: los movimientos con una sucursal no son los de la v3. Tiene: % · quería: %', v_got, v_want;
  end if;
  if (select quantity || ' ' || avg_cost from public.inventory_items where id = v_item) <> '0.000 2.5000'
     or pg_temp.qty(v_item, v_main) <> 0 or pg_temp.avg(v_item, v_main) <> 2.5
     or exists (select 1 from public.inventory_movements where inventory_item_id = v_item and branch_id <> v_main)
     or v_r->>'message' not like '%quedó en 0%' then
    raise exception 'FALLA 1c: el insumo, su saldo en la principal o la anulación no son los de la v3: % %',
      (select quantity || ' ' || avg_cost from public.inventory_items where id = v_item), v_r;
  end if;
  raise notice 'OK 1: con una sola sucursal, los movimientos, el promedio y el saldo son los de la v3';
end $$;
rollback;

-- El asiento del día y la valoración con una sola sucursal, en un día sin
-- otros movimientos: los de la v4 y la v3.
begin;
insert into public.accounting_settings (tenant_id, inventory_method)
values (public.current_tenant_id(), 'perpetual')
on conflict (tenant_id) do update set inventory_method = 'perpetual';
do $$
declare
  v_main uuid := pg_temp.main();
  v_item uuid;
  v_r    jsonb;
  v_val  jsonb;
  v_x    jsonb;
begin
  v_item := pg_temp.mk_item('PRUEBA K1 asiento', 20, 2.5);
  perform public.inventory_apply(v_item, 'venta', -2, null, null, null, null, '2020-01-15 12:00-05');
  perform public.inventory_apply(v_item, 'cortesia', -0.2, null, null, null, 'K1', '2020-01-15 13:00-05');
  perform public.inventory_apply(v_item, 'ajuste', 1, null, null, null, 'K1', '2020-01-15 14:00-05');
  v_r := public.acct_inventory_day_target('2020-01-15');
  if (v_r->'state'->>'cogs')::numeric <> 2.5 or (v_r->'state'->>'loss')::numeric <> 0.5
     or jsonb_array_length(v_r->'lines') <> 3
     or v_r->'lines'->0->>'key' <> 'cost_of_sales_food' or (v_r->'lines'->0->>'amt')::numeric <> 2.5
     or v_r->'lines'->1->>'key' <> 'service_losses' or (v_r->'lines'->1->>'amt')::numeric <> 0.5
     or v_r->'lines'->2->>'key' <> 'food_inventory' or (v_r->'lines'->2->>'amt')::numeric <> -3
     or (v_r->>'branch')::uuid <> v_main
     or exists (select 1 from jsonb_array_elements(v_r->'lines') l where (l->>'branch_id')::uuid <> v_main) then
    raise exception 'FALLA 1d: con una sucursal el asiento del día debía ser el de la v4 (2,50; 0,50; -3,00): %', v_r;
  end if;
  perform pg_temp.as_user(pg_temp.mk_admin());
  v_val := public.inventory_valuation();
  select x into v_x from jsonb_array_elements(v_val->'data') x where x->>'id' = v_item::text;
  if (v_x->>'quantity')::numeric <> 18.8 or (v_x->>'avg_cost')::numeric <> 2.5 or (v_x->>'value')::numeric <> 47
     or jsonb_array_length(v_val->'branches') <> (select count(*) from public.branches)
     or (v_val->>'total')::numeric <> (select round(sum(quantity * avg_cost), 2) from public.inventory_items
                                         where archived_at is null) then
    raise exception 'FALLA 1e: la valoración con una sucursal debía ser la de la v3: % / %', v_x, v_val - 'data';
  end if;
  raise notice 'OK 1b: con una sola sucursal, el asiento del día es el de la v4 y la valoración la de la v3';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) Con dos sucursales: cada una con su stock.
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_main  uuid := pg_temp.main();
  v_b     uuid;
  v_item  uuid;
  v_dish  uuid;
  v_r     jsonb;
  v_t     jsonb;
  v_o     uuid;
  v_p     jsonb;
begin
  update public.module_switches set enabled = false where key = 'module_facturacion';
  v_b := pg_temp.mk_branch('PRUEBA K1 B', null);
  perform pg_temp.as_user(pg_temp.mk_admin());
  v_item := pg_temp.mk_item('PRUEBA K1 dos', 20, 2.5);
  v_dish := pg_temp.mk_dish(v_item);
  -- a) B no tiene: la venta en B no toma el stock de la principal.
  v_r := pg_temp.order_in(v_b, v_dish, 1);
  -- El aviso es el de create_order (el plato que se acabó), no el de la puerta.
  if v_r->>'error' is distinct from 'out_of_stock' or pg_temp.qty(v_item, v_main) <> 20
     or v_r->>'message' not like 'Hace un momento alguien pidió%' or (v_r->>'available')::numeric <> 0 then
    raise exception 'FALLA 2a: la venta en B sin stock debía dar out_of_stock aunque la principal tenga: %', v_r;
  end if;
  -- b) Trasladar 5: el total no cambia y B queda en 5 al promedio de la principal.
  v_t := public.transfer_stock(jsonb_build_object('item', v_item, 'from_branch', v_main, 'to_branch', v_b,
           'quantity', 5, 'reason', 'Abastecer B'));
  if v_t->>'ok' is distinct from 'true' or (v_t->>'from_balance')::numeric <> 15 or (v_t->>'to_balance')::numeric <> 5
     or (v_t->>'unit_cost')::numeric <> 2.5
     or pg_temp.qty(v_item, v_b) <> 5 or pg_temp.avg(v_item, v_b) <> 2.5
     or (select quantity from public.inventory_items where id = v_item) <> 20
     or (select count(*) from public.inventory_movements
          where transfer_id = (v_t->>'transfer_id')::uuid and kind = 'traslado') <> 2
     or (select sum(total_cost) from public.inventory_movements where transfer_id = (v_t->>'transfer_id')::uuid) <> 0
     or not exists (select 1 from public.audit_log where action = 'inventory_items.transferred'
                     and target_id = v_item::text) then
    raise exception 'FALLA 2b: el traslado debía dejar 15 y 5 al mismo costo, dos patas y su bitácora: %', v_t;
  end if;
  -- c) La venta en B sale de B; cancelada, vuelve a B.
  v_r := pg_temp.order_in(v_b, v_dish, 2);
  v_o := (v_r->>'order_id')::uuid;
  if v_o is null or pg_temp.qty(v_item, v_b) <> 3 or pg_temp.qty(v_item, v_main) <> 15
     or (select branch_id from public.inventory_movements where order_id = v_o and kind = 'venta') <> v_b then
    raise exception 'FALLA 2c: la venta en B debía salir de B: % (B %, principal %)', v_r,
      pg_temp.qty(v_item, v_b), pg_temp.qty(v_item, v_main);
  end if;
  update public.orders set status = 'cancelada' where id = v_o;
  if pg_temp.qty(v_item, v_b) <> 5 or pg_temp.qty(v_item, v_main) <> 15 then
    raise exception 'FALLA 2d: cancelada, debía volver a B';
  end if;
  -- d) Una compra en B a 4,00 mueve el promedio de B y no el de la principal.
  v_p := public.register_purchase(jsonb_build_object('item_name', 'PRUEBA K1 dos', 'inventory_item_id', v_item,
           'quantity', 5, 'unit', 'kg', 'unit_price', 4, 'branch_id', v_b));
  if v_p->>'ok' is distinct from 'true' or pg_temp.qty(v_item, v_b) <> 10 or pg_temp.avg(v_item, v_b) <> 3.25
     or pg_temp.avg(v_item, v_main) <> 2.5
     or (select branch_id from public.purchases where id = (v_p->>'purchase_id')::uuid) <> v_b
     -- La caché: el total y el promedio ponderado (15 × 2,50 + 10 × 3,25) / 25 = 2,80.
     or (select quantity || ' ' || avg_cost from public.inventory_items where id = v_item) <> '25.000 2.8000' then
    raise exception 'FALLA 2e: la compra en B debía entrar a B a su precio: % (B % a %, principal a %, caché %)', v_p,
      pg_temp.qty(v_item, v_b), pg_temp.avg(v_item, v_b), pg_temp.avg(v_item, v_main),
      (select quantity || ' ' || avg_cost from public.inventory_items where id = v_item);
  end if;
  -- e) El ajuste a lo contado en B se mide contra B.
  v_r := public.adjust_stock(jsonb_build_object('id', v_item, 'quantity', 8, 'reason', 'Conteo de B',
                                                'branch_id', v_b));
  if v_r->>'ok' is distinct from 'true' or pg_temp.qty(v_item, v_b) <> 8 or pg_temp.qty(v_item, v_main) <> 15 then
    raise exception 'FALLA 2f: el ajuste a 8 en B debía dejar B en 8 y la principal en 15: %', v_r;
  end if;
  -- f) Anular la compra de B saca de B (lo que queda, al precio de la compra).
  v_r := public.void_purchase((v_p->>'purchase_id')::uuid, 'Anulación en B');
  if v_r->>'ok' is distinct from 'true' or pg_temp.qty(v_item, v_b) <> 3 or pg_temp.qty(v_item, v_main) <> 15 then
    raise exception 'FALLA 2g: anular la compra de B debía bajar B de 8 a 3: % (B %)', v_r, pg_temp.qty(v_item, v_b);
  end if;
  -- g) Parte 20: al agregar platos manda la sucursal de la orden, no la que diga p_order.
  v_o := (pg_temp.order_in(v_b, v_dish, 1)->>'order_id')::uuid;
  perform set_config('ojo.append_order', v_o::text, true);
  v_r := public.create_order(jsonb_build_object('customer_name', 'PRUEBA K1', 'order_type', 'para_llevar',
           'payment_method', 'efectivo', 'branch_id', v_main),
         jsonb_build_array(jsonb_build_object('menu_item_id', v_dish, 'quantity', 1)));
  perform set_config('ojo.append_order', '', true);
  if v_r->>'ok' is distinct from 'true' or pg_temp.qty(v_item, v_b) <> 1 or pg_temp.qty(v_item, v_main) <> 15 then
    raise exception 'FALLA 2h: al agregar platos a una orden de B, el stock debía salir de B: % (B %, principal %)',
      v_r, pg_temp.qty(v_item, v_b), pg_temp.qty(v_item, v_main);
  end if;
  raise notice 'OK 2: cada sucursal vende, compra, ajusta y anula sobre su propio stock; el traslado conserva el total';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) Las lecturas por sucursal.
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_main uuid := pg_temp.main();
  v_b    uuid;
  v_item uuid;
  v_dish uuid;
  v_r    jsonb;
  v_x    jsonb;
begin
  v_b := pg_temp.mk_branch('PRUEBA K1 B', null);
  perform pg_temp.as_user(pg_temp.mk_admin());
  v_item := pg_temp.mk_item('PRUEBA K1 tres', 4, 2);
  v_dish := pg_temp.mk_dish(v_item);
  -- Agotado: en B (sin stock) sí, en la principal no.
  v_r := public.menu_sold_out();
  if v_r->'sold_out' @> to_jsonb(v_dish) or not (v_r->'by_branch'->v_b::text) @> to_jsonb(v_dish)
     or (v_r->'by_branch'->v_main::text) @> to_jsonb(v_dish)
     or v_r->'sold_out' is distinct from v_r->'by_branch'->v_main::text then
    raise exception 'FALLA 3a: el plato debía estar agotado en B y no en la principal: %', v_r;
  end if;
  v_r := public.menu_portions_available();
  if (v_r->'portions'->v_dish::text->>'base')::int <> 4
     or (v_r->'by_branch'->v_b::text->v_dish::text->>'base')::int <> 0
     or v_r->'portions' is distinct from v_r->'by_branch'->v_main::text then
    raise exception 'FALLA 3b: las porciones debían ser 4 en la principal y 0 en B: %', v_r->'by_branch'->v_b::text->v_dish::text;
  end if;
  perform public.transfer_stock(jsonb_build_object('item', v_item, 'from_branch', v_main, 'to_branch', v_b,
            'quantity', 1, 'reason', 'Abastecer B'));
  -- La valoración por sucursal y el libro de B.
  v_r := public.inventory_valuation();
  select x into v_x from jsonb_array_elements(v_r->'branches') x where x->>'branch_id' = v_b::text;
  if (v_x->>'total')::numeric <> 2
     or (select (x->>'quantity')::numeric from jsonb_array_elements(v_r->'data') x where x->>'id' = v_item::text) <> 4 then
    raise exception 'FALLA 3c: la valoración debía dar 2,00 en B y el total de 4 del insumo: % / %', v_x, v_r - 'data';
  end if;
  v_r := public.inventory_movements_list(jsonb_build_object('branch', v_b, 'item', v_item));
  if v_r->>'ok' is distinct from 'true' or jsonb_array_length(v_r->'data') <> 1
     or v_r->'data'->0->>'kind' <> 'traslado' or v_r->'data'->0->>'branch_id' <> v_b::text
     or v_r->'data'->0->>'transfer_id' is null
     or public.inventory_movements_list(jsonb_build_object('kind', 'traslado'))->>'ok' is distinct from 'true' then
    raise exception 'FALLA 3d: el libro de B debía tener solo la pata de entrada del traslado: %', v_r;
  end if;
  -- La producción posible y la compra sugerida de B miran el stock de B.
  v_r := public.inventory_production_possible(8, v_b);
  if v_r->>'ok' is distinct from 'true'
     or (select (x->>'possible_alone')::int from jsonb_array_elements(v_r->'dishes') x where x->>'id' = v_dish::text) <> 1
     or (select (x->>'possible_alone')::int from jsonb_array_elements(public.inventory_production_possible(8)->'dishes') x
          where x->>'id' = v_dish::text) <> 4 then
    raise exception 'FALLA 3e: la producción posible de B debía dar 1 porción y la de todas 4: %', v_r->'dishes';
  end if;
  if (select stock_now from public.inventory_coverage_rows(8, v_b) where inventory_item_id = v_item) <> 1
     or (select stock_now from public.inventory_coverage_rows(8) where inventory_item_id = v_item) <> 4
     or (select stock_now from public.inventory_coverage_rows(8, v_main) where inventory_item_id = v_item) <> 3 then
    raise exception 'FALLA 3f: la cobertura debía dar 1 en B, 3 en la principal y 4 en todas';
  end if;
  -- La compra sugerida de «todas» es la suma de lo que falta en cada una:
  -- con un mínimo de 2 en cada sucursal, la principal (3) no compensa a B (1).
  update public.inventory_items set min_quantity = 2 where id = v_item;
  if (select suggested_qty from public.inventory_coverage_rows(8) where inventory_item_id = v_item) <> 1 then
    raise exception 'FALLA 3g: con mínimo 2, a B le falta 1 y a la principal nada: la sugerida de todas es 1, no 0';
  end if;
  raise notice 'OK 3: agotado, porciones, valoración, libro, producción y compra sugerida, por sucursal';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) El asiento del día por sucursal y por entidad.
-- ---------------------------------------------------------------------
begin;
insert into public.accounting_settings (tenant_id, inventory_method)
values (public.current_tenant_id(), 'perpetual')
on conflict (tenant_id) do update set inventory_method = 'perpetual';
do $$
declare
  v_main uuid := pg_temp.main();
  v_e2   uuid;
  v_b    uuid;
  v_c    uuid;
  v_item uuid;
  v_tid  uuid := gen_random_uuid();
  v_r    jsonb;
  v_sum  numeric;
begin
  insert into public.legal_entities (legal_name) values ('PRUEBA K1 Entidad 2') returning id into v_e2;
  v_b := pg_temp.mk_branch('PRUEBA K1 B', null);
  v_c := pg_temp.mk_branch('PRUEBA K1 C', v_e2);
  v_item := pg_temp.mk_item('PRUEBA K1 cuatro', 20, 1);
  -- Un traslado principal → B de 4 (a 1,00), una venta de 1 en B, una de 2
  -- en la principal y, en C (otra entidad), una compra y una venta de 1 a 3,00.
  perform public.inventory_apply(v_item, 'traslado', -4, null, null, null, 'K1', '2020-02-10 10:00-05', v_main, v_tid);
  perform public.inventory_apply(v_item, 'traslado', 4, 1, null, null, 'K1', '2020-02-10 10:00-05', v_b, v_tid);
  perform public.inventory_apply(v_item, 'venta', -1, null, null, null, null, '2020-02-10 11:00-05', v_b);
  perform public.inventory_apply(v_item, 'venta', -2, null, null, null, null, '2020-02-10 12:00-05', v_main);
  perform public.inventory_apply(v_item, 'compra', 2, 3, null, null, null, '2020-02-10 08:00-05', v_c);
  perform public.inventory_apply(v_item, 'venta', -1, null, null, null, null, '2020-02-10 13:00-05', v_c);
  v_r := public.acct_inventory_day_target('2020-02-10');
  select sum((l->>'amt')::numeric) into v_sum from jsonb_array_elements(v_r->'lines') l;
  if v_sum <> 0 or (v_r->'state'->>'cogs')::numeric <> 3
     or (select (l->>'amt')::numeric from jsonb_array_elements(v_r->'lines') l
          where l->>'key' = 'food_inventory' and l->>'branch_id' = v_main::text) <> -6
     or (select (l->>'amt')::numeric from jsonb_array_elements(v_r->'lines') l
          where l->>'key' = 'food_inventory' and l->>'branch_id' = v_b::text) <> 3
     or (select (l->>'amt')::numeric from jsonb_array_elements(v_r->'lines') l
          where l->>'key' = 'cost_of_sales_food' and l->>'branch_id' = v_b::text) <> 1
     or exists (select 1 from jsonb_array_elements(v_r->'lines') l where l->>'branch_id' = v_c::text) then
    raise exception 'FALLA 4a: el asiento de la entidad principal debía cuadrar, sacar 6 de la principal (4 trasladados y 2 vendidos) y poner 3 en B (4 recibidos menos 1 vendido), sin C: %', v_r;
  end if;
  v_r := public.acct_inventory_day_target('2020-02-10:' || v_e2);
  if (v_r->>'entity')::uuid <> v_e2 or (v_r->>'branch')::uuid <> v_c or (v_r->'state'->>'cogs')::numeric <> 3
     or (select sum((l->>'amt')::numeric) from jsonb_array_elements(v_r->'lines') l) <> 0
     or exists (select 1 from jsonb_array_elements(v_r->'lines') l where l->>'branch_id' <> v_c::text) then
    raise exception 'FALLA 4b: la otra entidad debía tener su asiento en C (costo 3,00): %', v_r;
  end if;
  raise notice 'OK 4: el costo de ventas del día va por sucursal y por entidad, y el traslado suma 0';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 5) Las reglas del traslado.
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_main  uuid := pg_temp.main();
  v_e2    uuid;
  v_b     uuid;
  v_c     uuid;
  v_d     uuid;
  v_item  uuid;
  v_staff uuid;
  v_r     jsonb;
  v_base  jsonb;
begin
  insert into public.legal_entities (legal_name) values ('PRUEBA K1 Entidad 2') returning id into v_e2;
  v_b := pg_temp.mk_branch('PRUEBA K1 B', null);
  v_c := pg_temp.mk_branch('PRUEBA K1 C', v_e2);
  v_d := pg_temp.mk_branch('PRUEBA K1 D', null);
  update public.branches set status = 'closed' where id = v_d;
  v_item := pg_temp.mk_item('PRUEBA K1 cinco', 10, 2);
  v_base := jsonb_build_object('item', v_item, 'from_branch', v_main, 'quantity', 1, 'reason', 'Abastecer');
  perform pg_temp.as_user(pg_temp.mk_admin());
  v_r := public.transfer_stock(v_base || jsonb_build_object('to_branch', v_c));
  if v_r->>'error' is distinct from 'invalid_state' or v_r->>'message' not like '%empresas distintas%' then
    raise exception 'FALLA 5a: entre dos RUC debía ser invalid_state: %', v_r;
  end if;
  v_r := public.transfer_stock(v_base || jsonb_build_object('to_branch', v_b, 'reason', 'x'));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA 5b: un motivo corto debía ser invalid_input: %', v_r;
  end if;
  v_r := public.transfer_stock(v_base || jsonb_build_object('to_branch', v_main));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA 5c: a la misma sucursal debía ser invalid_input: %', v_r;
  end if;
  v_r := public.transfer_stock(v_base || jsonb_build_object('to_branch', v_d));
  if v_r->>'error' is distinct from 'invalid_state' then
    raise exception 'FALLA 5d: a una sucursal cerrada debía ser invalid_state: %', v_r;
  end if;
  v_r := public.transfer_stock(v_base || jsonb_build_object('to_branch', v_b, 'quantity', 11));
  if v_r->>'error' is distinct from 'out_of_stock' or pg_temp.qty(v_item, v_main) <> 10 then
    raise exception 'FALLA 5e: trasladar más de lo que hay debía dar out_of_stock: %', v_r;
  end if;
  v_staff := pg_temp.mk_member(array['inventory.manage'], v_main);
  perform pg_temp.as_user(v_staff);
  v_r := public.transfer_stock(v_base || jsonb_build_object('to_branch', v_b));
  if v_r->>'error' is distinct from 'forbidden' or pg_temp.qty(v_item, v_b) <> 0 then
    raise exception 'FALLA 5f: sin inventory.manage en el destino debía ser forbidden: %', v_r;
  end if;
  perform pg_temp.as_user(pg_temp.mk_admin());
  perform public.adjust_stock(jsonb_build_object('id', v_item, 'quantity', 0, 'reason', 'Vaciar K1'));
  update public.inventory_items set archived_at = now() where id = v_item;
  v_r := public.transfer_stock(v_base || jsonb_build_object('to_branch', v_b));
  if v_r->>'error' is distinct from 'invalid_state' then
    raise exception 'FALLA 5g: un insumo archivado no se traslada: %', v_r;
  end if;
  raise notice 'OK 5: el traslado pide la misma entidad, el permiso en las dos, motivo, destino abierto y stock';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 6) Los permisos por sucursal.
-- ---------------------------------------------------------------------
begin;
create temp table t_k1 (staff uuid, b uuid, item uuid);
do $$
declare
  v_main  uuid := pg_temp.main();
  v_b     uuid;
  v_item  uuid;
  v_staff uuid;
  v_buyer uuid;
  v_r     jsonb;
begin
  v_b := pg_temp.mk_branch('PRUEBA K1 B', null);
  v_item := pg_temp.mk_item('PRUEBA K1 seis', 10, 2);
  perform pg_temp.as_user(pg_temp.mk_admin());
  perform public.transfer_stock(jsonb_build_object('item', v_item, 'from_branch', v_main, 'to_branch', v_b,
            'quantity', 4, 'reason', 'Abastecer B'));
  v_staff := pg_temp.mk_member(array['inventory.manage'], v_b);
  perform pg_temp.as_user(v_staff);
  v_r := public.adjust_stock(jsonb_build_object('id', v_item, 'quantity', 3, 'reason', 'Conteo B', 'branch_id', v_b));
  if v_r->>'ok' is distinct from 'true' or pg_temp.qty(v_item, v_b) <> 3 then
    raise exception 'FALLA 6a: con inventory.manage en B debía ajustar B: %', v_r;
  end if;
  v_r := public.adjust_stock(jsonb_build_object('id', v_item, 'quantity', 1, 'reason', 'Conteo'));
  if v_r->>'error' is distinct from 'forbidden' or pg_temp.qty(v_item, v_main) <> 6 then
    raise exception 'FALLA 6b: sin permiso en la principal, su ajuste debía ser forbidden: %', v_r;
  end if;
  v_r := public.my_inventory_branches();
  if v_r->>'ok' is distinct from 'true' or jsonb_array_length(v_r->'branches') <> 1
     or v_r->'branches'->0->>'id' <> v_b::text or (v_r->>'all')::boolean
     or not (v_r->'branches'->0->>'can_manage')::boolean then
    raise exception 'FALLA 6c: debía ver y administrar solo B: %', v_r;
  end if;
  if public.inventory_branch_stock('{}'::jsonb)->>'error' is distinct from 'forbidden'
     or public.inventory_branch_stock(jsonb_build_object('branch', v_main))->>'error' is distinct from 'forbidden'
     or (select (x->>'quantity')::numeric from jsonb_array_elements(
           public.inventory_branch_stock(jsonb_build_object('branch', v_b))->'items') x
          where x->>'id' = v_item::text) <> 3
     or public.inventory_movements_list(jsonb_build_object('branch', v_main))->>'error' is distinct from 'forbidden'
     or exists (select 1 from jsonb_array_elements(public.inventory_movements_list('{}'::jsonb)->'data') x
                 where x->>'branch_id' <> v_b::text)
     or exists (select 1 from jsonb_array_elements(public.inventory_valuation()->'branches') x
                 where x->>'branch_id' <> v_b::text) then
    raise exception 'FALLA 6d: las lecturas debían mostrarle solo B';
  end if;
  v_buyer := pg_temp.mk_member(array['expenses.manage'], v_b);
  insert into t_k1 values (v_staff, v_b, v_item);
  perform pg_temp.as_user(v_buyer);
  v_r := public.register_purchase(jsonb_build_object('item_name', 'PRUEBA K1 seis', 'inventory_item_id', v_item,
           'quantity', 1, 'unit', 'kg', 'unit_price', 2, 'branch_id', v_b));
  if v_r->>'ok' is distinct from 'true' or pg_temp.qty(v_item, v_b) <> 4 then
    raise exception 'FALLA 6e: con expenses.manage en B debía comprar en B: %', v_r;
  end if;
  v_r := public.register_purchase(jsonb_build_object('item_name', 'PRUEBA K1 seis', 'inventory_item_id', v_item,
           'quantity', 1, 'unit', 'kg', 'unit_price', 2));
  if v_r->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA 6f: sin permiso en la principal no debía comprar allí: %', v_r;
  end if;
  perform pg_temp.as_user(v_staff);
end $$;
-- La RLS, por la API: solo las filas de B.
grant select on t_k1 to authenticated;
set local role authenticated;
do $$
declare v_t record;
begin
  select * into v_t from t_k1;
  if exists (select 1 from public.inventory_stock where branch_id <> v_t.b)
     or not exists (select 1 from public.inventory_stock where inventory_item_id = v_t.item and branch_id = v_t.b)
     or exists (select 1 from public.inventory_movements where branch_id <> v_t.b)
     or not exists (select 1 from public.inventory_movements where inventory_item_id = v_t.item) then
    raise exception 'FALLA 6g: la RLS debía mostrarle solo los saldos y los movimientos de B';
  end if;
  raise notice 'OK 6: con permiso solo en B, ajusta, compra y lee solo B';
end $$;
reset role;
rollback;

-- ---------------------------------------------------------------------
-- 7) No se cierra una sucursal con stock.
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_main uuid := pg_temp.main();
  v_b    uuid;
  v_item uuid;
  v_r    jsonb;
  v_base jsonb;
begin
  update public.module_switches set enabled = false where key = 'module_facturacion';
  v_b := pg_temp.mk_branch('PRUEBA K1 B', null);
  v_item := pg_temp.mk_item('PRUEBA K1 siete', 10, 2);
  perform pg_temp.as_user(pg_temp.mk_admin());
  perform public.transfer_stock(jsonb_build_object('item', v_item, 'from_branch', v_main, 'to_branch', v_b,
            'quantity', 2, 'reason', 'Abastecer B'));
  v_base := jsonb_build_object('id', v_b, 'name', 'PRUEBA K1 B');
  v_r := public.save_branch(v_base || jsonb_build_object('status', 'closed'));
  if v_r->>'error' is distinct from 'invalid_state' or (v_r->>'stocked_items')::int <> 1
     or (select status from public.branches where id = v_b) <> 'active' then
    raise exception 'FALLA 7a: se cerró con stock: %', v_r;
  end if;
  v_r := public.save_branch(v_base || jsonb_build_object('status', 'temporarily_closed'));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA 7b: «cerrada temporalmente» se permite con stock: %', v_r;
  end if;
  perform public.transfer_stock(jsonb_build_object('item', v_item, 'from_branch', v_b, 'to_branch', v_main,
            'quantity', 2, 'reason', 'Devolver a la principal'));
  v_r := public.save_branch(v_base || jsonb_build_object('status', 'closed'));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA 7c: sin stock debía cerrarse: %', v_r;
  end if;
  raise notice 'OK 7: una sucursal no se cierra con stock; trasladado, sí';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 8) La puerta de mantenimiento.
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_main uuid := pg_temp.main();
  v_b    uuid;
  v_item uuid;
begin
  v_b := pg_temp.mk_branch('PRUEBA K1 B', null);
  v_item := pg_temp.mk_item('PRUEBA K1 ocho', 10, 2);
  perform pg_temp.as_user(pg_temp.mk_admin());
  perform set_config('ojo.stock_move', 'on', true);
  update public.inventory_items set quantity = 5 where id = v_item;
  if pg_temp.qty(v_item, v_main) <> 5 then
    raise exception 'FALLA 8a: la puerta de mantenimiento debía dejar la principal en 5 (sin otras sucursales con stock)';
  end if;
  perform set_config('ojo.stock_move', 'off', true);
  perform public.transfer_stock(jsonb_build_object('item', v_item, 'from_branch', v_main, 'to_branch', v_b,
            'quantity', 4, 'reason', 'Abastecer B'));
  begin
    perform set_config('ojo.stock_move', 'on', true);
    update public.inventory_items set quantity = 3 where id = v_item;
    raise exception 'FALLA 8b: dejó el total en 3 con 4 en B';
  exception when check_violation then
    null;
  end;
  perform set_config('ojo.stock_move', 'on', true);
  update public.inventory_items set quantity = 6 where id = v_item;
  if pg_temp.qty(v_item, v_main) <> 2 or pg_temp.qty(v_item, v_b) <> 4 then
    raise exception 'FALLA 8c: el total 6 con 4 en B debía dejar la principal en 2';
  end if;
  raise notice 'OK 8: la puerta de mantenimiento mueve la principal y no deja el total bajo lo de las demás';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 9) El mínimo de una sucursal y dónde puede entrar una compra.
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_main  uuid := pg_temp.main();
  v_b     uuid;
  v_c     uuid;
  v_item  uuid;
  v_buyer uuid;
  v_r     jsonb;
begin
  update public.module_switches set enabled = false where key = 'module_facturacion';
  v_b := pg_temp.mk_branch('PRUEBA K1 B', null);
  v_c := pg_temp.mk_branch('PRUEBA K1 C', null);
  v_item := pg_temp.mk_item('PRUEBA K1 nueve', 10, 2);
  perform pg_temp.as_user(pg_temp.mk_admin());
  -- El mínimo: de 0 a menos de 10^9 (numeric(12,3)), en una sucursal abierta.
  v_r := public.set_stock_minimum(jsonb_build_object('item', v_item, 'branch', v_b, 'minimum', '1000000000'));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA 9a: un mínimo de 10^9 no cabe y debía ser invalid_input (no un error de la base): %', v_r;
  end if;
  v_r := public.set_stock_minimum(jsonb_build_object('item', v_item, 'branch', v_b, 'minimum', '999999999.999'));
  if v_r->>'ok' is distinct from 'true'
     or (select min_quantity from public.inventory_stock where inventory_item_id = v_item and branch_id = v_b) <> 999999999.999 then
    raise exception 'FALLA 9b: el mínimo más alto que cabe debía guardarse: %', v_r;
  end if;
  v_r := public.save_branch(jsonb_build_object('id', v_c, 'name', 'PRUEBA K1 C', 'status', 'closed'));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA 9c: la sucursal C sin stock debía cerrarse: %', v_r;
  end if;
  v_r := public.set_stock_minimum(jsonb_build_object('item', v_item, 'branch', v_c, 'minimum', '2'));
  if v_r->>'error' is distinct from 'invalid_input'
     or exists (select 1 from public.inventory_stock where inventory_item_id = v_item and branch_id = v_c) then
    raise exception 'FALLA 9d: en una sucursal cerrada no se pone un mínimo: %', v_r;
  end if;
  -- Dónde puede entrar una compra: el dueño, las no cerradas; con
  -- expenses.manage solo en B, solo B; el cliente, forbidden.
  v_r := public.my_purchase_branches();
  if v_r->>'ok' is distinct from 'true'
     or not exists (select 1 from jsonb_array_elements(v_r->'branches') x where x->>'id' = v_main::text and (x->>'is_default')::boolean)
     or not exists (select 1 from jsonb_array_elements(v_r->'branches') x where x->>'id' = v_b::text)
     or exists (select 1 from jsonb_array_elements(v_r->'branches') x where x->>'id' = v_c::text) then
    raise exception 'FALLA 9e: el dueño debía ver la principal y B, y no la cerrada: %', v_r;
  end if;
  v_buyer := pg_temp.mk_member(array['expenses.manage'], v_b);
  perform pg_temp.as_user(v_buyer);
  v_r := public.my_purchase_branches();
  if v_r->>'ok' is distinct from 'true' or jsonb_array_length(v_r->'branches') <> 1
     or v_r->'branches'->0->>'id' <> v_b::text then
    raise exception 'FALLA 9f: con expenses.manage solo en B debía ver solo B: %', v_r;
  end if;
  perform pg_temp.as_user(pg_temp.mk_member(array['orders.view'], null));
  if public.my_purchase_branches()->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA 9g: sin permiso de compras debía ser forbidden';
  end if;
  raise notice 'OK 9: el mínimo de una sucursal se valida antes de guardar y la compra se ofrece donde se puede registrar';
end $$;
rollback;
