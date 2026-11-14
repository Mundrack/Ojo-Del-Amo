import { describe, expect, it } from "vitest";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * El stock por sucursal (D117, migraciones 20261104120000 y 20261104125000).
 * Lo que hacen lo prueba `scripts/sql/verificar-stock-por-sucursal.sql` (sin
 * las migraciones fallan sus bloques) y el ensayo con y sin ellas con una
 * sola sucursal; esto cuida que cada función copiada sea la vigente anterior
 * con sus cambios, y nada más (D83: si partiera de otra versión, desharía en
 * silencio lo que vino después), y que las nuevas nazcan con sus permisos.
 */
const A = "20261104120000_stock_por_sucursal_saldos_y_consumos.sql";
const B = "20261104125000_stock_por_sucursal_lecturas_y_libros.sql";

/** El cuerpo de una función en una migración (la última que define ese nombre), hasta el cierre de su cuerpo. */
function bodyIn(file: string, name: string): string {
  const sql = migrationText(file);
  const start = sql.lastIndexOf(`create or replace function public.${name}(`);
  if (start < 0) throw new Error(`${file} no define ${name}`);
  // Hasta el cierre de su cuerpo ($tag$;): en algunas migraciones viejas otra
  // función va antes del primer revoke.
  const tag = /\nas (\$[a-z]*\$)\n/.exec(sql.slice(start));
  if (!tag) throw new Error(`${name}: sin cuerpo en ${file}`);
  const close = sql.indexOf(`${tag[1]};`, start + tag.index + tag[0].length);
  return sql.slice(start, close + tag[1].length + 1);
}

/** El código sin las líneas que son solo comentario y con los espacios juntos. */
function code(sql: string): string {
  return sql
    .split("\n")
    .filter((line) => !/^\s*--/.test(line))
    .join("\n")
    .replace(/\s+/g, " ")
    .trim();
}

/** Los códigos de error que devuelve un cuerpo. */
function codes(sql: string): string[] {
  return [...new Set([...sql.matchAll(/'error', '([a-z_]+)'/g)].map((m) => m[1]))].sort();
}

/**
 * Cada función copiada: dónde está, la versión de antes y sus cambios (cada
 * «antes», una sola vez). Con `next`, otra migración posterior la redefine
 * sobre esta versión (D83 y D121): la prueba fija su lugar en la cadena y la
 * vigente la cuida la prueba de esa otra.
 */
const COPIED: Record<
  string,
  { file: string; before: string; next?: string; changes: [string, string][] }
