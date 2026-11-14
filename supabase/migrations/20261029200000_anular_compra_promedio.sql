-- =====================================================================
-- Anular una compra deshace también su aporte al costo promedio (D58;
-- F-316 y el comentario SQL de void_purchase de F-363; 29-oct).
--
-- Hasta aquí `void_purchase` sacaba el stock con `inventory_apply(item,
-- 'compra', -cantidad, null, …)`, y en toda salida `inventory_apply` deja el
-- costo y el promedio como estaban: el promedio que había movido la compra
-- anulada se quedaba. El caso típico de anular es un precio mal escrito: 10 kg
-- a 1,00 más una compra de 10 kg escrita a 30,00 dan un promedio de 15,50;
-- anulada la compra, el promedio seguía en 15,50 y los 10 kg valían 155,00
-- en vez de 10,00 (sonda `modulos-inventario-gerencia-2.sql`, paso f3), y el
-- costo de ventas de lo que se vendiera después salía inflado.
--
-- Qué cambia (las firmas y los permisos de cada función, igual):
-- 1) `inventory_apply` v3 = v2 (20261016050000) con una rama nueva en las
--    salidas: una salida de tipo `compra` con un costo mayor que 0 (solo la
--    manda `void_purchase`; verificado: ninguna otra función ni prueba pasa
--    una `compra` en negativo con costo) sale a ese costo y deja el promedio
--    en (saldo × promedio − q × precio) / (saldo − q), con piso 0. Con saldo
--    0 el promedio no cambia (no queda nada que valorar). Con costo nulo o 0
--    sigue como antes, igual que la entrada: una compra a 0 no movió el
--    promedio al entrar, así que anularla tampoco lo mueve. Las demás salidas
--    (ventas, mermas, ajustes, cortesías) no cambian.
-- 2) `void_purchase` v3 = v2 (20261027130000) con el precio de la compra
--    (`v_p.unit_price`) como costo de esa salida, y su comentario al día.
--
-- Si parte del insumo ya se usó al promedio inflado, el costo de ventas de
-- esos días ya se llevó la diferencia: el saldo que queda puede valer menos
-- que su costo real, y si la cuenta da negativa el promedio queda en 0 (el
-- piso). El movimiento de la anulación muestra el valor que se deshace (q ×
-- precio de la compra); no es costo de ventas (F-51: `finance_pnl` y
-- `acct_inventory_day_target` no cuentan las `compra`).
--
-- Idempotente (create or replace, comment on) y no destructiva: no cambia
-- ninguna fila existente; vale para las anulaciones que vengan.
-- =====================================================================

-- 1) inventory_apply v3: la salida de una compra anulada deshace su promedio.
create or replace function public.inventory_apply(
  p_item uuid, p_kind text, p_qty numeric, p_unit_cost numeric default null,
  p_order uuid default null, p_purchase uuid default null, p_reason text default null,
  p_at timestamptz default now())
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_it      public.inventory_items%rowtype;
  v_qty     numeric := round(coalesce(p_qty, 0), 3);
  v_cost    numeric;
  v_bal     numeric;
  v_avg     numeric;
  v_id      bigint;
begin
  if p_kind not in ('compra', 'venta', 'ajuste', 'merma', 'devolucion', 'apertura', 'cortesia') or v_qty = 0 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Movimiento de inventario no válido.');
  end if;
  select * into v_it from public.inventory_items where id = p_item for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese insumo ya no existe en el inventario.');
  end if;
  v_bal := round(coalesce(v_it.quantity, 0) + v_qty, 3);
  if v_bal < 0 then
    return jsonb_build_object('ok', false, 'error', 'out_of_stock', 'ingredient', v_it.name,
      'available', v_it.quantity, 'needed', -v_qty,
      'message', 'No alcanza el stock de ' || v_it.name || ' (hay ' || coalesce(v_it.quantity, 0)::text || ').');
  end if;
  if v_qty > 0 then
    if p_kind = 'devolucion' and p_order is not null then
      v_cost := coalesce(p_unit_cost,
        (select m.unit_cost from public.inventory_movements m
          where m.order_id = p_order and m.inventory_item_id = p_item and m.kind = 'venta'
          order by m.id desc limit 1),
        v_it.avg_cost);
    else
      -- Sin costo conocido (o en 0), la entrada no mueve el promedio.
      v_cost := coalesce(nullif(round(p_unit_cost, 4), 0), v_it.avg_cost);
    end if;
    v_avg := case when coalesce(v_it.quantity, 0) > 0 and v_bal > 0
                  then round((coalesce(v_it.quantity, 0) * v_it.avg_cost + v_qty * v_cost) / v_bal, 4)
                  else v_cost end;
  elsif p_kind = 'compra' and nullif(round(p_unit_cost, 4), 0) is not null then
    -- D58 (F-316): anular una compra (void_purchase) saca lo que entró a su
    -- precio y le quita su aporte al promedio, con piso 0; con saldo 0 el
    -- promedio no cambia. Con costo nulo o 0, como la entrada: no lo mueve.
    v_cost := round(p_unit_cost, 4);
    v_avg := case when v_bal > 0
                  then greatest(round((coalesce(v_it.quantity, 0) * v_it.avg_cost + v_qty * v_cost) / v_bal, 4), 0)
                  else v_it.avg_cost end;
  else
    v_cost := v_it.avg_cost;
    v_avg := v_it.avg_cost;
  end if;
  perform set_config('ojo.stock_move', 'on', true);
  update public.inventory_items set quantity = v_bal, avg_cost = v_avg, updated_at = now() where id = p_item;
  perform set_config('ojo.stock_move', 'off', true);
  insert into public.inventory_movements (tenant_id, inventory_item_id, kind, quantity, unit_cost, total_cost,
    balance_after, avg_cost_after, purchase_id, order_id, reason, actor, at)
  values (public.current_tenant_id(), p_item, p_kind, v_qty, v_cost, round(v_qty * v_cost, 4), v_bal, v_avg,
    p_purchase, p_order, nullif(left(btrim(coalesce(p_reason, '')), 300), ''), auth.uid(), coalesce(p_at, now()))
  returning id into v_id;
  return jsonb_build_object('ok', true, 'movement_id', v_id, 'balance', v_bal, 'avg_cost', v_avg, 'unit_cost', v_cost);
