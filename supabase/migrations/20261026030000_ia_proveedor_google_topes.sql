-- =====================================================================
-- Configuración → IA: Google como proveedor y los topes por proveedor
-- (B8.5 del plan de cierre, P4; docs/16 §8 y §11). Sin publicar, como B8.2.
--
-- 1) Google (Gemini) se guarda como integración ('google'). Su clave no se
--    valida por su forma (Google no la documenta y hay varios tipos, B8.1):
--    basta el largo y los caracteres, y la Edge Function `integrations` la
--    prueba listando los modelos (sin costo). La de YouTube, con el mismo
--    criterio.
-- 2) ai_runs.provider: 'anthropic' (Claude) o 'google', que solo anota los
--    pasos de medios (imagen, video).
-- 3) Lo gastado por proveedor y paso: ai_spent_since(desde, proveedor, paso).
--    Los topes de Claude (semanal, mensual y el de la traducción) cuentan
--    solo lo de Claude; las imágenes tienen su tope semanal (0 a 0,50 USD) y
--    el video el suyo mensual (0 a 4), aparte del mensual de 6 (Q-B8.2), con
--    el total del mes a la vista.
-- 4) ai_reserve v5: frena con el tope que toca a cada proveedor y paso
--    ({error:'tope', cap:'imagenes_semanal' | 'video_mensual'}).
-- 5) ai_log_run v7: guarda el proveedor de lo que no tenía reserva; la que
--    cierra una reserva conserva su paso y su proveedor.
-- 6) ai_budget_status v3: los seis montos (Claude en la semana y en el mes,
--    la traducción, las imágenes, el video y el total del mes) junto a los
--    cuatro de antes.
-- 7) ai_recent_stops(limit): los últimos frenos de la IA, para el panel.
-- 8) validate_app_setting: los topes de imágenes y video, el modo del video
--    (copiar el prompt o la API) y el tamaño de las imágenes (1K o 2K), con
--    sus valores de fábrica sembrados.
--
-- Idempotente y no destructiva: if not exists, create or replace, los CHECK
-- se rehacen con su nombre y ai_spent_since cambia de firma (la vieja se
-- borra: era interna y la llaman solo estas funciones).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) Google como integración
-- ---------------------------------------------------------------------
alter table public.integration_secrets drop constraint if exists integration_secrets_provider_check;
alter table public.integration_secrets add constraint integration_secrets_provider_check
  check (provider in ('anthropic', 'email', 'youtube', 'meta', 'payphone', 'google'));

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
  -- B8.5: las claves de Google (YouTube y Gemini) no se validan por su forma
  -- (Google no la documenta y hay claves de varios tipos, B8.1): el largo y
  -- los caracteres; la Edge Function la prueba con Google antes de guardarla.
  if p_provider in ('youtube', 'google') then
    if char_length(coalesce(p_value, '')) not between 20 and 200 or p_value !~ '^[A-Za-z0-9._-]+$' then
      return case when p_provider = 'youtube'
        then 'Pega la clave de la API de YouTube completa: cópiala desde Google Cloud.'
        else 'Pega la clave de la API de Gemini completa: cópiala desde Google AI Studio.' end;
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

-- ---------------------------------------------------------------------
-- 2) El proveedor de cada corrida
-- ---------------------------------------------------------------------
alter table public.ai_runs add column if not exists provider text not null default 'anthropic';
alter table public.ai_runs drop constraint if exists ai_runs_provider_check;
alter table public.ai_runs add constraint ai_runs_provider_check
  check (provider in ('anthropic', 'google')
         and (provider = 'anthropic' or split_part(step, '_', 1) in ('imagen', 'video')));
comment on column public.ai_runs.provider is
  'B8.5: quién cobró la llamada: anthropic (Claude) o google (imágenes y video). Cada uno tiene sus topes.';
create index if not exists ai_runs_provider_idx on public.ai_runs (tenant_id, provider, created_at);

-- ---------------------------------------------------------------------
-- 3) Los topes de los medios y lo gastado por proveedor
-- ---------------------------------------------------------------------
-- Los máximos que fijó el dueño (Q-B8.1 b y Q-B8.2): las imágenes, 0,50 por
-- semana; el video, 4 por mes. Inmutables, como el semanal y el mensual.
create or replace function public.ai_image_weekly_cap_max()
returns numeric
language sql immutable
set search_path = public
as $$
  select 0.5::numeric;
