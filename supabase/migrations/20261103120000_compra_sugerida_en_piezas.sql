-- =====================================================================
-- La compra sugerida de lo que se cuenta por piezas es entera (D109;
-- revisión visual del 3-nov, hallazgo 55).
--
-- `inventory_coverage_rows` v3 (20261029220000:394) redondea la compra
-- sugerida a tres decimales para toda unidad. En la base del dueño (4-nov)
-- Marketing → Compras y Contenido decían «Comprar 59,571 unidad» de pan de
-- hamburguesa, «37,286 unidad» de gaseosa y «6,457 botella» de vino: nadie
-- compra 0,571 panes. La tabla (`mkt_inventory_coverage`), la lista de
-- Contenido (`purchase_recommendations`) y la frase de la IA
-- (`purchaseReason`, lib/ai/purchases.ts) salen de este mismo número.
--
-- Qué cambia: `inventory_coverage_rows` v4 = la v3 con un solo cambio, en
-- `suggested_qty`: si el insumo se cuenta por piezas (las unidades de
-- conteo de `lib/purchase-catalog.ts`: unidad, botella, paquete y
-- docena), lo que falta se redondea hacia arriba al entero (nunca queda
-- corto); lo que se pesa o se mide (kg, g, litro, ml u otra unidad), con
-- tres decimales, como antes. Se redondea a tres decimales antes del techo
-- para que el ruido de la división (6,00000000000000000002) no sume una
-- pieza. Lo que falta se calcula una vez (`lateral`); la cobertura, la
-- demanda, la tendencia, la confianza, el orden y los permisos no cambian.
--
-- Idempotente (create or replace, revoke y comment) y no destructiva: no
-- cambia datos; las compras ya guardadas de semanas pasadas conservan su
-- número. Se revierte volviendo a crear la v3 (20261029220000:394) en una
-- migración nueva.
-- =====================================================================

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
         -- D109: lo que se cuenta por piezas se compra entero y hacia arriba;
         -- lo que se pesa o se mide, con tres decimales, como antes.
         greatest(0, case
           when i.unit in ('unidad', 'botella', 'paquete', 'docena')
             then ceil(round(n.need, 3))
           else round(n.need, 3)
         end) as suggested_qty,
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
    -- Lo que falta para cubrir la semana, la reposición y el margen (v3).
    cross join lateral (
      select coalesce(p.total, 0) / (cfg.weeks * 7) * (7 + cfg.lead + cfg.safety)
             + coalesce(i.effective_min, 0) - i.quantity as need
    ) n
   order by suggested_qty desc, coverage_days nulls last, i.name;
$$;

revoke all on function public.inventory_coverage_rows(integer) from public, anon, authenticated;
comment on function public.inventory_coverage_rows(integer) is
  'H21; v4 (D109, 20261103120000): la cobertura y la compra sugerida de cada insumo sin archivar, con la demanda de orders.stock_consumed (p_weeks de 1 a 12, hasta ayer). min_quantity es el mínimo efectivo: el mayor entre el manual y la receta del plato × su objetivo de los platos activos (la regla de Inventario, computedMinimums y effectiveMinimum); la compra sugerida lo completa, entera hacia arriba si el insumo se cuenta por piezas (unidad, botella, paquete o docena) y con tres decimales si se pesa o se mide. dishes: los platos activos que lo usan. Interna: la usan mkt_inventory_coverage y el lote semanal de la IA.';
