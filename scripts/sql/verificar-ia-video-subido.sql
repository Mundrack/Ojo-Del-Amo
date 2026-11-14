-- =====================================================================
-- El video hecho se sube y la etiqueta dice lo que hay (D88, migración
-- 20261030035000) · pruebas como postgres (CI y npm run ci:local). Cada
-- bloque va en una transacción que se deshace. Lo que hace la API se prueba
-- con su rol (set local role authenticated) y los claims de quien llama,
-- como verificar-ia-medios.sql.
--
-- 1) ai_request_media v2: el video por la API sigue apagado; la imagen no se
--    sube; el video subido no lleva escena, pide el guion y una propuesta
--    elegida sin publicar, uno activo (lo colgado más de 15 minutos deja su
--    lugar), reserva la ruta negocio/propuesta/pedido.mp4 y queda en la
--    bitácora; la imagen sigue igual.
-- 2) ai_media_upload_allowed y la policy de subida: el dueño sube solo a la
--    ruta reservada de un video que espera su archivo, de una propuesta
--    elegida sin publicar y de su negocio; el personal, otras rutas, una
--    propuesta ya publicada y otro negocio no; anon ni la ejecuta.
-- 3) ai_media_mark_uploaded: no toca el video de otro negocio; mira el
--    archivo en storage.objects (MP4 de
--    hasta 50 MB, el tamaño validado antes de castear); sin archivo, con uno
--    que no sirve o con la propuesta ya publicada, queda fallido con su
--    motivo (el archivo descartado, para la conservación de los 7 días) y el
--    cupo libre; bien, queda listo con lo que declaró el dueño y costo 0.
-- 4) ai_decide_proposal v4: «se ve igual al real» también en el video (con
--    el mensaje de la v3 si falta una imagen); la etiqueta solo si algo es
--    IA; la línea según imágenes, video o los dos.
-- 5) ai_label_line es interna y dice lo que hay; el CHECK de lo subido.
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
$$;
create or replace function pg_temp.as_service() returns void language sql as $$
  select set_config('request.jwt.claims', '{"role":"service_role"}', true);
$$;
create or replace function pg_temp.mk_admin() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'd88-admin-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- Una persona del equipo con los permisos dados (en la sucursal principal).
create or replace function pg_temp.mk_staff(p_keys text[]) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid(); v_role uuid; k text;
begin
  insert into auth.users (id, email) values (v_id, 'd88-staff-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA D88', 'd88-staff-' || v_id || '@ci.test', 'active', false);
  insert into public.roles (name) values ('PRUEBA D88 ' || v_id) returning id into v_role;
  foreach k in array p_keys loop
    insert into public.role_permissions (role_id, permission_key) values (v_role, k);
  end loop;
  insert into public.staff_roles (user_id, role_id, branch_id)
  values (v_id, v_role, (select id from public.branches where is_default));
  return v_id;
end $$;
-- Una propuesta elegida (cada una en su semana) con un plato con foto y, si
-- se pide, su guion (con prompts de imagen para la escena 0 y el del video).
create or replace function pg_temp.chosen(p_title text, p_script boolean default true)
returns uuid language plpgsql as $$
declare
  v_cat  text := (select key from public.menu_categories order by sort_order, key limit 1);
  v_week date := date '2023-01-02'
                 + 7 * (select count(*)::int from public.weekly_briefs where summary_3_lines = 'prueba D88');
  v_dish uuid;
  v_g    uuid;
  v_r    jsonb;
