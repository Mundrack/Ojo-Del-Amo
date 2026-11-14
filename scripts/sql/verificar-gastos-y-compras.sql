-- =====================================================================
-- Gastos y compras con sus reglas en la base (D89 y D91; migración
-- 20261030040000) · pruebas como postgres (CI y npm run ci:local). Cada
-- bloque va en una transacción que se deshace.
--
-- 1) F-317 (D89): la fecha de una compra nunca es futura y, hacia atrás,
--    llega hasta el primer día del mes en curso o hasta 7 días, lo que sea
--    más antiguo (días de Quito); fuera de eso, invalid_date con la ventana
--    en el mensaje. Una sesión de mantenimiento la salta con
--    ojo.purchase_backfill (la semilla carga compras históricas).
-- 2) F-318 (D89): ligada a un insumo (elegido, hallado por su nombre o sin
--    sumar al stock), la compra va en la unidad del insumo; si no,
--    invalid_unit y el stock no cambia. La del hogar no se liga a ninguno.
-- 3) F-324 (D91): terminar un gasto del restaurante no cambia lo que cuenta
--    en los meses que Contabilidad ya cerró (aunque el módulo esté apagado):
--    el último día no va antes del fin del último mes cerrado, un gasto que
--    terminó dentro de lo cerrado no se alarga, lo de antes de los libros
--    sí se mueve, el hogar no mira los libros y sin meses cerrados vale
--    cualquier día desde el inicio.
-- 4) F-330 b: un gasto cuesta más de 0, también por un INSERT directo.
-- 5) D128 (migración 20261105120000): una compra en la unidad de compra
--    del insumo (el paquete) suma la cantidad por el factor al stock, al
--    precio entre el factor; el total no cambia; anular y borrar devuelven
--    lo que entró aunque después cambie el factor del insumo.
--
-- Con las funciones de antes de la migración, 1, 2, 3 y 4 fallan: aceptaban
-- la fecha futura, la unidad distinta, el último día en un mes cerrado y el
-- monto 0.
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.mk_owner() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'gastos-compras-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
$$;
-- Una compra del restaurante (o del hogar) de 1 a 2,00 en esa fecha y hora de Quito.
create or replace function pg_temp.buy_on(p_day date, p_time time default time '12:00', p_scope text default 'restaurante')
returns jsonb language sql as $$
  select public.register_purchase(jsonb_build_object('item_name', 'PRUEBA F-317 compra', 'quantity', 1,
           'unit', 'unidad', 'unit_price', 2, 'scope', p_scope,
           'purchased_at', ((p_day + p_time) at time zone 'America/Guayaquil')), false);
$$;

-- ---------------------------------------------------------------------
-- 1) F-317: la ventana de la fecha de una compra
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_today date := (now() at time zone 'America/Guayaquil')::date;
  v_floor date;
  v_r     jsonb;
begin
  v_floor := least(date_trunc('month', v_today)::date, v_today - 7);
  perform pg_temp.as_user(pg_temp.mk_owner());

  -- a) Mañana: nunca futura, con la ventana en el mensaje.
  v_r := pg_temp.buy_on(v_today + 1, time '08:00');
  if v_r->>'error' is distinct from 'invalid_date'
     or position(to_char(v_floor, 'DD/MM/YYYY') in v_r->>'message') = 0
     or position(to_char(v_today, 'DD/MM/YYYY') in v_r->>'message') = 0 then
    raise exception 'FALLA 1a: una compra de mañana debía dar invalid_date con la ventana: %', v_r;
  end if;
  -- b) Un día antes del piso (el mes en curso o 7 días, lo más antiguo).
  v_r := pg_temp.buy_on(v_floor - 1);
  if v_r->>'error' is distinct from 'invalid_date' then
    raise exception 'FALLA 1b: un día antes de la ventana (%) debía dar invalid_date: %', v_floor - 1, v_r;
  end if;
  -- c) Los bordes: el piso, el primer día del mes, hace 7 días y hoy a las 23:59 (y del hogar, igual).
  foreach v_r in array array[pg_temp.buy_on(v_floor, time '00:00'),
                             pg_temp.buy_on(date_trunc('month', v_today)::date),
                             pg_temp.buy_on(v_today - 7),
                             pg_temp.buy_on(v_today, time '23:59'),
                             pg_temp.buy_on(v_today - 1, time '12:00', 'hogar')] loop
    if v_r->>'ok' is distinct from 'true' then
      raise exception 'FALLA 1c: dentro de la ventana (del % a hoy) la compra debía pasar: %', v_floor, v_r;
    end if;
  end loop;
  if (pg_temp.buy_on(v_today + 1, time '08:00', 'hogar'))->>'error' is distinct from 'invalid_date' then
    raise exception 'FALLA 1c: una compra del hogar de mañana también debía dar invalid_date';
  end if;
  -- d) Una sesión de mantenimiento (no la API) carga una compra de junio de 2025.
  perform set_config('ojo.purchase_backfill', 'on', true);
  v_r := pg_temp.buy_on(date '2025-06-02');
  if v_r->>'ok' is distinct from 'true'
     or (select purchased_at from public.purchases where id = (v_r->>'purchase_id')::uuid)
        <> (date '2025-06-02' + time '12:00') at time zone 'America/Guayaquil' then
    raise exception 'FALLA 1d: con ojo.purchase_backfill la compra histórica debía guardarse en su fecha: %', v_r;
  end if;
  perform set_config('ojo.purchase_backfill', '', true);
  if (pg_temp.buy_on(date '2025-06-02'))->>'error' is distinct from 'invalid_date' then
    raise exception 'FALLA 1d: sin la bandera, junio de 2025 vuelve a quedar fuera';
  end if;
  raise notice 'OK 1: la fecha de una compra va del % a hoy; la semilla carga lo histórico con la bandera', v_floor;
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) F-318: la unidad del insumo manda
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_item uuid;
  v_r    jsonb;
  v_n    int := (select count(*) from public.purchases);
