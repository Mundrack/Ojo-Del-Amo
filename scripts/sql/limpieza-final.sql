-- =====================================================================
-- B10.3 · La limpieza final de la base (D4, F-53, Q-B10.1)
--
-- Define, solo para la sesión (pg_temp), el lote y su ejecución. Lo usa
-- herramientas-claude/limpieza-prod.mjs: abre una transacción, corre este
-- archivo, fija los ids exactos con set_config (local a la transacción) e
-- imprime el lote; solo con la palabra que el dueño escribe, lo borra y
-- confirma. Sin datos personales: los ids llegan desde afuera.
--
--   limpieza.pedidos     ids (coma) de los «PRUEBA Claude · domicilio N»
--   limpieza.motorizado  id del «PRUEBA Claude · motorizado»
--   limpieza.ventas_sri  ids (coma) de las ventas del SRI de pruebas (después
--                        de las pruebas del SRI real, S13)
--
-- Lo demás se reconoce por su marca: los nombres de platos traducidos cuando
-- el plato no los traduce (la regla de H10: el nombre queda en español).
--
-- F-18 (28-oct): ya no reconoce la semilla de demostración R37 (la rama B).
-- Su marca, el client_ref de sus pedidos, la puede poner cualquiera al crear
-- un pedido, y ese pedido se factura: borrarlo por la marca dejaría huérfana
-- una factura real y devolvería su stock. La nota de sus compras y gastos es
-- un texto libre. La semilla de producción la borró el vaciado total del
-- 27-oct (scripts/sql/vaciado-total.sql), que para esa vez reemplazó a este
-- archivo, y su sembrador se retiró (lo reemplaza B5, solo local).
--
-- pg_temp.limpieza_lote()            el inventario exacto: (tabla, id, motivo)
-- pg_temp.limpieza_ejecutar(palabra) borra ese lote si la palabra es LIMPIAR,
--                                    compara los conteos y deja la bitácora
-- =====================================================================

-- Los ids de una lista: solo los que tienen forma de uuid (se valida antes de castear).
create or replace function pg_temp.limpieza_ids(p_key text)
returns uuid[]
language sql stable
as $$
  select coalesce(array_agg(btrim(x)::uuid), '{}'::uuid[])
    from unnest(string_to_array(coalesce(current_setting(p_key, true), ''), ',')) x
   where btrim(x) ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$';
$$;

create or replace function pg_temp.limpieza_lote()
returns table (tabla text, id uuid, motivo text)
language sql stable
as $$
  -- A) La prueba de pedidos a domicilio del 15-oct: solo si se llaman así.
  select 'orders', o.id, 'prueba_domicilio'
    from public.orders o
   where o.id = any(pg_temp.limpieza_ids('limpieza.pedidos'))
     and o.customer_name like 'PRUEBA Claude · domicilio %'
  union all
  select 'delivery_drivers', d.id, 'prueba_domicilio'
    from public.delivery_drivers d
   where d.id = any(pg_temp.limpieza_ids('limpieza.motorizado'))
     and d.alias = 'PRUEBA Claude · motorizado'
  -- B) La semilla R37: retirada con F-18 (arriba).
  -- C) El SRI de pruebas: sus comprobantes del ambiente de pruebas y las ventas.
  union all
  select 'electronic_invoices', i.id, 'sri_pruebas'
    from public.electronic_invoices i
   where i.order_id = any(pg_temp.limpieza_ids('limpieza.ventas_sri')) and i.environment = 1
  union all
  select 'orders', o.id, 'sri_pruebas'
    from public.orders o
   where o.id = any(pg_temp.limpieza_ids('limpieza.ventas_sri'))
     and not exists (select 1 from public.electronic_invoices i where i.order_id = o.id and i.environment = 2)
  -- D) Los nombres traducidos de los platos que no traducen su nombre.
  union all
  select 'menu_items_nombre', m.id, 'nombre_traducido'
    from public.menu_items m
   where not m.translate_name
     and (exists (select 1 from jsonb_each(coalesce(m.translations, '{}'::jsonb)) t
                   where jsonb_typeof(t.value) = 'object' and t.value ? 'name')
          or exists (select 1 from jsonb_each(coalesce(m.translations_auto, '{}'::jsonb)) t
                      where jsonb_typeof(t.value) = 'object' and t.value ? 'name'));
