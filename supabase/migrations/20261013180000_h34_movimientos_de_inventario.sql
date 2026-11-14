-- =====================================================================
-- H34 · Finanzas 1: movimientos de inventario y costo promedio (docs/17,
-- docs/21 H34, docs/04).
--
--   · inventory_movements: cada cambio de stock es un movimiento con su
--     costo (compra, venta, ajuste, merma, devolución, apertura);
--     inventory_items.quantity pasa a ser la caché del saldo y avg_cost el
--     costo promedio ponderado vigente. Solo se agregan filas.
--   · inventory_apply: la única puerta que mueve el stock (la usan
--     register_purchase, delete_purchase, create_order, los triggers de
--     cancelar, reactivar y borrar un pedido, y adjust_stock). Un UPDATE
--     directo de la cantidad se rechaza (trigger inventory_quantity_guard):
--     el UPDATE directo del panel desaparece (validacion-5).
--   · adjust_stock: el ajuste a mano o la merma, con motivo.
--   · inventory_movements_list e inventory_valuation para el panel.
--   · Los libros (G16b): el origen inventory_day pasa el costo de ventas
--     del día (método perpetuo); con el periódico no se genera nada.
--   · Apertura: cada insumo con stock recibe su movimiento de apertura al
--     último precio de compra conocido (o 0).
-- Idempotente y no destructiva.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) Tabla, columna y guardas
-- ---------------------------------------------------------------------
alter table public.inventory_items
  add column if not exists avg_cost numeric(14,4) not null default 0;
do $$ begin
  alter table public.inventory_items add constraint inventory_items_avg_cost_nonneg check (avg_cost >= 0);
exception when duplicate_object then null; end $$;
comment on column public.inventory_items.avg_cost is
  'H34: costo promedio ponderado vigente del insumo; lo mueven solo las entradas con costo (inventory_apply).';

create table if not exists public.inventory_movements (
  id                bigint generated always as identity primary key,
  tenant_id         uuid not null default public.current_tenant_id() references public.tenants(id) on delete cascade,
  inventory_item_id uuid not null references public.inventory_items(id) on delete cascade,
  kind              text not null check (kind in ('compra', 'venta', 'ajuste', 'merma', 'devolucion', 'apertura')),
  -- + entrada / − salida, en la unidad del insumo.
  quantity          numeric(14,3) not null check (quantity <> 0),
  -- El costo unitario con el que entró o salió (una salida sale al promedio vigente).
  unit_cost         numeric(14,4) not null default 0 check (unit_cost >= 0),
  total_cost        numeric(14,4) not null default 0,
  balance_after     numeric(14,3) not null check (balance_after >= 0),
  avg_cost_after    numeric(14,4) not null check (avg_cost_after >= 0),
  -- Sin FK a los orígenes (D16): una compra o un pedido borrados dejan su huella.
  purchase_id       uuid,
  order_id          uuid,
  reason            text check (reason is null or char_length(reason) <= 300),
  actor             uuid,
  at                timestamptz not null default now(),
  created_at        timestamptz not null default now()
);
create index if not exists inventory_movements_item_idx on public.inventory_movements (tenant_id, inventory_item_id, at desc, id desc);
create index if not exists inventory_movements_at_idx on public.inventory_movements (tenant_id, at desc, id desc);
create index if not exists inventory_movements_order_idx on public.inventory_movements (order_id) where order_id is not null;
create index if not exists inventory_movements_purchase_idx on public.inventory_movements (purchase_id) where purchase_id is not null;
comment on table public.inventory_movements is
  'H34: el libro de movimientos de inventario (compra, venta, ajuste, merma, devolución, apertura) con su costo; el saldo de cada insumo es la suma de sus movimientos. Solo se agregan filas.';

alter table public.inventory_movements enable row level security;
revoke all on public.inventory_movements from anon;
revoke insert, update, delete, truncate on public.inventory_movements from authenticated;
drop policy if exists inventory_movements_read on public.inventory_movements;
create policy inventory_movements_read on public.inventory_movements for select to authenticated
  using (tenant_id = public.current_tenant_id()
         and ((select public.is_admin()) or (select public.has_tenant_permission('inventory.view'))));

-- Solo se agregan filas; el borrado de un insumo (en cascada) es lo único que las quita.
create or replace function public.inventory_movements_immutable()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  if tg_op = 'DELETE' and current_setting('ojo.stock_move', true) = 'on' then
    return old;
  end if;
  raise exception 'Los movimientos de inventario no se editan ni se borran.' using errcode = 'check_violation';
end $$;
revoke all on function public.inventory_movements_immutable() from public, anon, authenticated;
drop trigger if exists trg_inventory_movements_immutable on public.inventory_movements;
create trigger trg_inventory_movements_immutable
  before update or delete on public.inventory_movements
  for each row execute function public.inventory_movements_immutable();

-- La cantidad y el costo promedio cambian solo por inventory_apply.
create or replace function public.inventory_quantity_guard()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  if (new.quantity is distinct from old.quantity or new.avg_cost is distinct from old.avg_cost)
     and current_setting('ojo.stock_move', true) is distinct from 'on' then
    raise exception 'El stock cambia solo por movimientos (compras, ventas, ajustes o mermas): usa adjust_stock.'
      using errcode = 'check_violation';
  end if;
  return new;
end $$;
revoke all on function public.inventory_quantity_guard() from public, anon, authenticated;
drop trigger if exists trg_inventory_quantity_guard on public.inventory_items;
create trigger trg_inventory_quantity_guard
  before update on public.inventory_items
  for each row execute function public.inventory_quantity_guard();

-- Un insumo nuevo con stock nace con su movimiento de apertura; al borrarlo
-- se van sus movimientos (la cascada pasa por la guarda).
create or replace function public.inventory_item_lifecycle()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  if tg_op = 'INSERT' then
    if coalesce(new.quantity, 0) > 0 then
      insert into public.inventory_movements (tenant_id, inventory_item_id, kind, quantity, unit_cost, total_cost,
        balance_after, avg_cost_after, reason, actor)
      values (public.current_tenant_id(), new.id, 'apertura', new.quantity, new.avg_cost,
        round(new.quantity * new.avg_cost, 4), new.quantity, new.avg_cost, 'Saldo inicial', auth.uid());
    end if;
    return new;
  end if;
  perform set_config('ojo.stock_move', 'on', true);
  return old;
end $$;
revoke all on function public.inventory_item_lifecycle() from public, anon, authenticated;
drop trigger if exists trg_inventory_item_opening on public.inventory_items;
create trigger trg_inventory_item_opening
  after insert on public.inventory_items
  for each row execute function public.inventory_item_lifecycle();
drop trigger if exists trg_inventory_item_delete on public.inventory_items;
create trigger trg_inventory_item_delete
  before delete on public.inventory_items
  for each row execute function public.inventory_item_lifecycle();

-- ---------------------------------------------------------------------
-- 2) inventory_apply · la única puerta que mueve el stock (interna)
--    Una entrada con costo mueve el promedio ponderado; una salida sale al
--    promedio vigente; una devolución vuelve al costo con el que salió
--    (la venta de ese pedido), si se conoce. Nunca deja el saldo negativo.
-- ---------------------------------------------------------------------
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
  if p_kind not in ('compra', 'venta', 'ajuste', 'merma', 'devolucion', 'apertura') or v_qty = 0 then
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