begin
  perform pg_temp.as_user(pg_temp.mk_owner());
  insert into public.inventory_items (name, unit, quantity, avg_cost) values ('PRUEBA F-318 harina', 'kg', 4, 1)
  returning id into v_item;

  -- a) Elegido el insumo (en kg), 3 «unidad»: rechazada y el stock sigue en 4.
  v_r := public.register_purchase(jsonb_build_object('item_name', 'PRUEBA F-318 harina', 'inventory_item_id', v_item,
           'quantity', 3, 'unit', 'unidad', 'unit_price', 1, 'scope', 'restaurante'), true);
  if v_r->>'error' is distinct from 'invalid_unit'
     or position('«PRUEBA F-318 harina» se lleva en kg' in v_r->>'message') = 0
     or (select quantity from public.inventory_items where id = v_item) <> 4 then
    raise exception 'FALLA 2a: 3 «unidad» a un insumo en kg debía dar invalid_unit sin tocar el stock: %', v_r;
  end if;
  -- b) Hallado por su nombre exacto: igual.
  v_r := public.register_purchase(jsonb_build_object('item_name', 'PRUEBA F-318 harina',
           'quantity', 3, 'unit', 'unidad', 'unit_price', 1, 'scope', 'restaurante'), true);
  if v_r->>'error' is distinct from 'invalid_unit' then
    raise exception 'FALLA 2b: por su nombre, en otra unidad, debía dar invalid_unit: %', v_r;
  end if;
  -- c) Ligada sin sumar al stock: también va en su unidad.
  v_r := public.register_purchase(jsonb_build_object('item_name', 'PRUEBA F-318 harina', 'inventory_item_id', v_item,
           'quantity', 3, 'unit', 'unidad', 'unit_price', 1, 'scope', 'restaurante'), false);
  if v_r->>'error' is distinct from 'invalid_unit' then
    raise exception 'FALLA 2c: ligada a un insumo sin sumar al stock, en otra unidad, debía dar invalid_unit: %', v_r;
  end if;
  if (select count(*) from public.purchases) <> v_n then
    raise exception 'FALLA 2: las compras rechazadas no debían guardarse';
  end if;
  -- d) En su unidad, pasa y suma.
  v_r := public.register_purchase(jsonb_build_object('item_name', 'PRUEBA F-318 harina', 'inventory_item_id', v_item,
           'quantity', 3, 'unit', 'kg', 'unit_price', 1, 'scope', 'restaurante'), true);
  if v_r->>'ok' is distinct from 'true' or (select quantity from public.inventory_items where id = v_item) <> 7 then
    raise exception 'FALLA 2d: en kg la compra debía sumar 3 (7): %', v_r;
  end if;
  -- e) Del hogar no se liga a ningún insumo: pasa en cualquier unidad y no toca el stock.
  v_r := public.register_purchase(jsonb_build_object('item_name', 'PRUEBA F-318 harina', 'inventory_item_id', v_item,
           'quantity', 2, 'unit', 'unidad', 'unit_price', 1, 'scope', 'hogar'), true);
  if v_r->>'ok' is distinct from 'true' or (select quantity from public.inventory_items where id = v_item) <> 7
     or (select inventory_item_id from public.purchases where id = (v_r->>'purchase_id')::uuid) is not null then
    raise exception 'FALLA 2e: la compra del hogar no se liga ni toca el stock: %', v_r;
  end if;
  -- f) Sin insumo y sin sumar al stock (gas, desechables): cualquier unidad.
  v_r := public.register_purchase(jsonb_build_object('item_name', 'PRUEBA F-318 harina',
           'quantity', 1, 'unit', 'saco', 'unit_price', 1, 'scope', 'restaurante'), false);
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA 2f: sin insumo y sin sumar al stock, la unidad es libre: %', v_r;
  end if;
  raise notice 'OK 2: ligada a un insumo, la compra va en su unidad; la del hogar y la suelta, no';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) F-324: los meses que Contabilidad cerró no cambian
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_m0     date := date_trunc('month', (now() at time zone 'America/Guayaquil'))::date;
  v_entity uuid := (select b.legal_entity_id from public.branches b where b.id = public.default_branch_id());
  v_closed date;
  v_e1 uuid; v_e2 uuid; v_e3 uuid; v_home uuid; v_r jsonb; m date;
