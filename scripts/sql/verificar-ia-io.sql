-- =====================================================================
-- Nada de lo que escribe la IA se pierde (D85; F-343, F-345; migración
-- 20261030020000) · pruebas como postgres (CI y npm run ci:local, docs/16
-- §8 y §10). Cada bloque va en una transacción que se deshace. Lo que hace
-- la API se prueba con su rol (set local role) y los claims de quien llama.
--
-- 1) ai_save_run_io: solo service_role la ejecuta (anon y el dueño, 42501);
--    valida antes de convertir (lo que no es un objeto, una corrida que no
--    es un uuid, lo enviado que no es un objeto, lo recibido que no es un
--    objeto ni vacío, más de 1 MB por lado); solo una corrida del negocio
--    ya anotada (otra, la de otro negocio o una reserva, not_found); una
--    segunda copia de la misma corrida no duplica ni pisa la primera.
-- 2) Quién lee: el dueño ve las copias de su negocio; el personal con
--    marketing.view, ninguna; anon, 42501; nadie escribe la tabla por la
--    API (42501).
-- 3) La conservación: 180 días desde que se guarda; lo vencido ya no lo ve
--    el dueño y el siguiente guardado lo borra; si se borra la corrida, su
--    copia también.
-- 4) Sin datos personales: un correo en lo enviado o en lo recibido (en
--    cualquier nivel) no se guarda; un usuario de red («@cuenta.ec» al
--    principio de un texto) sí.
-- 5) Las columnas nuevas: ai_save_week guarda la nota de calidad (y
--    rechaza 601 caracteres o algo que no es texto); ai_insert_proposal
--    guarda el pilar, el CTA, la razón, la métrica, las redes (solo las de
--    la lista, sin repetidos y en su orden) y el texto listo; la versión 1
--    los trae; ai_proposal_context los da al guion y a la variante; la
--    variante también los guarda; ai_edit_proposal acepta «historia» y el
--    texto hasta 2 200 (2 201 no), deja versión y bitácora.
-- 6) ai_media_context anota la foto del plato con que se pidió la imagen, y
--    la conserva aunque después cambie la del plato.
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
  insert into auth.users (id, email) values (v_id, 'd85-admin-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- Una persona del equipo con los permisos dados (en la sucursal principal).
create or replace function pg_temp.mk_staff(p_keys text[]) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid(); v_role uuid; k text;
begin
  insert into auth.users (id, email) values (v_id, 'd85-staff-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA D85', 'd85-staff-' || v_id || '@ci.test', 'active', false);
  insert into public.roles (name) values ('PRUEBA D85 ' || v_id) returning id into v_role;
  foreach k in array p_keys loop
    insert into public.role_permissions (role_id, permission_key) values (v_role, k);
  end loop;
  insert into public.staff_roles (user_id, role_id, branch_id)
  values (v_id, v_role, (select id from public.branches where is_default));
  return v_id;
end $$;
-- Una corrida de la IA, ya anotada (o en reserva), en una semana de prueba.
create or replace function pg_temp.run(p_status text default 'ok', p_week date default '2023-02-06')
returns uuid language sql as $$
  insert into public.ai_runs (week_start, step, model, status, reserved_by)
  values (p_week, 'resumen', 'claude-opus-5-5', p_status,
          case when p_status = 'reserva' then 'service_role' end)
  returning id;
$$;
-- ai_save_run_io como la Edge Function (service_role).
create or replace function pg_temp.save(p jsonb) returns jsonb language plpgsql as $$
declare v_r jsonb;
begin
  perform pg_temp.as_service();
  set local role service_role;
  v_r := public.ai_save_run_io(p);
  reset role;
  return v_r;
end $$;
-- Una copia válida de una corrida.
create or replace function pg_temp.io(p_run uuid) returns jsonb language sql as $$
  select jsonb_build_object('run_id', p_run,
    'payload', jsonb_build_object('step', 'resumen', 'model', 'claude-opus-5-5', 'effort', 'low',
                                  'max_tokens', 10000, 'tool', 'entregar_resumen_semanal',
                                  'system_chars', 1234, 'prompt', 'Tablero de la semana (JSON)…'),
    'response', jsonb_build_object('model', 'claude-opus-5-5', 'outcome', 'tool',
                                   'input', jsonb_build_object('summary_3_lines', jsonb_build_array('a', 'b', 'c'))));
$$;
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
-- Una semana con sus propuestas, guardada como la Edge Function (service_role).
create or replace function pg_temp.week(p_week date, p_proposals jsonb, p_extra jsonb default '{}')
returns jsonb language plpgsql as $$
begin
  perform pg_temp.as_service();
  return public.ai_save_week(jsonb_build_object(
    'week_start', p_week, 'status', 'listo', 'summary_3_lines', 'prueba D85',
    'proposals', p_proposals, 'rejected', '[]'::jsonb, 'purchases', '[]'::jsonb) || p_extra);
end $$;
create or replace function pg_temp.pid(p_brief uuid, p_title text) returns uuid language sql as $$
  select id from public.marketing_proposals where brief_id = p_brief and title = p_title;
$$;

-- ---------------------------------------------------------------------
-- 1) ai_save_run_io: quién la ejecuta y qué acepta
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_ok    uuid := pg_temp.run();
  v_hold  uuid := pg_temp.run('reserva');
  v_other uuid;
  v_tenant uuid;
  v_r     jsonb;
  v_bad   jsonb;
  v_big   text := repeat('x', 1048577);
