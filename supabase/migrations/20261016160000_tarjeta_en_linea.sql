-- =====================================================================
-- 3b.1 · Tarjeta en línea con PayPhone (construida apagada)
-- =====================================================================
-- Plan del dueño, bloque 3b: el cliente paga con tarjeta en la página de
-- PayPhone (domicilio y para llevar; nunca reserva ni mesa). A PayPhone solo
-- van el monto y un número opaco; el pago lo confirma el servidor con
-- PayPhone antes de marcar «pagado» (docs/39 §10). Nada se enciende: hace
-- falta guardar las claves de PayPhone (Integraciones) y prender el
-- interruptor (Configuración → Pagos), y eso espera al dueño (9.3).
-- - payment_settings.card_online, que solo se prende con las claves.
-- - orders.online_payment (lo pone create_order; nadie lo cambia por la API).
-- - online_payments: cada intento de pago, con lo que respondió PayPhone.
-- - create_order v17 acepta la tarjeta en línea; confirm_payment v2 no deja
--   «cobrarla» a mano; online_payment_prepare/confirm/voided (solo
--   service_role) los usa la Edge Function `payphone`.
-- - La tarea de vencidos anula a los 20 minutos un pedido en línea sin pagar.
-- - track_orders_v2 v3: el seguimiento sabe si se paga en línea y cómo va.
-- Idempotente: se puede correr dos veces.
-- =====================================================================

-- 1) La integración «payphone»: el token (en Vault) y el id de la tienda.
alter table public.integration_secrets drop constraint if exists integration_secrets_provider_check;
alter table public.integration_secrets
  add constraint integration_secrets_provider_check
  check (provider in ('anthropic', 'email', 'youtube', 'meta', 'payphone'));

create or replace function public.integration_input_error(p_provider text, p_value text, p_config jsonb)
returns text
language plpgsql immutable
set search_path = ''
as $$
declare
  v_mode   text := coalesce(p_config->>'mode', '');
  v_sender text := coalesce(p_config->>'sender', '');
  v_host   text := coalesce(p_config->>'host', '');
  v_port   text := coalesce(p_config->>'port', '');
begin
  if p_provider = 'anthropic' then
    if coalesce(p_value, '') !~ '^sk-ant-[A-Za-z0-9_-]{20,250}$' then
      return 'La clave de la IA empieza con «sk-ant-»: cópiala completa desde la consola de Anthropic.';
    end if;
    return null;
  end if;
  if p_provider = 'youtube' then
    if coalesce(p_value, '') !~ '^AIza[0-9A-Za-z_-]{35}$' then
      return 'La clave de la API de YouTube empieza con «AIza» y tiene 39 caracteres: cópiala desde Google Cloud.';
    end if;
    return null;
  end if;
  if p_provider = 'meta' then
    if coalesce(p_config->>'ig_user_id', '') !~ '^[0-9]{5,30}$' then
      return 'Escribe el ID numérico de tu cuenta de Instagram de negocio (lo da la app de Meta).';
    end if;
    -- (los cuantificadores de Postgres llegan a 255: el largo se mira aparte)
    if char_length(coalesce(p_value, '')) not between 30 and 600 or p_value !~ '^[A-Za-z0-9_-]+$' then
      return 'Pega el token de acceso de Meta completo (de larga duración).';
    end if;
    return null;
  end if;
  if p_provider = 'payphone' then
    -- 3b: el token de PayPhone Developer (largo, sin espacios) y el id de la tienda.
    if char_length(coalesce(p_value, '')) not between 40 and 2000 or p_value !~ '^[A-Za-z0-9._-]+$' then
      return 'Pega el token de PayPhone completo (PayPhone Developer → Credenciales).';
    end if;
    if coalesce(p_config->>'store_id', '') !~ '^[A-Za-z0-9-]{8,64}$' then
      return 'Escribe el id de la tienda (Store ID) que da PayPhone Developer.';
    end if;
    return null;
  end if;
  if p_provider <> 'email' then
    return 'Integración no válida.';
  end if;
  if v_sender !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' or char_length(v_sender) > 254 then
    return 'Escribe el correo desde el que salen los mensajes.';
  end if;
  if v_mode = 'resend' then
    if coalesce(p_value, '') !~ '^re_[A-Za-z0-9_-]{10,250}$' then
      return 'La clave de Resend empieza con «re_»: cópiala completa desde su panel.';
    end if;
    return null;
  end if;
  if v_mode = 'smtp' then
    if v_host !~ '^[A-Za-z0-9]([A-Za-z0-9.-]{0,251}[A-Za-z0-9])?$' or v_port !~ '^[0-9]{1,5}$'
       or v_port::int not between 1 and 65535 then
      return 'Revisa el servidor y el puerto del correo (Gmail: smtp.gmail.com, 465).';
    end if;
    if coalesce(p_value, '') !~ '^[^[:space:]]{8,128}$' then
      return 'Pega la contraseña de aplicación completa (Gmail da 16 letras).';
    end if;
    return null;
  end if;
  return 'Elige cómo sale el correo: tu correo (SMTP) o un dominio propio (Resend).';
