-- =====================================================================
-- Platos agotados al elegir (28-oct) · menu_portions_available()
-- (migración 20261028020000, docs/02 y docs/03) · pruebas como postgres
-- (CI). Cada bloque va en una transacción que se deshace: los platos, los
-- insumos, las cuentas y los pedidos de prueba también.
--
-- Un plato «PRUEBA» con Normal, Doble y Triple y combo de 2,00, y
-- inventario de 7 de carne, 6 de pan y 4 de papas:
--   · la receta del plato: 1 de carne y 1 de pan;
--   · la de «Doble»: 3 de carne y 1 de pan (Normal y Triple usan la del plato);
--   · lo que agrega el combo: 1 de papas y 1 de pan (el pan sale dos veces: se suma).
-- Lo que alcanza: sin variante 6 (pan) y en combo 3 (pan, 2 por porción);
-- Doble 2 (carne) y en combo 2.
-- 1) Permisos: anon no la ejecuta (ni public), authenticated sí; un cliente
--    y un personal sin orders.create reciben forbidden; el dueño y el
--    personal con orders.create la leen.
-- 2) Las porciones son las de create_order: base, variante y combo; una más
--    de lo que dice es out_of_stock y justo lo que dice se crea (y después
--    queda en 0).
-- 3) null sin receta: el plato que solo tiene receta de combo dice base
--    null; el plato sin receta no sale; el archivado y el inactivo tampoco.
-- 4) Lo que la caja puede quitar («sin …») no agota: sin el pan que se
--    quita, el plato sale con porciones y create_order acepta «sin pan».
--    Con la personalización encendida (la suite la enciende: una base nueva
--    la trae apagada; F-252).
-- 5) Con la personalización apagada, lo que se puede quitar sí agota
--    (F-252, migración 20261029100000): create_order rechaza «sin pan»
--    (invalid_modifier) y «con pan» es out_of_stock, así que el plato sale
--    en 0 en todas sus opciones.
-- 6) La web (F-244 web, migración 20261029340000): menu_sold_out() da solo
--    los ids de los platos que no dan ni una porción en ninguna opción sin
--    combo (con variantes, solo las variantes; null no agota), con la regla
--    de menu_portions_compute() (la misma de §1-§5, que desde la v3 lee
--    menu_portions_available) y lo mismo que el panel marcaría; anon la
--    ejecuta y la interna no la ejecuta nadie por la API; el tope por IP
--    vale para el público.
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal1')::text, true);
$$;
create or replace function pg_temp.mk_user() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'agotados-' || v_id || '@ci.test');
  return v_id;
end $$;
create or replace function pg_temp.mk_owner() returns uuid language plpgsql as $$
declare v_id uuid := pg_temp.mk_user();
begin
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
create or replace function pg_temp.mk_staff(p_keys text[]) returns uuid language plpgsql as $$
declare v_id uuid := pg_temp.mk_user(); v_role uuid; k text;
begin
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA personal agotados', 'agotados-' || v_id || '@ci.test', 'active', false);
  insert into public.roles (name) values ('PRUEBA rol agotados ' || v_id) returning id into v_role;
  foreach k in array p_keys loop
    insert into public.role_permissions (role_id, permission_key) values (v_role, k);
  end loop;
  insert into public.staff_roles (user_id, role_id, branch_id)
  values (v_id, v_role, (select id from public.branches where is_default));
  return v_id;
end $$;
-- El plato, su receta y sus tres insumos: {dish, carne, pan, papas}.
create or replace function pg_temp.setup() returns jsonb language plpgsql as $$
declare v_dish uuid; v jsonb; k text; v_id uuid;
begin
  insert into public.menu_items (name, category, price, is_active, variants, combo_extra_price, combo_description)
  values ('PRUEBA T-bone agotados', (select category from public.menu_items where is_active order by id limit 1),
          6.00, true,
          '[{"key": "normal", "label": "Normal", "price": 6},
            {"key": "doble", "label": "Doble", "price": 8},
            {"key": "triple", "label": "Triple", "price": 10}]'::jsonb, 2.00, 'con papas')
  returning id into v_dish;
  v := jsonb_build_object('dish', v_dish);
  foreach k in array array['carne', 'pan', 'papas'] loop
    insert into public.inventory_items (name, unit, quantity, avg_cost)
    values ('PRUEBA ' || k || ' agotados', 'u', case k when 'carne' then 7 when 'pan' then 6 else 4 end, 1)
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
    pg_temp.row_(s->>'carne', 3, 'doble'), pg_temp.row_(s->>'pan', 1, 'doble'),
    pg_temp.row_(s->>'papas', 1, null, true), pg_temp.row_(s->>'pan', 1, null, true)));