begin
  insert into public.menu_items (name, category, price, image_url)
  values ('PRUEBA D88 ' || p_title, v_cat, 5,
          'http://127.0.0.1:54321/storage/v1/object/public/menu-images/platos/d88.webp')
  returning id into v_dish;
  perform pg_temp.as_service();
  v_r := public.ai_save_week(jsonb_build_object(
    'week_start', v_week, 'status', 'listo', 'summary_3_lines', 'prueba D88',
    'proposals', jsonb_build_array(jsonb_build_object('title', p_title)),
    'rejected', '[]'::jsonb, 'purchases', '[]'::jsonb));
  v_g := (select id from public.marketing_proposals
           where brief_id = (v_r->>'brief_id')::uuid and title = p_title);
  if v_g is null then
    raise exception 'chosen: la semana de prueba no se guardó → %', v_r;
  end if;
  update public.marketing_proposals set status = 'aprobada', menu_item_id = v_dish where id = v_g;
  if p_script then
    v_r := public.ai_save_script(jsonb_build_object('proposal_id', v_g,
      'scenes', '[{"from_s":0,"to_s":2,"shot":"a","on_screen":"","voice":""},{"from_s":2,"to_s":5,"shot":"b","on_screen":"","voice":""}]'::jsonb,
      'caption', 'Texto de la publicación', 'hashtags', '[]'::jsonb, 'duration_s', 5,
      'image_prompts', '[{"scene_index":0,"prompt":"El plato"}]'::jsonb,
      'video_prompt', 'Video vertical del plato'));
    if (v_r->>'ok')::boolean is not true then
      raise exception 'chosen: el guion de prueba → %', v_r;
    end if;
  end if;
  return v_g;
end $$;
-- Una sentencia que devuelve jsonb, con el rol de la API y los claims de quien llama.
create or replace function pg_temp.call_as(p_uid uuid, p_sql text) returns jsonb language plpgsql as $$
declare v_r jsonb;
begin
  perform pg_temp.as_user(p_uid);
  set local role authenticated;
  execute p_sql into v_r;
  reset role;
  return v_r;
end $$;
create or replace function pg_temp.ask(p_uid uuid, p_g uuid, p_kind text, p_scene int, p_mode text default null)
returns jsonb language sql as $$
  select pg_temp.call_as(p_uid, case when p_mode is null
    then format('select public.ai_request_media(%L, %L, %L)', p_g, p_kind, p_scene)
    else format('select public.ai_request_media(%L, %L, %L, %L)', p_g, p_kind, p_scene, p_mode) end);
$$;
-- Como la llama el panel (lib/services/content-video.ts): con nombre y sin la escena.
create or replace function pg_temp.upload(p_uid uuid, p_g uuid) returns jsonb language sql as $$
  select pg_temp.call_as(p_uid, format(
    'select public.ai_request_media(p_proposal_id => %L, p_kind => %L, p_mode => %L)',
    p_g, 'video', 'subido'));
$$;
create or replace function pg_temp.mark(p_uid uuid, p_id uuid, p_ai boolean) returns jsonb language sql as $$
  select pg_temp.call_as(p_uid, format('select public.ai_media_mark_uploaded(%L, %L)', p_id, p_ai));
$$;
create or replace function pg_temp.allowed(p_uid uuid, p_name text) returns boolean language plpgsql as $$
declare v boolean;
begin
  perform pg_temp.as_user(p_uid);
  set local role authenticated;
  v := public.ai_media_upload_allowed(p_name);
  reset role;
  return v;
end $$;
-- El archivo como lo deja Storage (lo inserta postgres, con la forma real de metadata).
create or replace function pg_temp.object(p_path text, p_mime text, p_size jsonb) returns void language sql as $$
  insert into storage.objects (bucket_id, name, metadata)
  values ('marketing-media', p_path, jsonb_build_object('mimetype', p_mime, 'size', p_size));
$$;
create or replace function pg_temp.media(p_id uuid) returns public.proposal_media language sql as $$
  select * from public.proposal_media where id = p_id;
$$;
create or replace function pg_temp.code(p jsonb) returns text language sql as $$
  select case when p->>'ok' = 'true' then 'ok' else coalesce(p->>'error', 'sin_error') end;
$$;
-- Un video subido y cerrado listo, con lo que declara el dueño.
create or replace function pg_temp.video(p_admin uuid, p_g uuid, p_ai boolean) returns uuid language plpgsql as $$
declare v_r jsonb; v_id uuid;
begin
  v_r := pg_temp.upload(p_admin, p_g);
  v_id := (v_r->>'id')::uuid;
  if v_id is null then
    raise exception 'video: pedir → %', v_r;
  end if;
  perform pg_temp.object(v_r->>'path', 'video/mp4', '2048');
  v_r := pg_temp.mark(p_admin, v_id, p_ai);
  if pg_temp.code(v_r) <> 'ok' then
    raise exception 'video: cerrar → %', v_r;
  end if;
  return v_id;
