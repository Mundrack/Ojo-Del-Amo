-- Cálculos de H21 con datos de ejemplo, como postgres: el engagement de cada
-- plataforma, el outlier (media + 2σ, con al menos 5 publicaciones) y la
-- cobertura de inventario con la cantidad a comprar dan exactos.
-- Corre en la CI contra el Supabase local:
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f scripts/sql/verificar-ia-datos.sql
-- Todo va en una transacción que se deshace al final: no deja filas.
begin;

do $$
declare
  v_comp  uuid;
  v_few   uuid;
  v_item  uuid;
  v_rows  integer;
  v_out   integer;
  v_eng   numeric;
  r       record;
begin
  -- Engagement por plataforma (docs/16 §7).
  if public.post_engagement('instagram', 1000, 100, 10, null, null) <> 230 then
    raise exception 'H21: engagement de Instagram mal calculado';
  end if;
  if public.post_engagement('tiktok', 1000, 10, 2, 3, 4) <> 80 then
    raise exception 'H21: engagement de TikTok mal calculado';
  end if;
  if public.post_engagement('youtube', 1000, 10, 2, null, null) <> 66 then
    raise exception 'H21: engagement de YouTube mal calculado';
  end if;

  -- Outlier: nueve publicaciones parejas (230) y una que se dispara (7900).
  insert into public.competitors (name, platform, handle)
  values ('Prueba IA', 'instagram', 'prueba_ia_sql') returning id into v_comp;
  for i in 1..9 loop
    insert into public.competitor_posts (competitor_id, url, post_type, published_at, views, likes, comments)
    values (v_comp, 'https://example.com/ia/' || i, 'video_corto', now() - make_interval(days => i), 1000, 100, 10);
  end loop;
  insert into public.competitor_posts (competitor_id, url, post_type, published_at, views, likes, comments)
  values (v_comp, 'https://example.com/ia/top', 'video_corto', now() - interval '12 hours', 50000, 2000, 300);
  select count(*), count(*) filter (where is_outlier)
    into v_rows, v_out
    from public.competitor_board_rows(current_date - 30, current_date)
   where competitor_id = v_comp;
  select engagement into v_eng
    from public.competitor_board_rows(current_date - 30, current_date)
   where url = 'https://example.com/ia/top';
  if v_rows <> 10 or v_out <> 1 or v_eng <> 7900 then
    raise exception 'H21: outlier o engagement inesperado (filas %, outliers %, engagement %)', v_rows, v_out, v_eng;
  end if;

  -- Con menos de 5 publicaciones no se decide (null).
  insert into public.competitors (name, platform, handle)
  values ('Prueba IA pocos', 'tiktok', 'prueba_ia_pocos') returning id into v_few;
  insert into public.competitor_posts (competitor_id, url, post_type, published_at, likes, comments)
  values (v_few, 'https://example.com/ia/pocos', 'foto', now() - interval '1 day', 5, 1);
  if exists (select 1 from public.competitor_board_rows(current_date - 30, current_date)
              where competitor_id = v_few and is_outlier is not null) then
    raise exception 'H21: con una sola publicación no debería decidir el outlier';
  end if;

  -- Cobertura: 3 kg por día en 7 de los últimos 28 días = 0,75 kg diarios;
  -- stock 10, mínimo 2, plazo 2 y margen 3 → cobertura 13,3 días y compra
  -- 0,75 × (7 + 2 + 3) + 2 − 10 = 1 kg.
  update public.app_settings set value = '2'::jsonb where key = 'purchase_lead_days';
  update public.app_settings set value = '3'::jsonb where key = 'purchase_safety_days';
  insert into public.inventory_items (name, unit, quantity, min_quantity)
  values ('Prueba cobertura H21', 'kg', 10, 2) returning id into v_item;
  for i in 1..7 loop
    insert into public.orders (customer_name, order_type, status, payment_status, payment_method,
                               subtotal, total, table_number, stock_consumed, created_at)
    values ('Prueba cobertura H21', 'restaurante', 'entregado', 'pagada', 'efectivo',
            1, 1, 1, jsonb_build_object(v_item::text, 3), now() - make_interval(days => i));
  end loop;
  select * into r from public.inventory_coverage_rows(4) where inventory_item_id = v_item;
  if r.daily_demand <> 0.75 or r.coverage_days <> 13.3 or r.suggested_qty <> 1
     or r.trend <> 'sube' or r.forecast_confidence <> 'baja' then
    raise exception 'H21: cobertura inesperada: %', row_to_json(r);
  end if;
  raise notice 'H21: engagement, outliers y cobertura exactos';
end $$;

rollback;

-- ---------------------------------------------------------------------
-- D86 (F-341, F-342; migración 20261030025000): Marketing → Platos y el lote
-- de la IA cuentan lo vendido por la fecha de venta, como Finanzas (una
-- reserva, el día de la reserva), y el lote solo lo vendido (sin cortesías
-- ni platos quitados). Semana A: 2023-05-01 a 05-07; semana B: 05-08 a 05-14.
-- ---------------------------------------------------------------------
begin;

