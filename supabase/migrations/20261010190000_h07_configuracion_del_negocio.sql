-- =====================================================================
-- H07 · Configuración del negocio (docs/21, bloque 3; R6, P4, DR11, DR12)
--
-- Los datos del negocio dejan de estar fijos en lib/legal.ts: viven en
-- business_profile (una fila por negocio) y business_hours, y la web los lee
-- por get_public_business_profile(). Se escriben solo por RPC de admin
-- (update_business_profile, update_payment_settings): así la validación es
-- una sola y los CHECK no llaman funciones que anon/authenticated no pueden
-- ejecutar.
--
-- DR12 (sí): nace `tenants` con una fila y current_tenant_id(); toda tabla
-- nueva lleva `tenant_id default current_tenant_id()`. Regla 13 de docs/21.
--
-- set_app_setting pasa a validar cada clave (validate_app_setting) y los
-- plazos de conservación viven en app_settings: anonymize_old_orders los lee
-- de ahí cuando no se le pasan.
--
-- Expand: solo agrega. Idempotente. La fila del negocio se inserta aquí (no
-- en seed.sql, que no llega a producción con db push) solo con los datos
-- que ya eran públicos en lib/legal.ts; razón social, RUC, correo de
-- privacidad y año de apertura se cargan desde el panel.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) tenants + current_tenant_id() (DR12)
-- ---------------------------------------------------------------------
create table if not exists public.tenants (
  id         uuid primary key default gen_random_uuid(),
  slug       text not null unique check (slug ~ '^[a-z0-9-]{2,40}$'),
  name       text not null check (char_length(name) between 1 and 120),
  created_at timestamptz not null default now()
);
alter table public.tenants enable row level security;
revoke all on public.tenants from anon;
-- El alta de negocios llega en H38; hoy nadie escribe por la API.
revoke insert, update, delete on public.tenants from authenticated;
drop policy if exists tenants_admin_select on public.tenants;
create policy tenants_admin_select on public.tenants
  for select to authenticated using ((select public.is_admin()));

insert into public.tenants (id, slug, name)
values ('00000000-0000-4000-8000-000000000001', 'ojo-del-amo', 'El Ojo del Amo')
on conflict (slug) do nothing;

-- STABLE y SECURITY DEFINER: la evalúan los DEFAULT y las policies con el rol
-- que escribe, y anon no lee `tenants`.
create or replace function public.current_tenant_id()
returns uuid
language sql stable security definer
set search_path = public
as $$
  select id from public.tenants order by created_at, id limit 1
$$;
revoke all on function public.current_tenant_id() from public;
grant execute on function public.current_tenant_id() to anon, authenticated;
comment on function public.current_tenant_id() is
  'Negocio actual (H07, DR12). Hoy hay uno solo; H37/H38 lo resuelven por sesión.';

-- ---------------------------------------------------------------------
-- 2) business_profile · una fila por negocio
-- ---------------------------------------------------------------------
create table if not exists public.business_profile (
  tenant_id       uuid primary key default public.current_tenant_id()
                  references public.tenants(id) on delete cascade,
  trade_name      text not null check (char_length(trade_name) between 1 and 120),
  legal_name      text check (legal_name is null or char_length(legal_name) between 1 and 160),
  ruc             text check (ruc is null or ruc ~ '^[0-9]{13}$'),
  address_line1   text not null check (char_length(address_line1) between 1 and 200),
  neighborhood    text check (neighborhood is null or char_length(neighborhood) <= 80),
  city            text not null check (char_length(city) between 1 and 80),
  region          text check (region is null or char_length(region) <= 80),
  country         text not null check (char_length(country) between 1 and 80),
  country_code    text not null check (country_code ~ '^[A-Z]{2}$'),
  phones          text[] not null check (cardinality(phones) between 1 and 3),
  whatsapp        text check (whatsapp is null or char_length(whatsapp) <= 30),
  privacy_email   text check (privacy_email is null or char_length(privacy_email) <= 254),
  founded_year    smallint check (founded_year is null or founded_year between 1900 and 2100),
  facebook_url    text check (facebook_url is null or (facebook_url ~ '^https://' and char_length(facebook_url) <= 300)),
  instagram_url   text check (instagram_url is null or (instagram_url ~ '^https://' and char_length(instagram_url) <= 300)),
  lat             numeric(9,6) check (lat is null or lat between -90 and 90),
  lng             numeric(9,6) check (lng is null or lng between -180 and 180),
  -- El horario solo sale en el JSON-LD de Google cuando el dueño lo confirma.
  hours_confirmed boolean not null default false,
  updated_at      timestamptz not null default now(),
  constraint business_profile_location_chk check ((lat is null) = (lng is null))
);
alter table public.business_profile enable row level security;
revoke all on public.business_profile from anon;
-- Se escribe solo por update_business_profile(): una sola validación.
revoke insert, update, delete on public.business_profile from authenticated;
drop policy if exists business_profile_admin_select on public.business_profile;
create policy business_profile_admin_select on public.business_profile
  for select to authenticated using ((select public.is_admin()));
