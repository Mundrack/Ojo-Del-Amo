-- =====================================================================
-- 4.4 · Los ingredientes de una reserva se descuentan el día de la reserva
-- · pruebas como postgres (CI; migración 20261016070000). Cada bloque va en
-- una transacción que se deshace.
--
-- 1) Reservar no aparta ingredientes (stock_deferred); un pedido para
--    llevar sí.
-- 2) La cocina (personal con «Cambiar el estado», por la API) empieza la
--    reserva: se descuentan sus ingredientes y no tropieza con la guardia
--    del personal. Cancelada después, vuelven.
-- 3) Si algo no alcanza al empezar, se descuenta lo que hay y queda anotado.
-- 4) Finanzas cuenta la venta de la reserva el día del evento.
-- 5) D53 (F-255; migración 20261029130000): la receta llega después de
--    reservar. a) Reservar un plato sin receta no aparta nada; con la receta
--    cargada después, la cocina (por la API) la empieza y se descuenta con
--    la receta de hoy; cancelada, vuelve. b) Al revés: si empieza sin
--    receta no hay nada que descontar, y servirla o volverla a la cocina
--    cuando la receta ya llegó tampoco descuenta (solo al empezar). c) Lo
--    que faltó al empezar una reserva con receta no se descuenta otra vez
--    al servirla ni deja otro aviso.
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_user(p_uid uuid, p_session uuid) returns void
language sql as $$
  select set_config('request.jwt.claims',
    jsonb_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal1', 'session_id', p_session,
      'amr', jsonb_build_array(jsonb_build_object('method', 'password',
                                                   'timestamp', floor(extract(epoch from now())))))::text,
    true);
$$;
create or replace function pg_temp.nobody() returns void language sql as $$
  select set_config('request.jwt.claims', '', true);
$$;
create or replace function pg_temp.mk_owner() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'reserva-stock-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
create or replace function pg_temp.mk_staff(p_keys text[]) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid(); v_role uuid; k text;
begin
  insert into auth.users (id, email) values (v_id, 'reserva-stock-staff-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA personal', 'reserva-stock-staff-' || v_id || '@ci.test', 'active', false);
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
-- Un plato activo sin receta, con una receta de prueba: 1 de un insumo con
-- 10 en stock a 2,00.
create or replace function pg_temp.dish() returns jsonb language plpgsql as $$
declare v_dish uuid; v_item uuid;
begin
  select m.id into v_dish from public.menu_items m
   where m.is_active and m.price > 0 and not exists (select 1 from public.recipes r where r.menu_item_id = m.id)
   order by m.price, m.id limit 1;
  if v_dish is null then
    -- La siembra de B5 pone recetas a toda la carta: uno de prueba, que se deshace.
    insert into public.menu_items (name, category, price, is_active)
    values ('PRUEBA plato reserva', (select category from public.menu_items where is_active order by id limit 1), 6.00, true)
    returning id into v_dish;
  end if;
  insert into public.inventory_items (name, unit, quantity, avg_cost) values ('PRUEBA insumo reserva', 'kg', 10, 2)
  returning id into v_item;
  insert into public.recipes (menu_item_id, inventory_item_id, quantity_needed) values (v_dish, v_item, 1);
  return jsonb_build_object('dish', v_dish, 'item', v_item);
end $$;
create or replace function pg_temp.reserve(p_dish text, p_qty int, p_at timestamptz) returns uuid
language plpgsql as $$
declare v_r jsonb;
begin
  v_r := public.create_order(jsonb_build_object('customer_name', 'PRUEBA reserva stock', 'order_type', 'reserva',
           'payment_method', 'transferencia', 'reservation_at', p_at, 'people_count', 2),
         jsonb_build_array(jsonb_build_object('menu_item_id', p_dish, 'quantity', p_qty)));
  if v_r->>'order_id' is null then raise exception 'no se creó la reserva: %', v_r; end if;
  return (v_r->>'order_id')::uuid;
end $$;
create or replace function pg_temp.stock(p_item text) returns numeric language sql as $$
  select quantity from public.inventory_items where id = p_item::uuid;
$$;

