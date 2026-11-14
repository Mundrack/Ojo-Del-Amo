-- =====================================================================
-- El historial de las propuestas de la IA (B8.2 del plan de cierre, P1;
-- docs/16 §4 y §10). Sin publicar, como B7.
--
-- Hasta aquí rehacer la semana borraba las propuestas sin decidir, lo que la
-- rúbrica rechazaba no quedaba en ningún lado y el guion tenía una sola
-- versión. Desde aquí nada de eso se pierde (R6: nada se borra sin registro):
--
-- 1) proposal_versions: la foto completa de cada versión de una propuesta
--    (kind 'proposal') o de su guion (kind 'script'), con los campos que el
--    equipo puede editar. La versión 1 la escribe la IA (ai_insert_proposal
--    v2, ai_save_script v3) y cada edición del equipo agrega la siguiente;
--    una propuesta anterior a esta migración recibe su versión 1 (la foto de
--    antes, de la IA) en su primera edición. Solo la lee el administrador;
--    nadie la escribe por la API.
-- 2) marketing_proposals gana run_id (la corrida de ai_runs que la
--    escribió), origin (resumen, reescritura o variante: el paso de la IA),
--    ai_rejected_reason (por qué la rúbrica la rechazó), superseded_at
--    (cuándo la reemplazó rehacer la semana), edited_at/by, chosen_at/by
--    (cuándo se eligió), published_at y ai_label_confirmed (la etiqueta «Hecho
--    con IA» de los medios de B8.6). Estado nuevo: «enviada» (salió a
--    producir). proposal_scripts gana edited_at/by.
-- 3) ai_save_week v5: rehacer la semana marca superseded_at en vez de borrar
--    y guarda las rechazadas por la rúbrica (rejected) como «descartada» con
--    su motivo; una rechazada mal formada se salta y no frena la semana.
-- 4) ai_insert_proposal v2 (interna, firma nueva): la propuesta con su
--    origen, su corrida (si es de ese negocio, esa semana y ese paso), su
--    motivo de rechazo y su versión 1.
-- 5) ai_add_proposal v2: la variante, con origen «variante».
-- 6) ai_edit_proposal y ai_edit_script (nuevas, solo el administrador):
--    corrigen el texto; cada cambio deja su versión y su fila en la bitácora,
--    y una edición vieja (otra pantalla) no pisa una nueva.
-- 7) ai_decide_proposal v2: propuesta → aprobada → (enviada →) publicada;
--    descartada desde cualquiera salvo publicada; lo reemplazado y lo
--    rechazado por la rúbrica son historial y no se deciden; guarda quién la
--    eligió y cuándo se publicó. La etiqueta de los medios la exige B8.6,
--    cuando existan.
-- 8) ai_save_script v3: cada guion que escribe la IA es una versión.
--
-- Idempotente y no destructiva: if not exists, create or replace, los CHECK
-- se rehacen con su nombre y ai_insert_proposal cambia de firma (la vieja se
-- borra: era interna y solo la llamaban estas funciones).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) y 2) Las columnas nuevas y la tabla de versiones
-- ---------------------------------------------------------------------
alter table public.marketing_proposals
  add column if not exists run_id uuid references public.ai_runs(id) on delete set null,
  add column if not exists origin text not null default 'resumen',
  add column if not exists ai_rejected_reason text,
  add column if not exists superseded_at timestamptz,
  add column if not exists edited_at timestamptz,
  add column if not exists edited_by uuid references auth.users(id) on delete set null,
  add column if not exists chosen_at timestamptz,
  add column if not exists chosen_by uuid references auth.users(id) on delete set null,
  add column if not exists published_at timestamptz,
  add column if not exists ai_label_confirmed boolean not null default false;

-- Las variantes de antes ya tenían su marca; el resto queda como «resumen»
-- (no se guardó si pasaron por la reescritura).
update public.marketing_proposals
   set origin = 'variante'
 where variant_of is not null and origin = 'resumen';

alter table public.marketing_proposals drop constraint if exists marketing_proposals_status_check;
alter table public.marketing_proposals add constraint marketing_proposals_status_check
  check (status in ('propuesta', 'aprobada', 'enviada', 'descartada', 'publicada'));
alter table public.marketing_proposals drop constraint if exists marketing_proposals_origin_check;
alter table public.marketing_proposals add constraint marketing_proposals_origin_check
  check (origin in ('resumen', 'reescritura', 'variante'));