$$;
-- Lo que dice la función de un plato (como el dueño que la llama).
create or replace function pg_temp.portions_of(p_dish text) returns jsonb language sql as $$
  select public.menu_portions_available()->'portions'->p_dish;
$$;
create or replace function pg_temp.order_(p_dish text, p_qty int, p_variant text default null, p_combo boolean default false)
returns jsonb language sql as $$
  select public.create_order(
    jsonb_build_object('customer_name', 'PRUEBA agotados', 'order_type', 'para_llevar', 'payment_method', 'efectivo'),
    jsonb_build_array(jsonb_build_object('menu_item_id', p_dish, 'quantity', p_qty,
                                         'variant_key', p_variant, 'combo', p_combo)));
$$;

-- §6 (F-244 web): lo que da la web al público (sin sesión).
create or replace function pg_temp.web_sold_out() returns jsonb language plpgsql as $$
declare v_r jsonb;
begin
  perform set_config('request.jwt.claims', '', true);
  v_r := public.menu_sold_out();
  if v_r->>'ok' is distinct from 'true' or jsonb_typeof(v_r->'sold_out') <> 'array' then
    raise exception 'FALLA §6: menu_sold_out debe responder {ok, sold_out: [...]}: %', v_r;
  end if;
  return v_r->'sold_out';
end $$;
-- Lo que el panel marca «Agotado» con las porciones (como dishSoldOut, sin
-- nada en la orden): con variantes, todas en 0; sin variantes, la del plato.
create or replace function pg_temp.panel_sold_out(p_owner uuid) returns jsonb language plpgsql as $$
declare v_p jsonb;
begin
  perform pg_temp.as_user(p_owner);
  v_p := public.menu_portions_available()->'portions';
  return coalesce((
    select jsonb_agg(x.id order by x.id)
      from (select e.key::uuid as id
              from jsonb_each(v_p) e
             where case when e.value ? 'variants'
                        then not exists (select 1 from jsonb_each(e.value->'variants') v
                                          where coalesce((v.value->>'base')::bigint, 1) <> 0)
                        else coalesce((e.value->>'base')::bigint, 1) = 0 end) x), '[]'::jsonb);
end $$;

-- 1) Permisos ----------------------------------------------------------------------
begin;
do $$
declare
  v_client uuid := pg_temp.mk_user();
  v_waiter uuid := pg_temp.mk_staff(array['orders.view']);
  v_cash   uuid := pg_temp.mk_staff(array['orders.create']);
  v_owner  uuid := pg_temp.mk_owner();
  v_r      jsonb;
