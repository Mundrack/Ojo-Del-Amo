-- =====================================================================
-- Stock por sucursal (D117; lote 6, 4-nov) · 2 de 2: lo que se lee y los
-- libros. Sobre 20261104120000 (los saldos por sucursal y lo que los mueve).
--
-- §1) «Agotado» y las porciones por sucursal, sin cambiar la firma de las
--     RPC públicas: `menu_portions_compute(p_branch)`; `menu_sold_out()`
--     v2 sigue dando `sold_out` (la principal) y suma `by_branch` (las
--     abiertas con pedidos de la web); `menu_portions_available()` v4 sigue
--     dando `portions` (la principal) y suma `by_branch` (donde la sesión
--     registra pedidos). create_order sigue decidiendo al guardar.
-- §2) `inventory_production_possible(p_weeks, p_branch)`: con sucursal, su
--     stock, la mezcla de sus pedidos y el IVA de su entidad; sin ella,
--     «todas» (lo de antes, que lee Finanzas → Resumen).
-- §3) `inventory_coverage_rows(p_weeks, p_branch)`: por sucursal, su stock,
--     la demanda de sus pedidos y su mínimo; sin ella, la suma de lo que le
--     falta a cada sucursal abierta (el sobrante de una no compensa el
--     faltante de otra: eso es un traslado).
-- §4) La valoración y el libro: `inventory_valuation()` v4 (Σ cantidad ×
--     promedio de cada sucursal que la sesión ve, más `branches`) e
--     `inventory_movements_list` v4 (`p.branch`, la sucursal de cada fila y
--     los traslados).
-- §5) Las lecturas del panel por sucursal: `my_inventory_branches()`,
--     `inventory_branch_stock(p)` y `my_purchase_branches()` (dónde puede
--     entrar una compra).
-- §6) Los libros: el costo de ventas del día por entidad y por sucursal
--     (`acct_inventory_day_target` v5 y `acct_generate_core` v10, con los
--     traslados) y la compra en su sucursal (`acct_purchase_target` v3).
--
-- Con una sola sucursal todo da lo de antes (scripts/sql/verificar-stock-
-- por-sucursal.sql §1 y el ensayo con y sin las dos migraciones). Idempotente
-- (drop if exists de las firmas que cambian, create or replace) y no
-- destructiva: no cambia datos. Se revierte con una migración nueva que
-- vuelva a crear las versiones anteriores (las cita cada sección).
-- =====================================================================

-- ---------------------------------------------------------------------
-- §1) Agotado y porciones por sucursal. Las anteriores son
--     20261029340000_web_agotado_y_plazo_del_permiso.sql:34 (compute), :100
--     (available v3) y :153 (sold_out v1).
-- ---------------------------------------------------------------------
-- La firma de antes queda (la usan las pruebas y el mantenimiento) y pasa
-- a ser la del total del negocio: llama a la de la sucursal con null. La
-- regla vive en una sola, la de abajo. (plpgsql: se valida al llamarla, no
-- al crearla, así que puede ir antes.)
create or replace function public.menu_portions_compute()
returns table (menu_item_id uuid, variant_key text, combo boolean, portions bigint)
language plpgsql
stable
security definer
set search_path = public
as $fn$
begin
  return query select * from public.menu_portions_compute(null::uuid);
end;
$fn$;
revoke all on function public.menu_portions_compute() from public, anon, authenticated;
comment on function public.menu_portions_compute() is
  'Interna (F-244 web; D117): las porciones con el total del negocio; es menu_portions_compute(uuid) con null, donde vive la regla.';

create or replace function public.menu_portions_compute(p_branch uuid)
returns table (menu_item_id uuid, variant_key text, combo boolean, portions bigint)
language sql
stable
security definer
set search_path = public
as $fn$
  -- F-252: «sin …» solo existe con la personalización encendida (create_order).
  with flags as (
    select public.is_module_enabled('module_personalizacion') as can_remove
  ),
  dishes as (
    select m.id, m.variants,
           coalesce(m.combo_extra_price, 0) > 0 as has_combo
      from public.menu_items m
     where m.is_active and m.archived_at is null
       and exists (select 1 from public.recipes r where r.menu_item_id = m.id)
  ),
  -- Cada opción que create_order puede recibir: sin variante (null) o con
  -- cada variante con clave; sin combo y, si el plato lo tiene, en combo.
  options as (
    select d.id, null::text as variant_key, c.combo
      from dishes d
      cross join lateral (values (false), (true)) as c(combo)
     where not c.combo or d.has_combo
    union all
    select d.id, e->>'key', c.combo
      from dishes d
      cross join lateral jsonb_array_elements(
        case when jsonb_typeof(d.variants) = 'array' then d.variants else '[]'::jsonb end) e
      cross join lateral (values (false), (true)) as c(combo)
     where nullif(e->>'key', '') is not null and (not c.combo or d.has_combo)
  ),
  -- Lo que pide la receta por insumo, menos lo que la caja puede quitar
  -- («sin …»: componentes activos, incluidos y que se pueden quitar, con su
  -- insumo; la misma regla que order_item_modifiers_error y la resta de
  -- create_order), solo con la personalización encendida (F-252). Un insumo
  -- que se puede quitar entero no agota el plato.
  counted as (
    select o.id, o.variant_key, o.combo,
           (select min(floor(greatest(coalesce(case when p_branch is null then i.quantity else s.quantity end, 0), 0)
                               / n.needed))::bigint
              from (select g.iid, g.needed - coalesce(rm.qty, 0) as needed
                      from (select rl.inventory_item_id as iid, sum(rl.quantity_needed) as needed
                              from public.recipe_lines_for(
                                     o.id, public.menu_variant_key(o.id, o.variant_key, null), o.combo) rl
                             group by rl.inventory_item_id) g
                      left join lateral (
                        select sum(c.quantity_needed) as qty
                          from public.menu_item_components c
                         where (select f.can_remove from flags f)
                           and c.menu_item_id = o.id and c.inventory_item_id = g.iid
                           and c.is_active and c.removable and c.default_included
                           and c.quantity_needed > 0) rm on true) n
              left join public.inventory_items i on i.id = n.iid
              -- D117: con sucursal, su stock; sin ella, el total del negocio.
              left join public.inventory_stock s on s.inventory_item_id = n.iid and s.branch_id = p_branch
             where n.needed > 0) as portions
      from options o
  )
  select id, variant_key, combo, portions from counted;
$fn$;
revoke all on function public.menu_portions_compute(uuid) from public, anon, authenticated;
comment on function public.menu_portions_compute(uuid) is
  'Interna (F-244 web, 29-oct; D117): las porciones enteras que alcanzan ahora de cada opción (plato activo, sin archivar y con receta; sin variante o con cada variante con clave; sin combo y, si el plato lo tiene, en combo), con la regla de create_order: recipe_lines_for con menu_variant_key, sumando por insumo, descontando lo que la caja puede quitar («sin …») solo con la personalización encendida (F-252). null = sin límite. Desde D117, con p_branch, con el stock de esa sucursal (la que usa create_order); sin ella, con el total del negocio. La leen menu_portions_map (el panel) y menu_sold_out_ids (la web): una sola regla.';

-- Los platos agotados de una sucursal (la regla de dishSoldOut de
-- lib/menu-portions-pure.ts): ninguna opción sin combo da una porción; con
-- variantes, todas en 0. null (sin receta para esa opción) no agota.
create or replace function public.menu_sold_out_ids(p_branch uuid)
returns jsonb
language sql stable security definer
set search_path = public
as $$
  with c as (
    select p.menu_item_id, p.variant_key, p.portions
      from public.menu_portions_compute(p_branch) p
     where not p.combo
  ),
  d as (
    select c.menu_item_id, bool_or(c.variant_key is not null) as has_variants
      from c
     group by c.menu_item_id
  )
  select coalesce(jsonb_agg(x.menu_item_id order by x.menu_item_id), '[]'::jsonb)
    from (select c.menu_item_id
            from c
            join d on d.menu_item_id = c.menu_item_id
           where d.has_variants = (c.variant_key is not null)
           group by c.menu_item_id
          having bool_and(coalesce(c.portions, 1) = 0)) x
$$;
revoke all on function public.menu_sold_out_ids(uuid) from public, anon, authenticated;
comment on function public.menu_sold_out_ids(uuid) is
  'D117: los platos agotados con el stock de una sucursal (la regla de menu_sold_out v1, que era la de dishSoldOut). Interna: la usa menu_sold_out.';

