-- =====================================================================
-- Sembrador · el mapa (D96; docs/43 §6, docs/15) · pruebas como postgres.
-- Siembra los últimos cien días (cruzan el plazo de contact_retention_days,
-- 90 por omisión), a la mitad del volumen y sin libros ni activos, con
-- sembrar-operacion.sql en una transacción que se deshace, y comprueba que
-- lo sembrado se ve en Marketing como lo dejaría la app:
-- 1) cada domicilio tiene su punto a la distancia sembrada, su sector y su
--    celda, los que da delivery_location_info (la regla de la app, no una
--    copia), en sectores activos; y (1e) el giro de 90° cuando un rumbo cae
--    fuera de ellos, con pg_temp.sem_delivery_point llamada directo;
-- 2) la privacidad: las coordenadas solo dentro del plazo, con
--    coords_cleared_at en lo más viejo (la misma clear_old_delivery_coords
--    del job delivery-coords-daily, que después ya no tiene nada que quitar);
-- 3) un teléfono de prueba por cliente de fantasía (0900002 y tres cifras),
--    uno a uno con su nombre, también en las reservas y sus cuentas;
-- 4) Marketing → Sectores (mkt_zone_stats, como el dueño) muestra sectores
--    con k pedidos de k personas, la vista del mapa cuenta lo sembrado y la
--    respuesta no trae teléfonos ni datos de un pedido.
-- En la CI ni la sucursal ni el negocio tienen coordenadas (supabase/seed.sql
-- no las pone): la prueba le pone a la sucursal principal un punto de
-- Carcelén (el primero de lib/demo/locations.ts) dentro de su transacción.
-- Sin \gset: el actor de la siembra es pg_temp.sem_uuid('actor').
-- =====================================================================
\set ON_ERROR_STOP on
\ir sembrar-operacion.sql

begin;
-- La base local del dueño puede tener su lote en estas fechas: se saca antes,
-- dentro de esta transacción (como verificar-sembrador-tickets.sql §10), para
-- que el mapa cuente solo lo de la prueba.
select pg_temp.sem_borrar() is not null as lote_anterior_fuera
 where exists (select 1 from public.app_settings where key = 'demo_operacion_lote');
update public.branches b set lat = -0.0850, lng = -78.4750
 where b.is_default and b.lat is null and b.lng is null
   and not exists (select 1 from public.business_profile p
                    where p.tenant_id = b.tenant_id and p.lat is not null and p.lng is not null);
select pg_temp.sembrar(jsonb_build_object(
  'desde', ((now() at time zone 'America/Guayaquil')::date - 100)::text,
  'hasta', ((now() at time zone 'America/Guayaquil')::date)::text,
  'semilla', 'suite-mapa', 'actor', pg_temp.sem_suite_preparar(),
  'escala', 0.5, 'libros', false, 'activos', false)) is not null as sembrado;

-- 1) Cada domicilio con su punto, su sector y su celda (la regla de la app)
do $$
declare
  -- Lo que se aleja el punto guardado (4 decimales, ~11 m) de la distancia sembrada.
  c_tolerance_km constant numeric := 0.05;
  c_min_deliveries constant int := 30;
  c_min_zones constant int := 3;
  v_n     int := (select count(*) from public.order_delivery d join sem_order s on s.id = d.order_id);
  v_bad   int;
  v_zones int;
