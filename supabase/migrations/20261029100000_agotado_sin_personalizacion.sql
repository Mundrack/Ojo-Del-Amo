-- =====================================================================
-- «Agotado» con la personalización apagada (F-252, 29-oct).
--
-- menu_portions_available() (20261028020000, F-244) le resta a cada insumo
-- lo que la caja puede quitar («sin …», H28) para no agotar nunca lo que
-- create_order aceptaría. Pero create_order solo acepta cambios de
-- ingredientes con el módulo de personalización encendido
-- (is_module_enabled('module_personalizacion')); apagado, cualquier «sin …»
-- es invalid_modifier. Con el módulo apagado y sin stock de un ingrediente
-- que se puede quitar, el panel mostraba el plato con porciones y no se
-- podía pedir: con ese ingrediente, out_of_stock; sin él, invalid_modifier.
-- Lo encontró el ci:local del 29-oct sobre una base nueva (la semilla trae
-- el módulo apagado; la base del dueño lo tiene encendido).
--
-- Arreglo: lo que se puede quitar solo se resta con el módulo encendido, la
-- misma condición de create_order. Lo demás no cambia (v2 de la función).
--
-- Idempotente (create or replace) y no destructiva.
-- =====================================================================

create or replace function public.menu_portions_available()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  v_portions   jsonb;
  -- F-252: «sin …» solo existe con la personalización encendida (create_order).
  v_can_remove boolean := public.is_module_enabled('module_personalizacion');
begin
  -- El mismo control del personal que usa create_order (G03).
  if not (public.is_admin() or public.has_permission('orders.create')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para ver lo que queda de cada plato.');
  end if;

  with dishes as (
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
                         where v_can_remove
                           and c.menu_item_id = o.id and c.inventory_item_id = g.iid
                           and c.is_active and c.removable and c.default_included
                           and c.quantity_needed > 0) rm on true) n
              left join public.inventory_items i on i.id = n.iid
             where n.needed > 0) as portions
      from options o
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
  'Platos agotados al elegir (28-oct; v2 29-oct, F-252): para el personal que registra pedidos (is_admin() o orders.create, el control de create_order), las porciones enteras que alcanzan ahora de cada plato activo, sin archivar y con receta: {ok, portions: {<menu_item_id>: {base, combo?, variants?: {<clave>: {base, combo?}}}}}. Cada porción es el mínimo, sobre los insumos de su receta (recipe_lines_for con menu_variant_key, la misma regla de create_order), de floor(cantidad / necesidad), descontando lo que la caja puede quitar («sin …», H28) solo con el módulo de personalización encendido, como create_order, para no agotar nunca lo que create_order aceptaría; null = sin límite. Solo informa: create_order sigue decidiendo al guardar. anon no la ejecuta; el resto recibe forbidden.';
