-- =====================================================================
-- R6b-1 · Los platos y los insumos se archivan, no se borran
-- =====================================================================
-- R6 del dueño (20-oct): «nunca se debe de eliminar nada, solo ya no
-- mostrar, y siempre quede un registro de todo»; «platos e insumos
-- archivados». Hasta hoy el panel los borraba de verdad (con su foto en la
-- bitácora desde P4d): borrar un insumo se llevaba su historial de
-- movimientos y cambiaba los meses pasados de Finanzas, y borrar un plato
-- dejaba sus líneas vendidas sin plato (otra tarifa de IVA al recalcular).
--
-- - archived_at en menu_items e inventory_items; sin DELETE por la API (ni
--   el dueño). La fecha la pone la base.
-- - Un plato archivado no se ve en la web ni se vende (queda oculto).
-- - Un insumo que está en la receta o en los cambios de un plato vigente no
--   se archiva: la base dice en cuáles.
-- - La fecha de archivado la pone la base y no se reescribe.
-- - register_purchase: comprar un insumo archivado lo vuelve a la lista.
-- Idempotente.
-- =====================================================================

alter table public.menu_items add column if not exists archived_at timestamptz;
alter table public.inventory_items add column if not exists archived_at timestamptz;
comment on column public.menu_items.archived_at is
  'R6b: archivado (ya no se ve ni se vende; se restaura desde Menú → Archivados). Los platos no se borran.';
comment on column public.inventory_items.archived_at is
  'R6b: archivado (sale de las listas; se restaura desde Inventario → Archivados). Los insumos no se borran: se pierde su historial.';
revoke delete on public.menu_items from anon, authenticated;
revoke delete on public.inventory_items from anon, authenticated;

create or replace function public.menu_item_archive_guard()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.archived_at is not null then
    -- La fecha es la de la base, y archivado no se ve ni se vende.
    new.archived_at := case when tg_op = 'INSERT' or old.archived_at is null then now()
                            else old.archived_at end;
    new.is_active := false;
  end if;
  return new;
end $$;
revoke all on function public.menu_item_archive_guard() from public, anon, authenticated;
drop trigger if exists trg_menu_item_archive_guard on public.menu_items;
create trigger trg_menu_item_archive_guard
  before insert or update of archived_at, is_active on public.menu_items
  for each row execute function public.menu_item_archive_guard();

create or replace function public.inventory_item_archive_guard()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare
  v_dishes text;
begin
  if new.archived_at is null then
    return new;
  end if;
  if tg_op = 'UPDATE' and old.archived_at is not null then
    -- Ya archivado: la fecha no se reescribe.
    new.archived_at := old.archived_at;
    return new;
  end if;
  if tg_op = 'UPDATE' then
    select string_agg(distinct x.name, ', ' order by x.name) into v_dishes
      from (select m.name from public.recipes r
              join public.menu_items m on m.id = r.menu_item_id
             where r.inventory_item_id = new.id and m.archived_at is null
            union
            select m.name from public.menu_item_components c
              join public.menu_items m on m.id = c.menu_item_id
             where c.inventory_item_id = new.id and c.is_active and m.archived_at is null) x;
    if v_dishes is not null then
      raise exception 'Este insumo está en la receta de: %. Quítalo de esas recetas antes de archivarlo.', v_dishes
        using errcode = 'P0001';
    end if;
  end if;
  new.archived_at := now();
  return new;
end $$;
revoke all on function public.inventory_item_archive_guard() from public, anon, authenticated;
drop trigger if exists trg_inventory_item_archive_guard on public.inventory_items;
create trigger trg_inventory_item_archive_guard
  before insert or update of archived_at on public.inventory_items
  for each row execute function public.inventory_item_archive_guard();

-- register_purchase v4: comprar un insumo archivado lo vuelve a la lista.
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
revoke all on function public.register_purchase(jsonb, boolean) from public, anon;
grant execute on function public.register_purchase(jsonb, boolean) to authenticated;
