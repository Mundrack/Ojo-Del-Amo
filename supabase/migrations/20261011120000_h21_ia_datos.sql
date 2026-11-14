-- =====================================================================
-- H21 · IA-B: datos y números del módulo de marketing (docs/16 §10, docs/21 H21)
-- Expand: las tablas del módulo con RLS y tenant_id, la captura asistida de
-- publicaciones (sin scraping: el analista pega el enlace y las métricas que
-- ve), y los cálculos en SQL que alimentan el lote semanal de H22:
-- engagement, outliers (media + 2σ por competidor en 8 semanas) y la
-- cobertura de inventario con la cantidad a comprar. Ninguna IA corre aquí
-- (DR24: la clasificación se elige en el formulario con ayuda de reglas).
-- Idempotente y no destructiva.
--
-- Nombres: el «perfil del negocio» de docs/16 se llama aquí
-- `marketing_profile`, para no confundirlo con `business_profile` (H07, los
-- datos públicos del local). El engagement y el outlier se calculan al leer
-- (no se guardan): así nunca quedan desactualizados cuando llega otra
-- publicación del mismo competidor.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 0) Configuración (Configuración → Marketing): tope de IA y compras
-- ---------------------------------------------------------------------
insert into public.app_settings (key, value) values ('ai_weekly_budget_usd', '1'::jsonb)
  on conflict (key) do nothing;
insert into public.app_settings (key, value) values ('purchase_lead_days', '2'::jsonb)
  on conflict (key) do nothing;
insert into public.app_settings (key, value) values ('purchase_safety_days', '3'::jsonb)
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
  elsif p_key = 'ai_weekly_budget_usd' then
    if jsonb_typeof(p_value) = 'number' and public.try_numeric(v) between 0 and 50 then return null; end if;
    return 'El tope semanal de la IA va de 0 a 50 dólares.';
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
  end if;
  return 'Clave de configuración desconocida.';
end $$;
revoke all on function public.validate_app_setting(text, jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 1) marketing_profile · voz, público, pilares, frases prohibidas, metas, equipo
-- ---------------------------------------------------------------------
create table if not exists public.marketing_profile (
  tenant_id  uuid primary key default public.current_tenant_id()
             references public.tenants(id) on delete cascade,
  voice      jsonb not null default '{}'::jsonb check (jsonb_typeof(voice) = 'object'),
  audience   text check (audience is null or char_length(audience) <= 2000),
  pillars    jsonb not null default '[]'::jsonb check (jsonb_typeof(pillars) = 'array'),
  never_say  jsonb not null default '[]'::jsonb check (jsonb_typeof(never_say) = 'array'),
  goals      jsonb not null default '[]'::jsonb check (jsonb_typeof(goals) = 'array'),
  team       jsonb not null default '[]'::jsonb check (jsonb_typeof(team) = 'array'),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users(id) on delete set null
);
alter table public.marketing_profile enable row level security;
revoke all on public.marketing_profile from anon;
drop policy if exists marketing_profile_admin_all on public.marketing_profile;
create policy marketing_profile_admin_all on public.marketing_profile
  for all to authenticated
  using ((select public.is_admin()) and tenant_id = public.current_tenant_id())
  with check ((select public.is_admin()) and tenant_id = public.current_tenant_id());
comment on table public.marketing_profile is
  'Perfil de marca para la IA semanal (H21, docs/16 «business_profiles»): voz, público, pilares, frases prohibidas, metas y equipo. Solo el admin.';

-- ---------------------------------------------------------------------
-- 2) competitors · cuentas vigiladas (y las propias, is_own)
-- ---------------------------------------------------------------------
create table if not exists public.competitors (
  id         uuid primary key default gen_random_uuid(),
  tenant_id  uuid not null default public.current_tenant_id()
             references public.tenants(id) on delete cascade,
  name       text not null check (char_length(name) between 1 and 120),
  platform   text not null check (platform in ('instagram', 'tiktok', 'youtube')),
  handle     text not null check (char_length(handle) between 1 and 120),
  is_own     boolean not null default false,
  source     text not null default 'manual' check (source in ('manual', 'api')),
  active     boolean not null default true,
  created_at timestamptz not null default now(),
  constraint competitors_handle_key unique (tenant_id, platform, handle)
);
alter table public.competitors enable row level security;
revoke all on public.competitors from anon;
drop policy if exists competitors_admin_all on public.competitors;
create policy competitors_admin_all on public.competitors
  for all to authenticated
  using ((select public.is_admin()) and tenant_id = public.current_tenant_id())
  with check ((select public.is_admin()) and tenant_id = public.current_tenant_id());