drop trigger if exists trg_business_profile_updated on public.business_profile;
create trigger trg_business_profile_updated
  before update on public.business_profile
  for each row execute function public.set_updated_at();
comment on table public.business_profile is
  'Datos del negocio (H07). Lectura pública por get_public_business_profile(); escritura solo por update_business_profile().';

-- ---------------------------------------------------------------------
-- 3) business_hours · un registro por día (0 = domingo, como en JS)
-- ---------------------------------------------------------------------
create table if not exists public.business_hours (
  id        uuid primary key default gen_random_uuid(),
  tenant_id uuid not null default public.current_tenant_id()
            references public.tenants(id) on delete cascade,
  weekday   smallint not null check (weekday between 0 and 6),
  opens_at  time,
  closes_at time,
  closed    boolean not null default false,
  constraint business_hours_times_chk
    check (closed or (opens_at is not null and closes_at is not null)),
  unique (tenant_id, weekday)
);
alter table public.business_hours enable row level security;
revoke all on public.business_hours from anon;
revoke insert, update, delete on public.business_hours from authenticated;
drop policy if exists business_hours_admin_select on public.business_hours;
create policy business_hours_admin_select on public.business_hours
  for select to authenticated using ((select public.is_admin()));

-- ---------------------------------------------------------------------
-- 4) La fila del negocio, con lo que ya era público en lib/legal.ts
-- ---------------------------------------------------------------------
insert into public.business_profile (
  trade_name, address_line1, neighborhood, city, region, country, country_code,
  phones, whatsapp, facebook_url, instagram_url
) values (
  'El Ojo del Amo', 'Francisco del Campo Oe3-189 y Miguel Muñoz', 'Carcelén Alto',
  'Quito', 'Pichincha', 'Ecuador', 'EC',
  array['+593 98 620 4760', '096 752 4227'], '+593 98 620 4760',
  'https://www.facebook.com/p/El-Ojo-Del-Amo-Uio-61554554916061/',
  'https://instagram.com/el_ojo_del_amo'
)
on conflict (tenant_id) do nothing;

-- Horario que ya mostraba la web (lib/business-hours.ts): lunes 18–22, resto 12–22.
insert into public.business_hours (weekday, opens_at, closes_at, closed)
select d, case when d = 1 then time '18:00' else time '12:00' end, time '22:00', false
from generate_series(0, 6) as d
on conflict (tenant_id, weekday) do nothing;

-- ---------------------------------------------------------------------
-- 5) app_settings · plazos de conservación y validación por clave
-- ---------------------------------------------------------------------
insert into public.app_settings (key, value) values
  ('contact_retention_days', '90'::jsonb),
  ('billing_retention_years', '7'::jsonb)
on conflict (key) do nothing;

-- Devuelve NULL si el valor sirve para esa clave, o el mensaje del problema.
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
  end if;
  return 'Clave de configuración desconocida.';
end $$;
revoke all on function public.validate_app_setting(text, jsonb) from public, anon, authenticated;

