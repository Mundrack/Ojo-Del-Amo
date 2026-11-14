-- =====================================================================
-- P5 · 3.5 (d)(e) Corregir un plato y dar una cortesía
-- =====================================================================
-- Diseño en docs/39 §3 (P5) y respuestas del dueño en §5 y §6:
-- - «Corregir plato» rehace el MISMO plato y registra cuál salió mal y por
--   qué (§5.6). Lo que la cocina vuelve a usar es merma del pedido, que
--   desde R5 va a «Cortesías y pérdidas de servicio». La factura y el total
--   no cambian.
-- - «Cortesía»: «es como cortesía y punto: ya es un gasto que se acepta si
--   se da» (§5.4). Línea a 0 que no se factura; sus insumos salen como
--   «cortesia», a la misma cuenta. Si es «autoconsumo» con IVA lo confirma
--   el contador (investigación de devoluciones, pregunta para él).
-- - Todos, también el dueño, con motivo de la lista y su contraseña de
--   ahora (R35), y con orders.adjust.
-- - F-45: las líneas de un pedido ya no se cambian ni se borran por la API.
-- Idempotente: se puede correr dos veces.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) La línea de cortesía, y las líneas que ya no se tocan por la API
-- ---------------------------------------------------------------------
alter table public.order_items add column if not exists line_kind text not null default 'normal';
alter table public.order_items drop constraint if exists order_items_line_kind_check;
alter table public.order_items add constraint order_items_line_kind_check
  check (line_kind in ('normal', 'cortesia'));
comment on column public.order_items.line_kind is
  'P5: «cortesia» es una línea regalada (precio 0) que dio add_courtesy_item; no se factura (order_tax_lines) ni cuenta como venta en Finanzas.';

-- F-45 (docs/41): las policies de 2026-10-07 dejaban al dueño cambiar o
-- borrar las líneas de un pedido por la API (el precio de un plato ya
-- facturado, por ejemplo). Desde P5 solo las cambian las RPC (R6 y R7).
drop policy if exists order_items_update_admin on public.order_items;
drop policy if exists order_items_delete_admin on public.order_items;
revoke update, delete, truncate on public.order_items from anon, authenticated;

-- ---------------------------------------------------------------------
-- 2) Los ajustes de un pedido: rehacer un plato y dar una cortesía
-- ---------------------------------------------------------------------
create table if not exists public.order_adjustments (
  id            uuid primary key default gen_random_uuid(),
  tenant_id     uuid not null default public.current_tenant_id()
                references public.tenants(id) on delete cascade,
  order_id      uuid not null references public.orders(id) on delete cascade,
  -- P6 quita líneas: el ajuste se queda con su foto (item_snapshot).
  order_item_id uuid references public.order_items(id) on delete set null,
  -- remake: rehacer un plato (P5); courtesy: una cortesía (P5); P6 suma removal.
  kind          text not null check (kind in ('remake', 'courtesy')),
  -- El plato como estaba (nombre, variante, cambios, precio). Sin la nota de
  -- la línea: la conservación la borra y aquí quedaría una copia.
  item_snapshot jsonb not null,
  quantity      int not null check (quantity between 1 and 99),
  -- Lo que costaron los insumos (merma o cortesía), al costo promedio.
  cost          numeric(12, 2) not null default 0 check (cost >= 0),
  reason_code   text not null,
  note          text check (note is null or char_length(note) <= 300),
  -- Quien autorizó con su contraseña (el que inició la sesión de la RPC).
  authorized_by uuid not null,
  -- pendiente: la cocina lo tiene que hacer; se cierra cuando el pedido sale
  -- o se entrega (o se cancela).
  status        text not null default 'pendiente'
                check (status in ('pendiente', 'entregado', 'cancelado')),
  created_at    timestamptz not null default now(),
  closed_at     timestamptz
);
create index if not exists order_adjustments_order_idx on public.order_adjustments (order_id);
create index if not exists order_adjustments_tenant_idx on public.order_adjustments (tenant_id, created_at desc);
alter table public.order_adjustments enable row level security;
revoke all on public.order_adjustments from anon;
revoke insert, update, delete, truncate on public.order_adjustments from authenticated;
drop policy if exists order_adjustments_select on public.order_adjustments;
-- Lo lee quien lee el pedido (la RLS de orders corre dentro del exists).
create policy order_adjustments_select on public.order_adjustments
  for select to authenticated
  using (exists (select 1 from public.orders o where o.id = order_id));
comment on table public.order_adjustments is
  'P5 (3.5 d y e): cada plato rehecho y cada cortesía de un pedido, con el motivo, quién lo autorizó y lo que costó. Lo escriben correct_order_item y add_courtesy_item; nadie lo cambia por la API.';

-- Al salir, entregarse o cancelarse el pedido, lo pendiente se cierra.
create or replace function public.orders_close_adjustments()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  update public.order_adjustments
     set status = case when new.status = 'cancelada' then 'cancelado' else 'entregado' end,
         closed_at = now()
   where order_id = new.id and status = 'pendiente';
  return null;
end $$;
revoke all on function public.orders_close_adjustments() from public, anon, authenticated;
drop trigger if exists trg_orders_close_adjustments on public.orders;
create trigger trg_orders_close_adjustments
  after update of status on public.orders
  for each row
  when (new.status is distinct from old.status
        and new.status in ('motorizado', 'retirada', 'entregado', 'cancelada'))
  execute function public.orders_close_adjustments();

