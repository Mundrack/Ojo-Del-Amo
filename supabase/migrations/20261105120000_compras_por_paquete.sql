-- =====================================================================
-- D128 · Compras por paquete (5-nov-2026)
--
-- La dueña (5-nov): el queso se usa en lonjas pero se compra en paquetes;
-- el té helado se usa en cucharadas y se compra en fundas. Hasta aquí una
-- compra ligada a un insumo iba en la unidad del insumo (D89, F-318: «hoy no
-- hay conversiones»). Desde esta migración:
--
--   1. inventory_items.purchase_unit y purchase_factor: la unidad en que se
--      compra (el paquete) y cuántas unidades del insumo trae; las dos o
--      ninguna, el factor mayor que 0 y la unidad distinta de la del insumo.
--   2. purchases.stock_factor (1 por omisión): el factor con que entró esa
--      compra, congelado.
--   3. register_purchase v8: en la unidad de compra, al stock entra la
--      cantidad por el factor y al costo el precio entre el factor. El total
--      de la compra (cantidad × precio) y la contabilidad no cambian.
--   4. void_purchase v5 y delete_purchase v4: devuelven la cantidad por el
--      factor congelado.
--
-- Idempotente (add column if not exists, constraints que se miran antes,
-- create or replace) y no destructiva: las compras de antes quedan con 1.
-- =====================================================================

-- ---------------------------------------------------------------------
-- §1) La unidad de compra del insumo
-- ---------------------------------------------------------------------
alter table public.inventory_items add column if not exists purchase_unit text;
alter table public.inventory_items add column if not exists purchase_factor numeric(12,4);
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'inventory_items_purchase_factor_range'
                    and conrelid = 'public.inventory_items'::regclass) then
    alter table public.inventory_items add constraint inventory_items_purchase_factor_range
      check (purchase_factor is null or (purchase_factor > 0 and purchase_factor <= 100000));
  end if;
  if not exists (select 1 from pg_constraint where conname = 'inventory_items_purchase_unit_check'
                    and conrelid = 'public.inventory_items'::regclass) then
    alter table public.inventory_items add constraint inventory_items_purchase_unit_check
      check ((purchase_unit is null) = (purchase_factor is null)
             and (purchase_unit is null
                  or (char_length(btrim(purchase_unit)) between 1 and 30 and purchase_unit <> unit)));
  end if;
end $$;
comment on column public.inventory_items.purchase_unit is
  'D128 (5-nov): la unidad en que se compra el insumo («paquete», «funda»), distinta de la suya; con purchase_factor, o ninguna de las dos.';
comment on column public.inventory_items.purchase_factor is
  'D128 (5-nov): cuántas unidades del insumo trae una unidad de compra (un paquete de 12 lonjas: 12). register_purchase lo usa y lo congela en purchases.stock_factor.';

-- ---------------------------------------------------------------------
-- §2) El factor de cada compra, congelado
-- ---------------------------------------------------------------------
alter table public.purchases add column if not exists stock_factor numeric(12,4) not null default 1;
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'purchases_stock_factor_range'
                    and conrelid = 'public.purchases'::regclass) then
    alter table public.purchases add constraint purchases_stock_factor_range
      check (stock_factor > 0 and stock_factor <= 100000);
  end if;
end $$;
comment on column public.purchases.stock_factor is
  'D128 (5-nov): cuántas unidades del insumo entraron al stock por cada unidad de la compra (1 si va en la unidad del insumo). Lo fija register_purchase y lo leen void_purchase y delete_purchase: cambiar después el del insumo no cambia lo que se devuelve.';

-- ---------------------------------------------------------------------
-- §3) register_purchase v8 (D128). La v7 es
--     20261104120000_stock_por_sucursal_saldos_y_consumos.sql:1936; el
--     cambio es la unidad de compra del insumo y su factor.
-- ---------------------------------------------------------------------
create or replace function public.register_purchase(p jsonb, p_apply_stock boolean default true)
returns jsonb
language plpgsql security definer
set search_path = public
as $fn$
declare
  -- D89 (F-317): además del mes en curso, cuántos días hacia atrás.
  c_back_days constant int := 7;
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
  v_today  date;
  v_day    date;
  v_floor  date;
  v_item_unit text;
  v_item_name text;
  -- D128: la unidad de compra del insumo (el paquete) y cuánto trae, y el
  -- factor con que esta compra entra al stock (1 si va en la unidad del insumo).
  v_item_pu   text;
  v_item_pf   numeric;
  v_factor    numeric := 1;
  -- D117: la sucursal de la compra (por omisión, la principal).
  v_branch uuid := coalesce(public.try_uuid(p->>'branch_id'), public.default_branch_id());
