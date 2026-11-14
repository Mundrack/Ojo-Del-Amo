-- =====================================================================
-- P5b · Las pérdidas por plato, motivo y turno, y la calidad por plato ·
-- pruebas como postgres (CI; migración 20261016080000). Todo va en una
-- transacción que se deshace.
--
-- 1) finance_losses suma el plato rehecho, la cortesía y el plato quitado
--    del día, por tipo y por plato, y cuenta los errores por turno (sin la
--    cortesía).
-- 2) mkt_dish_quality cuenta cuántas veces se rehízo o se quitó el plato.
-- 3) Marketing no cuenta una cortesía como plato vendido.
-- 4) D119 (lote 6, r2; migración 20261104140000): lo devuelto por un plato
--    quitado va sin el 10 % de servicio, como en el flujo de caja.
-- =====================================================================
\set ON_ERROR_STOP on

begin;
do $$
declare
  v_owner uuid := gen_random_uuid();
  v_dish  uuid;
  v_order uuid;
  v_line  uuid;
  v_day   date := (now() at time zone 'America/Guayaquil')::date;
  v_r     jsonb;
  v_row   jsonb;
  v_units numeric;
begin
  insert into auth.users (id, email) values (v_owner, 'perdidas-reporte-' || v_owner || '@ci.test');
  update public.profiles set role = 'admin' where id = v_owner;
  select m.id into v_dish from public.menu_items m where m.is_active and m.price > 0 order by m.price, m.id limit 1;
  insert into public.orders (customer_name, order_type, payment_method, status, payment_status, subtotal, total, paid_at)
  values ('PRUEBA pérdidas', 'para_llevar', 'efectivo', 'entregado', 'pagada', 10, 10, now())
  returning id into v_order;
  insert into public.order_items (order_id, menu_item_id, name, quantity, unit_price, subtotal)
  values (v_order, v_dish, 'PRUEBA plato', 2, 5, 10) returning id into v_line;
  insert into public.order_adjustments (order_id, order_item_id, kind, item_snapshot, quantity, cost, amount,
                                        reason_code, authorized_by, status)
  values
    (v_order, v_line, 'remake', jsonb_build_object('menu_item_id', v_dish, 'name', 'PRUEBA plato'), 1, 1.50, 0,
     'wrong_dish', v_owner, 'entregado'),
    (v_order, null, 'courtesy', jsonb_build_object('menu_item_id', v_dish, 'name', 'PRUEBA plato'), 1, 0.80, 0,
     'regular_customer', v_owner, 'entregado'),
    (v_order, v_line, 'removal', jsonb_build_object('menu_item_id', v_dish, 'name', 'PRUEBA plato'), 1, 0, 5,
     'defective_not_replaceable', v_owner, 'aplicado');
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_owner, 'role', 'authenticated')::text, true);

  v_r := public.finance_losses(v_day, v_day);
  if v_r->>'ok' <> 'true'
     or (v_r->'kinds'->'remake'->>'cost')::numeric < 1.50
     or (v_r->'kinds'->'courtesy'->>'cost')::numeric < 0.80
     or (v_r->'kinds'->'removal'->>'refunded')::numeric < 5 then
    raise exception '1) finance_losses por tipo: %', v_r->'kinds';
  end if;
  select d into v_row from jsonb_array_elements(v_r->'dishes') d where d->>'menu_item_id' = v_dish::text;
  if (v_row->>'remakes')::int < 1 or (v_row->>'courtesies')::int < 1 or (v_row->>'removals')::int < 1 then
    raise exception '1) finance_losses por plato: %', v_row;
  end if;
  if (select sum((s->>'errors')::int) from jsonb_array_elements(v_r->'shifts') s) < 2 then
    raise exception '1) los errores por turno cuentan el rehecho y el quitado: %', v_r->'shifts';
  end if;
  raise notice '1) finance_losses: por tipo, por plato y los errores por turno · ok';

  v_r := public.mkt_dish_quality(v_day::text, v_day::text, '{}'::jsonb);
  select d into v_row from jsonb_array_elements(v_r->'data') d where d->>'menu_item_id' = v_dish::text;
  if v_r->>'ok' <> 'true' or (v_row->>'remakes')::int < 1 or (v_row->>'removals')::int < 1 then
    raise exception '2) mkt_dish_quality: %', v_r;
  end if;
  raise notice '2) mkt_dish_quality cuenta lo rehecho y lo quitado del plato · ok';

  select (d->>'units')::numeric into v_units
    from jsonb_array_elements(public.mkt_sales_by_item(v_day::text, v_day::text, '{}'::jsonb)->'data') d
   where d->>'menu_item_id' = v_dish::text;
  if v_units is null or v_units < 2 then
    raise exception '3) el pedido de prueba debía contar en Marketing: %', v_units;
  end if;
  insert into public.order_items (order_id, menu_item_id, name, quantity, unit_price, subtotal, line_kind)
  values (v_order, v_dish, 'PRUEBA plato', 1, 0, 0, 'cortesia');
  if (select (d->>'units')::numeric
        from jsonb_array_elements(public.mkt_sales_by_item(v_day::text, v_day::text, '{}'::jsonb)->'data') d
       where d->>'menu_item_id' = v_dish::text) is distinct from v_units then
    raise exception '3) Marketing no debía contar la cortesía como vendida';
  end if;
  raise notice '3) Marketing no cuenta la cortesía como plato vendido · ok';
