-- =====================================================================
-- F-136 (B11, decisión del dueño del 25-oct): el recargo de servicio
-- (sri_issuer_settings.service_charge_pct, 0 de fábrica) va en el total del
-- pedido, solo en el local: en mesa (restaurante) y en las reservas. Para
-- llevar y a domicilio no lo pagan.
--
-- Antes la factura sumaba el servicio (prepare_invoice) y el pedido no: con
-- un recargo mayor que 0, lo que se cobraba era menos que lo facturado.
-- Ahora el pedido lo lleva y todo lo demás lo toma de ahí:
-- - orders.service_charge: el servicio del pedido; total = subtotal + envío
--   + servicio. Se calcula en create_order sobre la base sin IVA de las
--   líneas (sri_lines_totals, la misma regla de la factura, docs/22 §3.9).
-- - Quitar un plato devuelve también su parte del servicio
--   (order_service_share, en proporción a su base; queda en
--   order_adjustments.service_share); juntar cuentas o pasar un plato de una
--   cuenta a otra lo lleva con los platos.
-- - La factura lleva como propina el servicio del pedido (no lo recalcula).
--   sri_invoice_amount ya no suma servicio: cada quien suma el del pedido.
-- - Contabilidad: el servicio no es venta; va a «Servicio por distribuir»
--   (2.1.17, pasivo, rol service_charge_payable). Finanzas: los ingresos, lo
--   cobrado y el flujo de caja se cuentan sin el servicio.
-- - El reparto del servicio entre el personal (nómina) queda pendiente con
--   el contador (docs/25).
--
-- Idempotente y no destructiva (la columna nace en 0: con el recargo en 0,
-- nada cambia).
-- =====================================================================

alter table public.orders add column if not exists service_charge numeric(12,2) not null default 0;
alter table public.orders drop constraint if exists orders_service_charge_check;
alter table public.orders add constraint orders_service_charge_check check (service_charge >= 0);
alter table public.order_adjustments add column if not exists service_share numeric(12,2) not null default 0;

-- El porcentaje de servicio de la entidad legal de una sucursal.
create or replace function public.service_charge_pct(p_branch uuid)
returns numeric
language sql stable security definer
set search_path = public
as $$
  select coalesce((select s.service_charge_pct
                     from public.branches b
                     join public.sri_issuer_settings s on s.legal_entity_id = b.legal_entity_id
                    where b.id = coalesce(p_branch, public.default_branch_id())), 0);
$$;

revoke all on function public.service_charge_pct(uuid) from public, anon, authenticated;

create or replace function public.sri_lines_totals(p_branch uuid, p_lines jsonb, p_fee numeric)
returns table (bases numeric, taxes numeric)
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  c_unit_scale  constant int := 6;
  c_money_scale constant int := 2;
  v_today       date := (now() at time zone 'America/Guayaquil')::date;
  v_entity      public.legal_entities%rowtype;
  v_cfg         public.sri_issuer_settings%rowtype;
  v_tourism     boolean;
  v_line        record;
  v_rate        numeric;
  v_base        numeric;
  v_bases       numeric := 0;
  v_taxes       numeric := 0;
begin
  select le.* into v_entity from public.branches b join public.legal_entities le on le.id = b.legal_entity_id
   where b.id = coalesce(p_branch, public.default_branch_id());
  select * into v_cfg from public.sri_issuer_settings where legal_entity_id = v_entity.id;
  v_tourism := coalesce(v_cfg.tourism_registry and (v_cfg.luaf_until is null or v_cfg.luaf_until >= v_today), false);
  for v_line in
    select greatest(coalesce(public.try_numeric(l->>'quantity'), 1), 1) as qty,
           coalesce(public.try_numeric(l->>'subtotal'), 0) as subtotal,
           coalesce(mi.tax_category, 'general') as category
      from jsonb_array_elements(case when jsonb_typeof(p_lines) = 'array' then p_lines else '[]'::jsonb end) l
      left join public.menu_items mi on mi.id = public.try_uuid(l->>'menu_item_id')
  loop
    -- Sin tarifa vigente, prepare_invoice no emite; aquí cuenta como 0 %.
    select t.rate into v_rate
      from public.sri_tax_rate(v_line.category, v_today, v_entity.regime, v_tourism) t;
    v_rate := coalesce(v_rate, 0);
    v_base := round(v_line.qty * round(v_line.subtotal / v_line.qty / (1 + v_rate / 100), c_unit_scale),
                    c_money_scale);
    v_bases := v_bases + v_base;
    v_taxes := v_taxes + round(v_base * v_rate / 100, c_money_scale);
  end loop;
  if coalesce(p_fee, 0) > 0 then
    select t.rate into v_rate
      from public.sri_tax_rate('general', v_today, v_entity.regime, false) t;
    v_rate := coalesce(v_rate, 0);
    v_base := round(round(p_fee / (1 + v_rate / 100), c_unit_scale), c_money_scale);
    v_bases := v_bases + v_base;
    v_taxes := v_taxes + round(v_base * v_rate / 100, c_money_scale);
  end if;
  bases := v_bases;
  taxes := v_taxes;
  return next;
end $$;

revoke all on function public.sri_lines_totals(uuid, jsonb, numeric) from public, anon, authenticated;

-- Lo que sumaría la factura de esas líneas y ese envío, sin el servicio (cada
-- quien suma el del pedido, F-136).
create or replace function public.sri_invoice_amount(p_branch uuid, p_lines jsonb, p_fee numeric)
returns numeric
language sql stable security definer
set search_path = public
as $$
  select t.bases + t.taxes from public.sri_lines_totals(p_branch, p_lines, p_fee) t;
$$;

revoke all on function public.sri_invoice_amount(uuid, jsonb, numeric) from public, anon, authenticated;

-- El servicio de unas líneas: solo en el local (en mesa y en las reservas),
-- sobre su base sin IVA.
create or replace function public.order_lines_service(p_branch uuid, p_order_type text, p_lines jsonb)
returns numeric
language sql stable security definer
set search_path = public
as $$
  select case when p_order_type in ('restaurante', 'reserva') and public.service_charge_pct(p_branch) > 0 then
           coalesce(round((select t.bases from public.sri_lines_totals(p_branch, p_lines, 0) t)
                          * public.service_charge_pct(p_branch) / 100, 2), 0)
         else 0 end;
$$;

revoke all on function public.order_lines_service(uuid, text, jsonb) from public, anon, authenticated;

-- La parte del servicio de unas porciones de un plato del pedido: en
-- proporción a su base sin IVA; si salen todas, todo el servicio que queda.
create or replace function public.order_service_share(p_order uuid, p_menu_item uuid, p_qty numeric, p_amount numeric)
returns numeric
language sql stable security definer
set search_path = public
as $$
  select case
    when o.service_charge <= 0 or coalesce(p_amount, 0) <= 0 then 0
    when p_amount >= o.subtotal then o.service_charge
    else least(o.service_charge, coalesce(round(o.service_charge
           * (select t.bases from public.sri_lines_totals(o.branch_id,
                jsonb_build_array(jsonb_build_object('menu_item_id', p_menu_item, 'quantity', p_qty,
                                                     'subtotal', p_amount)), 0) t)
           / nullif((select t.bases from public.sri_lines_totals(o.branch_id,
                (select coalesce(jsonb_agg(jsonb_build_object('menu_item_id', i.menu_item_id,
                                                              'quantity', i.quantity, 'subtotal', i.subtotal)),
                                 '[]'::jsonb)
                   from public.order_items i where i.order_id = o.id and i.subtotal > 0), 0) t), 0), 2), 0))
  end
  from public.orders o where o.id = p_order;
$$;

revoke all on function public.order_service_share(uuid, uuid, numeric, numeric) from public, anon, authenticated;

create or replace function public.sri_order_invoice_amount(p_order uuid)
returns numeric
language sql
stable
security definer
set search_path = public
as $$
  select public.sri_invoice_amount(o.branch_id,
           (select coalesce(jsonb_agg(jsonb_build_object('menu_item_id', oi.menu_item_id,
                                                         'quantity', oi.quantity,
                                                         'subtotal', oi.subtotal)), '[]'::jsonb)
              from public.order_items oi where oi.order_id = o.id),
           o.delivery_fee) + o.service_charge
    from public.orders o where o.id = p_order;
$$;

revoke all on function public.sri_order_invoice_amount(uuid) from public, anon, authenticated;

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
  -- F-136: el servicio, sobre la base sin IVA de las líneas (la cuenta que
  -- recibe platos lleva el de su tipo).
  v_service := public.order_lines_service(v_branch, coalesce(v_append.order_type::text, v_order_type), v_lines);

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
    if public.sri_buyer_required(v_branch, public.sri_invoice_amount(v_branch, v_lines, v_fee) + v_service) then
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
           service_charge = service_charge + v_service,
           total = total + v_total + v_service,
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