begin
  perform pg_temp.as_user(pg_temp.mk_owner());
  -- Los libros empiezan hace dos meses y esos dos meses están cerrados (el
  -- módulo puede estar apagado: la regla igual vale). Lo de antes, abierto.
  update public.accounting_periods set status = 'open' where status = 'closed';
  update public.accounting_settings set start_date = (v_m0 - interval '2 months')::date
   where tenant_id = public.current_tenant_id();
  foreach m in array array[(v_m0 - interval '2 months')::date, (v_m0 - interval '1 month')::date] loop
    insert into public.accounting_periods (legal_entity_id, period, status, closed_at)
    values (v_entity, m, 'closed', now())
    on conflict (legal_entity_id, period) do update set status = 'closed', closed_at = now();
  end loop;
  v_closed := v_m0 - 1;

  insert into public.expenses (scope, name, amount, frequency, start_date)
  values ('restaurante', 'PRUEBA F-324 abierto', 300, 'mensual', (v_m0 - interval '4 months')::date)
  returning id into v_e1;
  -- a) A mitad del último mes cerrado: invalid_input con el mes y el día.
  v_r := public.end_expense(v_e1, v_closed - 15);
  if v_r->>'error' is distinct from 'invalid_input'
     or position(to_char(v_closed, 'MM/YYYY') in v_r->>'message') = 0
     or position(to_char(v_closed, 'DD/MM/YYYY') in v_r->>'message') = 0
     or (select end_date from public.expenses where id = v_e1) is not null then
    raise exception 'FALLA 3a: terminar dentro de un mes cerrado debía dar invalid_input sin cambiar nada: %', v_r;
  end if;
  -- b) El último día cerrado no cambia lo cerrado: pasa; y alargarlo desde ahí, también.
  v_r := public.end_expense(v_e1, v_closed);
  if v_r->>'ok' is distinct from 'true' or (select end_date from public.expenses where id = v_e1) <> v_closed then
    raise exception 'FALLA 3b: el último día cerrado debía pasar: %', v_r;
  end if;
  v_r := public.end_expense(v_e1, v_m0 + 10);
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA 3b: alargarlo desde el último día cerrado debía pasar: %', v_r;
  end if;

  -- c) Un gasto que terminó dentro de lo cerrado no se alarga ni se acorta.
  insert into public.expenses (scope, name, amount, frequency, start_date, end_date)
  values ('restaurante', 'PRUEBA F-324 terminado', 200, 'mensual', (v_m0 - interval '4 months')::date, v_closed - 20)
  returning id into v_e2;
  v_r := public.end_expense(v_e2, v_m0 + 10);
  if v_r->>'error' is distinct from 'invalid_input'
     or position('Este gasto terminó el ' || to_char(v_closed - 20, 'DD/MM/YYYY') in v_r->>'message') = 0
     or (select end_date from public.expenses where id = v_e2) <> v_closed - 20 then
    raise exception 'FALLA 3c: alargar un gasto terminado en un mes cerrado debía dar invalid_input: %', v_r;
  end if;
  if (public.end_expense(v_e2, v_closed - 25))->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA 3c: acortarlo dentro de lo cerrado tampoco debía pasar';
  end if;

  -- d) Lo de antes de los libros se mueve; cruzar lo cerrado, no.
  insert into public.expenses (scope, name, amount, frequency, start_date, end_date)
  values ('restaurante', 'PRUEBA F-324 viejo', 100, 'mensual', (v_m0 - interval '6 months')::date,
          (v_m0 - interval '5 months')::date + 9)
  returning id into v_e3;
  v_r := public.end_expense(v_e3, (v_m0 - interval '3 months')::date + 9);
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA 3d: antes del inicio de los libros el último día se mueve: %', v_r;
  end if;
  if (public.end_expense(v_e3, v_m0 + 10))->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA 3d: alargarlo por encima de lo cerrado no debía pasar';
  end if;

  -- e) El hogar no entra en los libros: a mitad del mes cerrado, pasa.
  insert into public.expenses (scope, name, amount, frequency, start_date)
  values ('hogar', 'PRUEBA F-324 hogar', 50, 'mensual', (v_m0 - interval '4 months')::date)
  returning id into v_home;
  v_r := public.end_expense(v_home, v_closed - 15);
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA 3e: el hogar no mira los meses cerrados: %', v_r;
  end if;

  -- f) Sin meses cerrados, cualquier día desde el inicio.
  update public.accounting_periods set status = 'open' where status = 'closed';
  v_r := public.end_expense(v_e2, v_m0 + 10);
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA 3f: sin meses cerrados el último día es libre desde el inicio: %', v_r;
  end if;
  raise notice 'OK 3: terminar un gasto del restaurante no cambia los meses cerrados (hasta %)', to_char(v_closed, 'MM/YYYY');
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) F-330 b: un gasto cuesta más de 0
-- ---------------------------------------------------------------------
begin;
do $$
begin
  begin
    insert into public.expenses (scope, name, amount, frequency, start_date)
    values ('restaurante', 'PRUEBA F-330 en cero', 0, 'mensual', current_date);
    raise exception 'FALLA 4: un gasto en 0 debía rechazarse (expenses_amount_pos)';
  exception when check_violation then
    null;
  end;
  insert into public.expenses (scope, name, amount, frequency, start_date)
  values ('restaurante', 'PRUEBA F-330 un centavo', 0.01, 'mensual', current_date);
  raise notice 'OK 4: un gasto en 0 se rechaza; desde un centavo, pasa';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 5) D128: compras por paquete (migración 20261105120000)