end $$;
rollback;

-- 4) D119 (lote 6, r2; migración 20261104140000): lo devuelto va sin el 10 %
--    de servicio, como en el flujo de caja (D73). A un pedido de 3 platos de
--    10,00 con 3,00 de servicio se le quita uno: se devuelven 11,00, de los
--    que 1,00 es el servicio. «Platos quitados (devuelto)», la columna del
--    plato, la del motivo y los errores por turno dicen 10,00; antes 11,00.
begin;
do $$
declare
  v_owner uuid := gen_random_uuid();
  v_dish  uuid;
  v_order uuid;
  v_line  uuid;
  v_day   date := date '2025-06-18';
  v_r     jsonb;
begin
  insert into auth.users (id, email) values (v_owner, 'perdidas-servicio-' || v_owner || '@ci.test');
  update public.profiles set role = 'admin' where id = v_owner;
  insert into public.menu_items (name, category, price, is_active, sort_order)
  values ('PRUEBA D119 plato', (select key from public.menu_categories order by key limit 1), 10.00, true, 999)
  returning id into v_dish;
  insert into public.orders (customer_name, order_type, payment_method, status, payment_status, subtotal,
                             service_charge, total, paid_at, created_at)
  values ('PRUEBA D119 pérdidas', 'restaurante', 'efectivo', 'entregado', 'pagada', 20, 2, 22,
          '2025-06-18T12:00:00-05:00', '2025-06-18T12:00:00-05:00')
  returning id into v_order;
  insert into public.order_items (order_id, menu_item_id, name, quantity, unit_price, subtotal)
  values (v_order, v_dish, 'PRUEBA D119 plato', 2, 10, 20) returning id into v_line;
  insert into public.order_adjustments (order_id, order_item_id, kind, item_snapshot, quantity, cost, amount,
                                        service_share, reason_code, authorized_by, status, created_at)
  values (v_order, v_line, 'removal', jsonb_build_object('menu_item_id', v_dish, 'name', 'PRUEBA D119 plato'),
          1, 0, 11, 1, 'defective_not_replaceable', v_owner, 'aplicado', '2025-06-18T09:00:00-05:00');
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  v_r := public.finance_losses(v_day, v_day);
  if (v_r->'kinds'->'removal'->>'refunded')::numeric is distinct from 10.00
     or (select (d->>'refunded')::numeric from jsonb_array_elements(v_r->'dishes') d
          where d->>'menu_item_id' = v_dish::text) is distinct from 10.00
     or (select (x->>'refunded')::numeric from jsonb_array_elements(v_r->'reasons') x
          where x->>'kind' = 'removal' and x->>'reason_code' = 'defective_not_replaceable') is distinct from 10.00
     or (select (s->>'cost')::numeric from jsonb_array_elements(v_r->'shifts') s where s->>'shift' = 'morning')
        is distinct from 10.00 then
    raise exception '4) lo devuelto sin el 10 %% de servicio debía ser 10,00: %', v_r;
  end if;
  raise notice '4) D119: lo devuelto por un plato quitado va sin el 10 %% de servicio (10,00, como el flujo) · ok';
end $$;
rollback;
