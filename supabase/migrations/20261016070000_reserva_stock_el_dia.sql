-- =====================================================================
-- 4.4 · Los ingredientes de una reserva se descuentan el día de la reserva
-- =====================================================================
-- Fila 4.4 del plan del dueño: «Los ingredientes de una reserva se
-- descuentan el día de la reserva (hoy, al reservar, aunque sea para dentro
-- de 3 semanas). En Finanzas, la venta cuenta el día del evento».
-- - create_order: una reserva no aparta ingredientes; queda stock_deferred.
-- - order_status_guard v3: cuando la cocina la empieza (sale de «nueva»), se
--   descuentan los ingredientes de sus platos de ese momento; si algo no
--   alcanza, se descuenta lo que hay y queda anotado (la cocina no se para).
-- - orders_staff_guard: el personal que avanza la reserva no tropieza con
--   el stock que fija la base.
-- - Finanzas: order_sale_at (la fecha de la reserva, o la del pedido) en
--   finance_vat_between, finance_pnl, finance_dish_margin,
--   finance_budget_report y finance_projection.
-- Con R4 (la reserva se factura al entregarse y el anticipo es un pasivo)
-- la reserva queda completa: stock, factura, libros y Finanzas el día del
-- evento. Las reservas de antes ya apartaron su stock: no cambian.
-- Idempotente.
-- =====================================================================

alter table public.orders add column if not exists stock_deferred boolean not null default false;
comment on column public.orders.stock_deferred is
  '4.4: la reserva todavía no descontó sus ingredientes; se descuentan cuando la cocina la empieza (order_status_guard).';

create or replace function public.order_sale_at(o public.orders)
returns timestamptz
language sql stable
set search_path = public
as $$
  select case when o.order_type = 'reserva' and o.reservation_at is not null
              then o.reservation_at else o.created_at end;
$$;
revoke all on function public.order_sale_at(public.orders) from public, anon, authenticated;
comment on function public.order_sale_at(public.orders) is
  '4.4: el día en que cuenta la venta de un pedido para Finanzas: la fecha de la reserva, o la del pedido.';