-- ---------------------------------------------------------------------
-- 3) competitor_posts · captura asistida; solo métricas y texto público de marcas
-- ---------------------------------------------------------------------
create table if not exists public.competitor_posts (
  id             uuid primary key default gen_random_uuid(),
  tenant_id      uuid not null default public.current_tenant_id()
                 references public.tenants(id) on delete cascade,
  competitor_id  uuid not null references public.competitors(id) on delete cascade,
  url            text not null check (url ~ '^https://' and char_length(url) <= 500),
  post_type      text not null check (post_type in
                   ('video_corto', 'video_largo', 'carrusel', 'foto', 'en_vivo', 'texto')),
  published_at   timestamptz not null,
  views          integer check (views is null or views >= 0),
  likes          integer not null default 0 check (likes >= 0),
  comments       integer not null default 0 check (comments >= 0),
  shares         integer check (shares is null or shares >= 0),
  saves          integer check (saves is null or saves >= 0),
  caption_public text check (caption_public is null or char_length(caption_public) <= 2200),
  topic          text check (topic is null or topic in
                   ('producto', 'proceso', 'personas', 'comunidad', 'lugar', 'promocion', 'otro')),
  hook_type      text check (hook_type is null or hook_type in
                   ('pregunta', 'opinion_dividida', 'antojo_visual', 'proceso_en_marcha', 'reto',
                    'etiqueta', 'detras_de_camaras', 'oferta', 'tendencia_audio', 'sin_gancho')),
  tone           text check (tone is null or tone in
                   ('cercano', 'humor', 'premium', 'informativo', 'urgente', 'nostalgico')),
  created_by     uuid references auth.users(id) on delete set null,
  created_at     timestamptz not null default now(),
  constraint competitor_posts_url_key unique (tenant_id, url)
);
create index if not exists competitor_posts_competitor_idx
  on public.competitor_posts (competitor_id, published_at desc);
alter table public.competitor_posts enable row level security;
revoke all on public.competitor_posts from anon;
drop policy if exists competitor_posts_admin_all on public.competitor_posts;
create policy competitor_posts_admin_all on public.competitor_posts
  for all to authenticated
  using ((select public.is_admin()) and tenant_id = public.current_tenant_id())
  with check ((select public.is_admin()) and tenant_id = public.current_tenant_id());
comment on table public.competitor_posts is
  'Publicaciones de marcas registradas a mano (H21, sin scraping). Nunca datos de quienes comentan.';

-- ---------------------------------------------------------------------
-- 4) Tablas del lote semanal (las escribe el trabajo de H22/H23; el admin lee)
-- ---------------------------------------------------------------------
create table if not exists public.weekly_briefs (
  id              uuid primary key default gen_random_uuid(),
  tenant_id       uuid not null default public.current_tenant_id()
                  references public.tenants(id) on delete cascade,
  week_start      date not null,
  summary_3_lines text check (summary_3_lines is null or char_length(summary_3_lines) <= 1200),
  evidence        jsonb not null default '[]'::jsonb check (jsonb_typeof(evidence) = 'array'),
  status          text not null default 'pendiente' check (status in ('pendiente', 'listo', 'fallido')),
  created_at      timestamptz not null default now(),
  constraint weekly_briefs_week_key unique (tenant_id, week_start)
);