create or replace function public.menu_sold_out()
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
begin
  -- El tope por IP del mapa (delivery_zone_for): la carta la lee el público.
  if not public.is_admin() and public.rate_limit_hit('sold_out_ip_min', public.client_ip(), 60, 60) then
    return jsonb_build_object('ok', false, 'error', 'rate_limited',
      'message', 'Has hecho demasiadas consultas seguidas. Espera un minuto.');
  end if;
  -- D117: `sold_out`, la principal (la de siempre: a domicilio la web no sabe
  -- todavía qué local entrega); `by_branch`, cada sucursal abierta con
  -- pedidos de la web, para la mesa y el retiro, que la eligen antes.
  return jsonb_build_object('ok', true,
    'sold_out', public.menu_sold_out_ids(public.default_branch_id()),
    'by_branch', coalesce((select jsonb_object_agg(b.id::text, public.menu_sold_out_ids(b.id))
                             from public.branches b
                            where b.tenant_id = public.current_tenant_id()
                              and b.status = 'active' and b.web_orders), '{}'::jsonb));
end;
$fn$;
revoke all on function public.menu_sold_out() from public;
grant execute on function public.menu_sold_out() to anon, authenticated;
comment on function public.menu_sold_out() is
  'F-244 web (29-oct; v2 D117): {ok, sold_out: [<menu_item_id>…], by_branch: {<branch_id>: [...]}}: los platos activos con receta que ahora no dan ni una porción en ninguna de sus opciones sin combo (con variantes, todas en 0), con la regla de menu_portions_compute (la de create_order y F-252). sold_out es la principal; by_branch, cada sucursal abierta con pedidos de la web. Sin cantidades. Solo informa: la carta de la web lo marca «Agotado» y create_order decide al guardar. Tope de 60 lecturas por minuto por IP para quien no es el dueño (rate_limited), como delivery_zone_for.';

-- Las porciones de una sucursal en la forma de menu_portions_available v3:
-- {<menu_item_id>: {base, combo?, variants?: {<clave>: {base, combo?}}}}.
create or replace function public.menu_portions_map(p_branch uuid)
returns jsonb
language sql stable security definer
set search_path = public
as $$
  with counted as (
    select p.menu_item_id as id, p.variant_key, p.combo, p.portions
      from public.menu_portions_compute(p_branch) p
  ),
  per_option as (
    select id, variant_key,
           jsonb_build_object('base', max(portions) filter (where not combo))
             || case when bool_or(combo)
                     then jsonb_build_object('combo', max(portions) filter (where combo))
                     else '{}'::jsonb end as entry
      from counted
     group by id, variant_key
  )
  select coalesce(jsonb_object_agg(b.id::text, b.entry || coalesce(
           (select case when count(*) > 0
                        then jsonb_build_object('variants', jsonb_object_agg(v.variant_key, v.entry)) end
              from per_option v
             where v.id = b.id and v.variant_key is not null), '{}'::jsonb)), '{}'::jsonb)
    from per_option b
   where b.variant_key is null
$$;
revoke all on function public.menu_portions_map(uuid) from public, anon, authenticated;
comment on function public.menu_portions_map(uuid) is
  'D117: las porciones por opción de una sucursal con la forma de menu_portions_available v3 (la misma agregación). Interna: la usa menu_portions_available.';

create or replace function public.menu_portions_available()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
begin
  -- El mismo control del personal que usa create_order (G03).
  if not (public.is_admin() or public.has_permission('orders.create')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para ver lo que queda de cada plato.');
  end if;
  -- D117: `portions`, la principal (la de antes); `by_branch`, cada
  -- sucursal abierta donde la sesión registra pedidos (el dueño, todas).
  return jsonb_build_object('ok', true,
    'portions', public.menu_portions_map(public.default_branch_id()),
    'by_branch', coalesce((select jsonb_object_agg(b.id::text, public.menu_portions_map(b.id))
                             from public.branches b
                            where b.tenant_id = public.current_tenant_id() and b.status = 'active'
                              and (public.is_admin() or b.id = any (public.permission_branches('orders.create')))),
                          '{}'::jsonb));
end;
$fn$;
revoke all on function public.menu_portions_available() from public, anon;
grant execute on function public.menu_portions_available() to authenticated;
comment on function public.menu_portions_available() is
  'Platos agotados al elegir (28-oct; v2 29-oct, F-252; v3 29-oct, F-244 web; v4 D117): para el personal que registra pedidos (is_admin() o orders.create, el control de create_order), las porciones enteras que alcanzan ahora de cada plato activo, sin archivar y con receta: {ok, portions: {<menu_item_id>: {base, combo?, variants?: {<clave>: {base, combo?}}}}, by_branch: {<branch_id>: <lo mismo>}}. portions es la principal; by_branch, cada sucursal abierta donde la sesión registra pedidos (el dueño, todas). Las porciones salen de menu_portions_compute (menu_portions_map), la regla de create_order que también lee menu_sold_out (la web); null = sin límite. Solo informa: create_order sigue decidiendo al guardar. anon no la ejecuta; el resto recibe forbidden.';

-- ---------------------------------------------------------------------
-- §2) inventory_production_possible por sucursal (D117, parte 11). La v1 es
--     20261029220000_inventory_production_possible.sql:39. Ninguna función
--     la llama: el panel la llama por nombre.
-- ---------------------------------------------------------------------
-- La firma de antes, «todas» (Finanzas → Resumen la llama sin argumentos),
-- queda como la de la sucursal con null; la regla vive en la de abajo.
create or replace function public.inventory_production_possible(p_weeks integer default 8)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
begin
  return public.inventory_production_possible(p_weeks, null::uuid);
end;
$fn$;
revoke all on function public.inventory_production_possible(integer) from public, anon, authenticated;
grant execute on function public.inventory_production_possible(integer) to authenticated;
comment on function public.inventory_production_possible(integer) is
  'D48 (F-307; D117): la producción posible de todo el negocio; es inventory_production_possible(integer, uuid) con la sucursal en null (la guardia, en todo el negocio).';

