-- =====================================================================
-- Las imágenes con IA de una propuesta (B8.6, migración 20261026040000)
-- · pruebas como postgres (CI y npm run ci:local, docs/16 §8 y §14). Cada
-- bloque va en una transacción que se deshace. Lo que hace la API se prueba
-- con su rol (set local role authenticated) y los claims de quien llama.
--
-- 1) Pedir: solo el dueño, solo imágenes, de una propuesta elegida sin
--    publicar, con un plato con foto y una escena con prompt; hasta 3
--    activas (lo fallido y lo descartado no cuentan); queda en la bitácora.
-- 2) La Edge Function (service_role): toma el pedido una sola vez (con el
--    prompt, la foto del plato, el tamaño y la semana); lo cierra listo con
--    un archivo en la carpeta del negocio, de la propuesta y del pedido, o
--    fallido con su motivo; lo colgado más de 15 minutos pasa a fallido.
-- 3) El dueño: «se ve igual al real» solo en una imagen lista; descartar
--    con motivo (R6: se marca, no se borra); la etiqueta «Hecho con IA».
-- 4) Publicar con imágenes exige cada una confirmada (o descartada) y la
--    etiqueta; la línea «Hecho con IA» va al final del texto, una sola vez y
--    dentro de los 2200 caracteres. Sin imágenes, nada cambia.
-- 5) Quién: anon no lee ni pide (42501); el personal con marketing.view no
--    ve ni pide; nadie escribe la tabla por la API ni llama lo de la Edge
--    Function; en el bucket el dueño lee solo la carpeta de su negocio y
--    nadie sube por la API.
-- 6) La conservación: lo descartado a los 7 días y lo demás a los 90; lo ya
--    borrado no vuelve a salir y la fila se queda; el límite se respeta.
--    6b) D85 (F-345, pregunta 52; migración 20261030020000): lo publicado y
--    todo video, a los 365; lo descartado, a los 7 aunque sea de una
--    propuesta publicada.
-- 7) El despertador de la limpieza diaria (B8.8, F-124): sin nada por borrar
--    no la llama; una imagen por borrar sí; mira también los oficios y los
--    documentos de los activos.
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_admin(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
$$;
create or replace function pg_temp.as_service() returns void language sql as $$
  select set_config('request.jwt.claims', '{"role":"service_role"}', true);
$$;
create or replace function pg_temp.as_anon() returns void language sql as $$
  select set_config('request.jwt.claims', '{"role":"anon"}', true);
$$;
create or replace function pg_temp.mk_admin() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'b86-admin-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- Una persona del equipo con los permisos dados (en la sucursal principal).
create or replace function pg_temp.mk_staff(p_keys text[]) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid(); v_role uuid; k text;
begin
  insert into auth.users (id, email) values (v_id, 'b86-staff-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA B8.6', 'b86-staff-' || v_id || '@ci.test', 'active', false);
  insert into public.roles (name) values ('PRUEBA B8.6 ' || v_id) returning id into v_role;
  foreach k in array p_keys loop
    insert into public.role_permissions (role_id, permission_key) values (v_role, k);
  end loop;
  insert into public.staff_roles (user_id, role_id, branch_id)
  values (v_id, v_role, (select id from public.branches where is_default));
  return v_id;
end $$;
-- Una propuesta elegida (cada una en su semana) con su plato, con foto o
-- sin ella, y un guion de tres escenas con prompts para la 0 y la 1.
create or replace function pg_temp.chosen(
  p_title text,
  p_photo text default 'http://127.0.0.1:54321/storage/v1/object/public/menu-images/platos/b86.webp')
returns uuid language plpgsql as $$
declare
  v_cat   text := (select key from public.menu_categories order by sort_order, key limit 1);
  v_week  date := date '2023-01-02'
                  + 7 * (select count(*)::int from public.weekly_briefs where summary_3_lines = 'prueba B8.6');
  v_dish  uuid;
  v_g     uuid;
  v_r     jsonb;
begin
  insert into public.menu_items (name, category, price, image_url)
  values ('PRUEBA B8.6 ' || p_title, v_cat, 5, p_photo) returning id into v_dish;
  perform pg_temp.as_service();
  v_r := public.ai_save_week(jsonb_build_object(
    'week_start', v_week, 'status', 'listo', 'summary_3_lines', 'prueba B8.6',
    'proposals', jsonb_build_array(jsonb_build_object('title', p_title)),
    'rejected', '[]'::jsonb, 'purchases', '[]'::jsonb));
  v_g := (select id from public.marketing_proposals
           where brief_id = (v_r->>'brief_id')::uuid and title = p_title);
  if v_g is null then
    raise exception 'chosen: la semana de prueba no se guardó → %', v_r;
  end if;
  update public.marketing_proposals set status = 'aprobada', menu_item_id = v_dish where id = v_g;
  v_r := public.ai_save_script(jsonb_build_object('proposal_id', v_g,
    'scenes', '[{"from_s":0,"to_s":2,"shot":"a","on_screen":"","voice":""},{"from_s":2,"to_s":5,"shot":"b","on_screen":"","voice":""},{"from_s":5,"to_s":8,"shot":"c","on_screen":"","voice":""}]'::jsonb,
    'caption', 'Texto de la publicación', 'hashtags', '[]'::jsonb, 'duration_s', 8,
    'image_prompts', '[{"scene_index":0,"prompt":"El plato"},{"scene_index":1,"prompt":"La parrilla"}]'::jsonb,
    'video_prompt', 'Video vertical'));
  if (v_r->>'ok')::boolean is not true then
    raise exception 'chosen: el guion de prueba → %', v_r;
  end if;
  return v_g;
end $$;
-- Una sentencia que devuelve jsonb, con el rol de la API y los claims de quien llama.
create or replace function pg_temp.call_as(p_uid uuid, p_sql text) returns jsonb language plpgsql as $$
declare v_r jsonb;
begin
  perform pg_temp.as_admin(p_uid);
  set local role authenticated;
  execute p_sql into v_r;
  reset role;
  return v_r;
end $$;
create or replace function pg_temp.ask(p_uid uuid, p_g uuid, p_scene int, p_kind text default 'imagen')
returns jsonb language sql as $$
  select pg_temp.call_as(p_uid, format('select public.ai_request_media(%L, %L, %L)', p_g, p_kind, p_scene));
$$;
create or replace function pg_temp.media(p_id uuid) returns public.proposal_media language sql as $$
  select * from public.proposal_media where id = p_id;
$$;
-- El archivo donde lo deja la Edge Function: negocio/propuesta/pedido.png.
create or replace function pg_temp.good_path(p_id uuid) returns text language sql as $$
  select tenant_id::text || '/' || proposal_id::text || '/' || id::text || '.png'
    from public.proposal_media where id = p_id;
$$;
-- Una imagen lista, como la deja la Edge Function.
create or replace function pg_temp.ready(p_admin uuid, p_g uuid, p_scene int) returns uuid language plpgsql as $$
declare v_id uuid; v_r jsonb;
begin
  v_r := pg_temp.ask(p_admin, p_g, p_scene);
  v_id := (v_r->>'id')::uuid;
  if v_id is null then
    raise exception 'ready: pedir → %', v_r;
  end if;
  perform pg_temp.as_service();
  v_r := public.ai_media_context(v_id);
  v_r := public.ai_media_finish(jsonb_build_object('id', v_id, 'ok', true,
           'storage_path', pg_temp.good_path(v_id), 'mime', 'image/png', 'bytes', 100, 'cost_usd', 0.0336));
  if (v_r->>'ok')::boolean is not true then
    raise exception 'ready: cerrar → %', v_r;
  end if;
  return v_id;
end $$;
create or replace function pg_temp.decide(p_uid uuid, p_g uuid, p_decision text) returns jsonb language sql as $$
  select pg_temp.call_as(p_uid, format('select public.ai_decide_proposal(%L, %L, null)', p_g, p_decision));
$$;
create or replace function pg_temp.mark_real(p_uid uuid, p_id uuid, p_value boolean) returns jsonb language sql as $$
  select pg_temp.call_as(p_uid, format('select public.ai_media_mark_real(%L, %L)', p_id, p_value));
$$;
create or replace function pg_temp.discard(p_uid uuid, p_id uuid, p_reason text) returns jsonb language sql as $$
  select pg_temp.call_as(p_uid, format('select public.ai_discard_media(%L, %L)', p_id, p_reason));
$$;
create or replace function pg_temp.label(p_uid uuid, p_g uuid) returns jsonb language sql as $$
  select pg_temp.call_as(p_uid, format('select public.ai_confirm_label(%L)', p_g));
$$;

-- ---------------------------------------------------------------------
-- 1) Pedir una imagen
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_staff uuid := pg_temp.mk_staff(array['marketing.view']);
  v_g     uuid := pg_temp.chosen('M1');
  v_sent  uuid := pg_temp.chosen('M1 enviada');
  v_dark  uuid := pg_temp.chosen('M1 sin foto', null);
  v_blank uuid := pg_temp.chosen('M1 foto vacía', '   ');
  v_r     jsonb;
  v_m     public.proposal_media;
  v_ids   uuid[];
  v_scene int;
  v_state text;
  v_p     uuid;
