-- =====================================================================
-- El precio de la carta en la base (B9.1, regla B12 de docs/00; migración
-- 20261027010000) · pruebas como postgres (CI y npm run ci:local). Cada
-- bloque va en una transacción que se deshace. Lo que hace la API se prueba
-- con su rol (set local role authenticated) y los claims del dueño.
--
-- 1) El precio de un plato es mayor que 0: 0 y negativo no entran, por
--    INSERT ni por UPDATE, con un mensaje de negocio (P0001) que el panel
--    muestra tal cual; un plato con variantes no lleva precio propio.
-- 2) Las variantes: una lista de objetos con nombre y un precio numérico
--    mayor que 0; lo que no tiene esa forma no entra (antes un precio como
--    texto hacía fallar `create_order` para todo pedido con ese plato).
-- 3) Con el rol de la API: el dueño recibe el mensaje; lo que tiene forma
--    entra.
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_admin(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
$$;
create or replace function pg_temp.mk_admin() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'b91-admin-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- El mensaje con que la base rechaza una sentencia (P0001), o null si entró.
create or replace function pg_temp.rejects(p_sql text) returns text language plpgsql as $$
begin
  execute p_sql;
  return null;
exception when raise_exception then
  return sqlerrm;
end $$;
create or replace function pg_temp.cat() returns text language sql as $$
  select key from public.menu_categories order by sort_order, key limit 1;
$$;

-- ---------------------------------------------------------------------
-- 1) El precio de un plato
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_dish uuid;
  v_msg  text;
  v_bad  numeric;
begin
  foreach v_bad in array array[0, -1, -0.01] loop
    v_msg := pg_temp.rejects(format(
      'insert into public.menu_items (name, category, price) values (%L, %L, %s)',
      'PRUEBA B9.1 precio ' || v_bad, pg_temp.cat(), v_bad));
    if v_msg is distinct from 'El precio del plato tiene que ser mayor que 0.' then
      raise exception 'FALLA §1: un plato a % entró o con otro mensaje → %', v_bad, v_msg;
    end if;
  end loop;
  insert into public.menu_items (name, category, price) values ('PRUEBA B9.1 bueno', pg_temp.cat(), 0.01)
  returning id into v_dish;
  v_msg := pg_temp.rejects(format('update public.menu_items set price = 0 where id = %L', v_dish));
  if v_msg is distinct from 'El precio del plato tiene que ser mayor que 0.' then
    raise exception 'FALLA §1: bajar el precio a 0 → %', v_msg;
  end if;
  if (select price from public.menu_items where id = v_dish) <> 0.01 then
    raise exception 'FALLA §1: el precio cambió';
  end if;
  -- La restricción de la tabla queda de respaldo (validada).
  if not exists (select 1 from pg_constraint where conname = 'menu_items_price_pos' and convalidated
                  and pg_get_constraintdef(oid) like '%price > (0)%') then
    raise exception 'FALLA §1: menu_items_price_pos no es price > 0 o no está validada';
  end if;
  raise notice 'OK §1: el precio de un plato es mayor que 0, al crearlo y al cambiarlo';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) Las variantes
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_dish uuid;
  v_msg  text;
  v_bad  jsonb;
begin
  insert into public.menu_items (name, category, price, variants)
  values ('PRUEBA B9.1 variantes', pg_temp.cat(), null,
          '[{"key":"normal","label":"Normal","price":6},{"key":"doble","label":"Doble","price":7.5}]')
  returning id into v_dish;
  for v_bad in select * from jsonb_array_elements(jsonb_build_array(
      '{"a": 1}'::jsonb,
      '["Normal"]'::jsonb,
      '[{"key":"n","label":"Normal","price":"6"}]'::jsonb,
      '[{"key":"n","label":"Normal"}]'::jsonb,
      '[{"key":"n","price":6}]'::jsonb,
      '[{"key":"n","label":"   ","price":6}]'::jsonb,
      jsonb_build_array(jsonb_build_object('key', 'n', 'label', repeat('x', 31), 'price', 6)),
      '[{"key":"n","label":"Normal","price":null}]'::jsonb))
  loop
    v_msg := pg_temp.rejects(format('update public.menu_items set variants = %L where id = %L', v_bad, v_dish));
    if v_msg not like 'Cada variante necesita un nombre%' then
      raise exception 'FALLA §2: las variantes % entraron o con otro mensaje → %', v_bad, v_msg;
    end if;
  end loop;
  foreach v_bad in array array['[{"key":"n","label":"Normal","price":0}]'::jsonb,
                               '[{"key":"n","label":"Normal","price":6},{"key":"d","label":"Doble","price":-1}]'::jsonb]
  loop
    v_msg := pg_temp.rejects(format('update public.menu_items set variants = %L where id = %L', v_bad, v_dish));
    if v_msg is distinct from 'El precio de cada variante tiene que ser mayor que 0.' then
      raise exception 'FALLA §2: una variante a 0 o negativa → %', v_msg;
    end if;
  end loop;
  if (select jsonb_array_length(variants) from public.menu_items where id = v_dish) <> 2 then
    raise exception 'FALLA §2: las variantes cambiaron';
  end if;
  raise notice 'OK §2: las variantes llevan nombre y un precio numérico mayor que 0';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) Con el rol de la API
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_dish  uuid;
  v_msg   text;
begin
  insert into public.menu_items (name, category, price) values ('PRUEBA B9.1 API', pg_temp.cat(), 5)
  returning id into v_dish;
  perform pg_temp.as_admin(v_admin);
  set local role authenticated;
  v_msg := pg_temp.rejects(format('update public.menu_items set price = 0 where id = %L', v_dish));
  if v_msg is distinct from 'El precio del plato tiene que ser mayor que 0.' then
    reset role;
    raise exception 'FALLA §3: el dueño bajó el precio a 0 por la API → %', v_msg;
  end if;
  update public.menu_items set price = 5.5 where id = v_dish;
  reset role;
  if (select price from public.menu_items where id = v_dish) <> 5.5 then
    raise exception 'FALLA §3: un precio bueno no entró por la API';
  end if;
  raise notice 'OK §3: por la API el dueño recibe el mensaje y lo bueno entra';
end $$;
rollback;