begin
  -- anon y el dueño no la ejecutan.
  perform pg_temp.as_anon();
  set local role anon;
  begin
    perform public.ai_save_run_io(pg_temp.io(v_ok));
    reset role;
    raise exception 'FALLA §1: anon ejecutó ai_save_run_io';
  exception when insufficient_privilege then
    reset role;
  end;
  begin
    perform pg_temp.call_as(v_admin, format('select public.ai_save_run_io(%L)', pg_temp.io(v_ok)));
    raise exception 'FALLA §1: el dueño ejecutó ai_save_run_io por la API';
  exception when insufficient_privilege then
    reset role;
  end;
  if exists (select 1 from public.ai_run_io where run_id = v_ok) then
    raise exception 'FALLA §1: quedó una copia sin permiso';
  end if;

  -- Lo que no tiene forma no entra (y se mira antes de convertir).
  for v_bad in select * from jsonb_array_elements(jsonb_build_array(
      '[]'::jsonb,
      '"texto"'::jsonb,
      jsonb_build_object('run_id', 'no es un uuid', 'payload', '{}'::jsonb),
      jsonb_build_object('payload', '{}'::jsonb),
      jsonb_build_object('run_id', v_ok),
      jsonb_build_object('run_id', v_ok, 'payload', '[]'::jsonb),
      jsonb_build_object('run_id', v_ok, 'payload', '"texto"'::jsonb),
      jsonb_build_object('run_id', v_ok, 'payload', '{}'::jsonb, 'response', '"texto"'::jsonb),
      jsonb_build_object('run_id', v_ok, 'payload', '{}'::jsonb, 'response', '[1]'::jsonb),
      jsonb_build_object('run_id', v_ok, 'payload', jsonb_build_object('prompt', v_big)),
      jsonb_build_object('run_id', v_ok, 'payload', '{}'::jsonb,
                         'response', jsonb_build_object('input', v_big))))
  loop
    v_r := pg_temp.save(v_bad);
    if v_r->>'error' is distinct from 'invalid_input' then
      raise exception 'FALLA §1: % debía ser invalid_input → %', left(v_bad::text, 120), v_r;
    end if;
  end loop;
  v_r := pg_temp.save(null);
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §1: null debía ser invalid_input → %', v_r;
  end if;

  -- Una corrida que no existe, una reserva o la de otro negocio: not_found.
  insert into public.tenants (slug, name)
  values ('ci-d85-' || substr(md5(random()::text), 1, 8), 'CI D85 otro negocio') returning id into v_tenant;
  insert into public.ai_runs (tenant_id, week_start, step, model, status)
  values (v_tenant, '2023-02-06', 'resumen', 'claude-opus-5-5', 'ok') returning id into v_other;
  for v_bad in select * from jsonb_array_elements(jsonb_build_array(
      pg_temp.io(gen_random_uuid()), pg_temp.io(v_hold), pg_temp.io(v_other)))
  loop
    v_r := pg_temp.save(v_bad);
    if v_r->>'error' is distinct from 'not_found' then
      raise exception 'FALLA §1: % debía ser not_found → %', v_bad->>'run_id', v_r;
    end if;
  end loop;
  if exists (select 1 from public.ai_run_io where run_id in (v_ok, v_hold, v_other)) then
    raise exception 'FALLA §1: quedó una copia de una corrida que no valía';
  end if;

  -- La copia buena: una sola, con lo enviado y lo recibido; la segunda no la pisa.
  v_r := pg_temp.save(pg_temp.io(v_ok));
  if (v_r->>'ok')::boolean is not true or (v_r->>'run_id')::uuid is distinct from v_ok
     or (select count(*) from public.ai_run_io where run_id = v_ok) <> 1
     or (select payload_json->>'tool' from public.ai_run_io where run_id = v_ok) is distinct from 'entregar_resumen_semanal'
     or (select response_json->'input'->'summary_3_lines'->>2 from public.ai_run_io where run_id = v_ok) is distinct from 'c'
     or (select tenant_id from public.ai_run_io where run_id = v_ok) is distinct from public.current_tenant_id() then
    raise exception 'FALLA §1: la copia de la corrida → %', v_r;
  end if;
  v_r := pg_temp.save(jsonb_build_object('run_id', v_ok, 'payload', jsonb_build_object('prompt', 'otra')));
  if (v_r->>'ok')::boolean is not true
     or (select count(*) from public.ai_run_io where run_id = v_ok) <> 1
     or (select payload_json->>'prompt' from public.ai_run_io where run_id = v_ok) = 'otra' then
    raise exception 'FALLA §1: la segunda copia de la misma corrida duplicó o pisó → %', v_r;
  end if;
  -- Sin respuesta (o con null) también se guarda, con lo recibido vacío.
  v_ok := pg_temp.run('fallido');
  v_r := pg_temp.save(jsonb_build_object('run_id', v_ok, 'payload', '{"prompt":"x"}'::jsonb, 'response', null));
  if (v_r->>'ok')::boolean is not true
     or (select response_json from public.ai_run_io where run_id = v_ok) is not null then
    raise exception 'FALLA §1: sin respuesta → %', v_r;
  end if;
  raise notice 'OK §1: solo service_role; la forma antes de convertir; solo una corrida del negocio anotada; sin duplicar';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) Quién lee
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_staff uuid := pg_temp.mk_staff(array['marketing.view']);
  v_run   uuid := pg_temp.run();
  v_call  text;
  v_n     int;
