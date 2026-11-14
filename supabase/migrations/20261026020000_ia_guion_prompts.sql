-- =====================================================================
-- El guion con sus prompts de imagen y de video (B8.4 del plan de cierre,
-- P3; docs/16 §8 y §10). Sin publicar, como B8.2.
--
-- Para mandar una propuesta a Gemini (imágenes en B8.6, video en B8.7) o
-- copiar su prompt, el guion trae ahora tres prompts de imagen (cada uno con
-- la escena que ilustra) y uno de video. Las reglas fijas (personas
-- inventadas y adultas, sin testimonios, el plato real sin cambiar, sin
-- marcas ajenas, sin texto en la imagen) no se guardan aquí: las pone el
-- código al usarlos (`lib/ai/media-rules.ts`), así ninguna edición las quita.
--
-- 1) proposal_scripts gana image_prompts (jsonb, hasta 3) y video_prompt
--    (hasta 1500 caracteres).
-- 2) ai_script_prompts_error (interna): la forma de los prompts contra las
--    escenas del guion; la usan guardar y editar.
-- 3) ai_script_snapshot v2: la foto de cada versión lleva los prompts.
-- 4) ai_save_script v4: guarda los prompts (una Edge Function vieja que no
--    los manda deja la lista vacía).
-- 5) ai_edit_script v2: el dueño también corrige los prompts.
--
-- Idempotente y no destructiva: if not exists, create or replace y los CHECK
-- se rehacen con su nombre.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) Las columnas
-- ---------------------------------------------------------------------
alter table public.proposal_scripts
  add column if not exists image_prompts jsonb not null default '[]'::jsonb,
  add column if not exists video_prompt text;
alter table public.proposal_scripts drop constraint if exists proposal_scripts_image_prompts_check;
alter table public.proposal_scripts add constraint proposal_scripts_image_prompts_check
  check (jsonb_typeof(image_prompts) = 'array' and jsonb_array_length(image_prompts) <= 3);
alter table public.proposal_scripts drop constraint if exists proposal_scripts_video_prompt_check;
alter table public.proposal_scripts add constraint proposal_scripts_video_prompt_check
  check (video_prompt is null or char_length(video_prompt) between 1 and 1500);
comment on column public.proposal_scripts.image_prompts is
  'B8.4: hasta 3 prompts de imagen, cada uno {scene_index, prompt}; las reglas fijas las agrega el código al usarlos.';
comment on column public.proposal_scripts.video_prompt is
  'B8.4: el prompt del video; las reglas fijas las agrega el código al usarlo.';

-- ---------------------------------------------------------------------
-- 2) La forma de los prompts (interna)
-- ---------------------------------------------------------------------
-- Hasta 3 de imagen, cada uno un objeto {scene_index, prompt} con una escena
-- que exista en el guion y un texto de 1 a 1000 caracteres; el de video, un
-- texto de 1 a 1500 o nada. Devuelve el motivo, o null si está bien. Mira el
-- tipo antes de leer cada valor.
create or replace function public.ai_script_prompts_error(p_scenes jsonb, p_images jsonb, p_video jsonb)
returns text
language plpgsql immutable
set search_path = public
as $$
declare
  c_images_max constant integer := 3;
  c_image_max  constant integer := 1000;
  c_video_max  constant integer := 1500;
  v_scenes     integer := case when jsonb_typeof(p_scenes) = 'array'
                               then jsonb_array_length(p_scenes) else 0 end;
  v_image      jsonb;
