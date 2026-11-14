-- =====================================================================
-- Finanzas e Inventario con permisos (B9.1 del plan de cierre, DR34,
-- primera parte).
--
-- El dueño confirmó la tabla de docs/25 §6.2 (Q-B9.1): Contabilidad ve
-- Finanzas y el inventario (sus roles del sistema ya tienen finance.view e
-- inventory.view). Las funciones nuevas de Finanzas (H35, finance_guard) ya
-- lo aceptaban; las de antes pedían is_admin():
--
-- * daily_points, household_purchase_totals, finance_day_detail,
--   finance_range_breakdown y delivery_costs: el dueño o quien ve las
--   finanzas (finance_guard: finance.view en todo el negocio).
-- * inventory_valuation e inventory_movements_list: también quien lleva el
--   inventario (inventory.manage), no solo quien lo ve.
-- * set_recipe: el dueño o quien lleva el inventario.
-- * Policies de lectura en expenses, purchases, inventory_items y recipes; y
--   de alta y cambio de insumos para inventory.manage (la cantidad y el
--   costo siguen cambiando solo por movimientos).
--
-- Inicio, Carta, Gastos, Marketing, Datos personales y Configuración siguen
-- del dueño (Inicio, Datos y Configuración por la tabla; las otras tres, en
-- la segunda parte). CREATE OR REPLACE conserva los permisos de cada
-- función (se repiten tal cual).
--
-- Idempotente y no destructiva.
-- =====================================================================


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
  -- DR34 (B9.1): el dueño o quien ve las finanzas (finance_guard).
  where public.finance_guard() is null
  order by days.day;
$$;
revoke all on function public.daily_points(date, date) from public;
revoke execute on function public.daily_points(date, date) from anon;
revoke all on function public.daily_points(date, date) from public, anon;
grant execute on function public.daily_points(date, date) to authenticated;

-- household_purchase_totals
create or replace function public.household_purchase_totals(p_from date, p_to date)
returns table (day date, total numeric)
language sql stable security definer
set search_path = public
as $$
  select (purchased_at at time zone 'America/Guayaquil')::date as day, sum(total) as total
  from public.purchases
  -- DR34 (B9.1): el dueño o quien ve las finanzas (finance_guard).
  where public.finance_guard() is null
    and scope = 'hogar' and voided_at is null
    and purchased_at >= (p_from::timestamp at time zone 'America/Guayaquil')
    and purchased_at <  ((p_to + 1)::timestamp at time zone 'America/Guayaquil')
  group by 1
  order by 1;
$$;
revoke all on function public.household_purchase_totals(date, date) from public;
revoke execute on function public.household_purchase_totals(date, date) from anon;
revoke all on function public.household_purchase_totals(date, date) from public, anon;
grant execute on function public.household_purchase_totals(date, date) to authenticated;

-- finance_day_detail
create or replace function public.finance_day_detail(p_day date)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_from timestamptz;
  v_to   timestamptz;
begin
  -- DR34 (B9.1): el dueño o quien ve las finanzas (finance_guard).
  if public.finance_guard() is not null then
    return public.finance_guard();
  end if;
  if p_day is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta el día.');
  end if;
  v_from := p_day::timestamp at time zone 'America/Guayaquil';
  v_to := (p_day + 1)::timestamp at time zone 'America/Guayaquil';
  return jsonb_build_object(
    'ok', true,
    -- Sin teléfono, dirección, factura ni alergias: no hacen falta para cuadrar el día.
    'orders', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', id, 'created_at', created_at, 'customer_name', customer_name,
               'table_number', table_number, 'order_type', order_type,
               'payment_status', payment_status, 'payment_method', payment_method,
               'status', status, 'total', total) order by created_at)
        from public.orders
       where status <> 'cancelada' and created_at >= v_from and created_at < v_to
    ), '[]'::jsonb),
    'purchases', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', id, 'item_name', item_name, 'quantity', quantity, 'unit', unit,
               'total', total, 'purchased_at', purchased_at) order by purchased_at)
        from public.purchases
       where scope = 'restaurante' and voided_at is null and purchased_at >= v_from and purchased_at < v_to
    ), '[]'::jsonb)
  );
end $$;
revoke all on function public.finance_day_detail(date) from public, anon;
grant execute on function public.finance_day_detail(date) to authenticated;

-- finance_range_breakdown
create or replace function public.finance_range_breakdown(p_from date, p_to date)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  -- Igual que MAX_RANGE_DAYS de lib/validation.ts: 400 días contando ambos extremos.
  c_max_days constant int := 400;
  v_from timestamptz;
  v_to   timestamptz;
  v_out  jsonb;