create or replace function public.inventory_production_possible(p_weeks integer, p_branch uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  c_default_weeks constant int := 8;
  c_max_weeks     constant int := 12;
  c_week_days     constant int := 7;
  c_pct           constant numeric := 100;
  -- Una porción que la división deja en 2,99999… es 3 (numeric redondea el último dígito).
  c_epsilon       constant numeric := 0.000001;
  v_weeks    int := greatest(1, least(coalesce(p_weeks, c_default_weeks), c_max_weeks));
  v_today    date := (now() at time zone 'America/Guayaquil')::date;
  v_from     date;
  v_regime   text;
  v_tourism  boolean;
  v_dishes   uuid[];
  v_fallback boolean := false;
  -- Cada opción de la mezcla: plato, variante, combo, porciones vendidas
  -- (su peso), precio sin IVA, si todavía se puede preparar y lo que lleva.
  o_dish   uuid[];
  o_vk     text[];
  o_combo  boolean[];
  o_w      numeric[];
  o_net    numeric[];
  o_alive  boolean[];
  o_start  boolean[];
  o_needs  boolean[];
  o_x      numeric[];
  o_n      numeric[];
  o_l1     int[];
  o_l2     int[];
  -- Cada insumo que usa alguna opción, su stock y lo que queda de él.
  i_id     uuid[];
  i_name   text[];
  i_stock  numeric[];
  i_rem    numeric[];
  -- Lo que pide cada opción (n_o) de cada insumo (n_i).
  n_o      int[];
  n_i      int[];
  n_q      numeric[];
  v_opts   int;
  v_ings   int;
  v_lines  int;
  v_c      numeric[];
  v_sum    numeric;
  v_t      numeric;
  v_ratio  numeric;
  v_round  int := 0;
  v_fits   boolean;
  v_o      int;
  v_first  int;
  v_first_t numeric;
  v_sample  numeric := 0;
  v_live    numeric := 0;
  v_rows    jsonb;
  v_total_portions numeric;
  v_total_net      numeric;
  v_first_json     jsonb;
begin
  -- La guardia de inventory_valuation: el dueño, quien ve o lleva el
  -- inventario, o quien ve las finanzas (la tarjeta del Resumen).
  -- D117: con sucursal, el permiso en esa sucursal; sin ella («todas»),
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
  end if;
  -- La ventana de inventory_coverage_rows: las semanas completas hasta ayer.
  v_from := v_today - v_weeks * c_week_days;

  -- El IVA del local principal hoy (la regla de order_tax_lines y finance_vat_between).
  select le.regime,
         coalesce(s.tourism_registry, false) and (s.luaf_until is null or s.luaf_until >= v_today)
    into v_regime, v_tourism
    from public.branches b
    join public.legal_entities le on le.id = b.legal_entity_id
    left join public.sri_issuer_settings s on s.legal_entity_id = le.id
   where b.id = coalesce(p_branch, public.default_branch_id());

  -- 1) Los platos: activos, sin archivar y con receta del plato.
  select array_agg(m.id order by m.id) into v_dishes
    from public.menu_items m
   where m.is_active and m.archived_at is null
     and exists (select 1 from public.recipe_lines_for(m.id, null, false));

  -- 2) La mezcla: lo vendido de esos platos en la ventana, por plato,
  --    variante y combo (las ventas de Finanzas: no canceladas, líneas
  --    normales, por el día de la venta).
  select array_agg(s.dish order by s.dish, s.vk nulls first, s.combo),
         array_agg(s.vk order by s.dish, s.vk nulls first, s.combo),
         array_agg(s.combo order by s.dish, s.vk nulls first, s.combo),
         array_agg(s.portions order by s.dish, s.vk nulls first, s.combo)
    into o_dish, o_vk, o_combo, o_w
    from (select oi.menu_item_id as dish,
                 public.menu_variant_key(oi.menu_item_id, oi.variant_key, oi.variant_label) as vk,
                 oi.combo,
                 sum(oi.quantity)::numeric as portions
            from public.orders o
            join public.order_items oi on oi.order_id = o.id
           where o.status <> 'cancelada' and oi.line_kind = 'normal'
             and (p_branch is null or o.branch_id = p_branch)
             and oi.menu_item_id = any(v_dishes)
             and public.order_sale_at(o) >= (v_from::timestamp at time zone 'America/Guayaquil')
             and public.order_sale_at(o) <  (v_today::timestamp at time zone 'America/Guayaquil')
           group by 1, 2, 3) s;
  -- Sin ventas en la ventana (una base nueva): partes iguales entre los platos.
  if o_dish is null and v_dishes is not null then
    v_fallback := true;
    select array_agg(d order by d), array_agg(null::text), array_agg(false), array_agg(1::numeric)
      into o_dish, o_vk, o_combo, o_w
      from unnest(v_dishes) as d;
  end if;
  v_opts := coalesce(array_length(o_dish, 1), 0);

  if v_opts > 0 then
    -- El precio de hoy sin IVA (el de create_order: la variante, si no el
    -- plato o el promedio de sus variantes, más el combo).
    select array_agg(p.gross / (1 + coalesce(p.rate, 0) / c_pct) order by u.ord)
      into o_net
      from unnest(o_dish, o_vk, o_combo) with ordinality as u(dish, vk, combo, ord)
      join public.menu_items m on m.id = u.dish
      cross join lateral (
        select coalesce(
                 (select public.try_numeric(e->>'price')
                    from jsonb_array_elements(case when jsonb_typeof(m.variants) = 'array'
                                                   then m.variants else '[]'::jsonb end) e
                   where u.vk is not null and e->>'key' = u.vk limit 1),
                 case when jsonb_typeof(m.variants) = 'array' and jsonb_array_length(m.variants) > 0
                      then (select avg(public.try_numeric(v->>'price')) from jsonb_array_elements(m.variants) v) end,
                 m.price, 0)
               + case when u.combo then coalesce(m.combo_extra_price, 0) else 0 end as gross,
               (select r.rate from public.sri_tax_rate(coalesce(m.tax_category, 'general'), v_today,
                                                      v_regime, v_tourism) r) as rate
      ) p;

    -- 3) Lo que pide cada opción de cada insumo (recipe_lines_for: la receta
    --    de su variante o la del plato, y la del combo). Un insumo archivado
    --    cuenta como sin stock.
    select array_agg(x.id order by x.id), array_agg(x.name order by x.id), array_agg(x.qty order by x.id)
      into i_id, i_name, i_rem
      from (select i.id, i.name,
                   case when i.archived_at is null
                        then greatest(case when p_branch is null then i.quantity
                                           else public.inventory_branch_quantity(i.id, p_branch) end, 0)
                        else 0 end as qty
              from public.inventory_items i
             where i.id in (select rl.inventory_item_id
                              from unnest(o_dish, o_vk, o_combo) as u(dish, vk, combo)
                              cross join lateral public.recipe_lines_for(u.dish, u.vk, u.combo) rl)) x;
    select array_agg(x.o order by x.o, x.i), array_agg(x.i order by x.o, x.i), array_agg(x.q order by x.o, x.i)
      into n_o, n_i, n_q
      from (select u.ord::int as o, array_position(i_id, rl.inventory_item_id) as i,
                   sum(rl.quantity_needed) as q
              from unnest(o_dish, o_vk, o_combo) with ordinality as u(dish, vk, combo, ord)
              cross join lateral public.recipe_lines_for(u.dish, u.vk, u.combo) rl
             group by 1, 2) x
     where x.q > 0;
    v_ings := coalesce(array_length(i_id, 1), 0);
    v_lines := coalesce(array_length(n_o, 1), 0);

    -- Al empezar: una opción sigue si alcanza al menos una porción entera.
    i_stock := i_rem;
    o_alive := array_fill(true, array[v_opts]);
    o_needs := array_fill(false, array[v_opts]);
    o_x := array_fill(0::numeric, array[v_opts]);
    o_l1 := array_fill(null::int, array[v_opts]);
    o_l2 := array_fill(null::int, array[v_opts]);
    for k in 1..v_lines loop
      o_needs[n_o[k]] := true;
      -- Las líneas de cada opción van juntas (ordenadas por opción).
      o_l1[n_o[k]] := coalesce(o_l1[n_o[k]], k);
      o_l2[n_o[k]] := k;
      if coalesce(i_rem[n_i[k]], 0) < n_q[k] then
        o_alive[n_o[k]] := false;
      end if;
    end loop;
    for o in 1..v_opts loop
      if not o_needs[o] then
        o_alive[o] := false;
      end if;
      v_sample := v_sample + o_w[o];
      if o_alive[o] then
        v_live := v_live + o_w[o];
      end if;
    end loop;
    o_start := o_alive;

    -- 4) Se vende la mezcla de lo que queda hasta que se acaba un insumo; los
    --    platos que lo usan salen y se repite. Cada vuelta acaba al menos un
    --    insumo: nunca hay más vueltas que insumos.
    loop
      v_round := v_round + 1;
      exit when v_round > v_ings;
      v_sum := 0;
      for o in 1..v_opts loop
        if o_alive[o] then
          v_sum := v_sum + o_w[o];
        end if;
      end loop;
      exit when v_sum = 0;
      -- Lo que pide una porción de la mezcla de cada insumo.
      v_c := array_fill(0::numeric, array[v_ings]);
      for k in 1..v_lines loop
        if o_alive[n_o[k]] and n_i[k] is not null then
          v_c[n_i[k]] := v_c[n_i[k]] + o_w[n_o[k]] / v_sum * n_q[k];
        end if;
      end loop;
      -- Cuántas porciones de la mezcla alcanzan hasta que se acaba el primero.
      v_t := null;
      for i in 1..v_ings loop
        if v_c[i] > 0 then
          v_ratio := i_rem[i] / v_c[i];
          if v_round = 1 and (v_t is null or v_ratio < v_t
                              or (v_ratio = v_t and (i_name[i], i_id[i]::text) < (i_name[v_first], i_id[v_first]::text))) then
            v_first := i;
          end if;
          if v_t is null or v_ratio < v_t then
            v_t := v_ratio;
          end if;
        end if;
      end loop;
      exit when v_t is null;
      if v_round = 1 then
        v_first_t := v_t;
      end if;
      for o in 1..v_opts loop
        if o_alive[o] then
          o_x[o] := o_x[o] + v_t * o_w[o] / v_sum;
        end if;
      end loop;
      for i in 1..v_ings loop
        if v_c[i] > 0 then
          if i_rem[i] / v_c[i] <= v_t then
            i_rem[i] := 0;
          else
            i_rem[i] := greatest(i_rem[i] - v_t * v_c[i], 0);
          end if;
        end if;
      end loop;
      for k in 1..v_lines loop
        if o_alive[n_o[k]] and coalesce(i_rem[n_i[k]], 0) <= 0 then
          o_alive[n_o[k]] := false;
        end if;
      end loop;
    end loop;

    -- 5) A porciones enteras sin pasar del stock: el entero de abajo de cada
    --    opción y, de la mayor fracción a la menor (y de la más vendida a la
    --    menos), una más si todavía alcanza lo que pide. Cada opción queda a
    --    menos de una porción de su parte de la mezcla.
    o_n := array_fill(0::numeric, array[v_opts]);
    i_rem := i_stock;
    for o in 1..v_opts loop
      o_n[o] := floor(o_x[o] + c_epsilon);
    end loop;
    for k in 1..v_lines loop
      if n_i[k] is not null then
        i_rem[n_i[k]] := i_rem[n_i[k]] - o_n[n_o[k]] * n_q[k];
      end if;
    end loop;
    for v_o in
      select u.ord::int
        from unnest(o_dish, o_vk, o_combo, o_x, o_w) with ordinality as u(dish, vk, combo, x, w, ord)
        join public.menu_items m on m.id = u.dish
       order by u.x - floor(u.x + c_epsilon) desc, u.w desc, m.name, u.vk nulls first, u.combo, u.dish
    loop
      continue when not o_start[v_o] or o_x[v_o] - o_n[v_o] <= c_epsilon or o_l1[v_o] is null;
      v_fits := true;
      for k in o_l1[v_o]..o_l2[v_o] loop
        if n_i[k] is null or i_rem[n_i[k]] < n_q[k] then
          v_fits := false;
        end if;
      end loop;
      if v_fits then
        o_n[v_o] := o_n[v_o] + 1;
        for k in o_l1[v_o]..o_l2[v_o] loop
          i_rem[n_i[k]] := i_rem[n_i[k]] - n_q[k];
        end loop;
      end if;
    end loop;
  end if;

  -- 6) Por plato: si solo fuera ese plato (la receta del plato, lo que hoy
  --    marca «Agotado»), lo alcanzable con la mezcla (porciones enteras de
  --    cada opción), el precio sin IVA (el promedio de lo alcanzable, para
  --    que con variantes de distinto precio la fila cuadre; sin porciones, el
  --    de la carta) y la venta alcanzable.
  with opt as (
    select u.dish, u.portions, u.net
      from unnest(o_dish, o_n, o_net) as u(dish, portions, net)
  ),
  per_dish as (
    select opt.dish, sum(opt.portions) as portions, round(sum(opt.portions * opt.net), 2) as net
      from opt group by opt.dish
  ),
  d as (
    select m.id, m.name,
           (select min(floor(case when i.archived_at is null
                                  then greatest(coalesce(case when p_branch is null then i.quantity
                                                              else public.inventory_branch_quantity(i.id, p_branch) end, 0), 0)
                                  else 0 end
                             / n.q))
              from (select rl.inventory_item_id as iid, sum(rl.quantity_needed) as q
                      from public.recipe_lines_for(m.id, null, false) rl group by 1) n
              left join public.inventory_items i on i.id = n.iid
             where n.q > 0) as alone,
           coalesce(case when jsonb_typeof(m.variants) = 'array' and jsonb_array_length(m.variants) > 0
                         then (select avg(public.try_numeric(v->>'price')) from jsonb_array_elements(m.variants) v) end,
                    m.price, 0)
             / (1 + coalesce((select r.rate from public.sri_tax_rate(coalesce(m.tax_category, 'general'), v_today,
                                                                    v_regime, v_tourism) r), 0) / c_pct) as price_net
      from public.menu_items m
     where m.id = any(v_dishes)
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', d.id, 'name', d.name,
           'possible_alone', d.alone,
           'achievable', coalesce(p.portions, 0),
           'unit_price_net', case when coalesce(p.portions, 0) > 0 then round(p.net / p.portions, 2)
                                  else round(d.price_net, 2) end,
           'net', coalesce(p.net, 0))
           order by coalesce(p.net, 0) desc, d.alone desc nulls last, d.name, d.id), '[]'::jsonb),
         coalesce(sum(p.portions), 0),
         coalesce(sum(p.net), 0)
    into v_rows, v_total_portions, v_total_net
    from d left join per_dish p on p.dish = d.id;

  if v_first is not null then
    select jsonb_build_object('id', i.id, 'name', i.name, 'unit', i.unit,
                              'quantity', case when p_branch is null then i.quantity
                                               else public.inventory_branch_quantity(i.id, p_branch) end)
      into v_first_json
      from public.inventory_items i where i.id = i_id[v_first];
  end if;

  return jsonb_build_object('ok', true,
    'weeks', v_weeks,
    'sample', jsonb_build_object(
      'from', v_from, 'to', v_today - 1,
      'portions', case when v_fallback then 0 else v_sample end,
      -- Lo vendido en la ventana de platos que hoy no se pueden preparar.
      'unavailable_portions', case when v_fallback then 0 else v_sample - v_live end,
      'fallback_equal_shares', v_fallback),
    'achievable', jsonb_build_object('portions', v_total_portions, 'net', v_total_net),
    'first_to_run_out', v_first_json,
    -- Días hasta que se acaba el primero, al ritmo de venta de esos platos.
    'days_covered', case when not v_fallback and v_first_t is not null and v_live > 0
                         then round(v_first_t * v_weeks * c_week_days / v_live, 1) end,
    'dishes', v_rows);