-- Lo que rechazó la rúbrica nace descartado y con su motivo.
alter table public.marketing_proposals drop constraint if exists marketing_proposals_ai_rejected_check;
alter table public.marketing_proposals add constraint marketing_proposals_ai_rejected_check
  check (ai_rejected_reason is null
         or (status = 'descartada' and char_length(ai_rejected_reason) between 1 and 500));
-- Rehacer la semana solo reemplaza lo que no se decidió (y lo rechazado).
alter table public.marketing_proposals drop constraint if exists marketing_proposals_superseded_check;
alter table public.marketing_proposals add constraint marketing_proposals_superseded_check
  check (superseded_at is null or status in ('propuesta', 'descartada'));

comment on column public.marketing_proposals.run_id is
  'B8.2: la corrida de ai_runs (el paso de su origen) que escribió la propuesta; null si no se supo.';
comment on column public.marketing_proposals.origin is
  'B8.2: el paso de la IA que la escribió: resumen (el lote), reescritura o variante (pedida a mano).';
comment on column public.marketing_proposals.ai_rejected_reason is
  'B8.2: por qué la rúbrica la rechazó (B1 a B7, el crítico o el cupo de 5); nace «descartada».';
comment on column public.marketing_proposals.superseded_at is
  'B8.2: cuándo la reemplazó rehacer la semana (antes se borraba); queda como historial.';
comment on column public.marketing_proposals.chosen_at is
  'B8.2: cuándo el equipo la eligió (pasó a «aprobada»).';
comment on column public.marketing_proposals.ai_label_confirmed is
  'B8.2: la etiqueta «Hecho con IA» confirmada; B8.6 la exige para publicar con medios generados.';

alter table public.proposal_scripts
  add column if not exists edited_at timestamptz,
  add column if not exists edited_by uuid references auth.users(id) on delete set null;

create table if not exists public.proposal_versions (
  id          uuid primary key default gen_random_uuid(),
  tenant_id   uuid not null default public.current_tenant_id() references public.tenants(id) on delete cascade,
  proposal_id uuid not null references public.marketing_proposals(id) on delete cascade,
  kind        text not null check (kind in ('proposal', 'script')),
  version     integer not null check (version between 1 and 1000),
  content     jsonb not null check (jsonb_typeof(content) = 'object'),
  author      text not null check (author in ('ia', 'equipo')),
  created_by  uuid references auth.users(id) on delete set null,
  created_at  timestamptz not null default now(),
  constraint proposal_versions_unique unique (proposal_id, kind, version)
);
comment on table public.proposal_versions is
  'B8.2: la foto de cada versión de una propuesta o de su guion (los campos que el equipo edita). La 1 es de la IA; cada edición agrega la siguiente. Solo la lee el administrador; la escriben las funciones de la IA.';

alter table public.proposal_versions enable row level security;
drop policy if exists proposal_versions_admin_select on public.proposal_versions;
create policy proposal_versions_admin_select on public.proposal_versions
  for select to authenticated
  using ((select public.is_admin()) and tenant_id = public.current_tenant_id());
revoke all on public.proposal_versions from public, anon, authenticated;
grant select on public.proposal_versions to authenticated;

-- ---------------------------------------------------------------------
-- Las fotos y la versión siguiente (internas)
-- ---------------------------------------------------------------------
-- Lo que el equipo puede editar de una propuesta; la evidencia y el puntaje
-- son de la IA y no cambian entre versiones.
create or replace function public.ai_proposal_snapshot(p public.marketing_proposals)
returns jsonb
language sql immutable
set search_path = public
as $$
  select jsonb_build_object(
    'title', p.title, 'format', p.format, 'hook', p.hook,
    'script_outline', p.script_outline, 'best_time', p.best_time,
    'effort', p.effort, 'menu_item_id', p.menu_item_id, 'why', p.why);
$$;
revoke all on function public.ai_proposal_snapshot(public.marketing_proposals) from public, anon, authenticated;

create or replace function public.ai_script_snapshot(s public.proposal_scripts)
returns jsonb
language sql immutable
set search_path = public
as $$
  select jsonb_build_object(
    'scenes', s.scenes, 'caption', s.caption,
    'hashtags', s.hashtags, 'duration_s', s.duration_s);
$$;
revoke all on function public.ai_script_snapshot(public.proposal_scripts) from public, anon, authenticated;