end $$;
revoke all on function public.integration_input_error(text, text, jsonb) from public, anon, authenticated;

create or replace function public.store_integration_secret(
  p_provider text, p_value text, p_config jsonb, p_check jsonb, p_actor uuid
)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_error  text := public.integration_input_error(p_provider, p_value, coalesce(p_config, '{}'::jsonb));
  v_old    public.integration_secrets%rowtype;
  v_id     uuid;
  v_config jsonb;
begin
  if v_error is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', v_error);
  end if;
  -- Solo los datos conocidos, sin espacios de más.
  v_config := case when p_provider = 'email' then jsonb_strip_nulls(jsonb_build_object(
      'mode', p_config->>'mode', 'sender', lower(btrim(p_config->>'sender')),
      'host', case when p_config->>'mode' = 'smtp' then lower(btrim(p_config->>'host')) end,
      'port', case when p_config->>'mode' = 'smtp' then (p_config->>'port')::int end))
    when p_provider = 'meta' then jsonb_build_object('ig_user_id', btrim(p_config->>'ig_user_id'))
    when p_provider = 'payphone' then jsonb_build_object('store_id', btrim(p_config->>'store_id'))
    else '{}'::jsonb end;
  select * into v_old from public.integration_secrets
   where tenant_id = public.current_tenant_id() and provider = p_provider;
  v_id := vault.create_secret(p_value, 'integration_' || p_provider || '_' || gen_random_uuid(),
                              'Clave de ' || p_provider || ' (Configuración → Integraciones)');
  insert into public.integration_secrets (provider, secret_id, last4, config, check_ok, check_note, checked_at, set_by)
  values (p_provider, v_id, right(p_value, 4), v_config, (p_check->>'ok')::boolean,
          left(p_check->>'note', 300), now(), p_actor)
  on conflict (tenant_id, provider) do update set
    secret_id = excluded.secret_id, last4 = excluded.last4, config = excluded.config,
    check_ok = excluded.check_ok, check_note = excluded.check_note, checked_at = excluded.checked_at,
    set_at = now(), set_by = excluded.set_by;
  -- Reemplazar borra el secreto anterior en la misma transacción.
  if v_old.secret_id is not null then
    delete from vault.secrets where id = v_old.secret_id;
  end if;
  insert into public.audit_log (actor, action, target_type, target_id, detail)
  values (p_actor, 'integration.secret_set', 'integration', p_provider,
          jsonb_build_object('mode', v_config->>'mode', 'connected', (p_check->>'ok')::boolean));
  return jsonb_build_object('ok', true, 'last4', right(p_value, 4));
end $$;
revoke all on function public.store_integration_secret(text, text, jsonb, jsonb, uuid) from public, anon, authenticated;
grant execute on function public.store_integration_secret(text, text, jsonb, jsonb, uuid) to service_role;

