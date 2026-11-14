-- =====================================================================
-- «Producción posible» (D48; F-307, pedido 5a del dueño) y el mínimo
-- efectivo de las compras sugeridas (F-322); migración 20261029220000 ·
-- pruebas como postgres (CI). Cada bloque va en una transacción que se
-- deshace; los platos que ya había se ocultan dentro de ella, así que solo
-- cuentan los platos, los insumos y las ventas «PRUEBA A8» de cada bloque.
-- Los platos de prueba van con IVA 0 % (tarifa «zero»): la cifra no depende
-- del régimen de la base, salvo en §4, que prueba el IVA.
--
-- 1) El caso de la prueba vieja de Finanzas (i1 = 10, i2 = 3; Rack = 2 × i1
--    + 1 × i2 a 5,00; Hamburguesa = 4 × i1 con variantes de 4,00 y 6,00),
--    sin ventas: partes iguales. «Si solo» 3 y 2 (la suma de máximos daba
--    25); con la mezcla, 3 1/3 porciones hasta que se acaba i1: 1 Rack y 2
--    Hamburguesas, 15,00 sin IVA (nunca 25; lo mejor posible es 20), y el
--    stock alcanza (i1: 2 + 8 = 10). 1b) Cuando un insumo se acaba, los
--    platos que no lo usan siguen (1 A y 10 B).
-- 2) Con ventas 3 Rack : 1 Hamburguesa: 4 porciones de la mezcla, i1 e i2 se
--    acaban juntos (va primero i1 por nombre), 3 Rack y 1 Hamburguesa,
--    20,00, y el stock dura 56 días al ritmo de venta. Una venta de hace 60
--    días no entra en 8 semanas y sí en 12 (3 Rack y 1 Hamburguesa, 60 días);
--    un pedido cancelado y una cortesía nunca entran.
-- 3) Una variante vendida usa su receta; un combo vendido, la del combo y su
--    precio; un plato archivado o oculto no entra, ni sus ventas.
-- 4) El precio sin IVA: 11,50 con IVA general del 15 % → 10,00, con
--    sri_tax_rate como la factura; tarifa 0 % → 11,50.
-- 5) Quién: el dueño, inventory.view, inventory.manage y finance.view ven la
--    misma cifra (F-307: antes la carta se leía con la RLS de cada uno); sin
--    permiso o un cliente, forbidden; anon no la ejecuta. p_weeks de 1 a 12.
-- 6) F-322: la compra sugerida completa el mínimo efectivo (el mayor entre
--    el manual y la receta del plato × su objetivo de los platos activos),
--    sin insumos archivados ni platos ocultos.
-- 7) Invariante con cinco platos que comparten tres insumos: lo alcanzable
--    nunca pasa del stock ni de «si solo», la venta nunca pasa de la suma de
--    máximos, y «si solo» es lo que marca «Agotado» (menu_portions_available).
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal1')::text, true);
$$;
create or replace function pg_temp.no_user() returns void language sql as $$
  select set_config('request.jwt.claims', '', true);
$$;
create or replace function pg_temp.mk_admin() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'a8-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- Una persona del personal con esos permisos en todas las sucursales.
create or replace function pg_temp.mk_staff(p_keys text[]) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid(); v_role uuid; k text;
begin
  insert into auth.users (id, email) values (v_id, 'a8-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA A8', 'a8-' || v_id || '@ci.test', 'active', false);
  insert into public.roles (name) values ('PRUEBA A8 ' || v_id) returning id into v_role;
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
  insert into auth.users (id, email) values (v_id, 'a8-cliente-' || v_id || '@ci.test');
  return v_id;
end $$;
-- Solo la carta de prueba: los platos que ya había se ocultan (se deshace).
create or replace function pg_temp.only_test_menu() returns void language sql as $$
  update public.menu_items set is_active = false where is_active;
$$;
-- Un plato de prueba, sin sesión (la tarifa de IVA solo se fija así).
create or replace function pg_temp.dish(p_name text, p_price numeric, p_variants jsonb default '[]'::jsonb,
                                        p_combo numeric default null, p_tax text default 'zero')
returns uuid language plpgsql as $$
declare v uuid;
begin
  perform pg_temp.no_user();
  insert into public.menu_items (name, category, price, is_active, variants, combo_extra_price, tax_category)
  values (p_name, (select category from public.menu_items order by id limit 1), p_price, true,
          p_variants, p_combo, p_tax)
  returning id into v;
  return v;
