-- =====================================================================
-- La Carta y los Gastos con permisos (B9.1 del plan de cierre, DR34,
-- segunda parte).
--
-- La primera parte (20261027120000) abrió Finanzas e Inventario según la
-- tabla de docs/25 §6.2. Ningún rol del sistema administra la carta ni los
-- gastos, pero sus permisos existían para los roles propios de cada
-- negocio y no abrían nada:
--
-- * La carta (menu.manage): policies para ver, crear y cambiar platos,
--   cambiar categorías, ver los componentes apagados, las fotos del bucket
--   menu-images y los insumos (sus componentes). El impuesto de un plato es
--   de Facturación y sigue del dueño, con su reautenticación fuerte.
-- * Los gastos del local (expenses.manage): end_expense, void_expense,
--   register_purchase y void_purchase lo aceptan (las compras, también
--   inventory.manage); el alta directa de un gasto, por policy; y
--   daily_points (la suma de las compras del mes). El hogar (gastos y
--   compras) sigue siendo del dueño: para los demás no existe.
--
-- Marketing sigue del dueño (gasta la IA y analiza a los clientes; la
-- tabla no lo da a nadie). CREATE OR REPLACE conserva los permisos de cada
-- función (se repiten tal cual).
--
-- Idempotente y no destructiva.
-- =====================================================================


-- register_purchase
create or replace function public.register_purchase(p jsonb, p_apply_stock boolean default true)
returns jsonb
language plpgsql security definer
set search_path = public
as $fn$
declare
  v_name   text;
  v_unit   text;
  v_qty    numeric;
  v_price  numeric;
  v_at     timestamptz;
  v_inv    uuid;
  v_pid    uuid;
  v_scope  text;
  v_apply  boolean;
  v_move   jsonb;
begin
  -- DR34 (B9.1): el dueño, o quien administra los gastos o lleva el
  -- inventario, las del local (las del hogar son del dueño).
  if not (public.is_admin()
          or public.has_tenant_permission('expenses.manage')
          or public.has_tenant_permission('inventory.manage')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño o quien administra los gastos registra compras.');
  end if;

  v_name  := nullif(trim(coalesce(p->>'item_name', '')), '');
  v_unit  := coalesce(nullif(trim(coalesce(p->>'unit', '')), ''), 'unidad');
  v_qty   := public.try_numeric(p->>'quantity');
  v_price := coalesce(public.try_numeric(p->>'unit_price'), 0);
  v_at    := coalesce(public.try_timestamptz(p->>'purchased_at'), now());
  v_inv   := public.try_uuid(p->>'inventory_item_id');
  v_scope := coalesce(nullif(trim(coalesce(p->>'scope', '')), ''), 'restaurante');

  if v_scope not in ('restaurante', 'hogar') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'La compra es del restaurante o del hogar.');
  end if;
  if v_scope = 'hogar' and not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Las compras del hogar las registra el dueño.');
  end if;
  if v_name is null or char_length(v_name) > 120 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El nombre del producto es obligatorio (máx. 120).');
  end if;
  if v_qty is null or v_qty <= 0 then
    return jsonb_build_object('ok', false, 'error', 'invalid_quantity', 'message', 'La cantidad debe ser mayor que cero.');
  end if;
  if v_price < 0 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El precio no puede ser negativo.');
  end if;
  if char_length(coalesce(p->>'notes', '')) > 500 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Las notas no pueden pasar de 500 caracteres.');
  end if;

  -- Una compra del hogar nunca toca el inventario del restaurante.
  v_apply := coalesce(p_apply_stock, false) and v_scope = 'restaurante';
  if v_scope = 'hogar' then
    v_inv := null;
  end if;

  if v_apply then
    if v_inv is null then
      select id into v_inv from public.inventory_items where name = v_name;
    end if;
    if v_inv is not null and not exists (select 1 from public.inventory_items where id = v_inv) then
      return jsonb_build_object('ok', false, 'error', 'invalid_items', 'message', 'El ítem de inventario ya no existe.');
    end if;
    -- R6b: comprar un insumo archivado lo vuelve a la lista.
    update public.inventory_items set archived_at = null where id = v_inv and archived_at is not null;
    if v_inv is null then
      -- Nace vacío: la compra es su primer movimiento.
      insert into public.inventory_items (name, unit, quantity, category)
      values (v_name, v_unit, 0, 'otros')
      returning id into v_inv;
    end if;
  end if;

  insert into public.purchases (item_name, inventory_item_id, quantity, unit, unit_price, purchased_at, notes, scope, stock_applied)
  values (v_name, v_inv, v_qty, v_unit, v_price, v_at, nullif(trim(coalesce(p->>'notes', '')), ''),
          v_scope::public.expense_scope, v_apply)
  returning id into v_pid;

  if v_apply then
    -- H34: la entrada al precio de la compra (si es 0, no mueve el promedio).
    v_move := public.inventory_apply(v_inv, 'compra', v_qty, v_price, null, v_pid, null, v_at);
    if coalesce(v_move->>'ok', 'false') <> 'true' then
      raise exception 'inventory_apply: %', v_move->>'message';
    end if;
  end if;

  return jsonb_build_object('ok', true, 'purchase_id', v_pid, 'inventory_item_id', v_inv, 'scope', v_scope,
    'avg_cost', v_move->'avg_cost');