-- create_order: la reserva no aparta sus ingredientes al reservarse.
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
begin
  v_is_owner := public.is_admin();
  -- Desde G03, el personal con orders.create registra pedidos como el panel
  -- (sin límites de intentos ni consentimiento); su sucursal se valida abajo.
  v_is_admin := v_is_owner or public.has_permission('orders.create');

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

  -- ================= 1b-0) Sucursal y canal (G02) ======================
  -- Los pone el servidor. La web va a la sucursal predeterminada; el personal
  -- puede indicar otra sucursal abierta. El canal sale de quién registra el
  -- pedido: «web» si es el cliente; si es el personal, según el tipo.
  v_branch := public.default_branch_id();
  if v_is_admin and coalesce(p_order->>'branch_id', '') <> '' then
    select id into v_branch from public.branches
     where id = public.try_uuid(p_order->>'branch_id')
       and tenant_id = public.current_tenant_id() and status = 'active';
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
  end if;

  -- ================= 1b-bis-2) Tarifa de envío (DR22) ==================
  -- Con ubicación, la tarifa sale de los tramos de Configuración → Envíos
  -- según la distancia en línea recta al pin del local. Fuera del último
  -- tramo manda `delivery_fee_beyond`: se acuerda por WhatsApp (sin tarifa)
  -- o se rechaza. Sin ubicación, sin pin del local o sin tramos no hay
  -- tarifa y se acuerda por WhatsApp, como antes.
  if v_loc_info is not null then
    v_fee_quote := public.delivery_fee_quote((v_loc_info->>'distance_km')::numeric);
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
  if not v_is_admin then
    v_pay_opts := public.get_payment_options();
    if not (
      (v_order_type = 'restaurante'
        and (v_payment in ('efectivo', 'transferencia')
             or (v_payment = 'tarjeta' and v_pay_opts->>'card_on_site' = 'true')))
      or (v_order_type = 'para_llevar'
        and (v_payment = 'transferencia'
             or (v_payment = 'tarjeta' and v_pay_opts->>'card_on_site' = 'true')
             or (v_payment = 'efectivo' and v_pay_opts->>'cash_on_pickup' = 'true')))
      or (v_order_type = 'domicilio'
        and (v_payment = 'transferencia'
             or (v_payment = 'efectivo' and v_pay_opts->>'cash_on_delivery' = 'true')))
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
    -- La transferencia lleva su comprobante: sin él, el local no tiene qué
    -- revisar. La base exige una URL con la forma del bucket (ya validada
    -- arriba con is_receipt_url), no comprueba que el archivo exista: el
    -- pago queda «pendiente» hasta que el personal lo verifica (docs/03).
    if v_payment = 'transferencia' and nullif(p_order->>'payment_receipt_url', '') is null then
      return jsonb_build_object('ok', false, 'error', 'receipt_required',
        'message', 'Sube el comprobante de tu transferencia para confirmar el pedido.');
    end if;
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
      case when jsonb_typeof(it->'modifiers') = 'array' then it->'modifiers' else '[]'::jsonb end as modifiers
    from jsonb_array_elements(p_items) it
  ),
  resolved as (
    select
      jsonb_build_object(
        'id',            gen_random_uuid(),
        'menu_item_id',  r.menu_item_id,
        'name',          m.name || case when r.combo then ' (Combo)' else '' end,
        'variant_label', v.label,
        'quantity',      r.quantity,
        'unit_price',    u.unit_price,
        'subtotal',      round(u.unit_price * r.quantity, 2),
        'combo',         r.combo,
        'notes',         r.notes,
        'modifiers',     mo.list,
        'modifiers_label', mo.label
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
  if v_billing_type = 'consumidor_final'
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
           case when jsonb_typeof(it->'modifiers') = 'array' then it->'modifiers' else '[]'::jsonb end as modifiers
    from jsonb_array_elements(p_items) it
  ),
  needs as (
    select rc.inventory_item_id as iid, rc.quantity_needed * r.quantity as needed
      from raw r
      join public.recipes rc on rc.menu_item_id = r.menu_item_id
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
  v_defer := v_order_type = 'reserva' and coalesce(array_length(v_ids, 1), 0) > 0;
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
  insert into public.orders (
    id, client_ref, customer_name, customer_phone, customer_id, created_by,
    order_type, status, payment_status, payment_method, paid_at, paid_by,
    subtotal, total, delivery_fee, delivery_fee_source, branch_id, channel, notes,
    reservation_at, people_count, table_number,
    address, delivery_reference,
    billing_type, billing_name, billing_id, billing_email, billing_address,
    payment_receipt_url, stock_consumed, stock_deferred,
    consent_version, consent_at, allergy_notes, health_consent_at, loyalty_member_id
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
    case when v_allergy is not null then now() end,
    v_loyalty
  );

  insert into public.order_items (
    id, order_id, menu_item_id, name, variant_label, quantity, unit_price, subtotal, combo, notes, modifiers_label
  )
  select
    (l->>'id')::uuid,
    v_order_id,
    (l->>'menu_item_id')::uuid,
    l->>'name',
    l->>'variant_label',
    (l->>'quantity')::int,
    (l->>'unit_price')::numeric,
    (l->>'subtotal')::numeric,
    (l->>'combo')::boolean,
    l->>'notes',
    l->>'modifiers_label'
  from jsonb_array_elements(v_lines) l;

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
            (v_loc_info->>'distance_km')::numeric);
  end if;

  return jsonb_build_object('ok', true, 'order_id', v_order_id, 'total', v_total + v_fee,
    'delivery_fee', v_fee, 'items', v_out_count);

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

-- order_status_guard v3: el descuento del día de la reserva.
create or replace function public.order_status_guard()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare
  v_ids   uuid[];
  v_needs numeric[];
  v_qty   numeric;
  v_name  text;
  v_r     jsonb;
  k       text;
  v       numeric;
  i       int;
  v_take  numeric;
  v_got   jsonb;
  v_short text;
begin
  if new.status = old.status then
    return new;
  end if;

  if old.status = 'cancelada' and new.status not in ('nueva', 'preparando') then
    raise exception 'Un pedido cancelado solo puede reactivarse como nuevo o en preparación.'
      using errcode = 'P0001';
  end if;

  -- Cancelación: devolver lo descontado (si no se devolvió ya). Un insumo
  -- que ya no existe no tiene a dónde volver y se omite.
  if new.status = 'cancelada' then
    if new.stock_consumed is not null and new.stock_restored_at is null then
      for k, v in select key, (value #>> '{}')::numeric from jsonb_each(new.stock_consumed) loop
        if v > 0 then
          v_r := public.inventory_apply(k::uuid, 'devolucion', v, null, new.id, null, 'Pedido cancelado', now());
        end if;
      end loop;
      new.stock_restored_at := now();
    end if;
    return new;
  end if;

  -- Reactivación: volver a reservar lo que se había devuelto
  if old.status = 'cancelada'
     and new.stock_consumed is not null
     and new.stock_restored_at is not null then

    select array_agg(key::uuid order by key), array_agg((value #>> '{}')::numeric order by key)
      into v_ids, v_needs
    from jsonb_each(new.stock_consumed);

    perform 1 from public.inventory_items where id = any(v_ids) order by id for update;

    for i in 1 .. coalesce(array_length(v_ids, 1), 0) loop
      select quantity, name into v_qty, v_name from public.inventory_items where id = v_ids[i];
      if v_qty is not null and v_qty < v_needs[i] then
        raise exception 'No se puede reactivar el pedido: no alcanza el stock de % (hay %, se necesitan %).',
          v_name, v_qty, v_needs[i] using errcode = 'P0001';
      end if;
    end loop;

    for i in 1 .. coalesce(array_length(v_ids, 1), 0) loop
      if v_needs[i] > 0 then
        v_r := public.inventory_apply(v_ids[i], 'venta', -v_needs[i], null, new.id, null, 'Pedido reactivado', now());
        if coalesce(v_r->>'ok', 'false') <> 'true' and v_r->>'error' <> 'not_found' then
          raise exception '%', v_r->>'message' using errcode = 'P0001';
        end if;
      end if;
    end loop;
    new.stock_restored_at := null;
  end if;

  -- 4.4: una reserva descuenta sus ingredientes cuando la cocina la empieza
  -- (el día de la reserva), con los platos de ese momento. Si algo no
  -- alcanza, se descuenta lo que hay y queda anotado en el pedido: la
  -- cocina no se detiene (el inventario se corrige con un ajuste).
  if new.stock_deferred and new.stock_consumed is null
     and new.status in ('preparando', 'motorizado', 'retirada', 'entregado') then
    select array_agg(x.iid order by x.iid), array_agg(x.needed order by x.iid)
      into v_ids, v_needs
      from (select n.inventory_item_id as iid, round(sum(n.needed), 3) as needed
              from public.order_items oi
              cross join lateral public.order_line_stock_needs(oi.id, oi.quantity) n
             where oi.order_id = new.id and oi.line_kind = 'normal'
             group by n.inventory_item_id) x
     where x.needed > 0;
    v_got := '{}'::jsonb;
    if v_ids is not null then
      perform 1 from public.inventory_items where id = any(v_ids) order by id for update;
      for i in 1 .. array_length(v_ids, 1) loop
        select quantity, name into v_qty, v_name from public.inventory_items where id = v_ids[i];
        continue when v_qty is null;
        v_take := least(v_needs[i], greatest(v_qty, 0));
        if v_take < v_needs[i] then
          v_short := concat_ws(', ', v_short, v_name);
        end if;
        if v_take > 0 then
          v_r := public.inventory_apply(v_ids[i], 'venta', -v_take, null, new.id, null,
                                        'Reserva: el día de la reserva', now());
          if coalesce(v_r->>'ok', 'false') = 'true' then
            v_got := v_got || jsonb_build_object(v_ids[i]::text, v_take);
          end if;
        end if;
      end loop;
    end if;
    new.stock_consumed := nullif(v_got, '{}'::jsonb);
    new.stock_deferred := false;
    if v_short is not null then
      insert into public.order_events (order_id, event, actor, note)
      values (new.id, 'ajuste', auth.uid(),
              left('La reserva empezó sin stock suficiente de: ' || v_short
                   || '. Se descontó lo que había; corrige el inventario con un ajuste.', 300));
    end if;
  end if;

  return new;
end $$;
revoke all on function public.order_status_guard() from public, anon, authenticated;

create or replace function public.orders_staff_guard()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
declare
  c_staff_columns constant text[] := array[
    'status', 'payment_status', 'payment_method', 'paid_at', 'payment_verified_at',
    'paid_by', 'stock_restored_at',
    -- 4.4: al empezar una reserva, order_status_guard fija su stock.
    'stock_consumed', 'stock_deferred'];
begin
  if current_user <> 'authenticated' or auth.uid() is null or public.is_admin() then
    return new;
  end if;
  if (to_jsonb(new) - c_staff_columns) is distinct from (to_jsonb(old) - c_staff_columns) then
    raise exception 'El personal solo cambia el estado y el cobro del pedido.' using errcode = '42501';
  end if;
  if new.status is distinct from old.status
     and not public.has_permission('orders.update_status', old.branch_id) then
    raise exception 'No tienes permiso para cambiar el estado de este pedido.' using errcode = '42501';
  end if;
  if (new.payment_status is distinct from old.payment_status
      or new.payment_method is distinct from old.payment_method)
     and not public.has_permission('payments.confirm', old.branch_id) then
    raise exception 'No tienes permiso para registrar cobros en esta sucursal.' using errcode = '42501';
  end if;
  return new;
end $$;
revoke all on function public.orders_staff_guard() from public, anon, authenticated;

-- Finanzas: la venta de una reserva cuenta el día del evento.
create or replace function public.finance_vat_between(p_from date, p_to date)
returns table (day date, tax numeric)
language sql stable security definer
set search_path = public
as $$
  with o as (
    select o.id, o.delivery_fee, (public.order_sale_at(o) at time zone 'America/Guayaquil')::date as day,
           coalesce(b.legal_entity_id, (select b2.legal_entity_id from public.branches b2 where b2.id = public.default_branch_id())) as entity_id
      from public.orders o
      left join public.branches b on b.id = o.branch_id
     where o.status <> 'cancelada'
       and public.order_sale_at(o) >= (p_from::timestamp at time zone 'America/Guayaquil')
       and public.order_sale_at(o) <  ((p_to + 1)::timestamp at time zone 'America/Guayaquil')
  ),
  ent as (
    select le.id, le.regime,
           coalesce(s.tourism_registry, false) as tourism, s.luaf_until
      from public.legal_entities le left join public.sri_issuer_settings s on s.legal_entity_id = le.id
  ),
  lines as (
    select o.day, o.entity_id, coalesce(mi.tax_category, 'general') as category,
           greatest(oi.quantity::numeric, 1) as qty, oi.subtotal
      from o join public.order_items oi on oi.order_id = o.id
      left join public.menu_items mi on mi.id = oi.menu_item_id
    union all
    select o.day, o.entity_id, 'general', 1, o.delivery_fee
      from o where coalesce(o.delivery_fee, 0) > 0
  ),
  rates as (
    select l.day, l.entity_id, l.category, r.rate
      from (select distinct day, entity_id, category from lines) l
      join ent e on e.id = l.entity_id
      cross join lateral public.sri_tax_rate(l.category, l.day, e.regime,
                   e.tourism and (e.luaf_until is null or e.luaf_until >= l.day)) r
  )
  select l.day,
         sum(round(round(l.qty * round(l.subtotal / l.qty / (1 + r.rate / 100), 6), 2) * r.rate / 100, 2)) as tax
    from lines l join rates r on r.day = l.day and r.entity_id = l.entity_id and r.category = l.category
   group by l.day;
$$;
revoke all on function public.finance_vat_between(date, date) from public, anon, authenticated;

create or replace function public.finance_pnl(p_from date, p_to date)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.finance_guard();
  v_err   text := public.finance_months_error(p_from, p_to);
  v_months jsonb;
begin
  if v_guard is not null then return v_guard; end if;
  if v_err is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', v_err);
  end if;
  with months as (
    select g::date as m_start, (g + interval '1 month - 1 day')::date as m_end
      from generate_series(date_trunc('month', p_from::timestamp), date_trunc('month', p_to::timestamp), interval '1 month') g
  ),
  per as (
    select m.m_start, m.m_end,
      m.m_start::timestamp at time zone 'America/Guayaquil' as tf,
      (m.m_end + 1)::timestamp at time zone 'America/Guayaquil' as tt
    from months m
  ),
  calc as (
    select p.m_start, p.m_end,
      (select coalesce(jsonb_object_agg(x.t, x.s), '{}'::jsonb) from (
         select o.order_type::text as t, round(sum(o.total - coalesce(o.delivery_fee, 0)), 2) as s
           from public.orders o where o.status <> 'cancelada' and public.order_sale_at(o) >= p.tf and public.order_sale_at(o) < p.tt
          group by o.order_type) x) as by_channel,
      (select coalesce(round(sum(o.total), 2), 0) from public.orders o
         where o.status <> 'cancelada' and public.order_sale_at(o) >= p.tf and public.order_sale_at(o) < p.tt) as gross,
      (select count(*) from public.orders o
         where o.status <> 'cancelada' and public.order_sale_at(o) >= p.tf and public.order_sale_at(o) < p.tt) as orders,
      (select coalesce(round(sum(o.delivery_fee), 2), 0) from public.orders o
         where o.status <> 'cancelada' and public.order_sale_at(o) >= p.tf and public.order_sale_at(o) < p.tt) as delivery_income,
      (select coalesce(round(sum(v.tax), 2), 0) from public.finance_vat_between(p.m_start, p.m_end) v) as vat,
      (select coalesce(round(-sum(m.total_cost), 2), 0) from public.inventory_movements m
         where m.kind in ('venta', 'devolucion') and m.at >= p.tf and m.at < p.tt) as cogs,
      (select coalesce(round(-sum(m.total_cost), 2), 0) from public.inventory_movements m
         where m.kind = 'merma' and m.at >= p.tf and m.at < p.tt) as waste,
      (select coalesce(round(-sum(m.total_cost), 2), 0) from public.inventory_movements m
         where m.kind = 'ajuste' and m.at >= p.tf and m.at < p.tt) as adjustments,
      -- P5: las cortesías, aparte (al costo de sus insumos).
      (select coalesce(round(-sum(m.total_cost), 2), 0) from public.inventory_movements m
         where m.kind = 'cortesia' and m.at >= p.tf and m.at < p.tt) as courtesies,
      (select coalesce(jsonb_agg(jsonb_build_object('name', x.name, 'amount', x.amt) order by x.amt desc), '[]'::jsonb) from (
         select e.name, public.expense_amount_between(e.id, p.m_start, p.m_end) as amt
           from public.expenses e where e.scope = 'restaurante') x where x.amt > 0) as expenses,
      (select coalesce(round(sum(public.expense_amount_between(e.id, p.m_start, p.m_end)), 2), 0)
         from public.expenses e where e.scope = 'restaurante') as expenses_total,
      (select coalesce(round(sum(pu.total), 2), 0) from public.purchases pu
         where pu.scope = 'restaurante' and pu.stock_applied is not true
           and pu.purchased_at >= p.tf and pu.purchased_at < p.tt) as purchases_expensed,
      (select coalesce(round(sum(d.driver_cost), 2), 0) from public.order_delivery d
         where d.dispatched_at >= p.tf and d.dispatched_at < p.tt) as delivery_cost
    from per p
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'month', to_char(c.m_start, 'YYYY-MM'),
           'orders', c.orders,
           'by_channel', c.by_channel,
           'gross_sales', c.gross,
           'delivery_income', c.delivery_income,
           'vat', c.vat,
           'net_sales', round(c.gross - c.vat, 2),
           'cogs', c.cogs,
           'gross_margin', round(c.gross - c.vat - c.cogs, 2),
           'gross_margin_pct', case when c.gross - c.vat > 0 then round((c.gross - c.vat - c.cogs) / (c.gross - c.vat) * 100, 1) else null end,
           'expenses', c.expenses,
           'expenses_total', c.expenses_total,
           'purchases_expensed', c.purchases_expensed,
           'waste', c.waste,
           'adjustments', c.adjustments,
           'courtesies', c.courtesies,
           'delivery_cost', c.delivery_cost,
           'operating_total', round(c.expenses_total + c.purchases_expensed + c.waste + c.adjustments + c.courtesies + c.delivery_cost, 2),
           'operating_result', round(c.gross - c.vat - c.cogs - c.expenses_total - c.purchases_expensed - c.waste - c.adjustments - c.courtesies - c.delivery_cost, 2)
         ) order by c.m_start), '[]'::jsonb)
    into v_months
    from calc c;
  return jsonb_build_object('ok', true, 'from', p_from, 'to', p_to, 'months', v_months);
end $$;
revoke all on function public.finance_pnl(date, date) from public, anon;
grant execute on function public.finance_pnl(date, date) to authenticated;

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
  with sold as (
    select oi.menu_item_id, sum(oi.quantity)::int as units, round(sum(oi.subtotal), 2) as revenue
      from public.orders o join public.order_items oi on oi.order_id = o.id
     where o.status <> 'cancelada' and public.order_sale_at(o) >= v_tf and public.order_sale_at(o) < v_tt and oi.menu_item_id is not null
       and oi.line_kind = 'normal'
     group by oi.menu_item_id
  ),
  recipe as (
    select r.menu_item_id,
           round(sum(r.quantity_needed * i.avg_cost), 4) as cost,
           count(*) as lines,
           count(*) filter (where i.avg_cost = 0) as without_cost
      from public.recipes r join public.inventory_items i on i.id = r.inventory_item_id
     group by r.menu_item_id
  ),
  dish as (
    select mi.id, mi.name, mi.category, mi.is_active,
           case when jsonb_typeof(mi.variants) = 'array' and jsonb_array_length(mi.variants) > 0
                then (select round(avg((v->>'price')::numeric), 2) from jsonb_array_elements(mi.variants) v where v->>'price' ~ '^[0-9.]+$')
                else mi.price end as price,
           rc.cost, rc.lines, rc.without_cost,
           coalesce(s.units, 0) as units, coalesce(s.revenue, 0) as revenue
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
           'cogs', case when d.cost is not null then round(d.units * d.cost, 2) end,
           'contribution', case when d.cost is not null then round(d.revenue - d.units * d.cost, 2) end
         ) order by case when d.cost is not null then d.revenue - d.units * d.cost end desc nulls last, d.revenue desc), '[]'::jsonb)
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