-- ---------------------------------------------------------------------
-- 3) El stock de una línea y cómo se toma
-- ---------------------------------------------------------------------
-- Lo que usan `p_qty` unidades de una línea: la receta del plato y los
-- cambios de ingredientes congelados en order_item_modifiers (H28), la misma
-- regla de create_order (verificar-ajustes.sql lo compara).
create or replace function public.order_line_stock_needs(p_line uuid, p_qty int)
returns table (inventory_item_id uuid, needed numeric)
language sql stable security definer
set search_path = public
as $$
  select x.iid, round(sum(x.needed), 3)
    from (
      select rc.inventory_item_id as iid, rc.quantity_needed * p_qty as needed
        from public.order_items oi
        join public.recipes rc on rc.menu_item_id = oi.menu_item_id
       where oi.id = p_line
      union all
      select m.inventory_item_id, m.quantity_delta * p_qty
        from public.order_item_modifiers m
       where m.order_item_id = p_line and m.inventory_item_id is not null
    ) x
   group by x.iid
  having sum(x.needed) > 0;
$$;
revoke all on function public.order_line_stock_needs(uuid, int) from public, anon, authenticated;

-- Saca del inventario lo de `p_needs` ({insumo: cantidad}) como `p_kind`,
-- con los insumos bloqueados en orden de id (como create_order). Si algo no
-- alcanza, no saca nada y lo dice. Devuelve lo que costó.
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
    select quantity, name into v_qty, v_name from public.inventory_items where id = v_ids[i];
    if v_qty is not null and v_qty < v_needs[i] then
      return jsonb_build_object('ok', false, 'error', 'out_of_stock', 'ingredient', v_name,
        'available', v_qty, 'needed', v_needs[i],
        'message', format('No alcanza el stock de %s (hay %s, se necesitan %s).', v_name, v_qty, v_needs[i]));
    end if;
  end loop;
  for i in 1 .. array_length(v_ids, 1) loop
    v_r := public.inventory_apply(v_ids[i], p_kind, -v_needs[i], null, p_order, null, p_reason, now());
    if coalesce(v_r->>'ok', 'false') <> 'true' then
      continue when v_r->>'error' = 'not_found';
      raise exception '%', v_r->>'message' using errcode = 'P0001';
    end if;
    v_cost := v_cost + v_needs[i] * coalesce((v_r->>'unit_cost')::numeric, 0);
  end loop;
  return jsonb_build_object('ok', true, 'cost', round(v_cost, 2));
