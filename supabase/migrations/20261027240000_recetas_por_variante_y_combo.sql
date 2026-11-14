-- =====================================================================
-- F-133 (B9.3 parte 2; respuesta del dueño del 25-oct): cada variante con
-- su receta, y la receta del combo.
--
-- Hasta aquí la receta era una por plato: «Doble» y «Triple» descontaban lo
-- mismo que «Normal» y el combo no descontaba sus papas ni su bebida, así
-- que se vendía de más antes de «agotado» y el costo y el margen salían
-- bajos. Desde aquí:
--   · recipes.variant_key: la receta propia de una variante (la clave de
--     menu_items.variants). Si una variante no tiene receta propia, usa la del
--     plato (variant_key null), como pidió el dueño.
--   · recipes.is_combo: lo que agrega el combo, encima de la receta, cuando
--     se pide el combo. Es uno por plato (sin variante).
--   · order_items.variant_key: la clave de la variante de cada línea (las
--     viejas se resuelven por su etiqueta, menu_variant_key).
--   · recipe_lines_for(plato, variante, combo): la única regla, que usan
--     create_order v22, order_line_stock_needs (corregir, quitar, pasar platos
--     de cuenta y el stock de la reserva al empezar), la cortesía y Finanzas
--     → Platos.
--   · set_recipe v4 recibe en cada fila su variant_key y su combo y reemplaza
--     todas las recetas del plato.
--
-- Hoy `recipes` está vacía en producción: nada cambia hasta cargar recetas.
-- Idempotente y no destructiva (la llave única de (plato, insumo) pasa a
-- (plato, variante, combo, insumo); ninguna fila se pierde).
-- =====================================================================

alter table public.recipes add column if not exists variant_key text;
alter table public.recipes add column if not exists is_combo boolean not null default false;
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'recipes_variant_key_len') then
    alter table public.recipes add constraint recipes_variant_key_len
      check (variant_key is null or char_length(variant_key) between 1 and 40);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'recipes_combo_without_variant') then
    alter table public.recipes add constraint recipes_combo_without_variant
      check (not (is_combo and variant_key is not null));
  end if;
end $$;
alter table public.recipes drop constraint if exists recipes_pair_key;
create unique index if not exists recipes_line_key
  on public.recipes (menu_item_id, coalesce(variant_key, ''), is_combo, inventory_item_id);
comment on column public.recipes.variant_key is
  'F-133: la receta propia de esa variante del plato (clave de menu_items.variants); null = la receta del plato, que usan las variantes sin receta propia.';
comment on column public.recipes.is_combo is
  'F-133: lo que agrega el combo, encima de la receta, cuando se pide el combo (uno por plato, sin variante).';

alter table public.order_items add column if not exists variant_key text;
comment on column public.order_items.variant_key is
  'F-133: la clave de la variante de la línea (create_order v22 en adelante); las líneas viejas se resuelven por variant_label (menu_variant_key).';

-- ---------------------------------------------------------------------
-- La clave de la variante de un plato a partir de una clave o una etiqueta.
-- ---------------------------------------------------------------------
create or replace function public.menu_variant_key(p_menu_item uuid, p_ref text, p_label text)
returns text
language sql stable security definer
set search_path = public
as $$
  select e->>'key'
    from public.menu_items m
    cross join lateral jsonb_array_elements(
      case when jsonb_typeof(m.variants) = 'array' then m.variants else '[]'::jsonb end) e
   where m.id = p_menu_item
     and ((p_ref is not null and (e->>'key' = p_ref or e->>'label' = p_ref))
          or (p_ref is null and p_label is not null and e->>'label' = p_label))
   order by (e->>'key' = p_ref) desc nulls last
   limit 1;
$$;

revoke all on function public.menu_variant_key(uuid, text, text) from public, anon, authenticated;
comment on function public.menu_variant_key(uuid, text, text) is
  'F-133: la clave de la variante de un plato por su clave o, si no hay, por su etiqueta (las líneas de antes de create_order v22 solo guardaban la etiqueta). Interna.';

-- ---------------------------------------------------------------------
-- La receta de una línea: la de su variante (o la del plato) y la del combo.
-- ---------------------------------------------------------------------
create or replace function public.recipe_lines_for(p_menu_item uuid, p_variant_key text, p_combo boolean)
returns table (inventory_item_id uuid, quantity_needed numeric)
language sql stable security definer
set search_path = public
as $$
  with own as (
    select exists (select 1 from public.recipes x
                    where x.menu_item_id = p_menu_item and not x.is_combo
                      and p_variant_key is not null and x.variant_key = p_variant_key) as has
  )
  select r.inventory_item_id, r.quantity_needed
    from public.recipes r cross join own
   where r.menu_item_id = p_menu_item and not r.is_combo
     and case when own.has then r.variant_key = p_variant_key else r.variant_key is null end
  union all
  select r.inventory_item_id, r.quantity_needed
    from public.recipes r
   where r.menu_item_id = p_menu_item and r.is_combo and coalesce(p_combo, false);
$$;

revoke all on function public.recipe_lines_for(uuid, text, boolean) from public, anon, authenticated;
comment on function public.recipe_lines_for(uuid, text, boolean) is
  'F-133: la receta de una línea: la propia de su variante o, si no tiene, la del plato; y, si es combo, lo que agrega el combo. Un insumo puede salir dos veces (receta y combo): quien la usa suma. Interna.';

