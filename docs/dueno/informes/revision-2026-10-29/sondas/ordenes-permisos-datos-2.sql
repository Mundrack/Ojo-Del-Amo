-- =====================================================================
-- Sonda ordenes-permisos-datos-2 · E3, lente «Permisos y datos personales»
-- (plan maestro del 29-oct, fila O13, N3). Solo con
--   node ../herramientas-claude/sonda-rollback.mjs <este archivo>
-- (una transacción que SIEMPRE se deshace). Datos: solo «PRUEBA …».
--
-- Dos reservas iguales del panel (create_order como el dueño, 3 platos con
-- 1 de un insumo de prueba con 10 en stock): su stock queda aplazado (4.4).
--   · Control: la cocina (orders.view + orders.update_status) la pasa a
--     «preparando» por la API → se descuentan 3.
--   · N3: la misma cocina primero hace PATCH de stock_deferred = false y
--     después la pasa a «preparando» → ¿se descuenta algo?
--   · Lo mismo con alguien que solo tiene payments.confirm (la policy de
--     UPDATE también lo deja entrar).
-- Y qué rastro queda del cambio de stock_deferred (eventos y bitácora).
-- =====================================================================

create or replace function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    case when p_uid is null then ''
         else json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text end, true);
end $$;
create or replace function pg_temp.mk_owner() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'prueba-n3-duenio-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
create or replace function pg_temp.mk_staff(p_keys text[]) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid(); v_role uuid; k text;
begin
  insert into auth.users (id, email) values (v_id, 'prueba-n3-personal-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA personal N3', 'prueba-n3-personal-' || v_id || '@ci.test', 'active', false);
  insert into public.roles (name) values ('PRUEBA rol N3 ' || v_id) returning id into v_role;
  foreach k in array p_keys loop
    insert into public.role_permissions (role_id, permission_key) values (v_role, k);
  end loop;
  insert into public.staff_roles (user_id, role_id, branch_id)
  values (v_id, v_role, (select id from public.branches where is_default limit 1));
  return v_id;
end $$;
create or replace function pg_temp.reserve(p_dish uuid) returns uuid language plpgsql as $$
declare v_r jsonb;
begin
  v_r := public.create_order(jsonb_build_object('customer_name', 'PRUEBA reserva N3', 'order_type', 'reserva',
           'payment_method', 'transferencia', 'reservation_at', now() + interval '2 days', 'people_count', 2),
         jsonb_build_array(jsonb_build_object('menu_item_id', p_dish, 'quantity', 3)));
  if v_r->>'order_id' is null then raise exception 'PRUEBA: no se creó la reserva: %', v_r; end if;
  return (v_r->>'order_id')::uuid;
end $$;
create or replace function pg_temp.stock(p_item uuid) returns numeric language sql as $$
  select quantity from public.inventory_items where id = p_item;
$$;
-- Un UPDATE de orders como p_uid (rol authenticated); el resultado, sin deshacer.
create or replace function pg_temp.patch(p_uid uuid, p_order uuid, p_set text) returns text
language plpgsql as $$
declare n int;
begin
  perform pg_temp.as_user(p_uid);
  set local role authenticated;
  execute format('update public.orders set %s where id = %L', p_set, p_order);
  get diagnostics n = row_count;
  reset role;
  perform pg_temp.as_user(null);
  return n || ' fila(s)';
exception when others then
  return 'FRENADO ' || sqlstate || ': ' || left(sqlerrm, 120);
end $$;

do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  v_cook  uuid := pg_temp.mk_staff(array['orders.view', 'orders.update_status']);
  v_till  uuid := pg_temp.mk_staff(array['payments.confirm']);
  v_dish  uuid;
  v_item  uuid;
  v_a     uuid;
  v_b     uuid;
  v_c     uuid;
  v_ev0   int;
  v_au0   int;
begin
  perform pg_temp.as_user(null);
  insert into public.menu_items (name, category, price, is_active)
  values ('PRUEBA plato N3', (select category from public.menu_items where is_active order by id limit 1), 6.00, true)
  returning id into v_dish;
  insert into public.inventory_items (name, unit, quantity, avg_cost) values ('PRUEBA insumo N3', 'kg', 10, 2)
  returning id into v_item;
  insert into public.recipes (menu_item_id, inventory_item_id, quantity_needed) values (v_dish, v_item, 1);

  perform pg_temp.as_user(v_owner);
  v_a := pg_temp.reserve(v_dish);
  v_b := pg_temp.reserve(v_dish);
  v_c := pg_temp.reserve(v_dish);
  perform pg_temp.as_user(null);
  raise notice 'Tres reservas de 3 platos: stock % · aplazado % / % / %', pg_temp.stock(v_item),
    (select stock_deferred from public.orders where id = v_a), (select stock_deferred from public.orders where id = v_b),
    (select stock_deferred from public.orders where id = v_c);

  -- Control.
  raise notice 'Control · la cocina pasa la reserva A a «preparando»: % → stock % · stock_consumed %',
    pg_temp.patch(v_cook, v_a, 'status = ''preparando'''), pg_temp.stock(v_item),
    (select stock_consumed from public.orders where id = v_a);

  -- N3 con la cocina.
  v_ev0 := (select count(*) from public.order_events where order_id = v_b);
  v_au0 := (select count(*) from public.audit_log where target_id = v_b::text);
  raise notice 'N3 · la cocina, PATCH stock_deferred = false en B: %', pg_temp.patch(v_cook, v_b, 'stock_deferred = false');
  raise notice 'N3 · rastro del cambio: eventos nuevos % · filas nuevas de bitácora %',
    (select count(*) from public.order_events where order_id = v_b) - v_ev0,
    (select count(*) from public.audit_log where target_id = v_b::text) - v_au0;
  raise notice 'N3 · la cocina pasa B a «preparando»: % → stock % · stock_consumed % · stock_deferred %',
    pg_temp.patch(v_cook, v_b, 'status = ''preparando'''), pg_temp.stock(v_item),
    (select stock_consumed from public.orders where id = v_b), (select stock_deferred from public.orders where id = v_b);

  -- N3 con quien solo cobra.
  raise notice 'N3 · solo payments.confirm, PATCH stock_deferred = false en C: %',
    pg_temp.patch(v_till, v_c, 'stock_deferred = false');
  raise notice 'N3 · y la cocina pasa C a «preparando»: % → stock % · stock_consumed %',
    pg_temp.patch(v_cook, v_c, 'status = ''preparando'''), pg_temp.stock(v_item),
    (select stock_consumed from public.orders where id = v_c);
  raise notice 'Resultado: 3 reservas de 3 platos empezadas; el stock debía bajar 9 (10 → 1) y quedó en %',
    pg_temp.stock(v_item);

  -- Quien cobra y ve Órdenes (orders.view + payments.confirm, sin cambiar estados).
  perform pg_temp.as_user(v_owner);
  v_c := pg_temp.reserve(v_dish);
  perform pg_temp.as_user(null);
  v_till := pg_temp.mk_staff(array['orders.view', 'payments.confirm']);
  raise notice 'N3 · orders.view + payments.confirm, PATCH stock_deferred = false en D: % → stock_deferred %',
    pg_temp.patch(v_till, v_c, 'stock_deferred = false'), (select stock_deferred from public.orders where id = v_c);
  raise notice 'N3 · orders.view + payments.confirm, PATCH de status en D: %',
    pg_temp.patch(v_till, v_c, 'status = ''preparando''');
end $$;