create or replace function public.request_item_removal(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_note_max constant int := 300;
  v_order    public.orders%rowtype;
  v_line     public.order_items%rowtype;
  v_id       uuid;
  v_line_id  uuid;
  v_qty      int;
  v_code     text;
  v_note     text;
  v_left     int;
  v_amount   numeric;
  v_problem  text;
  v_session  uuid;
  v_req      uuid;
begin
  if auth.uid() is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Inicia sesión.');
  end if;
  if not exists (select 1 from public.profiles where id = auth.uid() and role in ('admin', 'personal')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el personal del local pide devoluciones.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos.');
  end if;
  v_id := public.try_uuid(p->>'order_id');
  v_line_id := public.try_uuid(p->>'item_id');
  v_qty := public.try_int(p->>'quantity');
  v_code := nullif(p->>'reason_code', '');
  v_note := nullif(btrim(coalesce(p->>'note', '')), '');
  if v_id is null or not public.order_in_my_tenant(v_id) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  select * into v_order from public.orders where id = v_id for update;
  if found and public.order_advance_applied(v_order.id) > 0 then
    return jsonb_build_object('ok', false, 'error', 'reservation_advance',
      'message', 'Esta cuenta tiene una parte pagada con el anticipo de su reserva: se resuelve desde la reserva.');
  end if;
  if not public.is_admin()
     and not public.has_permission('payments.confirm', v_order.branch_id)
     and not public.has_permission('payments.refund', v_order.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Pide la devolución quien cobra en esta sucursal, o el dueño.');
  end if;
  if v_order.status = 'cancelada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese pedido ya está cancelado.');
  end if;
  if v_order.payment_status <> 'pagada' or v_order.total <= 0 then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ese pedido no está cobrado: quitar un plato con devolución es para pedidos cobrados.');
  end if;
  if exists (select 1 from public.refund_requests r where r.order_id = v_id and r.status = 'pendiente') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ya hay una devolución pedida para este pedido: la autoriza o la rechaza un gerente.');
  end if;
  select * into v_line from public.order_items where id = v_line_id and order_id = v_id for update;
  if not found or v_line.line_kind <> 'normal' then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese plato no está en la cuenta del pedido.');
  end if;
  if v_qty is null or v_qty < 1 or v_qty > v_line.quantity then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('Elige cuántos quitar: de 1 a %s.', v_line.quantity));
  end if;
  -- Quitar todo es cancelar el pedido (con su devolución completa).
  v_left := (select coalesce(sum(oi.quantity), 0) from public.order_items oi
              where oi.order_id = v_id and oi.line_kind = 'normal') - v_qty;
  if v_left < 1 then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Quitar todos los platos es cancelar el pedido: usa «Cancelar pedido».');
  end if;
  -- R1: con la cocina empezada, no por arrepentimiento del cliente.
  if v_code = 'customer_request' and public.order_kitchen_started(v_order) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'El cliente ya pagó y la cocina empezó: no se devuelve el dinero por cambiar de idea (regla del negocio). Solo si la falla es del restaurante.');
  end if;
  if not public.order_reason_ok('removal', v_code, v_note) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige el motivo de la lista; con «Otro motivo», escribe una nota de 3 a 300 caracteres.');
  end if;
  v_problem := public.order_removal_blocker(v_order);
  if v_problem is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', v_problem);
  end if;
  -- Lo que baja la línea, sin redondeos acumulados.
  v_amount := v_line.subtotal - round(v_line.unit_price * (v_line.quantity - v_qty), 2);
  if v_amount <= 0 then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese plato no tiene un monto que devolver.');
  end if;
  -- F-136: con su parte del servicio, si el pedido lo lleva.
  v_amount := v_amount + public.order_service_share(v_order.id, v_line.menu_item_id, v_qty, v_amount);
  -- De qué turno sale el efectivo: el del cobro si sigue abierto; si cerró,
  -- el turno abierto de quien pide en esta sucursal (como request_refund).
  if v_order.payment_method = 'efectivo' and v_order.cash_session_id is not null then
    if exists (select 1 from public.cash_sessions s
                where s.id = v_order.cash_session_id and s.status = 'open') then
      v_session := v_order.cash_session_id;
    else
      select s.id into v_session from public.cash_sessions s
       where s.status = 'open' and s.branch_id = v_order.branch_id and s.opened_by = auth.uid()
       order by s.opened_at desc
       limit 1;
      if v_session is null then
        return jsonb_build_object('ok', false, 'error', 'invalid_state',
          'message', 'El turno de caja del cobro ya cerró: abre tu turno en esta sucursal para devolver el efectivo.');
      end if;
    end if;
  end if;

  insert into public.refund_requests (tenant_id, branch_id, order_id, kind, amount, method, reason_code,
                                      note, cash_session_id, requested_by, order_item_id, quantity)
  values (coalesce((select b.tenant_id from public.branches b where b.id = v_order.branch_id),
                   public.current_tenant_id()),
          v_order.branch_id, v_id, 'removal', v_amount, v_order.payment_method::text, v_code,
          left(v_note, c_note_max), v_session, auth.uid(), v_line_id, v_qty)
  returning id into v_req;
  -- Un toque sin cambios para que las otras pantallas (Realtime) lo vean.
  update public.orders set status = status where id = v_id;
  perform public.log_audit('orders.item_removal_requested', 'order', v_id::text,
    jsonb_build_object('request_id', v_req, 'item_id', v_line_id, 'name', v_line.name, 'quantity', v_qty,
                       'amount', v_amount, 'reason_code', v_code, 'reason', v_note,
                       'payment_method', v_order.payment_method));
  return jsonb_build_object('ok', true, 'request_id', v_req, 'kind', 'removal', 'amount', v_amount);
end $$;

revoke all on function public.request_item_removal(jsonb) from public, anon;
grant execute on function public.request_item_removal(jsonb) to authenticated;

create or replace function public.order_remove_item(p_order public.orders, p_req public.refund_requests)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_line     public.order_items%rowtype;
  v_started  boolean := public.order_kitchen_started(p_order);
  v_needs    jsonb;
  v_consumed jsonb := p_order.stock_consumed;
  v_ids      uuid[];
  v_take     numeric;
  v_r        jsonb;
  v_waste    boolean := false;
  k          text;
  v          numeric;
  v_inv      public.electronic_invoices%rowtype;
  -- F-136: lo del plato y su parte del servicio (la solicitud trae los dos).
  v_dish     numeric;
  v_share    numeric;
begin
  select * into v_line from public.order_items where id = p_req.order_item_id for update;
  v_dish := v_line.subtotal - round(v_line.unit_price * (v_line.quantity - p_req.quantity), 2);
  v_share := greatest(p_req.amount - v_dish, 0);
  select coalesce(jsonb_object_agg(n.inventory_item_id, n.needed), '{}'::jsonb) into v_needs
    from public.order_line_stock_needs(v_line.id, p_req.quantity) n;
  if v_consumed is not null and p_order.stock_restored_at is null then
    select array_agg(e.key::uuid order by e.key::uuid) into v_ids from jsonb_each(v_needs) e;
    perform 1 from public.inventory_items where id = any(coalesce(v_ids, '{}'::uuid[])) order by id for update;
    for k, v in select e.key, (e.value #>> '{}')::numeric from jsonb_each(v_needs) e order by e.key::uuid loop
      -- Solo lo que el pedido de verdad descontó.
      v_take := least(v, coalesce((v_consumed->>k)::numeric, 0));
      continue when v_take <= 0;
      if v_started then
        v_r := public.inventory_apply(k::uuid, 'devolucion', v_take,
                                      (select i.avg_cost from public.inventory_items i where i.id = k::uuid),
                                      p_order.id, null, 'Plato quitado', now());
        if coalesce(v_r->>'ok', 'false') = 'true' then
          v_r := public.inventory_apply(k::uuid, 'merma', -v_take, null, p_order.id, null,
                                        'Merma: plato quitado ya preparado', now());
          v_waste := true;
        end if;
      else
        v_r := public.inventory_apply(k::uuid, 'devolucion', v_take, null, p_order.id, null, 'Plato quitado', now());
      end if;
      v_consumed := jsonb_set(v_consumed, array[k],
                              to_jsonb(round(coalesce((v_consumed->>k)::numeric, 0) - v_take, 3)));
    end loop;
  end if;

  if v_line.quantity - p_req.quantity > 0 then
    update public.order_items
       set quantity = quantity - p_req.quantity,
           subtotal = round(unit_price * (quantity - p_req.quantity), 2)
     where id = v_line.id;
  else
    update public.order_items set line_kind = 'quitada', subtotal = 0 where id = v_line.id;
  end if;
  update public.orders
     set subtotal = subtotal - v_dish, service_charge = greatest(service_charge - v_share, 0),
         total = total - p_req.amount,
         stock_consumed = v_consumed
   where id = p_order.id;
  insert into public.order_adjustments (tenant_id, order_id, order_item_id, kind, item_snapshot, quantity, cost,
                                        amount, refund_request_id, reason_code, note, authorized_by, status,
                                        closed_at, service_share)
  values (p_req.tenant_id, p_order.id, v_line.id, 'removal',
          jsonb_build_object('menu_item_id', v_line.menu_item_id, 'name', v_line.name,
                             'variant_label', v_line.variant_label, 'modifiers_label', v_line.modifiers_label,
                             'unit_price', v_line.unit_price, 'quantity', v_line.quantity),
          p_req.quantity, 0, p_req.amount, p_req.id, p_req.reason_code, p_req.note, auth.uid(), 'aplicado', now(),
          v_share);
  insert into public.order_events (order_id, event, actor, note, reason_code, total, payment_method)
  values (p_order.id, 'ajuste', auth.uid(),
          left(format('Quitado %s× %s (devolución de %s)', p_req.quantity, v_line.name, p_req.amount)
               || coalesce(': ' || p_req.note, ''), 300),
          p_req.reason_code, p_req.amount, p_order.payment_method::text);
  -- P6b: con factura con los datos del cliente, lo quitado pide su nota de
  -- crédito parcial (Gerencia → Facturación la emite).
  select * into v_inv from public.electronic_invoices
   where order_id = p_order.id and doc_type = '01' and status = 'autorizada' and buyer_id_type <> '07'
   order by created_at desc limit 1;
  if found then
    insert into public.credit_note_requests (tenant_id, invoice_id, order_id, cause, status, note, amount, lines,
                                             refund_request_id)
    values (v_inv.tenant_id, v_inv.id, p_order.id, 'item_removed', 'pendiente',
            left(format('Quitado %s× %s', p_req.quantity, v_line.name), 300), v_dish,
            jsonb_build_array(jsonb_build_object('order_item_id', v_line.id, 'quantity', p_req.quantity)),
            p_req.id);
  end if;
  return jsonb_build_object('ok', true, 'waste', v_waste, 'credit_note_requested', v_inv.id is not null);
end $$;

revoke all on function public.order_remove_item(public.orders, public.refund_requests) from public, anon, authenticated;

create or replace function public.merge_reservation_accounts(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_reason constant text := 'account_merged';
  v_src     public.reservation_accounts%rowtype;
  v_dst     public.reservation_accounts%rowtype;
  v_res     public.reservations%rowtype;
  v_from    public.orders%rowtype;
  v_to      public.orders%rowtype;
  v_lines   int;
  v_note    text;
begin
  if not public.is_admin() and not public.has_permission('orders.create') then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el personal junta cuentas.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan las cuentas.');
  end if;
  select * into v_src from public.reservation_accounts where id = public.try_uuid(p->>'from_account_id');
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa cuenta no existe.');
  end if;
  select * into v_dst from public.reservation_accounts where id = public.try_uuid(p->>'to_account_id');
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa cuenta no existe.');
  end if;
  if v_dst.reservation_id <> v_src.reservation_id then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Las dos cuentas tienen que ser de la misma reserva.');
  end if;
  if v_dst.id = v_src.id then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige otra cuenta.');
  end if;

  -- Primero la reserva y después los pedidos, en orden (como move_reservation_item).
  select * into v_res from public.reservations
   where id = v_src.reservation_id and tenant_id = public.current_tenant_id()
     for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa reserva no existe.');
  end if;
  if not public.is_admin() and not public.has_permission('orders.create', v_res.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para registrar pedidos en esa sucursal.');
  end if;
  if v_res.status = 'cancelada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Esa reserva está cancelada.');
  end if;
  perform 1 from public.orders
   where reservation_account_id in (v_src.id, v_dst.id) order by id for update;
  select * into v_from from public.orders where reservation_account_id = v_src.id;
  select * into v_to from public.orders where reservation_account_id = v_dst.id;
  if v_from.id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', format('La cuenta de %s no tiene platos: no hay nada que juntar.', v_src.name));
  end if;
  if v_to.id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', format('La cuenta de %s no tiene platos: si todo es de esa persona, cámbiale el nombre a la cuenta de %s.',
                        v_dst.name, v_src.name));
  end if;
  if v_from.status = 'cancelada' or v_from.payment_status <> 'pendiente' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', format('La cuenta de %s ya está cobrada o cancelada: no se junta.', v_src.name));
  end if;
  if v_to.status = 'cancelada' or v_to.payment_status <> 'pendiente' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', format('La cuenta de %s ya está cobrada o cancelada: no recibe platos.', v_dst.name));
  end if;
  if (v_to.status <> 'nueva') <> (v_from.status <> 'nueva') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Una de las dos cuentas ya está en la cocina y la otra no: júntalas antes de empezar o cuando las dos estén en la cocina.');
  end if;
  -- Como pasar un plato: una cortesía, un cambio o una devolución se resuelven en su cuenta.
  if exists (select 1 from public.order_items i where i.order_id = v_from.id and i.line_kind <> 'normal')
     or exists (select 1 from public.order_adjustments j where j.order_id = v_from.id)
     or exists (select 1 from public.refund_requests r where r.order_id = v_from.id) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', format('La cuenta de %s tiene una cortesía, un cambio o una devolución: pasa sus platos uno por uno.',
                        v_src.name));
  end if;
  -- F-100: sin empezar, si una descuenta al momento y la otra el día de la
  -- reserva, las dos pasan a descontar el día de la reserva. Va después de
  -- todo lo que puede rechazar (revisión, F-102): una respuesta de error no
  -- cambia nada. Los insumos de las dos se bloquean juntos y en orden.
  if v_from.status = 'nueva' and v_from.stock_deferred is distinct from v_to.stock_deferred then
    perform 1 from public.inventory_items
     where id::text in (select jsonb_object_keys(coalesce(v_from.stock_consumed, '{}'::jsonb))
                        union select jsonb_object_keys(coalesce(v_to.stock_consumed, '{}'::jsonb)))
     order by id for update;
    perform public.reservation_defer_stock(v_from.id);
    perform public.reservation_defer_stock(v_to.id);
    select * into v_from from public.orders where id = v_from.id;
    select * into v_to from public.orders where id = v_to.id;
  end if;

  -- Todos los platos pasan, con lo que pagó el anticipo (prepaid), sus
  -- cambios y lo que ya se descontó del stock: el dinero de la reserva no cambia.
  update public.order_items set order_id = v_to.id where order_id = v_from.id;
  get diagnostics v_lines = row_count;
  update public.orders o
     set subtotal = o.subtotal + v_from.subtotal,
         service_charge = o.service_charge + v_from.service_charge,
         total = o.total + v_from.total,
         stock_consumed = case when v_from.stock_consumed is null or v_from.stock_consumed = '{}'::jsonb
                                 then o.stock_consumed
           else (select coalesce(jsonb_object_agg(k, round(
                          coalesce((o.stock_consumed->>k)::numeric, 0) + coalesce((v_from.stock_consumed->>k)::numeric, 0), 3)),
                        '{}'::jsonb)
                   from (select jsonb_object_keys(coalesce(o.stock_consumed, '{}'::jsonb)) as k
                         union select jsonb_object_keys(v_from.stock_consumed)) ks) end,
         -- Las alergias del grupo: si la que recibe no tenía, toma las de la otra (con su permiso).
         allergy_notes = coalesce(o.allergy_notes, v_from.allergy_notes),
         health_consent_at = coalesce(o.health_consent_at, v_from.health_consent_at),
         -- Un plato que todavía no se sirvió vuelve a abrir la cuenta servida (como al pasar un plato).
         status = case when o.status = 'entregado' and v_from.status <> 'entregado'
                       then 'preparando'::public.order_status else o.status end
   where o.id = v_to.id;
  -- La cuenta que se juntó queda vacía y cancelada: su stock pasó con los
  -- platos, así que no hay nada que devolver.
  update public.orders
     set subtotal = 0, total = 0, service_charge = 0,
         stock_consumed = case when stock_consumed is null then null else '{}'::jsonb end
   where id = v_from.id;
  v_note := left(format('La cuenta de %s se juntó con la de %s (%s platos).', v_src.name, v_dst.name, v_lines), 300);
  perform set_config('ojo.order_reason', c_reason, true);
  perform set_config('ojo.order_reason_note', v_note, true);
  update public.orders
     set status = 'cancelada', cancel_kind = 'cancel', cancel_reason_code = c_reason, cancelled_by = auth.uid()
   where id = v_from.id;
  perform set_config('ojo.order_reason', '', true);
  perform set_config('ojo.order_reason_note', '', true);
  insert into public.order_events (order_id, event, actor, note, total)
  values (v_to.id, 'ajuste', auth.uid(), v_note, v_from.total);
  update public.reservations set updated_at = now() where id = v_res.id;
  perform public.log_audit('reservation.accounts_merged', 'reservation', v_res.id::text,
    jsonb_build_object('from', v_src.name, 'to', v_dst.name, 'lines', v_lines, 'amount', v_from.total,
      'from_order', v_from.id, 'to_order', v_to.id));
  return jsonb_build_object('ok', true, 'from_order_id', v_from.id, 'to_order_id', v_to.id, 'lines', v_lines);
