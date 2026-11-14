-- =====================================================================
-- F-164 (B9.3, auditoría final parte 3, SRI): los cambios críticos del
-- emisor piden la reautenticación fuerte y el motivo (S15).
--
-- S15 (docs/00) decía que no faltaba ningún caso, pero sin reautenticarse
-- el dueño (o quien tuviera su sesión abierta) podía:
-- - pasar la facturación a producción (enable_sri_production: la lista de
--   control la marca quien llama);
-- - cambiar el RUC y la razón social del emisor desde Configuración →
--   Negocio (update_business_profile, que los copia a la entidad legal por
--   sync_default_legal_entity);
-- - cambiar en el emisor el nombre comercial, la dirección de la matriz,
--   contribuyente especial, agente de retención y el código de pago con
--   tarjeta, que salen en cada factura (save_sri_issuer cuidaba solo 4
--   campos y su bitácora quedaba en {});
-- - quitar la firma electrónica (remove_signing_certificate).
--
-- Ahora los cuatro piden recent_strong_auth() y el motivo (reauth_required
-- si falta) y dejan en la bitácora el antes, el después y el motivo. El RUC
-- y la razón social del negocio, solo cuando cambian (la primera vez que se
-- llenan, no). remove_signing_certificate suma p_reason: se quita la firma
-- de un argumento para que no quede una sobrecarga.
--
-- Idempotente y no destructiva.
-- =====================================================================