end $$;
revoke all on function public.order_take_stock(uuid, text, jsonb, text) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 4) Corregir un plato (rehacer)
-- ---------------------------------------------------------------------
create or replace function public.correct_order_item(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_note_max constant int := 300;
  v_order    public.orders%rowtype;
  v_line     public.order_items%rowtype;
  v_id       uuid;
  v_line_id  uuid;
  v_qty      int;
  v_code     text;
  v_note     text;
  v_label    text;
  v_take     jsonb;
  v_adj      uuid;
begin
  if auth.uid() is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Inicia sesión.');
  end if;
  if not exists (select 1 from public.profiles where id = auth.uid() and role in ('admin', 'personal')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el personal del local corrige pedidos.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos.');
  end if;
  v_id := public.try_uuid(p->>'order_id');
  v_line_id := public.try_uuid(p->>'item_id');
  v_qty := public.try_int(p->>'quantity');
  v_code := nullif(p->>'reason_code', '');
  v_note := nullif(btrim(coalesce(p->>'note', '')), '');
  if v_id is null or v_line_id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta el pedido o el plato.');
  end if;
  if not public.order_reason_ok('remake', v_code, v_note) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige el motivo de la lista; con «Otro motivo», escribe una nota de 3 a 300 caracteres.');
  end if;
  select * into v_order from public.orders where id = v_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  if not public.is_admin() and not public.has_permission('orders.adjust', v_order.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Corregir un plato lo autoriza el dueño o quien tiene «Anular, corregir y dar cortesías».');
  end if;
  select * into v_line from public.order_items where id = v_line_id and order_id = v_id;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese plato no está en el pedido.');
  end if;
  if v_qty is null or v_qty < 1 or v_qty > v_line.quantity then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('Elige cuántos rehacer: de 1 a %s.', v_line.quantity));
  end if;
  if v_order.status = 'cancelada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese pedido está cancelado.');
  end if;
  if v_order.status = 'nueva' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La cocina todavía no empezó: no hay nada que rehacer.');
  end if;
  if exists (select 1 from public.refund_requests r
              where r.order_id = v_id and r.status = 'pendiente' and r.kind in ('cancel', 'void')) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Este pedido tiene una devolución por decidir: primero que se autorice o se rechace.');
  end if;
  if not public.recent_password_auth() then
    return public.password_reauth_required();
  end if;

  -- La merma: lo que la cocina vuelve a usar para las unidades a rehacer. La
  -- factura y el total no cambian (es el mismo plato).
  v_label := format('Rehacer %s× %s', v_qty, v_line.name);
  v_take := public.order_take_stock(v_id, 'merma',
    (select coalesce(jsonb_object_agg(n.inventory_item_id, n.needed), '{}'::jsonb)
       from public.order_line_stock_needs(v_line_id, v_qty) n),
    v_label);
  if coalesce(v_take->>'ok', 'false') <> 'true' then
    return v_take;
  end if;
  insert into public.order_adjustments (tenant_id, order_id, order_item_id, kind, item_snapshot, quantity, cost,
                                        reason_code, note, authorized_by)
  values (coalesce((select b.tenant_id from public.branches b where b.id = v_order.branch_id),
                   public.current_tenant_id()), v_id, v_line_id, 'remake',
          jsonb_build_object('menu_item_id', v_line.menu_item_id, 'name', v_line.name,
                             'variant_label', v_line.variant_label, 'modifiers_label', v_line.modifiers_label,
                             'unit_price', v_line.unit_price, 'quantity', v_line.quantity,
                             'line_kind', v_line.line_kind),
          v_qty, (v_take->>'cost')::numeric, v_code, left(v_note, c_note_max), auth.uid())
  returning id into v_adj;
  insert into public.order_events (order_id, event, actor, note, reason_code)
  values (v_id, 'ajuste', auth.uid(), left(v_label || coalesce(': ' || v_note, ''), 300), v_code);

  -- Vuelve a la cocina. Si ya estaba ahí, el «toque» avisa a la tarjeta en
  -- vivo (Realtime solo mira orders).
  perform set_config('ojo.order_reason', v_code, true);
  perform set_config('ojo.order_reason_note', coalesce(left(v_note, c_note_max), ''), true);
  update public.orders set status = 'preparando' where id = v_id;
  perform set_config('ojo.order_reason', '', true);
  perform set_config('ojo.order_reason_note', '', true);
  perform public.log_audit('orders.item_remade', 'order', v_id::text,
    jsonb_build_object('item_id', v_line_id, 'name', v_line.name, 'quantity', v_qty, 'reason_code', v_code,
                       'reason', v_note, 'from_status', v_order.status, 'cost', (v_take->>'cost')::numeric));
  return jsonb_build_object('ok', true, 'order_id', v_id, 'adjustment_id', v_adj,
    'cost', (v_take->>'cost')::numeric);
end $$;
revoke all on function public.correct_order_item(jsonb) from public, anon;
grant execute on function public.correct_order_item(jsonb) to authenticated;
comment on function public.correct_order_item(jsonb) is
  'P5 (3.5 d): rehace unidades de un plato que salió mal, desde la preparación hasta la entrega, con un motivo de la lista, orders.adjust y la contraseña de quien autoriza. Lo que la cocina vuelve a usar va a merma (Cortesías y pérdidas de servicio, R5); el pedido vuelve a «preparando»; la factura y el total no cambian.';

-- ---------------------------------------------------------------------
-- 5) Dar una cortesía
-- ---------------------------------------------------------------------
create or replace function public.add_courtesy_item(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_note_max constant int := 300;
  c_qty_max  constant int := 20;
  v_order    public.orders%rowtype;
  v_menu     public.menu_items%rowtype;
  v_id       uuid;
  v_menu_id  uuid;
  v_qty      int;
  v_variant  text;
  v_vlabel   text;
  v_code     text;
  v_note     text;
  v_label    text;
  v_take     jsonb;
  v_line_id  uuid;
  v_adj      uuid;
begin
  if auth.uid() is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Inicia sesión.');
  end if;
  if not exists (select 1 from public.profiles where id = auth.uid() and role in ('admin', 'personal')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el personal del local da cortesías.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos.');
  end if;
  v_id := public.try_uuid(p->>'order_id');
  v_menu_id := public.try_uuid(p->>'menu_item_id');
  v_qty := public.try_int(p->>'quantity');
  v_variant := nullif(btrim(coalesce(p->>'variant', '')), '');
  v_code := nullif(p->>'reason_code', '');
  v_note := nullif(btrim(coalesce(p->>'note', '')), '');
  if v_id is null or v_menu_id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta el pedido o el plato.');
  end if;
  if v_qty is null or v_qty < 1 or v_qty > c_qty_max then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('Elige la cantidad: de 1 a %s.', c_qty_max));
  end if;
  if not public.order_reason_ok('courtesy', v_code, v_note) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige el motivo de la lista; con «Otro motivo», escribe una nota de 3 a 300 caracteres.');
  end if;
  select * into v_order from public.orders where id = v_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  if not public.is_admin() and not public.has_permission('orders.adjust', v_order.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Una cortesía la autoriza el dueño o quien tiene «Anular, corregir y dar cortesías».');
  end if;
  -- Sale con la cocina: desde la preparación. En el local, también después
  -- de servir (el postre de la casa); el pedido vuelve a la cocina. Antes de
  -- la preparación no, para que una cancelación no tenga que devolverla.
  if v_order.status = 'cancelada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese pedido está cancelado.');
  end if;
  if v_order.status = 'nueva' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Pasa primero el pedido a preparación: la cortesía sale con la cocina.');
  end if;
  if v_order.status in ('motorizado', 'retirada')
     or (v_order.status = 'entregado' and v_order.order_type not in ('restaurante', 'reserva')) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ese pedido ya salió del local: la cortesía va en el próximo.');
  end if;
  if exists (select 1 from public.refund_requests r
              where r.order_id = v_id and r.status = 'pendiente' and r.kind in ('cancel', 'void')) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Este pedido tiene una devolución por decidir: primero que se autorice o se rechace.');
  end if;
  select * into v_menu from public.menu_items where id = v_menu_id and is_active;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese plato no está en la carta.');
  end if;
  if v_variant is not null then
    select e->>'label' into v_vlabel
      from jsonb_array_elements(coalesce(v_menu.variants, '[]'::jsonb)) e
     where e->>'key' = v_variant or e->>'label' = v_variant
     limit 1;
    if v_vlabel is null then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Esa variante no es de ese plato.');
    end if;
  end if;
  if not public.recent_password_auth() then
    return public.password_reauth_required();
  end if;

  -- Lo que usa la cocina, como «cortesia» (Cortesías y pérdidas de servicio,
  -- R5). No entra en stock_consumed: si después se anula, la cortesía ya se
  -- hizo y sigue siendo pérdida.
  v_label := format('Cortesía %s× %s', v_qty, v_menu.name);
  v_take := public.order_take_stock(v_id, 'cortesia',
    (select coalesce(jsonb_object_agg(rc.inventory_item_id, round(rc.quantity_needed * v_qty, 3)), '{}'::jsonb)
       from public.recipes rc where rc.menu_item_id = v_menu.id and rc.quantity_needed > 0),
    v_label);
  if coalesce(v_take->>'ok', 'false') <> 'true' then
    return v_take;
  end if;
  insert into public.order_items (order_id, menu_item_id, name, variant_label, quantity, unit_price, subtotal, line_kind)
  values (v_id, v_menu.id, left(v_menu.name, 140), left(v_vlabel, 40), v_qty, 0, 0, 'cortesia')
  returning id into v_line_id;
  insert into public.order_adjustments (tenant_id, order_id, order_item_id, kind, item_snapshot, quantity, cost,
                                        reason_code, note, authorized_by)
  values (coalesce((select b.tenant_id from public.branches b where b.id = v_order.branch_id),
                   public.current_tenant_id()), v_id, v_line_id, 'courtesy',
          jsonb_build_object('menu_item_id', v_menu.id, 'name', v_menu.name, 'variant_label', v_vlabel,
                             'menu_price', v_menu.price),
          v_qty, (v_take->>'cost')::numeric, v_code, left(v_note, c_note_max), auth.uid())
  returning id into v_adj;
  insert into public.order_events (order_id, event, actor, note, reason_code)
  values (v_id, 'ajuste', auth.uid(), left(v_label || coalesce(': ' || v_note, ''), 300), v_code);

  perform set_config('ojo.order_reason', v_code, true);
  perform set_config('ojo.order_reason_note', coalesce(left(v_note, c_note_max), ''), true);
  update public.orders set status = 'preparando' where id = v_id;
  perform set_config('ojo.order_reason', '', true);
  perform set_config('ojo.order_reason_note', '', true);
  perform public.log_audit('orders.courtesy_added', 'order', v_id::text,
    jsonb_build_object('item_id', v_line_id, 'menu_item_id', v_menu.id, 'name', v_menu.name, 'quantity', v_qty,
                       'reason_code', v_code, 'reason', v_note, 'from_status', v_order.status,
                       'cost', (v_take->>'cost')::numeric));
  return jsonb_build_object('ok', true, 'order_id', v_id, 'item_id', v_line_id, 'adjustment_id', v_adj,
    'cost', (v_take->>'cost')::numeric);
end $$;
revoke all on function public.add_courtesy_item(jsonb) from public, anon;
grant execute on function public.add_courtesy_item(jsonb) to authenticated;
comment on function public.add_courtesy_item(jsonb) is
  'P5 (3.5 e): agrega un plato regalado (línea «cortesia» a 0) desde la preparación (en el local, también ya servido), con un motivo de la lista, orders.adjust y la contraseña de quien autoriza. Sus insumos salen como «cortesia» (Cortesías y pérdidas de servicio, R5); no se factura ni cuenta como venta.';

-- ---------------------------------------------------------------------
-- 6) El movimiento de inventario «cortesia»
-- ---------------------------------------------------------------------
alter table public.inventory_movements drop constraint if exists inventory_movements_kind_check;
alter table public.inventory_movements add constraint inventory_movements_kind_check
  check (kind in ('compra', 'venta', 'ajuste', 'merma', 'devolucion', 'apertura', 'cortesia'));