begin
  v_r := pg_temp.ask(v_staff, v_g, 0);
  if v_r->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA §1: el personal pidió una imagen → %', v_r;
  end if;
  v_r := pg_temp.ask(v_admin, v_g, 0, 'video');
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §1: el video todavía no se pide → %', v_r;
  end if;
  v_r := pg_temp.ask(v_admin, v_g, null);
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §1: sin escena → %', v_r;
  end if;
  v_r := pg_temp.ask(v_admin, gen_random_uuid(), 0);
  if v_r->>'error' is distinct from 'not_found' then
    raise exception 'FALLA §1: una propuesta que no existe → %', v_r;
  end if;
  -- Una escena sin prompt (la 2) y una que no existe.
  foreach v_scene in array array[2, 7] loop
    v_r := pg_temp.ask(v_admin, v_g, v_scene);
    if v_r->>'error' is distinct from 'invalid_state' then
      raise exception 'FALLA §1: la escena % no tiene prompt → %', v_scene, v_r;
    end if;
  end loop;
  -- Un plato sin foto (o con la foto vacía) y una propuesta sin plato.
  update public.marketing_proposals set menu_item_id = null where id = v_blank;
  foreach v_p in array array[v_dark, v_blank] loop
    v_r := pg_temp.ask(v_admin, v_p, 0);
    if v_r->>'error' is distinct from 'invalid_state' or v_r->>'message' not like '%foto real del plato%' then
      raise exception 'FALLA §1: sin la foto del plato → %', v_r;
    end if;
  end loop;
  update public.menu_items set image_url = '   '
   where id = (select menu_item_id from public.marketing_proposals where id = v_dark);
  v_r := pg_temp.ask(v_admin, v_dark, 0);
  if v_r->>'error' is distinct from 'invalid_state' then
    raise exception 'FALLA §1: con la foto en blanco → %', v_r;
  end if;

  -- Pedir: queda «pedido» con el prompt de su escena y en la bitácora.
  v_r := pg_temp.ask(v_admin, v_g, 0);
  v_m := pg_temp.media((v_r->>'id')::uuid);
  if (v_r->>'ok')::boolean is not true or v_m.status <> 'pedido' or v_m.kind <> 'imagen'
     or v_m.scene_index <> 0 or v_m.prompt <> 'El plato' or v_m.requested_by <> v_admin
     or v_m.proposal_id <> v_g or v_m.tenant_id <> public.current_tenant_id() then
    raise exception 'FALLA §1: pedir una imagen → % / %', v_r, to_jsonb(v_m);
  end if;
  if not exists (select 1 from public.audit_log
                  where action = 'marketing.media_requested' and target_id = v_g::text
                    and detail->>'media' = v_m.id::text and detail->>'scene' = '0') then
    raise exception 'FALLA §1: el pedido no quedó en la bitácora';
  end if;

  -- El cupo: 3 activas; la cuarta no entra. Lo fallido y lo descartado no cuentan.
  v_ids := array[v_m.id, (pg_temp.ask(v_admin, v_g, 1)->>'id')::uuid, (pg_temp.ask(v_admin, v_g, 0)->>'id')::uuid];
  v_r := pg_temp.ask(v_admin, v_g, 1);
  if v_r->>'error' is distinct from 'quota' or array_position(v_ids, null) is not null then
    raise exception 'FALLA §1: la cuarta imagen activa → % (%)', v_r, v_ids;
  end if;
  update public.proposal_media set status = 'fallido', finished_at = now() where id = v_ids[1];
  if (pg_temp.ask(v_admin, v_g, 1)->>'ok')::boolean is not true then
    raise exception 'FALLA §1: lo fallido no deja lugar';
  end if;
  update public.proposal_media
     set status = 'listo', storage_path = 'x.png', mime = 'image/png', bytes = 1,
         discarded_at = now(), discard_reason = 'prueba'
   where id = v_ids[2];
  if (pg_temp.ask(v_admin, v_g, 1)->>'ok')::boolean is not true then
    raise exception 'FALLA §1: lo descartado no deja lugar';
  end if;
  if pg_temp.ask(v_admin, v_g, 1)->>'error' is distinct from 'quota' then
    raise exception 'FALLA §1: el cupo después de liberar dos';
  end if;

  -- Los estados: lo no elegido, lo publicado y lo descartado no piden; lo enviado sí.
  foreach v_state in array array['propuesta', 'publicada', 'descartada'] loop
    update public.marketing_proposals set status = v_state where id = v_sent;
    v_r := pg_temp.ask(v_admin, v_sent, 0);
    if v_r->>'error' is distinct from 'invalid_state' then
      raise exception 'FALLA §1: una propuesta % pidió → %', v_state, v_r;
    end if;
  end loop;
  update public.marketing_proposals set status = 'enviada' where id = v_sent;
  if (pg_temp.ask(v_admin, v_sent, 0)->>'ok')::boolean is not true then
    raise exception 'FALLA §1: una propuesta enviada a producir pide imágenes';
  end if;
  raise notice 'OK §1: solo el dueño, solo imágenes, con foto y prompt; cupo de 3 activas; bitácora';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) Lo de la Edge Function: tomar, cerrar y lo colgado
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin  uuid := pg_temp.mk_admin();
  v_g      uuid := pg_temp.chosen('M2');
  v_week   date;
  v_id     uuid;
  v_big    uuid;
  v_old    uuid;
  v_gen    uuid;
  v_new    uuid;
  v_google uuid;
  v_claude uuid;
  v_path   text;
  v_bad    jsonb;
  v_r      jsonb;
  v_m      public.proposal_media;