end $$;
create or replace function pg_temp.item(p_name text, p_qty numeric, p_min numeric default null)
returns uuid language plpgsql as $$
declare v uuid;
begin
  insert into public.inventory_items (name, unit, quantity, min_quantity, avg_cost)
  values (p_name, 'u', p_qty, p_min, 1) returning id into v;
  return v;
end $$;
create or replace function pg_temp.line(p_dish uuid, p_item uuid, p_qty numeric,
                                        p_variant text default null, p_combo boolean default false)
returns void language sql as $$
  insert into public.recipes (menu_item_id, inventory_item_id, quantity_needed, variant_key, is_combo)
  values (p_dish, p_item, p_qty, p_variant, p_combo);
$$;
-- Una venta entregada de hace p_days_ago días (sin sesión, como la caja); o
-- un pedido cancelado, o una cortesía (que no son ventas).
create or replace function pg_temp.sell(p_dish uuid, p_qty int, p_variant text default null,
                                        p_combo boolean default false, p_days_ago int default 3,
                                        p_status text default 'entregado', p_kind text default 'normal')
returns void language plpgsql as $$
declare v_order uuid;
begin
  perform pg_temp.no_user();
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method,
                             subtotal, total, table_number, created_at)
  values ('PRUEBA A8', 'restaurante', p_status::public.order_status,
          (case when p_status = 'cancelada' then 'pendiente' else 'pagada' end)::public.payment_status,
          'efectivo', p_qty, p_qty, 1, now() - make_interval(days => p_days_ago))
  returning id into v_order;
  insert into public.order_items (order_id, menu_item_id, name, quantity, unit_price, subtotal,
                                  variant_key, combo, line_kind)
  values (v_order, p_dish, 'PRUEBA A8', p_qty, 1, p_qty, p_variant, p_combo, p_kind);
end $$;
-- La fila de un plato en la respuesta.
create or replace function pg_temp.row_of(r jsonb, p_dish uuid) returns jsonb language sql as $$
  select e from jsonb_array_elements(r->'dishes') e where e->>'id' = p_dish::text;
$$;
-- La función como el dueño (la sesión queda puesta).
create or replace function pg_temp.call(p_weeks int default 8) returns jsonb language plpgsql as $$
begin
  perform pg_temp.as_user(pg_temp.mk_admin());
  return public.inventory_production_possible(p_weeks);
end $$;
-- El caso de §1 y §2: {rack, burger, i1, i2}.
create or replace function pg_temp.rack_and_burger() returns jsonb language plpgsql as $$
declare v_i1 uuid; v_i2 uuid; v_rack uuid; v_burger uuid;
begin
  perform pg_temp.only_test_menu();
  v_i1 := pg_temp.item('PRUEBA A8 i1', 10);
  v_i2 := pg_temp.item('PRUEBA A8 i2', 3);
  v_rack := pg_temp.dish('PRUEBA A8 Rack', 5.00);
  v_burger := pg_temp.dish('PRUEBA A8 Hamburguesa', null,
    '[{"key": "sencilla", "label": "Sencilla", "price": 4.00}, {"key": "doble", "label": "Doble", "price": 6.00}]');
  perform pg_temp.line(v_rack, v_i1, 2);
  perform pg_temp.line(v_rack, v_i2, 1);
  perform pg_temp.line(v_burger, v_i1, 4);
  return jsonb_build_object('rack', v_rack, 'burger', v_burger, 'i1', v_i1, 'i2', v_i2);
end $$;

-- ---------------------------------------------------------------------
-- 1) El caso de la prueba vieja, sin ventas: partes iguales
-- ---------------------------------------------------------------------
begin;
do $$
declare
  s jsonb := pg_temp.rack_and_burger();
  r jsonb;
  rack jsonb;
  burger jsonb;