-- ---------------------------------------------------------------------
-- Lo que usa una línea (corregir, quitar, pasar de cuenta, reserva al empezar).
-- ---------------------------------------------------------------------
create or replace function public.order_line_stock_needs(p_line uuid, p_qty int)
returns table (inventory_item_id uuid, needed numeric)
language sql stable security definer
set search_path = public
as $$
  select x.iid, round(sum(x.needed), 3)
    from (
      select rc.inventory_item_id as iid, rc.quantity_needed * p_qty as needed
        from public.order_items oi
        cross join lateral public.recipe_lines_for(
          oi.menu_item_id, public.menu_variant_key(oi.menu_item_id, oi.variant_key, oi.variant_label), oi.combo) rc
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

-- ---------------------------------------------------------------------
-- create_order v22: el stock por la receta de la variante y del combo.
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
  v_defer        boolean := false;
  v_qty          numeric;
  v_ing          text;
  v_affected     text;
  v_move         jsonb;
  v_mod_err      text;
  v_bad          text;
  i              int;
  -- H15a · ubicación de entrega (opcional, detrás de module_mapa)
  v_location     jsonb;
  v_loc_info     jsonb;
  v_loc_lat      numeric;
  v_loc_lng      numeric;
  v_loc_source   text;
  v_loc_acc      numeric;
  -- 6.1 (22-oct) · a domicilio, el local más cercano (delivery_origin)
  v_origin       jsonb;
  -- H16 · cliente frecuente del local (opcional, detrás de module_clientes)
  v_loyalty      uuid;
  -- DR22 · tarifa de envío por distancia, o la que fija el admin
  v_fee          numeric(10,2) := 0;
  v_fee_source   text;
  v_fee_quote    jsonb;
  v_fee_raw      numeric;
  -- G02 · sucursal y canal, siempre del servidor
  v_branch       uuid;
  v_channel      text;
  -- G03 · el dueño puede todo; el personal, lo que digan sus permisos
  v_is_owner     boolean;
  -- 1.7 · formas de pago que el dueño enciende para la web
  v_pay_opts     jsonb;
  -- 3b · tarjeta en línea (PayPhone): solo la web, domicilio y para llevar
  v_online       boolean := false;
  -- 6.1 · pedido guiado: porciones unidas al plato, alergias por línea,
  -- especiales para reservas y mesas por sucursal
  v_items          jsonb := '[]'::jsonb;
  v_line_allergens boolean := false;
  v_tables         int;
  v_specials_min   int;
  -- 6.1 B · la cuenta de una reserva (el pedido nace en ella) y agregar
  -- platos a la cuenta que ya tiene pedido.
  v_res_account    uuid := public.try_uuid(nullif(current_setting('ojo.reservation_account', true), ''));
  v_preorder       boolean := coalesce(current_setting('ojo.reservation_preorder', true), '') = 'on';
  v_append_id      uuid := public.try_uuid(nullif(current_setting('ojo.append_order', true), ''));
  v_append         public.orders%rowtype;
  -- 6.4 (B6.1) · la transferencia del público sin captura: hasta cuándo
  -- puede subirla antes de que el pedido se anule solo.
  v_receipt_deadline timestamptz;
begin
  v_is_owner := public.is_admin();
  -- Desde G03, el personal con orders.create registra pedidos como el panel
  -- (sin límites de intentos ni consentimiento); su sucursal se valida abajo.
  v_is_admin := v_is_owner or public.has_permission('orders.create');

  -- ================= -2) Reserva por cuentas (6.1 B) ===================
  if v_append_id is not null then
    select * into v_append from public.orders where id = v_append_id for update;
    if not found or v_append.reservation_account_id is null
       or v_append.status = 'cancelada' or v_append.payment_status <> 'pendiente' then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'A esta cuenta ya no se le pueden agregar platos: está cobrada o cancelada.');
    end if;
    v_res_account := v_append.reservation_account_id;
    -- Revisión de B (#11): desde aquí el pedido es el de la cuenta, también
    -- para los movimientos de inventario de lo que se agrega.
    v_order_id := v_append_id;
  end if;
  if v_res_account is not null and not exists (
       select 1 from public.reservation_accounts a
         join public.reservations r on r.id = a.reservation_id
        where a.id = v_res_account and r.status = 'abierta') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Esa reserva ya no está abierta.');
  end if;

  -- ================= -1) Idempotencia (DR42) ===========================
  -- Si el navegador reintenta con la misma clave, se devuelve el pedido
  -- que ya existe sin volver a descontar stock.
  v_client_ref := public.try_uuid(p_order->>'client_ref');
  if v_client_ref is not null then
    select id, total, receipt_deadline_at into v_existing from public.orders where client_ref = v_client_ref;
    if found then
      return jsonb_build_object('ok', true, 'order_id', v_existing.id, 'total', v_existing.total,
        'items', (select count(*) from public.order_items where order_id = v_existing.id),
        'duplicate', true)
        || case when v_existing.receipt_deadline_at is not null
                then jsonb_build_object('receipt_deadline_at', v_existing.receipt_deadline_at) else '{}'::jsonb end;
    end if;
  end if;

  -- ================= 0) Límite de intentos (antes de cualquier trabajo) ==
  v_phone_raw := nullif(trim(coalesce(p_order->>'customer_phone', '')), '');
  v_phone := nullif(regexp_replace(coalesce(v_phone_raw, ''), '[^0-9]', '', 'g'), '');
  if not v_is_admin and v_res_account is null then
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
  -- 3b: la tarjeta en línea (PayPhone) se marca aparte, y solo con «tarjeta».
  v_online := coalesce(p_order->>'online_payment', 'false') = 'true';
  if v_online and v_payment <> 'tarjeta' then
    return jsonb_build_object('ok', false, 'error', 'invalid_payment_method',
      'message', 'El pago en línea es con tarjeta.');
  end if;
  -- 6.1 B: la cuenta de una reserva se paga en el local; la forma se elige
  -- al cobrarla (el anticipo va aparte, en «Pagos de la reserva»).
  if v_res_account is not null then
    v_payment := 'pendiente';
    v_online := false;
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
  -- 6.5: las alergias marcadas en cada plato también son dato de salud.
  v_line_allergens := jsonb_typeof(p_items) = 'array' and exists (
    select 1 from jsonb_array_elements(p_items) it
     where jsonb_typeof(it) = 'object' and jsonb_typeof(it->'allergens') = 'array'
       and jsonb_array_length(it->'allergens') > 0);
  if v_line_allergens and not v_health then
    return jsonb_build_object('ok', false, 'error', 'missing_consent',
      'message', 'Para guardar las alergias de tus platos necesitamos tu autorización expresa: es un dato de salud.');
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

  -- ================= 1b-0) Sucursal y canal (G02) ======================
  -- Los pone el servidor. La web va a la sucursal predeterminada; el personal
  -- puede indicar otra sucursal abierta. El canal sale de quién registra el
  -- pedido: «web» si es el cliente; si es el personal, según el tipo.
  v_branch := public.default_branch_id();
  -- 6.1: el público también elige el local, entre las sucursales abiertas que
  -- reciben pedidos de la web (`web_orders`); el personal, cualquiera abierta.
  if coalesce(p_order->>'branch_id', '') <> '' then
    select id into v_branch from public.branches
     where id = public.try_uuid(p_order->>'branch_id')
       and tenant_id = public.current_tenant_id() and status = 'active'
       and (v_is_admin or web_orders);
    if v_branch is null then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Esa sucursal no existe o no está abierta.');
    end if;
  end if;
  -- G03: el personal solo registra en las sucursales de su alcance.
  if v_is_admin and not v_is_owner and not public.has_permission('orders.create', v_branch) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para registrar pedidos en esa sucursal.');
  end if;
  v_channel := case
    when not v_is_admin then 'web'
    when v_order_type = 'para_llevar' then 'takeaway'
    when v_order_type = 'domicilio' then 'delivery'
    else 'dine_in'
  end;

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
    -- 6.1 (22-oct): el público recibe su domicilio del local abierto con
    -- pedidos de la web más cercano a su punto (lo elige la base; el local
    -- que mande se ignora); el personal, del suyo. La tarifa y la distancia
    -- se miden desde ese local.
    v_origin := public.delivery_origin(v_loc_lat, v_loc_lng, case when v_is_admin then v_branch end);
    if not v_is_admin and v_origin->>'branch_id' is not null then
      v_branch := (v_origin->>'branch_id')::uuid;
    end if;
  end if;

  -- F-135 (B9.3): con el mapa encendido y tramos de tarifa, el público manda
  -- su ubicación a domicilio (la web siempre la pide): sin ella no habría
  -- tarifa ni se miraría la zona de entrega. El personal sigue sin pin
  -- (pedido por teléfono, tarifa a mano).
  if v_order_type = 'domicilio' and not v_is_admin and v_loc_info is null
     and public.is_module_enabled('module_mapa')
     and public.delivery_fee_quote(null)->>'status' <> 'off' then
    return jsonb_build_object('ok', false, 'error', 'invalid_location',
      'message', 'Marca en el mapa dónde entregamos tu pedido.');
  end if;

  -- ================= 1b-bis-2) Tarifa de envío (DR22) ==================
  -- Con ubicación, la tarifa sale de los tramos de Configuración → Envíos
  -- según la distancia en línea recta al local que entrega (6.1: el más
  -- cercano, delivery_origin). Fuera del último
  -- tramo manda `delivery_fee_beyond`: se acuerda por WhatsApp (sin tarifa)
  -- o se rechaza. Sin ubicación, sin pin del local o sin tramos no hay
  -- tarifa y se acuerda por WhatsApp, como antes.
  if v_loc_info is not null then
    v_fee_quote := public.delivery_fee_quote((v_origin->>'distance_km')::numeric);
    if v_fee_quote->>'status' = 'quoted' then
      v_fee := (v_fee_quote->>'fee')::numeric;
      v_fee_source := 'tarifa';
    elsif v_fee_quote->>'status' = 'beyond' and v_fee_quote->>'mode' = 'reject'
          and not v_is_admin then
      return jsonb_build_object('ok', false, 'error', 'out_of_delivery_range',
        'message', 'Esa dirección está fuera de nuestra zona de entrega. Puedes retirar tu pedido en el local.');
    end if;
  end if;
  -- El admin puede fijar la tarifa a mano (pedido por teléfono, un acuerdo).
  if v_is_admin and v_order_type = 'domicilio'
     and jsonb_typeof(p_order->'delivery_fee') in ('number', 'string') then
    -- Se valida en un numeric sin límite antes de pasarlo al de dos decimales.
    v_fee_raw := round(public.try_numeric(p_order->>'delivery_fee'), 2);
    if v_fee_raw is null or v_fee_raw < 0 or v_fee_raw > 100 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'La tarifa de envío va de 0 a 100 dólares.');
    end if;
    v_fee := v_fee_raw;
    v_fee_source := 'manual';
  end if;

  -- ================= 1b-ter) Cliente frecuente del local (H16) ===========
  -- Solo el admin vincula, solo con module_clientes encendido y solo si el
  -- miembro tiene vigente el consentimiento cliente_frecuente. Si no, se
  -- ignora: sin consentimiento no se vincula nada.
  if v_is_admin and public.is_module_enabled('module_clientes') then
    v_loyalty := public.try_uuid(p_order->>'loyalty_member_id');
    if v_loyalty is not null and not exists (
      select 1
      from public.customer_consents c
      join public.loyalty_members m on m.id = c.member_id
      where c.member_id = v_loyalty and c.purpose = 'cliente_frecuente'
        and c.withdrawn_at is null and m.withdrawn_at is null
    ) then
      v_loyalty := null;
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
    if v_append_id is null and (v_res_account is null or v_preorder)
       and (v_reservation is null or not isfinite(v_reservation)
       or v_reservation < now() - interval '5 minutes'
       or v_reservation > now() + interval '90 days') then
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

  -- 6.1: cada sucursal tiene su número de mesas (antes, del 1 al 9 en todas).
  select table_count into v_tables from public.branches where id = v_branch;
  v_tables := coalesce(v_tables, 9);
  if v_order_type = 'restaurante'
     and nullif(p_order->>'table_number', '') is not null
     and (public.try_int(p_order->>'table_number') is null
          or public.try_int(p_order->>'table_number') not between 1 and v_tables) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('La mesa debe ser un número del 1 al %s.', v_tables));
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

  -- ================= 1b-quinquies) Pedido guiado (6.1 y 6.5) ===========
  -- Las alergias de cada plato: solo claves de las 12, mirando el texto antes
  -- de castear (regla de docs/00).
  if exists (
    select 1 from jsonb_array_elements(p_items) it
    where (jsonb_typeof(it->'allergens') is not null
           and jsonb_typeof(it->'allergens') not in ('array', 'null'))
       or (jsonb_typeof(it->'allergens') = 'array' and (
             jsonb_array_length(it->'allergens') > 12
          or exists (select 1 from jsonb_array_elements(it->'allergens') a
                      where jsonb_typeof(a) <> 'string'
                         or not exists (
                              select 1 from pg_enum e
                                join pg_type t on t.oid = e.enumtypid
                               where t.typname = 'allergen'
                                 and t.typnamespace = 'public'::regnamespace
                                 and e.enumlabel = a #>> '{}'))))
  ) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Alguna alergia marcada no es válida.');
  end if;

  -- «Agrégale»: de 1 a 10 productos por plato, cada uno de 1 a 10 por unidad.
  if exists (
    select 1 from jsonb_array_elements(p_items) it
    where (jsonb_typeof(it->'addons') is not null
           and jsonb_typeof(it->'addons') not in ('array', 'null'))
       or (jsonb_typeof(it->'addons') = 'array' and (
             jsonb_array_length(it->'addons') > 10
          or exists (select 1 from jsonb_array_elements(it->'addons') a
                      where jsonb_typeof(a) <> 'object'
                         or public.try_uuid(a->>'menu_item_id') is null
                         or public.try_int(coalesce(a->>'quantity', '1')) is null
                         or public.try_int(coalesce(a->>'quantity', '1')) not between 1 and 10)))
  ) then
    return jsonb_build_object('ok', false, 'error', 'invalid_items',
      'message', 'Algo que agregaste a un plato ya no está disponible. Actualiza la carta.');
  end if;
  -- Cada porción: activa, de una categoría de «Agrégale», con precio y sin variantes.
  if exists (
    select 1
      from jsonb_array_elements(p_items) it
      cross join jsonb_array_elements(
        case when jsonb_typeof(it->'addons') = 'array' then it->'addons' else '[]'::jsonb end) a
      left join public.menu_items m on m.id = (a->>'menu_item_id')::uuid
      left join public.menu_categories c on c.key = m.category
     where m.id is null or not m.is_active or not coalesce(c.is_addon, false)
        or coalesce(m.price, 0) <= 0 or jsonb_array_length(coalesce(m.variants, '[]'::jsonb)) > 0
  ) then
    return jsonb_build_object('ok', false, 'error', 'invalid_items',
      'message', 'Algo que agregaste a un plato ya no está disponible. Actualiza la carta.');
  end if;

  -- Las líneas que se cobran: cada plato seguido de sus porciones. Cada porción
  -- lleva el índice de su plato (`parent_idx`) y su cantidad por la del plato.
  select coalesce(jsonb_agg(x.line order by x.idx), '[]'::jsonb) into v_items
  from (
    select i.idx * 1000 as idx, (i.it - 'addons') || jsonb_build_object('idx', i.idx * 1000) as line
      from jsonb_array_elements(p_items) with ordinality as i(it, idx)
    union all
    select i.idx * 1000 + a.sub as idx,
           jsonb_build_object(
             'menu_item_id', a.ad->>'menu_item_id',
             'quantity', coalesce(public.try_int(i.it->>'quantity'), 1)
                         * coalesce(public.try_int(a.ad->>'quantity'), 1),
             'combo', false, 'modifiers', '[]'::jsonb,
             'idx', i.idx * 1000 + a.sub, 'parent_idx', i.idx * 1000) as line
      from jsonb_array_elements(p_items) with ordinality as i(it, idx)
      cross join jsonb_array_elements(
        case when jsonb_typeof(i.it->'addons') = 'array' then i.it->'addons' else '[]'::jsonb end
      ) with ordinality as a(ad, sub)
  ) x;
  if jsonb_array_length(v_items) > 50 then
    return jsonb_build_object('ok', false, 'error', 'too_many_items',
      'message', 'Máximo 50 productos por pedido, contando lo que agregaste a cada plato.');
  end if;
  if exists (select 1 from jsonb_array_elements(v_items) it
              where (it->>'quantity')::int not between 1 and 99) then
    return jsonb_build_object('ok', false, 'error', 'invalid_quantity',
      'message', 'Lo que agregaste a un plato, por la cantidad de platos, no puede pasar de 99.');
  end if;

  -- Un especial para reservas solo se vende en una reserva grande (desde
  -- `reservation_specials_min_people`, 20 por defecto), salvo que el plato
  -- diga «también en la carta normal» (`also_regular`). Decisión del dueño, 21-oct.
  select public.try_int(value #>> '{}') into v_specials_min
    from public.app_settings where key = 'reservation_specials_min_people';
  v_specials_min := coalesce(v_specials_min, 20);
  select string_agg(distinct m.name, ', ') into v_bad
    from jsonb_array_elements(v_items) it
    join public.menu_items m on m.id = (it->>'menu_item_id')::uuid
    join public.menu_categories c on c.key = m.category
   where c.reservation_only and not m.also_regular
     and not (v_order_type = 'reserva'
              and coalesce(public.try_int(p_order->>'people_count'), 0) >= v_specials_min);
  if v_bad is not null then
    return jsonb_build_object('ok', false, 'error', 'item_not_available',
      'message', format('%s es solo para reservas de %s personas o más.', v_bad, v_specials_min));
  end if;

  -- H28: los cambios de ingredientes de cada línea (quitar, agregar, extra)
  -- solo con el módulo encendido y validados contra los componentes del plato.
  if exists (
    select 1 from jsonb_array_elements(p_items) it
    where (case when jsonb_typeof(it->'modifiers') = 'array' then jsonb_array_length(it->'modifiers') else 0 end) > 0
  ) then
    if not public.is_module_enabled('module_personalizacion') then
      return jsonb_build_object('ok', false, 'error', 'invalid_modifier',
        'message', 'La personalización de platos no está disponible por ahora.');
    end if;
    select string_agg(x.e, ' ') into v_mod_err
      from (select public.order_item_modifiers_error((it->>'menu_item_id')::uuid, it->'modifiers') as e
              from jsonb_array_elements(p_items) it
             where (case when jsonb_typeof(it->'modifiers') = 'array' then jsonb_array_length(it->'modifiers') else 0 end) > 0) x
     where x.e is not null;
    if v_mod_err is not null then
      return jsonb_build_object('ok', false, 'error', 'invalid_modifier', 'message', v_mod_err);
    end if;
  end if;

  -- ================= 1b-quater) Formas de pago del público (1.7) ========
  -- La web ofrece solo lo que el local puede cobrar: la tarjeta con el
  -- datáfono del local (en la mesa o al retirar), el efectivo en la mesa y,
  -- si el dueño los enciende, el efectivo al retirar o contra entrega; el
  -- domicilio y la reserva se pagan por transferencia. El dueño y el
  -- personal registran cualquier forma (pedidos por teléfono, cobro en
  -- caja). Va después de validar el carrito y antes de reservar stock o
  -- escribir nada. Sin casts: se compara el texto que arma
  -- get_payment_options().
  -- 3b: la tarjeta en línea la paga el cliente en PayPhone; el panel no la usa.
  if v_online and v_is_admin then
    return jsonb_build_object('ok', false, 'error', 'payment_not_allowed',
      'message', 'La tarjeta en línea es solo para los pedidos de la web.');
  end if;
  if not v_is_admin and v_res_account is null then
    v_pay_opts := public.get_payment_options();
    if not (
      (v_order_type = 'restaurante'
        and (v_payment in ('efectivo', 'transferencia')
             or (v_payment = 'tarjeta' and not v_online and v_pay_opts->>'card_on_site' = 'true')))
      or (v_order_type = 'para_llevar'
        and (v_payment = 'transferencia'
             or (v_payment = 'tarjeta' and not v_online and v_pay_opts->>'card_on_site' = 'true')
             or (v_payment = 'tarjeta' and v_online and v_pay_opts->>'card_online' = 'true')
             or (v_payment = 'efectivo' and v_pay_opts->>'cash_on_pickup' = 'true')))
      or (v_order_type = 'domicilio'
        and (v_payment = 'transferencia'
             or (v_payment = 'efectivo' and v_pay_opts->>'cash_on_delivery' = 'true')
             or (v_payment = 'tarjeta' and v_online and v_pay_opts->>'card_online' = 'true')))
      -- La reserva paga el total por transferencia hasta que llegue el
      -- anticipo del 50 % (fila 4.3 del plan de la fase 2).
      or (v_order_type = 'reserva' and v_payment = 'transferencia')
    ) then
      return jsonb_build_object('ok', false, 'error', 'payment_not_allowed',
        'message', case
          when v_payment = 'pendiente' then 'Elige cómo vas a pagar tu pedido.'
          when v_order_type = 'reserva' then 'Las reservas se pagan por transferencia.'
          else 'Esa forma de pago no está disponible para este tipo de pedido. Elige otra.'
        end);
    end if;
    -- 6.4 (B6.1): la transferencia puede llegar sin su comprobante. El
    -- pedido se crea y el cliente sube la captura después (en el
    -- seguimiento, con attach_order_receipt): sin ella la cocina no lo
    -- empieza (order_status_guard) y, al vencer el plazo de Configuración
    -- (2 horas; 24 si es una reserva), cancel_expired_unpaid lo anula y
    -- devuelve el stock. Con comprobante, como antes: queda «pendiente»
    -- hasta que el personal lo verifica (docs/03).
    if v_payment = 'transferencia' and nullif(p_order->>'payment_receipt_url', '') is null then
      v_receipt_deadline := now() + make_interval(hours => public.receipt_deadline_hours(
        case when v_order_type = 'reserva' then 'reservation' else 'order' end));
    end if;
  end if;

  -- ================= 1c) Tope de pedidos sin pagar por teléfono =========
  if not v_is_admin and v_phone is not null and v_res_account is null then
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
  if v_is_admin and v_res_account is null then
    if p_order->>'status' in ('nueva','preparando','motorizado','retirada','entregado') then
      v_status := p_order->>'status';
    end if;
    -- F-129 (B9.3): «reembolsada» solo sale de una devolución en dos pasos
    -- (request_refund y decide_refund, R3): al registrar, pendiente o pagada.
    if p_order->>'payment_status' in ('pendiente','pagada') then
      v_pay_status := p_order->>'payment_status';
    end if;
    -- F-129: registrarlo cobrado pide cómo se pagó; si no, ningún turno de
    -- caja ni la factura sabrían de ese dinero.
    if v_pay_status = 'pagada' and v_payment not in ('efectivo', 'tarjeta', 'transferencia') then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Para registrar un pedido cobrado, elige cómo se pagó: efectivo, tarjeta o transferencia.');
    end if;
    -- G03: registrar un cobro pide payments.confirm en la sucursal.
    if v_pay_status <> 'pendiente' and not v_is_owner
       and not public.has_permission('payments.confirm', v_branch) then
      return jsonb_build_object('ok', false, 'error', 'forbidden',
        'message', 'No tienes permiso para registrar cobros en esta sucursal.');
    end if;
    -- G05: con turnos de caja, el cobro en efectivo del personal entra en su
    -- turno abierto de esa sucursal (el trigger orders_cash_session lo enlaza).
    if v_pay_status = 'pagada' and v_payment = 'efectivo' and not v_is_owner
       and public.is_module_enabled('module_caja')
       and not exists (select 1 from public.cash_sessions
                        where opened_by = auth.uid() and status = 'open' and branch_id = v_branch) then
      return jsonb_build_object('ok', false, 'error', 'cash_session_required',
        'message', 'Abre tu turno de caja en esta sucursal antes de cobrar en efectivo.');
    end if;
  end if;

  -- ================= 3) Precios desde la base ==========================
  with raw as (
    select
      (it->>'menu_item_id')::uuid                             as menu_item_id,
      coalesce(nullif(it->>'variant_key', ''), nullif(it->>'variant_label', '')) as variant_key,
      coalesce(public.try_int(it->>'quantity'), 1)            as quantity,
      (lower(coalesce(it->>'combo', 'false')) in ('true', 't', '1')) as combo,
      nullif(trim(coalesce(it->>'notes', '')), '')            as notes,
      case when jsonb_typeof(it->'modifiers') = 'array' then it->'modifiers' else '[]'::jsonb end as modifiers,
      public.try_int(it->>'idx')                              as idx,
      public.try_int(it->>'parent_idx')                       as parent_idx,
      case when jsonb_typeof(it->'allergens') = 'array' then it->'allergens' else '[]'::jsonb end as allergens
    from jsonb_array_elements(v_items) it
  ),
  resolved as (
    select
      jsonb_build_object(
        'id',            gen_random_uuid(),
        'menu_item_id',  r.menu_item_id,
        'name',          m.name || case when r.combo then ' (Combo)' else '' end,
        'variant_label', v.label,
        'variant_key',   v.key,
        'quantity',      r.quantity,
        'unit_price',    u.unit_price,
        'subtotal',      round(u.unit_price * r.quantity, 2),
        'combo',         r.combo,
        'notes',         r.notes,
        'modifiers',     mo.list,
        'modifiers_label', mo.label,
        'idx',           r.idx,
        'parent_idx',    r.parent_idx,
        'allergens',     r.allergens
      ) as line,
      round(u.unit_price * r.quantity, 2) as subtotal
    from raw r
    join public.menu_items m on m.id = r.menu_item_id and m.is_active
    left join lateral (
      select e->>'key' as key, e->>'label' as label, (e->>'price')::numeric as price
      from jsonb_array_elements(coalesce(m.variants, '[]'::jsonb)) e
      where r.variant_key is not null
        and (e->>'key' = r.variant_key or e->>'label' = r.variant_key)
      limit 1
    ) v on true
    -- H28: los cambios de ingredientes ya validados, con su precio y su insumo.
    cross join lateral (
      select coalesce(jsonb_agg(jsonb_build_object(
               'component_id', c.id, 'name', c.name, 'action', md->>'action',
               'price_delta', case when md->>'action' in ('add', 'extra') then c.extra_price else 0 end,
               'inventory_item_id', c.inventory_item_id,
               'quantity_delta', case when c.inventory_item_id is null then 0
                                      when md->>'action' = 'remove' then -c.quantity_needed
                                      else c.quantity_needed end)
               order by c.sort_order, md->>'action'), '[]'::jsonb) as list,
             coalesce(sum(case when md->>'action' in ('add', 'extra') then c.extra_price else 0 end), 0) as extra,
             left(string_agg(case md->>'action'
                               when 'remove' then 'sin ' || c.name
                               when 'extra' then 'extra ' || c.name
                               else '+ ' || c.name end, ' · ' order by c.sort_order, md->>'action'), 300) as label
        from jsonb_array_elements(r.modifiers) md
        join public.menu_item_components c
          on c.id = public.try_uuid(md->>'component_id') and c.menu_item_id = r.menu_item_id
    ) mo
    cross join lateral (
      select round(
        coalesce(v.price, m.price, 0)
        + case when r.combo then coalesce(m.combo_extra_price, 0) else 0 end
        + mo.extra
      , 2) as unit_price
    ) u
    where u.unit_price > 0
  )
  select coalesce(jsonb_agg(line), '[]'::jsonb), coalesce(sum(subtotal), 0)
    into v_lines, v_total
  from resolved;

  v_in_count  := jsonb_array_length(v_items);
  v_out_count := jsonb_array_length(v_lines);
  if v_out_count <> v_in_count then
    return jsonb_build_object('ok', false, 'error', 'invalid_items',
      'message', 'Alguno de los productos ya no está disponible. Actualiza la carta.');
  end if;

  if v_total <= 0 and not (v_is_admin and v_order_type = 'reserva') then
    return jsonb_build_object('ok', false, 'error', 'invalid_total',
      'message', 'No pudimos calcular el total del pedido.');
  end if;

  -- ================= 3b) Comprobante por encima del tope (3.3) ==========
  -- A consumidor final se factura hasta el tope de la configuración vigente
  -- (sri_final_consumer_cap, 50 USD por defecto; docs/22 §2.4). El público
  -- elige el comprobante al pedir y, con Facturación encendida, por encima
  -- del tope da su cédula o RUC: con PayPhone (3b) nadie confirma el cobro a
  -- mano. El panel, solo cuando el pedido llega cobrado (cobra en caja); si
  -- no, lo pide confirm_payment al cobrar. Se mide el importe que sumaría la
  -- factura (sri_invoice_amount sobre las líneas ya calculadas y la tarifa de
  -- envío: el IVA por línea y el recargo de servicio), el mismo de
  -- confirm_payment y prepare_invoice (revisión de P2, P2-06). Solo queda
  -- fuera la semilla del DUEÑO, que la crea ya cobrada y orders_auto_invoice
  -- no la factura. La marca la manda el navegador: la del público o la del
  -- personal no exime (P2-10). La semilla web, que entra como invitado, trae
  -- los datos de factura de prueba cuando la base se los pide
  -- (lib/demo/run.ts). Antes de reservar stock o escribir nada.
  if v_billing_type = 'consumidor_final' and v_res_account is null
     and (not v_is_admin or v_pay_status = 'pagada')
     and not (v_is_owner and public.is_demo_order(v_client_ref))
     and public.is_module_enabled('module_facturacion') then
    if public.sri_buyer_required(v_branch, public.sri_invoice_amount(v_branch, v_lines, v_fee)) then
      return public.billing_required_response(v_branch, not v_is_admin);
    end if;
  end if;

  -- ================= 4) Reserva de stock (solo platos con receta) ======
  with raw as (
    select (it->>'menu_item_id')::uuid as menu_item_id,
           coalesce(public.try_int(it->>'quantity'), 1) as quantity,
           case when jsonb_typeof(it->'modifiers') = 'array' then it->'modifiers' else '[]'::jsonb end as modifiers,
           coalesce(nullif(it->>'variant_key', ''), nullif(it->>'variant_label', '')) as variant_ref,
           (lower(coalesce(it->>'combo', 'false')) in ('true', 't', '1')) as combo
    from jsonb_array_elements(v_items) it
  ),
  needs as (
    -- F-133: la receta de su variante (si no tiene, la del plato) y, en
    -- combo, lo que agrega el combo.
    select rc.inventory_item_id as iid, rc.quantity_needed * r.quantity as needed
      from raw r
      cross join lateral public.recipe_lines_for(
        r.menu_item_id, public.menu_variant_key(r.menu_item_id, r.variant_ref, null), r.combo) rc
    union all
    -- H28: lo que agrega o quita cada cambio de ingrediente, por componente.
    select c.inventory_item_id,
           case when md->>'action' = 'remove' then -c.quantity_needed else c.quantity_needed end * r.quantity
      from raw r
      cross join jsonb_array_elements(r.modifiers) md
      join public.menu_item_components c
        on c.id = public.try_uuid(md->>'component_id') and c.menu_item_id = r.menu_item_id
     where c.inventory_item_id is not null and c.quantity_needed > 0
  )
  select array_agg(iid order by iid), array_agg(needed order by iid)
    into v_ids, v_needs
  from (
    select iid, round(sum(needed), 3) as needed
      from needs
     group by iid
    having sum(needed) > 0
  ) n;

  -- 4.4: una reserva no aparta sus ingredientes al reservarse (puede ser
  -- para dentro de semanas): se descuentan cuando la cocina la empieza, el
  -- día de la reserva (order_status_guard v3).
  v_defer := v_order_type = 'reserva' and coalesce(array_length(v_ids, 1), 0) > 0
             and (v_append_id is null or (v_append.stock_deferred and v_append.stock_consumed is null));
  if not v_defer and v_ids is not null and array_length(v_ids, 1) > 0 then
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
        from jsonb_array_elements(v_items) it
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

    -- H34: cada descuento es un movimiento de venta al costo promedio vigente.
    for i in 1 .. array_length(v_ids, 1) loop
      v_move := public.inventory_apply(v_ids[i], 'venta', -v_needs[i], null, v_order_id, null, null, now());
      if coalesce(v_move->>'ok', 'false') <> 'true' then
        return v_move;
      end if;
    end loop;

    select coalesce(jsonb_object_agg(t.id::text, t.n), '{}'::jsonb)
      into v_consumed
    from unnest(v_ids, v_needs) as t(id, n);
  end if;

  -- ================= 5) Escritura =====================================
  if v_append_id is not null then
    v_order_id := v_append_id;
    update public.orders
       set subtotal = subtotal + v_total,
           total = total + v_total,
           stock_consumed = case when v_consumed = '{}'::jsonb then stock_consumed
                                 else (select coalesce(jsonb_object_agg(k, round(
                                         coalesce((stock_consumed->>k)::numeric, 0)
                                         + coalesce((v_consumed->>k)::numeric, 0), 3)), '{}'::jsonb)
                                         from (select jsonb_object_keys(coalesce(stock_consumed, '{}'::jsonb)) as k
                                               union select jsonb_object_keys(v_consumed)) ks) end,
           status = case when status = 'entregado' then 'preparando'::public.order_status else status end
     where id = v_append_id;
    insert into public.order_events (order_id, event, actor, note, total)
    values (v_append_id, 'ajuste', v_uid,
            left(format('Agregado en el local: %s plato(s) por %s', v_out_count, v_total), 300), v_total);
  else
  insert into public.orders (
    id, client_ref, customer_name, customer_phone, customer_id, created_by,
    order_type, status, payment_status, payment_method, paid_at, paid_by,
    subtotal, total, delivery_fee, delivery_fee_source, branch_id, channel, notes,
    reservation_at, people_count, table_number,
    address, delivery_reference,
    billing_type, billing_name, billing_id, billing_email, billing_address,
    payment_receipt_url, stock_consumed, stock_deferred,
    consent_version, consent_at, allergy_notes, health_consent_at, loyalty_member_id,
    online_payment, reservation_account_id, receipt_deadline_at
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
    case when v_pay_status = 'pagada' then v_uid end,
    v_total,
    v_total + v_fee,
    v_fee,
    v_fee_source,
    v_branch,
    v_channel,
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
    v_defer,
    v_consent,
    case when v_consent is not null then now() end,
    v_allergy,
    case when v_allergy is not null or v_line_allergens then now() end,
    v_loyalty,
    v_online,
    v_res_account,
    v_receipt_deadline
  );
  end if;

  insert into public.order_items (
    id, order_id, menu_item_id, name, variant_label, variant_key, quantity, unit_price, subtotal, combo, notes, modifiers_label,
    parent_item_id, allergens, preordered
  )
  select
    (l->>'id')::uuid,
    v_order_id,
    (l->>'menu_item_id')::uuid,
    l->>'name',
    l->>'variant_label',
    l->>'variant_key',
    (l->>'quantity')::int,
    (l->>'unit_price')::numeric,
    (l->>'subtotal')::numeric,
    (l->>'combo')::boolean,
    l->>'notes',
    l->>'modifiers_label',
    (select (p->>'id')::uuid from jsonb_array_elements(v_lines) p
      where l->>'parent_idx' is not null and p->>'idx' = l->>'parent_idx'),
    array(select jsonb_array_elements_text(coalesce(l->'allergens', '[]'::jsonb)))::public.allergen[],
    v_preorder and v_append_id is null
  from jsonb_array_elements(v_lines) l
  order by (l->>'idx')::int;

  -- H28: los cambios de cada línea, con el nombre y el precio congelados.
  insert into public.order_item_modifiers (order_item_id, component_id, name, action, price_delta, inventory_item_id, quantity_delta)
  select (l->>'id')::uuid, public.try_uuid(md->>'component_id'), md->>'name', md->>'action',
         (md->>'price_delta')::numeric, public.try_uuid(md->>'inventory_item_id'), (md->>'quantity_delta')::numeric
    from jsonb_array_elements(v_lines) l
    cross join jsonb_array_elements(coalesce(l->'modifiers', '[]'::jsonb)) md;

  -- H15a: la ubicación validada arriba (coordenadas ya redondeadas a ~11 m).
  if v_loc_info is not null then
    insert into public.order_delivery (order_id, lat, lng, source, accuracy_m, zone_id, cell_id, distance_km)
    values (v_order_id, v_loc_lat, v_loc_lng, v_loc_source, v_loc_acc::int,
            (v_loc_info->>'zone_id')::uuid, v_loc_info->>'cell_id',
            (v_origin->>'distance_km')::numeric);
  end if;

  if v_append_id is not null then
    return jsonb_build_object('ok', true, 'order_id', v_order_id,
      'total', (select total from public.orders where id = v_order_id),
      'added', v_total, 'items', v_out_count, 'appended', true);
  end if;
  -- 6.4: con la transferencia sin captura, hasta cuándo puede subirla.
  return jsonb_build_object('ok', true, 'order_id', v_order_id, 'total', v_total + v_fee,
    'delivery_fee', v_fee, 'items', v_out_count)
    || case when v_receipt_deadline is not null
            then jsonb_build_object('receipt_deadline_at', v_receipt_deadline) else '{}'::jsonb end;