end;
$fn$;
revoke all on function public.inventory_production_possible(integer, uuid) from public, anon, authenticated;
grant execute on function public.inventory_production_possible(integer, uuid) to authenticated;
comment on function public.inventory_production_possible(integer, uuid) is
  'D48 (F-307, pedido 5a; D117): lo que se vendería con el stock de hoy siguiendo la mezcla de ventas de las últimas p_weeks semanas (1 a 12; 8; hasta ayer, por el día de la venta, sin canceladas), sin IVA. Platos activos, sin archivar y con receta del plato; cada opción (plato, variante, combo) pide recipe_lines_for. Cuando un insumo se acaba, los platos que lo usan salen y los demás siguen en la misma proporción; sin ventas en la ventana, partes iguales. Desde D117, con p_branch: el stock de esa sucursal, la mezcla de sus pedidos y el IVA de su entidad, con el permiso en esa sucursal; sin ella, «todas» (el stock total, todas las ventas y el IVA de la principal), con el permiso en todo el negocio, como en la v1. {ok, weeks, sample: {from, to, portions, unavailable_portions, fallback_equal_shares}, achievable: {portions, net}, first_to_run_out, days_covered, dishes: [{id, name, possible_alone, achievable, unit_price_net, net}]}; si no, forbidden.';

-- ---------------------------------------------------------------------
-- §3) inventory_coverage_rows por sucursal (D117, parte 12). La v4 es
--     20261103120000_compra_sugerida_en_piezas.sql:29. La llaman
--     mkt_inventory_coverage y ai_week_input con un solo argumento:
--     «todas», sin cambiar.
-- ---------------------------------------------------------------------
-- La firma de antes, «todas» (mkt_inventory_coverage y el lote de la IA),
-- queda como la de la sucursal con null; la regla vive en la de abajo.
create or replace function public.inventory_coverage_rows(p_weeks integer)
returns table (
  inventory_item_id uuid, name text, unit text, stock_now numeric, min_quantity numeric,
  daily_demand numeric, coverage_days numeric, lead_time_days integer,
  safety_margin_days integer, suggested_qty numeric, trend text,
  forecast_confidence text, dishes jsonb
)
language plpgsql stable security definer
set search_path = public
as $fn$
begin
  return query select * from public.inventory_coverage_rows(p_weeks, null::uuid);
end;
$fn$;
revoke all on function public.inventory_coverage_rows(integer) from public, anon, authenticated;
comment on function public.inventory_coverage_rows(integer) is
  'H21 (D117): la cobertura de todas las sucursales abiertas; es inventory_coverage_rows(integer, uuid) con null. Interna: la usan mkt_inventory_coverage y el lote semanal de la IA.';