begin
  v_week := (select b.week_start from public.marketing_proposals mp
               join public.weekly_briefs b on b.id = mp.brief_id where mp.id = v_g);
  v_id := (pg_temp.ask(v_admin, v_g, 1)->>'id')::uuid;
  perform pg_temp.as_service();
  v_r := public.ai_media_context(v_id);
  if (v_r->>'ok')::boolean is not true or v_r->>'prompt' <> 'La parrilla' or v_r->>'scene_index' <> '1'
     or v_r->>'dish_photo_url' <> 'http://127.0.0.1:54321/storage/v1/object/public/menu-images/platos/b86.webp'
     or v_r->>'image_size' <> '1K' or (v_r->>'week_start')::date <> v_week
     or (v_r->>'proposal_id')::uuid <> v_g or (pg_temp.media(v_id)).status <> 'generando' then
    raise exception 'FALLA §2: tomar el pedido → %', v_r;
  end if;
  -- Una sola vez: dos invocaciones no generan dos veces lo mismo.
  v_r := public.ai_media_context(v_id);
  if v_r->>'error' is distinct from 'invalid_state' then
    raise exception 'FALLA §2: tomar dos veces → %', v_r;
  end if;
  -- El tamaño sale de Configuración → IA (B8.5).
  update public.app_settings set value = '"2K"'::jsonb where key = 'ai_image_size';
  v_big := (pg_temp.ask(v_admin, v_g, 0)->>'id')::uuid;
  perform pg_temp.as_service();
  if public.ai_media_context(v_big)->>'image_size' is distinct from '2K' then
    raise exception 'FALLA §2: el tamaño 2K de la configuración';
  end if;

  -- Cerrar listo: el archivo, en su carpeta, con su nombre, su tipo y su peso.
  insert into public.ai_runs (week_start, step, model, status, provider)
  values (v_week, 'imagen', 'gemini-nano-banana-2.1', 'ok', 'google') returning id into v_google;
  insert into public.ai_runs (week_start, step, model, status)
  values (v_week, 'guion', 'claude-opus-5-5', 'ok') returning id into v_claude;
  v_path := pg_temp.good_path(v_id);
  for v_bad in select * from jsonb_array_elements(jsonb_build_array(
      jsonb_build_object('storage_path', replace(v_path, public.current_tenant_id()::text, gen_random_uuid()::text)),
      jsonb_build_object('storage_path', replace(v_path, v_g::text, gen_random_uuid()::text)),
      jsonb_build_object('storage_path', replace(v_path, v_id::text, gen_random_uuid()::text)),
      jsonb_build_object('storage_path', replace(v_path, '.png', '.gif')),
      jsonb_build_object('storage_path', v_path || '/../otro.png'),
      jsonb_build_object('storage_path', 'otro/' || v_path),
      jsonb_build_object('storage_path', null),
      jsonb_build_object('mime', null),
      jsonb_build_object('mime', 'image/gif'),
      jsonb_build_object('bytes', null),
      jsonb_build_object('bytes', 0),
      jsonb_build_object('bytes', 52428801),
      jsonb_build_object('cost_usd', '0.03'),
      jsonb_build_object('cost_usd', -1),
      jsonb_build_object('ok', 'true'),
      jsonb_build_object('id', 'no-es-uuid')))
  loop
    v_r := public.ai_media_finish(jsonb_build_object('id', v_id, 'ok', true, 'storage_path', v_path,
             'mime', 'image/png', 'bytes', 1234, 'cost_usd', 0.0336, 'model', 'gemini-nano-banana-2.1',
             'run_id', v_google) || v_bad);
    if v_r->>'error' is distinct from 'invalid_input' then
      raise exception 'FALLA §2: cerrar con % debía ser invalid_input → %', v_bad, v_r;
    end if;
  end loop;
  v_r := public.ai_media_finish(jsonb_build_object('id', v_id, 'ok', true, 'storage_path', v_path,
           'mime', 'image/png', 'bytes', 1234, 'cost_usd', 0.03361, 'model', 'gemini-nano-banana-2.1',
           'run_id', v_google));
  v_m := pg_temp.media(v_id);
  if (v_r->>'ok')::boolean is not true or v_m.status <> 'listo' or v_m.storage_path <> v_path
     or v_m.mime <> 'image/png' or v_m.bytes <> 1234 or v_m.cost_usd <> 0.0337 or v_m.run_id <> v_google
     or v_m.model <> 'gemini-nano-banana-2.1' or v_m.finished_at is null or v_m.error_note is not null then
    raise exception 'FALLA §2: cerrar listo → % / %', v_r, to_jsonb(v_m);
  end if;
  v_r := public.ai_media_finish(jsonb_build_object('id', v_id, 'ok', false, 'cost_usd', 0));
  if v_r->>'error' is distinct from 'not_found' or (pg_temp.media(v_id)).status <> 'listo' then
    raise exception 'FALLA §2: cerrar dos veces pisó la imagen → %', v_r;
  end if;

  -- Fallido, con su motivo (o el de siempre); una corrida de Claude no se cuelga de una imagen.
  v_r := public.ai_media_finish(jsonb_build_object('id', v_big, 'ok', false, 'cost_usd', 0.001,
           'note', ' Google no devolvió una imagen (filtro de contenido). ', 'run_id', v_claude));
  v_m := pg_temp.media(v_big);
  if (v_r->>'status') is distinct from 'fallido' or v_m.status <> 'fallido' or v_m.run_id is not null
     or v_m.error_note <> 'Google no devolvió una imagen (filtro de contenido).'
     or v_m.storage_path is not null or v_m.cost_usd <> 0.001 then
    raise exception 'FALLA §2: cerrar fallido → % / %', v_r, to_jsonb(v_m);
  end if;
  v_old := (pg_temp.ask(v_admin, v_g, 0)->>'id')::uuid;
  perform pg_temp.as_service();
  perform public.ai_media_context(v_old);
  perform public.ai_media_finish(jsonb_build_object('id', v_old, 'ok', false, 'cost_usd', 0));
  if (pg_temp.media(v_old)).error_note is distinct from 'La imagen no se pudo generar.' then
    raise exception 'FALLA §2: el motivo de siempre';
  end if;

  -- Lo colgado más de 15 minutos (pedido o generando) pasa a fallido; lo reciente sigue.
  v_old := (pg_temp.ask(v_admin, v_g, 0)->>'id')::uuid;
  v_gen := (pg_temp.ask(v_admin, v_g, 1)->>'id')::uuid;
  perform pg_temp.as_service();
  perform public.ai_media_context(v_gen);
  update public.proposal_media set created_at = now() - interval '16 minutes' where id in (v_old, v_gen);
  if public.ai_media_fail_stale() <> 2 or (pg_temp.media(v_old)).status <> 'fallido'
     or (pg_temp.media(v_gen)).status <> 'fallido' or (pg_temp.media(v_gen)).error_note not like 'Se cortó%' then
    raise exception 'FALLA §2: lo colgado pasa a fallido';
  end if;
  v_new := (pg_temp.ask(v_admin, v_g, 0)->>'id')::uuid;
  perform pg_temp.as_service();
  if public.ai_media_fail_stale() <> 0 or (pg_temp.media(v_new)).status <> 'pedido' then
    raise exception 'FALLA §2: lo reciente no está colgado';
  end if;
  raise notice 'OK §2: se toma una vez; listo solo en su carpeta, con su tipo y su peso; fallido con motivo; lo colgado cae';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) Lo del dueño: «se ve igual al real», descartar y la etiqueta
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin  uuid := pg_temp.mk_admin();
  v_staff  uuid := pg_temp.mk_staff(array['marketing.view']);
  v_g      uuid := pg_temp.chosen('M3');
  v_ready  uuid;
  v_wait   uuid;
  v_r      jsonb;
  v_m      public.proposal_media;
  v_reason text;
