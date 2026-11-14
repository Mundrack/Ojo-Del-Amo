-- =====================================================================
-- Las imágenes con IA de una propuesta (B8.6 del plan de cierre, P5;
-- docs/16 §8 y §14). Sin publicar, como B8.2.
--
-- El dueño pide una imagen para una escena del guion de una propuesta
-- elegida; la Edge Function `ai-media` la genera con Gemini a partir de la
-- foto real del plato y del prompt del guion (las reglas fijas las agrega el
-- código) y la guarda en un bucket privado. A Google solo salen la foto del
-- plato y el prompt.
--
-- 1) proposal_media: cada imagen pedida (el video llega en B8.7), con su
--    estado (pedido → generando → listo o fallido), su archivo, su costo y su
--    corrida, la casilla «El plato se ve igual al real» y el descarte (R6: se
--    marca, no se borra).
-- 2) El bucket privado marketing-media (50 MB; PNG, WebP y MP4): solo la Edge
--    Function sube; el dueño lo lee con una URL firmada, dentro de su negocio.
-- 3) ai_request_media: una escena con prompt de una propuesta aprobada o
--    enviada, con un plato con foto; hasta 3 imágenes activas por propuesta.
-- 4) Para la Edge Function (service_role): ai_media_context (toma el pedido y
--    lo pasa a «generando»), ai_media_finish y ai_media_fail_stale (lo que
--    quedó colgado más de 15 minutos).
-- 5) Para el dueño: ai_media_mark_real, ai_discard_media y ai_confirm_label.
-- 6) La conservación: ai_media_to_remove (7 días lo descartado, 90 lo demás;
--    lo fallido no deja archivo) y ai_media_mark_removed, para
--    receipt-cleanup (B8.8).
-- 7) ai_decide_proposal v3: publicar con imágenes exige que cada una se vea
--    igual al plato real y la etiqueta confirmada, y agrega la línea «Hecho
--    con IA» al texto de la publicación.
--
-- Idempotente y no destructiva.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) Los medios de cada propuesta
-- ---------------------------------------------------------------------
create table if not exists public.proposal_media (
  id              uuid primary key default gen_random_uuid(),
  tenant_id       uuid not null default public.current_tenant_id() references public.tenants(id) on delete cascade,
  proposal_id     uuid not null references public.marketing_proposals(id) on delete cascade,
  kind            text not null check (kind in ('imagen', 'video')),
  scene_index     integer check (scene_index is null or scene_index between 0 and 29),
  prompt          text not null check (char_length(prompt) between 1 and 4000),
  status          text not null default 'pedido' check (status in ('pedido', 'generando', 'listo', 'fallido')),
  storage_path    text check (storage_path is null or char_length(storage_path) <= 300),
  mime            text check (mime is null or mime in ('image/png', 'image/webp', 'image/jpeg', 'video/mp4')),
  bytes           integer check (bytes is null or bytes between 1 and 52428800),
  model           text check (model is null or char_length(model) <= 80),
  cost_usd        numeric(10,4) not null default 0 check (cost_usd >= 0),
  run_id          uuid references public.ai_runs(id) on delete set null,
  error_note      text check (error_note is null or char_length(error_note) between 1 and 300),
  looks_real      boolean not null default false,
  looks_real_at   timestamptz,
  looks_real_by   uuid references auth.users(id) on delete set null,
  discarded_at    timestamptz,
  discarded_by    uuid references auth.users(id) on delete set null,
  discard_reason  text check (discard_reason is null or char_length(discard_reason) between 3 and 300),
  file_removed_at timestamptz,
  requested_by    uuid references auth.users(id) on delete set null,
  created_at      timestamptz not null default now(),
  finished_at     timestamptz,
  constraint proposal_media_ready_check check (status <> 'listo' or (storage_path is not null and mime is not null)),
  constraint proposal_media_scene_check check (kind <> 'imagen' or scene_index is not null)
);
create index if not exists proposal_media_proposal_idx on public.proposal_media (proposal_id);
comment on table public.proposal_media is
  'B8.6: cada imagen (y video, B8.7) generada con IA para una propuesta: su estado, su archivo en marketing-media, su costo, la casilla «se ve igual al real» y el descarte (R6). Solo la lee el dueño; la escriben las funciones de la IA.';

alter table public.proposal_media enable row level security;
drop policy if exists proposal_media_admin_select on public.proposal_media;
create policy proposal_media_admin_select on public.proposal_media
  for select to authenticated
  using ((select public.is_admin()) and tenant_id = public.current_tenant_id());