begin
  -- DR34 (B9.1): el dueño, o quien administra los gastos o lleva el
  -- inventario, las del local (las del hogar son del dueño).
  if not (public.is_admin()
          or public.has_permission('expenses.manage', v_branch)
          or public.has_permission('inventory.manage', v_branch)) then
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
  -- D117: una sucursal del negocio que no esté cerrada; la del hogar, la principal.
  if v_scope = 'hogar' then
    v_branch := public.default_branch_id();
  end if;
  if (coalesce(p->>'branch_id', '') <> '' and public.try_uuid(p->>'branch_id') is null)
     or not exists (select 1 from public.branches b
                     where b.id = v_branch and b.tenant_id = public.current_tenant_id() and b.status <> 'closed') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Esa sucursal no existe o está cerrada.');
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
  -- D89 (F-317): la fecha la elige quien registra, dentro de la ventana:
  -- nunca futura y, hacia atrás, hasta el primer día del mes en curso o
  -- hasta 7 días, lo que sea más antiguo (días de Quito). Una sesión de
  -- mantenimiento (la semilla, un respaldo; nunca la API, que entra como
  -- authenticator) carga compras históricas con ojo.purchase_backfill.
  v_today := (now() at time zone 'America/Guayaquil')::date;
  v_day   := (v_at at time zone 'America/Guayaquil')::date;
  v_floor := least(date_trunc('month', v_today)::date, v_today - c_back_days);
  if (v_day > v_today or v_day < v_floor)
     and not (session_user <> 'authenticator'
              and coalesce(current_setting('ojo.purchase_backfill', true), '') = 'on') then
    return jsonb_build_object('ok', false, 'error', 'invalid_date',
      'message', format('La fecha de la compra va del %s a hoy (%s): nunca futura y, hacia atrás, dentro del mes en curso o de los últimos %s días. Una compra más antigua se registra con el contador, como un ajuste.',
                        to_char(v_floor, 'DD/MM/YYYY'), to_char(v_today, 'DD/MM/YYYY'), c_back_days));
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
  end if;
  -- D89 (F-318): ligada a un insumo (elegido o hallado por su nombre, sume
  -- o no al stock), la compra va en la unidad del insumo: 3 «unidad» no son
  -- 3 kg. D128 (5-nov): o en su unidad de compra (el paquete), que entra al
  -- stock por su factor (2 paquetes de 12 lonjas son 24 lonjas).
  if v_inv is not null then
    select i.unit, i.name, i.purchase_unit, i.purchase_factor
      into v_item_unit, v_item_name, v_item_pu, v_item_pf
      from public.inventory_items i where i.id = v_inv;
    if found and v_item_pu is not null and v_unit = v_item_pu then
      v_factor := v_item_pf;
    elsif found and v_item_unit is distinct from v_unit then
      return jsonb_build_object('ok', false, 'error', 'invalid_unit',
        'message', case when v_item_pu is null
          then format('«%s» se lleva en %s: la compra va en esa unidad.', left(v_item_name, 60), v_item_unit)
          else format('«%s» se compra en %s (%s %s cada uno) o en %s.', left(v_item_name, 60), v_item_pu,
                      trim_scale(v_item_pf), v_item_unit, v_item_unit) end);
    end if;
  end if;
  if v_apply then
    -- R6b: comprar un insumo archivado lo vuelve a la lista.
    update public.inventory_items set archived_at = null where id = v_inv and archived_at is not null;
    if v_inv is null then
      -- Nace vacío: la compra es su primer movimiento.
      insert into public.inventory_items (name, unit, quantity, category)
      values (v_name, v_unit, 0, 'otros')
      returning id into v_inv;
    end if;
  end if;

  -- D128: el factor queda congelado en la compra (anularla después de
  -- cambiar el del insumo devuelve lo que entró).
  insert into public.purchases (item_name, inventory_item_id, quantity, unit, unit_price, purchased_at, notes, scope, stock_applied,
                                branch_id, stock_factor)
  values (v_name, v_inv, v_qty, v_unit, v_price, v_at, nullif(trim(coalesce(p->>'notes', '')), ''),
          v_scope::public.expense_scope, v_apply, v_branch, v_factor)
  returning id into v_pid;

  if v_apply then
    -- H34: la entrada al precio de la compra (si es 0, no mueve el promedio).
    -- D128: en la unidad del insumo: la cantidad por el factor y el costo
    -- por unidad del insumo (el total de la compra no cambia).
    v_move := public.inventory_apply(v_inv, 'compra', v_qty * v_factor, v_price / v_factor, null, v_pid, null, v_at,
                                     v_branch);
    if coalesce(v_move->>'ok', 'false') <> 'true' then
      raise exception 'inventory_apply: %', v_move->>'message';
    end if;
  end if;

  -- F-323: la huella de la compra, con su scope (D60: el hogar solo lo ve el dueño).
  perform public.log_audit('purchases.registered', 'purchases', v_pid::text,
    jsonb_build_object('name', v_name, 'quantity', v_qty, 'unit', v_unit, 'unit_price', v_price,
                       'total', round(v_qty * v_price, 2), 'purchased_at', v_at, 'scope', v_scope,
                       'stock_applied', v_apply, 'branch_id', v_branch,
                       'stock_factor', v_factor, 'stock_quantity', v_qty * v_factor));

  return jsonb_build_object('ok', true, 'purchase_id', v_pid, 'inventory_item_id', v_inv, 'scope', v_scope,
    'avg_cost', v_move->'avg_cost', 'stock_quantity', v_qty * v_factor);