begin
  v_ready := pg_temp.ready(v_admin, v_g, 0);
  v_wait := (pg_temp.ask(v_admin, v_g, 1)->>'id')::uuid;
  if pg_temp.mark_real(v_staff, v_ready, true)->>'error' is distinct from 'forbidden'
     or pg_temp.discard(v_staff, v_ready, 'no sirve')->>'error' is distinct from 'forbidden'
     or pg_temp.label(v_staff, v_g)->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA §3: el personal confirmó, descartó o puso la etiqueta';
  end if;

  -- «Se ve igual al real»: solo en una imagen lista; se puede quitar.
  if pg_temp.mark_real(v_admin, v_wait, true)->>'error' is distinct from 'invalid_state'
     or pg_temp.mark_real(v_admin, v_ready, null)->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §3: confirmar lo que no está listo o sin valor';
  end if;
  v_r := pg_temp.mark_real(v_admin, v_ready, true);
  v_m := pg_temp.media(v_ready);
  if (v_r->>'ok')::boolean is not true or not v_m.looks_real or v_m.looks_real_by <> v_admin
     or v_m.looks_real_at is null
     or not exists (select 1 from public.audit_log where action = 'marketing.media_confirmed'
                     and target_id = v_g::text and detail->>'media' = v_ready::text) then
    raise exception 'FALLA §3: confirmar que se ve igual → % / %', v_r, to_jsonb(v_m);
  end if;
  perform pg_temp.mark_real(v_admin, v_ready, false);
  v_m := pg_temp.media(v_ready);
  if v_m.looks_real or v_m.looks_real_by is not null or v_m.looks_real_at is not null then
    raise exception 'FALLA §3: quitar la confirmación → %', to_jsonb(v_m);
  end if;

  -- Descartar: con motivo de 3 a 300; solo lo terminado; queda marcado (R6).
  foreach v_reason in array array[null, '', '  ', 'no', repeat('x', 301)] loop
    if pg_temp.discard(v_admin, v_ready, v_reason)->>'error' is distinct from 'invalid_input' then
      raise exception 'FALLA §3: descartar con el motivo «%»', v_reason;
    end if;
  end loop;
  if pg_temp.discard(v_admin, v_wait, 'todavía no sale')->>'error' is distinct from 'invalid_state' then
    raise exception 'FALLA §3: descartar lo que se está pidiendo';
  end if;
  perform pg_temp.mark_real(v_admin, v_ready, true);
  v_r := pg_temp.discard(v_admin, v_ready, ' El plato salió de otro color ');
  v_m := pg_temp.media(v_ready);
  if (v_r->>'ok')::boolean is not true or v_m.discarded_at is null or v_m.discarded_by <> v_admin
     or v_m.discard_reason <> 'El plato salió de otro color' or v_m.looks_real
     or v_m.storage_path is null or v_m.status <> 'listo'
     or not exists (select 1 from public.audit_log where action = 'marketing.media_discarded'
                     and target_id = v_g::text and detail->>'reason' = 'El plato salió de otro color') then
    raise exception 'FALLA §3: descartar → % / %', v_r, to_jsonb(v_m);
  end if;
  if pg_temp.mark_real(v_admin, v_ready, true)->>'error' is distinct from 'invalid_state'
     or pg_temp.discard(v_admin, v_ready, 'otra vez')->>'error' is distinct from 'invalid_state' then
    raise exception 'FALLA §3: lo descartado se volvió a tocar';
  end if;
  -- Lo fallido también se descarta (para limpiar la lista).
  perform pg_temp.as_service();
  perform public.ai_media_context(v_wait);
  perform public.ai_media_finish(jsonb_build_object('id', v_wait, 'ok', false, 'cost_usd', 0));
  if (pg_temp.discard(v_admin, v_wait, 'No salió')->>'ok')::boolean is not true then
    raise exception 'FALLA §3: descartar lo fallido';
  end if;

  -- La etiqueta: solo en una propuesta elegida sin publicar.
  update public.marketing_proposals set status = 'propuesta' where id = v_g;
  if pg_temp.label(v_admin, v_g)->>'error' is distinct from 'invalid_state'
     or pg_temp.label(v_admin, gen_random_uuid())->>'error' is distinct from 'not_found' then
    raise exception 'FALLA §3: la etiqueta de lo no elegido o de lo que no existe';
  end if;
  update public.marketing_proposals set status = 'aprobada' where id = v_g;
  v_r := pg_temp.label(v_admin, v_g);
  if (v_r->>'ok')::boolean is not true
     or not (select ai_label_confirmed from public.marketing_proposals where id = v_g)
     or not exists (select 1 from public.audit_log where action = 'marketing.label_confirmed'
                     and target_id = v_g::text) then
    raise exception 'FALLA §3: confirmar la etiqueta → %', v_r;
  end if;
  raise notice 'OK §3: se confirma lo listo; se descarta con motivo y queda marcado; la etiqueta antes de publicar';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) Publicar con imágenes