-- 2) El interruptor de Configuración → Pagos: apagado, y solo se prende con las
--    claves de PayPhone guardadas (también por PATCH: lo cuida el disparador).
alter table public.payment_settings add column if not exists card_online boolean not null default false;
comment on column public.payment_settings.card_online is
  '3b: la tarjeta en línea (PayPhone) en domicilio y para llevar. Solo se prende con la integración payphone guardada.';

create or replace function public.payment_settings_card_online_guard()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  if new.card_online and (tg_op = 'INSERT' or not coalesce(old.card_online, false))
     and not exists (select 1 from public.integration_secrets s
                      where s.tenant_id = public.current_tenant_id() and s.provider = 'payphone') then
    raise exception 'Primero guarda las claves de PayPhone en Configuración → Integraciones.'
      using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke all on function public.payment_settings_card_online_guard() from public, anon, authenticated;
drop trigger if exists trg_payment_settings_card_online on public.payment_settings;
create trigger trg_payment_settings_card_online
  before insert or update of card_online on public.payment_settings
  for each row execute function public.payment_settings_card_online_guard();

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
    'final_consumer_cap', public.sri_final_consumer_cap(public.default_branch_id()))
  from (select 1) as one
  left join public.payment_settings ps on ps.id = 1;
$$;
revoke all on function public.get_payment_options() from public;
grant execute on function public.get_payment_options() to anon, authenticated;
comment on function public.get_payment_options() is
  '1.7: formas de pago que la web ofrece al público ({card_on_site, cash_on_pickup, cash_on_delivery}; desde 3b, card_online: el interruptor y las claves de PayPhone); sin fila, los valores por defecto. 3.3: también invoicing_on (Facturación encendida) y final_consumer_cap (el tope de consumidor final de la sucursal principal, la de la web y la de «Nueva orden»), para pedir los datos del comprador antes de cobrar. El cuadro «Cobrar» de un pedido guardado usa get_charge_rule (el tope de su sucursal y el importe de su factura).';

create or replace function public.update_payment_options(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $fn$
declare
  v_keys constant text[] := array['card_on_site', 'cash_on_pickup', 'cash_on_delivery', 'card_online'];
  v_key  text;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador cambia la configuración.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' or p = '{}'::jsonb then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Indica qué forma de pago quieres cambiar.');
  end if;
  for v_key in select jsonb_object_keys(p) loop
    if not (v_key = any (v_keys)) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Esa forma de pago no se puede configurar.');
    end if;
    -- p->>clave da 'true' o 'false' tanto para el booleano JSON como para
    -- el texto; cualquier otra cosa (número, null, «sí») se rechaza.
    if coalesce(p->>v_key, '') not in ('true', 'false') then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Cada forma de pago se enciende o se apaga (true o false).');
    end if;
  end loop;
  if not exists (select 1 from public.payment_settings where id = 1) then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', 'Primero guarda los datos de la cuenta bancaria.');
  end if;

  -- 3b: la tarjeta en línea se prende solo con las claves de PayPhone.
  if p->>'card_online' = 'true' and not exists (
       select 1 from public.integration_secrets s
        where s.tenant_id = public.current_tenant_id() and s.provider = 'payphone') then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', 'Primero guarda las claves de PayPhone en Configuración → Integraciones.');
  end if;

  update public.payment_settings
     set card_on_site     = case when p ? 'card_on_site'
                                 then (p->>'card_on_site')::boolean else card_on_site end,
         cash_on_pickup   = case when p ? 'cash_on_pickup'
                                 then (p->>'cash_on_pickup')::boolean else cash_on_pickup end,
         cash_on_delivery = case when p ? 'cash_on_delivery'
                                 then (p->>'cash_on_delivery')::boolean else cash_on_delivery end,
         card_online      = case when p ? 'card_online'
                                 then (p->>'card_online')::boolean else card_online end
   where id = 1;
  -- Devuelve lo que quedó guardado, para que el panel lo muestre tal cual.
  return jsonb_build_object('ok', true) || public.get_payment_options();