begin
  if v_n < c_min_deliveries then
    raise exception 'FALLA §1a: cien días a la mitad dan al menos % domicilios (dieron %)', c_min_deliveries, v_n;
  end if;
  select count(*) into v_bad
    from public.order_delivery d
    join sem_order s on s.id = d.order_id
    left join public.delivery_zones z on z.id = d.zone_id
   where d.zone_id is null or d.cell_id is null or d.source is distinct from 'pin'
      or not coalesce(z.active, false) or d.distance_km is distinct from s.km
      or (d.lat is not null
          and (public.delivery_location_info(d.lat, d.lng)->>'zone_id' is distinct from d.zone_id::text
               or public.delivery_location_info(d.lat, d.lng)->>'cell_id' is distinct from d.cell_id));
  if v_bad > 0 then
    raise exception 'FALLA §1b: % domicilios sin su sector activo, su celda, el origen «pin», la distancia sembrada o con otro sector que el de delivery_location_info', v_bad;
  end if;
  select count(*) into v_bad
    from public.order_delivery d
    join sem_order s on s.id = d.order_id
    cross join lateral (select coalesce(b.lat, p.lat) as lat, coalesce(b.lng, p.lng) as lng
                          from public.branches b
                          left join public.business_profile p on p.tenant_id = b.tenant_id
                         where b.id = pg_temp.sem_uuid('branch')) o
   where d.lat is not null
     and abs(extensions.st_distance(
               extensions.st_setsrid(extensions.st_makepoint(d.lng::float8, d.lat::float8), 4326)::extensions.geography,
               extensions.st_setsrid(extensions.st_makepoint(o.lng::float8, o.lat::float8), 4326)::extensions.geography)::numeric
             / 1000 - s.km) > c_tolerance_km;
  if v_bad > 0 then
    raise exception 'FALLA §1c: % puntos no están a la distancia sembrada desde la sucursal', v_bad;
  end if;
  select count(distinct d.zone_id) into v_zones from public.order_delivery d join sem_order s on s.id = d.order_id;
  if v_zones < c_min_zones then
    raise exception 'FALLA §1d: los domicilios caen en al menos % sectores (cayeron en %)', c_min_zones, v_zones;
  end if;
  raise notice 'OK §1: % domicilios en % sectores, con la regla de la app', v_n, v_zones;
end $$;

-- 1e) El giro: si el rumbo de un domicilio cae fuera de los sectores
-- activos, el punto gira de a 90° (hasta cuatro rumbos) y, si ninguno cae,
-- va sin punto. Desde la sucursal, a las distancias de la siembra, el primer
-- rumbo siempre cae en un sector (por eso §1 no lo ejercita); aquí, a
-- distancias que salen del Distrito, pg_temp.sem_delivery_point se llama
-- directo y cada respuesta se compara con delivery_location_info de cada rumbo.
do $$
declare
  c_tries      constant int := 4;
  c_turn_deg   constant int := 90;
  c_full_deg   constant int := 360;
  c_half_deg   constant int := 180;
  c_m_per_km   constant numeric := 1000;
  c_srid       constant int := 4326;
  -- Los decimales que guarda el sembrador: ~11 m, menos de 0,1° de rumbo a 20 km o más.
  c_decimals   constant int := 4;
  c_tol_deg    constant numeric := 0.5;
  c_tol_km     constant numeric := 0.05;
  -- Lejos de todo el Distrito (mide unos 70 km de lado): ningún rumbo cae.
  c_far_km     constant numeric := 150;
  c_keys       constant int := 30;
  c_kms        constant numeric[] := array[20, 25, 30, 35, 40, 45];
  v_origin extensions.geography;
  v_pt     extensions.geometry;
  v_km     numeric;
  v_n      int;
  v_key    text;
  v_az     int;
  v_hit    int;
  v_k      int;
  v_got    record;
  v_info   jsonb;
  v_off    numeric;
  v_turned int := 0;
  v_first  int := 0;
  v_none   int := 0;
  v_bad    int := 0;
