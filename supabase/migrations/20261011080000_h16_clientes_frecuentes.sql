-- =====================================================================
-- H16 · Clientes frecuentes: registro y consentimiento (docs/21 H16, R7)
-- Expand: dos tablas, una columna, funciones nuevas y versiones nuevas de
-- create_order, export_my_data, delete_my_account, anonymize_old_orders y
-- validate_app_setting. Idempotente y no destructiva. Todo detrás de
-- module_clientes (H14), que sigue APAGADO hasta H18 (política v2).
--
-- Modelo (H14, docs/31, docs/32; DR19 y DR23 con la recomendación):
-- 1) customer_consents: solo se agregan filas. Titular (cuenta web o
--    miembro del local), finalidad (cliente_frecuente | contacto_promociones),
--    versión del texto, granted_at con la hora del servidor, withdrawn_at,
--    canal (web | local) y recorded_by. Un trigger impide cambiar cualquier
--    columna salvo withdrawn_at, una sola vez y solo desde la RPC de retiro,
--    e impide borrar o editar directo. Solo pasan las cascadas de la base
--    (borrar la cuenta o el miembro; recorded_by a null si se borra el admin).
-- 2) loyalty_members: miembros del programa en el local. La cédula del
--    programa NO se guarda en claro: HMAC-SHA256 con una clave que vive en
--    Supabase Vault (se genera en la base, nunca en el repo) y los últimos
--    3 dígitos para mostrarla enmascarada. Nunca se cruza con billing_id ni
--    con profiles.cedula.
-- 3) orders.loyalty_member_id: create_order lo acepta solo del admin, con el
--    módulo encendido y con el consentimiento cliente_frecuente vigente; si
--    no, lo ignora (sin consentimiento no se vincula nada).
-- 4) Plazo (DR23): loyalty_window_months (24). unlink_old_loyalty desvincula
--    los pedidos más viejos que la ventana; la llaman anonymize_old_orders y
--    el job diario loyalty-unlink-daily. Retirar el consentimiento
--    cliente_frecuente desvincula al momento.
-- 5) Derechos: export_my_data incluye los consentimientos de la cuenta;
--    delete_my_account los borra con la cuenta (cascada). Retirar siempre se
--    puede, aunque el módulo esté apagado.
-- 6) Registro web: las dos casillas opcionales viajan en los metadatos del
--    signUp; strip_auth_user_metadata las quita de Auth y handle_new_user
--    las convierte en consentimientos (solo con module_clientes encendido).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 0) Configuración: versión del texto, ventana y umbral k (Configuración → Marketing)
-- ---------------------------------------------------------------------
insert into public.app_settings (key, value) values ('loyalty_consent_version', '"2026-10-11"'::jsonb)
  on conflict (key) do nothing;
insert into public.app_settings (key, value) values ('loyalty_window_months', '24'::jsonb)
  on conflict (key) do nothing;
insert into public.app_settings (key, value) values ('mkt_k_min', '3'::jsonb)
  on conflict (key) do nothing;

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
  end if;
  return 'Clave de configuración desconocida.';
end $$;
revoke all on function public.validate_app_setting(text, jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 1) Clave HMAC en Vault y la función que la usa (interna)
-- ---------------------------------------------------------------------
do $$
begin
  if not exists (select 1 from vault.secrets where name = 'loyalty_hmac_key') then
    perform vault.create_secret(
      encode(extensions.gen_random_bytes(32), 'hex'),
      'loyalty_hmac_key',
      'Clave HMAC de la cédula del programa de clientes frecuentes (H16). No sale de la base.');
  end if;
end $$;

create or replace function public.loyalty_cedula_hmac(p_cedula text)
returns text
language sql stable security definer
set search_path = public, extensions
as $$
  select encode(extensions.hmac(p_cedula,
    (select decrypted_secret from vault.decrypted_secrets where name = 'loyalty_hmac_key'),
    'sha256'), 'hex');
