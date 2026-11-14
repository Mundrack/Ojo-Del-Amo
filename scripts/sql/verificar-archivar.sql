-- =====================================================================
-- R6b-1 · Los platos y los insumos se archivan, no se borran · pruebas
-- como postgres (CI; migración 20261016100000). Cada bloque va en una
-- transacción que se deshace.
--
-- 1) Por la API nadie borra un plato ni un insumo (tampoco el dueño): 42501.
-- 2) Archivar un plato lo oculta (no se ve ni se vende) con la fecha de la
--    base, que no se reescribe (tampoco la de un insumo que nace
--    archivado); restaurarlo no lo vuelve a mostrar solo.
-- 3) Un insumo en la receta de un plato vigente no se archiva (la base dice
--    en cuál); archivado el plato, sí.
-- 4) Comprar un insumo archivado lo vuelve a la lista.
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.mk_owner() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'archivar-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;

-- 1) Sin DELETE por la API
begin;
create temp table t_arch (owner uuid, dish uuid, item uuid);
do $$
declare v_item uuid;
begin
  insert into public.inventory_items (name, unit, quantity, avg_cost) values ('PRUEBA insumo archivar', 'kg', 1, 1)
  returning id into v_item;
  insert into t_arch values (pg_temp.mk_owner(), (select id from public.menu_items order by id limit 1), v_item);
end $$;
grant select on t_arch to authenticated;
select set_config('request.jwt.claims',
  jsonb_build_object('sub', owner, 'role', 'authenticated')::text, true) from t_arch;
set local role authenticated;
do $$
begin
  delete from public.menu_items where id = (select dish from t_arch);
  raise exception '1) borrar un plato por la API debía dar 42501';
exception when insufficient_privilege then
  raise notice '1) el dueño no borra platos por la API (42501) · ok';
end $$;
do $$
begin
  delete from public.inventory_items where id = (select item from t_arch);
  raise exception '1) borrar un insumo por la API debía dar 42501';
exception when insufficient_privilege then
  raise notice '1) el dueño no borra insumos por la API (42501) · ok';
end $$;
reset role;
rollback;

-- 2) a 4)
begin;
do $$
declare
  v_dish uuid;
  v_item uuid;
  v_r    jsonb;
  v_msg  text;
begin
  perform set_config('request.jwt.claims', '', true);
  select m.id into v_dish from public.menu_items m where m.is_active order by m.id limit 1;
  update public.menu_items set archived_at = '2000-01-01' where id = v_dish;
  if (select is_active from public.menu_items where id = v_dish)
     or (select archived_at from public.menu_items where id = v_dish) < now() - interval '1 minute' then
    raise exception '2) archivar oculta el plato con la fecha de la base';
  end if;
  update public.menu_items set archived_at = '2000-01-01' where id = v_dish;
  if (select archived_at from public.menu_items where id = v_dish) < now() - interval '1 minute' then
    raise exception '2) la fecha de archivado no se reescribe';
  end if;
  insert into public.inventory_items (name, unit, quantity, avg_cost, archived_at)
  values ('PRUEBA insumo nace archivado', 'kg', 0, 0, '2000-01-01')
  returning id into v_item;
  if (select archived_at from public.inventory_items where id = v_item) < now() - interval '1 minute' then
    raise exception '2) un insumo que nace archivado lleva la fecha de la base';
  end if;
  update public.menu_items set archived_at = null where id = v_dish;
  if (select is_active from public.menu_items where id = v_dish) then
    raise exception '2) restaurar no lo vuelve a mostrar solo';
  end if;
  raise notice '2) archivar oculta el plato (fecha de la base, no se reescribe); restaurar no lo muestra solo · ok';

  -- D90 (F-327): un insumo se archiva en 0; este nace en 0 para probar solo
  -- la regla de las recetas (archivar con stock se prueba en
  -- verificar-inventario.sql §4).
  insert into public.inventory_items (name, unit, quantity, avg_cost) values ('PRUEBA insumo archivar', 'kg', 0, 1)
  returning id into v_item;
  select m.id into v_dish from public.menu_items m where m.archived_at is null order by m.id limit 1;
  insert into public.recipes (menu_item_id, inventory_item_id, quantity_needed) values (v_dish, v_item, 0.1);
  begin
    update public.inventory_items set archived_at = now() where id = v_item;
    raise exception '3) un insumo en una receta vigente no debía archivarse';
  exception when raise_exception then
    get stacked diagnostics v_msg = message_text;
    if v_msg not like 'Este insumo está en la receta de:%' then raise; end if;
  end;
  update public.menu_items set archived_at = now() where id = v_dish;
  update public.inventory_items set archived_at = now() where id = v_item;
  if (select archived_at from public.inventory_items where id = v_item) is null then
    raise exception '3) con el plato archivado, el insumo sí se archiva';
  end if;
  raise notice '3) un insumo en una receta vigente no se archiva; con el plato archivado, sí · ok';

  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', pg_temp.mk_owner(), 'role', 'authenticated')::text, true);
  v_r := public.register_purchase(jsonb_build_object('item_name', 'PRUEBA insumo archivar', 'quantity', 2,
           'unit', 'kg', 'unit_price', 1, 'scope', 'restaurante'), true);
  if v_r->>'ok' <> 'true' or (select archived_at from public.inventory_items where id = v_item) is not null then
    raise exception '4) comprar un insumo archivado lo vuelve a la lista: %', v_r;
  end if;
  raise notice '4) comprar un insumo archivado lo vuelve a la lista · ok';
end $$;
rollback;