$$;
revoke all on function public.ai_image_weekly_cap_max() from public, anon, authenticated;

create or replace function public.ai_video_monthly_cap_max()
returns numeric
language sql immutable
set search_path = public
as $$
  select 4::numeric;
$$;
revoke all on function public.ai_video_monthly_cap_max() from public, anon, authenticated;

-- El tope de cada uno, recortado a su máximo. Sin valor: las imágenes, su
-- máximo; el video, 0 (por la API solo con el piloto hecho, Q-B8.1 a).
create or replace function public.ai_image_weekly_cap()
returns numeric
language sql stable
set search_path = public
as $$
  select least(greatest(coalesce(
           (select public.try_numeric(value #>> '{}') from public.app_settings
             where key = 'ai_image_weekly_budget_usd'),
           public.ai_image_weekly_cap_max()), 0), public.ai_image_weekly_cap_max());
$$;
revoke all on function public.ai_image_weekly_cap() from public, anon, authenticated;

create or replace function public.ai_video_monthly_cap()
returns numeric
language sql stable
set search_path = public
as $$
  select least(greatest(coalesce(
           (select public.try_numeric(value #>> '{}') from public.app_settings
             where key = 'ai_video_monthly_budget_usd'),
           0), 0), public.ai_video_monthly_cap_max());
$$;
revoke all on function public.ai_video_monthly_cap() from public, anon, authenticated;

-- Lo gastado desde un momento, de un proveedor (null = todos) y, si se dice,
-- de un paso (con sus reintentos: «imagen» cuenta «imagen_reintento»). La
-- regla de siempre: lo anotado más, en una reserva de menos de 10 minutos, la
-- parte del crítico que todavía puede correr.
drop function if exists public.ai_spent_since(timestamptz);
create or replace function public.ai_spent_since(
  p_from timestamptz,
  p_provider text default 'anthropic',
  p_step text default null
)
returns numeric
language plpgsql stable
set search_path = public
as $$
declare
  -- Más que la vida de un worker de la Edge Function (150 s) y que una
  -- llamada de npm run ai:week (se corta a los 240 s).
  c_followup_hold constant interval := interval '10 minutes';
begin
  if p_from is null then
    raise exception 'ai_spent_since: falta desde cuándo se cuenta lo gastado';
  end if;
  return (
    select coalesce(sum(cost_usd), 0)
         + coalesce(sum(followup_usd) filter (
             where status = 'reserva' and created_at > now() - c_followup_hold), 0)
      from public.ai_runs
     where tenant_id = public.current_tenant_id()
       and created_at >= p_from
       and (p_provider is null or provider = p_provider)
       and (p_step is null or step = p_step or step like p_step || '\_%'));
end $$;
revoke all on function public.ai_spent_since(timestamptz, text, text) from public, anon, authenticated;

-- Claude: la semana y el mes de Quito, solo lo suyo (las imágenes y el video
-- no le quitan lugar, Q-B8.2).
create or replace function public.ai_spent_this_week()
returns numeric
language sql stable
set search_path = public
as $$
  select public.ai_spent_since(
           date_trunc('week', now() at time zone 'America/Guayaquil')
           at time zone 'America/Guayaquil', 'anthropic');
$$;
revoke all on function public.ai_spent_this_week() from public, anon, authenticated;

create or replace function public.ai_spent_this_month()
returns numeric
language sql stable
set search_path = public
as $$
  select public.ai_spent_since(
           date_trunc('month', now() at time zone 'America/Guayaquil')
           at time zone 'America/Guayaquil', 'anthropic');
$$;
revoke all on function public.ai_spent_this_month() from public, anon, authenticated;

-- La traducción (B7.1), con la misma regla: el paso «translate» de Claude.
create or replace function public.ai_translation_spent_this_month()
returns numeric
language sql stable
set search_path = public
as $$
  select public.ai_spent_since(
           date_trunc('month', now() at time zone 'America/Guayaquil')
           at time zone 'America/Guayaquil', 'anthropic', 'translate');
$$;
revoke all on function public.ai_translation_spent_this_month() from public, anon, authenticated;

create or replace function public.ai_image_spent_this_week()
returns numeric
language sql stable
set search_path = public
as $$
  select public.ai_spent_since(
           date_trunc('week', now() at time zone 'America/Guayaquil')
           at time zone 'America/Guayaquil', 'google', 'imagen');
$$;
revoke all on function public.ai_image_spent_this_week() from public, anon, authenticated;

create or replace function public.ai_video_spent_this_month()
returns numeric
language sql stable
set search_path = public
as $$
  select public.ai_spent_since(
           date_trunc('month', now() at time zone 'America/Guayaquil')
           at time zone 'America/Guayaquil', 'google', 'video');
$$;
revoke all on function public.ai_video_spent_this_month() from public, anon, authenticated;

-- El total del mes, de todos los proveedores: lo que el dueño ve sumado.
create or replace function public.ai_total_spent_this_month()
returns numeric
language sql stable
set search_path = public
as $$
  select public.ai_spent_since(
           date_trunc('month', now() at time zone 'America/Guayaquil')
           at time zone 'America/Guayaquil', null);
$$;
revoke all on function public.ai_total_spent_this_month() from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 4) ai_reserve v5: el tope de cada proveedor
-- ---------------------------------------------------------------------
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
  v_provider text;
  v_kind   text;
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
  -- B8.5: quién cobra la llamada; Google solo en los pasos de medios.
  v_provider := coalesce(nullif(trim(coalesce(p->>'provider', '')), ''), 'anthropic');
  -- F-113: el paso en minúsculas; si no, «Translate» no pasaría por el tope de la traducción.
  if v_week is null or v_step is null or v_step !~ '^[a-z][a-z0-9_]{0,39}$'
     or (v_model is not null and char_length(v_model) > 80)
     or v_usd is null or v_usd <= 0 or v_follow is null
     or v_provider not in ('anthropic', 'google')
     or (v_provider = 'google' and split_part(v_step, '_', 1) not in ('imagen', 'video')) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Datos de la reserva no válidos.');
  end if;
  -- Un candado por negocio hasta el final de la transacción: las reservas se
  -- miran y se anotan de a una, así dos invocaciones no pasan juntas el tope.
  perform pg_advisory_xact_lock(hashtextextended('ai_reserve:' || public.current_tenant_id()::text, 0));
  -- B8.5: Google (imágenes y video) frena con sus propios topes, aparte de
  -- los de Claude (Q-B8.2): las imágenes por semana y el video por mes.
  if v_provider = 'google' then
    v_kind := split_part(v_step, '_', 1);
    if v_kind = 'imagen' then
      v_cap := public.ai_image_weekly_cap();
      v_spent := public.ai_image_spent_this_week();
    else
      v_cap := public.ai_video_monthly_cap();
      v_spent := public.ai_video_spent_this_month();
    end if;
    if v_spent + v_usd + v_follow > v_cap then
      return jsonb_build_object('ok', false, 'error', 'tope',
        'cap', case when v_kind = 'imagen' then 'imagenes_semanal' else 'video_mensual' end,
        'message', format(case when v_kind = 'imagen'
                               then 'Se pasaría el tope semanal de las imágenes: llevado %s + hasta %s > %s USD.'
                               else 'Se pasaría el tope mensual del video: llevado %s + hasta %s > %s USD.' end,
                          round(v_spent, 3), round(v_usd + v_follow, 3), round(v_cap, 2)),
        'spent', v_spent);
    end if;
    insert into public.ai_runs (week_start, step, model, cost_usd, followup_usd, status, reserved_by, provider)
    values (v_week, v_step, v_model, v_usd, v_follow, 'reserva', public.ai_reservation_owner(), 'google')
    returning id into v_id;
    return jsonb_build_object('ok', true, 'id', v_id, 'spent', v_spent + v_usd + v_follow,
                              'week_spent', public.ai_spent_this_week(),
                              'month_spent', public.ai_spent_this_month());
  end if;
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
-- 5) ai_log_run v7: el proveedor de cada corrida
-- ---------------------------------------------------------------------
create or replace function public.ai_log_run(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  -- El largo de ai_runs.note (ai_runs_note_check).
  c_note_max constant integer := 300;
  v_week   date;
  v_step   text;
  v_model  text;
  v_in     integer;
  v_out    integer;
  v_cost   numeric;
  v_status text;
  v_ms     integer;
  v_hold   uuid;
  v_note   text;
  v_provider text;
  v_id     uuid;
begin
  if not public.ai_actor_allowed() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador registra corridas de la IA.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Datos de la corrida no válidos.');
  end if;
  v_week := public.try_date(p->>'week_start');
  v_step := nullif(trim(coalesce(p->>'step', '')), '');
  v_model := nullif(trim(coalesce(p->>'model', '')), '');
  v_in := public.try_int(p->>'input_tokens');
  v_out := public.try_int(p->>'output_tokens');
  -- Hacia arriba: el gasto anotado nunca queda por debajo del real.
  v_cost := public.ai_usd_ceil(p->'cost_usd');
  v_status := coalesce(p->>'status', 'ok');
  v_ms := public.try_int(p->>'duration_ms');
  v_hold := public.try_uuid(p->>'reservation_id');
  -- B8.5: quién cobró la llamada (sin decirlo, Claude, como hasta ahora).
  v_provider := coalesce(nullif(trim(coalesce(p->>'provider', '')), ''), 'anthropic');
  if v_week is null or v_step is null or v_step !~ '^[a-z][a-z0-9_]{0,39}$'
     or (v_model is not null and char_length(v_model) > 80)
     or v_in is null or v_in < 0 or v_out is null or v_out < 0
     or v_cost is null
     or v_status not in ('ok', 'fallido', 'tope', 'omitido')
     or (p->>'duration_ms' is not null and (v_ms is null or v_ms < 0))
     or (p->>'reservation_id' is not null and v_hold is null)
     or v_provider not in ('anthropic', 'google')
     or (v_provider = 'google' and split_part(v_step, '_', 1) not in ('imagen', 'video')) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Datos de la corrida no válidos.');
  end if;
  -- La nota del freno: un texto (o null) de hasta 300 caracteres; se mira el
  -- tipo antes de leerla y sin espacios a los lados; vacía es sin nota.
  v_note := case when jsonb_typeof(p->'note') = 'string'
                 then nullif(btrim(p->>'note'), '') end;
  if (p->'note' is not null and jsonb_typeof(p->'note') not in ('string', 'null'))
     or char_length(v_note) > c_note_max then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('La nota de la corrida es un texto de hasta %s caracteres.', c_note_max));
  end if;
  if v_hold is not null then
    -- F-113: la corrida conserva el paso de su reserva (si no, lo reservado
    -- como «translate» se podía anotar como otro paso y salir del tope).
    if exists (select 1 from public.ai_runs
                where id = v_hold and status = 'reserva'
                  and tenant_id = public.current_tenant_id()
                  and (step <> v_step or provider <> v_provider)) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'La corrida tiene que conservar el paso y el proveedor de su reserva.');
    end if;
    -- La reserva de ai_reserve pasa a ser la corrida, con lo que de verdad
    -- costó; la parte del crítico se suelta (él reserva la suya al llamar).
    -- Solo la cierra la sesión que la abrió (IA-TOPE-01): otra, aunque sea
    -- del mismo dueño, recibe not_found y la reserva sigue a su peor caso.
    -- Con «=», una reserva sin dueño (anterior a esta migración) no la
    -- cierra nadie.
    update public.ai_runs
       set week_start = v_week, step = v_step, model = v_model,
           input_tokens = v_in, output_tokens = v_out, cost_usd = v_cost,
           followup_usd = 0, status = v_status, duration_ms = v_ms, note = v_note
     where id = v_hold and status = 'reserva'
       and tenant_id = public.current_tenant_id()
       and reserved_by = public.ai_reservation_owner()
    returning id into v_id;
    if v_id is null then
      return jsonb_build_object('ok', false, 'error', 'not_found',
        'message', 'Esa reserva de la IA no existe o ya se cerró.');
    end if;
  else
    insert into public.ai_runs (week_start, step, model, input_tokens, output_tokens, cost_usd, status, duration_ms, note, provider)
    values (v_week, v_step, v_model, v_in, v_out, v_cost, v_status, v_ms, v_note, v_provider)
    returning id into v_id;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id,
                            'week_spent', public.ai_spent_this_week(),
                            'month_spent', public.ai_spent_this_month());
