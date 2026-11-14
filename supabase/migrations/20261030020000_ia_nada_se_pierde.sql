-- =====================================================================
-- Nada de lo que escribe o genera la IA se pierde, y cada propuesta dice
-- su red y trae el texto listo para pegar (D85; F-343, F-345; pedido 5c
-- del dueño, plan maestro §9.4, punto 1 y la conservación del punto 4;
-- pregunta 52; 30-oct).
--
-- Hasta aquí el esquema estricto de la IA cobraba (como tokens) el pilar,
-- el CTA, la razón de negocio y la métrica de éxito de cada propuesta y la
-- nota de calidad de la semana, y ni `proposalRow` ni `ai_insert_proposal`
-- los guardaban; `ai_runs` guardaba el costo y los tokens de cada llamada,
-- no lo que se mandó ni lo que volvió; y `ai_media_to_remove` borraba a los
-- 90 días toda imagen, también la publicada.
--
-- Qué cambia (las firmas y los permisos de cada función, igual):
-- 1) marketing_proposals gana pillar (≤ 120), cta (≤ 300), business_reason
--    (≤ 600), success_metric (≤ 300), platforms (las redes: instagram,
--    tiktok, facebook o youtube, sin repetidos y hasta 4) y post_text (el
--    texto listo para pegar en la red, ≤ 2 200, el tope del caption del
--    guion); weekly_briefs gana data_quality_note (≤ 600) y proposal_media
--    gana source_photo_url (la foto del plato que se usó al generar, ≤ 600).
-- 2) ai_run_io (nueva): por corrida de ai_runs, lo que se le mandó a la IA
--    y lo que volvió. Sin datos personales (el tablero sale limpio de
--    buildPayload y el del resumen pasa además por personalDataIn; en la
--    respuesta se tapan correos y números largos). La lee solo el
--    dueño (RLS) mientras no vence; la escribe solo la Edge Function
--    (service_role) con ai_save_run_io, que también borra lo vencido.
-- 3) ai_save_run_io (nueva, solo service_role): valida antes de convertir,
--    acepta hasta 1 MB por lado, solo una corrida del negocio ya cerrada (no
--    una reserva), rechaza un correo como red de seguridad, borra lo vencido
--    (180 días) y no duplica (on conflict do nothing).
-- 4) ai_proposal_snapshot v2 = v1 (20261026010000) con las seis claves: la
--    versión 1 de la IA y cada versión del equipo las guardan.
-- 5) ai_insert_proposal v2 = v1 (20261026010000) con las seis columnas
--    nuevas (las redes que no son de la lista, o lo que no es una lista, no
--    entran; las demás, en el orden en que las puso la IA).
-- 6) ai_save_week v6 = v5 con data_quality_note (un texto de hasta 600
--    caracteres, o nada).
-- 7) ai_proposal_context v2 = v1 (20261013220000) con las seis: el guion y
--    la variante saben la red y el texto.
-- 8) ai_edit_proposal v2 = v1 con el formato «historia» y el texto de la
--    publicación (hasta 2 200) entre lo que el dueño corrige.
-- 9) ai_media_context v2 = v1 (20261026040000) que anota la foto del plato
--    con que se pidió la imagen (si después cambia la foto, el registro
--    conserva la que se usó).
-- 10) ai_media_to_remove v2 = v1 con la conservación de la pregunta 52: lo
--    descartado, a los 7 días del descarte; lo publicado y todo video, a
--    los 365; lo demás, a los 90 (ajusta D46). jobs_dispatch la sigue
--    llamando igual.
--
-- La conservación de ai_run_io vive en su función de escritura, no en
-- jobs_dispatch ni en run_scheduled_retention (no tiene archivos en Storage
-- y esas funciones son de otro frente).
--
-- Idempotente (add column if not exists, la tabla nueva con if not exists, los
-- CHECK con nombre se rehacen, create or replace) y no destructiva: las
-- propuestas que ya existen quedan con platforms vacío y los textos nuevos
-- en null (la IA no los escribió entonces).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) Las columnas nuevas
-- ---------------------------------------------------------------------
alter table public.marketing_proposals
  add column if not exists pillar text
    constraint marketing_proposals_pillar_check check (pillar is null or char_length(pillar) <= 120),
  add column if not exists cta text
    constraint marketing_proposals_cta_check check (cta is null or char_length(cta) <= 300),
  add column if not exists business_reason text
    constraint marketing_proposals_business_reason_check
      check (business_reason is null or char_length(business_reason) <= 600),
  add column if not exists success_metric text
    constraint marketing_proposals_success_metric_check
      check (success_metric is null or char_length(success_metric) <= 300),
  add column if not exists platforms text[] not null default '{}'::text[],
  add column if not exists post_text text
    constraint marketing_proposals_post_text_check
      check (post_text is null or char_length(post_text) <= 2200);
