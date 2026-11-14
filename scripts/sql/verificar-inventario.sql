-- =====================================================================
-- Inventario · pruebas como postgres (CI, docs/17 y docs/04). Cada bloque
-- va en una transacción que se deshace.
--
-- 1) H34, el costo promedio ponderado: 10 a 2,00 y 10 a 3,00 dan 2,50; una
--    compra sin precio no mueve el promedio; la venta sale al promedio y la
--    devolución vuelve al costo con el que salió; la merma y el ajuste con
--    motivo; borrar una compra; el saldo es la suma de los movimientos; el
--    UPDATE directo de la cantidad se rechaza; los movimientos no se editan.
-- 2) Cancelar, reactivar y borrar un pedido como movimientos.
-- 3) Los libros: con el método perpetuo el día tiene su costo de ventas;
--    con el periódico, nada.
-- 4) D90 (F-326, F-327; migración 20261030040000): un ajuste que baja la
--    cantidad lleva motivo, como la merma (subir o dejarla igual, no); un
--    insumo archivado no entra en una receta, no se archiva con stock, no
--    se ajusta, y el inventario valorado deja fuera lo archivado (la misma
--    cifra que Inventario).
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
$$;
create or replace function pg_temp.mk_admin()
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'inv-admin-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
create or replace function pg_temp.item(p_name text)
returns uuid language plpgsql as $$
declare v_id uuid;
begin
  insert into public.inventory_items (name, unit, quantity, category) values (p_name, 'kg', 0, 'ci')
  returning id into v_id;
  return v_id;
end $$;
create or replace function pg_temp.buy(p_item uuid, p_name text, p_qty numeric, p_price numeric, p_at timestamptz default now())
returns uuid language plpgsql as $$
declare v_r jsonb;
begin
  v_r := public.register_purchase(jsonb_build_object('item_name', p_name, 'inventory_item_id', p_item,
           'quantity', p_qty, 'unit_price', p_price, 'unit', 'kg', 'purchased_at', p_at), true);
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'register_purchase: %', v_r;
  end if;
  return (v_r->>'purchase_id')::uuid;
end $$;
create or replace function pg_temp.qty(p_item uuid) returns numeric language sql as $$
  select quantity from public.inventory_items where id = p_item;
$$;
create or replace function pg_temp.avg(p_item uuid) returns numeric language sql as $$
  select avg_cost from public.inventory_items where id = p_item;
$$;
create or replace function pg_temp.moves(p_item uuid) returns text language sql as $$
  select string_agg(kind || ' ' || quantity || ' @' || unit_cost || ' = ' || total_cost || ' → ' || balance_after || ' / ' || avg_cost_after,
                    ' · ' order by id)
    from public.inventory_movements where inventory_item_id = p_item;
$$;

-- ---------------------------------------------------------------------
-- 1) El costo promedio ponderado y las puertas del stock
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_item  uuid;
  v_p1    uuid;
  v_p2    uuid;
  v_order uuid := gen_random_uuid();
  v_r     jsonb;
  v_sum   numeric;
  v_failed boolean := false;