create or replace function public.save_sri_issuer(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_reason_min constant int := 3;
  c_reason_max constant int := 300;
  v_entity  uuid := coalesce(public.try_uuid(p->>'legal_entity_id'),
                             (select id from public.legal_entities
                               where tenant_id = public.current_tenant_id() and is_default));
  v_env     int := coalesce(public.try_int(p->>'environment'), 1);
  v_pct     numeric := coalesce(public.try_numeric(p->>'service_charge_pct'), 0);
  v_cap     numeric := coalesce(public.try_numeric(p->>'final_consumer_cap'), 50);
  v_days    int := coalesce(public.try_int(p->>'cert_warning_days'), 30);
  v_addr    text := btrim(coalesce(p->>'head_office_address', ''));
  v_luaf    date := public.try_date(p->>'luaf_until');
  v_reason  text := btrim(coalesce(p->>'reason', ''));
  v_tourism boolean;
  v_old     public.sri_issuer_settings%rowtype;
  v_legal   boolean;
  v_doc     boolean;
  v_new     jsonb;
  v_before  jsonb;
  v_diff    jsonb := '{}'::jsonb;
  k         text;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño configura la facturación.');
  end if;
  if not exists (select 1 from public.legal_entities where id = v_entity and tenant_id = public.current_tenant_id()) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa entidad legal no existe.');
  end if;
  if v_env = 2 then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Producción se habilita con la lista de control de H27, con el dueño y el contador.');
  end if;
  if v_env <> 1 or v_pct not between 0 and 10 or v_cap <= 0 or v_cap > 10000
     or v_days not between 1 and 120 or char_length(v_addr) not between 1 and 300
     or coalesce(p->>'card_payment_code', '19') not in ('16', '19')
     or (nullif(btrim(coalesce(p->>'provider_ruc', '')), '') !~ '^[0-9]{13}$')
     or (nullif(btrim(coalesce(p->>'special_taxpayer', '')), '') !~ '^[0-9]{1,13}$')
     or (nullif(btrim(coalesce(p->>'withholding_agent', '')), '') !~ '^[1-9][0-9]{0,7}$')
     or char_length(coalesce(p->>'trade_name', '')) > 300
     or coalesce(jsonb_typeof(p->'tourism_registry'), 'null') not in ('boolean', 'null') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Revisa la dirección de la matriz, los porcentajes, el tope y los números de resolución.');
  end if;
  v_tourism := coalesce(case when jsonb_typeof(p->'tourism_registry') = 'boolean'
                             then (p->>'tourism_registry')::boolean end, false);
  select * into v_old from public.sri_issuer_settings where legal_entity_id = v_entity for update;
  -- 2.5 (SA-2): con catastro (y licencia vigente) la factura usa la tarifa
  -- turística; sin fila, el emisor no tenía catastro. B9.1 (S15): el recargo
  -- de servicio y el tope de consumidor final también cambian lo que se
  -- factura (sin fila, los de fábrica: 0 % y 50 USD).
  v_legal := v_tourism is distinct from coalesce(v_old.tourism_registry, false)
             or v_luaf is distinct from v_old.luaf_until
             or round(v_pct, 2) is distinct from coalesce(v_old.service_charge_pct, 0)
             or round(v_cap, 2) is distinct from coalesce(v_old.final_consumer_cap, 50);
  -- F-164: lo que sale en cada factura también (sin fila, aún no hay emisor:
  -- la primera vez no se pide).
  v_new := jsonb_build_object(
    'trade_name', nullif(btrim(coalesce(p->>'trade_name', '')), ''),
    'head_office_address', v_addr,
    'special_taxpayer', nullif(btrim(coalesce(p->>'special_taxpayer', '')), ''),
    'withholding_agent', nullif(btrim(coalesce(p->>'withholding_agent', '')), ''),
    'card_payment_code', coalesce(p->>'card_payment_code', '19'));
  v_before := case when v_old.legal_entity_id is null then v_new else jsonb_build_object(
    'trade_name', v_old.trade_name, 'head_office_address', v_old.head_office_address,
    'special_taxpayer', v_old.special_taxpayer, 'withholding_agent', v_old.withholding_agent,
    'card_payment_code', v_old.card_payment_code::text) end;
  for k in select jsonb_object_keys(v_new) loop
    if v_new->k is distinct from v_before->k then
      v_diff := v_diff || jsonb_build_object(k || '_from', v_before->k, k || '_to', v_new->k);
    end if;
  end loop;
  v_doc := v_diff <> '{}'::jsonb;
  if v_legal or v_doc then
    -- Sin motivo, el pedido no pasó por el cuadro de la reautenticación: se
    -- pide aunque la sesión ya sea fuerte (los 5 minutos después de entrar al
    -- panel con el código), así el panel abre el cuadro y no un error sin
    -- campo para el motivo.
    if v_reason = '' or not public.recent_strong_auth() then
      return public.reauth_required();
    end if;
    if char_length(v_reason) not between c_reason_min and c_reason_max then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Escribe el motivo del cambio (de 3 a 300 caracteres).');
    end if;
  end if;
  insert into public.sri_issuer_settings as s (
    legal_entity_id, trade_name, head_office_address, special_taxpayer, withholding_agent,
    environment, tourism_registry, luaf_until, service_charge_pct, final_consumer_cap,
    card_payment_code, provider_ruc, sender_email, copy_email, cert_warning_days, updated_by)
  values (
    v_entity, nullif(btrim(coalesce(p->>'trade_name', '')), ''), v_addr,
    nullif(btrim(coalesce(p->>'special_taxpayer', '')), ''), nullif(btrim(coalesce(p->>'withholding_agent', '')), ''),
    1, v_tourism, v_luaf,
    round(v_pct, 2), round(v_cap, 2), coalesce(p->>'card_payment_code', '19'),
    nullif(btrim(coalesce(p->>'provider_ruc', '')), ''),
    nullif(btrim(coalesce(p->>'sender_email', '')), ''), nullif(btrim(coalesce(p->>'copy_email', '')), ''),
    v_days, auth.uid())
  on conflict (legal_entity_id) do update set
    trade_name = excluded.trade_name, head_office_address = excluded.head_office_address,
    special_taxpayer = excluded.special_taxpayer, withholding_agent = excluded.withholding_agent,
    tourism_registry = excluded.tourism_registry, luaf_until = excluded.luaf_until,
    service_charge_pct = excluded.service_charge_pct, final_consumer_cap = excluded.final_consumer_cap,
    card_payment_code = excluded.card_payment_code, provider_ruc = excluded.provider_ruc,
    sender_email = excluded.sender_email, copy_email = excluded.copy_email,
    cert_warning_days = excluded.cert_warning_days, updated_at = now(), updated_by = auth.uid();
  perform public.log_audit('sri.issuer_saved', 'legal_entity', v_entity::text,
    case when v_legal or v_doc
         then v_diff
              || case when v_legal then jsonb_build_object(
                   'tourism_registry_from', coalesce(v_old.tourism_registry, false),
                   'tourism_registry_to', v_tourism,
                   'luaf_until_from', v_old.luaf_until, 'luaf_until_to', v_luaf,
                   'service_charge_pct_from', coalesce(v_old.service_charge_pct, 0),
                   'service_charge_pct_to', round(v_pct, 2),
                   'final_consumer_cap_from', coalesce(v_old.final_consumer_cap, 50),
                   'final_consumer_cap_to', round(v_cap, 2)) else '{}'::jsonb end
              || jsonb_build_object('reason', v_reason)
         else '{}'::jsonb end);
  return jsonb_build_object('ok', true, 'id', v_entity);
exception when invalid_text_representation then
  return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Revisa los datos del emisor.');
end $$;

revoke all on function public.save_sri_issuer(jsonb) from public, anon;
grant execute on function public.save_sri_issuer(jsonb) to authenticated;

create or replace function public.enable_sri_production(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_entity uuid := (select id from public.legal_entities
                     where tenant_id = public.current_tenant_id() and is_default);
  v_checks text[] := array['accountant', 'issuer_authorized', 'web_point', 'signature', 'test_invoices',
                           'email', 'backup_plan', 'terms_v3', 'first_supervised'];
  v_key    text;
  v_branch uuid := (select id from public.branches where tenant_id = public.current_tenant_id() and is_default);
  v_reason text := btrim(coalesce(p->>'reason', ''));
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño pasa la facturación a producción.');
  end if;
  foreach v_key in array v_checks loop
    if coalesce((p->'checklist'->>v_key)::boolean, false) is distinct from true then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Falta un punto de la lista de control: ' || v_key || '.');
    end if;
  end loop;
  if p->>'confirm' is distinct from 'PRODUCCION' or char_length(btrim(coalesce(p->>'accountant_name', ''))) < 3 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Escribe PRODUCCION y el nombre del contador que lo aprobó.');
  end if;
  -- F-164 (S15): desde aquí cada venta va al SRI de verdad.
  if v_reason = '' or not public.recent_strong_auth() then
    return public.reauth_required();
  end if;
  if char_length(v_reason) not between 3 and 300 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Escribe el motivo del cambio (de 3 a 300 caracteres).');
  end if;
  if not exists (select 1 from public.sri_signing_certificates
                  where legal_entity_id = v_entity
                    and expires_on > (now() at time zone 'America/Guayaquil')::date)
     or not exists (select 1 from public.sri_emission_points ep
                      join public.cash_registers r on r.id = ep.cash_register_id
                     where r.branch_id = v_branch and r.kind = 'web'
                       and ep.environment = 2 and ep.doc_type = '01') then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', 'Hace falta una firma vigente y el punto de emisión de la web.');
  end if;
  update public.sri_issuer_settings set environment = 2, updated_at = now(), updated_by = auth.uid()
   where legal_entity_id = v_entity;
  perform public.log_audit('sri.production_enabled', 'legal_entity', v_entity::text,
    jsonb_build_object('accountant', left(btrim(p->>'accountant_name'), 120), 'reason', v_reason));
  return jsonb_build_object('ok', true);
exception when invalid_text_representation then
  return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Revisa la lista de control.');
end $$;

revoke all on function public.enable_sri_production(jsonb) from public, anon;
grant execute on function public.enable_sri_production(jsonb) to authenticated;

drop function if exists public.remove_signing_certificate(uuid);

create or replace function public.remove_signing_certificate(p_legal_entity uuid, p_reason text default null)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_old    public.sri_signing_certificates%rowtype;
  v_reason text := btrim(coalesce(p_reason, ''));
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño quita la firma.');
  end if;
  -- F-164 (S15): sin firma no sale ninguna factura.
  if v_reason = '' or not public.recent_strong_auth() then
    return public.reauth_required();
  end if;
  if char_length(v_reason) not between 3 and 300 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Escribe el motivo del cambio (de 3 a 300 caracteres).');
  end if;
  delete from public.sri_signing_certificates
   where legal_entity_id = p_legal_entity and tenant_id = public.current_tenant_id()
  returning * into v_old;
  if v_old.legal_entity_id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'No hay firma cargada.');
  end if;
  delete from vault.secrets where id in (v_old.p12_secret_id, v_old.password_secret_id);
  perform public.log_audit('sri.certificate_removed', 'legal_entity', p_legal_entity::text,
    jsonb_build_object('expires_on', v_old.expires_on, 'reason', v_reason));
  return jsonb_build_object('ok', true);
end $$;

revoke all on function public.remove_signing_certificate(uuid, text) from public, anon;
grant execute on function public.remove_signing_certificate(uuid, text) to authenticated;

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
  v_old     public.business_profile%rowtype;
  v_legal   text;
  v_reason  text := btrim(coalesce(p->>'reason', ''));
  v_strong  boolean := false;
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

  -- F-164 (S15): el RUC y la razón social son los del emisor (los copia
  -- sync_default_legal_entity): cambiarlos pide la reautenticación fuerte y
  -- el motivo. La primera vez que se llenan, no.
  select * into v_old from public.business_profile where tenant_id = v_tenant;
  v_legal := nullif(trim(coalesce(p->>'legal_name', '')), '');
  v_strong := (v_old.ruc is not null and v_ruc is distinct from v_old.ruc)
              or (v_old.legal_name is not null and v_legal is distinct from v_old.legal_name);
  if v_strong then
    if v_reason = '' or not public.recent_strong_auth() then
      return public.reauth_required();
    end if;
    if char_length(v_reason) not between 3 and 300 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Escribe el motivo del cambio (de 3 a 300 caracteres).');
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

  if v_strong then
    perform public.log_audit('config.legal_identity_changed', 'business_profile', v_tenant::text,
      jsonb_build_object('ruc_from', v_old.ruc, 'ruc_to', v_ruc,
                         'legal_name_from', v_old.legal_name, 'legal_name_to', v_legal, 'reason', v_reason));
  end if;
  return jsonb_build_object('ok', true);
exception when others then
  raise warning 'update_business_profile falló: % / %', sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error',
    'message', 'No se pudo guardar la configuración del negocio.');
end $fn$;

revoke all on function public.update_business_profile(jsonb) from public, anon;
grant execute on function public.update_business_profile(jsonb) to authenticated;