begin
  -- DR34 (B9.1): el dueño o quien ve las finanzas (finance_guard).
  if public.finance_guard() is not null then
    return public.finance_guard();
  end if;
  if p_from is null or p_to is null or p_from > p_to or p_to - p_from + 1 > c_max_days then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El rango de fechas no es válido (máximo 400 días).');
  end if;
  v_from := p_from::timestamp at time zone 'America/Guayaquil';
  v_to := (p_to + 1)::timestamp at time zone 'America/Guayaquil';
  with o as (
    select order_type::text as type, coalesce(payment_method::text, 'pendiente') as payment, total
      from public.orders
     where status <> 'cancelada' and created_at >= v_from and created_at < v_to
  ),
  p as (
    select total from public.purchases
     where scope = 'restaurante' and voided_at is null and purchased_at >= v_from and purchased_at < v_to
  )
  select jsonb_build_object(
    'ok', true,
    'revenue', coalesce((select sum(total) from o), 0),
    'orders', (select count(*) from o),
    'by_type', coalesce((
      select jsonb_agg(jsonb_build_object('key', type, 'orders', n, 'total', t) order by t desc)
        from (select type, count(*) as n, sum(total) as t from o group by type) g
    ), '[]'::jsonb),
    'by_payment', coalesce((
      select jsonb_agg(jsonb_build_object('key', payment, 'orders', n, 'total', t) order by t desc)
        from (select payment, count(*) as n, sum(total) as t from o group by payment) g
    ), '[]'::jsonb),
    'stock', coalesce((select sum(total) from p), 0),
    'purchases', (select count(*) from p)
  ) into v_out;
  return v_out;
end $$;
revoke all on function public.finance_range_breakdown(date, date) from public, anon;
grant execute on function public.finance_range_breakdown(date, date) to authenticated;

-- delivery_costs
create or replace function public.delivery_costs(p_from date, p_to date)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_total jsonb;
  v_drivers jsonb;
begin
  -- DR34 (B9.1): el dueño o quien ve las finanzas (finance_guard).
  if public.finance_guard() is not null then
    return public.finance_guard();
  end if;
  if p_from is null or p_to is null or p_from > p_to or p_to - p_from > 366 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El rango de fechas no es válido (máximo un año).');
  end if;
  select jsonb_build_object(
           'deliveries', count(*),
           'cost', coalesce(sum(d.driver_cost), 0),
           'paid', coalesce(sum(d.driver_cost) filter (where d.driver_paid_at is not null), 0),
           'unpaid', coalesce(sum(d.driver_cost) filter (where d.driver_paid_at is null), 0),
           -- DR22: lo que pagaron los clientes por esos mismos envíos.
           'charged', coalesce(sum(o.delivery_fee), 0))
    into v_total
    from public.order_delivery d
    join public.orders o on o.id = d.order_id
   where d.dispatched_at is not null
     and (d.dispatched_at at time zone 'America/Guayaquil')::date between p_from and p_to;
  select coalesce(jsonb_agg(x order by x->>'alias'), '[]'::jsonb) into v_drivers
    from (
      select jsonb_build_object(
               'alias', coalesce(r.alias, 'Motorizado borrado'),
               'deliveries', count(*),
               'cost', coalesce(sum(d.driver_cost), 0),
               'unpaid', coalesce(sum(d.driver_cost) filter (where d.driver_paid_at is null), 0)) as x
        from public.order_delivery d
        left join public.delivery_drivers r on r.id = d.driver_id
       where d.dispatched_at is not null
         and (d.dispatched_at at time zone 'America/Guayaquil')::date between p_from and p_to
       group by r.alias
    ) t;
  return jsonb_build_object('ok', true, 'from', p_from, 'to', p_to) || v_total
    || jsonb_build_object('drivers', v_drivers);
end $$;
revoke all on function public.delivery_costs(date, date) from public, anon;
grant execute on function public.delivery_costs(date, date) to authenticated;

