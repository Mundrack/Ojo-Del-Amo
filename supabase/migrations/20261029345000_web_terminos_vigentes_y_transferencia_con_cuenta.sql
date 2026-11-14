-- =====================================================================
-- Los términos que valen son los vigentes (D81, F-339) y la transferencia
-- del público solo con la cuenta guardada (D82, F-349). Revisión E5 del
-- 29-oct, bloque E6b-Web.
--
-- D81 · F-339: create_order y guard_profile rechazaban solo una versión de
-- la política ANTERIOR a app_settings.privacy_version. Un navegador
-- alterado mandaba una fecha futura (por ejemplo 2999-12-31) y
-- orders.consent_version, la prueba de qué aceptó la persona (LOPDP),
-- guardaba una versión que nunca se publicó.
--   · create_order v29 = la v28 de D74 (20261029300000; D84) con «<>» en
--     lugar de «<»: el
--     público acepta solo la vigente. El código sigue consent_outdated; el
--     mensaje dice «cambió» o «no es la vigente». create_reservation pasa
--     por create_order, así que vale igual para las reservas.
--   · guard_profile v4 = v3 (20261010090000) con el mismo cambio al
--     actualizar el perfil (el trigger no se vuelve a crear).
--   Desde aquí el código (PRIVACY_VERSION) y la base suben la versión en la
--   misma ventana: mientras no coincidan, la web responde consent_outdated
--   (D7 de docs/00).
--
-- D82 · F-349: sin cuenta bancaria guardada la web ofrecía la transferencia,
-- create_order la aceptaba con su plazo de captura y el cliente leía «Los
-- datos de la cuenta aún no están configurados».
--   · get_payment_options v5 = v4 (20261027470000) + transfer: si existe la
--     fila de payment_settings (banco, tipo, número y titular son NOT NULL).
--   · create_order v29: el público que elige transferencia sin cuenta recibe
--     payment_not_allowed, sin escribir nada. El dueño, el personal y las
--     cuentas de una reserva no pasan por esa regla, como hoy.
--   · create_reservation v4 = v3 (20261028010000) + el mismo rechazo para el
--     anticipo del público (sus cuentas no miran las formas de pago).
--   La cuenta de prueba de la base nueva la ponen la CI y ci:local, nunca
--   la semilla (supabase/seed.sql, D82); la base del dueño no la recibe.
--
-- D84 (integración del lote 1): 20261029300000 (D74) también redefine
-- create_order; esta versión se arma sobre aquella, con sus cambios y los
-- de D81 y D82, para no deshacer el total que vio la caja (F-257) ni el
-- servicio de todas las líneas (F-261).
--
-- Firmas, permisos y lo demás no cambian; los comentarios suman D81 y D82.
-- Idempotente (create or replace) y no destructiva: no cambia datos.
-- Pruebas: scripts/sql/verificar-pedido-guiado.sql §8 y §9,
-- tests/unit/web-terminos-y-transferencia-sql.test.ts y verify:schema.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) D82: si hay cuenta para la transferencia (get_payment_options v5)
-- ---------------------------------------------------------------------
create or replace function public.get_payment_options()
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select jsonb_build_object(
    'card_on_site', coalesce(ps.card_on_site, true),
    'cash_on_pickup', coalesce(ps.cash_on_pickup, false),
    'cash_on_delivery', coalesce(ps.cash_on_delivery, false),
    -- 3b: la tarjeta en línea, con el interruptor y las claves de PayPhone.
    'card_online', coalesce(ps.card_online, false)
      and exists (select 1 from public.integration_secrets s
                   where s.tenant_id = public.current_tenant_id() and s.provider = 'payphone'),
    'invoicing_on', public.is_module_enabled('module_facturacion'),
    'final_consumer_cap', public.sri_final_consumer_cap(public.default_branch_id()),
    -- F-136: el porcentaje de servicio en el local, para avisarlo.
    'service_charge_pct', public.service_charge_pct(public.default_branch_id()),
    -- D82 (F-349): si hay cuenta guardada para la transferencia (la fila
    -- existe solo con banco, tipo, número y titular: todos NOT NULL).
    'transfer', ps.id is not null)
  from (select 1) as one
  left join public.payment_settings ps on ps.id = 1;
$$;

revoke all on function public.get_payment_options() from public;
grant execute on function public.get_payment_options() to anon, authenticated;
comment on function public.get_payment_options() is
  '1.7: formas de pago que la web ofrece al público ({card_on_site, cash_on_pickup, cash_on_delivery}; desde 3b, card_online: el interruptor y las claves de PayPhone); sin fila, los valores por defecto. 3.3: también invoicing_on (Facturación encendida) y final_consumer_cap (el tope de consumidor final de la sucursal principal, la de la web y la de «Nueva orden»), para pedir los datos del comprador antes de cobrar. F-136: service_charge_pct, el porcentaje de servicio que se suma en el local (restaurante y reserva), para avisarlo en «Tu pedido». El cuadro «Cobrar» de un pedido guardado usa get_charge_rule (el tope de su sucursal y el importe de su factura). D82 (29-oct, F-349): transfer, si hay cuenta guardada en Configuración → Pagos (la fila de payment_settings); sin ella la web no ofrece la transferencia y create_order y create_reservation se la rechazan al público (payment_not_allowed).';