end $$;
-- Una imagen lista, como la deja la Edge Function ai-media.
create or replace function pg_temp.image(p_admin uuid, p_g uuid) returns uuid language plpgsql as $$
declare v_r jsonb; v_id uuid;
begin
  v_r := pg_temp.ask(p_admin, p_g, 'imagen', 0);
  v_id := (v_r->>'id')::uuid;
  if v_id is null then
    raise exception 'image: pedir → %', v_r;
  end if;
  perform pg_temp.as_service();
  v_r := public.ai_media_context(v_id);
  v_r := public.ai_media_finish(jsonb_build_object('id', v_id, 'ok', true,
    'storage_path', (select tenant_id::text || '/' || proposal_id::text || '/' || id::text || '.png'
                       from public.proposal_media where id = v_id),
    'mime', 'image/png', 'bytes', 100, 'cost_usd', 0.0336));
  if (v_r->>'ok')::boolean is not true then
    raise exception 'image: cerrar → %', v_r;
  end if;
  return v_id;
end $$;
create or replace function pg_temp.decide(p_uid uuid, p_g uuid, p_decision text) returns jsonb language sql as $$
  select pg_temp.call_as(p_uid, format('select public.ai_decide_proposal(%L, %L, null)', p_g, p_decision));
$$;
create or replace function pg_temp.mark_real(p_uid uuid, p_id uuid) returns jsonb language sql as $$
  select pg_temp.call_as(p_uid, format('select public.ai_media_mark_real(%L, true)', p_id));
$$;
create or replace function pg_temp.label(p_uid uuid, p_g uuid) returns jsonb language sql as $$
  select pg_temp.call_as(p_uid, format('select public.ai_confirm_label(%L)', p_g));
$$;
create or replace function pg_temp.caption(p_g uuid) returns text language sql as $$
  select caption from public.proposal_scripts where proposal_id = p_g;
$$;

-- ---------------------------------------------------------------------
-- 1) Pedir: el video solo se sube
-- ---------------------------------------------------------------------
begin;
update public.app_settings set value = 'false'::jsonb where key = 'admin_mfa_required';
do $$
declare
  v_admin  uuid := pg_temp.mk_admin();
  v_staff  uuid := pg_temp.mk_staff(array['marketing.view']);
  v_g      uuid := pg_temp.chosen('Con guion');
  v_bare   uuid := pg_temp.chosen('Sin guion', false);
  v_pub    uuid := pg_temp.chosen('Publicada');
  v_before bigint := (select coalesce(max(id), 0) from public.audit_log);
  v_r      jsonb;
  v_id     uuid;
  v_m      public.proposal_media;