> = {
  create_order: {
    file: A,
    before: "20261029345000_web_terminos_vigentes_y_transferencia_con_cuenta.sql",
    // D123: la v31 (el horario de la sucursal, verificar-horario-de-pedidos.sql)
    // se arma sobre esta.
    next: "20261104170000_pedidos_solo_en_horario.sql",
    changes: [
      [
        `  if coalesce(p_order->>'branch_id', '') <> '' then
    select id into v_branch from public.branches
     where id = public.try_uuid(p_order->>'branch_id')`,
        `  -- D117 (parte 20): al agregar platos, la sucursal es la de la orden (su
  -- stock y su servicio), diga lo que diga p_order.
  if v_append_id is not null or coalesce(p_order->>'branch_id', '') <> '' then
    select id into v_branch from public.branches
     where id = case when v_append_id is not null then v_append.branch_id
                     else public.try_uuid(p_order->>'branch_id') end`,
      ],
      [
        `      select quantity, name into v_qty, v_ing from public.inventory_items where id = v_ids[i];`,
        `      -- D117: el stock de la sucursal del pedido (la receta es la misma en todas).
      select public.inventory_branch_quantity(id, v_branch), name into v_qty, v_ing
        from public.inventory_items where id = v_ids[i];`,
      ],
      [
        `v_move := public.inventory_apply(v_ids[i], 'venta', -v_needs[i], null, v_order_id, null, null, now());`,
        `v_move := public.inventory_apply(v_ids[i], 'venta', -v_needs[i], null, v_order_id, null, null, now(), v_branch);`,
      ],
    ],
  },
  order_status_guard: {
    file: A,
    before: "20261029130000_reserva_descuenta_en_cocina.sql",
    changes: [
      [
        `v_r := public.inventory_apply(k::uuid, 'devolucion', v, null, new.id, null, 'Pedido cancelado', now());`,
        `v_r := public.inventory_apply(k::uuid, 'devolucion', v, null, new.id, null, 'Pedido cancelado', now(),
                                        new.branch_id);`,
      ],
      [
        `      select quantity, name into v_qty, v_name from public.inventory_items where id = v_ids[i];
      if v_qty is not null and v_qty < v_needs[i] then`,
        `      -- D117: el stock de la sucursal del pedido.
      select public.inventory_branch_quantity(id, new.branch_id), name into v_qty, v_name
        from public.inventory_items where id = v_ids[i];
      if v_qty is not null and v_qty < v_needs[i] then`,
      ],
      [`'Pedido reactivado', now());`, `'Pedido reactivado', now(), new.branch_id);`],
      [
        `        select quantity, name into v_qty, v_name from public.inventory_items where id = v_ids[i];
        continue when v_qty is null;`,
        `        select public.inventory_branch_quantity(id, new.branch_id), name into v_qty, v_name
          from public.inventory_items where id = v_ids[i];
        continue when v_qty is null;`,
      ],
      [
        `'Reserva: el día de la reserva', now());`,
        `'Reserva: el día de la reserva', now(), new.branch_id);`,
      ],
    ],
  },
  reservation_defer_stock: {
    file: A,
    before: "20261024040000_reservas_restos.sql",
    changes: [
      [
        `'Reserva: se descuenta el día de la reserva', now());`,
        `'Reserva: se descuenta el día de la reserva', now(), v_o.branch_id);`,
      ],
    ],
  },
  restore_stock_on_delete: {
    file: A,
    before: "20261013180000_h34_movimientos_de_inventario.sql",
    changes: [[`'Pedido borrado', now());`, `'Pedido borrado', now(), old.branch_id);`]],
  },
  order_take_stock: {
    file: A,
    before: "20261016050000_corregir_y_cortesia.sql",
    changes: [
      [
        `  i       int;
begin`,
        `  i       int;
  -- D117: lo que sale de un pedido sale de su sucursal.
  v_branch uuid := coalesce((select o.branch_id from public.orders o where o.id = p_order), public.default_branch_id());
begin`,
      ],
      [
        `    select quantity, name into v_qty, v_name from public.inventory_items where id = v_ids[i];`,
        `    select public.inventory_branch_quantity(id, v_branch), name into v_qty, v_name
      from public.inventory_items where id = v_ids[i];`,
      ],
      [`p_reason, now());`, `p_reason, now(), v_branch);`],
    ],
  },
  order_void_waste: {
    file: A,
    before: "20261029230000_registrada_por_error.sql",
    changes: [
      [
        `'Pedido registrado por error', now());`,
        `'Pedido registrado por error', now(), p_order.branch_id);`,
      ],
      [
        `      v_r := public.inventory_apply(k::uuid, 'devolucion', v,
                                    (select i.avg_cost from public.inventory_items i where i.id = k::uuid),
                                    p_order.id, null, 'Pedido anulado', now());`,
        `      -- D117: vuelve al promedio de la sucursal del pedido, el mismo con que
      -- sale la merma; con el del negocio, el de la sucursal se movería.
      v_r := public.inventory_apply(k::uuid, 'devolucion', v,
                                    (select s.avg_cost from public.inventory_stock s
                                      where s.inventory_item_id = k::uuid and s.branch_id = p_order.branch_id),
                                    p_order.id, null, 'Pedido anulado', now(), p_order.branch_id);`,
      ],
      [
        `left('Merma: pedido anulado (' || p_code || ')', 200), now());`,
        `left('Merma: pedido anulado (' || p_code || ')', 200), now(),
                                      p_order.branch_id);`,
      ],
    ],
  },
  order_remove_item: {
    file: A,
    before: "20261029230000_registrada_por_error.sql",
    changes: [
      [
        `        v_r := public.inventory_apply(k::uuid, 'devolucion', v_take,
                                      (select i.avg_cost from public.inventory_items i where i.id = k::uuid),
                                      p_order.id, null, 'Plato quitado', now());`,
        `        -- D117: al promedio de la sucursal del pedido, el de la merma.
        v_r := public.inventory_apply(k::uuid, 'devolucion', v_take,
                                      (select s.avg_cost from public.inventory_stock s
                                        where s.inventory_item_id = k::uuid and s.branch_id = p_order.branch_id),
                                      p_order.id, null, 'Plato quitado', now(), p_order.branch_id);`,
      ],
      [
        `'Merma: plato quitado ya preparado', now());`,
        `'Merma: plato quitado ya preparado', now(), p_order.branch_id);`,
      ],
      [
        `else 'Plato quitado' end, now());`,
        `else 'Plato quitado' end, now(), p_order.branch_id);`,
      ],
    ],
  },
  register_purchase: {
    file: A,
    before: "20261030040000_gastos_inventario_reglas.sql",
    // D128: la versión siguiente (las compras por paquete,
    // compras-por-paquete.test.ts) se arma sobre esta.
    next: "20261105120000_compras_por_paquete.sql",
    changes: [
      [
        `  v_item_name text;
begin`,
        `  v_item_name text;
  -- D117: la sucursal de la compra (por omisión, la principal).
  v_branch uuid := coalesce(public.try_uuid(p->>'branch_id'), public.default_branch_id());
begin`,
      ],
      [
        `          or public.has_tenant_permission('expenses.manage')
          or public.has_tenant_permission('inventory.manage')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño o quien administra los gastos registra compras.');`,
        `          or public.has_permission('expenses.manage', v_branch)
          or public.has_permission('inventory.manage', v_branch)) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño o quien administra los gastos registra compras.');`,
      ],
      [
        `  if v_name is null or char_length(v_name) > 120 then`,
        `  -- D117: una sucursal del negocio que no esté cerrada; la del hogar, la principal.
  if v_scope = 'hogar' then
    v_branch := public.default_branch_id();
  end if;
  if (coalesce(p->>'branch_id', '') <> '' and public.try_uuid(p->>'branch_id') is null)
     or not exists (select 1 from public.branches b
                     where b.id = v_branch and b.tenant_id = public.current_tenant_id() and b.status <> 'closed') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Esa sucursal no existe o está cerrada.');
  end if;
  if v_name is null or char_length(v_name) > 120 then`,
      ],
      [
        `  insert into public.purchases (item_name, inventory_item_id, quantity, unit, unit_price, purchased_at, notes, scope, stock_applied)
  values (v_name, v_inv, v_qty, v_unit, v_price, v_at, nullif(trim(coalesce(p->>'notes', '')), ''),
          v_scope::public.expense_scope, v_apply)`,
        `  insert into public.purchases (item_name, inventory_item_id, quantity, unit, unit_price, purchased_at, notes, scope, stock_applied,
                                branch_id)
  values (v_name, v_inv, v_qty, v_unit, v_price, v_at, nullif(trim(coalesce(p->>'notes', '')), ''),
          v_scope::public.expense_scope, v_apply, v_branch)`,
      ],
      [
        `v_move := public.inventory_apply(v_inv, 'compra', v_qty, v_price, null, v_pid, null, v_at);`,
        `v_move := public.inventory_apply(v_inv, 'compra', v_qty, v_price, null, v_pid, null, v_at, v_branch);`,
      ],
      [
        `                       'stock_applied', v_apply));`,
        `                       'stock_applied', v_apply, 'branch_id', v_branch));`,
      ],
    ],
  },
  void_purchase: {
    file: A,
    before: "20261029200000_anular_compra_promedio.sql",
    // D128: la versión siguiente (las compras por paquete,
    // compras-por-paquete.test.ts) se arma sobre esta.
    next: "20261105120000_compras_por_paquete.sql",
    changes: [
      [
        `          or public.has_tenant_permission('expenses.manage')
          or public.has_tenant_permission('inventory.manage')) then`,
        `          or public.has_permission('expenses.manage')
          or public.has_permission('inventory.manage')) then`,
      ],
      [
        `  if v_p.voided_at is not null then`,
        `  -- D117: el permiso, en la sucursal de la compra.
  if not (public.is_admin()
          or public.has_permission('expenses.manage', v_p.branch_id)
          or public.has_permission('inventory.manage', v_p.branch_id)) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño o quien administra los gastos de esa sucursal anula sus compras.');
  end if;
  if v_p.voided_at is not null then`,
      ],
      [
        `    select quantity into v_stock from public.inventory_items where id = v_p.inventory_item_id for update;
    if found then`,
        `    perform 1 from public.inventory_items where id = v_p.inventory_item_id for update;
    if found then
      v_stock := public.inventory_branch_quantity(v_p.inventory_item_id, v_p.branch_id);`,
      ],
      [
        `v_p.id, 'Compra anulada: ' || left(v_p.item_name, 80), now());`,
        `v_p.id, 'Compra anulada: ' || left(v_p.item_name, 80), now(), v_p.branch_id);`,
      ],
    ],
  },
  delete_purchase: {
    file: A,
    before: "20261013180000_h34_movimientos_de_inventario.sql",
    // D128: la versión siguiente (las compras por paquete,
    // compras-por-paquete.test.ts) se arma sobre esta.
    next: "20261105120000_compras_por_paquete.sql",
    changes: [
      [
        `    select quantity into v_stock from public.inventory_items where id = v_p.inventory_item_id for update;
    if found then`,
        `    perform 1 from public.inventory_items where id = v_p.inventory_item_id for update;
    if found then
      v_stock := public.inventory_branch_quantity(v_p.inventory_item_id, v_p.branch_id);`,
      ],
      [
        `v_p.id, 'Compra borrada: ' || left(v_p.item_name, 80), now());`,
        `v_p.id, 'Compra borrada: ' || left(v_p.item_name, 80), now(), v_p.branch_id);`,
      ],
    ],
  },
  adjust_stock: {
    file: A,
    before: "20261030040000_gastos_inventario_reglas.sql",
    changes: [
      [
        `  v_r      jsonb;
begin`,
        `  v_r      jsonb;
  -- D117: la sucursal del ajuste (por omisión, la principal).
  v_branch uuid := coalesce(public.try_uuid(p->>'branch_id'), public.default_branch_id());
begin`,
      ],
      [
        `  if not (public.is_admin() or public.has_tenant_permission('inventory.manage')) then`,
        `  if not (public.is_admin() or public.has_permission('inventory.manage', v_branch)) then`,
      ],
      [
        `  select quantity, archived_at into v_cur, v_archived from public.inventory_items where id = v_id;`,
        `  if (coalesce(p->>'branch_id', '') <> '' and public.try_uuid(p->>'branch_id') is null)
     or not exists (select 1 from public.branches b
                     where b.id = v_branch and b.tenant_id = public.current_tenant_id() and b.status <> 'closed') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Esa sucursal no existe o está cerrada.');
  end if;
  perform 1 from public.inventory_items where id = v_id for update;
  select public.inventory_branch_quantity(id, v_branch), archived_at into v_cur, v_archived
    from public.inventory_items where id = v_id;`,
      ],
      [
        `           nullif(v_reason, ''), now());`,
        `           nullif(v_reason, ''), now(), v_branch);`,
      ],
    ],
  },
  save_branch: {
    file: A,
    before: "20261104110000_sucursales_bien_separadas.sql",
    changes: [
      [
        `  v_shifts  int;
begin`,
        `  v_shifts  int;
  -- D117: cuántos insumos tienen stock en ella.
  v_stocked int;
begin`,
      ],
      [
        `        'open_reservations', v_resv, 'open_orders', v_orders, 'open_shifts', v_shifts);
    end if;
  end if;`,
        `        'open_reservations', v_resv, 'open_orders', v_orders, 'open_shifts', v_shifts);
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
  end if;`,
      ],
    ],
  },
  menu_portions_compute: {
    file: B,
    before: "20261029340000_web_agotado_y_plazo_del_permiso.sql",
    changes: [
      [
        `create or replace function public.menu_portions_compute()`,
        `create or replace function public.menu_portions_compute(p_branch uuid)`,
      ],
      [
        `(select min(floor(greatest(coalesce(i.quantity, 0), 0) / n.needed))::bigint`,
        `(select min(floor(greatest(coalesce(case when p_branch is null then i.quantity else s.quantity end, 0), 0)
                               / n.needed))::bigint`,
      ],
      [
        `              left join public.inventory_items i on i.id = n.iid`,
        `              left join public.inventory_items i on i.id = n.iid
              -- D117: con sucursal, su stock; sin ella, el total del negocio.
              left join public.inventory_stock s on s.inventory_item_id = n.iid and s.branch_id = p_branch`,
      ],
    ],
  },
  inventory_production_possible: {
    file: B,
    before: "20261029220000_inventory_production_possible.sql",
    changes: [
      [
        `create or replace function public.inventory_production_possible(p_weeks integer default 8)`,
        `create or replace function public.inventory_production_possible(p_weeks integer, p_branch uuid)`,
      ],
      [
        `  if not (public.is_admin() or public.has_tenant_permission('inventory.view')
          or public.has_tenant_permission('inventory.manage')
          or public.has_tenant_permission('finance.view')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para ver la producción posible.');
  end if;`,
        `  -- D117: con sucursal, el permiso en esa sucursal; sin ella («todas»),
  -- en todo el negocio, como antes.
  if not (public.is_admin()
          or (p_branch is null and (public.has_tenant_permission('inventory.view')
                                    or public.has_tenant_permission('inventory.manage')
                                    or public.has_tenant_permission('finance.view')))
          or (p_branch is not null and p_branch = any (public.inventory_view_branches()))) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para ver la producción posible.');
  end if;
  if p_branch is not null and not exists (select 1 from public.branches b
                                           where b.id = p_branch and b.tenant_id = public.current_tenant_id()) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Esa sucursal no es del negocio.');
  end if;`,
      ],
      [
        `   where b.id = public.default_branch_id();`,
        `   where b.id = coalesce(p_branch, public.default_branch_id());`,
      ],
      [
        `           where o.status <> 'cancelada' and oi.line_kind = 'normal'`,
        `           where o.status <> 'cancelada' and oi.line_kind = 'normal'
             and (p_branch is null or o.branch_id = p_branch)`,
      ],
      [
        `                   case when i.archived_at is null then greatest(i.quantity, 0) else 0 end as qty`,
        `                   case when i.archived_at is null
                        then greatest(case when p_branch is null then i.quantity
                                           else public.inventory_branch_quantity(i.id, p_branch) end, 0)
                        else 0 end as qty`,
      ],
      [
        `           (select min(floor(case when i.archived_at is null then greatest(coalesce(i.quantity, 0), 0) else 0 end`,
        `           (select min(floor(case when i.archived_at is null
                                  then greatest(coalesce(case when p_branch is null then i.quantity
                                                              else public.inventory_branch_quantity(i.id, p_branch) end, 0), 0)
                                  else 0 end`,
      ],
      [
        `    select jsonb_build_object('id', i.id, 'name', i.name, 'unit', i.unit, 'quantity', i.quantity)`,
        `    select jsonb_build_object('id', i.id, 'name', i.name, 'unit', i.unit,
                              'quantity', case when p_branch is null then i.quantity
                                               else public.inventory_branch_quantity(i.id, p_branch) end)`,
      ],
    ],
  },
  inventory_movements_list: {
    file: B,
    before: "20261027120000_finanzas_e_inventario_por_permiso.sql",
    changes: [
      [
        `  v_rows   jsonb;
begin`,
        `  v_rows   jsonb;
  -- D117: las sucursales que la sesión ve y, si viene, la elegida.
  v_seen   uuid[] := public.inventory_view_branches();
  v_branch uuid := public.try_uuid(p->>'branch');
begin`,
      ],
      [
        `  if not (public.is_admin() or public.has_tenant_permission('inventory.view') or public.has_tenant_permission('inventory.manage')
          or public.has_tenant_permission('finance.view')) then`,
        `  if cardinality(v_seen) = 0 then`,
      ],
      [
        `  if v_kind is not null and v_kind not in ('compra', 'venta', 'ajuste', 'merma', 'devolucion', 'apertura', 'cortesia') then`,
        `  if coalesce(p->>'branch', '') <> '' and (v_branch is null or not v_branch = any (v_seen)) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No ves el inventario de esa sucursal.');
  end if;
  if v_kind is not null and v_kind not in ('compra', 'venta', 'ajuste', 'merma', 'devolucion', 'apertura', 'cortesia',
                                           'traslado') then`,
      ],
      [
        `           'purchase_id', m.purchase_id, 'order_id', m.order_id, 'reason', m.reason,`,
        `           'purchase_id', m.purchase_id, 'order_id', m.order_id, 'reason', m.reason,
           'branch_id', m.branch_id, 'branch', (select b.name from public.branches b where b.id = m.branch_id),
           'transfer_id', m.transfer_id,`,
      ],
      [
        `             and (v_item is null or m.inventory_item_id = v_item)`,
        `             and m.branch_id = any (v_seen) and (v_branch is null or m.branch_id = v_branch)
             and (v_item is null or m.inventory_item_id = v_item)`,
      ],
    ],
  },
  acct_purchase_target: {
    file: B,
    before: "20261016110000_anular_gastos_y_compras.sql",
    // D121: la v4 de D120 (compra-sin-stock-sql.test.ts) se arma sobre esta.
    next: "20261104150000_compra_sin_stock_al_costo.sql",
    changes: [
      [
        `  v_method := coalesce(`,
        `  -- D117: la compra se asienta en su sucursal y en la entidad de esa sucursal.
  v_branch := coalesce(v_p.branch_id, public.default_branch_id());
  v_entity := (select b.legal_entity_id from public.branches b where b.id = v_branch);
  v_method := coalesce(`,
      ],
    ],
  },
  acct_generate_core: {
    file: B,
    before: "20261029330000_limites_con_reauth_y_asientos_sin_sqlerrm.sql",
    changes: [
      [
        `      union select 'inventory_day', to_char(m.at at time zone 'America/Guayaquil', 'YYYY-MM-DD')
        from public.inventory_movements m
       where m.tenant_id = v_tenant and m.kind in ('venta', 'merma', 'ajuste', 'devolucion', 'cortesia')`,
        `      -- D117: uno por día y por entidad legal de la sucursal del movimiento
      -- (la de la principal conserva el id de siempre, la fecha); con los
      -- traslados.
      union select 'inventory_day', to_char(m.at at time zone 'America/Guayaquil', 'YYYY-MM-DD')
                   || case when mb.legal_entity_id is distinct from
                                (select pb.legal_entity_id from public.branches pb where pb.id = public.default_branch_id())
                           then ':' || mb.legal_entity_id::text else '' end
        from public.inventory_movements m
        join public.branches mb on mb.id = m.branch_id
       where m.tenant_id = v_tenant and m.kind in ('venta', 'merma', 'ajuste', 'devolucion', 'cortesia', 'traslado')`,
      ],
    ],
  },
};