-- ---------------------------------------------------------------------
-- 2) D81 y D82 en create_order (v29, sobre la v28 de D74)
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
  -- F-136: el servicio del pedido (solo en mesa y en las reservas).
  v_service      numeric(12,2) := 0;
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
  -- F-85 · el rechazo de receipt_claim (null si el archivo sirve).
  v_claim          jsonb;
  -- F-247 · por qué la orden sin cobrar no admite más platos (null si sí).
  v_blocker        text;
  -- F-257 · el total que mostró «Cobrar» en «Nueva orden» y el que suma la base.
  v_expected       numeric;
  v_sum            numeric(12,2);
begin
  v_is_owner := public.is_admin();
  -- Desde G03, el personal con orders.create registra pedidos como el panel
  -- (sin límites de intentos ni consentimiento); su sucursal se valida abajo.
  v_is_admin := v_is_owner or public.has_permission('orders.create');

  -- ================= -2) Reserva por cuentas (6.1 B) ===================
  if v_append_id is not null then
    select * into v_append from public.orders where id = v_append_id for update;
    -- F-247 (28-oct): también la orden sin cobrar que no es de una reserva
    -- (el ticket de una mesa o para llevar; solo la manda append_order_items).
    -- Solo el personal, y las reglas viven solo en order_items_blocker: se
    -- vuelven a mirar aquí, con la fila ya bloqueada. La cuenta de una
    -- reserva sigue como antes, con su mensaje.
    if found and v_append.reservation_account_id is null then
      if not v_is_admin then
        return jsonb_build_object('ok', false, 'error', 'forbidden',
          'message', 'Solo el personal agrega platos.');
      end if;
      v_blocker := public.order_items_blocker(v_append);
      if v_blocker is not null then
        return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', v_blocker);
      end if;
    elsif not found or v_append.status = 'cancelada' or v_append.payment_status <> 'pendiente' then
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
  -- anterior no vale. D81 (F-339): una posterior tampoco, porque nunca se
  -- publicó; orders.consent_version guarda solo la versión vigente.
  select value #>> '{}' into v_policy from public.app_settings where key = 'privacy_version';
  if not v_is_admin and v_policy ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' and v_consent <> v_policy then
    return jsonb_build_object('ok', false, 'error', 'consent_outdated',
      'message', case when v_consent < v_policy
                      then 'La política de privacidad cambió. Vuelve a aceptarla para continuar.'
                      else 'La versión de los términos que aceptaste no es la vigente. Recarga la página y vuelve a aceptarlos.' end);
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
    -- D82 (F-349): la transferencia del público va a la cuenta guardada en
    -- Configuración → Pagos; sin ella, la web no la ofrece y aquí se rechaza.
    if v_payment = 'transferencia' and (v_pay_opts->>'transfer') is distinct from 'true' then
      return jsonb_build_object('ok', false, 'error', 'payment_not_allowed',
        'message', case when v_order_type = 'reserva'
                        then 'Por ahora no recibimos reservas por la web: falta la cuenta para el anticipo. Escríbenos por WhatsApp.'
                        else 'Por ahora no recibimos transferencias por la web: elige otra forma de pago o escríbenos por WhatsApp.' end);
    end if;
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
  -- F-247: al agregar a una orden (ojo.append_order) no se toma nada de
  -- p_order: el estado y el cobro siguen siendo los de la orden.
  if v_is_admin and v_res_account is null and v_append_id is null then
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
  -- F-136: el servicio, sobre la base sin IVA de las líneas (la cuenta que
  -- recibe platos lleva el de su tipo).
  if v_append_id is not null then
    -- F-261 (D74): al agregar, el servicio es el de TODAS las líneas de la
    -- orden, con un solo redondeo, como si se hubieran pedido de una vez.
    -- v_service queda como la diferencia con el que ya tenía: la escritura
    -- de la sección 5 la suma y la orden queda con el servicio de todo.
    v_service := public.order_lines_service(v_branch, coalesce(v_append.order_type::text, v_order_type),
                   (select coalesce(jsonb_agg(jsonb_build_object('menu_item_id', oi.menu_item_id,
                                                                 'quantity', oi.quantity,
                                                                 'subtotal', oi.subtotal)), '[]'::jsonb)
                      from public.order_items oi where oi.order_id = v_append_id) || v_lines)
                 - v_append.service_charge;
  else
    v_service := public.order_lines_service(v_branch, v_order_type, v_lines);
  end if;
  -- F-257 (D74): «Nueva orden» → «Cobrar» manda expected_total, el total que
  -- mostró el cuadro (con el servicio que calculó quote_service_charge). Si
  -- la base suma otra cosa, no se crea cobrado un pedido por un monto que
  -- nadie vio. Solo el pedido que el panel registra cobrado; la web, la API
  -- y lo que no llega cobrado, como antes. Antes de reservar stock o escribir.
  if v_is_admin and v_append_id is null and v_res_account is null and v_pay_status = 'pagada'
     and coalesce(jsonb_typeof(p_order->'expected_total'), 'null') <> 'null' then
    v_expected := public.try_numeric(p_order->>'expected_total');
    if v_expected is null then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'El total del cobro no tiene el formato esperado.');
    end if;
    v_sum := v_total + v_fee + v_service;
    if round(v_expected, 2) <> v_sum then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'El total cambió mientras cobrabas: ahora suma '
          || case when v_sum = trunc(v_sum) then trunc(v_sum)::text
                  else replace(to_char(v_sum, 'FM999999990.00'), '.', ',') end
          || ' USD. Revísalo y vuelve a cobrar.');
    end if;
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
  -- confirm_payment y prepare_invoice (revisión de P2, P2-06). Desde F-18
  -- no hay excepción para la semilla de demostración. Antes de reservar
  -- stock o escribir nada.
  if v_billing_type = 'consumidor_final' and v_res_account is null
     and (not v_is_admin or v_pay_status = 'pagada')
     and public.is_module_enabled('module_facturacion') then
    if public.sri_buyer_required(v_branch, public.sri_invoice_amount(v_branch, v_lines, v_fee) + v_service) then
      return public.billing_required_response(v_branch, not v_is_admin);
    end if;
  end if;

  -- ================= 3c) La captura que llega al crear (F-85) ===========
  -- La regla de attach_order_receipt: el archivo existe en payment-receipts,
  -- es de la última hora (receipt_claim, que turna por archivo a quien lo
  -- liga) y no está en otro pedido ni pago (receipt_in_use). Va después de
  -- las demás validaciones y antes de reservar stock o escribir nada.
  if nullif(p_order->>'payment_receipt_url', '') is not null then
    v_claim := public.receipt_claim(p_order->>'payment_receipt_url');
    if v_claim is not null then
      return v_claim;
    end if;
    -- Un reintento con la misma clave (DR42) que llegó a la vez esperó el
    -- candado: su pedido ya existe y lo devuelve el manejador de la carrera
    -- de abajo (unique_violation), como sin captura.
    if v_client_ref is not null
       and exists (select 1 from public.orders where client_ref = v_client_ref) then
      raise unique_violation using message = 'create_order: la misma clave ya creó su pedido (F-85)';
    end if;
    if public.receipt_in_use(p_order->>'payment_receipt_url') then
      return jsonb_build_object('ok', false, 'error', 'in_use',
        'message', 'Esa captura ya está en otro pedido: sube la de este pedido.');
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
           service_charge = service_charge + v_service,
           total = total + v_total + v_service,
           stock_consumed = case when v_consumed = '{}'::jsonb then stock_consumed
                                 else (select coalesce(jsonb_object_agg(k, round(
                                         coalesce((stock_consumed->>k)::numeric, 0)
                                         + coalesce((v_consumed->>k)::numeric, 0), 3)), '{}'::jsonb)
                                         from (select jsonb_object_keys(coalesce(stock_consumed, '{}'::jsonb)) as k
                                               union select jsonb_object_keys(v_consumed)) ks) end,
           status = case when status = 'entregado' then 'preparando'::public.order_status else status end,
           -- F-248: una línea con alergias deja la fecha del permiso de salud
           -- (si la orden no la tenía): al retirarla, la conservación y
           -- «Borrar mi cuenta» borran también estas alergias.
           health_consent_at = coalesce(health_consent_at, case when v_line_allergens then now() end)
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
    online_payment, reservation_account_id, receipt_deadline_at, service_charge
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
    v_total + v_fee + v_service,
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
    v_receipt_deadline,
    v_service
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
  return jsonb_build_object('ok', true, 'order_id', v_order_id, 'total', v_total + v_fee + v_service,
    'delivery_fee', v_fee, 'service_charge', v_service, 'items', v_out_count)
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
comment on function public.create_order(jsonb, jsonb) is
  'Única vía pública para crear pedidos. Valida y recalcula todo en el servidor, exige el consentimiento vigente, guarda alergias solo con autorización, valida cédula/RUC, teléfono y dirección, limita intentos por IP, teléfono y en total, es idempotente por client_ref, reserva stock con locks ordenados y devuelve {ok:false, error, message} ante cualquier rechazo. Desde H11a, un pedido creado por el admin queda sin customer_id y con created_by = admin. Desde H15a acepta una ubicación de entrega opcional (module_mapa). Desde H16 el admin puede vincular un cliente frecuente con consentimiento vigente (module_clientes). Desde DR22 suma al total la tarifa de envío por distancia (o la que fija el admin) y la guarda en delivery_fee con su origen. Desde G02 pone la sucursal y el canal del pedido. Desde G03 el personal con orders.create registra pedidos en su alcance, y cobrar pide payments.confirm. Desde G05, con module_caja, cobrar en efectivo pide el turno abierto. Desde H34 cada descuento de stock es un movimiento de inventario con su costo. Desde H28 acepta por línea modifiers = [{component_id, action}] (quitar, agregar, extra) con module_personalizacion: el precio y el stock se recalculan por componente y lo que mande el cliente se ignora. Desde 1.7 el público solo paga con lo que la web ofrece para su tipo de pedido (payment_not_allowed): efectivo en la mesa, tarjeta en el local para la mesa y para llevar (card_on_site), efectivo al retirar o contra entrega solo si el dueño lo enciende (cash_on_pickup, cash_on_delivery), la reserva solo por transferencia y toda transferencia con su comprobante (receipt_required); el dueño y el personal registran cualquier forma. Desde 3.3, a consumidor final no pasa del tope de la configuración vigente (sri_final_consumer_cap, 50 USD por defecto) cuando Facturación está encendida: el público siempre y el panel cuando el pedido llega cobrado reciben billing_required. Desde la revisión de P2 se mide el importe que sumaría la factura (sri_invoice_amount: el IVA por línea y el recargo de servicio, como prepare_invoice). Desde 3b, la tarjeta en línea (PayPhone): solo la web, en domicilio y para llevar, con card_online encendido (online_payment = true); el cobro lo confirma PayPhone. Desde 6.1 (pedido guiado): el público elige el local entre las sucursales abiertas con web_orders; la mesa no pasa del table_count de la sucursal; cada línea puede traer addons = [{menu_item_id, quantity}] de una categoría is_addon, que van como líneas hijas (parent_item_id, cantidad por la del plato, precio de la carta) y cuentan para el tope de 50; allergens = claves del enum allergen, con health_consent como allergy_notes; y un plato de una categoría reservation_only solo se vende en una reserva desde reservation_specials_min_people personas, salvo also_regular (item_not_available). Desde 6.1 B (reservas por cuentas): con el ajuste local ojo.reservation_account (solo lo ponen create_reservation y add_order_items) el pedido nace como la cuenta de una reserva: sin cobrar y en «nueva», sin contar intentos ni el tope de impagos por teléfono (se cuentan en la reserva), sin comprobante (va en los pagos de la reserva) y con el tope de consumidor final al cobrar; con ojo.reservation_preorder sus líneas quedan como pedidas al reservar. Con ojo.append_order agrega las líneas al pedido de una cuenta sin cobrar (los mismos precios, stock y reglas; sin la ventana de la reserva; si ya estaba servido vuelve a la cocina). Desde 6.1 (22-oct): a domicilio con ubicación, el público recibe del local abierto con web_orders más cercano a su punto (delivery_origin; el local que mande se ignora) y la tarifa y la distancia se miden desde ese local; el personal, desde el suyo. Desde 6.4 (B6.1): la transferencia del público puede llegar sin captura; el pedido nace con receipt_deadline_at (2 horas, 24 si es una reserva; Configuración → Datos) y lo devuelve, la captura llega con attach_order_receipt y sin ella la cocina no lo empieza (order_status_guard). Desde B9.3 (F-129) el personal registra un pedido pendiente o pagado (nunca reembolsado: eso sale de decide_refund) y el pagado pide su forma de pago; y (F-135) con el mapa encendido y tramos de tarifa, el público manda su ubicación a domicilio (invalid_location). Desde F-85 (B9.1): con captura (payment_receipt_url), de quien sea, la regla de attach_order_receipt (receipt_claim y receipt_in_use): el archivo existe en payment-receipts, es de la última hora y no está en otro pedido ni pago (receipt_not_found, in_use), con el candado por archivo; después de las demás validaciones y antes de reservar stock. Desde F-18 no hay excepción para la semilla. Desde F-247 (28-oct), con ojo.append_order también agrega a una orden sin cobrar que no es de una reserva (el ticket de una mesa o para llevar; solo lo pone append_order_items): solo el personal y si order_items_blocker no la frena, sin tomar de p_order el estado ni el cobro; si ya estaba servida vuelve a la cocina. Desde F-248, al agregar una línea con alergias a una orden sin permiso de salud, la orden guarda su fecha (health_consent_at), para que esas alergias se borren con él. Desde F-257 (29-oct, D74): cuando el panel registra un pedido cobrado con expected_total (el total que mostró «Cobrar», con el servicio que calculó quote_service_charge), no lo crea si la base suma otra cosa (invalid_state con el total; un expected_total que no es un número, invalid_input); sin él, la web y la API, como antes. Desde F-261 (D74), en modo agregar el servicio se recalcula sobre todas las líneas de la orden (un solo redondeo, como en una sola tanda). Desde D81 (29-oct, F-339) el público acepta solo la versión vigente de la política (app_settings.privacy_version): una anterior o una que no se publicó responde consent_outdated, y orders.consent_version guarda solo la vigente. Desde D82 (29-oct, F-349) la transferencia del público solo con la cuenta guardada (get_payment_options.transfer): sin ella, payment_not_allowed; el dueño, el personal y las cuentas de una reserva no pasan por esa regla (create_reservation la mira para el anticipo).';