exception
  when unique_violation then
    -- Dos reintentos a la vez con la misma clave: el segundo devuelve el
    -- pedido que ganó la carrera (el stock ya se descontó una sola vez).
    if v_client_ref is not null then
      select id, total, receipt_deadline_at into v_existing from public.orders where client_ref = v_client_ref;
      if found then
        return jsonb_build_object('ok', true, 'order_id', v_existing.id, 'total', v_existing.total,
          'items', (select count(*) from public.order_items where order_id = v_existing.id),
          'duplicate', true)
          || case when v_existing.receipt_deadline_at is not null
                  then jsonb_build_object('receipt_deadline_at', v_existing.receipt_deadline_at) else '{}'::jsonb end;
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

-- ---------------------------------------------------------------------
-- La cortesía usa la receta de su variante.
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
  v_vkey     text;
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
  -- F-37 (B9.1): un pedido de otro negocio no existe para quien llama.
  if not found or not public.order_in_my_tenant(v_id) then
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
    select e->>'label', e->>'key' into v_vlabel, v_vkey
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
       from public.recipe_lines_for(v_menu.id, v_vkey, false) rc where rc.quantity_needed > 0),
    v_label);
  if coalesce(v_take->>'ok', 'false') <> 'true' then
    return v_take;
  end if;
  insert into public.order_items (order_id, menu_item_id, name, variant_label, variant_key, quantity, unit_price, subtotal, line_kind)
  values (v_id, v_menu.id, left(v_menu.name, 140), left(v_vlabel, 40), v_vkey, v_qty, 0, 0, 'cortesia')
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