exception when others then
  raise warning 'register_purchase falló: % / %', sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error', 'message', 'No se pudo registrar la compra.');
end;
$fn$;
revoke all on function public.register_purchase(jsonb, boolean) from public, anon, authenticated;
grant execute on function public.register_purchase(jsonb, boolean) to authenticated;
comment on function public.register_purchase(jsonb, boolean) is
  'H05 y R6b-2: registra una compra del restaurante (y, si se pide, la suma al stock al precio de la compra: H34) o del hogar (nunca toca el inventario). El dueño o quien tiene expenses.manage o inventory.manage (DR34); el hogar, solo el dueño. La fecha va del primer día del mes en curso o de 7 días atrás (lo más antiguo) a hoy, salvo una sesión de mantenimiento con ojo.purchase_backfill (D89, F-317); ligada a un insumo, en su unidad (D89, F-318). Desde D117, p.branch_id (por omisión, la principal; del negocio y no cerrada): la compra entra al stock de esa sucursal y el permiso se mira allí; la del hogar va a la principal. Deja «purchases.registered» en la bitácora con el scope y la sucursal (F-323). Desde D128 (5-nov), ligada a un insumo con unidad de compra (purchase_unit, purchase_factor), también va en esa unidad: al stock entra la cantidad por el factor, al costo el precio entre el factor, y el factor queda congelado en purchases.stock_factor; el total de la compra no cambia.';

-- ---------------------------------------------------------------------
-- §4) void_purchase v5 (D128). La v4 es
--     20261104120000_stock_por_sucursal_saldos_y_consumos.sql:2089; el
--     cambio es devolver la cantidad por el factor congelado.
-- ---------------------------------------------------------------------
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
  -- D128: lo que entró al stock (la cantidad por el factor congelado) y su costo.
  v_in       numeric;
  v_cost     numeric;
