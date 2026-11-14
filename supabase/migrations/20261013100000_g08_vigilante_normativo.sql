-- =====================================================================
-- G08 · Vigilante normativo y alertas al desarrollador (R28, R32;
-- docs/21, docs/25 §5.6 y §6.6, docs/investigacion/gerencia/
-- vigilancia-normativa.md)
-- ---------------------------------------------------------------------
-- Un trabajo de GitHub Actions (scripts/vigilante.mjs, DR36) revisa las
-- fuentes oficiales: el Registro Oficial (la fuente maestra), el SRI, el
-- Ministerio de Trabajo (MTDH), el IESS y el INEC. Lo que encuentra lo
-- escribe aquí solo por la Edge Function `legal-watch`, con un token de
-- Vault (el trabajo nunca tiene la clave secreta, S14). Además, la base
-- revisa sola lo que NO llegó: los eventos esperados (el SBU del año
-- siguiente) y los parámetros que la nómina necesita y se acaban.
--
-- Nunca automático: el vigilante solo guarda detecciones. El desarrollador
-- teclea el valor en la consola (/admin/plataforma) y lo aprueba con G07;
-- el valor sugerido sale de una regla, nunca de una IA.
--
-- Con lo que encontró la revisión adversarial (2026-10-13; docs/21 G08):
-- alertas de salud por episodio, la clave norma + regla + año, «ya conocido»
-- solo con la misma fecha, eventos que solo cumple una versión aprobada,
-- enlaces de hosts oficiales, avisos que piden su issue, borradores por
-- clave y el aviso a cada negocio en RRHH → Nómina.
--
-- Idempotente y no destructiva: solo agrega.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) Las fuentes y lo que se vio de cada una
-- ---------------------------------------------------------------------
create table if not exists public.legal_sources (
  id                   text primary key check (id ~ '^[a-z0-9_]{2,40}$'),
  label                text not null check (char_length(label) between 3 and 120),
  url                  text not null check (url ~ '^https://'),
  kind                 text not null check (kind in ('rss', 'html_index', 'html_counter', 'wp_media_json', 'pdf',
                                                     'pdf_pattern')),
  cadence              text not null check (cadence in ('daily', 'weekly', 'monthly')),
  enabled              boolean not null default true,
  last_run_at          timestamptz,
  last_ok_at           timestamptz,
  last_hash            text check (last_hash is null or last_hash ~ '^[0-9a-f]{64}$'),
  last_item_count      int check (last_item_count is null or last_item_count >= 0),
  consecutive_failures int not null default 0 check (consecutive_failures >= 0),
  last_error           text check (last_error is null or char_length(last_error) <= 300),
  created_at           timestamptz not null default now()
);

insert into public.legal_sources (id, label, url, kind, cadence) values
  ('ro_rss', 'Registro Oficial (RSS, fuente maestra)', 'https://www.registroficial.gob.ec/feed/', 'rss', 'daily'),
  ('ro_listado', 'Registro Oficial: listado de suplementos', 'https://www.registroficial.gob.ec/255776-2/',
   'html_index', 'weekly'),
  ('sri_resoluciones', 'SRI: resoluciones y catastro regulatorio',
   'https://www.sri.gob.ec/doc-gaceta-tributaria?biblioteca=Resoluciones', 'html_index', 'daily'),
  ('sri_formularios', 'SRI: formularios e instructivos (RDEP)', 'https://www.sri.gob.ec/formularios-e-instructivos1',
   'html_index', 'weekly'),
  ('sri_calendario', 'SRI: calendario tributario', 'https://www.sri.gob.ec/calendario-responsabilidades-tributarias',
   'html_index', 'weekly'),
  ('sri_noticias', 'SRI: noticias', 'https://www.sri.gob.ec/detalle-noticias?idnoticia=', 'html_counter', 'weekly'),
  ('mtdh_media', 'Ministerio de Trabajo: archivos nuevos',
   'https://www.trabajo.gob.ec/wp-json/wp/v2/media?search=salario&orderby=date&order=desc', 'wp_media_json', 'daily'),
  ('mtdh_acuerdos', 'Ministerio de Trabajo: acuerdos ministeriales', 'https://www.trabajo.gob.ec/acuerdos-ministeriales/',
   'html_index', 'weekly'),
  ('mtdh_feed', 'Ministerio de Trabajo: noticias (señal débil)', 'https://www.trabajo.gob.ec/feed/', 'rss', 'weekly'),
  ('iess_cd', 'IESS: resoluciones del Consejo Directivo', 'https://app.iess.gob.ec/iess-gestion-resolucion-publico-web/',
   'html_counter', 'daily'),
  ('iess_tasas', 'IESS: tasas de aportación', 'https://www.iess.gob.ec/documents/13718/54965/Tasasdeaportacion.pdf',
   'pdf', 'weekly'),
  ('inec_ipc', 'INEC: boletín técnico del IPC',
   'https://www.ecuadorencifras.gob.ec/documentos/web-inec/Inflacion/', 'pdf_pattern', 'daily'),
  ('inec_feed', 'INEC: noticias', 'https://www.ecuadorencifras.gob.ec/feed/', 'rss', 'weekly')
on conflict (id) do nothing;

-- Una alerta de salud por episodio: desde cuándo falla la fuente o desde
-- cuándo dejó de traer elementos (al volver, su alerta se cierra y la
-- próxima caída avisa de nuevo). Y los hosts oficiales de sus documentos (el
-- Registro Oficial guarda sus PDF en la Corte Constitucional): un enlace de
-- una detección solo puede ser de una fuente o de estos hosts.
alter table public.legal_sources add column if not exists failing_since timestamptz;
alter table public.legal_sources add column if not exists shape_since timestamptz;
alter table public.legal_sources add column if not exists doc_hosts text[] not null default '{}';
update public.legal_sources set doc_hosts = array['esacc.corteconstitucional.gob.ec']
 where id = 'ro_rss' and doc_hosts = '{}';

create table if not exists public.legal_source_snapshots (
  id             uuid primary key default gen_random_uuid(),
  source_id      text not null references public.legal_sources(id) on delete cascade,
  fetched_at     timestamptz not null default now(),
  http_status    int check (http_status is null or http_status between 100 and 599),
  content_sha256 text not null check (content_sha256 ~ '^[0-9a-f]{64}$'),
  byte_size      int check (byte_size is null or byte_size >= 0),
  item_ids       text[] not null default '{}' check (cardinality(item_ids) <= 2000),
  -- Lo que se sacó del documento ({period, ipc_annual_pct}, {sent_on}…).
  extracted      jsonb not null default '{}'::jsonb check (jsonb_typeof(extracted) = 'object'),
  storage_path   text check (storage_path is null
                             or storage_path ~ '^[a-z0-9_]+/[0-9a-f]{64}[.](pdf|xlsx|xls|xsd|xml)$'),
  run_id         text check (run_id is null or run_id ~ '^[0-9]{1,20}$'),
  unique (source_id, content_sha256)
);

-- ---------------------------------------------------------------------
-- 2) Lo que se detectó (deduplicado por número de norma)
-- ---------------------------------------------------------------------
create table if not exists public.legal_change_detections (
  id                     uuid primary key default gen_random_uuid(),
  dedupe_key             text not null unique check (char_length(dedupe_key) between 3 and 200),
  kind                   text not null check (kind in ('new_norm', 'value_mismatch', 'expected_missing',
                                                       'source_broken', 'formula_change')),
  severity               text not null check (severity in ('critical', 'high', 'medium', 'info')),
  topic                  text not null check (topic ~ '^[a-z_]{2,40}$'),
  source_id              text references public.legal_sources(id) on delete set null,
  snapshot_id            uuid references public.legal_source_snapshots(id) on delete set null,
  sources                text[] not null default '{}',
  norm_number            text check (norm_number is null or norm_number ~ '^[A-Z0-9.-]{3,40}$'),
  title                  text not null check (char_length(title) between 3 and 200),
  published_on           date,
  target_year            int check (target_year is null or target_year between 2000 and 2100),
  suspected_keys         text[] not null default '{}',
  scope                  text not null default 'EC' check (scope ~ '^EC(-[a-z_]+)*$'),
  current_value          jsonb,
  suggested_value        jsonb,
  suggested_applies_from date,
  rule_id                text check (rule_id is null or rule_id ~ '^[a-z0-9_]{2,40}$'),
  evidence_url           text check (evidence_url is null or evidence_url ~ '^https://'),
  evidence_excerpt       text check (evidence_excerpt is null or char_length(evidence_excerpt) <= 1500),
  evidence_page          int check (evidence_page is null or evidence_page between 1 and 2000),
  evidence_sha256        text check (evidence_sha256 is null or evidence_sha256 ~ '^[0-9a-f]{64}$'),
  evidence_path          text check (evidence_path is null
                                     or evidence_path ~ '^[a-z0-9_]+/[0-9a-f]{64}[.](pdf|xlsx|xls|xsd|xml)$'),
  validation             jsonb,
  impact                 jsonb,
  status                 text not null default 'new' check (status in ('new', 'triaged', 'dismissed', 'converted')),
  decision_note          text check (decision_note is null or char_length(decision_note) <= 500),
  decided_by             uuid,
  decided_at             timestamptz,
  version_id             uuid references public.legal_parameter_versions(id) on delete set null,
  alerted_at             timestamptz,
  issue_url              text check (issue_url is null or issue_url ~ '^https://github[.]com/'),
  first_seen_at          timestamptz not null default now(),
  last_seen_at           timestamptz not null default now(),
  seen_count             int not null default 1 check (seen_count >= 1)
);
create index if not exists legal_change_detections_inbox_idx
  on public.legal_change_detections (status, severity, first_seen_at desc);

-- La clave a la que se refiere el valor sugerido (una norma puede señalar
-- dos: la tasa personal y la patronal del IESS, o la tabla y la fracción
-- básica del IR).
alter table public.legal_change_detections add column if not exists suggested_key text;
-- El valor sugerido es provisional (la canasta CFB frente a la CFBC): el
-- borrador sale con la marca y la nómina avisa que usa un valor provisional.
alter table public.legal_change_detections add column if not exists provisional boolean not null default false;