begin
  perform pg_temp.as_user(v_admin);
  v_item := pg_temp.item('CI-H34 harina');
  -- Un insumo que nace vacío no tiene apertura; con stock, sí.
  if exists (select 1 from public.inventory_movements where inventory_item_id = v_item) then
    raise exception 'un insumo en 0 no debería tener movimientos';
  end if;

  v_p1 := pg_temp.buy(v_item, 'CI-H34 harina', 10, 2.00);
  if pg_temp.qty(v_item) <> 10 or pg_temp.avg(v_item) <> 2.0000 then
    raise exception 'tras 10 a 2,00: qty % avg %', pg_temp.qty(v_item), pg_temp.avg(v_item);
  end if;
  v_p2 := pg_temp.buy(v_item, 'CI-H34 harina', 10, 3.00);
  if pg_temp.qty(v_item) <> 20 or pg_temp.avg(v_item) <> 2.5000 then
    raise exception 'tras 10 a 3,00: qty % avg % (%)', pg_temp.qty(v_item), pg_temp.avg(v_item), pg_temp.moves(v_item);
  end if;
  -- Una compra sin precio entra al promedio y no lo mueve.
  perform pg_temp.buy(v_item, 'CI-H34 harina', 5, 0);
  if pg_temp.qty(v_item) <> 25 or pg_temp.avg(v_item) <> 2.5000 then
    raise exception 'tras 5 sin precio: qty % avg %', pg_temp.qty(v_item), pg_temp.avg(v_item);
  end if;
  if (select total_cost from public.inventory_movements where inventory_item_id = v_item order by id desc limit 1) <> 12.5 then
    raise exception 'la compra sin precio debió valorarse al promedio (12,50)';
  end if;

  -- La venta sale al promedio vigente; la devolución vuelve al mismo costo.
  v_r := public.inventory_apply(v_item, 'venta', -4, null, v_order, null, null, now());
  if v_r->>'ok' is distinct from 'true' or (v_r->>'unit_cost')::numeric <> 2.5 or (v_r->>'balance')::numeric <> 21 then
    raise exception 'venta: %', v_r;
  end if;
  if (select total_cost from public.inventory_movements where order_id = v_order and kind = 'venta') <> -10 then
    raise exception 'el costo de la venta debió ser −10,00';
  end if;
  -- El promedio sube entre medio y la devolución vuelve al 2,50 de la venta.
  perform pg_temp.buy(v_item, 'CI-H34 harina', 21, 4.00);
  if pg_temp.avg(v_item) <> 3.2500 then
    raise exception 'tras 21 a 4,00 el promedio debió ser 3,25 y es %', pg_temp.avg(v_item);
  end if;
  v_r := public.inventory_apply(v_item, 'devolucion', 4, null, v_order, null, 'Pedido cancelado', now());
  if (v_r->>'unit_cost')::numeric <> 2.5 or (v_r->>'balance')::numeric <> 46 then
    raise exception 'devolución: %', v_r;
  end if;
  -- 42 a 3,25 + 4 a 2,50 = 146,50 / 46 = 3,1848.
  if pg_temp.avg(v_item) <> 3.1848 then
    raise exception 'tras la devolución el promedio debió ser 3,1848 y es %', pg_temp.avg(v_item);
  end if;

  -- Merma y ajuste con motivo (adjust_stock).
  v_r := public.adjust_stock(jsonb_build_object('id', v_item, 'kind', 'merma', 'quantity', 6));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'una merma sin motivo debió rechazarse: %', v_r;
  end if;
  v_r := public.adjust_stock(jsonb_build_object('id', v_item, 'kind', 'merma', 'quantity', 6, 'reason', 'se dañó'));
  if v_r->>'ok' is distinct from 'true' or pg_temp.qty(v_item) <> 40 then
    raise exception 'merma: % qty %', v_r, pg_temp.qty(v_item);
  end if;
  v_r := public.adjust_stock(jsonb_build_object('id', v_item, 'quantity', 38, 'reason', 'conteo'));
  if (select quantity from public.inventory_movements where inventory_item_id = v_item order by id desc limit 1) <> -2
     or pg_temp.qty(v_item) <> 38 then
    raise exception 'el ajuste a 38 debió registrar −2: %', pg_temp.moves(v_item);
  end if;
  v_r := public.adjust_stock(jsonb_build_object('id', v_item, 'quantity', 38));
  if v_r->>'unchanged' is distinct from 'true' then
    raise exception 'el ajuste a la misma cantidad no mueve nada: %', v_r;
  end if;
  v_r := public.adjust_stock(jsonb_build_object('id', v_item, 'quantity', -1));
  if v_r->>'error' is distinct from 'invalid_quantity' then
    raise exception 'un ajuste negativo debió rechazarse: %', v_r;
  end if;

  -- Borrar una compra: sale al promedio con la compra anotada; si falta, hasta 0.
  v_r := public.delete_purchase(v_p2);
  if v_r->>'ok' is distinct from 'true' or pg_temp.qty(v_item) <> 28
     or (select purchase_id from public.inventory_movements where inventory_item_id = v_item order by id desc limit 1) <> v_p2 then
    raise exception 'borrar la compra 2: % qty %', v_r, pg_temp.qty(v_item);
  end if;
  v_r := public.adjust_stock(jsonb_build_object('id', v_item, 'quantity', 3, 'reason', 'conteo'));
  v_r := public.delete_purchase(v_p1);
  if v_r->>'stock_short' is distinct from 'true' or pg_temp.qty(v_item) <> 0 then
    raise exception 'borrar la compra 1 con 3 en stock debió dejar 0 y avisar: % qty %', v_r, pg_temp.qty(v_item);
  end if;

  -- El saldo es la suma de los movimientos (de este insumo y de todos).
  select sum(quantity) into v_sum from public.inventory_movements where inventory_item_id = v_item;
  if v_sum <> pg_temp.qty(v_item) then
    raise exception 'saldo % ≠ suma de movimientos %', pg_temp.qty(v_item), v_sum;
  end if;
  if exists (select 1 from public.inventory_items i
              where i.quantity <> coalesce((select sum(m.quantity) from public.inventory_movements m
                                             where m.inventory_item_id = i.id), 0)) then
    raise exception 'algún insumo tiene un saldo distinto de la suma de sus movimientos';
  end if;

  -- El UPDATE directo de la cantidad se rechaza; el de los otros campos no.
  begin
    update public.inventory_items set quantity = 99 where id = v_item;
  exception when check_violation then
    v_failed := true;
  end;
  if not v_failed then
    raise exception 'el UPDATE directo de la cantidad debió rechazarse';
  end if;
  update public.inventory_items set min_quantity = 5 where id = v_item;
  -- Los movimientos no se editan ni se borran.
  v_failed := false;
  begin
    update public.inventory_movements set quantity = 1 where inventory_item_id = v_item;
  exception when check_violation then
    v_failed := true;
  end;
  if not v_failed then
    raise exception 'los movimientos no deberían editarse';
  end if;
  v_failed := false;
  begin
    delete from public.inventory_movements where inventory_item_id = v_item;
  exception when check_violation then
    v_failed := true;
  end;
  if not v_failed then
    raise exception 'los movimientos no deberían borrarse';
  end if;
  -- Borrar el insumo se lleva su historia (la cascada pasa por la guarda).
  delete from public.inventory_items where id = v_item;
  if exists (select 1 from public.inventory_movements where inventory_item_id = v_item) then
    raise exception 'al borrar el insumo debieron irse sus movimientos';
  end if;

  -- Un insumo que nace con stock tiene su apertura; un cliente no ajusta.
  insert into public.inventory_items (name, unit, quantity, category) values ('CI-H34 sal', 'kg', 7, 'ci') returning id into v_item;
  if (select count(*) from public.inventory_movements where inventory_item_id = v_item and kind = 'apertura' and quantity = 7) <> 1 then
    raise exception 'un insumo con stock inicial debió tener su apertura';
  end if;
  perform set_config('request.jwt.claims', json_build_object('sub', gen_random_uuid(), 'role', 'authenticated')::text, true);
  v_r := public.adjust_stock(jsonb_build_object('id', v_item, 'quantity', 1, 'reason', 'x'));
  if v_r->>'error' is distinct from 'forbidden' then
    raise exception 'un cliente no debería ajustar el stock: %', v_r;
  end if;
  raise notice '✓ 1) costo promedio, compras, merma, ajuste, borrado y guardas';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) Cancelar, reactivar y borrar un pedido devuelven o vuelven a sacar
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_item  uuid;
  v_order uuid;
  v_other uuid;
  v_r     jsonb;
  v_failed boolean := false;
