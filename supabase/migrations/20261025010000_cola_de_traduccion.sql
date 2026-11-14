-- =====================================================================
-- La cola de traducción en el servidor (B7.1 del plan de cierre; docs/20,
-- «La cola de traducción»). Q-B7.1: la IA traduce con su tope propio; se
-- publica con el motor del navegador (browser_free, el de hoy) y el dueño
-- enciende «ai» en Configuración → Idiomas cuando cargue la clave.
--
-- 1. app_settings: translation_engine (browser_free | ai; sin fila,
--    browser_free) y ai_translation_monthly_cap_usd (0 a 0,50; sin fila,
--    0,50).
-- 2. is_translations v2 admite cifras en el nombre del campo: variant_title
--    y opt_<clave> (el nombre de cada opción; no «variant_<clave>», que con
--    una opción de clave «title» chocaría con variant_title).
--    menu_items.translate_name es la casilla «nombre común» (Q-B7.3).
-- 3. translation_jobs: un trabajo por texto en español que hay que traducir
--    (plato, ingrediente o categoría). Sin acceso por la API: la escriben los
--    disparadores y la Edge Function translate (B7.2) con
--    translation_jobs_claim, translation_apply y translation_job_fail. La
--    clave única evita dos trabajos del mismo español.
-- 4. Los disparadores encolan solo con claims de la API y solo con el motor
--    «ai»; con browser_free todo sigue como hoy (translation_pending, sin
--    cola). Un campo se encola si en algún idioma falta o quedó vieja su
--    traducción (los estados de fieldState, lib/translate/menu-batch.ts): lo
--    corregido a mano («manual») y lo anterior a 2.4 no se pisan.
-- 5. translation_apply escribe solo si el español no cambió desde que se
--    encoló (TR-12 por contenido: con varios campos del mismo plato en la
--    cola, cada aplicación cambia updated_at) y con is_translations; si el
--    original no era español, deja el español en la columna y el original
--    como traducción «manual» de su idioma (B7.3, Q-B7.2), y lo anota en la
--    bitácora.
-- 6. ai_reserve v3: el paso «translate» frena primero por su tope propio.
-- 7. jobs_dispatch v8 con «translate» (solo con el motor «ai», algo en la
--    cola y tope libre), la tarea translation-dispatch cada 5 minutos y su
--    fila en automation_catalog. Al encender «ai» se encola lo que falta; al
--    apagarlo, la cola se vacía y el panel retoma (translation_pending).
-- 8. Para el panel (B7.8): translation_queue_status y
--    translation_retry_failed (solo el dueño).
-- Idempotente: columna, tabla e índices con if not exists, funciones con
-- create or replace, disparadores con drop if exists, la tarea con
-- alter_job si ya existe.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) Los ajustes
-- ---------------------------------------------------------------------
-- Lo más que el dueño puede fijar para la traducción en un mes (Q-B7.1).
create or replace function public.ai_translation_cap_max()
returns numeric
language sql immutable
set search_path = public
as $$
  select 0.50::numeric;
$$;
revoke all on function public.ai_translation_cap_max() from public, anon, authenticated;

-- validate_app_setting v20: la v19 con translation_engine y
-- ai_translation_monthly_cap_usd.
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
  elsif p_key = 'receipt_deadline_hours_order' then
    -- 6.4 (B6.1): horas para subir la captura de una transferencia.
    if jsonb_typeof(p_value) = 'number' and public.try_int(v) between 1 and 12 then return null; end if;
    return 'El plazo para subir el comprobante de un pedido va de 1 a 12 horas.';
  elsif p_key = 'allergens_in_account_enabled' then
    -- 6.5 (B6.3): recordar las alergias en la cuenta del cliente. Nace
    -- apagado: es un dato de salud y lo enciende la política nueva (9.2).
    if p_value is not null and jsonb_typeof(p_value) = 'boolean' then return null; end if;
    return 'allergens_in_account_enabled debe ser true o false.';
  elsif p_key = 'receipt_deadline_hours_reservation' then
    if jsonb_typeof(p_value) = 'number' and public.try_int(v) between 2 and 72 then return null; end if;
    return 'El plazo para subir el comprobante de una reserva va de 2 a 72 horas.';
  elsif p_key = 'reservation_specials_min_people' then
    -- 6.1: desde cuántas personas una reserva ve los especiales para reservas.
    if public.try_int(v) between 2 and 50 then return null; end if;
    return 'La reserva grande va de 2 a 50 personas.';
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
  elsif p_key = 'translation_engine' then
    -- B7.1 (Q-B7.1): quién traduce la carta: el navegador del panel (de
    -- fábrica, gratis) o la IA en el servidor, con su tope del mes.
    if jsonb_typeof(p_value) = 'string' and v in ('browser_free', 'ai') then return null; end if;
    return 'La traducción la hace el navegador (browser_free) o la IA en el servidor (ai).';
  elsif p_key = 'ai_translation_monthly_cap_usd' then
    -- B7.1: el tope propio de la traducción, dentro de los topes de la IA.
    if jsonb_typeof(p_value) = 'number'
       and public.try_numeric(v) between 0 and public.ai_translation_cap_max() then
      return null;
    end if;
    return 'El tope mensual de la traducción con IA va de 0 a 0,50 dólares.';
  end if;
  return 'Clave de configuración desconocida.';