-- Lo que debería salir cada año (vigilancia-normativa.md §4): si a la fecha
-- no hay ni versión ni detección, la ausencia también es una alerta.
create table if not exists public.legal_expected_events (
  id            text primary key check (id ~ '^[a-z0-9_]{2,40}$'),
  label         text not null check (char_length(label) between 3 and 120),
  topic         text not null check (topic ~ '^[a-z_]{2,40}$'),
  keys          text[] not null default '{}',
  -- El año del valor esperado frente al año de la alerta (-1, 0 o +1).
  target_offset int not null check (target_offset between -1 and 1),
  -- [{"md": "12-26", "severity": "high"}] o [{"bd": {"month": 12, "n": 10, "plus": 2}, "severity": "medium"}]
  alerts        jsonb not null check (jsonb_typeof(alerts) = 'array'),
  -- Hasta cuándo se espera (mes-día del año del valor).
  until_md      text not null check (until_md ~ '^[0-9]{2}-[0-9]{2}$'),
  until_offset  int not null default 0 check (until_offset between 0 and 1),
  satisfied_by  text not null check (satisfied_by in ('version', 'detection', 'snapshot')),
  -- Para «snapshot»: el mes del dato que se espera (el IPC de noviembre: 11).
  period_month  int check (period_month is null or period_month between 1 and 12),
  enabled       boolean not null default true
);

insert into public.legal_expected_events (id, label, topic, keys, target_offset, alerts, until_md, until_offset,
                                          satisfied_by, period_month) values
  ('sbu_next_year', 'SBU del año siguiente', 'sbu', '{sbu}', 1,
   '[{"md": "12-26", "severity": "high"}, {"md": "12-31", "severity": "critical"}]', '01-31', 0, 'version', null),
  ('ir_table_next_year', 'Tabla del IR del año siguiente', 'ir', '{ir_table,ir_basic_fraction}', 1,
   '[{"md": "12-31", "severity": "critical"}]', '01-31', 0, 'version', null),
  ('ipc_november', 'IPC de noviembre (INEC)', 'ipc', '{}', 0,
   '[{"bd": {"month": 12, "n": 10, "plus": 2}, "severity": "medium"}]', '12-31', 0, 'snapshot', 11),
  ('family_basket_january', 'Canasta de enero (INEC)', 'canasta', '{family_basket}', 0,
   '[{"bd": {"month": 2, "n": 10, "plus": 2}, "severity": "medium"}]', '04-30', 0, 'version', null),
  ('sectoral_tables', 'Salarios sectoriales del año', 'sectoriales', '{}', 0,
   '[{"md": "01-15", "severity": "high"}]', '03-31', 0, 'detection', null),
  ('dignified_wage_prev_year', 'Salario digno del año anterior', 'salario_digno', '{dignified_wage}', -1,
   '[{"md": "03-15", "severity": "medium"}]', '04-30', 1, 'version', null),
  ('holidays_next_year', 'Feriados del año siguiente', 'feriados', '{holidays}', 1,
   '[{"md": "10-31", "severity": "medium"}]', '01-31', 0, 'version', null)
on conflict (id) do nothing;

-- La fuente de la foto que cumple un evento «snapshot»: el IPC de noviembre
-- solo lo cumple el boletín del INEC, y con la inflación leída.
alter table public.legal_expected_events add column if not exists source_id text
  references public.legal_sources(id) on delete set null;
update public.legal_expected_events set source_id = 'inec_ipc' where id = 'ipc_november' and source_id is null;

-- Una versión de G07 recuerda de qué detección salió.
alter table public.legal_parameter_versions
  add column if not exists detection_id uuid references public.legal_change_detections(id) on delete set null;