begin
  perform pg_temp.as_user(v_admin);
  v_item := pg_temp.item('CI-H34 queso');
  perform pg_temp.buy(v_item, 'CI-H34 queso', 10, 5.00);
  -- Lo que hace create_order: la venta y el snapshot stock_consumed.
  insert into public.orders (customer_name, order_type, status, payment_status, subtotal, total, stock_consumed)
  values ('CI H34', 'restaurante', 'nueva', 'pendiente', 1, 1, jsonb_build_object(v_item::text, 3))
  returning id into v_order;
  v_r := public.inventory_apply(v_item, 'venta', -3, null, v_order, null, null, now());
  if pg_temp.qty(v_item) <> 7 then raise exception 'venta: qty %', pg_temp.qty(v_item); end if;

  update public.orders set status = 'cancelada' where id = v_order;
  if pg_temp.qty(v_item) <> 10
     or (select stock_restored_at from public.orders where id = v_order) is null
     or (select count(*) from public.inventory_movements where order_id = v_order and kind = 'devolucion' and quantity = 3 and unit_cost = 5) <> 1 then
    raise exception 'cancelar debió devolver 3 a 5,00: %', pg_temp.moves(v_item);
  end if;
  update public.orders set status = 'nueva' where id = v_order;
  if pg_temp.qty(v_item) <> 7
     or (select stock_restored_at from public.orders where id = v_order) is not null
     or (select count(*) from public.inventory_movements where order_id = v_order and kind = 'venta') <> 2 then
    raise exception 'reactivar debió volver a sacar 3: %', pg_temp.moves(v_item);
  end if;
  -- Sin stock no se reactiva.
  update public.orders set status = 'cancelada' where id = v_order;
  v_r := public.adjust_stock(jsonb_build_object('id', v_item, 'quantity', 2, 'reason', 'conteo'));
  begin
    update public.orders set status = 'preparando' where id = v_order;
  exception when others then
    v_failed := sqlerrm like '%no alcanza el stock%';
  end;
  if not v_failed then raise exception 'reactivar sin stock debió rechazarse'; end if;
  -- Borrar un pedido activo devuelve lo descontado.
  insert into public.orders (customer_name, order_type, status, payment_status, subtotal, total, stock_consumed)
  values ('CI H34 b', 'restaurante', 'nueva', 'pendiente', 1, 1, jsonb_build_object(v_item::text, 2))
  returning id into v_other;
  v_r := public.inventory_apply(v_item, 'venta', -2, null, v_other, null, null, now());
  delete from public.orders where id = v_other;
  if pg_temp.qty(v_item) <> 2
     or (select count(*) from public.inventory_movements where order_id = v_other and kind = 'devolucion' and quantity = 2) <> 1 then
    raise exception 'borrar el pedido debió devolver 2: %', pg_temp.moves(v_item);
  end if;
  raise notice '✓ 2) cancelar, reactivar y borrar como movimientos';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) Los libros: el costo de ventas del día con el método perpetuo
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_item  uuid;
  v_order uuid := gen_random_uuid();
  v_day   date := date '2025-03-10';
  v_at    timestamptz := (v_day + time '12:00') at time zone 'America/Guayaquil';
  v_t     jsonb;
  v_cogs  numeric;
