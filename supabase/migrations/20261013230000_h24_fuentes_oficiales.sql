-- =====================================================================
-- H24 · IA-E: fuentes oficiales (docs/16 §5, docs/21 H24).
--
--   · Dos claves más en Integraciones: youtube (clave de la API de datos
--     v3) y meta (token de larga duración + el ID de la cuenta de Instagram
--     de negocio, para Business Discovery). Sin scraping: solo las APIs
--     oficiales, y solo métricas y texto público de marcas.
--   · La Edge Function sources-collect (service_role, regla S14) trae las
--     publicaciones recientes de cada cuenta vigilada y las guarda con
--     collector_upsert_posts (la misma tabla competitor_posts de la captura
--     asistida: la misma URL se actualiza, no se duplica); cada corrida
--     queda en source_runs. pg_cron la despierta los lunes a las 05:30 de
--     Quito, media hora antes del lote de la IA (H23b); el dueño también
--     puede pedirla desde Marketing → Competencia.
--   · TikTok queda documentado (Research API académica, sujeta a
--     aprobación): la captura asistida sigue valiendo para todas las redes.
-- Idempotente y no destructiva.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) Integraciones: youtube y meta
-- ---------------------------------------------------------------------
alter table public.integration_secrets drop constraint if exists integration_secrets_provider_check;
alter table public.integration_secrets
  add constraint integration_secrets_provider_check
  check (provider in ('anthropic', 'email', 'youtube', 'meta'));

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

-- ---------------------------------------------------------------------
-- 2) Las corridas del recolector
-- ---------------------------------------------------------------------
create table if not exists public.source_runs (
  id           uuid primary key default gen_random_uuid(),
  tenant_id    uuid not null default public.current_tenant_id()
               references public.tenants(id) on delete cascade,
  platform     text not null check (platform in ('instagram', 'youtube')),
  status       text not null check (status in ('ok', 'fallido', 'sin_clave')),
  competitors  integer not null default 0 check (competitors >= 0),
  fetched      integer not null default 0 check (fetched >= 0),
  inserted     integer not null default 0 check (inserted >= 0),
  updated      integer not null default 0 check (updated >= 0),
  note         text check (note is null or char_length(note) <= 300),
  triggered_by text not null default 'manual' check (triggered_by in ('cron', 'manual')),
  started_at   timestamptz not null default now()
);
create index if not exists source_runs_recent_idx on public.source_runs (tenant_id, platform, started_at desc);
comment on table public.source_runs is
  'H24: cada corrida del recolector de fuentes oficiales (YouTube, Instagram): cuántas cuentas, cuántas publicaciones y cómo terminó. Sin datos personales.';
alter table public.source_runs enable row level security;
revoke all on public.source_runs from anon;
revoke insert, update, delete, truncate on public.source_runs from authenticated;
drop policy if exists source_runs_admin_select on public.source_runs;
create policy source_runs_admin_select on public.source_runs
  for select to authenticated using ((select public.is_admin()) and tenant_id = public.current_tenant_id());

-- ---------------------------------------------------------------------
-- 3) Lo que el recolector lee y escribe (solo service_role)
-- ---------------------------------------------------------------------
-- Las cuentas activas de una red y la ventana: los últimos 8 días del
-- calendario de Ecuador (la semana anterior entera más un día de margen),
-- hasta 25 publicaciones por cuenta.
create or replace function public.collector_targets(p_platform text)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_window_days constant integer := 8;
  c_per_account constant integer := 25;
begin
  if p_platform not in ('instagram', 'youtube') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Solo se recolectan Instagram y YouTube por su API oficial.');
  end if;
  return jsonb_build_object(
    'ok', true,
    'platform', p_platform,
    'since', (now() at time zone 'America/Guayaquil')::date - c_window_days,
    'limit', c_per_account,
    'accounts', coalesce((
      select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'handle', c.handle, 'is_own', c.is_own)
                       order by c.name)
        from public.competitors c
       where c.tenant_id = public.current_tenant_id() and c.platform = p_platform and c.active), '[]'::jsonb));
end $$;
revoke all on function public.collector_targets(text) from public, anon, authenticated;
grant execute on function public.collector_targets(text) to service_role;