-- inventory_apply v2 y inventory_movements_list v2: aceptan «cortesia».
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

-- ---------------------------------------------------------------------
-- 7) Contabilidad: la cortesía va a pérdidas de servicio (R5)
-- ---------------------------------------------------------------------
-- acct_inventory_day_target v3: la cortesía, con la merma de un pedido.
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
  v_loss   numeric;
  v_lines  jsonb := '[]'::jsonb;
begin
  if v_day is null or v_method <> 'perpetual' then
    return null;
  end if;
  v_tf := v_day::timestamp at time zone 'America/Guayaquil';
  v_tt := (v_day + 1)::timestamp at time zone 'America/Guayaquil';
  -- Lo que salió (ventas y mermas) menos lo que volvió (devoluciones y
  -- ajustes hacia arriba), al costo de cada movimiento.
  -- R5 (P4c): la merma de un pedido (anulado o, desde P5, rehecho) y las
  -- cortesías (P5) son pérdida de servicio y van a «Cortesías y pérdidas de
  -- servicio»; lo demás, al costo de ventas.
  select coalesce(round(-sum(m.total_cost) filter (where not ((m.kind = 'merma' and m.order_id is not null)
                                                               or m.kind = 'cortesia')), 2), 0),
         coalesce(round(-sum(m.total_cost) filter (where (m.kind = 'merma' and m.order_id is not null)
                                                          or m.kind = 'cortesia'), 2), 0)
    into v_cogs, v_loss
    from public.inventory_movements m
   where m.tenant_id = public.current_tenant_id()
     and m.kind in ('venta', 'merma', 'ajuste', 'devolucion', 'cortesia')
     and m.at >= v_tf and m.at < v_tt;
  if v_cogs <> 0 then
    v_lines := v_lines || jsonb_build_array(
      jsonb_build_object('key', 'cost_of_sales_food', 'branch_id', v_branch, 'amt', v_cogs));
  end if;
  if v_loss <> 0 then
    v_lines := v_lines || jsonb_build_array(
      jsonb_build_object('key', 'service_losses', 'branch_id', v_branch, 'amt', v_loss));
  end if;
  if v_cogs + v_loss <> 0 then
    v_lines := v_lines || jsonb_build_array(
      jsonb_build_object('key', 'food_inventory', 'branch_id', v_branch, 'amt', -(v_cogs + v_loss)));
  end if;
  return jsonb_build_object('entity', v_entity, 'branch', v_branch, 'family', 'inventory',
    'group', 'inventory:' || v_branch, 'memo', 'Costo de ventas del {date}',
    'date', v_day, 'change_date', null, 'lines', v_lines,
    'state', jsonb_build_object('cogs', v_cogs, 'loss', v_loss, 'method', v_method));
end $$;
revoke all on function public.acct_inventory_day_target(text) from public, anon, authenticated;

-- acct_generate_core v2: un día con solo cortesías también genera su asiento.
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
       where m.tenant_id = v_tenant and m.kind in ('venta', 'merma', 'ajuste', 'devolucion', 'cortesia')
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

-- acct_order_target v3: una reserva rehecha después de entregarse sigue
-- siendo venta (no vuelve a anticipo).
create or replace function public.acct_order_target(p_order uuid)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_tolerance constant numeric := 0.05;
  v_o      public.orders%rowtype;
  v_inv    public.electronic_invoices%rowtype;
  v_branch uuid;
  v_bname  text;
  v_entity uuid;
  v_date   date;
  v_code   text;
  v_money  text;
  v_reg    uuid;
  v_lines  jsonb := '[]'::jsonb;
  v_warn   jsonb := '[]'::jsonb;
  v_l      record;
  v_ref    record;
  v_sum    numeric := 0;
  v_tax    numeric := 0;
  v_diff   numeric;