-- ---------------------------------------------------------------------
begin;
do $$
declare
  c_label constant text := 'Hecho con IA: imágenes generadas a partir de la foto real del plato.';
  v_admin uuid := pg_temp.mk_admin();
  v_g     uuid := pg_temp.chosen('M4');
  v_plain uuid := pg_temp.chosen('M4 sin imágenes');
  v_gone  uuid := pg_temp.chosen('M4 descartada');
  v_long  uuid := pg_temp.chosen('M4 larga');
  v_twice uuid := pg_temp.chosen('M4 con la línea');
  v_a     uuid;
  v_b     uuid;
  v_x     uuid;
  v_r     jsonb;
  v_text  text;
begin
  v_a := pg_temp.ready(v_admin, v_g, 0);
  v_b := pg_temp.ready(v_admin, v_g, 1);
  perform pg_temp.decide(v_admin, v_g, 'enviada');
  v_r := pg_temp.decide(v_admin, v_g, 'publicada');
  if v_r->>'error' is distinct from 'invalid_input' or v_r->>'message' not like '%igual al plato real%' then
    raise exception 'FALLA §4: publicar sin confirmar las imágenes → %', v_r;
  end if;
  perform pg_temp.mark_real(v_admin, v_a, true);
  if pg_temp.decide(v_admin, v_g, 'publicada')->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §4: publicar con una imagen sin confirmar';
  end if;
  -- Descartar la que no salió bien también sirve; falta la etiqueta.
  perform pg_temp.discard(v_admin, v_b, 'No se parece al plato');
  v_r := pg_temp.decide(v_admin, v_g, 'publicada');
  if v_r->>'error' is distinct from 'invalid_input' or v_r->>'message' not like '%etiqueta%' then
    raise exception 'FALLA §4: publicar sin la etiqueta → %', v_r;
  end if;
  perform pg_temp.label(v_admin, v_g);
  v_r := pg_temp.decide(v_admin, v_g, 'publicada');
  v_text := (select caption from public.proposal_scripts where proposal_id = v_g);
  if (v_r->>'ok')::boolean is not true or v_text <> 'Texto de la publicación' || E'\n\n' || c_label
     or (select status from public.marketing_proposals where id = v_g) <> 'publicada' then
    raise exception 'FALLA §4: publicar con imágenes → % / %', v_r, v_text;
  end if;
  -- Ya publicada: las imágenes, la etiqueta y los pedidos quedan como estaban.
  if pg_temp.mark_real(v_admin, v_a, false)->>'error' is distinct from 'invalid_state'
     or pg_temp.discard(v_admin, v_a, 'ya es tarde')->>'error' is distinct from 'invalid_state'
     or pg_temp.label(v_admin, v_g)->>'error' is distinct from 'invalid_state'
     or pg_temp.ask(v_admin, v_g, 0)->>'error' is distinct from 'invalid_state' then
    raise exception 'FALLA §4: se tocó lo publicado';
  end if;

  -- Sin imágenes (o con todas descartadas) se publica como siempre, sin la línea.
  v_x := pg_temp.ready(v_admin, v_gone, 0);
  perform pg_temp.discard(v_admin, v_x, 'No sirve');
  if (pg_temp.decide(v_admin, v_plain, 'publicada')->>'ok')::boolean is not true
     or (pg_temp.decide(v_admin, v_gone, 'publicada')->>'ok')::boolean is not true
     or exists (select 1 from public.proposal_scripts
                 where proposal_id in (v_plain, v_gone) and caption <> 'Texto de la publicación') then
    raise exception 'FALLA §4: publicar sin imágenes cambió algo';
  end if;

  -- Con 2200 caracteres, la línea entra recortando el texto; si ya está, no se repite.
  v_x := pg_temp.ready(v_admin, v_long, 0);
  perform pg_temp.mark_real(v_admin, v_x, true);
  perform pg_temp.label(v_admin, v_long);
  update public.proposal_scripts set caption = repeat('x', 2200) where proposal_id = v_long;
  v_r := pg_temp.decide(v_admin, v_long, 'publicada');
  v_text := (select caption from public.proposal_scripts where proposal_id = v_long);
  if (v_r->>'ok')::boolean is not true or char_length(v_text) <> 2200 or right(v_text, char_length(c_label)) <> c_label then
    raise exception 'FALLA §4: la línea con el texto lleno → % (% caracteres)', v_r, char_length(v_text);
  end if;
  v_x := pg_temp.ready(v_admin, v_twice, 0);
  perform pg_temp.mark_real(v_admin, v_x, true);
  perform pg_temp.label(v_admin, v_twice);
  update public.proposal_scripts set caption = 'Hola' || E'\n\n' || c_label where proposal_id = v_twice;
  perform pg_temp.decide(v_admin, v_twice, 'publicada');
  if (select caption from public.proposal_scripts where proposal_id = v_twice) <> 'Hola' || E'\n\n' || c_label then
    raise exception 'FALLA §4: la línea se repitió';
  end if;
  raise notice 'OK §4: publicar con imágenes pide cada una confirmada y la etiqueta; la línea va una vez y entra';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 5) Quién
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin  uuid := pg_temp.mk_admin();
  v_staff  uuid := pg_temp.mk_staff(array['marketing.view']);
  v_g      uuid := pg_temp.chosen('M5');
  v_id     uuid;
  v_mine   text;
  v_theirs text;
  v_call   text;
  v_n      int;
