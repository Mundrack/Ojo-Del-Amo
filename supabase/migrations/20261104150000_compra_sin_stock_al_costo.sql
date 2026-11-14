-- =====================================================================
-- D120 · Con el inventario perpetuo, solo la compra que sumó al stock entra
-- al inventario de los libros (frente «Contabilidad e inventario con la
-- carta real», lote 6, 4-nov-2026).
--
-- acct_purchase_target v2 (20261016110000), y la v3 de D117 que la sigue,
-- mandaban a «Inventario de alimentos y bebidas» (food_inventory, 1.1.06)
-- toda compra ligada a un insumo con el método perpetuo, aunque no hubiera
-- sumado al stock. «Nueva compra» deja elegir el insumo y desmarcar
-- «Sumar automáticamente al inventario», y register_purchase guarda el
-- insumo sin moverlo (stock_applied = false; D89). Ese monto se quedaba en
-- el activo para siempre: el costo de ventas del día
-- (acct_inventory_day_target) solo saca lo que salió del stock. Finanzas,
-- en cambio, lo cuenta como gasto
-- (finance_pnl, «Compras no inventariadas»: stock_applied ≠ true; docs/38
-- §2), así que los libros y Finanzas no coincidían en el costo.
--
-- acct_purchase_target v4: la v3 de D117 (20261104125000: la compra en su
-- sucursal y en la entidad de esa sucursal) con un solo cambio,
-- food_inventory solo si la compra sumó al stock (stock_applied is true).
-- Al integrar el lote 6 se armó sobre la v3 con una fusión a tres vías,
-- con la v2 como base, como manda D84 (D121): una copia de la v2 aplicada
-- después habría deshecho la v3 en la base. Lo demás sigue al costo de
-- alimentos (cost_of_sales_food, 5.1.01) o a la cuenta elegida. Las
-- compras anteriores a H05 (stock_applied NULL) cuentan como no sumadas,
-- igual que en Finanzas. Lo ya aprobado no se toca: la reclasificación
-- (5.1.01 al debe y 1.1.06 al haber) nace en borrador en la siguiente
-- generación que cubra el día de la compra o el de su registro (al generar
-- ese mes desde Contabilidad o al cerrarlo; la tarea diaria solo mira los
-- días recientes), con la fecha de la compra, o el primer día abierto con
-- su aviso si ese mes ya cerró, generando ese rango a mano
-- (acct_sync_source v2, D102). Antes de aplicarla en producción, la
-- consulta de solo lectura de D120 (docs/09) dice qué meses generar.
--
-- Idempotente (create or replace) y no destructiva: no cambia datos. En la
-- base local del dueño no cambia ningún asiento (0 compras, 4-nov).
-- =====================================================================

create or replace function public.acct_purchase_target(p_id uuid)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_p      public.purchases%rowtype;
  v_branch uuid := public.default_branch_id();
  v_entity uuid := (select b.legal_entity_id from public.branches b where b.id = public.default_branch_id());
  v_method text;
  v_class  uuid;
  v_key    text;
  v_lines  jsonb := '[]'::jsonb;
begin
  select * into v_p from public.purchases where id = p_id;
  -- R6b-2: una compra anulada es como una borrada: si quedó en los libros,
  -- acct_source_target la revierte con lo guardado.
  if not found or v_p.voided_at is not null then
    return null;
  end if;
  -- D117: la compra se asienta en su sucursal y en la entidad de esa sucursal.
  v_branch := coalesce(v_p.branch_id, public.default_branch_id());
  v_entity := (select b.legal_entity_id from public.branches b where b.id = v_branch);
  v_method := coalesce(
    (select sp.state->>'method' from public.journal_source_postings sp
       join public.journal_entries e on e.id = sp.entry_id and e.status = 'posted'
      where sp.source_type = 'purchase' and sp.source_id = p_id::text order by sp.revision limit 1),
    (select inventory_method from public.accounting_settings where tenant_id = public.current_tenant_id()),
    'periodic');
  v_class := public.acct_source_account('purchase', p_id);
  -- D120: al inventario solo lo que sumó al stock (lo que el costo de ventas
  -- del día saca después); ligada a un insumo sin sumar, es costo, como en
  -- Finanzas.
  v_key := case when v_class is not null then 'account:' || v_class
                when v_method = 'perpetual' and v_p.inventory_item_id is not null and v_p.stock_applied is true
                  then 'food_inventory'
                else 'cost_of_sales_food' end;
  if v_p.scope = 'restaurante' and coalesce(v_p.total, 0) > 0 then
    v_lines := jsonb_build_array(
      jsonb_build_object('key', v_key, 'branch_id', v_branch, 'amt', v_p.total),
      jsonb_build_object('key', 'purchases_clearing', 'branch_id', v_branch, 'amt', -v_p.total));
  end if;
  return jsonb_build_object('entity', v_entity, 'branch', v_branch, 'family', 'purchases', 'group', 'purchases:' || v_branch,
    'memo', 'Compras del restaurante del {date}',
    'date', (v_p.purchased_at at time zone 'America/Guayaquil')::date, 'change_date', null,
    'lines', v_lines,
    'state', jsonb_build_object('item', left(v_p.item_name, 140), 'total', v_p.total, 'method', v_method));
end $$;
revoke all on function public.acct_purchase_target(uuid) from public, anon, authenticated;
comment on function public.acct_purchase_target(uuid) is
  'G16b v4 (D117 y D120, 4-nov; armada sobre la v3 de D117 por D121): lo que una compra del restaurante debería tener en los libros: la cuenta elegida; si no, con el método perpetuo y la compra sumada al stock (stock_applied), «Inventario de alimentos y bebidas»; si no, el costo de alimentos (como Finanzas: lo que no entró al stock es gasto); contra «Compras por conciliar». Desde D117, en la sucursal de la compra y en la entidad legal de esa sucursal (antes, siempre la principal). Una compra anulada devuelve null (R6b-2). Interna.';