-- ---------------------------------------------------------------------
-- 3) adjust_stock · el ajuste a mano (la cantidad real) o la merma (lo que
--    se perdió), con motivo. Admin o inventory.manage.
-- ---------------------------------------------------------------------
create or replace function public.adjust_stock(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max_reason constant int := 300;
  v_id     uuid := public.try_uuid(p->>'id');
  v_kind   text := coalesce(nullif(p->>'kind', ''), 'ajuste');
  v_qty    numeric := public.try_numeric(p->>'quantity');
  v_cost   numeric := public.try_numeric(p->>'unit_cost');
  v_reason text := left(btrim(coalesce(p->>'reason', '')), c_max_reason);
  v_cur    numeric;
  v_delta  numeric;
  v_r      jsonb;
begin
  if not (public.is_admin() or public.has_tenant_permission('inventory.manage')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No tienes permiso para ajustar el inventario.');
  end if;
  if v_kind not in ('ajuste', 'merma') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El movimiento es un ajuste o una merma.');
  end if;
  if v_qty is null or v_qty < 0 or (v_kind = 'merma' and v_qty = 0) then
    return jsonb_build_object('ok', false, 'error', 'invalid_quantity',
      'message', case when v_kind = 'merma' then 'Escribe cuánto se perdió (más que cero).' else 'Escribe una cantidad válida (0 o más).' end);
  end if;
  if v_kind = 'merma' and char_length(v_reason) < 3 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Una merma lleva su motivo (qué pasó).');
  end if;
  select quantity into v_cur from public.inventory_items where id = v_id;
  if v_cur is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese insumo ya no existe en el inventario.');
  end if;
  v_delta := case when v_kind = 'merma' then -v_qty else round(v_qty - v_cur, 3) end;
  if v_delta = 0 then
    return jsonb_build_object('ok', true, 'unchanged', true, 'balance', v_cur);
  end if;
  v_r := public.inventory_apply(v_id, v_kind, v_delta, case when v_delta > 0 then v_cost end, null, null,
           nullif(v_reason, ''), now());
  return v_r;
end $$;
revoke all on function public.adjust_stock(jsonb) from public, anon;
grant execute on function public.adjust_stock(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 4) Lecturas del panel: la lista de movimientos (con filtros) y el
--    inventario valorado. Admin, inventory.view o finance.view.
-- ---------------------------------------------------------------------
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
  if not (public.is_admin() or public.has_tenant_permission('inventory.view') or public.has_tenant_permission('finance.view')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No tienes permiso para ver el inventario.');
  end if;
  if v_kind is not null and v_kind not in ('compra', 'venta', 'ajuste', 'merma', 'devolucion', 'apertura') then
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

create or replace function public.inventory_valuation()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
begin
  if not (public.is_admin() or public.has_tenant_permission('inventory.view') or public.has_tenant_permission('finance.view')) then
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

-- ---------------------------------------------------------------------
-- 5) Las compras pasan por inventory_apply: la entrada al precio de la
--    compra (mueve el promedio) y, al borrarla, la salida al promedio.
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
  v_move   jsonb;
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
    if v_inv is not null and not exists (select 1 from public.inventory_items where id = v_inv) then
      return jsonb_build_object('ok', false, 'error', 'invalid_items', 'message', 'El ítem de inventario ya no existe.');
    end if;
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
revoke all on function public.register_purchase(jsonb, boolean) from public, anon;
grant execute on function public.register_purchase(jsonb, boolean) to authenticated;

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
  v_move     jsonb;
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
      -- Si parte del insumo ya se usó, el stock no baja de cero (H34: la
      -- salida queda como ajuste, al promedio vigente, con la compra anotada).
      v_short := v_stock < v_p.quantity;
      if least(v_stock, v_p.quantity) > 0 then
        v_move := public.inventory_apply(v_p.inventory_item_id, 'ajuste', -least(v_stock, v_p.quantity), null, null,
                    v_p.id, 'Compra borrada: ' || left(v_p.item_name, 80), now());
        if coalesce(v_move->>'ok', 'false') <> 'true' then
          raise exception 'inventory_apply: %', v_move->>'message';
        end if;
      end if;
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
revoke all on function public.delete_purchase(uuid) from public, anon;
grant execute on function public.delete_purchase(uuid) to authenticated;

-- ---------------------------------------------------------------------
-- 6) Cancelar, reactivar y borrar un pedido devuelven o vuelven a sacar el
--    snapshot stock_consumed como movimientos (devolución al costo con el
--    que salió; venta al promedio vigente).
-- ---------------------------------------------------------------------
create or replace function public.order_status_guard()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare
  v_ids   uuid[];
  v_needs numeric[];
  v_qty   numeric;
  v_name  text;
  v_r     jsonb;
  k       text;
  v       numeric;
  i       int;
begin
  if new.status = old.status then
    return new;
  end if;

  if old.status = 'cancelada' and new.status not in ('nueva', 'preparando') then
    raise exception 'Un pedido cancelado solo puede reactivarse como nuevo o en preparación.'
      using errcode = 'P0001';
  end if;

  -- Cancelación: devolver lo descontado (si no se devolvió ya). Un insumo
  -- que ya no existe no tiene a dónde volver y se omite.
  if new.status = 'cancelada' then
    if new.stock_consumed is not null and new.stock_restored_at is null then
      for k, v in select key, (value #>> '{}')::numeric from jsonb_each(new.stock_consumed) loop
        if v > 0 then
          v_r := public.inventory_apply(k::uuid, 'devolucion', v, null, new.id, null, 'Pedido cancelado', now());
        end if;
      end loop;
      new.stock_restored_at := now();
    end if;
    return new;
  end if;

  -- Reactivación: volver a reservar lo que se había devuelto
  if old.status = 'cancelada'
     and new.stock_consumed is not null
     and new.stock_restored_at is not null then

    select array_agg(key::uuid order by key), array_agg((value #>> '{}')::numeric order by key)
      into v_ids, v_needs
    from jsonb_each(new.stock_consumed);

    perform 1 from public.inventory_items where id = any(v_ids) order by id for update;

    for i in 1 .. coalesce(array_length(v_ids, 1), 0) loop
      select quantity, name into v_qty, v_name from public.inventory_items where id = v_ids[i];
      if v_qty is not null and v_qty < v_needs[i] then
        raise exception 'No se puede reactivar el pedido: no alcanza el stock de % (hay %, se necesitan %).',
          v_name, v_qty, v_needs[i] using errcode = 'P0001';
      end if;
    end loop;

    for i in 1 .. coalesce(array_length(v_ids, 1), 0) loop
      if v_needs[i] > 0 then
        v_r := public.inventory_apply(v_ids[i], 'venta', -v_needs[i], null, new.id, null, 'Pedido reactivado', now());
        if coalesce(v_r->>'ok', 'false') <> 'true' and v_r->>'error' <> 'not_found' then
          raise exception '%', v_r->>'message' using errcode = 'P0001';
        end if;
      end if;
    end loop;
    new.stock_restored_at := null;
  end if;

  return new;
end $$;

create or replace function public.restore_stock_on_delete()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare k text; v numeric; v_r jsonb;
begin
  if old.stock_consumed is not null and old.stock_restored_at is null then
    for k, v in select key, (value #>> '{}')::numeric from jsonb_each(old.stock_consumed) loop
      if v > 0 then
        v_r := public.inventory_apply(k::uuid, 'devolucion', v, null, old.id, null, 'Pedido borrado', now());
      end if;
    end loop;
  end if;
  return old;
end $$;

-- ---------------------------------------------------------------------
-- 7) create_order y el motor contable, redefinidos a partir del texto
--    vigente: el descuento de stock es un movimiento de venta y el motor
--    conoce el origen inventory_day.
-- ---------------------------------------------------------------------
create or replace function public.create_order(p_order jsonb, p_items jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_uid          uuid := auth.uid();
  v_is_admin     boolean;
  v_order_id     uuid := gen_random_uuid();
  v_client_ref   uuid;
  v_existing     record;
  v_order_type   text;
  v_payment      text;
  v_billing_type text;
  v_status       text := 'nueva';
  v_pay_status   text := 'pendiente';
  v_name         text;
  v_phone        text;
  v_phone_raw    text;
  v_address      text;
  v_email        text;
  v_ip           text;
  v_consent      text;
  v_policy       text;
  v_allergy      text;
  v_health       boolean;
  v_reservation  timestamptz;
  v_lines        jsonb := '[]'::jsonb;
  v_total        numeric(12,2) := 0;
  v_in_count     int := 0;
  v_out_count    int := 0;
  v_ids          uuid[];
  v_needs        numeric[];
  v_consumed     jsonb := '{}'::jsonb;
  v_qty          numeric;
  v_ing          text;
  v_affected     text;
  v_move         jsonb;
  v_bad          text;
  i              int;
  -- H15a · ubicación de entrega (opcional, detrás de module_mapa)
  v_location     jsonb;
  v_loc_info     jsonb;
  v_loc_lat      numeric;
  v_loc_lng      numeric;
  v_loc_source   text;
  v_loc_acc      numeric;
  -- H16 · cliente frecuente del local (opcional, detrás de module_clientes)
  v_loyalty      uuid;
  -- DR22 · tarifa de envío por distancia, o la que fija el admin
  v_fee          numeric(10,2) := 0;
  v_fee_source   text;
  v_fee_quote    jsonb;
  v_fee_raw      numeric;
  -- G02 · sucursal y canal, siempre del servidor
  v_branch       uuid;
  v_channel      text;
  -- G03 · el dueño puede todo; el personal, lo que digan sus permisos
  v_is_owner     boolean;
begin
  v_is_owner := public.is_admin();
  -- Desde G03, el personal con orders.create registra pedidos como el panel
  -- (sin límites de intentos ni consentimiento); su sucursal se valida abajo.
  v_is_admin := v_is_owner or public.has_permission('orders.create');

  -- ================= -1) Idempotencia (DR42) ===========================
  -- Si el navegador reintenta con la misma clave, se devuelve el pedido
  -- que ya existe sin volver a descontar stock.
  v_client_ref := public.try_uuid(p_order->>'client_ref');
  if v_client_ref is not null then
    select id, total into v_existing from public.orders where client_ref = v_client_ref;
    if found then
      return jsonb_build_object('ok', true, 'order_id', v_existing.id, 'total', v_existing.total,
        'items', (select count(*) from public.order_items where order_id = v_existing.id),
        'duplicate', true);
    end if;
  end if;

  -- ================= 0) Límite de intentos (antes de cualquier trabajo) ==
  v_phone_raw := nullif(trim(coalesce(p_order->>'customer_phone', '')), '');
  v_phone := nullif(regexp_replace(coalesce(v_phone_raw, ''), '[^0-9]', '', 'g'), '');
  if not v_is_admin then
    v_ip := public.client_ip();
    if public.rate_limit_hit('order_ip_min', v_ip, 10, 60)
       or public.rate_limit_hit('order_ip_hour', v_ip, 40, 3600)
       or (v_phone is not null and public.rate_limit_hit('order_phone_hour', v_phone, 10, 3600))
       -- Red de seguridad global: aunque alguien invente cabeceras, el
       -- total de pedidos públicos por 10 minutos tiene tope.
       or public.rate_limit_hit('order_global', 'all', 120, 600) then
      return jsonb_build_object('ok', false, 'error', 'rate_limited',
        'message', 'Has hecho demasiados intentos seguidos. Espera un minuto y vuelve a intentar.');
    end if;
  end if;

  -- ================= 1) Validación de forma (sin casts) ================
  if p_order is null or jsonb_typeof(p_order) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Los datos del pedido no tienen el formato esperado.');
  end if;

  v_order_type := p_order->>'order_type';
  if v_order_type is null or v_order_type not in ('restaurante','domicilio','reserva','para_llevar') then
    return jsonb_build_object('ok', false, 'error', 'invalid_order_type',
      'message', 'El tipo de pedido no es válido.');
  end if;

  v_payment := coalesce(p_order->>'payment_method', 'pendiente');
  if v_payment not in ('efectivo','tarjeta','transferencia','pendiente') then
    return jsonb_build_object('ok', false, 'error', 'invalid_payment_method',
      'message', 'El método de pago no es válido.');
  end if;

  v_billing_type := coalesce(p_order->>'billing_type', 'consumidor_final');
  if v_billing_type not in ('consumidor_final','factura') then
    return jsonb_build_object('ok', false, 'error', 'invalid_billing_type',
      'message', 'El tipo de comprobante no es válido.');
  end if;

  v_name := nullif(trim(coalesce(p_order->>'customer_name', '')), '');
  if v_name is null then
    return jsonb_build_object('ok', false, 'error', 'missing_name',
      'message', 'Necesitamos un nombre para el pedido.');
  end if;

  -- ================= 1a) Consentimiento informado (LOPDP) ==============
  v_consent := nullif(trim(coalesce(p_order->>'consent_version', '')), '');
  if v_consent is not null and v_consent !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then
    v_consent := null;
  end if;
  if not v_is_admin and v_consent is null then
    return jsonb_build_object('ok', false, 'error', 'missing_consent',
      'message', 'Para hacer el pedido necesitamos que aceptes la política de privacidad y los términos.');
  end if;
  -- La versión vigente vive en la base (seguridad-bd-6): una aceptación
  -- anterior no vale.
  select value #>> '{}' into v_policy from public.app_settings where key = 'privacy_version';
  if not v_is_admin and v_policy ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' and v_consent < v_policy then
    return jsonb_build_object('ok', false, 'error', 'consent_outdated',
      'message', 'La política de privacidad cambió. Vuelve a aceptarla para continuar.');
  end if;

  v_allergy := nullif(trim(coalesce(p_order->>'allergy_notes', '')), '');
  v_health  := lower(coalesce(p_order->>'health_consent', 'false')) in ('true', 't', '1');
  if v_allergy is not null and not v_health then
    return jsonb_build_object('ok', false, 'error', 'missing_consent',
      'message', 'Para guardar tus alergias necesitamos tu autorización expresa: es un dato de salud.');
  end if;

  if char_length(v_name) > 120
     or char_length(coalesce(v_phone_raw, '')) > 30
     or char_length(coalesce(p_order->>'notes', '')) > 500
     or char_length(coalesce(v_allergy, '')) > 300
     or char_length(coalesce(p_order->>'address', '')) > 300
     or char_length(coalesce(p_order->>'delivery_reference', '')) > 300
     or char_length(coalesce(p_order->>'billing_name', '')) > 120
     or char_length(coalesce(p_order->>'billing_email', '')) > 254
     or char_length(coalesce(p_order->>'billing_address', '')) > 300
     or char_length(coalesce(p_order->>'payment_receipt_url', '')) > 500 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Alguno de los datos es demasiado largo.');
  end if;

  -- ================= 1b) Teléfono y dirección (regla B12) ===============
  -- El teléfono es la llave de los límites y el único contacto en domicilio
  -- y reserva: si viene, tiene de 7 a 15 dígitos; para esos dos tipos el
  -- público lo necesita sí o sí.
  if v_phone_raw is not null and (v_phone is null or char_length(v_phone) not between 7 and 15) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El teléfono debe tener entre 7 y 15 dígitos.');
  end if;
  v_address := nullif(trim(coalesce(p_order->>'address', '')), '');
  if v_order_type = 'domicilio' and v_address is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Necesitamos la dirección de entrega.');
  end if;

  -- ================= 1b-0) Sucursal y canal (G02) ======================
  -- Los pone el servidor. La web va a la sucursal predeterminada; el personal
  -- puede indicar otra sucursal abierta. El canal sale de quién registra el
  -- pedido: «web» si es el cliente; si es el personal, según el tipo.
  v_branch := public.default_branch_id();
  if v_is_admin and coalesce(p_order->>'branch_id', '') <> '' then
    select id into v_branch from public.branches
     where id = public.try_uuid(p_order->>'branch_id')
       and tenant_id = public.current_tenant_id() and status = 'active';
    if v_branch is null then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Esa sucursal no existe o no está abierta.');
    end if;
  end if;
  -- G03: el personal solo registra en las sucursales de su alcance.
  if v_is_admin and not v_is_owner and not public.has_permission('orders.create', v_branch) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para registrar pedidos en esa sucursal.');
  end if;
  v_channel := case
    when not v_is_admin then 'web'
    when v_order_type = 'para_llevar' then 'takeaway'
    when v_order_type = 'domicilio' then 'delivery'
    else 'dine_in'
  end;

  -- ================= 1b-bis) Ubicación de entrega (H15a) ================
  -- Opcional: solo en domicilio y con el mapa encendido (module_mapa, H14).
  -- Con el módulo apagado o sin `location`, se ignora: un navegador viejo
  -- o un pedido sin pin funcionan igual. La dirección en texto sigue siendo
  -- obligatoria. Se valida aquí, antes de reservar stock o escribir nada.
  if v_order_type = 'domicilio'
     and jsonb_typeof(p_order->'location') = 'object'
     and public.is_module_enabled('module_mapa') then
    v_location   := p_order->'location';
    v_loc_lat    := round(public.try_numeric(v_location->>'lat'), 4);
    v_loc_lng    := round(public.try_numeric(v_location->>'lng'), 4);
    v_loc_source := coalesce(nullif(v_location->>'source', ''), 'pin');
    v_loc_acc    := round(public.try_numeric(v_location->>'accuracy_m'));
    if v_loc_source not in ('gps', 'pin', 'search')
       or (v_location->>'accuracy_m' is not null
           and (v_loc_acc is null or v_loc_acc not between 0 and 10000)) then
      return jsonb_build_object('ok', false, 'error', 'invalid_location',
        'message', 'No pudimos leer la ubicación del mapa. Vuelve a marcarla.');
    end if;
    v_loc_info := public.delivery_location_info(v_loc_lat, v_loc_lng);
    if not coalesce((v_loc_info->>'ok')::boolean, false) then
      return v_loc_info;
    end if;
  end if;

  -- ================= 1b-bis-2) Tarifa de envío (DR22) ==================
  -- Con ubicación, la tarifa sale de los tramos de Configuración → Envíos
  -- según la distancia en línea recta al pin del local. Fuera del último
  -- tramo manda `delivery_fee_beyond`: se acuerda por WhatsApp (sin tarifa)
  -- o se rechaza. Sin ubicación, sin pin del local o sin tramos no hay
  -- tarifa y se acuerda por WhatsApp, como antes.
  if v_loc_info is not null then
    v_fee_quote := public.delivery_fee_quote((v_loc_info->>'distance_km')::numeric);
    if v_fee_quote->>'status' = 'quoted' then
      v_fee := (v_fee_quote->>'fee')::numeric;
      v_fee_source := 'tarifa';
    elsif v_fee_quote->>'status' = 'beyond' and v_fee_quote->>'mode' = 'reject'
          and not v_is_admin then
      return jsonb_build_object('ok', false, 'error', 'out_of_delivery_range',
        'message', 'Esa dirección está fuera de nuestra zona de entrega. Puedes retirar tu pedido en el local.');
    end if;
  end if;
  -- El admin puede fijar la tarifa a mano (pedido por teléfono, un acuerdo).
  if v_is_admin and v_order_type = 'domicilio'
     and jsonb_typeof(p_order->'delivery_fee') in ('number', 'string') then
    -- Se valida en un numeric sin límite antes de pasarlo al de dos decimales.
    v_fee_raw := round(public.try_numeric(p_order->>'delivery_fee'), 2);
    if v_fee_raw is null or v_fee_raw < 0 or v_fee_raw > 100 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'La tarifa de envío va de 0 a 100 dólares.');
    end if;
    v_fee := v_fee_raw;
    v_fee_source := 'manual';
  end if;

  -- ================= 1b-ter) Cliente frecuente del local (H16) ===========
  -- Solo el admin vincula, solo con module_clientes encendido y solo si el
  -- miembro tiene vigente el consentimiento cliente_frecuente. Si no, se
  -- ignora: sin consentimiento no se vincula nada.
  if v_is_admin and public.is_module_enabled('module_clientes') then
    v_loyalty := public.try_uuid(p_order->>'loyalty_member_id');
    if v_loyalty is not null and not exists (
      select 1
      from public.customer_consents c
      join public.loyalty_members m on m.id = c.member_id
      where c.member_id = v_loyalty and c.purpose = 'cliente_frecuente'
        and c.withdrawn_at is null and m.withdrawn_at is null
    ) then
      v_loyalty := null;
    end if;
  end if;

  if v_billing_type = 'factura'
     and not public.is_valid_billing_id(p_order->>'billing_id') then
    return jsonb_build_object('ok', false, 'error', 'invalid_billing_id',
      'message', 'Para factura necesitamos una cédula (10 dígitos) o RUC (13 dígitos) válidos. Revisa los dígitos.');
  end if;

  -- El correo solo se pide (y se guarda) para la factura: minimización.
  v_email := case when v_billing_type = 'factura'
                  then nullif(trim(coalesce(p_order->>'billing_email', '')), '') end;
  if v_email is not null and v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El correo de facturación no es válido.');
  end if;

  if nullif(p_order->>'payment_receipt_url', '') is not null
     and not public.is_receipt_url(p_order->>'payment_receipt_url') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El comprobante no tiene una dirección válida.');
  end if;

  if v_order_type = 'reserva' then
    v_reservation := public.try_timestamptz(p_order->>'reservation_at');
    if v_reservation is null or not isfinite(v_reservation)
       or v_reservation < now() - interval '5 minutes'
       or v_reservation > now() + interval '90 days' then
      return jsonb_build_object('ok', false, 'error', 'invalid_reservation',
        'message', 'La reserva necesita una fecha y hora futuras, dentro de los próximos 90 días.');
    end if;
    if public.try_int(p_order->>'people_count') is null
       or public.try_int(p_order->>'people_count') not between 1 and 50 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Indica para cuántas personas es la reserva (1 a 50).');
    end if;
  end if;

  -- El teléfono es el único contacto en domicilio y reserva: el público lo
  -- necesita sí o sí. Va después de validar la fecha de la reserva para que
  -- una reserva sin fecha siga respondiendo invalid_reservation.
  if not v_is_admin and v_order_type in ('domicilio', 'reserva') and v_phone is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Necesitamos un teléfono para contactarte por tu pedido.');
  end if;

  if v_order_type = 'restaurante'
     and nullif(p_order->>'table_number', '') is not null
     and (public.try_int(p_order->>'table_number') is null
          or public.try_int(p_order->>'table_number') not between 1 and 9) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'La mesa debe ser un número del 1 al 9.');
  end if;

  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    if v_is_admin and v_order_type = 'reserva' then
      p_items := '[]'::jsonb;
    else
      return jsonb_build_object('ok', false, 'error', 'empty_cart',
        'message', 'El carrito está vacío.');
    end if;
  end if;

  if jsonb_array_length(p_items) > 50 then
    return jsonb_build_object('ok', false, 'error', 'too_many_items',
      'message', 'Máximo 50 productos distintos por pedido.');
  end if;

  select string_agg(coalesce(it->>'menu_item_id', '(vacío)'), ', ')
    into v_bad
  from jsonb_array_elements(p_items) it
  where jsonb_typeof(it) <> 'object'
     or public.try_uuid(it->>'menu_item_id') is null;
  if v_bad is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_items',
      'message', 'Alguno de los productos ya no está disponible. Actualiza la carta.');
  end if;

  if exists (
    select 1 from jsonb_array_elements(p_items) it
    where public.try_int(coalesce(it->>'quantity', '1')) is null
       or public.try_int(coalesce(it->>'quantity', '1')) not between 1 and 99
  ) then
    return jsonb_build_object('ok', false, 'error', 'invalid_quantity',
      'message', 'La cantidad de cada producto debe estar entre 1 y 99.');
  end if;

  if exists (
    select 1 from jsonb_array_elements(p_items) it
    where char_length(coalesce(it->>'notes', '')) > 300
  ) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Las notas de cada producto no pueden pasar de 300 caracteres.');
  end if;

  -- ================= 1c) Tope de pedidos sin pagar por teléfono =========
  if not v_is_admin and v_phone is not null then
    if (select count(*) from public.orders
         where regexp_replace(coalesce(customer_phone, ''), '[^0-9]', '', 'g') = v_phone
           and payment_status = 'pendiente'
           and status in ('nueva', 'preparando', 'motorizado')
           and created_at > now() - interval '24 hours') >= 5 then
      return jsonb_build_object('ok', false, 'error', 'too_many_unpaid',
        'message', 'Ya tienes varios pedidos pendientes de pago con este teléfono. Escríbenos y te ayudamos.');
    end if;
  end if;

  -- ================= 2) Estado: lo fija el servidor ====================
  if v_is_admin then
    if p_order->>'status' in ('nueva','preparando','motorizado','retirada','entregado') then
      v_status := p_order->>'status';
    end if;
    if p_order->>'payment_status' in ('pendiente','pagada','reembolsada') then
      v_pay_status := p_order->>'payment_status';
    end if;
    -- G03: registrar un cobro pide payments.confirm en la sucursal.
    if v_pay_status <> 'pendiente' and not v_is_owner
       and not public.has_permission('payments.confirm', v_branch) then
      return jsonb_build_object('ok', false, 'error', 'forbidden',
        'message', 'No tienes permiso para registrar cobros en esta sucursal.');
    end if;
    -- G05: con turnos de caja, el cobro en efectivo del personal entra en su
    -- turno abierto de esa sucursal (el trigger orders_cash_session lo enlaza).
    if v_pay_status = 'pagada' and v_payment = 'efectivo' and not v_is_owner
       and public.is_module_enabled('module_caja')
       and not exists (select 1 from public.cash_sessions
                        where opened_by = auth.uid() and status = 'open' and branch_id = v_branch) then
      return jsonb_build_object('ok', false, 'error', 'cash_session_required',
        'message', 'Abre tu turno de caja en esta sucursal antes de cobrar en efectivo.');
    end if;
  end if;

  -- ================= 3) Precios desde la base ==========================
  with raw as (
    select
      (it->>'menu_item_id')::uuid                             as menu_item_id,
      coalesce(nullif(it->>'variant_key', ''), nullif(it->>'variant_label', '')) as variant_key,
      coalesce(public.try_int(it->>'quantity'), 1)            as quantity,
      (lower(coalesce(it->>'combo', 'false')) in ('true', 't', '1')) as combo,
      nullif(trim(coalesce(it->>'notes', '')), '')            as notes
    from jsonb_array_elements(p_items) it
  ),
  resolved as (
    select
      jsonb_build_object(
        'menu_item_id',  r.menu_item_id,
        'name',          m.name || case when r.combo then ' (Combo)' else '' end,
        'variant_label', v.label,
        'quantity',      r.quantity,
        'unit_price',    u.unit_price,
        'subtotal',      round(u.unit_price * r.quantity, 2),
        'combo',         r.combo,
        'notes',         r.notes
      ) as line,
      round(u.unit_price * r.quantity, 2) as subtotal
    from raw r
    join public.menu_items m on m.id = r.menu_item_id and m.is_active
    left join lateral (
      select e->>'label' as label, (e->>'price')::numeric as price
      from jsonb_array_elements(coalesce(m.variants, '[]'::jsonb)) e
      where r.variant_key is not null
        and (e->>'key' = r.variant_key or e->>'label' = r.variant_key)
      limit 1
    ) v on true
    cross join lateral (
      select round(
        coalesce(v.price, m.price, 0)
        + case when r.combo then coalesce(m.combo_extra_price, 0) else 0 end
      , 2) as unit_price
    ) u
    where u.unit_price > 0
  )
  select coalesce(jsonb_agg(line), '[]'::jsonb), coalesce(sum(subtotal), 0)
    into v_lines, v_total
  from resolved;

  v_in_count  := jsonb_array_length(p_items);
  v_out_count := jsonb_array_length(v_lines);
  if v_out_count <> v_in_count then
    return jsonb_build_object('ok', false, 'error', 'invalid_items',
      'message', 'Alguno de los productos ya no está disponible. Actualiza la carta.');
  end if;

  if v_total <= 0 and not (v_is_admin and v_order_type = 'reserva') then
    return jsonb_build_object('ok', false, 'error', 'invalid_total',
      'message', 'No pudimos calcular el total del pedido.');
  end if;

  -- ================= 4) Reserva de stock (solo platos con receta) ======
  with raw as (
    select (it->>'menu_item_id')::uuid as menu_item_id,
           coalesce(public.try_int(it->>'quantity'), 1) as quantity
    from jsonb_array_elements(p_items) it
  )
  select array_agg(iid order by iid), array_agg(needed order by iid)
    into v_ids, v_needs
  from (
    select rc.inventory_item_id as iid,
           round(sum(rc.quantity_needed * r.quantity), 3) as needed
    from raw r
    join public.recipes rc on rc.menu_item_id = r.menu_item_id
    group by rc.inventory_item_id
    having sum(rc.quantity_needed * r.quantity) > 0
  ) n;

  if v_ids is not null and array_length(v_ids, 1) > 0 then
    perform 1 from public.inventory_items where id = any(v_ids) order by id for update;

    for i in 1 .. array_length(v_ids, 1) loop
      select quantity, name into v_qty, v_ing from public.inventory_items where id = v_ids[i];

      if v_qty is null then
        return jsonb_build_object('ok', false, 'error', 'invalid_items',
          'message', 'Un ingrediente de tu pedido ya no existe en el inventario.');
      end if;

      if v_qty < v_needs[i] then
        select string_agg(distinct m.name, ', ')
          into v_affected
        from jsonb_array_elements(p_items) it
        join public.recipes rc on rc.menu_item_id = (it->>'menu_item_id')::uuid
        join public.menu_items m on m.id = rc.menu_item_id
        where rc.inventory_item_id = v_ids[i];

        return jsonb_build_object(
          'ok', false, 'error', 'out_of_stock',
          'item', v_affected, 'ingredient', v_ing,
          'available', v_qty, 'needed', v_needs[i],
          'message', 'Hace un momento alguien pidió lo que tú querías. Se nos acabó '
                     || coalesce(v_affected, v_ing)
                     || '. Lo sentimos mucho, por favor elige otra cosa.'
        );
      end if;
    end loop;

    -- H34: cada descuento es un movimiento de venta al costo promedio vigente.
    for i in 1 .. array_length(v_ids, 1) loop
      v_move := public.inventory_apply(v_ids[i], 'venta', -v_needs[i], null, v_order_id, null, null, now());
      if coalesce(v_move->>'ok', 'false') <> 'true' then
        return v_move;
      end if;
    end loop;

    select coalesce(jsonb_object_agg(t.id::text, t.n), '{}'::jsonb)
      into v_consumed
    from unnest(v_ids, v_needs) as t(id, n);
  end if;

  -- ================= 5) Escritura =====================================
  insert into public.orders (
    id, client_ref, customer_name, customer_phone, customer_id, created_by,
    order_type, status, payment_status, payment_method, paid_at, paid_by,
    subtotal, total, delivery_fee, delivery_fee_source, branch_id, channel, notes,
    reservation_at, people_count, table_number,
    address, delivery_reference,
    billing_type, billing_name, billing_id, billing_email, billing_address,
    payment_receipt_url, stock_consumed,
    consent_version, consent_at, allergy_notes, health_consent_at, loyalty_member_id
  ) values (
    v_order_id,
    v_client_ref,
    v_name,
    v_phone,
    -- H11a: un pedido que registra el admin no es suyo; queda sin cliente
    -- y con el admin como creador (canal «local»).
    case when v_is_admin then null else v_uid end,
    case when v_is_admin then v_uid end,
    v_order_type::public.order_type,
    v_status::public.order_status,
    v_pay_status::public.payment_status,
    v_payment::public.payment_method,
    case when v_pay_status = 'pagada' then now() end,
    case when v_pay_status = 'pagada' then v_uid end,
    v_total,
    v_total + v_fee,
    v_fee,
    v_fee_source,
    v_branch,
    v_channel,
    nullif(trim(coalesce(p_order->>'notes', '')), ''),
    case when v_order_type = 'reserva' then v_reservation end,
    case when v_order_type = 'reserva' then public.try_int(p_order->>'people_count') end,
    case when v_order_type = 'restaurante' then nullif(public.try_int(p_order->>'table_number'), 0)::smallint end,
    case when v_order_type = 'domicilio' then v_address end,
    case when v_order_type = 'domicilio' then nullif(trim(coalesce(p_order->>'delivery_reference', '')), '') end,
    v_billing_type::public.billing_type,
    nullif(trim(coalesce(p_order->>'billing_name', '')), ''),
    case when v_billing_type = 'factura' then p_order->>'billing_id' end,
    v_email,
    case when v_billing_type = 'factura' then nullif(trim(coalesce(p_order->>'billing_address', '')), '') end,
    nullif(p_order->>'payment_receipt_url', ''),
    case when v_consumed = '{}'::jsonb then null else v_consumed end,
    v_consent,
    case when v_consent is not null then now() end,
    v_allergy,
    case when v_allergy is not null then now() end,
    v_loyalty
  );

  insert into public.order_items (
    order_id, menu_item_id, name, variant_label, quantity, unit_price, subtotal, combo, notes
  )
  select
    v_order_id,
    (l->>'menu_item_id')::uuid,
    l->>'name',
    l->>'variant_label',
    (l->>'quantity')::int,
    (l->>'unit_price')::numeric,
    (l->>'subtotal')::numeric,
    (l->>'combo')::boolean,
    l->>'notes'
  from jsonb_array_elements(v_lines) l;

  -- H15a: la ubicación validada arriba (coordenadas ya redondeadas a ~11 m).
  if v_loc_info is not null then
    insert into public.order_delivery (order_id, lat, lng, source, accuracy_m, zone_id, cell_id, distance_km)
    values (v_order_id, v_loc_lat, v_loc_lng, v_loc_source, v_loc_acc::int,
            (v_loc_info->>'zone_id')::uuid, v_loc_info->>'cell_id',
            (v_loc_info->>'distance_km')::numeric);
  end if;

  return jsonb_build_object('ok', true, 'order_id', v_order_id, 'total', v_total + v_fee,
    'delivery_fee', v_fee, 'items', v_out_count);