begin
  if pg_temp.code(pg_temp.upload(v_staff, v_g)) <> 'forbidden' then
    raise exception 'FALLA §1: el personal reservó un video';
  end if;
  v_r := pg_temp.ask(v_admin, v_g, 'video', null);
  if pg_temp.code(v_r) <> 'invalid_input' or v_r->>'message' not like '%apagado%' then
    raise exception 'FALLA §1: el video sin modo debía decir que la API está apagada → %', v_r;
  end if;
  foreach v_r in array array[
      pg_temp.ask(v_admin, v_g, 'imagen', 0, 'subido'),
      pg_temp.ask(v_admin, v_g, 'video', 0, 'subido'),
      pg_temp.ask(v_admin, v_g, 'video', null, 'otro'),
      pg_temp.ask(v_admin, v_g, 'audio', null, 'subido'),
      pg_temp.ask(v_admin, v_g, 'video', null, 'generado')] loop
    if pg_temp.code(v_r) <> 'invalid_input' then
      raise exception 'FALLA §1: debía ser invalid_input → %', v_r;
    end if;
  end loop;
  v_r := pg_temp.upload(v_admin, v_bare);
  if pg_temp.code(v_r) <> 'invalid_state' or v_r->>'message' not like '%guion%' then
    raise exception 'FALLA §1: sin guion debía pedirlo → %', v_r;
  end if;
  if pg_temp.code(pg_temp.decide(v_admin, v_pub, 'publicada')) <> 'ok'
     or pg_temp.code(pg_temp.upload(v_admin, v_pub)) <> 'invalid_state' then
    raise exception 'FALLA §1: se reservó un video de una propuesta publicada';
  end if;

  -- Bien: la ruta del negocio, de la propuesta y del pedido, sin escena.
  v_r := pg_temp.upload(v_admin, v_g);
  v_id := (v_r->>'id')::uuid;
  v_m := pg_temp.media(v_id);
  if pg_temp.code(v_r) <> 'ok'
     or v_r->>'path' <> v_m.tenant_id::text || '/' || v_g::text || '/' || v_id::text || '.mp4'
     or v_m.kind <> 'video' or v_m.model <> 'subido' or v_m.status <> 'pedido'
     or v_m.scene_index is not null or v_m.prompt <> 'Video vertical del plato'
     or v_m.cost_usd <> 0 or v_m.requested_by <> v_admin then
    raise exception 'FALLA §1: reservar el video → % / %', v_r, to_jsonb(v_m);
  end if;
  if not exists (select 1 from public.audit_log where id > v_before and action = 'marketing.video_requested'
                   and detail->>'kind' = 'video' and detail->>'mode' = 'subido' and detail->>'media' = v_id::text) then
    raise exception 'FALLA §1: la bitácora no anotó el video';
  end if;
  -- Uno activo; la imagen sigue por su lado.
  v_r := pg_temp.upload(v_admin, v_g);
  if pg_temp.code(v_r) <> 'quota' then
    raise exception 'FALLA §1: un segundo video no pidió descartar el primero → %', v_r;
  end if;
  if pg_temp.code(pg_temp.ask(v_admin, v_g, 'imagen', 0)) <> 'ok' then
    raise exception 'FALLA §1: la imagen dejó de pedirse';
  end if;
  -- Una subida que nunca se cerró (más de 15 minutos) deja su lugar.
  update public.proposal_media set created_at = now() - interval '20 minutes' where id = v_id;
  v_r := pg_temp.upload(v_admin, v_g);
  if pg_temp.code(v_r) <> 'ok' or (pg_temp.media(v_id)).status <> 'fallido' then
    raise exception 'FALLA §1: lo colgado no dejó su lugar → % / %', v_r, (pg_temp.media(v_id)).status;
  end if;
  raise notice 'OK §1: el video solo se sube, con guion, uno activo y su ruta reservada; la imagen sigue igual';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) Subir al bucket solo a la ruta reservada
-- ---------------------------------------------------------------------
begin;
update public.app_settings set value = 'false'::jsonb where key = 'admin_mfa_required';
do $$
declare
  v_admin    uuid := pg_temp.mk_admin();
  v_staff    uuid := pg_temp.mk_staff(array['marketing.view']);
  v_g        uuid := pg_temp.chosen('Subida');
  v_pub      uuid := pg_temp.chosen('Publicada después de reservar');
  v_far      uuid := pg_temp.chosen('De otro negocio');
  v_other    uuid := gen_random_uuid();
  v_r        jsonb := pg_temp.upload(v_admin, v_g);
  v_path     text := v_r->>'path';
  v_id       uuid := (v_r->>'id')::uuid;
  v_pub_path text;
  v_far_path text;
  v_bad      text;