-- inventory_valuation
create or replace function public.inventory_valuation()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
begin
  if not (public.is_admin() or public.has_tenant_permission('inventory.view') or public.has_tenant_permission('inventory.manage')
          or public.has_tenant_permission('finance.view')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No tienes permiso para ver el inventario.');
  end if;
  return jsonb_build_object('ok', true,
    'total', (select coalesce(round(sum(i.quantity * i.avg_cost), 2), 0) from public.inventory_items i),
    'items', (select count(*) from public.inventory_items),
    'without_cost', (select count(*) from public.inventory_items i where i.quantity > 0 and i.avg_cost = 0),
    'data', (select coalesce(jsonb_agg(jsonb_build_object('id', i.id, 'name', i.name, 'unit', i.unit,
               'category', i.category, 'quantity', i.quantity, 'avg_cost', i.avg_cost,
               'value', round(i.quantity * i.avg_cost, 2)) order by i.category, i.name), '[]'::jsonb)
               from public.inventory_items i));
end $$;
revoke all on function public.inventory_valuation() from public, anon;
grant execute on function public.inventory_valuation() to authenticated;

-- inventory_movements_list
create or replace function public.inventory_movements_list(p jsonb default '{}'::jsonb)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_page   constant int := 200;
  c_max_days constant int := 400;
  v_item   uuid := public.try_uuid(p->>'item');
  v_kind   text := nullif(p->>'kind', '');
  v_from   date := public.try_date(p->>'from');
  v_to     date := public.try_date(p->>'to');
  v_before bigint := case when p->>'before' ~ '^[0-9]{1,18}$' then (p->>'before')::bigint end;
  v_tf     timestamptz;
  v_tt     timestamptz;
  v_rows   jsonb;
begin
  if not (public.is_admin() or public.has_tenant_permission('inventory.view') or public.has_tenant_permission('inventory.manage')
          or public.has_tenant_permission('finance.view')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No tienes permiso para ver el inventario.');
  end if;
  if v_kind is not null and v_kind not in ('compra', 'venta', 'ajuste', 'merma', 'devolucion', 'apertura', 'cortesia') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Tipo de movimiento no válido.');
  end if;
  if v_from is not null and v_to is not null and (v_to < v_from or v_to - v_from > c_max_days) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El rango lleva las fechas en orden y hasta 400 días.');
  end if;
  v_tf := case when v_from is not null then v_from::timestamp at time zone 'America/Guayaquil' end;
  v_tt := case when v_to is not null then (v_to + 1)::timestamp at time zone 'America/Guayaquil' end;
  select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'at', m.at, 'item_id', m.inventory_item_id,
           'item', i.name, 'unit', i.unit, 'kind', m.kind, 'quantity', m.quantity, 'unit_cost', m.unit_cost,
           'total_cost', m.total_cost, 'balance_after', m.balance_after, 'avg_cost_after', m.avg_cost_after,
           'purchase_id', m.purchase_id, 'order_id', m.order_id, 'reason', m.reason,
           'actor_email', (select pr.email from public.profiles pr where pr.id = m.actor))
           order by m.at desc, m.id desc), '[]'::jsonb)
    into v_rows
    from (select * from public.inventory_movements m
           where m.tenant_id = public.current_tenant_id()
             and (v_item is null or m.inventory_item_id = v_item)
             and (v_kind is null or m.kind = v_kind)
             and (v_tf is null or m.at >= v_tf) and (v_tt is null or m.at < v_tt)
             and (v_before is null or m.id < v_before)
           order by m.at desc, m.id desc limit c_page + 1) m
    join public.inventory_items i on i.id = m.inventory_item_id;
  return jsonb_build_object('ok', true,
    'data', case when jsonb_array_length(v_rows) > c_page then (select jsonb_agg(e) from (select e from jsonb_array_elements(v_rows) e limit c_page) x) else v_rows end,
    'has_more', jsonb_array_length(v_rows) > c_page,
    'page', c_page);
end $$;
revoke all on function public.inventory_movements_list(jsonb) from public, anon;
grant execute on function public.inventory_movements_list(jsonb) to authenticated;