begin
  if has_function_privilege('anon', 'public.menu_portions_available()', 'execute') then
    raise exception 'FALLA §1: anon no debe ejecutar menu_portions_available';
  end if;
  if exists (select 1 from pg_proc p cross join lateral aclexplode(p.proacl) a
              where p.oid = 'public.menu_portions_available()'::regprocedure
                and a.grantee = 0 and a.privilege_type = 'EXECUTE') then
    raise exception 'FALLA §1: public no debe tener EXECUTE sobre menu_portions_available';
  end if;
  if not has_function_privilege('authenticated', 'public.menu_portions_available()', 'execute') then
    raise exception 'FALLA §1: authenticated debe poder ejecutarla (el control va adentro)';
  end if;
  if (select prosecdef from pg_proc where oid = 'public.menu_portions_available()'::regprocedure) is not true
     or not exists (select 1 from pg_proc
                     where oid = 'public.menu_portions_available()'::regprocedure
                       and 'search_path=public' = any(proconfig)) then
    raise exception 'FALLA §1: debe ser SECURITY DEFINER con search_path = public';
  end if;

  perform pg_temp.as_user(v_client);
  v_r := public.menu_portions_available();
  if v_r->>'ok' is distinct from 'false' or v_r->>'error' is distinct from 'forbidden' or v_r ? 'portions' then
    raise exception 'FALLA §1: un cliente debe recibir forbidden y nada más: %', v_r;
  end if;
  perform pg_temp.as_user(v_waiter);
  v_r := public.menu_portions_available();
  if v_r->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA §1: el personal sin orders.create debe recibir forbidden: %', v_r;
  end if;
  perform pg_temp.as_user(v_cash);
  v_r := public.menu_portions_available();
  if v_r->>'ok' is distinct from 'true' or jsonb_typeof(v_r->'portions') <> 'object' then
    raise exception 'FALLA §1: el personal con orders.create debe leerla: %', v_r;
  end if;
  perform pg_temp.as_user(v_owner);
  v_r := public.menu_portions_available();
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA §1: el dueño debe leerla: %', v_r;
  end if;
  raise notice 'OK §1: anon y public sin EXECUTE; el cliente y el personal sin orders.create, forbidden; el dueño y quien registra pedidos la leen';
end $$;
rollback;

-- 2) Las mismas porciones que create_order ----------------------------------------------
begin;
do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  s       jsonb := pg_temp.setup();
  p       jsonb;
  v_r     jsonb;
begin
  perform pg_temp.as_user(v_owner);
  v_r := pg_temp.save(s);
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA §2: set_recipe no guardó la receta: %', v_r;
  end if;
  p := pg_temp.portions_of(s->>'dish');
  if p is distinct from jsonb_build_object(
       'base', 6, 'combo', 3,
       'variants', jsonb_build_object(
         'normal', jsonb_build_object('base', 6, 'combo', 3),
         'doble',  jsonb_build_object('base', 2, 'combo', 2),
         'triple', jsonb_build_object('base', 6, 'combo', 3))) then
    raise exception 'FALLA §2: las porciones deben ser base 6, combo 3, Doble 2/2 y Normal y Triple 6/3: %', p;
  end if;

  -- Una más de lo que dice no alcanza (create_order no escribe nada) …
  v_r := pg_temp.order_(s->>'dish', 3, 'doble');
  if v_r->>'error' is distinct from 'out_of_stock' then
    raise exception 'FALLA §2: 3 Doble deben ser out_of_stock: %', v_r;
  end if;
  v_r := pg_temp.order_(s->>'dish', 4, 'normal', true);
  if v_r->>'error' is distinct from 'out_of_stock' then
    raise exception 'FALLA §2: 4 Normal en combo deben ser out_of_stock: %', v_r;
  end if;
  v_r := pg_temp.order_(s->>'dish', 7, null);
  if v_r->>'error' is distinct from 'out_of_stock' then
    raise exception 'FALLA §2: 7 sin variante deben ser out_of_stock: %', v_r;
  end if;
  -- … y justo lo que dice sí: 2 Doble se crean y la Doble queda en 0.
  v_r := pg_temp.order_(s->>'dish', 2, 'doble');
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA §2: 2 Doble deben alcanzar: %', v_r;
  end if;
  p := pg_temp.portions_of(s->>'dish');
  -- Quedan carne 1 y pan 4: sin variante 1; en combo 1 (pan 4/2 = 2, papas 4, carne 1).
  if (p #>> '{variants,doble,base}')::int <> 0 or (p->>'base')::int <> 1 or (p->>'combo')::int <> 1 then
    raise exception 'FALLA §2: después de 2 Doble deben quedar Doble 0 y sin variante 1 (combo 1): %', p;
  end if;
  v_r := pg_temp.order_(s->>'dish', 1, 'normal', true);
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA §2: 1 Normal en combo debe alcanzar: %', v_r;
  end if;
  p := pg_temp.portions_of(s->>'dish');
  if (p->>'base')::int <> 0 or (p->>'combo')::int <> 0 then
    raise exception 'FALLA §2: sin carne el plato queda en 0 con y sin combo: %', p;
  end if;
  raise notice 'OK §2: las porciones de la base, cada variante y el combo son las de create_order (una más es out_of_stock; justo esas se crean)';
end $$;
rollback;

-- 3) Sin receta, archivado e inactivo ------------------------------------------------------
begin;
do $$
declare
  v_owner  uuid := pg_temp.mk_owner();
  s        jsonb := pg_temp.setup();
  v_combo  uuid;
  v_plain  uuid;
  v_r      jsonb;
  p        jsonb;