create table if not exists public.marketing_proposals (
  id             uuid primary key default gen_random_uuid(),
  tenant_id      uuid not null default public.current_tenant_id()
                 references public.tenants(id) on delete cascade,
  brief_id       uuid not null references public.weekly_briefs(id) on delete cascade,
  title          text not null check (char_length(title) between 1 and 200),
  format         text check (format is null or char_length(format) <= 60),
  hook           text check (hook is null or char_length(hook) <= 300),
  script_outline text check (script_outline is null or char_length(script_outline) <= 2000),
  best_time      text check (best_time is null or char_length(best_time) <= 60),
  effort         text check (effort is null or effort in ('bajo', 'medio', 'alto')),
  menu_item_id   uuid references public.menu_items(id) on delete set null,
  why            text check (why is null or char_length(why) <= 1200),
  evidence       jsonb not null default '[]'::jsonb check (jsonb_typeof(evidence) = 'array'),
  rubric_score   integer check (rubric_score is null or rubric_score between 0 and 100),
  status         text not null default 'propuesta'
                 check (status in ('propuesta', 'aprobada', 'descartada', 'publicada')),
  decided_by     uuid references auth.users(id) on delete set null,
  decline_reason text check (decline_reason is null or char_length(decline_reason) <= 500),
  result_metrics jsonb,
  created_at     timestamptz not null default now()
);
create index if not exists marketing_proposals_brief_idx on public.marketing_proposals (brief_id);

create table if not exists public.proposal_scripts (
  proposal_id uuid primary key references public.marketing_proposals(id) on delete cascade,
  tenant_id   uuid not null default public.current_tenant_id()
              references public.tenants(id) on delete cascade,
  scenes      jsonb not null default '[]'::jsonb check (jsonb_typeof(scenes) = 'array'),
  caption     text check (caption is null or char_length(caption) <= 2200),
  hashtags    jsonb not null default '[]'::jsonb check (jsonb_typeof(hashtags) = 'array'),
  duration_s  integer check (duration_s is null or duration_s between 1 and 600),
  created_at  timestamptz not null default now()
);

create table if not exists public.purchase_recommendations (
  id                uuid primary key default gen_random_uuid(),
  tenant_id         uuid not null default public.current_tenant_id()
                    references public.tenants(id) on delete cascade,
  week_start        date not null,
  inventory_item_id uuid not null references public.inventory_items(id) on delete cascade,
  suggested_qty     numeric(12,3) not null check (suggested_qty >= 0),
  coverage_days     numeric(8,1) check (coverage_days is null or coverage_days >= 0),
  reason            text check (reason is null or char_length(reason) <= 600),
  status            text not null default 'sugerida' check (status in ('sugerida', 'comprada', 'descartada')),
  created_at        timestamptz not null default now(),
  constraint purchase_recommendations_week_key unique (tenant_id, week_start, inventory_item_id)
);

create table if not exists public.ai_runs (
  id            uuid primary key default gen_random_uuid(),
  tenant_id     uuid not null default public.current_tenant_id()
                references public.tenants(id) on delete cascade,
  week_start    date not null,
  step          text not null check (char_length(step) between 1 and 40),
  model         text check (model is null or char_length(model) <= 80),
  input_tokens  integer not null default 0 check (input_tokens >= 0),
  output_tokens integer not null default 0 check (output_tokens >= 0),
  cost_usd      numeric(10,4) not null default 0 check (cost_usd >= 0),
  status        text not null default 'ok' check (status in ('ok', 'fallido', 'tope')),
  created_at    timestamptz not null default now()
);
create index if not exists ai_runs_week_idx on public.ai_runs (tenant_id, week_start);

do $$
declare
  t text;
begin
  foreach t in array array['weekly_briefs', 'marketing_proposals', 'proposal_scripts',
                           'purchase_recommendations', 'ai_runs']
  loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('revoke insert, update, delete on public.%I from authenticated', t);
    execute format('drop policy if exists %I on public.%I', t || '_admin_select', t);
    execute format(
      'create policy %I on public.%I for select to authenticated using ((select public.is_admin()) and tenant_id = public.current_tenant_id())',
      t || '_admin_select', t);
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- 5) Engagement y outliers (docs/16 §7, fórmulas de head-of-content, MIT)
-- ---------------------------------------------------------------------
-- Instagram: likes + 3·comentarios + 0,1·vistas
-- TikTok:    likes + 3·comentarios + 2·compartidos + 2·guardados + 0,05·vistas
-- YouTube:   likes + 3·comentarios + 0,05·vistas (la recencia se aplica al ordenar en H22)
create or replace function public.post_engagement(
  p_platform text, p_views integer, p_likes integer, p_comments integer,
  p_shares integer, p_saves integer
)
returns numeric
language sql immutable
set search_path = public
as $$
  select round(case p_platform
    when 'instagram' then coalesce(p_likes, 0) + 3 * coalesce(p_comments, 0) + 0.1 * coalesce(p_views, 0)
    when 'tiktok' then coalesce(p_likes, 0) + 3 * coalesce(p_comments, 0) + 2 * coalesce(p_shares, 0)
                       + 2 * coalesce(p_saves, 0) + 0.05 * coalesce(p_views, 0)
    else coalesce(p_likes, 0) + 3 * coalesce(p_comments, 0) + 0.05 * coalesce(p_views, 0)
  end, 2);