begin
  v_id := pg_temp.ready(v_admin, v_g, 0);
  for v_call in select unnest(array[
      'select count(*) from public.proposal_media',
      format('select public.ai_request_media(%L, ''imagen'', 0)', v_g),
      format('select public.ai_media_mark_real(%L, true)', v_id),
      format('select public.ai_discard_media(%L, ''no sirve'')', v_id),
      format('select public.ai_confirm_label(%L)', v_g)]) loop
    perform pg_temp.as_anon();
    set local role anon;
    begin
      execute v_call;
      reset role;
      raise exception 'FALLA §5: anon pudo %', v_call;
    exception when insufficient_privilege then
      reset role;
    end;
  end loop;

  -- El personal con marketing.view no ve los medios; el dueño sí.
  perform pg_temp.as_admin(v_staff);
  set local role authenticated;
  v_n := (select count(*) from public.proposal_media);
  reset role;
  if v_n <> 0 then
    raise exception 'FALLA §5: el personal ve % medios', v_n;
  end if;
  perform pg_temp.as_admin(v_admin);
  set local role authenticated;
  v_n := (select count(*) from public.proposal_media where id = v_id);
  reset role;
  if v_n <> 1 then
    raise exception 'FALLA §5: el dueño no ve su imagen';
  end if;

  -- Nadie escribe la tabla por la API ni llama lo de la Edge Function.
  for v_call in select unnest(array[
      format('insert into public.proposal_media (proposal_id, kind, scene_index, prompt) values (%L, ''imagen'', 0, ''x'')', v_g),
      'update public.proposal_media set looks_real = true',
      'delete from public.proposal_media',
      format('select public.ai_media_context(%L)', v_id),
      format('select public.ai_media_finish(%L)', jsonb_build_object('id', v_id, 'ok', false)),
      'select public.ai_media_fail_stale()',
      'select public.ai_media_to_remove(10)',
      format('select public.ai_media_mark_removed(array[%L]::uuid[])', v_id),
      format('select public.ai_media_editable(%L)', v_id)]) loop
    perform pg_temp.as_admin(v_admin);
    set local role authenticated;
    begin
      execute v_call;
      reset role;
      raise exception 'FALLA §5: el dueño pudo %', v_call;
    exception when insufficient_privilege then
      reset role;
    end;
  end loop;

  -- El bucket: privado; el dueño lee solo la carpeta de su negocio; el personal, nada; nadie sube por la API.
  if not exists (select 1 from storage.buckets where id = 'marketing-media' and not public
                  and file_size_limit = 52428800 and 'video/mp4' = any (allowed_mime_types)) then
    raise exception 'FALLA §5: el bucket marketing-media';
  end if;
  v_mine := pg_temp.good_path(v_id);
  v_theirs := gen_random_uuid()::text || '/' || v_g::text || '/' || v_id::text || '.png';
  insert into storage.objects (bucket_id, name) values ('marketing-media', v_mine), ('marketing-media', v_theirs);
  perform pg_temp.as_admin(v_admin);
  set local role authenticated;
  v_n := (select count(*) from storage.objects where bucket_id = 'marketing-media' and name in (v_mine, v_theirs));
  reset role;
  if v_n <> 1 then
    raise exception 'FALLA §5: el dueño ve % archivos (debía ver solo el de su negocio)', v_n;
  end if;
  perform pg_temp.as_admin(v_staff);
  set local role authenticated;
  v_n := (select count(*) from storage.objects where bucket_id = 'marketing-media' and name in (v_mine, v_theirs));
  reset role;
  if v_n <> 0 then
    raise exception 'FALLA §5: el personal ve % archivos del bucket', v_n;
  end if;
  perform pg_temp.as_admin(v_admin);
  set local role authenticated;
  begin
    insert into storage.objects (bucket_id, name)
    values ('marketing-media', public.current_tenant_id()::text || '/' || v_g::text || '/' || gen_random_uuid()::text || '.png');
    reset role;
    raise exception 'FALLA §5: el dueño subió al bucket por la API';
  exception when insufficient_privilege then
    reset role;
  end;
  raise notice 'OK §5: anon no (42501); el personal no ve; nadie escribe por la API; el bucket, por negocio y sin subidas';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 6) La conservación
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin   uuid := pg_temp.mk_admin();
  v_g       uuid := pg_temp.chosen('M6');
  v_gone    uuid;
  v_old     uuid;
  v_recent  uuid;
  v_fresh   uuid;
  v_removed uuid;
  v_list    jsonb;
  v_ids     uuid[];