-- Las redes: las que vigila el negocio (competitors.platform) y Facebook,
-- que pidió el dueño (§9.4); sin repetidos lo garantiza ai_insert_proposal.
alter table public.marketing_proposals drop constraint if exists marketing_proposals_platforms_check;
alter table public.marketing_proposals add constraint marketing_proposals_platforms_check
  check (platforms <@ array['instagram', 'tiktok', 'facebook', 'youtube']::text[]
         and cardinality(platforms) <= 4);

comment on column public.marketing_proposals.pillar is
  'D85 (F-343): el pilar de contenido que escribió la IA (producto, proceso, personas…); hasta 120 caracteres.';
comment on column public.marketing_proposals.cta is
  'D85 (F-343): la llamada a la acción del final, como la escribió la IA; hasta 300 caracteres.';
comment on column public.marketing_proposals.business_reason is
  'D85 (F-343): a qué objetivo del negocio responde (margen, stock, zona, perfil); hasta 600 caracteres.';
comment on column public.marketing_proposals.success_metric is
  'D85 (F-343): qué medir y cuánto sería bueno; hasta 300 caracteres.';
comment on column public.marketing_proposals.platforms is
  'D85: las redes donde conviene publicarla (instagram, tiktok, facebook, youtube), sin repetidos; vacío en las anteriores a D85.';
comment on column public.marketing_proposals.post_text is
  'D85: el texto listo para pegar en la red (la publicación y sus hashtags); hasta 2200 caracteres, el tope del caption del guion. Lo corrige el dueño con ai_edit_proposal.';

alter table public.weekly_briefs
  add column if not exists data_quality_note text
    constraint weekly_briefs_data_quality_note_check
      check (data_quality_note is null or char_length(data_quality_note) <= 600);
comment on column public.weekly_briefs.data_quality_note is
  'D85 (F-343): la nota de la IA sobre la calidad de los datos de la semana (vacía si no había nada que avisar); hasta 600 caracteres.';

alter table public.proposal_media
  add column if not exists source_photo_url text
    constraint proposal_media_source_photo_url_check
      check (source_photo_url is null or char_length(source_photo_url) <= 600);
comment on column public.proposal_media.source_photo_url is
  'D85: la foto del plato (bucket público de la carta) con que se pidió la imagen, tal como estaba al pedirla; null en las anteriores a D85.';

-- ---------------------------------------------------------------------
-- 2) Lo que se mandó a la IA y lo que volvió
-- ---------------------------------------------------------------------
create table if not exists public.ai_run_io (
  run_id        uuid primary key references public.ai_runs(id) on delete cascade,
  tenant_id     uuid not null default public.current_tenant_id() references public.tenants(id) on delete cascade,
  payload_json  jsonb not null constraint ai_run_io_payload_check check (jsonb_typeof(payload_json) = 'object'),
  response_json jsonb constraint ai_run_io_response_check
                  check (response_json is null or jsonb_typeof(response_json) = 'object'),
  created_at    timestamptz not null default now(),
  expires_at    timestamptz not null,
  constraint ai_run_io_expires_check check (expires_at > created_at)
);
create index if not exists ai_run_io_tenant_idx on public.ai_run_io (tenant_id);
create index if not exists ai_run_io_expires_idx on public.ai_run_io (expires_at);
comment on table public.ai_run_io is
  'D85 (F-343): por corrida de ai_runs, lo que se le mandó a la IA (el prompt tal como viajó, el modelo, el esfuerzo, la herramienta y el largo del sistema) y lo que volvió (cada texto con sus correos y números largos tapados, maskPersonalData). Sin datos personales: el tablero sale limpio de buildPayload, el del resumen pasa además por personalDataIn y ai_save_run_io rechaza un correo. La lee solo el dueño mientras no vence; la escribe solo la Edge Function (service_role) por ai_save_run_io, que borra lo vencido (180 días).';
comment on column public.ai_run_io.expires_at is
  'D85: hasta cuándo se conserva (180 días desde que se guardó); ai_save_run_io borra lo vencido en cada guardado y la policy ya no lo deja ver.';