begin
  perform pg_temp.as_user(v_owner);
  perform pg_temp.save(s);
  -- Un plato con solo la receta del combo (1 papa) y otro sin receta.
  insert into public.menu_items (name, category, price, is_active, combo_extra_price, combo_description)
  values ('PRUEBA solo combo agotados', (select category from public.menu_items where id = (s->>'dish')::uuid),
          5.00, true, 1.50, 'con papas')
  returning id into v_combo;
  v_r := public.set_recipe(v_combo, 0, jsonb_build_array(pg_temp.row_(s->>'papas', 1, null, true)));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA §3: set_recipe no guardó el combo: %', v_r;
  end if;
  insert into public.menu_items (name, category, price, is_active)
  values ('PRUEBA sin receta agotados', (select category from public.menu_items where id = (s->>'dish')::uuid),
          4.00, true)
  returning id into v_plain;

  p := pg_temp.portions_of(v_combo::text);
  if p is distinct from jsonb_build_object('base', null, 'combo', 4) then
    raise exception 'FALLA §3: sin receta propia la base es null (sin límite) y el combo 4: %', p;
  end if;
  if public.menu_portions_available()->'portions' ? v_plain::text then
    raise exception 'FALLA §3: un plato sin receta no debe salir (no tiene límite)';
  end if;

  update public.menu_items set is_active = false where id = v_combo;
  if public.menu_portions_available()->'portions' ? v_combo::text then
    raise exception 'FALLA §3: un plato inactivo no debe salir';
  end if;
  update public.menu_items set archived_at = now(), is_active = false where id = (s->>'dish')::uuid;
  if public.menu_portions_available()->'portions' ? (s->>'dish') then
    raise exception 'FALLA §3: un plato archivado no debe salir';
  end if;
  raise notice 'OK §3: null sin receta propia; sin receta, archivado o inactivo, el plato no sale';
end $$;
rollback;

-- 4) Lo que se puede quitar no agota el plato ---------------------------------------
-- Sin pan, pero el pan es un ingrediente que la caja puede quitar («sin pan»):
-- el plato y sus variantes no salen agotados (create_order acepta «sin pan»);
-- el combo sí, porque agrega otro pan que no se quita.
begin;
do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  s       jsonb := pg_temp.setup();
  v_comp  uuid;
  p       jsonb;
  v_r     jsonb;
begin
  perform pg_temp.as_user(v_owner);
  -- «sin …» solo existe con la personalización encendida (F-252).
  update public.module_switches set enabled = true where key = 'module_personalizacion';
  v_r := pg_temp.save(s);
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA §4: set_recipe no guardó la receta: %', v_r;
  end if;
  insert into public.menu_item_components (menu_item_id, name, default_included, removable, addable,
                                           inventory_item_id, quantity_needed, is_active)
  values ((s->>'dish')::uuid, 'PRUEBA pan agotados', true, true, false, (s->>'pan')::uuid, 1, true)
  returning id into v_comp;
  -- El stock solo cambia por movimientos (inventory_quantity_guard): la
  -- prueba abre esa llave para dejar el pan en cero.
  perform set_config('ojo.stock_move', 'on', true);
  update public.inventory_items set quantity = 0 where id = (s->>'pan')::uuid;
  perform set_config('ojo.stock_move', 'off', true);

  p := pg_temp.portions_of(s->>'dish');
  if p is distinct from jsonb_build_object(
       'base', 7, 'combo', 0,
       'variants', jsonb_build_object(
         'normal', jsonb_build_object('base', 7, 'combo', 0),
         'doble',  jsonb_build_object('base', 2, 'combo', 0),
         'triple', jsonb_build_object('base', 7, 'combo', 0))) then
    raise exception 'FALLA §4: sin pan que se puede quitar deben quedar base 7, Doble 2 y combo 0: %', p;
  end if;

  -- create_order: con pan no alcanza; «sin pan» sí.
  v_r := pg_temp.order_(s->>'dish', 1, null);
  if v_r->>'error' is distinct from 'out_of_stock' then
    raise exception 'FALLA §4: 1 con pan debe ser out_of_stock: %', v_r;
  end if;
  v_r := public.create_order(
    jsonb_build_object('customer_name', 'PRUEBA agotados', 'order_type', 'para_llevar', 'payment_method', 'efectivo'),
    jsonb_build_array(jsonb_build_object('menu_item_id', s->>'dish', 'quantity', 1,
      'modifiers', jsonb_build_array(jsonb_build_object('component_id', v_comp, 'action', 'remove')))));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA §4: 1 «sin pan» debe alcanzar: %', v_r;
  end if;
  raise notice 'OK §4: un insumo que la caja puede quitar no agota el plato (create_order acepta «sin …»)';
