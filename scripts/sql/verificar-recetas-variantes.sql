-- =====================================================================
-- F-133 · Cada variante con su receta y la receta del combo (migración
-- 20261027240000, docs/02 y docs/04) · pruebas como postgres (CI). Cada
-- bloque va en una transacción que se deshace: el plato, los insumos, la
-- cuenta y los pedidos de prueba también.
--
-- Un plato «PRUEBA» con Normal, Doble y Triple y combo de 2,00:
--   · la receta del plato: 1 de carne y 1 de pan;
--   · la de «Doble»: 2 de carne y 1 de pan («Triple» no tiene: usa la del plato);
--   · lo que agrega el combo: 1 de papas y 1 de gaseosa.
-- 1) set_recipe guarda las tres y rechaza una variante ajena, un combo con
--    variante, un ingrediente repetido en la misma receta y el combo de un
--    plato sin combo.
-- 2) create_order descuenta por línea: Doble (2 carne, 1 pan), Triple en
--    combo (1 carne, 1 pan, 1 papas, 1 gaseosa) y 2 Normal (2 carne, 2 pan);
--    guarda la clave de la variante, y order_line_stock_needs lee lo mismo,
--    también una línea vieja que solo tiene la etiqueta.
-- 3) Finanzas → Platos: el costo por unidad es el promedio de sus variantes
--    y el costo de lo vendido suma cada línea con su receta y su combo.
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal1')::text, true);
$$;
create or replace function pg_temp.mk_owner() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'f133-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- El plato y sus cuatro insumos: {dish, carne, pan, papas, gaseosa}.
create or replace function pg_temp.setup() returns jsonb language plpgsql as $$
declare v_dish uuid; v jsonb := '{}'::jsonb; k text; v_id uuid;
begin
  insert into public.menu_items (name, category, price, is_active, variants, combo_extra_price, combo_description)
  values ('PRUEBA hamburguesa F-133', (select category from public.menu_items where is_active order by id limit 1),
          6.00, true,
          '[{"key": "normal", "label": "Normal", "price": 6},
            {"key": "doble", "label": "Doble", "price": 8},
            {"key": "triple", "label": "Triple", "price": 10}]'::jsonb, 2.00, 'con papas y gaseosa')
  returning id into v_dish;
  v := jsonb_build_object('dish', v_dish);
  foreach k in array array['carne', 'pan', 'papas', 'gaseosa'] loop
    insert into public.inventory_items (name, unit, quantity, avg_cost)
    values ('PRUEBA ' || k || ' F-133', 'u', 100,
            case k when 'carne' then 2 when 'pan' then 0.5 when 'papas' then 0.4 else 0.6 end)
    returning id into v_id;
    v := v || jsonb_build_object(k, v_id);
  end loop;
  return v;
end $$;
create or replace function pg_temp.row_(p_item text, p_qty numeric, p_variant text default null, p_combo boolean default false)
returns jsonb language sql as $$
  select jsonb_build_object('inventory_item_id', p_item, 'quantity_needed', p_qty, 'variant_key', p_variant, 'combo', p_combo);
$$;
create or replace function pg_temp.save(s jsonb) returns jsonb language sql as $$
  select public.set_recipe((s->>'dish')::uuid, 0, jsonb_build_array(
    pg_temp.row_(s->>'carne', 1), pg_temp.row_(s->>'pan', 1),
    pg_temp.row_(s->>'carne', 2, 'doble'), pg_temp.row_(s->>'pan', 1, 'doble'),
    pg_temp.row_(s->>'papas', 1, null, true), pg_temp.row_(s->>'gaseosa', 1, null, true)));
$$;
create or replace function pg_temp.stock(p_item text) returns numeric language sql as $$
  select quantity from public.inventory_items where id = p_item::uuid;
$$;

-- 1) Guardar las recetas ---------------------------------------------------------
begin;
do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  s       jsonb := pg_temp.setup();
  v_r     jsonb;