-- ---------------------------------------------------------------------
-- 3) D82 en la reserva del público (create_reservation v4)
-- ---------------------------------------------------------------------
create or replace function public.create_reservation(p_reservation jsonb, p_accounts jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max_accounts constant int := 8;
  -- El tope de un pago de la reserva (reservation_payments_amount_range).
  c_max_payment  constant numeric := 100000;
  v_uid       uuid := auth.uid();
  v_is_owner  boolean := public.is_admin();
  v_is_admin  boolean;
  v_ref       uuid;
  v_found     uuid;
  v_branch    uuid;
  v_at        timestamptz;
  v_people    int;
  v_name      text;
  v_phone     text;
  v_plan      text;
  v_method    text;
  v_receipt   text;
  v_paid_now  boolean;
  v_session   uuid;
  v_res       uuid := gen_random_uuid();
  v_names     text[];
  v_count     int;
  v_dishes    int;
  v_acc       record;
  v_account   uuid;
  v_order     jsonb;
  v_r         jsonb;
  v_total     numeric(12,2) := 0;
  v_due       numeric(12,2) := 0;
  v_ip        text;
  v_billing   jsonb;
  v_first     boolean := true;
  -- 6.4 (B6.1, Q-B6.9): el anticipo del público sin captura, hasta cuándo.
  v_deadline  timestamptz;
  -- F-85: el rechazo de receipt_claim (null si el archivo sirve).
  v_claim     jsonb;
begin
  v_is_admin := v_is_owner or public.has_permission('orders.create');
  if p_reservation is null or jsonb_typeof(p_reservation) <> 'object'
     or p_accounts is null or jsonb_typeof(p_accounts) <> 'array' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos de la reserva.');
  end if;

  -- El mismo intento no crea dos reservas (DR42).
  v_ref := public.try_uuid(p_reservation->>'client_ref');
  if v_ref is not null then
    select id into v_found from public.reservations
     where tenant_id = public.current_tenant_id() and client_ref = v_ref;
    if found then
      return public.reservation_summary(v_found) || jsonb_build_object('duplicate', true);
    end if;
  end if;

  -- Los intentos del público se cuentan una vez por reserva.
  v_phone := nullif(btrim(coalesce(p_reservation->>'customer_phone', '')), '');
  if not v_is_admin then
    v_ip := public.client_ip();
    if public.rate_limit_hit('order_ip_min', v_ip, 10, 60)
       or public.rate_limit_hit('order_ip_hour', v_ip, 40, 3600)
       or (v_phone is not null and public.rate_limit_hit('order_phone_hour',
             regexp_replace(v_phone, '[^0-9]', '', 'g'), 10, 3600))
       or public.rate_limit_hit('order_global', 'all', 120, 600) then
      return jsonb_build_object('ok', false, 'error', 'rate_limited',
        'message', 'Has hecho demasiados intentos seguidos. Espera un minuto y vuelve a intentar.');
    end if;
  end if;

  -- Las cuentas: de 1 a 8, con nombre y sin repetir.
  v_count := jsonb_array_length(p_accounts);
  if v_count not between 1 and c_max_accounts then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Una reserva lleva de 1 a 8 cuentas.');
  end if;
  select array_agg(lower(btrim(coalesce(a->>'name', '')))),
         coalesce(sum(case when jsonb_typeof(a->'items') = 'array' then jsonb_array_length(a->'items') else 0 end), 0)
    into v_names, v_dishes
    from jsonb_array_elements(p_accounts) a;
  if exists (select 1 from unnest(v_names) n where char_length(n) not between 1 and 40)
     or exists (select 1 from jsonb_array_elements(p_accounts) a
                 where a->'items' is not null and jsonb_typeof(a->'items') <> 'array') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Cada cuenta lleva un nombre de 1 a 40 caracteres.');
  end if;
  if (select count(distinct n) from unnest(v_names) n) <> v_count then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Dos cuentas tienen el mismo nombre: cámbiale el nombre a una.');
  end if;
  -- El público reserva con los platos del grupo (para tenerlos listos).
  if not v_is_admin and v_dishes = 0 then
    return jsonb_build_object('ok', false, 'error', 'empty_cart',
      'message', 'Elige al menos un plato para tu reserva.');
  end if;

  -- La reserva: el día y la hora, las personas y el titular.
  v_at := public.try_timestamptz(p_reservation->>'reservation_at');
  v_people := public.try_int(p_reservation->>'people_count');
  v_name := btrim(coalesce(p_reservation->>'customer_name', ''));
  if v_at is null or not isfinite(v_at)
     or v_at < now() - interval '5 minutes' or v_at > now() + interval '90 days' then
    return jsonb_build_object('ok', false, 'error', 'invalid_reservation',
      'message', 'La reserva necesita una fecha y hora futuras, dentro de los próximos 90 días.');
  end if;
  if v_people is null or v_people not between 1 and 50 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Indica para cuántas personas es la reserva (1 a 50).');
  end if;
  if char_length(v_name) not between 1 and 120 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Escribe a nombre de quién es la reserva.');
  end if;
  if (v_phone is not null and (char_length(v_phone) > 30
       or char_length(regexp_replace(v_phone, '[^0-9]', '', 'g')) not between 7 and 15))
     or (not v_is_admin and v_phone is null) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Necesitamos un teléfono válido para la reserva.');
  end if;

  -- El local: el público, uno con pedidos de la web; el personal, uno de su alcance.
  v_branch := public.default_branch_id();
  if coalesce(p_reservation->>'branch_id', '') <> '' then
    select id into v_branch from public.branches
     where id = public.try_uuid(p_reservation->>'branch_id')
       and tenant_id = public.current_tenant_id() and status = 'active'
       and (v_is_admin or web_orders);
    if v_branch is null then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Esa sucursal no existe o no está abierta.');
    end if;
  end if;
  if v_is_admin and not v_is_owner and not public.has_permission('orders.create', v_branch) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para registrar reservas en esa sucursal.');
  end if;

  -- El anticipo. El público: todo o la mitad, por transferencia con su
  -- comprobante. El personal: también «todavía no paga», y si pagó ahora,
  -- cómo (el efectivo entra en su turno abierto, G05).
  v_plan := coalesce(nullif(p_reservation->>'advance_plan', ''), 'total');
  v_method := nullif(p_reservation->>'payment_method', '');
  v_receipt := nullif(p_reservation->>'payment_receipt_url', '');
  v_paid_now := v_is_admin and coalesce(p_reservation->>'paid_now', '') = 'true';
  if v_plan not in ('total', 'mitad', 'ninguno') or (not v_is_admin and v_plan = 'ninguno') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige cuánto se paga ahora: todo o la mitad.');
  end if;
  if v_receipt is not null and not public.is_receipt_url(v_receipt) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El comprobante no tiene una dirección válida.');
  end if;
  if not v_is_admin then
    if v_method is distinct from 'transferencia' then
      return jsonb_build_object('ok', false, 'error', 'payment_not_allowed',
        'message', 'Las reservas se pagan por transferencia.');
    end if;
    -- D82 (F-349): el anticipo va a la cuenta guardada en Configuración →
    -- Pagos; sin ella no hay reservas por la web. Va aquí porque las cuentas
    -- las crea create_order con ojo.reservation_account, que no mira las
    -- formas de pago.
    if (public.get_payment_options()->>'transfer') is distinct from 'true' then
      return jsonb_build_object('ok', false, 'error', 'payment_not_allowed',
        'message', 'Por ahora no recibimos reservas por la web: falta la cuenta para el anticipo. Escríbenos por WhatsApp.');
    end if;
    -- 6.4 (Q-B6.9): la captura del anticipo también puede llegar después
    -- (attach_order_receipt desde el seguimiento de cualquiera de sus
    -- cuentas). Sin ella, la cocina no empieza sus cuentas y, al vencer el
    -- plazo de reservas de Configuración (24 horas), cancel_expired_unpaid
    -- la anula.
    if v_receipt is null then
      -- Como el tope de pedidos sin pagar de create_order: un teléfono no
      -- deja más de 3 reservas esperando su captura.
      if (select count(*) from public.reservations r
           where r.tenant_id = public.current_tenant_id() and r.status = 'abierta' and r.channel = 'web'
             and regexp_replace(coalesce(r.holder_phone, ''), '[^0-9]', '', 'g')
                 = regexp_replace(v_phone, '[^0-9]', '', 'g')
             and r.created_at > now() - interval '24 hours'
             and not exists (select 1 from public.reservation_payments p
                              where p.reservation_id = r.id and p.status in ('por_verificar', 'verificado'))) >= 3 then
        return jsonb_build_object('ok', false, 'error', 'too_many_unpaid',
          'message', 'Ya tienes reservas esperando la captura del anticipo con este teléfono: súbela desde su seguimiento o escríbenos.');
      end if;
      v_deadline := now() + make_interval(hours => public.receipt_deadline_hours('reservation'));
    end if;
  elsif v_paid_now then
    if v_plan = 'ninguno' or v_method is null or v_method not in ('efectivo', 'tarjeta', 'transferencia') then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Elige cuánto pagó (todo o la mitad) y cómo.');
    end if;
    if not v_is_owner and not public.has_permission('payments.confirm', v_branch) then
      return jsonb_build_object('ok', false, 'error', 'forbidden',
        'message', 'No tienes permiso para registrar cobros en esta sucursal.');
    end if;
    if v_method = 'efectivo' and public.is_module_enabled('module_caja') then
      select id into v_session from public.cash_sessions
       where opened_by = v_uid and status = 'open' and branch_id = v_branch
       order by opened_at desc limit 1;
      if v_session is null and not v_is_owner then
        return jsonb_build_object('ok', false, 'error', 'cash_session_required',
          'message', 'Abre tu turno de caja en esta sucursal antes de cobrar en efectivo.');
      end if;
    end if;
  end if;

  -- F-85: la captura que llega al reservar, de quien sea, sigue la regla de
  -- attach_order_receipt: el archivo existe en payment-receipts, es de la
  -- última hora (receipt_claim, que turna por archivo a quien lo liga) y no
  -- está en otro pedido ni pago (receipt_in_use). Antes de escribir nada.
  if v_receipt is not null then
    v_claim := public.receipt_claim(v_receipt);
    if v_claim is not null then
      return v_claim;
    end if;
    -- Un reintento con la misma clave (DR42) que llegó a la vez esperó el
    -- candado: devuelve la reserva que ganó la carrera.
    select id into v_found from public.reservations
     where v_ref is not null and tenant_id = public.current_tenant_id() and client_ref = v_ref;
    if found then
      return public.reservation_summary(v_found) || jsonb_build_object('duplicate', true);
    end if;
    if public.receipt_in_use(v_receipt) then
      return jsonb_build_object('ok', false, 'error', 'in_use',
        'message', 'Esa captura ya está en otro pedido: sube la de esta reserva.');
    end if;
  end if;

  -- La factura de una sola cuenta puede ir ya con sus datos (con varias,
  -- cada una los da al pagar en el local).
  v_billing := case when v_count = 1 then jsonb_strip_nulls(jsonb_build_object(
                 'billing_type', p_reservation->'billing_type', 'billing_id', p_reservation->'billing_id',
                 'billing_name', p_reservation->'billing_name', 'billing_email', p_reservation->'billing_email',
                 'billing_address', p_reservation->'billing_address'))
               else '{}'::jsonb end;

  begin
    insert into public.reservations (id, branch_id, reserved_at, people_count, holder_name, holder_phone,
                                     customer_id, advance_plan, channel, client_ref, notes, seen_at, seen_by,
                                     created_by, receipt_deadline_at)
    values (v_res, v_branch, v_at, v_people, v_name, v_phone,
            case when v_is_admin then null else v_uid end, v_plan,
            case when v_is_admin then 'panel' else 'web' end, v_ref,
            nullif(left(btrim(coalesce(p_reservation->>'notes', '')), 500), ''),
            case when v_is_admin then now() end, case when v_is_admin then v_uid end,
            v_uid, v_deadline);
    for v_acc in
      select a.value as a, a.ordinality::int as pos from jsonb_array_elements(p_accounts) with ordinality a
    loop
      insert into public.reservation_accounts (reservation_id, position, name)
      values (v_res, v_acc.pos, btrim(v_acc.a->>'name'))
      returning id into v_account;
      continue when coalesce(jsonb_array_length(v_acc.a->'items'), 0) = 0;
      v_order := jsonb_build_object(
        'client_ref', case when v_ref is not null then md5(v_ref::text || ':' || v_acc.pos)::uuid end,
        'customer_name', case when v_count = 1 then v_name else btrim(v_acc.a->>'name') end,
        'customer_phone', v_phone,
        'order_type', 'reserva',
        'payment_method', coalesce(v_method, 'transferencia'),
        'reservation_at', p_reservation->>'reservation_at',
        'people_count', v_people,
        'branch_id', v_branch,
        'billing_type', 'consumidor_final',
        'consent_version', p_reservation->>'consent_version',
        'health_consent', p_reservation->'health_consent',
        'allergy_notes', p_reservation->>'allergy_notes',
        'notes', case when v_first then p_reservation->>'notes' end) || v_billing;
      perform set_config('ojo.reservation_account', v_account::text, true);
      perform set_config('ojo.reservation_preorder', 'on', true);
      v_r := public.create_order(v_order, v_acc.a->'items');
      perform set_config('ojo.reservation_account', '', true);
      perform set_config('ojo.reservation_preorder', '', true);
      if coalesce(v_r->>'ok', 'false') <> 'true' then
        raise exception using errcode = 'P0003', message = (v_r || jsonb_build_object('account', btrim(v_acc.a->>'name')))::text;
      end if;
      v_total := v_total + (v_r->>'total')::numeric;
      v_first := false;
    end loop;

    v_due := case v_plan when 'total' then v_total when 'mitad' then round(v_total / 2, 2) else 0 end;
    if v_due > c_max_payment then
      raise exception using errcode = 'P0003', message = jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'El anticipo pasa del máximo que se registra en un pago: arma la reserva con el local.')::text;
    end if;
    -- 6.4: sin captura no hay pago por verificar; llega con attach_order_receipt.
    if ((not v_is_admin and v_receipt is not null)
        or (v_is_admin and not v_paid_now and v_receipt is not null and v_method = 'transferencia'))
       and v_due > 0 then
      insert into public.reservation_payments (reservation_id, amount, method, receipt_url, status, created_by)
      values (v_res, v_due, 'transferencia', v_receipt, 'por_verificar', v_uid);
    elsif v_paid_now and v_due > 0 then
      insert into public.reservation_payments (reservation_id, amount, method, receipt_url, status, cash_session_id,
                                               created_by, verified_by, verified_at)
      values (v_res, v_due, v_method::public.payment_method, v_receipt, 'verificado',
              case when v_method = 'efectivo' then v_session end, v_uid, v_uid, now());
      perform public.reservation_apply_advance(v_res);
    end if;
    perform public.log_audit('reservation.created', 'reservation', v_res::text,
      jsonb_build_object('accounts', v_count, 'people', v_people, 'total', v_total,
                         'plan', v_plan, 'advance', v_due, 'channel', case when v_is_admin then 'panel' else 'web' end));
  exception when sqlstate 'P0003' then
    perform set_config('ojo.reservation_account', '', true);
    perform set_config('ojo.reservation_preorder', '', true);
    return sqlerrm::jsonb;
  end;
  return public.reservation_summary(v_res)
    || case when v_deadline is not null
            then jsonb_build_object('receipt_deadline_at', v_deadline) else '{}'::jsonb end;