$$;
revoke all on function public.loyalty_cedula_hmac(text) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 2) loyalty_members · miembros del programa registrados en el local
-- ---------------------------------------------------------------------
create table if not exists public.loyalty_members (
  id           uuid primary key default gen_random_uuid(),
  tenant_id    uuid not null default public.current_tenant_id()
               references public.tenants(id) on delete cascade,
  name         text not null check (char_length(name) between 1 and 120),
  cedula_hmac  text not null check (cedula_hmac ~ '^[0-9a-f]{64}$'),
  cedula_last3 text not null check (cedula_last3 ~ '^[0-9]{3}$'),
  recorded_by  uuid references auth.users(id) on delete set null,
  created_at   timestamptz not null default now(),
  withdrawn_at timestamptz,
  constraint loyalty_members_cedula_key unique (tenant_id, cedula_hmac)
);
alter table public.loyalty_members enable row level security;
revoke all on public.loyalty_members from anon;
revoke insert, update, delete on public.loyalty_members from authenticated;
drop policy if exists loyalty_members_admin_select on public.loyalty_members;
create policy loyalty_members_admin_select on public.loyalty_members
  for select to authenticated using ((select public.is_admin()));
comment on table public.loyalty_members is
  'Programa de clientes frecuentes en el local (H16): nombre, HMAC de la cédula del programa (clave en Vault) y últimos 3 dígitos. Nunca se cruza con billing_id. Solo el admin lee; se escribe por RPC.';

-- ---------------------------------------------------------------------
-- 3) customer_consents · consentimientos por finalidad (solo se agregan filas)
-- ---------------------------------------------------------------------
create table if not exists public.customer_consents (
  id           bigint generated always as identity primary key,
  tenant_id    uuid not null default public.current_tenant_id()
               references public.tenants(id) on delete cascade,
  profile_id   uuid references public.profiles(id) on delete cascade,
  member_id    uuid references public.loyalty_members(id) on delete cascade,
  purpose      text not null check (purpose in ('cliente_frecuente', 'contacto_promociones')),
  text_version text not null check (text_version ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'),
  granted_at   timestamptz not null default now(),
  withdrawn_at timestamptz,
  channel      text not null check (channel in ('web', 'local')),
  recorded_by  uuid references auth.users(id) on delete set null,
  constraint customer_consents_subject check ((profile_id is null) <> (member_id is null)),
  constraint customer_consents_withdrawn check (withdrawn_at is null or withdrawn_at >= granted_at)
);
create unique index if not exists customer_consents_profile_active
  on public.customer_consents (profile_id, purpose) where withdrawn_at is null and profile_id is not null;
create unique index if not exists customer_consents_member_active
  on public.customer_consents (member_id, purpose) where withdrawn_at is null and member_id is not null;
create index if not exists customer_consents_profile_idx on public.customer_consents (profile_id);
create index if not exists customer_consents_member_idx on public.customer_consents (member_id);
create index if not exists customer_consents_tenant_idx on public.customer_consents (tenant_id);
alter table public.customer_consents enable row level security;
revoke all on public.customer_consents from anon;
revoke insert, update, delete on public.customer_consents from authenticated;
drop policy if exists customer_consents_owner_select on public.customer_consents;
create policy customer_consents_owner_select on public.customer_consents
  for select to authenticated using (profile_id = (select auth.uid()));
drop policy if exists customer_consents_admin_select on public.customer_consents;
create policy customer_consents_admin_select on public.customer_consents
  for select to authenticated using ((select public.is_admin()));
comment on table public.customer_consents is
  'Consentimientos opcionales por finalidad (H16): solo se agregan filas; withdrawn_at se fija una vez por la RPC de retiro; solo se borran en cascada con la cuenta o el miembro.';

create or replace function public.customer_consents_guard()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  -- pg_trigger_depth() > 1: la orden viene de una cascada de la base (se
  -- borra la cuenta, el miembro o el admin que registró), no de un DELETE o
  -- UPDATE directo sobre esta tabla.
  if tg_op = 'DELETE' then
    if pg_trigger_depth() > 1 then
      return old;
    end if;
    raise exception 'Los consentimientos no se borran (solo se retiran).' using errcode = 'P0001';
  end if;
  if pg_trigger_depth() > 1 and new.recorded_by is null and old.recorded_by is not null
     and new.withdrawn_at is not distinct from old.withdrawn_at
     and new.profile_id is not distinct from old.profile_id
     and new.member_id is not distinct from old.member_id then
    return new;
  end if;
  if coalesce(current_setting('app.consent_withdraw', true), '') <> 'on' then
    raise exception 'Un consentimiento solo se retira con su RPC.' using errcode = 'P0001';
  end if;
  if old.withdrawn_at is not null then
    raise exception 'Ese consentimiento ya se retiró.' using errcode = 'P0001';
  end if;
  if new.withdrawn_at is null
     or new.id <> old.id
     or new.tenant_id is distinct from old.tenant_id
     or new.profile_id is distinct from old.profile_id
     or new.member_id is distinct from old.member_id
     or new.purpose <> old.purpose
     or new.text_version <> old.text_version
     or new.granted_at <> old.granted_at
     or new.channel <> old.channel
     or new.recorded_by is distinct from old.recorded_by then
    raise exception 'Solo se puede fijar la fecha de retiro.' using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke all on function public.customer_consents_guard() from public, anon, authenticated;
drop trigger if exists trg_customer_consents_guard on public.customer_consents;
create trigger trg_customer_consents_guard
  before update or delete on public.customer_consents
  for each row execute function public.customer_consents_guard();

-- ---------------------------------------------------------------------
-- 4) orders.loyalty_member_id
-- ---------------------------------------------------------------------
alter table public.orders add column if not exists loyalty_member_id uuid
  references public.loyalty_members(id) on delete set null;
