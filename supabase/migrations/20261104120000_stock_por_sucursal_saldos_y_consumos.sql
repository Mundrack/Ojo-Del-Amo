-- =====================================================================
-- Stock por sucursal (D117; lote 6, 4-nov) · 1 de 2: los saldos y lo que
-- los mueve. Hasta D116 había una sola cantidad por insumo
-- (inventory_items.quantity) para todo el negocio: una venta en una
-- sucursal descontaba del stock de todas, y una sucursal de otro RUC
-- vendía lo que había comprado la principal (D-2 de docs/29).
--
-- §1) La tabla de saldos `inventory_stock` (insumo × sucursal: cantidad,
--     costo promedio y mínimo propio), con RLS y lectura por la sucursal
--     de la fila (`inventory_view_branches()`, la misma regla que pasa a
--     leer `inventory_movements`); `inventory_movements.branch_id` y
--     `transfer_id`; `purchases.branch_id`. Todo el stock de hoy pasa a la principal, y
--     todo el historial queda en ella (el default se evalúa una vez: no
--     reescribe la tabla ni pasa por su guardián de inmutabilidad).
--     `inventory_items.quantity` y `avg_cost` quedan como la caché del
--     total del negocio (Σ de las sucursales y su promedio ponderado).
-- §2) `inventory_apply` v4, la única puerta: bloquea el insumo (el mismo
--     orden global por id de F-16a) y después su fila de la sucursal,
--     calcula el saldo y el promedio de esa sucursal con las fórmulas de la
--     v3 y anota la sucursal en el movimiento. Sin sucursal (el
--     mantenimiento y las pruebas), la del pedido, la de la compra o la
--     principal: una llamada de 8 argumentos sigue andando. Tipo nuevo
--     «traslado» (entra exactamente a su costo, aunque sea 0).
-- §3) El alta de un insumo con stock lo deja en la principal; un cambio de
--     la cantidad del insumo que no viene de inventory_apply (la puerta de
--     mantenimiento con ojo.stock_move) se aplica a la principal.
-- §4) create_order v30: la venta sale del stock de la sucursal del pedido
--     y, al agregar platos, la sucursal es la de la orden (parte 20).
-- §5) Lo demás de un pedido sale y vuelve a su sucursal: cancelar,
--     reactivar, la reserva el día de cocina, aplazarla, borrar, las
--     cortesías y el plato rehecho, anular y quitar (la devolución previa a
--     la merma, al promedio de la sucursal).
-- §6) Compras por sucursal: register_purchase v7, void_purchase v4 y
--     delete_purchase v3 (el permiso, en la sucursal de la compra).
-- §7) adjust_stock v3 (la sucursal, el permiso allí y el insumo bloqueado
--     antes de leer el saldo: parte 19) y `set_stock_minimum`, el mínimo
--     propio de una sucursal.
-- §8) `transfer_stock`: el traslado entre dos sucursales de la misma
--     entidad legal, al costo, con motivo y bitácora.
-- §9) save_branch v6: una sucursal no se cierra con stock.
--
-- Con una sola sucursal todo da exactamente lo de antes (lo prueba
-- scripts/sql/verificar-stock-por-sucursal.sql §1). Idempotente (if not
-- exists, on conflict, create or replace) y no destructiva: no borra datos;
-- solo copia el stock de hoy a la principal. Se revierte con una migración
-- nueva que vuelva a crear las versiones anteriores (las cita cada
-- sección); `inventory_stock` y las columnas nuevas quedan sin uso.
-- Las lecturas (agotado, producción, cobertura, valoración, libro) y los
-- libros contables van en 20261104125000.
-- =====================================================================

-- ---------------------------------------------------------------------
-- §1) Los saldos por sucursal
-- ---------------------------------------------------------------------
create table if not exists public.inventory_stock (
  tenant_id         uuid not null default public.current_tenant_id() references public.tenants(id) on delete cascade,
  inventory_item_id uuid not null references public.inventory_items(id) on delete cascade,
  branch_id         uuid not null references public.branches(id) on delete restrict,
  quantity          numeric(12,3) not null default 0 check (quantity >= 0),
  avg_cost          numeric(14,4) not null default 0 check (avg_cost >= 0),
  -- El mínimo propio de esta sucursal; nulo: rige el del insumo.
  min_quantity      numeric(12,3) check (min_quantity is null or min_quantity >= 0),
  updated_at        timestamptz not null default now(),
  primary key (inventory_item_id, branch_id)
);
create index if not exists inventory_stock_branch_idx on public.inventory_stock (branch_id);
comment on table public.inventory_stock is
  'D117: el stock de cada insumo en cada sucursal (cantidad, costo promedio de esa sucursal y su mínimo propio). Lo escriben solo inventory_apply (la única puerta), el alta de un insumo y set_stock_minimum; inventory_items.quantity y avg_cost son la caché del total del negocio. Los movimientos (inventory_movements, con su sucursal) son la verdad.';
comment on column public.inventory_stock.min_quantity is
  'D117: el mínimo de alerta de esta sucursal; nulo = el del insumo (inventory_items.min_quantity), que vale para cada sucursal.';

-- Las sucursales cuyo inventario ve la sesión: el dueño, todas; el
-- personal, donde tiene inventory.view, inventory.manage o finance.view (la
-- regla de F-158: un permiso de una sucursal no abre las otras). Una sola
-- regla para la RLS de los saldos y los movimientos, la valoración, el
-- libro y el selector de sucursal. Solo devuelve lo de quien la llama.
create or replace function public.inventory_view_branches()
returns uuid[]
language sql stable security definer
set search_path = public
as $$
  select case
    when auth.uid() is null then '{}'::uuid[]
    when public.is_admin() then
      coalesce((select array_agg(b.id order by b.id) from public.branches b
                 where b.tenant_id = public.current_tenant_id()), '{}'::uuid[])
    else coalesce((select array_agg(distinct x order by x)
                     from unnest(public.permission_branches('inventory.view')
                                 || public.permission_branches('inventory.manage')
                                 || public.permission_branches('finance.view')) x), '{}'::uuid[])
  end
$$;
revoke all on function public.inventory_view_branches() from public, anon, authenticated;
grant execute on function public.inventory_view_branches() to authenticated;
comment on function public.inventory_view_branches() is
  'D117: las sucursales cuyo inventario ve la sesión (el dueño, todas; el personal, las de inventory.view, inventory.manage o finance.view). La usan la RLS de inventory_stock e inventory_movements y las lecturas del inventario. Solo responde lo de quien llama.';

alter table public.inventory_stock enable row level security;
revoke all on public.inventory_stock from public, anon, authenticated;
grant select on public.inventory_stock to authenticated;
drop policy if exists inventory_stock_read on public.inventory_stock;
create policy inventory_stock_read on public.inventory_stock
  for select to authenticated
  using (tenant_id = (select public.current_tenant_id())
         and branch_id = any ((select public.inventory_view_branches())::uuid[]));

-- La cantidad y el promedio de una sucursal cambian solo por inventory_apply
-- (el mismo guardián del insumo).
drop trigger if exists trg_inventory_stock_guard on public.inventory_stock;
create trigger trg_inventory_stock_guard
  before update on public.inventory_stock
  for each row execute function public.inventory_quantity_guard();

-- Cada movimiento lleva su sucursal. El default no es volátil: Postgres lo
-- evalúa una vez y lo guarda en el catálogo, sin reescribir la tabla ni
-- disparar trg_inventory_movements_immutable; todo el historial queda en
-- la principal (como orders.branch_id, 20261016140000).
alter table public.inventory_movements
  add column if not exists branch_id uuid not null default public.default_branch_id()
    references public.branches(id) on delete restrict;
alter table public.inventory_movements add column if not exists transfer_id uuid;
comment on column public.inventory_movements.branch_id is
  'D117: la sucursal cuyo stock movió; balance_after y avg_cost_after son los de esa sucursal. El historial anterior a D117 está en la principal.';
comment on column public.inventory_movements.transfer_id is
  'D117: une las dos patas de un traslado (transfer_stock); solo los de tipo traslado la tienen.';
create index if not exists inventory_movements_branch_idx
  on public.inventory_movements (branch_id, inventory_item_id, at desc, id desc);
create index if not exists inventory_movements_transfer_idx
  on public.inventory_movements (transfer_id) where transfer_id is not null;
-- Los movimientos se leen por la sucursal de la fila (antes, con el permiso
-- en todo el negocio; con una sola sucursal es lo mismo).
drop policy if exists inventory_movements_read on public.inventory_movements;
create policy inventory_movements_read on public.inventory_movements
  for select to authenticated
  using (tenant_id = (select public.current_tenant_id())
         and branch_id = any ((select public.inventory_view_branches())::uuid[]));
alter table public.inventory_movements drop constraint if exists inventory_movements_kind_check;
alter table public.inventory_movements add constraint inventory_movements_kind_check
  check (kind in ('compra', 'venta', 'ajuste', 'merma', 'devolucion', 'apertura', 'cortesia', 'traslado'));
alter table public.inventory_movements drop constraint if exists inventory_movements_transfer_check;
alter table public.inventory_movements add constraint inventory_movements_transfer_check
  check ((kind = 'traslado') = (transfer_id is not null));

-- La compra entra al stock de su sucursal (las de hoy, a la principal).
alter table public.purchases
  add column if not exists branch_id uuid not null default public.default_branch_id()
    references public.branches(id) on delete restrict;
create index if not exists purchases_branch_idx on public.purchases (branch_id);
comment on column public.purchases.branch_id is
  'D117: la sucursal a cuyo stock entra la compra (y donde se asienta); las anteriores a D117 y las del hogar, la principal.';

-- El stock de hoy pasa entero a la principal, con su promedio (también el
-- de los insumos archivados, que están en 0). No se recalcula nada: la
-- cantidad que hoy usan las ventas no cambia. Solo el insumo que todavía no
-- tiene ningún saldo: al volver a aplicarse, uno con stock solo en otra
-- sucursal no recibe su total otra vez en la principal (lo duplicaría).
insert into public.inventory_stock (tenant_id, inventory_item_id, branch_id, quantity, avg_cost, min_quantity, updated_at)
select public.current_tenant_id(), i.id, public.default_branch_id(), i.quantity, i.avg_cost, null, now()
  from public.inventory_items i
 where not exists (select 1 from public.inventory_stock s where s.inventory_item_id = i.id)
on conflict (inventory_item_id, branch_id) do nothing;

-- ---------------------------------------------------------------------
-- §2) inventory_apply v4 · la única puerta, por sucursal (D117). La v3 es
--     20261029200000_anular_compra_promedio.sql:39. Se borra la firma de 8
--     argumentos para que no queden dos: las llamadas de 8 siguen
--     resolviendo con la de 10 (los dos últimos tienen default).
-- ---------------------------------------------------------------------
-- El saldo de un insumo en una sucursal (0 si no tiene fila; nulo si el
-- insumo no existe). Quien la usa para decidir ya tiene el insumo bloqueado.
create or replace function public.inventory_branch_quantity(p_item uuid, p_branch uuid)
returns numeric
language sql stable security definer
set search_path = public
as $$
  select coalesce(s.quantity, 0)
    from public.inventory_items i
    left join public.inventory_stock s on s.inventory_item_id = i.id and s.branch_id = p_branch
   where i.id = p_item
$$;
revoke all on function public.inventory_branch_quantity(uuid, uuid) from public, anon, authenticated;
comment on function public.inventory_branch_quantity(uuid, uuid) is
  'D117: el stock de un insumo en una sucursal (0 sin fila; nulo si el insumo no existe). La usan create_order, order_status_guard, order_take_stock, las compras y adjust_stock con el insumo ya bloqueado. Interna.';

drop function if exists public.inventory_apply(uuid, text, numeric, numeric, uuid, uuid, text, timestamptz);
create or replace function public.inventory_apply(
  p_item uuid, p_kind text, p_qty numeric, p_unit_cost numeric default null,
  p_order uuid default null, p_purchase uuid default null, p_reason text default null,
  p_at timestamptz default now(), p_branch uuid default null, p_transfer uuid default null)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_it      public.inventory_items%rowtype;
  v_st      public.inventory_stock%rowtype;
  v_branch  uuid;
  v_qty     numeric := round(coalesce(p_qty, 0), 3);
  v_cost    numeric;
  v_bal     numeric;
  v_avg     numeric;
  v_total   numeric;
  v_tavg    numeric;
  v_where   text;
  v_id      bigint;