begin
  r := pg_temp.call();
  rack := pg_temp.row_of(r, (s->>'rack')::uuid);
  burger := pg_temp.row_of(r, (s->>'burger')::uuid);
  if r->>'ok' <> 'true' or (r->>'weeks')::int <> 8
     or r->'sample'->>'fallback_equal_shares' <> 'true' or (r->'sample'->>'portions')::numeric <> 0 then
    raise exception 'FALLA 1a: sin ventas tenía que repartir en partes iguales: %', r - 'dishes';
  end if;
  if jsonb_array_length(r->'dishes') <> 2 then
    raise exception 'FALLA 1b: tenían que salir los dos platos de prueba: %', r->'dishes';
  end if;
  -- «Si solo»: Rack min(10/2, 3/1) = 3; Hamburguesa 10/4 = 2 (la suma de máximos daba 25).
  if (rack->>'possible_alone')::numeric <> 3 or (burger->>'possible_alone')::numeric <> 2 then
    raise exception 'FALLA 1c: «si solo» tenía que ser 3 y 2: % / %', rack, burger;
  end if;
  -- La mezcla: 3 1/3 porciones hasta que se acaba i1 (1 2/3 de cada uno);
  -- al entero, 1 y 1, y con lo que sobra (i1 = 4) entra una Hamburguesa más.
  if (rack->>'achievable')::numeric <> 1 or (burger->>'achievable')::numeric <> 2
     or (r->'achievable'->>'portions')::numeric <> 3 then
    raise exception 'FALLA 1d: alcanzable tenía que ser 1 Rack y 2 Hamburguesas: % / % / %', rack, burger, r->'achievable';
  end if;
  -- Sin IVA (tarifa 0 %): la Hamburguesa sin variante vale el promedio, 5,00.
  if (rack->>'unit_price_net')::numeric <> 5 or (burger->>'unit_price_net')::numeric <> 5
     or (rack->>'net')::numeric <> 5 or (burger->>'net')::numeric <> 10
     or (r->'achievable'->>'net')::numeric <> 15 then
    raise exception 'FALLA 1e: la venta alcanzable tenía que ser 5 + 10 = 15: %', r;
  end if;
  -- Nunca la suma de máximos (25) y nunca más de lo mejor posible (20).
  if (r->'achievable'->>'net')::numeric >= 25 or (r->'achievable'->>'net')::numeric > 20 then
    raise exception 'FALLA 1f: la cifra volvió a inflarse: %', r->'achievable';
  end if;
  -- El stock alcanza: i1 = 1 × 2 + 2 × 4 = 10; i2 = 1 × 1 = 1.
  if (rack->>'achievable')::numeric * 2 + (burger->>'achievable')::numeric * 4 > 10
     or (rack->>'achievable')::numeric > 3 then
    raise exception 'FALLA 1g: lo alcanzable pasa del stock';
  end if;
  if r->'first_to_run_out'->>'name' <> 'PRUEBA A8 i1' or r->'days_covered' <> 'null'::jsonb then
    raise exception 'FALLA 1h: se acaba primero i1 y sin ventas no hay días: % / %', r->'first_to_run_out', r->'days_covered';
  end if;
  raise notice 'OK 1: sin ventas, 1 Rack y 2 Hamburguesas (15,00 < 25); se acaba i1';
end $$;
rollback;

-- 1b) Cuando un insumo se acaba, los platos que no lo usan siguen: A pide
--     a1 (hay 1) y B pide b1 (hay 10), sin ventas. En la primera vuelta 2
--     porciones de la mezcla (1 A y 1 B) acaban a1; después B sigue sola
--     con los 9 de b1: 1 A y 10 B. Con una sola vuelta serían 1 y 1.
begin;
do $$
declare v_a uuid; v_b uuid; v_a1 uuid; v_b1 uuid; r jsonb;
begin
  perform pg_temp.only_test_menu();
  v_a1 := pg_temp.item('PRUEBA A8 a1', 1);
  v_b1 := pg_temp.item('PRUEBA A8 b1', 10);
  v_a := pg_temp.dish('PRUEBA A8 A', 3.00);
  v_b := pg_temp.dish('PRUEBA A8 B', 2.00);
  perform pg_temp.line(v_a, v_a1, 1);
  perform pg_temp.line(v_b, v_b1, 1);
  r := pg_temp.call();
  if (pg_temp.row_of(r, v_a)->>'achievable')::numeric <> 1
     or (pg_temp.row_of(r, v_b)->>'achievable')::numeric <> 10
     or (r->'achievable'->>'portions')::numeric <> 11 or (r->'achievable'->>'net')::numeric <> 23
     or r->'first_to_run_out'->>'name' <> 'PRUEBA A8 a1' then
    raise exception 'FALLA 1b: acabado a1, B sigue con lo suyo (1 A y 10 B, 23,00): %', r;
  end if;
  raise notice 'OK 1b: acabado a1, B sigue: 1 A y 10 B (23,00)';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) Con ventas 3 : 1, la ventana de 8 y de 12 semanas