exception
  when unique_violation then
    -- Dos reintentos a la vez con la misma clave: el segundo devuelve el
    -- pedido que ganó la carrera (el stock ya se descontó una sola vez).
    if v_client_ref is not null then
      select id, total into v_existing from public.orders where client_ref = v_client_ref;
      if found then
        return jsonb_build_object('ok', true, 'order_id', v_existing.id, 'total', v_existing.total,
          'items', (select count(*) from public.order_items where order_id = v_existing.id),
          'duplicate', true);
      end if;
    end if;
    raise warning 'create_order falló: % / %', sqlstate, sqlerrm;
    return jsonb_build_object('ok', false, 'error', 'internal_error',
      'message', 'No pudimos procesar el pedido. Intenta de nuevo en un momento.');
  when others then
    raise warning 'create_order falló: % / %', sqlstate, sqlerrm;
    return jsonb_build_object('ok', false, 'error', 'internal_error',
      'message', 'No pudimos procesar el pedido. Intenta de nuevo en un momento.');
end;
$fn$;

revoke all on function public.create_order(jsonb, jsonb) from public;
grant execute on function public.create_order(jsonb, jsonb) to anon, authenticated;
comment on function public.create_order(jsonb, jsonb) is
  'Única vía pública para crear pedidos. Valida y recalcula todo en el servidor, exige el consentimiento vigente, guarda alergias solo con autorización, valida cédula/RUC, teléfono y dirección, limita intentos por IP, teléfono y en total, es idempotente por client_ref, reserva stock con locks ordenados y devuelve {ok:false, error, message} ante cualquier rechazo. Desde H11a, un pedido creado por el admin queda sin customer_id y con created_by = admin. Desde H15a acepta una ubicación de entrega opcional (module_mapa). Desde H16 el admin puede vincular un cliente frecuente con consentimiento vigente (module_clientes). Desde DR22 suma al total la tarifa de envío por distancia (o la que fija el admin) y la guarda en delivery_fee con su origen. Desde G02 pone la sucursal y el canal del pedido. Desde G03 el personal con orders.create registra pedidos en su alcance, y cobrar pide payments.confirm. Desde G05, con module_caja, cobrar en efectivo pide el turno abierto. Desde H34 cada descuento de stock es un movimiento de inventario con su costo.';