create or replace function public.set_app_setting(p_key text, p_value jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $fn$
declare v_err text;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador cambia la configuración.');
  end if;
  if p_key is null or p_key !~ '^[a-z_]{1,60}$' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Clave de configuración no válida.');
  end if;
  v_err := public.validate_app_setting(p_key, p_value);
  if v_err is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', v_err);
  end if;
  insert into public.app_settings (key, value, updated_at)
  values (p_key, coalesce(p_value, 'null'::jsonb), now())
  on conflict (key) do update set value = excluded.value, updated_at = now();
  return jsonb_build_object('ok', true);
end $fn$;
revoke all on function public.set_app_setting(text, jsonb) from public, anon;
grant execute on function public.set_app_setting(text, jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 6) Lectura pública: lista blanca de campos (mismo patrón que get_payment_settings)
-- ---------------------------------------------------------------------
create or replace function public.get_public_business_profile()
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select jsonb_build_object(
    'trade_name', b.trade_name,
    'legal_name', b.legal_name,
    'ruc', b.ruc,
    'address', jsonb_build_object(
      'line1', b.address_line1, 'neighborhood', b.neighborhood, 'city', b.city,
      'region', b.region, 'country', b.country, 'country_code', b.country_code),
    'phones', to_jsonb(b.phones),
    'whatsapp', b.whatsapp,
    'privacy_email', b.privacy_email,
    'founded_year', b.founded_year,
    'socials', jsonb_build_object('facebook', b.facebook_url, 'instagram', b.instagram_url),
    'location', case when b.lat is not null
                     then jsonb_build_object('lat', b.lat, 'lng', b.lng) end,
    'hours_confirmed', b.hours_confirmed,
    'hours', coalesce((
      select jsonb_agg(jsonb_build_object(
        'weekday', h.weekday,
        'opens', to_char(h.opens_at, 'HH24:MI'),
        'closes', to_char(h.closes_at, 'HH24:MI'),
        'closed', h.closed) order by h.weekday)
      from public.business_hours h where h.tenant_id = b.tenant_id), '[]'::jsonb),
    'retention', jsonb_build_object(
      'contact_days', coalesce((select public.try_int(value #>> '{}')
                                  from public.app_settings where key = 'contact_retention_days'), 90),
      'billing_years', coalesce((select public.try_int(value #>> '{}')
                                   from public.app_settings where key = 'billing_retention_years'), 7)),
    'privacy_version', (select value #>> '{}' from public.app_settings where key = 'privacy_version')
  )
  from public.business_profile b
  where b.tenant_id = public.current_tenant_id();
$$;
revoke all on function public.get_public_business_profile() from public;
grant execute on function public.get_public_business_profile() to anon, authenticated;

-- ---------------------------------------------------------------------
-- 7) Escritura (solo admin): valida antes de castear, devuelve {ok,error,message}
-- ---------------------------------------------------------------------
create or replace function public.update_business_profile(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $fn$
declare
  v_tenant  uuid := public.current_tenant_id();
  v_phones  text[];
  v_ruc     text;
  v_email   text;
  v_year    int;
  v_lat     numeric;
  v_lng     numeric;
  v_fb      text;
  v_ig      text;
  v_ws      text;
  v_hours   jsonb;
  h         jsonb;
  v_weekday int;
  v_closed  boolean;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador cambia la configuración.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Los datos no tienen el formato esperado.');
  end if;

  if nullif(trim(coalesce(p->>'trade_name', '')), '') is null or char_length(p->>'trade_name') > 120 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El nombre comercial es obligatorio (máximo 120 caracteres).');
  end if;
  if nullif(trim(coalesce(p->>'address_line1', '')), '') is null or char_length(p->>'address_line1') > 200 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'La dirección es obligatoria (máximo 200 caracteres).');
  end if;
  if nullif(trim(coalesce(p->>'city', '')), '') is null or char_length(p->>'city') > 80
     or nullif(trim(coalesce(p->>'country', '')), '') is null or char_length(p->>'country') > 80
     or coalesce(p->>'country_code', '') !~ '^[A-Z]{2}$' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Ciudad, país y código de país (dos letras) son obligatorios.');
  end if;
  if char_length(coalesce(p->>'legal_name', '')) > 160
     or char_length(coalesce(p->>'neighborhood', '')) > 80
     or char_length(coalesce(p->>'region', '')) > 80 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Alguno de los textos es demasiado largo.');
  end if;

  v_ruc := nullif(trim(coalesce(p->>'ruc', '')), '');
  if v_ruc is not null and (v_ruc !~ '^[0-9]{13}$' or not public.is_valid_billing_id(v_ruc)) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El RUC debe tener 13 dígitos válidos (cédula más 001, o RUC de sociedad).');
  end if;

  if p->'phones' is null or jsonb_typeof(p->'phones') <> 'array'
     or jsonb_array_length(p->'phones') not between 1 and 3 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Indica de uno a tres teléfonos.');
  end if;
  select array_agg(trim(e)) into v_phones from jsonb_array_elements_text(p->'phones') e;
  if exists (
    select 1 from unnest(v_phones) ph
    where char_length(ph) > 30
       or char_length(regexp_replace(ph, '[^0-9]', '', 'g')) not between 7 and 15
  ) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Cada teléfono tiene de 7 a 15 dígitos.');
  end if;
  v_ws := nullif(trim(coalesce(p->>'whatsapp', '')), '');
  if v_ws is not null and (char_length(v_ws) > 30
     or char_length(regexp_replace(v_ws, '[^0-9]', '', 'g')) not between 7 and 15) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El WhatsApp tiene de 7 a 15 dígitos.');
  end if;

  v_email := nullif(trim(coalesce(p->>'privacy_email', '')), '');
  if v_email is not null and (char_length(v_email) > 254
     or v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El correo de privacidad no es válido.');
  end if;

  if nullif(trim(coalesce(p->>'founded_year', '')), '') is not null then
    v_year := public.try_int(p->>'founded_year');
    if v_year is null or v_year not between 1900 and extract(year from now())::int then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'El año de apertura no es válido.');
    end if;
  end if;

  v_fb := nullif(trim(coalesce(p->>'facebook_url', '')), '');
  v_ig := nullif(trim(coalesce(p->>'instagram_url', '')), '');
  if (v_fb is not null and (v_fb !~ '^https://' or char_length(v_fb) > 300))
     or (v_ig is not null and (v_ig !~ '^https://' or char_length(v_ig) > 300)) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Las redes van como enlaces https (máximo 300 caracteres).');
  end if;

  if nullif(trim(coalesce(p->>'lat', '')), '') is not null
     or nullif(trim(coalesce(p->>'lng', '')), '') is not null then
    v_lat := public.try_numeric(p->>'lat');
    v_lng := public.try_numeric(p->>'lng');
    if v_lat is null or v_lng is null
       or v_lat not between -90 and 90 or v_lng not between -180 and 180 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Las coordenadas no son válidas (latitud -90 a 90, longitud -180 a 180).');
    end if;
  end if;

  v_hours := p->'hours';
  if v_hours is not null and jsonb_typeof(v_hours) <> 'null' then
    if jsonb_typeof(v_hours) <> 'array' or jsonb_array_length(v_hours) <> 7 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'El horario necesita los siete días de la semana.');
    end if;
    for h in select * from jsonb_array_elements(v_hours) loop
      v_weekday := public.try_int(h->>'weekday');
      v_closed := lower(coalesce(h->>'closed', 'false')) in ('true', 't', '1');
      if v_weekday is null or v_weekday not between 0 and 6 then
        return jsonb_build_object('ok', false, 'error', 'invalid_input',
          'message', 'Día del horario no válido.');
      end if;
      if not v_closed and (coalesce(h->>'opens', '') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
                           or coalesce(h->>'closes', '') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$') then
        return jsonb_build_object('ok', false, 'error', 'invalid_input',
          'message', 'Las horas van como HH:MM (por ejemplo 12:00).');
      end if;
    end loop;
    if (select count(distinct public.try_int(e->>'weekday')) from jsonb_array_elements(v_hours) e) <> 7 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Cada día del horario va una sola vez.');
    end if;
  end if;

  insert into public.business_profile (
    tenant_id, trade_name, legal_name, ruc, address_line1, neighborhood, city, region,
    country, country_code, phones, whatsapp, privacy_email, founded_year,
    facebook_url, instagram_url, lat, lng, hours_confirmed
  ) values (
    v_tenant,
    trim(p->>'trade_name'),
    nullif(trim(coalesce(p->>'legal_name', '')), ''),
    v_ruc,
    trim(p->>'address_line1'),
    nullif(trim(coalesce(p->>'neighborhood', '')), ''),
    trim(p->>'city'),
    nullif(trim(coalesce(p->>'region', '')), ''),
    trim(p->>'country'),
    p->>'country_code',
    v_phones, v_ws, v_email, v_year, v_fb, v_ig, v_lat, v_lng,
    lower(coalesce(p->>'hours_confirmed', 'false')) in ('true', 't', '1')
  )
  on conflict (tenant_id) do update set
    trade_name = excluded.trade_name, legal_name = excluded.legal_name, ruc = excluded.ruc,
    address_line1 = excluded.address_line1, neighborhood = excluded.neighborhood,
    city = excluded.city, region = excluded.region, country = excluded.country,
    country_code = excluded.country_code, phones = excluded.phones, whatsapp = excluded.whatsapp,
    privacy_email = excluded.privacy_email, founded_year = excluded.founded_year,
    facebook_url = excluded.facebook_url, instagram_url = excluded.instagram_url,
    lat = excluded.lat, lng = excluded.lng, hours_confirmed = excluded.hours_confirmed,
    updated_at = now();

  if v_hours is not null and jsonb_typeof(v_hours) = 'array' then
    delete from public.business_hours where tenant_id = v_tenant;
    insert into public.business_hours (tenant_id, weekday, opens_at, closes_at, closed)
    select v_tenant,
           public.try_int(e->>'weekday'),
           case when lower(coalesce(e->>'closed', 'false')) in ('true', 't', '1') then null
                else (e->>'opens')::time end,
           case when lower(coalesce(e->>'closed', 'false')) in ('true', 't', '1') then null
                else (e->>'closes')::time end,
           lower(coalesce(e->>'closed', 'false')) in ('true', 't', '1')
    from jsonb_array_elements(v_hours) e;
  end if;

  return jsonb_build_object('ok', true);
exception when others then
  raise warning 'update_business_profile falló: % / %', sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error',
    'message', 'No se pudo guardar la configuración del negocio.');
end $fn$;
revoke all on function public.update_business_profile(jsonb) from public, anon;
grant execute on function public.update_business_profile(jsonb) to authenticated;

create or replace function public.update_payment_settings(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $fn$
declare
  v_holder_id text;
  v_email     text;
  v_show      boolean;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador cambia la configuración.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Los datos no tienen el formato esperado.');
  end if;
  if nullif(trim(coalesce(p->>'bank', '')), '') is null or char_length(p->>'bank') > 80
     or nullif(trim(coalesce(p->>'account_type', '')), '') is null or char_length(p->>'account_type') > 40
     or nullif(trim(coalesce(p->>'holder_name', '')), '') is null or char_length(p->>'holder_name') > 120 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Banco, tipo de cuenta y titular son obligatorios.');
  end if;
  if coalesce(p->>'account_number', '') !~ '^[0-9]{6,20}$' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El número de cuenta tiene de 6 a 20 dígitos.');
  end if;
  v_holder_id := nullif(trim(coalesce(p->>'holder_id', '')), '');
  if v_holder_id is not null and not public.is_valid_billing_id(v_holder_id) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'La cédula o RUC del titular no es válida.');
  end if;
  v_email := nullif(trim(coalesce(p->>'email', '')), '');
  if v_email is not null and (char_length(v_email) > 254
     or v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El correo de la cuenta no es válido.');
  end if;
  v_show := lower(coalesce(p->>'show_holder_id', 'true')) in ('true', 't', '1');

  insert into public.payment_settings (id, bank, account_type, account_number, holder_name, holder_id, email, show_holder_id)
  values (1, trim(p->>'bank'), trim(p->>'account_type'), p->>'account_number',
          trim(p->>'holder_name'), v_holder_id, v_email, v_show)
  on conflict (id) do update set
    bank = excluded.bank, account_type = excluded.account_type,
    account_number = excluded.account_number, holder_name = excluded.holder_name,
    holder_id = excluded.holder_id, email = excluded.email,
    show_holder_id = excluded.show_holder_id, updated_at = now();
  return jsonb_build_object('ok', true);
exception when others then
  raise warning 'update_payment_settings falló: % / %', sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error',
    'message', 'No se pudieron guardar los datos de pago.');
end $fn$;
revoke all on function public.update_payment_settings(jsonb) from public, anon;
grant execute on function public.update_payment_settings(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 8) anonymize_old_orders · los plazos salen de app_settings si no se pasan
--    (misma lógica de 20261010090000; solo cambian los parámetros)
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
  v_uid        uuid := auth.uid();
  v_ids        uuid[];
  v_billing    int := 0;
  v_receipts   int := 0;
  v_cancelled  int := 0;
  v_new_days   int;
  v_other_days int;
  v_id         uuid;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador ejecuta la política de conservación.');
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

  -- 0) Pedidos abandonados: nadie los cerró. Se cancelan (el trigger devuelve
  --    el stock y deja el evento) y así entran en la retención de abajo.
  --    Las reservas cuentan desde su fecha, no desde que se pidieron.
  v_new_days   := coalesce((select public.try_int(value #>> '{}') from public.app_settings where key = 'abandoned_new_days'), 3);
  v_other_days := coalesce((select public.try_int(value #>> '{}') from public.app_settings where key = 'abandoned_other_days'), 7);
  for v_id in
    select id from public.orders
     where anonymized_at is null
       and (
         (status = 'nueva' and payment_status = 'pendiente'
          and greatest(created_at, coalesce(reservation_at, created_at)) < now() - make_interval(days => greatest(v_new_days, 1)))
         or
         (status in ('preparando', 'motorizado', 'retirada')
          and greatest(created_at, coalesce(reservation_at, created_at)) < now() - make_interval(days => greatest(v_other_days, 1)))
       )
  loop
    begin
      update public.orders set status = 'cancelada' where id = v_id;
      v_cancelled := v_cancelled + 1;
    exception when others then
      raise warning 'anonymize_old_orders no pudo cancelar %: % / %', v_id, sqlstate, sqlerrm;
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
         format('Conservación: datos de contacto retirados a los %s días', p_contact_days);

  -- d) Facturación, pasados los años de obligación tributaria.
  update public.orders
     set customer_name = 'Cliente', billing_name = null, billing_id = null,
         billing_email = null, billing_address = null
   where billing_type = 'factura'
     and created_at < now() - make_interval(years => p_billing_years)
     and (customer_name <> 'Cliente' or billing_name is not null or billing_id is not null
          or billing_email is not null or billing_address is not null);
  get diagnostics v_billing = row_count;

  return jsonb_build_object('ok', true,
    'abandoned_cancelled', v_cancelled,
    'contact_anonymized', coalesce(array_length(v_ids, 1), 0),
    'billing_anonymized', v_billing, 'receipts_queued', v_receipts);
exception when others then
  raise warning 'anonymize_old_orders falló: % / %', sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error',
    'message', 'No se pudo ejecutar la política de conservación.');
end;
$fn$;
revoke all on function public.anonymize_old_orders(int, int) from public, anon;
grant execute on function public.anonymize_old_orders(int, int) to authenticated;
comment on function public.anonymize_old_orders(int, int) is
  'Política de conservación LOPDP: cancela los pedidos abandonados, retira el contacto a los N días (app_settings.contact_retention_days) y la facturación a los N años (billing_retention_years), encola los comprobantes. Solo admin. Sin argumentos usa los plazos de Configuración (H07).';