create or replace function public.inventory_coverage_rows(p_weeks integer, p_branch uuid)
returns table (
  inventory_item_id uuid, name text, unit text, stock_now numeric, min_quantity numeric,
  daily_demand numeric, coverage_days numeric, lead_time_days integer,
  safety_margin_days integer, suggested_qty numeric, trend text,
  forecast_confidence text, dishes jsonb
)
language sql stable security definer
set search_path = public
as $$
  with cfg as (
    select
      greatest(1, least(coalesce(p_weeks, 4), 12)) as weeks,
      coalesce((select public.try_int(value #>> '{}') from public.app_settings
                where key = 'purchase_lead_days'), 2) as lead,
      coalesce((select public.try_int(value #>> '{}') from public.app_settings
                where key = 'purchase_safety_days'), 3) as safety,
      (now() at time zone 'America/Guayaquil')::date as today
  ),
  -- D117: la sucursal elegida o, sin ella, cada sucursal abierta.
  br as (
    select b.id
      from public.branches b
     where b.tenant_id = public.current_tenant_id()
       and case when p_branch is null then b.status = 'active' else b.id = p_branch end
  ),
  used as (
    select (e.key)::uuid as item_id,
           o.branch_id,
           (o.created_at at time zone 'America/Guayaquil')::date as day,
           public.try_numeric(e.value #>> '{}') as qty
      from public.orders o
      cross join cfg
      cross join lateral jsonb_each(coalesce(o.stock_consumed, '{}'::jsonb)) e
     where o.status <> 'cancelada'
       and o.stock_restored_at is null
       and o.branch_id in (select br.id from br)
       and (o.created_at at time zone 'America/Guayaquil')::date
           between cfg.today - cfg.weeks * 7 and cfg.today - 1
       and public.try_uuid(e.key) is not null
  ),
  -- La demanda del insumo en las sucursales que entran (la tendencia y la
  -- confianza miran todas juntas).
  per_item as (
    select u.item_id,
           sum(u.qty) as total,
           sum(u.qty) filter (where u.day >= cfg.today - 14) as last2,
           sum(u.qty) filter (where u.day between cfg.today - 28 and cfg.today - 15) as prev2,
           count(distinct u.day) as days_with_sales
      from used u cross join cfg
     group by u.item_id
  ),
  -- La demanda de cada sucursal, para lo que le falta a cada una.
  per_branch as (
    select u.item_id, u.branch_id, sum(u.qty) as total
      from used u
     group by u.item_id, u.branch_id
  ),
  -- F-322: el mínimo que sale de los objetivos (la receta del plato × su
  -- objetivo, de los platos activos), como computedMinimums de
  -- lib/inventory-pure.ts; el objetivo vale para cada sucursal (D117).
  computed as (
    select r.inventory_item_id as item_id, sum(r.quantity_needed * m.target_batch) as qty
      from public.recipes r
      join public.menu_items m on m.id = r.menu_item_id
     where m.is_active and m.archived_at is null and coalesce(m.target_batch, 0) > 0
       and r.variant_key is null and not r.is_combo
     group by r.inventory_item_id
  ),
  -- Cada insumo en cada sucursal: su stock y su mínimo efectivo, el mayor
  -- entre el manual (el de la sucursal o, si no tiene, el del insumo) y el
  -- de los objetivos.
  item_branch as (
    select i.id, i.name, i.unit, b.id as branch_id,
           coalesce(s.quantity, 0) as quantity,
           nullif(greatest(coalesce(coalesce(s.min_quantity, i.min_quantity), 0), coalesce(c.qty, 0)), 0) as effective_min
      from public.inventory_items i
      cross join br b
      left join public.inventory_stock s on s.inventory_item_id = i.id and s.branch_id = b.id
      left join computed c on c.item_id = i.id
     where i.archived_at is null
  ),
  -- Lo que falta en cada sucursal para cubrir la semana, la reposición y el
  -- margen (v3); D109: por piezas, entero y hacia arriba.
  need_branch as (
    select i.*,
           greatest(0, case
             when i.unit in ('unidad', 'botella', 'paquete', 'docena')
               then ceil(round(n.need, 3))
             else round(n.need, 3)
           end) as suggested
      from item_branch i
      cross join cfg
      left join per_branch pb on pb.item_id = i.id and pb.branch_id = i.branch_id
      cross join lateral (
        select coalesce(pb.total, 0) / (cfg.weeks * 7) * (7 + cfg.lead + cfg.safety)
               + coalesce(i.effective_min, 0) - i.quantity as need
      ) n
  ),
  item as (
    select nb.id, nb.name, nb.unit, sum(nb.quantity) as quantity, sum(nb.effective_min) as effective_min,
           sum(nb.suggested) as suggested
      from need_branch nb
     group by nb.id, nb.name, nb.unit
  )
  select i.id, i.name, i.unit, i.quantity, i.effective_min,
         round(coalesce(p.total, 0) / (cfg.weeks * 7), 3) as daily_demand,
         case when coalesce(p.total, 0) > 0
              then round(i.quantity / (p.total / (cfg.weeks * 7)), 1) end as coverage_days,
         cfg.lead, cfg.safety,
         i.suggested as suggested_qty,
         case when coalesce(p.prev2, 0) = 0 and coalesce(p.last2, 0) = 0 then 'estable'
              when coalesce(p.prev2, 0) = 0 then 'sube'
              when p.last2 > p.prev2 * 1.15 then 'sube'
              when coalesce(p.last2, 0) < p.prev2 * 0.85 then 'baja'
              else 'estable' end as trend,
         case when coalesce(p.days_with_sales, 0) >= 21 then 'alta'
              when coalesce(p.days_with_sales, 0) >= 10 then 'media'
              else 'baja' end as forecast_confidence,
         coalesce((
           select jsonb_agg(distinct m.name order by m.name)
             from public.recipes r join public.menu_items m on m.id = r.menu_item_id
            where r.inventory_item_id = i.id and m.is_active and m.archived_at is null
         ), '[]'::jsonb) as dishes
    from item i
    cross join cfg
    left join per_item p on p.item_id = i.id
   order by suggested_qty desc, coverage_days nulls last, i.name;
$$;
revoke all on function public.inventory_coverage_rows(integer, uuid) from public, anon, authenticated;
comment on function public.inventory_coverage_rows(integer, uuid) is
  'H21; v4 (D109); v5 (D117): la cobertura y la compra sugerida de cada insumo sin archivar, con la demanda de orders.stock_consumed (p_weeks de 1 a 12, hasta ayer). Con p_branch, su stock, la demanda de sus pedidos y su mínimo efectivo (el mayor entre el manual —el de la sucursal o el del insumo— y la receta del plato × su objetivo); sin ella, la suma de las sucursales abiertas, y la compra sugerida es la suma de lo que le falta a cada una (el sobrante de una no compensa el faltante de otra). Por piezas (unidad, botella, paquete o docena), entera hacia arriba; si se pesa o se mide, con tres decimales. dishes: los platos activos que lo usan. Interna: la usan mkt_inventory_coverage y el lote semanal de la IA («todas»).';

-- ---------------------------------------------------------------------
-- §4) La valoración y el libro por sucursal (D117, parte 13). Las
--     anteriores: inventory_valuation v3
--     (20261030040000_gastos_inventario_reglas.sql:436) e
--     inventory_movements_list v3
--     (20261027120000_finanzas_e_inventario_por_permiso.sql:260).
-- ---------------------------------------------------------------------
create or replace function public.inventory_valuation()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_seen uuid[] := public.inventory_view_branches();
begin
  if cardinality(v_seen) = 0 then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No tienes permiso para ver el inventario.');
  end if;
  -- D117: Σ cantidad × promedio de cada sucursal que la sesión ve (cada una
  -- con su costo). D90 (F-327 c): lo archivado no cuenta, como en
  -- Inventario (stockValue).
  return (
    with s as (
      select i.id, i.name, i.unit, i.category, i.avg_cost as item_avg, st.branch_id, st.quantity, st.avg_cost
        from public.inventory_items i
        join public.inventory_stock st on st.inventory_item_id = i.id and st.branch_id = any (v_seen)
       where i.archived_at is null
    ),
    per_item as (
      select i.id, i.name, i.unit, i.category,
             coalesce(sum(s.quantity), 0::numeric(12,3)) as quantity,
             coalesce(round(sum(s.quantity * s.avg_cost) / nullif(sum(s.quantity), 0), 4), i.avg_cost) as avg_cost,
             coalesce(sum(s.quantity * s.avg_cost), 0) as value,
             bool_or(s.quantity > 0 and s.avg_cost = 0) as without_cost
        from public.inventory_items i
        left join s on s.id = i.id
       where i.archived_at is null
       group by i.id, i.name, i.unit, i.category, i.avg_cost
    )
    select jsonb_build_object('ok', true,
      'total', (select coalesce(round(sum(p.value), 2), 0) from per_item p),
      'items', (select count(*) from per_item),
      'without_cost', (select count(*) from per_item p where coalesce(p.without_cost, false)),
      'data', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'unit', p.unit,
                 'category', p.category, 'quantity', p.quantity, 'avg_cost', p.avg_cost,
                 'value', round(p.value, 2)) order by p.category, p.name), '[]'::jsonb)
                 from per_item p),
      'branches', (select coalesce(jsonb_agg(jsonb_build_object('branch_id', b.id, 'name', b.name,
                     'total', coalesce((select round(sum(s.quantity * s.avg_cost), 2) from s where s.branch_id = b.id), 0),
                     'without_cost', (select count(*) from s where s.branch_id = b.id and s.quantity > 0 and s.avg_cost = 0))
                     order by b.is_default desc, b.name), '[]'::jsonb)
                     from public.branches b where b.id = any (v_seen)))
  );