end $$;

revoke all on function public.merge_reservation_accounts(jsonb) from public, anon;
grant execute on function public.merge_reservation_accounts(jsonb) to authenticated;

create or replace function public.move_reservation_item(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_line    public.order_items%rowtype;
  v_src     public.reservation_accounts%rowtype;
  v_dst     public.reservation_accounts%rowtype;
  v_res     public.reservations%rowtype;
  v_from    public.orders%rowtype;
  v_to      public.orders%rowtype;
  v_qty     int;
  v_whole   boolean;
  v_started boolean;
  v_amount  numeric(12,2);
  v_paid    numeric(12,2);
  -- F-136: la parte del servicio que pasa con el plato.
  v_share   numeric(12,2) := 0;
  v_item    uuid;
  v_needs   jsonb := '{}'::jsonb;
  v_allergy text;
  v_consent timestamptz;
  v_note    text;
begin
  if not (public.is_admin() or public.has_permission('orders.create')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el personal pasa platos entre cuentas.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos del plato.');
  end if;
  v_qty := public.try_int(p->>'quantity');
  if v_qty is null or v_qty not between 1 and 99 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige cuántas porciones pasar.');
  end if;
  select * into v_line from public.order_items where id = public.try_uuid(p->>'item_id');
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese plato no existe.');
  end if;
  select a.* into v_src from public.reservation_accounts a
    join public.orders o on o.reservation_account_id = a.id
   where o.id = v_line.order_id;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Ese plato no es de una cuenta de una reserva.');
  end if;
  select * into v_dst from public.reservation_accounts where id = public.try_uuid(p->>'account_id');
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa cuenta no existe.');
  end if;
  if v_dst.reservation_id <> v_src.reservation_id then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Las dos cuentas tienen que ser de la misma reserva.');
  end if;
  if v_dst.id = v_src.id then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El plato ya está en esa cuenta.');
  end if;

  -- Primero la reserva y después los pedidos, en orden (como el cobro, F-69).
  select * into v_res from public.reservations
   where id = v_src.reservation_id and tenant_id = public.current_tenant_id()
     for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa reserva no existe.');
  end if;
  if not public.is_admin() and not public.has_permission('orders.create', v_res.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para registrar pedidos en esa sucursal.');
  end if;
  if v_res.status = 'cancelada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Esa reserva está cancelada.');
  end if;
  perform 1 from public.orders
   where reservation_account_id in (v_src.id, v_dst.id) order by id for update;
  select * into v_from from public.orders where reservation_account_id = v_src.id;
  select * into v_to from public.orders where reservation_account_id = v_dst.id;
  select * into v_line from public.order_items where id = v_line.id for update;
  if v_line.order_id is distinct from v_from.id then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ese plato acaba de cambiar: vuelve a abrir la reserva.');
  end if;
  if v_from.status = 'cancelada' or v_from.payment_status <> 'pendiente' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', format('La cuenta de %s ya está cobrada o cancelada: sus platos no se mueven.', v_src.name));
  end if;
  if v_to.id is not null and (v_to.status = 'cancelada' or v_to.payment_status <> 'pendiente') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', format('La cuenta de %s ya está cobrada o cancelada: no recibe platos.', v_dst.name));
  end if;
  if v_line.line_kind <> 'normal' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Solo se pasan platos pedidos, no una cortesía ni un plato quitado.');
  end if;
  if exists (select 1 from public.order_items c where c.parent_item_id = v_line.id)
     or exists (select 1 from public.order_adjustments j where j.order_item_id = v_line.id)
     or exists (select 1 from public.refund_requests r where r.order_item_id = v_line.id) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ese plato tiene una cortesía, un cambio o una devolución: no se pasa a otra cuenta.');
  end if;
  if v_qty > v_line.quantity then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('De ese plato hay %s.', v_line.quantity));
  end if;
  v_whole := v_qty = v_line.quantity;
  if v_whole and not exists (select 1 from public.order_items o
                              where o.order_id = v_from.id and o.id <> v_line.id and o.line_kind = 'normal') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', format('La cuenta de %s se quedaría sin platos: si lo suyo es de otra persona, cámbiale el nombre a la cuenta.',
                        v_src.name));
  end if;
  v_started := v_from.status <> 'nueva';
  if v_to.id is not null and (v_to.status <> 'nueva') <> v_started then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Una de las dos cuentas ya está en la cocina y la otra no: pasa el plato antes de empezar o cuando las dos estén en la cocina.');
  end if;
  -- Revisión de B6.7 (F-100): sin empezar, una cuenta puede descontar al
  -- momento (nació sin platos con receta) y otra el día de la reserva (4.4).
  -- Si son distintas, las dos pasan a descontar el día de la reserva: lo ya
  -- descontado vuelve al inventario y la cocina lo descuenta al empezar.
  if not v_started and v_to.id is not null
     and v_from.stock_deferred is distinct from v_to.stock_deferred then
    perform 1 from public.inventory_items
     where id::text in (select jsonb_object_keys(coalesce(v_from.stock_consumed, '{}'::jsonb))
                        union select jsonb_object_keys(coalesce(v_to.stock_consumed, '{}'::jsonb)))
     order by id for update;
    perform public.reservation_defer_stock(v_from.id);
    perform public.reservation_defer_stock(v_to.id);
    select * into v_from from public.orders where id = v_from.id;
    select * into v_to from public.orders where id = v_to.id;
  end if;

  -- Lo que se pasa: el dinero en proporción a las porciones y, si ya se
  -- descontó (la cocina empezó o la cuenta descuenta al momento, F-100), lo
  -- que se descontó de ese plato (sin pasar de lo descontado).
  v_amount := case when v_whole then v_line.subtotal
                   else round(v_line.subtotal * v_qty / v_line.quantity, 2) end;
  v_paid := case when v_whole then v_line.prepaid
                 else least(round(v_line.prepaid * v_qty / v_line.quantity, 2), v_amount) end;
  -- F-136: su parte del servicio pasa con el plato.
  v_share := public.order_service_share(v_from.id, v_line.menu_item_id, v_qty, v_amount);
  if v_from.stock_consumed is not null and not v_from.stock_deferred then
    select coalesce(jsonb_object_agg(n.inventory_item_id::text,
             least(n.needed, coalesce((v_from.stock_consumed->>(n.inventory_item_id::text))::numeric, 0))),
           '{}'::jsonb)
      into v_needs
      from public.order_line_stock_needs(v_line.id, v_qty) n;
  end if;

  -- La cuenta que recibe y no tenía pedido: nace en la misma etapa de cocina,
  -- con las alergias del grupo (como add_order_items).
  if v_to.id is null then
    select o.allergy_notes, o.health_consent_at into v_allergy, v_consent
      from public.orders o
      join public.reservation_accounts a on a.id = o.reservation_account_id
     where a.reservation_id = v_res.id and o.allergy_notes is not null and o.health_consent_at is not null
     order by o.created_at
     limit 1;
    insert into public.orders (
      customer_name, customer_phone, created_by, order_type, status, payment_status, payment_method,
      subtotal, total, reservation_at, people_count, table_number, branch_id, channel, billing_type,
      consent_version, consent_at, allergy_notes, health_consent_at, stock_deferred, stock_consumed,
      reservation_account_id)
    values (
      v_dst.name, v_res.holder_phone, auth.uid(), 'reserva', v_from.status, 'pendiente', 'pendiente',
      0, 0, v_from.reservation_at, v_from.people_count, v_from.table_number, v_from.branch_id,
      v_from.channel, 'consumidor_final', v_from.consent_version, v_from.consent_at, v_allergy, v_consent,
      v_from.stock_deferred, case when v_started then '{}'::jsonb end, v_dst.id)
    returning * into v_to;
  end if;

  if v_whole then
    update public.order_items set order_id = v_to.id where id = v_line.id;
    v_item := v_line.id;
  else
    insert into public.order_items (
      order_id, menu_item_id, name, variant_label, quantity, unit_price, subtotal, combo, notes,
      modifiers_label, line_kind, allergens, preordered, prepaid)
    values (
      v_to.id, v_line.menu_item_id, v_line.name, v_line.variant_label, v_qty, v_line.unit_price, v_amount,
      v_line.combo, v_line.notes, v_line.modifiers_label, 'normal', v_line.allergens, v_line.preordered, v_paid)
    returning id into v_item;
    insert into public.order_item_modifiers (
      order_item_id, component_id, name, action, price_delta, inventory_item_id, quantity_delta)
    select v_item, m.component_id, m.name, m.action, m.price_delta, m.inventory_item_id, m.quantity_delta
      from public.order_item_modifiers m
     where m.order_item_id = v_line.id;
    update public.order_items
       set quantity = quantity - v_qty, subtotal = subtotal - v_amount, prepaid = prepaid - v_paid
     where id = v_line.id;
  end if;

  update public.orders o
     set subtotal = o.subtotal - v_amount,
         service_charge = greatest(o.service_charge - v_share, 0),
         total = o.total - v_amount - v_share,
         stock_consumed = case when v_needs = '{}'::jsonb or o.stock_consumed is null then o.stock_consumed
           else (select coalesce(jsonb_object_agg(k, round(
                          coalesce((o.stock_consumed->>k)::numeric, 0) - coalesce((v_needs->>k)::numeric, 0), 3)),
                        '{}'::jsonb)
                   from jsonb_object_keys(o.stock_consumed) as k) end
   where o.id = v_from.id;
  -- Un plato que todavía no se sirvió vuelve a abrir en la cocina la cuenta
  -- que ya estaba servida (como al agregar platos).
  update public.orders o
     set subtotal = o.subtotal + v_amount,
         service_charge = o.service_charge + v_share,
         total = o.total + v_amount + v_share,
         stock_consumed = case when v_needs = '{}'::jsonb then o.stock_consumed
           else (select coalesce(jsonb_object_agg(k, round(
                          coalesce((o.stock_consumed->>k)::numeric, 0) + coalesce((v_needs->>k)::numeric, 0), 3)),
                        '{}'::jsonb)
                   from (select jsonb_object_keys(coalesce(o.stock_consumed, '{}'::jsonb)) as k
                         union select jsonb_object_keys(v_needs)) ks) end,
         status = case when o.status = 'entregado' and v_from.status <> 'entregado'
                       then 'preparando'::public.order_status else o.status end
   where o.id = v_to.id;

  v_note := left(format('%s × %s pasó de la cuenta de %s a la de %s', v_qty, v_line.name, v_src.name, v_dst.name), 300);
  insert into public.order_events (order_id, event, actor, note, total)
  values (v_from.id, 'ajuste', auth.uid(), v_note, -v_amount),
         (v_to.id, 'ajuste', auth.uid(), v_note, v_amount);
  perform public.log_audit('reservation.item_moved', 'reservation', v_res.id::text,
    jsonb_build_object('from', v_src.name, 'to', v_dst.name, 'item', v_line.name, 'quantity', v_qty,
      'amount', v_amount, 'prepaid', v_paid, 'from_order', v_from.id, 'to_order', v_to.id));
  return jsonb_build_object('ok', true, 'from_order_id', v_from.id, 'to_order_id', v_to.id,
    'item_id', v_item, 'amount', v_amount, 'prepaid', v_paid);
