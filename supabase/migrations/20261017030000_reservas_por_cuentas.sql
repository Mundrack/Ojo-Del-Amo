-- =====================================================================
-- 6.1 · Las reservas por cuentas, parte B-1 (docs/42-pedido-guiado.md)
--
-- Cada cuenta de una reserva es un pedido propio: el cobro, la factura, la
-- caja, la contabilidad y la cocina de siempre. El anticipo vive aparte, en
-- «Pagos de la reserva», y lo verificado se reparte en los platos pedidos al
-- reservar (order_items.prepaid). La cuenta sigue «pendiente» hasta que se
-- cobra en el local por su total; lo que ya pagó el anticipo se descuenta en
-- la caja, en los libros y en la factura (dos formas de pago).
--
--   1. reservations, reservation_accounts, reservation_payments;
--      orders.reservation_account_id; order_items.preordered y prepaid.
--   2. create_order v19: la cuenta de una reserva y agregar a ella (ajustes
--      locales de la transacción que solo ponen las funciones de abajo).
--   3. create_reservation, add_order_items, register/verify_reservation_payment,
--      reservation_apply_advance, mark_reservation_seen, cancel_reservation y
--      el cierre de la reserva cuando todas sus cuentas pagaron.
--   4. La caja (cash_expected), los libros (fuente reservation_payment,
--      acct_order_target, conciliación) y la factura (varias formas de pago).
--   5. Cancelar, anular y devolver una cuenta con anticipo va por la reserva;
--      las tareas que cancelan solas no tocan lo que tiene dinero (R7).
-- Idempotente y no destructiva.
-- =====================================================================


-- 1) Las reservas y sus cuentas -------------------------------------------
-- Una reserva agrupa las cuentas de un grupo; cada cuenta con platos es un
-- pedido propio (orders.reservation_account_id), que reutiliza el cobro, la
-- factura, la caja, la contabilidad y la cocina de siempre. Nada se borra
-- (R6): sin policies de escritura; solo las RPC de abajo escriben.
create table if not exists public.reservations (
  id                 uuid primary key default gen_random_uuid(),
  tenant_id          uuid not null default public.current_tenant_id() references public.tenants(id),
  branch_id          uuid not null references public.branches(id),
  reserved_at        timestamptz not null,
  people_count       smallint not null,
  holder_name        text not null,
  holder_phone       text,
  customer_id        uuid references auth.users(id) on delete set null,
  advance_plan       text not null,
  status             text not null default 'abierta',
  channel            text not null,
  client_ref         uuid,
  notes              text,
  seen_at            timestamptz,
  seen_by            uuid references auth.users(id) on delete set null,
  created_by         uuid references auth.users(id) on delete set null,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  closed_at          timestamptz,
  cancelled_at       timestamptz,
  cancelled_by       uuid references auth.users(id) on delete set null,
  cancel_reason_code text,
  constraint reservations_people_range check (people_count between 1 and 50),
  constraint reservations_holder_name_len check (char_length(btrim(holder_name)) between 1 and 120),
  constraint reservations_holder_phone_len check (holder_phone is null or char_length(holder_phone) <= 30),
  constraint reservations_advance_plan check (advance_plan in ('total', 'mitad', 'ninguno')),
  constraint reservations_status check (status in ('abierta', 'cerrada', 'cancelada')),
  constraint reservations_channel check (channel in ('web', 'panel')),
  constraint reservations_notes_len check (notes is null or char_length(notes) <= 500)
);
-- Revisión de B (#13): la conservación borra sus datos personales (como en orders).
alter table public.reservations add column if not exists anonymized_at timestamptz;
create unique index if not exists reservations_client_ref_key
  on public.reservations (tenant_id, client_ref) where client_ref is not null;
create index if not exists reservations_branch_day_idx
  on public.reservations (branch_id, reserved_at);
create index if not exists reservations_unseen_idx
  on public.reservations (tenant_id) where seen_at is null and status = 'abierta';

create table if not exists public.reservation_accounts (
  id             uuid primary key default gen_random_uuid(),
  reservation_id uuid not null references public.reservations(id) on delete cascade,
  position       smallint not null,
  name           text not null,
  created_at     timestamptz not null default now(),
  constraint reservation_accounts_position check (position between 1 and 8),
  constraint reservation_accounts_name_len check (char_length(btrim(name)) between 1 and 40),
  constraint reservation_accounts_position_key unique (reservation_id, position)
);

-- El pedido de cada cuenta (uno por cuenta) y lo que el anticipo ya pagó de
-- cada línea pedida al reservar.
alter table public.orders
  add column if not exists reservation_account_id uuid
    references public.reservation_accounts(id) on delete restrict;
create unique index if not exists orders_one_per_account
  on public.orders (reservation_account_id) where reservation_account_id is not null;
alter table public.order_items
  add column if not exists preordered boolean not null default false,
  add column if not exists prepaid numeric(12,2) not null default 0;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'order_items_prepaid_range') then
    alter table public.order_items
      add constraint order_items_prepaid_range check (prepaid >= 0 and prepaid <= subtotal);
  end if;
end $$;

-- Los «Pagos de la reserva»: lo que se pagó, cómo y si ya se verificó.
create table if not exists public.reservation_payments (
  id              uuid primary key default gen_random_uuid(),
  reservation_id  uuid not null references public.reservations(id) on delete restrict,
  amount          numeric(12,2) not null,
  method          public.payment_method not null,
  receipt_url     text,
  status          text not null,
  cash_session_id uuid references public.cash_sessions(id) on delete restrict,
  note            text,
  created_by      uuid references auth.users(id) on delete set null,
  created_at      timestamptz not null default now(),
  verified_by     uuid references auth.users(id) on delete set null,
  verified_at     timestamptz,
  rejected_reason text,
  constraint reservation_payments_amount check (amount > 0 and amount <= 100000),
  constraint reservation_payments_status check (status in ('por_verificar', 'verificado', 'rechazado', 'devuelto')),
  constraint reservation_payments_method check (method in ('efectivo', 'transferencia', 'tarjeta')),
  constraint reservation_payments_receipt check (receipt_url is null or public.is_receipt_url(receipt_url)),
  constraint reservation_payments_note_len check (note is null or char_length(note) <= 300)
);
create index if not exists reservation_payments_reservation_idx
  on public.reservation_payments (reservation_id);

alter table public.reservations         enable row level security;
alter table public.reservation_accounts enable row level security;
alter table public.reservation_payments enable row level security;

-- Lectura: el dueño, quien tiene el historial de pedidos de esa sucursal y,
-- con solo «ver pedidos», lo vigente (abiertas, las que vienen y lo que
-- cambió hoy), la misma regla de orders (2.3, invariante 9 de docs/03).
-- El cliente no lee estas tablas: su seguimiento va por track_orders_v2
-- (revisión de B, #5: no ve notas internas ni quién verificó). Escritura:
-- ninguna por la API (solo las RPC).
drop policy if exists "reservations_select" on public.reservations;
create policy "reservations_select" on public.reservations
  for select to authenticated
  using (
    (select public.is_admin())
    or branch_id = any ((select public.permission_branches('orders.history'))::uuid[])
    or (branch_id = any ((select public.permission_branches('orders.view'))::uuid[])
        and (status = 'abierta'
             or reserved_at >= public.orders_day_start(now())
             or coalesce(closed_at, cancelled_at, created_at) >= public.orders_day_start(now())))
  );
drop policy if exists "reservation_accounts_select" on public.reservation_accounts;
create policy "reservation_accounts_select" on public.reservation_accounts
  for select to authenticated
  using (exists (select 1 from public.reservations r where r.id = reservation_id));
drop policy if exists "reservation_payments_select" on public.reservation_payments;
create policy "reservation_payments_select" on public.reservation_payments
  for select to authenticated
  using (exists (select 1 from public.reservations r where r.id = reservation_id));

-- Nadie las escribe directo por la API: solo las funciones de abajo.
revoke all on public.reservations, public.reservation_accounts, public.reservation_payments
  from anon;
revoke insert, update, delete, truncate
  on public.reservations, public.reservation_accounts, public.reservation_payments
  from authenticated;
grant select on public.reservations, public.reservation_accounts, public.reservation_payments
  to authenticated;


-- 2) create_order v19: la cuenta de una reserva y agregar a ella -------------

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
           case when jsonb_typeof(it->'modifiers') = 'array' then it->'modifiers' else '[]'::jsonb end as modifiers
    from jsonb_array_elements(v_items) it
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
    online_payment, reservation_account_id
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
    v_res_account
  );
  end if;

  insert into public.order_items (
    id, order_id, menu_item_id, name, variant_label, quantity, unit_price, subtotal, combo, notes, modifiers_label,
    parent_item_id, allergens, preordered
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
            (v_loc_info->>'distance_km')::numeric);
  end if;

  if v_append_id is not null then
    return jsonb_build_object('ok', true, 'order_id', v_order_id,
      'total', (select total from public.orders where id = v_order_id),
      'added', v_total, 'items', v_out_count, 'appended', true);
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

-- 3) Lo pagado de un pedido por el anticipo de su reserva ---------------------
-- La suma de lo que el anticipo ya pagó de sus líneas (6.1 B). La leen la
-- caja, los libros, la factura y el seguimiento: el pedido de una cuenta se
-- cobra por su total, y esta parte ya entró antes, en «Pagos de la reserva».
create or replace function public.order_advance_applied(p_order uuid)
returns numeric
language sql stable security definer
set search_path = public
as $$
  select coalesce(sum(i.prepaid), 0)::numeric(12,2)
    from public.order_items i
   where i.order_id = p_order and i.line_kind = 'normal';
$$;
revoke all on function public.order_advance_applied(uuid) from public, anon, authenticated;
comment on function public.order_advance_applied(uuid) is
  '6.1 B: lo que el anticipo de la reserva ya pagó de las líneas de este pedido (Σ order_items.prepaid). Interna.';

-- Una cuenta que se resuelve desde su reserva (revisión de B, #3): con algo
-- ya pagado por el anticipo, o con platos pedidos al reservar mientras la
-- reserva tiene un anticipo verificado o por verificar. Cancelarla, anularla
-- o quitarle un plato suelto dejaría el anticipo sin platos donde quedarse.
create or replace function public.order_reservation_locked(p_order uuid)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select exists (
    select 1
      from public.orders o
      join public.reservation_accounts a on a.id = o.reservation_account_id
     where o.id = p_order
       and (exists (select 1 from public.order_items i
                     where i.order_id = o.id and i.line_kind = 'normal' and i.prepaid > 0)
            or (exists (select 1 from public.order_items i
                         where i.order_id = o.id and i.line_kind = 'normal' and i.preordered)
                and exists (select 1 from public.reservation_payments rp
                             where rp.reservation_id = a.reservation_id
                               and rp.status in ('por_verificar', 'verificado')))));
$$;
revoke all on function public.order_reservation_locked(uuid) from public, anon, authenticated;
comment on function public.order_reservation_locked(uuid) is
  '6.1 B (revisión, #3): la cuenta de una reserva se resuelve desde la reserva si el anticipo ya pagó algo de ella, o si tiene platos pedidos al reservar y la reserva tiene un anticipo verificado o por verificar. La usan cancel_order, void_order, request_refund, request_revert y request_item_removal (reservation_advance). Interna.';

-- 4) Repartir el anticipo entre los platos pedidos al reservar -------------
-- Lo verificado (menos lo que ya se aplicó a cuentas cobradas, que no se
-- toca) se reparte en proporción entre las líneas pedidas al reservar de las
-- cuentas sin cobrar, hasta su subtotal; el centavo del redondeo va a la
-- línea más grande. Se llama al verificar un pago y al cambiar las cuentas.
create or replace function public.reservation_apply_advance(p_reservation uuid)
returns void
language plpgsql security definer
set search_path = public
as $$
declare
  v_verified numeric(12,2);
  v_frozen   numeric(12,2);
  v_open     numeric(12,2);
  v_target   numeric(12,2);
  v_f        numeric;
begin
  perform 1 from public.reservations where id = p_reservation for update;
  select coalesce(sum(amount), 0) into v_verified
    from public.reservation_payments
   where reservation_id = p_reservation and status = 'verificado';
  select coalesce(sum(i.prepaid), 0) into v_frozen
    from public.order_items i
    join public.orders o on o.id = i.order_id
    join public.reservation_accounts a on a.id = o.reservation_account_id
   where a.reservation_id = p_reservation and o.payment_status <> 'pendiente';
  update public.order_items i
     set prepaid = 0
    from public.orders o
    join public.reservation_accounts a on a.id = o.reservation_account_id
   where i.order_id = o.id and a.reservation_id = p_reservation
     and o.payment_status = 'pendiente' and i.prepaid <> 0;
  select coalesce(sum(i.subtotal), 0) into v_open
    from public.order_items i
    join public.orders o on o.id = i.order_id
    join public.reservation_accounts a on a.id = o.reservation_account_id
   where a.reservation_id = p_reservation and o.payment_status = 'pendiente'
     and o.status <> 'cancelada' and i.preordered and i.line_kind = 'normal';
  v_target := least(greatest(v_verified - v_frozen, 0), v_open);
  if v_target <= 0 or v_open <= 0 then
    return;
  end if;
  v_f := v_target / v_open;
  with lines as (
    select i.id, i.subtotal, round(i.subtotal * v_f, 2) as share,
           row_number() over (order by i.subtotal desc, i.id) as rn
      from public.order_items i
      join public.orders o on o.id = i.order_id
      join public.reservation_accounts a on a.id = o.reservation_account_id
     where a.reservation_id = p_reservation and o.payment_status = 'pendiente'
       and o.status <> 'cancelada' and i.preordered and i.line_kind = 'normal'),
  tot as (select coalesce(sum(share), 0) as s from lines)
  update public.order_items i
     set prepaid = greatest(0, least(l.subtotal,
                    l.share + case when l.rn = 1 then v_target - (select s from tot) else 0 end))
    from lines l
   where i.id = l.id;
end $$;
revoke all on function public.reservation_apply_advance(uuid) from public, anon, authenticated;
comment on function public.reservation_apply_advance(uuid) is
  '6.1 B: reparte lo verificado de la reserva (menos lo aplicado a cuentas cobradas) entre las líneas pedidas al reservar de sus cuentas sin cobrar, en proporción y hasta su subtotal; el centavo del redondeo va a la línea más grande. Interna.';