begin
  insert into public.proposal_media (proposal_id, kind, scene_index, prompt, status, storage_path, mime, bytes,
                                     created_at, discarded_at, discard_reason)
  values (v_g, 'imagen', 0, 'a', 'listo', 'c/a.png', 'image/png', 1, now() - interval '10 days',
          now() - interval '8 days', 'vieja')
  returning id into v_gone;
  insert into public.proposal_media (proposal_id, kind, scene_index, prompt, status, storage_path, mime, bytes, created_at)
  values (v_g, 'imagen', 0, 'b', 'listo', 'c/b.png', 'image/png', 1, now() - interval '91 days')
  returning id into v_old;
  insert into public.proposal_media (proposal_id, kind, scene_index, prompt, status, storage_path, mime, bytes, created_at)
  values (v_g, 'imagen', 0, 'c', 'listo', 'c/c.png', 'image/png', 1, now() - interval '30 days')
  returning id into v_recent;
  insert into public.proposal_media (proposal_id, kind, scene_index, prompt, status, storage_path, mime, bytes,
                                     created_at, discarded_at, discard_reason)
  values (v_g, 'imagen', 0, 'd', 'listo', 'c/d.png', 'image/png', 1, now() - interval '3 days',
          now() - interval '2 days', 'reciente')
  returning id into v_fresh;
  insert into public.proposal_media (proposal_id, kind, scene_index, prompt, status, storage_path, mime, bytes,
                                     created_at, file_removed_at)
  values (v_g, 'imagen', 0, 'e', 'listo', 'c/e.png', 'image/png', 1, now() - interval '100 days',
          now() - interval '1 day')
  returning id into v_removed;

  perform pg_temp.as_service();
  v_list := public.ai_media_to_remove(50);
  v_ids := array(select (e->>'id')::uuid from jsonb_array_elements(v_list) e);
  if not (v_ids @> array[v_gone, v_old]) or v_ids && array[v_recent, v_fresh, v_removed]
     or not exists (select 1 from jsonb_array_elements(v_list) e
                     where e->>'id' = v_old::text and e->>'path' = 'c/b.png') then
    raise exception 'FALLA §6: lo que se borra → %', v_list;
  end if;
  if jsonb_array_length(public.ai_media_to_remove(0)) <> 1
     or (public.ai_media_to_remove(1)->0->>'id')::uuid <> v_old then
    raise exception 'FALLA §6: el límite y el orden (lo más viejo primero)';
  end if;
  if public.ai_media_mark_removed(array[v_gone, v_old]) <> 2 or public.ai_media_mark_removed(array[v_old]) <> 0 then
    raise exception 'FALLA §6: anotar lo borrado';
  end if;
  if exists (select 1 from jsonb_array_elements(public.ai_media_to_remove(50)) e
              where (e->>'id')::uuid in (v_gone, v_old))
     or (select count(*) from public.proposal_media
          where id in (v_gone, v_old) and file_removed_at is not null) <> 2 then
    raise exception 'FALLA §6: lo borrado volvió a salir o se perdió la fila';
  end if;
  raise notice 'OK §6: descartado a los 7 días, lo demás a los 90; lo borrado no vuelve; la fila se queda';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 6b) Lo publicado y el video se conservan 365 días (D85, F-345)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin    uuid := pg_temp.mk_admin();
  v_pub      uuid := pg_temp.chosen('M6b publicada');
  v_open     uuid := pg_temp.chosen('M6b elegida');
  v_pub_100  uuid;
  v_pub_366  uuid;
  v_pub_gone uuid;
  v_vid_100  uuid;
  v_vid_366  uuid;
  v_img_91   uuid;
  v_ids      uuid[];
