-- =====================================================================
-- H15a · Ubicación de entrega en la base (docs/21 H15a, docs/15, R11)
-- Expand: extensión, dos tablas, funciones nuevas y una versión nueva de
-- create_order y export_my_data. Idempotente y no destructiva.
--
-- 1) PostGIS en el esquema `extensions` (Supabase).
-- 2) delivery_zones: las parroquias del DMQ (DR18), cargadas por la
--    migración de datos 20261011060100 (OpenStreetMap, ODbL). Solo el admin
--    las lee por REST; nadie las escribe por REST.
-- 3) order_delivery: una fila por pedido a domicilio con ubicación: lat y
--    lng redondeadas a 4 decimales (~11 m), origen, precisión, zona, celda
--    (~550 m) y distancia al local (si el dueño cargó el pin del local en
--    Configuración → Negocio). RLS: el admin y el titular leen; nadie
--    escribe por REST (la escribe create_order).
-- 4) delivery_location_info (interna): valida el punto, asigna la zona con
--    ST_Contains (o la más cercana a menos de 30 m, por los bordes
--    simplificados), la celda con ST_SnapToGrid y la distancia.
--    delivery_zone_for (pública): lo mismo para el mapa del checkout (H15b),
--    detrás de module_mapa y con límite de intentos por IP.
-- 5) create_order acepta p_order.location {lat, lng, source, accuracy_m}
--    solo en domicilio y con module_mapa encendido; con el módulo apagado
--    lo ignora (compatible con el código desplegado). Errores nuevos:
--    invalid_location y out_of_coverage.
-- 6) Conservación (H14, plazo de contacto): un job diario de pg_cron borra
--    las coordenadas pasados `contact_retention_days` (90) y deja zona y
--    celda; un trigger las borra en cuanto el pedido se anonimiza
--    (anonymize_old_orders y delete_my_account); export_my_data las incluye.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) PostGIS
-- ---------------------------------------------------------------------
create extension if not exists postgis with schema extensions;

-- ---------------------------------------------------------------------
-- 2) delivery_zones · sectores de la ciudad (DR18: parroquias del DMQ)
-- ---------------------------------------------------------------------
create table if not exists public.delivery_zones (
  id         uuid primary key default gen_random_uuid(),
  tenant_id  uuid not null default public.current_tenant_id()
             references public.tenants(id) on delete cascade,
  code       text not null check (code ~ '^relation/[0-9]{1,15}$'),
  name       text not null check (char_length(name) between 1 and 80),
  kind       text not null check (kind in ('urbana', 'rural')),
  -- Cobertura: una zona inactiva rechaza pedidos con ubicación.
  active     boolean not null default true,
  source     text not null default 'OpenStreetMap (ODbL 1.0)',
  geom       extensions.geometry(MultiPolygon, 4326) not null,
  created_at timestamptz not null default now(),
  constraint delivery_zones_code_key unique (tenant_id, code)
);
create index if not exists delivery_zones_geom_idx on public.delivery_zones using gist (geom);
alter table public.delivery_zones enable row level security;
revoke all on public.delivery_zones from anon;
revoke insert, update, delete on public.delivery_zones from authenticated;
drop policy if exists delivery_zones_admin_select on public.delivery_zones;
create policy delivery_zones_admin_select on public.delivery_zones
  for select to authenticated using ((select public.is_admin()));
comment on table public.delivery_zones is
  'Zonas de entrega (H15a, DR18): parroquias del DMQ desde OpenStreetMap (ODbL). Solo el admin las lee; se cargan por migración.';

