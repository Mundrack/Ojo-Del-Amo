-- =====================================================================
-- El video hecho se sube a 0 USD y la etiqueta «Hecho con IA» dice lo que
-- hay (D88; plan maestro §9.4, punto 4).
--
-- El dueño pidió el video de Gemini (28-oct). Verificado el 30-oct en
-- ai.google.dev: Veo está apagado y su reemplazo no documenta la duración
-- del clip ni un modo en segundo plano, así que el video por la API sigue
-- apagado (docs/16 §8 y §11). Lo que sí se puede hoy, sin costo: subir el
-- video hecho (con el prompt copiado en otra herramienta o grabado por el
-- equipo) a la propuesta elegida.
--
-- 1) proposal_media.made_with_ai: el dueño declara al subir si el video se
--    hizo con IA (las imágenes generadas lo son siempre); y un CHECK: lo
--    subido es solo video, sin costo ni corrida.
-- 2) ai_request_media v2 suma p_mode ('generado' por omisión, o 'subido'):
--    la imagen queda igual; el video solo se sube (una propuesta elegida sin
--    publicar, con guion, uno activo por propuesta) y la base reserva su
--    ruta negocio/propuesta/pedido.mp4.
-- 3) ai_media_upload_allowed y la policy marketing_media_admin_insert: el
--    dueño sube al bucket privado solo a la ruta que reservó la base.
-- 4) ai_media_mark_uploaded: cierra el pedido mirando el archivo en
--    storage.objects (que exista, su peso real y el tipo con que Storage lo
--    guardó: MP4 de hasta 50 MB), no la respuesta del navegador; si no llegó
--    o no sirve, el pedido queda fallido (y el archivo, descartado: lo borra
--    la conservación a los 7 días).
-- 5) ai_label_line: la línea «Hecho con IA» según haya imágenes, video o
--    los dos.
-- 6) ai_decide_proposal v4: publicar exige «se ve igual al real» en todo
--    medio listo (con el mensaje de la v3 si falta una imagen); la etiqueta
--    solo si alguno es IA; y agrega la línea que corresponde.
--
-- La conservación de los archivos (ai_media_to_remove) no cambia aquí: la
-- cambia aparte el arreglo de F-345 (docs/41).
-- Idempotente y no destructiva.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) Hecho con IA, y lo subido es solo video
-- ---------------------------------------------------------------------
alter table public.proposal_media add column if not exists made_with_ai boolean not null default true;
comment on column public.proposal_media.made_with_ai is
  'D88: si el medio se hizo con IA. Las imágenes generadas, siempre; un video subido lo declara el dueño al subirlo (grabado por el equipo: false). Publicar pide la etiqueta «Hecho con IA» solo si algún medio listo lo es.';
alter table public.proposal_media drop constraint if exists proposal_media_upload_check;
alter table public.proposal_media add constraint proposal_media_upload_check
  check (model is distinct from 'subido'
         or (kind = 'video' and scene_index is null and cost_usd = 0 and run_id is null));