-- ---------------------------------------------------------------------
begin;
do $$
declare
  s jsonb := pg_temp.rack_and_burger();
  r jsonb;
  rack jsonb;
  burger jsonb;
begin
  perform pg_temp.sell((s->>'rack')::uuid, 2, null, false, 3);
  perform pg_temp.sell((s->>'rack')::uuid, 1, null, false, 10);
  perform pg_temp.sell((s->>'burger')::uuid, 1, null, false, 20);
  -- Fuera de 8 semanas y dentro de 12.
  perform pg_temp.sell((s->>'burger')::uuid, 1, null, false, 60);
  -- Un pedido cancelado y una cortesía no son ventas: no cuentan en la mezcla.
  perform pg_temp.sell((s->>'burger')::uuid, 5, null, false, 4, 'cancelada');
  perform pg_temp.sell((s->>'burger')::uuid, 5, null, false, 4, 'entregado', 'cortesia');
  r := pg_temp.call(8);
  rack := pg_temp.row_of(r, (s->>'rack')::uuid);
  burger := pg_temp.row_of(r, (s->>'burger')::uuid);
  if r->'sample'->>'fallback_equal_shares' <> 'false' or (r->'sample'->>'portions')::numeric <> 4
     or (r->'sample'->>'unavailable_portions')::numeric <> 0
     or (r->'sample'->>'to')::date <> (now() at time zone 'America/Guayaquil')::date - 1
     or (r->'sample'->>'from')::date <> (now() at time zone 'America/Guayaquil')::date - 56 then
    raise exception 'FALLA 2a: la muestra de 8 semanas tenía 4 porciones hasta ayer: %', r->'sample';
  end if;
  -- c(i1) = 0,75 × 2 + 0,25 × 4 = 2,5; c(i2) = 0,75: los dos alcanzan 4.
  if (rack->>'achievable')::numeric <> 3 or (burger->>'achievable')::numeric <> 1
     or (r->'achievable'->>'portions')::numeric <> 4 or (r->'achievable'->>'net')::numeric <> 20 then
    raise exception 'FALLA 2b: con la mezcla 3 : 1 eran 3 Rack y 1 Hamburguesa (20,00): % / % / %', rack, burger, r->'achievable';
  end if;
  -- Empatan i1 e i2 (4 y 4): va el primero por nombre. 4 porciones al ritmo de 4 en 56 días.
  if r->'first_to_run_out'->>'name' <> 'PRUEBA A8 i1' or (r->'first_to_run_out'->>'quantity')::numeric <> 10
     or (r->>'days_covered')::numeric <> 56 then
    raise exception 'FALLA 2c: empatan i1 e i2 (va i1) y dura 56 días: % / %', r->'first_to_run_out', r->'days_covered';
  end if;
  r := public.inventory_production_possible(12);
  rack := pg_temp.row_of(r, (s->>'rack')::uuid);
  burger := pg_temp.row_of(r, (s->>'burger')::uuid);
  -- 3 : 2 → c(i1) = 2,8 y c(i2) = 0,6: i1 alcanza 3,57; 2,14 Rack y 1,43
  -- Hamburguesas; al entero 2 y 1, y con lo que sobra (i1 = 2, i2 = 1) un
  -- Rack más (la Hamburguesa pide 4 de i1). 3,57 × 84 / 5 = 60 días.
  if (r->>'weeks')::int <> 12 or (r->'sample'->>'portions')::numeric <> 5
     or (rack->>'achievable')::numeric <> 3 or (burger->>'achievable')::numeric <> 1
     or (r->'achievable'->>'net')::numeric <> 20 or (r->>'days_covered')::numeric <> 60 then
    raise exception 'FALLA 2d: con 12 semanas entra la venta de hace 60 días: % / % / %', r - 'dishes', rack, burger;
  end if;
  raise notice 'OK 2: con 3 : 1, 3 Rack y 1 Hamburguesa (20,00), 56 días; con 12 semanas, 60 días';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) Variante con su receta, combo, archivado y oculto
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_j1 uuid; v_k1 uuid; v_k2 uuid; v_m1 uuid;
  v_var uuid; v_combo uuid; v_active uuid; v_archived uuid; v_hidden uuid;
  r jsonb; x jsonb;