revoke all on public.proposal_media from public, anon, authenticated;
grant select on public.proposal_media to authenticated;

-- ---------------------------------------------------------------------
-- 2) El bucket privado
-- ---------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('marketing-media', 'marketing-media', false, 52428800,
        array['image/png', 'image/webp', 'image/jpeg', 'video/mp4'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;
-- El dueño lee (para la URL firmada de las miniaturas) solo lo de su negocio:
-- la primera carpeta es el negocio. Nadie sube ni borra por la API: lo hace
-- la Edge Function con la clave de servicio.
drop policy if exists marketing_media_admin_select on storage.objects;
create policy marketing_media_admin_select on storage.objects
  for select to authenticated
  using (bucket_id = 'marketing-media'
         and (select public.is_admin())
         and (storage.foldername(name))[1] = (select public.current_tenant_id())::text);

-- ---------------------------------------------------------------------
-- 3) Pedir una imagen
-- ---------------------------------------------------------------------
create or replace function public.ai_request_media(p_proposal_id uuid, p_kind text, p_scene_index integer)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  -- Las imágenes activas de una propuesta (docs/16 §8: 3 por propuesta).
  c_image_quota constant integer := 3;
  v_status     text;
  v_superseded timestamptz;
  v_menu       uuid;
  v_tenant     uuid;
  v_title      text;
  v_photo      text;
  v_prompts    jsonb;
  v_prompt     text;
  v_id         uuid;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador pide imágenes con IA.');
  end if;
  if p_proposal_id is null or p_kind is null or p_scene_index is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Datos del pedido no válidos.');
  end if;
  -- El video sigue copiando el prompt hasta B8.7 (Q-B8.1 a).
  if p_kind <> 'imagen' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Por ahora se piden imágenes; el video se hace copiando su prompt.');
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
      'message', 'Solo se piden imágenes de una propuesta elegida que no se ha publicado.');
  end if;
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
revoke all on function public.ai_request_media(uuid, text, integer) from public, anon;
grant execute on function public.ai_request_media(uuid, text, integer) to authenticated;