do $$
declare
  v_admin uuid := gen_random_uuid();
  v_dish  uuid;
  v_o1    uuid;
  v_o2    uuid;
  v_only  jsonb;
  v_r     jsonb;
  v_row   jsonb;
  v_units int[];
begin
  insert into auth.users (id, email) values (v_admin, 'd86-admin-' || v_admin || '@ci.test');
  update public.profiles set role = 'admin' where id = v_admin;
  insert into public.menu_items (name, category, price, is_active, sort_order)
  values ('PRUEBA D86 plato', (select key from public.menu_categories order by key limit 1), 5, false, 996)
  returning id into v_dish;
  v_only := jsonb_build_object('menu_item_id', v_dish);
  -- En el local, la semana A: 2 vendidos y 1 de cortesía.
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method,
                             subtotal, total, table_number, created_at)
  values ('PRUEBA D86', 'restaurante', 'entregado', 'pagada', 'efectivo', 10, 10, 1,
          '2023-05-03T12:00:00-05:00')
  returning id into v_o1;
  insert into public.order_items (order_id, menu_item_id, name, quantity, unit_price, subtotal, line_kind)
  values (v_o1, v_dish, 'PRUEBA D86 plato', 2, 5, 10, 'normal'),
         (v_o1, v_dish, 'PRUEBA D86 plato', 1, 0, 0, 'cortesia');
  -- Una reserva hecha el jueves de la semana A para el miércoles de la B, a las 20:00: 3 platos.
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method,
                             subtotal, total, delivery_fee, created_at, reservation_at)
  values ('PRUEBA D86', 'reserva', 'nueva', 'pendiente', 'transferencia', 15, 15, 0,
          '2023-05-04T12:00:00-05:00', '2023-05-10T20:00:00-05:00')
  returning id into v_o2;
  insert into public.order_items (order_id, menu_item_id, name, quantity, unit_price, subtotal)
  values (v_o2, v_dish, 'PRUEBA D86 plato', 3, 5, 15);

  -- Como el dueño: Platos de Marketing y Platos de Finanzas dicen lo mismo.
  perform set_config('request.jwt.claims',
    json_build_object('sub', v_admin, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  set local role authenticated;
  v_units := array[
    (select (d->>'units')::int from jsonb_array_elements(
       public.mkt_sales_by_item('2023-05-01', '2023-05-07', v_only)->'data') d),
    (select (d->>'units')::int from jsonb_array_elements(
       public.mkt_sales_by_item('2023-05-08', '2023-05-14', v_only)->'data') d),
    (select (d->>'units')::int from jsonb_array_elements(
       public.finance_dish_margin('2023-05-01', '2023-05-07')->'data') d where d->>'id' = v_dish::text),
    (select (d->>'units')::int from jsonb_array_elements(
       public.finance_dish_margin('2023-05-08', '2023-05-14')->'data') d where d->>'id' = v_dish::text),
    -- El día y la hora de los filtros son los de la venta: el miércoles a las 20:00 (y el
    -- jueves en que se reservó, nada).
    (select (d->>'units')::int from jsonb_array_elements(
       public.mkt_sales_by_item('2023-05-08', '2023-05-14',
         v_only || '{"weekday": 3, "hour_from": 20, "hour_to": 20}')->'data') d),
    (select (d->>'units')::int from jsonb_array_elements(
       public.mkt_sales_by_item('2023-05-01', '2023-05-07', v_only || '{"weekday": 4}')->'data') d)];
  v_r := public.mkt_sales_by_item('2023-05-08', '2023-05-14', v_only);
  reset role;
  if v_units is distinct from array[2, 3, 2, 3, 3, null]::int[] then
    raise exception 'D86: Platos de Marketing (A, B), de Finanzas (A, B) y los filtros de la venta → %', v_units;
  end if;
  select d into v_row from jsonb_array_elements(v_r->'data') d;
  if (v_row->>'revenue')::numeric is distinct from 15 or (v_row->>'orders')::int is distinct from 1 then
    raise exception 'D86: la reserva en la semana B → %', v_r;
  end if;

  -- Como la Edge Function: el lote recibe lo mismo (sin la cortesía y la reserva en su semana).
  perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
  v_units := array[
    (select (s->>'units')::int from jsonb_array_elements(public.ai_week_input('2023-05-08')->'sales') s
      where s->>'menu_item_id' = v_dish::text),
    (select (s->>'units')::int from jsonb_array_elements(public.ai_week_input('2023-05-15')->'sales') s
      where s->>'menu_item_id' = v_dish::text)];
  if v_units is distinct from array[2, 3] then
    raise exception 'D86: el lote de la IA (semana A, semana B) → %', v_units;
  end if;
  raise notice 'D86: Platos, Finanzas y el lote cuentan por la fecha de venta y solo lo vendido';
end $$;

rollback;