end $$;
rollback;

-- 5) Con la personalización apagada, lo que se puede quitar sí agota (F-252) ---------
-- create_order rechaza todo cambio de ingredientes sin el módulo
-- (invalid_modifier): el pan que se podría quitar vuelve a contar y el plato
-- sale en 0 en todas sus opciones, como lo que create_order acepta.
begin;
do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  s       jsonb := pg_temp.setup();
  v_comp  uuid;
  p       jsonb;
  v_r     jsonb;
begin
  perform pg_temp.as_user(v_owner);
  update public.module_switches set enabled = false where key = 'module_personalizacion';
  v_r := pg_temp.save(s);
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA §5: set_recipe no guardó la receta: %', v_r;
  end if;
  insert into public.menu_item_components (menu_item_id, name, default_included, removable, addable,
                                           inventory_item_id, quantity_needed, is_active)
  values ((s->>'dish')::uuid, 'PRUEBA pan agotados', true, true, false, (s->>'pan')::uuid, 1, true)
  returning id into v_comp;
  perform set_config('ojo.stock_move', 'on', true);
  update public.inventory_items set quantity = 0 where id = (s->>'pan')::uuid;
  perform set_config('ojo.stock_move', 'off', true);

  p := pg_temp.portions_of(s->>'dish');
  if p is distinct from jsonb_build_object(
       'base', 0, 'combo', 0,
       'variants', jsonb_build_object(
         'normal', jsonb_build_object('base', 0, 'combo', 0),
         'doble',  jsonb_build_object('base', 0, 'combo', 0),
         'triple', jsonb_build_object('base', 0, 'combo', 0))) then
    raise exception 'FALLA §5: con la personalización apagada, sin pan todo debe quedar en 0: %', p;
  end if;

  v_r := pg_temp.order_(s->>'dish', 1, null);
  if v_r->>'error' is distinct from 'out_of_stock' then
    raise exception 'FALLA §5: 1 con pan debe ser out_of_stock: %', v_r;
  end if;
  v_r := public.create_order(
    jsonb_build_object('customer_name', 'PRUEBA agotados', 'order_type', 'para_llevar', 'payment_method', 'efectivo'),
    jsonb_build_array(jsonb_build_object('menu_item_id', s->>'dish', 'quantity', 1,
      'modifiers', jsonb_build_array(jsonb_build_object('component_id', v_comp, 'action', 'remove')))));
  if v_r->>'error' is distinct from 'invalid_modifier' then
    raise exception 'FALLA §5: «sin pan» con el módulo apagado debe ser invalid_modifier: %', v_r;
  end if;
  raise notice 'OK §5: con la personalización apagada, lo que se puede quitar sí agota (lo mismo que acepta create_order)';
end $$;
rollback;

-- 6) La web: sí o no por plato (F-244 web, migración 20261029340000) --------
-- menu_sold_out() lee menu_portions_compute(), la regla de §1-§5: un plato
-- sale solo si ninguna de sus opciones sin combo da una porción (dishSoldOut
-- de lib/menu-portions-pure.ts), sin cantidades. Cada caso compara la web
-- con lo que el panel marcaría con menu_portions_available().
begin;
do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  s       jsonb := pg_temp.setup();
  v_out   jsonb;
  v_r     jsonb;
  v_state text;