-- ---------------------------------------------------------------------
-- 4) Lo de la Edge Function
-- ---------------------------------------------------------------------
-- Toma un pedido (pasa a «generando», una sola vez) y devuelve lo que hace
-- falta para generarlo: el prompt, la foto del plato, el tamaño y la semana a
-- la que se anota el gasto.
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
  v_size := coalesce((select value #>> '{}' from public.app_settings where key = 'ai_image_size'), '1K');
  return jsonb_build_object('ok', true, 'id', v_media.id, 'proposal_id', v_media.proposal_id,
    'tenant_id', v_media.tenant_id, 'kind', v_media.kind, 'scene_index', v_media.scene_index,
    'prompt', v_media.prompt, 'dish_photo_url', v_photo,
    'image_size', case when v_size in ('1K', '2K') then v_size else '1K' end,
    'week_start', v_week);
end $$;
revoke all on function public.ai_media_context(uuid) from public, anon, authenticated;
grant execute on function public.ai_media_context(uuid) to service_role;

-- Cierra un pedido que se estaba generando: listo (con su archivo, que tiene
-- que estar en la carpeta del negocio y de la propuesta) o fallido (con su
-- motivo). El costo y la corrida quedan para el historial.
create or replace function public.ai_media_finish(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_id     uuid := public.try_uuid(p->>'id');
  v_media  public.proposal_media;
  v_ok     boolean;
  v_path   text := nullif(btrim(coalesce(p->>'storage_path', '')), '');
  v_mime   text := nullif(btrim(coalesce(p->>'mime', '')), '');
  v_bytes  integer := public.try_int(p->>'bytes');
  v_cost   numeric := public.ai_usd_ceil(coalesce(p->'cost_usd', '0'::jsonb));
  v_run    uuid := public.try_uuid(p->>'run_id');
  v_note   text := nullif(btrim(coalesce(p->>'note', '')), '');
begin
  if p is null or jsonb_typeof(p) <> 'object' or v_id is null
     or jsonb_typeof(p->'ok') is distinct from 'boolean' or v_cost is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Datos del cierre no válidos.');
  end if;
  v_ok := (p->>'ok')::boolean;
  select * into v_media from public.proposal_media
   where id = v_id and status = 'generando' and tenant_id = public.current_tenant_id()
   for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no se estaba generando.');
  end if;
  -- El archivo, en la carpeta del negocio y de la propuesta, con el nombre
  -- del pedido: así una URL firmada nunca abre lo de otro negocio.
  if v_ok and (v_path is null
               or v_path !~ ('^' || v_media.tenant_id::text || '/' || v_media.proposal_id::text || '/'
                             || v_media.id::text || '\.(png|webp|jpg|mp4)$')
               or v_mime is null or v_bytes is null) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El archivo de la imagen no es válido.');
  end if;
  if v_run is not null and not exists (select 1 from public.ai_runs
                                        where id = v_run and tenant_id = v_media.tenant_id and provider = 'google') then
    v_run := null;
  end if;
  begin
    update public.proposal_media
       set status = case when v_ok then 'listo' else 'fallido' end,
           storage_path = case when v_ok then v_path end,
           mime = case when v_ok then v_mime end,
           bytes = case when v_ok then v_bytes end,
           model = left(nullif(btrim(coalesce(p->>'model', '')), ''), 80),
           cost_usd = v_cost,
           run_id = v_run,
           error_note = case when v_ok then null
                             else left(coalesce(v_note, 'La imagen no se pudo generar.'), 300) end,
           finished_at = now()
     where id = v_id;
  exception when check_violation then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El archivo de la imagen no es válido.');
  end;
  return jsonb_build_object('ok', true, 'id', v_id, 'status', case when v_ok then 'listo' else 'fallido' end);
end $$;
revoke all on function public.ai_media_finish(jsonb) from public, anon, authenticated;
grant execute on function public.ai_media_finish(jsonb) to service_role;

-- Lo que quedó pedido o generando más de 15 minutos (la función se cortó)
-- pasa a fallido con su motivo: no ocupa el cupo para siempre.
create or replace function public.ai_media_fail_stale()
returns integer
language plpgsql security definer
set search_path = public
as $$
declare
  c_stale constant interval := interval '15 minutes';
  v_count integer;
begin
  update public.proposal_media
     set status = 'fallido',
         error_note = 'Se cortó a mitad de camino y no terminó: pídela otra vez.',
         finished_at = now()
   where tenant_id = public.current_tenant_id()
     and status in ('pedido', 'generando') and created_at < now() - c_stale;
  get diagnostics v_count = row_count;
  return v_count;
end $$;
revoke all on function public.ai_media_fail_stale() from public, anon, authenticated;
grant execute on function public.ai_media_fail_stale() to service_role;

-- ---------------------------------------------------------------------
-- 5) Lo del dueño: «se ve igual al real», descartar y la etiqueta
-- ---------------------------------------------------------------------
-- Lo que se puede tocar de un medio: listo, sin descartar, de una propuesta
-- que no se ha publicado. Devuelve el medio bloqueado o null.
create or replace function public.ai_media_editable(p_id uuid)
returns public.proposal_media
language sql
set search_path = public
as $$
  select pm.*
    from public.proposal_media pm
    join public.marketing_proposals mp on mp.id = pm.proposal_id
   where pm.id = p_id and pm.tenant_id = public.current_tenant_id()
     and mp.status in ('aprobada', 'enviada') and mp.superseded_at is null
     and pm.discarded_at is null
   for update of pm;
$$;
revoke all on function public.ai_media_editable(uuid) from public, anon, authenticated;

create or replace function public.ai_media_mark_real(p_id uuid, p_value boolean)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_media public.proposal_media;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador confirma las imágenes.');
  end if;
  if p_id is null or p_value is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Datos no válidos.');
  end if;
  v_media := public.ai_media_editable(p_id);
  if v_media.id is null or v_media.status <> 'listo' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Solo se confirma una imagen lista de una propuesta sin publicar.');
  end if;
  update public.proposal_media
     set looks_real = p_value,
         looks_real_at = case when p_value then now() end,
         looks_real_by = case when p_value then auth.uid() end
   where id = p_id;
  if p_value then
    perform public.log_audit('marketing.media_confirmed', 'marketing_proposal', v_media.proposal_id::text,
      jsonb_build_object('media', p_id,
                         'name', (select title from public.marketing_proposals where id = v_media.proposal_id)));
  end if;
  return jsonb_build_object('ok', true, 'id', p_id, 'looks_real', p_value);
end $$;
revoke all on function public.ai_media_mark_real(uuid, boolean) from public, anon;
grant execute on function public.ai_media_mark_real(uuid, boolean) to authenticated;

create or replace function public.ai_discard_media(p_id uuid, p_reason text)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_media  public.proposal_media;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador descarta imágenes.');
  end if;
  if p_id is null or v_reason is null or char_length(v_reason) not between 3 and 300 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Escribe por qué se descarta (de 3 a 300 caracteres): sirve para mejorar los prompts.');
  end if;
  v_media := public.ai_media_editable(p_id);
  if v_media.id is null or v_media.status not in ('listo', 'fallido') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Solo se descarta una imagen terminada de una propuesta sin publicar.');
  end if;
  -- R6: se marca; el archivo lo borra la conservación a los 7 días.
  update public.proposal_media
     set discarded_at = now(), discarded_by = auth.uid(), discard_reason = v_reason, looks_real = false
   where id = p_id;
  perform public.log_audit('marketing.media_discarded', 'marketing_proposal', v_media.proposal_id::text,
    jsonb_build_object('media', p_id, 'reason', v_reason,
                       'name', (select title from public.marketing_proposals where id = v_media.proposal_id)));
  return jsonb_build_object('ok', true, 'id', p_id);
end $$;
revoke all on function public.ai_discard_media(uuid, text) from public, anon;
grant execute on function public.ai_discard_media(uuid, text) to authenticated;

-- La etiqueta «Hecho con IA»: el dueño confirma que la publicación la lleva
-- en cada red antes de publicarla con imágenes generadas.
create or replace function public.ai_confirm_label(p_id uuid)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_status text;
  v_title  text;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador confirma la etiqueta.');
  end if;
  select status, title into v_status, v_title from public.marketing_proposals
   where id = p_id and tenant_id = public.current_tenant_id() and superseded_at is null
   for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa propuesta no existe.');
  end if;
  if v_status not in ('aprobada', 'enviada') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La etiqueta se confirma antes de publicar una propuesta elegida.');
  end if;
  update public.marketing_proposals set ai_label_confirmed = true where id = p_id;
  perform public.log_audit('marketing.label_confirmed', 'marketing_proposal', p_id::text,
    jsonb_build_object('name', v_title));
  return jsonb_build_object('ok', true, 'id', p_id);
end $$;
revoke all on function public.ai_confirm_label(uuid) from public, anon;
grant execute on function public.ai_confirm_label(uuid) to authenticated;

-- ---------------------------------------------------------------------
-- 6) La conservación (la usa receipt-cleanup desde B8.8)
-- ---------------------------------------------------------------------
create or replace function public.ai_media_to_remove(p_limit int)
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'path', x.storage_path)), '[]'::jsonb) from (
    select id, storage_path
      from public.proposal_media
     where storage_path is not null and file_removed_at is null
       and (discarded_at < now() - interval '7 days'
            or created_at < now() - interval '90 days')
     order by created_at
     limit greatest(least(coalesce(p_limit, 50), 200), 1)) x;