end $$;
revoke all on function public.inventory_valuation() from public, anon, authenticated;
grant execute on function public.inventory_valuation() to authenticated;
comment on function public.inventory_valuation() is
  'H34; v4 (D117): el inventario valorado (total, conteo, insumos con stock y sin costo, y la lista), sin los archivados (D90, F-327), de las sucursales que la sesión ve (inventory_view_branches: el dueño, todas; el personal, las de inventory.view, inventory.manage o finance.view): Σ cantidad × promedio de cada sucursal, y branches: [{branch_id, name, total, without_cost}]. Con una sola sucursal, lo de la v3.';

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
  -- D117: las sucursales que la sesión ve y, si viene, la elegida.
  v_seen   uuid[] := public.inventory_view_branches();
  v_branch uuid := public.try_uuid(p->>'branch');
begin
  if cardinality(v_seen) = 0 then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No tienes permiso para ver el inventario.');
  end if;
  if coalesce(p->>'branch', '') <> '' and (v_branch is null or not v_branch = any (v_seen)) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No ves el inventario de esa sucursal.');
  end if;
  if v_kind is not null and v_kind not in ('compra', 'venta', 'ajuste', 'merma', 'devolucion', 'apertura', 'cortesia',
                                           'traslado') then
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
           'branch_id', m.branch_id, 'branch', (select b.name from public.branches b where b.id = m.branch_id),
           'transfer_id', m.transfer_id,
           'actor_email', (select pr.email from public.profiles pr where pr.id = m.actor))
           order by m.at desc, m.id desc), '[]'::jsonb)
    into v_rows
    from (select * from public.inventory_movements m
           where m.tenant_id = public.current_tenant_id()
             and m.branch_id = any (v_seen) and (v_branch is null or m.branch_id = v_branch)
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
revoke all on function public.inventory_movements_list(jsonb) from public, anon, authenticated;
grant execute on function public.inventory_movements_list(jsonb) to authenticated;
comment on function public.inventory_movements_list(jsonb) is
  'H34; v4 (D117): el libro de movimientos del inventario, de 200 en 200 (p = {item?, kind?, from?, to?, before?, branch?}), de las sucursales que la sesión ve (inventory_view_branches); cada fila con su sucursal (branch_id, branch) y, si es un traslado, su transfer_id. Una sucursal que no ve: forbidden.';

-- ---------------------------------------------------------------------
-- §5) Las lecturas del panel por sucursal (D117, partes 14 y 15).
-- ---------------------------------------------------------------------
-- Las sucursales del selector de Inventario: las que la sesión ve, las que
-- administra (inventory.manage) y si ve todo el negocio («Todas»).
create or replace function public.my_inventory_branches()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_seen   uuid[] := public.inventory_view_branches();
  v_manage uuid[] := case when public.is_admin()
                          then (select coalesce(array_agg(b.id), '{}'::uuid[]) from public.branches b
                                 where b.tenant_id = public.current_tenant_id())
                          else public.permission_branches('inventory.manage') end;
begin
  if cardinality(v_seen) = 0 then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No tienes permiso para ver el inventario.');
  end if;
  return jsonb_build_object('ok', true,
    'branches', (select coalesce(jsonb_agg(jsonb_build_object(
                   'id', b.id, 'name', b.name, 'status', b.status, 'is_default', b.is_default,
                   'legal_entity_id', b.legal_entity_id, 'can_manage', b.id = any (v_manage))
                   order by b.is_default desc, b.name), '[]'::jsonb)
                   from public.branches b
                  where b.tenant_id = public.current_tenant_id() and b.id = any (v_seen)),
    'all', not exists (select 1 from public.branches b
                        where b.tenant_id = public.current_tenant_id() and not (b.id = any (v_seen))));
end $$;
revoke all on function public.my_inventory_branches() from public, anon, authenticated;
grant execute on function public.my_inventory_branches() to authenticated;
comment on function public.my_inventory_branches() is
  'D117: las sucursales del selector de Inventario: {ok, branches: [{id, name, status, is_default, legal_entity_id, can_manage}], all} (las que la sesión ve; can_manage = inventory.manage allí; all = ve todo el negocio y puede elegir «Todas»). Como my_order_branches de D116.';

-- El catálogo con la cantidad, el promedio y el mínimo de una sucursal (o
-- del negocio con branch nulo, solo con permiso en todo el negocio).
create or replace function public.inventory_branch_stock(p jsonb default '{}'::jsonb)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_seen   uuid[] := public.inventory_view_branches();
  v_branch uuid := public.try_uuid(p->>'branch');
begin
  if cardinality(v_seen) = 0 then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No tienes permiso para ver el inventario.');
  end if;
  if coalesce(p->>'branch', '') <> '' and (v_branch is null or not v_branch = any (v_seen)) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No ves el inventario de esa sucursal.');
  end if;
  if v_branch is null and exists (select 1 from public.branches b
                                   where b.tenant_id = public.current_tenant_id() and not (b.id = any (v_seen))) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Para ver «Todas» necesitas el inventario de todo el negocio: elige una sucursal.');
  end if;
  return jsonb_build_object('ok', true, 'branch', v_branch,
    'items', (select coalesce(jsonb_agg(jsonb_build_object(
                'id', i.id, 'name', i.name, 'unit', i.unit, 'category', i.category, 'archived_at', i.archived_at,
                'quantity', case when v_branch is null then i.quantity else coalesce(s.quantity, 0) end,
                'avg_cost', case when v_branch is null then i.avg_cost else coalesce(s.avg_cost, 0) end,
                -- El mínimo que rige: el propio de la sucursal o el del insumo.
                'min_quantity', case when v_branch is null then i.min_quantity
                                     else coalesce(s.min_quantity, i.min_quantity) end,
                'item_min_quantity', i.min_quantity,
                'branch_min_quantity', s.min_quantity)
                order by i.category, i.name), '[]'::jsonb)
                from public.inventory_items i
                left join public.inventory_stock s on s.inventory_item_id = i.id and s.branch_id = v_branch));
end $$;
revoke all on function public.inventory_branch_stock(jsonb) from public, anon, authenticated;
grant execute on function public.inventory_branch_stock(jsonb) to authenticated;
comment on function public.inventory_branch_stock(jsonb) is
  'D117: el catálogo de insumos con la cantidad, el promedio y el mínimo que rige en una sucursal (p = {branch}); con branch nulo, el total del negocio (la caché de inventory_items), solo para quien ve todo el negocio. Una sucursal que la sesión no ve: forbidden. {ok, branch, items: [{id, name, unit, category, archived_at, quantity, avg_cost, min_quantity, item_min_quantity, branch_min_quantity}]}.';

-- Las sucursales de «Nueva compra» (Gastos → Stock): donde la sesión puede
-- registrar una compra del local, con la regla de register_purchase v7 (el
-- dueño, todas; el personal, donde tiene expenses.manage o inventory.manage)
-- y que no estén cerradas. Sin ella, la compra de una sucursal de otro RUC no
-- tendría cómo entrar a su stock (no hay traslado entre empresas).
create or replace function public.my_purchase_branches()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
begin
  if auth.uid() is null or not (public.is_admin() or public.has_permission('expenses.manage')
                                or public.has_permission('inventory.manage')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el dueño o quien administra los gastos registra compras.');
  end if;
  return jsonb_build_object('ok', true,
    'branches', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name, 'is_default', b.is_default)
                                           order by b.is_default desc, b.name)
                            from public.branches b
                           where b.tenant_id = public.current_tenant_id() and b.status <> 'closed'
                             and (public.has_permission('expenses.manage', b.id)
                                  or public.has_permission('inventory.manage', b.id))), '[]'::jsonb));