-- 1) y 2) Reservar no aparta; la cocina la empieza y se descuenta
begin;
create temp table t_res (owner uuid, osess uuid, cook uuid, csess uuid, item text, res uuid);
do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  v_cook  uuid := pg_temp.mk_staff(array['orders.view', 'orders.update_status']);
  v_set   jsonb := pg_temp.dish();
  v_res   uuid;
  v_take  uuid;
  v_r     jsonb;
begin
  perform pg_temp.as_user(v_owner, pg_temp.sess(v_owner));
  v_res := pg_temp.reserve(v_set->>'dish', 3, now() + interval '20 days');
  if pg_temp.stock(v_set->>'item') <> 10
     or not (select stock_deferred from public.orders where id = v_res)
     or (select stock_consumed from public.orders where id = v_res) is not null then
    raise exception '1) reservar no debía apartar ingredientes';
  end if;
  v_r := public.create_order(jsonb_build_object('customer_name', 'PRUEBA llevar', 'order_type', 'para_llevar',
           'payment_method', 'efectivo'),
         jsonb_build_array(jsonb_build_object('menu_item_id', v_set->>'dish', 'quantity', 1)));
  v_take := (v_r->>'order_id')::uuid;
  if pg_temp.stock(v_set->>'item') <> 9 or (select stock_deferred from public.orders where id = v_take) then
    raise exception '1) un pedido para llevar sí descuenta al pedirse';
  end if;
  raise notice '1) reservar no aparta ingredientes; para llevar sí · ok';
  perform pg_temp.nobody();
  insert into t_res values (v_owner, null, v_cook, pg_temp.sess(v_cook), v_set->>'item', v_res);
end $$;
grant select on t_res to authenticated;
select pg_temp.as_user(cook, csess) from t_res;
set local role authenticated;
update public.orders set status = 'preparando' where id = (select res from t_res);
reset role;
do $$
declare v_t record;
begin
  select * into v_t from t_res;
  perform pg_temp.nobody();
  if pg_temp.stock(v_t.item) <> 9 - 3
     or (select stock_deferred from public.orders where id = v_t.res)
     or (select (stock_consumed->>v_t.item)::numeric from public.orders where id = v_t.res) <> 3 then
    raise exception '2) al empezar la reserva se descuentan sus 3';
  end if;
  update public.orders set status = 'cancelada' where id = v_t.res;
  if pg_temp.stock(v_t.item) <> 9 then
    raise exception '2) cancelada después, los ingredientes vuelven';
  end if;
  raise notice '2) la cocina (por la API) la empieza: se descuenta; cancelada, vuelve · ok';
end $$;
rollback;

-- 3) Si algo no alcanza al empezar, se descuenta lo que hay y queda anotado
begin;
do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  v_set   jsonb := pg_temp.dish();
  v_res   uuid;
begin
  perform pg_temp.as_user(v_owner, pg_temp.sess(v_owner));
  v_res := pg_temp.reserve(v_set->>'dish', 12, now() + interval '5 days');
  perform pg_temp.nobody();
  update public.orders set status = 'preparando' where id = v_res;
  if pg_temp.stock(v_set->>'item') <> 0
     or (select (stock_consumed->>(v_set->>'item'))::numeric from public.orders where id = v_res) <> 10
     or not exists (select 1 from public.order_events e where e.order_id = v_res and e.event = 'ajuste'
                     and e.note like '%sin stock suficiente%') then
    raise exception '3) sin stock suficiente: se descuenta lo que hay (10 de 12) y queda anotado';
  end if;
  raise notice '3) sin stock suficiente: se descuenta lo que hay y queda anotado · ok';
end $$;
rollback;

-- 4) Finanzas: la venta de la reserva cuenta el día del evento
begin;
do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  v_set   jsonb := pg_temp.dish();
  v_res   uuid;
  v_now   date := (now() at time zone 'America/Guayaquil')::date;
  v_next  date := (date_trunc('month', v_now::timestamp) + interval '1 month')::date;
  v_this0 numeric;
  v_then0 numeric;
  v_total numeric;