-- ---------------------------------------------------------------------
-- Finanzas → Platos: el costo de cada línea vendida, con su variante y combo.
-- ---------------------------------------------------------------------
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
  -- F-133: cada línea vendida cuesta la receta de su variante (si no tiene,
  -- la del plato) más la del combo, al costo promedio vigente.
  with sold as (
    select oi.menu_item_id, sum(oi.quantity)::int as units, round(sum(oi.subtotal), 2) as revenue,
           round(sum(oi.quantity * lc.cost), 2) as cogs
      from public.orders o join public.order_items oi on oi.order_id = o.id
      left join lateral (
        select sum(rl.quantity_needed * i.avg_cost) as cost
          from public.recipe_lines_for(oi.menu_item_id,
                 public.menu_variant_key(oi.menu_item_id, oi.variant_key, oi.variant_label), oi.combo) rl
          join public.inventory_items i on i.id = rl.inventory_item_id
      ) lc on true
     where o.status <> 'cancelada' and public.order_sale_at(o) >= v_tf and public.order_sale_at(o) < v_tt and oi.menu_item_id is not null
       and oi.line_kind = 'normal'
     group by oi.menu_item_id
  ),
  -- El costo de una unidad: el promedio de sus variantes, como el precio (sin combo).
  recipe as (
    select k.menu_item_id,
           round(avg(k.cost), 4) as cost,
           max(k.lines) as lines,
           max(k.without_cost) as without_cost
      from (
        select mi.id as menu_item_id, vk.key,
               sum(rl.quantity_needed * i.avg_cost) as cost,
               count(*) as lines,
               count(*) filter (where i.avg_cost = 0) as without_cost
          from public.menu_items mi
          cross join lateral (
            select e->>'key' as key
              from jsonb_array_elements(case when jsonb_typeof(mi.variants) = 'array' and jsonb_array_length(mi.variants) > 0
                                             then mi.variants else '[{}]'::jsonb end) e
          ) vk
          cross join lateral public.recipe_lines_for(mi.id, vk.key, false) rl
          join public.inventory_items i on i.id = rl.inventory_item_id
         group by mi.id, vk.key
      ) k
     group by k.menu_item_id
  ),
  dish as (
    select mi.id, mi.name, mi.category, mi.is_active,
           case when jsonb_typeof(mi.variants) = 'array' and jsonb_array_length(mi.variants) > 0
                then (select round(avg((v->>'price')::numeric), 2) from jsonb_array_elements(mi.variants) v where v->>'price' ~ '^[0-9.]+$')
                else mi.price end as price,
           rc.cost, rc.lines, rc.without_cost,
           coalesce(s.units, 0) as units, coalesce(s.revenue, 0) as revenue, s.cogs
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
           'cogs', case when d.cost is not null then coalesce(d.cogs, 0) end,
           'contribution', case when d.cost is not null then round(d.revenue - coalesce(d.cogs, 0), 2) end
         ) order by case when d.cost is not null then d.revenue - coalesce(d.cogs, 0) end desc nulls last, d.revenue desc), '[]'::jsonb)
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