begin
  select * into v_o from public.orders where id = p_order;
  if not found then
    return null;
  end if;
  v_branch := coalesce(v_o.branch_id, public.default_branch_id());
  select b.legal_entity_id, b.name into v_entity, v_bname from public.branches b where b.id = v_branch;
  v_date := (coalesce(v_o.paid_at, v_o.created_at) at time zone 'America/Guayaquil')::date;
  v_code := upper(left(v_o.id::text, 8));
  if v_o.payment_status = 'pagada' then
    v_money := case when v_o.cash_session_id is not null or v_o.payment_method = 'efectivo' then 'cash_on_hand'
                    when v_o.payment_method = 'transferencia' then 'bank'
                    when v_o.payment_method = 'tarjeta' then 'card_receivables'
                    else 'unidentified_receipts' end;
    v_reg := case when v_money = 'cash_on_hand'
                  then (select s.cash_register_id from public.cash_sessions s where s.id = v_o.cash_session_id) end;
    if v_o.cash_session_id is not null and v_o.payment_method <> 'efectivo' then
      v_warn := v_warn || to_jsonb(format(
        'El pedido %s se cobró en efectivo en un turno y después cambió a %s: la caja lo sigue esperando; si el dinero llegó por otro medio, reclasifica la diferencia del cierre.',
        v_code, v_o.payment_method));
    elsif v_money = 'unidentified_receipts' then
      v_warn := v_warn || to_jsonb(format('El pedido %s está cobrado sin forma de pago: queda en «cobros por identificar».', v_code));
    end if;
    v_lines := v_lines || jsonb_build_object('key', v_money, 'branch_id', v_branch, 'register_id', v_reg, 'amt', v_o.total);
    if v_o.status = 'cancelada' then
      v_lines := v_lines || jsonb_build_object('key', 'customer_refunds_payable', 'branch_id', v_branch, 'amt', -v_o.total);
    elsif v_o.order_type = 'reserva' and not public.order_was_delivered(v_o) then
      -- R4 (21-oct): el anticipo de una reserva que todavía no se consume es un
      -- pasivo; no hay venta ni IVA hasta que se entrega y se factura. Al
      -- entregarla, el motor deja la diferencia el día del cambio: el anticipo
      -- pasa a ventas e IVA, con la fecha de la factura. P5: «entregada» es
      -- que alguna vez se entregó; un plato rehecho (vuelve a preparación) no
      -- la regresa a anticipo.
      v_lines := v_lines || jsonb_build_object('key', 'customer_advances', 'branch_id', v_branch, 'amt', -v_o.total);
    else
      -- Con una factura autorizada en producción, sus cifras (los libros = lo declarado).
      select * into v_inv from public.electronic_invoices i
       where i.order_id = p_order and i.doc_type = '01' and i.environment = 2 and i.status = 'autorizada'
       order by i.created_at desc limit 1;
      if v_inv.id is not null then
        for v_l in select l.main_code, l.rate_code, l.tax_base, l.tax_value
                     from public.electronic_invoice_lines l where l.invoice_id = v_inv.id loop
          v_lines := v_lines || jsonb_build_object(
            'key', public.acct_revenue_role(case when v_l.main_code = 'ENVIO' then 'delivery' else 'item' end, v_l.rate_code),
            'branch_id', v_branch, 'amt', -v_l.tax_base);
          v_sum := v_sum + v_l.tax_base;
          v_tax := v_tax + v_l.tax_value;
        end loop;
        if v_inv.tip > 0 then
          v_warn := v_warn || to_jsonb(format(
            'La factura del pedido %s lleva %s de servicio que no está en el total del pedido: revísalo con el contador.',
            v_code, v_inv.tip));
        end if;
      else
        for v_l in select * from public.order_tax_lines(p_order, v_date) loop
          if v_l.rate is null then
            raise exception 'No hay una tarifa de IVA vigente el % para el pedido %.', to_char(v_date, 'DD/MM/YYYY'), v_code
              using errcode = 'P0001';
          end if;
          v_lines := v_lines || jsonb_build_object('key', public.acct_revenue_role(v_l.kind, v_l.rate_code),
                                                   'branch_id', v_branch, 'amt', -v_l.base);
          v_sum := v_sum + v_l.base;
          v_tax := v_tax + v_l.tax;
        end loop;
      end if;
      if v_tax <> 0 then
        v_lines := v_lines || jsonb_build_object('key', 'vat_payable', 'branch_id', v_branch, 'amt', -v_tax);
      end if;
      -- El centavo: lo cobrado menos la suma de las líneas (docs/22 §3.9).
      v_diff := v_o.total - v_sum - v_tax;
      if v_diff <> 0 then
        v_lines := v_lines || jsonb_build_object('key', 'rounding_differences', 'branch_id', v_branch, 'amt', -v_diff);
        if abs(v_diff) > c_tolerance then
          v_warn := v_warn || to_jsonb(format('El pedido %s no cuadra con sus platos por %s: revísalo.', v_code, v_diff));
        end if;
      end if;
    end if;
  elsif v_o.payment_status = 'reembolsada' and v_o.payment_method = 'efectivo' then
    select e.cash_session_id, e.at into v_ref from public.order_events e
     where e.order_id = p_order and e.event = 'pago' and e.to_payment = 'reembolsada'
     order by e.at desc limit 1;
    if v_ref.cash_session_id is not null
       and exists (select 1 from public.cash_sessions s
                    where s.id = v_ref.cash_session_id and s.status = 'closed' and s.closed_at <= v_ref.at) then
      v_reg := (select s.cash_register_id from public.cash_sessions s where s.id = v_ref.cash_session_id);
      v_lines := jsonb_build_array(
        jsonb_build_object('key', 'cash_on_hand', 'branch_id', v_branch, 'register_id', v_reg, 'amt', v_o.total),
        jsonb_build_object('key', 'customer_refunds_payable', 'branch_id', v_branch, 'amt', -v_o.total));
    end if;
  end if;
  return jsonb_build_object('entity', v_entity, 'branch', v_branch, 'family', 'sales', 'group', 'sales:' || v_branch,
    'memo', 'Ventas cobradas y cambios del {date} · ' || coalesce(v_bname, ''), 'date', v_date,
    'change_date', (select (max(e.at) at time zone 'America/Guayaquil')::date from public.order_events e
                     where e.order_id = p_order),
    'lines', v_lines,
    'state', jsonb_build_object('code', v_code, 'total', v_o.total, 'method', v_o.payment_method,
                                'payment_status', v_o.payment_status, 'status', v_o.status,
                                'paid_at', v_o.paid_at, 'warnings', v_warn));