end $$;

revoke all on function public.move_reservation_item(jsonb) from public, anon;
grant execute on function public.move_reservation_item(jsonb) to authenticated;

create or replace function public.prepare_invoice(p_order uuid)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_order    public.orders%rowtype;
  v_entity   public.legal_entities%rowtype;
  v_cfg      public.sri_issuer_settings%rowtype;
  v_estab    public.sri_establishments%rowtype;
  v_point    public.sri_emission_points%rowtype;
  v_register uuid;
  v_today    date := (now() at time zone 'America/Guayaquil')::date;
  v_type     text;
  v_bid      text;
  v_bname    text;
  v_payment  text;
  -- 6.1 B: el anticipo de la reserva y las formas de pago de la factura.
  v_adv      numeric;
  v_pays     jsonb;
  v_single   text;
  v_fix      text;
  v_numeric  text;
  v_key48    text;
  v_key      text;
  v_id       uuid;
  v_line     int := 0;
  v_l        record;
  v_subtotal numeric := 0;
  v_taxsum   numeric := 0;
  v_tip      numeric := 0;
  v_rates    jsonb := '{}'::jsonb;
begin
  -- H26: también la factura automática del cobro (orders_auto_invoice
  -- marca la transacción con ojo.invoice_auto; un cliente no puede fijarla
  -- por la API). 3.1: y quien tiene «enviar facturas» sin cobrar ni caja.
  if not public.is_admin() and coalesce(current_setting('ojo.invoice_auto', true), '') <> '1'
     and not public.invoice_send_allowed() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el dueño o quien envía facturas prepara facturas.');
  end if;
  if not public.is_module_enabled('module_facturacion') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'La facturación electrónica está apagada (Configuración → Módulos).');
  end if;
  -- El pedido se bloquea antes de mirarlo, como en confirm_payment y
  -- revert_payment (revisión de P2, P2-08): si alguien revierte el cobro a la
  -- vez, una de las dos espera a la otra. Así nunca queda un pedido pendiente
  -- con factura (la reversión ve la factura y responde has_invoice, o esta ve
  -- el pedido pendiente y responde invalid_state). En el cobro, el pedido ya
  -- está bloqueado por la misma transacción.
  select * into v_order from public.orders where id = p_order for update;
  -- F-37 (B9.1): un pedido de otro negocio no existe para quien llama.
  if not found or not public.order_in_my_tenant(p_order) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  if v_order.payment_status <> 'pagada' or v_order.status = 'cancelada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Solo se factura un pedido cobrado: una factura a consumidor final ya no se anula.');
  end if;
  -- F-167: una reserva se factura al servirla (R4), como en orders_auto_invoice.
  if v_order.order_type = 'reserva' and v_order.status <> 'entregado' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Una reserva se factura al entregarla.');
  end if;
  if exists (select 1 from public.electronic_invoices where order_id = p_order) then
    return jsonb_build_object('ok', false, 'error', 'duplicate', 'message', 'Ese pedido ya tiene factura.');
  end if;

  -- Emisor, establecimiento y punto de emisión del pedido.
  select le.* into v_entity from public.branches b join public.legal_entities le on le.id = b.legal_entity_id
   where b.id = v_order.branch_id;
  select * into v_cfg from public.sri_issuer_settings where legal_entity_id = v_entity.id;
  select * into v_estab from public.sri_establishments where branch_id = v_order.branch_id;
  if v_entity.ruc is null or v_cfg.legal_entity_id is null or v_estab.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', 'Completa el RUC, los datos del emisor y el establecimiento en Configuración → Facturación.');
  end if;
  -- La caja del cobro en efectivo; la web, su caja propia; si no, la principal.
  v_register := coalesce(
    (select cash_register_id from public.cash_sessions where id = v_order.cash_session_id),
    case when v_order.channel = 'web' then
      (select id from public.cash_registers where branch_id = v_order.branch_id and kind = 'web' limit 1) end,
    (select id from public.cash_registers where branch_id = v_order.branch_id and kind = 'pos' and active
      order by created_at limit 1));
  -- Un bloqueo por punto de emisión: numeración sin huecos.
  select * into v_point from public.sri_emission_points
   where cash_register_id = v_register and environment = v_cfg.environment and doc_type = '01'
   for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', 'La caja de este pedido no tiene punto de emisión (Configuración → Facturación).');
  end if;

  -- Comprador: RUC (04), cédula (05) o consumidor final (07).
  v_bid := nullif(regexp_replace(coalesce(v_order.billing_id, ''), '\D', '', 'g'), '');
  if v_order.billing_type = 'factura' and v_bid ~ '^[0-9]{13}$' then
    v_type := '04';
  elsif v_order.billing_type = 'factura' and v_bid ~ '^[0-9]{10}$' then
    v_type := '05';
  else
    v_type := '07';
    v_bid := '9999999999999';
  end if;
  -- F-166: en una sola línea y sin lo que el XML del SRI no admite.
  v_bname := case when v_type = '07' then 'CONSUMIDOR FINAL'
                  else left(coalesce(public.xml_safe_text(coalesce(v_order.billing_name, v_order.customer_name)),
                                     btrim(coalesce(v_order.billing_name, v_order.customer_name))), 300) end;
  v_payment := case v_order.payment_method
    when 'efectivo' then '01' when 'transferencia' then '20'
    -- 3b.3: con tarjeta en línea, el tipo de la tarjeta que aprobó PayPhone.
    when 'tarjeta' then coalesce(
      (select case when op.card_type ilike 'deb%' then '16' when op.card_type ilike 'cred%' then '19' end
         from public.online_payments op
        where op.order_id = v_order.id and op.status = 'aprobado'
        order by op.confirmed_at desc limit 1),
      v_cfg.card_payment_code) end;
  if v_payment is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'El pedido no tiene una forma de pago válida.');
  end if;

  -- Numeración y clave de acceso (una sola vez, en esta transacción).
  v_numeric := lpad(floor(random() * 100000000)::bigint::text, 8, '0');
  v_key48 := to_char(v_today, 'DDMMYYYY') || '01' || v_entity.ruc || v_cfg.environment::text
          || v_estab.code || v_point.code || lpad(v_point.next_sequential::text, 9, '0')
          || v_numeric || '1';
  v_key := v_key48 || public.sri_access_key_check_digit(v_key48)::text;
  update public.sri_emission_points set next_sequential = next_sequential + 1 where id = v_point.id;

  insert into public.electronic_invoices (
    order_id, customer_id, legal_entity_id, emission_point_id, environment, establishment_code,
    emission_point_code, sequential, access_key, issue_date, issuer, buyer_id_type, buyer_id,
    buyer_name, buyer_address, buyer_email, subtotal, tax_total, total, payment_code,
    totals_by_rate, keep_until, created_by)
  values (
    p_order, v_order.customer_id, v_entity.id, v_point.id, v_cfg.environment, v_estab.code,
    v_point.code, v_point.next_sequential, v_key, v_today,
    jsonb_build_object(
      'ruc', v_entity.ruc, 'legal_name', v_entity.legal_name, 'trade_name', v_cfg.trade_name,
      'head_office_address', v_cfg.head_office_address, 'establishment_address', v_estab.address,
      'keeps_books', v_entity.keeps_books, 'regime', v_entity.regime,
      'rimpe_legend', public.sri_rimpe_legend(v_entity.regime),
      'special_taxpayer', v_cfg.special_taxpayer, 'withholding_agent', v_cfg.withholding_agent,
      'provider_ruc', v_cfg.provider_ruc),
    v_type, v_bid, v_bname,
    case when v_type <> '07' then left(public.xml_safe_text(v_order.billing_address), 300) end,
    case when v_type <> '07' then left(public.xml_safe_text(v_order.billing_email), 254) end,
    0, 0, 0, v_payment, '[]'::jsonb,
    case when v_cfg.environment = 2 then v_today + interval '7 years' end, auth.uid())
  returning id into v_id;

  -- Líneas (docs/22 §3.9): las de order_tax_lines; los totales son la suma
  -- exacta de las líneas.
  for v_l in select * from public.order_tax_lines(p_order, v_today) loop
    if v_l.rate is null then
      raise exception 'No hay una tarifa de IVA vigente el %: revísala en Configuración → Facturación.',
        to_char(v_today, 'DD/MM/YYYY') using errcode = 'P0001';
    end if;
    insert into public.electronic_invoice_lines (invoice_id, line_no, main_code, description, quantity,
      unit_price, subtotal, rate_code, rate, tax_base, tax_value, order_item_id)
    values (v_id, v_l.line_no, v_l.main_code, coalesce(public.xml_safe_text(v_l.description), v_l.description),
            v_l.quantity, v_l.unit_price, v_l.base,
            v_l.rate_code, v_l.rate, v_l.base, v_l.tax, v_l.order_item_id);
    v_line := v_l.line_no;
    v_subtotal := v_subtotal + v_l.base;
    v_taxsum := v_taxsum + v_l.tax;
    v_rates := jsonb_set(v_rates, array[v_l.rate_code], jsonb_build_object(
      'code', v_l.rate_code, 'rate', v_l.rate,
      'base', coalesce((v_rates->v_l.rate_code->>'base')::numeric, 0) + v_l.base,
      'value', coalesce((v_rates->v_l.rate_code->>'value')::numeric, 0) + v_l.tax));
  end loop;
  if v_line = 0 then
    raise exception 'El pedido no tiene platos que facturar.' using errcode = 'P0001';
  end if;
  -- F-136: la propina de la factura es el servicio que lleva el pedido.
  v_tip := v_order.service_charge;

  -- Consumidor final: tope del importe total (docs/22 §2.4).
  if v_type = '07' and v_subtotal + v_taxsum + v_tip > v_cfg.final_consumer_cap then
    raise exception 'A consumidor final se factura hasta % dólares: pide los datos del comprador.',
      v_cfg.final_consumer_cap using errcode = 'P0001';
  end if;

  -- 6.1 B: lo pagado por el anticipo de la reserva, con la forma de sus
  -- pagos verificados (en proporción), y el resto con la del cobro.
  v_adv := public.order_advance_applied(p_order);
  if v_adv > 0 then
    select coalesce(jsonb_agg(jsonb_build_object('code', x.code, 'total', x.total) order by x.code), '[]'::jsonb)
      into v_pays
      from (select y.code, sum(y.total)::numeric(12,2) as total
              from (select case p.method when 'efectivo' then '01' when 'transferencia' then '20'
                                         else v_cfg.card_payment_code end as code,
                           round(v_adv * p.amount / sum(p.amount) over (), 2) as total
                      from public.reservation_payments p
                      join public.reservation_accounts a on a.reservation_id = p.reservation_id
                     where a.id = v_order.reservation_account_id and p.status = 'verificado'
                    union all
                    select v_payment, v_subtotal + v_taxsum + v_tip - v_adv) y
             where y.total > 0
             group by y.code) x;
    if jsonb_array_length(v_pays) < 2 then
      -- Una sola forma (el anticipo cubrió todo, o todo fue de la misma):
      -- la factura va por ella, no por la que se eligió al cobrar.
      v_single := v_pays->0->>'code';
      v_pays := null;
    else
      -- El centavo del reparto va a la forma de ahora (si no quedó nada por
      -- cobrar, a la última): así la suma cuadra con el total.
      v_fix := coalesce((select e->>'code' from jsonb_array_elements(v_pays) e where e->>'code' = v_payment),
                        v_pays->(jsonb_array_length(v_pays) - 1)->>'code');
      v_pays := (select jsonb_agg(case when e.v->>'code' = v_fix
                                       then jsonb_set(e.v, '{total}', to_jsonb(round((e.v->>'total')::numeric
                                         + (v_subtotal + v_taxsum + v_tip)
                                         - (select sum((z->>'total')::numeric) from jsonb_array_elements(v_pays) z), 2)))
                                       else e.v end order by e.ord)
                   from jsonb_array_elements(v_pays) with ordinality e(v, ord));
    end if;
  end if;
  update public.electronic_invoices
     set subtotal = v_subtotal, tax_total = v_taxsum, tip = v_tip,
         payments = v_pays,
         payment_code = coalesce(v_single, payment_code),
         total = v_subtotal + v_taxsum + v_tip,
         totals_by_rate = (select coalesce(jsonb_agg(value order by key), '[]'::jsonb) from jsonb_each(v_rates))
   where id = v_id;
  perform public.log_audit('sri.invoice_prepared', 'electronic_invoice', v_id::text,
    jsonb_build_object('number', v_estab.code || '-' || v_point.code || '-' || lpad(v_point.next_sequential::text, 9, '0'),
                       'environment', v_cfg.environment));
  return jsonb_build_object('ok', true, 'invoice_id', v_id, 'access_key', v_key,
    'number', v_estab.code || '-' || v_point.code || '-' || lpad(v_point.next_sequential::text, 9, '0'),
    'total', v_subtotal + v_taxsum + v_tip);