create index if not exists orders_loyalty_member_idx on public.orders (loyalty_member_id)
  where loyalty_member_id is not null;

-- ---------------------------------------------------------------------
-- 5) unlink_old_loyalty · interna: plazo de 24 meses (DR23)
-- ---------------------------------------------------------------------
create or replace function public.unlink_old_loyalty()
returns integer
language plpgsql security definer
set search_path = public
as $$
declare
  v_months int;
  v_n      int;
begin
  select public.try_int(value #>> '{}') into v_months
  from public.app_settings where key = 'loyalty_window_months';
  v_months := coalesce(v_months, 24);
  update public.orders set loyalty_member_id = null
   where loyalty_member_id is not null
     and created_at < now() - make_interval(months => v_months);
  get diagnostics v_n = row_count;
  return v_n;
end $$;
revoke all on function public.unlink_old_loyalty() from public, anon, authenticated;

do $$
begin
  perform cron.unschedule(jobid) from cron.job where jobname = 'loyalty-unlink-daily';
  -- 03:45 de Ecuador (pg_cron trabaja en UTC).
  perform cron.schedule('loyalty-unlink-daily', '45 8 * * *',
    $job$select public.unlink_old_loyalty()$job$);
exception when others then
  raise warning 'No se pudo programar loyalty-unlink-daily: % / %', sqlstate, sqlerrm;
end $$;

-- ---------------------------------------------------------------------
-- 6) Consentimiento desde la cuenta web: dar y retirar por finalidad
-- ---------------------------------------------------------------------
create or replace function public.set_my_consent(p_purpose text, p_granted boolean)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_uid     uuid := auth.uid();
  v_version text;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Debes iniciar sesión.');
  end if;
  if p_purpose is null or p_purpose not in ('cliente_frecuente', 'contacto_promociones') or p_granted is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige qué autorizas o retiras.');
  end if;
  -- Dar exige el módulo encendido; retirar se puede siempre (derecho del titular).
  if p_granted and not public.is_module_enabled('module_clientes') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'El programa de clientes frecuentes todavía no está disponible.');
  end if;
  if p_granted then
    if not exists (select 1 from public.customer_consents
                   where profile_id = v_uid and purpose = p_purpose and withdrawn_at is null) then
      select value #>> '{}' into v_version from public.app_settings where key = 'loyalty_consent_version';
      insert into public.customer_consents (profile_id, purpose, text_version, channel, recorded_by)
      values (v_uid, p_purpose, v_version, 'web', v_uid);
    end if;
  else
    perform set_config('app.consent_withdraw', 'on', true);
    update public.customer_consents set withdrawn_at = now()
     where profile_id = v_uid and purpose = p_purpose and withdrawn_at is null;
    perform set_config('app.consent_withdraw', 'off', true);
  end if;
  return jsonb_build_object('ok', true, 'purpose', p_purpose, 'granted', p_granted);