begin
  perform pg_temp.as_user(v_admin);
  update public.module_switches set enabled = true where key = 'module_contabilidad';
  update public.accounting_settings set start_date = date '2025-01-01', inventory_method = 'perpetual'
   where tenant_id = public.current_tenant_id();
  v_item := pg_temp.item('CI-H34 carne');
  -- D89 (F-317): una compra de marzo de 2025 queda fuera de la ventana de la
  -- fecha; el caso de libro la siembra como una sesión de mantenimiento.
  perform set_config('ojo.purchase_backfill', 'on', true);
  perform pg_temp.buy(v_item, 'CI-H34 carne', 10, 8.00, v_at - interval '1 day');
  perform set_config('ojo.purchase_backfill', '', true);
  perform public.inventory_apply(v_item, 'venta', -2, null, v_order, null, null, v_at);
  perform public.inventory_apply(v_item, 'merma', -1, null, null, null, 'se cayó', v_at + interval '1 hour');
  perform public.inventory_apply(v_item, 'devolucion', 1, null, v_order, null, 'Pedido cancelado', v_at + interval '2 hours');
  v_t := public.acct_source_target('inventory_day', to_char(v_day, 'YYYY-MM-DD'));
  -- 2 + 1 − 1 = 2 unidades a 8,00 = 16,00 al costo de ventas, contra el inventario.
  select (l->>'amt')::numeric into v_cogs from jsonb_array_elements(v_t->'lines') l where l->>'key' = 'cost_of_sales_food';
  if v_t->>'family' is distinct from 'inventory' or v_cogs <> 16.00
     or (select (l->>'amt')::numeric from jsonb_array_elements(v_t->'lines') l where l->>'key' = 'food_inventory') <> -16.00
     or (v_t->>'date')::date <> v_day then
    raise exception 'inventory_day perpetuo: %', v_t;
  end if;
  -- Con el método periódico no se genera nada.
  update public.accounting_settings set inventory_method = 'periodic' where tenant_id = public.current_tenant_id();
  if public.acct_source_target('inventory_day', to_char(v_day, 'YYYY-MM-DD')) is not null then
    raise exception 'con el método periódico el día no debería tener asiento';
  end if;
  -- El motor lo encuentra al generar el mes (perpetuo).
  update public.accounting_settings set inventory_method = 'perpetual' where tenant_id = public.current_tenant_id();
  v_t := public.acct_generate(jsonb_build_object('from', '2025-03-01', 'to', '2025-03-31'));
  if v_t->>'ok' is distinct from 'true' then
    raise exception 'acct_generate: %', v_t;
  end if;
  if not exists (select 1 from public.journal_source_postings sp join public.journal_entries e on e.id = sp.entry_id
                  where sp.source_type = 'inventory_day' and sp.source_id = to_char(v_day, 'YYYY-MM-DD')
                    and e.family = 'inventory' and e.status = 'draft') then
    raise exception 'el motor debió dejar el borrador del costo de ventas del %', v_day;
  end if;
  raise notice '✓ 3) el costo de ventas del día en los libros (perpetuo) y nada con el periódico';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) D90: lo que baja el stock lleva motivo; un insumo se archiva en 0,
