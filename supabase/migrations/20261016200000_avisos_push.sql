-- =====================================================================
-- 6.9 · Los avisos con el teléfono bloqueado (Web Push), construidos apagados
-- =====================================================================
-- El seguimiento ya avisa mientras la página está abierta («Avisarme cuando
-- avance» y los sonidos de 6.7). Con esto el teléfono avisa cada cambio del
-- pedido aunque esté bloqueado: el navegador se suscribe (Web Push) desde
-- el seguimiento y la Edge Function `push-order` manda el aviso cifrado
-- (RFC 8291) y firmado (VAPID, RFC 8292), sin dependencias. En iPhone,
-- solo con la web instalada en la pantalla de inicio (iOS 16.4 o más).
-- Queda apagado: lo enciende el dueño en Configuración → Avisos cuando la
-- política nueva (9.2) lo cuente.
-- - push_vapid: la clave pública del servidor (una para la plataforma); la
--   privada, en Vault (push_vapid_private). Las genera la Edge Function a
--   pedido del dueño; nunca salen del servidor.
-- - app_settings.push_notifications = {enabled}: el interruptor del negocio;
--   se prende solo con las claves y el correo de privacidad del negocio (el
--   contacto que VAPID da a los servicios de push).
-- - push_subscriptions: cada teléfono suscrito a un pedido, con los textos
--   del aviso en su idioma (los del seguimiento). Sin acceso directo por la
--   API. Termina al cerrarse el pedido, si el servicio dice que ya no existe
--   (404 o 410), tras 5 fallas seguidas, o en la conservación mensual;
--   queda la fila sin el endpoint ni las claves (LOPDP: minimización; R6).
-- - get_push_config (público), save_push_subscription (público, con
--   límites), get_push_status (dueño), push_targets, push_result y
--   push_store_keys (solo service_role) y el disparador orders_push_notify,
--   que despierta a la Edge Function con jobs_post.
-- Idempotente: se puede correr dos veces.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) Las tablas
-- ---------------------------------------------------------------------
create table if not exists public.push_vapid (
  id         smallint primary key default 1 check (id = 1),
  -- P-256 sin comprimir (65 bytes, empieza en 0x04) en base64url: 87 caracteres.
  public_key text not null check (public_key ~ '^B[A-Za-z0-9_-]{86}$'),
  created_at timestamptz not null default now()
);
comment on table public.push_vapid is
  '6.9: la clave pública VAPID del servidor (una sola fila). La privada está en Vault (push_vapid_private). Sin acceso por la API.';
alter table public.push_vapid enable row level security;
revoke all on public.push_vapid from anon, authenticated;

create table if not exists public.push_subscriptions (
  id           uuid primary key default gen_random_uuid(),
  tenant_id    uuid not null default public.current_tenant_id()
               references public.tenants(id) on delete cascade,
  order_id     uuid not null references public.orders(id) on delete cascade,
  endpoint     text check (endpoint is null or char_length(endpoint) <= 1000),
  p256dh       text check (p256dh is null or p256dh ~ '^B[A-Za-z0-9_-]{86}$'),
  auth         text check (auth is null or auth ~ '^[A-Za-z0-9_-]{22}$'),
  -- Los textos del aviso por evento, en el idioma del teléfono.
  texts        jsonb not null default '{}'::jsonb check (jsonb_typeof(texts) = 'object'),
  created_at   timestamptz not null default now(),
  last_sent_at timestamptz,
  sent_count   integer not null default 0,
  failures     integer not null default 0,
  ended_at     timestamptz,
  end_reason   text check (end_reason is null or end_reason in ('cerrado', 'rechazado', 'fallas', 'conservacion')),
  constraint push_subscriptions_live check (
    (ended_at is null and endpoint is not null and p256dh is not null and auth is not null)
    or (ended_at is not null and endpoint is null and p256dh is null and auth is null))
);
comment on table public.push_subscriptions is
  '6.9: cada teléfono suscrito a los avisos de un pedido (Web Push). Al terminar quedan la fila y sus cuentas, sin el endpoint ni las claves. Solo por RPC.';