exception when others then
  raise warning 'update_payment_options falló: % / %', sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error',
    'message', 'No se pudieron guardar las formas de pago.');
end $fn$;
revoke all on function public.update_payment_options(jsonb) from public, anon;
grant execute on function public.update_payment_options(jsonb) to authenticated;
comment on function public.update_payment_options(jsonb) is
  '1.7: el dueño enciende o apaga card_on_site, cash_on_pickup, cash_on_delivery y, desde 3b, card_online (con las claves de PayPhone) (solo las claves que lleguen); exige la fila de la cuenta (not_configured).';

-- La bitácora anota también el interruptor nuevo (config.payment_option_switched).
create or replace function public.audit_payment_settings()
returns trigger
language plpgsql
security definer
set search_path = public
as $fn$
declare
  c_switches constant text[] := array['card_on_site', 'cash_on_pickup', 'cash_on_delivery', 'card_online'];
  v_key text;
begin
  if tg_op = 'INSERT' then
    perform public.log_audit('config.payment_updated', 'payment_settings', null, '{}'::jsonb);
    return null;
  end if;
  if (to_jsonb(new) - c_switches - 'updated_at'::text)
     is distinct from (to_jsonb(old) - c_switches - 'updated_at'::text) then
    perform public.log_audit('config.payment_updated', 'payment_settings', null, '{}'::jsonb);
  end if;
  foreach v_key in array c_switches loop
    if (to_jsonb(new) -> v_key) is distinct from (to_jsonb(old) -> v_key) then
      perform public.log_audit('config.payment_option_switched', 'payment_option', v_key,
        jsonb_build_object('enabled', to_jsonb(new) -> v_key));
    end if;
  end loop;
  return null;
end $fn$;
revoke all on function public.audit_payment_settings() from public, anon, authenticated;

-- 3) El pedido sabe que se paga en línea; nadie lo cambia por la API (F-47).
alter table public.orders add column if not exists online_payment boolean not null default false;
comment on column public.orders.online_payment is
  '3b: el cliente eligió pagar con tarjeta en línea (PayPhone). Lo pone create_order; el cobro lo confirma PayPhone, no la caja.';

create or replace function public.orders_amounts_guard()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
begin
  if current_user = 'authenticated'
     and (new.subtotal is distinct from old.subtotal
          or new.total is distinct from old.total
          or new.delivery_fee is distinct from old.delivery_fee
          or new.delivery_fee_source is distinct from old.delivery_fee_source
          or new.online_payment is distinct from old.online_payment) then
    raise exception 'Los montos del pedido los calcula la base: no se cambian a mano.'
      using errcode = '42501';
  end if;
  return new;
end $$;
revoke all on function public.orders_amounts_guard() from public, anon, authenticated;
comment on function public.orders_amounts_guard() is
  'F-47: rechaza por la API (rol authenticated, también el dueño) los cambios de orders.subtotal, total, delivery_fee, delivery_fee_source y, desde 3b, online_payment; los calculan las RPC.';
drop trigger if exists trg_orders_amounts_guard on public.orders;
create trigger trg_orders_amounts_guard
  before update of subtotal, total, delivery_fee, delivery_fee_source, online_payment on public.orders
  for each row execute function public.orders_amounts_guard();