alter table public.ai_run_io enable row level security;
drop policy if exists ai_run_io_admin_select on public.ai_run_io;
create policy ai_run_io_admin_select on public.ai_run_io
  for select to authenticated
  using ((select public.is_admin()) and tenant_id = public.current_tenant_id() and expires_at > now());
revoke all on public.ai_run_io from public, anon, authenticated;
grant select on public.ai_run_io to authenticated;

-- ---------------------------------------------------------------------
-- 3) ai_save_run_io: la Edge Function guarda la copia de una corrida
-- ---------------------------------------------------------------------
create or replace function public.ai_save_run_io(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  -- D85: cuánto se conserva y lo más que se guarda de cada lado.
  c_keep_days constant integer := 180;
  c_max_bytes constant integer := 1048576;
  -- Un correo en cualquier texto, uno por uno: el patrón de lib/ai/privacy.ts
  -- (un texto que empieza con «@usuario.red» no lo es).
  c_email constant jsonpath := '$.** ? (@ like_regex "[^\\s@]+@[^\\s@]+\\.[a-z]{2,}" flag "i")';
  v_run      uuid;
  v_tenant   uuid;
  v_status   text;
  v_response jsonb;
  v_expires  timestamptz;
begin
  -- La forma, antes de convertir nada.
  if p is null or jsonb_typeof(p) <> 'object'
     or jsonb_typeof(p->'payload') is distinct from 'object'
     or coalesce(jsonb_typeof(p->'response'), 'null') not in ('object', 'null') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Lo enviado va como un objeto y lo recibido, como un objeto o vacío.');
  end if;
  v_run := public.try_uuid(p->>'run_id');
  if v_run is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta la corrida.');
  end if;
  v_response := case when jsonb_typeof(p->'response') = 'object' then p->'response' end;
  if octet_length((p->'payload')::text) > c_max_bytes
     or octet_length(coalesce(v_response::text, '')) > c_max_bytes then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Lo enviado o lo recibido pasa de 1 MB: no se guarda.');
  end if;
  -- Una corrida del negocio que ya se anotó (ai_log_run cerró su reserva).
  select tenant_id, status into v_tenant, v_status
    from public.ai_runs
   where id = v_run and tenant_id = public.current_tenant_id();
  if v_tenant is null or v_status = 'reserva' then
    return jsonb_build_object('ok', false, 'error', 'not_found',
      'message', 'Esa corrida no existe o sigue reservada.');
  end if;
  -- Red de seguridad: la limpieza completa (correos, celulares, cédulas) va
  -- en el código, antes de enviar (sanitizeText y personalDataIn); aquí, el
  -- correo.
  if jsonb_path_exists(p->'payload', c_email)
     or (v_response is not null and jsonb_path_exists(v_response, c_email)) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Lo enviado o lo recibido trae un dato personal (un correo): no se guarda.');
  end if;
  -- La conservación vive aquí: cada guardado borra lo vencido.
  delete from public.ai_run_io where expires_at <= now();
  insert into public.ai_run_io (run_id, tenant_id, payload_json, response_json, created_at, expires_at)
  values (v_run, v_tenant, p->'payload', v_response, now(), now() + make_interval(days => c_keep_days))
  on conflict (run_id) do nothing;
  select expires_at into v_expires from public.ai_run_io where run_id = v_run;
  return jsonb_build_object('ok', true, 'run_id', v_run, 'expires_at', v_expires);
end $$;
revoke all on function public.ai_save_run_io(jsonb) from public, anon, authenticated;
grant execute on function public.ai_save_run_io(jsonb) to service_role;
comment on function public.ai_save_run_io(jsonb) is
  'D85 (F-343): guarda lo que se mandó a la IA y lo que volvió en una corrida ya anotada del negocio ({run_id, payload, response}); hasta 1 MB por lado, sin correos, sin duplicar; borra lo vencido (180 días). Solo service_role (la Edge Function ai-weekly).';

-- ---------------------------------------------------------------------
-- 4) ai_proposal_snapshot v2: la foto de una versión con las seis claves
-- ---------------------------------------------------------------------
-- D85: lo que escribe la IA de una propuesta (y el texto de la publicación,
-- que el equipo corrige) queda en cada versión; la evidencia y el puntaje
-- siguen sin cambiar entre versiones.
create or replace function public.ai_proposal_snapshot(p public.marketing_proposals)
returns jsonb
language sql immutable
set search_path = public
as $$
  select jsonb_build_object(
    'title', p.title, 'format', p.format, 'hook', p.hook,
    'script_outline', p.script_outline, 'best_time', p.best_time,
    'effort', p.effort, 'menu_item_id', p.menu_item_id, 'why', p.why,
    'pillar', p.pillar, 'cta', p.cta, 'business_reason', p.business_reason,
    'success_metric', p.success_metric, 'platforms', to_jsonb(p.platforms),
    'post_text', p.post_text);
