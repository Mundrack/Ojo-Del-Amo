-- =====================================================================
-- D126 · Platos solo ciertos días, D127 · cambios sin costo y F-488 · el
-- stock por línea (5-nov-2026)
--
-- La dueña (5-nov): el Yaguarlocro se vende solo sábados y domingos; y en
-- las hamburguesas, si quitan el tocino, pueden poner un queso más sin
-- pagar, y al revés. Desde esta migración:
--
--   1. menu_items.available_weekdays smallint[] (D126): los días de la
--      semana en que se vende (0 = domingo, como extract(dow)); null = todos.
--   2. menu_item_components.swap_group text (D127): el grupo de cambio sin
--      costo de un ingrediente («tocino_queso»).
--   3. menu_weekdays_text(días): «los sábados y domingos», para el mensaje.
--   4. create_order v32:
--      a) el público no pide un plato fuera de sus días (item_not_on_day);
--         el día es el de la reserva o hoy, en hora de Quito; el dueño y el
--         personal pasan (el panel avisa);
--      b) dentro de un grupo, cada «quitar» deja en 0 un «agregar» o «extra»
--         del mismo grupo, el más caro primero;
--      c) F-488: el stock se suma primero por línea e insumo, como
--         order_line_stock_needs, y después por insumo. Antes se sumaba todo
--         el pedido junto: un ingrediente quitado que pesaba más que la
--         receta le restaba a otra línea, que no descontaba.
--   5. save_menu_item_components v3: acepta swap_group.
--
-- Idempotente (add column if not exists, constraints que se miran antes,
-- create or replace) y no destructiva: no cambia datos.
-- =====================================================================

-- ---------------------------------------------------------------------
-- §1) Los días en que se vende un plato (D126)
-- ---------------------------------------------------------------------
alter table public.menu_items add column if not exists available_weekdays smallint[];
do $$
begin
  if not exists (select 1 from pg_constraint
                  where conname = 'menu_items_available_weekdays_check'
                    and conrelid = 'public.menu_items'::regclass) then
    alter table public.menu_items add constraint menu_items_available_weekdays_check
      check (available_weekdays is null
             or (cardinality(available_weekdays) between 1 and 7
                 and available_weekdays <@ array[0, 1, 2, 3, 4, 5, 6]::smallint[]));
  end if;
end $$;
comment on column public.menu_items.available_weekdays is
  'D126 (5-nov): los días de la semana en que se vende el plato (0 = domingo, como extract(dow) y business_hours); null = todos. create_order no se lo deja pedir al público otro día (item_not_on_day; el día de la reserva o hoy, en hora de Quito); el personal pasa con un aviso.';

-- ---------------------------------------------------------------------
-- §2) El grupo de cambio sin costo de un ingrediente (D127)
-- ---------------------------------------------------------------------
alter table public.menu_item_components add column if not exists swap_group text;
do $$
begin
  if not exists (select 1 from pg_constraint
                  where conname = 'menu_item_components_swap_group_check'
                    and conrelid = 'public.menu_item_components'::regclass) then
    alter table public.menu_item_components add constraint menu_item_components_swap_group_check
      check (swap_group is null or swap_group ~ '^[a-z0-9_]{1,30}$');
  end if;
end $$;
comment on column public.menu_item_components.swap_group is
  'D127 (5-nov): el grupo de cambio sin costo. Dentro de un grupo, cada ingrediente quitado deja en 0 un agregado o extra del mismo grupo, el más caro primero (create_order v32; la gemela del navegador es modifiersPrice). null = sin grupo.';

-- ---------------------------------------------------------------------
-- §3) Los días para el mensaje: «los sábados y domingos»
-- ---------------------------------------------------------------------
create or replace function public.menu_weekdays_text(p_days smallint[])
returns text
language sql
immutable
set search_path = public
as $$
  -- De lunes a domingo, como se dicen; los siete son «todos los días».
  select case
    when p_days is null or cardinality(p_days) = 0 then ''
    when (select count(distinct d) from unnest(p_days) d where d between 0 and 6) = 7 then 'todos los días'
    else 'los ' || (
      select case when count(*) = 1 then max(x.name)
                  else string_agg(x.name, ', ' order by x.ord) filter (where x.ord < max_ord)
                       || ' y ' || max(x.name) filter (where x.ord = max_ord) end
        from (select n.name, n.ord, max(n.ord) over () as max_ord
                from (values (1, 'lunes', 1), (2, 'martes', 2), (3, 'miércoles', 3), (4, 'jueves', 4),
                             (5, 'viernes', 5), (6, 'sábados', 6), (0, 'domingos', 7)) n(dow, name, ord)
               where n.dow = any (p_days)) x
        group by x.max_ord)
  end;