-- 4) Cada intento de pago en línea, con lo que respondió PayPhone (R6: nada se borra).
create table if not exists public.online_payments (
  id                 uuid primary key default gen_random_uuid(),
  tenant_id          uuid not null default public.current_tenant_id()
                     references public.tenants(id) on delete cascade,
  order_id           uuid not null references public.orders(id) on delete cascade,
  provider           text not null default 'payphone' check (provider in ('payphone')),
  client_tx_id       text not null unique check (client_tx_id ~ '^[a-z0-9-]{8,50}$'),
  amount_cents       int not null check (amount_cents > 0),
  status             text not null default 'preparado'
                     check (status in ('preparado', 'reemplazado', 'aprobado', 'cancelado', 'anulado', 'error')),
  provider_tx_id     bigint,
  authorization_code text check (char_length(authorization_code) <= 40),
  card_brand         text check (char_length(card_brand) <= 40),
  card_type          text check (char_length(card_type) <= 40),
  last_digits        text check (last_digits ~ '^[0-9]{2,4}$'),
  message            text check (char_length(message) <= 300),
  created_at         timestamptz not null default now(),
  confirmed_at       timestamptz,
  voided_at          timestamptz
);
comment on table public.online_payments is
  '3b: cada intento de pago con tarjeta en línea (PayPhone) de un pedido: el número opaco que va a PayPhone (client_tx_id), el monto en centavos y lo que respondió. La escriben solo online_payment_prepare, online_payment_confirm y online_payment_voided.';
create index if not exists online_payments_order_idx on public.online_payments (order_id, created_at desc);
alter table public.online_payments enable row level security;
revoke all on public.online_payments from anon;
revoke insert, update, delete, truncate on public.online_payments from authenticated;
-- La ve quien ve el pedido (la subconsulta pasa por la RLS de orders).
drop policy if exists online_payments_viewer_select on public.online_payments;
create policy online_payments_viewer_select on public.online_payments
  for select to authenticated
  using ((select public.is_admin())
         or exists (select 1 from public.orders o where o.id = online_payments.order_id));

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
  -- 3b: la tarjeta en línea (PayPhone) se marca aparte, y solo con «tarjeta».
  v_online := coalesce(p_order->>'online_payment', 'false') = 'true';
  if v_online and v_payment <> 'tarjeta' then
    return jsonb_build_object('ok', false, 'error', 'invalid_payment_method',
      'message', 'El pago en línea es con tarjeta.');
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
  -- 3b: la tarjeta en línea la paga el cliente en PayPhone; el panel no la usa.
  if v_online and v_is_admin then
    return jsonb_build_object('ok', false, 'error', 'payment_not_allowed',
      'message', 'La tarjeta en línea es solo para los pedidos de la web.');
  end if;
  if not v_is_admin then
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
    consent_version, consent_at, allergy_notes, health_consent_at, loyalty_member_id,
    online_payment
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
    v_loyalty,
    v_online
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
comment on function public.create_order(jsonb, jsonb) is
  'Única vía pública para crear pedidos. Valida y recalcula todo en el servidor, exige el consentimiento vigente, guarda alergias solo con autorización, valida cédula/RUC, teléfono y dirección, limita intentos por IP, teléfono y en total, es idempotente por client_ref, reserva stock con locks ordenados y devuelve {ok:false, error, message} ante cualquier rechazo. Desde H11a, un pedido creado por el admin queda sin customer_id y con created_by = admin. Desde H15a acepta una ubicación de entrega opcional (module_mapa). Desde H16 el admin puede vincular un cliente frecuente con consentimiento vigente (module_clientes). Desde DR22 suma al total la tarifa de envío por distancia (o la que fija el admin) y la guarda en delivery_fee con su origen. Desde G02 pone la sucursal y el canal del pedido. Desde G03 el personal con orders.create registra pedidos en su alcance, y cobrar pide payments.confirm. Desde G05, con module_caja, cobrar en efectivo pide el turno abierto. Desde H34 cada descuento de stock es un movimiento de inventario con su costo. Desde H28 acepta por línea modifiers = [{component_id, action}] (quitar, agregar, extra) con module_personalizacion: el precio y el stock se recalculan por componente y lo que mande el cliente se ignora. Desde 1.7 el público solo paga con lo que la web ofrece para su tipo de pedido (payment_not_allowed): efectivo en la mesa, tarjeta en el local para la mesa y para llevar (card_on_site), efectivo al retirar o contra entrega solo si el dueño lo enciende (cash_on_pickup, cash_on_delivery), la reserva solo por transferencia y toda transferencia con su comprobante (receipt_required); el dueño y el personal registran cualquier forma. Desde 3.3, a consumidor final no pasa del tope de la configuración vigente (sri_final_consumer_cap, 50 USD por defecto) cuando Facturación está encendida: el público siempre y el panel cuando el pedido llega cobrado reciben billing_required. Desde la revisión de P2 se mide el importe que sumaría la factura (sri_invoice_amount: el IVA por línea y el recargo de servicio, como prepare_invoice) y solo queda fuera la semilla de demostración del dueño. Desde 3b, la tarjeta en línea (PayPhone): solo la web, en domicilio y para llevar, con card_online encendido (online_payment = true); el cobro lo confirma PayPhone.';