end $$;
revoke all on function public.set_my_consent(text, boolean) from public, anon;
grant execute on function public.set_my_consent(text, boolean) to authenticated;

-- ---------------------------------------------------------------------
-- 7) Programa en el local (admin): registrar, buscar y retirar
-- ---------------------------------------------------------------------
create or replace function public.register_loyalty_member(
  p_name text, p_cedula text, p_promotions boolean, p_form_signed boolean
)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_name    text := nullif(trim(coalesce(p_name, '')), '');
  v_cedula  text := regexp_replace(coalesce(p_cedula, ''), '[^0-9]', '', 'g');
  v_hmac    text;
  v_member  uuid;
  v_version text;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador registra clientes frecuentes.');
  end if;
  if not public.is_module_enabled('module_clientes') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'El programa de clientes frecuentes todavía no está disponible.');
  end if;
  if v_name is null or char_length(v_name) > 120 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe el nombre del cliente (máx. 120).');
  end if;
  if not public.is_valid_cedula(v_cedula) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'La cédula no es válida. Revisa los 10 dígitos.');
  end if;
  if p_form_signed is distinct from true then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El cliente tiene que firmar el formulario de consentimiento antes de registrarlo.');
  end if;
  v_hmac := public.loyalty_cedula_hmac(v_cedula);
  select value #>> '{}' into v_version from public.app_settings where key = 'loyalty_consent_version';

  select id into v_member from public.loyalty_members
   where tenant_id = public.current_tenant_id() and cedula_hmac = v_hmac;
  if v_member is null then
    insert into public.loyalty_members (name, cedula_hmac, cedula_last3, recorded_by)
    values (v_name, v_hmac, right(v_cedula, 3), auth.uid())
    returning id into v_member;
  else
    update public.loyalty_members set name = v_name, withdrawn_at = null where id = v_member;
  end if;

  if not exists (select 1 from public.customer_consents
                 where member_id = v_member and purpose = 'cliente_frecuente' and withdrawn_at is null) then
    insert into public.customer_consents (member_id, purpose, text_version, channel, recorded_by)
    values (v_member, 'cliente_frecuente', v_version, 'local', auth.uid());
  end if;
  if p_promotions and not exists (select 1 from public.customer_consents
                 where member_id = v_member and purpose = 'contacto_promociones' and withdrawn_at is null) then
    insert into public.customer_consents (member_id, purpose, text_version, channel, recorded_by)
    values (v_member, 'contacto_promociones', v_version, 'local', auth.uid());
  end if;
  return jsonb_build_object('ok', true, 'member',
    jsonb_build_object('id', v_member, 'name', v_name, 'cedula', '*******' || right(v_cedula, 3),
      'promotions', exists (select 1 from public.customer_consents c
                            where c.member_id = v_member and c.purpose = 'contacto_promociones'
                              and c.withdrawn_at is null)));
end $$;
revoke all on function public.register_loyalty_member(text, text, boolean, boolean) from public, anon;
grant execute on function public.register_loyalty_member(text, text, boolean, boolean) to authenticated;

create or replace function public.find_loyalty_member(p_cedula text)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_cedula text := regexp_replace(coalesce(p_cedula, ''), '[^0-9]', '', 'g');
  v_row    record;