$$;
revoke all on function public.ai_proposal_snapshot(public.marketing_proposals) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 5) ai_insert_proposal v2: con el pilar, el CTA, la razón, la métrica, las
--    redes y el texto listo
-- ---------------------------------------------------------------------
-- D85 (F-343): lo que la IA escribe y se paga queda guardado. Las redes, en
-- el orden en que las puso la IA, sin repetidos y solo las de la lista.
create or replace function public.ai_insert_proposal(
  p_brief uuid,
  p jsonb,
  p_variant_of uuid,
  p_origin text,
  p_rejected_reason text
)
returns uuid
language plpgsql
set search_path = public
as $$
declare
  v_effort text;
  v_menu   uuid;
  v_run    uuid;
  v_reason text := nullif(btrim(coalesce(p_rejected_reason, '')), '');
  v_brief  record;
  v_id     uuid;
  v_platforms text[];
begin
  if p is null or jsonb_typeof(p) <> 'object' then
    raise exception 'Propuesta no válida: no es un objeto.' using errcode = 'P0001';
  end if;
  if p_origin is null or p_origin not in ('resumen', 'reescritura', 'variante') then
    raise exception 'Origen de la propuesta no válido: %', left(coalesce(p_origin, '(sin origen)'), 40)
      using errcode = 'P0001';
  end if;
  -- Una rechazada llega con su motivo; un motivo vacío no la vuelve propuesta.
  if p_rejected_reason is not null and (v_reason is null or char_length(v_reason) > 500) then
    raise exception 'El motivo del rechazo va de 1 a 500 caracteres: %', left(coalesce(p->>'title', '(sin título)'), 80)
      using errcode = 'P0001';
  end if;
  select id, tenant_id, week_start into v_brief from public.weekly_briefs where id = p_brief;
  if v_brief.id is null then
    raise exception 'Esa semana no existe.' using errcode = 'P0001';
  end if;
  v_effort := p->>'effort';
  v_menu := public.try_uuid(p->>'menu_item_id');
  if v_menu is not null and not exists (select 1 from public.menu_items where id = v_menu) then
    v_menu := null;
  end if;
  -- La corrida que la escribió: del negocio, de la semana y del paso de su
  -- origen (resumen, resumen_reintento…); si no, queda sin corrida.
  v_run := public.try_uuid(p->>'run_id');
  if v_run is not null and not exists (
       select 1 from public.ai_runs r
        where r.id = v_run and r.tenant_id = v_brief.tenant_id
          and r.week_start = v_brief.week_start
          and split_part(r.step, '_', 1) = p_origin) then
    v_run := null;
  end if;
  v_platforms := coalesce((
    select array_agg(t.x order by t.first)
      from (select e.x, min(e.n) as first
              from jsonb_array_elements_text(case when jsonb_typeof(p->'platforms') = 'array'
                                                  then p->'platforms' else '[]'::jsonb end)
                   with ordinality as e(x, n)
             where e.x in ('instagram', 'tiktok', 'facebook', 'youtube')
             group by e.x) t), '{}'::text[]);
  begin
    insert into public.marketing_proposals (
      tenant_id, brief_id, title, format, hook, script_outline, best_time, effort, menu_item_id,
      why, evidence, rubric_score, variant_of, origin, run_id, status, ai_rejected_reason,
      pillar, cta, business_reason, success_metric, platforms, post_text
    ) values (
      v_brief.tenant_id,
      p_brief,
      p->>'title',
      nullif(p->>'format', ''),
      nullif(p->>'hook', ''),
      nullif(p->>'script_outline', ''),
      nullif(p->>'best_time', ''),
      case when v_effort in ('bajo', 'medio', 'alto') then v_effort end,
      v_menu,
      nullif(p->>'why', ''),
      case when jsonb_typeof(p->'evidence') = 'array' then p->'evidence' else '[]'::jsonb end,
      public.try_int(p->>'rubric_score'),
      p_variant_of,
      p_origin,
      v_run,
      case when v_reason is null then 'propuesta' else 'descartada' end,
      v_reason,
      nullif(p->>'pillar', ''),
      nullif(p->>'cta', ''),
      nullif(p->>'business_reason', ''),
      nullif(p->>'success_metric', ''),
      v_platforms,
      nullif(p->>'post_text', '')
    ) returning id into v_id;
  exception when check_violation or not_null_violation then
    raise exception 'Propuesta no válida: %', left(coalesce(p->>'title', '(sin título)'), 80)
      using errcode = 'P0001';
  end;
  -- La versión 1, de la IA: la foto de lo que escribió.
  perform public.ai_add_version(v_id, 'proposal',
    (select public.ai_proposal_snapshot(mp) from public.marketing_proposals mp where mp.id = v_id), 'ia');
  return v_id;