end $$;

revoke all on function public.create_reservation(jsonb, jsonb) from public;
grant execute on function public.create_reservation(jsonb, jsonb) to anon, authenticated;
comment on function public.create_reservation(jsonb, jsonb) is
  '6.1 B: crea una reserva con sus cuentas (1 a 8, con nombre) y el pedido de cada cuenta con platos, en una transacción, llamando a create_order con la cuenta en un ajuste local (ojo.reservation_account): los precios, el stock diferido, las alergias y los especiales siguen sus reglas. El público paga todo o la mitad por transferencia con su comprobante (queda por verificar); el personal registra lo pagado (todo, la mitad o nada) y cómo. Idempotente por client_ref. Devuelve {ok, reservation_id, orders, total, advance_due} o {ok:false, error, message}. Desde 6.4 (B6.1, Q-B6.9): el público puede reservar sin la captura del anticipo; la reserva nace con receipt_deadline_at (24 horas; Configuración → Datos), la captura llega con attach_order_receipt y un teléfono no deja más de 3 reservas esperando (too_many_unpaid). Desde F-85 (B9.1): la captura que llega al reservar, de quien sea, sigue la regla de attach_order_receipt (receipt_claim y receipt_in_use): el archivo existe en payment-receipts, es de la última hora y no está en otro pedido ni pago (receipt_not_found, in_use), con el candado por archivo; antes de escribir nada. Desde D82 (29-oct, F-349): sin la cuenta guardada (get_payment_options.transfer) el público recibe payment_not_allowed antes de escribir nada, porque el anticipo va a esa cuenta; el personal reserva como siempre. Desde D81 la versión de la política la exige create_order: solo la vigente.';