-- ---------------------------------------------------------------------
-- 3) order_delivery · la ubicación de un pedido a domicilio
-- ---------------------------------------------------------------------
create table if not exists public.order_delivery (
  order_id          uuid primary key references public.orders(id) on delete cascade,
  tenant_id         uuid not null default public.current_tenant_id()
                    references public.tenants(id) on delete cascade,
  lat               numeric(7,4) check (lat is null or lat between -90 and 90),
  lng               numeric(8,4) check (lng is null or lng between -180 and 180),
  source            text not null check (source in ('gps', 'pin', 'search')),
  accuracy_m        integer check (accuracy_m is null or accuracy_m between 0 and 10000),
  zone_id           uuid references public.delivery_zones(id) on delete set null,
  cell_id           text check (cell_id is null or char_length(cell_id) <= 40),
  distance_km       numeric(6,2) check (distance_km is null or distance_km >= 0),
  coords_cleared_at timestamptz,
  created_at        timestamptz not null default now(),
  constraint order_delivery_coords_pair check ((lat is null) = (lng is null))
);
create index if not exists order_delivery_zone_idx on public.order_delivery (zone_id);
create index if not exists order_delivery_tenant_idx on public.order_delivery (tenant_id);
alter table public.order_delivery enable row level security;
revoke all on public.order_delivery from anon;
revoke insert, update, delete on public.order_delivery from authenticated;
drop policy if exists order_delivery_admin_select on public.order_delivery;
create policy order_delivery_admin_select on public.order_delivery
  for select to authenticated using ((select public.is_admin()));
drop policy if exists order_delivery_owner_select on public.order_delivery;
create policy order_delivery_owner_select on public.order_delivery
  for select to authenticated using (
    exists (select 1 from public.orders o
            where o.id = order_delivery.order_id and o.customer_id = (select auth.uid()))
  );
comment on table public.order_delivery is
  'Ubicación de entrega de un pedido (H15a): coordenadas redondeadas a ~11 m que caducan con el plazo de contacto; zona, celda y distancia se conservan. La escribe create_order.';

-- ---------------------------------------------------------------------
-- 4a) delivery_location_info · interna: valida y ubica un punto
-- ---------------------------------------------------------------------
create or replace function public.delivery_location_info(p_lat numeric, p_lng numeric)
returns jsonb
language plpgsql stable security definer
set search_path = public, extensions
as $$
declare
  -- Celda para estadística sin coordenadas: 0,005° ≈ 550 m en Quito.
  c_cell_deg constant float8 := 0.005;
  -- Tolerancia en los bordes simplificados (~5 m) entre parroquias vecinas.
  c_edge_m   constant float8 := 30;
  v_pt    geometry;
  v_zone  record;
  v_store record;
  v_cell  geometry;
  v_dist  numeric;
begin
  if p_lat is null or p_lng is null
     or p_lat not between -90 and 90 or p_lng not between -180 and 180 then
    return jsonb_build_object('ok', false, 'error', 'invalid_location',
      'message', 'No pudimos leer la ubicación del mapa. Vuelve a marcarla.');
  end if;
  v_pt := ST_SetSRID(ST_MakePoint(p_lng::float8, p_lat::float8), 4326);

  select z.id, z.name, z.active into v_zone
  from public.delivery_zones z
  where z.tenant_id = public.current_tenant_id() and ST_Contains(z.geom, v_pt)
  limit 1;
  if not found then
    select z.id, z.name, z.active into v_zone
    from public.delivery_zones z
    where z.tenant_id = public.current_tenant_id()
      and ST_DWithin(z.geom::geography, v_pt::geography, c_edge_m)
    order by ST_Distance(z.geom::geography, v_pt::geography)
    limit 1;
  end if;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'out_of_coverage',
      'message', 'Esa ubicación está fuera de Quito. Por ahora solo entregamos dentro del Distrito Metropolitano.');
  end if;
  if not v_zone.active then
    return jsonb_build_object('ok', false, 'error', 'out_of_coverage',
      'message', 'Por ahora no entregamos en ' || v_zone.name || '. Puedes retirar tu pedido en el local.');
  end if;

  v_cell := ST_SnapToGrid(v_pt, c_cell_deg);
  select b.lat, b.lng into v_store
  from public.business_profile b
  where b.tenant_id = public.current_tenant_id()
  limit 1;
  if v_store.lat is not null and v_store.lng is not null then
    v_dist := round((ST_DistanceSphere(v_pt,
      ST_SetSRID(ST_MakePoint(v_store.lng::float8, v_store.lat::float8), 4326)) / 1000)::numeric, 2);
  end if;

  return jsonb_build_object(
    'ok', true,
    'zone_id', v_zone.id,
    'zone_name', v_zone.name,
    'cell_id', to_char(ST_Y(v_cell), 'FM990.000') || ',' || to_char(ST_X(v_cell), 'FM990.000'),
    'distance_km', v_dist
  );