begin
  if v_path is null then
    raise exception 'FALLA §2: no se reservó la ruta → %', v_r;
  end if;
  if not pg_temp.allowed(v_admin, v_path) then
    raise exception 'FALLA §2: el dueño no puede subir a su ruta';
  end if;
  foreach v_bad in array array[
      replace(v_path, v_id::text, gen_random_uuid()::text),
      replace(v_path, '.mp4', '.jpg'),
      gen_random_uuid()::text || substr(v_path, 37),
      'otra/' || v_path,
      v_path || '.mp4'] loop
    if pg_temp.allowed(v_admin, v_bad) then
      raise exception 'FALLA §2: se permitió subir a %', v_bad;
    end if;
  end loop;
  if pg_temp.allowed(v_staff, v_path) then
    raise exception 'FALLA §2: el personal puede subir el video';
  end if;
  -- Solo mientras la propuesta sigue elegida sin publicar: «Enviada» sí;
  -- publicada, ya no (la ruta reservada se cierra aunque el pedido espere).
  -- Lo reemplazado no se prueba aparte: el CHECK
  -- marketing_proposals_superseded_check no deja superseded_at en una
  -- propuesta aprobada o enviada.
  v_r := pg_temp.upload(v_admin, v_pub);
  v_pub_path := v_r->>'path';
  if v_pub_path is null
     or pg_temp.code(pg_temp.decide(v_admin, v_pub, 'enviada')) <> 'ok'
     or not pg_temp.allowed(v_admin, v_pub_path) then
    raise exception 'FALLA §2: una propuesta enviada no deja subir su video → %', v_r;
  end if;
  if pg_temp.code(pg_temp.decide(v_admin, v_pub, 'publicada')) <> 'ok'
     or pg_temp.allowed(v_admin, v_pub_path) then
    raise exception 'FALLA §2: se puede subir el video de una propuesta ya publicada';
  end if;
  -- El video que espera su archivo en otro negocio: su ruta no se le abre
  -- al dueño de este (current_tenant_id() sigue siendo el primer negocio).
  insert into public.tenants (id, slug, name)
  values (v_other, 'prueba-d88-' || left(v_other::text, 8), 'PRUEBA D88 otro negocio');
  if public.current_tenant_id() = v_other then
    raise exception 'FALLA §2: el negocio de prueba quedó como el actual';
  end if;
  v_r := pg_temp.upload(v_admin, v_far);
  update public.marketing_proposals set tenant_id = v_other where id = v_far;
  update public.proposal_media set tenant_id = v_other where id = (v_r->>'id')::uuid;
  v_far_path := v_other::text || '/' || v_far::text || '/' || (v_r->>'id') || '.mp4';
  if v_r->>'id' is null or pg_temp.allowed(v_admin, v_far_path) then
    raise exception 'FALLA §2: el dueño puede subir a la ruta de otro negocio → %', v_r;
  end if;
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  begin
    perform public.ai_media_upload_allowed(v_path);
    reset role;
    raise exception 'FALLA §2: anon ejecutó ai_media_upload_allowed';
  exception when insufficient_privilege then
    reset role;
  end;

  -- La policy: el dueño sube a la ruta reservada; a otra ruta, nadie.
  perform pg_temp.as_user(v_staff);
  set local role authenticated;
  begin
    insert into storage.objects (bucket_id, name) values ('marketing-media', v_path);
    reset role;
    raise exception 'FALLA §2: el personal subió el video';
  exception when insufficient_privilege then
    reset role;
  end;
  perform pg_temp.as_user(v_admin);
  set local role authenticated;
  begin
    insert into storage.objects (bucket_id, name)
    values ('marketing-media', replace(v_path, v_id::text, gen_random_uuid()::text));
    reset role;
    raise exception 'FALLA §2: el dueño subió a una ruta que no reservó la base';
  exception when insufficient_privilege then
    reset role;
  end;
  set local role authenticated;
  insert into storage.objects (bucket_id, name) values ('marketing-media', v_path);
  reset role;
  -- Cerrado (aunque no sirva), la ruta deja de admitir subidas.
  v_r := pg_temp.mark(v_admin, v_id, true);
  if pg_temp.allowed(v_admin, v_path) then
    raise exception 'FALLA §2: la ruta sigue abierta después de cerrar el pedido → %', v_r;
  end if;
  raise notice 'OK §2: el dueño sube solo a la ruta reservada de una propuesta elegida sin publicar de su negocio; el personal, otras rutas, otro negocio y anon, no';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) Cerrar la subida mirando el archivo