describe("D117 · cada función copiada es la anterior con sus cambios", () => {
  for (const [name, { file, before, next, changes }] of Object.entries(COPIED)) {
    const place = next
      ? `va entre la de ${before.slice(0, 14)} y la de ${next.slice(0, 14)}`
      : `la vigente es la de ${file.slice(0, 14)} y la anterior, la de ${before.slice(0, 14)}`;
    it(`${name}: ${place}`, () => {
      const chain = migrationFiles.filter((f) =>
        migrationText(f).includes(`create or replace function public.${name}(`)
      );
      if (next) {
        const at = chain.indexOf(file);
        expect(chain.slice(at - 1, at + 2)).toEqual([before, file, next]);
        return;
      }
      expect(chain.slice(-2)).toEqual([before, file]);
      expect(code(latestFunctionBody(name))).toBe(code(bodyIn(file, name)));
    });
    it(`${name}: es la anterior con sus ${changes.length} cambio(s), y nada más`, () => {
      let expected = code(bodyIn(before, name));
      for (const [from, to] of changes) {
        expect(expected.split(code(from)).length - 1, from).toBe(1);
        expected = expected.replace(code(from), () => code(to));
      }
      expect(code(bodyIn(file, name))).toBe(expected);
    });
  }

  it("solo suman los códigos de error que ya existían en el sistema", () => {
    for (const [name, { file, before }] of Object.entries(COPIED)) {
      const added = codes(bodyIn(file, name)).filter(
        (c) => !codes(bodyIn(before, name)).includes(c)
      );
      for (const c of added)
        expect(["forbidden", "invalid_input"], `${name}: ${c}`).toContain(c);
    }
  });
});