begin
  -- a) Permisos: la web la lee y la regla interna no se llama por la API.
  if not has_function_privilege('anon', 'public.menu_sold_out()', 'execute')
     or not has_function_privilege('authenticated', 'public.menu_sold_out()', 'execute') then
    raise exception 'FALLA §6a: anon y authenticated deben ejecutar menu_sold_out';
  end if;
  if has_function_privilege('anon', 'public.menu_portions_compute()', 'execute')
     or has_function_privilege('authenticated', 'public.menu_portions_compute()', 'execute')
     or exists (select 1 from pg_proc p cross join lateral aclexplode(p.proacl) a
                 where p.oid in ('public.menu_portions_compute()'::regprocedure,
                                 'public.menu_sold_out()'::regprocedure)
                   and a.grantee = 0 and a.privilege_type = 'EXECUTE') then
    raise exception 'FALLA §6a: menu_portions_compute es interna y public no ejecuta ninguna de las dos';
  end if;
  if exists (select 1 from pg_proc
              where oid in ('public.menu_portions_compute()'::regprocedure,
                            'public.menu_sold_out()'::regprocedure)
                and (prosecdef is not true or not ('search_path=public' = any(proconfig)))) then
    raise exception 'FALLA §6a: las dos deben ser SECURITY DEFINER con search_path = public';
  end if;
  -- Sin los topes de intentos dentro de la prueba (§6d los prueba aparte).
  insert into public.app_settings (key, value)
  values ('rate_limits_disabled_until', to_jsonb((now() + interval '1 hour')::text))
  on conflict (key) do update set value = excluded.value;
  perform set_config('request.jwt.claims', '', true);
  set local role anon;
  begin
    perform public.menu_portions_compute();
    v_state := 'pasó';
  exception when insufficient_privilege then
    v_state := 'denegada';
  end;
  v_r := public.menu_sold_out();
  reset role;
  if v_state <> 'denegada' or v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA §6a: como anon, la interna debe negarse (%) y menu_sold_out responder: %', v_state, v_r;
  end if;

  -- b) Con carne 7, pan 6 y papas 4 el plato de prueba no sale.
  perform pg_temp.as_user(v_owner);
  v_r := pg_temp.save(s);
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA §6b: set_recipe no guardó la receta: %', v_r;
  end if;
  v_out := pg_temp.web_sold_out();
  if v_out ? (s->>'dish') or v_out is distinct from pg_temp.panel_sold_out(v_owner) then
    raise exception 'FALLA §6b: con stock el plato no sale y la web dice lo mismo que el panel: % / %',
      v_out, pg_temp.panel_sold_out(v_owner);
  end if;

  -- c) Sin papas (solo el combo) y con 2 de carne (la Doble pide 3; Normal y
  --    Triple, 1): queda una opción sin combo, el plato no sale.
  perform set_config('ojo.stock_move', 'on', true);
  update public.inventory_items set quantity = 0 where id = (s->>'papas')::uuid;
  update public.inventory_items set quantity = 2 where id = (s->>'carne')::uuid;
  perform set_config('ojo.stock_move', 'off', true);
  perform pg_temp.as_user(v_owner);
  if (pg_temp.portions_of(s->>'dish') #>> '{variants,doble,base}')::int <> 0
     or (pg_temp.portions_of(s->>'dish') #>> '{variants,normal,combo}')::int <> 0 then
    raise exception 'FALLA §6c: la Doble y el combo deben estar en 0: %', pg_temp.portions_of(s->>'dish');
  end if;
  v_out := pg_temp.web_sold_out();
  if v_out ? (s->>'dish') or v_out is distinct from pg_temp.panel_sold_out(v_owner) then
    raise exception 'FALLA §6c: con Normal y Triple disponibles el plato no sale: % / %',
      v_out, pg_temp.panel_sold_out(v_owner);
  end if;

  -- d) Sin carne, ninguna opción da una porción: sale, una sola vez.
  perform set_config('ojo.stock_move', 'on', true);
  update public.inventory_items set quantity = 0 where id = (s->>'carne')::uuid;
  perform set_config('ojo.stock_move', 'off', true);
  v_out := pg_temp.web_sold_out();
  if not v_out ? (s->>'dish')
     or (select count(*) from jsonb_array_elements_text(v_out) x where x = s->>'dish') <> 1
     or v_out is distinct from pg_temp.panel_sold_out(v_owner) then
    raise exception 'FALLA §6d: sin carne el plato sale una vez, como en el panel: % / %',
      v_out, pg_temp.panel_sold_out(v_owner);
  end if;

  -- e) Un plato oculto no sale aunque esté en 0 (la carta no lo muestra).
  perform pg_temp.as_user(v_owner);
  update public.menu_items set is_active = false where id = (s->>'dish')::uuid;
  if pg_temp.web_sold_out() ? (s->>'dish') then
    raise exception 'FALLA §6e: un plato oculto no sale';
  end if;
  raise notice 'OK §6 (a-e): anon lee menu_sold_out y no la interna; un plato sale solo sin ninguna opción sin combo, igual que en el panel (% platos agotados en esta base)',
    jsonb_array_length(v_out);