end $$;
revoke all on function public.my_purchase_branches() from public, anon, authenticated;
grant execute on function public.my_purchase_branches() to authenticated;
comment on function public.my_purchase_branches() is
  'D117: las sucursales donde la sesión registra compras del local ({ok, branches: [{id, name, is_default}]}): las no cerradas donde tiene expenses.manage o inventory.manage (el dueño, todas), la regla de register_purchase v7, que la vuelve a validar. Solo lectura.';

-- ---------------------------------------------------------------------
-- §6) Los libros (D117, parte 9 y parte 7). Las anteriores:
--     acct_inventory_day_target v4 (20261104110000_sucursales_bien_separadas.sql:446),
--     acct_generate_core v9 (20261029330000_limites_con_reauth_y_asientos_sin_sqlerrm.sql:77)
--     y acct_purchase_target v2 (20261016110000_anular_gastos_y_compras.sql:744).
-- ---------------------------------------------------------------------
create or replace function public.acct_inventory_day_target(p_id text)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  -- D117: 'YYYY-MM-DD' es la entidad de la principal (el id de siempre: los
  -- asientos aprobados no cambian) y 'YYYY-MM-DD:<entidad>', otra.
  v_main   uuid := public.default_branch_id();
  v_mainen uuid := (select b.legal_entity_id from public.branches b where b.id = public.default_branch_id());
  v_day    date := public.try_date(split_part(coalesce(p_id, ''), ':', 1));
  v_entity uuid := case when position(':' in coalesce(p_id, '')) > 0
                        then public.try_uuid(split_part(p_id, ':', 2))
                        else (select b.legal_entity_id from public.branches b where b.id = public.default_branch_id()) end;
  v_branch uuid;
  v_method text := coalesce((select inventory_method from public.accounting_settings
                              where tenant_id = public.current_tenant_id()), 'periodic');
  v_tf     timestamptz;
  v_tt     timestamptz;
  v_cogs   numeric;
  v_loss   numeric;
  v_by     jsonb;
  v_inv    jsonb;
  v_lines  jsonb := '[]'::jsonb;
begin
  if v_day is null or v_entity is null or v_method <> 'perpetual' then
    return null;
  end if;
  -- La sucursal del asiento: la principal para su entidad; para otra, su
  -- primera sucursal.
  v_branch := case when v_entity = v_mainen then v_main
                   else (select b.id from public.branches b
                          where b.tenant_id = public.current_tenant_id() and b.legal_entity_id = v_entity
                          order by b.created_at, b.id limit 1) end;
  if v_branch is null then
    return null;
  end if;
  v_tf := v_day::timestamp at time zone 'America/Guayaquil';
  v_tt := (v_day + 1)::timestamp at time zone 'America/Guayaquil';
  -- Lo que salió (ventas y mermas) menos lo que volvió (devoluciones y
  -- ajustes hacia arriba), al costo de cada movimiento, de las sucursales de
  -- esta entidad. R5 (P4c): la merma de un pedido y las cortesías son
  -- pérdida de servicio; lo demás, costo de ventas. D116 generalizado: la
  -- línea va a la sucursal del pedido si es de la misma entidad que la del
  -- movimiento; si no (o sin pedido), a la del movimiento. Cada par (línea,
  -- movimiento) se redondea por separado y el inventario de cada sucursal es
  -- la suma de sus pares: el asiento cuadra.
  with mv as (
    select m.branch_id as mbranch,
           case when ob.legal_entity_id = mb.legal_entity_id then o.branch_id else m.branch_id end as lbranch,
           m.kind, m.total_cost,
           ((m.kind = 'merma' and m.order_id is not null) or m.kind = 'cortesia') as is_loss
      from public.inventory_movements m
      join public.branches mb on mb.id = m.branch_id
      left join public.orders o on o.id = m.order_id
      left join public.branches ob on ob.id = o.branch_id
     where m.tenant_id = public.current_tenant_id() and mb.legal_entity_id = v_entity
       and m.kind in ('venta', 'merma', 'ajuste', 'devolucion', 'cortesia', 'traslado')
       and m.at >= v_tf and m.at < v_tt
  ),
  pairs as (
    select mv.lbranch, mv.mbranch,
           coalesce(round(-sum(mv.total_cost) filter (where mv.kind <> 'traslado' and not mv.is_loss), 2), 0) as cogs,
           coalesce(round(-sum(mv.total_cost) filter (where mv.kind <> 'traslado' and mv.is_loss), 2), 0) as loss,
           -- El traslado: cada pata a su centavo (las dos de un traslado son
           -- iguales y de signo contrario: en la entidad suman 0).
           coalesce(sum(round(mv.total_cost, 2)) filter (where mv.kind = 'traslado'), 0) as moved
      from mv
     group by mv.lbranch, mv.mbranch
  ),
  by_line as (
    select p.lbranch as branch, sum(p.cogs) as cogs, sum(p.loss) as loss from pairs p group by p.lbranch
  ),
  by_mov as (
    select p.mbranch as branch, sum(p.moved) - sum(p.cogs + p.loss) as amt from pairs p group by p.mbranch
  )
  select coalesce((select jsonb_agg(jsonb_build_object('branch', l.branch, 'cogs', l.cogs, 'loss', l.loss)
                                    order by l.branch <> v_branch, l.branch) from by_line l), '[]'::jsonb),
         coalesce((select jsonb_agg(jsonb_build_object('branch', x.branch, 'amt', x.amt)
                                    order by x.branch <> v_branch, x.branch) from by_mov x), '[]'::jsonb)
    into v_by, v_inv;
  select coalesce(sum((b->>'cogs')::numeric), 0), coalesce(sum((b->>'loss')::numeric), 0)
    into v_cogs, v_loss
    from jsonb_array_elements(v_by) b;
  -- Las líneas en el orden de la v4 (costo, pérdidas, inventario), con la
  -- principal primero: con una sola sucursal el asiento no cambia.
  select v_lines || coalesce(jsonb_agg(jsonb_build_object('key', 'cost_of_sales_food',
                                                          'branch_id', (t.b->>'branch')::uuid,
                                                          'amt', (t.b->>'cogs')::numeric) order by t.n), '[]'::jsonb)
    into v_lines
    from jsonb_array_elements(v_by) with ordinality as t(b, n)
   where (t.b->>'cogs')::numeric <> 0;
  select v_lines || coalesce(jsonb_agg(jsonb_build_object('key', 'service_losses',
                                                          'branch_id', (t.b->>'branch')::uuid,
                                                          'amt', (t.b->>'loss')::numeric) order by t.n), '[]'::jsonb)
    into v_lines
    from jsonb_array_elements(v_by) with ordinality as t(b, n)
   where (t.b->>'loss')::numeric <> 0;
  -- El inventario sale (o entra, con un traslado) de cada sucursal del movimiento.
  select v_lines || coalesce(jsonb_agg(jsonb_build_object('key', 'food_inventory',
                                                          'branch_id', (t.b->>'branch')::uuid,
                                                          'amt', (t.b->>'amt')::numeric) order by t.n), '[]'::jsonb)
    into v_lines
    from jsonb_array_elements(v_inv) with ordinality as t(b, n)
   where (t.b->>'amt')::numeric <> 0;
  return jsonb_build_object('entity', v_entity, 'branch', v_branch, 'family', 'inventory',
    'group', 'inventory:' || v_branch, 'memo', 'Costo de ventas del {date}',
    'date', v_day, 'change_date', null, 'lines', v_lines,
    'state', jsonb_build_object('cogs', v_cogs, 'loss', v_loss, 'method', v_method));
end $$;
revoke all on function public.acct_inventory_day_target(text) from public, anon, authenticated;
comment on function public.acct_inventory_day_target(text) is
  'G16b v5 (D117, 4-nov): el costo de ventas y las pérdidas de servicio de un día y una entidad legal (inventario perpetuo). p_id = ''YYYY-MM-DD'' (la entidad de la principal, el id de siempre) o ''YYYY-MM-DD:<entidad>''. Toma los movimientos del día de las sucursales de esa entidad; cada salida va a la sucursal del pedido si es de la misma entidad que la del movimiento y, si no, a la del movimiento; el inventario sale de cada sucursal del movimiento, y un traslado lo saca del origen y lo pone en el destino (neto 0). Con una sola sucursal, y con el historial (todo en la principal), el asiento de la v4. Interna.';