begin
  -- Sin chequeo de módulo: con el módulo apagado el admin igual tiene que
  -- poder encontrar a un miembro para retirarle el consentimiento.
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador busca clientes frecuentes.');
  end if;
  if not public.is_valid_cedula(v_cedula) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'La cédula no es válida. Revisa los 10 dígitos.');
  end if;
  select m.id, m.name, m.cedula_last3 into v_row
  from public.loyalty_members m
  where m.tenant_id = public.current_tenant_id()
    and m.cedula_hmac = public.loyalty_cedula_hmac(v_cedula)
    and m.withdrawn_at is null
    and exists (select 1 from public.customer_consents c
                where c.member_id = m.id and c.purpose = 'cliente_frecuente' and c.withdrawn_at is null);
  if not found then
    return jsonb_build_object('ok', true, 'member', null);
  end if;
  return jsonb_build_object('ok', true, 'member',
    jsonb_build_object('id', v_row.id, 'name', v_row.name, 'cedula', '*******' || v_row.cedula_last3,
      'promotions', exists (select 1 from public.customer_consents c
                            where c.member_id = v_row.id and c.purpose = 'contacto_promociones'
                              and c.withdrawn_at is null)));
end $$;
revoke all on function public.find_loyalty_member(text) from public, anon;
grant execute on function public.find_loyalty_member(text) to authenticated;

create or replace function public.withdraw_member_consent(p_member_id uuid, p_purpose text)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador retira consentimientos del local.');
  end if;
  if p_member_id is null or p_purpose is null
     or p_purpose not in ('cliente_frecuente', 'contacto_promociones') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Finalidad no válida.');
  end if;
  if not exists (select 1 from public.loyalty_members
                 where id = p_member_id and tenant_id = public.current_tenant_id()) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese cliente frecuente no existe.');
  end if;
  perform set_config('app.consent_withdraw', 'on', true);
  update public.customer_consents set withdrawn_at = now()
   where member_id = p_member_id and purpose = p_purpose and withdrawn_at is null;
  perform set_config('app.consent_withdraw', 'off', true);
  if p_purpose = 'cliente_frecuente' then
    -- Retirar el programa desvincula al momento: deja de aparecer.
    update public.loyalty_members set withdrawn_at = now() where id = p_member_id and withdrawn_at is null;
    update public.orders set loyalty_member_id = null where loyalty_member_id = p_member_id;
  end if;
  return jsonb_build_object('ok', true, 'purpose', p_purpose);
end $$;
revoke all on function public.withdraw_member_consent(uuid, text) from public, anon;
grant execute on function public.withdraw_member_consent(uuid, text) to authenticated;

-- ---------------------------------------------------------------------
-- 8) create_order · versión H06b + H11a + H15a + H16 (vínculo opcional)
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
  -- H16 · cliente frecuente del local (opcional, detrás de module_clientes)
  v_loyalty      uuid;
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
    case when v_allergy is not null then now() end,
    v_loyalty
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
  'Única vía pública para crear pedidos. Valida y recalcula todo en el servidor, exige el consentimiento vigente, guarda alergias solo con autorización, valida cédula/RUC, teléfono y dirección, limita intentos por IP, teléfono y en total, es idempotente por client_ref, reserva stock con locks ordenados y devuelve {ok:false, error, message} ante cualquier rechazo. Desde H11a, un pedido creado por el admin queda sin customer_id y con created_by = admin. Desde H15a acepta una ubicación de entrega opcional (module_mapa). Desde H16 el admin puede vincular un cliente frecuente con consentimiento vigente (module_clientes).';

-- ---------------------------------------------------------------------
-- 9) Derechos: export_my_data y delete_my_account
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
    ), '[]'::jsonb),
    -- H16: los consentimientos opcionales de la cuenta, con su historia.
    'consents', coalesce((
      select jsonb_agg(to_jsonb(c) - 'tenant_id' order by c.granted_at)
      from public.customer_consents c where c.profile_id = auth.uid()
    ), '[]'::jsonb)
  ) end;
$$;

revoke all on function public.export_my_data() from public, anon;
grant execute on function public.export_my_data() to authenticated;

-- delete_my_account no cambia: al borrar auth.users, el perfil y sus
-- consentimientos se van en cascada (el guardián deja pasar la cascada).