-- Agrega la versión siguiente de una propuesta o de su guion y devuelve su
-- número. Quien la llama tiene la propuesta bloqueada (for update): así dos
-- versiones no toman el mismo número (y el unique lo cuida igual).
create or replace function public.ai_add_version(
  p_proposal uuid,
  p_kind text,
  p_content jsonb,
  p_author text,
  p_at timestamptz default now()
)
returns integer
language plpgsql
set search_path = public
as $$
declare
  v_next integer;
begin
  select coalesce(max(version), 0) + 1 into v_next
    from public.proposal_versions
   where proposal_id = p_proposal and kind = p_kind;
  insert into public.proposal_versions (tenant_id, proposal_id, kind, version, content, author, created_by, created_at)
  select mp.tenant_id, mp.id, p_kind, v_next, p_content, p_author,
         case when p_author = 'equipo' then auth.uid() end, coalesce(p_at, now())
    from public.marketing_proposals mp
   where mp.id = p_proposal;
  if not found then
    raise exception 'La propuesta % no existe.', p_proposal using errcode = 'P0001';
  end if;
  return v_next;
end $$;
revoke all on function public.ai_add_version(uuid, text, jsonb, text, timestamptz) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 4) ai_insert_proposal v2 (interna, firma nueva)
-- ---------------------------------------------------------------------
drop function if exists public.ai_insert_proposal(uuid, jsonb, uuid);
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
  begin
    insert into public.marketing_proposals (
      tenant_id, brief_id, title, format, hook, script_outline, best_time, effort, menu_item_id,
      why, evidence, rubric_score, variant_of, origin, run_id, status, ai_rejected_reason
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
      v_reason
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
-- 3) ai_save_week v5: rehacer no borra; las rechazadas se guardan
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
     or jsonb_typeof(coalesce(p->'purchases', '[]'::jsonb)) <> 'array' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El resumen, la evidencia, las propuestas (máximo 5), las rechazadas o las compras no tienen la forma esperada.');
  end if;

  insert into public.weekly_briefs (week_start, summary_3_lines, evidence, status)
  values (v_week, nullif(p->>'summary_3_lines', ''), coalesce(p->'evidence', '[]'::jsonb), v_status)
  on conflict (tenant_id, week_start) do update
     set summary_3_lines = excluded.summary_3_lines,
         evidence = excluded.evidence,
         status = excluded.status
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
-- 5) ai_add_proposal v2: la variante, con su origen
-- ---------------------------------------------------------------------
create or replace function public.ai_add_proposal(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_brief uuid := public.try_uuid(p->>'brief_id');
  v_of    uuid := public.try_uuid(p->>'variant_of');
  v_id    uuid;
begin
  if not public.ai_actor_allowed() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador guarda propuestas.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' or v_brief is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Datos de la propuesta no válidos.');
  end if;
  if not exists (select 1 from public.weekly_briefs
                  where id = v_brief and tenant_id = public.current_tenant_id()) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa semana no existe.');
  end if;
  if v_of is not null and not exists (select 1 from public.marketing_proposals
                                       where id = v_of and brief_id = v_brief) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'La propuesta original no es de esa semana.');
  end if;
  if (select count(*) from public.marketing_proposals where brief_id = v_brief and variant_of is not null)
     >= (public.ai_quotas()->>'variants_per_week')::int then
    return jsonb_build_object('ok', false, 'error', 'quota',
      'message', 'Ya se pidieron las variantes de esta semana.');
  end if;
  v_id := public.ai_insert_proposal(v_brief, p->'proposal', v_of, 'variante', null);
  return jsonb_build_object('ok', true, 'id', v_id);
exception when sqlstate 'P0001' then
  return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', sqlerrm);
end $$;
revoke all on function public.ai_add_proposal(jsonb) from public, anon;
grant execute on function public.ai_add_proposal(jsonb) to authenticated, service_role;