end $$;
revoke all on function public.delivery_location_info(numeric, numeric) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 4b) delivery_zone_for · pública: para el mapa del checkout (H15b)
-- ---------------------------------------------------------------------
create or replace function public.delivery_zone_for(p_lat numeric, p_lng numeric)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_info jsonb;
begin
  if not public.is_module_enabled('module_mapa') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'El mapa de entregas todavía no está disponible.');
  end if;
  if not public.is_admin() and public.rate_limit_hit('zone_ip_min', public.client_ip(), 60, 60) then
    return jsonb_build_object('ok', false, 'error', 'rate_limited',
      'message', 'Has hecho demasiadas consultas seguidas. Espera un minuto.');
  end if;
  v_info := public.delivery_location_info(round(p_lat, 4), round(p_lng, 4));
  if not coalesce((v_info->>'ok')::boolean, false) then
    return v_info;
  end if;
  -- Solo lo que el mapa necesita: ni ids internos ni la celda.
  return jsonb_build_object('ok', true, 'zone', v_info->>'zone_name',
    'distance_km', v_info->'distance_km');
end $$;
revoke all on function public.delivery_zone_for(numeric, numeric) from public;
grant execute on function public.delivery_zone_for(numeric, numeric) to anon, authenticated;

-- ---------------------------------------------------------------------
-- 5) create_order · versión H06b + H11a + H15a (ubicación opcional)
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
  v_in_count     int := 0;
  v_out_count    int := 0;
  v_ids          uuid[];
  v_needs        numeric[];
  v_consumed     jsonb := '{}'::jsonb;
  v_qty          numeric;
  v_ing          text;
  v_affected     text;
  v_bad          text;
  i              int;
  -- H15a · ubicación de entrega (opcional, detrás de module_mapa)
  v_location     jsonb;
  v_loc_info     jsonb;
  v_loc_lat      numeric;
  v_loc_lng      numeric;
  v_loc_source   text;
  v_loc_acc      numeric;