$$;
revoke all on function public.menu_weekdays_text(smallint[]) from public, anon, authenticated;
comment on function public.menu_weekdays_text(smallint[]) is
  'D126 (5-nov): los días de available_weekdays como se dicen, de lunes a domingo: «los sábados y domingos», «los lunes, miércoles y viernes», «todos los días». Interna: la usa el mensaje item_not_on_day de create_order.';

-- ---------------------------------------------------------------------
-- §4) create_order v32 (D126, D127, F-488). La v31 es
--     20261104170000_pedidos_solo_en_horario.sql:461; los cambios son el
--     día del plato (después del especial para reservas), los cambios sin
--     costo (los modificadores de cada línea) y el stock por línea.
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
  -- D123 · el rechazo por el horario (null si se puede).
  v_hours          jsonb;
  -- D126 · el día en que se sirve el pedido (el de la reserva, o hoy en Quito).
  v_serve_day      date;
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
  -- D117 (parte 20): al agregar platos, la sucursal es la de la orden (su
  -- stock y su servicio), diga lo que diga p_order.
  if v_append_id is not null or coalesce(p_order->>'branch_id', '') <> '' then
    select id into v_branch from public.branches
     where id = case when v_append_id is not null then v_append.branch_id
                     else public.try_uuid(p_order->>'branch_id') end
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

  -- D126 (5-nov): un plato que se vende solo ciertos días de la semana
  -- (menu_items.available_weekdays, 0 = domingo como extract(dow); null, todos)
  -- no lo pide el público otro día. El día es el de la reserva (la cuenta de
  -- una reserva, el de su reserva; una reserva directa, la hora reservada) o
  -- hoy, en hora de Quito. El dueño y el personal pasan: el panel avisa.
  if not v_is_admin then
    v_serve_day := (coalesce(
        case when v_res_account is not null then
               (select r.reserved_at from public.reservation_accounts a
                  join public.reservations r on r.id = a.reservation_id
                 where a.id = v_res_account)
             when v_order_type = 'reserva' then v_reservation end,
        now()) at time zone 'America/Guayaquil')::date;
    select string_agg(format('%s solo se vende %s.', x.name, public.menu_weekdays_text(x.days)),
                      ' ' order by x.name)
      into v_bad
      from (select distinct m.name, m.available_weekdays as days
              from jsonb_array_elements(v_items) it
              join public.menu_items m on m.id = (it->>'menu_item_id')::uuid
             where m.available_weekdays is not null
               and not (extract(dow from v_serve_day)::smallint = any (m.available_weekdays))) x;
    if v_bad is not null then
      return jsonb_build_object('ok', false, 'error', 'item_not_on_day', 'message', v_bad);
    end if;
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
    -- D127 (5-nov): dentro de un grupo de cambio (swap_group), cada «quitar»
    -- deja en 0 un «agregar» o «extra» del mismo grupo, el más caro primero
    -- (sin tocino y con un queso extra, el queso sale gratis; con dos extras,
    -- se cobra uno). Sin grupo, o en otro grupo, se cobra como siempre. La
    -- gemela del navegador es modifiersPrice (lib/customization-pure.ts).
    cross join lateral (
      select coalesce(jsonb_agg(jsonb_build_object(
               'component_id', x.id, 'name', x.name, 'action', x.action,
               'price_delta', x.price_delta,
               'inventory_item_id', x.inventory_item_id,
               'quantity_delta', x.quantity_delta)
               order by x.sort_order, x.action), '[]'::jsonb) as list,
             coalesce(sum(x.price_delta), 0) as extra,
             left(string_agg(case x.action
                               when 'remove' then 'sin ' || x.name
                               when 'extra' then 'extra ' || x.name
                               else '+ ' || x.name end, ' · ' order by x.sort_order, x.action), 300) as label
        from (
          select s.id, s.name, s.action, s.sort_order, s.inventory_item_id, s.quantity_delta,
                 case when not s.priced then 0
                      when s.swap_group is not null and s.swap_rank <= s.swap_removed then 0
                      else s.extra_price end as price_delta
            from (
              select c.id, c.name, md.e->>'action' as action, c.sort_order, c.inventory_item_id,
                     c.extra_price, c.swap_group,
                     (md.e->>'action') in ('add', 'extra') as priced,
                     case when c.inventory_item_id is null then 0
                          when md.e->>'action' = 'remove' then -c.quantity_needed
                          else c.quantity_needed end as quantity_delta,
                     row_number() over (
                       partition by c.swap_group, (md.e->>'action') in ('add', 'extra')
                       order by c.extra_price desc, c.sort_order, md.n) as swap_rank,
                     count(*) filter (where md.e->>'action' = 'remove')
                       over (partition by c.swap_group) as swap_removed
                from jsonb_array_elements(r.modifiers) with ordinality as md(e, n)
                join public.menu_item_components c
                  on c.id = public.try_uuid(md.e->>'component_id') and c.menu_item_id = r.menu_item_id
            ) s
        ) x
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

  -- ================= 3b-bis) El horario de la sucursal (D123) ===========
  -- El público pide solo dentro del horario de Configuración → Negocio, en
  -- hora de Quito, en la sucursal que lo atiende (a domicilio, la que eligió
  -- delivery_origin). Una reserva se juzga por la hora reservada, no por la
  -- hora en que se hace. El dueño y el personal no se frenan (la venta del
  -- cierre, el pedido que tomaron por teléfono; el panel avisa), ni las
  -- cuentas de una reserva (create_reservation ya juzgó su hora) ni lo que se
  -- agrega a una orden. Sin horario cargado no se frena nada
  -- (branch_hours_state). Después de las demás validaciones y antes de la
  -- captura y del stock: un pedido fuera del horario no toma la captura ni
  -- toca el inventario.
  if not v_is_admin and v_res_account is null and v_append_id is null then
    v_hours := public.order_hours_check(v_branch,
      case when v_order_type = 'reserva' then v_reservation else now() end,
      v_order_type = 'reserva');
    if v_hours is not null then
      return v_hours;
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
    select t.line_no,
           (it->>'menu_item_id')::uuid as menu_item_id,
           coalesce(public.try_int(it->>'quantity'), 1) as quantity,
           case when jsonb_typeof(it->'modifiers') = 'array' then it->'modifiers' else '[]'::jsonb end as modifiers,
           coalesce(nullif(it->>'variant_key', ''), nullif(it->>'variant_label', '')) as variant_ref,
           (lower(coalesce(it->>'combo', 'false')) in ('true', 't', '1')) as combo
    from jsonb_array_elements(v_items) with ordinality as t(it, line_no)
  ),
  needs as (
    -- F-133: la receta de su variante (si no tiene, la del plato) y, en
    -- combo, lo que agrega el combo.
    select r.line_no, rc.inventory_item_id as iid, rc.quantity_needed * r.quantity as needed
      from raw r
      cross join lateral public.recipe_lines_for(
        r.menu_item_id, public.menu_variant_key(r.menu_item_id, r.variant_ref, null), r.combo) rc
    union all
    -- H28: lo que agrega o quita cada cambio de ingrediente, por componente.
    select r.line_no, c.inventory_item_id,
           case when md->>'action' = 'remove' then -c.quantity_needed else c.quantity_needed end * r.quantity
      from raw r
      cross join jsonb_array_elements(r.modifiers) md
      join public.menu_item_components c
        on c.id = public.try_uuid(md->>'component_id') and c.menu_item_id = r.menu_item_id
     where c.inventory_item_id is not null and c.quantity_needed > 0
  ),
  -- F-488 (D126, 5-nov): primero por línea e insumo, como
  -- order_line_stock_needs: un ingrediente quitado que pesa más que la
  -- receta deja su línea en 0 y no le resta a otra línea del pedido (antes
  -- se sumaba todo el pedido junto y la otra línea no descontaba).
  per_line as (
    select iid, round(sum(needed), 3) as needed
      from needs
     group by line_no, iid
    having sum(needed) > 0
  )
  select array_agg(iid order by iid), array_agg(needed order by iid)
    into v_ids, v_needs
  from (
    select iid, round(sum(needed), 3) as needed
      from per_line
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
      -- D117: el stock de la sucursal del pedido (la receta es la misma en todas).
      select public.inventory_branch_quantity(id, v_branch), name into v_qty, v_ing
        from public.inventory_items where id = v_ids[i];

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
      v_move := public.inventory_apply(v_ids[i], 'venta', -v_needs[i], null, v_order_id, null, null, now(), v_branch);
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
  'Única vía pública para crear pedidos. Valida y recalcula todo en el servidor, exige el consentimiento vigente, guarda alergias solo con autorización, valida cédula/RUC, teléfono y dirección, limita intentos por IP, teléfono y en total, es idempotente por client_ref, reserva stock con locks ordenados y devuelve {ok:false, error, message} ante cualquier rechazo. Desde H11a, un pedido creado por el admin queda sin customer_id y con created_by = admin. Desde H15a acepta una ubicación de entrega opcional (module_mapa). Desde H16 el admin puede vincular un cliente frecuente con consentimiento vigente (module_clientes). Desde DR22 suma al total la tarifa de envío por distancia (o la que fija el admin) y la guarda en delivery_fee con su origen. Desde G02 pone la sucursal y el canal del pedido. Desde G03 el personal con orders.create registra pedidos en su alcance, y cobrar pide payments.confirm. Desde G05, con module_caja, cobrar en efectivo pide el turno abierto. Desde H34 cada descuento de stock es un movimiento de inventario con su costo. Desde H28 acepta por línea modifiers = [{component_id, action}] (quitar, agregar, extra) con module_personalizacion: el precio y el stock se recalculan por componente y lo que mande el cliente se ignora. Desde 1.7 el público solo paga con lo que la web ofrece para su tipo de pedido (payment_not_allowed): efectivo en la mesa, tarjeta en el local para la mesa y para llevar (card_on_site), efectivo al retirar o contra entrega solo si el dueño lo enciende (cash_on_pickup, cash_on_delivery), la reserva solo por transferencia y toda transferencia con su comprobante (receipt_required); el dueño y el personal registran cualquier forma. Desde 3.3, a consumidor final no pasa del tope de la configuración vigente (sri_final_consumer_cap, 50 USD por defecto) cuando Facturación está encendida: el público siempre y el panel cuando el pedido llega cobrado reciben billing_required. Desde la revisión de P2 se mide el importe que sumaría la factura (sri_invoice_amount: el IVA por línea y el recargo de servicio, como prepare_invoice). Desde 3b, la tarjeta en línea (PayPhone): solo la web, en domicilio y para llevar, con card_online encendido (online_payment = true); el cobro lo confirma PayPhone. Desde 6.1 (pedido guiado): el público elige el local entre las sucursales abiertas con web_orders; la mesa no pasa del table_count de la sucursal; cada línea puede traer addons = [{menu_item_id, quantity}] de una categoría is_addon, que van como líneas hijas (parent_item_id, cantidad por la del plato, precio de la carta) y cuentan para el tope de 50; allergens = claves del enum allergen, con health_consent como allergy_notes; y un plato de una categoría reservation_only solo se vende en una reserva desde reservation_specials_min_people personas, salvo also_regular (item_not_available). Desde 6.1 B (reservas por cuentas): con el ajuste local ojo.reservation_account (solo lo ponen create_reservation y add_order_items) el pedido nace como la cuenta de una reserva: sin cobrar y en «nueva», sin contar intentos ni el tope de impagos por teléfono (se cuentan en la reserva), sin comprobante (va en los pagos de la reserva) y con el tope de consumidor final al cobrar; con ojo.reservation_preorder sus líneas quedan como pedidas al reservar. Con ojo.append_order agrega las líneas al pedido de una cuenta sin cobrar (los mismos precios, stock y reglas; sin la ventana de la reserva; si ya estaba servido vuelve a la cocina). Desde 6.1 (22-oct): a domicilio con ubicación, el público recibe del local abierto con web_orders más cercano a su punto (delivery_origin; el local que mande se ignora) y la tarifa y la distancia se miden desde ese local; el personal, desde el suyo. Desde 6.4 (B6.1): la transferencia del público puede llegar sin captura; el pedido nace con receipt_deadline_at (2 horas, 24 si es una reserva; Configuración → Datos) y lo devuelve, la captura llega con attach_order_receipt y sin ella la cocina no lo empieza (order_status_guard). Desde B9.3 (F-129) el personal registra un pedido pendiente o pagado (nunca reembolsado: eso sale de decide_refund) y el pagado pide su forma de pago; y (F-135) con el mapa encendido y tramos de tarifa, el público manda su ubicación a domicilio (invalid_location). Desde F-85 (B9.1): con captura (payment_receipt_url), de quien sea, la regla de attach_order_receipt (receipt_claim y receipt_in_use): el archivo existe en payment-receipts, es de la última hora y no está en otro pedido ni pago (receipt_not_found, in_use), con el candado por archivo; después de las demás validaciones y antes de reservar stock. Desde F-18 no hay excepción para la semilla. Desde F-247 (28-oct), con ojo.append_order también agrega a una orden sin cobrar que no es de una reserva (el ticket de una mesa o para llevar; solo lo pone append_order_items): solo el personal y si order_items_blocker no la frena, sin tomar de p_order el estado ni el cobro; si ya estaba servida vuelve a la cocina. Desde F-248, al agregar una línea con alergias a una orden sin permiso de salud, la orden guarda su fecha (health_consent_at), para que esas alergias se borren con él. Desde F-257 (29-oct, D74): cuando el panel registra un pedido cobrado con expected_total (el total que mostró «Cobrar», con el servicio que calculó quote_service_charge), no lo crea si la base suma otra cosa (invalid_state con el total; un expected_total que no es un número, invalid_input); sin él, la web y la API, como antes. Desde F-261 (D74), en modo agregar el servicio se recalcula sobre todas las líneas de la orden (un solo redondeo, como en una sola tanda). Desde D81 (29-oct, F-339) el público acepta solo la versión vigente de la política (app_settings.privacy_version): una anterior o una que no se publicó responde consent_outdated, y orders.consent_version guarda solo la vigente. Desde D82 (29-oct, F-349) la transferencia del público solo con la cuenta guardada (get_payment_options.transfer): sin ella, payment_not_allowed; el dueño, el personal y las cuentas de una reserva no pasan por esa regla (create_reservation la mira para el anticipo). Desde D117 (4-nov) la venta descuenta la receta del stock de la sucursal del pedido (inventory_stock; la receta es la misma en todas) y, al agregar platos, la sucursal es siempre la de la orden. Desde D123 (4-nov) el público pide solo dentro del horario de la sucursal que lo atiende (order_hours_check con business_hours, en hora de Quito): fuera de él, closed_now; una reserva directa, por la hora reservada (reservation_closed); sin horario cargado, sin freno. El dueño, el personal con orders.create, las cuentas de una reserva y lo que se agrega a una orden no pasan por esa regla. Va después de las demás validaciones y antes de la captura y del stock. Desde D126 (5-nov) el público no pide un plato fuera de sus días (menu_items.available_weekdays; el día de la reserva o hoy, en hora de Quito): item_not_on_day con el mensaje de los días; el dueño y el personal pasan. Desde D127, dentro de un grupo de cambio (menu_item_components.swap_group) cada quitar deja en 0 un agregar o extra del mismo grupo, el más caro primero. Desde F-488 el stock se suma primero por línea e insumo (como order_line_stock_needs): una línea con un ingrediente quitado que pesa más que su receta no le resta a otra.';

-- ---------------------------------------------------------------------
-- §5) save_menu_item_components v3 (D127). La v2 es
--     20261015120000_traducciones_que_no_se_borran.sql:96; el cambio es el
--     grupo de cambio sin costo (swap_group) de cada ingrediente.
-- ---------------------------------------------------------------------
create or replace function public.save_menu_item_components(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max     constant int := 30;
  c_qty_max constant numeric := 999999999;
  c_flags   constant text[] := array['default_included', 'removable', 'addable', 'is_active'];
  c_layer   constant text := '^[a-z0-9_]{1,40}$';
  -- D127: el grupo de cambio sin costo (minúsculas, números y guion bajo).
  c_swap    constant text := '^[a-z0-9_]{1,30}$';
  v_item  uuid := public.try_uuid(p->>'menu_item_id');
  v_rows  jsonb := coalesce(p->'components', '[]'::jsonb);
  v_clean jsonb := '[]'::jsonb;
  v_keep  uuid[] := '{}';
  v_prev  jsonb := '{}'::jsonb;
  v_id    uuid;
  r       jsonb;
  i       int := 0;
  v_name  text;
  v_layer text;
  v_swap  text;
  v_inv   uuid;
  v_price numeric;
  v_qty   numeric;
  v_max   int;
  v_tr    jsonb;
  v_alg   jsonb;
  v_old   public.menu_item_components%rowtype;
begin
  if not (public.is_admin() or public.has_tenant_permission('menu.manage')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No tienes permiso para editar la carta.');
  end if;
  if v_item is null or not exists (select 1 from public.menu_items where id = v_item) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese plato no existe.');
  end if;
  if jsonb_typeof(v_rows) <> 'array' or jsonb_array_length(v_rows) > c_max then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Como mucho 30 ingredientes por plato.');
  end if;

  -- Primera pasada: se valida cada fila y se arma su versión limpia. No se
  -- escribe nada hasta que todas pasan.
  for r in select e from jsonb_array_elements(v_rows) e loop
    i := i + 1;
    if jsonb_typeof(r) <> 'object' then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Cada ingrediente lleva un nombre (2 a 60 letras).');
    end if;
    v_name := left(btrim(coalesce(r->>'name', '')), 60);
    if char_length(v_name) < 2 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Cada ingrediente lleva un nombre (2 a 60 letras).');
    end if;
    v_price := coalesce(public.try_numeric(r->>'extra_price'), 0);
    v_qty := coalesce(public.try_numeric(r->>'quantity_needed'), 0);
    v_max := coalesce(public.try_int(r->>'max_extra'), 0);
    if v_price < 0 or v_price > 999 or v_qty < 0 or v_qty > c_qty_max or v_max not between 0 and 3 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Revisa el precio extra (0 a 999), la cantidad y los extras (0 a 3) de ' || v_name || '.');
    end if;
    -- Las casillas se validan antes del ::boolean (true/false, o su texto).
    if exists (select 1 from unnest(c_flags) f
                where r ? f and jsonb_typeof(r->f) <> 'null'
                  and not (jsonb_typeof(r->f) = 'boolean' or (r->>f) in ('true', 'false'))) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Revisa las casillas de ' || v_name || '.');
    end if;
    v_layer := nullif(btrim(coalesce(r->>'layer_key', '')), '');
    if v_layer is not null and v_layer !~ c_layer then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'La clave de capa de ' || v_name || ' lleva solo minúsculas, números y guion bajo (hasta 40).');
    end if;
    -- D127: dentro del mismo grupo, quitar uno deja agregar otro sin costo.
    v_swap := nullif(lower(btrim(coalesce(r->>'swap_group', ''))), '');
    if v_swap is not null and v_swap !~ c_swap then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El grupo de cambio de ' || v_name || ' lleva solo minúsculas, números y guion bajo (hasta 30).');
    end if;
    v_inv := public.try_uuid(r->>'inventory_item_id');
    if v_inv is not null and not exists (select 1 from public.inventory_items where id = v_inv) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El insumo de ' || v_name || ' ya no existe.');
    end if;
    -- Sin `translations` (o con null) se conservan; un objeto las reemplaza.
    v_tr := case when jsonb_typeof(r->'translations') is null or jsonb_typeof(r->'translations') = 'null'
                 then null else r->'translations' end;
    if v_tr is not null and (jsonb_typeof(v_tr) <> 'object' or not public.is_translations(v_tr)) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Las traducciones de ' || v_name || ' no tienen la forma esperada.');
    end if;
    v_alg := case when jsonb_typeof(r->'allergens') is null or jsonb_typeof(r->'allergens') = 'null'
                  then '[]'::jsonb else r->'allergens' end;
    if jsonb_typeof(v_alg) <> 'array' then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Los alérgenos de ' || v_name || ' van en una lista.');
    end if;
    if exists (select 1 from jsonb_array_elements(v_alg) a
                where jsonb_typeof(a) <> 'string'
                   or (a #>> '{}') not in (select enumlabel from pg_enum e join pg_type t on t.oid = e.enumtypid where t.typname = 'allergen')) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Un alérgeno de ' || v_name || ' no existe.');
    end if;
    v_clean := v_clean || jsonb_build_array(jsonb_build_object(
      'id', public.try_uuid(r->>'id'),
      'name', v_name,
      'layer_key', v_layer,
      'swap_group', v_swap,
      'default_included', coalesce((r->>'default_included')::boolean, true),
      'removable', coalesce((r->>'removable')::boolean, true),
      'addable', coalesce((r->>'addable')::boolean, false),
      'extra_price', v_price,
      'max_extra', v_max,
      'inventory_item_id', v_inv,
      'quantity_needed', v_qty,
      'sort_order', coalesce(public.try_int(r->>'sort_order'), i),
      'translations', v_tr,
      'is_active', coalesce((r->>'is_active')::boolean, true),
      'allergens', v_alg));
  end loop;

  -- Las traducciones que hoy tiene cada ingrediente del plato, por nombre
  -- (sin mayúsculas ni espacios de más); con nombres repetidos gana el más
  -- reciente. Se leen antes de tocar nada.
  select coalesce(jsonb_object_agg(s.k, s.tr), '{}'::jsonb) into v_prev
    from (select distinct on (lower(btrim(c.name))) lower(btrim(c.name)) as k, c.translations as tr
            from public.menu_item_components c
           where c.menu_item_id = v_item and c.translations <> '{}'::jsonb
           order by lower(btrim(c.name)), c.updated_at desc) s;

  -- Segunda pasada: las filas ya validadas se escriben (los casts son seguros).
  for r in select e from jsonb_array_elements(v_clean) e loop
    v_id := (r->>'id')::uuid;
    v_name := r->>'name';
    v_tr := nullif(r->'translations', 'null'::jsonb);
    v_old := null;
    if v_id is not null then
      select * into v_old from public.menu_item_components where id = v_id and menu_item_id = v_item;
    end if;
    if v_old.id is not null then
      update public.menu_item_components set name = v_name, layer_key = r->>'layer_key',
        swap_group = r->>'swap_group',
        default_included = (r->>'default_included')::boolean,
        removable = (r->>'removable')::boolean,
        addable = (r->>'addable')::boolean,
        extra_price = (r->>'extra_price')::numeric, max_extra = (r->>'max_extra')::int,
        inventory_item_id = (r->>'inventory_item_id')::uuid, quantity_needed = (r->>'quantity_needed')::numeric,
        sort_order = (r->>'sort_order')::int,
        translations = coalesce(v_tr,
          case when lower(btrim(v_old.name)) = lower(v_name) then v_old.translations end,
          v_prev -> lower(v_name), '{}'::jsonb),
        is_active = (r->>'is_active')::boolean, updated_at = now()
       where id = v_id;
    else
      insert into public.menu_item_components (menu_item_id, name, layer_key, default_included, removable, addable,
        extra_price, max_extra, inventory_item_id, quantity_needed, sort_order, translations, is_active, swap_group)
      values (v_item, v_name, r->>'layer_key',
        (r->>'default_included')::boolean, (r->>'removable')::boolean, (r->>'addable')::boolean,
        (r->>'extra_price')::numeric, (r->>'max_extra')::int, (r->>'inventory_item_id')::uuid,
        (r->>'quantity_needed')::numeric, (r->>'sort_order')::int,
        coalesce(v_tr, v_prev -> lower(v_name), '{}'::jsonb), (r->>'is_active')::boolean,
        r->>'swap_group')
      returning id into v_id;
    end if;
    v_keep := v_keep || v_id;
    delete from public.component_allergens where component_id = v_id;
    insert into public.component_allergens (component_id, allergen)
    select distinct v_id, a::public.allergen from jsonb_array_elements_text(r->'allergens') a;
  end loop;
  delete from public.menu_item_components where menu_item_id = v_item and not (id = any (v_keep));
  perform public.log_audit('menu.components_saved', 'menu_item', v_item::text, jsonb_build_object('count', i));
  return jsonb_build_object('ok', true, 'count', i, 'ids', to_jsonb(v_keep));
end $$;
revoke all on function public.save_menu_item_components(jsonb) from public, anon;
grant execute on function public.save_menu_item_components(jsonb) to authenticated;