end $$;
revoke all on function public.acct_order_target(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 8) La cortesía no se factura ni cuenta como venta
-- ---------------------------------------------------------------------
-- order_tax_lines v3 (la factura y el asiento de la venta).
create or replace function public.order_tax_lines(p_order uuid, p_on date)
returns table (line_no int, kind text, main_code text, description text, quantity numeric, unit_price numeric,
               rate_code text, rate numeric, base numeric, tax numeric)
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_order   public.orders%rowtype;
  v_entity  public.legal_entities%rowtype;
  v_cfg     public.sri_issuer_settings%rowtype;
  v_item    record;
  v_tax     record;
  v_tourism boolean;
  v_n       int := 0;
begin
  select * into v_order from public.orders where id = p_order;
  if not found then
    return;
  end if;
  select le.* into v_entity from public.branches b join public.legal_entities le on le.id = b.legal_entity_id
   where b.id = coalesce(v_order.branch_id, public.default_branch_id());
  select * into v_cfg from public.sri_issuer_settings where legal_entity_id = v_entity.id;
  v_tourism := coalesce(v_cfg.tourism_registry and (v_cfg.luaf_until is null or v_cfg.luaf_until >= p_on), false);
  for v_item in
    select oi.quantity::numeric as qty, oi.subtotal, oi.name, oi.variant_label, oi.modifiers_label,
           coalesce(mi.sri_code, left(replace(mi.id::text, '-', ''), 25), 'ITEM') as code,
           coalesce(mi.tax_category, 'general') as category
      from public.order_items oi left join public.menu_items mi on mi.id = oi.menu_item_id
     where oi.order_id = p_order
       -- P5: la cortesía no se factura (va a 0 y no es una venta).
       and oi.line_kind = 'normal'
     order by oi.created_at, oi.id
  loop
    select * into v_tax from public.sri_tax_rate(v_item.category, p_on, v_entity.regime, v_tourism);
    v_n := v_n + 1;
    line_no := v_n;
    kind := 'item';
    main_code := v_item.code;
    -- H28: los cambios de ingredientes también van en la descripción de la línea.
    description := left(v_item.name || coalesce(' · ' || nullif(v_item.variant_label, ''), '')
                        || coalesce(' · ' || nullif(v_item.modifiers_label, ''), ''), 300);
    quantity := greatest(v_item.qty, 1);
    unit_price := round(v_item.subtotal / quantity / (1 + v_tax.rate / 100), 6);
    rate_code := v_tax.code;
    rate := v_tax.rate;
    base := round(quantity * unit_price, 2);
    tax := round(base * v_tax.rate / 100, 2);
    return next;
  end loop;
  -- El envío (DR22) es un servicio con IVA general.
  if coalesce(v_order.delivery_fee, 0) > 0 then
    select * into v_tax from public.sri_tax_rate('general', p_on, v_entity.regime, false);
    v_n := v_n + 1;
    line_no := v_n;
    kind := 'delivery';
    main_code := 'ENVIO';
    description := 'Servicio de entrega a domicilio';
    quantity := 1;
    unit_price := round(v_order.delivery_fee / (1 + v_tax.rate / 100), 6);
    rate_code := v_tax.code;
    rate := v_tax.rate;
    base := round(unit_price, 2);
    tax := round(base * v_tax.rate / 100, 2);
    return next;
  end if;
end $$;
revoke all on function public.order_tax_lines(uuid, date) from public, anon, authenticated;

-- finance_pnl v2: «Cortesías» aparte, dentro de los gastos de operación.
create or replace function public.finance_pnl(p_from date, p_to date)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.finance_guard();
  v_err   text := public.finance_months_error(p_from, p_to);
  v_months jsonb;
