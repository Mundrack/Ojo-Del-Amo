-- =====================================================================
-- Relleno de una sola vez (D96): el punto, el sector y la celda de cada
-- domicilio sembrado, para una base sembrada ANTES del lote 2b (el
-- sembrador de entonces no los ponía). Idempotente: solo toca domicilios
-- sembrados (client_ref de300000-d3a0-4000-9000-…) que siguen sin sector.
-- Aplicado en la base local del dueño el 3-nov-2026, con el respaldo
-- herramientas-claude/respaldos-local/2026-11-03-1458 antes: NO se corre
-- otra vez. Solo local (R6: el sembrador no existe en producción); nunca
-- contra producción. Desde el lote 2b el sembrador lo hace al sembrar y
-- `npm run demo:operacion -- --rehacer` no lo necesita (docs/08). Lo que
-- sigue es la copia textual de lo que se aplicó.
-- =====================================================================
-- 3-nov: Marketing → Sectores sale vacío porque los domicilios sembrados
-- (client_ref de300000-d3a0-4000-9000-…, sembrar-operacion.sql) no tienen
-- sector: el sembrador escribe la distancia pero no el punto. Este relleno,
-- idempotente, solo toca domicilios SEMBRADOS sin sector:
--   - el punto queda a la distancia sembrada desde su sucursal, con un rumbo
--     fijo por pedido (md5 del id); si cae fuera de los sectores activos,
--     prueba girando 90°, 180° y 270°;
--   - el sector es el de delivery_zones que lo contiene, y la celda de 0,005°
--     se arma como en delivery_location_info;
--   - las coordenadas quedan solo en los pedidos de los últimos
--     contact_retention_days días; los más viejos quedan como los deja el job
--     delivery-coords-daily (sin coordenadas, con coords_cleared_at).
-- Después se refresca zone_daily_stats (fuera de la transacción).
-- Respaldo antes: herramientas-claude/respaldos-local/2026-11-03-1458.
\set ON_ERROR_STOP on
begin;

create temp table rel on commit drop as
with base as (
  select d.order_id, d.tenant_id, o.created_at, d.distance_km,
         st_setsrid(st_makepoint(br.lng::float8, br.lat::float8), 4326)::geography as origen,
         (('x' || substr(md5(d.order_id::text || '|rumbo'), 1, 8))::bit(32)::bigint % 360)::int as az0
    from public.order_delivery d
    join public.orders o on o.id = d.order_id
    join public.branches br on br.id = o.branch_id
   where d.zone_id is null
     and o.client_ref::text like 'de300000-d3a0-4000-9000-%'
     and d.distance_km is not null
     and br.lat is not null and br.lng is not null
),
cand as (
  select b.order_id, b.tenant_id, b.created_at, k.intento,
         st_project(b.origen, (b.distance_km * 1000)::float8,
                    radians(((b.az0 + k.intento * 90) % 360)::float8))::geometry as pt
    from base b
    cross join generate_series(0, 3) as k(intento)
)
select distinct on (c.order_id) c.order_id, c.created_at, c.pt, z.id as zone_id
  from cand c
  join public.delivery_zones z
    on z.tenant_id = c.tenant_id and z.active and st_contains(z.geom, c.pt)
 order by c.order_id, c.intento;

select count(*) as con_sector from rel;

update public.order_delivery d
   set zone_id = r.zone_id,
       cell_id = to_char(st_y(st_snaptogrid(r.pt, 0.005)), 'FM990.000') || ','
                 || to_char(st_x(st_snaptogrid(r.pt, 0.005)), 'FM990.000'),
       source = 'pin',
       lat = case when r.created_at >= now() - make_interval(days => s.dias)
                  then round(st_y(r.pt)::numeric, 4) end,
       lng = case when r.created_at >= now() - make_interval(days => s.dias)
                  then round(st_x(r.pt)::numeric, 4) end,
       coords_cleared_at = case when r.created_at < now() - make_interval(days => s.dias)
                                then now() end
  from rel r,
       (select coalesce(public.try_int((select value #>> '{}' from public.app_settings
                                        where key = 'contact_retention_days')), 90) as dias) s
 where r.order_id = d.order_id and d.zone_id is null;

select z.name, count(*) as domicilios
  from public.order_delivery d join public.delivery_zones z on z.id = d.zone_id
 group by z.name order by 2 desc, 1;

select count(*) as total, count(zone_id) as con_sector, count(lat) as con_coordenadas,
       count(coords_cleared_at) as coordenadas_retiradas
  from public.order_delivery;
commit;