create or replace function public.acct_generate_core(p_from date, p_to date, p_after text default null,
                                                     p_limit int default null)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max_errors constant int := 50;
  -- F-360: lo que ve Contabilidad cuando un origen falla por algo imprevisto.
  c_unexpected constant text := 'No se pudo generar el asiento de este origen (código %s): avisa al desarrollador.';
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
  -- D70 (F-290): un rol retirado (retired_at) no se exige.
  select string_agg(r.key, ', ' order by r.sort_order) into v_missing from public.ledger_roles r
   where r.retired_at is null
     and not exists (select 1 from public.ledger_role_accounts m where m.tenant_id = v_tenant and m.role = r.key);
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
      -- 6.1 B: los pagos de las reservas verificados o revisados en el rango.
      union select 'reservation_payment', p.id::text from public.reservation_payments p
        join public.reservations r on r.id = p.reservation_id
       where r.tenant_id = v_tenant
         and ((p.verified_at >= v_tf and p.verified_at < v_tt) or (p.created_at >= v_tf and p.created_at < v_tt))
      -- B11.5: las devoluciones del anticipo decididas y lo retenido en el rango.
      union select 'reservation_refund', q.id::text from public.reservation_refund_requests q
       where q.tenant_id = v_tenant and q.decided_at >= v_tf and q.decided_at < v_tt
      union select 'reservation_retained', r.id::text from public.reservations r
       where r.tenant_id = v_tenant and r.advance_retained_at >= v_tf and r.advance_retained_at < v_tt
      union select 'cash_movement', m.id::text from public.cash_movements m
       where m.tenant_id = v_tenant
         and ((m.created_at >= v_tf and m.created_at < v_tt) or (m.approved_at >= v_tf and m.approved_at < v_tt)
              or (m.rejected_at >= v_tf and m.rejected_at < v_tt))
      union select 'cash_close', s.id::text from public.cash_sessions s
       where s.tenant_id = v_tenant and s.status = 'closed' and s.closed_at >= v_tf and s.closed_at < v_tt
      union select 'purchase', p.id::text from public.purchases p
       where (p.purchased_at >= v_tf and p.purchased_at < v_tt) or (p.created_at >= v_tf and p.created_at < v_tt)
      union select 'expense', e.id::text || ':' || to_char(mo.m, 'YYYY-MM') from public.expenses e cross join months mo
       where e.scope = 'restaurante' and e.voided_at is null and e.start_date <= (mo.m + interval '1 month')::date - 1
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
      -- D117: uno por día y por entidad legal de la sucursal del movimiento
      -- (la de la principal conserva el id de siempre, la fecha); con los
      -- traslados.
      union select 'inventory_day', to_char(m.at at time zone 'America/Guayaquil', 'YYYY-MM-DD')
                   || case when mb.legal_entity_id is distinct from
                                (select pb.legal_entity_id from public.branches pb where pb.id = public.default_branch_id())
                           then ':' || mb.legal_entity_id::text else '' end
        from public.inventory_movements m
        join public.branches mb on mb.id = m.branch_id
       where m.tenant_id = v_tenant and m.kind in ('venta', 'merma', 'ajuste', 'devolucion', 'cortesia', 'traslado')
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
      -- Lo borrado (o la compra anulada, R6b-2, o el gasto fijo anulado, D70)
      -- que quedó en los libros se revierte con lo guardado.
      union select sp.source_type, sp.source_id from public.journal_source_postings sp
       where sp.tenant_id = v_tenant
         and ((sp.source_type = 'order' and not exists (select 1 from public.orders o where o.id = public.try_uuid(sp.source_id)))
              or (sp.source_type = 'driver_cost'
                  and not exists (select 1 from public.order_delivery d where d.order_id = public.try_uuid(sp.source_id)))
              or (sp.source_type = 'purchase'
                  and not exists (select 1 from public.purchases p where p.id = public.try_uuid(sp.source_id)
                                                                      and p.voided_at is null))
              or (sp.source_type = 'cash_movement'
                  and not exists (select 1 from public.cash_movements m where m.id = public.try_uuid(sp.source_id)))
              or (sp.source_type = 'expense'
                  and exists (select 1 from public.expenses x
                               where x.id = public.try_uuid(split_part(sp.source_id, ':', 1))
                                 and x.voided_at is not null)))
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
          -- F-360 (C6): el texto de Postgres no llega a Contabilidad. Un error
          -- propio (P0001) ya viene redactado para la persona y va tal cual;
          -- lo imprevisto lleva un texto propio con su código (sqlstate) y el
          -- detalle técnico va al registro del servidor, no a la respuesta.
          if sqlstate <> 'P0001' then
            raise warning 'acct_generate_core: % % falló: % / %', v_src.t, v_src.id, sqlstate, sqlerrm;
          end if;
          v_errors := v_errors || jsonb_build_object('source_type', v_src.t, 'source_id', v_src.id,
            'code', sqlstate,
            'message', case when sqlstate = 'P0001' then sqlerrm else format(c_unexpected, sqlstate) end);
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
comment on function public.acct_generate_core(date, date, text, int) is
  'G16b v10 (D117, sobre la v9 de 20261029330000, F-360): pasa a borradores los orígenes de un rango (lo usan acct_generate, acct_generate_scheduled y acct_before_close). Recorre también los gastos fijos anulados que quedaron en los libros (se revierten) y no exige los roles retirados (D70). Desde D117, el costo de ventas del día es un origen por día y por entidad legal de la sucursal del movimiento (la de la principal conserva la fecha como id) y cuenta los traslados. Cada error de errors[] lleva code (sqlstate) y un message propio cuando no es P0001; el sqlerrm va al registro del servidor. Interna.';

create or replace function public.acct_purchase_target(p_id uuid)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_p      public.purchases%rowtype;
  v_branch uuid := public.default_branch_id();
  v_entity uuid := (select b.legal_entity_id from public.branches b where b.id = public.default_branch_id());
  v_method text;
  v_class  uuid;
  v_key    text;
  v_lines  jsonb := '[]'::jsonb;
begin
  select * into v_p from public.purchases where id = p_id;
  -- R6b-2: una compra anulada es como una borrada: si quedó en los libros,
  -- acct_source_target la revierte con lo guardado.
  if not found or v_p.voided_at is not null then
    return null;
  end if;
  -- D117: la compra se asienta en su sucursal y en la entidad de esa sucursal.
  v_branch := coalesce(v_p.branch_id, public.default_branch_id());
  v_entity := (select b.legal_entity_id from public.branches b where b.id = v_branch);
  v_method := coalesce(
    (select sp.state->>'method' from public.journal_source_postings sp
       join public.journal_entries e on e.id = sp.entry_id and e.status = 'posted'
      where sp.source_type = 'purchase' and sp.source_id = p_id::text order by sp.revision limit 1),
    (select inventory_method from public.accounting_settings where tenant_id = public.current_tenant_id()),
    'periodic');
  v_class := public.acct_source_account('purchase', p_id);
  v_key := case when v_class is not null then 'account:' || v_class
                when v_method = 'perpetual' and v_p.inventory_item_id is not null then 'food_inventory'
                else 'cost_of_sales_food' end;
  if v_p.scope = 'restaurante' and coalesce(v_p.total, 0) > 0 then
    v_lines := jsonb_build_array(
      jsonb_build_object('key', v_key, 'branch_id', v_branch, 'amt', v_p.total),
      jsonb_build_object('key', 'purchases_clearing', 'branch_id', v_branch, 'amt', -v_p.total));
  end if;
  return jsonb_build_object('entity', v_entity, 'branch', v_branch, 'family', 'purchases', 'group', 'purchases:' || v_branch,
    'memo', 'Compras del restaurante del {date}',
    'date', (v_p.purchased_at at time zone 'America/Guayaquil')::date, 'change_date', null,
    'lines', v_lines,
    'state', jsonb_build_object('item', left(v_p.item_name, 140), 'total', v_p.total, 'method', v_method));
end $$;
revoke all on function public.acct_purchase_target(uuid) from public, anon, authenticated;
comment on function public.acct_purchase_target(uuid) is
  'G16b v3 (D117): el asiento de una compra del restaurante (al inventario con el método perpetuo y un insumo; si no, al costo de ventas; o a la cuenta que eligió contabilidad), contra compras por pagar, en la sucursal de la compra y en la entidad legal de esa sucursal (antes, siempre la principal). Una anulada no se asienta (acct_source_target revierte lo guardado). Interna.';