begin
  if p_images is not null and jsonb_typeof(p_images) <> 'null' then
    if jsonb_typeof(p_images) <> 'array' or jsonb_array_length(p_images) > c_images_max then
      return 'Los prompts de imagen son una lista de hasta 3.';
    end if;
    for v_image in select * from jsonb_array_elements(p_images)
    loop
      if jsonb_typeof(v_image) <> 'object'
         or exists (select 1 from jsonb_object_keys(v_image) k where k not in ('scene_index', 'prompt'))
         or jsonb_typeof(v_image->'scene_index') is distinct from 'number'
         or public.try_int(v_image->>'scene_index') is null
         or jsonb_typeof(v_image->'prompt') is distinct from 'string'
         or char_length(btrim(v_image->>'prompt')) not between 1 and c_image_max then
        return 'Cada prompt de imagen lleva su escena y un texto de 1 a 1000 caracteres.';
      end if;
      if public.try_int(v_image->>'scene_index') not between 0 and v_scenes - 1 then
        return 'Cada prompt de imagen va con una escena del guion.';
      end if;
    end loop;
  end if;
  if p_video is not null and jsonb_typeof(p_video) <> 'null'
     and (jsonb_typeof(p_video) <> 'string'
          or char_length(btrim(p_video #>> '{}')) not between 1 and c_video_max) then
    return 'El prompt del video es un texto de 1 a 1500 caracteres.';
  end if;
  return null;
end $$;
revoke all on function public.ai_script_prompts_error(jsonb, jsonb, jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 3) ai_script_snapshot v2: la foto lleva los prompts
-- ---------------------------------------------------------------------
create or replace function public.ai_script_snapshot(s public.proposal_scripts)
returns jsonb
language sql immutable
set search_path = public
as $$
  select jsonb_build_object(
    'scenes', s.scenes, 'caption', s.caption,
    'hashtags', s.hashtags, 'duration_s', s.duration_s,
    'image_prompts', s.image_prompts, 'video_prompt', s.video_prompt);
$$;
revoke all on function public.ai_script_snapshot(public.proposal_scripts) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 4) ai_save_script v4: con los prompts
-- ---------------------------------------------------------------------
create or replace function public.ai_save_script(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_proposal uuid;
  v_duration integer;
  v_prompts  text;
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
  v_prompts := public.ai_script_prompts_error(p->'scenes', p->'image_prompts', p->'video_prompt');
  if v_prompts is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', v_prompts);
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
  insert into public.proposal_scripts (proposal_id, scenes, caption, hashtags, duration_s, image_prompts, video_prompt)
  values (v_proposal, p->'scenes', nullif(p->>'caption', ''), coalesce(p->'hashtags', '[]'::jsonb), v_duration,
          case when jsonb_typeof(p->'image_prompts') = 'array' then p->'image_prompts' else '[]'::jsonb end,
          nullif(btrim(coalesce(p->>'video_prompt', '')), ''))
  on conflict (proposal_id) do update
     set scenes = excluded.scenes, caption = excluded.caption,
         hashtags = excluded.hashtags, duration_s = excluded.duration_s,
         image_prompts = excluded.image_prompts, video_prompt = excluded.video_prompt,
         edited_at = null, edited_by = null
  returning * into v_new;
  v_version := public.ai_add_version(v_proposal, 'script', public.ai_script_snapshot(v_new), 'ia');
  return jsonb_build_object('ok', true, 'proposal_id', v_proposal, 'version', v_version);
end $$;
revoke all on function public.ai_save_script(jsonb) from public, anon;
grant execute on function public.ai_save_script(jsonb) to authenticated, service_role;

-- ---------------------------------------------------------------------
-- 5) ai_edit_script v2: también los prompts
-- ---------------------------------------------------------------------
create or replace function public.ai_edit_script(p_proposal_id uuid, p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_keys       constant text[] := array['scenes', 'caption', 'hashtags', 'duration_s',
                                        'image_prompts', 'video_prompt'];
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
  v_prompts    text;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador edita los guiones.');
  end if;
  if p_proposal_id is null or p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Datos del guion no válidos.');
  end if;
  -- La forma, antes de leer: escenas (objetos con sus cinco campos), el
  -- texto, los hashtags (textos), la duración (un entero de 1 a 600) y los
  -- prompts (una lista y un texto; su contenido lo mira
  -- ai_script_prompts_error contra las escenas que queden).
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
     or (p ? 'image_prompts' and jsonb_typeof(p->'image_prompts') <> 'array')
     or (p ? 'video_prompt' and jsonb_typeof(p->'video_prompt') not in ('string', 'null'))
     or (p ? 'scenes' and case when jsonb_typeof(p->'scenes') = 'array'
                               then jsonb_array_length(p->'scenes') not between 1 and c_scenes_max
                               else true end) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El guion necesita de 1 a 30 escenas, un texto, hashtags, una duración de 1 a 600 segundos y sus prompts.');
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
  if p ? 'image_prompts' then v_after := jsonb_set(v_after, '{image_prompts}', p->'image_prompts'); end if;
  if p ? 'caption' then
    v_after := jsonb_set(v_after, '{caption}',
      coalesce(to_jsonb(nullif(btrim(p->>'caption', E' \t\r\n'), '')), 'null'::jsonb));
  end if;
  if p ? 'video_prompt' then
    v_after := jsonb_set(v_after, '{video_prompt}',
      coalesce(to_jsonb(nullif(btrim(p->>'video_prompt', E' \t\r\n'), '')), 'null'::jsonb));
  end if;
  if p ? 'duration_s' then
    v_after := jsonb_set(v_after, '{duration_s}', coalesce(to_jsonb(public.try_int(p->>'duration_s')), 'null'::jsonb));
  end if;
  v_changed := array(select k from unnest(c_keys) k where v_after->k is distinct from v_before->k);
  if cardinality(v_changed) = 0 then
    return jsonb_build_object('ok', true, 'proposal_id', p_proposal_id,
                              'version', greatest(v_version, 1), 'changed', false);
  end if;
  -- Los prompts, contra las escenas que quedan (si se quitaron escenas, un
  -- prompt de imagen ya no puede apuntar a ellas).
  v_prompts := public.ai_script_prompts_error(v_after->'scenes', v_after->'image_prompts', v_after->'video_prompt');
  if v_prompts is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', v_prompts);
  end if;

  if v_version = 0 then
    perform public.ai_add_version(p_proposal_id, 'script', v_before, 'ia', v_script.created_at);
  end if;
  update public.proposal_scripts
     set scenes = v_after->'scenes',
         caption = v_after->>'caption',
         hashtags = v_after->'hashtags',
         duration_s = public.try_int(v_after->>'duration_s'),
         image_prompts = v_after->'image_prompts',
         video_prompt = v_after->>'video_prompt',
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