begin
  if p_kind not in ('compra', 'venta', 'ajuste', 'merma', 'devolucion', 'apertura', 'cortesia', 'traslado')
     or v_qty = 0 or (p_kind = 'traslado') is distinct from (p_transfer is not null) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Movimiento de inventario no válido.');
  end if;
  -- F-16a: el insumo primero (el candado global por id); su fila de la
  -- sucursal, siempre debajo de él.
  select * into v_it from public.inventory_items where id = p_item for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese insumo ya no existe en el inventario.');
  end if;
  -- Todo llamador de producción pasa la sucursal. Sin ella (el
  -- mantenimiento y las pruebas): la del pedido, la de la compra o la
  -- principal.
  v_branch := coalesce(p_branch,
                       (select o.branch_id from public.orders o where o.id = p_order),
                       (select pu.branch_id from public.purchases pu where pu.id = p_purchase),
                       public.default_branch_id());
  if not exists (select 1 from public.branches b
                  where b.id = v_branch and b.tenant_id = public.current_tenant_id()) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Esa sucursal no es del negocio.');
  end if;
  insert into public.inventory_stock (tenant_id, inventory_item_id, branch_id)
  values (public.current_tenant_id(), p_item, v_branch)
  on conflict (inventory_item_id, branch_id) do nothing;
  select * into v_st from public.inventory_stock
   where inventory_item_id = p_item and branch_id = v_branch for update;
  v_bal := round(v_st.quantity + v_qty, 3);
  if v_bal < 0 then
    -- Con una sola sucursal, el mensaje de siempre; con dos o más, dice dónde.
    if (select count(*) from public.branches where tenant_id = public.current_tenant_id()) > 1 then
      v_where := (select ' en ' || b.name from public.branches b where b.id = v_branch);
    end if;
    return jsonb_build_object('ok', false, 'error', 'out_of_stock', 'ingredient', v_it.name,
      'available', v_st.quantity, 'needed', -v_qty,
      'message', 'No alcanza el stock de ' || v_it.name || coalesce(v_where, '')
                 || ' (hay ' || v_st.quantity::text || ').');
  end if;
  -- Las fórmulas de la v3, sobre el saldo y el promedio de la sucursal.
  if v_qty > 0 then
    if p_kind = 'devolucion' and p_order is not null then
      v_cost := coalesce(p_unit_cost,
        (select m.unit_cost from public.inventory_movements m
          where m.order_id = p_order and m.inventory_item_id = p_item and m.kind = 'venta'
          order by m.id desc limit 1),
        v_st.avg_cost);
    elsif p_kind = 'traslado' then
      -- El traslado entra exactamente al costo con que salió del origen,
      -- aunque sea 0: «sin precio no mueve el promedio» crearía valor.
      v_cost := round(coalesce(p_unit_cost, 0), 4);
    else
      -- Sin costo conocido (o en 0), la entrada no mueve el promedio.
      v_cost := coalesce(nullif(round(p_unit_cost, 4), 0), v_st.avg_cost);
    end if;
    v_avg := case when v_st.quantity > 0 and v_bal > 0
                  then round((v_st.quantity * v_st.avg_cost + v_qty * v_cost) / v_bal, 4)
                  else v_cost end;
  elsif p_kind = 'compra' and nullif(round(p_unit_cost, 4), 0) is not null then
    -- D58 (F-316): anular una compra le quita su aporte al promedio.
    v_cost := round(p_unit_cost, 4);
    v_avg := case when v_bal > 0
                  then greatest(round((v_st.quantity * v_st.avg_cost + v_qty * v_cost) / v_bal, 4), 0)
                  else v_st.avg_cost end;
  else
    v_cost := v_st.avg_cost;
    v_avg := v_st.avg_cost;
  end if;
  perform set_config('ojo.stock_move', 'on', true);
  -- ojo.stock_cache: la caché la escribe esta función (el disparador de
  -- mantenimiento de §3 no la repite en la principal).
  perform set_config('ojo.stock_cache', 'on', true);
  update public.inventory_stock set quantity = v_bal, avg_cost = v_avg, updated_at = now()
   where inventory_item_id = p_item and branch_id = v_branch;
  -- La caché del negocio: el total y su promedio ponderado (Σ q·avg / Σ q);
  -- en 0, el de la sucursal que se movió. Con una sola sucursal, la v3.
  select sum(s.quantity), round(sum(s.quantity * s.avg_cost) / nullif(sum(s.quantity), 0), 4)
    into v_total, v_tavg
    from public.inventory_stock s
   where s.inventory_item_id = p_item;
  update public.inventory_items set quantity = v_total, avg_cost = coalesce(v_tavg, v_avg), updated_at = now()
   where id = p_item;
  perform set_config('ojo.stock_cache', 'off', true);
  perform set_config('ojo.stock_move', 'off', true);
  insert into public.inventory_movements (tenant_id, inventory_item_id, branch_id, kind, quantity, unit_cost, total_cost,
    balance_after, avg_cost_after, purchase_id, order_id, transfer_id, reason, actor, at)
  values (public.current_tenant_id(), p_item, v_branch, p_kind, v_qty, v_cost, round(v_qty * v_cost, 4), v_bal, v_avg,
    p_purchase, p_order, p_transfer, nullif(left(btrim(coalesce(p_reason, '')), 300), ''), auth.uid(),
    coalesce(p_at, now()))
  returning id into v_id;
  return jsonb_build_object('ok', true, 'movement_id', v_id, 'balance', v_bal, 'avg_cost', v_avg,
                            'unit_cost', v_cost, 'branch_id', v_branch);
end $$;
revoke all on function public.inventory_apply(uuid, text, numeric, numeric, uuid, uuid, text, timestamptz, uuid, uuid) from public, anon, authenticated;
comment on function public.inventory_apply(uuid, text, numeric, numeric, uuid, uuid, text, timestamptz, uuid, uuid) is
  'H34 v4 (D117): la única puerta que mueve el stock, por sucursal. Bloquea el insumo y su fila de inventory_stock, aplica las fórmulas del promedio de la v3 sobre esa sucursal (una devolución vuelve al costo de su venta; un traslado entra a su costo exacto), actualiza la caché del total del negocio (inventory_items) y anota la sucursal en el movimiento. Sin p_branch: la del pedido, la de la compra o la principal (solo el mantenimiento y las pruebas). Interna.';

-- ---------------------------------------------------------------------
-- §3) El alta de un insumo y la puerta de mantenimiento (D117, parte 17).
--     inventory_item_lifecycle v2; la v1 es
--     20261013180000_h34_movimientos_de_inventario.sql:109.
-- ---------------------------------------------------------------------
create or replace function public.inventory_item_lifecycle()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  if tg_op = 'INSERT' then
    if coalesce(new.quantity, 0) > 0 then
      -- D117: el saldo inicial entra a la principal.
      insert into public.inventory_stock (tenant_id, inventory_item_id, branch_id, quantity, avg_cost)
      values (public.current_tenant_id(), new.id, public.default_branch_id(), new.quantity, new.avg_cost)
      on conflict (inventory_item_id, branch_id) do nothing;
      insert into public.inventory_movements (tenant_id, inventory_item_id, branch_id, kind, quantity, unit_cost,
        total_cost, balance_after, avg_cost_after, reason, actor)
      values (public.current_tenant_id(), new.id, public.default_branch_id(), 'apertura', new.quantity, new.avg_cost,
        round(new.quantity * new.avg_cost, 4), new.quantity, new.avg_cost, 'Saldo inicial', auth.uid());
    end if;
    return new;
  end if;
  perform set_config('ojo.stock_move', 'on', true);
  return old;
end $$;
revoke all on function public.inventory_item_lifecycle() from public, anon, authenticated;
comment on function public.inventory_item_lifecycle() is
  'H34 v2 (D117): un insumo nuevo con stock nace con su saldo en la principal (inventory_stock) y su movimiento de apertura allí; al borrarlo se van sus movimientos (la cascada pasa por la guarda). Disparador.';

-- Un cambio de la cantidad o del promedio del insumo que no viene de
-- inventory_apply (que pone ojo.stock_cache) es un arreglo de mantenimiento
-- del total (las semillas y las suites que usan ojo.stock_move): se aplica
-- a la principal, para que la caché y las sucursales sigan cuadrando.
create or replace function public.inventory_stock_cache_sync()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare
  v_main  uuid := public.default_branch_id();
  v_other numeric;
begin
  if current_setting('ojo.stock_cache', true) is not distinct from 'on' then
    return null;
  end if;
  select coalesce(sum(s.quantity), 0) into v_other
    from public.inventory_stock s
   where s.inventory_item_id = new.id and s.branch_id <> v_main;
  if new.quantity < v_other then
    raise exception 'El total de % (%) no cubre lo que ya está en las otras sucursales (%): corrige cada sucursal con adjust_stock.',
      new.name, new.quantity, v_other using errcode = 'check_violation';
  end if;
  -- Llegar aquí pidió ojo.stock_move (trg_inventory_quantity_guard), que
  -- es lo mismo que pide el guardián de inventory_stock.
  insert into public.inventory_stock (tenant_id, inventory_item_id, branch_id, quantity, avg_cost)
  values (public.current_tenant_id(), new.id, v_main, new.quantity - v_other, new.avg_cost)
  on conflict (inventory_item_id, branch_id)
  do update set quantity = excluded.quantity, avg_cost = excluded.avg_cost, updated_at = now();
  return null;
end $$;
revoke all on function public.inventory_stock_cache_sync() from public, anon, authenticated;
comment on function public.inventory_stock_cache_sync() is
  'D117: la puerta de mantenimiento: un cambio de inventory_items.quantity o avg_cost hecho con ojo.stock_move y sin pasar por inventory_apply se aplica a la principal (el total nuevo menos lo de las demás sucursales; si no alcanza, check_violation). Disparador.';
drop trigger if exists trg_inventory_stock_cache_sync on public.inventory_items;
create trigger trg_inventory_stock_cache_sync
  after update of quantity, avg_cost on public.inventory_items
  for each row
  when (old.quantity is distinct from new.quantity or old.avg_cost is distinct from new.avg_cost)
  execute function public.inventory_stock_cache_sync();

-- ---------------------------------------------------------------------
-- §4) create_order v30 (D117). La v29 es
--     20261029345000_web_terminos_vigentes_y_transferencia_con_cuenta.sql:81.
--     Tres cambios: la sucursal de la orden al agregar platos (parte 20),
--     el stock de la sucursal del pedido y la sucursal en cada movimiento.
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
  -- F-136: el servicio del pedido (solo en mesa y en las reservas).
  v_service      numeric(12,2) := 0;
  v_in_count     int := 0;
  v_out_count    int := 0;
  v_ids          uuid[];
  v_needs        numeric[];
  v_consumed     jsonb := '{}'::jsonb;
  v_defer        boolean := false;
  v_qty          numeric;
  v_ing          text;
  v_affected     text;
  v_move         jsonb;
  v_mod_err      text;
  v_bad          text;
  i              int;
  -- H15a · ubicación de entrega (opcional, detrás de module_mapa)
  v_location     jsonb;
  v_loc_info     jsonb;
  v_loc_lat      numeric;
  v_loc_lng      numeric;
  v_loc_source   text;
  v_loc_acc      numeric;
  -- 6.1 (22-oct) · a domicilio, el local más cercano (delivery_origin)
  v_origin       jsonb;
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
  -- 1.7 · formas de pago que el dueño enciende para la web
  v_pay_opts     jsonb;
  -- 3b · tarjeta en línea (PayPhone): solo la web, domicilio y para llevar
  v_online       boolean := false;
  -- 6.1 · pedido guiado: porciones unidas al plato, alergias por línea,
  -- especiales para reservas y mesas por sucursal
  v_items          jsonb := '[]'::jsonb;
  v_line_allergens boolean := false;
  v_tables         int;
  v_specials_min   int;
  -- 6.1 B · la cuenta de una reserva (el pedido nace en ella) y agregar
  -- platos a la cuenta que ya tiene pedido.
  v_res_account    uuid := public.try_uuid(nullif(current_setting('ojo.reservation_account', true), ''));
  v_preorder       boolean := coalesce(current_setting('ojo.reservation_preorder', true), '') = 'on';
  v_append_id      uuid := public.try_uuid(nullif(current_setting('ojo.append_order', true), ''));
  v_append         public.orders%rowtype;
  -- 6.4 (B6.1) · la transferencia del público sin captura: hasta cuándo
  -- puede subirla antes de que el pedido se anule solo.
  v_receipt_deadline timestamptz;
  -- F-85 · el rechazo de receipt_claim (null si el archivo sirve).
  v_claim          jsonb;
  -- F-247 · por qué la orden sin cobrar no admite más platos (null si sí).
  v_blocker        text;
  -- F-257 · el total que mostró «Cobrar» en «Nueva orden» y el que suma la base.
  v_expected       numeric;
  v_sum            numeric(12,2);