exception when sqlstate 'P0001' then
  return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', sqlerrm);
end $$;

revoke all on function public.prepare_invoice(uuid) from public, anon;
grant execute on function public.prepare_invoice(uuid) to authenticated;

create or replace function public.acct_order_target(p_order uuid)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_tolerance constant numeric := 0.05;
  v_o      public.orders%rowtype;
  v_inv    public.electronic_invoices%rowtype;
  v_branch uuid;
  v_bname  text;
  v_entity uuid;
  v_date   date;
  v_code   text;
  v_money  text;
  v_reg    uuid;
  v_lines  jsonb := '[]'::jsonb;
  v_warn   jsonb := '[]'::jsonb;
  v_l      record;
  v_ref    record;
  v_sum    numeric := 0;
  v_tax    numeric := 0;
  v_diff   numeric;
  -- P6a: lo devuelto al quitar platos (todo y lo que salió por un movimiento
  -- de caja de otro turno) y, con factura, lo que cubren sus notas de crédito.
  v_refunded  numeric := 0;
  v_mov       numeric := 0;
  v_nc_total  numeric := 0;
  v_uncovered numeric := 0;
  v_full_mov  boolean := false;
  v_loss_key  text;
  -- 6.1 B: lo que el anticipo de la reserva ya pagó (entró antes, por su pago).
  v_adv       numeric := public.order_advance_applied(p_order);
  -- F-136: la parte del servicio devuelta al quitar platos (no la cubre una
  -- nota de crédito: la nota no lleva propina).
  v_shares    numeric := 0;