begin
  v_is_admin := public.is_admin();

  -- ================= -1) Idempotencia (DR42) ===========================
  -- Si el navegador reintenta con la misma clave, se devuelve el pedido
  -- que ya existe sin volver a descontar stock.
  v_client_ref := public.try_uuid(p_order->>'client_ref');
  if v_client_ref is not null then
    select id, total into v_existing from public.orders where client_ref = v_client_ref;
    if found then
      return jsonb_build_object('ok', true, 'order_id', v_existing.id, 'total', v_existing.total,
        'items', (select count(*) from public.order_items where order_id = v_existing.id),
        'duplicate', true);
    end if;
  end if;

  -- ================= 0) Límite de intentos (antes de cualquier trabajo) ==
  v_phone_raw := nullif(trim(coalesce(p_order->>'customer_phone', '')), '');
  v_phone := nullif(regexp_replace(coalesce(v_phone_raw, ''), '[^0-9]', '', 'g'), '');
  if not v_is_admin then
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
  -- anterior no vale.
  select value #>> '{}' into v_policy from public.app_settings where key = 'privacy_version';
  if not v_is_admin and v_policy ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' and v_consent < v_policy then
    return jsonb_build_object('ok', false, 'error', 'consent_outdated',
      'message', 'La política de privacidad cambió. Vuelve a aceptarla para continuar.');
  end if;

  v_allergy := nullif(trim(coalesce(p_order->>'allergy_notes', '')), '');
  v_health  := lower(coalesce(p_order->>'health_consent', 'false')) in ('true', 't', '1');
  if v_allergy is not null and not v_health then
    return jsonb_build_object('ok', false, 'error', 'missing_consent',
      'message', 'Para guardar tus alergias necesitamos tu autorización expresa: es un dato de salud.');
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
    if v_reservation is null or not isfinite(v_reservation)
       or v_reservation < now() - interval '5 minutes'
       or v_reservation > now() + interval '90 days' then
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

  if v_order_type = 'restaurante'
     and nullif(p_order->>'table_number', '') is not null
     and (public.try_int(p_order->>'table_number') is null
          or public.try_int(p_order->>'table_number') not between 1 and 9) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'La mesa debe ser un número del 1 al 9.');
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

  -- ================= 1c) Tope de pedidos sin pagar por teléfono =========
  if not v_is_admin and v_phone is not null then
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
  if v_is_admin then
    if p_order->>'status' in ('nueva','preparando','motorizado','retirada','entregado') then
      v_status := p_order->>'status';
    end if;
    if p_order->>'payment_status' in ('pendiente','pagada','reembolsada') then
      v_pay_status := p_order->>'payment_status';
    end if;
  end if;

  -- ================= 3) Precios desde la base ==========================
  with raw as (
    select
      (it->>'menu_item_id')::uuid                             as menu_item_id,
      coalesce(nullif(it->>'variant_key', ''), nullif(it->>'variant_label', '')) as variant_key,
      coalesce(public.try_int(it->>'quantity'), 1)            as quantity,
      (lower(coalesce(it->>'combo', 'false')) in ('true', 't', '1')) as combo,
      nullif(trim(coalesce(it->>'notes', '')), '')            as notes
    from jsonb_array_elements(p_items) it
  ),
  resolved as (
    select
      jsonb_build_object(
        'menu_item_id',  r.menu_item_id,
        'name',          m.name || case when r.combo then ' (Combo)' else '' end,
        'variant_label', v.label,
        'quantity',      r.quantity,
        'unit_price',    u.unit_price,
        'subtotal',      round(u.unit_price * r.quantity, 2),
        'combo',         r.combo,
        'notes',         r.notes
      ) as line,
      round(u.unit_price * r.quantity, 2) as subtotal
    from raw r
    join public.menu_items m on m.id = r.menu_item_id and m.is_active
    left join lateral (
      select e->>'label' as label, (e->>'price')::numeric as price
      from jsonb_array_elements(coalesce(m.variants, '[]'::jsonb)) e
      where r.variant_key is not null
        and (e->>'key' = r.variant_key or e->>'label' = r.variant_key)
      limit 1
    ) v on true
    cross join lateral (
      select round(
        coalesce(v.price, m.price, 0)
        + case when r.combo then coalesce(m.combo_extra_price, 0) else 0 end
      , 2) as unit_price
    ) u
    where u.unit_price > 0
  )
  select coalesce(jsonb_agg(line), '[]'::jsonb), coalesce(sum(subtotal), 0)
    into v_lines, v_total
  from resolved;

  v_in_count  := jsonb_array_length(p_items);
  v_out_count := jsonb_array_length(v_lines);
  if v_out_count <> v_in_count then
    return jsonb_build_object('ok', false, 'error', 'invalid_items',
      'message', 'Alguno de los productos ya no está disponible. Actualiza la carta.');
  end if;

  if v_total <= 0 and not (v_is_admin and v_order_type = 'reserva') then
    return jsonb_build_object('ok', false, 'error', 'invalid_total',
      'message', 'No pudimos calcular el total del pedido.');
  end if;

  -- ================= 4) Reserva de stock (solo platos con receta) ======
  with raw as (
    select (it->>'menu_item_id')::uuid as menu_item_id,
           coalesce(public.try_int(it->>'quantity'), 1) as quantity
    from jsonb_array_elements(p_items) it
  )
  select array_agg(iid order by iid), array_agg(needed order by iid)
    into v_ids, v_needs
  from (
    select rc.inventory_item_id as iid,
           round(sum(rc.quantity_needed * r.quantity), 3) as needed
    from raw r
    join public.recipes rc on rc.menu_item_id = r.menu_item_id
    group by rc.inventory_item_id
    having sum(rc.quantity_needed * r.quantity) > 0
  ) n;

  if v_ids is not null and array_length(v_ids, 1) > 0 then
    perform 1 from public.inventory_items where id = any(v_ids) order by id for update;

    for i in 1 .. array_length(v_ids, 1) loop
      select quantity, name into v_qty, v_ing from public.inventory_items where id = v_ids[i];

      if v_qty is null then
        return jsonb_build_object('ok', false, 'error', 'invalid_items',
          'message', 'Un ingrediente de tu pedido ya no existe en el inventario.');
      end if;

      if v_qty < v_needs[i] then
        select string_agg(distinct m.name, ', ')
          into v_affected
        from jsonb_array_elements(p_items) it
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

    for i in 1 .. array_length(v_ids, 1) loop
      update public.inventory_items
         set quantity = quantity - v_needs[i], updated_at = now()
       where id = v_ids[i];
    end loop;

    select coalesce(jsonb_object_agg(t.id::text, t.n), '{}'::jsonb)
      into v_consumed
    from unnest(v_ids, v_needs) as t(id, n);
  end if;

  -- ================= 5) Escritura =====================================
  insert into public.orders (
    id, client_ref, customer_name, customer_phone, customer_id, created_by,
    order_type, status, payment_status, payment_method, paid_at,
    subtotal, total, notes,
    reservation_at, people_count, table_number,
    address, delivery_reference,
    billing_type, billing_name, billing_id, billing_email, billing_address,
    payment_receipt_url, stock_consumed,
    consent_version, consent_at, allergy_notes, health_consent_at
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
    v_total,
    v_total,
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
    v_consent,
    case when v_consent is not null then now() end,
    v_allergy,
    case when v_allergy is not null then now() end
  );

  insert into public.order_items (
    order_id, menu_item_id, name, variant_label, quantity, unit_price, subtotal, combo, notes
  )
  select
    v_order_id,
    (l->>'menu_item_id')::uuid,
    l->>'name',
    l->>'variant_label',
    (l->>'quantity')::int,
    (l->>'unit_price')::numeric,
    (l->>'subtotal')::numeric,
    (l->>'combo')::boolean,
    l->>'notes'
  from jsonb_array_elements(v_lines) l;

  -- H15a: la ubicación validada arriba (coordenadas ya redondeadas a ~11 m).
  if v_loc_info is not null then
    insert into public.order_delivery (order_id, lat, lng, source, accuracy_m, zone_id, cell_id, distance_km)
    values (v_order_id, v_loc_lat, v_loc_lng, v_loc_source, v_loc_acc::int,
            (v_loc_info->>'zone_id')::uuid, v_loc_info->>'cell_id',
            (v_loc_info->>'distance_km')::numeric);
  end if;

  return jsonb_build_object('ok', true, 'order_id', v_order_id, 'total', v_total, 'items', v_out_count);