begin
  perform pg_temp.save(pg_temp.io(v_run));
  if not (select relrowsecurity from pg_class where oid = 'public.ai_run_io'::regclass)
     or has_table_privilege('authenticated', 'public.ai_run_io', 'insert, update, delete, truncate, references, trigger')
     or has_table_privilege('anon', 'public.ai_run_io', 'select, insert, update, delete, truncate, references, trigger')
     or not has_table_privilege('authenticated', 'public.ai_run_io', 'select') then
    raise exception 'FALLA §2: ai_run_io con RLS, solo lectura para authenticated y nada para anon';
  end if;
  perform pg_temp.as_admin(v_admin);
  set local role authenticated;
  v_n := (select count(*) from public.ai_run_io where run_id = v_run);
  reset role;
  if v_n <> 1 then
    raise exception 'FALLA §2: el dueño no ve la copia de su corrida';
  end if;
  perform pg_temp.as_admin(v_staff);
  set local role authenticated;
  v_n := (select count(*) from public.ai_run_io);
  reset role;
  if v_n <> 0 then
    raise exception 'FALLA §2: el personal ve % copias', v_n;
  end if;
  perform pg_temp.as_anon();
  set local role anon;
  begin
    perform count(*) from public.ai_run_io;
    reset role;
    raise exception 'FALLA §2: anon leyó ai_run_io';
  exception when insufficient_privilege then
    reset role;
  end;
  for v_call in select unnest(array[
      format('insert into public.ai_run_io (run_id, payload_json, expires_at) values (%L, ''{}'', now() + interval ''1 day'')', pg_temp.run()),
      'update public.ai_run_io set expires_at = expires_at + interval ''1 day''',
      'delete from public.ai_run_io']) loop
    perform pg_temp.as_admin(v_admin);
    set local role authenticated;
    begin
      execute v_call;
      reset role;
      raise exception 'FALLA §2: el dueño pudo %', v_call;
    exception when insufficient_privilege then
      reset role;
    end;
  end loop;
  raise notice 'OK §2: el dueño lee; el personal no; anon 42501; nadie escribe por la API';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) La conservación: 180 días
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_old   uuid := pg_temp.run();
  v_new   uuid := pg_temp.run();
  v_gone  uuid := pg_temp.run();
  v_n     int;