begin
  perform pg_temp.only_test_menu();
  -- a) La «Doble» lleva 2 de j1 (la receta del plato, 1): vendida la Doble, 10 / 2 = 5 a 8,00.
  v_j1 := pg_temp.item('PRUEBA A8 j1', 10);
  v_var := pg_temp.dish('PRUEBA A8 Variante', null,
    '[{"key": "normal", "label": "Normal", "price": 5.00}, {"key": "doble", "label": "Doble", "price": 8.00}]');
  perform pg_temp.line(v_var, v_j1, 1);
  perform pg_temp.line(v_var, v_j1, 2, 'doble');
  perform pg_temp.sell(v_var, 2, 'doble');
  r := pg_temp.call();
  x := pg_temp.row_of(r, v_var);
  if (x->>'possible_alone')::numeric <> 10 or (x->>'achievable')::numeric <> 5
     or (x->>'net')::numeric <> 40 or (x->>'unit_price_net')::numeric <> 8 then
    raise exception 'FALLA 3a: la Doble vendida usa su receta (5 a 8,00; «si solo» con la del plato, 10): %', x;
  end if;
end $$;
rollback;

begin;
do $$
declare v_k1 uuid; v_k2 uuid; v_combo uuid; r jsonb; x jsonb;
begin
  perform pg_temp.only_test_menu();
  -- b) En combo lleva además 1 de k2 (hay 1) y cuesta 5,00 + 2,00.
  v_k1 := pg_temp.item('PRUEBA A8 k1', 10);
  v_k2 := pg_temp.item('PRUEBA A8 k2', 1);
  v_combo := pg_temp.dish('PRUEBA A8 Combo', 5.00, '[]'::jsonb, 2.00);
  perform pg_temp.line(v_combo, v_k1, 1);
  perform pg_temp.line(v_combo, v_k2, 1, null, true);
  perform pg_temp.sell(v_combo, 1, null, true);
  r := pg_temp.call();
  x := pg_temp.row_of(r, v_combo);
  if (x->>'possible_alone')::numeric <> 10 or (x->>'achievable')::numeric <> 1 or (x->>'net')::numeric <> 7
     or r->'first_to_run_out'->>'name' <> 'PRUEBA A8 k2' then
    raise exception 'FALLA 3b: el combo vendido lleva lo del combo y su precio (1 a 7,00; se acaba k2): % / %', x, r->'first_to_run_out';
  end if;
end $$;
rollback;