exception when others then
  raise warning 'register_purchase falló: % / %', sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error', 'message', 'No se pudo registrar la compra.');
end;
$fn$;
revoke all on function public.register_purchase(jsonb, boolean) from public;
revoke execute on function public.register_purchase(jsonb, boolean) from anon;
revoke all on function public.register_purchase(jsonb, boolean) from public, anon;
grant execute on function public.register_purchase(jsonb, boolean) to authenticated;

-- void_purchase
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
      v_short := v_stock < v_p.quantity;
      if least(v_stock, v_p.quantity) > 0 then
        v_move := public.inventory_apply(v_p.inventory_item_id, 'compra', -least(v_stock, v_p.quantity), null, null,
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
revoke all on function public.void_purchase(uuid, text) from public, anon;
grant execute on function public.void_purchase(uuid, text) to authenticated;

-- end_expense
create or replace function public.end_expense(p_id uuid, p_last_day date)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_e public.expenses%rowtype;
begin
  -- DR34 (B9.1): el dueño o quien administra los gastos, los del local (el
  -- hogar es del dueño: para los demás no existe).
  if not (public.is_admin()
          or public.has_tenant_permission('expenses.manage')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño o quien administra los gastos cambia los gastos.');
  end if;
  if p_id is null or p_last_day is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta el gasto o su último día.');
  end if;
  select * into v_e from public.expenses where id = p_id for update;
  if not found or (v_e.scope = 'hogar' and not public.is_admin()) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'El gasto ya no existe.');
  end if;
  if v_e.voided_at is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese gasto está anulado.');
  end if;
  if p_last_day < v_e.start_date then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El último día no puede ser antes de que empiece el gasto (' || to_char(v_e.start_date, 'DD/MM/YYYY') || ').');
  end if;
  update public.expenses set end_date = p_last_day where id = p_id;
  insert into public.audit_log (tenant_id, actor, action, target_type, target_id, detail)
  values (public.current_tenant_id(), auth.uid(), 'expenses.ended', 'expenses', p_id::text,
          jsonb_build_object('name', v_e.name, 'amount', v_e.amount, 'frequency', v_e.frequency,
                             'from', v_e.end_date, 'to', p_last_day));
  return jsonb_build_object('ok', true,
    'message', 'Listo: el gasto cuenta hasta el ' || to_char(p_last_day, 'DD/MM/YYYY') || '. Lo anterior queda en Finanzas.');
exception when others then
  raise warning 'end_expense falló: % / %', sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error', 'message', 'No se pudo cambiar el gasto.');
end $$;
revoke all on function public.end_expense(uuid, date) from public, anon;
grant execute on function public.end_expense(uuid, date) to authenticated;

-- void_expense
create or replace function public.void_expense(p_id uuid, p_reason text)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_reason_min constant int := 3;
  c_reason_max constant int := 300;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_e      public.expenses%rowtype;
begin
  -- DR34 (B9.1): el dueño o quien administra los gastos, los del local (el
  -- hogar es del dueño: para los demás no existe).
  if not (public.is_admin()
          or public.has_tenant_permission('expenses.manage')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño o quien administra los gastos anula gastos.');
  end if;
  if p_id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta el gasto que se quiere anular.');
  end if;
  if v_reason is null or char_length(v_reason) not between c_reason_min and c_reason_max then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe el motivo (de 3 a 300 caracteres).');
  end if;
  select * into v_e from public.expenses where id = p_id for update;
  if not found or (v_e.scope = 'hogar' and not public.is_admin()) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'El gasto ya no existe.');
  end if;
  if v_e.voided_at is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese gasto ya está anulado.');
  end if;
  update public.expenses set voided_at = now(), voided_by = auth.uid(), void_reason = v_reason where id = p_id;
  insert into public.audit_log (tenant_id, actor, action, target_type, target_id, detail)
  values (public.current_tenant_id(), auth.uid(), 'expenses.voided', 'expenses', p_id::text,
          jsonb_build_object('name', v_e.name, 'amount', v_e.amount, 'frequency', v_e.frequency,
                             'scope', v_e.scope, 'reason', v_reason));
  return jsonb_build_object('ok', true, 'message', 'Gasto anulado: ya no cuenta en Finanzas. Queda en «Anulados» con su motivo.');
exception when others then
  raise warning 'void_expense falló: % / %', sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error', 'message', 'No se pudo anular el gasto.');
end $$;
revoke all on function public.void_expense(uuid, text) from public, anon;
grant execute on function public.void_expense(uuid, text) to authenticated;

-- daily_points
create or replace function public.daily_points(p_from date, p_to date)
returns table (day date, revenue numeric, collected numeric, purchases numeric, orders_count integer)
language sql stable security definer
set search_path = public
as $$
  with days as (
    select d::date as day from generate_series(p_from, p_to, interval '1 day') d
  ),
  o as (
    select (created_at at time zone 'America/Guayaquil')::date as day,
           sum(total) as revenue,
           sum(total) filter (where payment_status = 'pagada') as collected,
           count(*)::int as n
    from public.orders
    where status <> 'cancelada'
      and created_at >= (p_from::timestamp at time zone 'America/Guayaquil')
      and created_at <  ((p_to + 1)::timestamp at time zone 'America/Guayaquil')
    group by 1
  ),
  p as (
    select (purchased_at at time zone 'America/Guayaquil')::date as day, sum(total) as purchases
    from public.purchases
    where scope = 'restaurante' and voided_at is null
      and purchased_at >= (p_from::timestamp at time zone 'America/Guayaquil')
      and purchased_at <  ((p_to + 1)::timestamp at time zone 'America/Guayaquil')
    group by 1
  )
  select days.day,
         coalesce(o.revenue, 0), coalesce(o.collected, 0), coalesce(p.purchases, 0), coalesce(o.n, 0)
  from days
  left join o on o.day = days.day
  left join p on p.day = days.day
  -- DR34 (B9.1): el dueño, quien ve las finanzas (finance_guard) o quien
  -- administra los gastos (Gastos suma con esto las compras del mes).
  where (public.finance_guard() is null or public.has_tenant_permission('expenses.manage'))
  order by days.day;
$$;
revoke all on function public.daily_points(date, date) from public;
revoke execute on function public.daily_points(date, date) from anon;
revoke all on function public.daily_points(date, date) from public, anon;
grant execute on function public.daily_points(date, date) to authenticated;

-- ---------------------------------------------------------------------
-- La carta (menu.manage): ve todos los platos (también los apagados y los
-- archivados), los crea y los cambia; borrar sigue siendo del dueño. Sus
-- RPC (alérgenos, componentes y modelos 3D) ya lo aceptaban desde G03. Las
-- policies van aparte de las públicas: has_tenant_permission no es de anon.
-- ---------------------------------------------------------------------
drop policy if exists menu_items_read_by_permission on public.menu_items;
create policy menu_items_read_by_permission on public.menu_items
  for select to authenticated
  using ((select public.has_tenant_permission('menu.manage')));

drop policy if exists menu_items_insert_by_permission on public.menu_items;
create policy menu_items_insert_by_permission on public.menu_items
  for insert to authenticated
  with check ((select public.has_tenant_permission('menu.manage')));

drop policy if exists menu_items_update_by_permission on public.menu_items;
create policy menu_items_update_by_permission on public.menu_items
  for update to authenticated
  using ((select public.has_tenant_permission('menu.manage')))
  with check ((select public.has_tenant_permission('menu.manage')));

drop policy if exists menu_categories_update_by_permission on public.menu_categories;
create policy menu_categories_update_by_permission on public.menu_categories
  for update to authenticated
  using ((select public.has_tenant_permission('menu.manage')))
  with check ((select public.has_tenant_permission('menu.manage')));

drop policy if exists components_read_by_permission on public.menu_item_components;
create policy components_read_by_permission on public.menu_item_components
  for select to authenticated
  using ((select public.has_tenant_permission('menu.manage')));

-- Las fotos de la carta (el bucket público menu-images): subir, ver y
-- borrar, con la misma forma de nombre que exige la del dueño.
drop policy if exists menu_images_insert_by_permission on storage.objects;
create policy menu_images_insert_by_permission on storage.objects
  for insert to authenticated
  with check (bucket_id = 'menu-images'
              and (select public.has_tenant_permission('menu.manage'))
              and name ~ '^(platos|ingredientes)/[0-9a-f-]{36}\.(webp|jpg|jpeg|png)$');

drop policy if exists menu_images_select_by_permission on storage.objects;
create policy menu_images_select_by_permission on storage.objects
  for select to authenticated
  using (bucket_id = 'menu-images' and (select public.has_tenant_permission('menu.manage')));

drop policy if exists menu_images_delete_by_permission on storage.objects;
create policy menu_images_delete_by_permission on storage.objects
  for delete to authenticated
  using (bucket_id = 'menu-images' and (select public.has_tenant_permission('menu.manage')));

-- ---------------------------------------------------------------------
-- Los gastos del local (expenses.manage): los ve y los da de alta; el hogar
-- (gastos y compras) sigue siendo del dueño, y Finanzas lo ve entero
-- (finance.view, como finance_household).
-- ---------------------------------------------------------------------
drop policy if exists expenses_read_by_permission on public.expenses;
create policy expenses_read_by_permission on public.expenses
  for select to authenticated
  using ((select public.has_tenant_permission('finance.view'))
         or (scope = 'restaurante' and (select public.has_tenant_permission('expenses.manage'))));

drop policy if exists expenses_insert_by_permission on public.expenses;
create policy expenses_insert_by_permission on public.expenses
  for insert to authenticated
  with check (scope = 'restaurante' and (select public.has_tenant_permission('expenses.manage')));

drop policy if exists purchases_read_by_permission on public.purchases;
create policy purchases_read_by_permission on public.purchases
  for select to authenticated
  using ((select public.has_tenant_permission('finance.view'))
         or (scope = 'restaurante'
             and ((select public.has_tenant_permission('expenses.manage'))
                  or (select public.has_tenant_permission('inventory.view'))
                  or (select public.has_tenant_permission('inventory.manage')))));

-- Los insumos: también quien lleva la carta (sus componentes) y quien
-- administra los gastos (las compras de stock).
drop policy if exists inventory_items_read_by_permission on public.inventory_items;
create policy inventory_items_read_by_permission on public.inventory_items
  for select to authenticated
  using ((select public.has_tenant_permission('inventory.view'))
         or (select public.has_tenant_permission('inventory.manage'))
         or (select public.has_tenant_permission('finance.view'))
         or (select public.has_tenant_permission('menu.manage'))
         or (select public.has_tenant_permission('expenses.manage')));