exception
  when unique_violation then
    -- Dos reintentos a la vez con la misma clave: el segundo devuelve el
    -- pedido que ganó la carrera (el stock ya se descontó una sola vez).
    if v_client_ref is not null then
      select id, total into v_existing from public.orders where client_ref = v_client_ref;
      if found then
        return jsonb_build_object('ok', true, 'order_id', v_existing.id, 'total', v_existing.total,
          'items', (select count(*) from public.order_items where order_id = v_existing.id),
          'duplicate', true);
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
  'Única vía pública para crear pedidos. Valida y recalcula todo en el servidor, exige el consentimiento vigente, guarda alergias solo con autorización, valida cédula/RUC, teléfono y dirección, limita intentos por IP, teléfono y en total, es idempotente por client_ref, reserva stock con locks ordenados y devuelve {ok:false, error, message} ante cualquier rechazo. Desde H11a, un pedido creado por el admin queda sin customer_id y con created_by = admin. Desde H15a acepta una ubicación de entrega opcional (module_mapa).';

-- ---------------------------------------------------------------------
-- 6a) Conservación: coordenadas fuera en cuanto el pedido se anonimiza
-- ---------------------------------------------------------------------
create or replace function public.clear_delivery_on_anonymize()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  update public.order_delivery
     set lat = null, lng = null, accuracy_m = null,
         coords_cleared_at = coalesce(coords_cleared_at, now())
   where order_id = new.id and lat is not null;
  return null;