begin
  select * into v_o from public.orders where id = p_order;
  if not found then
    return null;
  end if;
  v_branch := coalesce(v_o.branch_id, public.default_branch_id());
  select b.legal_entity_id, b.name into v_entity, v_bname from public.branches b where b.id = v_branch;
  v_date := (coalesce(v_o.paid_at, v_o.created_at) at time zone 'America/Guayaquil')::date;
  v_code := upper(left(v_o.id::text, 8));
  select coalesce(sum(r.amount), 0), coalesce(sum(r.amount) filter (where r.cash_movement_id is not null), 0)
    into v_refunded, v_mov
    from public.order_refunds r where r.order_id = p_order and r.kind = 'partial';
  select coalesce(sum(a.service_share), 0) into v_shares
    from public.order_adjustments a where a.order_id = p_order and a.kind = 'removal' and a.status = 'aplicado';
  -- F-24: con una factura autorizada en producción, la venta y su IVA se
  -- quedan declarados aunque se devuelva el dinero; lo devuelto sin nota de
  -- crédito es pérdida (consumidor final) o devolución en ventas (con datos,
  -- mientras la nota no se autoriza).
  select * into v_inv from public.electronic_invoices i
   where i.order_id = p_order and i.doc_type = '01' and i.environment = 2 and i.status = 'autorizada'
   order by i.created_at desc limit 1;
  if v_inv.id is not null then
    v_nc_total := coalesce((select sum(n.total) from public.electronic_invoices n
                             where n.modifies_invoice_id = v_inv.id and n.doc_type = '04'
                               and n.environment = 2 and n.status = 'autorizada'), 0);
    v_loss_key := case when v_inv.buyer_id_type = '07' then 'service_losses' else 'sales_returns' end;
  end if;
  if v_o.payment_status = 'pagada' then
    v_money := case when v_o.cash_session_id is not null or v_o.payment_method = 'efectivo' then 'cash_on_hand'
                    when v_o.payment_method = 'transferencia' then 'bank'
                    when v_o.payment_method = 'tarjeta' then 'card_receivables'
                    else 'unidentified_receipts' end;
    v_reg := case when v_money = 'cash_on_hand'
                  then (select s.cash_register_id from public.cash_sessions s where s.id = v_o.cash_session_id) end;
    if v_o.cash_session_id is not null and v_o.payment_method <> 'efectivo' then
      v_warn := v_warn || to_jsonb(format(
        'El pedido %s se cobró en efectivo en un turno y después cambió a %s: la caja lo sigue esperando; si el dinero llegó por otro medio, reclasifica la diferencia del cierre.',
        v_code, v_o.payment_method));
    elsif v_money = 'unidentified_receipts' then
      v_warn := v_warn || to_jsonb(format('El pedido %s está cobrado sin forma de pago: queda en «cobros por identificar».', v_code));
    end if;
    -- Lo que entró: el total de hoy más lo que se devolvió desde otro turno
    -- (ese movimiento salda «valores por devolver»).
    v_lines := v_lines || jsonb_build_object('key', v_money, 'branch_id', v_branch, 'register_id', v_reg,
                                             'amt', v_o.total + v_mov - v_adv);
    if v_mov > 0 then
      v_lines := v_lines || jsonb_build_object('key', 'customer_refunds_payable', 'branch_id', v_branch, 'amt', -v_mov);
    end if;
    if v_o.status = 'cancelada' then
      v_lines := v_lines || jsonb_build_object('key', 'customer_refunds_payable', 'branch_id', v_branch, 'amt', -v_o.total);
    elsif v_o.order_type = 'reserva' and not public.order_was_delivered(v_o) then
      -- R4 (21-oct): el anticipo de una reserva que todavía no se consume es un
      -- pasivo; no hay venta ni IVA hasta que se entrega y se factura. Al
      -- entregarla, el motor deja la diferencia el día del cambio: el anticipo
      -- pasa a ventas e IVA, con la fecha de la factura. P5: «entregada» es
      -- que alguna vez se entregó; un plato rehecho (vuelve a preparación) no
      -- la regresa a anticipo.
      v_lines := v_lines || jsonb_build_object('key', 'customer_advances', 'branch_id', v_branch,
                                               'amt', -(v_o.total - v_adv));
    else
      -- 6.1 B: lo que pagó el anticipo sale de «Anticipos de clientes».
      if v_adv > 0 then
        v_lines := v_lines || jsonb_build_object('key', 'customer_advances', 'branch_id', v_branch, 'amt', v_adv);
      end if;
      -- Con una factura autorizada en producción, sus cifras (los libros = lo
      -- declarado), menos sus notas de crédito autorizadas.
      if v_inv.id is not null then
        for v_l in select l.main_code, l.rate_code, l.tax_base, l.tax_value
                     from public.electronic_invoice_lines l where l.invoice_id = v_inv.id loop
          v_lines := v_lines || jsonb_build_object(
            'key', public.acct_revenue_role(case when v_l.main_code = 'ENVIO' then 'delivery' else 'item' end, v_l.rate_code),
            'branch_id', v_branch, 'amt', -v_l.tax_base);
          v_sum := v_sum + v_l.tax_base;
          v_tax := v_tax + v_l.tax_value;
        end loop;
        for v_l in select l.main_code, l.rate_code, l.tax_base, l.tax_value
                     from public.electronic_invoice_lines l
                     join public.electronic_invoices n on n.id = l.invoice_id
                    where n.modifies_invoice_id = v_inv.id and n.doc_type = '04'
                      and n.environment = 2 and n.status = 'autorizada' loop
          v_lines := v_lines || jsonb_build_object(
            'key', public.acct_revenue_role(case when v_l.main_code = 'ENVIO' then 'delivery' else 'item' end, v_l.rate_code),
            'branch_id', v_branch, 'amt', v_l.tax_base);
          v_sum := v_sum - v_l.tax_base;
          v_tax := v_tax - v_l.tax_value;
        end loop;
        v_uncovered := greatest(v_refunded - v_shares - v_nc_total, 0);
        if v_uncovered > 0 then
          v_lines := v_lines || jsonb_build_object('key', v_loss_key, 'branch_id', v_branch, 'amt', v_uncovered);
          if v_loss_key = 'sales_returns' then
            v_warn := v_warn || to_jsonb(format(
              'El pedido %s devolvió %s y su nota de crédito no está autorizada: el IVA se ajusta al autorizarla.',
              v_code, v_uncovered));
          end if;
        end if;
        if v_inv.tip is distinct from v_o.service_charge
           and v_inv.tip is distinct from v_o.service_charge + v_shares then
          v_warn := v_warn || to_jsonb(format(
            'La factura del pedido %s lleva %s de servicio y el pedido %s: revísalo con el contador.',
            v_code, v_inv.tip, v_o.service_charge));
        end if;
      else
        for v_l in select * from public.order_tax_lines(p_order, v_date) loop
          if v_l.rate is null then
            raise exception 'No hay una tarifa de IVA vigente el % para el pedido %.', to_char(v_date, 'DD/MM/YYYY'), v_code
              using errcode = 'P0001';
          end if;
          v_lines := v_lines || jsonb_build_object('key', public.acct_revenue_role(v_l.kind, v_l.rate_code),
                                                   'branch_id', v_branch, 'amt', -v_l.base);
          v_sum := v_sum + v_l.base;
          v_tax := v_tax + v_l.tax;
        end loop;
      end if;
      if v_tax <> 0 then
        v_lines := v_lines || jsonb_build_object('key', 'vat_payable', 'branch_id', v_branch, 'amt', -v_tax);
      end if;
      -- F-136: el servicio no es venta: se debe al personal.
      if v_o.service_charge > 0 then
        v_lines := v_lines || jsonb_build_object('key', 'service_charge_payable', 'branch_id', v_branch,
                                                 'amt', -v_o.service_charge);
      end if;
      -- El centavo: lo cobrado menos la suma de las líneas (docs/22 §3.9).
      v_diff := v_o.total - v_o.service_charge + v_uncovered - v_sum - v_tax;
      if v_diff <> 0 then
        v_lines := v_lines || jsonb_build_object('key', 'rounding_differences', 'branch_id', v_branch, 'amt', -v_diff);
        if abs(v_diff) > c_tolerance then
          v_warn := v_warn || to_jsonb(format('El pedido %s no cuadra con sus platos por %s: revísalo.', v_code, v_diff));
        end if;
      end if;
    end if;
  elsif v_o.payment_status = 'reembolsada' then
    if v_o.payment_method = 'efectivo' then
      select e.cash_session_id, e.at into v_ref from public.order_events e
       where e.order_id = p_order and e.event = 'pago' and e.to_payment = 'reembolsada'
       order by e.at desc limit 1;
      v_full_mov := v_ref.cash_session_id is not null
        and exists (select 1 from public.cash_sessions s
                     where s.id = v_ref.cash_session_id and s.status = 'closed' and s.closed_at <= v_ref.at);
      if v_full_mov or v_mov > 0 then
        v_reg := (select s.cash_register_id from public.cash_sessions s
                   where s.id = coalesce(v_ref.cash_session_id, v_o.cash_session_id));
        v_lines := jsonb_build_array(
          jsonb_build_object('key', 'cash_on_hand', 'branch_id', v_branch, 'register_id', v_reg,
                             'amt', case when v_full_mov then v_o.total else 0 end + v_mov),
          jsonb_build_object('key', 'customer_refunds_payable', 'branch_id', v_branch,
                             'amt', -(case when v_full_mov then v_o.total else 0 end + v_mov)));
      end if;
    end if;
    -- F-24: lo facturado en producción se queda; lo que su nota de crédito
    -- no cubre es pérdida (consumidor final) o devolución en ventas.
    if v_inv.id is not null then
      for v_l in select l.main_code, l.rate_code, sum(l.tax_base * l.sg) as tax_base,
                        sum(l.tax_value * l.sg) as tax_value
                   from (select x.main_code, x.rate_code, x.tax_base, x.tax_value,
                                case when x.invoice_id = v_inv.id then 1 else -1 end as sg
                           from public.electronic_invoice_lines x
                          where x.invoice_id = v_inv.id
                             or x.invoice_id in (select n.id from public.electronic_invoices n
                                                  where n.modifies_invoice_id = v_inv.id and n.doc_type = '04'
                                                    and n.environment = 2 and n.status = 'autorizada')) l
                  group by l.main_code, l.rate_code loop
        continue when v_l.tax_base = 0 and v_l.tax_value = 0;
        v_lines := v_lines || jsonb_build_object(
          'key', public.acct_revenue_role(case when v_l.main_code = 'ENVIO' then 'delivery' else 'item' end, v_l.rate_code),
          'branch_id', v_branch, 'amt', -v_l.tax_base);
        v_sum := v_sum + v_l.tax_base;
        v_tax := v_tax + v_l.tax_value;
      end loop;
      if v_tax <> 0 then
        v_lines := v_lines || jsonb_build_object('key', 'vat_payable', 'branch_id', v_branch, 'amt', -v_tax);
      end if;
      if v_sum + v_tax <> 0 then
        v_lines := v_lines || jsonb_build_object('key', v_loss_key, 'branch_id', v_branch, 'amt', v_sum + v_tax);
        if v_loss_key = 'sales_returns' then
          v_warn := v_warn || to_jsonb(format(
            'El pedido %s se devolvió y su nota de crédito no está autorizada: el IVA se ajusta al autorizarla.', v_code));
        end if;
      end if;
    end if;
  end if;
  return jsonb_build_object('entity', v_entity, 'branch', v_branch, 'family', 'sales', 'group', 'sales:' || v_branch,
    'memo', 'Ventas cobradas y cambios del {date} · ' || coalesce(v_bname, ''), 'date', v_date,
    'change_date', (select (max(e.at) at time zone 'America/Guayaquil')::date from public.order_events e
                     where e.order_id = p_order),
    'lines', v_lines,
    'state', jsonb_build_object('code', v_code, 'total', v_o.total, 'advance', v_adv, 'method', v_o.payment_method,
                                'payment_status', v_o.payment_status, 'status', v_o.status,
                                'paid_at', v_o.paid_at, 'warnings', v_warn));
end $$;

revoke all on function public.acct_order_target(uuid) from public, anon, authenticated;