end $$;

revoke all on function public.ai_log_run(jsonb) from public, anon;
grant execute on function public.ai_log_run(jsonb) to authenticated, service_role;

-- ---------------------------------------------------------------------
-- 6) ai_budget_status v3: los seis montos
-- ---------------------------------------------------------------------
create or replace function public.ai_budget_status()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
begin
  if not public.ai_actor_allowed() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador ve el gasto de la IA.');
  end if;
  return jsonb_build_object('ok', true,
    -- Claude en la semana y en el mes (como antes: Contenido y npm run ai:week los leen así).
    'cap', public.ai_weekly_cap(),
    'spent', public.ai_spent_this_week(),
    'month_cap', public.ai_monthly_cap(),
    'month_spent', public.ai_spent_this_month(),
    -- B8.5: la traducción, las imágenes y el video, cada uno con su tope, y el total del mes.
    'translation_cap', public.ai_translation_cap(),
    'translation_spent', public.ai_translation_spent_this_month(),
    'image_cap', public.ai_image_weekly_cap(),
    'image_spent', public.ai_image_spent_this_week(),
    'video_cap', public.ai_video_monthly_cap(),
    'video_spent', public.ai_video_spent_this_month(),
    'total_month_spent', public.ai_total_spent_this_month());
end $$;
revoke all on function public.ai_budget_status() from public, anon;
grant execute on function public.ai_budget_status() to authenticated, service_role;