begin
  select extensions.st_setsrid(extensions.st_makepoint(coalesce(b.lng, p.lng)::float8, coalesce(b.lat, p.lat)::float8), c_srid)::extensions.geography
    into v_origin
    from public.branches b left join public.business_profile p on p.tenant_id = b.tenant_id
   where b.id = pg_temp.sem_uuid('branch');
  foreach v_km in array c_kms || c_far_km loop
    for v_n in 1 .. c_keys loop
      v_key := 'suite-giro|' || v_n;
      v_az := pg_temp.sem_int(v_key || '|rumbo', 0, c_full_deg - 1);
      -- El primer rumbo (de los cuatro) que cae en un sector activo, o null.
      v_hit := null;
      for v_k in 0 .. c_tries - 1 loop
        v_pt := extensions.st_project(v_origin, (v_km * c_m_per_km)::float8,
                  radians(((v_az + c_turn_deg * v_k) % c_full_deg)::float8))::extensions.geometry;
        v_info := public.delivery_location_info(round(extensions.st_y(v_pt)::numeric, c_decimals),
                                                round(extensions.st_x(v_pt)::numeric, c_decimals));
        if v_info->>'ok' = 'true' then
          v_hit := v_k;
          exit;
        end if;
      end loop;
      select * into v_got from pg_temp.sem_delivery_point(v_key, v_km);
      if v_hit is null then
        v_none := v_none + 1;
        if v_got.lat is not null or v_got.lng is not null or v_got.zone_id is not null or v_got.cell_id is not null then
          v_bad := v_bad + 1;
          raise notice 'FALLA §1e: % a % km: ningún rumbo cae en un sector y aun así hay punto', v_key, v_km;
        end if;
        continue;
      end if;
      if v_hit = 0 then v_first := v_first + 1; else v_turned := v_turned + 1; end if;
      v_info := null;
      v_off := null;
      if v_got.lat is not null then
        v_info := public.delivery_location_info(v_got.lat, v_got.lng);
        v_pt := extensions.st_setsrid(extensions.st_makepoint(v_got.lng::float8, v_got.lat::float8), c_srid);
        -- Lo que se aparta su rumbo del esperado (az + 90° por cada giro), en (-180°, 180°].
        v_off := mod(degrees(extensions.st_azimuth(v_origin, v_pt::extensions.geography))::numeric
                     - ((v_az + c_turn_deg * v_hit) % c_full_deg) + c_full_deg + c_half_deg, c_full_deg) - c_half_deg;
      end if;
      if v_got.lat is null
         or v_info->>'zone_id' is distinct from v_got.zone_id::text
         or v_info->>'cell_id' is distinct from v_got.cell_id
         or abs(extensions.st_distance(v_origin, v_pt::extensions.geography)::numeric / c_m_per_km - v_km) > c_tol_km
         or abs(v_off) > c_tol_deg then
        v_bad := v_bad + 1;
        raise notice 'FALLA §1e: % a % km: se esperaba el rumbo % (giro %) con su sector; dio %', v_key, v_km,
          (v_az + c_turn_deg * v_hit) % c_full_deg, v_hit, row_to_json(v_got);
      end if;
    end loop;
  end loop;
  if v_bad > 0 then
    raise exception 'FALLA §1e: % puntos no son el primer rumbo (de a 90°) que cae en un sector activo, o tienen punto sin ninguno', v_bad;
  end if;
  if v_turned = 0 or v_none = 0 then
    raise exception 'FALLA §1e: los casos no ejercitan el giro (% con giro, % sin punto, % al primer rumbo)', v_turned, v_none, v_first;
  end if;
  raise notice 'OK §1e: % con giro, % al primer rumbo, % sin punto', v_turned, v_first, v_none;
end $$;

-- 2) Las coordenadas solo dentro del plazo (la regla del job)
do $$
declare
  v_days  int := coalesce(public.try_int((select value #>> '{}' from public.app_settings
                                           where key = 'contact_retention_days')), 90);
  v_since timestamptz := now() - make_interval(days => v_days);
  v_old   int;
  v_new   int;
  v_bad   int;
  v_again int;
begin
  select count(*) filter (where o.created_at < v_since), count(*) filter (where o.created_at >= v_since)
    into v_old, v_new
    from public.order_delivery d join sem_order s on s.id = d.order_id join public.orders o on o.id = d.order_id;
  if v_old = 0 or v_new = 0 then
    raise exception 'FALLA §2a: el rango cruza el plazo de % días (% domicilios de antes, % de después)', v_days, v_old, v_new;
  end if;
  select count(*) into v_bad
    from public.order_delivery d join sem_order s on s.id = d.order_id join public.orders o on o.id = d.order_id
   where (o.created_at < v_since and (d.lat is not null or d.lng is not null or d.coords_cleared_at is null))
      or (o.created_at >= v_since and (d.lat is null or d.lng is null or d.coords_cleared_at is not null));
  if v_bad > 0 then
    raise exception 'FALLA §2b: % domicilios con coordenadas fuera del plazo, o sin ellas dentro', v_bad;
  end if;
  v_again := public.clear_old_delivery_coords();
  if v_again <> 0 then
    raise exception 'FALLA §2c: después de sembrar, el job todavía quita % coordenadas', v_again;
  end if;
  raise notice 'OK §2: % con coordenadas, % ya sin ellas (plazo de % días)', v_new, v_old, v_days;
end $$;

-- 3) Un teléfono de prueba por cliente, uno a uno con su nombre
do $$
declare
  c_min_phones constant int := 3;
  v_bad    int;
  v_phones int;