-- ---------------------------------------------------------------------
-- 8) Los libros (G16b): el costo de ventas del día como origen
--    inventory_day, solo con el método perpetuo. Con el periódico las
--    compras ya van al costo y no se genera nada.
-- ---------------------------------------------------------------------
create or replace function public.acct_inventory_day_target(p_id text)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_day    date := public.try_date(p_id);
  v_branch uuid := public.default_branch_id();
  v_entity uuid := (select b.legal_entity_id from public.branches b where b.id = public.default_branch_id());
  v_method text := coalesce((select inventory_method from public.accounting_settings
                              where tenant_id = public.current_tenant_id()), 'periodic');
  v_tf     timestamptz;
  v_tt     timestamptz;
  v_cogs   numeric;
  v_lines  jsonb := '[]'::jsonb;
begin
  if v_day is null or v_method <> 'perpetual' then
    return null;
  end if;
  v_tf := v_day::timestamp at time zone 'America/Guayaquil';
  v_tt := (v_day + 1)::timestamp at time zone 'America/Guayaquil';
  -- Lo que salió (ventas y mermas) menos lo que volvió (devoluciones y
  -- ajustes hacia arriba), al costo de cada movimiento.
  select coalesce(round(-sum(m.total_cost), 2), 0) into v_cogs
    from public.inventory_movements m
   where m.tenant_id = public.current_tenant_id()
     and m.kind in ('venta', 'merma', 'ajuste', 'devolucion')
     and m.at >= v_tf and m.at < v_tt;
  if v_cogs <> 0 then
    v_lines := jsonb_build_array(
      jsonb_build_object('key', 'cost_of_sales_food', 'branch_id', v_branch, 'amt', v_cogs),
      jsonb_build_object('key', 'food_inventory', 'branch_id', v_branch, 'amt', -v_cogs));
  end if;
  return jsonb_build_object('entity', v_entity, 'branch', v_branch, 'family', 'inventory',
    'group', 'inventory:' || v_branch, 'memo', 'Costo de ventas del {date}',
    'date', v_day, 'change_date', null, 'lines', v_lines,
    'state', jsonb_build_object('cogs', v_cogs, 'method', v_method));