create or replace function public.daily_points(p_from date, p_to date)
returns table (day date, revenue numeric, collected numeric, purchases numeric, orders_count integer)
language sql stable security definer
set search_path = public
as $$
  with days as (
    select d::date as day from generate_series(p_from, p_to, interval '1 day') d
  ),
  o as (
    select (created_at at time zone 'America/Guayaquil')::date as day,
           -- F-136: sin el servicio (se debe al personal).
           sum(total - service_charge) as revenue,
           sum(total - service_charge) filter (where payment_status = 'pagada') as collected,
           count(*)::int as n
    from public.orders
    where status <> 'cancelada'
      and created_at >= (p_from::timestamp at time zone 'America/Guayaquil')
      and created_at <  ((p_to + 1)::timestamp at time zone 'America/Guayaquil')
    group by 1
  ),
  p as (
    select (purchased_at at time zone 'America/Guayaquil')::date as day, sum(total) as purchases
    from public.purchases
    where scope = 'restaurante' and voided_at is null
      and purchased_at >= (p_from::timestamp at time zone 'America/Guayaquil')
      and purchased_at <  ((p_to + 1)::timestamp at time zone 'America/Guayaquil')
    group by 1
  )
  select days.day,
         coalesce(o.revenue, 0), coalesce(o.collected, 0), coalesce(p.purchases, 0), coalesce(o.n, 0)
  from days
  left join o on o.day = days.day
  left join p on p.day = days.day
  -- DR34 (B9.1): el dueño, quien ve las finanzas (finance_guard) o quien
  -- administra los gastos (Gastos suma con esto las compras del mes).
  where (public.finance_guard() is null or public.has_tenant_permission('expenses.manage'))
  order by days.day;
$$;

revoke all on function public.daily_points(date, date) from public, anon;
grant execute on function public.daily_points(date, date) to authenticated;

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
         select o.order_type::text as t, round(sum(o.total - coalesce(o.delivery_fee, 0) - o.service_charge), 2) as s
           from public.orders o where o.status <> 'cancelada' and public.order_sale_at(o) >= p.tf and public.order_sale_at(o) < p.tt
          group by o.order_type) x) as by_channel,
      (select coalesce(round(sum(o.total - o.service_charge), 2), 0) from public.orders o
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
         where pu.scope = 'restaurante' and pu.stock_applied is not true and pu.voided_at is null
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

create or replace function public.finance_range_breakdown(p_from date, p_to date)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  -- Igual que MAX_RANGE_DAYS de lib/validation.ts: 400 días contando ambos extremos.
  c_max_days constant int := 400;
  v_from timestamptz;
  v_to   timestamptz;
  v_out  jsonb;
begin
  -- DR34 (B9.1): el dueño o quien ve las finanzas (finance_guard).
  if public.finance_guard() is not null then
    return public.finance_guard();
  end if;
  if p_from is null or p_to is null or p_from > p_to or p_to - p_from + 1 > c_max_days then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El rango de fechas no es válido (máximo 400 días).');
  end if;
  v_from := p_from::timestamp at time zone 'America/Guayaquil';
  v_to := (p_to + 1)::timestamp at time zone 'America/Guayaquil';
  with o as (
    -- F-136: sin el servicio (se debe al personal).
    select order_type::text as type, coalesce(payment_method::text, 'pendiente') as payment,
           total - service_charge as total
      from public.orders
     where status <> 'cancelada' and created_at >= v_from and created_at < v_to
  ),
  p as (
    select total from public.purchases
     where scope = 'restaurante' and voided_at is null and purchased_at >= v_from and purchased_at < v_to
  )
  select jsonb_build_object(
    'ok', true,
    'revenue', coalesce((select sum(total) from o), 0),
    'orders', (select count(*) from o),
    'by_type', coalesce((
      select jsonb_agg(jsonb_build_object('key', type, 'orders', n, 'total', t) order by t desc)
        from (select type, count(*) as n, sum(total) as t from o group by type) g
    ), '[]'::jsonb),
    'by_payment', coalesce((
      select jsonb_agg(jsonb_build_object('key', payment, 'orders', n, 'total', t) order by t desc)
        from (select payment, count(*) as n, sum(total) as t from o group by payment) g
    ), '[]'::jsonb),
    'stock', coalesce((select sum(total) from p), 0),
    'purchases', (select count(*) from p)
  ) into v_out;
  return v_out;
end $$;

revoke all on function public.finance_range_breakdown(date, date) from public, anon;
grant execute on function public.finance_range_breakdown(date, date) to authenticated;

create or replace function public.finance_cashflow(p_from date, p_to date)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_max_days   constant int := 400;
  c_trend_days constant int := 28;
  c_horizon    constant int := 30;
  v_guard jsonb := public.finance_guard();
  v_tf timestamptz;
  v_tt timestamptz;
  v_today date := (now() at time zone 'America/Guayaquil')::date;
  v_days jsonb;
  v_receivable numeric;
  v_payable numeric;
  v_trend numeric;
begin
  if v_guard is not null then return v_guard; end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from + 1 > c_max_days then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El rango de fechas no es válido (máximo 400 días).');
  end if;
  v_tf := p_from::timestamp at time zone 'America/Guayaquil';
  v_tt := (p_to + 1)::timestamp at time zone 'America/Guayaquil';
  with days as (
    select g::date as day from generate_series(p_from::timestamp, p_to::timestamp, interval '1 day') g
  ),
  -- B6.7: un pedido cobrado suma lo que pagó ese día (su total menos lo que
  -- ya había pagado el anticipo de su reserva)...
  charged as (
    select (coalesce(o.paid_at, o.created_at) at time zone 'America/Guayaquil')::date as day,
           coalesce(o.payment_method::text, 'otro') as method,
           o.total - o.service_charge - coalesce((select sum(i.prepaid) from public.order_items i
                                where i.order_id = o.id and i.line_kind = 'normal'), 0) as amount,
           0::numeric as advance
      from public.orders o
     where o.status <> 'cancelada' and o.payment_status = 'pagada'
       and coalesce(o.paid_at, o.created_at) >= v_tf and coalesce(o.paid_at, o.created_at) < v_tt
  ),
  -- ... y el anticipo entra el día que se verifica.
  advances as (
    select (coalesce(rp.verified_at, rp.created_at) at time zone 'America/Guayaquil')::date as day,
           rp.method::text as method, rp.amount, rp.amount as advance
      from public.reservation_payments rp
     where rp.status = 'verificado'
       and coalesce(rp.verified_at, rp.created_at) >= v_tf and coalesce(rp.verified_at, rp.created_at) < v_tt
  ),
  inflow as (
    select x.day, x.method, sum(x.amount) as amount, sum(x.advance) as advance
      from (select * from charged union all select * from advances) x
     group by 1, 2
  ),
  purchases as (
    select (pu.purchased_at at time zone 'America/Guayaquil')::date as day, sum(pu.total) as amount
      from public.purchases pu
     where pu.scope = 'restaurante' and pu.voided_at is null and pu.purchased_at >= v_tf and pu.purchased_at < v_tt
     group by 1
  ),
  expenses as (
    select d.day, sum(public.expense_amount_between(e.id, d.day, d.day)) as amount
      from days d cross join public.expenses e
     where e.scope = 'restaurante'
     group by d.day
  ),
  drivers as (
    select (dl.driver_paid_at at time zone 'America/Guayaquil')::date as day, sum(dl.driver_cost) as amount
      from public.order_delivery dl
     where dl.driver_paid_at >= v_tf and dl.driver_paid_at < v_tt
     group by 1
  ),
  rows_ as (
    select d.day,
      coalesce((select jsonb_object_agg(i.method, round(i.amount, 2)) from inflow i where i.day = d.day), '{}'::jsonb) as by_method,
      coalesce((select sum(i.amount) from inflow i where i.day = d.day), 0) as inflow,
      coalesce((select sum(i.advance) from inflow i where i.day = d.day), 0) as advances,
      coalesce((select pu.amount from purchases pu where pu.day = d.day), 0) as purchases,
      coalesce((select ex.amount from expenses ex where ex.day = d.day), 0) as expenses,
      coalesce((select dr.amount from drivers dr where dr.day = d.day), 0) as drivers
    from days d
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'day', x.day, 'by_method', x.by_method, 'inflow', round(x.inflow, 2), 'advances', round(x.advances, 2),
           'purchases', round(x.purchases, 2), 'expenses', round(x.expenses, 2), 'drivers', round(x.drivers, 2),
           'outflow', round(x.purchases + x.expenses + x.drivers, 2),
           'net', round(x.inflow - x.purchases - x.expenses - x.drivers, 2),
           'balance', round(x.balance, 2)
         ) order by x.day), '[]'::jsonb)
    into v_days
    from (select r.*, sum(r.inflow - r.purchases - r.expenses - r.drivers) over (order by r.day) as balance
            from rows_ r) x;
  -- Por cobrar: pedidos vivos sin cobrar (transferencias por verificar),
  -- menos lo que ya pagó el anticipo de su reserva (B6.7).
  select coalesce(round(sum(o.total - o.service_charge - coalesce((select sum(i.prepaid) from public.order_items i
                                                 where i.order_id = o.id and i.line_kind = 'normal'), 0)), 2), 0)
    into v_receivable
    from public.orders o where o.status <> 'cancelada' and o.payment_status <> 'pagada';
  -- Por pagar a 30 días: los gastos del restaurante que vencen y los motorizados sin pagar.
  select coalesce(round(sum(public.expense_amount_between(e.id, v_today + 1, v_today + c_horizon)), 2), 0)
    + coalesce((select round(sum(dl.driver_cost), 2) from public.order_delivery dl
                 where dl.dispatched_at is not null and dl.driver_paid_at is null and dl.driver_cost > 0), 0)
    into v_payable
    from public.expenses e where e.scope = 'restaurante';
  -- El ritmo: el neto diario promedio de los últimos 28 días del rango.
  select coalesce(avg((r->>'net')::numeric), 0) into v_trend
    from (select r from jsonb_array_elements(v_days) r order by (r->>'day') desc limit c_trend_days) x;
  return jsonb_build_object('ok', true, 'from', p_from, 'to', p_to, 'data', v_days,
    'inflow', (select coalesce(round(sum((r->>'inflow')::numeric), 2), 0) from jsonb_array_elements(v_days) r),
    'advances', (select coalesce(round(sum((r->>'advances')::numeric), 2), 0) from jsonb_array_elements(v_days) r),
    'outflow', (select coalesce(round(sum((r->>'outflow')::numeric), 2), 0) from jsonb_array_elements(v_days) r),
    'net', (select coalesce(round(sum((r->>'net')::numeric), 2), 0) from jsonb_array_elements(v_days) r),
    'receivable', v_receivable, 'payable_30', v_payable,
    'daily_trend', round(v_trend, 2),
    'projected_30', round(v_trend * c_horizon + v_receivable - v_payable, 2));