begin
  -- DR34 (B9.1): el dueño, o quien administra los gastos o lleva el
  -- inventario, las del local (las del hogar son del dueño).
  if not (public.is_admin()
          or public.has_permission('expenses.manage')
          or public.has_permission('inventory.manage')) then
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
  -- D117: el permiso, en la sucursal de la compra.
  if not (public.is_admin()
          or public.has_permission('expenses.manage', v_p.branch_id)
          or public.has_permission('inventory.manage', v_p.branch_id)) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño o quien administra los gastos de esa sucursal anula sus compras.');
  end if;
  if v_p.voided_at is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Esa compra ya está anulada.');
  end if;
  v_in := v_p.quantity * v_p.stock_factor;
  v_cost := v_p.unit_price / v_p.stock_factor;

  if v_p.scope = 'restaurante' and v_p.stock_applied is true and v_p.inventory_item_id is not null then
    -- D117: el saldo de la sucursal de la compra, con el insumo bloqueado.
    -- El bloqueo va en su propia sentencia y la lectura en la siguiente: el
    -- saldo está en otra tabla, y la sentencia que espera el bloqueo solo
    -- refresca la fila bloqueada; la siguiente ya ve la venta que se
    -- confirmó mientras tanto.
    perform 1 from public.inventory_items where id = v_p.inventory_item_id for update;
    if found then
      v_stock := public.inventory_branch_quantity(v_p.inventory_item_id, v_p.branch_id);
      -- Si parte del insumo ya se usó, el stock no baja de cero. Sale como una
      -- compra en negativo (F-51): no es costo ni merma, es deshacer la entrada.
      -- D58 (F-316): al precio de la compra, para deshacer también su aporte
      -- al costo promedio.
      v_short := v_stock < v_in;
      if least(v_stock, v_in) > 0 then
        v_move := public.inventory_apply(v_p.inventory_item_id, 'compra', -least(v_stock, v_in), v_cost, null,
                    v_p.id, 'Compra anulada: ' || left(v_p.item_name, 80), now(), v_p.branch_id);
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
                             'stock_factor', v_p.stock_factor, 'reason', v_reason));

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
  'R6b-2: anula una compra con su motivo (no se borra): devuelve su stock como compra en negativo (F-51), al precio de la compra, y deshace su aporte al costo promedio (D58; con piso 0, y sin cambiarlo si no queda stock); sale de Finanzas y el motor contable la revierte. El dueño o quien tiene expenses.manage o inventory.manage (DR34) en la sucursal de la compra (D117), cuyo stock es el que baja; el hogar, solo el dueño. Deja «purchases.voided» en la bitácora con el scope de la compra. Desde D128 devuelve lo que entró al stock: la cantidad por purchases.stock_factor, al precio entre el factor.';

-- ---------------------------------------------------------------------
-- §5) delete_purchase v4 (D128, solo el mantenimiento). La v3 es
--     20261104120000_stock_por_sucursal_saldos_y_consumos.sql:2184.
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
  v_move     jsonb;
  -- D128: lo que entró al stock (la cantidad por el factor congelado).
  v_in       numeric;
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
  v_in := v_p.quantity * v_p.stock_factor;

  if v_p.scope = 'restaurante' and v_p.stock_applied is true and v_p.inventory_item_id is not null then
    -- D117: el saldo de la sucursal de la compra, con el insumo bloqueado.
    -- El bloqueo va en su propia sentencia y la lectura en la siguiente: el
    -- saldo está en otra tabla, y la sentencia que espera el bloqueo solo
    -- refresca la fila bloqueada; la siguiente ya ve la venta que se
    -- confirmó mientras tanto.
    perform 1 from public.inventory_items where id = v_p.inventory_item_id for update;
    if found then
      v_stock := public.inventory_branch_quantity(v_p.inventory_item_id, v_p.branch_id);
      -- Si parte del insumo ya se usó, el stock no baja de cero (H34: la
      -- salida queda como ajuste, al promedio vigente, con la compra anotada).
      v_short := v_stock < v_in;
      if least(v_stock, v_in) > 0 then
        v_move := public.inventory_apply(v_p.inventory_item_id, 'ajuste', -least(v_stock, v_in), null, null,
                    v_p.id, 'Compra borrada: ' || left(v_p.item_name, 80), now(), v_p.branch_id);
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
revoke all on function public.delete_purchase(uuid) from public, anon, authenticated;
comment on function public.delete_purchase(uuid) is
  'H34 (D117): borra una compra y saca su stock de la sucursal de la compra como ajuste. Solo el mantenimiento: la API la perdió en R6b-2 (las compras se anulan con void_purchase). Desde D128 saca lo que entró: la cantidad por purchases.stock_factor.';