end $$;
revoke all on function public.acct_inventory_day_target(text) from public, anon, authenticated;

create or replace function public.acct_source_target(p_type text, p_id text)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_t     jsonb;
  v_state jsonb;
  v_start date := (select start_date from public.accounting_settings where tenant_id = public.current_tenant_id());
  v_any   boolean := exists (select 1 from public.journal_source_postings sp
                              where sp.tenant_id = public.current_tenant_id() and sp.source_type = p_type
                                and sp.source_id = p_id);
begin
  v_t := case p_type
    when 'order' then public.acct_order_target(public.try_uuid(p_id))
    when 'driver_cost' then public.acct_driver_cost_target(public.try_uuid(p_id))
    when 'cash_movement' then public.acct_cash_movement_target(public.try_uuid(p_id))
    when 'cash_close' then public.acct_cash_close_target(public.try_uuid(p_id))
    when 'purchase' then public.acct_purchase_target(public.try_uuid(p_id))
    when 'expense' then public.acct_expense_target(p_id)
    when 'payroll_run' then public.acct_payroll_target(p_id)
    when 'termination' then public.acct_termination_target(public.try_uuid(p_id))
    when 'profit_sharing' then public.acct_profit_sharing_target(public.try_uuid(p_id))
    -- G15b: la depreciación de un mes cerrado, una baja o el impuesto diferido.
    when 'depreciation_period' then public.acct_depreciation_target(public.try_uuid(p_id))
    when 'asset_event' then public.acct_asset_event_target(p_id)
    -- H34: el costo de ventas de un día (método perpetuo).
    when 'inventory_day' then public.acct_inventory_day_target(p_id)
  end;
  if v_t is null then
    if not v_any then
      return null;
    end if;
    select sp.state into v_state from public.journal_source_postings sp
     where sp.tenant_id = public.current_tenant_id() and sp.source_type = p_type and sp.source_id = p_id
     order by sp.created_at desc limit 1;
    return jsonb_build_object('entity', null, 'branch', v_state->>'branch', 'family', v_state->>'family',
      'group', v_state->>'group', 'memo', v_state->>'memo',
      'change_date', case when p_type in ('order', 'driver_cost')
                          then (select (max(e.at) at time zone 'America/Guayaquil')::date from public.order_events e
                                 where e.order_id = public.try_uuid(p_id)) end,
      'lines', '[]'::jsonb, 'state', jsonb_build_object('deleted', true));
  end if;
  if v_start is null or (public.try_date(v_t->>'date') < v_start and not v_any) then
    return null;
  end if;
  return v_t;