end $$;
rollback;

-- 6f) Lo que se puede quitar no agota en la web con la personalización
-- encendida, y sí con ella apagada (F-252), como en el panel.
begin;
do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  s       jsonb := pg_temp.setup();
  v_out   jsonb;
  v_r     jsonb;
begin
  insert into public.app_settings (key, value)
  values ('rate_limits_disabled_until', to_jsonb((now() + interval '1 hour')::text))
  on conflict (key) do update set value = excluded.value;
  perform pg_temp.as_user(v_owner);
  update public.module_switches set enabled = true where key = 'module_personalizacion';
  v_r := pg_temp.save(s);
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA §6f: set_recipe no guardó la receta: %', v_r;
  end if;
  insert into public.menu_item_components (menu_item_id, name, default_included, removable, addable,
                                           inventory_item_id, quantity_needed, is_active)
  values ((s->>'dish')::uuid, 'PRUEBA pan agotados', true, true, false, (s->>'pan')::uuid, 1, true);
  perform set_config('ojo.stock_move', 'on', true);
  update public.inventory_items set quantity = 0 where id = (s->>'pan')::uuid;
  perform set_config('ojo.stock_move', 'off', true);
  v_out := pg_temp.web_sold_out();
  if v_out ? (s->>'dish') or v_out is distinct from pg_temp.panel_sold_out(v_owner) then
    raise exception 'FALLA §6f: con la personalización, sin el pan que se quita el plato no sale: % / %',
      v_out, pg_temp.panel_sold_out(v_owner);
  end if;
  perform pg_temp.as_user(v_owner);
  update public.module_switches set enabled = false where key = 'module_personalizacion';
  v_out := pg_temp.web_sold_out();
  if not v_out ? (s->>'dish') or v_out is distinct from pg_temp.panel_sold_out(v_owner) then
    raise exception 'FALLA §6f: sin la personalización, sin pan el plato sale: % / %',
      v_out, pg_temp.panel_sold_out(v_owner);
  end if;
  raise notice 'OK §6f: lo que se puede quitar no agota en la web con la personalización encendida y sí apagada';
end $$;
rollback;

-- 6g) El tope por IP: el público (61.ª lectura del minuto) recibe
-- rate_limited sin la lista; el dueño no tiene tope.
begin;
do $$
declare
  v_owner  uuid := pg_temp.mk_owner();
  v_ip     text := '203.0.113.77';
  v_key    text;
  v_bucket timestamptz := to_timestamp(floor(extract(epoch from now()) / 60) * 60);
  v_r      jsonb;
