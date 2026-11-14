-- =====================================================================
-- La compra sugerida de lo que se cuenta por piezas es entera (D109;
-- migración 20261103120000, `inventory_coverage_rows` v4) · pruebas como
-- postgres (CI). Todo va en una transacción que se deshace: no deja filas.
--
-- Con 1 semana, 2 días de reposición y 5 de margen (horizonte de 14 días),
-- cada insumo de prueba gastó 3 ayer: demanda 3/7 al día y faltan
-- 3/7 × 14 + mínimo − stock.
-- 1) Por piezas (unidad, botella, paquete, docena), entero hacia arriba:
--    stock 0,4 → 5,6 → 6; 2,5 → 3,5 → 4; 5,9 → 0,1 → 1; 1,25 → 4,75 → 5.
-- 2) Lo que se pesa o se mide (kg) y una unidad que no es de conteo («u»)
--    siguen con tres decimales: 5,6.
-- 3) El ruido de la división no suma una pieza: con stock 0, 3/7 × 14 da
--    6,00000000000000000002 en numeric y la compra es 6, no 7.
-- 4) Lo que alcanza no se compra (0), y la función sigue interna: ni anon
--    ni authenticated la ejecutan.
-- =====================================================================
\set ON_ERROR_STOP on

begin;

do $$
declare
  v_consumed jsonb := '{}'::jsonb;
  v_expected jsonb := '{}'::jsonb;
  v_id uuid;
  v_case record;
  r record;
  v_seen integer := 0;
begin
  update public.app_settings set value = '2'::jsonb where key = 'purchase_lead_days';
  update public.app_settings set value = '5'::jsonb where key = 'purchase_safety_days';

  for v_case in
    select * from (values
      ('unidad', 0.4::numeric, 6::numeric),
      ('botella', 2.5, 4),
      ('paquete', 5.9, 1),
      ('docena', 1.25, 5),
      ('kg', 0.4, 5.6),
      ('u', 0.4, 5.6),
      ('unidad', 0, 6),
      ('kg', 0, 6),
      ('unidad', 10, 0)
    ) as c(unit, stock, expected)
  loop
    insert into public.inventory_items (name, unit, quantity)
    values (format('PRUEBA D109 %s %s', v_case.unit, v_case.stock), v_case.unit, v_case.stock)
    returning id into v_id;
    v_consumed := v_consumed || jsonb_build_object(v_id::text, 3);
    v_expected := v_expected || jsonb_build_object(v_id::text, v_case.expected);
  end loop;

  insert into public.orders (customer_name, order_type, status, payment_status, payment_method,
                             subtotal, total, table_number, stock_consumed, created_at)
  values ('PRUEBA D109', 'restaurante', 'entregado', 'pagada', 'efectivo',
          1, 1, 1, v_consumed, now() - interval '1 day');

  for r in
    select c.*, i.name
      from public.inventory_coverage_rows(1) c
      join public.inventory_items i on i.id = c.inventory_item_id
     where v_expected ? c.inventory_item_id::text
  loop
    v_seen := v_seen + 1;
    if r.daily_demand <> round(3::numeric / 7, 3) then
      raise exception 'FALLA 0: la demanda de % no es 3/7: %', r.name, row_to_json(r);
    end if;
    if r.suggested_qty <> (v_expected ->> r.inventory_item_id::text)::numeric then
      raise exception 'FALLA 1-4: % sugiere % y debía %', r.name, r.suggested_qty,
        v_expected ->> r.inventory_item_id::text;
    end if;
  end loop;
  if v_seen <> 9 then
    raise exception 'FALLA: salieron % de los nueve insumos de prueba', v_seen;
  end if;

  if has_function_privilege('anon', 'public.inventory_coverage_rows(integer)', 'execute')
     or has_function_privilege('authenticated', 'public.inventory_coverage_rows(integer)', 'execute') then
    raise exception 'FALLA 4: la función es interna';
  end if;

  raise notice 'OK D109: por piezas, entero hacia arriba (6, 4, 1, 5); kg y «u» con tres decimales (5,6); sin pieza de más por el ruido (6); lo que alcanza, 0; interna';
end $$;

rollback;