-- 5) Lo que la web y el panel leen de una reserva ---------------------------
create or replace function public.reservation_summary(p_reservation uuid)
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select jsonb_build_object(
    'ok', true, 'reservation_id', r.id, 'status', r.status,
    'orders', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'name', a.name, 'total', o.total)
                                         order by a.position)
                          from public.reservation_accounts a
                          join public.orders o on o.reservation_account_id = a.id
                         where a.reservation_id = r.id), '[]'::jsonb),
    'total', coalesce((select sum(o.total) from public.reservation_accounts a
                         join public.orders o on o.reservation_account_id = a.id
                        where a.reservation_id = r.id and o.status <> 'cancelada'), 0),
    'advance_due', coalesce((select sum(p.amount) from public.reservation_payments p
                              where p.reservation_id = r.id and p.status in ('por_verificar', 'verificado')), 0))
    from public.reservations r where r.id = p_reservation;
$$;
revoke all on function public.reservation_summary(uuid) from public, anon, authenticated;

-- 6) Crear la reserva con sus cuentas ---------------------------------------
-- La reserva, sus cuentas y el pedido de cada cuenta con platos, en una
-- transacción: si una cuenta falla (un plato agotado, un especial que no
-- corresponde) no queda nada. Cada pedido lo crea create_order con la cuenta
-- en un ajuste local de la transacción, así los precios, el stock diferido,
-- las alergias y los especiales siguen sus reglas (invariante 1).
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
    if v_receipt is null then
      return jsonb_build_object('ok', false, 'error', 'receipt_required',
        'message', 'Sube el comprobante de tu transferencia para confirmar la reserva.');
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
                                     created_by)
    values (v_res, v_branch, v_at, v_people, v_name, v_phone,
            case when v_is_admin then null else v_uid end, v_plan,
            case when v_is_admin then 'panel' else 'web' end, v_ref,
            nullif(left(btrim(coalesce(p_reservation->>'notes', '')), 500), ''),
            case when v_is_admin then now() end, case when v_is_admin then v_uid end,
            v_uid);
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
    if (not v_is_admin or (not v_paid_now and v_receipt is not null and v_method = 'transferencia'))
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
  return public.reservation_summary(v_res);
end $$;
revoke all on function public.create_reservation(jsonb, jsonb) from public;
grant execute on function public.create_reservation(jsonb, jsonb) to anon, authenticated;
comment on function public.create_reservation(jsonb, jsonb) is
  '6.1 B: crea una reserva con sus cuentas (1 a 8, con nombre) y el pedido de cada cuenta con platos, en una transacción, llamando a create_order con la cuenta en un ajuste local (ojo.reservation_account): los precios, el stock diferido, las alergias y los especiales siguen sus reglas. El público paga todo o la mitad por transferencia con su comprobante (queda por verificar); el personal registra lo pagado (todo, la mitad o nada) y cómo. Idempotente por client_ref. Devuelve {ok, reservation_id, orders, total, advance_due} o {ok:false, error, message}.';

-- 7) Agregar platos a una cuenta (en el local) ----------------------------
create or replace function public.add_order_items(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_account public.reservation_accounts%rowtype;
  v_res     public.reservations%rowtype;
  v_order   public.orders%rowtype;
  v_p       jsonb;
  v_r       jsonb;
  v_allergy text;
begin
  if not (public.is_admin() or public.has_permission('orders.create')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el personal agrega platos.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' or jsonb_typeof(p->'items') is distinct from 'array'
     or jsonb_array_length(p->'items') = 0 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige al menos un plato.');
  end if;
  select * into v_account from public.reservation_accounts where id = public.try_uuid(p->>'account_id');
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa cuenta no existe.');
  end if;
  select * into v_res from public.reservations where id = v_account.reservation_id for update;
  if v_res.status = 'cancelada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Esa reserva está cancelada.');
  end if;
  if not public.is_admin() and not public.has_permission('orders.create', v_res.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para registrar pedidos en esa sucursal.');
  end if;
  select * into v_order from public.orders where reservation_account_id = v_account.id;
  if found and (v_order.status = 'cancelada' or v_order.payment_status <> 'pendiente') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'A esta cuenta ya no se le pueden agregar platos: está cobrada o cancelada.');
  end if;
  -- Revisión de B (#4): una reserva que se cerró porque sus cuentas pagaron
  -- vuelve a abrirse si alguien de una cuenta sin cobrar pide algo más.
  if v_res.status = 'cerrada' then
    update public.reservations set status = 'abierta', closed_at = null, updated_at = now()
     where id = v_res.id;
  end if;
  if v_order.id is not null then
    v_p := jsonb_build_object('customer_name', v_order.customer_name, 'customer_phone', v_order.customer_phone,
      'order_type', 'reserva', 'payment_method', v_order.payment_method,
      'reservation_at', v_order.reservation_at, 'people_count', v_order.people_count,
      'branch_id', v_order.branch_id, 'billing_type', v_order.billing_type,
      'billing_id', v_order.billing_id, 'billing_name', v_order.billing_name,
      'billing_email', v_order.billing_email, 'billing_address', v_order.billing_address,
      'health_consent', p->'health_consent');
    perform set_config('ojo.append_order', v_order.id::text, true);
  else
    -- Revisión de B (#1): la cuenta nueva lleva las alergias del grupo, con el
    -- permiso de salud que se dio al reservar.
    select o.allergy_notes into v_allergy
      from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
     where a.reservation_id = v_res.id and o.allergy_notes is not null and o.health_consent_at is not null
     order by o.created_at limit 1;
    v_p := jsonb_build_object('customer_name', case
             when (select count(*) from public.reservation_accounts x where x.reservation_id = v_res.id) = 1
             then v_res.holder_name else v_account.name end,
      'customer_phone', v_res.holder_phone, 'order_type', 'reserva', 'payment_method', 'transferencia',
      'reservation_at', v_res.reserved_at, 'people_count', v_res.people_count, 'branch_id', v_res.branch_id,
      'billing_type', 'consumidor_final', 'allergy_notes', v_allergy,
      'health_consent', coalesce(p->>'health_consent', '') = 'true' or v_allergy is not null);
    perform set_config('ojo.reservation_account', v_account.id::text, true);
  end if;
  v_r := public.create_order(v_p, p->'items');
  perform set_config('ojo.append_order', '', true);
  perform set_config('ojo.reservation_account', '', true);
  if coalesce(v_r->>'ok', 'false') = 'true' then
    perform public.log_audit('reservation.items_added', 'reservation', v_res.id::text,
      jsonb_build_object('account', v_account.name, 'order_id', v_r->>'order_id', 'added', v_r->'added'));
  end if;
  return v_r;
end $$;
revoke all on function public.add_order_items(jsonb) from public, anon;
grant execute on function public.add_order_items(jsonb) to authenticated;
comment on function public.add_order_items(jsonb) is
  '6.1 B: el personal agrega platos a una cuenta de una reserva abierta, en el local: si la cuenta ya tiene pedido se suman a él (create_order con ojo.append_order: los mismos precios, stock y reglas; si ya estaba servido vuelve a la cocina); si no, nace su pedido. Nunca a una cuenta cobrada o cancelada.';

-- 8) Los pagos de la reserva ------------------------------------------------
create or replace function public.register_reservation_payment(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_uid     uuid := auth.uid();
  v_res     public.reservations%rowtype;
  v_amount  numeric;
  v_method  text := nullif(p->>'method', '');
  v_receipt text := nullif(p->>'receipt_url', '');
  v_session uuid;
  v_room    numeric(12,2);
  v_id      uuid;
begin
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos del pago.');
  end if;
  if not public.has_permission('payments.confirm') then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No tienes permiso para registrar cobros.');
  end if;
  select * into v_res from public.reservations
   where id = public.try_uuid(p->>'reservation_id') and tenant_id = public.current_tenant_id() for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa reserva no existe.');
  end if;
  if not public.is_admin() and not public.has_permission('payments.confirm', v_res.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para registrar cobros en esta sucursal.');
  end if;
  if v_res.status <> 'abierta' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Esa reserva ya no está abierta.');
  end if;
  v_amount := round(public.try_numeric(p->>'amount'), 2);
  if v_amount is null or v_amount <= 0 or v_method is null
     or v_method not in ('efectivo', 'tarjeta', 'transferencia')
     or (v_receipt is not null and not public.is_receipt_url(v_receipt))
     or char_length(coalesce(p->>'note', '')) > 300 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Indica el monto y cómo se pagó (efectivo, tarjeta o transferencia).');
  end if;
  -- Lo que falta del anticipo: lo pedido al reservar de las cuentas sin
  -- cobrar menos lo ya pagado o por verificar.
  select coalesce(sum(i.subtotal - i.prepaid), 0) into v_room
    from public.order_items i
    join public.orders o on o.id = i.order_id
    join public.reservation_accounts a on a.id = o.reservation_account_id
   where a.reservation_id = v_res.id and o.payment_status = 'pendiente' and o.status <> 'cancelada'
     and i.preordered and i.line_kind = 'normal';
  v_room := v_room - coalesce((select sum(amount) from public.reservation_payments
                                where reservation_id = v_res.id and status = 'por_verificar'), 0);
  if v_amount > v_room then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('A esta reserva le faltan %s de anticipo: lo que pidan en el local se cobra en su cuenta.',
                        greatest(v_room, 0)));
  end if;
  if v_method = 'efectivo' and public.is_module_enabled('module_caja') then
    select id into v_session from public.cash_sessions
     where opened_by = v_uid and status = 'open' and branch_id = v_res.branch_id
     order by opened_at desc limit 1;
    if v_session is null and not public.is_admin() then
      return jsonb_build_object('ok', false, 'error', 'cash_session_required',
        'message', 'Abre tu turno de caja en esta sucursal antes de cobrar en efectivo.');
    end if;
  end if;
  insert into public.reservation_payments (reservation_id, amount, method, receipt_url, status, cash_session_id,
                                           note, created_by, verified_by, verified_at)
  values (v_res.id, v_amount, v_method::public.payment_method, v_receipt, 'verificado', v_session,
          nullif(btrim(coalesce(p->>'note', '')), ''), v_uid, v_uid, now())
  returning id into v_id;
  perform public.reservation_apply_advance(v_res.id);
  perform public.log_audit('reservation.payment_registered', 'reservation', v_res.id::text,
    jsonb_build_object('payment_id', v_id, 'amount', v_amount, 'method', v_method));
  return jsonb_build_object('ok', true, 'payment_id', v_id);
end $$;
revoke all on function public.register_reservation_payment(jsonb) from public, anon;
grant execute on function public.register_reservation_payment(jsonb) to authenticated;
comment on function public.register_reservation_payment(jsonb) is
  '6.1 B: el personal con payments.confirm registra un pago de la reserva hecho en el local (efectivo con el turno abierto, tarjeta o transferencia), hasta lo que falta del anticipo; queda verificado y se reparte en los platos pedidos al reservar.';

create or replace function public.verify_reservation_payment(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_pay  public.reservation_payments%rowtype;
  v_res  public.reservations%rowtype;
  v_ok   boolean;
  v_why  text := nullif(btrim(coalesce(p->>'reason', '')), '');
begin
  if not public.has_permission('payments.confirm') then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No tienes permiso para verificar pagos.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' or jsonb_typeof(p->'approve') is distinct from 'boolean' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos.');
  end if;
  v_ok := (p->>'approve')::boolean;
  select * into v_res from public.reservations
   where id = (select x.reservation_id from public.reservation_payments x
                where x.id = public.try_uuid(p->>'payment_id'))
   for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pago no existe.');
  end if;
  select * into v_pay from public.reservation_payments where id = public.try_uuid(p->>'payment_id') for update;
  if v_res.tenant_id is distinct from public.current_tenant_id()
     or (not public.is_admin() and not public.has_permission('payments.confirm', v_res.branch_id)) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para verificar pagos en esta sucursal.');
  end if;
  if v_pay.status <> 'por_verificar' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese pago ya se revisó.');
  end if;
  if not v_ok and (v_why is null or char_length(v_why) not between 3 and 300) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Para rechazarlo escribe por qué (de 3 a 300 caracteres).');
  end if;
  update public.reservation_payments
     set status = case when v_ok then 'verificado' else 'rechazado' end,
         verified_by = auth.uid(), verified_at = now(),
         rejected_reason = case when v_ok then null else v_why end
   where id = v_pay.id;
  perform public.reservation_apply_advance(v_res.id);
  perform public.log_audit(case when v_ok then 'reservation.payment_verified' else 'reservation.payment_rejected' end,
    'reservation', v_res.id::text, jsonb_build_object('payment_id', v_pay.id, 'amount', v_pay.amount, 'reason', v_why));
  return jsonb_build_object('ok', true, 'payment_id', v_pay.id, 'status', case when v_ok then 'verificado' else 'rechazado' end);
end $$;
revoke all on function public.verify_reservation_payment(jsonb) from public, anon;
grant execute on function public.verify_reservation_payment(jsonb) to authenticated;
comment on function public.verify_reservation_payment(jsonb) is
  '6.1 B: el personal con payments.confirm verifica (se reparte en los platos) o rechaza, con el motivo, una transferencia de la reserva que mandó la web.';

-- 9) La pestaña que titila ---------------------------------------------------
create or replace function public.mark_reservation_seen(p_reservation uuid)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_res public.reservations%rowtype;
begin
  if not public.has_permission('orders.view') then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el personal ve las reservas.');
  end if;
  select * into v_res from public.reservations
   where id = p_reservation and tenant_id = public.current_tenant_id();
  if not found or not (public.is_admin() or public.has_permission('orders.view', v_res.branch_id)) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa reserva no existe.');
  end if;
  if v_res.seen_at is null then
    update public.reservations set seen_at = now(), seen_by = auth.uid(), updated_at = now() where id = v_res.id;
  end if;
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.mark_reservation_seen(uuid) from public, anon;
grant execute on function public.mark_reservation_seen(uuid) to authenticated;
comment on function public.mark_reservation_seen(uuid) is
  '6.1 B: la primera persona del personal que abre una reserva la marca vista (la pestaña Reservas deja de titilar por ella).';

-- 10) Cancelar una reserva --------------------------------------------------
-- Como cancelar un pedido (3.5, R35): un motivo de la lista y la contraseña
-- de quien autoriza. Con dinero verificado no se cancela aquí: primero se
-- devuelve en dos pasos (R3, parte B-2). Una cuenta que la cocina ya empezó
-- se anula desde su tarjeta.
create or replace function public.cancel_reservation(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_note_max constant int := 300;
  v_res  public.reservations%rowtype;
  v_code text := nullif(p->>'reason_code', '');
  v_note text := nullif(btrim(coalesce(p->>'note', '')), '');
  v_o    public.orders%rowtype;
  v_n    int := 0;
begin
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos.');
  end if;
  if not public.has_permission('orders.update_status') then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No tienes permiso para cancelar reservas.');
  end if;
  select * into v_res from public.reservations
   where id = public.try_uuid(p->>'reservation_id') and tenant_id = public.current_tenant_id() for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa reserva no existe.');
  end if;
  if not public.is_admin() and not public.has_permission('orders.update_status', v_res.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Cancelar lo autoriza quien cambia el estado de los pedidos en esta sucursal, o el dueño.');
  end if;
  if v_res.status <> 'abierta' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Esa reserva ya no está abierta.');
  end if;
  if not public.order_reason_ok('cancel', v_code, v_note) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige el motivo de la lista; con «Otro motivo», escribe una nota de 3 a 300 caracteres.');
  end if;
  if exists (select 1 from public.reservation_payments where reservation_id = v_res.id and status = 'verificado') then
    return jsonb_build_object('ok', false, 'error', 'refund_request_required',
      'message', 'Esta reserva tiene un anticipo verificado: primero se devuelve (la caja lo pide y lo autoriza un gerente).');
  end if;
  if exists (select 1 from public.reservation_payments where reservation_id = v_res.id and status = 'por_verificar') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Esta reserva tiene una transferencia por verificar: verifícala o recházala en «Pagos de la reserva» antes de cancelarla.');
  end if;
  if exists (select 1 from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
              where a.reservation_id = v_res.id and o.status <> 'cancelada'
                and (o.payment_status <> 'pendiente' or public.order_kitchen_started(o))) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Una cuenta ya se cobró o la cocina ya la empezó: resuélvela desde su tarjeta.');
  end if;
  if not public.recent_password_auth() then
    return public.password_reauth_required();
  end if;
  perform set_config('ojo.order_reason', v_code, true);
  perform set_config('ojo.order_reason_note', coalesce(left(v_note, c_note_max), ''), true);
  for v_o in select o.* from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
              where a.reservation_id = v_res.id and o.status <> 'cancelada' for update of o loop
    update public.orders
       set status = 'cancelada', cancel_kind = 'cancel', cancel_reason_code = v_code, cancelled_by = auth.uid()
     where id = v_o.id;
    v_n := v_n + 1;
  end loop;
  perform set_config('ojo.order_reason', '', true);
  perform set_config('ojo.order_reason_note', '', true);
  update public.reservations
     set status = 'cancelada', cancelled_at = now(), cancelled_by = auth.uid(), cancel_reason_code = v_code,
         updated_at = now()
   where id = v_res.id;
  perform public.log_audit('reservation.cancelled', 'reservation', v_res.id::text,
    jsonb_build_object('reason_code', v_code, 'reason', v_note, 'orders', v_n));
  return jsonb_build_object('ok', true, 'reservation_id', v_res.id, 'orders', v_n);
end $$;
revoke all on function public.cancel_reservation(jsonb) from public, anon;
grant execute on function public.cancel_reservation(jsonb) to authenticated;
comment on function public.cancel_reservation(jsonb) is
  '6.1 B: cancela una reserva abierta con un motivo de la lista y la contraseña de quien autoriza (R35): sus cuentas sin cobrar y sin empezar se cancelan (el stock no se había apartado, 4.4). Con una transferencia por verificar responde invalid_state (primero se verifica o se rechaza) y con un anticipo verificado, refund_request_required: la devolución en dos pasos va primero (R3).';

-- 11) Cerrar la reserva cuando todas sus cuentas pagaron --------------------
create or replace function public.reservations_close_when_paid()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare
  v_res uuid;
begin
  select a.reservation_id into v_res from public.reservation_accounts a where a.id = new.reservation_account_id;
  if v_res is not null
     and not exists (select 1 from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
                      where a.reservation_id = v_res and o.status <> 'cancelada' and o.payment_status = 'pendiente')
     and exists (select 1 from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
                  where a.reservation_id = v_res and o.payment_status = 'pagada') then
    update public.reservations set status = 'cerrada', closed_at = now(), updated_at = now()
     where id = v_res and status = 'abierta';
  end if;
  return null;
end $$;
revoke all on function public.reservations_close_when_paid() from public, anon, authenticated;
drop trigger if exists trg_orders_close_reservation on public.orders;
create trigger trg_orders_close_reservation
  after update of payment_status, status on public.orders
  for each row
  when (new.reservation_account_id is not null
        and ((new.payment_status = 'pagada' and old.payment_status is distinct from 'pagada')
             or (new.status = 'cancelada' and old.status is distinct from 'cancelada')))
  execute function public.reservations_close_when_paid();

-- 12) La caja (G05): el turno espera lo que entró en él ---------------------
-- Un pedido de una cuenta trae solo lo que faltaba del anticipo; el anticipo
-- en efectivo entró en el turno de quien lo registró.
create or replace function public.cash_expected(p_session uuid)
returns numeric
language sql stable security definer
set search_path = public
as $$
  select s.opening_float
       + coalesce((select sum(o.total - public.order_advance_applied(o.id)) from public.orders o
                    where o.cash_session_id = s.id and o.payment_status = 'pagada'), 0)
       + coalesce((select sum(p.amount) from public.reservation_payments p
                    where p.cash_session_id = s.id and p.status = 'verificado' and p.method = 'efectivo'), 0)
       + coalesce((select sum(case when m.kind = 'in' then m.amount else -m.amount end)
                     from public.cash_movements m
                    where m.session_id = s.id and m.rejected_at is null
                      and (not m.needs_approval or m.approved_at is not null)), 0)
    from public.cash_sessions s
   where s.id = p_session;
$$;
revoke all on function public.cash_expected(uuid) from public, anon, authenticated;

-- 13) Los libros: el anticipo es un pasivo hasta que se consume --------------
do $$ begin
  alter table public.journal_source_postings drop constraint if exists journal_source_postings_source_type_check;
  alter table public.journal_source_postings add constraint journal_source_postings_source_type_check
    check (source_type = any (array['order', 'cash_movement', 'cash_close', 'purchase', 'expense', 'driver_cost',
                                    'payroll_run', 'depreciation_period', 'asset_event', 'inventory_day',
                                    'termination', 'profit_sharing', 'reservation_payment']));
