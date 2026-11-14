-- =====================================================================
-- Sonda ordenes-dinero-stock-3 (E3, lente «Dinero y stock», filas O18 y O20)
-- Se corre SOLO con: node ../herramientas-claude/sonda-rollback.mjs <este archivo>
-- (una transacción que siempre se deshace). Datos «PRUEBA …».
--
-- Qué reproduce (4.4, docs/03 «La reserva descuenta su stock el día de la
-- reserva»): la decisión de aplazar el stock de una reserva se toma AL
-- RESERVAR, con las recetas de ese momento (create_order: v_defer exige que
-- las líneas tengan insumos). Si la receta del plato se carga DESPUÉS de
-- reservar, la reserva queda con stock_deferred = false y stock_consumed =
-- null, y order_status_guard (rama 4.4) no descuenta nada cuando la cocina
-- la empieza: el plato se sirve y el inventario no baja.
-- Control: la misma reserva con la receta ya cargada al reservar sí descuenta.
-- =====================================================================
\set ON_ERROR_STOP on
select set_config('ojo.sri_dispatched', '1', true);

create or replace function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
declare v_session uuid;
begin
  if p_uid is null then
    perform set_config('request.jwt.claims', '', true);
    return;
  end if;
  select id into v_session from auth.sessions where user_id = p_uid limit 1;
  if v_session is null then
    v_session := gen_random_uuid();
    insert into auth.sessions (id, user_id, created_at, updated_at, aal) values (v_session, p_uid, now(), now(), 'aal1');
  end if;
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2', 'session_id', v_session,
      'amr', jsonb_build_array(jsonb_build_object('method', 'password',
                                                   'timestamp', floor(extract(epoch from now())) - 30)))::text,
    true);
end $$;
create or replace function pg_temp.mk_owner() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'sonda-ds3-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- Una reserva del panel, como en verificar-reserva-stock.sql (para dentro de 20 días).
create or replace function pg_temp.reserve(p_dish uuid, p_qty int) returns uuid language plpgsql as $$
declare v_r jsonb;
begin
  v_r := public.create_order(jsonb_build_object('client_ref', gen_random_uuid(),
           'customer_name', 'PRUEBA sonda reserva', 'order_type', 'reserva',
           'payment_method', 'transferencia', 'reservation_at', now() + interval '20 days', 'people_count', 2),
         jsonb_build_array(jsonb_build_object('menu_item_id', p_dish, 'quantity', p_qty)));
  if v_r->>'order_id' is null then raise exception 'no se creó la reserva: %', v_r; end if;
  return (v_r->>'order_id')::uuid;
end $$;
create or replace function pg_temp.state(p_order uuid) returns text language sql as $$
  select format('status=%s stock_deferred=%s stock_consumed=%s movimientos=%s eventos_ajuste=%s',
                o.status, o.stock_deferred, coalesce(o.stock_consumed::text, 'null'),
                (select count(*) from public.inventory_movements m where m.order_id = o.id),
                (select count(*) from public.order_events e where e.order_id = o.id and e.event = 'ajuste'))
    from public.orders o where o.id = p_order;
$$;

do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  v_x     uuid;
  v_y     uuid;
  v_ins   uuid;
  v_r1    uuid;
  v_r2    uuid;
begin
  perform pg_temp.as_user(null);
  insert into public.menu_categories (key, label, sort_order) values ('prueba_sonda_dinero_tres', 'PRUEBA sonda ds3', 995);
  insert into public.menu_items (name, category, price, is_active, tax_category)
  values ('PRUEBA ds3 plato sin receta todavía', 'prueba_sonda_dinero_tres', 8.00, true, 'general') returning id into v_x;
  insert into public.menu_items (name, category, price, is_active, tax_category)
  values ('PRUEBA ds3 plato con receta', 'prueba_sonda_dinero_tres', 8.00, true, 'general') returning id into v_y;
  insert into public.inventory_items (name, unit, quantity, avg_cost) values ('PRUEBA ds3 insumo', 'u', 10, 1)
  returning id into v_ins;
  insert into public.recipes (menu_item_id, inventory_item_id, quantity_needed) values (v_y, v_ins, 1);

  perform pg_temp.as_user(v_owner);
  v_r1 := pg_temp.reserve(v_x, 3);
  v_r2 := pg_temp.reserve(v_y, 3);
  raise notice '1 al reservar · R1 (plato sin receta): % · R2 (con receta): % · insumo=%',
    pg_temp.state(v_r1), pg_temp.state(v_r2), (select quantity from public.inventory_items where id = v_ins);

  -- El dueño carga la receta del plato de R1 después de reservar (lo que hizo
  -- la siembra del 23-oct en esta base con las recetas de la carta).
  perform pg_temp.as_user(null);
  insert into public.recipes (menu_item_id, inventory_item_id, quantity_needed) values (v_x, v_ins, 1);
  raise notice '2 receta cargada: lo que R1 pide ahora = % u',
    (select sum(n.needed) from public.order_items i cross join lateral public.order_line_stock_needs(i.id, i.quantity) n
      where i.order_id = v_r1);

  -- El día de la reserva la cocina las empieza y las sirve.
  perform pg_temp.as_user(v_owner);
  update public.orders set status = 'preparando' where id in (v_r1, v_r2);
  update public.orders set status = 'entregado' where id in (v_r1, v_r2);
  raise notice '3 empezadas y servidas · R1: % · R2: % · insumo=% (con las dos descontadas serían 4)',
    pg_temp.state(v_r1), pg_temp.state(v_r2), (select quantity from public.inventory_items where id = v_ins);
end $$;