-- ---------------------------------------------------------------------
begin;
update public.app_settings set value = 'false'::jsonb where key = 'admin_mfa_required';
do $$
declare
  v_admin  uuid := pg_temp.mk_admin();
  v_staff  uuid := pg_temp.mk_staff(array['marketing.view']);
  v_g      uuid := pg_temp.chosen('Cierre');
  v_late   uuid := pg_temp.chosen('Publicada antes de cerrar');
  v_far    uuid := pg_temp.chosen('Cierre de otro negocio');
  v_other  uuid := gen_random_uuid();
  v_before bigint := (select coalesce(max(id), 0) from public.audit_log);
  v_r      jsonb;
  v_id     uuid;
  v_m      public.proposal_media;
  v_case   record;
begin
  -- El video de otro negocio (con su archivo ya en el almacén): el dueño de
  -- este no lo cierra ni lo toca; sigue esperando, sin ruta.
  insert into public.tenants (id, slug, name)
  values (v_other, 'prueba-d88-' || left(v_other::text, 8), 'PRUEBA D88 otro negocio');
  v_r := pg_temp.upload(v_admin, v_far);
  v_id := (v_r->>'id')::uuid;
  update public.marketing_proposals set tenant_id = v_other where id = v_far;
  update public.proposal_media set tenant_id = v_other where id = v_id;
  perform pg_temp.object(v_other::text || '/' || v_far::text || '/' || v_id::text || '.mp4',
                         'video/mp4', '1024');
  v_r := pg_temp.mark(v_admin, v_id, true);
  v_m := pg_temp.media(v_id);
  if public.current_tenant_id() = v_other or pg_temp.code(v_r) <> 'invalid_state'
     or v_m.status <> 'pedido' or v_m.storage_path is not null or v_m.finished_at is not null then
    raise exception 'FALLA §3: el dueño cerró el video de otro negocio → % / %', v_r, to_jsonb(v_m);
  end if;

  -- Sin archivo: fallido con su motivo, sin ruta ni descarte, y el cupo libre.
  v_r := pg_temp.upload(v_admin, v_g);
  v_id := (v_r->>'id')::uuid;
  if pg_temp.code(pg_temp.mark(v_staff, v_id, true)) <> 'forbidden'
     or pg_temp.code(pg_temp.call_as(v_admin, format('select public.ai_media_mark_uploaded(%L, null)', v_id))) <> 'invalid_input' then
    raise exception 'FALLA §3: el personal cerró o un dato nulo pasó';
  end if;
  v_r := pg_temp.mark(v_admin, v_id, true);
  v_m := pg_temp.media(v_id);
  if pg_temp.code(v_r) <> 'invalid_state' or v_r->>'message' not like '%no llegó%'
     or v_m.status <> 'fallido' or v_m.error_note <> v_r->>'message'
     or v_m.storage_path is not null or v_m.discarded_at is not null then
    raise exception 'FALLA §3: sin archivo → % / %', v_r, to_jsonb(v_m);
  end if;

  -- Archivos que no sirven: fallido, descartado (para la conservación) y el cupo libre.
  for v_case in select * from (values
      ('image/png'::text, '1024'::jsonb, 'MP4'::text),
      ('video/mp4', '52428801', 'MP4'),
      ('video/mp4', '"mucho"', 'MP4'),
      ('video/mp4', '0', 'MP4')) c(mime, size, word) loop
    v_r := pg_temp.upload(v_admin, v_g);
    v_id := (v_r->>'id')::uuid;
    if v_id is null then
      raise exception 'FALLA §3: el cupo no quedó libre → %', v_r;
    end if;
    perform pg_temp.object(v_r->>'path', v_case.mime, v_case.size);
    v_r := pg_temp.mark(v_admin, v_id, true);
    v_m := pg_temp.media(v_id);
    if pg_temp.code(v_r) <> 'invalid_state' or v_r->>'message' not like '%' || v_case.word || '%'
       or v_m.status <> 'fallido' or v_m.storage_path is null or v_m.discarded_at is null
       or v_m.discard_reason is null then
      raise exception 'FALLA §3: % de % → % / %', v_case.mime, v_case.size, v_r, to_jsonb(v_m);
    end if;
  end loop;
  -- Lo descartado lo borra la conservación a los 7 días.
  update public.proposal_media set discarded_at = now() - interval '8 days' where id = v_id;
  perform pg_temp.as_service();
  if not exists (select 1 from jsonb_array_elements(public.ai_media_to_remove(200)) e
                  where e->>'id' = v_id::text) then
    raise exception 'FALLA §3: el archivo que no sirvió no sale en la conservación';
  end if;

  -- Bien: listo con lo que declaró el dueño, costo 0 y la bitácora.
  v_r := pg_temp.upload(v_admin, v_g);
  v_id := (v_r->>'id')::uuid;
  perform pg_temp.object(v_r->>'path', 'video/mp4', '1024');
  v_r := pg_temp.mark(v_admin, v_id, false);
  v_m := pg_temp.media(v_id);
  if pg_temp.code(v_r) <> 'ok' or v_m.status <> 'listo' or v_m.bytes <> 1024 or v_m.mime <> 'video/mp4'
     or v_m.made_with_ai or v_m.cost_usd <> 0 or v_m.storage_path is null or v_m.finished_at is null then
    raise exception 'FALLA §3: cerrar bien → % / %', v_r, to_jsonb(v_m);
  end if;
  if not exists (select 1 from public.audit_log where id > v_before and action = 'marketing.media_uploaded'
                   and actor = v_admin and detail->>'media' = v_id::text
                   and (detail->>'made_with_ai')::boolean = false and (detail->>'bytes')::int = 1024) then
    raise exception 'FALLA §3: la bitácora no anotó la subida';
  end if;
  if pg_temp.code(pg_temp.mark(v_admin, v_id, true)) <> 'invalid_state' then
    raise exception 'FALLA §3: un video listo se volvió a cerrar';
  end if;

  -- Publicada entre la reserva y el cierre: no se usa (y queda descartado).
  v_r := pg_temp.upload(v_admin, v_late);
  v_id := (v_r->>'id')::uuid;
  perform pg_temp.object(v_r->>'path', 'video/mp4', '1024');
  update public.marketing_proposals set status = 'publicada' where id = v_late;
  v_r := pg_temp.mark(v_admin, v_id, true);
  v_m := pg_temp.media(v_id);
  if pg_temp.code(v_r) <> 'invalid_state' or v_m.status <> 'fallido' or v_m.discarded_at is null then
    raise exception 'FALLA §3: un video de una propuesta publicada se usó → % / %', v_r, to_jsonb(v_m);
  end if;
  raise notice 'OK §3: el cierre mira el archivo; lo de otro negocio no se toca; lo que no llegó o no sirve queda fallido y descartado; bien, listo a 0 USD';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) Publicar con video: la casilla y la etiqueta según lo que hay