end $$;

-- Un pago verificado de la reserva: entra a caja, banco o tarjetas y queda
-- en «Anticipos de clientes» (2.1.16) hasta que la cuenta se cobra.
create or replace function public.acct_reservation_payment_target(p_payment uuid)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_p      public.reservation_payments%rowtype;
  v_r      public.reservations%rowtype;
  v_entity uuid;
  v_bname  text;
  v_money  text;
  v_reg    uuid;
  v_lines  jsonb := '[]'::jsonb;
begin
  select * into v_p from public.reservation_payments where id = p_payment;
  if not found then
    return null;
  end if;
  select * into v_r from public.reservations where id = v_p.reservation_id;
  select b.legal_entity_id, b.name into v_entity, v_bname from public.branches b where b.id = v_r.branch_id;
  if v_p.status = 'verificado' then
    v_money := case v_p.method when 'efectivo' then 'cash_on_hand' when 'transferencia' then 'bank'
                               when 'tarjeta' then 'card_receivables' else 'unidentified_receipts' end;
    v_reg := case when v_money = 'cash_on_hand'
                  then (select s.cash_register_id from public.cash_sessions s where s.id = v_p.cash_session_id) end;
    v_lines := jsonb_build_array(
      jsonb_build_object('key', v_money, 'branch_id', v_r.branch_id, 'register_id', v_reg, 'amt', v_p.amount),
      jsonb_build_object('key', 'customer_advances', 'branch_id', v_r.branch_id, 'amt', -v_p.amount));
  end if;
  return jsonb_build_object('entity', v_entity, 'branch', v_r.branch_id, 'family', 'sales',
    'group', 'sales:' || v_r.branch_id,
    'memo', 'Ventas cobradas y cambios del {date} · ' || coalesce(v_bname, ''),
    'date', (coalesce(v_p.verified_at, v_p.created_at) at time zone 'America/Guayaquil')::date,
    'change_date', (coalesce(v_p.verified_at, v_p.created_at) at time zone 'America/Guayaquil')::date,
    'lines', v_lines,
    'state', jsonb_build_object('code', 'R-' || upper(left(v_p.id::text, 8)), 'amount', v_p.amount,
                                'method', v_p.method, 'status', v_p.status));
end $$;
revoke all on function public.acct_reservation_payment_target(uuid) from public, anon, authenticated;
comment on function public.acct_reservation_payment_target(uuid) is
  '6.1 B: el asiento de un pago de la reserva: verificado, entra a caja, banco o tarjetas contra «Anticipos de clientes» (2.1.16); sin verificar o rechazado, nada. Interna.';

create or replace function public.acct_source_target(p_type text, p_id text)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_t     jsonb;
  v_state jsonb;
  v_start date := (select start_date from public.accounting_settings where tenant_id = public.current_tenant_id());
  v_any   boolean := exists (select 1 from public.journal_source_postings sp
                              where sp.tenant_id = public.current_tenant_id() and sp.source_type = p_type
                                and sp.source_id = p_id);
begin
  v_t := case p_type
    when 'order' then public.acct_order_target(public.try_uuid(p_id))
    when 'driver_cost' then public.acct_driver_cost_target(public.try_uuid(p_id))
    when 'cash_movement' then public.acct_cash_movement_target(public.try_uuid(p_id))
    when 'cash_close' then public.acct_cash_close_target(public.try_uuid(p_id))
    when 'purchase' then public.acct_purchase_target(public.try_uuid(p_id))
    when 'expense' then public.acct_expense_target(p_id)
    when 'payroll_run' then public.acct_payroll_target(p_id)
    when 'termination' then public.acct_termination_target(public.try_uuid(p_id))
    when 'profit_sharing' then public.acct_profit_sharing_target(public.try_uuid(p_id))
    -- G15b: la depreciación de un mes cerrado, una baja o el impuesto diferido.
    when 'depreciation_period' then public.acct_depreciation_target(public.try_uuid(p_id))
    when 'asset_event' then public.acct_asset_event_target(p_id)
    -- H34: el costo de ventas de un día (método perpetuo).
    when 'inventory_day' then public.acct_inventory_day_target(p_id)
    -- 6.1 B: un pago de la reserva (el anticipo).
    when 'reservation_payment' then public.acct_reservation_payment_target(public.try_uuid(p_id))
  end;
  if v_t is null then
    if not v_any then
      return null;
    end if;
    select sp.state into v_state from public.journal_source_postings sp
     where sp.tenant_id = public.current_tenant_id() and sp.source_type = p_type and sp.source_id = p_id
     order by sp.created_at desc limit 1;
    return jsonb_build_object('entity', null, 'branch', v_state->>'branch', 'family', v_state->>'family',
      'group', v_state->>'group', 'memo', v_state->>'memo',
      'change_date', case when p_type in ('order', 'driver_cost')
                          then (select (max(e.at) at time zone 'America/Guayaquil')::date from public.order_events e
                                 where e.order_id = public.try_uuid(p_id)) end,
      'lines', '[]'::jsonb, 'state', jsonb_build_object('deleted', true));
  end if;
  if v_start is null or (public.try_date(v_t->>'date') < v_start and not v_any) then
    return null;
  end if;
  return v_t;
end $$;
revoke all on function public.acct_source_target(text, text) from public, anon, authenticated;

create or replace function public.acct_generate_core(p_from date, p_to date, p_after text default null,
                                                     p_limit int default null)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max_errors constant int := 50;
  v_s         public.accounting_settings%rowtype;
  v_after_t   text := split_part(p_after, ':', 1);
  v_after_id  text := substr(p_after, strpos(p_after, ':') + 1);
  v_last      text;
  v_more      boolean := false;
  v_done      int := 0;
  v_today     date := (now() at time zone 'America/Guayaquil')::date;
  v_tenant    uuid := public.current_tenant_id();
  v_from      date;
  v_to        date;
  v_tf        timestamptz;
  v_tt        timestamptz;
  v_missing   text;
  v_src       record;
  v_r         text;
  v_j         jsonb;
  v_touched   uuid[] := '{}';
  v_synced    int := 0;
  v_unchanged int := 0;
  v_skipped   int := 0;
  v_nerr      int := 0;
  v_errors    jsonb := '[]'::jsonb;