-- ---------------------------------------------------------------------
-- Compras sugeridas: cada plato una vez, aunque tenga varias recetas.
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
  )
  select i.id, i.name, i.unit, i.quantity, i.min_quantity,
         round(coalesce(p.total, 0) / (cfg.weeks * 7), 3) as daily_demand,
         case when coalesce(p.total, 0) > 0
              then round(i.quantity / (p.total / (cfg.weeks * 7)), 1) end as coverage_days,
         cfg.lead, cfg.safety,
         greatest(0, round(
           coalesce(p.total, 0) / (cfg.weeks * 7) * (7 + cfg.lead + cfg.safety)
           + coalesce(i.min_quantity, 0) - i.quantity, 3)) as suggested_qty,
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
            where r.inventory_item_id = i.id
         ), '[]'::jsonb) as dishes
    from public.inventory_items i
    cross join cfg
    left join per_item p on p.item_id = i.id
   order by suggested_qty desc, coverage_days nulls last, i.name;
$$;

revoke all on function public.inventory_coverage_rows(integer) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- set_recipe v4: la receta del plato, la de cada variante y la del combo.
-- ---------------------------------------------------------------------
create or replace function public.set_recipe(p_menu_item_id uuid, p_target_batch integer, p_rows jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $fn$
declare
  v_n    int;
  v_menu public.menu_items%rowtype;
  v_keys text[];
  v_bad  text;
begin
  -- DR34 (B9.1): el dueño o quien lleva el inventario.
  if not (public.is_admin() or public.has_tenant_permission('inventory.manage')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño o quien lleva el inventario edita recetas.');
  end if;
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'La receta debe ser una lista de ingredientes.');
  end if;
  -- La forma de cada fila, antes de leer nada como uuid, número o booleano.
  if exists (
    select 1 from jsonb_array_elements(p_rows) r
    where jsonb_typeof(r) <> 'object'
       or public.try_uuid(r->>'inventory_item_id') is null
       or public.try_numeric(r->>'quantity_needed') is null
       or public.try_numeric(r->>'quantity_needed') <= 0
       or (r ? 'combo' and jsonb_typeof(r->'combo') not in ('boolean', 'null'))
       or (r ? 'variant_key' and jsonb_typeof(r->'variant_key') not in ('string', 'null'))
  ) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Cada ingrediente necesita un id válido y una cantidad mayor que cero.');
  end if;
  select * into v_menu from public.menu_items where id = p_menu_item_id;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'invalid_items', 'message', 'El plato no existe.');
  end if;
  -- F-133: la variante tiene que ser del plato.
  v_keys := array(select e->>'key' from jsonb_array_elements(
                    case when jsonb_typeof(v_menu.variants) = 'array' then v_menu.variants else '[]'::jsonb end) e);
  select r->>'variant_key' into v_bad
    from jsonb_array_elements(p_rows) r
   where nullif(r->>'variant_key', '') is not null and not (r->>'variant_key' = any(v_keys))
   limit 1;
  if v_bad is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('«%s» no es una variante de este plato.', left(v_bad, 40)));
  end if;
  -- Lo que agrega el combo: solo si el plato tiene combo, y sin variante.
  if exists (select 1 from jsonb_array_elements(p_rows) r where coalesce((r->>'combo')::boolean, false)) then
    if coalesce(v_menu.combo_extra_price, 0) <= 0 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Este plato no tiene combo: quita lo que agrega el combo.');
    end if;
    if exists (select 1 from jsonb_array_elements(p_rows) r
                where coalesce((r->>'combo')::boolean, false) and nullif(r->>'variant_key', '') is not null) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Lo que agrega el combo es uno solo para el plato, sin variante.');
    end if;
  end if;
  if (select count(*) <> count(distinct (coalesce(nullif(r->>'variant_key', ''), ''),
                                         coalesce((r->>'combo')::boolean, false),
                                         r->>'inventory_item_id'))
        from jsonb_array_elements(p_rows) r) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Hay un ingrediente repetido en la misma receta.');
  end if;
  if exists (select 1 from jsonb_array_elements(p_rows) r
              where not exists (select 1 from public.inventory_items i
                                 where i.id = (r->>'inventory_item_id')::uuid)) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Un ingrediente de la receta ya no existe en el inventario.');
  end if;

  update public.menu_items
     set target_batch = greatest(0, coalesce(p_target_batch, 0)), updated_at = now()
   where id = p_menu_item_id;

  -- Reemplaza todas las recetas del plato (la suya, las de sus variantes y la del combo).
  delete from public.recipes where menu_item_id = p_menu_item_id;
  insert into public.recipes (menu_item_id, inventory_item_id, quantity_needed, variant_key, is_combo)
  select p_menu_item_id, (r->>'inventory_item_id')::uuid, round((r->>'quantity_needed')::numeric, 3),
         nullif(r->>'variant_key', ''), coalesce((r->>'combo')::boolean, false)
    from jsonb_array_elements(p_rows) r;

  get diagnostics v_n = row_count;
  return jsonb_build_object('ok', true, 'rows', v_n);
exception when others then
  raise warning 'set_recipe falló: % / %', sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error', 'message', 'No se pudo guardar la receta.');
end;
$fn$;

revoke all on function public.set_recipe(uuid, integer, jsonb) from public, anon;
grant execute on function public.set_recipe(uuid, integer, jsonb) to authenticated;