end $$;
revoke all on function public.clear_delivery_on_anonymize() from public, anon, authenticated;
drop trigger if exists trg_orders_clear_delivery on public.orders;
create trigger trg_orders_clear_delivery
  after update of anonymized_at on public.orders
  for each row
  when (new.anonymized_at is not null and old.anonymized_at is null)
  execute function public.clear_delivery_on_anonymize();

-- ---------------------------------------------------------------------
-- 6b) Conservación: job diario con el plazo de contacto (H14: 90 días)
-- ---------------------------------------------------------------------
create or replace function public.clear_old_delivery_coords()
returns integer
language plpgsql security definer
set search_path = public
as $$
declare
  v_days int;
  v_n    int;
begin
  select public.try_int(value #>> '{}') into v_days
  from public.app_settings where key = 'contact_retention_days';
  v_days := coalesce(v_days, 90);
  update public.order_delivery d
     set lat = null, lng = null, accuracy_m = null, coords_cleared_at = now()
    from public.orders o
   where o.id = d.order_id
     and d.lat is not null
     and o.created_at < now() - make_interval(days => v_days);
  get diagnostics v_n = row_count;
  return v_n;
end $$;
revoke all on function public.clear_old_delivery_coords() from public, anon, authenticated;
comment on function public.clear_old_delivery_coords() is
  'Conservación (H15a): borra las coordenadas de entrega pasados contact_retention_days y deja zona y celda. La llama el job delivery-coords-daily de pg_cron.';

do $$
begin
  perform cron.unschedule(jobid) from cron.job where jobname = 'delivery-coords-daily';
  -- 03:30 de Ecuador (pg_cron trabaja en UTC).
  perform cron.schedule('delivery-coords-daily', '30 8 * * *',
    $job$select public.clear_old_delivery_coords()$job$);
exception when others then
  raise warning 'No se pudo programar delivery-coords-daily: % / %', sqlstate, sqlerrm;
end $$;

-- ---------------------------------------------------------------------
-- 7) export_my_data · incluye la entrega de cada pedido (LOPDP)
-- ---------------------------------------------------------------------
create or replace function public.export_my_data()
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select case when auth.uid() is null then null else jsonb_build_object(
    'exported_at', now(),
    'account', (
      select jsonb_build_object('email', u.email, 'created_at', u.created_at,
                                'last_sign_in_at', u.last_sign_in_at)
      from auth.users u where u.id = auth.uid()
    ),
    'profile', (select to_jsonb(p) - 'role' from public.profiles p where p.id = auth.uid()),
    'orders', coalesce((
      select jsonb_agg(to_jsonb(o) - 'stock_consumed' - 'stock_restored_at' || jsonb_build_object(
        'items', (select coalesce(jsonb_agg(to_jsonb(i)), '[]'::jsonb) from public.order_items i where i.order_id = o.id),
        -- H15a: la entrega (zona, celda y, si no caducaron, las coordenadas).
        'delivery', (select to_jsonb(d) - 'tenant_id' from public.order_delivery d where d.order_id = o.id)
      ) order by o.created_at desc)
      from public.orders o where o.customer_id = auth.uid()
    ), '[]'::jsonb),
    'events', coalesce((
      select jsonb_agg(to_jsonb(e) order by e.at)
      from public.order_events e
      join public.orders o on o.id = e.order_id
      where o.customer_id = auth.uid()
    ), '[]'::jsonb)
  ) end;
$$;

revoke all on function public.export_my_data() from public, anon;
grant execute on function public.export_my_data() to authenticated;