-- Guarda las publicaciones traídas: la misma URL se actualiza (métricas
-- nuevas), lo inválido se salta y se cuenta. Las cuentas que recibieron
-- publicaciones por la API quedan marcadas (source = 'api').
create or replace function public.collector_upsert_posts(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max_posts constant integer := 500;
  v_platform text := p->>'platform';
  v_post     jsonb;
  v_comp     uuid;
  v_type     text;
  v_at       timestamptz;
  v_inserted integer := 0;
  v_updated  integer := 0;
  v_skipped  integer := 0;
  v_new      boolean;
  v_touched  uuid[] := '{}';
begin
  if p is null or jsonb_typeof(p) <> 'object' or v_platform not in ('instagram', 'youtube')
     or jsonb_typeof(coalesce(p->'posts', 'null'::jsonb)) <> 'array'
     or jsonb_array_length(p->'posts') > c_max_posts then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'La red o la lista de publicaciones no tiene la forma esperada (máximo 500).');
  end if;
  for v_post in select * from jsonb_array_elements(p->'posts')
  loop
    v_comp := public.try_uuid(v_post->>'competitor_id');
    v_type := v_post->>'post_type';
    v_at := public.try_timestamptz(v_post->>'published_at');
    if v_comp is null or v_at is null
       or v_type not in ('video_corto', 'video_largo', 'carrusel', 'foto', 'en_vivo', 'texto')
       or coalesce(v_post->>'url', '') !~ '^https://' or char_length(v_post->>'url') > 500
       or coalesce(public.try_int(coalesce(v_post->>'likes', '0')), -1) < 0
       or coalesce(public.try_int(coalesce(v_post->>'comments', '0')), -1) < 0
       or (v_post->>'views' is not null and coalesce(public.try_int(v_post->>'views'), -1) < 0)
       or not exists (select 1 from public.competitors c
                       where c.id = v_comp and c.tenant_id = public.current_tenant_id()
                         and c.platform = v_platform) then
      v_skipped := v_skipped + 1;
      continue;
    end if;
    insert into public.competitor_posts
      (competitor_id, url, post_type, published_at, views, likes, comments, shares, saves, caption_public)
    values (v_comp, v_post->>'url', v_type, v_at,
            public.try_int(v_post->>'views'),
            coalesce(public.try_int(v_post->>'likes'), 0),
            coalesce(public.try_int(v_post->>'comments'), 0),
            public.try_int(v_post->>'shares'), public.try_int(v_post->>'saves'),
            left(nullif(btrim(coalesce(v_post->>'caption_public', '')), ''), 2200))
    on conflict (tenant_id, url) do update
       set views = coalesce(excluded.views, public.competitor_posts.views),
           likes = excluded.likes,
           comments = excluded.comments,
           shares = coalesce(excluded.shares, public.competitor_posts.shares),
           saves = coalesce(excluded.saves, public.competitor_posts.saves),
           caption_public = coalesce(excluded.caption_public, public.competitor_posts.caption_public)
    returning (xmax = 0) into v_new;
    if v_new then v_inserted := v_inserted + 1; else v_updated := v_updated + 1; end if;
    v_touched := array_append(v_touched, v_comp);
  end loop;
  update public.competitors set source = 'api'
   where id = any (v_touched) and source <> 'api';
  return jsonb_build_object('ok', true, 'inserted', v_inserted, 'updated', v_updated, 'skipped', v_skipped);
end $$;
revoke all on function public.collector_upsert_posts(jsonb) from public, anon, authenticated;
grant execute on function public.collector_upsert_posts(jsonb) to service_role;

-- Cada corrida queda anotada (la pantalla muestra la última por red).
create or replace function public.collector_record_run(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare v_id uuid;
begin
  if p is null or jsonb_typeof(p) <> 'object'
     or p->>'platform' not in ('instagram', 'youtube')
     or p->>'status' not in ('ok', 'fallido', 'sin_clave')
     or coalesce(p->>'triggered_by', 'manual') not in ('cron', 'manual') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Datos de la corrida no válidos.');
  end if;
  insert into public.source_runs (platform, status, competitors, fetched, inserted, updated, note, triggered_by)
  values (p->>'platform', p->>'status',
          greatest(0, coalesce(public.try_int(p->>'competitors'), 0)),
          greatest(0, coalesce(public.try_int(p->>'fetched'), 0)),
          greatest(0, coalesce(public.try_int(p->>'inserted'), 0)),
          greatest(0, coalesce(public.try_int(p->>'updated'), 0)),
          left(nullif(p->>'note', ''), 300), coalesce(p->>'triggered_by', 'manual'))
  returning id into v_id;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.collector_record_run(jsonb) from public, anon, authenticated;
grant execute on function public.collector_record_run(jsonb) to service_role;

-- ---------------------------------------------------------------------
-- 4) El despertador: lunes 05:30 de Quito (10:30 UTC), antes del lote
-- ---------------------------------------------------------------------
create or replace function public.jobs_dispatch(p_function text)
returns void
language plpgsql security definer
set search_path = public
as $$
declare
  v_base  text;
  v_token text;
begin
  if p_function not in ('sri-invoices', 'receipt-cleanup', 'compliance-reminders', 'ai-weekly', 'sources-collect') then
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
  select decrypted_secret into v_base from vault.decrypted_secrets where name = 'jobs_base_url';
  select decrypted_secret into v_token from vault.decrypted_secrets where name = 'jobs_dispatch_token';
  if v_base is null or v_token is null then
    return;
  end if;
  perform net.http_post(
    url := rtrim(v_base, '/') || '/' || p_function,
    body := jsonb_build_object('action', 'process_queue'),
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-dispatch-token', v_token),
    timeout_milliseconds := 30000);
end $$;
revoke all on function public.jobs_dispatch(text) from public, anon, authenticated;

do $$
begin
  if exists (select 1 from cron.job where jobname = 'sources-weekly') then
    perform cron.unschedule('sources-weekly');
  end if;
  perform cron.schedule('sources-weekly', '30 10 * * 1', $c$select public.jobs_dispatch('sources-collect')$c$);
end $$;