describe("D117 · inventory_apply v4, la única puerta", () => {
  const v3 = code(bodyIn("20261029200000_anular_compra_promedio.sql", "inventory_apply"));
  const v4 = code(latestFunctionBody("inventory_apply"));
  it("es la de la migración A, con una sola firma (la de 8 argumentos se borra)", () => {
    expect(code(bodyIn(A, "inventory_apply"))).toBe(v4);
    expect(migrationText(A)).toContain(
      "drop function if exists public.inventory_apply(uuid, text, numeric, numeric, uuid, uuid, text, timestamptz);"
    );
    expect(v4).toContain(
      "p_at timestamptz default now(), p_branch uuid default null, p_transfer uuid default null)"
    );
  });
  it("bloquea el insumo antes que su fila de la sucursal (el orden de F-16a)", () => {
    const item = v4.indexOf(
      "select * into v_it from public.inventory_items where id = p_item for update;"
    );
    const stock = v4.indexOf(
      "where inventory_item_id = p_item and branch_id = v_branch for update;"
    );
    expect(item).toBeGreaterThan(0);
    expect(stock).toBeGreaterThan(item);
  });
  it("aplica las fórmulas de la v3 sobre el saldo y el promedio de la sucursal", () => {
    for (const formula of [
      "round((coalesce(v_it.quantity, 0) * v_it.avg_cost + v_qty * v_cost) / v_bal, 4)",
      "greatest(round((coalesce(v_it.quantity, 0) * v_it.avg_cost + v_qty * v_cost) / v_bal, 4), 0)",
    ])
      expect(v3).toContain(formula);
    expect(v4).toContain(
      "round((v_st.quantity * v_st.avg_cost + v_qty * v_cost) / v_bal, 4)"
    );
    expect(v4).toContain(
      "greatest(round((v_st.quantity * v_st.avg_cost + v_qty * v_cost) / v_bal, 4), 0)"
    );
    expect(v4).toContain(
      "v_cost := coalesce(nullif(round(p_unit_cost, 4), 0), v_st.avg_cost);"
    );
    // El traslado entra a su costo exacto, aunque sea 0.
    expect(v4).toContain(
      "elsif p_kind = 'traslado' then v_cost := round(coalesce(p_unit_cost, 0), 4);"
    );
  });
  it("la caché del negocio es la suma de las sucursales y su promedio ponderado", () => {
    expect(v4).toContain(
      "select sum(s.quantity), round(sum(s.quantity * s.avg_cost) / nullif(sum(s.quantity), 0), 4) into v_total, v_tavg"
    );
    expect(v4).toContain("set quantity = v_total, avg_cost = coalesce(v_tavg, v_avg)");
    expect(v4).toContain("perform set_config('ojo.stock_cache', 'on', true);");
  });
  it("sigue interna", () => {
    expect(migrationText(A)).toContain(
      "revoke all on function public.inventory_apply(uuid, text, numeric, numeric, uuid, uuid, text, timestamptz, uuid, uuid) from public, anon, authenticated;"
    );
    expect(migrationText(A)).not.toMatch(
      /grant execute on function public\.inventory_apply/
    );
  });
});