begin;
do $$
declare v_m1 uuid; v_active uuid; v_archived uuid; v_hidden uuid; r jsonb; x jsonb;
begin
  perform pg_temp.only_test_menu();
  -- c) Tres platos con el mismo insumo; uno se archiva y otro se oculta después de vender.
  v_m1 := pg_temp.item('PRUEBA A8 m1', 10);
  v_active := pg_temp.dish('PRUEBA A8 Activo', 5.00);
  v_archived := pg_temp.dish('PRUEBA A8 Archivado', 5.00);
  v_hidden := pg_temp.dish('PRUEBA A8 Oculto', 5.00);
  perform pg_temp.line(v_active, v_m1, 1);
  perform pg_temp.line(v_archived, v_m1, 1);
  perform pg_temp.line(v_hidden, v_m1, 1);
  perform pg_temp.sell(v_active, 1);
  perform pg_temp.sell(v_archived, 3);
  perform pg_temp.sell(v_hidden, 3);
  update public.menu_items set archived_at = now() where id = v_archived;
  update public.menu_items set is_active = false where id = v_hidden;
  r := pg_temp.call();
  x := pg_temp.row_of(r, v_active);
  if jsonb_array_length(r->'dishes') <> 1 or x is null or (r->'sample'->>'portions')::numeric <> 1
     or (x->>'achievable')::numeric <> 10 or (r->'achievable'->>'net')::numeric <> 50 then
    raise exception 'FALLA 3c: el archivado y el oculto no entran, ni sus ventas: %', r;
  end if;
  raise notice 'OK 3: la variante con su receta (5 a 8,00), el combo con lo suyo (1 a 7,00); sin archivados ni ocultos';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) El precio sin IVA, con la regla de la factura
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_g1 uuid; v_vat uuid; v_zero uuid; r jsonb; v_rate numeric; v_regime text;
begin
  perform pg_temp.only_test_menu();
  -- El local principal en régimen general y un 15 % vigente desde ayer (el más nuevo manda).
  update public.legal_entities set regime = 'general'
   where id = (select legal_entity_id from public.branches where id = public.default_branch_id());
  insert into public.tax_rate_periods (starts_on, rate, sri_code)
  values ((now() at time zone 'America/Guayaquil')::date - 1, 15, '4');
  v_g1 := pg_temp.item('PRUEBA A8 g1', 10);
  v_vat := pg_temp.dish('PRUEBA A8 Con IVA', 11.50, '[]'::jsonb, null, 'general');
  v_zero := pg_temp.dish('PRUEBA A8 Tarifa cero', 11.50, '[]'::jsonb, null, 'zero');
  perform pg_temp.line(v_vat, v_g1, 1);
  perform pg_temp.line(v_zero, v_g1, 1);
  select le.regime into v_regime from public.branches b join public.legal_entities le on le.id = b.legal_entity_id
   where b.id = public.default_branch_id();
  select rate into v_rate from public.sri_tax_rate('general', (now() at time zone 'America/Guayaquil')::date, v_regime, false);
  r := pg_temp.call();
  -- Sin ventas: partes iguales, 5 de cada uno (10 de g1).
  if v_rate <> 15
     or (pg_temp.row_of(r, v_vat)->>'unit_price_net')::numeric <> round(11.50 / (1 + v_rate / 100), 2)
     or (pg_temp.row_of(r, v_vat)->>'unit_price_net')::numeric <> 10
     or (pg_temp.row_of(r, v_vat)->>'net')::numeric <> 50
     or (pg_temp.row_of(r, v_zero)->>'unit_price_net')::numeric <> 11.50
     or (pg_temp.row_of(r, v_zero)->>'net')::numeric <> 57.50
     or (r->'achievable'->>'net')::numeric <> 107.50 then
    raise exception 'FALLA 4: 11,50 con el 15 %% es 10,00 sin IVA; con tarifa 0, 11,50 (tasa %): %', v_rate, r;
  end if;
  raise notice 'OK 4: 11,50 con IVA general del 15 %% → 10,00; con tarifa 0 %%, 11,50';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 5) Quién la ve, y las semanas
-- ---------------------------------------------------------------------
begin;
do $$
declare
  s jsonb := pg_temp.rack_and_burger();
  v_hidden uuid;
  v_owner jsonb; r jsonb; k text;
  v_denied boolean := false;