begin
  v_is_owner := public.is_admin();
  -- Desde G03, el personal con orders.create registra pedidos como el panel
  -- (sin límites de intentos ni consentimiento); su sucursal se valida abajo.
  v_is_admin := v_is_owner or public.has_permission('orders.create');

  -- ================= -2) Reserva por cuentas (6.1 B) ===================
  if v_append_id is not null then
    select * into v_append from public.orders where id = v_append_id for update;
    -- F-247 (28-oct): también la orden sin cobrar que no es de una reserva
    -- (el ticket de una mesa o para llevar; solo la manda append_order_items).
    -- Solo el personal, y las reglas viven solo en order_items_blocker: se
    -- vuelven a mirar aquí, con la fila ya bloqueada. La cuenta de una
    -- reserva sigue como antes, con su mensaje.
    if found and v_append.reservation_account_id is null then
      if not v_is_admin then
        return jsonb_build_object('ok', false, 'error', 'forbidden',
          'message', 'Solo el personal agrega platos.');
      end if;
      v_blocker := public.order_items_blocker(v_append);
      if v_blocker is not null then
        return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', v_blocker);
      end if;
    elsif not found or v_append.status = 'cancelada' or v_append.payment_status <> 'pendiente' then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'A esta cuenta ya no se le pueden agregar platos: está cobrada o cancelada.');
    end if;
    v_res_account := v_append.reservation_account_id;
    -- Revisión de B (#11): desde aquí el pedido es el de la cuenta, también
    -- para los movimientos de inventario de lo que se agrega.
    v_order_id := v_append_id;
  end if;
  if v_res_account is not null and not exists (
       select 1 from public.reservation_accounts a
         join public.reservations r on r.id = a.reservation_id
        where a.id = v_res_account and r.status = 'abierta') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Esa reserva ya no está abierta.');
  end if;

  -- ================= -1) Idempotencia (DR42) ===========================
  -- Si el navegador reintenta con la misma clave, se devuelve el pedido
  -- que ya existe sin volver a descontar stock.
  v_client_ref := public.try_uuid(p_order->>'client_ref');
  if v_client_ref is not null then
    select id, total, receipt_deadline_at into v_existing from public.orders where client_ref = v_client_ref;
    if found then
      return jsonb_build_object('ok', true, 'order_id', v_existing.id, 'total', v_existing.total,
        'items', (select count(*) from public.order_items where order_id = v_existing.id),
        'duplicate', true)
        || case when v_existing.receipt_deadline_at is not null
                then jsonb_build_object('receipt_deadline_at', v_existing.receipt_deadline_at) else '{}'::jsonb end;
    end if;
  end if;

  -- ================= 0) Límite de intentos (antes de cualquier trabajo) ==
  v_phone_raw := nullif(trim(coalesce(p_order->>'customer_phone', '')), '');
  v_phone := nullif(regexp_replace(coalesce(v_phone_raw, ''), '[^0-9]', '', 'g'), '');
  if not v_is_admin and v_res_account is null then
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
  -- 3b: la tarjeta en línea (PayPhone) se marca aparte, y solo con «tarjeta».
  v_online := coalesce(p_order->>'online_payment', 'false') = 'true';
  if v_online and v_payment <> 'tarjeta' then
    return jsonb_build_object('ok', false, 'error', 'invalid_payment_method',
      'message', 'El pago en línea es con tarjeta.');
  end if;
  -- 6.1 B: la cuenta de una reserva se paga en el local; la forma se elige
  -- al cobrarla (el anticipo va aparte, en «Pagos de la reserva»).
  if v_res_account is not null then
    v_payment := 'pendiente';
    v_online := false;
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
  -- anterior no vale. D81 (F-339): una posterior tampoco, porque nunca se
  -- publicó; orders.consent_version guarda solo la versión vigente.
  select value #>> '{}' into v_policy from public.app_settings where key = 'privacy_version';
  if not v_is_admin and v_policy ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' and v_consent <> v_policy then
    return jsonb_build_object('ok', false, 'error', 'consent_outdated',
      'message', case when v_consent < v_policy
                      then 'La política de privacidad cambió. Vuelve a aceptarla para continuar.'
                      else 'La versión de los términos que aceptaste no es la vigente. Recarga la página y vuelve a aceptarlos.' end);
  end if;

  v_allergy := nullif(trim(coalesce(p_order->>'allergy_notes', '')), '');
  v_health  := lower(coalesce(p_order->>'health_consent', 'false')) in ('true', 't', '1');
  if v_allergy is not null and not v_health then
    return jsonb_build_object('ok', false, 'error', 'missing_consent',
      'message', 'Para guardar tus alergias necesitamos tu autorización expresa: es un dato de salud.');
  end if;
  -- 6.5: las alergias marcadas en cada plato también son dato de salud.
  v_line_allergens := jsonb_typeof(p_items) = 'array' and exists (
    select 1 from jsonb_array_elements(p_items) it
     where jsonb_typeof(it) = 'object' and jsonb_typeof(it->'allergens') = 'array'
       and jsonb_array_length(it->'allergens') > 0);
  if v_line_allergens and not v_health then
    return jsonb_build_object('ok', false, 'error', 'missing_consent',
      'message', 'Para guardar las alergias de tus platos necesitamos tu autorización expresa: es un dato de salud.');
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
  -- 6.1: el público también elige el local, entre las sucursales abiertas que
  -- reciben pedidos de la web (`web_orders`); el personal, cualquiera abierta.
  -- D117 (parte 20): al agregar platos, la sucursal es la de la orden (su
  -- stock y su servicio), diga lo que diga p_order.
  if v_append_id is not null or coalesce(p_order->>'branch_id', '') <> '' then
    select id into v_branch from public.branches
     where id = case when v_append_id is not null then v_append.branch_id
                     else public.try_uuid(p_order->>'branch_id') end
       and tenant_id = public.current_tenant_id() and status = 'active'
       and (v_is_admin or web_orders);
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
    -- 6.1 (22-oct): el público recibe su domicilio del local abierto con
    -- pedidos de la web más cercano a su punto (lo elige la base; el local
    -- que mande se ignora); el personal, del suyo. La tarifa y la distancia
    -- se miden desde ese local.
    v_origin := public.delivery_origin(v_loc_lat, v_loc_lng, case when v_is_admin then v_branch end);
    if not v_is_admin and v_origin->>'branch_id' is not null then
      v_branch := (v_origin->>'branch_id')::uuid;
    end if;
  end if;

  -- F-135 (B9.3): con el mapa encendido y tramos de tarifa, el público manda
  -- su ubicación a domicilio (la web siempre la pide): sin ella no habría
  -- tarifa ni se miraría la zona de entrega. El personal sigue sin pin
  -- (pedido por teléfono, tarifa a mano).
  if v_order_type = 'domicilio' and not v_is_admin and v_loc_info is null
     and public.is_module_enabled('module_mapa')
     and public.delivery_fee_quote(null)->>'status' <> 'off' then
    return jsonb_build_object('ok', false, 'error', 'invalid_location',
      'message', 'Marca en el mapa dónde entregamos tu pedido.');
  end if;

  -- ================= 1b-bis-2) Tarifa de envío (DR22) ==================
  -- Con ubicación, la tarifa sale de los tramos de Configuración → Envíos
  -- según la distancia en línea recta al local que entrega (6.1: el más
  -- cercano, delivery_origin). Fuera del último
  -- tramo manda `delivery_fee_beyond`: se acuerda por WhatsApp (sin tarifa)
  -- o se rechaza. Sin ubicación, sin pin del local o sin tramos no hay
  -- tarifa y se acuerda por WhatsApp, como antes.
  if v_loc_info is not null then
    v_fee_quote := public.delivery_fee_quote((v_origin->>'distance_km')::numeric);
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
    if v_append_id is null and (v_res_account is null or v_preorder)
       and (v_reservation is null or not isfinite(v_reservation)
       or v_reservation < now() - interval '5 minutes'
       or v_reservation > now() + interval '90 days') then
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

  -- 6.1: cada sucursal tiene su número de mesas (antes, del 1 al 9 en todas).
  select table_count into v_tables from public.branches where id = v_branch;
  v_tables := coalesce(v_tables, 9);
  if v_order_type = 'restaurante'
     and nullif(p_order->>'table_number', '') is not null
     and (public.try_int(p_order->>'table_number') is null
          or public.try_int(p_order->>'table_number') not between 1 and v_tables) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('La mesa debe ser un número del 1 al %s.', v_tables));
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

  -- ================= 1b-quinquies) Pedido guiado (6.1 y 6.5) ===========
  -- Las alergias de cada plato: solo claves de las 12, mirando el texto antes
  -- de castear (regla de docs/00).
  if exists (
    select 1 from jsonb_array_elements(p_items) it
    where (jsonb_typeof(it->'allergens') is not null
           and jsonb_typeof(it->'allergens') not in ('array', 'null'))
       or (jsonb_typeof(it->'allergens') = 'array' and (
             jsonb_array_length(it->'allergens') > 12
          or exists (select 1 from jsonb_array_elements(it->'allergens') a
                      where jsonb_typeof(a) <> 'string'
                         or not exists (
                              select 1 from pg_enum e
                                join pg_type t on t.oid = e.enumtypid
                               where t.typname = 'allergen'
                                 and t.typnamespace = 'public'::regnamespace
                                 and e.enumlabel = a #>> '{}'))))
  ) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Alguna alergia marcada no es válida.');
  end if;

  -- «Agrégale»: de 1 a 10 productos por plato, cada uno de 1 a 10 por unidad.
  if exists (
    select 1 from jsonb_array_elements(p_items) it
    where (jsonb_typeof(it->'addons') is not null
           and jsonb_typeof(it->'addons') not in ('array', 'null'))
       or (jsonb_typeof(it->'addons') = 'array' and (
             jsonb_array_length(it->'addons') > 10
          or exists (select 1 from jsonb_array_elements(it->'addons') a
                      where jsonb_typeof(a) <> 'object'
                         or public.try_uuid(a->>'menu_item_id') is null
                         or public.try_int(coalesce(a->>'quantity', '1')) is null
                         or public.try_int(coalesce(a->>'quantity', '1')) not between 1 and 10)))
  ) then
    return jsonb_build_object('ok', false, 'error', 'invalid_items',
      'message', 'Algo que agregaste a un plato ya no está disponible. Actualiza la carta.');
  end if;
  -- Cada porción: activa, de una categoría de «Agrégale», con precio y sin variantes.
  if exists (
    select 1
      from jsonb_array_elements(p_items) it
      cross join jsonb_array_elements(
        case when jsonb_typeof(it->'addons') = 'array' then it->'addons' else '[]'::jsonb end) a
      left join public.menu_items m on m.id = (a->>'menu_item_id')::uuid
      left join public.menu_categories c on c.key = m.category
     where m.id is null or not m.is_active or not coalesce(c.is_addon, false)
        or coalesce(m.price, 0) <= 0 or jsonb_array_length(coalesce(m.variants, '[]'::jsonb)) > 0
  ) then
    return jsonb_build_object('ok', false, 'error', 'invalid_items',
      'message', 'Algo que agregaste a un plato ya no está disponible. Actualiza la carta.');
  end if;

  -- Las líneas que se cobran: cada plato seguido de sus porciones. Cada porción
  -- lleva el índice de su plato (`parent_idx`) y su cantidad por la del plato.
  select coalesce(jsonb_agg(x.line order by x.idx), '[]'::jsonb) into v_items
  from (
    select i.idx * 1000 as idx, (i.it - 'addons') || jsonb_build_object('idx', i.idx * 1000) as line
      from jsonb_array_elements(p_items) with ordinality as i(it, idx)
    union all
    select i.idx * 1000 + a.sub as idx,
           jsonb_build_object(
             'menu_item_id', a.ad->>'menu_item_id',
             'quantity', coalesce(public.try_int(i.it->>'quantity'), 1)
                         * coalesce(public.try_int(a.ad->>'quantity'), 1),
             'combo', false, 'modifiers', '[]'::jsonb,
             'idx', i.idx * 1000 + a.sub, 'parent_idx', i.idx * 1000) as line
      from jsonb_array_elements(p_items) with ordinality as i(it, idx)
      cross join jsonb_array_elements(
        case when jsonb_typeof(i.it->'addons') = 'array' then i.it->'addons' else '[]'::jsonb end
      ) with ordinality as a(ad, sub)
  ) x;
  if jsonb_array_length(v_items) > 50 then
    return jsonb_build_object('ok', false, 'error', 'too_many_items',
      'message', 'Máximo 50 productos por pedido, contando lo que agregaste a cada plato.');
  end if;
  if exists (select 1 from jsonb_array_elements(v_items) it
              where (it->>'quantity')::int not between 1 and 99) then
    return jsonb_build_object('ok', false, 'error', 'invalid_quantity',
      'message', 'Lo que agregaste a un plato, por la cantidad de platos, no puede pasar de 99.');
  end if;

  -- Un especial para reservas solo se vende en una reserva grande (desde
  -- `reservation_specials_min_people`, 20 por defecto), salvo que el plato
  -- diga «también en la carta normal» (`also_regular`). Decisión del dueño, 21-oct.
  select public.try_int(value #>> '{}') into v_specials_min
    from public.app_settings where key = 'reservation_specials_min_people';
  v_specials_min := coalesce(v_specials_min, 20);
  select string_agg(distinct m.name, ', ') into v_bad
    from jsonb_array_elements(v_items) it
    join public.menu_items m on m.id = (it->>'menu_item_id')::uuid
    join public.menu_categories c on c.key = m.category
   where c.reservation_only and not m.also_regular
     and not (v_order_type = 'reserva'
              and coalesce(public.try_int(p_order->>'people_count'), 0) >= v_specials_min);
  if v_bad is not null then
    return jsonb_build_object('ok', false, 'error', 'item_not_available',
      'message', format('%s es solo para reservas de %s personas o más.', v_bad, v_specials_min));
  end if;

  -- H28: los cambios de ingredientes de cada línea (quitar, agregar, extra)
  -- solo con el módulo encendido y validados contra los componentes del plato.
  if exists (
    select 1 from jsonb_array_elements(p_items) it
    where (case when jsonb_typeof(it->'modifiers') = 'array' then jsonb_array_length(it->'modifiers') else 0 end) > 0
  ) then
    if not public.is_module_enabled('module_personalizacion') then
      return jsonb_build_object('ok', false, 'error', 'invalid_modifier',
        'message', 'La personalización de platos no está disponible por ahora.');
    end if;
    select string_agg(x.e, ' ') into v_mod_err
      from (select public.order_item_modifiers_error((it->>'menu_item_id')::uuid, it->'modifiers') as e
              from jsonb_array_elements(p_items) it
             where (case when jsonb_typeof(it->'modifiers') = 'array' then jsonb_array_length(it->'modifiers') else 0 end) > 0) x
     where x.e is not null;
    if v_mod_err is not null then
      return jsonb_build_object('ok', false, 'error', 'invalid_modifier', 'message', v_mod_err);
    end if;
  end if;

  -- ================= 1b-quater) Formas de pago del público (1.7) ========
  -- La web ofrece solo lo que el local puede cobrar: la tarjeta con el
  -- datáfono del local (en la mesa o al retirar), el efectivo en la mesa y,
  -- si el dueño los enciende, el efectivo al retirar o contra entrega; el
  -- domicilio y la reserva se pagan por transferencia. El dueño y el
  -- personal registran cualquier forma (pedidos por teléfono, cobro en
  -- caja). Va después de validar el carrito y antes de reservar stock o
  -- escribir nada. Sin casts: se compara el texto que arma
  -- get_payment_options().
  -- 3b: la tarjeta en línea la paga el cliente en PayPhone; el panel no la usa.
  if v_online and v_is_admin then
    return jsonb_build_object('ok', false, 'error', 'payment_not_allowed',
      'message', 'La tarjeta en línea es solo para los pedidos de la web.');
  end if;
  if not v_is_admin and v_res_account is null then
    v_pay_opts := public.get_payment_options();
    -- D82 (F-349): la transferencia del público va a la cuenta guardada en
    -- Configuración → Pagos; sin ella, la web no la ofrece y aquí se rechaza.
    if v_payment = 'transferencia' and (v_pay_opts->>'transfer') is distinct from 'true' then
      return jsonb_build_object('ok', false, 'error', 'payment_not_allowed',
        'message', case when v_order_type = 'reserva'
                        then 'Por ahora no recibimos reservas por la web: falta la cuenta para el anticipo. Escríbenos por WhatsApp.'
                        else 'Por ahora no recibimos transferencias por la web: elige otra forma de pago o escríbenos por WhatsApp.' end);
    end if;
    if not (
      (v_order_type = 'restaurante'
        and (v_payment in ('efectivo', 'transferencia')
             or (v_payment = 'tarjeta' and not v_online and v_pay_opts->>'card_on_site' = 'true')))
      or (v_order_type = 'para_llevar'
        and (v_payment = 'transferencia'
             or (v_payment = 'tarjeta' and not v_online and v_pay_opts->>'card_on_site' = 'true')
             or (v_payment = 'tarjeta' and v_online and v_pay_opts->>'card_online' = 'true')
             or (v_payment = 'efectivo' and v_pay_opts->>'cash_on_pickup' = 'true')))
      or (v_order_type = 'domicilio'
        and (v_payment = 'transferencia'
             or (v_payment = 'efectivo' and v_pay_opts->>'cash_on_delivery' = 'true')
             or (v_payment = 'tarjeta' and v_online and v_pay_opts->>'card_online' = 'true')))
      -- La reserva paga el total por transferencia hasta que llegue el
      -- anticipo del 50 % (fila 4.3 del plan de la fase 2).
      or (v_order_type = 'reserva' and v_payment = 'transferencia')
    ) then
      return jsonb_build_object('ok', false, 'error', 'payment_not_allowed',
        'message', case
          when v_payment = 'pendiente' then 'Elige cómo vas a pagar tu pedido.'
          when v_order_type = 'reserva' then 'Las reservas se pagan por transferencia.'
          else 'Esa forma de pago no está disponible para este tipo de pedido. Elige otra.'
        end);
    end if;
    -- 6.4 (B6.1): la transferencia puede llegar sin su comprobante. El
    -- pedido se crea y el cliente sube la captura después (en el
    -- seguimiento, con attach_order_receipt): sin ella la cocina no lo
    -- empieza (order_status_guard) y, al vencer el plazo de Configuración
    -- (2 horas; 24 si es una reserva), cancel_expired_unpaid lo anula y
    -- devuelve el stock. Con comprobante, como antes: queda «pendiente»
    -- hasta que el personal lo verifica (docs/03).
    if v_payment = 'transferencia' and nullif(p_order->>'payment_receipt_url', '') is null then
      v_receipt_deadline := now() + make_interval(hours => public.receipt_deadline_hours(
        case when v_order_type = 'reserva' then 'reservation' else 'order' end));
    end if;
  end if;

  -- ================= 1c) Tope de pedidos sin pagar por teléfono =========
  if not v_is_admin and v_phone is not null and v_res_account is null then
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
  -- F-247: al agregar a una orden (ojo.append_order) no se toma nada de
  -- p_order: el estado y el cobro siguen siendo los de la orden.
  if v_is_admin and v_res_account is null and v_append_id is null then
    if p_order->>'status' in ('nueva','preparando','motorizado','retirada','entregado') then
      v_status := p_order->>'status';
    end if;
    -- F-129 (B9.3): «reembolsada» solo sale de una devolución en dos pasos
    -- (request_refund y decide_refund, R3): al registrar, pendiente o pagada.
    if p_order->>'payment_status' in ('pendiente','pagada') then
      v_pay_status := p_order->>'payment_status';
    end if;
    -- F-129: registrarlo cobrado pide cómo se pagó; si no, ningún turno de
    -- caja ni la factura sabrían de ese dinero.
    if v_pay_status = 'pagada' and v_payment not in ('efectivo', 'tarjeta', 'transferencia') then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Para registrar un pedido cobrado, elige cómo se pagó: efectivo, tarjeta o transferencia.');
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
      nullif(trim(coalesce(it->>'notes', '')), '')            as notes,
      case when jsonb_typeof(it->'modifiers') = 'array' then it->'modifiers' else '[]'::jsonb end as modifiers,
      public.try_int(it->>'idx')                              as idx,
      public.try_int(it->>'parent_idx')                       as parent_idx,
      case when jsonb_typeof(it->'allergens') = 'array' then it->'allergens' else '[]'::jsonb end as allergens
    from jsonb_array_elements(v_items) it
  ),
  resolved as (
    select
      jsonb_build_object(
        'id',            gen_random_uuid(),
        'menu_item_id',  r.menu_item_id,
        'name',          m.name || case when r.combo then ' (Combo)' else '' end,
        'variant_label', v.label,
        'variant_key',   v.key,
        'quantity',      r.quantity,
        'unit_price',    u.unit_price,
        'subtotal',      round(u.unit_price * r.quantity, 2),
        'combo',         r.combo,
        'notes',         r.notes,
        'modifiers',     mo.list,
        'modifiers_label', mo.label,
        'idx',           r.idx,
        'parent_idx',    r.parent_idx,
        'allergens',     r.allergens
      ) as line,
      round(u.unit_price * r.quantity, 2) as subtotal
    from raw r
    join public.menu_items m on m.id = r.menu_item_id and m.is_active
    left join lateral (
      select e->>'key' as key, e->>'label' as label, (e->>'price')::numeric as price
      from jsonb_array_elements(coalesce(m.variants, '[]'::jsonb)) e
      where r.variant_key is not null
        and (e->>'key' = r.variant_key or e->>'label' = r.variant_key)
      limit 1
    ) v on true
    -- H28: los cambios de ingredientes ya validados, con su precio y su insumo.
    cross join lateral (
      select coalesce(jsonb_agg(jsonb_build_object(
               'component_id', c.id, 'name', c.name, 'action', md->>'action',
               'price_delta', case when md->>'action' in ('add', 'extra') then c.extra_price else 0 end,
               'inventory_item_id', c.inventory_item_id,
               'quantity_delta', case when c.inventory_item_id is null then 0
                                      when md->>'action' = 'remove' then -c.quantity_needed
                                      else c.quantity_needed end)
               order by c.sort_order, md->>'action'), '[]'::jsonb) as list,
             coalesce(sum(case when md->>'action' in ('add', 'extra') then c.extra_price else 0 end), 0) as extra,
             left(string_agg(case md->>'action'
                               when 'remove' then 'sin ' || c.name
                               when 'extra' then 'extra ' || c.name
                               else '+ ' || c.name end, ' · ' order by c.sort_order, md->>'action'), 300) as label
        from jsonb_array_elements(r.modifiers) md
        join public.menu_item_components c
          on c.id = public.try_uuid(md->>'component_id') and c.menu_item_id = r.menu_item_id
    ) mo
    cross join lateral (
      select round(
        coalesce(v.price, m.price, 0)
        + case when r.combo then coalesce(m.combo_extra_price, 0) else 0 end
        + mo.extra
      , 2) as unit_price
    ) u
    where u.unit_price > 0
  )
  select coalesce(jsonb_agg(line), '[]'::jsonb), coalesce(sum(subtotal), 0)
    into v_lines, v_total
  from resolved;

  v_in_count  := jsonb_array_length(v_items);
  v_out_count := jsonb_array_length(v_lines);
  if v_out_count <> v_in_count then
    return jsonb_build_object('ok', false, 'error', 'invalid_items',
      'message', 'Alguno de los productos ya no está disponible. Actualiza la carta.');
  end if;

  if v_total <= 0 and not (v_is_admin and v_order_type = 'reserva') then
    return jsonb_build_object('ok', false, 'error', 'invalid_total',
      'message', 'No pudimos calcular el total del pedido.');
  end if;
  -- F-136: el servicio, sobre la base sin IVA de las líneas (la cuenta que
  -- recibe platos lleva el de su tipo).
  if v_append_id is not null then
    -- F-261 (D74): al agregar, el servicio es el de TODAS las líneas de la
    -- orden, con un solo redondeo, como si se hubieran pedido de una vez.
    -- v_service queda como la diferencia con el que ya tenía: la escritura
    -- de la sección 5 la suma y la orden queda con el servicio de todo.
    v_service := public.order_lines_service(v_branch, coalesce(v_append.order_type::text, v_order_type),
                   (select coalesce(jsonb_agg(jsonb_build_object('menu_item_id', oi.menu_item_id,
                                                                 'quantity', oi.quantity,
                                                                 'subtotal', oi.subtotal)), '[]'::jsonb)
                      from public.order_items oi where oi.order_id = v_append_id) || v_lines)
                 - v_append.service_charge;
  else
    v_service := public.order_lines_service(v_branch, v_order_type, v_lines);
  end if;
  -- F-257 (D74): «Nueva orden» → «Cobrar» manda expected_total, el total que
  -- mostró el cuadro (con el servicio que calculó quote_service_charge). Si
  -- la base suma otra cosa, no se crea cobrado un pedido por un monto que
  -- nadie vio. Solo el pedido que el panel registra cobrado; la web, la API
  -- y lo que no llega cobrado, como antes. Antes de reservar stock o escribir.
  if v_is_admin and v_append_id is null and v_res_account is null and v_pay_status = 'pagada'
     and coalesce(jsonb_typeof(p_order->'expected_total'), 'null') <> 'null' then
    v_expected := public.try_numeric(p_order->>'expected_total');
    if v_expected is null then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'El total del cobro no tiene el formato esperado.');
    end if;
    v_sum := v_total + v_fee + v_service;
    if round(v_expected, 2) <> v_sum then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'El total cambió mientras cobrabas: ahora suma '
          || case when v_sum = trunc(v_sum) then trunc(v_sum)::text
                  else replace(to_char(v_sum, 'FM999999990.00'), '.', ',') end
          || ' USD. Revísalo y vuelve a cobrar.');
    end if;
  end if;

  -- ================= 3b) Comprobante por encima del tope (3.3) ==========
  -- A consumidor final se factura hasta el tope de la configuración vigente
  -- (sri_final_consumer_cap, 50 USD por defecto; docs/22 §2.4). El público
  -- elige el comprobante al pedir y, con Facturación encendida, por encima
  -- del tope da su cédula o RUC: con PayPhone (3b) nadie confirma el cobro a
  -- mano. El panel, solo cuando el pedido llega cobrado (cobra en caja); si
  -- no, lo pide confirm_payment al cobrar. Se mide el importe que sumaría la
  -- factura (sri_invoice_amount sobre las líneas ya calculadas y la tarifa de
  -- envío: el IVA por línea y el recargo de servicio), el mismo de
  -- confirm_payment y prepare_invoice (revisión de P2, P2-06). Desde F-18
  -- no hay excepción para la semilla de demostración. Antes de reservar
  -- stock o escribir nada.
  if v_billing_type = 'consumidor_final' and v_res_account is null
     and (not v_is_admin or v_pay_status = 'pagada')
     and public.is_module_enabled('module_facturacion') then
    if public.sri_buyer_required(v_branch, public.sri_invoice_amount(v_branch, v_lines, v_fee) + v_service) then
      return public.billing_required_response(v_branch, not v_is_admin);
    end if;
  end if;

  -- ================= 3c) La captura que llega al crear (F-85) ===========
  -- La regla de attach_order_receipt: el archivo existe en payment-receipts,
  -- es de la última hora (receipt_claim, que turna por archivo a quien lo
  -- liga) y no está en otro pedido ni pago (receipt_in_use). Va después de
  -- las demás validaciones y antes de reservar stock o escribir nada.
  if nullif(p_order->>'payment_receipt_url', '') is not null then
    v_claim := public.receipt_claim(p_order->>'payment_receipt_url');
    if v_claim is not null then
      return v_claim;
    end if;
    -- Un reintento con la misma clave (DR42) que llegó a la vez esperó el
    -- candado: su pedido ya existe y lo devuelve el manejador de la carrera
    -- de abajo (unique_violation), como sin captura.
    if v_client_ref is not null
       and exists (select 1 from public.orders where client_ref = v_client_ref) then
      raise unique_violation using message = 'create_order: la misma clave ya creó su pedido (F-85)';
    end if;
    if public.receipt_in_use(p_order->>'payment_receipt_url') then
      return jsonb_build_object('ok', false, 'error', 'in_use',
        'message', 'Esa captura ya está en otro pedido: sube la de este pedido.');
    end if;
  end if;

  -- ================= 4) Reserva de stock (solo platos con receta) ======
  with raw as (
    select (it->>'menu_item_id')::uuid as menu_item_id,
           coalesce(public.try_int(it->>'quantity'), 1) as quantity,
           case when jsonb_typeof(it->'modifiers') = 'array' then it->'modifiers' else '[]'::jsonb end as modifiers,
           coalesce(nullif(it->>'variant_key', ''), nullif(it->>'variant_label', '')) as variant_ref,
           (lower(coalesce(it->>'combo', 'false')) in ('true', 't', '1')) as combo
    from jsonb_array_elements(v_items) it
  ),
  needs as (
    -- F-133: la receta de su variante (si no tiene, la del plato) y, en
    -- combo, lo que agrega el combo.
    select rc.inventory_item_id as iid, rc.quantity_needed * r.quantity as needed
      from raw r
      cross join lateral public.recipe_lines_for(
        r.menu_item_id, public.menu_variant_key(r.menu_item_id, r.variant_ref, null), r.combo) rc
    union all
    -- H28: lo que agrega o quita cada cambio de ingrediente, por componente.
    select c.inventory_item_id,
           case when md->>'action' = 'remove' then -c.quantity_needed else c.quantity_needed end * r.quantity
      from raw r
      cross join jsonb_array_elements(r.modifiers) md
      join public.menu_item_components c
        on c.id = public.try_uuid(md->>'component_id') and c.menu_item_id = r.menu_item_id
     where c.inventory_item_id is not null and c.quantity_needed > 0
  )
  select array_agg(iid order by iid), array_agg(needed order by iid)
    into v_ids, v_needs
  from (
    select iid, round(sum(needed), 3) as needed
      from needs
     group by iid
    having sum(needed) > 0
  ) n;

  -- 4.4: una reserva no aparta sus ingredientes al reservarse (puede ser
  -- para dentro de semanas): se descuentan cuando la cocina la empieza, el
  -- día de la reserva (order_status_guard v3).
  v_defer := v_order_type = 'reserva' and coalesce(array_length(v_ids, 1), 0) > 0
             and (v_append_id is null or (v_append.stock_deferred and v_append.stock_consumed is null));
  if not v_defer and v_ids is not null and array_length(v_ids, 1) > 0 then
    perform 1 from public.inventory_items where id = any(v_ids) order by id for update;

    for i in 1 .. array_length(v_ids, 1) loop
      -- D117: el stock de la sucursal del pedido (la receta es la misma en todas).
      select public.inventory_branch_quantity(id, v_branch), name into v_qty, v_ing
        from public.inventory_items where id = v_ids[i];

      if v_qty is null then
        return jsonb_build_object('ok', false, 'error', 'invalid_items',
          'message', 'Un ingrediente de tu pedido ya no existe en el inventario.');
      end if;

      if v_qty < v_needs[i] then
        select string_agg(distinct m.name, ', ')
          into v_affected
        from jsonb_array_elements(v_items) it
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
      v_move := public.inventory_apply(v_ids[i], 'venta', -v_needs[i], null, v_order_id, null, null, now(), v_branch);
      if coalesce(v_move->>'ok', 'false') <> 'true' then
        return v_move;
      end if;
    end loop;

    select coalesce(jsonb_object_agg(t.id::text, t.n), '{}'::jsonb)
      into v_consumed
    from unnest(v_ids, v_needs) as t(id, n);
  end if;

  -- ================= 5) Escritura =====================================
  if v_append_id is not null then
    v_order_id := v_append_id;
    update public.orders
       set subtotal = subtotal + v_total,
           service_charge = service_charge + v_service,
           total = total + v_total + v_service,
           stock_consumed = case when v_consumed = '{}'::jsonb then stock_consumed
                                 else (select coalesce(jsonb_object_agg(k, round(
                                         coalesce((stock_consumed->>k)::numeric, 0)
                                         + coalesce((v_consumed->>k)::numeric, 0), 3)), '{}'::jsonb)
                                         from (select jsonb_object_keys(coalesce(stock_consumed, '{}'::jsonb)) as k
                                               union select jsonb_object_keys(v_consumed)) ks) end,
           status = case when status = 'entregado' then 'preparando'::public.order_status else status end,
           -- F-248: una línea con alergias deja la fecha del permiso de salud
           -- (si la orden no la tenía): al retirarla, la conservación y
           -- «Borrar mi cuenta» borran también estas alergias.
           health_consent_at = coalesce(health_consent_at, case when v_line_allergens then now() end)
     where id = v_append_id;
    insert into public.order_events (order_id, event, actor, note, total)
    values (v_append_id, 'ajuste', v_uid,
            left(format('Agregado en el local: %s plato(s) por %s', v_out_count, v_total), 300), v_total);
  else
  insert into public.orders (
    id, client_ref, customer_name, customer_phone, customer_id, created_by,
    order_type, status, payment_status, payment_method, paid_at, paid_by,
    subtotal, total, delivery_fee, delivery_fee_source, branch_id, channel, notes,
    reservation_at, people_count, table_number,
    address, delivery_reference,
    billing_type, billing_name, billing_id, billing_email, billing_address,
    payment_receipt_url, stock_consumed, stock_deferred,
    consent_version, consent_at, allergy_notes, health_consent_at, loyalty_member_id,
    online_payment, reservation_account_id, receipt_deadline_at, service_charge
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
    v_total + v_fee + v_service,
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
    v_defer,
    v_consent,
    case when v_consent is not null then now() end,
    v_allergy,
    case when v_allergy is not null or v_line_allergens then now() end,
    v_loyalty,
    v_online,
    v_res_account,
    v_receipt_deadline,
    v_service
  );
  end if;

  insert into public.order_items (
    id, order_id, menu_item_id, name, variant_label, variant_key, quantity, unit_price, subtotal, combo, notes, modifiers_label,
    parent_item_id, allergens, preordered
  )
  select
    (l->>'id')::uuid,
    v_order_id,
    (l->>'menu_item_id')::uuid,
    l->>'name',
    l->>'variant_label',
    l->>'variant_key',
    (l->>'quantity')::int,
    (l->>'unit_price')::numeric,
    (l->>'subtotal')::numeric,
    (l->>'combo')::boolean,
    l->>'notes',
    l->>'modifiers_label',
    (select (p->>'id')::uuid from jsonb_array_elements(v_lines) p
      where l->>'parent_idx' is not null and p->>'idx' = l->>'parent_idx'),
    array(select jsonb_array_elements_text(coalesce(l->'allergens', '[]'::jsonb)))::public.allergen[],
    v_preorder and v_append_id is null
  from jsonb_array_elements(v_lines) l
  order by (l->>'idx')::int;

  -- H28: los cambios de cada línea, con el nombre y el precio congelados.
  insert into public.order_item_modifiers (order_item_id, component_id, name, action, price_delta, inventory_item_id, quantity_delta)
  select (l->>'id')::uuid, public.try_uuid(md->>'component_id'), md->>'name', md->>'action',
         (md->>'price_delta')::numeric, public.try_uuid(md->>'inventory_item_id'), (md->>'quantity_delta')::numeric
    from jsonb_array_elements(v_lines) l
    cross join jsonb_array_elements(coalesce(l->'modifiers', '[]'::jsonb)) md;

  -- H15a: la ubicación validada arriba (coordenadas ya redondeadas a ~11 m).
  if v_loc_info is not null then
    insert into public.order_delivery (order_id, lat, lng, source, accuracy_m, zone_id, cell_id, distance_km)
    values (v_order_id, v_loc_lat, v_loc_lng, v_loc_source, v_loc_acc::int,
            (v_loc_info->>'zone_id')::uuid, v_loc_info->>'cell_id',
            (v_origin->>'distance_km')::numeric);
  end if;

  if v_append_id is not null then
    return jsonb_build_object('ok', true, 'order_id', v_order_id,
      'total', (select total from public.orders where id = v_order_id),
      'added', v_total, 'items', v_out_count, 'appended', true);
  end if;
  -- 6.4: con la transferencia sin captura, hasta cuándo puede subirla.
  return jsonb_build_object('ok', true, 'order_id', v_order_id, 'total', v_total + v_fee + v_service,
    'delivery_fee', v_fee, 'service_charge', v_service, 'items', v_out_count)
    || case when v_receipt_deadline is not null
            then jsonb_build_object('receipt_deadline_at', v_receipt_deadline) else '{}'::jsonb end;

