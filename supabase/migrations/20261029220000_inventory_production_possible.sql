-- =====================================================================
-- «Producción posible» en Inventario (D48; F-307, pedido 5a del dueño) y
-- el mínimo efectivo en las compras sugeridas (F-322)
-- =====================================================================
-- El dueño (28-oct) sobre «Con el stock actual podrías generar…» de
-- Finanzas → Resumen: «quizá debería ir en stock… o quizá en los dos;
-- revisa dónde es más correcto». Esa cifra se calculaba en TypeScript
-- (stockProjection) como si todo el stock fuera de cada plato y sumaba:
-- con insumos compartidos contaba varias veces la misma papa (la prueba
-- esperaba 25 donde lo posible era 20), con el precio con IVA, sin recetas
-- de variante ni combo, y leía la carta con la RLS de quien miraba (el
-- dueño y Contabilidad veían cifras distintas). Ahora:
--
-- - inventory_production_possible(p_weeks): lo que se vendería con el stock
--   de hoy siguiendo la mezcla de ventas de las últimas p_weeks semanas (1 a
--   12; 8 por defecto), sin IVA. Cuando un insumo se acaba, los platos que lo
--   usan salen de la mezcla y los demás siguen en la misma proporción, hasta
--   que no quede ningún plato que se pueda preparar: cada porción es
--   alcanzable (la suma de lo que pide cada plato nunca pasa del stock) y no
--   depende de si quien quería un plato agotado pide otro o se va (eso solo
--   cambia cuándo se vende). La regla del plan (una sola vuelta, hasta el
--   primer insumo que se acaba, y el entero de k × reparto por plato) daba 0
--   con la base del dueño: 864 de las 2 352 porciones vendidas son de platos
--   que hoy no alcanzan para una porción (k = 0), y sin ellos Papas (0,40 kg)
--   alcanza para 6,2 porciones de la mezcla, menos de una por plato. En el §2
--   de la suite da lo mismo que la regla del plan; en el §1, una porción más
--   (la que todavía alcanza al redondear).
-- - inventory_coverage_rows v3 (F-322): la compra sugerida usa el mínimo
--   efectivo (el mayor entre el manual y la receta del plato × su objetivo,
--   de los platos activos: la regla de computedMinimums y effectiveMinimum de
--   lib/inventory-pure.ts, con la que Inventario colorea) y deja fuera los
--   insumos archivados y los platos ocultos. Marketing → Compras y el lote
--   semanal de Contenido salen de aquí.
--
-- Idempotente y no destructiva: dos create or replace con sus permisos; no
-- cambia datos.
-- =====================================================================

create or replace function public.inventory_production_possible(p_weeks integer default 8)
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
  if not (public.is_admin() or public.has_tenant_permission('inventory.view')
          or public.has_tenant_permission('inventory.manage')
          or public.has_tenant_permission('finance.view')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para ver la producción posible.');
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
   where b.id = public.default_branch_id();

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
                   case when i.archived_at is null then greatest(i.quantity, 0) else 0 end as qty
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
           (select min(floor(case when i.archived_at is null then greatest(coalesce(i.quantity, 0), 0) else 0 end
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
    select jsonb_build_object('id', i.id, 'name', i.name, 'unit', i.unit, 'quantity', i.quantity)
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

revoke all on function public.inventory_production_possible(integer) from public, anon, authenticated;
grant execute on function public.inventory_production_possible(integer) to authenticated;
comment on function public.inventory_production_possible(integer) is
  'D48 (F-307, pedido 5a): lo que se vendería con el stock de hoy siguiendo la mezcla de ventas de las últimas p_weeks semanas (1 a 12; 8; hasta ayer, por el día de la venta, sin canceladas), sin IVA (sri_tax_rate del local principal). Platos activos, sin archivar y con receta del plato; cada opción (plato, variante, combo) pide recipe_lines_for. Cuando un insumo se acaba, los platos que lo usan salen y los demás siguen en la misma proporción; sin ventas en la ventana, partes iguales. {ok, weeks, sample: {from, to, portions, unavailable_portions, fallback_equal_shares}, achievable: {portions, net}, first_to_run_out, days_covered, dishes: [{id, name, possible_alone, achievable, unit_price_net, net}]}. La guardia de inventory_valuation (is_admin, inventory.view, inventory.manage o finance.view); si no, forbidden.';

-- ---------------------------------------------------------------------
-- inventory_coverage_rows v3 (F-322): el mínimo efectivo y sin archivados.
-- ---------------------------------------------------------------------
create or replace function public.inventory_coverage_rows(p_weeks integer)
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
  used as (
    select (e.key)::uuid as item_id,
           (o.created_at at time zone 'America/Guayaquil')::date as day,
           public.try_numeric(e.value #>> '{}') as qty
      from public.orders o
      cross join cfg
      cross join lateral jsonb_each(coalesce(o.stock_consumed, '{}'::jsonb)) e
     where o.status <> 'cancelada'
       and o.stock_restored_at is null
       and (o.created_at at time zone 'America/Guayaquil')::date
           between cfg.today - cfg.weeks * 7 and cfg.today - 1
       and public.try_uuid(e.key) is not null
  ),
  per_item as (
    select u.item_id,
           sum(u.qty) as total,
           sum(u.qty) filter (where u.day >= cfg.today - 14) as last2,
           sum(u.qty) filter (where u.day between cfg.today - 28 and cfg.today - 15) as prev2,
           count(distinct u.day) as days_with_sales
      from used u cross join cfg
     group by u.item_id
  ),
  -- F-322: el mínimo que sale de los objetivos (la receta del plato × su
  -- objetivo, de los platos activos), como computedMinimums de
  -- lib/inventory-pure.ts; el efectivo es el mayor entre ese y el manual.
  computed as (
    select r.inventory_item_id as item_id, sum(r.quantity_needed * m.target_batch) as qty
      from public.recipes r
      join public.menu_items m on m.id = r.menu_item_id
     where m.is_active and m.archived_at is null and coalesce(m.target_batch, 0) > 0
       and r.variant_key is null and not r.is_combo
     group by r.inventory_item_id
  ),
  item as (
    select i.*, nullif(greatest(coalesce(i.min_quantity, 0), coalesce(c.qty, 0)), 0) as effective_min
      from public.inventory_items i
      left join computed c on c.item_id = i.id
     where i.archived_at is null
  )
  select i.id, i.name, i.unit, i.quantity, i.effective_min,
         round(coalesce(p.total, 0) / (cfg.weeks * 7), 3) as daily_demand,
         case when coalesce(p.total, 0) > 0
              then round(i.quantity / (p.total / (cfg.weeks * 7)), 1) end as coverage_days,
         cfg.lead, cfg.safety,
         greatest(0, round(
           coalesce(p.total, 0) / (cfg.weeks * 7) * (7 + cfg.lead + cfg.safety)
           + coalesce(i.effective_min, 0) - i.quantity, 3)) as suggested_qty,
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

revoke all on function public.inventory_coverage_rows(integer) from public, anon, authenticated;
comment on function public.inventory_coverage_rows(integer) is
  'H21; v3 (F-322, 20261029220000): la cobertura y la compra sugerida de cada insumo sin archivar, con la demanda de orders.stock_consumed (p_weeks de 1 a 12, hasta ayer). min_quantity es el mínimo efectivo: el mayor entre el manual y la receta del plato × su objetivo de los platos activos (la regla de Inventario, computedMinimums y effectiveMinimum); la compra sugerida lo completa. dishes: los platos activos que lo usan. Interna: la usan mkt_inventory_coverage y el lote semanal de la IA.';