begin
  perform pg_temp.as_user(v_owner);
  v_r := pg_temp.save(s);
  if v_r->>'ok' is distinct from 'true' or (v_r->>'rows')::int <> 6 then
    raise exception 'FALLA §1: set_recipe no guardó las 6 filas: %', v_r;
  end if;
  if (select count(*) from public.recipes where menu_item_id = (s->>'dish')::uuid and variant_key = 'doble') <> 2
     or (select count(*) from public.recipes where menu_item_id = (s->>'dish')::uuid and is_combo) <> 2 then
    raise exception 'FALLA §1: la receta de «Doble» o la del combo no quedaron con su marca';
  end if;
  v_r := public.set_recipe((s->>'dish')::uuid, 0, jsonb_build_array(pg_temp.row_(s->>'carne', 1, 'cuadruple')));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §1: una variante ajena debe ser invalid_input: %', v_r;
  end if;
  v_r := public.set_recipe((s->>'dish')::uuid, 0, jsonb_build_array(pg_temp.row_(s->>'papas', 1, 'doble', true)));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §1: un combo con variante debe ser invalid_input: %', v_r;
  end if;
  v_r := public.set_recipe((s->>'dish')::uuid, 0, jsonb_build_array(
           pg_temp.row_(s->>'carne', 1, 'doble'), pg_temp.row_(s->>'carne', 2, 'doble')));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §1: un ingrediente repetido en la misma receta debe ser invalid_input: %', v_r;
  end if;
  -- El mismo insumo en la receta y en el combo sí vale (son recetas distintas).
  v_r := public.set_recipe((s->>'dish')::uuid, 0, jsonb_build_array(
           pg_temp.row_(s->>'carne', 1), pg_temp.row_(s->>'carne', 1, null, true)));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA §1: el mismo insumo en la receta y en el combo debe valer: %', v_r;
  end if;
  update public.menu_items set combo_extra_price = null where id = (s->>'dish')::uuid;
  v_r := public.set_recipe((s->>'dish')::uuid, 0, jsonb_build_array(pg_temp.row_(s->>'papas', 1, null, true)));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §1: el combo de un plato sin combo debe ser invalid_input: %', v_r;
  end if;
  raise notice 'OK §1: set_recipe guarda la receta del plato, la de cada variante y la del combo, y rechaza lo que no corresponde';
end $$;
rollback;

-- 2) Lo que descuenta cada línea ------------------------------------------------------
begin;
do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  s       jsonb := pg_temp.setup();
  v_r     jsonb;
  v_order uuid;
  v_line  uuid;
  v_need  jsonb;