begin
  -- Una copia de hace 200 días, vencida hace 20.
  insert into public.ai_run_io (run_id, payload_json, created_at, expires_at)
  values (v_old, '{"prompt":"vieja"}', now() - interval '200 days', now() - interval '20 days');
  perform pg_temp.as_admin(v_admin);
  set local role authenticated;
  v_n := (select count(*) from public.ai_run_io where run_id = v_old);
  reset role;
  if v_n <> 0 then
    raise exception 'FALLA §3: el dueño ve una copia vencida';
  end if;
  perform pg_temp.save(pg_temp.io(v_new));
  if exists (select 1 from public.ai_run_io where run_id = v_old) then
    raise exception 'FALLA §3: el guardado siguiente no borró lo vencido';
  end if;
  if (select expires_at - created_at from public.ai_run_io where run_id = v_new) is distinct from interval '180 days' then
    raise exception 'FALLA §3: la copia nueva no vence a los 180 días → %',
      (select expires_at - created_at from public.ai_run_io where run_id = v_new);
  end if;
  -- Si se borra la corrida, su copia también.
  perform pg_temp.save(pg_temp.io(v_gone));
  delete from public.ai_runs where id = v_gone;
  if exists (select 1 from public.ai_run_io where run_id = v_gone) then
    raise exception 'FALLA §3: la copia quedó sin su corrida';
  end if;
  raise notice 'OK §3: 180 días; lo vencido no se ve y el siguiente guardado lo borra; cae con su corrida';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) Sin datos personales
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_run uuid := pg_temp.run();
  v_bad jsonb;
  v_r   jsonb;
begin
  for v_bad in select * from jsonb_array_elements(jsonb_build_array(
      jsonb_build_object('run_id', v_run, 'payload',
        jsonb_build_object('prompt', 'Tablero: escribe a cliente.prueba@correo.com')),
      jsonb_build_object('run_id', v_run, 'payload',
        jsonb_build_object('posts', jsonb_build_array(jsonb_build_object('caption', 'pedidos a X@Y.EC')))),
      jsonb_build_object('run_id', v_run, 'payload', '{"prompt":"x"}'::jsonb,
        'response', jsonb_build_object('input', jsonb_build_object('proposals',
          jsonb_build_array(jsonb_build_object('cta', 'Reserva en reservas@negocio.ec'))))))) loop
    v_r := pg_temp.save(v_bad);
    if v_r->>'error' is distinct from 'invalid_input' then
      raise exception 'FALLA §4: un correo debía rechazarse → %', v_r;
    end if;
  end loop;
  if exists (select 1 from public.ai_run_io where run_id = v_run) then
    raise exception 'FALLA §4: quedó una copia con un correo';
  end if;
  -- Un usuario de red al principio de un texto no es un correo.
  v_r := pg_temp.save(jsonb_build_object('run_id', v_run, 'payload',
    jsonb_build_object('posts', jsonb_build_array(
      jsonb_build_object('account', '@lacasa.ec', 'caption', '@lacasa.ec nos visitó: 2026-10-12')))));
  if (v_r->>'ok')::boolean is not true then
    raise exception 'FALLA §4: un usuario de red no es un correo → %', v_r;
  end if;
  raise notice 'OK §4: un correo en lo enviado o lo recibido no se guarda; un usuario de red sí';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 5) Las columnas nuevas: la nota de calidad, la propuesta y su edición
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin  uuid := pg_temp.mk_admin();
  v_saved  jsonb;
  v_brief  uuid;
  v_p      uuid;
  v_bare   uuid;
  v_r      jsonb;
  v_ctx    jsonb;
  v_ver    jsonb;
  v_full   jsonb := jsonb_build_object(
    'title', 'D85 completa', 'format', 'historia', 'effort', 'bajo',
    'pillar', 'proceso', 'cta', '¿Con o sin ají?', 'business_reason', 'el plato con más margen',
    'success_metric', 'más de 25 comentarios en 72 horas',
    'platforms', jsonb_build_array('tiktok', 'whatsapp', 'instagram', 'tiktok', 7),
    'post_text', E'Así sale el seco de chivo.\n#quito #comidaecuatoriana');