create unique index if not exists push_subscriptions_live_uidx
  on public.push_subscriptions (order_id, endpoint) where endpoint is not null;
create index if not exists push_subscriptions_order_idx
  on public.push_subscriptions (order_id) where ended_at is null;
alter table public.push_subscriptions enable row level security;
revoke all on public.push_subscriptions from anon, authenticated;

-- ---------------------------------------------------------------------
-- 2) Los ayudantes
-- ---------------------------------------------------------------------
-- ¿Un negocio puede mandar avisos? El interruptor, las claves y el correo
-- de privacidad (el contacto de VAPID).
create or replace function public.push_ready_for(p_tenant uuid)
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select jsonb_build_object(
    'keys', exists (select 1 from public.push_vapid),
    'contact', exists (select 1 from public.business_profile b
                        where b.tenant_id = p_tenant and nullif(btrim(coalesce(b.privacy_email, '')), '') is not null),
    -- app_settings es de toda la instalación (sin tenant_id), como los demás ajustes.
    'switched', coalesce((select (s.value->>'enabled')::boolean from public.app_settings s
                           where s.key = 'push_notifications'), false));
$$;
revoke all on function public.push_ready_for(uuid) from public, anon, authenticated;
comment on function public.push_ready_for(uuid) is
  '6.9: {keys, contact, switched} de un negocio: las claves VAPID, el correo de privacidad y el interruptor.';

create or replace function public.push_enabled_for(p_tenant uuid)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select (r->>'keys')::boolean and (r->>'contact')::boolean and (r->>'switched')::boolean
    from (select public.push_ready_for(p_tenant) as r) x;
$$;
revoke all on function public.push_enabled_for(uuid) from public, anon, authenticated;
comment on function public.push_enabled_for(uuid) is
  '6.9: true si el negocio manda avisos (interruptor, claves y contacto).';

-- Un endpoint de un servicio de push conocido (Chrome, Firefox, Safari,
-- Edge); en la pila local, también el simulado. La Edge Function solo manda
-- a estos: nada de peticiones a direcciones que elija quien se suscribe.
create or replace function public.push_endpoint_ok(p_endpoint text)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select coalesce(char_length(p_endpoint) <= 1000, false)
     and (p_endpoint ~ '^https://(fcm\.googleapis\.com|android\.googleapis\.com|updates\.push\.services\.mozilla\.com|web\.push\.apple\.com|[a-z0-9-]+\.push\.apple\.com|[a-z0-9-]+\.notify\.windows\.com)/[A-Za-z0-9_~:/%.=+?&-]+$'
          or (p_endpoint ~ '^http://kong:8000/functions/v1/push-simulado/[A-Za-z0-9_.-]+(\?b=[A-Za-z0-9_-]+)?$'
              and exists (select 1 from vault.decrypted_secrets
                           where name = 'jobs_base_url' and decrypted_secret like 'http://kong:8000/%')));
$$;
revoke all on function public.push_endpoint_ok(text) from public, anon, authenticated;
comment on function public.push_endpoint_ok(text) is
  '6.9: el endpoint es de un servicio de push conocido (o el simulado de la pila local).';

-- ---------------------------------------------------------------------
-- 3) Lo que lee la web y el panel
-- ---------------------------------------------------------------------
create or replace function public.get_push_config()
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select jsonb_build_object(
    'enabled', public.push_enabled_for(public.current_tenant_id()),
    'public_key', case when public.push_enabled_for(public.current_tenant_id())
                       then (select public_key from public.push_vapid where id = 1) end);
$$;
revoke all on function public.get_push_config() from public;
grant execute on function public.get_push_config() to anon, authenticated;
comment on function public.get_push_config() is
  '6.9: para el seguimiento: si el negocio manda avisos con el teléfono bloqueado y la clave pública VAPID para suscribirse.';