-- ---------------------------------------------------------------------
-- 2) Pedir una imagen o reservar la subida de un video
-- ---------------------------------------------------------------------
-- La firma cambia (p_mode, con valor por omisión; la escena también lo
-- tiene, null, porque el video no la lleva): la de tres argumentos se quita
-- y la Edge Function ai-media, que la llama con tres argumentos con nombre,
-- sigue igual.
drop function if exists public.ai_request_media(uuid, text, integer);
create or replace function public.ai_request_media(
  p_proposal_id uuid, p_kind text, p_scene_index integer default null, p_mode text default 'generado')
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  -- Las imágenes activas de una propuesta (docs/16 §8: 3 por propuesta) y los videos (D88: uno).
  c_image_quota constant integer := 3;
  c_video_quota constant integer := 1;
  c_modes       constant text[] := array['generado', 'subido'];
  v_status     text;
  v_superseded timestamptz;
  v_menu       uuid;
  v_tenant     uuid;
  v_title      text;
  v_photo      text;
  v_prompts    jsonb;
  v_prompt     text;
  v_video      text;
  v_id         uuid;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', case when p_kind = 'video' then 'Solo el administrador sube los videos.'
                      else 'Solo el administrador pide imágenes con IA.' end);
  end if;
  if p_proposal_id is null or p_kind is null or p_mode is null
     or p_kind not in ('imagen', 'video') or not (p_mode = any (c_modes)) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Datos del pedido no válidos.');
  end if;
  -- D88: las imágenes las genera Google; el video por la API sigue apagado.
  if p_kind = 'imagen' and p_mode = 'subido' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Las imágenes las genera Google a partir de la foto del plato: no se suben.');
  end if;
  if p_kind = 'video' and p_mode = 'generado' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El video por la API de Google está apagado: sube el video hecho o copia su prompt.');
  end if;
  if p_kind = 'imagen' and p_scene_index is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Datos del pedido no válidos.');
  end if;
  if p_kind = 'video' and p_scene_index is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El video es de toda la propuesta: no lleva escena.');
  end if;
  -- La propuesta bloquea: dos pedidos a la vez no pasan juntos el cupo.
  select status, superseded_at, menu_item_id, tenant_id, title
    into v_status, v_superseded, v_menu, v_tenant, v_title
    from public.marketing_proposals
   where id = p_proposal_id and tenant_id = public.current_tenant_id()
   for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa propuesta no existe.');
  end if;
  if v_status not in ('aprobada', 'enviada') or v_superseded is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', case when p_kind = 'video'
                      then 'Solo se sube el video de una propuesta elegida que no se ha publicado.'
                      else 'Solo se piden imágenes de una propuesta elegida que no se ha publicado.' end);
  end if;

  -- D88: el video hecho. No pide la foto del plato (el equipo puede grabarlo)
  -- pero sí el guion; el prompt que queda es el del video (o el título).
  if p_kind = 'video' then
    select video_prompt into v_video from public.proposal_scripts where proposal_id = p_proposal_id;
    if not found then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Escribe el guion antes de subir el video.');
    end if;
    -- Lo colgado (una subida que nunca se cerró) deja su lugar en el cupo.
    perform public.ai_media_fail_stale();
    if (select count(*) from public.proposal_media
         where proposal_id = p_proposal_id and kind = 'video'
           and status <> 'fallido' and discarded_at is null) >= c_video_quota then
      return jsonb_build_object('ok', false, 'error', 'quota',
        'message', 'Ya hay un video de esta propuesta: descártalo para subir otro.');
    end if;
    insert into public.proposal_media
      (tenant_id, proposal_id, kind, scene_index, prompt, model, made_with_ai, requested_by)
    values (v_tenant, p_proposal_id, 'video', null,
            left(coalesce(nullif(btrim(v_video), ''), v_title), 4000), 'subido', true, auth.uid())
    returning id into v_id;
    perform public.log_audit('marketing.video_requested', 'marketing_proposal', p_proposal_id::text,
      jsonb_build_object('name', v_title, 'media', v_id, 'kind', 'video', 'mode', 'subido'));
    return jsonb_build_object('ok', true, 'id', v_id,
      'path', v_tenant::text || '/' || p_proposal_id::text || '/' || v_id::text || '.mp4');
  end if;

  -- La imagen, igual que en la v1 (20261026040000).
  select nullif(btrim(image_url), '') into v_photo from public.menu_items where id = v_menu;
  if v_menu is null or v_photo is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La propuesta necesita un plato con foto: la IA parte de la foto real del plato.');
  end if;
  select image_prompts into v_prompts from public.proposal_scripts where proposal_id = p_proposal_id;
  select e->>'prompt' into v_prompt
    from jsonb_array_elements(coalesce(v_prompts, '[]'::jsonb)) e
   where jsonb_typeof(e) = 'object' and public.try_int(e->>'scene_index') = p_scene_index
   limit 1;
  if nullif(btrim(coalesce(v_prompt, '')), '') is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Esa escena no tiene prompt de imagen: escribe el guion (o corrígelo) primero.');
  end if;
  if (select count(*) from public.proposal_media
       where proposal_id = p_proposal_id and kind = 'imagen'
         and status <> 'fallido' and discarded_at is null) >= c_image_quota then
    return jsonb_build_object('ok', false, 'error', 'quota',
      'message', format('Ya hay %s imágenes de esta propuesta: descarta una para pedir otra.', c_image_quota));
  end if;
  insert into public.proposal_media (tenant_id, proposal_id, kind, scene_index, prompt, requested_by)
  values (v_tenant, p_proposal_id, 'imagen', p_scene_index, left(btrim(v_prompt), 4000), auth.uid())
  returning id into v_id;
  perform public.log_audit('marketing.media_requested', 'marketing_proposal', p_proposal_id::text,
    jsonb_build_object('name', v_title, 'media', v_id, 'kind', 'imagen', 'scene', p_scene_index));
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.ai_request_media(uuid, text, integer, text) from public, anon, authenticated;
grant execute on function public.ai_request_media(uuid, text, integer, text) to authenticated;
comment on function public.ai_request_media(uuid, text, integer, text) is
  'B8.6 y D88: pide una imagen con IA (p_mode generado: escena con prompt, plato con foto, hasta 3 activas; la genera ai-media) o reserva la subida del video hecho (p_kind video, p_mode subido: sin escena, con guion, uno activo; devuelve la ruta negocio/propuesta/pedido.mp4). El video por la API sigue apagado (invalid_input).';