exception
  when unique_violation then
    -- Dos reintentos a la vez con la misma clave: el segundo devuelve el
    -- pedido que ganó la carrera (el stock ya se descontó una sola vez).
    if v_client_ref is not null then
      select id, total, receipt_deadline_at into v_existing from public.orders where client_ref = v_client_ref;
      if found then
        return jsonb_build_object('ok', true, 'order_id', v_existing.id, 'total', v_existing.total,
          'items', (select count(*) from public.order_items where order_id = v_existing.id),
          'duplicate', true)
          || case when v_existing.receipt_deadline_at is not null
                  then jsonb_build_object('receipt_deadline_at', v_existing.receipt_deadline_at) else '{}'::jsonb end;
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
  'Única vía pública para crear pedidos. Valida y recalcula todo en el servidor, exige el consentimiento vigente, guarda alergias solo con autorización, valida cédula/RUC, teléfono y dirección, limita intentos por IP, teléfono y en total, es idempotente por client_ref, reserva stock con locks ordenados y devuelve {ok:false, error, message} ante cualquier rechazo. Desde H11a, un pedido creado por el admin queda sin customer_id y con created_by = admin. Desde H15a acepta una ubicación de entrega opcional (module_mapa). Desde H16 el admin puede vincular un cliente frecuente con consentimiento vigente (module_clientes). Desde DR22 suma al total la tarifa de envío por distancia (o la que fija el admin) y la guarda en delivery_fee con su origen. Desde G02 pone la sucursal y el canal del pedido. Desde G03 el personal con orders.create registra pedidos en su alcance, y cobrar pide payments.confirm. Desde G05, con module_caja, cobrar en efectivo pide el turno abierto. Desde H34 cada descuento de stock es un movimiento de inventario con su costo. Desde H28 acepta por línea modifiers = [{component_id, action}] (quitar, agregar, extra) con module_personalizacion: el precio y el stock se recalculan por componente y lo que mande el cliente se ignora. Desde 1.7 el público solo paga con lo que la web ofrece para su tipo de pedido (payment_not_allowed): efectivo en la mesa, tarjeta en el local para la mesa y para llevar (card_on_site), efectivo al retirar o contra entrega solo si el dueño lo enciende (cash_on_pickup, cash_on_delivery), la reserva solo por transferencia y toda transferencia con su comprobante (receipt_required); el dueño y el personal registran cualquier forma. Desde 3.3, a consumidor final no pasa del tope de la configuración vigente (sri_final_consumer_cap, 50 USD por defecto) cuando Facturación está encendida: el público siempre y el panel cuando el pedido llega cobrado reciben billing_required. Desde la revisión de P2 se mide el importe que sumaría la factura (sri_invoice_amount: el IVA por línea y el recargo de servicio, como prepare_invoice). Desde 3b, la tarjeta en línea (PayPhone): solo la web, en domicilio y para llevar, con card_online encendido (online_payment = true); el cobro lo confirma PayPhone. Desde 6.1 (pedido guiado): el público elige el local entre las sucursales abiertas con web_orders; la mesa no pasa del table_count de la sucursal; cada línea puede traer addons = [{menu_item_id, quantity}] de una categoría is_addon, que van como líneas hijas (parent_item_id, cantidad por la del plato, precio de la carta) y cuentan para el tope de 50; allergens = claves del enum allergen, con health_consent como allergy_notes; y un plato de una categoría reservation_only solo se vende en una reserva desde reservation_specials_min_people personas, salvo also_regular (item_not_available). Desde 6.1 B (reservas por cuentas): con el ajuste local ojo.reservation_account (solo lo ponen create_reservation y add_order_items) el pedido nace como la cuenta de una reserva: sin cobrar y en «nueva», sin contar intentos ni el tope de impagos por teléfono (se cuentan en la reserva), sin comprobante (va en los pagos de la reserva) y con el tope de consumidor final al cobrar; con ojo.reservation_preorder sus líneas quedan como pedidas al reservar. Con ojo.append_order agrega las líneas al pedido de una cuenta sin cobrar (los mismos precios, stock y reglas; sin la ventana de la reserva; si ya estaba servido vuelve a la cocina). Desde 6.1 (22-oct): a domicilio con ubicación, el público recibe del local abierto con web_orders más cercano a su punto (delivery_origin; el local que mande se ignora) y la tarifa y la distancia se miden desde ese local; el personal, desde el suyo. Desde 6.4 (B6.1): la transferencia del público puede llegar sin captura; el pedido nace con receipt_deadline_at (2 horas, 24 si es una reserva; Configuración → Datos) y lo devuelve, la captura llega con attach_order_receipt y sin ella la cocina no lo empieza (order_status_guard). Desde B9.3 (F-129) el personal registra un pedido pendiente o pagado (nunca reembolsado: eso sale de decide_refund) y el pagado pide su forma de pago; y (F-135) con el mapa encendido y tramos de tarifa, el público manda su ubicación a domicilio (invalid_location). Desde F-85 (B9.1): con captura (payment_receipt_url), de quien sea, la regla de attach_order_receipt (receipt_claim y receipt_in_use): el archivo existe en payment-receipts, es de la última hora y no está en otro pedido ni pago (receipt_not_found, in_use), con el candado por archivo; después de las demás validaciones y antes de reservar stock. Desde F-18 no hay excepción para la semilla. Desde F-247 (28-oct), con ojo.append_order también agrega a una orden sin cobrar que no es de una reserva (el ticket de una mesa o para llevar; solo lo pone append_order_items): solo el personal y si order_items_blocker no la frena, sin tomar de p_order el estado ni el cobro; si ya estaba servida vuelve a la cocina. Desde F-248, al agregar una línea con alergias a una orden sin permiso de salud, la orden guarda su fecha (health_consent_at), para que esas alergias se borren con él. Desde F-257 (29-oct, D74): cuando el panel registra un pedido cobrado con expected_total (el total que mostró «Cobrar», con el servicio que calculó quote_service_charge), no lo crea si la base suma otra cosa (invalid_state con el total; un expected_total que no es un número, invalid_input); sin él, la web y la API, como antes. Desde F-261 (D74), en modo agregar el servicio se recalcula sobre todas las líneas de la orden (un solo redondeo, como en una sola tanda). Desde D81 (29-oct, F-339) el público acepta solo la versión vigente de la política (app_settings.privacy_version): una anterior o una que no se publicó responde consent_outdated, y orders.consent_version guarda solo la vigente. Desde D82 (29-oct, F-349) la transferencia del público solo con la cuenta guardada (get_payment_options.transfer): sin ella, payment_not_allowed; el dueño, el personal y las cuentas de una reserva no pasan por esa regla (create_reservation la mira para el anticipo). Desde D117 (4-nov) la venta descuenta la receta del stock de la sucursal del pedido (inventory_stock; la receta es la misma en todas) y, al agregar platos, la sucursal es siempre la de la orden.';