-- ---------------------------------------------------------------------
-- 6) ai_edit_proposal: el administrador corrige el texto
-- ---------------------------------------------------------------------
create or replace function public.ai_edit_proposal(p_id uuid, p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_keys    constant text[] := array['title', 'format', 'hook', 'script_outline',
                                     'best_time', 'effort', 'menu_item_id', 'why'];
  -- Los formatos que propone la IA (lib/ai/schemas.ts, FORMATS).
  c_formats constant text[] := array['video_corto', 'video_largo', 'carrusel', 'foto', 'en_vivo'];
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
     or coalesce(v_after->>'effort', 'bajo') not in ('bajo', 'medio', 'alto')
     or ('format' = any (v_changed) and v_after->>'format' is not null
         and not (v_after->>'format' = any (c_formats))) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Revisa los campos: título de 1 a 200 caracteres, gancho hasta 300, guion hasta 2000, horario hasta 60, porqué hasta 1200, esfuerzo bajo, medio o alto y un formato de la lista.');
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
-- 6) ai_edit_script: el administrador corrige el guion
-- ---------------------------------------------------------------------
create or replace function public.ai_edit_script(p_proposal_id uuid, p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_keys       constant text[] := array['scenes', 'caption', 'hashtags', 'duration_s'];
  c_scene_keys constant text[] := array['from_s', 'to_s', 'shot', 'on_screen', 'voice'];
  c_scenes_max constant integer := 30;
  c_scene_text constant integer := 1000;
  c_tags_max   constant integer := 30;
  c_tag_max    constant integer := 100;
  v_status     text;
  v_superseded timestamptz;
  v_script     public.proposal_scripts;
  v_before     jsonb;
  v_after      jsonb;
  v_scene      jsonb;
  v_key        text;
  v_version    integer;
  v_changed    text[];
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador edita los guiones.');
  end if;
  if p_proposal_id is null or p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Datos del guion no válidos.');
  end if;
  -- La forma, antes de leer: escenas (objetos con sus cinco campos), el
  -- texto, los hashtags (textos) y la duración (un entero de 1 a 600).
  for v_key in select jsonb_object_keys(p)
  loop
    if not (v_key = any (c_keys || 'version'::text)) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', format('El campo «%s» no se edita así.', left(v_key, 40)));
    end if;
  end loop;
  if (p ? 'version' and (jsonb_typeof(p->'version') <> 'number' or public.try_int(p->>'version') is null))
     or (p ? 'caption' and jsonb_typeof(p->'caption') not in ('string', 'null'))
     or (p ? 'duration_s' and jsonb_typeof(p->'duration_s') not in ('number', 'null'))
     or (p ? 'duration_s' and jsonb_typeof(p->'duration_s') = 'number'
         and coalesce(public.try_int(p->>'duration_s'), 0) not between 1 and 600)
     or (p ? 'hashtags' and jsonb_typeof(p->'hashtags') <> 'array')
     or (p ? 'scenes' and case when jsonb_typeof(p->'scenes') = 'array'
                               then jsonb_array_length(p->'scenes') not between 1 and c_scenes_max
                               else true end) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El guion necesita de 1 a 30 escenas, un texto, hashtags y una duración de 1 a 600 segundos.');
  end if;
  if p ? 'hashtags' and (jsonb_array_length(p->'hashtags') > c_tags_max
     or exists (select 1 from jsonb_array_elements(p->'hashtags') h
                 where jsonb_typeof(h) <> 'string' or char_length(h #>> '{}') not between 1 and c_tag_max)) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Hasta 30 hashtags, cada uno de 1 a 100 caracteres.');
  end if;
  if p ? 'scenes' then
    for v_scene in select * from jsonb_array_elements(p->'scenes')
    loop
      -- Primero la forma (un objeto con sus cinco campos, números y textos)
      -- y recién después los números: nada se castea sin mirarlo.
      if jsonb_typeof(v_scene) <> 'object'
         or exists (select 1 from jsonb_object_keys(v_scene) k where not (k = any (c_scene_keys)))
         or jsonb_typeof(v_scene->'from_s') is distinct from 'number'
         or jsonb_typeof(v_scene->'to_s') is distinct from 'number'
         or exists (select 1 from unnest(array['shot', 'on_screen', 'voice']) f
                     where jsonb_typeof(v_scene->f) is distinct from 'string'
                        or char_length(v_scene->>f) > c_scene_text) then
        return jsonb_build_object('ok', false, 'error', 'invalid_input',
          'message', 'Cada escena lleva desde y hasta (0 a 600 s, en orden), toma, texto en pantalla y voz (hasta 1000 caracteres cada uno).');
      end if;
      if (v_scene->>'from_s')::numeric not between 0 and 600
         or (v_scene->>'to_s')::numeric not between 0 and 600
         or (v_scene->>'from_s')::numeric > (v_scene->>'to_s')::numeric then
        return jsonb_build_object('ok', false, 'error', 'invalid_input',
          'message', 'Cada escena lleva desde y hasta (0 a 600 s, en orden), toma, texto en pantalla y voz (hasta 1000 caracteres cada uno).');
      end if;
    end loop;
  end if;
  if char_length(coalesce(p->>'caption', '')) > 2200 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El texto de la publicación va hasta 2200 caracteres.');
  end if;

  -- La propuesta bloquea: así el guion de la IA y el del equipo no se cruzan.
  select status, superseded_at into v_status, v_superseded
    from public.marketing_proposals
   where id = p_proposal_id and tenant_id = public.current_tenant_id()
   for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa propuesta no existe.');
  end if;
  if v_status not in ('aprobada', 'enviada') or v_superseded is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Solo se edita el guion de una propuesta elegida que no se ha publicado.');
  end if;
  select * into v_script from public.proposal_scripts where proposal_id = p_proposal_id;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa propuesta todavía no tiene guion.');
  end if;
  select coalesce(max(version), 0) into v_version
    from public.proposal_versions where proposal_id = p_proposal_id and kind = 'script';
  if p ? 'version' and public.try_int(p->>'version') <> greatest(v_version, 1) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ese guion cambió en otra pantalla. Se actualizó la lista.');
  end if;

  v_before := public.ai_script_snapshot(v_script);
  v_after := v_before;
  if p ? 'scenes' then v_after := jsonb_set(v_after, '{scenes}', p->'scenes'); end if;
  if p ? 'hashtags' then v_after := jsonb_set(v_after, '{hashtags}', p->'hashtags'); end if;
  if p ? 'caption' then
    v_after := jsonb_set(v_after, '{caption}',
      coalesce(to_jsonb(nullif(btrim(p->>'caption', E' \t\r\n'), '')), 'null'::jsonb));
  end if;
  if p ? 'duration_s' then
    v_after := jsonb_set(v_after, '{duration_s}', coalesce(to_jsonb(public.try_int(p->>'duration_s')), 'null'::jsonb));
  end if;
  v_changed := array(select k from unnest(c_keys) k where v_after->k is distinct from v_before->k);
  if cardinality(v_changed) = 0 then
    return jsonb_build_object('ok', true, 'proposal_id', p_proposal_id,
                              'version', greatest(v_version, 1), 'changed', false);
  end if;

  if v_version = 0 then
    perform public.ai_add_version(p_proposal_id, 'script', v_before, 'ia', v_script.created_at);
  end if;
  update public.proposal_scripts
     set scenes = v_after->'scenes',
         caption = v_after->>'caption',
         hashtags = v_after->'hashtags',
         duration_s = public.try_int(v_after->>'duration_s'),
         edited_at = now(),
         edited_by = auth.uid()
   where proposal_id = p_proposal_id;
  v_version := public.ai_add_version(p_proposal_id, 'script', v_after, 'equipo');
  perform public.log_audit('marketing.script_edited', 'marketing_proposal', p_proposal_id::text,
    jsonb_build_object('name', (select title from public.marketing_proposals where id = p_proposal_id),
                       'version', v_version, 'fields', to_jsonb(v_changed)));
  return jsonb_build_object('ok', true, 'proposal_id', p_proposal_id, 'version', v_version, 'changed', true);
end $$;
revoke all on function public.ai_edit_script(uuid, jsonb) from public, anon;
grant execute on function public.ai_edit_script(uuid, jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 7) ai_decide_proposal v2: los estados con «enviada»
-- ---------------------------------------------------------------------
create or replace function public.ai_decide_proposal(p_id uuid, p_decision text, p_reason text)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_status     text;
  v_superseded timestamptz;
  v_rejected   text;
  v_reason     text := nullif(trim(coalesce(p_reason, '')), '');
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador decide sobre las propuestas.');
  end if;
  if p_id is null or p_decision is null
     or p_decision not in ('aprobada', 'enviada', 'descartada', 'publicada') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Decisión no válida.');
  end if;
  if p_decision = 'descartada' and (v_reason is null or char_length(v_reason) < 3 or char_length(v_reason) > 500) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Escribe el motivo del descarte (de 3 a 500 caracteres): sirve para mejorar las propuestas.');
  end if;
  select status, superseded_at, ai_rejected_reason into v_status, v_superseded, v_rejected
    from public.marketing_proposals
   where id = p_id and tenant_id = public.current_tenant_id()
   for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa propuesta no existe.');
  end if;
  -- Lo reemplazado al rehacer la semana y lo que rechazó la rúbrica son historial.
  if v_superseded is not null or v_rejected is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Esa propuesta es del historial: ya no se decide.');
  end if;
  -- propuesta → aprobada | descartada; aprobada → enviada | publicada |
  -- descartada; enviada → publicada | descartada. «Enviada» (salió a
  -- producir) es un paso opcional: quien graba por su cuenta publica directo.
  if not ((v_status = 'propuesta' and p_decision in ('aprobada', 'descartada'))
          or (v_status = 'aprobada' and p_decision in ('enviada', 'publicada', 'descartada'))
          or (v_status = 'enviada' and p_decision in ('publicada', 'descartada'))) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Esa propuesta ya cambió en otra pantalla. Se actualizó la lista.');
  end if;
  update public.marketing_proposals
     set status = p_decision,
         decided_by = auth.uid(),
         decline_reason = case when p_decision = 'descartada' then v_reason else decline_reason end,
         chosen_at = case when p_decision = 'aprobada' then now() else chosen_at end,
         chosen_by = case when p_decision = 'aprobada' then auth.uid() else chosen_by end,
         published_at = case when p_decision = 'publicada' then now() else published_at end
   where id = p_id;
  return jsonb_build_object('ok', true, 'id', p_id, 'status', p_decision);
end $$;
revoke all on function public.ai_decide_proposal(uuid, text, text) from public, anon;
grant execute on function public.ai_decide_proposal(uuid, text, text) to authenticated;

-- ---------------------------------------------------------------------
-- 8) ai_save_script v3: cada guion de la IA es una versión
-- ---------------------------------------------------------------------
create or replace function public.ai_save_script(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_proposal uuid;
  v_duration integer;
  v_old      public.proposal_scripts;
  v_new      public.proposal_scripts;
  v_version  integer;
begin
  if not public.ai_actor_allowed() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador guarda guiones.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Datos del guion no válidos.');
  end if;
  v_proposal := public.try_uuid(p->>'proposal_id');
  v_duration := public.try_int(p->>'duration_s');
  if v_proposal is null
     or jsonb_typeof(coalesce(p->'scenes', 'null'::jsonb)) <> 'array'
     or jsonb_array_length(p->'scenes') = 0
     or jsonb_typeof(coalesce(p->'hashtags', '[]'::jsonb)) <> 'array'
     or char_length(coalesce(p->>'caption', '')) > 2200
     or (v_duration is not null and v_duration not between 1 and 600) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El guion necesita escenas, un texto de máximo 2200 caracteres y una duración de 1 a 600 segundos.');
  end if;
  -- La propuesta bloquea (como en ai_edit_script): las versiones no se cruzan.
  perform 1 from public.marketing_proposals
   where id = v_proposal and status = 'aprobada'
     and tenant_id = public.current_tenant_id()
   for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found',
      'message', 'Solo se escriben guiones de propuestas aprobadas.');
  end if;
  select * into v_old from public.proposal_scripts where proposal_id = v_proposal;
  -- Un guion anterior a B8.2 que se vuelve a escribir conserva el suyo como versión 1.
  if v_old.proposal_id is not null
     and not exists (select 1 from public.proposal_versions
                      where proposal_id = v_proposal and kind = 'script') then
    perform public.ai_add_version(v_proposal, 'script', public.ai_script_snapshot(v_old), 'ia', v_old.created_at);
  end if;
  insert into public.proposal_scripts (proposal_id, scenes, caption, hashtags, duration_s)
  values (v_proposal, p->'scenes', nullif(p->>'caption', ''), coalesce(p->'hashtags', '[]'::jsonb), v_duration)
  on conflict (proposal_id) do update
     set scenes = excluded.scenes, caption = excluded.caption,
         hashtags = excluded.hashtags, duration_s = excluded.duration_s,
         edited_at = null, edited_by = null
  returning * into v_new;
  v_version := public.ai_add_version(v_proposal, 'script', public.ai_script_snapshot(v_new), 'ia');
  return jsonb_build_object('ok', true, 'proposal_id', v_proposal, 'version', v_version);
end $$;
revoke all on function public.ai_save_script(jsonb) from public, anon;
grant execute on function public.ai_save_script(jsonb) to authenticated, service_role;