-- ---------------------------------------------------------------------
-- 7) ai_recent_stops: los últimos frenos, para Configuración → IA
-- ---------------------------------------------------------------------
create or replace function public.ai_recent_stops(p_limit integer)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_max constant integer := 50;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador ve los frenos de la IA.');
  end if;
  if p_limit is null or p_limit not between 1 and c_max then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('Se piden de 1 a %s frenos.', c_max));
  end if;
  -- Un freno es una corrida que paró (un tope) o no sirvió, con su motivo.
  return jsonb_build_object('ok', true, 'stops', coalesce((
    select jsonb_agg(jsonb_build_object('at', r.created_at, 'step', r.step,
                                        'provider', r.provider, 'status', r.status,
                                        'note', r.note)
                     order by r.created_at desc)
      from (select created_at, step, provider, status, note
              from public.ai_runs
             where tenant_id = public.current_tenant_id()
               and status in ('tope', 'fallido') and note is not null
             order by created_at desc
             limit p_limit) r), '[]'::jsonb));
end $$;
revoke all on function public.ai_recent_stops(integer) from public, anon;
grant execute on function public.ai_recent_stops(integer) to authenticated;

-- ---------------------------------------------------------------------
-- 8) Los ajustes nuevos y sus valores de fábrica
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
  elsif p_key = 'ai_image_weekly_budget_usd' then
    -- B8.5: las imágenes con IA tienen su tope semanal, aparte de los de Claude.
    if jsonb_typeof(p_value) = 'number'
       and public.try_numeric(v) between 0 and public.ai_image_weekly_cap_max() then
      return null;
    end if;
    return 'El tope semanal de las imágenes con IA va de 0 a 0,50 dólares.';
  elsif p_key = 'ai_video_monthly_budget_usd' then
    -- B8.5: el video con IA, su tope mensual (por la API, solo con el piloto hecho).
    if jsonb_typeof(p_value) = 'number'
       and public.try_numeric(v) between 0 and public.ai_video_monthly_cap_max() then
      return null;
    end if;
    return 'El tope mensual del video con IA va de 0 a 4 dólares.';
  elsif p_key = 'ai_video_mode' then
    -- Q-B8.1 a: el video, primero copiando el prompt; por la API, después del piloto.
    if jsonb_typeof(p_value) = 'string' and v in ('copiar_prompt', 'api') then return null; end if;
    return 'El video se hace copiando el prompt (copiar_prompt) o por la API de Google (api).';
  elsif p_key = 'ai_image_size' then
    if jsonb_typeof(p_value) = 'string' and v in ('1K', '2K') then return null; end if;
    return 'El tamaño de las imágenes con IA es 1K o 2K.';
  end if;
  return 'Clave de configuración desconocida.';
end $$;

revoke all on function public.validate_app_setting(text, jsonb) from public, anon, authenticated;

-- Cada clave nace sembrada: el panel muestra solo las que la base devuelve.
insert into public.app_settings (key, value) values
  ('ai_image_weekly_budget_usd', '0.5'::jsonb),
  ('ai_video_monthly_budget_usd', '0'::jsonb),
  ('ai_video_mode', '"copiar_prompt"'::jsonb),
  ('ai_image_size', '"1K"'::jsonb)
on conflict (key) do nothing;