-- set_recipe
create or replace function public.set_recipe(p_menu_item_id uuid, p_target_batch integer, p_rows jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $fn$
declare v_n int;
begin
  -- DR34 (B9.1): el dueño o quien lleva el inventario.
  if not (public.is_admin() or public.has_tenant_permission('inventory.manage')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño o quien lleva el inventario edita recetas.');
  end if;
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'La receta debe ser una lista de ingredientes.');
  end if;
  if exists (
    select 1 from jsonb_array_elements(p_rows) r
    where public.try_uuid(r->>'inventory_item_id') is null
       or public.try_numeric(r->>'quantity_needed') is null
       or public.try_numeric(r->>'quantity_needed') <= 0
  ) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Cada ingrediente necesita un id válido y una cantidad mayor que cero.');
  end if;
  if (select count(*) <> count(distinct r->>'inventory_item_id') from jsonb_array_elements(p_rows) r) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Hay un ingrediente repetido en la receta.');
  end if;

  update public.menu_items
     set target_batch = greatest(0, coalesce(p_target_batch, 0)), updated_at = now()
   where id = p_menu_item_id;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'invalid_items', 'message', 'El plato no existe.');
  end if;

  delete from public.recipes
   where menu_item_id = p_menu_item_id
     and inventory_item_id not in (
       select (r->>'inventory_item_id')::uuid from jsonb_array_elements(p_rows) r
     );

  insert into public.recipes (menu_item_id, inventory_item_id, quantity_needed)
  select p_menu_item_id, (r->>'inventory_item_id')::uuid, round((r->>'quantity_needed')::numeric, 3)
  from jsonb_array_elements(p_rows) r
  on conflict (menu_item_id, inventory_item_id)
  do update set quantity_needed = excluded.quantity_needed;

  get diagnostics v_n = row_count;
  return jsonb_build_object('ok', true, 'rows', v_n);
exception when others then
  raise warning 'set_recipe falló: % / %', sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error', 'message', 'No se pudo guardar la receta.');
end;
$fn$;
revoke all on function public.set_recipe(uuid, integer, jsonb) from public;
revoke execute on function public.set_recipe(uuid, integer, jsonb) from anon;
revoke all on function public.set_recipe(uuid, integer, jsonb) from public, anon;
grant execute on function public.set_recipe(uuid, integer, jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- Las tablas que esas pantallas leen directo. Se suman a las del dueño
-- (*_admin_all, que siguen igual); estas tablas no tienen tenant_id todavía
-- (un solo negocio, docs/34), como sus policies de siempre.
-- ---------------------------------------------------------------------
drop policy if exists expenses_read_by_permission on public.expenses;
create policy expenses_read_by_permission on public.expenses
  for select to authenticated
  using ((select public.has_tenant_permission('finance.view'))
         or (select public.has_tenant_permission('expenses.manage')));

-- Las compras: Finanzas ve las del local y las del hogar (como
-- finance_household); el inventario, solo las del local (las del hogar son
-- gastos personales del dueño).
drop policy if exists purchases_read_by_permission on public.purchases;
create policy purchases_read_by_permission on public.purchases
  for select to authenticated
  using ((select public.has_tenant_permission('finance.view'))
         or (select public.has_tenant_permission('expenses.manage'))
         or (scope = 'restaurante'
             and ((select public.has_tenant_permission('inventory.view'))
                  or (select public.has_tenant_permission('inventory.manage')))));

drop policy if exists inventory_items_read_by_permission on public.inventory_items;
create policy inventory_items_read_by_permission on public.inventory_items
  for select to authenticated
  using ((select public.has_tenant_permission('inventory.view'))
         or (select public.has_tenant_permission('inventory.manage'))
         or (select public.has_tenant_permission('finance.view')));

-- Quien lleva el inventario crea insumos, cambia su mínimo y los archiva. La
-- cantidad y el costo siguen cambiando solo por movimientos
-- (inventory_quantity_guard); borrar sigue siendo del dueño.
drop policy if exists inventory_items_insert_by_permission on public.inventory_items;
create policy inventory_items_insert_by_permission on public.inventory_items
  for insert to authenticated
  with check ((select public.has_tenant_permission('inventory.manage')));

drop policy if exists inventory_items_update_by_permission on public.inventory_items;
create policy inventory_items_update_by_permission on public.inventory_items
  for update to authenticated
  using ((select public.has_tenant_permission('inventory.manage')))
  with check ((select public.has_tenant_permission('inventory.manage')));

drop policy if exists recipes_read_by_permission on public.recipes;
create policy recipes_read_by_permission on public.recipes
  for select to authenticated
  using ((select public.has_tenant_permission('inventory.view'))
         or (select public.has_tenant_permission('inventory.manage'))
         or (select public.has_tenant_permission('finance.view')));

-- Los movimientos: también quien lleva el inventario o ve las finanzas (como
-- inventory_movements_list).
drop policy if exists inventory_movements_read on public.inventory_movements;
create policy inventory_movements_read on public.inventory_movements
  for select to authenticated
  using (tenant_id = public.current_tenant_id()
         and ((select public.is_admin())
              or (select public.has_tenant_permission('inventory.view'))
              or (select public.has_tenant_permission('inventory.manage'))
              or (select public.has_tenant_permission('finance.view'))));