begin
  -- Los domicilios, lo de la web y las cuentas de una reserva llevan teléfono; la mesa, no.
  select count(*) into v_bad
    from public.orders o join sem_order s on s.id = o.id
   where (o.customer_phone is null) = (o.order_type in ('domicilio', 'reserva') or o.channel = 'web');
  if v_bad > 0 then
    raise exception 'FALLA §3a: % pedidos sin el teléfono que deja la app (o una mesa con teléfono)', v_bad;
  end if;
  with pairs as (
    select o.customer_name as name, o.customer_phone as phone
      from public.orders o join sem_order s on s.id = o.id where o.customer_phone is not null
    union all
    select r.holder_name, r.holder_phone from public.reservations r join sem_res s on s.id = r.id)
  select (select count(*) from pairs where phone is null or phone !~ '^0900002[0-9]{3}$')
       + (select count(*) from (select name from pairs group by name having count(distinct phone) > 1) x)
       + (select count(*) from (select phone from pairs group by phone having count(distinct name) > 1) y)
    into v_bad;
  if v_bad > 0 then
    raise exception 'FALLA §3b: % teléfonos que no son 0900002NNN o no van uno a uno con su cliente (pedidos y reservas)', v_bad;
  end if;
  select count(distinct o.customer_phone) into v_phones
    from public.orders o join sem_order s on s.id = o.id where o.order_type = 'domicilio';
  if v_phones < c_min_phones then
    raise exception 'FALLA §3c: los domicilios son de al menos % personas distintas (fueron %)', c_min_phones, v_phones;
  end if;
  raise notice 'OK §3: % teléfonos de prueba distintos en los domicilios', v_phones;
end $$;

-- 4) Marketing → Sectores, como el dueño
do $$
declare
  c_k_floor constant int := 3;
  v_from date := pg_temp.sem_date('desde');
  v_to   date := pg_temp.sem_date('fin');
  v_k    int := greatest(coalesce(public.try_int((select value #>> '{}' from public.app_settings
                                                   where key = 'mkt_k_min')), c_k_floor), c_k_floor);
  v_r    jsonb;
  v_view int;
  v_live int;
  v_mine int;
  v_zones int;
begin
  perform pg_temp.sem_as(pg_temp.sem_uuid('actor'));
  v_r := public.mkt_zone_stats(v_from::text, v_to::text);
  if v_r->>'ok' is distinct from 'true' or (v_r->>'k')::int is distinct from v_k
     or jsonb_array_length(coalesce(v_r->'data', '[]'::jsonb)) = 0
     or exists (select 1 from jsonb_array_elements(v_r->'data') e where (e->>'orders')::int < v_k) then
    raise exception 'FALLA §4a: el mapa muestra sectores con al menos % pedidos de % personas: %', v_k, v_k, v_r;
  end if;
  -- La vista del mapa se refrescó con lo sembrado: cuenta los domicilios vivos con sector del rango.
  select coalesce(sum(z.orders), 0), count(distinct z.zone_id) into v_view, v_zones
    from public.zone_daily_stats z
   where z.tenant_id = public.current_tenant_id() and z.day between v_from and v_to;
  select count(*) into v_live
    from public.order_delivery d join public.orders o on o.id = d.order_id
   where d.zone_id is not null and o.status <> 'cancelada'
     and pg_temp.sem_local(o.created_at) between v_from and v_to;
  select count(*) into v_mine
    from public.order_delivery d join public.orders o on o.id = d.order_id join sem_order s on s.id = o.id
   where d.zone_id is not null and o.status <> 'cancelada';
  if v_view <> v_live or v_mine = 0 or v_mine > v_view
     or jsonb_array_length(v_r->'data') + (v_r->>'hidden')::int <> v_zones then
    raise exception 'FALLA §4b: la vista del mapa (% pedidos en % sectores) no cuenta los % domicilios vivos con sector (% sembrados): %',
      v_view, v_zones, v_live, v_mine, v_r;
  end if;
  -- Nunca datos de una persona ni de un pedido (D11).
  if v_r::text ~ '"(customer_phone|customer_name|customer_id|phone|order_id|address|lat|lng|cell_id)":'
     or position('0900002' in v_r::text) > 0 then
    raise exception 'FALLA §4c: la respuesta del mapa trae datos de una persona o de un pedido: %', v_r;
  end if;
  perform pg_temp.sem_as(null);
  raise notice 'OK §4: % sectores en el mapa (% ocultos), k = %', jsonb_array_length(v_r->'data'), v_r->>'hidden', v_k;
end $$;
rollback;