begin
  perform pg_temp.as_user(v_owner, pg_temp.sess(v_owner));
  v_this0 := coalesce((public.finance_pnl(date_trunc('month', v_now::timestamp)::date,
                         (date_trunc('month', v_now::timestamp) + interval '1 month - 1 day')::date)
                       ->'months'->0->'by_channel'->>'reserva')::numeric, 0);
  v_then0 := coalesce((public.finance_pnl(v_next, (v_next + interval '1 month - 1 day')::date)
                       ->'months'->0->'by_channel'->>'reserva')::numeric, 0);
  v_res := pg_temp.reserve(v_set->>'dish', 1, (v_next + 10)::timestamp at time zone 'America/Guayaquil');
  v_total := (select total - coalesce(delivery_fee, 0) from public.orders where id = v_res);
  if coalesce((public.finance_pnl(date_trunc('month', v_now::timestamp)::date,
                 (date_trunc('month', v_now::timestamp) + interval '1 month - 1 day')::date)
               ->'months'->0->'by_channel'->>'reserva')::numeric, 0) <> v_this0
     or coalesce((public.finance_pnl(v_next, (v_next + interval '1 month - 1 day')::date)
                  ->'months'->0->'by_channel'->>'reserva')::numeric, 0) <> v_then0 + v_total then
    raise exception '4) la reserva debía contar el mes del evento y no el de hoy';
  end if;
  raise notice '4) Finanzas cuenta la venta de la reserva el día del evento · ok';
end $$;
rollback;

-- 5) D53 (F-255): la receta llega después de reservar
begin;
create temp table t_late (owner uuid, cook uuid, csess uuid, item text, res_a uuid, res_b uuid, dish_b uuid);
do $$
declare
  v_owner  uuid := pg_temp.mk_owner();
  v_cook   uuid := pg_temp.mk_staff(array['orders.view', 'orders.update_status']);
  v_cat    text := (select category from public.menu_items where is_active order by id limit 1);
  v_dish_a uuid;
  v_dish_b uuid;
  v_item   uuid;
  v_res_a  uuid;
  v_res_b  uuid;
  v_r      jsonb;
begin
  -- Dos platos todavía sin receta y un insumo con 10.
  insert into public.menu_items (name, category, price, is_active)
  values ('PRUEBA plato sin receta A', v_cat, 6.00, true) returning id into v_dish_a;
  insert into public.menu_items (name, category, price, is_active)
  values ('PRUEBA plato sin receta B', v_cat, 6.00, true) returning id into v_dish_b;
  insert into public.inventory_items (name, unit, quantity, avg_cost)
  values ('PRUEBA insumo receta tarde', 'kg', 10, 2) returning id into v_item;
  perform pg_temp.as_user(v_owner, pg_temp.sess(v_owner));
  v_res_a := pg_temp.reserve(v_dish_a::text, 1, now() + interval '3 days');
  v_res_b := pg_temp.reserve(v_dish_b::text, 1, now() + interval '3 days');
  if pg_temp.stock(v_item::text) <> 10
     or (select stock_deferred or stock_consumed is not null from public.orders where id = v_res_a) then
    raise exception 'FALLA 5a: reservar un plato sin receta no aparta nada ni queda aplazado';
  end if;
  -- El dueño le carga la receta al plato A después de reservar: 3 por porción.
  v_r := public.set_recipe(v_dish_a, 0, jsonb_build_array(
           jsonb_build_object('inventory_item_id', v_item, 'quantity_needed', 3)));
  if v_r->>'ok' is distinct from 'true' then raise exception 'FALLA 5a: set_recipe: %', v_r; end if;
  perform pg_temp.nobody();
  insert into t_late values (v_owner, v_cook, pg_temp.sess(v_cook), v_item::text, v_res_a, v_res_b, v_dish_b);
end $$;
grant select on t_late to authenticated;
-- La cocina (con «Cambiar el estado», por la API) empieza las dos.
select pg_temp.as_user(cook, csess) from t_late;
set local role authenticated;
update public.orders set status = 'preparando' where id = (select res_a from t_late);
update public.orders set status = 'preparando' where id = (select res_b from t_late);
reset role;
do $$
declare
  v_t record;
  v_r jsonb;