$$;
revoke all on function public.post_engagement(text, integer, integer, integer, integer, integer)
  from public, anon, authenticated;

-- Filas del tablero (interna): cada publicación del rango con su engagement y
-- si es outlier frente a las 8 semanas del mismo competidor que terminan en
-- p_to (media + 2·desviación; con menos de 5 publicaciones no se decide).
create or replace function public.competitor_board_rows(p_from date, p_to date)
returns table (
  id uuid, competitor_id uuid, competitor text, platform text, is_own boolean,
  url text, post_type text, published_at timestamptz, views integer, likes integer,
  comments integer, shares integer, saves integer, topic text, hook_type text, tone text,
  engagement numeric, baseline_mean numeric, baseline_sd numeric, baseline_n integer,
  is_outlier boolean
)
language sql stable security definer
set search_path = public
as $$
  with scored as (
    select p.*, c.name as competitor, c.platform, c.is_own,
           public.post_engagement(c.platform, p.views, p.likes, p.comments, p.shares, p.saves) as engagement
      from public.competitor_posts p
      join public.competitors c on c.id = p.competitor_id
     where p.tenant_id = public.current_tenant_id()
  ),
  baseline as (
    select s.competitor_id,
           avg(s.engagement) as mean,
           stddev_samp(s.engagement) as sd,
           count(*)::integer as n
      from scored s
     where (s.published_at at time zone 'America/Guayaquil')::date
           between p_to - 55 and p_to
     group by s.competitor_id
  )
  select s.id, s.competitor_id, s.competitor, s.platform, s.is_own, s.url, s.post_type,
         s.published_at, s.views, s.likes, s.comments, s.shares, s.saves, s.topic,
         s.hook_type, s.tone, s.engagement,
         round(b.mean, 2), round(b.sd, 2), coalesce(b.n, 0),
         case when coalesce(b.n, 0) < 5 or b.sd is null then null
              else s.engagement > b.mean + 2 * b.sd end
    from scored s
    left join baseline b on b.competitor_id = s.competitor_id
   where (s.published_at at time zone 'America/Guayaquil')::date between p_from and p_to
   order by s.comments desc, s.published_at desc
   limit 500;
$$;
revoke all on function public.competitor_board_rows(date, date) from public, anon, authenticated;

create or replace function public.mkt_competitor_board(p_from date, p_to date)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador ve el tablero de competencia.');
  end if;
  if p_from is null or p_to is null or p_from > p_to or p_to - p_from > 366 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El rango de fechas no es válido (máximo un año).');
  end if;
  return jsonb_build_object('ok', true, 'data', coalesce((
    select jsonb_agg(to_jsonb(r)) from public.competitor_board_rows(p_from, p_to) r
  ), '[]'::jsonb));
end $$;
revoke all on function public.mkt_competitor_board(date, date) from public, anon;
grant execute on function public.mkt_competitor_board(date, date) to authenticated;

