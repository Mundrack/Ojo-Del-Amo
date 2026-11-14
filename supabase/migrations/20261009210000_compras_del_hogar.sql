-- =====================================================================
-- H05 (docs/21) · Compras del hogar y borrado de compras con stock
--
-- 1) Una compra puede ser del hogar (compras mixtas del mercado). Una
--    compra del hogar nunca toca el inventario ni los indicadores del
--    negocio: daily_points solo suma las del restaurante, y finanzas las
--    muestra en la meta personal del hogar (household_purchase_totals).
-- 2) Borrar una compra devuelve el stock. Antes se borraba desde el
--    navegador y el inventario quedaba inflado. Ahora delete_purchase lo
--    hace en una sola transacción. Para saberlo, cada compra guarda si sumó
--    al inventario (stock_applied). Las compras anteriores a esta migración
--    quedan con NULL: no se puede saber si sumaron (el formulario mandaba el
--    ítem aunque no se sumara), así que al borrarlas no se toca el stock y el
--    mensaje lo dice.
--
-- Idempotente: add column if not exists, create or replace con las mismas
-- firmas, índices if not exists. No destructiva.
-- =====================================================================

alter table public.purchases
  add column if not exists scope public.expense_scope not null default 'restaurante';

alter table public.purchases
  add column if not exists stock_applied boolean;

comment on column public.purchases.scope is
  'restaurante (cuenta en el negocio y puede sumar al inventario) u hogar (meta personal del dueño; nunca toca el inventario). H05.';
comment on column public.purchases.stock_applied is
  'true si esta compra sumó al inventario, false si no; NULL en las compras anteriores a H05 (no se sabe).';

create index if not exists purchases_scope_purchased_idx
  on public.purchases (scope, purchased_at desc);

-- ---------------------------------------------------------------------
-- register_purchase · ahora con scope y stock_applied
-- ---------------------------------------------------------------------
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
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el administrador registra compras.');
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
    if v_inv is not null then
      update public.inventory_items
         set quantity = quantity + v_qty, updated_at = now()
       where id = v_inv;
      if not found then
        return jsonb_build_object('ok', false, 'error', 'invalid_items', 'message', 'El ítem de inventario ya no existe.');
      end if;
    else
      insert into public.inventory_items (name, unit, quantity, category)
      values (v_name, v_unit, v_qty, 'otros')
      returning id into v_inv;
    end if;
  end if;

  insert into public.purchases (item_name, inventory_item_id, quantity, unit, unit_price, purchased_at, notes, scope, stock_applied)
  values (v_name, v_inv, v_qty, v_unit, v_price, v_at, nullif(trim(coalesce(p->>'notes', '')), ''),
          v_scope::public.expense_scope, v_apply)
  returning id into v_pid;

  return jsonb_build_object('ok', true, 'purchase_id', v_pid, 'inventory_item_id', v_inv, 'scope', v_scope);
exception when others then
  raise warning 'register_purchase falló: % / %', sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error', 'message', 'No se pudo registrar la compra.');
end;
$fn$;

revoke all on function public.register_purchase(jsonb, boolean) from public;
revoke execute on function public.register_purchase(jsonb, boolean) from anon;
grant execute on function public.register_purchase(jsonb, boolean) to authenticated;

-- ---------------------------------------------------------------------
-- delete_purchase · borra una compra y devuelve el stock que sumó
-- ---------------------------------------------------------------------
create or replace function public.delete_purchase(p_purchase_id uuid)
returns jsonb
language plpgsql security definer
set search_path = public
as $fn$
declare
  v_p        public.purchases%rowtype;
  v_stock    numeric;
  v_short    boolean := false;
  v_adjusted boolean := false;
  v_message  text;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el administrador borra compras.');
  end if;
  if p_purchase_id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta la compra que se quiere borrar.');
  end if;

  select * into v_p from public.purchases where id = p_purchase_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'La compra ya no existe.');
  end if;

  if v_p.scope = 'restaurante' and v_p.stock_applied is true and v_p.inventory_item_id is not null then
    select quantity into v_stock from public.inventory_items where id = v_p.inventory_item_id for update;
    if found then
      -- Si parte del insumo ya se usó, el stock no baja de cero.
      v_short := v_stock < v_p.quantity;
      update public.inventory_items
         set quantity = greatest(quantity - v_p.quantity, 0), updated_at = now()
       where id = v_p.inventory_item_id;
      v_adjusted := true;
    end if;
  end if;

  delete from public.purchases where id = p_purchase_id;

  v_message := case
    when v_short then 'Compra eliminada. Parte de ese insumo ya se había usado: el stock quedó en 0.'
    when v_adjusted then 'Compra eliminada y stock ajustado.'
    when v_p.scope = 'restaurante' and v_p.stock_applied is null
      then 'Compra eliminada. Es anterior al control de stock por compra: revisa a mano el inventario de ese insumo.'
    else 'Compra eliminada.'
  end;

  return jsonb_build_object('ok', true, 'stock_adjusted', v_adjusted, 'stock_short', v_short, 'message', v_message);
exception when others then
  raise warning 'delete_purchase falló: % / %', sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error', 'message', 'No se pudo borrar la compra.');
end;
$fn$;

revoke all on function public.delete_purchase(uuid) from public;
revoke execute on function public.delete_purchase(uuid) from anon;
grant execute on function public.delete_purchase(uuid) to authenticated;

-- ---------------------------------------------------------------------
-- daily_points · misma firma; las compras del hogar ya no cuentan
-- ---------------------------------------------------------------------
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
    where scope = 'restaurante'
      and purchased_at >= (p_from::timestamp at time zone 'America/Guayaquil')
      and purchased_at <  ((p_to + 1)::timestamp at time zone 'America/Guayaquil')
    group by 1
  )
  select days.day,
         coalesce(o.revenue, 0), coalesce(o.collected, 0), coalesce(p.purchases, 0), coalesce(o.n, 0)
  from days
  left join o on o.day = days.day
  left join p on p.day = days.day
  where public.is_admin()
  order by days.day;
$$;

revoke all on function public.daily_points(date, date) from public;
revoke execute on function public.daily_points(date, date) from anon;
grant execute on function public.daily_points(date, date) to authenticated;

-- ---------------------------------------------------------------------
-- household_purchase_totals · compras del hogar por día (meta personal)
-- ---------------------------------------------------------------------
create or replace function public.household_purchase_totals(p_from date, p_to date)
returns table (day date, total numeric)
language sql stable security definer
set search_path = public
as $$
  select (purchased_at at time zone 'America/Guayaquil')::date as day, sum(total) as total
  from public.purchases
  where public.is_admin()
    and scope = 'hogar'
    and purchased_at >= (p_from::timestamp at time zone 'America/Guayaquil')
    and purchased_at <  ((p_to + 1)::timestamp at time zone 'America/Guayaquil')
  group by 1
  order by 1;
$$;

revoke all on function public.household_purchase_totals(date, date) from public;
revoke execute on function public.household_purchase_totals(date, date) from anon;
grant execute on function public.household_purchase_totals(date, date) to authenticated;