create or replace function public.finance_budget_report(p_month date)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_guard  jsonb := public.finance_guard();
  v_m      date := date_trunc('month', coalesce(p_month, (now() at time zone 'America/Guayaquil')::date))::date;
  v_pnl    jsonb;
  v_row    jsonb;
  v_actual jsonb;
  v_budget jsonb;
  v_fixed  numeric;
  v_margin numeric;
  v_units  int;
  v_rev    numeric;
begin
  if v_guard is not null then return v_guard; end if;
  v_pnl := public.finance_pnl(v_m, (v_m + interval '1 month - 1 day')::date);
  if v_pnl->>'ok' is distinct from 'true' then return v_pnl; end if;
  v_row := v_pnl->'months'->0;
  v_actual := jsonb_build_object(
    'sales', (v_row->>'net_sales')::numeric,
    'cogs', (v_row->>'cogs')::numeric,
    'expenses', (v_row->>'expenses_total')::numeric,
    'purchases', (v_row->>'purchases_expensed')::numeric,
    'delivery', (v_row->>'delivery_cost')::numeric,
    -- P5: las cortesías cuentan con las pérdidas en el presupuesto.
    'waste', (v_row->>'waste')::numeric + coalesce((v_row->>'courtesies')::numeric, 0));
  select coalesce(jsonb_object_agg(b.kind, b.amount), '{}'::jsonb) into v_budget
    from public.finance_budgets b where b.tenant_id = public.current_tenant_id() and b.month = v_m;
  -- Punto de equilibrio: costos fijos ÷ margen bruto %, en dólares y en platos.
  v_fixed := (v_row->>'expenses_total')::numeric + (v_row->>'purchases_expensed')::numeric + (v_row->>'delivery_cost')::numeric;
  v_margin := case when (v_row->>'net_sales')::numeric > 0
                   then ((v_row->>'net_sales')::numeric - (v_row->>'cogs')::numeric) / (v_row->>'net_sales')::numeric end;
  select coalesce(sum(oi.quantity), 0), coalesce(sum(oi.subtotal), 0) into v_units, v_rev
    from public.orders o join public.order_items oi on oi.order_id = o.id
   where o.status <> 'cancelada' and oi.line_kind = 'normal'
     and public.order_sale_at(o) >= (v_m::timestamp at time zone 'America/Guayaquil')
     and public.order_sale_at(o) <  ((v_m + interval '1 month')::timestamp at time zone 'America/Guayaquil');
  return jsonb_build_object('ok', true, 'month', to_char(v_m, 'YYYY-MM'),
    'actual', v_actual, 'budget', v_budget,
    'lines', (select coalesce(jsonb_agg(jsonb_build_object('kind', k.kind,
                'budget', (v_budget->>k.kind)::numeric, 'actual', (v_actual->>k.kind)::numeric,
                'diff', case when v_budget ? k.kind then round((v_actual->>k.kind)::numeric - (v_budget->>k.kind)::numeric, 2) end,
                'diff_pct', case when (v_budget->>k.kind)::numeric > 0
                                 then round(((v_actual->>k.kind)::numeric - (v_budget->>k.kind)::numeric) / (v_budget->>k.kind)::numeric * 100, 1) end)
                order by k.ord), '[]'::jsonb)
              from (values ('sales', 1), ('cogs', 2), ('expenses', 3), ('purchases', 4), ('delivery', 5), ('waste', 6)) k(kind, ord)),
    'break_even', jsonb_build_object(
      'fixed_costs', round(v_fixed, 2),
      'gross_margin_pct', case when v_margin is not null then round(v_margin * 100, 1) end,
      'sales_needed', case when v_margin > 0 then round(v_fixed / v_margin, 2) end,
      'avg_unit_price', case when v_units > 0 then round(v_rev / v_units, 2) end,
      'dishes_needed', case when v_margin > 0 and v_units > 0 then ceil(v_fixed / v_margin / (v_rev / v_units)) end,
      'net_sales', (v_row->>'net_sales')::numeric,
      'reached', case when v_margin > 0 then (v_row->>'net_sales')::numeric >= v_fixed / v_margin end));