-- ---------------------------------------------------------------------
begin;
update public.app_settings set value = 'false'::jsonb where key = 'admin_mfa_required';
do $$
declare
  c_images constant text := 'Hecho con IA: imágenes generadas a partir de la foto real del plato.';
  c_video  constant text := 'Hecho con IA: video generado con inteligencia artificial.';
  c_both   constant text := 'Hecho con IA: imágenes generadas a partir de la foto real del plato y video generado con inteligencia artificial.';
  v_admin uuid := pg_temp.mk_admin();
  v_team  uuid := pg_temp.chosen('Grabado por el equipo');
  v_ai    uuid := pg_temp.chosen('Video con IA');
  v_mix   uuid := pg_temp.chosen('Imágenes y video');
  v_id    uuid;
  v_img   uuid;
  v_r     jsonb;
begin
  -- Grabado por el equipo: la casilla sí, la etiqueta no, y ninguna línea.
  v_id := pg_temp.video(v_admin, v_team, false);
  v_r := pg_temp.decide(v_admin, v_team, 'publicada');
  if pg_temp.code(v_r) <> 'invalid_input' or v_r->>'message' not like '%video%' then
    raise exception 'FALLA §4: se publicó un video sin «se ve igual al real» → %', v_r;
  end if;
  if pg_temp.code(pg_temp.mark_real(v_admin, v_id)) <> 'ok'
     or pg_temp.code(pg_temp.decide(v_admin, v_team, 'publicada')) <> 'ok'
     or pg_temp.caption(v_team) <> 'Texto de la publicación' then
    raise exception 'FALLA §4: el video del equipo pidió la etiqueta o cambió el texto → %', pg_temp.caption(v_team);
  end if;

  -- Hecho con IA: la etiqueta y la línea del video.
  v_id := pg_temp.video(v_admin, v_ai, true);
  perform pg_temp.mark_real(v_admin, v_id);
  v_r := pg_temp.decide(v_admin, v_ai, 'publicada');
  if pg_temp.code(v_r) <> 'invalid_input' or v_r->>'message' not like '%etiqueta%' then
    raise exception 'FALLA §4: un video con IA se publicó sin la etiqueta → %', v_r;
  end if;
  perform pg_temp.label(v_admin, v_ai);
  if pg_temp.code(pg_temp.decide(v_admin, v_ai, 'publicada')) <> 'ok'
     or pg_temp.caption(v_ai) <> E'Texto de la publicación\n\n' || c_video then
    raise exception 'FALLA §4: la línea del video → %', pg_temp.caption(v_ai);
  end if;

  -- Imágenes y video con IA: sin la casilla de la imagen, el mensaje de la v3
  -- tal cual; sin la del video, el suyo; y una sola línea, la de los dos.
  v_img := pg_temp.image(v_admin, v_mix);
  v_id := pg_temp.video(v_admin, v_mix, true);
  v_r := pg_temp.decide(v_admin, v_mix, 'publicada');
  if v_r->>'message' is distinct from
     'Antes de publicar, confirma que cada imagen se ve igual al plato real (o descártala).' then
    raise exception 'FALLA §4: la imagen sin la casilla cambió de mensaje → %', v_r;
  end if;
  perform pg_temp.mark_real(v_admin, v_img);
  v_r := pg_temp.decide(v_admin, v_mix, 'publicada');
  if pg_temp.code(v_r) <> 'invalid_input' or v_r->>'message' not like '%el video se ve igual%' then
    raise exception 'FALLA §4: el video sin la casilla → %', v_r;
  end if;
  perform pg_temp.mark_real(v_admin, v_id);
  perform pg_temp.label(v_admin, v_mix);
  if pg_temp.code(pg_temp.decide(v_admin, v_mix, 'publicada')) <> 'ok'
     or pg_temp.caption(v_mix) <> E'Texto de la publicación\n\n' || c_both
     or position(c_images in pg_temp.caption(v_mix)) <> 0 then
    raise exception 'FALLA §4: la línea de imágenes y video → %', pg_temp.caption(v_mix);
  end if;
  raise notice 'OK §4: la casilla en todo medio listo; la etiqueta solo con IA; la línea dice lo que hay';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 5) ai_label_line es interna; el CHECK de lo subido
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_g uuid := pg_temp.chosen('Chequeo');
begin
  if public.ai_label_line(true, false) <> 'Hecho con IA: imágenes generadas a partir de la foto real del plato.'
     or public.ai_label_line(false, true) <> 'Hecho con IA: video generado con inteligencia artificial.'
     or public.ai_label_line(true, true) not like '%imágenes%video%'
     or public.ai_label_line(false, false) is not null
     or public.ai_label_line(null, null) is not null then
    raise exception 'FALLA §5: ai_label_line no dice lo que hay';
  end if;
  perform pg_temp.as_user(gen_random_uuid());
  set local role authenticated;
  begin
    perform public.ai_label_line(true, true);
    reset role;
    raise exception 'FALLA §5: authenticated ejecutó ai_label_line';
  exception when insufficient_privilege then
    reset role;
  end;
  begin
    insert into public.proposal_media (proposal_id, kind, scene_index, prompt, model)
    values (v_g, 'imagen', 0, 'x', 'subido');
    raise exception 'FALLA §5: se guardó una imagen «subida»';
  exception when check_violation then
    null;
  end;
  begin
    insert into public.proposal_media (proposal_id, kind, prompt, model, cost_usd)
    values (v_g, 'video', 'x', 'subido', 0.5);
    raise exception 'FALLA §5: se guardó un video subido con costo';
  exception when check_violation then
    null;
  end;
  raise notice 'OK §5: ai_label_line es interna y dice lo que hay; lo subido es video, sin costo';
end $$;
rollback;