revoke all on function public.create_order(jsonb, jsonb) from public;
grant execute on function public.create_order(jsonb, jsonb) to anon, authenticated;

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
  '3.3 (bloque 3): cobra un pedido pendiente con el comprobante elegido (consumidor final o con datos); si el importe de la factura (con el recargo de servicio, sri_order_invoice_amount) pasa del tope de consumidor final de la configuración vigente, exige cédula o RUC (billing_required). payments.confirm en la sucursal (el dueño pasa). Devuelve el número de la factura si salió.';

-- 7) Las funciones del pago en línea. Solo service_role: las llama la Edge
--    Function `payphone`, que habla con PayPhone con el token de Vault.

-- Prepara un intento: valida que el pedido es de quien lo paga (su client_ref,
-- que solo conoce el navegador que lo creó), que se paga en línea, que sigue
-- pendiente y que la tarjeta en línea está encendida. Devuelve el número
-- opaco y los montos en centavos como los pide PayPhone (la base gravada y el
-- IVA salen de order_tax_lines, como la factura; el resto va sin IVA).
create or replace function public.online_payment_prepare(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_cents constant int := 100;
  v_id    uuid := public.try_uuid(p->>'order_id');
  v_ref   uuid := public.try_uuid(p->>'client_ref');
  v_order public.orders%rowtype;
  v_total int;
  v_with  int;
  v_tax   int;
  v_tx    text;
begin
  if v_id is null or v_ref is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta el pedido.');
  end if;
  select * into v_order from public.orders where id = v_id for update;
  -- Un pedido ajeno responde igual que uno que no existe.
  if not found or v_order.client_ref is distinct from v_ref then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'No encontramos ese pedido.');
  end if;
  if not v_order.online_payment or v_order.status = 'cancelada' or v_order.payment_status <> 'pendiente' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', case
      when v_order.payment_status = 'pagada' then 'Este pedido ya está pagado.'
      when v_order.status = 'cancelada' then 'Este pedido se canceló: haz uno nuevo.'
      else 'Este pedido no se paga con tarjeta en línea.' end);
  end if;
  if (public.get_payment_options()->>'card_online') is distinct from 'true' then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'El pago con tarjeta en línea no está disponible ahora. Llama al local para pagar de otra forma.');
  end if;
  v_total := round(v_order.total * c_cents)::int;
  select round(coalesce(sum(t.base) filter (where t.rate > 0), 0) * c_cents)::int,
         round(coalesce(sum(t.tax), 0) * c_cents)::int
    into v_with, v_tax
    from public.order_tax_lines(v_order.id, (now() at time zone 'America/Guayaquil')::date) t;
  -- PayPhone pide que las partes sumen el total; si no cuadraran, todo va sin IVA.
  if v_with + v_tax > v_total then
    v_with := 0;
    v_tax := 0;
  end if;
  -- Cada intento lleva un número nuevo (PayPhone no repite); el anterior sin terminar queda reemplazado.
  update public.online_payments set status = 'reemplazado', message = 'Hubo otro intento de pago.'
   where order_id = v_order.id and status = 'preparado';
  v_tx := 'oda-' || replace(gen_random_uuid()::text, '-', '');
  insert into public.online_payments (order_id, client_tx_id, amount_cents)
  values (v_order.id, v_tx, v_total);
  return jsonb_build_object('ok', true, 'order_id', v_order.id, 'client_tx_id', v_tx,
    'amount', v_total, 'amount_with_tax', v_with, 'tax', v_tax,
    'amount_without_tax', v_total - v_with - v_tax,
    'reference', 'Pedido #' || upper(right(v_order.id::text, 6)));