end $$;
revoke all on function public.acct_source_target(text, text) from public, anon, authenticated;

create or replace function public.acct_generate_core(p_from date, p_to date, p_after text default null,
                                                     p_limit int default null)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max_errors constant int := 50;
  v_s         public.accounting_settings%rowtype;
  v_after_t   text := split_part(p_after, ':', 1);
  v_after_id  text := substr(p_after, strpos(p_after, ':') + 1);
  v_last      text;
  v_more      boolean := false;
  v_done      int := 0;
  v_today     date := (now() at time zone 'America/Guayaquil')::date;
  v_tenant    uuid := public.current_tenant_id();
  v_from      date;
  v_to        date;
  v_tf        timestamptz;
  v_tt        timestamptz;
  v_missing   text;
  v_src       record;
  v_r         text;
  v_j         jsonb;
  v_touched   uuid[] := '{}';
  v_synced    int := 0;
  v_unchanged int := 0;
  v_skipped   int := 0;
  v_nerr      int := 0;
  v_errors    jsonb := '[]'::jsonb;
begin
  select * into v_s from public.accounting_settings where tenant_id = v_tenant;
  if v_s.start_date is null then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', 'Primero el dueño pone la fecha de inicio de los libros (Contabilidad → Periodos).');
  end if;
  select string_agg(r.key, ', ' order by r.sort_order) into v_missing from public.ledger_roles r
   where not exists (select 1 from public.ledger_role_accounts m where m.tenant_id = v_tenant and m.role = r.key);
  if v_missing is not null then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', format('Asigna una cuenta a cada rol del sistema (Contabilidad → Plan de cuentas): falta %s.', v_missing));
  end if;
  -- Una corrida a la vez (la del cron, la del botón y la del cierre).
  perform pg_advisory_xact_lock(hashtext('ojo.acct_generate:' || v_tenant::text));
  v_from := greatest(p_from, v_s.start_date);
  v_to := least(p_to, v_today);
  if v_to >= v_from then
    v_tf := v_from::timestamp at time zone 'America/Guayaquil';
    v_tt := (v_to + 1)::timestamp at time zone 'America/Guayaquil';
    for v_src in
      with months as (
        select g::date as m from generate_series(date_trunc('month', v_from::timestamp),
                                                 date_trunc('month', v_to::timestamp), interval '1 month') g
         where (g + interval '1 month')::date - 1 <= v_to)
      select x.t, x.id from (
        select 'order'::text as t, o.id::text as id from public.orders o
         where o.payment_status <> 'pendiente'
           and coalesce(o.paid_at, o.created_at) >= v_tf and coalesce(o.paid_at, o.created_at) < v_tt
        union select 'order', e.order_id::text from public.order_events e
         where e.at >= v_tf and e.at < v_tt
           and (exists (select 1 from public.orders o where o.id = e.order_id)
                or exists (select 1 from public.journal_source_postings sp
                            where sp.tenant_id = v_tenant and sp.source_type = 'order'
                              and sp.source_id = e.order_id::text))
        union select 'driver_cost', d.order_id::text from public.order_delivery d
         where d.tenant_id = v_tenant and d.dispatched_at >= v_tf and d.dispatched_at < v_tt
        union select 'driver_cost', e.order_id::text from public.order_events e
         where e.at >= v_tf and e.at < v_tt and e.event in ('estado', 'eliminado')
           and (exists (select 1 from public.order_delivery d
                         where d.order_id = e.order_id and d.dispatched_at is not null)
                or exists (select 1 from public.journal_source_postings sp
                            where sp.tenant_id = v_tenant and sp.source_type = 'driver_cost'
                              and sp.source_id = e.order_id::text))) x
       -- Un pedido aprobado después de su último cambio (eventos y facturas) no cambió
       -- (estrictamente después: en una misma transacción now() no avanza).
       where x.t <> 'order'
          or not exists (select 1 from public.journal_source_postings sp
                           join public.journal_entries je on je.id = sp.entry_id and je.status = 'posted'
                          where sp.tenant_id = v_tenant and sp.source_type = 'order' and sp.source_id = x.id
                            and sp.created_at > greatest(
                                  coalesce((select max(ev.at) from public.order_events ev
                                             where ev.order_id = public.try_uuid(x.id)), sp.created_at),
                                  coalesce((select max(greatest(i.created_at, i.authorized_at))
                                              from public.electronic_invoices i
                                             where i.order_id = public.try_uuid(x.id)), sp.created_at)))
      union select 'cash_movement', m.id::text from public.cash_movements m
       where m.tenant_id = v_tenant
         and ((m.created_at >= v_tf and m.created_at < v_tt) or (m.approved_at >= v_tf and m.approved_at < v_tt)
              or (m.rejected_at >= v_tf and m.rejected_at < v_tt))
      union select 'cash_close', s.id::text from public.cash_sessions s
       where s.tenant_id = v_tenant and s.status = 'closed' and s.closed_at >= v_tf and s.closed_at < v_tt
      union select 'purchase', p.id::text from public.purchases p
       where (p.purchased_at >= v_tf and p.purchased_at < v_tt) or (p.created_at >= v_tf and p.created_at < v_tt)
      union select 'expense', e.id::text || ':' || to_char(mo.m, 'YYYY-MM') from public.expenses e cross join months mo
       where e.scope = 'restaurante' and e.start_date <= (mo.m + interval '1 month')::date - 1
         and (e.end_date is null or e.end_date >= mo.m)
      union select 'expense', sp.source_id from public.journal_source_postings sp cross join months mo
       where sp.tenant_id = v_tenant and sp.source_type = 'expense' and split_part(sp.source_id, ':', 2) = to_char(mo.m, 'YYYY-MM')
      union select 'payroll_run', r.id::text || ':' || coalesce(sl.snapshot->>'legal_entity_id', b.legal_entity_id::text)
        from public.payroll_runs r join public.payroll_slips sl on sl.run_id = r.id
        join public.branches b on b.id = sl.branch_id
       where r.tenant_id = v_tenant and r.status = 'closed'
         and ((r.period + interval '1 month')::date - 1 between v_from and v_to
              or (r.closed_at >= v_tf and r.closed_at < v_tt))
      union select 'termination', t.id::text from public.employee_terminations t
       where t.tenant_id = v_tenant and t.status in ('approved', 'paid', 'cancelled')
         and (t.terminated_on between v_from and v_to or (t.approved_at >= v_tf and t.approved_at < v_tt)
              or (t.paid_at >= v_tf and t.paid_at < v_tt) or (t.cancelled_at >= v_tf and t.cancelled_at < v_tt))
      union select 'profit_sharing', r.id::text from public.profit_sharing_runs r
       where r.tenant_id = v_tenant and r.status in ('approved', 'paid')
         and (make_date(r.fiscal_year, 12, 31) between v_from and v_to
              or (r.approved_at >= v_tf and r.approved_at < v_tt))
      -- G15b: los meses de depreciación cerrados (por su último día o por
      -- cuándo se cerraron), las bajas y los cierres del ejercicio.
      union select 'depreciation_period', dp.id::text from public.depreciation_periods dp
       where dp.tenant_id = v_tenant
         and (((dp.period + interval '1 month' - interval '1 day')::date between v_from and v_to)
              or (dp.closed_at >= v_tf and dp.closed_at < v_tt))
      union select 'asset_event', 'disposal:' || d.asset_id from public.asset_disposals d
       where d.tenant_id = v_tenant
         and (d.disposed_on between v_from and v_to or (d.created_at >= v_tf and d.created_at < v_tt))
      union select 'asset_event', 'deferred:' || y.id from public.asset_year_closes y
       where y.tenant_id = v_tenant
         and (make_date(y.fiscal_year, 12, 31) between v_from and v_to
              or (y.closed_at >= v_tf and y.closed_at < v_tt))
      -- H34: los días con salidas o devoluciones de inventario (costo de ventas).
      union select 'inventory_day', to_char(m.at at time zone 'America/Guayaquil', 'YYYY-MM-DD')
        from public.inventory_movements m
       where m.tenant_id = v_tenant and m.kind in ('venta', 'merma', 'ajuste', 'devolucion')
         and m.at >= v_tf and m.at < v_tt
      -- Lo pendiente se recalcula siempre (una cuenta reasignada, un cambio).
      union select sp.source_type, sp.source_id from public.journal_source_postings sp
        join public.journal_entries e on e.id = sp.entry_id
       where e.tenant_id = v_tenant and e.status = 'draft'
      -- Lo que contabilidad clasificó en el rango (de un gasto, cada mes que tenga).
      union select x.source_type, x.source_id::text from public.journal_source_accounts x
       where x.tenant_id = v_tenant and x.source_type <> 'expense' and x.set_at >= v_tf and x.set_at < v_tt
      union select 'expense', sp.source_id from public.journal_source_postings sp
        join public.journal_source_accounts x on x.tenant_id = sp.tenant_id and x.source_type = 'expense'
                                             and split_part(sp.source_id, ':', 1) = x.source_id::text
       where sp.tenant_id = v_tenant and sp.source_type = 'expense' and x.set_at >= v_tf and x.set_at < v_tt
      -- Lo borrado que quedó en los libros se revierte con lo guardado.
      union select sp.source_type, sp.source_id from public.journal_source_postings sp
       where sp.tenant_id = v_tenant
         and ((sp.source_type = 'order' and not exists (select 1 from public.orders o where o.id = public.try_uuid(sp.source_id)))
              or (sp.source_type = 'driver_cost'
                  and not exists (select 1 from public.order_delivery d where d.order_id = public.try_uuid(sp.source_id)))
              or (sp.source_type = 'purchase'
                  and not exists (select 1 from public.purchases p where p.id = public.try_uuid(sp.source_id)))
              or (sp.source_type = 'cash_movement'
                  and not exists (select 1 from public.cash_movements m where m.id = public.try_uuid(sp.source_id))))
      order by 1, 2
    loop
      continue when p_after is not null and (v_src.t, v_src.id) <= (v_after_t, v_after_id);
      if p_limit is not null and v_done >= p_limit then
        v_more := true;
        exit;
      end if;
      v_done := v_done + 1;
      v_last := v_src.t || ':' || v_src.id;
      begin
        v_j := public.acct_sync_one(v_src.t, v_src.id, true);
        v_r := v_j->>'result';
        v_touched := v_touched || array(select (x #>> '{}')::uuid
                                          from jsonb_array_elements(coalesce(v_j->'touched', '[]'::jsonb)) x);
        if v_r = 'synced' then v_synced := v_synced + 1;
        elsif v_r = 'unchanged' then v_unchanged := v_unchanged + 1;
        else v_skipped := v_skipped + 1; end if;
      exception when others then
        v_nerr := v_nerr + 1;
        if v_nerr <= c_max_errors then
          v_errors := v_errors || jsonb_build_object('source_type', v_src.t, 'source_id', v_src.id, 'message', sqlerrm);
        end if;
      end;
    end loop;
    -- Las líneas de cada borrador tocado, una sola vez (no por cada origen).
    perform public.acct_rebuild_entry_lines(x) from (select distinct unnest(v_touched) as x) u;
  end if;
  return jsonb_build_object('ok', true, 'from', v_from, 'to', v_to, 'synced', v_synced, 'unchanged', v_unchanged,
    'skipped', v_skipped, 'error_count', v_nerr, 'errors', v_errors,
    'next', case when v_more then v_last end,
    'drafts', (select count(*) from public.journal_entries
                where tenant_id = v_tenant and origin = 'auto' and status = 'draft'));
end $$;
revoke all on function public.acct_generate_core(date, date, text, int) from public, anon, authenticated;


-- ---------------------------------------------------------------------
-- 9) Apertura: cada insumo con stock y sin movimientos recibe el suyo, al
--    último precio de compra conocido (o 0, y el panel lo avisa).
-- ---------------------------------------------------------------------
do $$
declare
  r      record;
  v_cost numeric;
begin
  perform set_config('ojo.stock_move', 'on', true);
  for r in select i.* from public.inventory_items i
            where coalesce(i.quantity, 0) > 0
              and not exists (select 1 from public.inventory_movements m where m.inventory_item_id = i.id)
  loop
    v_cost := coalesce((select p.unit_price from public.purchases p
                         where p.inventory_item_id = r.id and p.unit_price > 0
                         order by p.purchased_at desc limit 1), 0);
    update public.inventory_items set avg_cost = v_cost where id = r.id;
    insert into public.inventory_movements (tenant_id, inventory_item_id, kind, quantity, unit_cost, total_cost,
      balance_after, avg_cost_after, reason)
    values (public.current_tenant_id(), r.id, 'apertura', r.quantity, v_cost, round(r.quantity * v_cost, 4),
      r.quantity, v_cost, 'Saldo inicial (H34)');
  end loop;
  perform set_config('ojo.stock_move', 'off', true);
end $$;
