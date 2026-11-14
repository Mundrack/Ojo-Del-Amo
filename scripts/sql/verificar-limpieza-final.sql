-- =====================================================================
-- B10.3 · La limpieza final (scripts/sql/limpieza-final.sql) · pruebas como
-- postgres (CI). El bloque va en una transacción que se deshace.
--
-- Con filas sintéticas que llevan las mismas marcas:
-- 1) El lote trae exactamente lo marcado: el pedido de la lista que se llama
--    «PRUEBA Claude · domicilio N» (no uno de la lista con otro nombre), el
--    motorizado y el plato con el nombre traducido; nada más. Desde F-18, un
--    pedido con la marca de la semilla R37 y una compra y un gasto con su
--    nota ya no entran.
-- 2) Con otra palabra no borra nada.
-- 3) Con LIMPIAR borra el lote: la captura va a la cola, el nombre traducido
--    se quita y lo demás queda, también el pedido con la marca de la semilla,
--    la compra con su nota (sin tocar el stock) y el gasto con su nota.
-- =====================================================================
\set ON_ERROR_STOP on
\ir limpieza-final.sql

begin;
do $$
declare
  -- F-18 (docs/41): «quitar de la base la exención de la semilla R37 y
  -- retirar su sembrador; B5 (demo:operacion) la reemplaza». La limpieza
  -- borraba lo que llevaba la marca y la nota de la semilla (la rama B); la
  -- marca la puede poner cualquiera al crear un pedido, y ese pedido se
  -- factura. Ahora la marca y la nota son el control: no borran nada.
  c_note     constant text := 'Dato de demostración · se borra con npm run demo:borrar';
  v_test     uuid := gen_random_uuid();
  v_other    uuid := gen_random_uuid();
  v_demo     uuid;
  v_normal   uuid;
  v_driver   uuid;
  v_item     uuid;
  v_buy_demo uuid;
  v_exp      uuid;
  v_dish     uuid;
  v_path     text := '2026-10-15/' || replace(gen_random_uuid()::text, '-', '') || '.png';
  v_lote     jsonb;
  v_r        jsonb;
  v_failed   boolean := false;
begin
  insert into public.orders (id, customer_name, order_type, payment_method, status, subtotal, total, payment_receipt_url)
  values (v_test, 'PRUEBA Claude · domicilio 1', 'para_llevar', 'transferencia', 'nueva', 10, 10,
          public.app_storage_host() || '/storage/v1/object/public/payment-receipts/' || v_path),
         (v_other, 'Cliente de verdad', 'para_llevar', 'efectivo', 'nueva', 10, 10, null);
  insert into public.orders (customer_name, order_type, payment_method, status, subtotal, total, client_ref)
  values ('Cliente con la marca de la semilla', 'para_llevar', 'efectivo', 'nueva', 5, 5,
          'de300000-d3a0-4000-8000-000000000123')
  returning id into v_demo;
  insert into public.orders (customer_name, order_type, payment_method, status, subtotal, total, client_ref)
  values ('Cliente normal', 'para_llevar', 'efectivo', 'nueva', 5, 5, gen_random_uuid())
  returning id into v_normal;
  insert into public.delivery_drivers (alias, phone) values ('PRUEBA Claude · motorizado', '0999999999')
  returning id into v_driver;
  insert into public.inventory_items (name, unit, quantity) values ('PRUEBA limpieza insumo', 'kg', 10)
  returning id into v_item;
  insert into public.purchases (item_name, inventory_item_id, quantity, unit, unit_price, scope, stock_applied, notes)
  values ('PRUEBA insumo con la nota', v_item, 4, 'kg', 1, 'restaurante', true, c_note) returning id into v_buy_demo;
  insert into public.expenses (scope, name, amount, notes) values ('restaurante', 'PRUEBA gasto con la nota', 10, c_note)
  returning id into v_exp;
  insert into public.menu_items (name, category, price, is_active, translate_name, translations)
  values ('PRUEBA plato limpieza', (select category from public.menu_items order by id limit 1), 5, false, false,
          '{"en": {"name": "Cleanup dish", "description": "A dish"}}'::jsonb)
  returning id into v_dish;

  perform set_config('limpieza.pedidos', v_test || ',' || v_other || ',no-es-un-uuid', true);
  perform set_config('limpieza.motorizado', v_driver::text, true);

  -- 1) El lote, exacto: ni la marca de la semilla ni su nota entran (F-18).
  select coalesce(jsonb_agg(jsonb_build_array(l.tabla, l.id) order by l.tabla, l.id), '[]'::jsonb) into v_lote
    from pg_temp.limpieza_lote() l
   where l.id in (v_test, v_other, v_demo, v_normal, v_driver, v_buy_demo, v_exp, v_dish);
  if v_lote is distinct from (select jsonb_agg(x order by x->>0, x->>1) from jsonb_array_elements(jsonb_build_array(
        jsonb_build_array('orders', v_test), jsonb_build_array('delivery_drivers', v_driver),
        jsonb_build_array('menu_items_nombre', v_dish))) x) then
    raise exception 'FALLA 1: el lote no es exactamente lo marcado: %', v_lote;
  end if;
  raise notice 'OK 1: el lote trae exactamente lo marcado y nada más (ni la marca ni la nota de la semilla)';

  -- 2) Otra palabra: nada.
  begin
    perform pg_temp.limpieza_ejecutar('limpiar');
  exception when others then
    v_failed := true;
  end;
  if not v_failed or not exists (select 1 from public.orders where id = v_test) then
    raise exception 'FALLA 2: con otra palabra no debía borrar nada';
  end if;
  raise notice 'OK 2: con otra palabra no borra nada';

  -- 3) LIMPIAR. (Lo de otras pruebas que tenga las mismas marcas también entra.)
  v_r := pg_temp.limpieza_ejecutar('LIMPIAR');
  if v_r->>'ok' is distinct from 'true'
     or exists (select 1 from public.orders where id = v_test)
     or not exists (select 1 from public.orders where id = v_other)
     or not exists (select 1 from public.orders where id = v_normal)
     or not exists (select 1 from public.orders where id = v_demo)
     or exists (select 1 from public.delivery_drivers where id = v_driver)
     or not exists (select 1 from public.purchases where id = v_buy_demo)
     or not exists (select 1 from public.expenses where id = v_exp)
     or (select quantity from public.inventory_items where id = v_item) <> 10
     or (select translations from public.menu_items where id = v_dish) <> '{"en": {"description": "A dish"}}'::jsonb
     or not exists (select 1 from public.receipt_cleanup_queue where path = v_path and reason = 'limpieza_final')
     or not exists (select 1 from public.audit_log where action = 'database.final_cleanup') then
    raise exception 'FALLA 3: LIMPIAR debía borrar el lote y dejar lo demás: %', v_r;
  end if;
  raise notice 'OK 3: LIMPIAR borra el lote, encola la captura y deja lo demás (la marca y la nota de la semilla, con su stock)';
end $$;
rollback;