-- ---------------------------------------------------------------------
-- 9b) Registro web: las casillas opcionales del signUp
-- ---------------------------------------------------------------------
create or replace function public.strip_auth_user_metadata()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  if new.raw_user_meta_data is not null
     and new.raw_user_meta_data ?| array['phone', 'cedula', 'loyalty_optin', 'promotions_optin'] then
    if tg_op = 'INSERT' then
      -- handle_new_user (AFTER INSERT) lee de aquí el teléfono, la cédula y
      -- las casillas opcionales de H16.
      perform set_config('ojo.signup_meta', new.raw_user_meta_data::text, true);
    end if;
    new.raw_user_meta_data := new.raw_user_meta_data
      - 'phone' - 'cedula' - 'loyalty_optin' - 'promotions_optin';
  end if;
  return new;
exception when others then
  raise warning 'strip_auth_user_metadata no pudo limpiar %: % / %', new.id, sqlstate, sqlerrm;
  return new;
end $$;
revoke all on function public.strip_auth_user_metadata() from public, anon, authenticated;

create or replace function public.handle_new_user()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare
  v_meta    jsonb;
  v_consent text;
  v_version text;
begin
  begin
    v_meta := coalesce(nullif(current_setting('ojo.signup_meta', true), '')::jsonb, new.raw_user_meta_data);
  exception when others then
    v_meta := new.raw_user_meta_data;
  end;
  v_meta := coalesce(v_meta, '{}'::jsonb);
  v_consent := v_meta->>'consent_version';
  if v_consent !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then
    v_consent := null;
  end if;
  -- Permiso temporal para que el guardián de perfiles deje pasar este insert.
  perform set_config('ojo.bypass_profile_guard', '1', true);
  begin
    insert into public.profiles (id, email, full_name, phone, cedula, role, consent_version, consent_at)
    values (
      new.id,
      new.email,
      left(coalesce(v_meta->>'full_name', ''), 120),
      left(v_meta->>'phone', 30),
      case when public.is_valid_cedula(v_meta->>'cedula') then v_meta->>'cedula' end,
      'cliente'::public.profile_role,
      v_consent,
      case when v_consent is not null then now() end
    );
  exception
    when unique_violation then null;
    when others then
      raise warning 'handle_new_user falló para %: % / %', new.id, sqlstate, sqlerrm;
  end;
  -- H16: casillas opcionales del registro (sin marcar por defecto). Solo con
  -- module_clientes encendido y solo si el perfil existe; un fallo aquí no
  -- impide crear la cuenta.
  begin
    if public.is_module_enabled('module_clientes')
       and exists (select 1 from public.profiles where id = new.id) then
      select value #>> '{}' into v_version from public.app_settings where key = 'loyalty_consent_version';
      if v_meta->>'loyalty_optin' = 'true' then
        insert into public.customer_consents (profile_id, purpose, text_version, channel, recorded_by)
        values (new.id, 'cliente_frecuente', v_version, 'web', new.id) on conflict do nothing;
      end if;
      if v_meta->>'promotions_optin' = 'true' then
        insert into public.customer_consents (profile_id, purpose, text_version, channel, recorded_by)
        values (new.id, 'contacto_promociones', v_version, 'web', new.id) on conflict do nothing;
      end if;
    end if;
  exception when others then
    raise warning 'handle_new_user no pudo guardar los consentimientos de %: % / %', new.id, sqlstate, sqlerrm;
  end;
  return new;
end $$;
revoke all on function public.handle_new_user() from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 10) anonymize_old_orders · también aplica el plazo del programa (DR23)
-- ---------------------------------------------------------------------
create or replace function public.anonymize_old_orders(
  p_contact_days  int default null,
  p_billing_years int default null
)
returns jsonb
language plpgsql security definer
set search_path = public
as $fn$
declare
  v_result jsonb;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador ejecuta la política de conservación.');
  end if;
  v_result := public.run_scheduled_retention('manual', p_contact_days, p_billing_years);
  if coalesce((v_result->>'ok')::boolean, false) then
    v_result := v_result || jsonb_build_object('loyalty_unlinked', public.unlink_old_loyalty());
  end if;
  return v_result;
end;
$fn$;
revoke all on function public.anonymize_old_orders(int, int) from public, anon;
grant execute on function public.anonymize_old_orders(int, int) to authenticated;