$$;

-- Quita la clave name de cada idioma de unas traducciones.
create or replace function pg_temp.limpieza_sin_nombre(p jsonb)
returns jsonb
language sql immutable
as $$
  select coalesce(jsonb_object_agg(t.key, case when jsonb_typeof(t.value) = 'object'
                                               then t.value - 'name' else t.value end), '{}'::jsonb)
    from jsonb_each(coalesce(p, '{}'::jsonb)) t;
$$;

create or replace function pg_temp.limpieza_ejecutar(p_palabra text)
returns jsonb
language plpgsql
as $$
declare
  c_palabra constant text := 'LIMPIAR';
  v_plan  jsonb;
  v_done  jsonb := '{}'::jsonb;
  v_n     int;
  v_queue int;
begin
  if p_palabra is distinct from c_palabra then
    raise exception 'La palabra de confirmación no coincide: no se borra nada.';
  end if;
  create temp table limpieza_fija on commit drop as select * from pg_temp.limpieza_lote();
  select coalesce(jsonb_object_agg(t, n), '{}'::jsonb) into v_plan
    from (select tabla as t, count(*) as n from limpieza_fija group by 1) x;

  -- Las capturas de esos pedidos, a la cola de borrado del bucket.
  insert into public.receipt_cleanup_queue (path, reason)
  select public.receipt_path(o.payment_receipt_url), 'limpieza_final'
    from public.orders o
   where o.id in (select f.id from limpieza_fija f where f.tabla = 'orders')
     and public.receipt_path(o.payment_receipt_url) is not null
  on conflict (path) do nothing;
  get diagnostics v_queue = row_count;

  delete from public.electronic_invoices
   where id in (select f.id from limpieza_fija f where f.tabla = 'electronic_invoices');
  get diagnostics v_n = row_count;
  v_done := v_done || jsonb_build_object('electronic_invoices', v_n);

  -- (Las compras y los gastos solo entraban por la rama B, retirada con F-18.)

  -- Los pedidos (el disparador devuelve su stock; la entrega se va con ellos).
  delete from public.orders where id in (select f.id from limpieza_fija f where f.tabla = 'orders');
  get diagnostics v_n = row_count;
  v_done := v_done || jsonb_build_object('orders', v_n);

  delete from public.delivery_drivers where id in (select f.id from limpieza_fija f where f.tabla = 'delivery_drivers');
  get diagnostics v_n = row_count;
  v_done := v_done || jsonb_build_object('delivery_drivers', v_n);

  update public.menu_items
     set translations = pg_temp.limpieza_sin_nombre(translations),
         translations_auto = pg_temp.limpieza_sin_nombre(translations_auto)
   where id in (select f.id from limpieza_fija f where f.tabla = 'menu_items_nombre');
  get diagnostics v_n = row_count;
  v_done := v_done || jsonb_build_object('menu_items_nombre', v_n);

  -- Lo hecho tiene que ser exactamente el lote.
  if (select coalesce(jsonb_object_agg(k, v), '{}'::jsonb) from jsonb_each(v_done) d(k, v) where v <> '0'::jsonb)
     is distinct from v_plan then
    raise exception 'Los conteos no coinciden con el lote (plan %, hecho %): no se borra nada.', v_plan, v_done;
  end if;
  perform public.log_audit('database.final_cleanup', 'database', null,
    jsonb_build_object('plan', v_plan, 'receipts_queued', v_queue));
  return jsonb_build_object('ok', true, 'done', v_done, 'receipts_queued', v_queue);
end $$;