begin
  update public.marketing_proposals set status = 'publicada', published_at = now() where id = v_pub;
  -- Una imagen publicada de 100 días se queda; la de 366 se va.
  insert into public.proposal_media (proposal_id, kind, scene_index, prompt, status, storage_path, mime, bytes, created_at)
  values (v_pub, 'imagen', 0, 'a', 'listo', 'c/pub-100.png', 'image/png', 1, now() - interval '100 days')
  returning id into v_pub_100;
  insert into public.proposal_media (proposal_id, kind, scene_index, prompt, status, storage_path, mime, bytes, created_at)
  values (v_pub, 'imagen', 0, 'b', 'listo', 'c/pub-366.png', 'image/png', 1, now() - interval '366 days')
  returning id into v_pub_366;
  -- Lo descartado de una propuesta publicada sigue a los 7 días del descarte.
  insert into public.proposal_media (proposal_id, kind, scene_index, prompt, status, storage_path, mime, bytes,
                                     created_at, discarded_at, discard_reason)
  values (v_pub, 'imagen', 0, 'c', 'listo', 'c/pub-gone.png', 'image/png', 1, now() - interval '20 days',
          now() - interval '8 days', 'no sirve')
  returning id into v_pub_gone;
  -- Un video de una propuesta sin publicar: 100 días se queda; 366 se va.
  insert into public.proposal_media (proposal_id, kind, prompt, status, storage_path, mime, bytes, created_at)
  values (v_open, 'video', 'v', 'listo', 'c/vid-100.mp4', 'video/mp4', 1, now() - interval '100 days')
  returning id into v_vid_100;
  insert into public.proposal_media (proposal_id, kind, prompt, status, storage_path, mime, bytes, created_at)
  values (v_open, 'video', 'v', 'listo', 'c/vid-366.mp4', 'video/mp4', 1, now() - interval '366 days')
  returning id into v_vid_366;
  -- Y una imagen sin publicar de 91 días, como antes, se va.
  insert into public.proposal_media (proposal_id, kind, scene_index, prompt, status, storage_path, mime, bytes, created_at)
  values (v_open, 'imagen', 0, 'd', 'listo', 'c/img-91.png', 'image/png', 1, now() - interval '91 days')
  returning id into v_img_91;

  perform pg_temp.as_service();
  v_ids := array(select (e->>'id')::uuid from jsonb_array_elements(public.ai_media_to_remove(200)) e);
  if not (v_ids @> array[v_pub_366, v_pub_gone, v_vid_366, v_img_91])
     or v_ids && array[v_pub_100, v_vid_100] then
    raise exception 'FALLA §6b: lo que se borra (publicada 100 %, 366 %; descartada %; video 100 %, 366 %; imagen 91 %)',
      v_pub_100 = any (v_ids), v_pub_366 = any (v_ids), v_pub_gone = any (v_ids),
      v_vid_100 = any (v_ids), v_vid_366 = any (v_ids), v_img_91 = any (v_ids);
  end if;
  raise notice 'OK §6b: lo publicado y el video, 365 días; lo descartado, 7 aunque esté publicada';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 7) La limpieza diaria se despierta por las imágenes (B8.8, migración
--    20261026050000) y por los oficios y los documentos de los activos (F-124)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin  uuid := pg_temp.mk_admin();
  v_g      uuid := pg_temp.chosen('M7');
  v_before bigint;
  v_def    text := pg_get_functiondef('public.jobs_dispatch(text)'::regprocedure);
begin
  -- Lo que la función borra lo mira también el despertador (sin esto, esos
  -- archivos esperaban para siempre si no había nada más por borrar).
  if position('asset_documents_to_remove(1)' in v_def) = 0
     or position('authority_files_to_remove(1)' in v_def) = 0
     or position('ai_media_to_remove(1)' in v_def) = 0 then
    raise exception 'FALLA §7: jobs_dispatch no mira todo lo que borra receipt-cleanup';
  end if;
  if to_regclass('net.http_request_queue') is null then
    raise notice 'OMITIDO §7 (despertar): sin pg_net en esta base';
    return;
  end if;
  if not exists (select 1 from vault.secrets where name = 'jobs_base_url') then
    perform vault.create_secret('http://kong:8000/functions/v1', 'jobs_base_url');
  end if;
  if not exists (select 1 from vault.secrets where name = 'jobs_dispatch_token') then
    perform vault.create_secret('token-de-prueba-b88', 'jobs_dispatch_token');
  end if;
  -- Lo demás por borrar, como ya borrado (en esta transacción, sin
  -- disparadores): así solo la imagen puede despertar la limpieza.
  set local session_replication_role = replica;
  update public.receipt_cleanup_queue set processed_at = now() where processed_at is null;
  update public.employee_documents set file_removed_at = now() where file_removed_at is null;
  update public.compliance_receipts set file_removed_at = now() where file_removed_at is null;
  update public.asset_documents set file_removed_at = now() where file_removed_at is null;
  update public.authority_requests set file_removed_at = now() where file_removed_at is null;
  update public.proposal_media set file_removed_at = now() where file_removed_at is null;
  set local session_replication_role = origin;
  if jsonb_array_length(public.invoices_expired(1)) > 0 then
    raise notice 'OMITIDO §7 (despertar): hay facturas vencidas por borrar';
    return;
  end if;
  select count(*) into v_before from net.http_request_queue;
  perform public.jobs_dispatch('receipt-cleanup');
  if (select count(*) from net.http_request_queue) <> v_before then
    raise exception 'FALLA §7: sin nada por borrar, la limpieza no se despierta';
  end if;
  insert into public.proposal_media (proposal_id, kind, scene_index, prompt, status, storage_path, mime, bytes,
                                     created_at, discarded_at, discard_reason)
  values (v_g, 'imagen', 0, 'a', 'listo', 'c/a.png', 'image/png', 1, now() - interval '10 days',
          now() - interval '8 days', 'vieja');
  perform public.jobs_dispatch('receipt-cleanup');
  if (select count(*) from net.http_request_queue) <> v_before + 1
     or (select url from net.http_request_queue order by id desc limit 1) not like '%/receipt-cleanup' then
    raise exception 'FALLA §7: una imagen por borrar despierta la limpieza diaria';
  end if;
  raise notice 'OK §7: el despertador mira las imágenes, los oficios y los documentos de los activos';
end $$;
rollback;