-- La copia privada de la evidencia (solo los documentos que dieron una
-- detección). Sin policies: solo la Edge Function, con la clave del servidor.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('legal-evidence', 'legal-evidence', false, 26214400,
        array['application/pdf', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
              'application/vnd.ms-excel', 'application/xml', 'text/xml'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

-- ---------------------------------------------------------------------
-- 3) RLS: solo el rol de plataforma lee (por la consola); nadie escribe
--    por REST (todo por funciones).
-- ---------------------------------------------------------------------
do $$
declare t text;
begin
  foreach t in array array['legal_sources', 'legal_source_snapshots', 'legal_change_detections',
                           'legal_expected_events'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('revoke insert, update, delete, truncate on public.%I from authenticated', t);
    execute format('drop policy if exists %I on public.%I', t || '_platform_read', t);
    execute format('create policy %I on public.%I for select to authenticated using ((select public.is_platform_admin()))',
                   t || '_platform_read', t);
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- 4) El token del vigilante (Vault) y la base de las detecciones
-- ---------------------------------------------------------------------
-- Distinto del de jobs_dispatch: si se filtra el secreto de GitHub, no
-- despierta la cola del SRI.
create or replace function public.legal_watch_token_ok(p_token text)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select p_token is not null and char_length(p_token) >= 32
     and exists (select 1 from vault.decrypted_secrets
                  where name = 'legal_watch_token' and decrypted_secret = p_token);
$$;
revoke all on function public.legal_watch_token_ok(text) from public, anon, authenticated;
grant execute on function public.legal_watch_token_ok(text) to service_role;

-- ¿El enlace es de un host oficial (el de una fuente o el de sus
-- documentos)? Lo que llega con el token no puede rotular como «fuente
-- oficial» un enlace cualquiera (D40). El vigilante tiene su propia lista
-- (lib/legal-watch-sources-pure.ts); verify:schema §8x comprueba que
-- incluya estos hosts.
create or replace function public.legal_watch_url_ok(p_url text)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select coalesce(p_url ~ '^https://[A-Za-z0-9.-]+(:[0-9]+)?(/|$)', false)
     and exists (select 1 from public.legal_sources s
                  where lower(substring(p_url from '^https://([A-Za-z0-9.-]+)'))
                          = lower(substring(s.url from '^https://([A-Za-z0-9.-]+)'))
                     or lower(substring(p_url from '^https://([A-Za-z0-9.-]+)')) = any (s.doc_hosts));
$$;
revoke all on function public.legal_watch_url_ok(text) from public, anon, authenticated;

-- ¿Hay una foto o una detección con esa huella? Sin una, no se sube copia
-- (la Edge Function lo pregunta antes de dar la URL de subida).
create or replace function public.legal_watch_evidence_expected(p_sha text)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select coalesce(lower(p_sha) ~ '^[0-9a-f]{64}$', false)
     and (exists (select 1 from public.legal_source_snapshots where content_sha256 = lower(p_sha))
          or exists (select 1 from public.legal_change_detections where evidence_sha256 = lower(p_sha)));
$$;
revoke all on function public.legal_watch_evidence_expected(text) from public, anon, authenticated;
grant execute on function public.legal_watch_evidence_expected(text) to service_role;

-- A quién afecta un cambio: solo agregados (nunca nombres ni cédulas).
create or replace function public.legal_watch_impact(p_keys text[], p_scope text, p_from date)
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select jsonb_build_object(
    'affects', coalesce((select jsonb_agg(distinct a order by a)
                           from public.legal_parameters lp, unnest(lp.affects) a
                          where lp.key = any (coalesce(p_keys, '{}'))), '[]'::jsonb),
    'rrhh_tenants', (select count(*) from public.module_switches m where m.key = 'module_rrhh' and m.enabled),
    'active_employees', (select count(*) from public.employees e join public.branches b on b.id = e.branch_id
                          where e.terminated_on is null
                            and (coalesce(p_scope, 'EC') = 'EC'
                                 or b.labor_region = split_part(p_scope, '-', 2))),
    'open_payroll_runs', (select count(*) from public.payroll_runs r
                           where r.status <> 'closed'
                             and r.period >= date_trunc('month', coalesce(p_from, current_date))::date));
$$;
revoke all on function public.legal_watch_impact(text[], text, date) from public, anon, authenticated;

-- Guarda una detección o, si ya existe (la misma norma vista otra vez o en
-- otra fuente), suma la vista. Si llega más grave, sube la severidad y se
-- vuelve a avisar. Si llega con otro valor sugerido (una fe de erratas),
-- se actualiza con su evidencia, se reabre (lo descartado vuelve a nuevo y
-- lo convertido a revisado) y se vuelve a avisar. Si no cambia nada, lo
-- descartado sigue descartado. La copia (evidence_path) solo la pone
-- legal_watch_evidence_stored, después de comprobarla.
create or replace function public.legal_watch_upsert_detection(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_ranks constant text[] := array['critical', 'high', 'medium', 'info'];
  v_old     public.legal_change_detections%rowtype;
  v_id      uuid;
  v_src     text[] := coalesce(array(select jsonb_array_elements_text(
                         case when jsonb_typeof(p->'sources') = 'array' then p->'sources' else '[]'::jsonb end)), '{}');
  v_up      boolean;
  v_changed boolean;
begin
  select * into v_old from public.legal_change_detections where dedupe_key = p->>'dedupe_key' for update;
  if v_old.id is null then
    insert into public.legal_change_detections (dedupe_key, kind, severity, topic, source_id, snapshot_id, sources,
      norm_number, title, published_on, target_year, suspected_keys, scope, current_value, suggested_value,
      suggested_applies_from, suggested_key, provisional, rule_id, evidence_url, evidence_excerpt, evidence_page,
      evidence_sha256, validation, impact)
    values (p->>'dedupe_key', p->>'kind', p->>'severity', p->>'topic', p->>'source_id',
      public.try_uuid(p->>'snapshot_id'), v_src, p->>'norm_number', p->>'title', public.try_date(p->>'published_on'),
      public.try_int(p->>'target_year'),
      coalesce(array(select jsonb_array_elements_text(
        case when jsonb_typeof(p->'suspected_keys') = 'array' then p->'suspected_keys' else '[]'::jsonb end)), '{}'),
      coalesce(p->>'scope', 'EC'), p->'current_value', p->'suggested_value',
      public.try_date(p->>'suggested_applies_from'), nullif(p->>'suggested_key', ''),
      coalesce(case when jsonb_typeof(p->'provisional') = 'boolean' then (p->>'provisional')::boolean end, false),
      p->>'rule_id', p->>'evidence_url', p->>'evidence_excerpt', public.try_int(p->>'evidence_page'),
      p->>'evidence_sha256', p->'validation', p->'impact')
    returning id into v_id;
    return jsonb_build_object('id', v_id, 'outcome', 'created');
  end if;
  v_up := v_old.status <> 'dismissed'
          and array_position(c_ranks, p->>'severity') < array_position(c_ranks, v_old.severity);
  v_changed := jsonb_typeof(p->'suggested_value') = 'number'
               and v_old.suggested_value is distinct from p->'suggested_value';
  update public.legal_change_detections set
    last_seen_at = now(),
    seen_count = seen_count + 1,
    sources = (select coalesce(array_agg(distinct x order by x), '{}') from unnest(sources || v_src) x
                where x is not null),
    severity = case when (v_up or v_changed)
                         and array_position(c_ranks, p->>'severity') < array_position(c_ranks, severity)
                    then p->>'severity' else severity end,
    alerted_at = case when v_up or v_changed then null else alerted_at end,
    status = case when v_changed and status = 'dismissed' then 'new'
                  when v_changed and status = 'converted' then 'triaged' else status end,
    suggested_value = case when v_changed then p->'suggested_value' else suggested_value end,
    suggested_applies_from = case when v_changed
                                  then coalesce(public.try_date(p->>'suggested_applies_from'), suggested_applies_from)
                                  else suggested_applies_from end,
    current_value = case when v_changed then p->'current_value' else current_value end,
    validation = case when v_changed then p->'validation' else validation end,
    suspected_keys = (select coalesce(array_agg(distinct k order by k), '{}')
                        from unnest(suspected_keys || coalesce(array(select jsonb_array_elements_text(
                               case when jsonb_typeof(p->'suspected_keys') = 'array' then p->'suspected_keys'
                                    else '[]'::jsonb end)), '{}')) k),
    rule_id = coalesce(rule_id, p->>'rule_id'),
    evidence_url = case when v_changed or evidence_url is null then coalesce(p->>'evidence_url', evidence_url)
                        else evidence_url end,
    evidence_excerpt = case when v_changed or evidence_excerpt is null then coalesce(p->>'evidence_excerpt', evidence_excerpt)
                            else evidence_excerpt end,
    evidence_page = case when v_changed or evidence_page is null
                         then coalesce(public.try_int(p->>'evidence_page'), evidence_page) else evidence_page end,
    evidence_sha256 = case when v_changed or evidence_sha256 is null then coalesce(p->>'evidence_sha256', evidence_sha256)
                           else evidence_sha256 end,
    provisional = provisional or coalesce(case when jsonb_typeof(p->'provisional') = 'boolean'
                                               then (p->>'provisional')::boolean end, false),
    evidence_path = case when v_changed and p->>'evidence_sha256' is distinct from evidence_sha256 then null
                         else evidence_path end
  where id = v_old.id;
  return jsonb_build_object('id', v_old.id,
    'outcome', case when v_changed then 'changed' when v_up then 'escalated' else 'duplicate' end);
end $$;
revoke all on function public.legal_watch_upsert_detection(jsonb) from public, anon, authenticated;

-- Cierra la alerta de salud abierta de una fuente («broken» o «shape») cuando
-- la fuente vuelve: la próxima caída es otro episodio y avisa de nuevo.
create or replace function public.legal_watch_close_health(p_source text, p_kind text, p_note text)
returns int
language plpgsql security definer
set search_path = public
as $$
declare
  v_prefix text := p_kind || ':' || p_source || ':';
  v_n      int;
begin
  update public.legal_change_detections
     set status = 'dismissed', decision_note = left(p_note, 500), decided_by = null, decided_at = now()
   where left(dedupe_key, char_length(v_prefix)) = v_prefix and status in ('new', 'triaged');
  get diagnostics v_n = row_count;
  return v_n;
end $$;
revoke all on function public.legal_watch_close_health(text, text, text) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 5) Lo que llama el vigilante (por la Edge Function, con service_role)
-- ---------------------------------------------------------------------
-- Las fuentes activas (la revisada hace más tiempo primero: si una cuelga la
-- corrida, mañana empieza por las otras), lo que se vio la última vez (los
-- elementos ya leídos y lo pendiente de reintentar) y el contexto de las
-- validaciones aritméticas: la fracción básica al 31 de diciembre de cada
-- año y el IPC leído del boletín del INEC (solo números: una foto con texto
-- no tumba la corrida).
create or replace function public.legal_watch_sources()
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select jsonb_build_object(
    'last_run_at', (select max(last_run_at) from public.legal_sources),
    'sources', coalesce((select jsonb_agg(jsonb_build_object(
        'id', s.id, 'url', s.url, 'kind', s.kind, 'cadence', s.cadence, 'last_hash', s.last_hash,
        'last_item_count', s.last_item_count, 'last_run_at', s.last_run_at, 'last_ok_at', s.last_ok_at,
        'last_item_ids', coalesce((select to_jsonb(sn.item_ids) from public.legal_source_snapshots sn
                                    where sn.source_id = s.id and sn.content_sha256 = s.last_hash), '[]'::jsonb),
        'last_extracted', coalesce((select sn.extracted from public.legal_source_snapshots sn
                                     where sn.source_id = s.id and sn.content_sha256 = s.last_hash), '{}'::jsonb))
        order by s.last_run_at nulls first, s.id)
      from public.legal_sources s where s.enabled), '[]'::jsonb),
    'context', jsonb_build_object(
      'ir_basic_fractions', coalesce((select jsonb_object_agg(x.y::text, x.f)
                                        from (select y, public.legal_param('ir_basic_fraction', make_date(y, 12, 31)) as f
                                                from generate_series(extract(year from now())::int - 3,
                                                                     extract(year from now())::int + 1) y) x
                                       where jsonb_typeof(x.f) = 'number'), '{}'::jsonb),
      'ipc', coalesce((select jsonb_object_agg(x.period, x.pct)
                         from (select distinct on (sn.extracted->>'period') sn.extracted->>'period' as period,
                                      public.try_numeric(sn.extracted->>'ipc_annual_pct') as pct
                                 from public.legal_source_snapshots sn
                                where sn.source_id = 'inec_ipc'
                                  and sn.extracted->>'period' ~ '^[0-9]{4}-(0[1-9]|1[0-2])$'
                                  and jsonb_typeof(sn.extracted->'ipc_annual_pct') = 'number'
                                order by sn.extracted->>'period', sn.fetched_at desc) x
                        where x.pct is not null), '{}'::jsonb)));
$$;
revoke all on function public.legal_watch_sources() from public, anon, authenticated;
grant execute on function public.legal_watch_sources() to service_role;

-- El resultado de revisar una fuente: la foto, la salud y sus alertas.
--   · Lo que se sacó de un documento se valida antes de guardarlo (D40): el
--     IPC tiene que ser un número y el periodo AAAA-MM.
--   · La foto de una huella ya vista se actualiza (lo pendiente de reintentar
--     cambia aunque la lista de lo leído no) y no pierde lo ya leído.
--   · Una alerta de salud por episodio: si falla tres veces seguidas, «falla
--     desde el …»; si un índice deja de traer elementos, «cambió de forma».
--     Al volver, la alerta se cierra y la próxima caída avisa de nuevo.
--   · Un documento que no se pudo leer (unreadable) da su propia alerta.
create or replace function public.legal_watch_source_result(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_broken_after constant int := 3;
  c_max_items    constant int := 2000;
  c_item_chars   constant int := 300;
  c_max_unread   constant int := 20;
  c_index_kinds  constant text[] := array['rss', 'html_index', 'html_counter', 'wp_media_json'];
  v_src     public.legal_sources%rowtype;
  v_ok      boolean := case when jsonb_typeof(p->'ok') = 'boolean' then (p->>'ok')::boolean else false end;
  v_sha     text := lower(coalesce(p->>'sha256', ''));
  v_ext     jsonb := case when jsonb_typeof(p->'extracted') = 'object' then p->'extracted' else '{}'::jsonb end;
  v_items   text[];
  v_count   int;
  v_snap    uuid;
  v_fails   int;
  v_since   timestamptz;
  v_shape   timestamptz;
  v_changed boolean := false;
  v_health  jsonb;
  v_unread  jsonb;
begin
  select * into v_src from public.legal_sources where id = p->>'source_id' for update;
  if v_src.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa fuente no existe.');
  end if;
  if v_ext ? 'ipc_annual_pct' and jsonb_typeof(v_ext->'ipc_annual_pct') is distinct from 'number' then
    v_ext := v_ext - 'ipc_annual_pct';
  end if;
  if v_ext ? 'period' and coalesce(v_ext->>'period', '') !~ '^[0-9]{4}-(0[1-9]|1[0-2])$' then
    v_ext := v_ext - 'period';
  end if;
  if v_ok then
    if v_sha !~ '^[0-9a-f]{64}$' then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta la huella SHA-256.');
    end if;
    v_items := coalesce(array(select left(x, c_item_chars)
                                from jsonb_array_elements_text(case when jsonb_typeof(p->'item_ids') = 'array'
                                                                    then p->'item_ids' else '[]'::jsonb end) x
                               limit c_max_items), '{}');
    -- Cuántos elementos trae la fuente (puede ser más que los ya leídos).
    v_count := coalesce(public.try_int(p->>'item_count'), cardinality(v_items));
    v_changed := v_src.last_hash is distinct from v_sha;
    insert into public.legal_source_snapshots (source_id, http_status, content_sha256, byte_size, item_ids, extracted,
                                               run_id, storage_path)
    values (v_src.id, public.try_int(p->>'http_status'), v_sha, public.try_int(p->>'byte_size'), v_items, v_ext,
            case when (p->>'run_id') ~ '^[0-9]{1,20}$' then p->>'run_id' end,
            -- La copia que ya se subió de este documento (la tabla de tasas del IESS).
            (select d.evidence_path from public.legal_change_detections d
              where d.evidence_sha256 = v_sha and left(d.evidence_path, char_length(v_src.id) + 1) = v_src.id || '/'
              limit 1))
    on conflict (source_id, content_sha256) do update
      set fetched_at = now(),
          extracted = public.legal_source_snapshots.extracted || excluded.extracted,
          storage_path = coalesce(public.legal_source_snapshots.storage_path, excluded.storage_path)
    returning id into v_snap;
    v_shape := v_src.shape_since;
    if v_src.kind = any (c_index_kinds) then
      if v_count = 0 and (coalesce(v_src.last_item_count, 0) > 0 or v_src.shape_since is not null) then
        v_shape := coalesce(v_src.shape_since, now());
        v_health := public.legal_watch_upsert_detection(jsonb_build_object(
          'dedupe_key', format('shape:%s:%s', v_src.id, to_char(v_shape at time zone 'America/Guayaquil', 'YYYY-MM-DD')),
          'kind', 'source_broken', 'severity', 'high', 'topic', 'fuente',
          'source_id', v_src.id, 'sources', jsonb_build_array(v_src.id), 'evidence_url', v_src.url,
          'title', format('La fuente «%s» cambió de forma: ya no trae elementos', v_src.label)));
      elsif v_count > 0 and v_src.shape_since is not null then
        perform public.legal_watch_close_health(v_src.id, 'shape', 'La fuente volvió a traer elementos.');
        v_shape := null;
      end if;
    end if;
    if v_src.failing_since is not null then
      perform public.legal_watch_close_health(v_src.id, 'broken', 'La fuente volvió a responder.');
    end if;
    for v_unread in select x from jsonb_array_elements(case when jsonb_typeof(p->'unreadable') = 'array'
                                                            then p->'unreadable' else '[]'::jsonb end) x
                     limit c_max_unread loop
      continue when not public.legal_watch_url_ok(v_unread->>'url');
      perform public.legal_watch_upsert_detection(jsonb_build_object(
        'dedupe_key', format('unread:%s:%s', v_src.id, md5(v_unread->>'url')), 'kind', 'source_broken',
        'severity', case when v_src.id = 'ro_rss' then 'high' else 'medium' end, 'topic', 'fuente',
        'source_id', v_src.id, 'sources', jsonb_build_array(v_src.id), 'evidence_url', v_unread->>'url',
        'evidence_excerpt', left(coalesce(v_unread->>'error', ''), 300),
        'title', format('No se pudo leer un documento de «%s»: revísalo a mano', v_src.label)));
    end loop;
    update public.legal_sources set last_run_at = now(), last_ok_at = now(), last_hash = v_sha,
           last_item_count = v_count, consecutive_failures = 0, last_error = null, failing_since = null,
           shape_since = v_shape
     where id = v_src.id;
  else
    update public.legal_sources set last_run_at = now(), consecutive_failures = consecutive_failures + 1,
           failing_since = coalesce(failing_since, now()),
           last_error = left(coalesce(nullif(p->>'error', ''), 'sin detalle'), 300)
     where id = v_src.id
    returning consecutive_failures, failing_since into v_fails, v_since;
    if v_fails >= c_broken_after then
      v_health := public.legal_watch_upsert_detection(jsonb_build_object(
        'dedupe_key', format('broken:%s:%s', v_src.id, to_char(v_since at time zone 'America/Guayaquil', 'YYYY-MM-DD')),
        'kind', 'source_broken', 'severity', 'high', 'topic', 'fuente',
        'source_id', v_src.id, 'sources', jsonb_build_array(v_src.id), 'evidence_url', v_src.url,
        'evidence_excerpt', left(coalesce(nullif(p->>'error', ''), 'sin detalle'), 300),
        'title', format('La fuente «%s» falla desde el %s', v_src.label,
                        to_char(v_since at time zone 'America/Guayaquil', 'DD/MM/YYYY'))));
    end if;
  end if;
  return jsonb_build_object('ok', true, 'changed', v_changed, 'snapshot_id', v_snap, 'health_detection', v_health);
end $$;
revoke all on function public.legal_watch_source_result(jsonb) from public, anon, authenticated;
grant execute on function public.legal_watch_source_result(jsonb) to service_role;

-- Las detecciones de una corrida (hasta 50). Cada una se valida (el enlace,
-- de un host oficial; las fuentes, del catálogo; la copia nunca: la pone
-- legal_watch_evidence_stored); la clave de deduplicación, el valor vigente
-- y el impacto los pone la base.
--   · La clave es la norma, la regla y el año: una norma nueva que cita otra
--     ya vista no se pierde dentro de la vieja.
--   · «Ya se conoce» solo si hay una versión aprobada de esa clave y ámbito
--     que empieza ese mismo día con ese valor (el SBU 2026 sin fecha de fin
--     no hace «conocido» al de 2027).
--   · Lo que mueve la nómina y rige en menos de 15 días (o ya rige) es crítico.
create or replace function public.legal_watch_record(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max_items  constant int := 50;
  c_soon_days  constant int := 15;
  -- Un feriado o el IVA de un feriado que rige en 30 días se avisa al tiro.
  c_date_days  constant int := 30;
  v_today date := (now() at time zone 'America/Guayaquil')::date;
  v_item  jsonb;
  v_out   jsonb := '[]'::jsonb;
  v_keys  text[];
  v_srcs  text[];
  v_skey  text;
  v_norm  text;
  v_scope text;
  v_from  date;
  v_sev   text;
  v_key   text;
  v_bad   text;
  v_r     jsonb;
begin
  if jsonb_typeof(p->'items') is distinct from 'array' or jsonb_array_length(p->'items') > c_max_items then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('Manda de 1 a %s detecciones por llamada.', c_max_items));
  end if;
  for v_item in select * from jsonb_array_elements(p->'items') loop
    if jsonb_typeof(v_item) is distinct from 'object' then
      v_out := v_out || jsonb_build_object('outcome', 'rejected', 'message', 'Detección inválida: no es un objeto.');
      continue;
    end if;
    v_keys := coalesce(array(select jsonb_array_elements_text(
                case when jsonb_typeof(v_item->'suspected_keys') = 'array' then v_item->'suspected_keys'
                     else '[]'::jsonb end)), '{}');
    v_srcs := case when jsonb_typeof(v_item->'sources') = 'array'
                   then coalesce(array(select jsonb_array_elements_text(v_item->'sources')), '{}')
                   when v_item->>'source_id' is not null then array[v_item->>'source_id']
                   else '{}' end;
    v_skey := nullif(v_item->>'suggested_key', '');
    v_norm := nullif(upper(btrim(coalesce(v_item->>'norm_number', ''))), '');
    v_scope := coalesce(nullif(v_item->>'scope', ''), 'EC');
    v_from := public.try_date(v_item->>'suggested_applies_from');
    v_bad := case
      when coalesce(v_item->>'kind', '') not in ('new_norm', 'value_mismatch', 'formula_change') then 'el tipo'
      when coalesce(v_item->>'severity', '') not in ('critical', 'high', 'medium', 'info') then 'la severidad'
      when coalesce(v_item->>'topic', '') !~ '^[a-z_]{2,40}$' then 'el tema'
      when char_length(coalesce(v_item->>'title', '')) not between 3 and 200 then 'el título'
      when v_norm is not null and v_norm !~ '^[A-Z0-9.-]{3,40}$' then 'el número de norma'
      when v_scope !~ '^EC(-[a-z_]+)*$' then 'el ámbito'
      when (v_item->>'evidence_url') is not null and not public.legal_watch_url_ok(v_item->>'evidence_url')
        then 'el enlace (no es de una fuente oficial)'
      when coalesce(v_item->>'evidence_sha256', repeat('0', 64)) !~ '^[0-9a-f]{64}$' then 'la huella'
      when char_length(coalesce(v_item->>'evidence_excerpt', '')) > 1500 then 'el extracto'
      when (v_item->>'evidence_page') is not null
           and coalesce(public.try_int(v_item->>'evidence_page'), 0) not between 1 and 2000 then 'la página'
      when (v_item->>'source_id') is not null
           and not exists (select 1 from public.legal_sources s where s.id = v_item->>'source_id') then 'la fuente'
      when exists (select 1 from unnest(v_srcs) x
                    where not exists (select 1 from public.legal_sources s where s.id = x)) then 'las fuentes'
      when coalesce(v_item->>'rule_id', 'x_x') !~ '^[a-z0-9_]{2,40}$' then 'la regla'
      when exists (select 1 from unnest(v_keys) k
                    where not exists (select 1 from public.legal_parameters lp where lp.key = k)) then 'una clave'
      when v_skey is not null and not (v_skey = any (v_keys)) then 'la clave del valor sugerido'
      when (v_item->>'target_year') is not null
           and coalesce(public.try_int(v_item->>'target_year'), 0) not between 2000 and 2100 then 'el año'
    end;
    if v_bad is not null then
      v_out := v_out || jsonb_build_object('outcome', 'rejected', 'message', format('Detección inválida: %s.', v_bad));
      continue;
    end if;
    v_skey := coalesce(v_skey, v_keys[1]);
    -- Una norma vieja con su valor ya aprobado desde ese mismo día: no es una detección.
    if v_skey is not null and jsonb_typeof(v_item->'suggested_value') = 'number' and v_from is not null
       and exists (select 1 from public.legal_parameter_versions v
                    where v.key = v_skey and v.scope = v_scope and v.status = 'approved'
                      and v.applies_from = v_from and v.value = v_item->'suggested_value') then
      v_out := v_out || jsonb_build_object('outcome', 'known', 'message', 'Ese valor ya está aprobado desde esa fecha.');
      continue;
    end if;
    v_sev := case when v_item->>'severity' in ('high', 'medium') and v_keys && public.payroll_param_keys()
                       and v_from <= v_today + c_soon_days
                       and (jsonb_typeof(v_item->'suggested_value') = 'number' or v_item->>'topic' = 'feriados')
                  then 'critical'
                  when v_item->>'severity' in ('medium', 'info') and v_item->>'topic' in ('feriados', 'iva')
                       and v_from <= v_today + c_date_days
                  then 'high' else v_item->>'severity' end;
    v_key := case when v_item->>'kind' = 'value_mismatch' then 'mismatch:' else '' end
             || case when v_norm is not null
                     then format('norm:%s:%s:%s', v_norm, coalesce(v_item->>'rule_id', 'sin_regla'),
                                 coalesce(public.try_int(v_item->>'target_year')::text, '0'))
                     else 'doc:' || left(coalesce(v_item->>'evidence_sha256', md5(v_item::text)), 16) || ':'
                          || coalesce(v_item->>'rule_id', 'sin_regla') || ':' || coalesce(v_item->>'evidence_page', '0')
                end;
    v_r := public.legal_watch_upsert_detection((v_item - 'evidence_path') || jsonb_build_object(
      'dedupe_key', v_key, 'norm_number', v_norm, 'scope', v_scope, 'severity', v_sev,
      'suspected_keys', to_jsonb(v_keys), 'suggested_key', v_skey, 'sources', to_jsonb(v_srcs),
      'current_value', case when v_skey is not null
                            then public.legal_param(v_skey, coalesce(v_from - 1, v_today), v_scope) end,
      'impact', public.legal_watch_impact(v_keys, 'EC', greatest(coalesce(v_from, v_today), v_today))));
    v_out := v_out || (v_r || jsonb_build_object('dedupe_key', v_key));
  end loop;
  return jsonb_build_object('ok', true, 'results', v_out);
end $$;
revoke all on function public.legal_watch_record(jsonb) from public, anon, authenticated;
grant execute on function public.legal_watch_record(jsonb) to service_role;

-- La copia privada de un documento ya subida: la foto y sus detecciones la
-- recuerdan.
create or replace function public.legal_watch_evidence_stored(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_sha  text := lower(coalesce(p->>'sha256', ''));
  v_path text := p->>'path';
  v_n    int;
begin
  if v_sha !~ '^[0-9a-f]{64}$' or coalesce(v_path, '') !~ '^[a-z0-9_]+/[0-9a-f]{64}[.](pdf|xlsx|xls|xsd|xml)$'
     or split_part(split_part(v_path, '/', 2), '.', 1) <> v_sha then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'La ruta o la huella no son válidas.');
  end if;
  update public.legal_source_snapshots set storage_path = v_path
   where content_sha256 = v_sha and source_id = split_part(v_path, '/', 1);
  update public.legal_change_detections set evidence_path = v_path
   where evidence_sha256 = v_sha and evidence_path is null;
  get diagnostics v_n = row_count;
  return jsonb_build_object('ok', true, 'detections', v_n);
end $$;
revoke all on function public.legal_watch_evidence_stored(jsonb) from public, anon, authenticated;
grant execute on function public.legal_watch_evidence_stored(jsonb) to service_role;

-- La ruta de la copia de una detección (la Edge Function la firma por 60 s
-- después de comprobar que la pide el rol de plataforma).
create or replace function public.legal_watch_evidence_path(p_detection uuid)
returns text
language sql stable security definer
set search_path = public
as $$
  select evidence_path from public.legal_change_detections where id = p_detection;
$$;
revoke all on function public.legal_watch_evidence_path(uuid) from public, anon, authenticated;
grant execute on function public.legal_watch_evidence_path(uuid) to service_role;

-- Lo que falta avisar, de lo más grave a lo menos (para el aviso inmediato
-- y para el resumen semanal), con el nombre de cada clave. Con
-- {"alerted": true}, lo crítico y lo alto abierto que ya se avisó: el
-- vigilante comprueba en cada corrida que su issue exista en su propio
-- repositorio (el token podría marcar «avisado» sin un issue de verdad).
create or replace function public.legal_watch_pending_alerts(p jsonb)
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select jsonb_build_object('ok', true,
           'items', coalesce(jsonb_agg(x.item order by x.rank, x.first_seen_at), '[]'::jsonb))
    from (select array_position(array['critical', 'high', 'medium', 'info'], d.severity) as rank, d.first_seen_at,
                 jsonb_build_object(
                   'id', d.id, 'dedupe_key', d.dedupe_key, 'kind', d.kind, 'severity', d.severity, 'topic', d.topic,
                   'title', d.title, 'norm_number', d.norm_number, 'published_on', d.published_on,
                   'sources', to_jsonb(d.sources), 'scope', d.scope,
                   'keys', coalesce((select jsonb_agg(jsonb_build_object('key', lp.key, 'label', lp.label,
                                                                         'unit', lp.unit) order by lp.key)
                                       from public.legal_parameters lp where lp.key = any (d.suspected_keys)),
                                    '[]'::jsonb),
                   'current_value', d.current_value, 'suggested_value', d.suggested_value,
                   'suggested_key', d.suggested_key,
                   'suggested_applies_from', d.suggested_applies_from, 'rule_id', d.rule_id,
                   'evidence_url', d.evidence_url, 'evidence_page', d.evidence_page,
                   'evidence_sha256', d.evidence_sha256, 'has_copy', d.evidence_path is not null,
                   'validation', d.validation, 'impact', d.impact, 'issue_url', d.issue_url) as item
            from public.legal_change_detections d
           where d.status in ('new', 'triaged')
             and case when coalesce(p->>'alerted', '') = 'true'
                      then d.alerted_at is not null and d.severity in ('critical', 'high')
                      else d.alerted_at is null end
             and d.severity = any (coalesce(nullif(array(select jsonb_array_elements_text(
                   case when jsonb_typeof(p->'severities') = 'array' then p->'severities' else '[]'::jsonb end)),
                   '{}'), array['critical', 'high']))
           order by 1, d.first_seen_at
           limit least(greatest(coalesce(public.try_int(p->>'limit'), 50), 1), 50)) x;
$$;
revoke all on function public.legal_watch_pending_alerts(jsonb) from public, anon, authenticated;
grant execute on function public.legal_watch_pending_alerts(jsonb) to service_role;

-- Marca lo avisado con su issue. Solo lo que falta avisar (o, con
-- {"realert": true}, lo crítico y lo alto abierto cuyo issue el vigilante no
-- encontró en su repositorio) y siempre con la dirección de un issue: sin
-- GitHub no se marca nada (el aviso sigue pendiente).
create or replace function public.legal_watch_mark_alerted(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_issue constant text := '^https://github[.]com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+/issues/[0-9]+$';
  v_url     text := case when (p->>'issue_url') ~ c_issue then p->>'issue_url' end;
  v_realert boolean := coalesce(p->>'realert', '') = 'true';
  v_n       int;
begin
  if v_url is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Falta la dirección del issue de GitHub: sin ella el aviso sigue pendiente.');
  end if;
  update public.legal_change_detections d set alerted_at = now(), issue_url = v_url
   where d.id = any (array(select public.try_uuid(x)
                             from jsonb_array_elements_text(case when jsonb_typeof(p->'ids') = 'array'
                                                                 then p->'ids' else '[]'::jsonb end) x))
     and d.status in ('new', 'triaged')
     and (d.alerted_at is null or (v_realert and d.severity in ('critical', 'high')));
  get diagnostics v_n = row_count;
  return jsonb_build_object('ok', true, 'marked', v_n);
end $$;
revoke all on function public.legal_watch_mark_alerted(jsonb) from public, anon, authenticated;
grant execute on function public.legal_watch_mark_alerted(jsonb) to service_role;

-- ---------------------------------------------------------------------
-- 6) Lo que la base revisa sola: lo que se acaba y lo que no llegó
-- ---------------------------------------------------------------------
-- El n-ésimo día hábil de un mes (lunes a viernes, sin feriados nacionales):
-- el INEC publica el IPC el décimo (Res. CONEC 001-2026).
create or replace function public.legal_watch_business_day(p_year int, p_month int, p_n int)
returns date
language sql stable security definer
set search_path = public
as $$
  select g.d::date
    from generate_series(make_date(p_year, p_month, 1)::timestamp,
                         (make_date(p_year, p_month, 1) + interval '1 month' - interval '1 day')::timestamp,
                         interval '1 day') g(d)
   where extract(isodow from g.d) < 6 and not public.is_holiday(g.d::date)
   order by g.d
  offset greatest(p_n, 1) - 1 limit 1;
$$;
revoke all on function public.legal_watch_business_day(int, int, int) from public, anon, authenticated;

-- Los parámetros que la nómina necesita y se acaban pronto: desde qué día
-- no hay un valor aprobado (la nómina de ese mes se negará a calcular).
-- También los que lee por región (el décimo cuarto) y por cantón (los
-- feriados locales) donde hay personal. Si ya falta hoy, la fecha del hueco
-- no se mueve cada día (el día siguiente al fin de la última versión, o el
-- primero del mes si nunca hubo): una sola alerta, no una por día. Lo que
-- ya se cubrió se cierra solo.
create or replace function public.legal_watch_coverage_gaps(p_on date, p_horizon int default 45)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_critical_days constant int := 7;
  c_high_days     constant int := 21;
  v_r     record;
  v_gap   date;
  v_days  int;
  v_sev   text;
  v_label text;
  v_out   jsonb := '[]'::jsonb;
begin
  -- Lo que ya tiene valor aprobado deja de ser un hueco.
  update public.legal_change_detections d
     set status = 'dismissed', decision_note = 'Ya hay un valor aprobado para esa fecha.', decided_by = null,
         decided_at = now()
   where d.dedupe_key like 'gap:%' and d.status in ('new', 'triaged')
     and d.suggested_applies_from is not null and cardinality(d.suspected_keys) = 1
     and public.legal_param_full(d.suspected_keys[1], d.suggested_applies_from, d.scope) is not null;
  for v_r in
    select k as key, 'EC'::text as scope from unnest(public.payroll_param_keys()) k
    union
    select 'd14_period_start_month', public.labor_scope(b.id)
      from public.branches b
     where exists (select 1 from public.employees e where e.branch_id = b.id and e.terminated_on is null)
    union
    select 'local_holidays', public.holiday_scope(b.id)
      from public.branches b
     where b.holiday_canton is not null
       and exists (select 1 from public.employees e where e.branch_id = b.id and e.terminated_on is null)
  loop
    -- El primer día sin valor: hoy, o el siguiente al fin de una versión.
    select c.d into v_gap
      from (select p_on as d
            union
            select v.applies_to + 1 from public.legal_parameter_versions v
             where v.key = v_r.key and v.status = 'approved' and v.applies_to >= p_on
               and (v_r.scope = v.scope or v_r.scope like v.scope || '-%')) c
     where c.d <= p_on + p_horizon and public.legal_param_full(v_r.key, c.d, v_r.scope) is null
     order by c.d limit 1;
    continue when v_gap is null;
    if v_gap = p_on then
      v_gap := coalesce((select max(v.applies_to) + 1 from public.legal_parameter_versions v
                          where v.key = v_r.key and v.status = 'approved' and v.applies_to < p_on
                            and (v_r.scope = v.scope or v_r.scope like v.scope || '-%')),
                        date_trunc('month', p_on)::date);
    end if;
    v_days := v_gap - p_on;
    v_sev := case when v_days <= c_critical_days then 'critical' when v_days <= c_high_days then 'high'
                  else 'medium' end;
    select label into v_label from public.legal_parameters where key = v_r.key;
    v_out := v_out || (public.legal_watch_upsert_detection(jsonb_build_object(
      'dedupe_key', format('gap:%s:%s:%s', v_r.key, v_r.scope, v_gap), 'kind', 'expected_missing', 'severity', v_sev,
      'topic', 'cobertura', 'suspected_keys', jsonb_build_array(v_r.key), 'scope', v_r.scope,
      'suggested_applies_from', v_gap, 'target_year', extract(year from v_gap)::int,
      'title', format('Falta «%s»%s desde el %s: la nómina de ese mes no se podrá calcular bien', coalesce(v_label, v_r.key),
                      case when v_r.scope = 'EC' then '' else ' (' || v_r.scope || ')' end, to_char(v_gap, 'DD/MM/YYYY')),
      'impact', public.legal_watch_impact(array[v_r.key], v_r.scope, v_gap)))
      || jsonb_build_object('key', v_r.key, 'scope', v_r.scope));
  end loop;
  return v_out;
end $$;
revoke all on function public.legal_watch_coverage_gaps(date, int) from public, anon, authenticated;

-- Los eventos esperados que a la fecha no llegaron (vigilancia-normativa.md
-- §4). Cada uno se cumple como dice su satisfied_by, y nada que llegue con
-- el token lo apaga solo (D40):
--   · 'version': una versión APROBADA de cada clave en ese año. Si ya se
--     detectó o hay un borrador, el aviso lo dice (otra clave: otro aviso).
--   · 'detection': una detección del tema y del año que el desarrollador
--     revisó, convertida con su versión viva, o con su copia comprobada.
--   · 'snapshot': la foto de SU fuente con el dato leído (el IPC, un número).
-- Cuando el evento avanza o se cumple, el aviso del estado anterior se cierra.
create or replace function public.legal_watch_expected_missing(p_on date)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_ranks constant text[] := array['critical', 'high', 'medium', 'info'];
  v_ev     public.legal_expected_events%rowtype;
  v_year   int;
  v_t      int;
  v_alert  jsonb;
  v_at     date;
  v_sev    text;
  v_done   boolean;
  v_state  text;
  v_key    text;
  v_prefix text;
  v_out    jsonb := '[]'::jsonb;
begin
  for v_ev in select * from public.legal_expected_events where enabled loop
    -- La ventana de un evento puede cruzar el año (el SBU: de diciembre a enero).
    foreach v_year in array array[extract(year from p_on)::int, extract(year from p_on)::int - 1] loop
      v_t := v_year + v_ev.target_offset;
      continue when p_on > make_date(v_t + v_ev.until_offset, split_part(v_ev.until_md, '-', 1)::int,
                                     split_part(v_ev.until_md, '-', 2)::int);
      v_prefix := format('expected:%s:%s', v_ev.id, v_t);
      v_done := case v_ev.satisfied_by
        when 'version' then
          cardinality(v_ev.keys) > 0
          and not exists (select 1 from unnest(v_ev.keys) k
                           where not exists (select 1 from public.legal_parameter_versions v
                                              where v.key = k and v.scope = 'EC' and v.status = 'approved'
                                                and extract(year from v.applies_from) = v_t))
        when 'detection' then
          exists (select 1 from public.legal_change_detections d
                   where d.topic = v_ev.topic and d.target_year = v_t and d.kind <> 'expected_missing'
                     and (d.status = 'triaged' or d.evidence_path is not null
                          or (d.status = 'converted'
                              and exists (select 1 from public.legal_parameter_versions v
                                           where v.detection_id = d.id and v.status in ('draft', 'approved')))))
        when 'snapshot' then
          exists (select 1 from public.legal_source_snapshots s
                   where s.source_id = v_ev.source_id
                     and s.extracted->>'period' = format('%s-%s', v_t, lpad(v_ev.period_month::text, 2, '0'))
                     and jsonb_typeof(s.extracted->'ipc_annual_pct') = 'number')
        else false end;
      if v_done then
        update public.legal_change_detections
           set status = 'dismissed', decision_note = 'El evento ya se cumplió.', decided_by = null, decided_at = now()
         where left(dedupe_key, char_length(v_prefix)) = v_prefix and status in ('new', 'triaged');
        continue;
      end if;
      v_sev := null;
      for v_alert in select * from jsonb_array_elements(v_ev.alerts) loop
        v_at := case when v_alert ? 'md'
                     then make_date(v_year, split_part(v_alert->>'md', '-', 1)::int, split_part(v_alert->>'md', '-', 2)::int)
                     else public.legal_watch_business_day(v_year, (v_alert->'bd'->>'month')::int,
                                                          (v_alert->'bd'->>'n')::int + coalesce((v_alert->'bd'->>'plus')::int, 0)) end;
        if v_at is not null and v_at <= p_on
           and (v_sev is null or array_position(c_ranks, v_alert->>'severity') < array_position(c_ranks, v_sev)) then
          v_sev := v_alert->>'severity';
        end if;
      end loop;
      continue when v_sev is null;
      -- En qué va: hay un borrador sin aprobar, se detectó y falta el
      -- borrador, o no se detectó nada.
      v_state := case
        when v_ev.satisfied_by = 'version' and cardinality(v_ev.keys) > 0
             and not exists (select 1 from unnest(v_ev.keys) k
                              where not exists (select 1 from public.legal_parameter_versions v
                                                 where v.key = k and v.scope = 'EC' and v.status in ('draft', 'approved')
                                                   and extract(year from v.applies_from) = v_t)) then 'borrador'
        when exists (select 1 from public.legal_change_detections d
                      where d.topic = v_ev.topic and d.target_year = v_t and d.kind <> 'expected_missing'
                        and d.status <> 'dismissed') then 'pendiente'
        else null end;
      v_key := v_prefix || coalesce(':' || v_state, '');
      update public.legal_change_detections
         set status = 'dismissed', decision_note = 'El evento avanzó a otro estado.', decided_by = null,
             decided_at = now()
       where left(dedupe_key, char_length(v_prefix)) = v_prefix and dedupe_key <> v_key
         and status in ('new', 'triaged');
      v_out := v_out || (public.legal_watch_upsert_detection(jsonb_build_object(
        'dedupe_key', v_key, 'kind', 'expected_missing', 'severity', v_sev,
        'topic', v_ev.topic, 'suspected_keys', to_jsonb(v_ev.keys), 'scope', 'EC', 'target_year', v_t,
        'title', format('%s %s: %s', v_ev.label, v_t,
                        case v_state when 'borrador' then 'hay un borrador sin aprobar'
                                     when 'pendiente' then 'ya se detectó, falta revisarlo o pasarlo a borrador'
                                     else 'no se detectó' end),
        'impact', public.legal_watch_impact(v_ev.keys, 'EC', make_date(v_t, 1, 1))))
        || jsonb_build_object('event', v_ev.id, 'year', v_t, 'state', v_state));
    end loop;
  end loop;
  return v_out;
end $$;
revoke all on function public.legal_watch_expected_missing(date) from public, anon, authenticated;

-- El chequeo diario (pg_cron) y el que pide el vigilante en cada corrida.
create or replace function public.legal_watch_scheduled_checks(p_on date default null)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  -- Cuántos días antes se avisa que un parámetro de la nómina se acaba.
  c_horizon_days constant int := 45;
  v_on date := coalesce(p_on, (now() at time zone 'America/Guayaquil')::date);
begin
  return jsonb_build_object('ok', true, 'on', v_on,
    'gaps', public.legal_watch_coverage_gaps(v_on, c_horizon_days),
    'expected_missing', public.legal_watch_expected_missing(v_on));
end $$;
revoke all on function public.legal_watch_scheduled_checks(date) from public, anon, authenticated;
grant execute on function public.legal_watch_scheduled_checks(date) to service_role;

-- Conservación: las fotos que no respaldan ninguna detección ni son la
-- última de su fuente se borran a los 400 días. Las detecciones y las
-- copias de la evidencia se conservan (son la historia de la base legal).
create or replace function public.purge_legal_watch_snapshots()
returns int
language plpgsql security definer
set search_path = public
as $$
declare
  c_keep_days constant int := 400;
  v_n int;
begin
  delete from public.legal_source_snapshots s
   where s.fetched_at < now() - make_interval(days => c_keep_days)
     and s.storage_path is null
     and not exists (select 1 from public.legal_change_detections d where d.snapshot_id = s.id)
     and not exists (select 1 from public.legal_sources src
                      where src.id = s.source_id and src.last_hash = s.content_sha256);
  get diagnostics v_n = row_count;
  return v_n;
end $$;
revoke all on function public.purge_legal_watch_snapshots() from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 7) La consola del desarrollador (/admin/plataforma)
-- ---------------------------------------------------------------------
-- La consola del desarrollador: todo lo abierto (sin tope: una crítica vieja
-- nunca se esconde) y las últimas 200 cerradas, con las versiones que salieron
-- de cada detección; los conteos los da la base; y la salud de cada fuente.
create or replace function public.platform_watch_overview()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_max_closed constant int := 200;
begin
  if not public.is_platform_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el desarrollador de la plataforma.');
  end if;
  return jsonb_build_object('ok', true,
    'last_run_at', (select max(last_run_at) from public.legal_sources),
    'closed_limit', c_max_closed,
    'counts', jsonb_build_object(
      'new', (select count(*) from public.legal_change_detections where status = 'new'),
      'triaged', (select count(*) from public.legal_change_detections where status = 'triaged'),
      'critical_open', (select count(*) from public.legal_change_detections
                         where status in ('new', 'triaged') and severity = 'critical'),
      'closed', (select count(*) from public.legal_change_detections where status in ('dismissed', 'converted'))),
    'detections', coalesce((select jsonb_agg(x.item order by x.rank, x.first_seen_at desc) from (
        select array_position(array['critical', 'high', 'medium', 'info'], d.severity) as rank, d.first_seen_at,
               jsonb_build_object(
                 'id', d.id, 'kind', d.kind, 'severity', d.severity, 'topic', d.topic, 'title', d.title,
                 'norm_number', d.norm_number, 'published_on', d.published_on, 'target_year', d.target_year,
                 'sources', to_jsonb(d.sources), 'suspected_keys', to_jsonb(d.suspected_keys), 'scope', d.scope,
                 'current_value', d.current_value, 'suggested_value', d.suggested_value,
                 'suggested_key', d.suggested_key, 'provisional', d.provisional,
                 'suggested_applies_from', d.suggested_applies_from, 'rule_id', d.rule_id,
                 'evidence_url', d.evidence_url, 'evidence_excerpt', d.evidence_excerpt,
                 'evidence_page', d.evidence_page, 'evidence_sha256', d.evidence_sha256,
                 'has_copy', d.evidence_path is not null, 'validation', d.validation, 'status', d.status,
                 'decision_note', d.decision_note, 'version_id', d.version_id, 'issue_url', d.issue_url,
                 'alerted_at', d.alerted_at,
                 'first_seen_at', d.first_seen_at, 'last_seen_at', d.last_seen_at, 'seen_count', d.seen_count,
                 'versions', coalesce((select jsonb_agg(jsonb_build_object('id', v.id, 'key', v.key, 'scope', v.scope,
                                                                           'status', v.status) order by v.created_at)
                                         from public.legal_parameter_versions v where v.detection_id = d.id),
                                      '[]'::jsonb)) as item
          from public.legal_change_detections d
         where d.status in ('new', 'triaged')
            or d.id in (select c.id from public.legal_change_detections c
                         where c.status in ('dismissed', 'converted')
                         order by c.first_seen_at desc limit c_max_closed)) x), '[]'::jsonb),
    'sources', coalesce((select jsonb_agg(jsonb_build_object(
        'id', s.id, 'label', s.label, 'url', s.url, 'kind', s.kind, 'cadence', s.cadence, 'enabled', s.enabled,
        'last_run_at', s.last_run_at, 'last_ok_at', s.last_ok_at, 'consecutive_failures', s.consecutive_failures,
        'failing_since', s.failing_since, 'shape_since', s.shape_since,
        'last_item_count', s.last_item_count, 'last_error', s.last_error,
        'shape_alert', s.shape_since is not null
                       or exists (select 1 from public.legal_change_detections d
                                   where left(d.dedupe_key, char_length(s.id) + 7) = 'shape:' || s.id || ':'
                                     and d.status in ('new', 'triaged')))
        order by s.id) from public.legal_sources s), '[]'::jsonb));
end $$;
revoke all on function public.platform_watch_overview() from public, anon;
grant execute on function public.platform_watch_overview() to authenticated;

-- Revisar (solo lo nuevo), descartar con nota (lo nuevo o revisado) o
-- reabrir (solo lo descartado; vuelve a avisar). Si la consola dice de qué
-- estado parte (expected_status) y otra pestaña ya lo cambió, no se pisa.
-- La nota queda también en la bitácora. Lo convertido se decide en su
-- parámetro (rechazar el borrador la devuelve a revisada).
create or replace function public.platform_detection_decide(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_note_min constant int := 3;
  c_note_max constant int := 500;
  v_id       uuid := public.try_uuid(p->>'id');
  v_action   text := p->>'action';
  v_note     text := nullif(btrim(coalesce(p->>'note', '')), '');
  v_expected text := nullif(p->>'expected_status', '');
  v_d        public.legal_change_detections%rowtype;
  v_allowed  text[];
begin
  if not public.is_platform_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el desarrollador de la plataforma.');
  end if;
  if v_action is null or v_action not in ('triage', 'dismiss', 'reopen') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Acción no válida.');
  end if;
  select * into v_d from public.legal_change_detections where id = v_id for update;
  if v_d.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa detección no existe.');
  end if;
  if v_d.status = 'converted' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ya se pasó a borrador: lo que sigue se decide en el parámetro.');
  end if;
  if v_expected is not null and v_expected is distinct from v_d.status then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La detección cambió mientras la mirabas: recarga la bandeja.');
  end if;
  v_allowed := case v_action when 'triage' then array['new'] when 'dismiss' then array['new', 'triaged']
                             else array['dismissed'] end;
  if not (v_d.status = any (v_allowed)) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Esa acción no corresponde al estado de la detección: recarga la bandeja.');
  end if;
  if v_action = 'dismiss' and char_length(coalesce(v_note, '')) not between c_note_min and c_note_max then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe por qué se descarta.');
  end if;
  update public.legal_change_detections
     set status = case v_action when 'triage' then 'triaged' when 'dismiss' then 'dismissed' else 'new' end,
         decision_note = case when v_action = 'dismiss' then v_note else decision_note end,
         alerted_at = case when v_action = 'reopen' then null else alerted_at end,
         decided_by = auth.uid(), decided_at = now()
   where id = v_d.id;
  perform public.log_audit(case v_action when 'triage' then 'legal.detection_triaged'
                                         when 'dismiss' then 'legal.detection_dismissed'
                                         else 'legal.detection_reopened' end,
                           'legal_change_detection', v_d.id::text,
                           jsonb_build_object('from', v_d.status, 'note', v_note));
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.platform_detection_decide(jsonb) from public, anon;
grant execute on function public.platform_detection_decide(jsonb) to authenticated;

-- G07 con la detección de origen: «Pasar a borrador» desde la bandeja llena
-- la base legal, el enlace, el extracto y la huella, pero el VALOR lo teclea
-- el desarrollador (tiene que estar en el extracto, y ser el que sugiere la
-- regla, o justificarse por escrito). Una detección que señala varias
-- claves (las dos tasas del IESS) da un borrador por clave y ámbito; queda
-- revisada mientras falte alguna y convertida cuando todas tienen el suyo.
-- Aprobar sigue siendo solo platform_param_decide.
create or replace function public.platform_param_draft(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_min_justification constant int := 20;
  v_key     text := btrim(coalesce(p->>'key', ''));
  v_scope   text := coalesce(nullif(btrim(p->>'scope'), ''), 'EC');
  v_value   jsonb := p->'value';
  v_from    date := public.try_date(p->>'applies_from');
  v_to      date := public.try_date(p->>'applies_to');
  v_basis   text := btrim(coalesce(p->>'legal_basis', ''));
  v_excerpt text := nullif(btrim(coalesce(p->>'evidence_excerpt', '')), '');
  v_just    text := nullif(btrim(coalesce(p->>'justification', '')), '');
  v_url     text := nullif(btrim(coalesce(p->>'source_url', '')), '');
  v_hash    text := nullif(lower(btrim(coalesce(p->>'evidence_hash', ''))), '');
  v_det_id  uuid := public.try_uuid(p->>'detection_id');
  v_prov    boolean;
  v_det     public.legal_change_detections%rowtype;
  v_kind    text;
  v_id      uuid;
begin
  if not public.is_platform_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el desarrollador de la plataforma.');
  end if;
  if jsonb_typeof(p->'provisional') not in ('boolean', 'null') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Indica si el valor es provisional (sí o no).');
  end if;
  v_prov := coalesce(case when jsonb_typeof(p->'provisional') = 'boolean' then (p->>'provisional')::boolean end, false);
  select value_kind into v_kind from public.legal_parameters where key = v_key;
  if v_kind is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Ese parámetro no está en el catálogo.');
  end if;
  if nullif(p->>'detection_id', '') is not null then
    select * into v_det from public.legal_change_detections where id = v_det_id for update;
    if v_det.id is null or v_det.status = 'dismissed' then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Esa detección no existe o se descartó.');
    end if;
    if v_det.kind = 'formula_change' then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Esa norma cambia cómo se calcula: hace falta código, no un valor nuevo.');
    end if;
    if not (v_key = any (v_det.suspected_keys)) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Ese parámetro no es uno de los que la detección señala.');
    end if;
    if exists (select 1 from public.legal_parameter_versions v
                where v.detection_id = v_det.id and v.key = v_key and v.scope = v_scope
                  and v.status in ('draft', 'approved')) then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Esa clave y ese ámbito ya tienen su borrador desde esta detección.');
    end if;
  end if;
  if v_from is null or (v_to is not null and v_to < v_from) or char_length(v_basis) not between 3 and 300
     or v_scope !~ '^EC(-[a-z_]+)*$' or (v_url is not null and v_url !~ '^https://')
     or (v_hash is not null and v_hash !~ '^[0-9a-f]{64}$') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Revisa la vigencia, el ámbito, la base legal, el enlace (https) y la huella (SHA-256).');
  end if;
  if (v_kind in ('number', 'percent', 'money') and jsonb_typeof(v_value) is distinct from 'number')
     or (v_kind = 'table' and jsonb_typeof(v_value) is distinct from 'array')
     or (v_kind = 'dates' and (jsonb_typeof(v_value) is distinct from 'array'
         or exists (select 1 from jsonb_array_elements_text(v_value) d where public.try_date(d) is null)))
     or v_value is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El valor no tiene la forma de ese parámetro.');
  end if;
  -- Un monto lleva hasta dos decimales: «12.336» de una norma es 12336, no 12,336.
  if v_kind = 'money' and (v_value #>> '{}')::numeric <> round((v_value #>> '{}')::numeric, 2) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Un monto lleva hasta dos decimales (en una norma, «12.336» son doce mil trescientos treinta y seis).');
  end if;
  -- El valor tecleado tiene que aparecer en la evidencia, o se justifica por escrito.
  if not public.legal_value_in_text(v_value, v_excerpt) and char_length(coalesce(v_just, '')) < c_min_justification then
    return jsonb_build_object('ok', false, 'error', 'evidence_required',
      'message', 'El valor no aparece en el extracto de la evidencia: pega el texto de la norma o justifica por escrito (20 caracteres o más).');
  end if;
  -- Y tiene que ser el que leyó la regla para esa clave, o se justifica.
  if v_det.id is not null and v_det.suggested_key = v_key and jsonb_typeof(v_det.suggested_value) = 'number'
     and v_value is distinct from v_det.suggested_value and char_length(coalesce(v_just, '')) < c_min_justification then
    return jsonb_build_object('ok', false, 'error', 'evidence_required',
      'message', format('Lo que tecleaste no es lo que leyó la regla (%s): corrígelo o justifica por escrito (20 caracteres o más).',
                        v_det.suggested_value #>> '{}'));
  end if;
  insert into public.legal_parameter_versions (key, scope, value, applies_from, applies_to, legal_basis,
    source_url, evidence_excerpt, evidence_hash, justification, provisional, created_by, detection_id)
  values (v_key, v_scope, v_value, v_from, v_to, v_basis, v_url, v_excerpt, v_hash, v_just, v_prov, auth.uid(), v_det.id)
  returning id into v_id;
  if v_det.id is not null then
    update public.legal_change_detections set
      status = case when not exists (select 1 from unnest(suspected_keys) k
                                      where not exists (select 1 from public.legal_parameter_versions v
                                                         where v.detection_id = v_det.id and v.key = k
                                                           and v.status in ('draft', 'approved')))
                    then 'converted' else 'triaged' end,
      version_id = v_id, decided_by = auth.uid(), decided_at = now()
     where id = v_det.id;
    perform public.log_audit('legal.detection_converted', 'legal_change_detection', v_det.id::text,
      jsonb_build_object('version', v_id, 'key', v_key, 'scope', v_scope));
  end if;
  perform public.log_audit('legal.param_drafted', 'legal_parameter_version', v_id::text,
    jsonb_build_object('key', v_key, 'scope', v_scope, 'applies_from', v_from, 'detection', v_det.id));
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.platform_param_draft(jsonb) from public, anon;
grant execute on function public.platform_param_draft(jsonb) to authenticated;

-- Aprobar o rechazar un borrador (G07, con lo que encontró la revisión de
-- G08): aprobar cierra la versión anterior y avisa a cada negocio; un cambio
-- de más del 20 % pide confirmarlo, también frente a la versión del año
-- anterior aunque ya haya terminado (la fracción básica, la canasta).
-- Rechazar el borrador de una detección la devuelve a revisada (si no le
-- queda otro borrador vivo), así el evento esperado vuelve a avisar.
create or replace function public.platform_param_decide(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_big_change constant numeric := 0.20;
  v_id      uuid := public.try_uuid(p->>'id');
  v_approve boolean;
  v_confirm boolean;
  v_note    text := nullif(btrim(coalesce(p->>'note', '')), '');
  v_row     public.legal_parameter_versions%rowtype;
  v_prev    public.legal_parameter_versions%rowtype;
  v_same    public.legal_parameter_versions%rowtype;
  v_cmp     public.legal_parameter_versions%rowtype;
  v_change  numeric;
begin
  if not public.is_platform_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el desarrollador de la plataforma.');
  end if;
  if jsonb_typeof(p->'approve') is distinct from 'boolean'
     or jsonb_typeof(p->'confirm_big_change') not in ('boolean', 'null') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Indica si apruebas o rechazas.');
  end if;
  v_approve := (p->>'approve')::boolean;
  v_confirm := coalesce(case when jsonb_typeof(p->'confirm_big_change') = 'boolean'
                             then (p->>'confirm_big_change')::boolean end, false);
  select * into v_row from public.legal_parameter_versions where id = v_id and status = 'draft' for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese borrador no existe o ya se decidió.');
  end if;
  if not v_approve then
    if char_length(coalesce(v_note, '')) < 3 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe por qué se rechaza.');
    end if;
    update public.legal_parameter_versions set status = 'rejected', decision_note = v_note,
      approved_by = auth.uid(), approved_at = now() where id = v_id;
    if v_row.detection_id is not null then
      update public.legal_change_detections d
         set status = case when d.status = 'converted' then 'triaged' else d.status end,
             version_id = (select v.id from public.legal_parameter_versions v
                            where v.detection_id = d.id and v.status in ('draft', 'approved')
                            order by v.created_at desc limit 1)
       where d.id = v_row.detection_id;
    end if;
    perform public.log_audit('legal.param_rejected', 'legal_parameter_version', v_id::text,
      jsonb_build_object('detection', v_row.detection_id, 'note', v_note));
    return jsonb_build_object('ok', true, 'status', 'rejected');
  end if;
  -- Una versión aprobada que empieza el mismo día: la nueva la reemplaza
  -- (corrige un valor mal escrito o confirma uno provisional). Las nóminas
  -- cerradas guardan la vieja en su copia; las abiertas piden recalcular.
  select * into v_same from public.legal_parameter_versions
   where key = v_row.key and scope = v_row.scope and status = 'approved'
     and applies_from = v_row.applies_from
   for update;
  -- La versión vigente justo antes de la nueva (mismo parámetro y ámbito).
  select * into v_prev from public.legal_parameter_versions
   where key = v_row.key and scope = v_row.scope and status = 'approved'
     and applies_from < v_row.applies_from
     and coalesce(applies_to, 'infinity'::date) >= v_row.applies_from
   for update;
  -- Con qué se compara el cambio: la reemplazada, la vigente antes o, si no
  -- hay, la última aprobada anterior aunque ya haya terminado.
  if v_same.id is not null then
    v_cmp := v_same;
  elsif v_prev.id is not null then
    v_cmp := v_prev;
  else
    select * into v_cmp from public.legal_parameter_versions
     where key = v_row.key and scope = v_row.scope and status = 'approved' and applies_from < v_row.applies_from
     order by applies_from desc limit 1;
  end if;
  if v_same.id is not null then
    v_prev := v_same;
  end if;
  if v_cmp.id is not null and jsonb_typeof(v_cmp.value) = 'number' and jsonb_typeof(v_row.value) = 'number'
     and (v_cmp.value #>> '{}')::numeric <> 0 then
    v_change := abs((v_row.value #>> '{}')::numeric / (v_cmp.value #>> '{}')::numeric - 1);
    if v_change > c_big_change and not v_confirm then
      return jsonb_build_object('ok', false, 'error', 'needs_confirmation',
        'message', format('El valor cambia un %s %% respecto del anterior (%s): confírmalo de nuevo.',
                          round(v_change * 100, 1), v_cmp.value #>> '{}'));
    end if;
  end if;
  -- Un reemplazo del mismo día que termina antes que la reemplazada dejaría
  -- días sin valor (y toda nómina de esos días fallaría), salvo que otra
  -- versión empiece justo al día siguiente.
  if v_same.id is not null
     and coalesce(coalesce(v_row.applies_to, v_same.applies_to), 'infinity'::date)
         < coalesce(v_same.applies_to, 'infinity'::date)
     and not exists (select 1 from public.legal_parameter_versions n
                      where n.key = v_row.key and n.scope = v_row.scope and n.status = 'approved'
                        and n.applies_from = coalesce(v_row.applies_to, v_same.applies_to) + 1) then
    return jsonb_build_object('ok', false, 'error', 'gap',
      'message', 'La versión nueva termina antes que la que reemplaza y dejaría días sin valor: ajusta su vigencia.');
  end if;
  -- Todo o nada: si la aprobación se cruza con otra versión, no queda
  -- ningún cambio a medias (ni la anterior recortada ni la reemplazada).
  begin
    if v_same.id is not null then
      update public.legal_parameter_versions set status = 'superseded',
             decision_note = left(coalesce(decision_note || ' · ', '') || 'Reemplazada por ' || v_row.id, 500)
       where id = v_same.id;
      -- Sin fecha final propia, la nueva termina donde terminaba la reemplazada.
      if v_row.applies_to is null and v_same.applies_to is not null then
        update public.legal_parameter_versions set applies_to = v_same.applies_to where id = v_id;
      end if;
    elsif v_prev.id is not null then
      update public.legal_parameter_versions set applies_to = v_row.applies_from - 1 where id = v_prev.id;
    end if;
    update public.legal_parameter_versions set status = 'approved', decision_note = v_note,
      approved_by = auth.uid(), approved_at = now() where id = v_id;
  exception when exclusion_violation then
    return jsonb_build_object('ok', false, 'error', 'overlap',
      'message', 'Se cruza con otra versión aprobada de ese parámetro y ámbito: ajusta la vigencia.');
  end;
  insert into public.legal_param_notices (tenant_id, version_id)
  select t.id, v_id from public.tenants t
  on conflict do nothing;
  perform public.log_audit('legal.param_approved', 'legal_parameter_version', v_id::text,
    jsonb_build_object('key', v_row.key, 'scope', v_row.scope, 'applies_from', v_row.applies_from,
                       'closed_previous', case when v_same.id is null then v_prev.id end,
                       'replaced', v_same.id));
  return jsonb_build_object('ok', true, 'status', 'approved',
    'closed_previous', case when v_same.id is null then v_prev.id end, 'replaced', v_same.id);
end $$;
revoke all on function public.platform_param_decide(jsonb) from public, anon;
grant execute on function public.platform_param_decide(jsonb) to authenticated;

-- Lo que la nómina del negocio necesita saber del vigilante: los avisos
-- abiertos de valores legales que faltan (los arma la base, nunca el
-- token). Cada copia de la plantilla los ve en RRHH → Nómina aunque nadie
-- mire los issues de GitHub (docs/34).
create or replace function public.legal_watch_payroll_alerts()
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select case
    when not (public.has_tenant_permission('payroll.review') or public.has_tenant_permission('payroll.approve')) then
      jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No tienes permiso para ver esto en RRHH.')
    else jsonb_build_object('ok', true,
      'alerts', coalesce((select jsonb_agg(jsonb_build_object('severity', d.severity, 'title', d.title,
                                                              'applies_from', d.suggested_applies_from)
                                           order by array_position(array['critical', 'high'], d.severity),
                                                    d.suggested_applies_from nulls last)
                            from public.legal_change_detections d
                           where d.kind = 'expected_missing' and d.status in ('new', 'triaged')
                             and d.severity in ('critical', 'high')), '[]'::jsonb))
  end;
$$;
revoke all on function public.legal_watch_payroll_alerts() from public, anon;
grant execute on function public.legal_watch_payroll_alerts() to authenticated;

-- ---------------------------------------------------------------------
-- 8) Los trabajos programados (hora de Quito = UTC − 5)
-- ---------------------------------------------------------------------
-- 06:30: lo que se acaba y lo que no llegó (antes de la corrida de las 07:00).
-- El 1 de cada mes, 03:50: la conservación de las fotos.
do $$
begin
  if exists (select 1 from cron.job where jobname = 'legal-watch-checks-daily') then
    perform cron.unschedule('legal-watch-checks-daily');
  end if;
  perform cron.schedule('legal-watch-checks-daily', '30 11 * * *', $c$select public.legal_watch_scheduled_checks()$c$);
  if exists (select 1 from cron.job where jobname = 'legal-watch-purge-monthly') then
    perform cron.unschedule('legal-watch-purge-monthly');
  end if;
  perform cron.schedule('legal-watch-purge-monthly', '50 8 1 * *', $c$select public.purge_legal_watch_snapshots()$c$);
end $$;