begin
  -- La nota de calidad: hasta 600 caracteres, texto o nada.
  v_saved := pg_temp.week('2023-03-06', jsonb_build_array(v_full,
    jsonb_build_object('title', 'D85 sin nada', 'platforms', 'instagram')),
    jsonb_build_object('data_quality_note', 'Pocas publicaciones: tomar con cautela.'));
  v_brief := (v_saved->>'brief_id')::uuid;
  if (v_saved->>'ok')::boolean is not true
     or (select data_quality_note from public.weekly_briefs where id = v_brief)
        is distinct from 'Pocas publicaciones: tomar con cautela.' then
    raise exception 'FALLA §5: la nota de calidad → %', v_saved;
  end if;
  if pg_temp.week('2023-03-13', '[]'::jsonb,
       jsonb_build_object('data_quality_note', repeat('x', 601)))->>'error' is distinct from 'invalid_input'
     or pg_temp.week('2023-03-13', '[]'::jsonb,
       jsonb_build_object('data_quality_note', 5))->>'error' is distinct from 'invalid_input'
     or exists (select 1 from public.weekly_briefs where week_start = '2023-03-13') then
    raise exception 'FALLA §5: una nota de 601 caracteres o que no es texto no entra';
  end if;
  v_r := pg_temp.week('2023-03-20', '[]'::jsonb, jsonb_build_object('data_quality_note', repeat('x', 600)));
  if (v_r->>'ok')::boolean is not true
     or (select char_length(data_quality_note) from public.weekly_briefs where id = (v_r->>'brief_id')::uuid) is distinct from 600
     or (select data_quality_note from public.weekly_briefs
          where id = (pg_temp.week('2023-03-27', '[]'::jsonb)->>'brief_id')::uuid) is not null then
    raise exception 'FALLA §5: 600 caracteres sí; sin nota, null → %', v_r;
  end if;
  -- Rehacer la semana trae su propia nota.
  v_r := pg_temp.week('2023-03-20', '[]'::jsonb, jsonb_build_object('data_quality_note', 'Otra nota'));
  if (select data_quality_note from public.weekly_briefs where id = (v_r->>'brief_id')::uuid)
     is distinct from 'Otra nota' then
    raise exception 'FALLA §5: rehacer la semana cambia la nota → %', v_r;
  end if;

  -- La propuesta guarda lo que escribió la IA; las redes, solo las de la lista, sin repetir y en su orden.
  v_p := pg_temp.pid(v_brief, 'D85 completa');
  v_bare := pg_temp.pid(v_brief, 'D85 sin nada');
  if (select (format, pillar, cta, business_reason, success_metric, platforms, post_text)
        from public.marketing_proposals where id = v_p)
     is distinct from ('historia'::text, 'proceso'::text, '¿Con o sin ají?'::text,
                       'el plato con más margen'::text, 'más de 25 comentarios en 72 horas'::text,
                       array['tiktok', 'instagram']::text[],
                       E'Así sale el seco de chivo.\n#quito #comidaecuatoriana'::text)
     or (select (platforms, post_text, pillar) from public.marketing_proposals where id = v_bare)
        is distinct from ('{}'::text[], null::text, null::text) then
    raise exception 'FALLA §5: lo que escribió la IA → %',
      (select to_jsonb(mp) from public.marketing_proposals mp where id = v_p);
  end if;
  -- Un texto más largo que su columna no entra (y la semana no queda a medias).
  v_r := pg_temp.week('2023-04-03', jsonb_build_array(jsonb_build_object('title', 'D85 larga',
    'post_text', repeat('x', 2201))));
  if v_r->>'error' is distinct from 'invalid_input'
     or exists (select 1 from public.weekly_briefs where week_start = '2023-04-03') then
    raise exception 'FALLA §5: un texto de 2201 caracteres → %', v_r;
  end if;
  -- La versión 1 de la IA trae las seis.
  v_ver := (select content from public.proposal_versions where proposal_id = v_p and kind = 'proposal' and version = 1);
  if v_ver->>'pillar' is distinct from 'proceso' or v_ver->>'cta' is distinct from '¿Con o sin ají?'
     or v_ver->>'business_reason' is distinct from 'el plato con más margen'
     or v_ver->>'success_metric' is distinct from 'más de 25 comentarios en 72 horas'
     or v_ver->'platforms' is distinct from '["tiktok", "instagram"]'::jsonb
     or v_ver->>'post_text' is distinct from E'Así sale el seco de chivo.\n#quito #comidaecuatoriana' then
    raise exception 'FALLA §5: la versión 1 → %', v_ver;
  end if;
  -- El guion y la variante la reciben con su red y su texto.
  perform pg_temp.as_service();
  v_ctx := public.ai_proposal_context(v_p)->'proposal';
  if v_ctx->'platforms' is distinct from '["tiktok", "instagram"]'::jsonb
     or v_ctx->>'post_text' is distinct from E'Así sale el seco de chivo.\n#quito #comidaecuatoriana'
     or v_ctx->>'pillar' is distinct from 'proceso' or v_ctx->>'cta' is distinct from '¿Con o sin ají?'
     or v_ctx->>'business_reason' is null or v_ctx->>'success_metric' is null then
    raise exception 'FALLA §5: ai_proposal_context → %', v_ctx;
  end if;
  v_r := public.ai_add_proposal(jsonb_build_object('brief_id', v_brief, 'variant_of', v_p,
    'proposal', v_full || jsonb_build_object('title', 'D85 variante', 'platforms', jsonb_build_array('facebook'))));
  if (v_r->>'ok')::boolean is not true
     or (select (platforms, post_text) from public.marketing_proposals where id = (v_r->>'id')::uuid)
        is distinct from (array['facebook']::text[], E'Así sale el seco de chivo.\n#quito #comidaecuatoriana'::text) then
    raise exception 'FALLA §5: la variante → %', v_r;
  end if;

  -- El dueño corrige el formato a «historia» y el texto (hasta 2 200).
  v_r := pg_temp.call_as(v_admin, format('select public.ai_edit_proposal(%L, %L)', v_bare,
    jsonb_build_object('format', 'historia', 'post_text', E'  Texto del equipo #quito \n', 'version', 1)));
  if v_r is distinct from jsonb_build_object('ok', true, 'id', v_bare, 'version', 2, 'changed', true)
     or (select (format, post_text) from public.marketing_proposals where id = v_bare)
        is distinct from ('historia'::text, 'Texto del equipo #quito'::text)
     or (select content->>'post_text' from public.proposal_versions
          where proposal_id = v_bare and kind = 'proposal' and version = 2) is distinct from 'Texto del equipo #quito'
     or not exists (select 1 from public.audit_log
                     where action = 'marketing.proposal_edited' and target_id = v_bare::text
                       and detail->'fields' = '["format", "post_text"]'::jsonb) then
    raise exception 'FALLA §5: corregir el formato y el texto → %', v_r;
  end if;
  v_r := pg_temp.call_as(v_admin, format('select public.ai_edit_proposal(%L, %L)', v_bare,
    jsonb_build_object('post_text', repeat('x', 2201))));
  if v_r->>'error' is distinct from 'invalid_input'
     or (select count(*) from public.proposal_versions where proposal_id = v_bare and kind = 'proposal') <> 2 then
    raise exception 'FALLA §5: un texto de 2201 caracteres no entra ni deja versión → %', v_r;
  end if;
  v_r := pg_temp.call_as(v_admin, format('select public.ai_edit_proposal(%L, %L)', v_bare,
    jsonb_build_object('post_text', repeat('x', 2200))));
  if (v_r->>'ok')::boolean is not true
     or (select char_length(post_text) from public.marketing_proposals where id = v_bare) is distinct from 2200 then
    raise exception 'FALLA §5: 2200 caracteres sí → %', v_r;
  end if;
  -- Las redes no se corrigen todavía desde el editor.
  v_r := pg_temp.call_as(v_admin, format('select public.ai_edit_proposal(%L, %L)', v_bare,
    jsonb_build_object('platforms', 'instagram')));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §5: las redes no se editan así → %', v_r;
  end if;
  raise notice 'OK §5: la nota de calidad, lo que escribió la IA, la versión 1, el contexto, la variante y la edición del texto';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 6) La foto de entrada de una imagen
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_dish  uuid;
  v_g     uuid;
  v_brief uuid;
  v_id    uuid;
  v_r     jsonb;
  v_photo text := 'http://127.0.0.1:54321/storage/v1/object/public/menu-images/platos/d85.webp';