end $$;
revoke all on function public.validate_app_setting(text, jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 2) Las traducciones: cifras en el campo y el nombre común
-- ---------------------------------------------------------------------
-- v2: el campo empieza con letra o guion bajo y puede llevar cifras
-- (opt_v2); todo lo que valía antes sigue valiendo.
create or replace function public.is_translations(p jsonb)
returns boolean
language sql
immutable
set search_path = public
as $$
  select p is not null
    and jsonb_typeof(p) = 'object'
    and char_length(p::text) <= 8000
    and not exists (
      select 1
      from jsonb_each(p) as lang(code, fields)
      where lang.code !~ '^[a-z]{2,3}(-[A-Za-z]{2,4})?$'
         or jsonb_typeof(lang.fields) <> 'object'
         or exists (
           select 1
           from jsonb_each(lang.fields) as f(name, value)
           where f.name !~ '^[a-z_][a-z0-9_]{0,39}$'
              or jsonb_typeof(f.value) <> 'string'
              or char_length(f.value #>> '{}') > 600
         )
    );
$$;
revoke all on function public.is_translations(jsonb) from public;
grant execute on function public.is_translations(jsonb) to anon, authenticated;

alter table public.menu_items add column if not exists translate_name boolean not null default false;
comment on column public.menu_items.translate_name is
  'B7.1 (Q-B7.3): «nombre común»: el nombre del plato también se traduce (Limonada → Lemonade). Sin la casilla, el nombre es propio y queda como se escribió (o como el dueño lo traduzca a mano).';

-- Los seis idiomas a los que se traduce: los de la web menos el español
-- (LOCALES de i18n/config.ts; lo compara tests/unit/cola-traduccion.test.ts).
create or replace function public.translation_targets()
returns text[]
language sql immutable
set search_path = public
as $$
  select array['en', 'fr', 'it', 'de', 'pt', 'zh'];
$$;
revoke all on function public.translation_targets() from public, anon, authenticated;

-- Quita los espacios de las puntas como String.prototype.trim (los mismos
-- caracteres): así la huella del servidor y la del panel coinciden.
create or replace function public.translation_clean(p text)
returns text
language sql immutable
set search_path = public
as $$
  select regexp_replace(coalesce(p, ''),
    '^[\u0009-\u000d    -     　﻿]+|[\u0009-\u000d    -     　﻿]+$',
    '', 'g');
$$;
revoke all on function public.translation_clean(text) from public, anon, authenticated;

-- La huella del español de una traducción automática: la FNV-1a de 32 bits
-- sobre el UTF-8 que calcula el panel (sourceFingerprint), en 8 cifras
-- hexadecimales. Los dos motores entienden las mismas marcas.
create or replace function public.translation_fingerprint(p text)
returns text
language plpgsql immutable
set search_path = public
as $$
declare
  c_offset constant bigint := 2166136261;
  c_prime  constant bigint := 16777619;
  c_mod    constant bigint := 4294967296;
  v_hash   bigint := c_offset;
  v_bytes  bytea := convert_to(coalesce(p, ''), 'UTF8');
begin
  for i in 0 .. length(v_bytes) - 1 loop
    v_hash := ((v_hash # get_byte(v_bytes, i)) * c_prime) % c_mod;
  end loop;
  return lpad(to_hex(v_hash), 8, '0');
end $$;
revoke all on function public.translation_fingerprint(text) from public, anon, authenticated;

-- El campo de la traducción del nombre de una opción: opt_<clave>, o la
-- huella de la clave si trae guiones o tildes («papas-fritas»).
create or replace function public.translation_option_field(p_key text)
returns text
language sql immutable
set search_path = public
as $$
  select 'opt_' || case when p_key ~ '^[a-z0-9_]{1,32}$' then p_key
                        else public.translation_fingerprint(coalesce(p_key, '')) end;
$$;
revoke all on function public.translation_option_field(text) from public, anon, authenticated;

-- Quién traduce la carta: el navegador del panel (de fábrica) o la IA.
create or replace function public.translation_engine()
returns text
language sql stable
set search_path = public
as $$
  select case when (select value #>> '{}' from public.app_settings where key = 'translation_engine') = 'ai'
              then 'ai' else 'browser_free' end;
$$;
revoke all on function public.translation_engine() from public, anon, authenticated;

-- El estado de un campo en un idioma, igual que fieldState del panel:
-- manual (corregido a mano), none (sin español), legacy (anterior a 2.4,
-- sin marca), missing (falta), stale (de un español viejo), done o failed
-- (la IA no pudo: queda en español con la huella).
create or replace function public.translation_field_state(p_source text, p_text text, p_mark text)
returns text
language plpgsql immutable
set search_path = public
as $$
declare
  v_source text := public.translation_clean(p_source);
  v_text   text := public.translation_clean(p_text);
begin
  if p_mark = 'manual' and v_text <> '' then
    return 'manual';
  end if;
  if v_source = '' then
    return 'none';
  end if;
  if p_mark is null or p_mark = 'manual' then
    return case when v_text <> '' then 'legacy' else 'missing' end;
  end if;
  if p_mark <> public.translation_fingerprint(v_source) then
    return 'stale';
  end if;
  return case when v_text <> '' then 'done' else 'failed' end;
end $$;
revoke all on function public.translation_field_state(text, text, text) from public, anon, authenticated;

-- true si a un ingrediente o una categoría le falta el nombre en algún idioma.
create or replace function public.translation_name_missing(p_tr jsonb)
returns boolean
language sql immutable
set search_path = public
as $$
  select exists (select 1 from unnest(public.translation_targets()) l
                  where public.translation_clean(p_tr -> l ->> 'name') = '');
$$;
revoke all on function public.translation_name_missing(jsonb) from public, anon, authenticated;

-- Sin idiomas vacíos (como compactTranslations del panel).
create or replace function public.translation_compact(p jsonb)
returns jsonb
language sql immutable
set search_path = public
as $$
  select coalesce(jsonb_object_agg(key, value), '{}'::jsonb)
    from jsonb_each(case when jsonb_typeof(p) = 'object' then p else '{}'::jsonb end)
   where jsonb_typeof(value) <> 'object' or value <> '{}'::jsonb;
$$;
revoke all on function public.translation_compact(jsonb) from public, anon, authenticated;

-- El español de cada campo que se traduce de un plato (la fila como jsonb):
-- la descripción, el combo, el aviso, el título de las opciones, el nombre
-- (solo si es un nombre común) y el nombre de cada opción. Recibe jsonb y no
-- la fila: una función de `menu_items` sería una columna calculada más de
-- la tabla para PostgREST.
drop function if exists public.translation_item_sources(public.menu_items);
create or replace function public.translation_item_sources(p_item jsonb)
returns jsonb
language sql stable
set search_path = public
as $$
  select jsonb_build_object(
           'description', coalesce(p_item ->> 'description', ''),
           'combo_description', coalesce(p_item ->> 'combo_description', ''),
           'availability_note', coalesce(p_item ->> 'availability_note', ''),
           'variant_title', coalesce(p_item ->> 'variant_title', ''),
           'name', case when (p_item ->> 'translate_name') = 'true' then coalesce(p_item ->> 'name', '') else '' end)
      || coalesce((select jsonb_object_agg(public.translation_option_field(v ->> 'key'), coalesce(v ->> 'label', ''))
                     from jsonb_array_elements(case when jsonb_typeof(p_item -> 'variants') = 'array'
                                                    then p_item -> 'variants' else '[]'::jsonb end) v
                    where jsonb_typeof(v) = 'object' and coalesce(v ->> 'key', '') <> ''), '{}'::jsonb);
$$;
revoke all on function public.translation_item_sources(jsonb) from public, anon, authenticated;

-- true si quien escribe es la API (el panel, un script con su sesión o la
-- Edge Function) y no translation_apply.
create or replace function public.translation_from_api()
returns boolean
language sql stable
set search_path = public
as $$
  select coalesce(current_setting('ojo.translation_apply', true), '') <> 'on'
     and (session_user = 'authenticator'
          or nullif(current_setting('request.jwt.claims', true), '') is not null);
$$;
revoke all on function public.translation_from_api() from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 3) La cola
-- ---------------------------------------------------------------------
create table if not exists public.translation_jobs (
  id                 uuid primary key default gen_random_uuid(),
  tenant_id          uuid not null default public.current_tenant_id() references public.tenants(id) on delete cascade,
  entity             text not null check (entity in ('menu_item', 'menu_item_component', 'menu_category')),
  entity_id          text not null check (char_length(entity_id) between 1 and 64),
  field              text not null check (field ~ '^[a-z_][a-z0-9_]{0,39}$'),
  source_text        text not null check (char_length(source_text) between 1 and 600),
  -- md5(campo:texto): el mismo español no se encola dos veces.
  source_fingerprint text not null check (source_fingerprint ~ '^[0-9a-f]{32}$'),
  status             text not null default 'pending'
                       check (status in ('pending', 'running', 'done', 'failed', 'skipped')),
  attempts           smallint not null default 0 check (attempts between 0 and 10),
  last_error         text check (last_error is null or char_length(last_error) <= 300),
  -- El idioma en que venía el texto, según la IA (B7.3); null hasta aplicarse.
  source_lang        text check (source_lang is null or source_lang ~ '^[a-z]{2,3}$'),
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  done_at            timestamptz,
  unique (entity, entity_id, field, source_fingerprint)
);
create index if not exists translation_jobs_queue_idx on public.translation_jobs (status, created_at);
create index if not exists translation_jobs_entity_idx on public.translation_jobs (entity, entity_id);
alter table public.translation_jobs enable row level security;
revoke all on public.translation_jobs from public, anon, authenticated;
comment on table public.translation_jobs is
  'B7.1: la cola de la traducción en el servidor (motor «ai»): un trabajo por texto en español que hay que traducir. Sin policies ni acceso por la API: la escriben los disparadores y la Edge Function translate por translation_jobs_claim, translation_apply y translation_job_fail.';

-- Lo pendiente o fallido de un campo con otro español ya no hace falta
-- (con p_keep_text null, nada de ese campo).
create or replace function public.translation_supersede(p_entity text, p_id text, p_field text, p_keep_text text)
returns void
language plpgsql
set search_path = public
as $$
begin
  update public.translation_jobs
     set status = 'skipped', updated_at = now()
   where entity = p_entity and entity_id = p_id and field = p_field
     and status in ('pending', 'failed')
     and source_fingerprint <> md5(p_field || ':' || public.translation_clean(p_keep_text));
end $$;
revoke all on function public.translation_supersede(text, text, text, text) from public, anon, authenticated;

-- Encola un texto (solo con el motor «ai»). El mismo español que ya se
-- tradujo, se saltó o falló vuelve a la cola; si está pendiente, queda.
create or replace function public.translation_enqueue(p_entity text, p_id text, p_field text, p_text text)
returns void
language plpgsql
set search_path = public
as $$
declare
  -- El tope de una traducción (is_translations): un texto más largo no cabe.
  c_max_chars constant int := 600;
  v_text text := public.translation_clean(p_text);
begin
  if public.translation_engine() <> 'ai' or p_field !~ '^[a-z_][a-z0-9_]{0,39}$' then
    return;
  end if;
  perform public.translation_supersede(p_entity, p_id, p_field, v_text);
  if v_text = '' or char_length(v_text) > c_max_chars then
    return;
  end if;
  insert into public.translation_jobs (entity, entity_id, field, source_text, source_fingerprint)
  values (p_entity, p_id, p_field, v_text, md5(p_field || ':' || v_text))
  on conflict (entity, entity_id, field, source_fingerprint) do update
     set status = 'pending', attempts = 0, last_error = null, source_lang = null,
         done_at = null, updated_at = now()
   where public.translation_jobs.status in ('done', 'skipped', 'failed');
end $$;
revoke all on function public.translation_enqueue(text, text, text, text) from public, anon, authenticated;

-- Encola los campos de un plato que tienen algo que traducir (falta o quedó
-- vieja la traducción en algún idioma), deja de lado lo que ya no sirve y
-- dice si el plato tiene trabajos abiertos (translation_pending).
create or replace function public.translation_queue_item(p_id text, p_sources jsonb, p_tr jsonb, p_auto jsonb)
returns boolean
language plpgsql
set search_path = public
as $$
declare
  r record;
begin
  for r in select key as field, value #>> '{}' as source from jsonb_each(p_sources) loop
    if exists (select 1 from unnest(public.translation_targets()) l
                where public.translation_field_state(r.source, p_tr -> l ->> r.field, p_auto -> l ->> r.field)
                      in ('missing', 'stale')) then
      perform public.translation_enqueue('menu_item', p_id, r.field, r.source);
    else
      perform public.translation_supersede('menu_item', p_id, r.field, r.source);
    end if;
  end loop;
  -- Lo de una opción que ya no existe.
  update public.translation_jobs
     set status = 'skipped', updated_at = now()
   where entity = 'menu_item' and entity_id = p_id and status in ('pending', 'failed')
     and not (p_sources ? field);
  return exists (select 1 from public.translation_jobs
                  where entity = 'menu_item' and entity_id = p_id and status in ('pending', 'running'));
end $$;
revoke all on function public.translation_queue_item(text, jsonb, jsonb, jsonb) from public, anon, authenticated;

-- mark_menu_item_translation_pending v2: la de 2.4, pero lo que escribe
-- translation_apply no vuelve a marcar el plato.
create or replace function public.mark_menu_item_translation_pending()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if coalesce(current_setting('ojo.translation_apply', true), '') = 'on' then
    return new;
  end if;
  if session_user <> 'authenticator'
     and nullif(current_setting('request.jwt.claims', true), '') is null then
    return new;
  end if;
  if tg_op = 'INSERT' then
    new.translation_pending := coalesce(new.translation_pending, false)
      or coalesce(btrim(new.description), '') <> ''
      or coalesce(btrim(new.combo_description), '') <> ''
      or coalesce(btrim(new.availability_note), '') <> '';
  elsif (new.description, new.combo_description, new.availability_note)
        is distinct from (old.description, old.combo_description, old.availability_note) then
    new.translation_pending := true;
  end if;
  return new;
end $$;
revoke all on function public.mark_menu_item_translation_pending() from public, anon, authenticated;

-- Con el motor «ai»: quita las traducciones automáticas cuyo español ya no
-- existe (un campo vaciado, una opción quitada, un nombre que dejó de ser
-- común; lo manual se queda), encola lo que hay que traducir y deja
-- translation_pending = hay trabajos abiertos. Corre después de
-- menu_items_translation_pending (orden alfabético) y lo reemplaza.
create or replace function public.menu_items_translation_queue()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare
  v_sources jsonb;
  v_tr      jsonb := coalesce(new.translations, '{}'::jsonb);
  v_auto    jsonb := coalesce(new.translations_auto, '{}'::jsonb);
  r         record;
begin
  if not public.translation_from_api() or public.translation_engine() <> 'ai' then
    return new;
  end if;
  -- Un plato archivado no gasta en traducirse; si vuelve, se encola de nuevo.
  if new.archived_at is not null then
    update public.translation_jobs
       set status = 'skipped', updated_at = now()
     where entity = 'menu_item' and entity_id = new.id::text and status in ('pending', 'failed');
    return new;
  end if;
  v_sources := public.translation_item_sources(to_jsonb(new));
  for r in select l.key as locale, f.key as field, f.value #>> '{}' as mark
             from jsonb_each(v_auto) l,
                  jsonb_each(case when jsonb_typeof(l.value) = 'object' then l.value else '{}'::jsonb end) f loop
    continue when r.mark = 'manual' or public.translation_clean(v_sources ->> r.field) <> '';
    v_tr := v_tr #- array[r.locale, r.field];
    v_auto := v_auto #- array[r.locale, r.field];
  end loop;
  new.translations := public.translation_compact(v_tr);
  new.translations_auto := public.translation_compact(v_auto);
  new.translation_pending := public.translation_queue_item(new.id::text, v_sources, new.translations, new.translations_auto);
  return new;
end $$;
revoke all on function public.menu_items_translation_queue() from public, anon, authenticated;
drop trigger if exists menu_items_translation_queue on public.menu_items;
create trigger menu_items_translation_queue
  before insert or update of name, description, combo_description, availability_note, variant_title,
                             variants, translate_name, translations, translations_auto, archived_at
  on public.menu_items
  for each row execute function public.menu_items_translation_queue();

-- El nombre de un ingrediente: se encola si le falta en algún idioma.
-- save_menu_item_components conserva las traducciones de un ingrediente que
-- vuelve con su nombre y las quita al renombrarlo, así que lo que ya está es
-- del nombre de hoy.
create or replace function public.menu_item_components_translation_queue()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  if not public.translation_from_api() or public.translation_engine() <> 'ai' then
    return null;
  end if;
  if tg_op = 'UPDATE' and new.name is not distinct from old.name
     and new.translations is not distinct from old.translations then
    return null;
  end if;
  if public.translation_name_missing(new.translations) then
    perform public.translation_enqueue('menu_item_component', new.id::text, 'name', new.name);
  else
    -- Completo: lo pendiente, aunque sea del mismo nombre, ya no hace falta.
    perform public.translation_supersede('menu_item_component', new.id::text, 'name', null);
  end if;
  return null;
end $$;
revoke all on function public.menu_item_components_translation_queue() from public, anon, authenticated;
drop trigger if exists menu_item_components_translation_queue on public.menu_item_components;
create trigger menu_item_components_translation_queue
  after insert or update of name, translations on public.menu_item_components
  for each row execute function public.menu_item_components_translation_queue();

-- El nombre de una categoría (en translations va como «name»): al crearla
-- si le falta algún idioma y cada vez que cambia (lo de antes era del
-- nombre viejo). Las de siempre siguen con su traducción revisada
-- (categories.* de messages).
create or replace function public.menu_categories_translation_queue()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  if not public.translation_from_api() or public.translation_engine() <> 'ai' then
    return null;
  end if;
  if tg_op = 'UPDATE' and new.label is not distinct from old.label
     and new.translations is not distinct from old.translations then
    return null;
  end if;
  if (tg_op = 'UPDATE' and new.label is distinct from old.label)
     or public.translation_name_missing(new.translations) then
    perform public.translation_enqueue('menu_category', new.key, 'name', new.label);
  else
    -- Completa: un trabajo pendiente pisaría lo que se acaba de escribir.
    perform public.translation_supersede('menu_category', new.key, 'name', null);
  end if;
  return null;
end $$;
revoke all on function public.menu_categories_translation_queue() from public, anon, authenticated;
drop trigger if exists menu_categories_translation_queue on public.menu_categories;
create trigger menu_categories_translation_queue
  after insert or update of label, translations on public.menu_categories
  for each row execute function public.menu_categories_translation_queue();

-- Al encender «ai», se encola lo que falta (los platos con algún idioma por
-- traducir y los ingredientes sin nombre en algún idioma) sin tocar los
-- platos: su translation_pending lo pone al día translation_apply. Al
-- apagarla, la cola se vacía y el panel retoma por translation_pending.
create or replace function public.app_settings_translation_engine()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare
  v_item public.menu_items%rowtype;
begin
  if (new.value #>> '{}') = 'ai' and (tg_op = 'INSERT' or (old.value #>> '{}') is distinct from 'ai') then
    for v_item in select * from public.menu_items where archived_at is null loop
      perform public.translation_queue_item(v_item.id::text, public.translation_item_sources(to_jsonb(v_item)),
                                            v_item.translations, v_item.translations_auto);
    end loop;
    perform public.translation_enqueue('menu_item_component', c.id::text, 'name', c.name)
       from public.menu_item_components c
       join public.menu_items m on m.id = c.menu_item_id
      where m.archived_at is null and public.translation_name_missing(c.translations);
  elsif (new.value #>> '{}') is distinct from 'ai' and tg_op = 'UPDATE' and (old.value #>> '{}') = 'ai' then
    update public.translation_jobs
       set status = 'skipped', updated_at = now()
     where status in ('pending', 'failed');
  end if;
  return null;
end $$;
revoke all on function public.app_settings_translation_engine() from public, anon, authenticated;
drop trigger if exists app_settings_translation_engine on public.app_settings;
create trigger app_settings_translation_engine
  after insert or update of value on public.app_settings
  for each row when (new.key = 'translation_engine')
  execute function public.app_settings_translation_engine();

-- ---------------------------------------------------------------------
-- 4) La Edge Function: tomar, aplicar y fallar
-- ---------------------------------------------------------------------
-- Toma hasta p_limit trabajos pendientes, los más viejos primero, y los
-- marca «running». Los que se quedaron «running» más de 15 minutos (la
-- función se cortó) vuelven a la cola, o fallan al tercer intento; los de
-- algo que ya no existe se saltan. Cada trabajo va con el nombre del plato,
-- para que la IA sepa de qué se habla.
create or replace function public.translation_jobs_claim(p_limit int default 40)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_stuck        constant interval := interval '15 minutes';
  c_max_attempts constant int := 3;
  c_default      constant int := 40;
  c_max_batch    constant int := 200;
  v_limit        int := greatest(1, least(coalesce(p_limit, c_default), c_max_batch));
  v_out          jsonb;
begin
  update public.translation_jobs
     set status = case when attempts >= c_max_attempts then 'failed' else 'pending' end,
         last_error = coalesce(last_error, 'La traducción se cortó a medias.'),
         updated_at = now()
   where status = 'running' and updated_at < now() - c_stuck;
  update public.translation_jobs j
     set status = 'skipped', updated_at = now()
   where j.status = 'pending'
     and not case j.entity
       when 'menu_item' then exists (select 1 from public.menu_items m where m.id = public.try_uuid(j.entity_id))
       when 'menu_item_component' then exists (select 1 from public.menu_item_components c
                                                where c.id = public.try_uuid(j.entity_id))
       else exists (select 1 from public.menu_categories k where k.key = j.entity_id) end;
  with picked as (
    select id from public.translation_jobs
     where status = 'pending'
     order by created_at, id
     limit v_limit
       for update skip locked
  ), claimed as (
    update public.translation_jobs j
       set status = 'running', attempts = least(j.attempts + 1, 10), updated_at = now()
      from picked
     where j.id = picked.id
    returning j.id, j.entity, j.entity_id, j.field, j.source_text, j.created_at
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', c.id, 'entity', c.entity, 'field', c.field, 'text', c.source_text,
           'dish', case c.entity
             when 'menu_item' then (select m.name from public.menu_items m where m.id = public.try_uuid(c.entity_id))
             when 'menu_item_component' then (select m.name from public.menu_item_components x
                                                join public.menu_items m on m.id = x.menu_item_id
                                               where x.id = public.try_uuid(c.entity_id)) end)
           order by c.created_at, c.id), '[]'::jsonb)
    into v_out
    from claimed c;
  return jsonb_build_object('ok', true, 'jobs', v_out);
end $$;
revoke all on function public.translation_jobs_claim(int) from public, anon, authenticated;
grant execute on function public.translation_jobs_claim(int) to service_role;

-- Los trabajos que la función no pudo traducir: vuelven a la cola hasta el
-- tercer intento y después quedan «failed». Con count_attempt = false (el
-- tope de gasto, la clave que falta) vuelven sin gastar un intento.
create or replace function public.translation_job_fail(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max_attempts constant int := 3;
  c_max_jobs     constant int := 200;
  c_error_max    constant int := 300;
  v_ids   jsonb := case when jsonb_typeof(p) = 'object' then p -> 'job_ids' end;
  v_count boolean;
  v_error text;
  v_n     int;
begin
  if v_ids is null or jsonb_typeof(v_ids) <> 'array' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Se esperan de 1 a 200 trabajos (job_ids) y count_attempt true o false.');
  end if;
  if jsonb_array_length(v_ids) not between 1 and c_max_jobs
     or exists (select 1 from jsonb_array_elements(v_ids) e
                 where jsonb_typeof(e) <> 'string' or public.try_uuid(e #>> '{}') is null)
     or (p ? 'count_attempt' and jsonb_typeof(p -> 'count_attempt') <> 'boolean') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Se esperan de 1 a 200 trabajos (job_ids) y count_attempt true o false.');
  end if;
  v_count := coalesce((p ->> 'count_attempt')::boolean, true);
  v_error := left(nullif(btrim(coalesce(p ->> 'error', '')), ''), c_error_max);
  update public.translation_jobs
     set status = case when v_count and attempts >= c_max_attempts then 'failed' else 'pending' end,
         attempts = case when v_count then attempts else greatest(attempts - 1, 0) end,
         last_error = coalesce(v_error, last_error),
         updated_at = now()
   where id in (select public.try_uuid(e #>> '{}') from jsonb_array_elements(v_ids) e)
     and status = 'running';
  get diagnostics v_n = row_count;
  return jsonb_build_object('ok', true, 'updated', v_n);
end $$;
revoke all on function public.translation_job_fail(jsonb) from public, anon, authenticated;
grant execute on function public.translation_job_fail(jsonb) to service_role;

-- Aplica la traducción de un campo de un plato (lo llama translation_apply,
-- con el plato y el trabajo ya bloqueados). Devuelve done, skipped o
-- failed:<por qué>.
create or replace function public.translation_apply_dish(p_job public.translation_jobs, p_lang text,
                                                         p_spanish text, p_texts jsonb)
returns text
language plpgsql
set search_path = public
as $$
declare
  c_max_chars constant int := 600;
  -- Una traducción más de 3 veces más larga que el español no es una
  -- traducción (B7.5); los textos cortos tienen un piso de 40.
  c_max_ratio constant int := 3;
  c_min_room  constant int := 40;
  v_item    public.menu_items%rowtype;
  v_field   text := p_job.field;
  v_source  text;
  v_es      text := public.translation_clean(p_spanish);
  v_limit   int;
  v_norm    boolean := false;
  v_tr      jsonb;
  v_auto    jsonb;
  v_fp      text;
  v_txt     text;
  v_room    int;
  v_written text[] := '{}';
  l         text;
begin
  select * into v_item from public.menu_items where id = public.try_uuid(p_job.entity_id);
  if not found then
    return 'skipped';
  end if;
  v_source := public.translation_clean(public.translation_item_sources(to_jsonb(v_item)) ->> v_field);
  -- TR-12 por contenido: si el español cambió desde que se encoló, esta
  -- traducción ya no sirve (el cambio dejó otro trabajo en la cola).
  if v_source = '' or v_source <> p_job.source_text then
    return 'skipped';
  end if;
  v_tr := coalesce(v_item.translations, '{}'::jsonb);
  v_auto := coalesce(v_item.translations_auto, '{}'::jsonb);
  -- B7.3 (Q-B7.2): lo escrito en otro idioma pasa a español en su columna
  -- (cocina, comanda y factura van en español) y el original queda como
  -- traducción del dueño en su idioma. Solo si el español cabe en la columna.
  v_limit := case when v_field = 'availability_note' then 160
                  when v_field = 'variant_title' then 30
                  when v_field = 'name' then 120
                  when v_field like 'opt\_%' then 40
                  else c_max_chars end;
  if p_lang <> 'es' and v_es <> '' and v_es <> v_source and char_length(v_es) <= v_limit then
    v_norm := true;
    if p_lang = any (public.translation_targets())
       and public.translation_field_state(v_es, v_tr -> p_lang ->> v_field, v_auto -> p_lang ->> v_field) <> 'manual' then
      v_tr := jsonb_set(v_tr, array[p_lang], coalesce(v_tr -> p_lang, '{}'::jsonb) || jsonb_build_object(v_field, v_source));
      v_auto := jsonb_set(v_auto, array[p_lang], coalesce(v_auto -> p_lang, '{}'::jsonb) || jsonb_build_object(v_field, 'manual'));
    end if;
    v_source := v_es;
  end if;
  v_fp := public.translation_fingerprint(v_source);
  v_room := greatest(c_max_ratio * char_length(v_source), c_min_room);
  foreach l in array public.translation_targets() loop
    continue when v_norm and l = p_lang;
    -- Lo corregido a mano, lo anterior a 2.4 y lo ya hecho no se tocan.
    continue when public.translation_field_state(v_source, v_tr -> l ->> v_field, v_auto -> l ->> v_field)
                  not in ('missing', 'stale', 'failed');
    v_txt := public.translation_clean(p_texts ->> l);
    if v_txt <> '' and char_length(v_txt) <= least(c_max_chars, v_room) then
      v_tr := jsonb_set(v_tr, array[l], coalesce(v_tr -> l, '{}'::jsonb) || jsonb_build_object(v_field, v_txt));
      v_written := v_written || l;
    else
      -- Lo que no llegó queda en español con la huella («no se pudo»).
      v_tr := v_tr #- array[l, v_field];
    end if;
    v_auto := jsonb_set(v_auto, array[l], coalesce(v_auto -> l, '{}'::jsonb) || jsonb_build_object(v_field, v_fp));
  end loop;
  v_tr := public.translation_compact(v_tr);
  v_auto := public.translation_compact(v_auto);
  -- Si la columna no cabe (8 000), se quitan las de esta pasada, de la más
  -- larga a la más corta: quedan como «no se pudo» (como fitColumn del panel).
  while not public.is_translations(v_tr) and cardinality(v_written) > 0 loop
    select w into l from unnest(v_written) w order by char_length(v_tr -> w ->> v_field) desc limit 1;
    v_tr := public.translation_compact(v_tr #- array[l, v_field]);
    v_written := array_remove(v_written, l);
  end loop;
  if not public.is_translations(v_tr) or not public.is_translations(v_auto) then
    return 'failed:no cabe en la columna de traducciones';
  end if;
  update public.menu_items m
     set translations = v_tr,
         translations_auto = v_auto,
         description = case when v_norm and v_field = 'description' then v_source else m.description end,
         combo_description = case when v_norm and v_field = 'combo_description' then v_source else m.combo_description end,
         availability_note = case when v_norm and v_field = 'availability_note' then v_source else m.availability_note end,
         variant_title = case when v_norm and v_field = 'variant_title' then v_source else m.variant_title end,
         name = case when v_norm and v_field = 'name' then v_source else m.name end,
         variants = case when v_norm and v_field like 'opt\_%' then (
                      select jsonb_agg(case when jsonb_typeof(v) = 'object'
                                             and public.translation_option_field(v ->> 'key') = v_field
                                            then v || jsonb_build_object('label', v_source) else v end
                                       order by o)
                        from jsonb_array_elements(m.variants) with ordinality e(v, o))
                    else m.variants end
   where m.id = v_item.id;
  if v_norm then
    perform public.log_audit('menu_items.translation_normalized', 'menu_item', v_item.id::text,
      jsonb_build_object('name', v_item.name, 'field', v_field, 'from', p_lang));
  end if;
  return 'done';
end $$;
revoke all on function public.translation_apply_dish(public.translation_jobs, text, text, jsonb) from public, anon, authenticated;

-- El nombre de un ingrediente: se llena lo que falta (no hay marcas: lo que
-- está es del nombre de hoy); si venía en otro idioma, pasa a español y se
-- traducen los seis.
create or replace function public.translation_apply_component(p_job public.translation_jobs, p_lang text,
                                                              p_spanish text, p_texts jsonb)
returns text
language plpgsql
set search_path = public
as $$
declare
  c_name_min  constant int := 2;
  c_name_max  constant int := 60;
  c_max_ratio constant int := 3;
  c_min_room  constant int := 40;
  v_comp   public.menu_item_components%rowtype;
  v_source text;
  v_es     text := public.translation_clean(p_spanish);
  v_norm   boolean := false;
  v_tr     jsonb;
  v_txt    text;
  l        text;
begin
  select * into v_comp from public.menu_item_components where id = public.try_uuid(p_job.entity_id);
  if not found then
    return 'skipped';
  end if;
  v_source := public.translation_clean(v_comp.name);
  if v_source <> p_job.source_text then
    return 'skipped';
  end if;
  v_tr := coalesce(v_comp.translations, '{}'::jsonb);
  if p_lang <> 'es' and v_es <> v_source and char_length(v_es) between c_name_min and c_name_max then
    v_norm := true;
    if p_lang = any (public.translation_targets()) then
      v_tr := jsonb_set(v_tr, array[p_lang], coalesce(v_tr -> p_lang, '{}'::jsonb) || jsonb_build_object('name', v_source));
    end if;
    v_source := v_es;
  end if;
  foreach l in array public.translation_targets() loop
    continue when v_norm and l = p_lang;
    continue when not v_norm and public.translation_clean(v_tr -> l ->> 'name') <> '';
    v_txt := public.translation_clean(p_texts ->> l);
    continue when v_txt = '' or char_length(v_txt) > greatest(c_max_ratio * char_length(v_source), c_min_room);
    v_tr := jsonb_set(v_tr, array[l], coalesce(v_tr -> l, '{}'::jsonb) || jsonb_build_object('name', v_txt));
  end loop;
  v_tr := public.translation_compact(v_tr);
  if not public.is_translations(v_tr) then
    return 'failed:no cabe en la columna de traducciones';
  end if;
  update public.menu_item_components
     set translations = v_tr,
         name = case when v_norm then v_source else name end,
         updated_at = now()
   where id = v_comp.id;
  if v_norm then
    perform public.log_audit('menu_items.translation_normalized', 'menu_item_component', v_comp.id::text,
      jsonb_build_object('name', v_source, 'field', 'name', 'from', p_lang));
  end if;
  return 'done';
end $$;
revoke all on function public.translation_apply_component(public.translation_jobs, text, text, jsonb) from public, anon, authenticated;

-- El nombre de una categoría: se escribe en los seis idiomas (el trabajo
-- existe porque cambió o le faltaba); si venía en otro idioma, pasa a español.
create or replace function public.translation_apply_category(p_job public.translation_jobs, p_lang text,
                                                             p_spanish text, p_texts jsonb)
returns text
language plpgsql
set search_path = public
as $$
declare
  c_label_max constant int := 80;
  c_max_ratio constant int := 3;
  c_min_room  constant int := 40;
  v_cat    public.menu_categories%rowtype;
  v_source text;
  v_es     text := public.translation_clean(p_spanish);
  v_norm   boolean := false;
  v_tr     jsonb;
  v_txt    text;
  l        text;
begin
  select * into v_cat from public.menu_categories where key = p_job.entity_id;
  if not found then
    return 'skipped';
  end if;
  v_source := public.translation_clean(v_cat.label);
  if v_source <> p_job.source_text then
    return 'skipped';
  end if;
  v_tr := coalesce(v_cat.translations, '{}'::jsonb);
  if p_lang <> 'es' and v_es <> '' and v_es <> v_source and char_length(v_es) <= c_label_max then
    v_norm := true;
    if p_lang = any (public.translation_targets()) then
      v_tr := jsonb_set(v_tr, array[p_lang], coalesce(v_tr -> p_lang, '{}'::jsonb) || jsonb_build_object('name', v_source));
    end if;
    v_source := v_es;
  end if;
  foreach l in array public.translation_targets() loop
    continue when v_norm and l = p_lang;
    v_txt := public.translation_clean(p_texts ->> l);
    if v_txt <> '' and char_length(v_txt) <= greatest(c_max_ratio * char_length(v_source), c_min_room) then
      v_tr := jsonb_set(v_tr, array[l], coalesce(v_tr -> l, '{}'::jsonb) || jsonb_build_object('name', v_txt));
    else
      v_tr := v_tr #- array[l, 'name'];
    end if;
  end loop;
  v_tr := public.translation_compact(v_tr);
  if not public.is_translations(v_tr) then
    return 'failed:no cabe en la columna de traducciones';
  end if;
  update public.menu_categories
     set translations = v_tr,
         label = case when v_norm then v_source else label end
   where key = v_cat.key;
  if v_norm then
    perform public.log_audit('menu_items.translation_normalized', 'menu_category', v_cat.key,
      jsonb_build_object('name', v_source, 'field', 'name', 'from', p_lang));
  end if;
  return 'done';
end $$;
revoke all on function public.translation_apply_category(public.translation_jobs, text, text, jsonb) from public, anon, authenticated;

-- Lo que trae la Edge Function: {items: [{job_id, source_lang, spanish,
-- translations: {en, fr, it, de, pt, zh}}]}. Cada trabajo se aplica por su
-- lado (uno malo no tumba a los demás) y solo si sigue «running»; al final,
-- cada plato tocado queda pendiente solo si le quedan trabajos abiertos.
create or replace function public.translation_apply(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max_items    constant int := 200;
  c_max_attempts constant int := 3;
  c_reason_max   constant int := 300;
  c_spanish_max  constant int := 600;
  v_items   jsonb := case when jsonb_typeof(p) = 'object' then p -> 'items' end;
  v_entry   jsonb;
  v_job     public.translation_jobs%rowtype;
  v_lang    text;
  v_es      text;
  v_texts   jsonb;
  v_status  text;
  v_dishes  text[] := '{}';
  v_results jsonb := '[]'::jsonb;
  v_done    int := 0;
  v_skipped int := 0;
  v_failed  int := 0;
begin
  if v_items is null or jsonb_typeof(v_items) <> 'array' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Las traducciones llegan como una lista de 1 a 200 trabajos (items).');
  end if;
  if jsonb_array_length(v_items) not between 1 and c_max_items then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Las traducciones llegan como una lista de 1 a 200 trabajos (items).');
  end if;
  -- Lo que se escribe aquí no vuelve a encolar ni a marcar el plato.
  perform set_config('ojo.translation_apply', 'on', true);
  for v_entry in select e from jsonb_array_elements(v_items) e loop
    v_status := null;
    v_job := null;
    if jsonb_typeof(v_entry) = 'object' then
      select * into v_job from public.translation_jobs where id = public.try_uuid(v_entry ->> 'job_id');
    end if;
    if v_job.id is null or v_job.status <> 'running' then
      v_results := v_results || jsonb_build_array(jsonb_build_object('job_id', v_entry ->> 'job_id', 'status', 'ignored'));
      continue;
    end if;
    -- El mismo orden que el guardado del panel (la fila y después la cola):
    -- así no se traban.
    if v_job.entity = 'menu_item' then
      perform 1 from public.menu_items where id = public.try_uuid(v_job.entity_id) for update;
      v_dishes := v_dishes || v_job.entity_id;
    elsif v_job.entity = 'menu_item_component' then
      perform 1 from public.menu_item_components where id = public.try_uuid(v_job.entity_id) for update;
    else
      perform 1 from public.menu_categories where key = v_job.entity_id for update;
    end if;
    select * into v_job from public.translation_jobs where id = v_job.id for update;
    if v_job.status <> 'running' then
      v_results := v_results || jsonb_build_array(jsonb_build_object('job_id', v_job.id, 'status', 'ignored'));
      continue;
    end if;
    v_lang := lower(coalesce(nullif(btrim(coalesce(v_entry ->> 'source_lang', '')), ''), 'es'));
    v_texts := case when jsonb_typeof(v_entry -> 'translations') = 'object' then v_entry -> 'translations' end;
    v_es := case when jsonb_typeof(v_entry -> 'spanish') = 'string'
                  and char_length(v_entry ->> 'spanish') <= c_spanish_max then v_entry ->> 'spanish' end;
    if v_lang !~ '^[a-z]{2,3}$' then
      v_status := 'failed:el idioma de origen no es un código de idioma';
    elsif v_texts is null or exists (select 1 from jsonb_each(v_texts) t
                                      where jsonb_typeof(t.value) not in ('string', 'null')) then
      v_status := 'failed:las traducciones no tienen la forma esperada';
    else
      begin
        v_status := case v_job.entity
          when 'menu_item' then public.translation_apply_dish(v_job, v_lang, v_es, v_texts)
          when 'menu_item_component' then public.translation_apply_component(v_job, v_lang, v_es, v_texts)
          else public.translation_apply_category(v_job, v_lang, v_es, v_texts) end;
      exception when others then
        v_status := 'failed:' || sqlerrm;
      end;
    end if;
    if v_status like 'failed:%' then
      v_failed := v_failed + 1;
      update public.translation_jobs
         set status = case when attempts >= c_max_attempts then 'failed' else 'pending' end,
             last_error = left(substr(v_status, 8), c_reason_max), updated_at = now()
       where id = v_job.id;
    else
      if v_status = 'done' then v_done := v_done + 1; else v_skipped := v_skipped + 1; end if;
      update public.translation_jobs
         set status = v_status, source_lang = case when v_status = 'done' then v_lang end,
             last_error = null, updated_at = now(),
             done_at = case when v_status = 'done' then now() end
       where id = v_job.id;
    end if;
    v_results := v_results || jsonb_build_array(jsonb_build_object('job_id', v_job.id,
      'status', case when v_status like 'failed:%' then 'failed' else v_status end));
  end loop;
  update public.menu_items m
     set translation_pending = q.open
    from (select d.id, exists (select 1 from public.translation_jobs j
                                where j.entity = 'menu_item' and j.entity_id = d.id::text
                                  and j.status in ('pending', 'running')) as open
            from (select distinct public.try_uuid(x) as id from unnest(v_dishes) x) d) q
   where m.id = q.id and m.translation_pending is distinct from q.open;
  perform set_config('ojo.translation_apply', 'off', true);
  return jsonb_build_object('ok', true, 'done', v_done, 'skipped', v_skipped, 'failed', v_failed,
                            'results', v_results);
end $$;
revoke all on function public.translation_apply(jsonb) from public, anon, authenticated;
grant execute on function public.translation_apply(jsonb) to service_role;

-- ---------------------------------------------------------------------
-- 5) Para el panel (B7.8): cómo va la cola y reintentar lo que falló
-- ---------------------------------------------------------------------
create or replace function public.translation_queue_status()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_tenant uuid := public.current_tenant_id();
  v_month  timestamptz := date_trunc('month', now() at time zone 'America/Guayaquil') at time zone 'America/Guayaquil';
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el dueño ve la cola de traducción.');
  end if;
  return jsonb_build_object('ok', true,
    'engine', public.translation_engine(),
    'pending', (select count(*) from public.translation_jobs
                 where tenant_id = v_tenant and status in ('pending', 'running')),
    'failed', (select count(*) from public.translation_jobs where tenant_id = v_tenant and status = 'failed'),
    'done_month', (select count(*) from public.translation_jobs
                    where tenant_id = v_tenant and status = 'done' and done_at >= v_month),
    'last_error', (select last_error from public.translation_jobs
                    where tenant_id = v_tenant and last_error is not null and status in ('pending', 'failed')
                    order by updated_at desc limit 1),
    'month_spent', public.ai_translation_spent_this_month(),
    'month_cap', public.ai_translation_cap());
end $$;
revoke all on function public.translation_queue_status() from public, anon;
grant execute on function public.translation_queue_status() to authenticated;

-- Otra vez a la cola: los trabajos que fallaron tres veces y lo que la IA
-- no pudo traducir (quedó en español con su huella), como «Reintentar» del
-- panel con el motor del navegador.
create or replace function public.translation_retry_failed()
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_jobs   int;
  v_fields int := 0;
  v_item   public.menu_items%rowtype;
  r        record;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el dueño reintenta la traducción.');
  end if;
  if public.translation_engine() <> 'ai' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La traducción con IA está apagada: con el navegador se reintenta desde Configuración → Idiomas.');
  end if;
  update public.translation_jobs
     set status = 'pending', attempts = 0, last_error = null, updated_at = now()
   where tenant_id = public.current_tenant_id() and status = 'failed';
  get diagnostics v_jobs = row_count;
  for v_item in select * from public.menu_items where archived_at is null loop
    for r in select key as field, value #>> '{}' as source
               from jsonb_each(public.translation_item_sources(to_jsonb(v_item))) loop
      if exists (select 1 from unnest(public.translation_targets()) l
                  where public.translation_field_state(r.source, v_item.translations -> l ->> r.field,
                                                       v_item.translations_auto -> l ->> r.field) = 'failed') then
        perform public.translation_enqueue('menu_item', v_item.id::text, r.field, r.source);
        v_fields := v_fields + 1;
      end if;
    end loop;
  end loop;
  return jsonb_build_object('ok', true, 'retried', v_jobs + v_fields);
end $$;
revoke all on function public.translation_retry_failed() from public, anon;
grant execute on function public.translation_retry_failed() to authenticated;

-- ---------------------------------------------------------------------
-- 6) El tope propio de la traducción
-- ---------------------------------------------------------------------
-- El tope del mes: el del ajuste, o el máximo si no está.
create or replace function public.ai_translation_cap()
returns numeric
language sql stable
set search_path = public
as $$
  select least(greatest(coalesce(
           (select public.try_numeric(value #>> '{}') from public.app_settings
             where key = 'ai_translation_monthly_cap_usd'),
           public.ai_translation_cap_max()), 0), public.ai_translation_cap_max());
$$;
revoke all on function public.ai_translation_cap() from public, anon, authenticated;

-- Lo gastado este mes (hora de Quito) en traducir: como ai_spent_since, solo
-- del paso «translate» y los suyos (translate_reintento, translate_texts…).
create or replace function public.ai_translation_spent_this_month()
returns numeric
language plpgsql stable
set search_path = public
as $$
declare
  c_followup_hold constant interval := interval '10 minutes';
  v_from timestamptz := date_trunc('month', now() at time zone 'America/Guayaquil') at time zone 'America/Guayaquil';
begin
  return (
    select coalesce(sum(cost_usd), 0)
         + coalesce(sum(followup_usd) filter (
             where status = 'reserva' and created_at > now() - c_followup_hold), 0)
      from public.ai_runs
     where tenant_id = public.current_tenant_id()
       and (step = 'translate' or step like 'translate\_%')
       and created_at >= v_from);
end $$;
revoke all on function public.ai_translation_spent_this_month() from public, anon, authenticated;

-- ai_reserve v3: como la v2, y el paso «translate» frena primero por su
-- propio tope del mes (lo gastado en traducir también cuenta en el semanal
-- y el mensual de la IA).
create or replace function public.ai_reserve(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_week   date;
  v_step   text;
  v_model  text;
  v_usd    numeric;
  v_follow numeric;
  v_cap    numeric;
  v_spent  numeric;
  v_mcap   numeric;
  v_mspent numeric;
  v_tcap   numeric;
  v_tspent numeric;
  v_id     uuid;
begin
  if not public.ai_actor_allowed() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador gasta en la IA.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Datos de la reserva no válidos.');
  end if;
  v_week := public.try_date(p->>'week_start');
  v_step := nullif(trim(coalesce(p->>'step', '')), '');
  v_model := nullif(trim(coalesce(p->>'model', '')), '');
  -- Hacia arriba: la reserva nunca queda por debajo del peor caso.
  v_usd := public.ai_usd_ceil(p->'usd');
  -- El peor caso del crítico que sigue (la variante y la reescritura), si
  -- viene: se aparta con la llamada, en su propia columna.
  v_follow := case when p->'followup_usd' is null then 0
                   else public.ai_usd_ceil(p->'followup_usd') end;
  if v_week is null or v_step is null or char_length(v_step) > 40
     or (v_model is not null and char_length(v_model) > 80)
     or v_usd is null or v_usd <= 0 or v_follow is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Datos de la reserva no válidos.');
  end if;
  -- Un candado por negocio hasta el final de la transacción: las reservas se
  -- miran y se anotan de a una, así dos invocaciones no pasan juntas el tope.
  perform pg_advisory_xact_lock(hashtextextended('ai_reserve:' || public.current_tenant_id()::text, 0));
  v_cap := public.ai_weekly_cap();
  v_spent := public.ai_spent_this_week();
  v_mcap := public.ai_monthly_cap();
  v_mspent := public.ai_spent_this_month();
  -- B7.1: la traducción (el paso «translate» y su reintento) tiene su tope
  -- del mes, más chico; se dice primero.
  if v_step = 'translate' or v_step like 'translate\_%' then
    v_tcap := public.ai_translation_cap();
    v_tspent := public.ai_translation_spent_this_month();
    if v_tspent + v_usd + v_follow > v_tcap then
      return jsonb_build_object('ok', false, 'error', 'tope', 'cap', 'traduccion',
        'message', format('Se pasaría el tope mensual de la traducción: llevado %s + hasta %s > %s USD.',
                          round(v_tspent, 3), round(v_usd + v_follow, 3), round(v_tcap, 2)),
        'week_spent', v_spent, 'month_spent', v_mspent);
    end if;
  end if;
  -- El mensual primero: si se pasan los dos, se dice el que no se libera el
  -- lunes. 'cap' dice cuál frenó, para el panel y npm run ai:week.
  if v_mspent + v_usd + v_follow > v_mcap then
    return jsonb_build_object('ok', false, 'error', 'tope', 'cap', 'mensual',
      'message', format('Se pasaría el tope mensual: llevado %s + hasta %s > %s USD.',
                        round(v_mspent, 3), round(v_usd + v_follow, 3), round(v_mcap, 2)),
      'week_spent', v_spent, 'month_spent', v_mspent);
  end if;
  if v_spent + v_usd + v_follow > v_cap then
    return jsonb_build_object('ok', false, 'error', 'tope', 'cap', 'semanal',
      'message', format('Se pasaría el tope semanal: llevado %s + hasta %s > %s USD.',
                        round(v_spent, 3), round(v_usd + v_follow, 3), round(v_cap, 2)),
      'week_spent', v_spent, 'month_spent', v_mspent);
  end if;
  -- Quién la abre (IA-TOPE-01): la sesión del dueño o la del script, o la
  -- Edge Function por su rol (ai_reservation_owner). ai_actor_allowed ya
  -- garantiza que hay un dueño o service_role.
  insert into public.ai_runs (week_start, step, model, cost_usd, followup_usd, status, reserved_by)
  values (v_week, v_step, v_model, v_usd, v_follow, 'reserva',
          public.ai_reservation_owner())
  returning id into v_id;
  return jsonb_build_object('ok', true, 'id', v_id,
                            'week_spent', v_spent + v_usd + v_follow,
                            'month_spent', v_mspent + v_usd + v_follow);
end $$;
revoke all on function public.ai_reserve(jsonb) from public, anon;
grant execute on function public.ai_reserve(jsonb) to authenticated, service_role;

-- ---------------------------------------------------------------------
-- 7) La tarea: cada 5 minutos, solo si hay algo que traducir con la IA
-- ---------------------------------------------------------------------
-- jobs_dispatch v8: suma «translate». Con el motor del navegador, sin nada
-- en la cola o con algún tope de la IA lleno no despierta la función (así
-- cron.job_run_details no se llena de corridas vacías).
create or replace function public.jobs_dispatch(p_function text)
returns void
language plpgsql security definer
set search_path = public
as $$
declare
  -- Lo que se quedó «running» más de esto vuelve a la cola (translation_jobs_claim).
  c_stuck    constant interval := interval '15 minutes';
  -- Con menos de esto libre en un tope no cabe ni un lote de traducción (el
  -- peor caso de uno es ~0,005 USD): no se despierta la función, que si no
  -- dejaría cada 5 minutos una corrida «tope» en ai_runs.
  c_min_room constant numeric := 0.01;
begin
  if p_function not in ('sri-invoices', 'receipt-cleanup', 'compliance-reminders', 'ai-weekly', 'sources-collect',
                        'translate') then
    return;
  end if;
  -- Solo si hay algo que hacer: la cola del SRI, archivos por borrar,
  -- recordatorios por mandar o una semana de la IA que todavía no está lista.
  if p_function = 'sri-invoices' and (not public.is_module_enabled('module_facturacion')
     or cardinality(public.sri_due_invoices(1)) = 0) then
    return;
  end if;
  if p_function = 'receipt-cleanup'
     and not exists (select 1 from public.receipt_cleanup_queue where processed_at is null)
     and jsonb_array_length(public.invoices_expired(1)) = 0
     and jsonb_array_length(public.employee_documents_to_remove(1)) = 0
     and jsonb_array_length(public.compliance_receipts_to_remove(1)) = 0 then
    return;
  end if;
  if p_function = 'compliance-reminders' and not public.compliance_reminders_pending() then
    return;
  end if;
  if p_function = 'ai-weekly' and exists (
       select 1 from public.weekly_briefs
        where tenant_id = public.current_tenant_id()
          and week_start = (date_trunc('week', now() at time zone 'America/Guayaquil'))::date
          and status = 'listo') then
    return;
  end if;
  -- Sin claves de YouTube ni de Meta no hay nada que recolectar.
  if p_function = 'sources-collect' and not exists (
       select 1 from public.integration_secrets
        where tenant_id = public.current_tenant_id() and provider in ('youtube', 'meta')) then
    return;
  end if;
  -- B7.1: la traducción, solo con el motor «ai», algo en la cola y los
  -- topes con lugar (el suyo, el semanal y el mensual de la IA).
  if p_function = 'translate' and (
       public.translation_engine() <> 'ai'
       or not exists (select 1 from public.translation_jobs
                       where status = 'pending' or (status = 'running' and updated_at < now() - c_stuck))
       or public.ai_translation_spent_this_month() + c_min_room > public.ai_translation_cap()
       or public.ai_spent_this_week() + c_min_room > public.ai_weekly_cap()
       or public.ai_spent_this_month() + c_min_room > public.ai_monthly_cap()) then
    return;
  end if;
  perform public.jobs_post(p_function, jsonb_build_object('action', 'process_queue'));
end $$;
revoke all on function public.jobs_dispatch(text) from public, anon, authenticated;

do $$
declare v_job bigint;
begin
  select jobid into v_job from cron.job where jobname = 'translation-dispatch' and username = current_user;
  if v_job is null then
    perform cron.schedule('translation-dispatch', '*/5 * * * *', $c$select public.jobs_dispatch('translate')$c$);
  else
    perform cron.alter_job(job_id := v_job, schedule := '*/5 * * * *',
                           command := $c$select public.jobs_dispatch('translate')$c$);
  end if;
end $$;

-- automation_catalog v4: suma translation-dispatch (B7.1).
create or replace function public.automation_catalog()
returns table (
  jobname       text,
  title         text,
  description   text,
  category      text,
  pausable      boolean,
  schedule_kind text,
  sort_order    int
)
language sql
immutable
set search_path = public
as $$
  values
    ('sri-dispatch', 'Envío de facturas al SRI (respaldo)',
     'Cada cobro ya envía su factura al SRI en el acto. Esta tarea es el respaldo: cada minuto manda las que quedaron en cola y reintenta las que fallaron, como máximo cada 15 minutos. El SRI pide enviarlas sin demora: no se pausa ni cambia de horario.',
     'legal', false, 'fixed', 10),
    ('retention-monthly', 'Conservación de datos personales',
     'Retira los datos de contacto y de facturación que cumplieron su plazo (Configuración → Datos) y cancela los pedidos abandonados. La exige la LOPDP.',
     'legal', false, 'monthly', 20),
    ('delivery-coords-daily', 'Ubicaciones de entrega vencidas',
     'Borra las coordenadas de los domicilios que pasaron el plazo de contacto.',
     'legal', false, 'daily', 30),
    ('loyalty-unlink-daily', 'Plazo de clientes frecuentes',
     'Desvincula del programa de clientes frecuentes los pedidos de más de 24 meses.',
     'legal', false, 'daily', 40),
    ('delivery-drivers-daily', 'Motorizados dados de baja',
     'Borra los datos de los motorizados desactivados que cumplieron su plazo.',
     'legal', false, 'daily', 50),
    ('receipt-cleanup-daily', 'Archivos vencidos',
     'Borra del almacenamiento los comprobantes, los documentos del personal y las facturas que cumplieron su plazo de conservación.',
     'legal', false, 'daily', 60),
    ('audit-log-monthly', 'Plazo de la bitácora',
     'Borra las filas de la bitácora de más de 5 años.',
     'legal', false, 'monthly', 70),
    ('legal-watch-purge-monthly', 'Copias del vigilante normativo',
     'Borra las copias de fuentes oficiales de más de 400 días que no respaldan ninguna detección.',
     'legal', false, 'monthly', 80),
    ('unpaid-expiry', 'Pedidos sin pagar vencidos',
     'Cada 15 minutos cancela los pedidos nuevos que nadie pagó en el plazo de Configuración → Datos (las reservas cuentan desde su fecha), con el motivo «No llegó el pago», y devuelve su stock.',
     'negocio', true, 'fixed', 100),
    ('accounting-daily', 'Asientos contables automáticos',
     'Pasa al libro diario lo del día anterior: ventas, caja, compras, gastos y nómina. Sin la contabilidad encendida no hace nada.',
     'negocio', true, 'daily', 110),
    ('compliance-daily', 'Calendario de obligaciones',
     'Pone al día las fechas de declaraciones y pagos (SRI e IESS) y manda los recordatorios por correo.',
     'negocio', true, 'daily', 120),
    ('legal-watch-checks-daily', 'Valores legales por vencer',
     'Revisa qué valores legales de la nómina se acaban pronto o no llegaron, y deja el aviso.',
     'negocio', true, 'daily', 130),
    ('translation-dispatch', 'Traducción de la carta con IA',
     'Cada 5 minutos traduce con la IA lo que cambió en la carta (platos, opciones, ingredientes y categorías), dentro de su tope del mes. Con la traducción en el navegador, la de fábrica, no hace nada.',
     'negocio', true, 'fixed', 140),
    ('zone-stats-daily', 'Ventas por sector',
     'Recalcula las ventas por sector del mapa de Marketing.',
     'marketing', true, 'daily', 210),
    ('sources-weekly', 'Fuentes oficiales (YouTube e Instagram)',
     'Recoge las publicaciones de las cuentas que sigues en YouTube e Instagram; conviene que corra antes del lote de la IA. Sin claves no hace nada.',
     'marketing', true, 'weekly', 220),
    ('ai-weekly', 'Lote semanal de la IA',
     'Prepara las propuestas de contenido de la semana, dentro del tope de gasto. Si la semana ya está lista, no hace nada.',
     'marketing', true, 'weekly', 230)
$$;
comment on function public.automation_catalog() is
  '2.5: las tareas de pg_cron que ve el dueño en Configuración → Automatizaciones: qué hacen, tipo, si se pausan (las legales no) y qué forma de horario admiten. 3.1: sri-dispatch queda de respaldo cada minuto. B7.1: translation-dispatch cada 5 minutos.';
revoke all on function public.automation_catalog() from public, anon, authenticated;