begin
  if v_guard is not null then return v_guard; end if;
  if v_err is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', v_err);
  end if;
  with months as (
    select g::date as m_start, (g + interval '1 month - 1 day')::date as m_end
      from generate_series(date_trunc('month', p_from::timestamp), date_trunc('month', p_to::timestamp), interval '1 month') g
  ),
  per as (
    select m.m_start, m.m_end,
      m.m_start::timestamp at time zone 'America/Guayaquil' as tf,
      (m.m_end + 1)::timestamp at time zone 'America/Guayaquil' as tt
    from months m
  ),
  calc as (
    select p.m_start, p.m_end,
      (select coalesce(jsonb_object_agg(x.t, x.s), '{}'::jsonb) from (
         select o.order_type::text as t, round(sum(o.total - coalesce(o.delivery_fee, 0)), 2) as s
           from public.orders o where o.status <> 'cancelada' and o.created_at >= p.tf and o.created_at < p.tt
          group by o.order_type) x) as by_channel,
      (select coalesce(round(sum(o.total), 2), 0) from public.orders o
         where o.status <> 'cancelada' and o.created_at >= p.tf and o.created_at < p.tt) as gross,
      (select count(*) from public.orders o
         where o.status <> 'cancelada' and o.created_at >= p.tf and o.created_at < p.tt) as orders,
      (select coalesce(round(sum(o.delivery_fee), 2), 0) from public.orders o
         where o.status <> 'cancelada' and o.created_at >= p.tf and o.created_at < p.tt) as delivery_income,
      (select coalesce(round(sum(v.tax), 2), 0) from public.finance_vat_between(p.m_start, p.m_end) v) as vat,
      (select coalesce(round(-sum(m.total_cost), 2), 0) from public.inventory_movements m
         where m.kind in ('venta', 'devolucion') and m.at >= p.tf and m.at < p.tt) as cogs,
      (select coalesce(round(-sum(m.total_cost), 2), 0) from public.inventory_movements m
         where m.kind = 'merma' and m.at >= p.tf and m.at < p.tt) as waste,
      (select coalesce(round(-sum(m.total_cost), 2), 0) from public.inventory_movements m
         where m.kind = 'ajuste' and m.at >= p.tf and m.at < p.tt) as adjustments,
      -- P5: las cortesías, aparte (al costo de sus insumos).
      (select coalesce(round(-sum(m.total_cost), 2), 0) from public.inventory_movements m
         where m.kind = 'cortesia' and m.at >= p.tf and m.at < p.tt) as courtesies,
      (select coalesce(jsonb_agg(jsonb_build_object('name', x.name, 'amount', x.amt) order by x.amt desc), '[]'::jsonb) from (
         select e.name, public.expense_amount_between(e.id, p.m_start, p.m_end) as amt
           from public.expenses e where e.scope = 'restaurante') x where x.amt > 0) as expenses,
      (select coalesce(round(sum(public.expense_amount_between(e.id, p.m_start, p.m_end)), 2), 0)
         from public.expenses e where e.scope = 'restaurante') as expenses_total,
      (select coalesce(round(sum(pu.total), 2), 0) from public.purchases pu
         where pu.scope = 'restaurante' and pu.stock_applied is not true
           and pu.purchased_at >= p.tf and pu.purchased_at < p.tt) as purchases_expensed,
      (select coalesce(round(sum(d.driver_cost), 2), 0) from public.order_delivery d
         where d.dispatched_at >= p.tf and d.dispatched_at < p.tt) as delivery_cost
    from per p
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'month', to_char(c.m_start, 'YYYY-MM'),
           'orders', c.orders,
           'by_channel', c.by_channel,
           'gross_sales', c.gross,
           'delivery_income', c.delivery_income,
           'vat', c.vat,
           'net_sales', round(c.gross - c.vat, 2),
           'cogs', c.cogs,
           'gross_margin', round(c.gross - c.vat - c.cogs, 2),
           'gross_margin_pct', case when c.gross - c.vat > 0 then round((c.gross - c.vat - c.cogs) / (c.gross - c.vat) * 100, 1) else null end,
           'expenses', c.expenses,
           'expenses_total', c.expenses_total,
           'purchases_expensed', c.purchases_expensed,
           'waste', c.waste,
           'adjustments', c.adjustments,
           'courtesies', c.courtesies,
           'delivery_cost', c.delivery_cost,
           'operating_total', round(c.expenses_total + c.purchases_expensed + c.waste + c.adjustments + c.courtesies + c.delivery_cost, 2),
           'operating_result', round(c.gross - c.vat - c.cogs - c.expenses_total - c.purchases_expensed - c.waste - c.adjustments - c.courtesies - c.delivery_cost, 2)
         ) order by c.m_start), '[]'::jsonb)
    into v_months
    from calc c;
  return jsonb_build_object('ok', true, 'from', p_from, 'to', p_to, 'months', v_months);
end $$;
revoke all on function public.finance_pnl(date, date) from public, anon;
grant execute on function public.finance_pnl(date, date) to authenticated;

-- finance_dish_margin v2: la cortesía no es una unidad vendida.
create or replace function public.finance_dish_margin(p_from date, p_to date)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_max_days constant int := 400;
  v_guard jsonb := public.finance_guard();
  v_tf timestamptz;
  v_tt timestamptz;
  v_rows jsonb;
begin
  if v_guard is not null then return v_guard; end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from + 1 > c_max_days then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El rango de fechas no es válido (máximo 400 días).');
  end if;
  v_tf := p_from::timestamp at time zone 'America/Guayaquil';
  v_tt := (p_to + 1)::timestamp at time zone 'America/Guayaquil';
  with sold as (
    select oi.menu_item_id, sum(oi.quantity)::int as units, round(sum(oi.subtotal), 2) as revenue
      from public.orders o join public.order_items oi on oi.order_id = o.id
     where o.status <> 'cancelada' and o.created_at >= v_tf and o.created_at < v_tt and oi.menu_item_id is not null
       and oi.line_kind = 'normal'
     group by oi.menu_item_id
  ),
  recipe as (
    select r.menu_item_id,
           round(sum(r.quantity_needed * i.avg_cost), 4) as cost,
           count(*) as lines,
           count(*) filter (where i.avg_cost = 0) as without_cost
      from public.recipes r join public.inventory_items i on i.id = r.inventory_item_id
     group by r.menu_item_id
  ),
  dish as (
    select mi.id, mi.name, mi.category, mi.is_active,
           case when jsonb_typeof(mi.variants) = 'array' and jsonb_array_length(mi.variants) > 0
                then (select round(avg((v->>'price')::numeric), 2) from jsonb_array_elements(mi.variants) v where v->>'price' ~ '^[0-9.]+$')
                else mi.price end as price,
           rc.cost, rc.lines, rc.without_cost,
           coalesce(s.units, 0) as units, coalesce(s.revenue, 0) as revenue
      from public.menu_items mi
      left join recipe rc on rc.menu_item_id = mi.id
      left join sold s on s.menu_item_id = mi.id
     where mi.is_active or s.units > 0
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', d.id, 'name', d.name, 'category', d.category, 'active', d.is_active,
           'price', d.price,
           'has_recipe', d.cost is not null,
           'cost_incomplete', coalesce(d.without_cost, 0) > 0,
           'recipe_cost', d.cost,
           'margin', case when d.cost is not null and d.price is not null then round(d.price - d.cost, 2) end,
           'margin_pct', case when d.cost is not null and coalesce(d.price, 0) > 0 then round((d.price - d.cost) / d.price * 100, 1) end,
           'units', d.units, 'revenue', d.revenue,
           'cogs', case when d.cost is not null then round(d.units * d.cost, 2) end,
           'contribution', case when d.cost is not null then round(d.revenue - d.units * d.cost, 2) end
         ) order by case when d.cost is not null then d.revenue - d.units * d.cost end desc nulls last, d.revenue desc), '[]'::jsonb)
    into v_rows
    from dish d;
  return jsonb_build_object('ok', true, 'from', p_from, 'to', p_to, 'data', v_rows,
    'units', (select coalesce(sum((r->>'units')::int), 0) from jsonb_array_elements(v_rows) r),
    'revenue', (select coalesce(round(sum((r->>'revenue')::numeric), 2), 0) from jsonb_array_elements(v_rows) r),
    'contribution', (select coalesce(round(sum((r->>'contribution')::numeric), 2), 0) from jsonb_array_elements(v_rows) r),
    'without_recipe', (select count(*) from jsonb_array_elements(v_rows) r where (r->>'has_recipe') = 'false' and (r->>'units')::int > 0));