begin
  select * into v_t from t_late;
  perform pg_temp.nobody();
  if pg_temp.stock(v_t.item) <> 7
     or (select stock_deferred from public.orders where id = v_t.res_a)
     or (select (stock_consumed->>v_t.item)::numeric from public.orders where id = v_t.res_a) is distinct from 3 then
    raise exception 'FALLA 5a: con la receta cargada después de reservar, al empezar se descuentan 3 (stock %, %)',
      pg_temp.stock(v_t.item), (select stock_consumed from public.orders where id = v_t.res_a);
  end if;
  -- b) El plato B sigue sin receta: no hay nada que descontar.
  if (select stock_consumed from public.orders where id = v_t.res_b) is not null then
    raise exception 'FALLA 5b: sin receta al empezar no hay nada que descontar';
  end if;
  -- b) La receta del plato B llega ya empezada: ni servirla ni volverla a la cocina descuentan.
  perform pg_temp.as_user(v_t.owner, pg_temp.sess(v_t.owner));
  v_r := public.set_recipe(v_t.dish_b, 0, jsonb_build_array(
           jsonb_build_object('inventory_item_id', v_t.item, 'quantity_needed', 2)));
  if v_r->>'ok' is distinct from 'true' then raise exception 'FALLA 5b: set_recipe: %', v_r; end if;
  perform pg_temp.nobody();
  update public.orders set status = 'entregado' where id = v_t.res_b;
  update public.orders set status = 'preparando' where id = v_t.res_b;
  if pg_temp.stock(v_t.item) <> 7 or (select stock_consumed from public.orders where id = v_t.res_b) is not null then
    raise exception 'FALLA 5b: la reserva que empezó sin receta no descuenta al servirla ni al volver a la cocina (stock %)',
      pg_temp.stock(v_t.item);
  end if;
  -- a) Cancelada después, vuelven las 3.
  update public.orders set status = 'cancelada' where id = v_t.res_a;
  if pg_temp.stock(v_t.item) <> 10 then
    raise exception 'FALLA 5a: cancelada, vuelven las 3 (stock %)', pg_temp.stock(v_t.item);
  end if;
  raise notice '5a) con la receta cargada después de reservar, la cocina descuenta 3 al empezar; cancelada, vuelven · ok';
  raise notice '5b) sin receta al empezar no se descuenta, tampoco al servirla ni al volver a la cocina · ok';
end $$;
do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  v_set   jsonb := pg_temp.dish();
  v_res   uuid;
  v_n     int;
begin
  -- c) Una reserva con receta (1 por porción) que al empezar no tiene stock.
  perform pg_temp.as_user(v_owner, pg_temp.sess(v_owner));
  v_res := pg_temp.reserve(v_set->>'dish', 2, now() + interval '4 days');
  perform pg_temp.nobody();
  perform set_config('ojo.stock_move', 'on', true);
  update public.inventory_items set quantity = 0 where id = (v_set->>'item')::uuid;
  perform set_config('ojo.stock_move', 'off', true);
  update public.orders set status = 'preparando' where id = v_res;
  select count(*) into v_n from public.order_events e where e.order_id = v_res and e.event = 'ajuste';
  if (select stock_consumed from public.orders where id = v_res) is not null or v_n <> 1 then
    raise exception 'FALLA 5c: sin stock al empezar no se descuenta nada y queda un aviso (avisos %)', v_n;
  end if;
  -- Llega stock y la cocina la sirve: lo que faltó no se descuenta otra vez.
  perform set_config('ojo.stock_move', 'on', true);
  update public.inventory_items set quantity = 5 where id = (v_set->>'item')::uuid;
  perform set_config('ojo.stock_move', 'off', true);
  update public.orders set status = 'entregado' where id = v_res;
  select count(*) into v_n from public.order_events e where e.order_id = v_res and e.event = 'ajuste';
  if pg_temp.stock(v_set->>'item') <> 5 or v_n <> 1 then
    raise exception 'FALLA 5c: al servirla no se descuenta lo que faltó al empezar (stock %, avisos %)',
      pg_temp.stock(v_set->>'item'), v_n;
  end if;
  raise notice '5c) lo que faltó al empezar no se descuenta al servir ni deja otro aviso · ok';
end $$;
rollback;