begin
  select * into v_s from public.accounting_settings where tenant_id = v_tenant;
  if v_s.start_date is null then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', 'Primero el dueño pone la fecha de inicio de los libros (Contabilidad → Periodos).');
  end if;
  select string_agg(r.key, ', ' order by r.sort_order) into v_missing from public.ledger_roles r
   where not exists (select 1 from public.ledger_role_accounts m where m.tenant_id = v_tenant and m.role = r.key);
  if v_missing is not null then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', format('Asigna una cuenta a cada rol del sistema (Contabilidad → Plan de cuentas): falta %s.', v_missing));
  end if;
  -- Una corrida a la vez (la del cron, la del botón y la del cierre).
  perform pg_advisory_xact_lock(hashtext('ojo.acct_generate:' || v_tenant::text));
  v_from := greatest(p_from, v_s.start_date);
  v_to := least(p_to, v_today);
  if v_to >= v_from then
    v_tf := v_from::timestamp at time zone 'America/Guayaquil';
    v_tt := (v_to + 1)::timestamp at time zone 'America/Guayaquil';
    for v_src in
      with months as (
        select g::date as m from generate_series(date_trunc('month', v_from::timestamp),
                                                 date_trunc('month', v_to::timestamp), interval '1 month') g
         where (g + interval '1 month')::date - 1 <= v_to)
      select x.t, x.id from (
        select 'order'::text as t, o.id::text as id from public.orders o
         where o.payment_status <> 'pendiente'
           and coalesce(o.paid_at, o.created_at) >= v_tf and coalesce(o.paid_at, o.created_at) < v_tt
        union select 'order', e.order_id::text from public.order_events e
         where e.at >= v_tf and e.at < v_tt
           and (exists (select 1 from public.orders o where o.id = e.order_id)
                or exists (select 1 from public.journal_source_postings sp
                            where sp.tenant_id = v_tenant and sp.source_type = 'order'
                              and sp.source_id = e.order_id::text))
        union select 'driver_cost', d.order_id::text from public.order_delivery d
         where d.tenant_id = v_tenant and d.dispatched_at >= v_tf and d.dispatched_at < v_tt
        union select 'driver_cost', e.order_id::text from public.order_events e
         where e.at >= v_tf and e.at < v_tt and e.event in ('estado', 'eliminado')
           and (exists (select 1 from public.order_delivery d
                         where d.order_id = e.order_id and d.dispatched_at is not null)
                or exists (select 1 from public.journal_source_postings sp
                            where sp.tenant_id = v_tenant and sp.source_type = 'driver_cost'
                              and sp.source_id = e.order_id::text))) x
       -- Un pedido aprobado después de su último cambio (eventos y facturas) no cambió
       -- (estrictamente después: en una misma transacción now() no avanza).
       where x.t <> 'order'
          or not exists (select 1 from public.journal_source_postings sp
                           join public.journal_entries je on je.id = sp.entry_id and je.status = 'posted'
                          where sp.tenant_id = v_tenant and sp.source_type = 'order' and sp.source_id = x.id
                            and sp.created_at > greatest(
                                  coalesce((select max(ev.at) from public.order_events ev
                                             where ev.order_id = public.try_uuid(x.id)), sp.created_at),
                                  coalesce((select max(greatest(i.created_at, i.authorized_at))
                                              from public.electronic_invoices i
                                             where i.order_id = public.try_uuid(x.id)), sp.created_at)))
      -- 6.1 B: los pagos de las reservas verificados o revisados en el rango.
      union select 'reservation_payment', p.id::text from public.reservation_payments p
        join public.reservations r on r.id = p.reservation_id
       where r.tenant_id = v_tenant
         and ((p.verified_at >= v_tf and p.verified_at < v_tt) or (p.created_at >= v_tf and p.created_at < v_tt))
      union select 'cash_movement', m.id::text from public.cash_movements m
       where m.tenant_id = v_tenant
         and ((m.created_at >= v_tf and m.created_at < v_tt) or (m.approved_at >= v_tf and m.approved_at < v_tt)
              or (m.rejected_at >= v_tf and m.rejected_at < v_tt))
      union select 'cash_close', s.id::text from public.cash_sessions s
       where s.tenant_id = v_tenant and s.status = 'closed' and s.closed_at >= v_tf and s.closed_at < v_tt
      union select 'purchase', p.id::text from public.purchases p
       where (p.purchased_at >= v_tf and p.purchased_at < v_tt) or (p.created_at >= v_tf and p.created_at < v_tt)
      union select 'expense', e.id::text || ':' || to_char(mo.m, 'YYYY-MM') from public.expenses e cross join months mo
       where e.scope = 'restaurante' and e.start_date <= (mo.m + interval '1 month')::date - 1
         and (e.end_date is null or e.end_date >= mo.m)
      union select 'expense', sp.source_id from public.journal_source_postings sp cross join months mo
       where sp.tenant_id = v_tenant and sp.source_type = 'expense' and split_part(sp.source_id, ':', 2) = to_char(mo.m, 'YYYY-MM')
      union select 'payroll_run', r.id::text || ':' || coalesce(sl.snapshot->>'legal_entity_id', b.legal_entity_id::text)
        from public.payroll_runs r join public.payroll_slips sl on sl.run_id = r.id
        join public.branches b on b.id = sl.branch_id
       where r.tenant_id = v_tenant and r.status = 'closed'
         and ((r.period + interval '1 month')::date - 1 between v_from and v_to
              or (r.closed_at >= v_tf and r.closed_at < v_tt))
      union select 'termination', t.id::text from public.employee_terminations t
       where t.tenant_id = v_tenant and t.status in ('approved', 'paid', 'cancelled')
         and (t.terminated_on between v_from and v_to or (t.approved_at >= v_tf and t.approved_at < v_tt)
              or (t.paid_at >= v_tf and t.paid_at < v_tt) or (t.cancelled_at >= v_tf and t.cancelled_at < v_tt))
      union select 'profit_sharing', r.id::text from public.profit_sharing_runs r
       where r.tenant_id = v_tenant and r.status in ('approved', 'paid')
         and (make_date(r.fiscal_year, 12, 31) between v_from and v_to
              or (r.approved_at >= v_tf and r.approved_at < v_tt))
      -- G15b: los meses de depreciación cerrados (por su último día o por
      -- cuándo se cerraron), las bajas y los cierres del ejercicio.
      union select 'depreciation_period', dp.id::text from public.depreciation_periods dp
       where dp.tenant_id = v_tenant
         and (((dp.period + interval '1 month' - interval '1 day')::date between v_from and v_to)
              or (dp.closed_at >= v_tf and dp.closed_at < v_tt))
      union select 'asset_event', 'disposal:' || d.asset_id from public.asset_disposals d
       where d.tenant_id = v_tenant
         and (d.disposed_on between v_from and v_to or (d.created_at >= v_tf and d.created_at < v_tt))
      union select 'asset_event', 'deferred:' || y.id from public.asset_year_closes y
       where y.tenant_id = v_tenant
         and (make_date(y.fiscal_year, 12, 31) between v_from and v_to
              or (y.closed_at >= v_tf and y.closed_at < v_tt))
      -- H34: los días con salidas o devoluciones de inventario (costo de ventas).
      union select 'inventory_day', to_char(m.at at time zone 'America/Guayaquil', 'YYYY-MM-DD')
        from public.inventory_movements m
       where m.tenant_id = v_tenant and m.kind in ('venta', 'merma', 'ajuste', 'devolucion', 'cortesia')
         and m.at >= v_tf and m.at < v_tt
      -- Lo pendiente se recalcula siempre (una cuenta reasignada, un cambio).
      union select sp.source_type, sp.source_id from public.journal_source_postings sp
        join public.journal_entries e on e.id = sp.entry_id
       where e.tenant_id = v_tenant and e.status = 'draft'
      -- Lo que contabilidad clasificó en el rango (de un gasto, cada mes que tenga).
      union select x.source_type, x.source_id::text from public.journal_source_accounts x
       where x.tenant_id = v_tenant and x.source_type <> 'expense' and x.set_at >= v_tf and x.set_at < v_tt
      union select 'expense', sp.source_id from public.journal_source_postings sp
        join public.journal_source_accounts x on x.tenant_id = sp.tenant_id and x.source_type = 'expense'
                                             and split_part(sp.source_id, ':', 1) = x.source_id::text
       where sp.tenant_id = v_tenant and sp.source_type = 'expense' and x.set_at >= v_tf and x.set_at < v_tt
      -- Lo borrado (o la compra anulada, R6b-2) que quedó en los libros se
      -- revierte con lo guardado.
      union select sp.source_type, sp.source_id from public.journal_source_postings sp
       where sp.tenant_id = v_tenant
         and ((sp.source_type = 'order' and not exists (select 1 from public.orders o where o.id = public.try_uuid(sp.source_id)))
              or (sp.source_type = 'driver_cost'
                  and not exists (select 1 from public.order_delivery d where d.order_id = public.try_uuid(sp.source_id)))
              or (sp.source_type = 'purchase'
                  and not exists (select 1 from public.purchases p where p.id = public.try_uuid(sp.source_id)
                                                                      and p.voided_at is null))
              or (sp.source_type = 'cash_movement'
                  and not exists (select 1 from public.cash_movements m where m.id = public.try_uuid(sp.source_id))))
      order by 1, 2
    loop
      continue when p_after is not null and (v_src.t, v_src.id) <= (v_after_t, v_after_id);
      if p_limit is not null and v_done >= p_limit then
        v_more := true;
        exit;
      end if;
      v_done := v_done + 1;
      v_last := v_src.t || ':' || v_src.id;
      begin
        v_j := public.acct_sync_one(v_src.t, v_src.id, true);
        v_r := v_j->>'result';
        v_touched := v_touched || array(select (x #>> '{}')::uuid
                                          from jsonb_array_elements(coalesce(v_j->'touched', '[]'::jsonb)) x);
        if v_r = 'synced' then v_synced := v_synced + 1;
        elsif v_r = 'unchanged' then v_unchanged := v_unchanged + 1;
        else v_skipped := v_skipped + 1; end if;
      exception when others then
        v_nerr := v_nerr + 1;
        if v_nerr <= c_max_errors then
          v_errors := v_errors || jsonb_build_object('source_type', v_src.t, 'source_id', v_src.id, 'message', sqlerrm);
        end if;
      end;
    end loop;
    -- Las líneas de cada borrador tocado, una sola vez (no por cada origen).
    perform public.acct_rebuild_entry_lines(x) from (select distinct unnest(v_touched) as x) u;
  end if;
  return jsonb_build_object('ok', true, 'from', v_from, 'to', v_to, 'synced', v_synced, 'unchanged', v_unchanged,
    'skipped', v_skipped, 'error_count', v_nerr, 'errors', v_errors,
    'next', case when v_more then v_last end,
    'drafts', (select count(*) from public.journal_entries
                where tenant_id = v_tenant and origin = 'auto' and status = 'draft'));
end $$;
revoke all on function public.acct_generate_core(date, date, text, int) from public, anon, authenticated;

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
        v_uncovered := greatest(v_refunded - v_nc_total, 0);
        if v_uncovered > 0 then
          v_lines := v_lines || jsonb_build_object('key', v_loss_key, 'branch_id', v_branch, 'amt', v_uncovered);
          if v_loss_key = 'sales_returns' then
            v_warn := v_warn || to_jsonb(format(
              'El pedido %s devolvió %s y su nota de crédito no está autorizada: el IVA se ajusta al autorizarla.',
              v_code, v_uncovered));
          end if;
        end if;
        if v_inv.tip > 0 then
          v_warn := v_warn || to_jsonb(format(
            'La factura del pedido %s lleva %s de servicio que no está en el total del pedido: revísalo con el contador.',
            v_code, v_inv.tip));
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
      -- El centavo: lo cobrado menos la suma de las líneas (docs/22 §3.9).
      v_diff := v_o.total + v_uncovered - v_sum - v_tax;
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

create or replace function public.acct_reconciliation(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard  jsonb := public.acct_guard('accounting.view');
  v_month  date := public.try_date(coalesce(p->>'month', '') || '-01');
  v_entity uuid := public.acct_entity(public.try_uuid(p->>'legal_entity_id'));
  v_end    date;
  v_tf     timestamptz;
  v_tt     timestamptz;
  v_sales  record;
  v_cash   jsonb;
  v_vat    record;
  v_pay    record;
  v_drv    record;
  v_fin    record;
  v_pending int;
  v_drafts  int;
begin
  if v_guard is not null then return v_guard; end if;
  if v_month is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige el mes (AAAA-MM).');
  end if;
  v_end := (v_month + interval '1 month')::date - 1;
  v_tf := v_month::timestamp at time zone 'America/Guayaquil';
  v_tt := (v_end + 1)::timestamp at time zone 'America/Guayaquil';
  -- Ventas: lo cobrado en el mes (pedidos de las sucursales del RUC) frente
  -- a lo que entró a caja, banco y tarjetas por ventas.
  -- 6.1 B: de una cuenta solo entra lo que faltaba del anticipo; el
  -- anticipo entra el día que se verifica su pago.
  select coalesce(sum(o.total - public.order_advance_applied(o.id)), 0)
         + coalesce((select sum(p.amount) from public.reservation_payments p
                       join public.reservations r on r.id = p.reservation_id
                       join public.branches b2 on b2.id = r.branch_id
                      where b2.legal_entity_id = v_entity and p.status = 'verificado'
                        and p.verified_at >= v_tf and p.verified_at < v_tt), 0) as paid,
         count(*) as orders,
         coalesce(sum(o.total) filter (where o.status = 'cancelada'), 0) as cancelled
    into v_sales
    from public.orders o join public.branches b on b.id = coalesce(o.branch_id, public.default_branch_id())
   where b.legal_entity_id = v_entity and o.payment_status = 'pagada'
     and coalesce(o.paid_at, o.created_at) >= v_tf and coalesce(o.paid_at, o.created_at) < v_tt;
  -- Caja: la cuenta Caja del RUC según los libros frente a la suma del
  -- último conteo de cada caja registradora; por caja, lo que lleva su
  -- marca (la apertura y los asientos manuales no la llevan).
  select jsonb_build_object(
           'books', public.acct_role_balance(v_entity, 'cash_on_hand', v_end),
           'counted_total', coalesce(sum(x.counted), 0),
           'registers', coalesce(jsonb_agg(jsonb_build_object('register_id', x.id, 'register', x.name, 'branch', x.branch,
                                                              'books', x.books, 'counted', x.counted,
                                                              'counted_at', x.counted_at)
                                           order by x.branch, x.name), '[]'::jsonb))
    into v_cash
    from (select r.id, r.name, b.name as branch,
                 coalesce((select sum(l.debit - l.credit) from public.journal_lines l
                             join public.journal_entries e on e.id = l.entry_id
                             join public.ledger_role_accounts m on m.account_id = l.account_id and m.tenant_id = e.tenant_id
                            where m.role = 'cash_on_hand' and l.cash_register_id = r.id and e.status = 'posted'
                              and e.legal_entity_id = v_entity and e.entry_date <= v_end), 0) as books,
                 (select s.counted_cash from public.cash_sessions s
                   where s.cash_register_id = r.id and s.status = 'closed' and s.closed_at < v_tt
                   order by s.closed_at desc limit 1) as counted,
                 (select s.closed_at from public.cash_sessions s
                   where s.cash_register_id = r.id and s.status = 'closed' and s.closed_at < v_tt
                   order by s.closed_at desc limit 1) as counted_at
            from public.cash_registers r join public.branches b on b.id = r.branch_id
           where b.legal_entity_id = v_entity and r.kind = 'pos') x;
  -- IVA: lo que dicen los libros frente a las facturas autorizadas menos las notas de crédito.
  select coalesce(sum(case when i.doc_type = '01' then i.tax_total else -i.tax_total end), 0) as invoiced,
         count(*) filter (where i.doc_type = '01') as invoices,
         count(*) filter (where i.doc_type = '04') as credit_notes
    into v_vat
    from public.electronic_invoices i
   where i.legal_entity_id = v_entity and i.environment = 2 and i.status = 'autorizada'
     and i.issue_date between v_month and v_end;
  -- Nómina: el gasto de personal de los libros frente al costo del empleador de las nóminas cerradas.
  select coalesce(sum(s.employer_cost), 0) as employer_cost, count(distinct r.id) as runs
    into v_pay
    from public.payroll_runs r join public.payroll_slips s on s.run_id = r.id join public.branches b on b.id = s.branch_id
   where r.tenant_id = public.current_tenant_id() and r.status = 'closed' and r.period = v_month
     and coalesce(public.try_uuid(s.snapshot->>'legal_entity_id'), b.legal_entity_id) = v_entity;
  -- Motorizados: lo que se les debe según los libros frente a lo despachado y no pagado.
  select coalesce(sum(d.driver_cost), 0) as unpaid
    into v_drv
    from public.order_delivery d join public.orders o on o.id = d.order_id
    join public.branches b on b.id = coalesce(o.branch_id, public.default_branch_id())
   where b.legal_entity_id = v_entity and d.dispatched_at is not null and d.dispatched_at < v_tt
     and d.driver_paid_at is null and coalesce(d.driver_cost, 0) > 0;
  -- Finanzas (gestión): ingresos por fecha del pedido, con lo no cobrado, con IVA.
  select coalesce(sum(o.total), 0) as revenue,
         coalesce(sum(o.total) filter (where o.payment_status <> 'pagada'), 0) as unpaid,
         coalesce(sum(o.delivery_fee), 0) as delivery_fees
    into v_fin
    from public.orders o join public.branches b on b.id = coalesce(o.branch_id, public.default_branch_id())
   where b.legal_entity_id = v_entity and o.status <> 'cancelada' and o.created_at >= v_tf and o.created_at < v_tt;
  select count(*) into v_drafts from public.journal_entries
   where legal_entity_id = v_entity and status = 'draft' and entry_date between v_month and v_end;
  v_pending := coalesce((select (last_sync_result->>'error_count')::int from public.accounting_settings
                          where tenant_id = public.current_tenant_id()), 0);
  return jsonb_build_object('ok', true, 'legal_entity_id', v_entity, 'month', to_char(v_month, 'YYYY-MM'),
    'drafts', v_drafts, 'sync_errors', v_pending,
    'sales', jsonb_build_object('paid', v_sales.paid, 'orders', v_sales.orders, 'cancelled_paid', v_sales.cancelled,
      'books', public.acct_role_movement(v_entity, 'cash_on_hand', v_month, v_end)
             + public.acct_role_movement(v_entity, 'bank', v_month, v_end)
             + public.acct_role_movement(v_entity, 'card_receivables', v_month, v_end)
             + public.acct_role_movement(v_entity, 'unidentified_receipts', v_month, v_end),
      'revenue', -(public.acct_role_movement(v_entity, 'sales_revenue_taxed', v_month, v_end)
                   + public.acct_role_movement(v_entity, 'sales_revenue_zero', v_month, v_end)
                   + public.acct_role_movement(v_entity, 'sales_revenue_exempt', v_month, v_end)
                   + public.acct_role_movement(v_entity, 'delivery_revenue', v_month, v_end)),
      'vat', -public.acct_role_movement(v_entity, 'vat_payable', v_month, v_end)),
    'cash', v_cash,
    'vat', jsonb_build_object('books', -public.acct_role_movement(v_entity, 'vat_payable', v_month, v_end),
      'invoiced', v_vat.invoiced, 'invoices', v_vat.invoices, 'credit_notes', v_vat.credit_notes),
    'payroll', jsonb_build_object('employer_cost', v_pay.employer_cost, 'runs', v_pay.runs,
      'books', (select coalesce(sum(public.acct_role_movement(v_entity, r.key, v_month, v_end)), 0)
                  from public.ledger_roles r where r.family = 'payroll' and r.expected_type = 'expense')),
    'drivers', jsonb_build_object('unpaid', v_drv.unpaid,
      'payable', public.acct_role_balance(v_entity, 'drivers_payable', v_end)),
    'finance', jsonb_build_object('revenue', v_fin.revenue, 'unpaid', v_fin.unpaid, 'delivery_fees', v_fin.delivery_fees,
      'books_revenue', -(public.acct_role_movement(v_entity, 'sales_revenue_taxed', v_month, v_end)
                         + public.acct_role_movement(v_entity, 'sales_revenue_zero', v_month, v_end)
                         + public.acct_role_movement(v_entity, 'sales_revenue_exempt', v_month, v_end)
                         + public.acct_role_movement(v_entity, 'delivery_revenue', v_month, v_end)),
      'books_vat', -public.acct_role_movement(v_entity, 'vat_payable', v_month, v_end),
      'books_returns', public.acct_role_movement(v_entity, 'sales_returns', v_month, v_end)),
    'suspense', jsonb_build_object(
      'cash_unclassified', public.acct_role_balance(v_entity, 'cash_unclassified', v_end),
      'expense_unclassified', public.acct_role_balance(v_entity, 'expense_unclassified', v_end),
      'unidentified_receipts', public.acct_role_balance(v_entity, 'unidentified_receipts', v_end)));
end $$;
-- 14) La factura con varias formas de pago --------------------------------
-- La de una cuenta lleva lo pagado por el anticipo (con la forma de sus
-- pagos) y lo de ahora; el bloque <pagos> del SRI admite varias.
alter table public.electronic_invoices add column if not exists payments jsonb;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'electronic_invoices_payments_shape') then
    alter table public.electronic_invoices add constraint electronic_invoices_payments_shape
      check (payments is null or (jsonb_typeof(payments) = 'array' and jsonb_array_length(payments) between 2 and 6));
  end if;