-- ---------------------------------------------------------------------
-- 6) Demanda y cobertura de inventario (lo que el lote semanal explica)
-- ---------------------------------------------------------------------
-- La demanda sale de lo que cada pedido descontó de verdad (orders.stock_consumed,
-- docs/03), no de recalcular recetas. Cantidad sugerida: cubrir una semana
-- (el ciclo del lote semanal) más el plazo de reposición y el margen de
-- seguridad, más el mínimo del ingrediente, menos el stock actual.
create or replace function public.inventory_coverage_rows(p_weeks integer)
returns table (
  inventory_item_id uuid, name text, unit text, stock_now numeric, min_quantity numeric,
  daily_demand numeric, coverage_days numeric, lead_time_days integer,
  safety_margin_days integer, suggested_qty numeric, trend text,
  forecast_confidence text, dishes jsonb
)
language sql stable security definer
set search_path = public
as $$
  with cfg as (
    select
      greatest(1, least(coalesce(p_weeks, 4), 12)) as weeks,
      coalesce((select public.try_int(value #>> '{}') from public.app_settings
                where key = 'purchase_lead_days'), 2) as lead,
      coalesce((select public.try_int(value #>> '{}') from public.app_settings
                where key = 'purchase_safety_days'), 3) as safety,
      (now() at time zone 'America/Guayaquil')::date as today
  ),
  used as (
    select (e.key)::uuid as item_id,
           (o.created_at at time zone 'America/Guayaquil')::date as day,
           public.try_numeric(e.value #>> '{}') as qty
      from public.orders o
      cross join cfg
      cross join lateral jsonb_each(coalesce(o.stock_consumed, '{}'::jsonb)) e
     where o.status <> 'cancelada'
       and o.stock_restored_at is null
       and (o.created_at at time zone 'America/Guayaquil')::date
           between cfg.today - cfg.weeks * 7 and cfg.today - 1
       and public.try_uuid(e.key) is not null
  ),
  per_item as (
    select u.item_id,
           sum(u.qty) as total,
           sum(u.qty) filter (where u.day >= cfg.today - 14) as last2,
           sum(u.qty) filter (where u.day between cfg.today - 28 and cfg.today - 15) as prev2,
           count(distinct u.day) as days_with_sales
      from used u cross join cfg
     group by u.item_id
  )
  select i.id, i.name, i.unit, i.quantity, i.min_quantity,
         round(coalesce(p.total, 0) / (cfg.weeks * 7), 3) as daily_demand,
         case when coalesce(p.total, 0) > 0
              then round(i.quantity / (p.total / (cfg.weeks * 7)), 1) end as coverage_days,
         cfg.lead, cfg.safety,
         greatest(0, round(
           coalesce(p.total, 0) / (cfg.weeks * 7) * (7 + cfg.lead + cfg.safety)
           + coalesce(i.min_quantity, 0) - i.quantity, 3)) as suggested_qty,
         case when coalesce(p.prev2, 0) = 0 and coalesce(p.last2, 0) = 0 then 'estable'
              when coalesce(p.prev2, 0) = 0 then 'sube'
              when p.last2 > p.prev2 * 1.15 then 'sube'
              when coalesce(p.last2, 0) < p.prev2 * 0.85 then 'baja'
              else 'estable' end as trend,
         case when coalesce(p.days_with_sales, 0) >= 21 then 'alta'
              when coalesce(p.days_with_sales, 0) >= 10 then 'media'
              else 'baja' end as forecast_confidence,
         coalesce((
           select jsonb_agg(m.name order by m.name)
             from public.recipes r join public.menu_items m on m.id = r.menu_item_id
            where r.inventory_item_id = i.id
         ), '[]'::jsonb) as dishes
    from public.inventory_items i
    cross join cfg
    left join per_item p on p.item_id = i.id
   order by suggested_qty desc, coverage_days nulls last, i.name;
$$;
revoke all on function public.inventory_coverage_rows(integer) from public, anon, authenticated;

create or replace function public.mkt_inventory_coverage(p_weeks integer)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador ve la cobertura de inventario.');
  end if;
  if p_weeks is null or p_weeks not between 1 and 12 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'La ventana va de 1 a 12 semanas.');
  end if;
  return jsonb_build_object('ok', true, 'weeks', p_weeks, 'data', coalesce((
    select jsonb_agg(to_jsonb(r)) from public.inventory_coverage_rows(p_weeks) r
  ), '[]'::jsonb));
end $$;
revoke all on function public.mkt_inventory_coverage(integer) from public, anon;
grant execute on function public.mkt_inventory_coverage(integer) to authenticated;