end $$;
revoke all on function public.ai_insert_proposal(uuid, jsonb, uuid, text, text) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 6) ai_save_week v6: con la nota de calidad de la semana
-- ---------------------------------------------------------------------
create or replace function public.ai_save_week(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  -- Cuántas rechazadas por la rúbrica se guardan por corrida (la IA manda de
  -- 3 a 5 propuestas y la reescritura otras tantas): las de más se saltan.
  c_rejected_max constant integer := 20;
  v_week      date;
  v_status    text;
  v_brief     uuid;
  v_proposal  jsonb;
  v_rejected  jsonb;
  v_purchase  jsonb;
  v_item      uuid;
  v_qty       numeric;
  v_n         integer := 0;
  v_r         integer := 0;
  v_skipped   integer := 0;
  v_p         integer := 0;
begin
  if not public.ai_actor_allowed() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador guarda el lote semanal.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Datos de la semana no válidos.');
  end if;
  v_week := public.try_date(p->>'week_start');
  v_status := coalesce(p->>'status', 'listo');
  if v_week is null or extract(isodow from v_week) <> 1 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'La semana empieza un lunes (AAAA-MM-DD).');
  end if;
  if v_status not in ('listo', 'fallido', 'sin_datos')
     or char_length(coalesce(p->>'summary_3_lines', '')) > 1200
     or jsonb_typeof(coalesce(p->'evidence', '[]'::jsonb)) <> 'array'
     or jsonb_typeof(coalesce(p->'proposals', '[]'::jsonb)) <> 'array'
     or jsonb_array_length(coalesce(p->'proposals', '[]'::jsonb)) > 5
     or jsonb_typeof(coalesce(p->'rejected', '[]'::jsonb)) <> 'array'
     or jsonb_typeof(coalesce(p->'purchases', '[]'::jsonb)) <> 'array'
     or jsonb_typeof(coalesce(p->'data_quality_note', 'null'::jsonb)) not in ('string', 'null')
     or char_length(coalesce(p->>'data_quality_note', '')) > 600 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El resumen, la evidencia, las propuestas (máximo 5), las rechazadas, las compras o la nota de calidad (hasta 600 caracteres) no tienen la forma esperada.');
  end if;

  insert into public.weekly_briefs (week_start, summary_3_lines, evidence, status, data_quality_note)
  values (v_week, nullif(p->>'summary_3_lines', ''), coalesce(p->'evidence', '[]'::jsonb), v_status,
          nullif(p->>'data_quality_note', ''))
  on conflict (tenant_id, week_start) do update
     set summary_3_lines = excluded.summary_3_lines,
         evidence = excluded.evidence,
         status = excluded.status,
         data_quality_note = excluded.data_quality_note
   where not (public.weekly_briefs.status = 'listo' and excluded.status in ('fallido', 'sin_datos'))
  returning id into v_brief;
  if v_brief is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La semana ya estaba lista: se conserva la anterior.');
  end if;

  -- Rehacer la semana no toca lo que el equipo ya decidió y no borra lo
  -- demás (B8.2, R6): lo que no se decidió y lo que la rúbrica rechazó en la
  -- corrida anterior quedan como reemplazados, para el historial.
  update public.marketing_proposals
     set superseded_at = now()
   where brief_id = v_brief and superseded_at is null
     and (status = 'propuesta' or ai_rejected_reason is not null);
  -- Lo de la semana sale del resumen o de la reescritura (las variantes
  -- entran por ai_add_proposal).
  for v_proposal in select * from jsonb_array_elements(coalesce(p->'proposals', '[]'::jsonb))
  loop
    if coalesce(v_proposal->>'origin', 'resumen') not in ('resumen', 'reescritura') then
      raise exception 'Las propuestas de la semana salen del resumen o de la reescritura.' using errcode = 'P0001';
    end if;
    perform public.ai_insert_proposal(v_brief, v_proposal, null,
      coalesce(v_proposal->>'origin', 'resumen'), null);
    v_n := v_n + 1;
  end loop;
  -- Las rechazadas por la rúbrica, con su motivo: una mal formada se salta
  -- (su subtransacción se deshace) y nunca frena la semana.
  for v_rejected in
    select value from jsonb_array_elements(coalesce(p->'rejected', '[]'::jsonb)) with ordinality
     where ordinality <= c_rejected_max
  loop
    begin
      if coalesce(v_rejected->>'origin', 'resumen') not in ('resumen', 'reescritura') then
        raise exception 'Una rechazada de la semana sale del resumen o de la reescritura.' using errcode = 'P0001';
      end if;
      perform public.ai_insert_proposal(v_brief, v_rejected, null,
        coalesce(v_rejected->>'origin', 'resumen'), coalesce(v_rejected->>'rejected_reason', ''));
      v_r := v_r + 1;
    exception when sqlstate 'P0001' then
      v_skipped := v_skipped + 1;
    end;
  end loop;
  v_skipped := v_skipped + greatest(jsonb_array_length(coalesce(p->'rejected', '[]'::jsonb)) - c_rejected_max, 0);

  for v_purchase in select * from jsonb_array_elements(coalesce(p->'purchases', '[]'::jsonb))
  loop
    v_item := public.try_uuid(v_purchase->>'inventory_item_id');
    v_qty := public.try_numeric(v_purchase->>'suggested_qty');
    continue when v_item is null or v_qty is null or v_qty < 0
      or not exists (select 1 from public.inventory_items where id = v_item);
    insert into public.purchase_recommendations (week_start, inventory_item_id, suggested_qty, coverage_days, reason)
    values (v_week, v_item, round(v_qty, 3), public.try_numeric(v_purchase->>'coverage_days'),
            left(v_purchase->>'reason', 600))
    on conflict (tenant_id, week_start, inventory_item_id) do update
       set suggested_qty = excluded.suggested_qty,
           coverage_days = excluded.coverage_days,
           reason = excluded.reason
     where public.purchase_recommendations.status = 'sugerida';
    v_p := v_p + 1;
  end loop;

  return jsonb_build_object('ok', true, 'brief_id', v_brief, 'proposals', v_n,
                            'rejected', v_r, 'rejected_skipped', v_skipped, 'purchases', v_p);
