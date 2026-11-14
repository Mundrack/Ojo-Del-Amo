-- =====================================================================
-- «Agotado» en la carta de la web y el plazo del permiso de salud desde
-- la base (F-244 parte web y F-338; revisión E5 del 29-oct).
--
-- F-244 (web): «Nueva orden» del panel ya marca «Agotado» con
-- menu_portions_available() (20261028020000; v2 20261029100000, F-252),
-- pero esa función es solo del personal: en /pedido el cliente elegía un
-- plato sin stock y se enteraba al confirmar (out_of_stock). La carta de la
-- web está en la caché de Next (menu-loader.ts), así que el sí o no se lee
-- en el navegador, con una función para anon que no da cantidades.
--
-- Para no escribir la regla dos veces (B12, CLAUDE.md), las porciones por
-- opción salen de una interna nueva, menu_portions_compute(), con los CTE de
-- la v2 tal cual (la receta de create_order con recipe_lines_for y
-- menu_variant_key; lo que la caja puede quitar solo con la
-- personalización encendida, F-252). La leen:
--   · menu_portions_available() v3: el mismo control (is_admin() o
--     orders.create), la misma agregación y la misma salida que la v2;
--   · menu_sold_out() (nueva, anon y authenticated): los ids de los platos
--     cuyas opciones sin combo dan todas 0 porciones (el criterio de
--     dishSoldOut en lib/menu-portions-pure.ts), sin cantidades y con el
--     tope por IP de delivery_zone_for (60 por minuto) para el público.
--
-- F-338: la casilla del permiso de salud de la web decía los días de una
-- constante (CONTACT_RETENTION_DAYS = 90) y no el plazo de Configuración →
-- Datos. get_guided_config() v2 suma contact_retention_days, con la misma
-- expresión de get_public_business_profile (90 si no hay ajuste).
--
-- Solo informan: create_order no cambia y sigue decidiendo al guardar.
-- Idempotente (create or replace) y no destructiva.
-- =====================================================================

-- 1) La regla, una sola vez (interna) ------------------------------------
create or replace function public.menu_portions_compute()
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
           (select min(floor(greatest(coalesce(i.quantity, 0), 0) / n.needed))::bigint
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
             where n.needed > 0) as portions
      from options o
  )
  select id, variant_key, combo, portions from counted;
$fn$;

revoke all on function public.menu_portions_compute() from public, anon, authenticated;

comment on function public.menu_portions_compute() is
  'Interna (F-244 web, 29-oct): las porciones enteras que alcanzan ahora de cada opción (plato activo, sin archivar y con receta; sin variante o con cada variante con clave; sin combo y, si el plato lo tiene, en combo), con la regla de create_order: recipe_lines_for con menu_variant_key, sumando por insumo, descontando lo que la caja puede quitar («sin …») solo con la personalización encendida (F-252). null = sin límite. La leen menu_portions_available (el panel) y menu_sold_out (la web): una sola regla.';