end $$;
revoke all on function public.inventory_apply(uuid, text, numeric, numeric, uuid, uuid, text, timestamptz) from public, anon, authenticated;

-- 2) void_purchase v3: el stock sale al precio de la compra.
create or replace function public.void_purchase(p_purchase_id uuid, p_reason text)
returns jsonb
language plpgsql security definer
set search_path = public
as $fn$
declare
  c_reason_min constant int := 3;
  c_reason_max constant int := 300;
  v_reason   text := nullif(btrim(coalesce(p_reason, '')), '');
  v_p        public.purchases%rowtype;
  v_stock    numeric;
  v_short    boolean := false;
  v_adjusted boolean := false;
  v_message  text;
  v_move     jsonb;
begin
  -- DR34 (B9.1): el dueño, o quien administra los gastos o lleva el
  -- inventario, las del local (las del hogar son del dueño).
  if not (public.is_admin()
          or public.has_tenant_permission('expenses.manage')
          or public.has_tenant_permission('inventory.manage')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño o quien administra los gastos anula compras.');
  end if;
  if p_purchase_id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta la compra que se quiere anular.');
  end if;
  if v_reason is null or char_length(v_reason) not between c_reason_min and c_reason_max then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe el motivo (de 3 a 300 caracteres).');
  end if;

  select * into v_p from public.purchases where id = p_purchase_id for update;
  if not found or (v_p.scope = 'hogar' and not public.is_admin()) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'La compra ya no existe.');
  end if;
  if v_p.voided_at is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Esa compra ya está anulada.');
  end if;

  if v_p.scope = 'restaurante' and v_p.stock_applied is true and v_p.inventory_item_id is not null then
    select quantity into v_stock from public.inventory_items where id = v_p.inventory_item_id for update;
    if found then
      -- Si parte del insumo ya se usó, el stock no baja de cero. Sale como una
      -- compra en negativo (F-51): no es costo ni merma, es deshacer la entrada.
      -- D58 (F-316): al precio de la compra, para deshacer también su aporte
      -- al costo promedio.
      v_short := v_stock < v_p.quantity;
      if least(v_stock, v_p.quantity) > 0 then
        v_move := public.inventory_apply(v_p.inventory_item_id, 'compra', -least(v_stock, v_p.quantity), v_p.unit_price, null,
                    v_p.id, 'Compra anulada: ' || left(v_p.item_name, 80), now());
        if coalesce(v_move->>'ok', 'false') <> 'true' then
          raise exception 'inventory_apply: %', v_move->>'message';
        end if;
      end if;
      v_adjusted := true;
    end if;
  end if;

  update public.purchases set voided_at = now(), voided_by = auth.uid(), void_reason = v_reason
   where id = p_purchase_id;
  insert into public.audit_log (tenant_id, actor, action, target_type, target_id, detail)
  values (public.current_tenant_id(), auth.uid(), 'purchases.voided', 'purchases', p_purchase_id::text,
          jsonb_build_object('name', left(v_p.item_name, 120), 'quantity', v_p.quantity, 'unit', v_p.unit,
                             'total', v_p.total, 'scope', v_p.scope, 'stock_adjusted', v_adjusted,
                             'reason', v_reason));

  v_message := case
    when v_short then 'Compra anulada. Parte de ese insumo ya se había usado: el stock quedó en 0.'
    when v_adjusted then 'Compra anulada y stock devuelto.'
    when v_p.scope = 'restaurante' and v_p.stock_applied is null
      then 'Compra anulada. Es anterior al control de stock por compra: revisa a mano el inventario de ese insumo.'
    else 'Compra anulada.'
  end;
  return jsonb_build_object('ok', true, 'stock_adjusted', v_adjusted, 'stock_short', v_short, 'message', v_message);
exception when others then
  raise warning 'void_purchase falló: % / %', sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error', 'message', 'No se pudo anular la compra.');
end;
$fn$;
revoke all on function public.void_purchase(uuid, text) from public, anon, authenticated;
grant execute on function public.void_purchase(uuid, text) to authenticated;
comment on function public.void_purchase(uuid, text) is
  'R6b-2: anula una compra con su motivo (no se borra): devuelve su stock como compra en negativo (F-51), al precio de la compra, y deshace su aporte al costo promedio (D58; con piso 0, y sin cambiarlo si no queda stock); sale de Finanzas y el motor contable la revierte. El dueño o quien tiene expenses.manage o inventory.manage (DR34); el hogar, solo el dueño. Deja «purchases.voided» en la bitácora con el scope de la compra.';