-- ---------------------------------------------------------------------
-- 4) D81 al cambiar la versión aceptada del perfil (guard_profile v4)
-- ---------------------------------------------------------------------
create or replace function public.guard_profile()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare v_policy text;
begin
  if coalesce(current_setting('ojo.bypass_profile_guard', true), '') = '1'
     or session_user in ('postgres', 'supabase_admin') then
    return new;
  end if;

  select value #>> '{}' into v_policy from public.app_settings where key = 'privacy_version';

  if tg_op = 'INSERT' then
    if new.role <> 'cliente' and not public.is_admin() then
      raise exception 'No puedes crear un perfil con ese rol.' using errcode = '42501';
    end if;
    if new.cedula is not null and not public.is_valid_billing_id(new.cedula) then
      raise exception 'La cédula no es válida: revisa los dígitos.' using errcode = 'P0001';
    end if;
    new.consent_at := case when new.consent_version is not null then now() end;
    return new;
  end if;

  if new.id is distinct from old.id then
    raise exception 'No se puede cambiar el id de un perfil.' using errcode = '42501';
  end if;
  if new.role is distinct from old.role and not public.is_admin() then
    raise exception 'No puedes cambiar el rol de una cuenta.' using errcode = '42501';
  end if;
  if new.email is distinct from old.email and not public.is_admin() then
    raise exception 'El correo se cambia desde la configuración de tu cuenta, no desde el perfil.' using errcode = '42501';
  end if;
  if new.cedula is distinct from old.cedula
     and new.cedula is not null
     and not public.is_valid_billing_id(new.cedula) then
    raise exception 'La cédula no es válida: revisa los dígitos.' using errcode = 'P0001';
  end if;
  if new.consent_version is distinct from old.consent_version then
    -- D81 (F-339): solo la versión vigente; ni una anterior ni una que no se publicó.
    if new.consent_version is not null
       and v_policy ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
       and new.consent_version <> v_policy then
      raise exception 'La política de privacidad cambió: acepta la versión vigente.' using errcode = 'P0001';
    end if;
    new.consent_at := case when new.consent_version is not null then now() end;
  else
    new.consent_at := old.consent_at;
  end if;
  return new;
end $$;

revoke all on function public.guard_profile() from public, anon, authenticated;
comment on function public.guard_profile() is
  'Trigger de profiles (H06b): el cliente no cambia su id, su rol ni su correo; la cédula se valida; consent_at lo pone la base. Desde D81 (29-oct, F-339), al cambiar la versión aceptada solo vale la vigente (app_settings.privacy_version): ni una anterior ni una que no se publicó. No pasan por aquí postgres, supabase_admin ni ojo.bypass_profile_guard (handle_new_user y ensure_my_profile, al crear el perfil).';