begin
  perform pg_temp.as_user(v_owner);
  perform pg_temp.save(s);
  v_r := public.create_order(
    jsonb_build_object('customer_name', 'PRUEBA F-133', 'order_type', 'para_llevar', 'payment_method', 'efectivo'),
    jsonb_build_array(
      jsonb_build_object('menu_item_id', s->>'dish', 'quantity', 1, 'variant_key', 'doble'),
      jsonb_build_object('menu_item_id', s->>'dish', 'quantity', 1, 'variant_key', 'triple', 'combo', true),
      jsonb_build_object('menu_item_id', s->>'dish', 'quantity', 2, 'variant_label', 'Normal')));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA §2: create_order no creó el pedido: %', v_r;
  end if;
  v_order := (v_r->>'order_id')::uuid;
  if pg_temp.stock(s->>'carne') <> 95 or pg_temp.stock(s->>'pan') <> 96
     or pg_temp.stock(s->>'papas') <> 99 or pg_temp.stock(s->>'gaseosa') <> 99 then
    raise exception 'FALLA §2: el stock debe quedar en carne 95, pan 96, papas 99 y gaseosa 99 y quedó en %, %, %, %',
      pg_temp.stock(s->>'carne'), pg_temp.stock(s->>'pan'), pg_temp.stock(s->>'papas'), pg_temp.stock(s->>'gaseosa');
  end if;
  if (select array_agg(variant_key order by variant_key) from public.order_items where order_id = v_order)
     is distinct from array['doble', 'normal', 'triple'] then
    raise exception 'FALLA §2: las líneas no guardaron la clave de su variante';
  end if;
  -- order_line_stock_needs lee la misma regla (corregir, quitar, la reserva al empezar).
  select id into v_line from public.order_items where order_id = v_order and variant_key = 'triple';
  select jsonb_object_agg(n.inventory_item_id, n.needed) into v_need from public.order_line_stock_needs(v_line, 1) n;
  if v_need is distinct from jsonb_build_object(s->>'carne', 1, s->>'pan', 1, s->>'papas', 1, s->>'gaseosa', 1) then
    raise exception 'FALLA §2: la línea Triple en combo necesita 1 de cada uno: %', v_need;
  end if;
  -- Una línea de antes de create_order v22 (sin la clave) se resuelve por su etiqueta.
  select id into v_line from public.order_items where order_id = v_order and variant_key = 'doble';
  update public.order_items set variant_key = null where id = v_line;
  select jsonb_object_agg(n.inventory_item_id, n.needed) into v_need from public.order_line_stock_needs(v_line, 1) n;
  if v_need is distinct from jsonb_build_object(s->>'carne', 2, s->>'pan', 1) then
    raise exception 'FALLA §2: una línea Doble sin la clave se lee por su etiqueta: %', v_need;
  end if;
  raise notice 'OK §2: cada línea descuenta la receta de su variante (o la del plato) y la del combo; las líneas viejas, por su etiqueta';
end $$;
rollback;

-- 3) Finanzas → Platos ------------------------------------------------------------------
begin;
do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  s       jsonb := pg_temp.setup();
  v_r     jsonb;
  d       jsonb;
begin
  perform pg_temp.as_user(v_owner);
  perform pg_temp.save(s);
  v_r := public.create_order(
    jsonb_build_object('customer_name', 'PRUEBA F-133', 'order_type', 'para_llevar', 'payment_method', 'efectivo'),
    jsonb_build_array(
      jsonb_build_object('menu_item_id', s->>'dish', 'quantity', 1, 'variant_key', 'doble'),
      jsonb_build_object('menu_item_id', s->>'dish', 'quantity', 1, 'variant_key', 'triple', 'combo', true)));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA §3: create_order no creó el pedido: %', v_r;
  end if;
  v_r := public.finance_dish_margin(current_date - 1, current_date + 1);
  select x into d from jsonb_array_elements(v_r->'data') x where x->>'id' = s->>'dish';
  -- La unidad: Normal 2,50 (plato), Doble 4,50 (la suya) y Triple 2,50 (la del plato): 3,1667.
  -- Lo vendido: Doble 4,50 + Triple 2,50 + combo 1,00 = 8,00.
  -- D119 (docs/09): la contribución sale de lo vendido sin IVA (D72); antes,
  -- del ingreso con IVA. Sin revenue_ex_vat (la versión de antes), la prueba
  -- falla: «is distinct from» no deja pasar un null.
  if d is null or (d->>'revenue_ex_vat') is null
     or (d->>'recipe_cost')::numeric is distinct from 3.1667 or (d->>'cogs')::numeric is distinct from 8.00
     or (d->>'contribution')::numeric is distinct from round((d->>'revenue_ex_vat')::numeric - 8.00, 2) then
    raise exception 'FALLA §3: el costo por unidad debe ser 3,1667, el de lo vendido 8,00 y la contribución lo vendido sin IVA − 8,00: %', d;
  end if;
  raise notice 'OK §3: Finanzas → Platos cuesta cada línea con su variante y su combo, y la unidad con el promedio de sus variantes';
end $$;
rollback;