-- ---------------------------------------------------------------------
-- Un queso en lonjas que se compra en paquetes de 12. Dos paquetes a 6,00
-- suman 24 lonjas al stock a 0,50 cada una, y la compra sigue valiendo 12,00.
-- Anular después de cambiar el factor del insumo devuelve las 24 que entraron.
begin;
do $$
declare
  v_item uuid;
  v_r    jsonb;
  v_pid  uuid;
  v_n    int;
begin
  perform pg_temp.as_user(pg_temp.mk_owner());
  insert into public.inventory_items (name, unit, quantity, avg_cost, purchase_unit, purchase_factor)
  values ('PRUEBA D128 queso', 'lonja', 0, 0, 'paquete', 12)
  returning id into v_item;

  -- a) Las dos o ninguna, el factor mayor que 0 y otra unidad que la del insumo.
  begin
    update public.inventory_items set purchase_factor = 0 where id = v_item;
    raise exception 'FALLA 5a: un factor de 0 no se guarda';
  exception when check_violation then null;
  end;
  begin
    update public.inventory_items set purchase_factor = null where id = v_item;
    raise exception 'FALLA 5a: la unidad de compra sin su factor no se guarda';
  exception when check_violation then null;
  end;
  begin
    update public.inventory_items set purchase_unit = 'lonja' where id = v_item;
    raise exception 'FALLA 5a: la unidad de compra no es la del insumo';
  exception when check_violation then null;
  end;

  -- b) Dos paquetes de 12 a 6,00: 24 lonjas a 0,50; la compra vale 12,00.
  v_r := public.register_purchase(jsonb_build_object('item_name', 'PRUEBA D128 queso', 'inventory_item_id', v_item,
           'quantity', 2, 'unit', 'paquete', 'unit_price', 6, 'scope', 'restaurante'), true);
  v_pid := (v_r->>'purchase_id')::uuid;
  if v_r->>'ok' is distinct from 'true' or (v_r->>'stock_quantity')::numeric <> 24
     or (select quantity from public.inventory_items where id = v_item) <> 24
     or (select avg_cost from public.inventory_items where id = v_item) <> 0.5
     or (select total from public.purchases where id = v_pid) <> 12
     or (select stock_factor from public.purchases where id = v_pid) <> 12
     or (select unit from public.purchases where id = v_pid) <> 'paquete' then
    raise exception 'FALLA 5b: 2 paquetes de 12 suman 24 lonjas a 0,50 y la compra vale 12,00: % (stock %, costo %)', v_r,
      (select quantity from public.inventory_items where id = v_item), (select avg_cost from public.inventory_items where id = v_item);
  end if;
  if (select m.quantity from public.inventory_movements m where m.purchase_id = v_pid and m.kind = 'compra') <> 24 then
    raise exception 'FALLA 5c: el movimiento de la compra es de 24 lonjas';
  end if;

  -- d) En la unidad del insumo, como siempre (factor 1); en otra, el mensaje dice las dos.
  v_r := public.register_purchase(jsonb_build_object('item_name', 'PRUEBA D128 queso', 'inventory_item_id', v_item,
           'quantity', 3, 'unit', 'lonja', 'unit_price', 0.5, 'scope', 'restaurante'), true);
  if v_r->>'ok' is distinct from 'true' or (select quantity from public.inventory_items where id = v_item) <> 27
     or (select stock_factor from public.purchases where id = (v_r->>'purchase_id')::uuid) <> 1 then
    raise exception 'FALLA 5d: 3 lonjas suman 3 con factor 1: %', v_r;
  end if;
  v_n := (select count(*) from public.purchases);
  v_r := public.register_purchase(jsonb_build_object('item_name', 'PRUEBA D128 queso', 'inventory_item_id', v_item,
           'quantity', 1, 'unit', 'kg', 'unit_price', 9, 'scope', 'restaurante'), true);
  if v_r->>'error' is distinct from 'invalid_unit'
     or v_r->>'message' <> '«PRUEBA D128 queso» se compra en paquete (12 lonja cada uno) o en lonja.'
     or (select count(*) from public.purchases) <> v_n then
    raise exception 'FALLA 5e: en kg no: invalid_unit con las dos unidades y sin guardar: %', v_r;
  end if;

  -- f) Se cambia el factor del insumo (el paquete ahora trae 10) y se anula
  --    la compra: devuelve las 24 que entraron, no 20.
  update public.inventory_items set purchase_factor = 10 where id = v_item;
  v_r := public.void_purchase(v_pid, 'PRUEBA D128 se anula');
  if v_r->>'ok' is distinct from 'true' or (v_r->>'stock_adjusted')::boolean is not true
     or (select quantity from public.inventory_items where id = v_item) <> 3 then
    raise exception 'FALLA 5f: anular después de cambiar el factor devuelve 24 (quedan 3): % (hay %)', v_r,
      (select quantity from public.inventory_items where id = v_item);
  end if;
  if (select sum(m.quantity) from public.inventory_movements m where m.purchase_id = v_pid) <> 0 then
    raise exception 'FALLA 5g: la anulación deshace la entrada entera (los movimientos de la compra suman 0)';
  end if;

  -- h) La compra con el factor nuevo entra por 10; el mantenimiento la borra por lo que entró.
  v_r := public.register_purchase(jsonb_build_object('item_name', 'PRUEBA D128 queso', 'inventory_item_id', v_item,
           'quantity', 1, 'unit', 'paquete', 'unit_price', 5, 'scope', 'restaurante'), true);
  v_pid := (v_r->>'purchase_id')::uuid;
  if (select quantity from public.inventory_items where id = v_item) <> 13 then
    raise exception 'FALLA 5h: con el factor nuevo, un paquete suma 10: %', v_r;
  end if;
  update public.inventory_items set purchase_factor = 12 where id = v_item;
  v_r := public.delete_purchase(v_pid);
  if v_r->>'ok' is distinct from 'true' or (select quantity from public.inventory_items where id = v_item) <> 3 then
    raise exception 'FALLA 5i: borrar la compra saca las 10 que entraron: % (hay %)', v_r,
      (select quantity from public.inventory_items where id = v_item);
  end if;
  -- j) Nadie fija el factor de una compra por la API (solo lectura).
  if has_table_privilege('authenticated', 'public.purchases', 'UPDATE')
     or has_column_privilege('authenticated', 'public.purchases', 'stock_factor', 'UPDATE') then
    raise exception 'FALLA 5j: purchases.stock_factor solo lo escribe register_purchase';
  end if;
  raise notice 'OK 5: por paquete, al stock entra cantidad × factor y al costo precio ÷ factor; anular y borrar usan el factor congelado';
end $$;
rollback;