end $$;
revoke all on function public.finance_budget_report(date) from public, anon;
grant execute on function public.finance_budget_report(date) to authenticated;

create or replace function public.finance_projection(p_month date default null)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_weeks   constant int := 8;
  v_guard   jsonb := public.finance_guard();
  v_today   date := (now() at time zone 'America/Guayaquil')::date;
  v_m       date := date_trunc('month', coalesce(p_month, v_today))::date;
  v_m_end   date := (v_m + interval '1 month - 1 day')::date;
  v_cut     date;                      -- el último día con cifras reales
  v_actual  numeric;
  v_by_dow  jsonb;
  v_rest    numeric := 0;
  v_sd      numeric := 0;
  v_days_left int;
begin
  if v_guard is not null then return v_guard; end if;
  v_cut := least(v_today, v_m_end);
  if v_cut < v_m then
    v_cut := v_m - 1;
  end if;
  select coalesce(round(sum(o.total), 2), 0) into v_actual
    from public.orders o
   where o.status <> 'cancelada'
     and public.order_sale_at(o) >= (v_m::timestamp at time zone 'America/Guayaquil')
     and public.order_sale_at(o) <  ((v_cut + 1)::timestamp at time zone 'America/Guayaquil');
  -- El patrón: cada día de las últimas 8 semanas antes del corte (con los días en 0).
  with days as (
    select g::date as day from generate_series((v_cut - c_weeks * 7 + 1)::timestamp, v_cut::timestamp, interval '1 day') g
  ),
  daily as (
    select d.day, extract(dow from d.day)::int as dow,
           coalesce((select sum(o.total) from public.orders o
                      where o.status <> 'cancelada'
                        and public.order_sale_at(o) >= (d.day::timestamp at time zone 'America/Guayaquil')
                        and public.order_sale_at(o) <  ((d.day + 1)::timestamp at time zone 'America/Guayaquil')), 0) as revenue
      from days d
  )
  select coalesce(jsonb_object_agg(x.dow, jsonb_build_object('avg', round(x.a, 2), 'sd', round(x.s, 2), 'n', x.n)), '{}'::jsonb)
    into v_by_dow
    from (select dow, avg(revenue) as a, coalesce(stddev_samp(revenue), 0) as s, count(*) as n from daily group by dow) x;
  v_days_left := greatest(v_m_end - v_cut, 0);
  select coalesce(sum((v_by_dow->(extract(dow from g)::int)::text->>'avg')::numeric), 0),
         coalesce(sum((v_by_dow->(extract(dow from g)::int)::text->>'sd')::numeric), 0)
    into v_rest, v_sd
    from generate_series((v_cut + 1)::timestamp, v_m_end::timestamp, interval '1 day') g;
  return jsonb_build_object('ok', true, 'month', to_char(v_m, 'YYYY-MM'), 'cut', v_cut,
    'days_elapsed', greatest(v_cut - v_m + 1, 0), 'days_left', v_days_left,
    'actual', v_actual, 'projected', round(v_actual + v_rest, 2),
    'low', round(greatest(v_actual + v_rest - v_sd, v_actual), 2), 'high', round(v_actual + v_rest + v_sd, 2),
    'by_weekday', v_by_dow, 'weeks', c_weeks);
end $$;
revoke all on function public.finance_projection(date) from public, anon;
grant execute on function public.finance_projection(date) to authenticated;