end $$;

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
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  if v_order.payment_status <> 'pagada' or v_order.status = 'cancelada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Solo se factura un pedido cobrado: una factura a consumidor final ya no se anula.');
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
  v_bname := case when v_type = '07' then 'CONSUMIDOR FINAL'
                  else left(btrim(coalesce(v_order.billing_name, v_order.customer_name)), 300) end;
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
    case when v_type <> '07' then left(v_order.billing_address, 300) end,
    case when v_type <> '07' then left(v_order.billing_email, 254) end,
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
    values (v_id, v_l.line_no, v_l.main_code, v_l.description, v_l.quantity, v_l.unit_price, v_l.base,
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
  v_tip := round(v_subtotal * v_cfg.service_charge_pct / 100, 2);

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

create or replace function public.invoice_for_signing(p_invoice uuid)
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select jsonb_build_object(
    'id', i.id, 'legal_entity_id', i.legal_entity_id, 'status', i.status, 'attempts', i.attempts,
    'environment', i.environment, 'doc_type', i.doc_type, 'access_key', i.access_key,
    'establishment_code', i.establishment_code, 'emission_point_code', i.emission_point_code,
    'sequential', i.sequential, 'issue_date', i.issue_date, 'issuer', i.issuer,
    'buyer_id_type', i.buyer_id_type, 'buyer_id', i.buyer_id, 'buyer_name', i.buyer_name,
    'buyer_address', i.buyer_address, 'buyer_email', i.buyer_email,
    'subtotal', i.subtotal, 'total_discount', i.total_discount, 'tip', i.tip, 'total', i.total,
    'payment_code', i.payment_code, 'payments', i.payments, 'totals_by_rate', i.totals_by_rate,
    'modified_number', i.modified_number, 'modified_issue_date', i.modified_issue_date,
    'reason', i.reason,
    'lines', (select coalesce(jsonb_agg(jsonb_build_object(
                'main_code', l.main_code, 'description', l.description, 'quantity', l.quantity,
                'unit_price', l.unit_price, 'discount', l.discount, 'subtotal', l.subtotal,
                'tax_code', l.tax_code, 'rate_code', l.rate_code, 'rate', l.rate,
                'tax_base', l.tax_base, 'tax_value', l.tax_value) order by l.line_no), '[]'::jsonb)
                from public.electronic_invoice_lines l where l.invoice_id = i.id),
    'module_on', public.is_module_enabled('module_facturacion'),
    'authorization_number', i.authorization_number, 'authorized_at', i.authorized_at,
    'xml_path', i.xml_path, 'ride_path', i.ride_path, 'emailed_at', i.emailed_at,
    'sender_email', (select s.sender_email from public.sri_issuer_settings s where s.legal_entity_id = i.legal_entity_id),
    'copy_email', (select s.copy_email from public.sri_issuer_settings s where s.legal_entity_id = i.legal_entity_id))
    from public.electronic_invoices i where i.id = p_invoice;
$$;
revoke all on function public.invoice_for_signing(uuid) from public, anon, authenticated;
grant execute on function public.invoice_for_signing(uuid) to service_role;

-- 15) Una cuenta con anticipo no se cancela, anula ni devuelve suelta ----