create or replace function public.get_push_status()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el dueño ve el estado de los avisos.');
  end if;
  return jsonb_build_object('ok', true)
      || public.push_ready_for(public.current_tenant_id())
      || jsonb_build_object('live', (select count(*) from public.push_subscriptions
                                      where tenant_id = public.current_tenant_id() and ended_at is null));
end $$;
revoke all on function public.get_push_status() from public, anon;
grant execute on function public.get_push_status() to authenticated;
comment on function public.get_push_status() is
  '6.9: para Configuración → Avisos (solo el dueño): {keys, contact, switched, live}.';

-- ---------------------------------------------------------------------
-- 4) Suscribirse desde el seguimiento
-- ---------------------------------------------------------------------
create or replace function public.save_push_subscription(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max_live   constant int := 3;
  c_text_max   constant int := 120;
  c_ip_hour    constant int := 20;
  c_hour_s     constant int := 3600;
  v_order      public.orders%rowtype;
  v_tenant     uuid;
  v_id         uuid;
  v_endpoint   text;
  v_texts      jsonb;
begin
  if not public.push_enabled_for(public.current_tenant_id()) then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'Los avisos con el teléfono bloqueado no están disponibles.');
  end if;
  if public.rate_limit_hit('push_ip_hour', public.client_ip(), c_ip_hour, c_hour_s) then
    return jsonb_build_object('ok', false, 'error', 'rate_limited',
      'message', 'Demasiados intentos. Espera un momento y vuelve a intentarlo.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos del aviso.');
  end if;
  v_id := public.try_uuid(p->>'order_id');
  v_endpoint := btrim(coalesce(p->>'endpoint', ''));
  v_texts := coalesce(p->'texts', '{}'::jsonb);
  if v_id is null or not public.push_endpoint_ok(v_endpoint)
     or coalesce(p->>'p256dh', '') !~ '^B[A-Za-z0-9_-]{86}$'
     or coalesce(p->>'auth', '') !~ '^[A-Za-z0-9_-]{22}$' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Este navegador no tiene un servicio de avisos que podamos usar.');
  end if;
  -- Los textos: solo los eventos del seguimiento, cada uno un texto corto.
  if jsonb_typeof(v_texts) <> 'object' or exists (
       select 1 from jsonb_each(v_texts) e
        where e.key not in ('preparing', 'on_the_way', 'ready_for_pickup', 'delivered', 'cancelled', 'paid')
           or jsonb_typeof(e.value) <> 'string'
           or char_length(btrim(e.value #>> '{}')) not between 1 and c_text_max) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Los textos del aviso no tienen la forma esperada.');
  end if;
  select * into v_order from public.orders where id = v_id for update;
  -- El negocio de un pedido es el de su sucursal (orders no tiene tenant_id).
  select b.tenant_id into v_tenant from public.branches b where b.id = v_order.branch_id;
  if not found or v_tenant is distinct from public.current_tenant_id() then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  if v_order.status in ('entregado', 'cancelada') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ese pedido ya terminó: no hay más avisos que mandar.');
  end if;
  if (select count(*) from public.push_subscriptions
       where order_id = v_id and ended_at is null and endpoint <> v_endpoint) >= c_max_live then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ese pedido ya tiene avisos en tres teléfonos.');
  end if;
  insert into public.push_subscriptions (tenant_id, order_id, endpoint, p256dh, auth, texts)
  values (v_tenant, v_id, v_endpoint, p->>'p256dh', p->>'auth', v_texts)
  on conflict (order_id, endpoint) where endpoint is not null
  do update set p256dh = excluded.p256dh, auth = excluded.auth, texts = excluded.texts, failures = 0;
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.save_push_subscription(jsonb) from public;
grant execute on function public.save_push_subscription(jsonb) to anon, authenticated;
comment on function public.save_push_subscription(jsonb) is
  '6.9: el teléfono se suscribe a los avisos de un pedido abierto ({order_id, endpoint, p256dh, auth, texts}); hasta 3 teléfonos por pedido y 20 intentos por hora y conexión.';

-- ---------------------------------------------------------------------
-- 5) Lo que usa la Edge Function `push-order` (solo service_role)
-- ---------------------------------------------------------------------
create or replace function public.push_targets(p jsonb)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_order  public.orders%rowtype;
  v_tenant uuid;
begin
  select * into v_order from public.orders where id = public.try_uuid(p->>'order_id');
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  select b.tenant_id into v_tenant from public.branches b where b.id = v_order.branch_id;
  if not public.push_enabled_for(v_tenant) then
    return jsonb_build_object('ok', true, 'enabled', false, 'subscriptions', '[]'::jsonb);
  end if;
  return jsonb_build_object(
    'ok', true, 'enabled', true,
    'title', (select b.trade_name from public.business_profile b where b.tenant_id = v_tenant),
    'subject', (select 'mailto:' || btrim(b.privacy_email) from public.business_profile b
                 where b.tenant_id = v_tenant),
    'public_key', (select public_key from public.push_vapid where id = 1),
    'private_key', (select decrypted_secret from vault.decrypted_secrets where name = 'push_vapid_private'),
    'subscriptions', coalesce((
      select jsonb_agg(jsonb_build_object('id', s.id, 'endpoint', s.endpoint, 'p256dh', s.p256dh,
                                          'auth', s.auth, 'texts', s.texts) order by s.created_at)
        from public.push_subscriptions s
       where s.order_id = v_order.id and s.ended_at is null and public.push_endpoint_ok(s.endpoint)), '[]'::jsonb));
end $$;
revoke all on function public.push_targets(jsonb) from public, anon, authenticated;
grant execute on function public.push_targets(jsonb) to service_role;
comment on function public.push_targets(jsonb) is
  '6.9: para la Edge Function push-order: si el negocio del pedido manda avisos, sus suscripciones vivas, el título, el contacto y las claves VAPID. Solo service_role.';

create or replace function public.push_result(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max_failures constant int := 5;
  v_r       jsonb;
  v_status  int;
  v_id      uuid;
begin
  if p is null or jsonb_typeof(p->'results') is distinct from 'array' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los resultados.');
  end if;
  for v_r in select * from jsonb_array_elements(p->'results') loop
    v_id := public.try_uuid(v_r->>'id');
    v_status := public.try_int(v_r->>'status');
    if v_id is null then continue; end if;
    if v_status between 200 and 299 then
      update public.push_subscriptions set last_sent_at = now(), sent_count = sent_count + 1, failures = 0
       where id = v_id and ended_at is null;
    elsif v_status in (404, 410) then
      -- El servicio dice que esa suscripción ya no existe.
      update public.push_subscriptions
         set ended_at = now(), end_reason = 'rechazado', endpoint = null, p256dh = null, auth = null
       where id = v_id and ended_at is null;
    else
      update public.push_subscriptions set failures = failures + 1 where id = v_id and ended_at is null;
      update public.push_subscriptions
         set ended_at = now(), end_reason = 'fallas', endpoint = null, p256dh = null, auth = null
       where id = v_id and ended_at is null and failures >= c_max_failures;
    end if;
  end loop;
  -- Tras el último aviso del pedido (entregado o cancelado) no queda nada que avisar.
  if coalesce((p->>'final')::boolean, false) then
    update public.push_subscriptions
       set ended_at = now(), end_reason = 'cerrado', endpoint = null, p256dh = null, auth = null
     where order_id = public.try_uuid(p->>'order_id') and ended_at is null;
  end if;
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.push_result(jsonb) from public, anon, authenticated;
grant execute on function public.push_result(jsonb) to service_role;
comment on function public.push_result(jsonb) is
  '6.9: la Edge Function anota cómo le fue a cada aviso ({order_id, final, results: [{id, status}]}): entregado, la suscripción ya no existe (404/410) o una falla más (a las 5 termina). Solo service_role.';

create or replace function public.push_store_keys(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_public text := p->>'public_key';
  v_done   int;
begin
  if coalesce(v_public, '') !~ '^B[A-Za-z0-9_-]{86}$' or coalesce(p->>'private_key', '') !~ '^[A-Za-z0-9_-]{43}$' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Las claves no tienen la forma esperada.');
  end if;
  -- Una sola vez: cambiarlas dejaría sin aviso a quien ya se suscribió.
  insert into public.push_vapid (id, public_key) values (1, v_public) on conflict (id) do nothing;
  get diagnostics v_done = row_count;
  if v_done = 0 then
    return jsonb_build_object('ok', true, 'created', false);
  end if;
  perform vault.create_secret(p->>'private_key', 'push_vapid_private',
    '6.9: la clave privada VAPID de los avisos con el teléfono bloqueado');
  return jsonb_build_object('ok', true, 'created', true);
end $$;
revoke all on function public.push_store_keys(jsonb) from public, anon, authenticated;
grant execute on function public.push_store_keys(jsonb) to service_role;
comment on function public.push_store_keys(jsonb) is
  '6.9: guarda una sola vez el par VAPID que generó la Edge Function: la pública en push_vapid y la privada en Vault. Solo service_role.';

-- ---------------------------------------------------------------------
-- 6) El despertador: cada cambio del pedido con teléfonos suscritos
-- ---------------------------------------------------------------------
create or replace function public.orders_push_notify()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  if (new.status is distinct from old.status or new.payment_status is distinct from old.payment_status)
     and exists (select 1 from public.push_subscriptions s where s.order_id = new.id and s.ended_at is null)
     and public.push_enabled_for((select b.tenant_id from public.branches b where b.id = new.branch_id)) then
    -- pg_net la manda al confirmar la transacción; si se deshace, no sale.
    perform public.jobs_post('push-order', jsonb_build_object(
      'action', 'notify', 'order_id', new.id,
      'status', new.status, 'previous_status', old.status,
      'payment_status', new.payment_status, 'previous_payment_status', old.payment_status));
  end if;
  return null;
end $$;
revoke all on function public.orders_push_notify() from public, anon, authenticated;
drop trigger if exists trg_orders_push_notify on public.orders;
create trigger trg_orders_push_notify
  after update of status, payment_status on public.orders
  for each row execute function public.orders_push_notify();

-- ---------------------------------------------------------------------
-- 7) El interruptor (validate_app_setting v16) y la conservación (v6)
-- ---------------------------------------------------------------------
create or replace function public.validate_app_setting(p_key text, p_value jsonb)
returns text
language plpgsql stable
set search_path = public
as $$
declare v text := p_value #>> '{}';
begin
  if p_key = 'rate_limits_disabled_until' then
    if p_value is null or jsonb_typeof(p_value) = 'null' or public.try_timestamptz(v) is not null then
      return null;
    end if;
    return 'rate_limits_disabled_until debe ser una fecha y hora, o null.';
  elsif p_key = 'privacy_version' then
    if v ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' and public.try_timestamptz(v) is not null then
      return null;
    end if;
    return 'privacy_version debe ser una fecha AAAA-MM-DD.';
  elsif p_key in ('abandoned_new_days', 'abandoned_other_days') then
    if public.try_int(v) between 1 and 60 then return null; end if;
    return 'Los días para cancelar un pedido abandonado van de 1 a 60.';
  elsif p_key = 'contact_retention_days' then
    if public.try_int(v) between 30 and 3650 then return null; end if;
    return 'El plazo de contacto va de 30 a 3650 días.';
  elsif p_key = 'billing_retention_years' then
    if public.try_int(v) between 1 and 20 then return null; end if;
    return 'El plazo de facturación va de 1 a 20 años.';
  elsif p_key = 'admin_mfa_required' then
    if p_value is not null and jsonb_typeof(p_value) = 'boolean' then return null; end if;
    return 'admin_mfa_required debe ser true o false.';
  elsif p_key = 'prep_window_weeks' then
    if public.try_int(v) between 2 and 26 then return null; end if;
    return 'La ventana de la sugerencia de preparación va de 2 a 26 semanas.';
  elsif p_key = 'prep_percentile' then
    if public.try_int(v) between 50 and 95 then return null; end if;
    return 'El percentil de la sugerencia de preparación va de 50 a 95.';
  elsif p_key = 'loyalty_consent_version' then
    if v ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' and public.try_timestamptz(v) is not null then
      return null;
    end if;
    return 'La versión del consentimiento debe ser una fecha AAAA-MM-DD.';
  elsif p_key = 'loyalty_window_months' then
    if public.try_int(v) between 6 and 36 then return null; end if;
    return 'La ventana del programa va de 6 a 36 meses.';
  elsif p_key = 'mkt_k_min' then
    if public.try_int(v) between 3 and 20 then return null; end if;
    return 'El umbral k (mínimo de personas para mostrar un número) va de 3 a 20.';
  elsif p_key = 'mkt_frequent_min_orders' then
    if public.try_int(v) between 2 and 50 then return null; end if;
    return 'El umbral de cliente frecuente (pedidos en el rango) va de 2 a 50.';
  elsif p_key = 'ai_weekly_budget_usd' then
    -- De 0 al máximo que fijó el dueño (ai_weekly_cap_max, docs/16 §11).
    if jsonb_typeof(p_value) = 'number'
       and public.try_numeric(v) between 0 and public.ai_weekly_cap_max() then
      return null;
    end if;
    return 'El tope semanal de la IA va de 0 a 1,50 dólares.';
  elsif p_key = 'ai_monthly_budget_usd' then
    -- Fila 1.8: de 0 al máximo que fijó el dueño (ai_monthly_cap_max, docs/16 §11).
    if jsonb_typeof(p_value) = 'number'
       and public.try_numeric(v) between 0 and public.ai_monthly_cap_max() then
      return null;
    end if;
    return 'El tope mensual de la IA va de 0 a 6 dólares.';
  elsif p_key = 'purchase_lead_days' then
    if public.try_int(v) between 1 and 30 then return null; end if;
    return 'El plazo de reposición va de 1 a 30 días.';
  elsif p_key = 'purchase_safety_days' then
    if public.try_int(v) between 0 and 30 then return null; end if;
    return 'El margen de seguridad va de 0 a 30 días.';
  elsif p_key = 'driver_retention_days' then
    if public.try_int(v) between 7 and 365 then return null; end if;
    return 'El plazo de los motorizados desactivados va de 7 a 365 días.';
  elsif p_key = 'delivery_message_template' then
    -- Solo los marcadores conocidos; nada de cédula, alergias ni factura.
    if jsonb_typeof(p_value) = 'string' and char_length(v) between 10 and 500
       and regexp_replace(v, '[{](codigo|direccion|referencia|mapa|monto|pago)[}]', '', 'g') !~ '[{}]' then
      return null;
    end if;
    return 'El mensaje va de 10 a 500 caracteres y solo usa {codigo}, {direccion}, {referencia}, {mapa}, {monto} y {pago}.';
  elsif p_key = 'delivery_fee_tiers' then
    return public.delivery_fee_tiers_error(p_value);
  elsif p_key = 'staff_mfa_required' then
    if p_value is not null and jsonb_typeof(p_value) = 'boolean' then return null; end if;
    return 'staff_mfa_required debe ser true o false.';
  elsif p_key in ('cash_default_float', 'cash_approval_threshold', 'cash_difference_threshold') then
    if jsonb_typeof(p_value) = 'number' and public.try_numeric(v) between 0 and 10000 then return null; end if;
    return 'Los montos de la caja van de 0 a 10 000 dólares.';
  elsif p_key = 'cash_alert_count' then
    if jsonb_typeof(p_value) = 'number' and public.try_int(v) between 1 and 50 then return null; end if;
    return 'La alerta de caja se dispara desde 1 hasta 50 casos.';
  elsif p_key = 'cash_alert_days' then
    if jsonb_typeof(p_value) = 'number' and public.try_int(v) between 1 and 90 then return null; end if;
    return 'La ventana de la alerta de caja va de 1 a 90 días.';
  elsif p_key = 'delivery_fee_beyond' then
    if v in ('whatsapp', 'reject') then return null; end if;
    return 'Fuera del último tramo: «whatsapp» (se acuerda por WhatsApp) o «reject» (no se entrega).';
  elsif p_key = 'ai_notify_email' then
    -- Vacío = sin aviso. Un solo correo del equipo (D37: nada de listas).
    if p_value is null or jsonb_typeof(p_value) = 'null'
       or (jsonb_typeof(p_value) = 'string' and (v = '' or (char_length(v) <= 254 and v ~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'))) then
      return null;
    end if;
    return 'El correo de avisos de la IA debe ser una dirección válida, o vacío para no avisar.';
  elsif p_key = 'order_sounds' then
    -- 6.8: {tones: {<evento>: <tono>}, voice: true|false}. Los eventos son los
    -- del seguimiento (SOUND_EVENTS de lib/order-sounds-pure.ts, que una
    -- prueba compara con esta lista); el tono es un id corto de la lista de
    -- fábrica, y uno que la web no conoce suena con el de fábrica.
    if jsonb_typeof(p_value) = 'object'
       and (p_value - array['tones', 'voice']) = '{}'::jsonb
       and (not p_value ? 'voice' or jsonb_typeof(p_value->'voice') = 'boolean')
       and (not p_value ? 'tones' or (
             jsonb_typeof(p_value->'tones') = 'object'
             and not exists (
               select 1 from jsonb_each(p_value->'tones') e
                where e.key not in ('preparing', 'on_the_way', 'ready_for_pickup', 'delivered', 'cancelled', 'paid')
                   or jsonb_typeof(e.value) <> 'string'
                   or (e.value #>> '{}') !~ '^[a-z_]{2,20}$'))) then
      return null;
    end if;
    return 'Los avisos del pedido llevan un tono de la lista por estado y la voz encendida o apagada.';
  elsif p_key = 'push_notifications' then
    -- 6.9: {enabled: true|false}. Se prende solo con las claves VAPID y el
    -- correo de privacidad del negocio (el contacto que VAPID da a los
    -- servicios de push). Solo la llama set_app_setting (security definer).
    if jsonb_typeof(p_value) = 'object' and (p_value - 'enabled') = '{}'::jsonb
       and jsonb_typeof(p_value->'enabled') = 'boolean' then
      if (p_value->>'enabled')::boolean
         and not (public.push_ready_for(public.current_tenant_id())->>'keys')::boolean then
        return 'Primero prepara los avisos (sus claves) en Configuración → Avisos.';
      end if;
      if (p_value->>'enabled')::boolean
         and not (public.push_ready_for(public.current_tenant_id())->>'contact')::boolean then
        return 'Falta el correo de privacidad del negocio (Configuración → Negocio): es el contacto que los avisos dan a Google, Apple y Mozilla.';
      end if;
      return null;
    end if;
    return 'Los avisos con el teléfono bloqueado llevan {enabled: true o false}.';
  end if;
  return 'Clave de configuración desconocida.';
end $$;
revoke all on function public.validate_app_setting(text, jsonb) from public, anon, authenticated;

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
comment on function public.run_scheduled_retention(text, int, int) is
  'Política de conservación sin sesión (H08): la llama el job retention-monthly de pg_cron y, con admin, anonymize_old_orders. Deja una fila en retention_runs. Desde 8.2 también anonimiza lo vencido de RRHH (hr_anonymize_expired) en su propio bloque.';

comment on function public.run_scheduled_retention(text, int, int) is
  'Política de conservación sin sesión (H08): la llama el job retention-monthly de pg_cron y, con admin, anonymize_old_orders. Deja una fila en retention_runs. Desde 8.2 también anonimiza lo vencido de RRHH (hr_anonymize_expired) en su propio bloque; desde 6.9 termina las suscripciones a los avisos que quedaron vivas.';