-- ---------------------------------------------------------------------
-- §5) Lo demás de un pedido, en su sucursal (D117, parte 4). Las
--     anteriores: order_status_guard v6
--     (20261029130000_reserva_descuenta_en_cocina.sql:39),
--     reservation_defer_stock v1 (20261024040000_reservas_restos.sql:42),
--     restore_stock_on_delete v2 (20261013180000_h34_movimientos_de_inventario.sql:556),
--     order_take_stock v1 (20261016050000_corregir_y_cortesia.sql:130),
--     order_void_waste v2 y order_remove_item v4
--     (20261029230000_registrada_por_error.sql:112 y :157).
--     orders.branch_id no cambia después de crear el pedido (authenticated
--     solo actualiza status), así que lo que sale y lo que vuelve usan la
--     misma sucursal.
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
  v_take  numeric;
  v_got   jsonb;
  v_short text;
begin
  if new.status = old.status then
    return new;
  end if;

  if old.status = 'cancelada' and new.status not in ('nueva', 'preparando') then
    raise exception 'Un pedido cancelado solo puede reactivarse como nuevo o en preparación.'
      using errcode = 'P0001';
  end if;

  -- 6.4 (B6.1): sin su captura, la cocina no empieza una transferencia de la
  -- web (ni la cuenta de una reserva de la web sin anticipo). Si el dinero
  -- llegó por otra vía, el personal lo cobra primero y entonces sí pasa.
  if new.status in ('preparando', 'motorizado', 'retirada', 'entregado')
     and old.status in ('nueva', 'cancelada')
     and public.order_receipt_missing(new) then
    if old.status = 'cancelada' then
      -- F-83: un cancelado no se cobra; se reactiva como «Nueva» con plazo nuevo.
      raise exception 'Este pedido se anuló sin la captura de la transferencia: reactívalo como «Nueva» para que el cliente la suba o para cobrarlo, y después pásalo a cocina.'
        using errcode = 'P0001', detail = 'receipt_missing';
    end if;
    raise exception 'Este pedido por transferencia todavía no tiene su comprobante: espera a que el cliente lo suba desde su seguimiento o, si el dinero ya llegó, cóbralo antes de pasarlo a cocina.'
      using errcode = 'P0001', detail = 'receipt_missing';
  end if;

  -- Cancelación: devolver lo descontado (si no se devolvió ya). Un insumo
  -- que ya no existe no tiene a dónde volver y se omite.
  if new.status = 'cancelada' then
    if new.stock_consumed is not null and new.stock_restored_at is null then
      -- F-16a (B9.1): los insumos en orden de id antes de devolverlos, como al
      -- crear y al reactivar el pedido.
      perform 1 from public.inventory_items
       where id in (select public.try_uuid(e.key) from jsonb_each(new.stock_consumed) e)
       order by id
         for update;
      for k, v in select key, (value #>> '{}')::numeric from jsonb_each(new.stock_consumed) loop
        if v > 0 then
          v_r := public.inventory_apply(k::uuid, 'devolucion', v, null, new.id, null, 'Pedido cancelado', now(),
                                        new.branch_id);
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
      -- D117: el stock de la sucursal del pedido.
      select public.inventory_branch_quantity(id, new.branch_id), name into v_qty, v_name
        from public.inventory_items where id = v_ids[i];
      if v_qty is not null and v_qty < v_needs[i] then
        raise exception 'No se puede reactivar el pedido: no alcanza el stock de % (hay %, se necesitan %).',
          v_name, v_qty, v_needs[i] using errcode = 'P0001';
      end if;
    end loop;

    for i in 1 .. coalesce(array_length(v_ids, 1), 0) loop
      if v_needs[i] > 0 then
        v_r := public.inventory_apply(v_ids[i], 'venta', -v_needs[i], null, new.id, null, 'Pedido reactivado', now(), new.branch_id);
        if coalesce(v_r->>'ok', 'false') <> 'true' and v_r->>'error' <> 'not_found' then
          raise exception '%', v_r->>'message' using errcode = 'P0001';
        end if;
      end if;
    end loop;
    new.stock_restored_at := null;
  end if;

  -- 4.4: una reserva descuenta sus ingredientes cuando la cocina la empieza
  -- (el día de la reserva), con los platos de ese momento. Si algo no
  -- alcanza, se descuenta lo que hay y queda anotado en el pedido: la
  -- cocina no se detiene (el inventario se corrige con un ajuste).
  -- D53 (F-255): también la reserva (o la cuenta de una reserva) que no
  -- aplazó nada al reservar porque su plato todavía no tenía receta
  -- (create_order decide stock_deferred con las recetas de ese momento): si
  -- la cocina la empieza (desde «nueva», o al reactivarla) sin haber
  -- descontado nada, descuenta con las recetas de hoy. Solo al empezar: lo
  -- que faltó entonces se corrige con un ajuste y no se vuelve a descontar.
  if new.stock_consumed is null
     and new.status in ('preparando', 'motorizado', 'retirada', 'entregado')
     and (new.stock_deferred
          or (new.order_type = 'reserva' and old.status in ('nueva', 'cancelada'))) then
    select array_agg(x.iid order by x.iid), array_agg(x.needed order by x.iid)
      into v_ids, v_needs
      from (select n.inventory_item_id as iid, round(sum(n.needed), 3) as needed
              from public.order_items oi
              cross join lateral public.order_line_stock_needs(oi.id, oi.quantity) n
             where oi.order_id = new.id and oi.line_kind = 'normal'
             group by n.inventory_item_id) x
     where x.needed > 0;
    v_got := '{}'::jsonb;
    if v_ids is not null then
      perform 1 from public.inventory_items where id = any(v_ids) order by id for update;
      for i in 1 .. array_length(v_ids, 1) loop
        select public.inventory_branch_quantity(id, new.branch_id), name into v_qty, v_name
          from public.inventory_items where id = v_ids[i];
        continue when v_qty is null;
        v_take := least(v_needs[i], greatest(v_qty, 0));
        if v_take < v_needs[i] then
          v_short := concat_ws(', ', v_short, v_name);
        end if;
        if v_take > 0 then
          v_r := public.inventory_apply(v_ids[i], 'venta', -v_take, null, new.id, null,
                                        'Reserva: el día de la reserva', now(), new.branch_id);
          if coalesce(v_r->>'ok', 'false') = 'true' then
            v_got := v_got || jsonb_build_object(v_ids[i]::text, v_take);
          end if;
        end if;
      end loop;
    end if;
    new.stock_consumed := nullif(v_got, '{}'::jsonb);
    new.stock_deferred := false;
    if v_short is not null then
      insert into public.order_events (order_id, event, actor, note)
      values (new.id, 'ajuste', auth.uid(),
              left('La reserva empezó sin stock suficiente de: ' || v_short
                   || '. Se descontó lo que había; corrige el inventario con un ajuste.', 300));
    end if;
  end if;

  return new;
end $$;
revoke all on function public.order_status_guard() from public, anon, authenticated;
comment on function public.order_status_guard() is
  '4.4 (D53, F-255; D117): guarda los cambios de estado de un pedido: reactivar solo como nuevo o en preparación, la captura antes de la cocina, el stock que vuelve al cancelar y se vuelve a tomar al reactivar, y el de la reserva al empezarla en la cocina: lo aplazado y, desde D53, lo de una reserva que no descontó nada porque su plato no tenía receta al reservar. Desde D117 todo eso, en el stock de la sucursal del pedido.';

create or replace function public.reservation_defer_stock(p_order uuid)
returns void
language plpgsql security definer
set search_path = public
as $$
declare
  v_o public.orders%rowtype;
  k   text;
  v   numeric;
  v_r jsonb;
begin
  select * into v_o from public.orders where id = p_order for update;
  if not found or v_o.status <> 'nueva' or v_o.stock_deferred then
    return;
  end if;
  if v_o.stock_consumed is not null and v_o.stock_restored_at is null then
    for k, v in select key, (value #>> '{}')::numeric from jsonb_each(v_o.stock_consumed) loop
      if v > 0 then
        -- Un insumo que ya no existe no tiene a dónde volver (como al cancelar).
        v_r := public.inventory_apply(k::uuid, 'devolucion', v, null, v_o.id, null,
                                      'Reserva: se descuenta el día de la reserva', now(), v_o.branch_id);
      end if;
    end loop;
  end if;
  update public.orders set stock_consumed = null, stock_deferred = true where id = p_order;
end $$;
revoke all on function public.reservation_defer_stock(uuid) from public, anon, authenticated;
comment on function public.reservation_defer_stock(uuid) is
  'Revisión de B6.7 (F-100): pasa la cuenta sin empezar de una reserva a descontar su stock el día de la reserva (4.4): devuelve lo que ya había descontado (desde D117, a la sucursal de la reserva) y la deja aplazada. La usan move_reservation_item y merge_reservation_accounts cuando dos cuentas con distinto estado se mezclan. Interna.';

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
        v_r := public.inventory_apply(k::uuid, 'devolucion', v, null, old.id, null, 'Pedido borrado', now(), old.branch_id);
      end if;
    end loop;
  end if;
  return old;
end $$;
revoke all on function public.restore_stock_on_delete() from public, anon, authenticated;
comment on function public.restore_stock_on_delete() is
  'H34 (D117): al borrar un pedido que descontó stock y no lo devolvió, lo devuelve a la sucursal del pedido. Disparador.';

create or replace function public.order_take_stock(p_order uuid, p_kind text, p_needs jsonb, p_reason text)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_ids   uuid[];
  v_needs numeric[];
  v_qty   numeric;
  v_name  text;
  v_r     jsonb;
  v_cost  numeric := 0;
  i       int;
  -- D117: lo que sale de un pedido sale de su sucursal.
  v_branch uuid := coalesce((select o.branch_id from public.orders o where o.id = p_order), public.default_branch_id());
begin
  if p_kind not in ('merma', 'cortesia') then
    raise exception 'order_take_stock: tipo no válido (%)', p_kind using errcode = 'P0001';
  end if;
  select array_agg(e.key::uuid order by e.key::uuid), array_agg((e.value #>> '{}')::numeric order by e.key::uuid)
    into v_ids, v_needs
    from jsonb_each(coalesce(p_needs, '{}'::jsonb)) e
   where (e.value #>> '{}')::numeric > 0;
  if v_ids is null then
    return jsonb_build_object('ok', true, 'cost', 0);
  end if;
  perform 1 from public.inventory_items where id = any(v_ids) order by id for update;
  for i in 1 .. array_length(v_ids, 1) loop
    select public.inventory_branch_quantity(id, v_branch), name into v_qty, v_name
      from public.inventory_items where id = v_ids[i];
    if v_qty is not null and v_qty < v_needs[i] then
      return jsonb_build_object('ok', false, 'error', 'out_of_stock', 'ingredient', v_name,
        'available', v_qty, 'needed', v_needs[i],
        'message', format('No alcanza el stock de %s (hay %s, se necesitan %s).', v_name, v_qty, v_needs[i]));
    end if;
  end loop;
  for i in 1 .. array_length(v_ids, 1) loop
    v_r := public.inventory_apply(v_ids[i], p_kind, -v_needs[i], null, p_order, null, p_reason, now(), v_branch);
    if coalesce(v_r->>'ok', 'false') <> 'true' then
      continue when v_r->>'error' = 'not_found';
      raise exception '%', v_r->>'message' using errcode = 'P0001';
    end if;
    v_cost := v_cost + v_needs[i] * coalesce((v_r->>'unit_cost')::numeric, 0);
  end loop;
  return jsonb_build_object('ok', true, 'cost', round(v_cost, 2));
end $$;
revoke all on function public.order_take_stock(uuid, text, jsonb, text) from public, anon, authenticated;
comment on function public.order_take_stock(uuid, text, jsonb, text) is
  'P5 (D117): saca del stock de la sucursal del pedido lo de una cortesía o de un plato rehecho (merma), al promedio de esa sucursal; out_of_stock si no alcanza. La usan add_courtesy_item y correct_order_item. Interna.';

create or replace function public.order_void_waste(p_order public.orders, p_code text)
returns boolean
language plpgsql security definer
set search_path = public
as $$
declare
  k       text;
  v       numeric;
  v_r     jsonb;
  v_waste boolean := false;
begin
  if p_order.stock_consumed is null or p_order.stock_restored_at is not null then
    return false;
  end if;
  for k, v in select key, (value #>> '{}')::numeric from jsonb_each(p_order.stock_consumed) loop
    if v > 0 then
      -- D61: registrada por error, nadie la cocinó (lo afirma el dueño, el
      -- único que puede usar este motivo con la cocina empezada): lo
      -- descontado vuelve al costo con que salió la venta, como al cancelar,
      -- y no hay merma.
      if p_code is not distinct from 'entry_error' then
        v_r := public.inventory_apply(k::uuid, 'devolucion', v, null, p_order.id, null,
                                      'Pedido registrado por error', now(), p_order.branch_id);
        continue;
      end if;
      -- D117: vuelve al promedio de la sucursal del pedido, el mismo con que
      -- sale la merma; con el del negocio, el de la sucursal se movería.
      v_r := public.inventory_apply(k::uuid, 'devolucion', v,
                                    (select s.avg_cost from public.inventory_stock s
                                      where s.inventory_item_id = k::uuid and s.branch_id = p_order.branch_id),
                                    p_order.id, null, 'Pedido anulado', now(), p_order.branch_id);
      if coalesce(v_r->>'ok', 'false') = 'true' then
        v_r := public.inventory_apply(k::uuid, 'merma', -v, null, p_order.id, null,
                                      left('Merma: pedido anulado (' || p_code || ')', 200), now(),
                                      p_order.branch_id);
        v_waste := true;
      end if;
    end if;
  end loop;
  return v_waste;
end $$;
revoke all on function public.order_void_waste(public.orders, text) from public, anon, authenticated;
comment on function public.order_void_waste(public.orders, text) is
  'P4b: lo descontado de un pedido anulado (stock_consumed, si no se devolvió) vuelve al inventario y sale como merma por insumo, al costo promedio (el valor del inventario no cambia); devuelve true si hubo merma. Desde D61, con el motivo entry_error («Error al registrar el pedido») vuelve solo como devolución, al costo de la venta, sin merma (nadie lo cocinó; con la cocina empezada lo autoriza solo el dueño), y devuelve false. Desde D117, en la sucursal del pedido y al promedio de esa sucursal. La usan void_order y decide_refund. Interna.';

create or replace function public.order_remove_item(p_order public.orders, p_req public.refund_requests)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_line     public.order_items%rowtype;
  -- D61: registrado por error, nadie lo cocinó: vuelve sin merma aunque la
  -- cocina haya empezado (con la cocina empezada lo autoriza solo el dueño).
  v_started  boolean := public.order_kitchen_started(p_order) and p_req.reason_code is distinct from 'entry_error';
  v_needs    jsonb;
  v_consumed jsonb := p_order.stock_consumed;
  v_ids      uuid[];
  v_take     numeric;
  v_r        jsonb;
  v_waste    boolean := false;
  k          text;
  v          numeric;
  v_inv      public.electronic_invoices%rowtype;
  -- F-136: lo del plato y su parte del servicio (la solicitud trae los dos).
  v_dish     numeric;
  v_share    numeric;
begin
  select * into v_line from public.order_items where id = p_req.order_item_id for update;
  v_dish := v_line.subtotal - round(v_line.unit_price * (v_line.quantity - p_req.quantity), 2);
  v_share := greatest(p_req.amount - v_dish, 0);
  select coalesce(jsonb_object_agg(n.inventory_item_id, n.needed), '{}'::jsonb) into v_needs
    from public.order_line_stock_needs(v_line.id, p_req.quantity) n;
  if v_consumed is not null and p_order.stock_restored_at is null then
    select array_agg(e.key::uuid order by e.key::uuid) into v_ids from jsonb_each(v_needs) e;
    perform 1 from public.inventory_items where id = any(coalesce(v_ids, '{}'::uuid[])) order by id for update;
    for k, v in select e.key, (e.value #>> '{}')::numeric from jsonb_each(v_needs) e order by e.key::uuid loop
      -- Solo lo que el pedido de verdad descontó.
      v_take := least(v, coalesce((v_consumed->>k)::numeric, 0));
      continue when v_take <= 0;
      if v_started then
        -- D117: al promedio de la sucursal del pedido, el de la merma.
        v_r := public.inventory_apply(k::uuid, 'devolucion', v_take,
                                      (select s.avg_cost from public.inventory_stock s
                                        where s.inventory_item_id = k::uuid and s.branch_id = p_order.branch_id),
                                      p_order.id, null, 'Plato quitado', now(), p_order.branch_id);
        if coalesce(v_r->>'ok', 'false') = 'true' then
          v_r := public.inventory_apply(k::uuid, 'merma', -v_take, null, p_order.id, null,
                                        'Merma: plato quitado ya preparado', now(), p_order.branch_id);
          v_waste := true;
        end if;
      else
        v_r := public.inventory_apply(k::uuid, 'devolucion', v_take, null, p_order.id, null,
                                      case when p_req.reason_code = 'entry_error' then 'Plato registrado por error'
                                           else 'Plato quitado' end, now(), p_order.branch_id);
      end if;
      v_consumed := jsonb_set(v_consumed, array[k],
                              to_jsonb(round(coalesce((v_consumed->>k)::numeric, 0) - v_take, 3)));
    end loop;
  end if;

  if v_line.quantity - p_req.quantity > 0 then
    update public.order_items
       set quantity = quantity - p_req.quantity,
           subtotal = round(unit_price * (quantity - p_req.quantity), 2)
     where id = v_line.id;
  else
    update public.order_items set line_kind = 'quitada', subtotal = 0 where id = v_line.id;
  end if;
  update public.orders
     set subtotal = subtotal - v_dish, service_charge = greatest(service_charge - v_share, 0),
         total = total - p_req.amount,
         stock_consumed = v_consumed
   where id = p_order.id;
  -- D62: sin cobrar (lo pedido sin solicitud guardada, p_req.id nulo) no se
  -- devolvió nada: `amount` y `service_share` son lo devuelto y quedan en 0
  -- (Finanzas → Pérdidas los suma como dinero devuelto y acct_order_target
  -- resta `service_share` de lo devuelto). Lo que bajó el total queda en el
  -- evento y en la bitácora; el motivo, en las dos.
  insert into public.order_adjustments (tenant_id, order_id, order_item_id, kind, item_snapshot, quantity, cost,
                                        amount, refund_request_id, reason_code, note, authorized_by, status,
                                        closed_at, service_share)
  values (p_req.tenant_id, p_order.id, v_line.id, 'removal',
          jsonb_build_object('menu_item_id', v_line.menu_item_id, 'name', v_line.name,
                             'variant_label', v_line.variant_label, 'modifiers_label', v_line.modifiers_label,
                             'unit_price', v_line.unit_price, 'quantity', v_line.quantity),
          p_req.quantity, 0, case when p_req.id is null then 0 else p_req.amount end, p_req.id, p_req.reason_code,
          p_req.note, auth.uid(), 'aplicado', now(),
          case when p_req.id is null then 0 else v_share end);
  insert into public.order_events (order_id, event, actor, note, reason_code, total, payment_method)
  values (p_order.id, 'ajuste', auth.uid(),
          left(case when p_req.id is null
                    then format('Quitado %s× %s (sin cobrar)', p_req.quantity, v_line.name)
                    else format('Quitado %s× %s (devolución de %s)', p_req.quantity, v_line.name, p_req.amount) end
               || coalesce(': ' || p_req.note, ''), 300),
          p_req.reason_code, p_req.amount, p_order.payment_method::text);
  -- P6b: con factura con los datos del cliente, lo quitado pide su nota de
  -- crédito parcial (Gerencia → Facturación la emite).
  select * into v_inv from public.electronic_invoices
   where order_id = p_order.id and doc_type = '01' and status = 'autorizada' and buyer_id_type <> '07'
   order by created_at desc limit 1;
  if found then
    insert into public.credit_note_requests (tenant_id, invoice_id, order_id, cause, status, note, amount, lines,
                                             refund_request_id)
    values (v_inv.tenant_id, v_inv.id, p_order.id, 'item_removed', 'pendiente',
            left(format('Quitado %s× %s', p_req.quantity, v_line.name), 300), v_dish,
            jsonb_build_array(jsonb_build_object('order_item_id', v_line.id, 'quantity', p_req.quantity)),
            p_req.id);
  end if;
  return jsonb_build_object('ok', true, 'waste', v_waste, 'credit_note_requested', v_inv.id is not null);
end $$;
revoke all on function public.order_remove_item(public.orders, public.refund_requests) from public, anon, authenticated;
comment on function public.order_remove_item(public.orders, public.refund_requests) is
  'P6a: quita las unidades de lo pedido (p_req): el stock que el pedido descontó vuelve (con la cocina empezada, como merma; desde D61, con entry_error vuelve sin merma), la línea baja o queda quitada a 0, bajan subtotal, servicio y total, y quedan el ajuste removal y el evento ajuste; con factura con datos autorizada, la nota de crédito parcial. Desde D62 p_req puede venir sin guardar (id nulo, remove_unpaid_item): sin cobro, el ajuste guarda amount y service_share en 0 (no se devolvió nada) y el evento dice «sin cobrar». Desde D117 el stock vuelve a la sucursal del pedido, al promedio de esa sucursal. La usan decide_refund y remove_unpaid_item. Interna.';

-- ---------------------------------------------------------------------
-- §6) Compras por sucursal (D117, parte 7). Las anteriores:
--     register_purchase v6 (20261030040000_gastos_inventario_reglas.sql:70),
--     void_purchase v3 (20261029200000_anular_compra_promedio.sql:107) y
--     delete_purchase v2 (20261013180000_h34_movimientos_de_inventario.sql:419).
--     Con una sola sucursal, has_permission(clave, la principal) es lo
--     mismo que has_tenant_permission(clave).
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
  -- o no al stock), la compra va en la unidad del insumo: hoy no hay
  -- conversiones, y 3 «unidad» no son 3 kg.
  if v_inv is not null then
    select i.unit, i.name into v_item_unit, v_item_name from public.inventory_items i where i.id = v_inv;
    if found and v_item_unit is distinct from v_unit then
      return jsonb_build_object('ok', false, 'error', 'invalid_unit',
        'message', format('«%s» se lleva en %s: la compra va en esa unidad (hoy no hay conversiones).',
                          left(v_item_name, 60), v_item_unit));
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

  insert into public.purchases (item_name, inventory_item_id, quantity, unit, unit_price, purchased_at, notes, scope, stock_applied,
                                branch_id)
  values (v_name, v_inv, v_qty, v_unit, v_price, v_at, nullif(trim(coalesce(p->>'notes', '')), ''),
          v_scope::public.expense_scope, v_apply, v_branch)
  returning id into v_pid;

  if v_apply then
    -- H34: la entrada al precio de la compra (si es 0, no mueve el promedio).
    v_move := public.inventory_apply(v_inv, 'compra', v_qty, v_price, null, v_pid, null, v_at, v_branch);
    if coalesce(v_move->>'ok', 'false') <> 'true' then
      raise exception 'inventory_apply: %', v_move->>'message';
    end if;
  end if;

  -- F-323: la huella de la compra, con su scope (D60: el hogar solo lo ve el dueño).
  perform public.log_audit('purchases.registered', 'purchases', v_pid::text,
    jsonb_build_object('name', v_name, 'quantity', v_qty, 'unit', v_unit, 'unit_price', v_price,
                       'total', round(v_qty * v_price, 2), 'purchased_at', v_at, 'scope', v_scope,
                       'stock_applied', v_apply, 'branch_id', v_branch));

  return jsonb_build_object('ok', true, 'purchase_id', v_pid, 'inventory_item_id', v_inv, 'scope', v_scope,
    'avg_cost', v_move->'avg_cost');
exception when others then
  raise warning 'register_purchase falló: % / %', sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error', 'message', 'No se pudo registrar la compra.');
end;
$fn$;
revoke all on function public.register_purchase(jsonb, boolean) from public, anon, authenticated;
grant execute on function public.register_purchase(jsonb, boolean) to authenticated;
comment on function public.register_purchase(jsonb, boolean) is
  'H05 y R6b-2: registra una compra del restaurante (y, si se pide, la suma al stock al precio de la compra: H34) o del hogar (nunca toca el inventario). El dueño o quien tiene expenses.manage o inventory.manage (DR34); el hogar, solo el dueño. La fecha va del primer día del mes en curso o de 7 días atrás (lo más antiguo) a hoy, salvo una sesión de mantenimiento con ojo.purchase_backfill (D89, F-317); ligada a un insumo, en su unidad (D89, F-318). Desde D117, p.branch_id (por omisión, la principal; del negocio y no cerrada): la compra entra al stock de esa sucursal y el permiso se mira allí; la del hogar va a la principal. Deja «purchases.registered» en la bitácora con el scope y la sucursal (F-323).';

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
      v_short := v_stock < v_p.quantity;
      if least(v_stock, v_p.quantity) > 0 then
        v_move := public.inventory_apply(v_p.inventory_item_id, 'compra', -least(v_stock, v_p.quantity), v_p.unit_price, null,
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
  'R6b-2: anula una compra con su motivo (no se borra): devuelve su stock como compra en negativo (F-51), al precio de la compra, y deshace su aporte al costo promedio (D58; con piso 0, y sin cambiarlo si no queda stock); sale de Finanzas y el motor contable la revierte. El dueño o quien tiene expenses.manage o inventory.manage (DR34) en la sucursal de la compra (D117), cuyo stock es el que baja; el hogar, solo el dueño. Deja «purchases.voided» en la bitácora con el scope de la compra.';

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
      v_short := v_stock < v_p.quantity;
      if least(v_stock, v_p.quantity) > 0 then
        v_move := public.inventory_apply(v_p.inventory_item_id, 'ajuste', -least(v_stock, v_p.quantity), null, null,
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
  'H34 (D117): borra una compra y saca su stock de la sucursal de la compra como ajuste. Solo el mantenimiento: la API la perdió en R6b-2 (las compras se anulan con void_purchase).';

-- ---------------------------------------------------------------------
-- §7) Ajustes, mermas y mínimos por sucursal (D117, partes 8 y 19).
--     adjust_stock v3; la v2 es 20261030040000_gastos_inventario_reglas.sql:212.
-- ---------------------------------------------------------------------
create or replace function public.adjust_stock(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max_reason constant int := 300;
  -- D90 (F-326): el motivo de una merma o de un ajuste que baja la cantidad.
  c_min_reason constant int := 3;
  v_id     uuid := public.try_uuid(p->>'id');
  v_kind   text := coalesce(nullif(p->>'kind', ''), 'ajuste');
  v_qty    numeric := public.try_numeric(p->>'quantity');
  v_cost   numeric := public.try_numeric(p->>'unit_cost');
  v_reason text := left(btrim(coalesce(p->>'reason', '')), c_max_reason);
  v_cur    numeric;
  v_archived timestamptz;
  v_delta  numeric;
  v_r      jsonb;
  -- D117: la sucursal del ajuste (por omisión, la principal).
  v_branch uuid := coalesce(public.try_uuid(p->>'branch_id'), public.default_branch_id());
begin
  if not (public.is_admin() or public.has_permission('inventory.manage', v_branch)) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No tienes permiso para ajustar el inventario.');
  end if;
  if v_kind not in ('ajuste', 'merma') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El movimiento es un ajuste o una merma.');
  end if;
  if v_qty is null or v_qty < 0 or (v_kind = 'merma' and v_qty = 0) then
    return jsonb_build_object('ok', false, 'error', 'invalid_quantity',
      'message', case when v_kind = 'merma' then 'Escribe cuánto se perdió (más que cero).' else 'Escribe una cantidad válida (0 o más).' end);
  end if;
  if v_kind = 'merma' and char_length(v_reason) < c_min_reason then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Una merma lleva su motivo (qué pasó).');
  end if;
  if (coalesce(p->>'branch_id', '') <> '' and public.try_uuid(p->>'branch_id') is null)
     or not exists (select 1 from public.branches b
                     where b.id = v_branch and b.tenant_id = public.current_tenant_id() and b.status <> 'closed') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Esa sucursal no existe o está cerrada.');
  end if;
  -- D117 (parte 19): el insumo se bloquea ANTES de leer el saldo: si no, una
  -- venta que se confirma entre la lectura y el movimiento deja otra cifra
  -- que la contada. El saldo es el de la sucursal, en otra tabla: por eso el
  -- bloqueo va en su propia sentencia y la lectura en la siguiente (la que
  -- espera el bloqueo solo refresca la fila bloqueada, no inventory_stock).
  perform 1 from public.inventory_items where id = v_id for update;
  select public.inventory_branch_quantity(id, v_branch), archived_at into v_cur, v_archived
    from public.inventory_items where id = v_id;
  if v_cur is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese insumo ya no existe en el inventario.');
  end if;
  -- D90 (F-327): un insumo archivado está en 0 y no se ajusta; una compra o
  -- «Restaurar» lo vuelven a la lista.
  if v_archived is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese insumo está archivado: restáuralo antes de ajustarlo.');
  end if;
  v_delta := case when v_kind = 'merma' then -v_qty else round(v_qty - v_cur, 3) end;
  -- D90 (F-326): bajar la cantidad cuenta como costo de ventas: lleva motivo, como la merma.
  if v_kind = 'ajuste' and v_delta < 0 and char_length(v_reason) < c_min_reason then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Bajar la cantidad lleva su motivo (de 3 a 300 caracteres): qué pasó con lo que falta.');
  end if;
  if v_delta = 0 then
    return jsonb_build_object('ok', true, 'unchanged', true, 'balance', v_cur);
  end if;
  v_r := public.inventory_apply(v_id, v_kind, v_delta, case when v_delta > 0 then v_cost end, null, null,
           nullif(v_reason, ''), now(), v_branch);
  return v_r;
end $$;
revoke all on function public.adjust_stock(jsonb) from public, anon, authenticated;
grant execute on function public.adjust_stock(jsonb) to authenticated;
comment on function public.adjust_stock(jsonb) is
  'H34: un ajuste (la cantidad real contada) o una merma (lo que se perdió), como movimiento del inventario. El dueño o quien tiene inventory.manage. La merma y el ajuste que baja la cantidad llevan motivo de 3 a 300 caracteres (D90, F-326); un insumo archivado no se ajusta (D90). Desde D117, p.branch_id (por omisión, la principal; del negocio y no cerrada): el permiso se mira en esa sucursal, la diferencia del ajuste se calcula contra su saldo y el insumo se bloquea antes de leerlo (una venta que se cruza no cambia la cifra contada).';

-- El mínimo propio de una sucursal: inventory_items.min_quantity es el del
-- insumo y vale para cada sucursal; esta excepción lo reemplaza en una.
create or replace function public.set_stock_minimum(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  -- min_quantity es numeric(12,3): de 10^9 para arriba no cabe.
  c_max_minimum constant numeric := 1000000000;
  v_item   uuid := public.try_uuid(p->>'item');
  v_branch uuid := public.try_uuid(p->>'branch');
  v_raw    text := nullif(btrim(coalesce(p->>'minimum', '')), '');
  v_min    numeric := round(public.try_numeric(v_raw), 3);
  v_name   text;
begin
  if auth.uid() is null or not (public.is_admin() or public.has_permission('inventory.manage')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No tienes permiso para cambiar los mínimos del inventario.');
  end if;
  if v_item is null or v_branch is null
     or (v_raw is not null and (v_min is null or v_min < 0 or v_min >= c_max_minimum)) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige el insumo, la sucursal y un mínimo de 0 a 999 999 999 (vacío: rige el del insumo).');
  end if;
  -- Como adjust_stock y register_purchase: una sucursal cerrada no lleva stock.
  if not exists (select 1 from public.branches b
                  where b.id = v_branch and b.tenant_id = public.current_tenant_id() and b.status <> 'closed') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Esa sucursal no existe o está cerrada.');
  end if;
  if not public.has_permission('inventory.manage', v_branch) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No llevas el inventario de esa sucursal.');
  end if;
  select name into v_name from public.inventory_items where id = v_item and archived_at is null;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese insumo ya no existe en el inventario.');
  end if;
  insert into public.inventory_stock (tenant_id, inventory_item_id, branch_id, min_quantity)
  values (public.current_tenant_id(), v_item, v_branch, v_min)
  on conflict (inventory_item_id, branch_id) do update set min_quantity = excluded.min_quantity, updated_at = now();
  perform public.log_audit('inventory_items.branch_minimum_set', 'inventory_items', v_item::text,
    jsonb_build_object('name', v_name, 'branch_id', v_branch, 'minimum', v_min));
  return jsonb_build_object('ok', true, 'minimum', v_min);
end $$;
revoke all on function public.set_stock_minimum(jsonb) from public, anon, authenticated;
grant execute on function public.set_stock_minimum(jsonb) to authenticated;
comment on function public.set_stock_minimum(jsonb) is
  'D117: el mínimo de alerta propio de una sucursal (p = {item, branch, minimum}; minimum vacío = rige el del insumo). El dueño o quien tiene inventory.manage en esa sucursal. Deja «inventory_items.branch_minimum_set» en la bitácora.';

-- ---------------------------------------------------------------------
-- §8) transfer_stock · el traslado entre sucursales (D117, parte 6).
-- ---------------------------------------------------------------------
create or replace function public.transfer_stock(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_reason_min constant int := 3;
  c_reason_max constant int := 300;
  v_item   uuid := public.try_uuid(p->>'item');
  v_from   uuid := public.try_uuid(p->>'from_branch');
  v_to     uuid := public.try_uuid(p->>'to_branch');
  v_qty    numeric := round(public.try_numeric(p->>'quantity'), 3);
  v_reason text := btrim(coalesce(p->>'reason', ''));
  v_it     public.inventory_items%rowtype;
  v_fb     public.branches%rowtype;
  v_tb     public.branches%rowtype;
  v_tid    uuid := gen_random_uuid();
  v_out    jsonb;
  v_in     jsonb;
  v_cost   numeric;
begin
  if auth.uid() is null or not (public.is_admin() or public.has_permission('inventory.manage')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No tienes permiso para trasladar stock.');
  end if;
  if v_item is null or v_from is null or v_to is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige el insumo y las dos sucursales.');
  end if;
  if v_from = v_to then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El traslado va de una sucursal a otra distinta.');
  end if;
  if v_qty is null or v_qty <= 0 then
    return jsonb_build_object('ok', false, 'error', 'invalid_quantity', 'message', 'Escribe cuánto se traslada (más que cero).');
  end if;
  if char_length(v_reason) not between c_reason_min and c_reason_max then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe el motivo del traslado (de 3 a 300 caracteres).');
  end if;
  select * into v_fb from public.branches where id = v_from and tenant_id = public.current_tenant_id();
  select * into v_tb from public.branches where id = v_to and tenant_id = public.current_tenant_id();
  if v_fb.id is null or v_tb.id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Esa sucursal no es del negocio.');
  end if;
  -- La regla de F-158: hay que llevar el inventario en las dos.
  if not (public.has_permission('inventory.manage', v_from) and public.has_permission('inventory.manage', v_to)) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Para trasladar tienes que llevar el inventario de las dos sucursales.');
  end if;
  if v_tb.status = 'closed' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'La sucursal de destino está cerrada.');
  end if;
  -- Entre dos RUC el stock cambia de dueño: no es un traslado.
  if v_fb.legal_entity_id is distinct from v_tb.legal_entity_id then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Entre empresas distintas es una venta: la registra el contador.');
  end if;
  select * into v_it from public.inventory_items where id = v_item for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese insumo ya no existe en el inventario.');
  end if;
  if v_it.archived_at is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese insumo está archivado: restáuralo antes de trasladarlo.');
  end if;
  -- Sale del origen a su promedio y entra al destino con ese mismo costo:
  -- el total del negocio y su valor no cambian. Sin stock: out_of_stock con
  -- el saldo del origen.
  v_out := public.inventory_apply(v_item, 'traslado', -v_qty, null, null, null, v_reason, now(), v_from, v_tid);
  if coalesce(v_out->>'ok', 'false') <> 'true' then
    return v_out;
  end if;
  v_cost := (v_out->>'unit_cost')::numeric;
  v_in := public.inventory_apply(v_item, 'traslado', v_qty, v_cost, null, null, v_reason, now(), v_to, v_tid);
  if coalesce(v_in->>'ok', 'false') <> 'true' then
    raise exception 'transfer_stock: %', v_in->>'message';
  end if;
  perform public.log_audit('inventory_items.transferred', 'inventory_items', v_item::text,
    jsonb_build_object('name', v_it.name, 'quantity', v_qty, 'unit', v_it.unit, 'unit_cost', v_cost,
                       'from_branch', v_from, 'from_name', v_fb.name, 'to_branch', v_to, 'to_name', v_tb.name,
                       'reason', v_reason, 'transfer_id', v_tid));
  return jsonb_build_object('ok', true, 'transfer_id', v_tid, 'from_balance', (v_out->>'balance')::numeric,
                            'to_balance', (v_in->>'balance')::numeric, 'unit_cost', v_cost);
end $$;
revoke all on function public.transfer_stock(jsonb) from public, anon, authenticated;
grant execute on function public.transfer_stock(jsonb) to authenticated;
comment on function public.transfer_stock(jsonb) is
  'D117: traslada stock de un insumo entre dos sucursales de la misma entidad legal (p = {item, from_branch, to_branch, quantity, reason}): sale del origen a su promedio y entra al destino con ese costo (dos movimientos «traslado» con el mismo transfer_id). El dueño o quien tiene inventory.manage en las dos; el destino no cerrado; motivo de 3 a 300 caracteres; entre RUC distintos, invalid_state (es una venta). Deja «inventory_items.transferred» en la bitácora y responde {ok, transfer_id, from_balance, to_balance, unit_cost}.';

-- ---------------------------------------------------------------------
-- §9) save_branch v6 (D117, parte 16): «cerrada» no se queda con stock.
--     La v5 es 20261104110000_sucursales_bien_separadas.sql:175.
-- ---------------------------------------------------------------------
create or replace function public.save_branch(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_id      uuid := public.try_uuid(p->>'id');
  v_entity  uuid := public.try_uuid(p->>'legal_entity_id');
  v_unit    uuid := public.try_uuid(p->>'org_unit_id');
  v_name    text := btrim(coalesce(p->>'name', ''));
  v_address text := nullif(btrim(coalesce(p->>'address', '')), '');
  v_city    text := nullif(btrim(coalesce(p->>'city', '')), '');
  v_status  text := coalesce(nullif(p->>'status', ''), 'active');
  -- 6.1: las mesas y si recibe pedidos de la web; solo cambian si vienen.
  v_tables  int := public.try_int(p->>'table_count');
  -- B9.1 (S15): el motivo de mover la sucursal a otra entidad legal.
  v_reason  text := btrim(coalesce(p->>'reason', ''));
  v_moved   boolean;
  v_old     record;
  v_new     uuid;
  -- D116: si recibirá la web, lo que le falta para facturar, el código que
  -- choca en la entidad de destino y lo que queda abierto al cerrarla.
  v_web     boolean;
  v_gap     text;
  v_code    text;
  v_resv    int;
  v_orders  int;
  v_shifts  int;
  -- D117: cuántos insumos tienen stock en ella.
  v_stocked int;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador cambia las sucursales.');
  end if;
  if char_length(v_name) not between 1 and 120
     or char_length(coalesce(v_address, '')) > 200 or char_length(coalesce(v_city, '')) > 80
     or v_status not in ('planned', 'active', 'temporarily_closed', 'closed')
     or (p->>'org_unit_id' is not null and p->>'org_unit_id' <> '' and
         (v_unit is null or not exists (select 1 from public.org_units
                                         where id = v_unit and tenant_id = public.current_tenant_id())))
     or (v_entity is not null and not exists (select 1 from public.legal_entities
                                               where id = v_entity and tenant_id = public.current_tenant_id())) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Revisa el nombre, la dirección, el estado y la entidad legal de la sucursal.');
  end if;
  if (p ? 'table_count' and (v_tables is null or v_tables not between 1 and 200))
     or (p ? 'web_orders' and jsonb_typeof(p->'web_orders') is distinct from 'boolean') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Las mesas van de 1 a 200, y «Recibe pedidos de la web» es sí o no.');
  end if;
  if exists (select 1 from public.branches
              where tenant_id = public.current_tenant_id()
                and lower(btrim(name)) = lower(v_name) and id is distinct from v_id) then
    return jsonb_build_object('ok', false, 'error', 'duplicate',
      'message', 'Ya hay una sucursal con ese nombre.');
  end if;
  if v_id is null then
    if not public.is_module_enabled('module_sucursales') then
      return jsonb_build_object('ok', false, 'error', 'module_disabled',
        'message', 'Para abrir otra sucursal enciende Sucursales en Configuración → Módulos.');
    end if;
    -- D116: con Facturación encendida, una sucursal nueva todavía no tiene
    -- establecimiento ni puntos de emisión: nace «por abrir».
    if v_status = 'active' and public.is_module_enabled('module_facturacion') then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Con Facturación encendida, crea la sucursal «por abrir», carga su establecimiento y sus puntos de emisión en Configuración → Facturación, y después ábrela.');
    end if;
    insert into public.branches (legal_entity_id, org_unit_id, name, address, city, status,
                                 table_count, web_orders)
    values (coalesce(v_entity, (select id from public.legal_entities
                                 where tenant_id = public.current_tenant_id() and is_default)),
            v_unit, v_name, v_address, v_city, v_status,
            coalesce(v_tables, 9), coalesce((p->>'web_orders')::boolean, false))
    returning id into v_new;
    insert into public.cash_registers (branch_id, name, kind)
    values (v_new, 'Caja principal', 'pos'), (v_new, 'Web', 'web');
    perform public.log_audit('branch.saved', 'branch', v_new::text,
      jsonb_build_object('name', v_name, 'status', v_status));
    return jsonb_build_object('ok', true, 'id', v_new);
  end if;
  select * into v_old from public.branches
   where id = v_id and tenant_id = public.current_tenant_id();
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa sucursal no existe.');
  end if;
  -- La predeterminada atiende la web y los pedidos sin sucursal: no se cierra.
  if v_old.is_default and v_status <> 'active' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La sucursal principal no se puede cerrar: atiende los pedidos de la web.');
  end if;
  -- 6.1: la web sin local elegido va a la principal, así que ella siempre los recibe.
  if v_old.is_default and p ? 'web_orders' and not (p->>'web_orders')::boolean then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La sucursal principal siempre recibe los pedidos de la web.');
  end if;
  -- La factura del local y el turno de caja buscan una caja «pos» activa de
  -- la sucursal: no se abre sin una. (Las guardas de save_cash_register y
  -- delete_cash_register solo cuidan las ya abiertas; la principal nunca
  -- sale de 'active', así que esto no la toca.)
  if v_status = 'active' and v_old.status <> 'active'
     and not exists (select 1 from public.cash_registers
                      where branch_id = v_id and kind = 'pos' and active) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Activa una caja de la sucursal antes de abrirla.');
  end if;
  v_moved := v_entity is not null and v_entity is distinct from v_old.legal_entity_id;
  v_web := case when p ? 'web_orders' then (p->>'web_orders')::boolean else v_old.web_orders end;
  -- D116: con Facturación encendida, abrirla, darle la web o moverla de
  -- entidad pide lo que su factura necesita; si no, cada venta cobrada
  -- quedaría «sin comprobante» (not_configured).
  if v_status = 'active'
     and (v_old.status <> 'active' or (v_web and not v_old.web_orders) or v_moved) then
    v_gap := public.branch_invoicing_gap(v_id, coalesce(v_entity, v_old.legal_entity_id), v_web);
    if v_gap is not null then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', v_gap);
    end if;
  end if;
  -- D116: deja de atender solo sin nada abierto en ella: las reservas
  -- abiertas, los pedidos sin terminar o sin cobrar (los de una reserva
  -- cuentan con su reserva) y los turnos de caja.
  if v_status <> 'active' and v_status is distinct from v_old.status then
    select count(*) into v_resv from public.reservations
     where branch_id = v_id and status = 'abierta';
    select count(*) into v_orders from public.orders
     where branch_id = v_id and reservation_account_id is null and status <> 'cancelada'
       and (status in ('nueva', 'preparando', 'motorizado', 'retirada') or payment_status = 'pendiente');
    select count(*) into v_shifts from public.cash_sessions
     where branch_id = v_id and status = 'open';
    if v_resv + v_orders + v_shifts > 0 then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', format('Antes de cerrarla, termina o mueve lo que queda abierto en ella: reservas abiertas: %s · pedidos sin terminar o sin cobrar: %s · turnos de caja abiertos: %s.',
                          v_resv, v_orders, v_shifts),
        'open_reservations', v_resv, 'open_orders', v_orders, 'open_shifts', v_shifts);
    end if;
  end if;
  -- D117: «cerrada» no se queda con stock: sin vender ni ajustar desde la
  -- pantalla, su inventario quedaría valorado en los libros.
  if v_status = 'closed' and v_old.status <> 'closed' then
    select count(*) into v_stocked from public.inventory_stock where branch_id = v_id and quantity > 0;
    if v_stocked > 0 then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', format('Esta sucursal todavía tiene stock de %s insumo(s): trasládalo a otra sucursal de la misma empresa o regístralo como merma antes de cerrarla.', v_stocked),
        'stocked_items', v_stocked);
    end if;
  end if;
  -- B9.1 (S15): mover la sucursal a otra entidad legal cambia quién factura
  -- lo que vende: pide la reautenticación fuerte y el motivo, como el
  -- régimen de la entidad.
  if v_moved then
    -- D116: su establecimiento pasa a la entidad de destino
    -- (sri_establishment_branch_trigger), donde los códigos son únicos.
    select e.code into v_code from public.sri_establishments e
     where e.branch_id = v_id
       and exists (select 1 from public.sri_establishments o
                    where o.legal_entity_id = v_entity and o.code = e.code and o.id <> e.id);
    if v_code is not null then
      return jsonb_build_object('ok', false, 'error', 'duplicate',
        'message', format('La entidad legal de destino ya tiene un establecimiento %s: cambia el código del establecimiento de esta sucursal en Configuración → Facturación antes de moverla.', v_code));
    end if;
    if v_reason = '' or not public.recent_strong_auth() then
      return public.reauth_required();
    end if;
    if char_length(v_reason) not between 3 and 300 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Escribe el motivo del cambio (de 3 a 300 caracteres).');
    end if;
  end if;
  -- org_unit_id solo cambia si la clave viene en p (la ficha con Sucursales
  -- apagado no la manda); null explícito = sin nivel. Mover es de move_branch.
  begin
    update public.branches
       set name = v_name, address = v_address, city = v_city, status = v_status,
           org_unit_id = case when p ? 'org_unit_id' then v_unit else org_unit_id end,
           legal_entity_id = coalesce(v_entity, legal_entity_id),
           table_count = coalesce(v_tables, table_count),
           web_orders = case when p ? 'web_orders' then (p->>'web_orders')::boolean else web_orders end
     where id = v_id;
  exception when unique_violation then
    -- D116: otra persona guardó a la vez el mismo nombre o el mismo código.
    return jsonb_build_object('ok', false, 'error', 'duplicate',
      'message', 'Otra sucursal o establecimiento ya usa ese nombre o ese código: vuelve a cargar y revisa.');
  end;
  perform public.log_audit(
    case when v_status is distinct from v_old.status then 'branch.status_changed' else 'branch.saved' end,
    'branch', v_id::text,
    (case when v_status is distinct from v_old.status
      then jsonb_build_object('name', v_name, 'from', v_old.status, 'to', v_status)
      else jsonb_build_object('name', v_name) end)
    || jsonb_strip_nulls(jsonb_build_object('table_count', v_tables, 'web_orders', p->'web_orders'))
    || case when v_moved
            then jsonb_build_object('legal_entity_from', v_old.legal_entity_id,
                                    'legal_entity_to', v_entity, 'reason', v_reason)
            else '{}'::jsonb end);
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.save_branch(jsonb) from public, anon;
grant execute on function public.save_branch(jsonb) to authenticated;
comment on function public.save_branch(jsonb) is
  'G02/G02b: crea o edita una sucursal del negocio (solo el admin; una nueva pide module_sucursales y nace con sus cajas). La principal no se cierra. Desde 6.1, table_count (1 a 200) y web_orders cambian solo si vienen, y la principal siempre recibe los pedidos de la web. Desde D116 (4-nov), con Facturación encendida una sucursal no nace abierta ni se abre, recibe la web o cambia de entidad sin lo que su factura necesita (branch_invoicing_gap); no deja de atender con reservas abiertas, pedidos sin terminar o sin cobrar o turnos de caja abiertos (invalid_state con las tres cifras); y moverla a una entidad cuyo establecimiento ya usa su código responde duplicate. Desde D117 no pasa a «cerrada» con stock (invalid_state con cuántos insumos lo tienen: trasladarlo o registrarlo como merma). Registra cada cambio en la bitácora y responde {ok, id} o {ok:false, error, message}.';