create or replace function public.cancel_order(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_note_max  constant int := 300;
  v_order     public.orders%rowtype;
  v_id        uuid;
  v_code      text;
  v_note      text;
  v_paid      boolean;
begin
  if auth.uid() is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Inicia sesión.');
  end if;
  if not exists (select 1 from public.profiles where id = auth.uid() and role in ('admin', 'personal')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el personal del local cancela pedidos.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos.');
  end if;
  v_id := public.try_uuid(p->>'order_id');
  v_code := nullif(p->>'reason_code', '');
  v_note := nullif(btrim(coalesce(p->>'note', '')), '');
  if v_id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta el pedido.');
  end if;
  if not public.order_reason_ok('cancel', v_code, v_note) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige el motivo de la lista; con «Otro motivo», escribe una nota de 3 a 300 caracteres.');
  end if;
  select * into v_order from public.orders where id = v_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  -- 6.1 B: una cuenta con platos pedidos al reservar, de una reserva con un
  -- anticipo verificado o por verificar, se resuelve desde la reserva (su
  -- devolución en dos pasos llega en B-2): si no, el anticipo quedaría sin
  -- platos donde repartirse (revisión de B, #3).
  if public.order_reservation_locked(v_order.id) then
    return jsonb_build_object('ok', false, 'error', 'reservation_advance',
      'message', 'Esta cuenta tiene platos pagados (o por pagar) con el anticipo de su reserva: se resuelve desde la reserva.');
  end if;
  if v_order.status = 'cancelada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese pedido ya está cancelado.');
  end if;
  if public.order_kitchen_started(v_order) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La cocina ya empezó: usa «Anular con autorización».');
  end if;
  v_paid := v_order.payment_status = 'pagada';
  -- R3: lo cobrado se devuelve en dos pasos (request_refund y decide_refund).
  if v_paid and v_order.total > 0 then
    return jsonb_build_object('ok', false, 'error', 'refund_request_required',
      'message', 'Este pedido está cobrado: la caja pide la devolución y la autoriza un gerente.');
  end if;
  if not public.is_admin()
     and not public.has_permission(case when v_paid then 'payments.refund' else 'orders.update_status' end,
                                   v_order.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Cancelar lo autoriza quien cambia el estado de los pedidos en esta sucursal, o el dueño.');
  end if;
  -- Todos dejan rastro con su contraseña, también el dueño (R35, respuesta 3).
  if not public.recent_password_auth() then
    return public.password_reauth_required();
  end if;

  perform set_config('ojo.order_reason', v_code, true);
  perform set_config('ojo.order_reason_note', coalesce(left(v_note, c_note_max), ''), true);
  update public.orders
     set status = 'cancelada', cancel_kind = 'cancel', cancel_reason_code = v_code, cancelled_by = auth.uid()
   where id = v_id;
  perform set_config('ojo.order_reason', '', true);
  perform set_config('ojo.order_reason_note', '', true);
  perform public.log_audit('orders.cancelled', 'order', v_id::text,
    jsonb_build_object('reason_code', v_code, 'reason', v_note, 'refund', false,
                       'total', v_order.total, 'payment_method', v_order.payment_method));
  return jsonb_build_object('ok', true, 'order_id', v_id, 'refunded', false, 'cash_movement', false);
end $$;
revoke all on function public.cancel_order(jsonb) from public, anon;
grant execute on function public.cancel_order(jsonb) to authenticated;

create or replace function public.void_order(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_note_max  constant int := 300;
  v_order     public.orders%rowtype;
  v_id        uuid;
  v_code      text;
  v_note      text;
  v_paid      boolean;
  v_waste     boolean;
begin
  if auth.uid() is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Inicia sesión.');
  end if;
  if not exists (select 1 from public.profiles where id = auth.uid() and role in ('admin', 'personal')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el personal del local anula pedidos.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos.');
  end if;
  v_id := public.try_uuid(p->>'order_id');
  v_code := nullif(p->>'reason_code', '');
  v_note := nullif(btrim(coalesce(p->>'note', '')), '');
  if v_id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta el pedido.');
  end if;
  if not public.order_reason_ok('void', v_code, v_note) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige el motivo de la lista; con «Otro motivo», escribe una nota de 3 a 300 caracteres.');
  end if;
  select * into v_order from public.orders where id = v_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  -- 6.1 B: una cuenta con platos pedidos al reservar, de una reserva con un
  -- anticipo verificado o por verificar, se resuelve desde la reserva (su
  -- devolución en dos pasos llega en B-2): si no, el anticipo quedaría sin
  -- platos donde repartirse (revisión de B, #3).
  if public.order_reservation_locked(v_order.id) then
    return jsonb_build_object('ok', false, 'error', 'reservation_advance',
      'message', 'Esta cuenta tiene platos pagados (o por pagar) con el anticipo de su reserva: se resuelve desde la reserva.');
  end if;
  v_paid := v_order.payment_status = 'pagada';
  if not public.is_admin() and (not public.has_permission('orders.adjust', v_order.branch_id)
       or (v_paid and not public.has_permission('payments.refund', v_order.branch_id))) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Anular lo autoriza el dueño o quien tiene «Anular, corregir y dar cortesías» (y, si está cobrado, «Revertir cobros y devolver dinero»).');
  end if;
  if v_order.status = 'cancelada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese pedido ya está cancelado.');
  end if;
  if v_order.status = 'nueva' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La cocina todavía no empezó: usa «Cancelar».');
  end if;
  if v_paid and public.order_was_delivered(v_order) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Un pedido entregado y cobrado no se anula.');
  end if;
  if v_paid and v_order.total > 0 then
    -- R1: con la cocina empezada no se devuelve, salvo falla nuestra o
    -- pedido duplicado; eso va en dos pasos (R3).
    if v_code in ('restaurant_error', 'duplicate') then
      return jsonb_build_object('ok', false, 'error', 'refund_request_required',
        'message', 'Este pedido está cobrado: la caja pide la devolución y la autoriza un gerente.');
    end if;
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'El cliente ya pagó y la cocina empezó: no se devuelve el dinero (regla del negocio). Solo se devuelve si la falla es del restaurante o el pedido está duplicado.');
  end if;
  if not public.recent_password_auth() then
    return public.password_reauth_required();
  end if;

  v_waste := public.order_void_waste(v_order, v_code);
  perform set_config('ojo.order_reason', v_code, true);
  perform set_config('ojo.order_reason_note', coalesce(left(v_note, c_note_max), ''), true);
  -- stock_restored_at en el mismo UPDATE: order_status_guard no devuelve nada.
  update public.orders
     set status = 'cancelada', cancel_kind = 'void', cancel_reason_code = v_code, cancelled_by = auth.uid(),
         stock_restored_at = case when stock_consumed is not null then coalesce(stock_restored_at, now())
                                  else stock_restored_at end
   where id = v_id;
  perform set_config('ojo.order_reason', '', true);
  perform set_config('ojo.order_reason_note', '', true);
  perform public.log_audit('orders.voided', 'order', v_id::text,
    jsonb_build_object('reason_code', v_code, 'reason', v_note, 'from_status', v_order.status,
                       'refund', false, 'waste', v_waste, 'total', v_order.total,
                       'payment_method', v_order.payment_method));
  return jsonb_build_object('ok', true, 'order_id', v_id, 'refunded', false, 'waste', v_waste,
    'cash_movement', false);
end $$;
revoke all on function public.void_order(jsonb) from public, anon;
grant execute on function public.void_order(jsonb) to authenticated;

create or replace function public.request_refund(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_note_max constant int := 300;
  v_order    public.orders%rowtype;
  v_id       uuid;
  v_code     text;
  v_note     text;
  v_kind     text;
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
      'message', 'Ese pedido no tiene un cobro que devolver: cancélalo o anúlalo sin devolución.');
  end if;
  if public.order_was_delivered(v_order) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Un pedido entregado y cobrado no se devuelve desde aquí.');
  end if;
  if exists (select 1 from public.refund_requests r where r.order_id = v_id and r.status = 'pendiente') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ya hay una devolución pedida para este pedido: la autoriza o la rechaza un gerente.');
  end if;
  if public.order_kitchen_started(v_order) then
    -- R1: con la cocina empezada, solo si la falla es del restaurante o el
    -- pedido está duplicado.
    v_kind := 'void';
    if v_code is null or v_code not in ('restaurant_error', 'duplicate') then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'El cliente ya pagó y la cocina empezó: no se devuelve el dinero (regla del negocio). Solo se devuelve si la falla es del restaurante o el pedido está duplicado.');
    end if;
  else
    v_kind := 'cancel';
    if v_code = 'payment_not_received' then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', '«No llegó el pago» no aplica: el pedido está cobrado.');
    end if;
  end if;
  if not public.order_reason_ok(v_kind, v_code, v_note) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige el motivo de la lista; con «Otro motivo», escribe una nota de 3 a 300 caracteres.');
  end if;
  -- De qué turno sale el efectivo: el del cobro si sigue abierto; si cerró,
  -- el turno abierto de quien pide en esta sucursal.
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
                                      note, cash_session_id, requested_by)
  values (coalesce((select b.tenant_id from public.branches b where b.id = v_order.branch_id),
                   public.current_tenant_id()),
          v_order.branch_id, v_id, v_kind, v_order.total, v_order.payment_method::text, v_code,
          left(v_note, c_note_max), v_session, auth.uid())
  returning id into v_req;
  -- B3: un toque sin cambios para que las otras pantallas (Realtime) vean la pausa.
  update public.orders set status = status where id = v_id;
  perform public.log_audit('orders.refund_requested', 'order', v_id::text,
    jsonb_build_object('request_id', v_req, 'kind', v_kind, 'reason_code', v_code, 'reason', v_note,
                       'total', v_order.total, 'payment_method', v_order.payment_method));
  return jsonb_build_object('ok', true, 'request_id', v_req, 'kind', v_kind);
end $$;
revoke all on function public.request_refund(jsonb) from public, anon;
grant execute on function public.request_refund(jsonb) to authenticated;

create or replace function public.request_revert(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_note_max constant int := 300;
  v_order    public.orders%rowtype;
  v_id       uuid;
  v_code     text;
  v_note     text;
  v_number   text;
  v_req      uuid;
begin
  if auth.uid() is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Inicia sesión.');
  end if;
  if not exists (select 1 from public.profiles where id = auth.uid() and role in ('admin', 'personal')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el personal del local revierte cobros.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos.');
  end if;
  v_id := public.try_uuid(p->>'order_id');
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
      'message', 'Pide revertir un cobro quien cobra en esta sucursal, o el dueño.');
  end if;
  if not public.order_reason_ok('revert', v_code, v_note) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige el motivo de la lista; con «Otro motivo», escribe una nota de 3 a 300 caracteres.');
  end if;
  if v_order.payment_status <> 'pagada' or v_order.status = 'cancelada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Este pedido no está cobrado: no hay cobro que revertir.');
  end if;
  select i.establishment_code || '-' || i.emission_point_code || '-' || lpad(i.sequential::text, 9, '0')
    into v_number
    from public.electronic_invoices i where i.order_id = v_id and i.doc_type = '01';
  if v_number is not null then
    return jsonb_build_object('ok', false, 'error', 'has_invoice', 'number', v_number,
      'message', 'Este pedido ya tiene la factura ' || v_number
                 || ': el cobro ya no se revierte. Para devolver el dinero, cancela el pedido.');
  end if;
  if exists (select 1 from public.refund_requests r where r.order_id = v_id and r.status = 'pendiente') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ya hay una solicitud pendiente para este pedido: la autoriza o la rechaza un gerente.');
  end if;
  insert into public.refund_requests (tenant_id, branch_id, order_id, kind, amount, method, reason_code,
                                      note, cash_session_id, requested_by)
  values (coalesce((select b.tenant_id from public.branches b where b.id = v_order.branch_id),
                   public.current_tenant_id()),
          v_order.branch_id, v_id, 'revert', greatest(v_order.total, 0.01), v_order.payment_method::text,
          v_code, left(v_note, c_note_max), null, auth.uid())
  returning id into v_req;
  update public.orders set status = status where id = v_id;
  perform public.log_audit('orders.revert_requested', 'order', v_id::text,
    jsonb_build_object('request_id', v_req, 'reason_code', v_code, 'reason', v_note,
                       'total', v_order.total, 'payment_method', v_order.payment_method));
  return jsonb_build_object('ok', true, 'request_id', v_req, 'kind', 'revert');
end $$;
revoke all on function public.request_revert(jsonb) from public, anon;
grant execute on function public.request_revert(jsonb) to authenticated;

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

create or replace function public.cancel_expired_unpaid()
returns int
language plpgsql security definer
set search_path = public
as $$
declare
  -- Una tanda por corrida: lo que quede, en la siguiente (15 minutos). Corta
  -- (revisión de P4): cada cancelación bloquea sus insumos al devolverlos y la
  -- corrida es una sola transacción; así compite poco con create_order.
  c_batch constant int := 25;
  -- 3b: el formulario de PayPhone dura 10 minutos y la confirmación, 5.
  c_online_minutes constant int := 20;
  v_days  int := greatest(coalesce((select public.try_int(value #>> '{}') from public.app_settings
                                     where key = 'abandoned_new_days'), 3), 1);
  v_id    uuid;
  v_online boolean;
  v_count int := 0;
  v_res   uuid;
begin
  for v_id, v_online in
    select id, online_payment from public.orders
     where status = 'nueva' and payment_status = 'pendiente' and anonymized_at is null
       -- Revisión de P4: una transferencia con comprobante ya pagó aunque nadie
       -- la haya verificado (eso es de 6.4); y un pedido reactivado cuenta
       -- desde su último cambio de estado.
       and payment_receipt_url is null
       -- 6.1 B: las cuentas de una reserva se resuelven con su reserva (abajo).
       and reservation_account_id is null
       and (greatest(created_at, coalesce(reservation_at, created_at), coalesce(state_changed_at, created_at))
              < now() - make_interval(days => v_days)
            -- 3b: con tarjeta en línea, a los 20 minutos sin pago.
            or (online_payment and created_at < now() - make_interval(mins => c_online_minutes)))
     order by created_at, id
     limit c_batch
       for update skip locked
  loop
    begin
      -- El motivo llega al evento por log_order_event (como en cancel_order).
      perform set_config('ojo.order_reason', 'payment_not_received', true);
      perform set_config('ojo.order_reason_note', case
        when v_online then format('Anulado solo: el pago con tarjeta en línea no llegó en %s minutos.', c_online_minutes)
        else format('Anulado solo: pasaron %s días sin pago (Configuración → Datos).', v_days) end, true);
      update public.orders
         set status = 'cancelada', cancel_kind = 'cancel', cancel_reason_code = 'payment_not_received'
       where id = v_id and status = 'nueva' and payment_status = 'pendiente';
      v_count := v_count + 1;
    exception when others then
      raise warning 'cancel_expired_unpaid no pudo cancelar %: % / %', v_id, sqlstate, sqlerrm;
      -- F-16b: que llegue al panel (Configuración → Automatizaciones).
      insert into public.automation_notices (jobname, ref_id, message)
      values ('unpaid-expiry', v_id, left(format('No se pudo cancelar el pedido %s: %s', upper(left(v_id::text, 8)), sqlerrm), 300));
    end;
  end loop;
  -- 6.1 B: una reserva sin ningún pago verificado ni comprobante por
  -- verificar se cancela sola: la de la web que debía pagar el anticipo, 24
  -- horas antes (provisional, pregunta del dueño); cualquiera, si pasó su
  -- fecha y el plazo sin que nadie la empezara ni la cobrara. Lo que tiene
  -- dinero o comprobante no se toca (R7).
  for v_res in
    select r.id from public.reservations r
     where r.status = 'abierta'
       and not exists (select 1 from public.reservation_payments p
                        where p.reservation_id = r.id and p.status in ('por_verificar', 'verificado'))
       and not exists (select 1 from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
                        where a.reservation_id = r.id and o.status <> 'cancelada'
                          and (o.status <> 'nueva' or o.payment_status <> 'pendiente'))
       and ((r.channel = 'web' and r.advance_plan in ('total', 'mitad') and r.reserved_at - interval '24 hours' < now())
            or r.reserved_at + make_interval(days => v_days) < now())
     order by r.reserved_at, r.id
     limit c_batch
       for update skip locked
  loop
    begin
      perform set_config('ojo.order_reason', 'payment_not_received', true);
      perform set_config('ojo.order_reason_note', 'Anulado solo: la reserva no tiene el pago de su anticipo.', true);
      update public.orders o
         set status = 'cancelada', cancel_kind = 'cancel', cancel_reason_code = 'payment_not_received'
        from public.reservation_accounts a
       where a.id = o.reservation_account_id and a.reservation_id = v_res
         and o.status = 'nueva' and o.payment_status = 'pendiente';
      update public.reservations
         set status = 'cancelada', cancelled_at = now(), cancel_reason_code = 'payment_not_received', updated_at = now()
       where id = v_res;
      v_count := v_count + 1;
    exception when others then
      raise warning 'cancel_expired_unpaid no pudo cancelar la reserva %: % / %', v_res, sqlstate, sqlerrm;
      insert into public.automation_notices (jobname, ref_id, message)
      values ('unpaid-expiry', v_res, left(format('No se pudo cancelar la reserva %s: %s', upper(left(v_res::text, 8)), sqlerrm), 300));
    end;
  end loop;
  perform set_config('ojo.order_reason', '', true);
  perform set_config('ojo.order_reason_note', '', true);
  return v_count;
end $$;
revoke all on function public.cancel_expired_unpaid() from public, anon, authenticated;

create or replace function public.run_scheduled_retention(
  p_source        text default 'cron',
  p_contact_days  int  default null,
  p_billing_years int  default null
)
returns jsonb
language plpgsql security definer
set search_path = public
as $fn$
declare
  v_res_receipts int := 0;
  v_uid        uuid := auth.uid();
  v_run_id     bigint;
  v_ids        uuid[];
  v_billing    int := 0;
  v_receipts   int := 0;
  v_cancelled  int := 0;
  v_other_days int;
  v_id         uuid;
  v_hr         jsonb;
  -- 6.9: una suscripción de un pedido abierto hace más de esto ya no avisa nada.
  c_push_days  constant int := 30;
begin
  if p_source not in ('cron', 'manual') then
    p_source := 'manual';
  end if;
  -- Sin argumentos, los plazos son los de Configuración → Datos (H07).
  p_contact_days  := coalesce(p_contact_days,
    (select public.try_int(value #>> '{}') from public.app_settings where key = 'contact_retention_days'), 90);
  p_billing_years := coalesce(p_billing_years,
    (select public.try_int(value #>> '{}') from public.app_settings where key = 'billing_retention_years'), 7);
  if p_contact_days < 30 or p_billing_years < 1 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El plazo mínimo es de 30 días para contacto y 1 año para facturación.');
  end if;

  insert into public.retention_runs (source, contact_days, billing_years)
  values (p_source, p_contact_days, p_billing_years)
  returning id into v_run_id;

  begin
    -- 0) Pedidos abandonados: nadie los cerró. Se cancelan (el trigger devuelve
    --    el stock y deja el evento) y así entran en la retención de abajo.
    --    Las reservas cuentan desde su fecha, no desde que se pidieron.
    --    4.2: los nuevos sin pagar los cancela cancel_expired_unpaid (la misma
    --    regla que la tarea de cada 15 minutos, con su motivo); aquí quedan
    --    los que se quedaron en la cocina.
    v_cancelled := public.cancel_expired_unpaid();
    v_other_days := coalesce((select public.try_int(value #>> '{}') from public.app_settings where key = 'abandoned_other_days'), 7);
    for v_id in
      select id from public.orders
       where anonymized_at is null
         and status in ('preparando', 'motorizado', 'retirada')
         -- Revisión de P4: solo los que no se cobraron. Uno cobrado y olvidado
         -- en la cocina se cerraba como cancelado y cobrado, sin devolución, y
         -- desde P4 ya no había cómo arreglarlo: lo resuelve una persona.
         and payment_status = 'pendiente'
         -- 6.1 B: una cuenta con parte pagada por el anticipo la resuelve una persona.
         and public.order_advance_applied(id) = 0
         and greatest(created_at, coalesce(reservation_at, created_at)) < now() - make_interval(days => greatest(v_other_days, 1))
    loop
      begin
        update public.orders set status = 'cancelada' where id = v_id;
        v_cancelled := v_cancelled + 1;
      exception when others then
        raise warning 'run_scheduled_retention no pudo cancelar %: % / %', v_id, sqlstate, sqlerrm;
        insert into public.automation_notices (jobname, ref_id, message)
        values ('retention-monthly', v_id, left(format('No se pudo cancelar el pedido %s: %s', upper(left(v_id::text, 8)), sqlerrm), 300));
      end;
    end loop;

    -- a) Pedidos cerrados con datos de contacto vencidos.
    select coalesce(array_agg(id), '{}'::uuid[]) into v_ids
      from public.orders
     where anonymized_at is null
       and status in ('entregado', 'cancelada')
       and created_at < now() - make_interval(days => p_contact_days);

    -- b) Sus comprobantes, a la cola de borrado del bucket.
    insert into public.receipt_cleanup_queue (path, reason)
    select public.receipt_path(payment_receipt_url), 'retention'
      from public.orders
     where id = any(v_ids)
       and public.receipt_path(payment_receipt_url) is not null
    on conflict (path) do nothing;
    get diagnostics v_receipts = row_count;

    -- c) Contacto operativo.
    update public.orders
       set customer_phone = null, address = null, delivery_reference = null,
           notes = null, allergy_notes = null, health_consent_at = null,
           payment_receipt_url = null,
           customer_name = case when billing_type = 'factura' then customer_name else 'Cliente' end,
           billing_name  = case when billing_type = 'factura' then billing_name end,
           billing_email = case when billing_type = 'factura' then billing_email end,
           anonymized_at = now()
     where id = any(v_ids);

    update public.order_items set notes = null
     where order_id = any(v_ids) and notes is not null;

    insert into public.order_events (order_id, event, actor, note)
    select unnest(v_ids), 'anonimizado', v_uid,
           format('Conservación (%s): datos de contacto retirados a los %s días', p_source, p_contact_days);

    -- c-bis) 6.1 B (revisión, #13): las reservas cerradas o canceladas con
    --    el contacto vencido (desde su fecha): el titular, su teléfono, las
    --    notas, los nombres de las cuentas y las notas de los pagos; los
    --    comprobantes de sus pagos, a la cola de borrado del bucket.
    insert into public.receipt_cleanup_queue (path, reason)
    select public.receipt_path(rp.receipt_url), 'retention'
      from public.reservation_payments rp
      join public.reservations r on r.id = rp.reservation_id
     where r.anonymized_at is null and r.status in ('cerrada', 'cancelada')
       and r.reserved_at < now() - make_interval(days => p_contact_days)
       and public.receipt_path(rp.receipt_url) is not null
    on conflict (path) do nothing;
    get diagnostics v_res_receipts = row_count;
    v_receipts := v_receipts + v_res_receipts;
    update public.reservation_payments rp
       set note = null, receipt_url = null
      from public.reservations r
     where r.id = rp.reservation_id and r.anonymized_at is null and r.status in ('cerrada', 'cancelada')
       and r.reserved_at < now() - make_interval(days => p_contact_days)
       and (rp.note is not null or rp.receipt_url is not null);
    update public.reservation_accounts a
       set name = 'Cuenta ' || a.position
      from public.reservations r
     where r.id = a.reservation_id and r.anonymized_at is null and r.status in ('cerrada', 'cancelada')
       and r.reserved_at < now() - make_interval(days => p_contact_days);
    update public.reservations
       set holder_name = 'Cliente', holder_phone = null, notes = null, anonymized_at = now()
     where anonymized_at is null and status in ('cerrada', 'cancelada')
       and reserved_at < now() - make_interval(days => p_contact_days);

    -- d) Facturación, pasados los años de obligación tributaria.
    update public.orders
       set customer_name = 'Cliente', billing_name = null, billing_id = null,
           billing_email = null, billing_address = null
     where billing_type = 'factura'
       and created_at < now() - make_interval(years => p_billing_years)
       and (customer_name <> 'Cliente' or billing_name is not null or billing_id is not null
            or billing_email is not null or billing_address is not null);
    get diagnostics v_billing = row_count;

    -- e) 8.2: lo vencido de RRHH (R6: se anonimiza, no se borra). Si falla
    --    (un parámetro legal que falta), avisa y lo de arriba sigue.
    begin
      v_hr := public.hr_anonymize_expired();
    exception when others then
      raise warning 'hr_anonymize_expired falló: % / %', sqlstate, sqlerrm;
      insert into public.automation_notices (jobname, message)
      values ('retention-monthly', left('La conservación de RRHH falló: ' || sqlerrm, 300));
      v_hr := jsonb_build_object('error', left(sqlerrm, 300));
    end;

    -- f) 6.9: las suscripciones a los avisos que quedaron vivas (un pedido
    --    cerrado sin su último aviso, o abierto hace más de un mes) terminan;
    --    queda la fila sin el endpoint ni las claves.
    update public.push_subscriptions s
       set ended_at = now(), end_reason = 'conservacion', endpoint = null, p256dh = null, auth = null
      from public.orders o
     where o.id = s.order_id and s.ended_at is null
       and (o.status in ('entregado', 'cancelada') or o.created_at < now() - make_interval(days => c_push_days));
  exception when others then
    raise warning 'run_scheduled_retention falló: % / %', sqlstate, sqlerrm;
    insert into public.automation_notices (jobname, message)
    values ('retention-monthly', left('La conservación falló: ' || sqlerrm, 300));
    update public.retention_runs
       set finished_at = now(), ok = false, error = left(sqlstate || ' ' || sqlerrm, 500)
     where id = v_run_id;
    return jsonb_build_object('ok', false, 'error', 'internal_error',
      'message', 'No se pudo ejecutar la política de conservación.', 'run_id', v_run_id);
  end;

  update public.retention_runs
     set finished_at = now(), ok = true,
         abandoned_cancelled = v_cancelled,
         contact_anonymized = coalesce(array_length(v_ids, 1), 0),
         billing_anonymized = v_billing,
         receipts_queued = v_receipts,
         hr_anonymized = v_hr
   where id = v_run_id;

  return jsonb_build_object('ok', true,
    'run_id', v_run_id,
    'abandoned_cancelled', v_cancelled,
    'contact_anonymized', coalesce(array_length(v_ids, 1), 0),
    'billing_anonymized', v_billing, 'receipts_queued', v_receipts, 'hr_anonymized', v_hr);
end;
$fn$;
revoke all on function public.run_scheduled_retention(text, int, int) from public, anon, authenticated;

create or replace function public.discard_receipt(p_path text)
returns jsonb
language plpgsql security definer
set search_path = public
as $fn$
begin
  if p_path is null
     or p_path !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}/[0-9a-f-]{8,40}\.(jpg|jpeg|png|webp|pdf)$' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Ruta de comprobante no válida.');
  end if;
  if not public.is_admin() and public.rate_limit_hit('discard_ip_min', public.client_ip(), 20, 60) then
    return jsonb_build_object('ok', false, 'error', 'rate_limited',
      'message', 'Demasiados intentos seguidos. Espera un minuto.');
  end if;
  if exists (
    select 1 from public.orders
    where public.receipt_path(payment_receipt_url) = p_path
  ) or exists (
    -- 6.1 B: también el de un pago de una reserva.
    select 1 from public.reservation_payments
    where public.receipt_path(receipt_url) = p_path
  ) then
    return jsonb_build_object('ok', false, 'error', 'in_use',
      'message', 'El comprobante pertenece a un pedido.');
  end if;
  if not exists (
    select 1 from storage.objects
    where bucket_id = 'payment-receipts' and name = p_path
  ) then
    return jsonb_build_object('ok', false, 'error', 'not_found',
      'message', 'Ese comprobante no existe.');
  end if;
  insert into public.receipt_cleanup_queue (path, reason)
  values (p_path, 'orphan')
  on conflict (path) do nothing;
  return jsonb_build_object('ok', true);
end $fn$;
revoke all on function public.discard_receipt(text) from public;
grant execute on function public.discard_receipt(text) to anon, authenticated;

create or replace function public.track_orders_v2(p_ids uuid[])
returns jsonb
language plpgsql security definer
set search_path = public
as $fn$
declare v_out jsonb;
begin
  if p_ids is null then
    return jsonb_build_object('ok', true, 'orders', '[]'::jsonb);
  end if;
  if not public.is_admin() and public.rate_limit_hit('track_ip_min', public.client_ip(), 60, 60) then
    return jsonb_build_object('ok', false, 'error', 'rate_limited',
      'message', 'Demasiadas consultas seguidas. Espera un minuto y vuelve a intentar.');
  end if;

  select coalesce(jsonb_agg(t.row_data order by t.created_at desc), '[]'::jsonb)
    into v_out
  from (
    select o.created_at,
      jsonb_build_object(
        'id', o.id, 'created_at', o.created_at, 'order_type', o.order_type,
        'status', o.status, 'payment_status', o.payment_status,
        'payment_method', o.payment_method, 'payment_verified_at', o.payment_verified_at,
        'total', o.total, 'table_number', o.table_number,
        'reservation_at', o.reservation_at, 'people_count', o.people_count,
        'customer_name', o.customer_name,
        -- 3b: si se paga en línea y cómo va el último intento.
        'online_payment', o.online_payment,
        'online_status', (select op.status from public.online_payments op
                           where op.order_id = o.id order by op.created_at desc limit 1),
        -- 6.1 B: la cuenta de su reserva, lo que pagó el anticipo y lo que falta.
        'reservation', (select jsonb_build_object(
                           'account', a.name,
                           'accounts', (select count(*) from public.reservation_accounts x where x.reservation_id = r.id),
                           'status', r.status,
                           'advance', case
                             when exists (select 1 from public.reservation_payments p
                                           where p.reservation_id = r.id and p.status = 'verificado') then 'verificado'
                             when exists (select 1 from public.reservation_payments p
                                           where p.reservation_id = r.id and p.status = 'por_verificar') then 'por_verificar'
                             when exists (select 1 from public.reservation_payments p
                                           where p.reservation_id = r.id and p.status = 'rechazado') then 'rechazado'
                             else 'pendiente' end,
                           'paid', public.order_advance_applied(o.id),
                           'due', case when o.payment_status = 'pagada' or o.status = 'cancelada' then 0
                                       else o.total - public.order_advance_applied(o.id) end)
                          from public.reservation_accounts a join public.reservations r on r.id = a.reservation_id
                         where a.id = o.reservation_account_id),
        'items', coalesce((
          select jsonb_agg(jsonb_build_object(
            'name', i.name, 'variant_label', i.variant_label, 'modifiers_label', i.modifiers_label, 'quantity', i.quantity,
            'unit_price', i.unit_price, 'subtotal', i.subtotal, 'combo', i.combo))
          from public.order_items i where i.order_id = o.id
        ), '[]'::jsonb)
      ) as row_data
    from public.orders o
    where o.id = any (p_ids[1:20])
  ) t;
  return jsonb_build_object('ok', true, 'orders', v_out);
end $fn$;
revoke all on function public.track_orders_v2(uuid[]) from public;
grant execute on function public.track_orders_v2(uuid[]) to anon, authenticated;

-- 16) Cobrar una cuenta: lo que falta y nunca con una transferencia por verificar
-- Si la cuenta se cobrara entera antes de verificar el anticipo, al
-- verificarlo ese dinero ya no tendría platos donde quedarse (se cobraría dos
-- veces). El cuadro «Cobrar» lee cuánto pagó el anticipo y cuánto falta.

create or replace function public.confirm_payment(p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  c_name_max    constant int := 120;
  c_email_max   constant int := 254;
  c_address_max constant int := 300;
  v_order       public.orders%rowtype;
  v_id          uuid;
  v_method      text;
  v_billing     jsonb;
  v_type        text;
  v_bid         text;
  v_bname       text;
  v_bemail      text;
  v_baddr       text;
  v_invoiced    boolean;
  v_number      text;
  v_status      text;
  v_pending_msg text;
begin
  if auth.uid() is null or not (public.is_admin() or public.has_permission('payments.confirm')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para registrar cobros.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos del cobro.');
  end if;
  v_id := public.try_uuid(p->>'order_id');
  if v_id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta el pedido.');
  end if;
  -- 6.1 B: la reserva de la cuenta se bloquea primero (el mismo orden que
  -- add_order_items y el cierre automático).
  perform 1 from public.reservations r
    join public.reservation_accounts a on a.reservation_id = r.id
    join public.orders o on o.reservation_account_id = a.id
   where o.id = v_id
     for update of r;
  select * into v_order from public.orders where id = v_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  if not public.is_admin() and not public.has_permission('payments.confirm', v_order.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para registrar cobros en esta sucursal.');
  end if;
  if v_order.status = 'cancelada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Un pedido cancelado no se cobra.');
  end if;
  if v_order.reservation_account_id is not null and exists (
       select 1 from public.reservation_payments rp
         join public.reservation_accounts ra on ra.reservation_id = rp.reservation_id
        where ra.id = v_order.reservation_account_id and rp.status = 'por_verificar') then
    return jsonb_build_object('ok', false, 'error', 'reservation_payment_pending',
      'message', 'Esta reserva tiene una transferencia por verificar: verifícala o recházala en «Pagos de la reserva» antes de cobrar la cuenta.');
  end if;
  -- `from` es lo que vio la tarjeta: si otra pantalla ya lo cobró, se avisa.
  if v_order.payment_status <> 'pendiente'
     or coalesce(p->>'from', 'pendiente') <> 'pendiente' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', case when v_order.payment_status = 'reembolsada'
                      then 'Este pedido ya se devolvió: no se vuelve a cobrar.'
                      else 'Este pedido ya está cobrado: cambió en otra pantalla.' end);
  end if;

  -- La forma de pago: la que llega o la del pedido; «pendiente» no cobra.
  v_method := coalesce(nullif(p->>'payment_method', ''), v_order.payment_method::text);
  if v_method is null or v_method not in ('efectivo', 'tarjeta', 'transferencia') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige cómo pagó el cliente: efectivo, tarjeta o transferencia.');
  end if;
  -- 3b: un pago en línea lo confirma PayPhone (online_payment_confirm), no la
  -- caja; si el cliente terminó pagando de otra forma, se cobra con esa.
  if v_order.online_payment and v_method = 'tarjeta' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Este pedido se paga con tarjeta en línea: el cobro lo confirma PayPhone. Si el cliente pagó de otra forma, elige esa forma.');
  end if;

  -- El comprobante: el que llega o el que ya tiene el pedido.
  v_billing := p->'billing';
  if v_billing is not null and jsonb_typeof(v_billing) not in ('object', 'null') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige el comprobante.');
  end if;
  if jsonb_typeof(v_billing) = 'null' then
    v_billing := null;
  end if;
  v_invoiced := exists (select 1 from public.electronic_invoices where order_id = v_id and doc_type = '01');
  if v_billing is null then
    v_type := coalesce(v_order.billing_type::text, 'consumidor_final');
    v_bid := v_order.billing_id;
    v_bname := v_order.billing_name;
    v_bemail := v_order.billing_email;
    v_baddr := v_order.billing_address;
  else
    v_type := coalesce(nullif(v_billing->>'type', ''), 'consumidor_final');
    v_bid := nullif(regexp_replace(coalesce(v_billing->>'id', ''), '\D', '', 'g'), '');
    v_bname := nullif(btrim(coalesce(v_billing->>'name', '')), '');
    v_bemail := nullif(lower(btrim(coalesce(v_billing->>'email', ''))), '');
    v_baddr := nullif(btrim(coalesce(v_billing->>'address', '')), '');
  end if;
  if v_type not in ('consumidor_final', 'factura') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Tipo de comprobante no válido.');
  end if;
  -- Con factura ya emitida, el comprobante no cambia (se corrige con nota de crédito).
  if not v_invoiced then
    if v_type = 'factura' and (v_bid is null or not public.is_valid_billing_id(v_bid) or v_bname is null
       or char_length(v_bname) > c_name_max
       or char_length(coalesce(v_bemail, '')) > c_email_max
       or (v_bemail is not null and v_bemail !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$')
       or char_length(coalesce(v_baddr, '')) > c_address_max) then
      return jsonb_build_object('ok', false, 'error', 'invalid_billing_id',
        'message', 'Revisa la cédula o el RUC, el nombre y el correo de la factura.');
    end if;
    -- Sin excepción para la semilla: un cobro con «Cobrar» siempre se factura
    -- (orders_auto_invoice solo la exime con la fecha real en el mismo cambio).
    -- El tope se mide con el importe de la factura, el mismo que compara
    -- prepare_invoice (revisión de P2): el recargo de servicio cuenta.
    if v_type = 'consumidor_final'
       and public.sri_buyer_required(v_order.branch_id, public.sri_order_invoice_amount(v_id)) then
      return public.billing_required_response(v_order.branch_id, false);
    end if;
  end if;
  -- G05: con turnos de caja, el efectivo del personal entra en su turno abierto.
  if v_method = 'efectivo' and not public.is_admin() and public.is_module_enabled('module_caja')
     and not exists (select 1 from public.cash_sessions
                      where opened_by = auth.uid() and status = 'open' and branch_id = v_order.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'cash_session_required',
      'message', 'Abre tu turno de caja en esta sucursal antes de cobrar en efectivo.');
  end if;

  if not v_invoiced and v_billing is not null then
    update public.orders set
      billing_type = v_type::public.billing_type,
      billing_id = case when v_type = 'factura' then v_bid end,
      billing_name = case when v_type = 'factura' then v_bname end,
      billing_email = case when v_type = 'factura' then v_bemail end,
      billing_address = case when v_type = 'factura' then v_baddr end
    where id = v_id;
  end if;
  if not public.order_mark_paid(v_id, v_method, null) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Este pedido ya está cobrado: cambió en otra pantalla.');
  end if;

  -- La factura del cobro (3.1) sale ahora y no al final de la transacción:
  -- así se devuelve su número. Mismo disparador, mismas reglas.
  set constraints public.trg_orders_auto_invoice immediate;
  set constraints public.trg_orders_auto_invoice deferred;
  select i.establishment_code || '-' || i.emission_point_code || '-' || lpad(i.sequential::text, 9, '0'), i.status
    into v_number, v_status
    from public.electronic_invoices i where i.order_id = v_id and i.doc_type = '01';
  select u.message into v_pending_msg from public.uninvoiced_sales u
   where u.order_id = v_id and u.resolved_at is null;
  return jsonb_build_object('ok', true, 'order_id', v_id, 'payment_method', v_method,
    'billing_type', v_type, 'number', v_number, 'invoice_status', v_status,
    'invoice_message', v_pending_msg);
end $$;
revoke all on function public.confirm_payment(jsonb) from public, anon;
grant execute on function public.confirm_payment(jsonb) to authenticated;
comment on function public.confirm_payment(jsonb) is
  '3.3 (bloque 3): cobra un pedido pendiente con el comprobante elegido (consumidor final o con datos); si el importe de la factura (con el recargo de servicio, sri_order_invoice_amount) pasa del tope de consumidor final de la configuración vigente, exige cédula o RUC (billing_required). payments.confirm en la sucursal (el dueño pasa). Devuelve el número de la factura si salió. Desde 6.1 B, la cuenta de una reserva se cobra por su total (lo pagado con el anticipo ya entró y la caja, los libros y la factura lo descuentan) y no mientras su reserva tenga una transferencia por verificar (reservation_payment_pending).';

create or replace function public.get_charge_rule(p_order uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_branch uuid;
  v_amount numeric;
  v_total  numeric;
  v_paid   numeric;
  v_res    uuid;
begin
  if auth.uid() is null or not (public.is_admin() or public.has_permission('payments.confirm')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para registrar cobros.');
  end if;
  if p_order is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta el pedido.');
  end if;
  select branch_id, total, reservation_account_id into v_branch, v_total, v_res
    from public.orders where id = p_order;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  if not public.is_admin() and not public.has_permission('payments.confirm', v_branch) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para registrar cobros en esta sucursal.');
  end if;
  v_amount := public.sri_order_invoice_amount(p_order);
  v_paid := public.order_advance_applied(p_order);
  return jsonb_build_object('ok', true, 'order_id', p_order,
    'invoicing_on', public.is_module_enabled('module_facturacion'),
    'final_consumer_cap', public.sri_final_consumer_cap(v_branch),
    'invoice_amount', v_amount,
    'buyer_required', public.sri_buyer_required(v_branch, v_amount),
    'advance_applied', v_paid,
    'amount_due', v_total - v_paid,
    'advance_pending', v_res is not null and exists (
       select 1 from public.reservation_payments rp
         join public.reservation_accounts ra on ra.reservation_id = rp.reservation_id
        where ra.id = v_res and rp.status = 'por_verificar'));
end $$;
revoke all on function public.get_charge_rule(uuid) from public, anon;
grant execute on function public.get_charge_rule(uuid) to authenticated;
comment on function public.get_charge_rule(uuid) is
  'Revisión de P2 (3.3): para el cuadro «Cobrar» de un pedido guardado, {invoicing_on, final_consumer_cap (el de la sucursal del pedido), invoice_amount (lo que sumaría su factura, con el recargo de servicio: sri_order_invoice_amount), buyer_required}. Desde 6.1 B también advance_applied (lo que pagó el anticipo de su reserva), amount_due (lo que falta cobrar) y advance_pending (su reserva tiene una transferencia por verificar: no se cobra). El dueño o payments.confirm en esa sucursal.';

-- 17) La cuenta de la reserva de un pedido no cambia por la API ------------
-- La pone create_order al crear el pedido de una cuenta. Cambiarla (o
-- quitarla) saltaba el cobro con transferencia por verificar, el cierre y el
-- reparto del anticipo. Y una cuenta de una reserva cancelada no se reactiva.

create or replace function public.orders_action_guard()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
begin
  if current_user <> 'authenticated' then
    return new;
  end if;
  -- La marca de la semilla (y la clave de idempotencia, DR42) la pone
  -- create_order al crear el pedido; después no cambia. Antes de la exención.
  if new.client_ref is distinct from old.client_ref then
    raise exception 'La referencia del pedido no cambia después de crearlo.' using errcode = '42501';
  end if;
  -- 6.1 B: la cuenta de la reserva la pone create_order; después no cambia.
  if new.reservation_account_id is distinct from old.reservation_account_id then
    raise exception 'La cuenta de la reserva de un pedido no cambia.' using errcode = '42501';
  end if;
  if old.status = 'cancelada' and new.status is distinct from 'cancelada'
     and old.reservation_account_id is not null
     and exists (select 1 from public.reservation_accounts a
                   join public.reservations r on r.id = a.reservation_id
                  where a.id = old.reservation_account_id and r.status = 'cancelada') then
    raise exception 'Esta cuenta es de una reserva cancelada: no se reactiva.' using errcode = '42501';
  end if;
  -- La semilla de demostración (R37): el dueño fija el estado, el cobro y la
  -- fecha real de SUS pedidos sembrados en el mismo PATCH (finalPatch de
  -- lib/demo/order-payload.ts). La marca sola no basta (la manda el
  -- navegador): hace falta también la fecha nueva, que solo el dueño cambia.
  -- Un pedido con factura nunca queda exento (invariante 10 de docs/03).
  -- Revisión de P4: la exención no cancela un pedido cobrado ni devuelve
  -- dinero (la semilla solo cancela pedidos sin cobrar).
  if public.is_admin() and public.is_demo_order(old.client_ref)
     and new.created_at is distinct from old.created_at
     and not public.order_has_invoice(old.id)
     and new.payment_status is distinct from 'reembolsada'
     and (new.status is distinct from 'cancelada' or new.payment_status = 'pendiente') then
    return new;
  end if;
  -- 3.5 (P4): cancelar pide el motivo y la contraseña (cancel_order o
  -- void_order); también al dueño (R35). La columna de la cancelación no se
  -- cambia a mano.
  if new.status = 'cancelada' and old.status is distinct from 'cancelada' then
    raise exception 'Cancelar pide el motivo y la contraseña: usa «Cancelar pedido».'
      using errcode = '42501';
  end if;
  if new.cancel_kind is distinct from old.cancel_kind
     or new.cancel_reason_code is distinct from old.cancel_reason_code
     or new.cancelled_by is distinct from old.cancelled_by then
    raise exception 'La cancelación solo la registra «Cancelar pedido».'
      using errcode = '42501';
  end if;
  -- Un pedido anulado o con el dinero devuelto no se reactiva: se crea otro.
  if old.status = 'cancelada' and new.status is distinct from 'cancelada'
     and (old.cancel_kind = 'void' or old.payment_status = 'reembolsada') then
    raise exception 'Un pedido anulado o con el dinero devuelto no se reactiva: crea un pedido nuevo.'
      using errcode = '42501';
  end if;
  -- P4c: deshacer una cancelación vale los primeros 30 minutos; después el
  -- stock y las cuentas de ese rato ya se movieron: un pedido nuevo.
  if old.status = 'cancelada' and new.status is distinct from 'cancelada'
     and old.state_changed_at < now() - interval '30 minutes' then
    raise exception 'Pasaron más de 30 minutos desde que se canceló: crea un pedido nuevo.'
      using errcode = '42501';
  end if;
  -- Revisión de P4: la cocina no «des-empieza». Por la API un pedido no vuelve
  -- a «nueva» (salvo deshacer una cancelación).
  if new.status = 'nueva' and old.status not in ('nueva', 'cancelada') then
    raise exception 'Un pedido que la cocina ya empezó no vuelve a «Nueva».' using errcode = '42501';
  end if;
  if new.payment_status is distinct from old.payment_status then
    if new.payment_status = 'pagada' then
      raise exception 'El cobro se registra con «Cobrar», que pide el comprobante.' using errcode = '42501';
    elsif old.payment_status = 'pagada' and new.payment_status = 'pendiente' then
      raise exception 'Revertir un cobro va en dos pasos: la caja lo pide y un gerente lo autoriza.'
        using errcode = '42501';
    end if;
    raise exception 'El estado del cobro solo lo cambian las acciones del panel.' using errcode = '42501';
  end if;
  if new.payment_method is distinct from old.payment_method and public.order_has_invoice(old.id) then
    raise exception 'Este pedido ya tiene factura: su forma de pago ya no cambia.' using errcode = '42501';
  end if;
  return new;
end $$;
revoke all on function public.orders_action_guard() from public, anon, authenticated;
-- El disparador mira también la cuenta de la reserva (solo corre con sus columnas).
drop trigger if exists trg_orders_action_guard on public.orders;
create trigger trg_orders_action_guard
  before update of status, payment_status, payment_method, client_ref, cancel_kind,
                   cancel_reason_code, cancelled_by, reservation_account_id
  on public.orders
  for each row execute function public.orders_action_guard();


-- 16) Los comentarios ---------------------------------------------------------
comment on table public.reservations is
  '6.1 B: una reserva del local: día y hora, personas, titular, plan del anticipo (total, mitad o ninguno), estado (abierta, cerrada, cancelada), canal y si alguien del personal ya la abrió (seen_at). Solo la escriben las RPC; no se borra (R6).';
comment on table public.reservation_accounts is
  '6.1 B: las cuentas de una reserva (1 a 8), con su nombre y su orden. El pedido de una cuenta nace con su primer plato (orders.reservation_account_id).';
comment on table public.reservation_payments is
  '6.1 B: los «Pagos de la reserva»: monto, forma, comprobante, estado (por_verificar, verificado, rechazado, devuelto), quién lo registró y quién lo revisó, y el turno si fue en efectivo. Lo verificado se reparte en order_items.prepaid.';
comment on column public.order_items.preordered is
  '6.1 B: la línea se pidió al reservar (recibe parte del anticipo).';
comment on column public.order_items.prepaid is
  '6.1 B: la parte de la línea que ya pagó el anticipo de su reserva (reservation_apply_advance). Nunca más que su subtotal.';
comment on column public.electronic_invoices.payments is
  '6.1 B: las formas de pago de una factura con más de una ([{code, total}]: el anticipo de la reserva y lo cobrado en el local). Null = una sola, la de payment_code, por el total.';
comment on function public.create_order(jsonb, jsonb) is
  'Única vía pública para crear pedidos. Valida y recalcula todo en el servidor, exige el consentimiento vigente, guarda alergias solo con autorización, valida cédula/RUC, teléfono y dirección, limita intentos por IP, teléfono y en total, es idempotente por client_ref, reserva stock con locks ordenados y devuelve {ok:false, error, message} ante cualquier rechazo. Desde H11a, un pedido creado por el admin queda sin customer_id y con created_by = admin. Desde H15a acepta una ubicación de entrega opcional (module_mapa). Desde H16 el admin puede vincular un cliente frecuente con consentimiento vigente (module_clientes). Desde DR22 suma al total la tarifa de envío por distancia (o la que fija el admin) y la guarda en delivery_fee con su origen. Desde G02 pone la sucursal y el canal del pedido. Desde G03 el personal con orders.create registra pedidos en su alcance, y cobrar pide payments.confirm. Desde G05, con module_caja, cobrar en efectivo pide el turno abierto. Desde H34 cada descuento de stock es un movimiento de inventario con su costo. Desde H28 acepta por línea modifiers = [{component_id, action}] (quitar, agregar, extra) con module_personalizacion: el precio y el stock se recalculan por componente y lo que mande el cliente se ignora. Desde 1.7 el público solo paga con lo que la web ofrece para su tipo de pedido (payment_not_allowed): efectivo en la mesa, tarjeta en el local para la mesa y para llevar (card_on_site), efectivo al retirar o contra entrega solo si el dueño lo enciende (cash_on_pickup, cash_on_delivery), la reserva solo por transferencia y toda transferencia con su comprobante (receipt_required); el dueño y el personal registran cualquier forma. Desde 3.3, a consumidor final no pasa del tope de la configuración vigente (sri_final_consumer_cap, 50 USD por defecto) cuando Facturación está encendida: el público siempre y el panel cuando el pedido llega cobrado reciben billing_required. Desde la revisión de P2 se mide el importe que sumaría la factura (sri_invoice_amount: el IVA por línea y el recargo de servicio, como prepare_invoice) y solo queda fuera la semilla de demostración del dueño. Desde 3b, la tarjeta en línea (PayPhone): solo la web, en domicilio y para llevar, con card_online encendido (online_payment = true); el cobro lo confirma PayPhone. Desde 6.1 (pedido guiado): el público elige el local entre las sucursales abiertas con web_orders; la mesa no pasa del table_count de la sucursal; cada línea puede traer addons = [{menu_item_id, quantity}] de una categoría is_addon, que van como líneas hijas (parent_item_id, cantidad por la del plato, precio de la carta) y cuentan para el tope de 50; allergens = claves del enum allergen, con health_consent como allergy_notes; y un plato de una categoría reservation_only solo se vende en una reserva desde reservation_specials_min_people personas, salvo also_regular (item_not_available). Desde 6.1 B (reservas por cuentas): con el ajuste local ojo.reservation_account (solo lo ponen create_reservation y add_order_items) el pedido nace como la cuenta de una reserva: sin cobrar y en «nueva», sin contar intentos ni el tope de impagos por teléfono (se cuentan en la reserva), sin comprobante (va en los pagos de la reserva) y con el tope de consumidor final al cobrar; con ojo.reservation_preorder sus líneas quedan como pedidas al reservar. Con ojo.append_order agrega las líneas al pedido de una cuenta sin cobrar (los mismos precios, stock y reglas; sin la ventana de la reserva; si ya estaba servido vuelve a la cocina).';