-- ---------------------------------------------------------------------
-- 3) Subir al bucket solo a la ruta reservada
-- ---------------------------------------------------------------------
-- La evalúa la policy de subida (con el rol de quien sube): el dueño, la ruta
-- exacta negocio/propuesta/pedido.mp4 de un video subido que espera su
-- archivo, de una propuesta que sigue elegida sin publicar.
create or replace function public.ai_media_upload_allowed(p_name text)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select p_name is not null
     and p_name ~ '^[0-9a-f-]{36}/[0-9a-f-]{36}/[0-9a-f-]{36}\.mp4$'
     and public.is_admin()
     and exists (
       select 1
         from public.proposal_media pm
         join public.marketing_proposals mp on mp.id = pm.proposal_id
        where pm.id = public.try_uuid(split_part(split_part(p_name, '/', 3), '.', 1))
          and pm.tenant_id = public.current_tenant_id()
          and pm.tenant_id::text = split_part(p_name, '/', 1)
          and pm.proposal_id::text = split_part(p_name, '/', 2)
          and pm.kind = 'video' and pm.model = 'subido' and pm.status = 'pedido'
          and mp.status in ('aprobada', 'enviada') and mp.superseded_at is null);
$$;
revoke all on function public.ai_media_upload_allowed(text) from public, anon, authenticated;
grant execute on function public.ai_media_upload_allowed(text) to authenticated;
comment on function public.ai_media_upload_allowed(text) is
  'D88: true si la ruta es la que reservó ai_request_media para un video subido que espera su archivo (del negocio, de una propuesta elegida sin publicar) y quien sube es el dueño; la usa la policy marketing_media_admin_insert.';

drop policy if exists marketing_media_admin_insert on storage.objects;
create policy marketing_media_admin_insert on storage.objects
  for insert to authenticated
  with check (bucket_id = 'marketing-media' and public.ai_media_upload_allowed(name));