begin
  insert into public.menu_items (name, category, price, image_url)
  values ('PRUEBA D85 plato', (select key from public.menu_categories order by sort_order, key limit 1), 5, v_photo)
  returning id into v_dish;
  v_brief := (pg_temp.week('2023-05-01', jsonb_build_array(jsonb_build_object('title', 'D85 foto')))->>'brief_id')::uuid;
  v_g := pg_temp.pid(v_brief, 'D85 foto');
  update public.marketing_proposals set status = 'aprobada', menu_item_id = v_dish where id = v_g;
  perform pg_temp.as_service();
  v_r := public.ai_save_script(jsonb_build_object('proposal_id', v_g,
    'scenes', '[{"from_s":0,"to_s":2,"shot":"a","on_screen":"","voice":""},{"from_s":2,"to_s":5,"shot":"b","on_screen":"","voice":""},{"from_s":5,"to_s":8,"shot":"c","on_screen":"","voice":""}]'::jsonb,
    'caption', 'Texto de la publicación', 'hashtags', '[]'::jsonb, 'duration_s', 8,
    'image_prompts', '[{"scene_index":0,"prompt":"El plato"}]'::jsonb,
    'video_prompt', 'Video vertical'));
  if (v_r->>'ok')::boolean is not true then
    raise exception 'FALLA §6: el guion de prueba → %', v_r;
  end if;
  v_r := pg_temp.call_as(v_admin, format('select public.ai_request_media(%L, ''imagen'', 0)', v_g));
  v_id := (v_r->>'id')::uuid;
  if v_id is null then
    raise exception 'FALLA §6: pedir la imagen → %', v_r;
  end if;
  if (select source_photo_url from public.proposal_media where id = v_id) is not null then
    raise exception 'FALLA §6: la foto de entrada se anota al tomar el pedido, no antes';
  end if;
  perform pg_temp.as_service();
  v_r := public.ai_media_context(v_id);
  if (v_r->>'ok')::boolean is not true or v_r->>'dish_photo_url' is distinct from v_photo
     or (select source_photo_url from public.proposal_media where id = v_id) is distinct from v_photo then
    raise exception 'FALLA §6: la foto de entrada → %', v_r;
  end if;
  -- Si después cambia la foto del plato, el registro conserva la que se usó.
  update public.menu_items set image_url = v_photo || '?v=2' where id = v_dish;
  if (select source_photo_url from public.proposal_media where id = v_id) is distinct from v_photo then
    raise exception 'FALLA §6: la foto de entrada cambió con la del plato';
  end if;
  raise notice 'OK §6: la imagen guarda la foto del plato con que se pidió';
end $$;
rollback;