end $$;

revoke all on function public.finance_cashflow(date, date) from public, anon;
grant execute on function public.finance_cashflow(date, date) to authenticated;

insert into public.ledger_roles (key, expected_type, is_suspense, family, sort_order)
values ('service_charge_payable', 'liability', false, 'sales', 59)
on conflict (key) do update set expected_type = excluded.expected_type, family = excluded.family,
  sort_order = excluded.sort_order;

create or replace function public.acct_seed_chart(p_tenant uuid)
returns void
language plpgsql security definer
set search_path = public
as $$
declare
  v_a record;
  v_id uuid;
begin
  insert into public.accounting_settings (tenant_id) values (p_tenant) on conflict (tenant_id) do nothing;
  -- Agrega solo lo que falta: una cuenta cuyo código ya existe no se toca
  -- (el contador puede haberla cambiado) y un rol ya asignado tampoco. Así
  -- una migración posterior suma sus cuentas nuevas a los planes de siempre.
  for v_a in
    select * from (values
      ('1', 'Activo', null, 'asset', 'current', false, null),
      ('1.1', 'Activo corriente', '1', 'asset', 'current', false, null),
      ('1.1.01', 'Caja', '1.1', 'asset', 'current', true, 'cash_on_hand'),
      ('1.1.02', 'Efectivo por depositar', '1.1', 'asset', 'current', true, 'cash_in_transit'),
      ('1.1.03', 'Bancos', '1.1', 'asset', 'current', true, 'bank'),
      ('1.1.04', 'Tarjetas por cobrar', '1.1', 'asset', 'current', true, 'card_receivables'),
      ('1.1.05', 'Anticipos a empleados', '1.1', 'asset', 'current', true, 'employee_advances'),
      ('1.1.06', 'Inventario de alimentos y bebidas', '1.1', 'asset', 'current', true, 'food_inventory'),
      ('1.1.07', 'IVA en compras (crédito tributario)', '1.1', 'asset', 'current', true, 'vat_credit'),
      ('1.1.90', 'Cobros por identificar', '1.1', 'asset', 'current', true, 'unidentified_receipts'),
      ('1.1.91', 'Movimientos de caja por clasificar', '1.1', 'asset', 'current', true, 'cash_unclassified'),
      ('1.2', 'Activo no corriente', '1', 'asset', 'non_current', false, null),
      ('1.2.01', 'Propiedad, planta y equipo', '1.2', 'asset', 'non_current', true, null),
      ('1.2.02', 'Activo por impuesto diferido', '1.2', 'asset', 'non_current', true, 'deferred_tax_asset'),
      ('2', 'Pasivo', null, 'liability', 'current', false, null),
      ('2.1', 'Pasivo corriente', '2', 'liability', 'current', false, null),
      ('2.1.01', 'Proveedores por pagar', '2.1', 'liability', 'current', true, 'suppliers_payable'),
      ('2.1.02', 'Compras por conciliar', '2.1', 'liability', 'current', true, 'purchases_clearing'),
      ('2.1.03', 'Gastos por pagar', '2.1', 'liability', 'current', true, 'expenses_payable'),
      ('2.1.04', 'Motorizados por pagar', '2.1', 'liability', 'current', true, 'drivers_payable'),
      ('2.1.05', 'IVA en ventas por pagar', '2.1', 'liability', 'current', true, 'vat_payable'),
      ('2.1.06', 'Retenciones del IR en relación de dependencia por pagar', '2.1', 'liability', 'current', true,
       'ir_withholding_payable'),
      ('2.1.07', 'IESS por pagar', '2.1', 'liability', 'current', true, 'iess_payable'),
      ('2.1.08', 'Sueldos por pagar', '2.1', 'liability', 'current', true, 'salaries_payable'),
      ('2.1.09', 'Décimo tercero por pagar', '2.1', 'liability', 'current', true, 'd13_payable'),
      ('2.1.10', 'Décimo cuarto por pagar', '2.1', 'liability', 'current', true, 'd14_payable'),
      ('2.1.11', 'Provisión de vacaciones', '2.1', 'liability', 'current', true, 'vacation_provision'),
      ('2.1.12', 'Descuentos de nómina por pagar', '2.1', 'liability', 'current', true, 'payroll_other_payable'),
      ('2.1.13', 'Propinas y 10 % por distribuir', '2.1', 'liability', 'current', true, 'tips_payable'),
      ('2.1.14', 'Valores por devolver a clientes', '2.1', 'liability', 'current', true, 'customer_refunds_payable'),
      ('2.1.15', 'Participación de trabajadores por pagar', '2.1', 'liability', 'current', true,
       'profit_sharing_payable'),
      ('2.1.16', 'Anticipos de clientes', '2.1', 'liability', 'current', true, 'customer_advances'),
      ('2.1.17', 'Servicio por distribuir al personal', '2.1', 'liability', 'current', true, 'service_charge_payable'),
      ('3', 'Patrimonio', null, 'equity', 'equity', false, null),
      ('3.1', 'Capital o patrimonio del propietario', '3', 'equity', 'equity', true, 'opening_balance_equity'),
      ('3.2', 'Resultados acumulados', '3', 'equity', 'equity', true, 'retained_earnings'),
      ('3.3', 'Resultado del ejercicio', '3', 'equity', 'equity', true, 'current_year_result'),
      ('4', 'Ingresos', null, 'income', 'operating_income', false, null),
      ('4.1', 'Ingresos de actividades ordinarias', '4', 'income', 'operating_income', false, null),
      ('4.1.01', 'Ventas con tarifa general de IVA', '4.1', 'income', 'operating_income', true, 'sales_revenue_taxed'),
      ('4.1.02', 'Ventas con tarifa 0 %', '4.1', 'income', 'operating_income', true, 'sales_revenue_zero'),
      ('4.1.03', 'Ventas no objeto o exentas de IVA', '4.1', 'income', 'operating_income', true, 'sales_revenue_exempt'),
      ('4.1.04', 'Ingresos por servicio de entrega', '4.1', 'income', 'operating_income', true, 'delivery_revenue'),
      ('4.1.09', '(−) Devoluciones en ventas', '4.1', 'income', 'operating_income', true, 'sales_returns'),
      ('4.2', 'Otros ingresos', '4', 'income', 'other_income', false, null),
      ('4.2.01', 'Sobrantes de caja', '4.2', 'income', 'other_income', true, 'cash_overage'),
      ('4.2.02', 'Ingreso por impuesto diferido', '4.2', 'income', 'other_income', true, 'deferred_tax_income'),
      ('4.2.03', 'Multas del reglamento interno', '4.2', 'income', 'other_income', true, 'other_income_fines'),
      ('5', 'Costos y gastos', null, 'expense', 'operating_expense', false, null),
      ('5.1', 'Costo de ventas', '5', 'expense', 'cost_of_sales', false, null),
      ('5.1.01', 'Costo de alimentos y bebidas', '5.1', 'expense', 'cost_of_sales', true, 'cost_of_sales_food'),
      ('5.2', 'Gastos de personal', '5', 'expense', 'operating_expense', false, null),
      ('5.2.01', 'Sueldos y salarios', '5.2', 'expense', 'operating_expense', true, 'payroll_salaries'),
      ('5.2.02', 'Aporte patronal al IESS', '5.2', 'expense', 'operating_expense', true, 'payroll_employer_iess'),
      ('5.2.03', 'IECE y SECAP', '5.2', 'expense', 'operating_expense', true, 'payroll_iece_secap'),
      ('5.2.04', 'Décimo tercero', '5.2', 'expense', 'operating_expense', true, 'payroll_d13'),
      ('5.2.05', 'Décimo cuarto', '5.2', 'expense', 'operating_expense', true, 'payroll_d14'),
      ('5.2.06', 'Fondos de reserva', '5.2', 'expense', 'operating_expense', true, 'payroll_reserve_fund'),
      ('5.2.07', 'Vacaciones', '5.2', 'expense', 'operating_expense', true, 'payroll_vacation'),
      ('5.2.08', 'Indemnizaciones y desahucio', '5.2', 'expense', 'operating_expense', true, 'severance_expense'),
      ('5.2.09', 'Participación de trabajadores en las utilidades', '5.2', 'expense', 'operating_expense', true,
       'profit_sharing_expense'),
      ('5.2.10', 'Compensación del salario digno', '5.2', 'expense', 'operating_expense', true,
       'dignified_wage_expense'),
      ('5.3', 'Otros gastos de operación', '5', 'expense', 'operating_expense', false, null),
      ('5.3.01', 'Gastos por clasificar', '5.3', 'expense', 'operating_expense', true, 'expense_unclassified'),
      ('5.3.02', 'Envíos a domicilio', '5.3', 'expense', 'operating_expense', true, 'delivery_expense'),
      ('5.3.03', 'Faltantes de caja', '5.3', 'expense', 'operating_expense', true, 'cash_shortage'),
      ('5.3.04', 'Diferencias de redondeo', '5.3', 'expense', 'operating_expense', true, 'rounding_differences'),
      ('5.3.05', 'Cortesías y pérdidas de servicio', '5.3', 'expense', 'operating_expense', true,
       'service_losses'),
      ('5.5', 'Otros gastos', '5', 'expense', 'other_expense', false, null),
      ('5.5.01', 'Pérdida o ganancia en venta de activos', '5.5', 'expense', 'other_expense', true, 'gain_loss_ppe')
    ) as x(code, name, parent_code, type, section, postable, role)
  loop
    select id into v_id from public.ledger_accounts where tenant_id = p_tenant and code = v_a.code;
    if v_id is null then
      continue when v_a.parent_code is not null
                    and not exists (select 1 from public.ledger_accounts
                                     where tenant_id = p_tenant and code = v_a.parent_code and not is_postable);
      insert into public.ledger_accounts (tenant_id, code, name, parent_id, type, section, is_postable, is_suspense, seeded)
      values (p_tenant, v_a.code, v_a.name,
              (select id from public.ledger_accounts where tenant_id = p_tenant and code = v_a.parent_code),
              v_a.type, v_a.section, v_a.postable,
              coalesce((select is_suspense from public.ledger_roles where key = v_a.role), false), true)
      returning id into v_id;
    end if;
    if v_a.role is not null then
      insert into public.ledger_role_accounts (tenant_id, role, account_id)
      select p_tenant, v_a.role, v_id
       where exists (select 1 from public.ledger_accounts a join public.ledger_roles r on r.key = v_a.role
                      where a.id = v_id and a.type = r.expected_type and a.is_postable and a.active)
      on conflict (tenant_id, role) do nothing;
    end if;
  end loop;
end $$;

revoke all on function public.acct_seed_chart(uuid) from public, anon, authenticated;

do $$
declare t record;
begin
  for t in select id from public.tenants loop
    perform public.acct_seed_chart(t.id);
  end loop;
end $$;