$$;
revoke all on function public.ai_media_to_remove(int) from public, anon, authenticated;
grant execute on function public.ai_media_to_remove(int) to service_role;

create or replace function public.ai_media_mark_removed(p_ids uuid[])
returns int
language plpgsql security definer
set search_path = public
as $$
declare v_count int;
begin
  update public.proposal_media set file_removed_at = now()
   where id = any(p_ids) and file_removed_at is null;
  get diagnostics v_count = row_count;
  return v_count;
end $$;
revoke all on function public.ai_media_mark_removed(uuid[]) from public, anon, authenticated;
grant execute on function public.ai_media_mark_removed(uuid[]) to service_role;

-- ---------------------------------------------------------------------
-- 7) ai_decide_proposal v3: publicar con imágenes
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
  -- B8.6: la línea que se agrega al texto de la publicación con imágenes de IA.
  c_label      constant text := 'Hecho con IA: imágenes generadas a partir de la foto real del plato.';
  c_caption    constant integer := 2200;
  v_label_ok   boolean;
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
  -- B8.6: con imágenes generadas, cada una tiene que verse igual al plato
  -- real (o descartarse) y la etiqueta «Hecho con IA» tiene que estar
  -- confirmada; la línea va al final del texto de la publicación.
  if p_decision = 'publicada'
     and exists (select 1 from public.proposal_media
                  where proposal_id = p_id and status = 'listo' and discarded_at is null) then
    if exists (select 1 from public.proposal_media
                where proposal_id = p_id and status = 'listo' and discarded_at is null
                  and not looks_real) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Antes de publicar, confirma que cada imagen se ve igual al plato real (o descártala).');
    end if;
    if not v_label_ok then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Antes de publicar, confirma que la publicación lleva la etiqueta «Hecho con IA».');
    end if;
    update public.proposal_scripts
       set caption = left(coalesce(btrim(caption), ''), c_caption - char_length(c_label) - 2)
                     || case when coalesce(btrim(caption), '') = '' then '' else E'\n\n' end
                     || c_label
     where proposal_id = p_id and position(c_label in coalesce(caption, '')) = 0;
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