end $$;
revoke all on function public.online_payment_prepare(jsonb) from public, anon, authenticated;
grant execute on function public.online_payment_prepare(jsonb) to service_role;
comment on function public.online_payment_prepare(jsonb) is
  '3b: prepara un intento de pago en línea de un pedido (con su client_ref): el número opaco y los montos en centavos para PayPhone. Solo service_role (Edge Function payphone).';

-- Registra lo que respondió PayPhone al confirmar. Aprobado y con el monto
-- exacto: el pedido queda cobrado con order_mark_paid (la factura y el SRI,
-- como cualquier cobro). Si el monto no cuadra o el pedido ya no se podía
-- cobrar, devuelve needs_reverse para que la Edge Function lo anule en
-- PayPhone. Confirmar dos veces devuelve lo mismo.
create or replace function public.online_payment_confirm(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_approved constant int := 3;
  c_ref_max  constant int := 120;
  v_tx     text := left(btrim(coalesce(p->>'client_tx_id', '')), 50);
  v_pay    public.online_payments%rowtype;
  v_status int := public.try_int(p->>'status_code');
  v_amount int := public.try_int(p->>'amount');
  v_ptx    bigint := case when p->>'transaction_id' ~ '^[0-9]{1,18}$' then (p->>'transaction_id')::bigint end;
  v_auth   text := left(nullif(btrim(coalesce(p->>'authorization_code', '')), ''), 40);
  v_brand  text := left(nullif(btrim(coalesce(p->>'card_brand', '')), ''), 40);
  v_type   text := left(nullif(btrim(coalesce(p->>'card_type', '')), ''), 40);
  v_last   text := case when p->>'last_digits' ~ '^[0-9]{2,4}$' then p->>'last_digits' end;
begin
  select * into v_pay from public.online_payments where client_tx_id = v_tx for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'No encontramos ese pago.');
  end if;
  if v_pay.status <> 'preparado' then
    return jsonb_build_object('ok', v_pay.status = 'aprobado', 'status', v_pay.status,
      'order_id', v_pay.order_id, 'repeated', true);
  end if;
  if v_status is distinct from c_approved then
    update public.online_payments
       set status = 'cancelado', provider_tx_id = v_ptx, confirmed_at = now(),
           message = left(coalesce(nullif(btrim(coalesce(p->>'message', '')), ''), 'El pago no se completó.'), 300)
     where id = v_pay.id;
    return jsonb_build_object('ok', false, 'error', 'payment_cancelled', 'status', 'cancelado',
      'order_id', v_pay.order_id, 'message', 'El pago no se completó. Puedes intentarlo otra vez.');
  end if;
  if v_amount is distinct from v_pay.amount_cents or upper(coalesce(p->>'currency', 'USD')) <> 'USD' then
    update public.online_payments
       set status = 'error', provider_tx_id = v_ptx, confirmed_at = now(),
           message = 'El monto aprobado no coincide con el del pedido: se anula el pago.'
     where id = v_pay.id;
    return jsonb_build_object('ok', false, 'error', 'amount_mismatch', 'needs_reverse', true,
      'order_id', v_pay.order_id, 'message', 'El monto del pago no coincide con el del pedido: lo anulamos.');
  end if;
  update public.online_payments
     set status = 'aprobado', provider_tx_id = v_ptx, authorization_code = v_auth,
         card_brand = v_brand, card_type = v_type, last_digits = v_last, confirmed_at = now(), message = null
   where id = v_pay.id;
  if not public.order_mark_paid(v_pay.order_id, 'tarjeta',
       left(concat_ws(' · ', 'PayPhone ' || v_ptx, 'aut. ' || v_auth, v_brand, '••' || v_last), c_ref_max)) then
    update public.online_payments
       set status = 'error', message = 'El pedido ya no se podía cobrar (se canceló): se anula el pago.'
     where id = v_pay.id;
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'needs_reverse', true,
      'order_id', v_pay.order_id, 'message', 'Tu pedido se canceló mientras pagabas: anulamos el pago.');
  end if;
  return jsonb_build_object('ok', true, 'status', 'aprobado', 'order_id', v_pay.order_id);