exception when sqlstate 'P0001' then
  return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', sqlerrm);
end $$;
revoke all on function public.ai_save_week(jsonb) from public, anon;
grant execute on function public.ai_save_week(jsonb) to authenticated, service_role;

-- ---------------------------------------------------------------------
-- 7) ai_proposal_context v2: la propuesta con su red y su texto
-- ---------------------------------------------------------------------
-- D85: el guion y la variante reciben la propuesta entera (lib/ai/scripts.ts
-- y variant.ts), así saben para qué red escriben.
create or replace function public.ai_proposal_context(p_proposal_id uuid)
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select case when mp.id is null then
           jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa propuesta no existe.')
         else jsonb_build_object(
           'ok', true,
           'week_start', wb.week_start,
           'brief_id', wb.id,
           'has_script', exists (select 1 from public.proposal_scripts ps where ps.proposal_id = mp.id),
           'proposal', jsonb_build_object(
             'id', mp.id, 'title', mp.title, 'format', mp.format, 'hook', mp.hook,
             'script_outline', mp.script_outline, 'best_time', mp.best_time, 'effort', mp.effort,
             'why', mp.why, 'evidence', mp.evidence, 'status', mp.status,
             'menu_item', (select m.name from public.menu_items m where m.id = mp.menu_item_id),
             'pillar', mp.pillar, 'cta', mp.cta, 'business_reason', mp.business_reason,
             'success_metric', mp.success_metric, 'platforms', to_jsonb(mp.platforms),
             'post_text', mp.post_text)
         ) end
    from (select p_proposal_id as id) q
    left join public.marketing_proposals mp on mp.id = q.id and mp.tenant_id = public.current_tenant_id()
    left join public.weekly_briefs wb on wb.id = mp.brief_id;
$$;
revoke all on function public.ai_proposal_context(uuid) from public, anon, authenticated;
grant execute on function public.ai_proposal_context(uuid) to service_role;