begin
  -- Un plato oculto con receta (el dueño lo veía en la cifra vieja y Contabilidad no).
  v_hidden := pg_temp.dish('PRUEBA A8 Oculto con receta', 9.00);
  perform pg_temp.line(v_hidden, (s->>'i1')::uuid, 1);
  update public.menu_items set is_active = false where id = v_hidden;
  perform pg_temp.sell((s->>'rack')::uuid, 3);
  perform pg_temp.sell((s->>'burger')::uuid, 1);
  v_owner := pg_temp.call();
  if v_owner->>'ok' <> 'true' or pg_temp.row_of(v_owner, v_hidden) is not null then
    raise exception 'FALLA 5a: el dueño ve la cifra, sin el plato oculto: %', v_owner;
  end if;
  foreach k in array array['inventory.view', 'inventory.manage', 'finance.view'] loop
    perform pg_temp.as_user(pg_temp.mk_staff(array[k]));
    r := public.inventory_production_possible(8);
    if r is distinct from v_owner then
      raise exception 'FALLA 5b: con % tenía que ver la misma cifra que el dueño: % / %', k, r - 'dishes', v_owner - 'dishes';
    end if;
  end loop;
  perform pg_temp.as_user(pg_temp.mk_staff(array['orders.view']));
  r := public.inventory_production_possible(8);
  if r->>'ok' <> 'false' or r->>'error' <> 'forbidden' then
    raise exception 'FALLA 5c: sin permiso de inventario ni de finanzas, forbidden: %', r;
  end if;
  perform pg_temp.as_user(pg_temp.mk_client());
  r := public.inventory_production_possible(8);
  if r->>'ok' <> 'false' or r->>'error' <> 'forbidden' then
    raise exception 'FALLA 5d: un cliente, forbidden: %', r;
  end if;
  -- Las semanas, de 1 a 12 (8 si no llega).
  perform pg_temp.as_user(pg_temp.mk_admin());
  if (public.inventory_production_possible(99)->>'weeks')::int <> 12
     or (public.inventory_production_possible(0)->>'weeks')::int <> 1
     or (public.inventory_production_possible(-5)->>'weeks')::int <> 1
     or (public.inventory_production_possible(null)->>'weeks')::int <> 8
     or (public.inventory_production_possible()->>'weeks')::int <> 8 then
    raise exception 'FALLA 5e: las semanas van de 1 a 12, y 8 por defecto';
  end if;
  -- Por la API: authenticated sí, anon y public no.
  if not has_function_privilege('authenticated', 'public.inventory_production_possible(integer)', 'execute')
     or has_function_privilege('anon', 'public.inventory_production_possible(integer)', 'execute')
     or exists (select 1 from pg_proc p, aclexplode(p.proacl) a
                 where p.oid = 'public.inventory_production_possible(integer)'::regprocedure
                   and a.grantee = 0 and a.privilege_type = 'EXECUTE')
     or has_function_privilege('authenticated', 'public.inventory_coverage_rows(integer)', 'execute')
     or has_function_privilege('anon', 'public.inventory_coverage_rows(integer)', 'execute') then
    raise exception 'FALLA 5f: los permisos de las funciones no son los esperados';
  end if;
  begin
    execute 'set local role anon';
    perform public.inventory_production_possible(8);
  exception when insufficient_privilege then
    v_denied := true;
  end;
  execute 'reset role';
  if not v_denied then
    raise exception 'FALLA 5g: anon no debería poder ejecutarla';
  end if;
  raise notice 'OK 5: el dueño, inventory.view, inventory.manage y finance.view ven lo mismo; los demás, forbidden; anon no la ejecuta';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 6) F-322: la compra sugerida con el mínimo efectivo, sin archivados
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_target uuid; v_manual uuid; v_old uuid; v_dish uuid; v_hidden uuid;
  r record;
begin
  -- Un insumo con 1 y sin mínimo manual, en la receta (0,16) de un plato con objetivo 20:
  -- mínimo efectivo 3,2 (Inventario lo marca «Bajo»); antes Compras sugería 0.
  v_target := pg_temp.item('PRUEBA A8 insumo objetivo', 1);
  -- Otro con mínimo manual 4, mayor que lo de la receta (0,16 × 20 = 3,2).
  v_manual := pg_temp.item('PRUEBA A8 insumo manual', 1, 4);
  -- Uno archivado en 0 con mínimo 5: antes salía con 5 sugeridos.
  v_old := pg_temp.item('PRUEBA A8 insumo viejo', 0, 5);
  update public.inventory_items set archived_at = now() where id = v_old;
  v_dish := pg_temp.dish('PRUEBA A8 Plato objetivo', 5.00,
    '[{"key": "doble", "label": "Doble", "price": 8.00}]'::jsonb, 1.00);
  update public.menu_items set target_batch = 20 where id = v_dish;
  perform pg_temp.line(v_dish, v_target, 0.16);
  perform pg_temp.line(v_dish, v_manual, 0.16);
  -- La receta de la variante y la del combo no cuentan para el mínimo (el objetivo es por plato).
  perform pg_temp.line(v_dish, v_target, 5, 'doble');
  perform pg_temp.line(v_dish, v_target, 7, null, true);
  -- Un plato oculto con objetivo 50 tampoco cuenta, ni sale entre los platos.
  v_hidden := pg_temp.dish('PRUEBA A8 Plato oculto', 5.00);
  update public.menu_items set target_batch = 50, is_active = false where id = v_hidden;
  perform pg_temp.line(v_hidden, v_target, 1);
  select * into r from public.inventory_coverage_rows(4) where inventory_item_id = v_target;
  if r.min_quantity <> 3.2 or r.suggested_qty <> 2.2 or r.dishes <> '["PRUEBA A8 Plato objetivo"]'::jsonb then
    raise exception 'FALLA 6a: el mínimo efectivo es 3,2 y se sugieren 2,2: %', row_to_json(r);
  end if;
  select * into r from public.inventory_coverage_rows(4) where inventory_item_id = v_manual;
  if r.min_quantity <> 4 or r.suggested_qty <> 3 then
    raise exception 'FALLA 6b: el manual (4) manda si es mayor: %', row_to_json(r);
  end if;
  if exists (select 1 from public.inventory_coverage_rows(4) where inventory_item_id = v_old)
     or exists (select 1 from public.inventory_coverage_rows(4) x, public.inventory_items i
                 where i.id = x.inventory_item_id and i.archived_at is not null) then
    raise exception 'FALLA 6c: un insumo archivado no se sugiere';
  end if;
  raise notice 'OK 6: Compras completa el mínimo efectivo (3,2 → 2,2; el manual 4 → 3) y no sugiere archivados';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 7) Invariante: cinco platos que comparten tres insumos
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_s1 uuid; v_s2 uuid; v_s3 uuid;
  v_dishes uuid[];
  v_portions jsonb;
  r jsonb;
  v_over int;
  v_max numeric;