-- ---------------------------------------------------------------------
-- 4) Cerrar la subida mirando el archivo
-- ---------------------------------------------------------------------
create or replace function public.ai_media_mark_uploaded(p_id uuid, p_made_with_ai boolean)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  -- El tope del bucket marketing-media y del CHECK de bytes (20261026040000).
  c_max_bytes constant bigint := 52428800;
  c_mime      constant text := 'video/mp4';
  v_proposal   uuid;
  v_media      public.proposal_media;
  v_status     text;
  v_superseded timestamptz;
  v_title      text;
  v_path       text;
  v_meta       jsonb;
  v_found      boolean;
  v_size       bigint;
  v_problem    text;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador sube los videos.');
  end if;
  if p_id is null or p_made_with_ai is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Datos no válidos.');
  end if;
  -- La propuesta primero y después el medio (el mismo orden que ai_decide_proposal).
  select proposal_id into v_proposal from public.proposal_media
   where id = p_id and tenant_id = public.current_tenant_id();
  select status, superseded_at, title into v_status, v_superseded, v_title
    from public.marketing_proposals where id = v_proposal for update;
  select * into v_media from public.proposal_media
   where id = p_id and tenant_id = public.current_tenant_id()
     and kind = 'video' and model = 'subido' and status = 'pedido'
   for update;
  if v_media.id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ese video no está esperando su archivo: pídelo otra vez.');
  end if;
  v_path := v_media.tenant_id::text || '/' || v_media.proposal_id::text || '/' || v_media.id::text || '.mp4';
  select o.metadata, true into v_meta, v_found
    from storage.objects o where o.bucket_id = 'marketing-media' and o.name = v_path;
  v_found := coalesce(v_found, false);
  -- Lo que dice el almacén (que exista, su peso real y el tipo con que se guardó),
  -- no la respuesta del navegador; el tamaño se valida antes de castear.
  v_size := case when coalesce(v_meta->>'size', '') ~ '^[0-9]{1,12}$' then (v_meta->>'size')::bigint end;
  if not v_found then
    v_problem := 'El archivo no llegó al almacén: súbelo otra vez.';
  elsif coalesce(v_meta->>'mimetype', '') <> c_mime or v_size is null or v_size < 1 or v_size > c_max_bytes then
    v_problem := 'El archivo tiene que ser un MP4 de hasta 50 MB.';
  elsif v_status not in ('aprobada', 'enviada') or v_superseded is not null then
    v_problem := 'La propuesta ya no está elegida sin publicar: ese video no se puede usar.';
  end if;
  if v_problem is not null then
    -- Fallido libera el cupo en el acto; un archivo que llegó y no sirve queda
    -- descartado y lo borra la conservación (R6: se marca, no se borra aquí).
    update public.proposal_media
       set status = 'fallido', error_note = v_problem, finished_at = now(),
           storage_path = case when v_found then v_path end,
           discarded_at = case when v_found then now() end,
           discarded_by = case when v_found then auth.uid() end,
           discard_reason = case when v_found then v_problem end
     where id = p_id;
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', v_problem);
  end if;
  update public.proposal_media
     set status = 'listo', storage_path = v_path, mime = c_mime, bytes = v_size::integer,
         made_with_ai = p_made_with_ai, cost_usd = 0, error_note = null, finished_at = now()
   where id = p_id;
  perform public.log_audit('marketing.media_uploaded', 'marketing_proposal', v_media.proposal_id::text,
    jsonb_build_object('name', v_title, 'media', p_id, 'made_with_ai', p_made_with_ai, 'bytes', v_size));
  return jsonb_build_object('ok', true, 'id', p_id, 'status', 'listo');
end $$;
revoke all on function public.ai_media_mark_uploaded(uuid, boolean) from public, anon, authenticated;
grant execute on function public.ai_media_mark_uploaded(uuid, boolean) to authenticated;
comment on function public.ai_media_mark_uploaded(uuid, boolean) is
  'D88: cierra la subida de un video (solo el dueño) mirando el archivo en storage.objects: un MP4 de hasta 50 MB queda listo, con lo que el dueño declaró en made_with_ai y costo 0 (marketing.media_uploaded); si no llegó, no sirve o la propuesta ya no está elegida, queda fallido con su motivo (y el archivo descartado) y responde invalid_state.';