end $$;
revoke all on function public.finance_dish_margin(date, date) from public, anon;
grant execute on function public.finance_dish_margin(date, date) to authenticated;

-- finance_budget_report v2: la cortesía no es un plato vendido; su costo, con
-- las pérdidas.
create or replace function public.finance_budget_report(p_month date)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_guard  jsonb := public.finance_guard();
  v_m      date := date_trunc('month', coalesce(p_month, (now() at time zone 'America/Guayaquil')::date))::date;
  v_pnl    jsonb;
  v_row    jsonb;
  v_actual jsonb;
  v_budget jsonb;
  v_fixed  numeric;
  v_margin numeric;
  v_units  int;
  v_rev    numeric;
begin
  if v_guard is not null then return v_guard; end if;
  v_pnl := public.finance_pnl(v_m, (v_m + interval '1 month - 1 day')::date);
  if v_pnl->>'ok' is distinct from 'true' then return v_pnl; end if;
  v_row := v_pnl->'months'->0;
  v_actual := jsonb_build_object(
    'sales', (v_row->>'net_sales')::numeric,
    'cogs', (v_row->>'cogs')::numeric,
    'expenses', (v_row->>'expenses_total')::numeric,
    'purchases', (v_row->>'purchases_expensed')::numeric,
    'delivery', (v_row->>'delivery_cost')::numeric,
    -- P5: las cortesías cuentan con las pérdidas en el presupuesto.
    'waste', (v_row->>'waste')::numeric + coalesce((v_row->>'courtesies')::numeric, 0));
  select coalesce(jsonb_object_agg(b.kind, b.amount), '{}'::jsonb) into v_budget
    from public.finance_budgets b where b.tenant_id = public.current_tenant_id() and b.month = v_m;
  -- Punto de equilibrio: costos fijos ÷ margen bruto %, en dólares y en platos.
  v_fixed := (v_row->>'expenses_total')::numeric + (v_row->>'purchases_expensed')::numeric + (v_row->>'delivery_cost')::numeric;
  v_margin := case when (v_row->>'net_sales')::numeric > 0
                   then ((v_row->>'net_sales')::numeric - (v_row->>'cogs')::numeric) / (v_row->>'net_sales')::numeric end;
  select coalesce(sum(oi.quantity), 0), coalesce(sum(oi.subtotal), 0) into v_units, v_rev
    from public.orders o join public.order_items oi on oi.order_id = o.id
   where o.status <> 'cancelada' and oi.line_kind = 'normal'
     and o.created_at >= (v_m::timestamp at time zone 'America/Guayaquil')
     and o.created_at <  ((v_m + interval '1 month')::timestamp at time zone 'America/Guayaquil');
  return jsonb_build_object('ok', true, 'month', to_char(v_m, 'YYYY-MM'),
    'actual', v_actual, 'budget', v_budget,
    'lines', (select coalesce(jsonb_agg(jsonb_build_object('kind', k.kind,
                'budget', (v_budget->>k.kind)::numeric, 'actual', (v_actual->>k.kind)::numeric,
                'diff', case when v_budget ? k.kind then round((v_actual->>k.kind)::numeric - (v_budget->>k.kind)::numeric, 2) end,
                'diff_pct', case when (v_budget->>k.kind)::numeric > 0
                                 then round(((v_actual->>k.kind)::numeric - (v_budget->>k.kind)::numeric) / (v_budget->>k.kind)::numeric * 100, 1) end)
                order by k.ord), '[]'::jsonb)
              from (values ('sales', 1), ('cogs', 2), ('expenses', 3), ('purchases', 4), ('delivery', 5), ('waste', 6)) k(kind, ord)),
    'break_even', jsonb_build_object(
      'fixed_costs', round(v_fixed, 2),
      'gross_margin_pct', case when v_margin is not null then round(v_margin * 100, 1) end,
      'sales_needed', case when v_margin > 0 then round(v_fixed / v_margin, 2) end,
      'avg_unit_price', case when v_units > 0 then round(v_rev / v_units, 2) end,
      'dishes_needed', case when v_margin > 0 and v_units > 0 then ceil(v_fixed / v_margin / (v_rev / v_units)) end,
      'net_sales', (v_row->>'net_sales')::numeric,
      'reached', case when v_margin > 0 then (v_row->>'net_sales')::numeric >= v_fixed / v_margin end));
end $$;
revoke all on function public.finance_budget_report(date) from public, anon;
grant execute on function public.finance_budget_report(date) to authenticated;