begin
  perform pg_temp.only_test_menu();
  v_s1 := pg_temp.item('PRUEBA A8 s1', 7);
  v_s2 := pg_temp.item('PRUEBA A8 s2', 5);
  v_s3 := pg_temp.item('PRUEBA A8 s3', 2.5);
  v_dishes := array[pg_temp.dish('PRUEBA A8 P1', 3.00), pg_temp.dish('PRUEBA A8 P2', 4.00),
                    pg_temp.dish('PRUEBA A8 P3', 6.00), pg_temp.dish('PRUEBA A8 P4', 2.00),
                    pg_temp.dish('PRUEBA A8 P5', 5.00)];
  perform pg_temp.line(v_dishes[1], v_s1, 1);
  perform pg_temp.line(v_dishes[1], v_s2, 1);
  perform pg_temp.line(v_dishes[2], v_s1, 2);
  perform pg_temp.line(v_dishes[3], v_s2, 1);
  perform pg_temp.line(v_dishes[3], v_s3, 0.5);
  perform pg_temp.line(v_dishes[4], v_s3, 1);
  perform pg_temp.line(v_dishes[5], v_s1, 1);
  perform pg_temp.line(v_dishes[5], v_s3, 0.5);
  perform pg_temp.sell(v_dishes[1], 5, null, false, 4);
  perform pg_temp.sell(v_dishes[2], 2, null, false, 5);
  perform pg_temp.sell(v_dishes[3], 3, null, false, 6);
  perform pg_temp.sell(v_dishes[4], 1, null, false, 7);
  perform pg_temp.sell(v_dishes[5], 4, null, false, 8);
  r := pg_temp.call();
  -- Lo que pide lo alcanzable de cada insumo nunca pasa de su stock.
  select count(*) into v_over
    from (select rc.inventory_item_id, sum((e->>'achievable')::numeric * rc.quantity_needed) as used
            from jsonb_array_elements(r->'dishes') e
            join public.recipes rc on rc.menu_item_id = (e->>'id')::uuid
           group by 1) u
    join public.inventory_items i on i.id = u.inventory_item_id
   where u.used > i.quantity;
  select sum((e->>'possible_alone')::numeric * (e->>'unit_price_net')::numeric) into v_max
    from jsonb_array_elements(r->'dishes') e;
  if v_over > 0 or jsonb_array_length(r->'dishes') <> 5
     or exists (select 1 from jsonb_array_elements(r->'dishes') e
                 where (e->>'achievable')::numeric > (e->>'possible_alone')::numeric)
     or (r->'achievable'->>'net')::numeric > v_max
     or (r->'achievable'->>'portions')::numeric
        <> (select sum((e->>'achievable')::numeric) from jsonb_array_elements(r->'dishes') e) then
    raise exception 'FALLA 7a: lo alcanzable pasa del stock, de «si solo» o de la suma de máximos: %', r;
  end if;
  -- «Si solo» es lo que marca «Agotado» al elegir (la misma regla, sin cambios de ingredientes).
  v_portions := public.menu_portions_available()->'portions';
  if exists (select 1 from jsonb_array_elements(r->'dishes') e
              where (e->>'possible_alone')::numeric
                    is distinct from (v_portions->(e->>'id')->>'base')::numeric) then
    raise exception 'FALLA 7b: «si solo» no es lo de menu_portions_available: % / %', r->'dishes', v_portions;
  end if;
  raise notice 'OK 7: % porciones (%) sin pasar del stock ni de «si solo»; la suma de máximos daba %',
    r->'achievable'->>'portions', r->'achievable'->>'net', v_max;
end $$;
rollback;