-- ---------------------------------------------------------------------
-- 8) ai_edit_proposal v2: el formato «historia» y el texto de la publicación
-- ---------------------------------------------------------------------
create or replace function public.ai_edit_proposal(p_id uuid, p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_keys    constant text[] := array['title', 'format', 'hook', 'script_outline',
                                     'best_time', 'effort', 'menu_item_id', 'why', 'post_text'];
  -- Los formatos que propone la IA (lib/ai/schemas.ts, FORMATS).
  c_formats constant text[] := array['video_corto', 'video_largo', 'carrusel', 'foto', 'historia', 'en_vivo'];
  c_blank   constant text := E' \t\r\n';
  v_row     public.marketing_proposals;
  v_before  jsonb;
  v_after   jsonb;
  v_key     text;
  v_version integer;
  v_menu    uuid;
  v_changed text[];
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador edita las propuestas.');
  end if;
  if p_id is null or p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Datos de la propuesta no válidos.');
  end if;
  -- Solo los campos que se editan, cada uno un texto o vacío (null), y la
  -- versión que se tenía a la vista (un número): se mira antes de leer.
  for v_key in select jsonb_object_keys(p)
  loop
    if v_key = 'version' then
      if jsonb_typeof(p->'version') <> 'number' or public.try_int(p->>'version') is null then
        return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'La versión no es válida.');
      end if;
    elsif not (v_key = any (c_keys)) or jsonb_typeof(p->v_key) not in ('string', 'null') then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', format('El campo «%s» no se edita así.', left(v_key, 40)));
    end if;
  end loop;

  select * into v_row from public.marketing_proposals
   where id = p_id and tenant_id = public.current_tenant_id()
   for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa propuesta no existe.');
  end if;
  if v_row.status not in ('propuesta', 'aprobada', 'enviada') or v_row.superseded_at is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Esa propuesta ya no se edita: está publicada, descartada o la reemplazó otra semana.');
  end if;
  select coalesce(max(version), 0) into v_version
    from public.proposal_versions where proposal_id = p_id and kind = 'proposal';
  -- Una propuesta sin versiones (anterior a B8.2) está en su versión 1.
  if p ? 'version' and public.try_int(p->>'version') <> greatest(v_version, 1) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Esa propuesta cambió en otra pantalla. Se actualizó la lista.');
  end if;

  v_before := public.ai_proposal_snapshot(v_row);
  v_after := v_before;
  foreach v_key in array c_keys
  loop
    if p ? v_key then
      v_after := jsonb_set(v_after, array[v_key],
        coalesce(to_jsonb(nullif(btrim(p->>v_key, c_blank), '')), 'null'::jsonb));
    end if;
  end loop;
  -- El plato, como lo escribe la base (un uuid en mayúsculas es el mismo plato).
  v_menu := public.try_uuid(v_after->>'menu_item_id');
  if v_after->>'menu_item_id' is not null and v_menu is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Ese plato no está en la carta.');
  end if;
  v_after := jsonb_set(v_after, '{menu_item_id}', coalesce(to_jsonb(v_menu), 'null'::jsonb));
  v_changed := array(select k from unnest(c_keys) k where v_after->k is distinct from v_before->k);
  if cardinality(v_changed) = 0 then
    return jsonb_build_object('ok', true, 'id', p_id, 'version', greatest(v_version, 1), 'changed', false);
  end if;

  if v_after->>'title' is null or char_length(v_after->>'title') > 200
     or char_length(coalesce(v_after->>'hook', '')) > 300
     or char_length(coalesce(v_after->>'script_outline', '')) > 2000
     or char_length(coalesce(v_after->>'best_time', '')) > 60
     or char_length(coalesce(v_after->>'why', '')) > 1200
     or char_length(coalesce(v_after->>'post_text', '')) > 2200
     or coalesce(v_after->>'effort', 'bajo') not in ('bajo', 'medio', 'alto')
     or ('format' = any (v_changed) and v_after->>'format' is not null
         and not (v_after->>'format' = any (c_formats))) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Revisa los campos: título de 1 a 200 caracteres, gancho hasta 300, guion hasta 2000, horario hasta 60, porqué hasta 1200, texto de la publicación hasta 2200, esfuerzo bajo, medio o alto y un formato de la lista.');
  end if;
  if 'menu_item_id' = any (v_changed) and v_menu is not null
     and not exists (select 1 from public.menu_items where id = v_menu and archived_at is null) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Ese plato no está en la carta.');
  end if;

  -- Una propuesta anterior a B8.2 recibe primero su versión 1: la foto de
  -- antes, que escribió la IA, con su fecha.
  if v_version = 0 then
    perform public.ai_add_version(p_id, 'proposal', v_before, 'ia', v_row.created_at);
  end if;
  update public.marketing_proposals
     set title = v_after->>'title',
         format = v_after->>'format',
         hook = v_after->>'hook',
         script_outline = v_after->>'script_outline',
         best_time = v_after->>'best_time',
         effort = v_after->>'effort',
         menu_item_id = v_menu,
         why = v_after->>'why',
         post_text = v_after->>'post_text',
         edited_at = now(),
         edited_by = auth.uid()
   where id = p_id;
  v_version := public.ai_add_version(p_id, 'proposal', v_after, 'equipo');
  perform public.log_audit('marketing.proposal_edited', 'marketing_proposal', p_id::text,
    jsonb_build_object('name', v_after->>'title', 'version', v_version, 'fields', to_jsonb(v_changed)));
  return jsonb_build_object('ok', true, 'id', p_id, 'version', v_version, 'changed', true);