begin
  -- Con los topes activos y la IP de la cabecera del proxy.
  delete from public.app_settings where key = 'rate_limits_disabled_until';
  perform set_config('request.headers', json_build_object('x-real-ip', v_ip)::text, true);
  v_key := public.rate_limit_key(v_ip);
  -- 60 lecturas ya hechas en este minuto (y en el siguiente, por si cambia).
  insert into public.rate_limits (scope, key, bucket, hits)
  values ('sold_out_ip_min', v_key, v_bucket, 60),
         ('sold_out_ip_min', v_key, v_bucket + interval '60 seconds', 60)
  on conflict (scope, key, bucket) do update set hits = excluded.hits;
  perform set_config('request.jwt.claims', '', true);
  v_r := public.menu_sold_out();
  if v_r->>'error' is distinct from 'rate_limited' or v_r ? 'sold_out' then
    raise exception 'FALLA §6g: la lectura 61 del minuto debe ser rate_limited, sin la lista: %', v_r;
  end if;
  perform pg_temp.as_user(v_owner);
  v_r := public.menu_sold_out();
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA §6g: el dueño no tiene tope: %', v_r;
  end if;
  raise notice 'OK §6g: el público tiene tope de 60 lecturas por minuto por IP; el dueño no';
end $$;
rollback;

-- 6h) Con variantes solo cuentan las variantes (la web no vende un plato con
-- variantes sin elegir una): si todas están en 0 el plato sale aunque la
-- receta del plato, sin variante, alcance.
begin;
do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  s       jsonb := pg_temp.setup();
  p       jsonb;
  v_out   jsonb;
  v_r     jsonb;
  v_combo uuid;
begin
  insert into public.app_settings (key, value)
  values ('rate_limits_disabled_until', to_jsonb((now() + interval '1 hour')::text))
  on conflict (key) do update set value = excluded.value;
  perform pg_temp.as_user(v_owner);
  -- La receta del plato pide carne; cada variante tiene la suya, con papas.
  v_r := public.set_recipe((s->>'dish')::uuid, 0, jsonb_build_array(
    pg_temp.row_(s->>'carne', 1),
    pg_temp.row_(s->>'papas', 1, 'normal'), pg_temp.row_(s->>'papas', 1, 'doble'),
    pg_temp.row_(s->>'papas', 1, 'triple')));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA §6h: set_recipe no guardó las recetas por variante: %', v_r;
  end if;
  perform set_config('ojo.stock_move', 'on', true);
  update public.inventory_items set quantity = 0 where id = (s->>'papas')::uuid;
  perform set_config('ojo.stock_move', 'off', true);
  p := pg_temp.portions_of(s->>'dish');
  if (p->>'base')::int <> 7 or (p #>> '{variants,normal,base}')::int <> 0
     or (p #>> '{variants,doble,base}')::int <> 0 or (p #>> '{variants,triple,base}')::int <> 0 then
    raise exception 'FALLA §6h: sin variante alcanza (7) y las tres variantes no (0): %', p;
  end if;
  v_out := pg_temp.web_sold_out();
  if not v_out ? (s->>'dish') or v_out is distinct from pg_temp.panel_sold_out(v_owner) then
    raise exception 'FALLA §6h: con todas las variantes en 0 el plato sale, como en el panel: % / %',
      v_out, pg_temp.panel_sold_out(v_owner);
  end if;
  -- Sin receta propia (null = sin límite) no agota: un plato con solo la
  -- receta del combo (papas, en 0) se sigue vendiendo sin combo.
  perform pg_temp.as_user(v_owner);
  insert into public.menu_items (name, category, price, is_active, combo_extra_price, combo_description)
  values ('PRUEBA solo combo agotados', (select category from public.menu_items where id = (s->>'dish')::uuid),
          5.00, true, 1.50, 'con papas')
  returning id into v_combo;
  v_r := public.set_recipe(v_combo, 0, jsonb_build_array(pg_temp.row_(s->>'papas', 1, null, true)));
  if v_r->>'ok' is distinct from 'true'
     or pg_temp.portions_of(v_combo::text) is distinct from jsonb_build_object('base', null, 'combo', 0) then
    raise exception 'FALLA §6h: el plato de solo combo debe quedar con base null y combo 0: % / %',
      v_r, pg_temp.portions_of(v_combo::text);
  end if;
  v_out := pg_temp.web_sold_out();
  if v_out ? v_combo::text or v_out is distinct from pg_temp.panel_sold_out(v_owner) then
    raise exception 'FALLA §6h: sin receta propia (null) el plato no sale: % / %',
      v_out, pg_temp.panel_sold_out(v_owner);
  end if;
  raise notice 'OK §6h: con variantes, la web mira solo las variantes (como dishSoldOut), y null no agota';
end $$;
rollback;