-- 2) El panel: la misma salida, desde la interna (v3) ---------------------
create or replace function public.menu_portions_available()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  v_portions jsonb;
begin
  -- El mismo control del personal que usa create_order (G03).
  if not (public.is_admin() or public.has_permission('orders.create')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para ver lo que queda de cada plato.');
  end if;

  -- F-244 web: las porciones por opción salen de menu_portions_compute(),
  -- la misma regla que lee menu_sold_out().
  with counted as (
    select p.menu_item_id as id, p.variant_key, p.combo, p.portions
      from public.menu_portions_compute() p
  ),
  -- Una opción es {base, combo?}: sin combo y en combo.
  per_option as (
    select id, variant_key,
           jsonb_build_object('base', max(portions) filter (where not combo))
             || case when bool_or(combo)
                     then jsonb_build_object('combo', max(portions) filter (where combo))
                     else '{}'::jsonb end as entry
      from counted
     group by id, variant_key
  )
  -- Sin variantes, el plato no lleva la clave `variants`.
  select coalesce(jsonb_object_agg(b.id::text, b.entry || coalesce(
           (select case when count(*) > 0
                        then jsonb_build_object('variants', jsonb_object_agg(v.variant_key, v.entry)) end
              from per_option v
             where v.id = b.id and v.variant_key is not null), '{}'::jsonb)), '{}'::jsonb)
    into v_portions
    from per_option b
   where b.variant_key is null;

  return jsonb_build_object('ok', true, 'portions', v_portions);
end;
$fn$;

revoke all on function public.menu_portions_available() from public, anon;
grant execute on function public.menu_portions_available() to authenticated;

comment on function public.menu_portions_available() is
  'Platos agotados al elegir (28-oct; v2 29-oct, F-252; v3 29-oct, F-244 web): para el personal que registra pedidos (is_admin() o orders.create, el control de create_order), las porciones enteras que alcanzan ahora de cada plato activo, sin archivar y con receta: {ok, portions: {<menu_item_id>: {base, combo?, variants?: {<clave>: {base, combo?}}}}}. Las porciones salen de menu_portions_compute(), la regla de create_order que también lee menu_sold_out (la web): recipe_lines_for con menu_variant_key, descontando lo que la caja puede quitar («sin …», H28) solo con el módulo de personalización encendido; null = sin límite. Solo informa: create_order sigue decidiendo al guardar. anon no la ejecuta; el resto recibe forbidden.';

-- 3) La web: sí o no por plato, sin cantidades ----------------------------
create or replace function public.menu_sold_out()
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_ids jsonb;
begin
  -- El tope por IP del mapa (delivery_zone_for): la carta la lee el público.
  if not public.is_admin() and public.rate_limit_hit('sold_out_ip_min', public.client_ip(), 60, 60) then
    return jsonb_build_object('ok', false, 'error', 'rate_limited',
      'message', 'Has hecho demasiadas consultas seguidas. Espera un minuto.');
  end if;

  -- Agotado = ninguna opción sin combo da una porción (dishSoldOut de
  -- lib/menu-portions-pure.ts): con variantes, todas en 0; sin variantes,
  -- la del plato en 0. null (sin receta para esa opción) no agota.
  with c as (
    select p.menu_item_id, p.variant_key, p.portions
      from public.menu_portions_compute() p
     where not p.combo
  ),
  d as (
    select c.menu_item_id, bool_or(c.variant_key is not null) as has_variants
      from c
     group by c.menu_item_id
  )
  select coalesce(jsonb_agg(x.menu_item_id order by x.menu_item_id), '[]'::jsonb)
    into v_ids
    from (select c.menu_item_id
            from c
            join d on d.menu_item_id = c.menu_item_id
           where d.has_variants = (c.variant_key is not null)
           group by c.menu_item_id
          having bool_and(coalesce(c.portions, 1) = 0)) x;

  return jsonb_build_object('ok', true, 'sold_out', v_ids);
end;
$fn$;

revoke all on function public.menu_sold_out() from public;
grant execute on function public.menu_sold_out() to anon, authenticated;

comment on function public.menu_sold_out() is
  'F-244 web (29-oct): {ok, sold_out: [<menu_item_id>…]}, los platos activos con receta que ahora no dan ni una porción en ninguna de sus opciones sin combo (con variantes, todas en 0), con la regla de menu_portions_compute (la de create_order y F-252). Sin cantidades. Solo informa: la carta de la web lo marca «Agotado» y create_order decide al guardar. Tope de 60 lecturas por minuto por IP para quien no es el dueño (rate_limited), como delivery_zone_for.';

-- 4) La configuración pública del pedido guiado, con el plazo (v2) --------
create or replace function public.get_guided_config()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'ok', true,
    'branches', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', b.id, 'name', b.name, 'address', b.address,
               'table_count', b.table_count, 'is_default', b.is_default)
             order by b.is_default desc, b.name)
        from public.branches b
       where b.tenant_id = public.current_tenant_id()
         and b.status = 'active' and b.web_orders), '[]'::jsonb),
    'specials_min_people', coalesce((
      select public.try_int(value #>> '{}') from public.app_settings
       where key = 'reservation_specials_min_people'), 20),
    -- F-338: el plazo que dice el permiso de salud (Configuración → Datos),
    -- la misma expresión de get_public_business_profile.
    'contact_retention_days', coalesce((
      select public.try_int(value #>> '{}') from public.app_settings
       where key = 'contact_retention_days'), 90)
  )
$$;

revoke all on function public.get_guided_config() from public;
grant execute on function public.get_guided_config() to anon, authenticated;

comment on function public.get_guided_config() is
  '6.1: lo público del pedido guiado (sucursales con web_orders y sus mesas, y reservation_specials_min_people). Desde F-338 (29-oct), también contact_retention_days, el plazo de Configuración → Datos que dice el permiso de salud de la web y del panel (90 sin ajuste, como get_public_business_profile). Solo lectura.';