end $$;
revoke all on function public.ai_edit_proposal(uuid, jsonb) from public, anon;
grant execute on function public.ai_edit_proposal(uuid, jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 9) ai_media_context v2: anota la foto del plato con que se pidió
-- ---------------------------------------------------------------------
create or replace function public.ai_media_context(p_id uuid)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_media public.proposal_media;
  v_week  date;
  v_photo text;
  v_size  text;
begin
  update public.proposal_media set status = 'generando'
   where id = p_id and status = 'pedido' and tenant_id = public.current_tenant_id()
  returning * into v_media;
  if v_media.id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ese pedido ya no está esperando.');
  end if;
  select b.week_start, nullif(btrim(m.image_url), '') into v_week, v_photo
    from public.marketing_proposals mp
    join public.weekly_briefs b on b.id = mp.brief_id
    left join public.menu_items m on m.id = mp.menu_item_id
   where mp.id = v_media.proposal_id;
  -- D85: la foto de entrada, como estaba al pedir (el panel la muestra junto a la imagen).
  update public.proposal_media set source_photo_url = left(v_photo, 600) where id = v_media.id;
  v_size := coalesce((select value #>> '{}' from public.app_settings where key = 'ai_image_size'), '1K');
  return jsonb_build_object('ok', true, 'id', v_media.id, 'proposal_id', v_media.proposal_id,
    'tenant_id', v_media.tenant_id, 'kind', v_media.kind, 'scene_index', v_media.scene_index,
    'prompt', v_media.prompt, 'dish_photo_url', v_photo,
    'image_size', case when v_size in ('1K', '2K') then v_size else '1K' end,
    'week_start', v_week);
end $$;
revoke all on function public.ai_media_context(uuid) from public, anon, authenticated;
grant execute on function public.ai_media_context(uuid) to service_role;

-- ---------------------------------------------------------------------
-- 10) ai_media_to_remove v2: lo publicado y el video se conservan 365 días
-- ---------------------------------------------------------------------
-- Pregunta 52 (F-345): lo descartado, a los 7 días del descarte; lo
-- publicado (la propuesta en «publicada») y todo video, a los 365; lo
-- demás, a los 90. Gemela de mediaRetention (lib/content-media-pure.ts).
create or replace function public.ai_media_to_remove(p_limit int)
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'path', x.storage_path)), '[]'::jsonb) from (
    select pm.id, pm.storage_path
      from public.proposal_media pm
     where pm.storage_path is not null and pm.file_removed_at is null
       and (pm.discarded_at < now() - interval '7 days'
            or (pm.discarded_at is null and pm.created_at < now() - interval '365 days')
            or (pm.discarded_at is null and pm.kind <> 'video'
                and pm.created_at < now() - interval '90 days'
                and not exists (select 1 from public.marketing_proposals mp
                                 where mp.id = pm.proposal_id and mp.status = 'publicada')))
     order by pm.created_at
     limit greatest(least(coalesce(p_limit, 50), 200), 1)) x;
$$;
revoke all on function public.ai_media_to_remove(int) from public, anon, authenticated;
grant execute on function public.ai_media_to_remove(int) to service_role;
comment on function public.ai_media_to_remove(int) is
  'B8.6; v2 (D85, F-345, 20261030020000): los archivos de marketing-media que ya se borran: lo descartado a los 7 días del descarte, lo publicado y todo video a los 365, lo demás a los 90. Solo service_role (receipt-cleanup); jobs_dispatch la mira para despertar la limpieza.';