-- ---------------------------------------------------------------------
-- 5) La línea «Hecho con IA» según lo que hay
-- ---------------------------------------------------------------------
create or replace function public.ai_label_line(p_images boolean, p_video boolean)
returns text
language sql immutable
set search_path = public
as $$
  select case
    when coalesce(p_images, false) and coalesce(p_video, false)
      then 'Hecho con IA: imágenes generadas a partir de la foto real del plato y video generado con inteligencia artificial.'
    when coalesce(p_images, false)
      then 'Hecho con IA: imágenes generadas a partir de la foto real del plato.'
    when coalesce(p_video, false)
      then 'Hecho con IA: video generado con inteligencia artificial.'
  end;
$$;
revoke all on function public.ai_label_line(boolean, boolean) from public, anon, authenticated;
comment on function public.ai_label_line(boolean, boolean) is
  'D88: interna. La línea «Hecho con IA» que ai_decide_proposal agrega al texto al publicar: imágenes generadas, video con IA o los dos; null si nada es IA. Su gemela es aiLabelLine (lib/content-media-pure.ts).';

-- ---------------------------------------------------------------------
-- 6) ai_decide_proposal v4: publicar con imágenes o video
-- ---------------------------------------------------------------------
-- La v3 (20261026040000) con tres cambios en el bloque de publicar:
-- «se ve igual al real» en todo medio listo (imagen o video), la etiqueta
-- solo si alguno es IA y la línea de ai_label_line.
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
  c_caption    constant integer := 2200;
  v_label_ok   boolean;
  -- D88: la línea según lo listo que es IA (imágenes, video o los dos).
  v_label      text;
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
  select status, superseded_at, ai_rejected_reason, ai_label_confirmed
    into v_status, v_superseded, v_rejected, v_label_ok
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
  -- B8.6 y D88: con imágenes o un video listos, cada uno tiene que verse
  -- igual al plato real (o descartarse); si alguno es IA, la etiqueta «Hecho
  -- con IA» tiene que estar confirmada y su línea va al final del texto.
  if p_decision = 'publicada'
     and exists (select 1 from public.proposal_media
                  where proposal_id = p_id and status = 'listo' and discarded_at is null) then
    -- Una imagen sin la casilla: el mensaje de la v3, tal cual (lo espera
    -- contenido-medios.spec.ts); si solo falta el video, el suyo.
    if exists (select 1 from public.proposal_media
                where proposal_id = p_id and status = 'listo' and discarded_at is null
                  and not looks_real and kind = 'imagen') then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Antes de publicar, confirma que cada imagen se ve igual al plato real (o descártala).');
    end if;
    if exists (select 1 from public.proposal_media
                where proposal_id = p_id and status = 'listo' and discarded_at is null
                  and not looks_real) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Antes de publicar, confirma que el video se ve igual al plato real (o descártalo).');
    end if;
    v_label := public.ai_label_line(
      exists (select 1 from public.proposal_media
               where proposal_id = p_id and status = 'listo' and discarded_at is null
                 and kind = 'imagen' and made_with_ai),
      exists (select 1 from public.proposal_media
               where proposal_id = p_id and status = 'listo' and discarded_at is null
                 and kind = 'video' and made_with_ai));
    if v_label is not null and not v_label_ok then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Antes de publicar, confirma que la publicación lleva la etiqueta «Hecho con IA».');
    end if;
    if v_label is not null then
      update public.proposal_scripts
         set caption = left(coalesce(btrim(caption), ''), c_caption - char_length(v_label) - 2)
                       || case when coalesce(btrim(caption), '') = '' then '' else E'\n\n' end
                       || v_label
       where proposal_id = p_id and position(v_label in coalesce(caption, '')) = 0;
    end if;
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

revoke all on function public.ai_decide_proposal(uuid, text, text) from public, anon, authenticated;
grant execute on function public.ai_decide_proposal(uuid, text, text) to authenticated;