describe("D117 · el bloqueo, el traspaso y los mínimos (la verificación del frente)", () => {
  /** Las sentencias de una migración, sin las líneas de comentario. */
  const statements = (file: string) => code(migrationText(file)).split(";");

  it("ninguna sentencia que bloquea el insumo lee también el saldo de una sucursal", () => {
    // La sentencia que espera un bloqueo solo refresca la fila bloqueada: el
    // saldo de inventory_stock lo leería de antes de la venta que se confirmó
    // mientras esperaba. Se bloquea en una sentencia y se lee en la siguiente.
    for (const file of [A, B]) {
      const mixed = statements(file).filter(
        (st) =>
          /\bfor update\b/.test(st) &&
          /from public\.inventory_items\b/.test(st) &&
          /inventory_branch_quantity\(|public\.inventory_stock\b/.test(st)
      );
      expect(mixed, file).toEqual([]);
    }
  });

  it("adjust_stock, void_purchase y delete_purchase bloquean y después leen", () => {
    expect(code(latestFunctionBody("adjust_stock"))).toContain(
      code(`perform 1 from public.inventory_items where id = v_id for update;
  select public.inventory_branch_quantity(id, v_branch), archived_at into v_cur, v_archived
    from public.inventory_items where id = v_id;`)
    );
    for (const name of ["void_purchase", "delete_purchase"])
      expect(code(latestFunctionBody(name)), name).toContain(
        code(`perform 1 from public.inventory_items where id = v_p.inventory_item_id for update;
    if found then
      v_stock := public.inventory_branch_quantity(v_p.inventory_item_id, v_p.branch_id);`)
      );
  });

  it("el traspaso a la principal solo llena el insumo sin saldos: aplicarla otra vez no duplica", () => {
    expect(code(migrationText(A))).toContain(
      code(`select public.current_tenant_id(), i.id, public.default_branch_id(), i.quantity, i.avg_cost, null, now()
  from public.inventory_items i
 where not exists (select 1 from public.inventory_stock s where s.inventory_item_id = i.id)
on conflict (inventory_item_id, branch_id) do nothing;`)
    );
  });

  it("inventory_apply no inventa saldos: el insumo sin filas no recibe su total en la principal", () => {
    // Lo cargado sin disparadores (la semilla de verificar-bloqueo-stock.mjs)
    // siembra también sus saldos.
    expect(code(latestFunctionBody("inventory_apply"))).not.toContain(
      "v_it.quantity > 0"
    );
  });

  it("my_purchase_branches ofrece las sucursales con la regla de register_purchase", () => {
    const offer = code(latestFunctionBody("my_purchase_branches"));
    const register = code(latestFunctionBody("register_purchase"));
    expect(register).toContain(
      "or public.has_permission('expenses.manage', v_branch) or public.has_permission('inventory.manage', v_branch)) then"
    );
    expect(offer).toContain(
      "and (public.has_permission('expenses.manage', b.id) or public.has_permission('inventory.manage', b.id))"
    );
    expect(register).toContain("and b.status <> 'closed'");
    expect(offer).toContain("and b.status <> 'closed'");
  });

  it("set_stock_minimum valida el tope y la sucursal abierta antes de guardar", () => {
    const body = code(latestFunctionBody("set_stock_minimum"));
    expect(body).toContain("c_max_minimum constant numeric := 1000000000;");
    expect(body).toContain("v_min >= c_max_minimum");
    expect(body).toContain("and b.status <> 'closed'");
    expect(body.indexOf("v_min >= c_max_minimum")).toBeLessThan(
      body.indexOf("insert into public.inventory_stock")
    );
  });
});

describe("D117 · lo nuevo nace con sus permisos y su search_path", () => {
  const sqlA = migrationText(A);
  const sqlB = migrationText(B);
  const api: [string, string, string][] = [
    [sqlA, "transfer_stock", "jsonb"],
    [sqlA, "set_stock_minimum", "jsonb"],
    [sqlA, "inventory_view_branches", ""],
    [sqlB, "my_inventory_branches", ""],
    [sqlB, "inventory_branch_stock", "jsonb"],
    [sqlB, "my_purchase_branches", ""],
    [sqlB, "inventory_production_possible", "integer, uuid"],
    [sqlB, "inventory_production_possible", "integer"],
    [sqlB, "inventory_valuation", ""],
    [sqlB, "inventory_movements_list", "jsonb"],
  ];
  const internal: [string, string, string][] = [
    [sqlA, "inventory_branch_quantity", "uuid, uuid"],
    [sqlA, "inventory_stock_cache_sync", ""],
    [sqlB, "menu_portions_compute", "uuid"],
    [sqlB, "menu_portions_compute", ""],
    [sqlB, "inventory_coverage_rows", "integer"],
    [sqlB, "menu_sold_out_ids", "uuid"],
    [sqlB, "menu_portions_map", "uuid"],
    [sqlB, "inventory_coverage_rows", "integer, uuid"],
    [sqlB, "acct_inventory_day_target", "text"],
  ];
  it("las de la API: revoke de public, anon y authenticated y grant solo a authenticated", () => {
    for (const [sql, name, args] of api) {
      expect(sql, name).toContain(
        `revoke all on function public.${name}(${args}) from public, anon, authenticated;`
      );
      expect(sql, name).toContain(
        `grant execute on function public.${name}(${args}) to authenticated;`
      );
      expect(sql, name).not.toContain(
        `grant execute on function public.${name}(${args}) to anon`
      );
    }
  });
  it("las internas: revoke de los tres y ningún grant", () => {
    for (const [sql, name, args] of internal) {
      expect(sql, name).toContain(
        `revoke all on function public.${name}(${args}) from public, anon, authenticated;`
      );
      expect(sql, name).not.toMatch(
        new RegExp(`grant execute on function public\\.${name}\\(`)
      );
    }
  });
  it("las firmas de antes quedan y solo llaman a la nueva con la sucursal en null", () => {
    const wrapper = (name: string, head: string) => {
      const start = sqlB.indexOf(`create or replace function public.${name}(${head})`);
      expect(start, name).toBeGreaterThan(0);
      return code(sqlB.slice(start, sqlB.indexOf("$fn$;", start)));
    };
    expect(wrapper("menu_portions_compute", "")).toContain(
      "begin return query select * from public.menu_portions_compute(null::uuid); end;"
    );
    expect(wrapper("inventory_coverage_rows", "p_weeks integer")).toContain(
      "begin return query select * from public.inventory_coverage_rows(p_weeks, null::uuid); end;"
    );
    expect(
      wrapper("inventory_production_possible", "p_weeks integer default 8")
    ).toContain(
      "begin return public.inventory_production_possible(p_weeks, null::uuid); end;"
    );
    // Sin defaults en la nueva: una llamada de un argumento no es ambigua.
    for (const head of [
      "menu_portions_compute(p_branch uuid)",
      "inventory_coverage_rows(p_weeks integer, p_branch uuid)",
      "inventory_production_possible(p_weeks integer, p_branch uuid)",
    ])
      expect(sqlB).toContain(`create or replace function public.${head}`);
  });
  it("todas son security definer con search_path fijo", () => {
    for (const [, name] of [...api, ...internal]) {
      expect(latestFunctionBody(name), name).toMatch(
        /security definer\s+set search_path = public\s+as \$/
      );
    }
  });
  it("la tabla de saldos nace con RLS, solo lectura y su policy por la sucursal de la fila", () => {
    expect(sqlA).toContain(
      "alter table public.inventory_stock enable row level security;"
    );
    expect(sqlA).toContain(
      "revoke all on public.inventory_stock from public, anon, authenticated;"
    );
    expect(sqlA).toContain("grant select on public.inventory_stock to authenticated;");
    expect(sqlA).toMatch(
      /create policy inventory_stock_read on public\.inventory_stock\s+for select to authenticated/
    );
    expect(sqlA).not.toMatch(/grant (insert|update|delete)[^;]*inventory_stock/);
  });
  it("el traslado pide la misma entidad, el permiso en las dos sucursales y motivo", () => {
    const body = code(latestFunctionBody("transfer_stock"));
    expect(body).toContain(
      "if v_fb.legal_entity_id is distinct from v_tb.legal_entity_id then"
    );
    expect(body).toContain(
      "if not (public.has_permission('inventory.manage', v_from) and public.has_permission('inventory.manage', v_to)) then"
    );
    expect(body).toContain(
      "if char_length(v_reason) not between c_reason_min and c_reason_max then"
    );
    expect(body).toContain("perform public.log_audit('inventory_items.transferred'");
  });
});