end $$;
revoke all on function public.online_payment_confirm(jsonb) from public, anon, authenticated;
grant execute on function public.online_payment_confirm(jsonb) to service_role;
comment on function public.online_payment_confirm(jsonb) is
  '3b: registra la confirmación de PayPhone de un intento (aprobado con el monto exacto → el pedido queda cobrado con order_mark_paid; cancelado; o needs_reverse si el monto no cuadra o el pedido ya no se cobra). Idempotente. Solo service_role.';

-- Lo que pasó al anular un pago en PayPhone (needs_reverse o, en 3b.3, una
-- devolución autorizada el mismo día).
create or replace function public.online_payment_voided(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_tx text := left(btrim(coalesce(p->>'client_tx_id', '')), 50);
  v_ok boolean := coalesce(p->>'ok', 'false') = 'true';
  v_id uuid;
begin
  update public.online_payments
     set status = case when v_ok then 'anulado' else status end,
         voided_at = case when v_ok then now() else voided_at end,
         message = left(case when v_ok then 'Anulado en PayPhone.'
                             else 'No se pudo anular en PayPhone: ' || coalesce(p->>'message', 'sin respuesta') end, 300)
   where client_tx_id = v_tx and status in ('aprobado', 'error')
  returning id into v_id;
  if v_id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'No encontramos ese pago.');
  end if;
  return jsonb_build_object('ok', true, 'voided', v_ok);
end $$;
revoke all on function public.online_payment_voided(jsonb) from public, anon, authenticated;
grant execute on function public.online_payment_voided(jsonb) to service_role;
comment on function public.online_payment_voided(jsonb) is
  '3b: anota si PayPhone anuló un pago (anulado) o no (queda con el motivo). Solo service_role.';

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
begin
  for v_id, v_online in
    select id, online_payment from public.orders
     where status = 'nueva' and payment_status = 'pendiente' and anonymized_at is null
       -- Revisión de P4: una transferencia con comprobante ya pagó aunque nadie
       -- la haya verificado (eso es de 6.4); y un pedido reactivado cuenta
       -- desde su último cambio de estado.
       and payment_receipt_url is null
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
  perform set_config('ojo.order_reason', '', true);
  perform set_config('ojo.order_reason_note', '', true);
  return v_count;
end $$;
comment on function public.cancel_expired_unpaid() is
  '4.2: cancela los pedidos nuevos sin pagar que pasaron el plazo de Configuración → Datos (abandoned_new_days; las reservas cuentan desde su fecha), con el motivo payment_not_received; desde 3b, un pedido con tarjeta en línea sin pagar a los 20 minutos. La corren la tarea unpaid-expiry (cada 15 minutos) y la conservación mensual.';
revoke all on function public.cancel_expired_unpaid() from public, anon, authenticated;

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
comment on function public.track_orders_v2(uuid[]) is
  'Seguimiento público por enlace: {ok:true, orders:[…]} con solo campos seguros, o {ok:false, error:rate_limited}. Reemplaza a track_orders (H06b).';
revoke all on function public.track_orders_v2(uuid[]) from public;
grant execute on function public.track_orders_v2(uuid[]) to anon, authenticated;