--    no entra en recetas ni se ajusta, y no cuenta en el valor
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_item  uuid;
  v_old   uuid;
  v_dish  uuid;
  v_r     jsonb;
  v_msg   text;
  v_total numeric;
  v_items bigint;
begin
  perform pg_temp.as_user(v_admin);
  v_item := pg_temp.item('CI-D90 arroz');
  perform pg_temp.buy(v_item, 'CI-D90 arroz', 10, 2.00);

  -- a) F-326: de 10 a 4 sin motivo, o con menos de 3 letras: invalid_input y nada se mueve.
  v_r := public.adjust_stock(jsonb_build_object('id', v_item, 'quantity', 4));
  if v_r->>'error' is distinct from 'invalid_input' or pg_temp.qty(v_item) <> 10 then
    raise exception 'FALLA 4a: bajar la cantidad sin motivo debía rechazarse: % (qty %)', v_r, pg_temp.qty(v_item);
  end if;
  v_r := public.adjust_stock(jsonb_build_object('id', v_item, 'quantity', 4, 'reason', ' ok '));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA 4a: un motivo de menos de 3 letras no alcanza: %', v_r;
  end if;
  -- Con motivo: −6 en el libro, con el motivo.
  v_r := public.adjust_stock(jsonb_build_object('id', v_item, 'quantity', 4, 'reason', 'conteo del lunes'));
  if v_r->>'ok' is distinct from 'true' or pg_temp.qty(v_item) <> 4
     or (select quantity from public.inventory_movements where inventory_item_id = v_item order by id desc limit 1) <> -6
     or (select reason from public.inventory_movements where inventory_item_id = v_item order by id desc limit 1)
        is distinct from 'conteo del lunes' then
    raise exception 'FALLA 4a: con motivo, el ajuste a 4 debía registrar −6 con su motivo: % (%)', v_r, pg_temp.moves(v_item);
  end if;
  -- Subir la cantidad no pide motivo; la misma cantidad no mueve nada.
  v_r := public.adjust_stock(jsonb_build_object('id', v_item, 'quantity', 5));
  if v_r->>'ok' is distinct from 'true' or pg_temp.qty(v_item) <> 5 then
    raise exception 'FALLA 4a: subir la cantidad no pide motivo: %', v_r;
  end if;
  v_r := public.adjust_stock(jsonb_build_object('id', v_item, 'quantity', 5));
  if v_r->>'unchanged' is distinct from 'true' then
    raise exception 'FALLA 4a: la misma cantidad no mueve nada ni pide motivo: %', v_r;
  end if;
  raise notice '✓ 4a) bajar la cantidad lleva motivo (como la merma); subirla, no';

  -- b) F-327 b: con stock no se archiva (P0001 con lo que queda); en 0, sí.
  begin
    update public.inventory_items set archived_at = now() where id = v_item;
    raise exception 'FALLA 4b: archivar un insumo con stock debía rechazarse';
  exception when raise_exception then
    get stacked diagnostics v_msg = message_text;
    if v_msg not like 'Este insumo todavía tiene 5 kg:%' then raise; end if;
  end;
  v_r := public.adjust_stock(jsonb_build_object('id', v_item, 'kind', 'merma', 'quantity', 5, 'reason', 'se mojó'));
  update public.inventory_items set archived_at = now() where id = v_item;
  if v_r->>'ok' is distinct from 'true' or (select archived_at from public.inventory_items where id = v_item) is null then
    raise exception 'FALLA 4b: en 0 el insumo se archiva: %', v_r;
  end if;
  -- Archivado no se ajusta (vuelve con una compra o con «Restaurar»).
  v_r := public.adjust_stock(jsonb_build_object('id', v_item, 'quantity', 3, 'reason', 'apareció'));
  if v_r->>'error' is distinct from 'invalid_state' or pg_temp.qty(v_item) <> 0 then
    raise exception 'FALLA 4b: un insumo archivado no se ajusta: %', v_r;
  end if;
  raise notice '✓ 4b) un insumo se archiva en 0 y archivado no se ajusta';

  -- c) F-327 a: un insumo archivado no entra en una receta (el mensaje dice cuál).
  insert into public.menu_items (name, category, price, is_active)
  values ('CI-D90 plato', (select key from public.menu_categories order by sort_order limit 1), 5, true)
  returning id into v_dish;
  v_r := public.set_recipe(v_dish, 0, jsonb_build_array(jsonb_build_object('inventory_item_id', v_item, 'quantity_needed', 0.2)));
  if v_r->>'error' is distinct from 'invalid_input'
     or position('«CI-D90 arroz» está archivado' in v_r->>'message') = 0
     or exists (select 1 from public.recipes where menu_item_id = v_dish) then
    raise exception 'FALLA 4c: la receta con un insumo archivado debía rechazarse: %', v_r;
  end if;
  update public.inventory_items set archived_at = null where id = v_item;
  v_r := public.set_recipe(v_dish, 0, jsonb_build_array(jsonb_build_object('inventory_item_id', v_item, 'quantity_needed', 0.2)));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA 4c: restaurado, el insumo vuelve a entrar en la receta: %', v_r;
  end if;
  raise notice '✓ 4c) un insumo archivado no entra en una receta';

  -- d) F-327 c: el inventario valorado deja fuera lo archivado, también un
  --    archivado de antes de D90 que quedó con stock (3 a 4,00 = 12,00).
  insert into public.inventory_items (name, unit, quantity, avg_cost) values ('CI-D90 viejo', 'kg', 3, 4)
  returning id into v_old;
  set local session_replication_role = replica;
  update public.inventory_items set archived_at = now() where id = v_old;
  set local session_replication_role = origin;
  select coalesce(round(sum(i.quantity * i.avg_cost), 2), 0), count(*) into v_total, v_items
    from public.inventory_items i where i.archived_at is null;
  v_r := public.inventory_valuation();
  if (v_r->>'total')::numeric <> v_total or (v_r->>'items')::bigint <> v_items
     or exists (select 1 from jsonb_array_elements(v_r->'data') d where d->>'id' = v_old::text) then
    raise exception 'FALLA 4d: el valor debía ser el de los no archivados (% en % insumos): %',
      v_total, v_items, v_r - 'data';
  end if;
  raise notice '✓ 4d) el inventario valorado deja fuera lo archivado (% en % insumos)', v_total, v_items;
end $$;
rollback;
