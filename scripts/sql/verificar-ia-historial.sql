-- =====================================================================
-- El historial de las propuestas de la IA (B8.2, migración 20261026010000)
-- · pruebas como postgres (CI y npm run ci:local, docs/16 §10). Cada bloque
-- va en una transacción que se deshace. Lo que hace la API se prueba con su
-- rol (set local role authenticated) y los claims de quien llama.
--
-- 1) Rehacer la semana no borra: lo que no se decidió y lo rechazado pasan a
--    reemplazados (superseded_at) y lo decidido sigue igual; las rechazadas
--    por la rúbrica entran «descartada» con su motivo y una mal formada se
--    salta sin frenar la semana (hasta 20 por corrida); cada propuesta nace
--    con su versión 1 (de la IA), su origen y su corrida (solo la de su
--    negocio, su semana y su paso); una corrida que falla no deja nada a
--    medias.
-- 2) Editar (el dueño, con su rol): cada edición deja su versión con la foto
--    completa (la 1, de la IA, para una propuesta vieja) y su fila en la
--    bitácora; sin cambios no hay versión; una edición con la versión vieja
--    (otra pantalla) no pisa; lo publicado, lo descartado, lo reemplazado y
--    lo rechazado no se edita; los largos, los campos que no son, los tipos
--    malos y un plato que no está en la carta (o archivado) no entran.
-- 3) El guion: cada guion de la IA es una versión (el viejo queda como la
--    1); el dueño lo edita con su versión; escenas, texto, hashtags y
--    duración se validan; solo se edita el de una propuesta elegida.
-- 4) Los estados: propuesta → aprobada → enviada → publicada, con quién
--    eligió y cuándo se publicó; aprobada → publicada directo; lo publicado
--    no se descarta; lo del historial no se decide.
-- 5) Quién: anon no lee las versiones ni edita (42501); un cliente y el
--    personal con marketing.view no editan ni ven las versiones; nadie
--    escribe las versiones por la API (42501) y lo interno no sale.
-- 6) Los prompts del guion (B8.4, migración 20261026020000): se guardan con
--    el guion y van en la foto de su versión; sin ellos (una Edge Function
--    vieja) la lista queda vacía; los que no tienen forma (otra escena, un
--    texto vacío o largo, más de 3) no entran ni al guardar ni al corregir,
--    y quitar una escena no deja un prompt apuntando a ella.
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
  insert into auth.users (id, email) values (v_id, 'b82-admin-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- Una persona del equipo con los permisos dados (en la sucursal principal).
create or replace function pg_temp.mk_staff(p_keys text[]) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid(); v_role uuid; k text;
begin
  insert into auth.users (id, email) values (v_id, 'b82-staff-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA B8.2', 'b82-staff-' || v_id || '@ci.test', 'active', false);
  insert into public.roles (name) values ('PRUEBA B8.2 ' || v_id) returning id into v_role;
  foreach k in array p_keys loop
    insert into public.role_permissions (role_id, permission_key) values (v_role, k);
  end loop;
  insert into public.staff_roles (user_id, role_id, branch_id)
  values (v_id, v_role, (select id from public.branches where is_default));
  return v_id;
end $$;
-- Una semana con sus propuestas, guardada como la Edge Function (service_role).
create or replace function pg_temp.week(p_week date, p_proposals jsonb, p_rejected jsonb default '[]')
returns jsonb language plpgsql as $$
begin
  perform pg_temp.as_service();
  return public.ai_save_week(jsonb_build_object(
    'week_start', p_week, 'status', 'listo', 'summary_3_lines', 'prueba B8.2',
    'proposals', p_proposals, 'rejected', p_rejected, 'purchases', '[]'::jsonb));
end $$;
create or replace function pg_temp.pid(p_brief uuid, p_title text) returns uuid language sql as $$
  select id from public.marketing_proposals where brief_id = p_brief and title = p_title;
$$;
create or replace function pg_temp.nver(p_id uuid, p_kind text default 'proposal') returns int language sql as $$
  select count(*)::int from public.proposal_versions where proposal_id = p_id and kind = p_kind;
$$;
create or replace function pg_temp.ver(p_id uuid, p_version int, p_kind text default 'proposal')
returns public.proposal_versions language sql as $$
  select * from public.proposal_versions where proposal_id = p_id and kind = p_kind and version = p_version;
$$;
create or replace function pg_temp.run(p_week date, p_step text) returns uuid language sql as $$
  insert into public.ai_runs (week_start, step, model, status) values (p_week, p_step, 'claude-opus-5-5', 'ok')
  returning id;
$$;

-- ---------------------------------------------------------------------
-- 1) Rehacer no borra; las rechazadas se guardan; versión 1 y corrida
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_week   date := '2024-02-05';
  v_ok     uuid := pg_temp.run('2024-02-05', 'resumen');
  v_rw     uuid := pg_temp.run('2024-02-05', 'reescritura_reintento');
  v_week2  uuid := pg_temp.run('2024-02-12', 'resumen');
  v_step   uuid := pg_temp.run('2024-02-05', 'variante');
  v_saved  jsonb;
  v_r      jsonb;
  v_brief  uuid;
  v_row    record;
  v_many   jsonb;
begin
  v_saved := pg_temp.week(v_week,
    jsonb_build_array(
      jsonb_build_object('title', 'H1 resumen', 'effort', 'bajo', 'rubric_score', 80, 'run_id', v_ok),
      jsonb_build_object('title', 'H1 reescrita', 'origin', 'reescritura', 'run_id', v_rw, 'rubric_score', 70),
      jsonb_build_object('title', 'H1 otra semana', 'run_id', v_week2),
      jsonb_build_object('title', 'H1 otro paso', 'run_id', v_step)),
    jsonb_build_array(
      jsonb_build_object('title', 'H1 rechazada', 'rejected_reason', 'B1: p09 no está en el tablero',
                         'origin', 'resumen', 'run_id', v_ok),
      jsonb_build_object('title', 'H1 sin motivo'),
      jsonb_build_object('title', 'H1 motivo vacío', 'rejected_reason', '   '),
      jsonb_build_object('title', '', 'rejected_reason', 'formato: el título está vacío'),
      '"no es un objeto"'::jsonb,
      jsonb_build_object('title', 'H1 origen raro', 'origin', 'otro', 'rejected_reason', 'x')));
  if (v_saved->>'ok')::boolean is not true or (v_saved->>'proposals')::int <> 4
     or (v_saved->>'rejected')::int <> 1 or (v_saved->>'rejected_skipped')::int <> 5 then
    raise exception 'FALLA §1: guardar la semana con rechazadas → %', v_saved;
  end if;
  v_brief := (v_saved->>'brief_id')::uuid;
  if (select count(*) from public.marketing_proposals where brief_id = v_brief) <> 5
     or (select count(*) from public.marketing_proposals where brief_id = v_brief and status = 'propuesta') <> 4 then
    raise exception 'FALLA §1: entraron % filas', (select count(*) from public.marketing_proposals where brief_id = v_brief);
  end if;
  select * into v_row from public.marketing_proposals where id = pg_temp.pid(v_brief, 'H1 rechazada');
  if v_row.status <> 'descartada' or v_row.ai_rejected_reason <> 'B1: p09 no está en el tablero'
     or v_row.decline_reason is not null or v_row.decided_by is not null or v_row.run_id <> v_ok then
    raise exception 'FALLA §1: la rechazada entra descartada con su motivo de la rúbrica → %', to_jsonb(v_row);
  end if;
  -- La corrida: la del negocio, la semana y el paso de su origen; si no, ninguna.
  if (select run_id from public.marketing_proposals where id = pg_temp.pid(v_brief, 'H1 resumen')) is distinct from v_ok
     or (select (origin, run_id) from public.marketing_proposals where id = pg_temp.pid(v_brief, 'H1 reescrita'))
        is distinct from ('reescritura'::text, v_rw)
     or (select run_id from public.marketing_proposals where id = pg_temp.pid(v_brief, 'H1 otra semana')) is not null
     or (select run_id from public.marketing_proposals where id = pg_temp.pid(v_brief, 'H1 otro paso')) is not null then
    raise exception 'FALLA §1: la corrida de cada propuesta';
  end if;
  -- Cada una nace con su versión 1, de la IA, con la foto de lo que escribió.
  for v_row in select * from public.marketing_proposals where brief_id = v_brief loop
    if pg_temp.nver(v_row.id) <> 1 or (pg_temp.ver(v_row.id, 1)).author <> 'ia'
       or (pg_temp.ver(v_row.id, 1)).content->>'title' <> v_row.title
       or (pg_temp.ver(v_row.id, 1)).content->>'effort' is distinct from v_row.effort
       or (pg_temp.ver(v_row.id, 1)).created_by is not null then
      raise exception 'FALLA §1: la versión 1 de «%»', v_row.title;
    end if;
  end loop;

  -- Rehacer: lo aprobado sigue; lo demás queda como reemplazado, no se borra.
  update public.marketing_proposals set status = 'aprobada' where id = pg_temp.pid(v_brief, 'H1 resumen');
  v_saved := pg_temp.week(v_week,
    jsonb_build_array(jsonb_build_object('title', 'H1 nueva', 'effort', 'medio', 'rubric_score', 90)),
    jsonb_build_array(jsonb_build_object('title', 'H1 nueva rechazada',
                                         'rejected_reason', 'descartada por el crítico (3/10)')));
  if (v_saved->>'ok')::boolean is not true
     or (select count(*) from public.marketing_proposals where brief_id = v_brief) <> 7
     or (select count(*) from public.marketing_proposals where brief_id = v_brief and superseded_at is not null) <> 4
     or (select superseded_at from public.marketing_proposals where id = pg_temp.pid(v_brief, 'H1 resumen')) is not null
     or (select array_agg(title order by title) from public.marketing_proposals
          where brief_id = v_brief and superseded_at is null)
        <> array['H1 nueva', 'H1 nueva rechazada', 'H1 resumen'] then
    raise exception 'FALLA §1: rehacer la semana marca y no borra → %', v_saved;
  end if;
  -- Una corrida fallida sobre la semana lista no toca nada…
  perform pg_temp.as_service();
  v_r := public.ai_save_week(jsonb_build_object('week_start', v_week, 'status', 'fallido'));
  if v_r->>'error' is distinct from 'invalid_state'
     or (select count(*) from public.marketing_proposals where brief_id = v_brief and superseded_at is null) <> 3 then
    raise exception 'FALLA §1: una fallida no pisa la semana lista → %', v_r;
  end if;
  -- …y una propuesta inválida deshace todo: nada queda reemplazado a medias.
  v_r := pg_temp.week(v_week, jsonb_build_array(jsonb_build_object('title', repeat('x', 201))));
  if v_r->>'error' is distinct from 'invalid_input'
     or (select count(*) from public.marketing_proposals where brief_id = v_brief and superseded_at is null) <> 3
     or (select count(*) from public.marketing_proposals where brief_id = v_brief) <> 7 then
    raise exception 'FALLA §1: una propuesta inválida deja la semana como estaba → %', v_r;
  end if;
  -- Un origen que no es de la semana no entra.
  v_r := pg_temp.week(v_week, jsonb_build_array(jsonb_build_object('title', 'H1 de variante', 'origin', 'variante')));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §1: la semana no trae variantes → %', v_r;
  end if;
  -- Hasta 20 rechazadas por corrida: las de más se saltan.
  select jsonb_agg(jsonb_build_object('title', 'H1 tope ' || i, 'rejected_reason', 'B7: formato'))
    into v_many from generate_series(1, 22) i;
  v_saved := pg_temp.week('2024-02-19', '[]'::jsonb, v_many);
  if (v_saved->>'rejected')::int <> 20 or (v_saved->>'rejected_skipped')::int <> 2 then
    raise exception 'FALLA §1: el tope de rechazadas → %', v_saved;
  end if;
  raise notice 'OK §1: rehacer marca y no borra; las rechazadas entran con su motivo; versión 1, origen y corrida; nada a medias';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) Editar una propuesta: versión con la foto, bitácora, validaciones
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin  uuid := pg_temp.mk_admin();
  v_brief  uuid;
  v_p      uuid;
  v_old    uuid;
  v_pub    uuid;
  v_disc   uuid;
  v_sup    uuid;
  v_rej    uuid;
  v_dish   uuid;
  v_arch   uuid;
  v_r      jsonb;
  v_bad    jsonb;
  v_n      int;
  v_old_at timestamptz := now() - interval '3 days';
begin
  v_brief := (pg_temp.week('2024-02-05',
    jsonb_build_array(jsonb_build_object('title', 'E1', 'hook', 'gancho', 'effort', 'bajo', 'format', 'foto')),
    jsonb_build_array(jsonb_build_object('title', 'E1 rechazada', 'rejected_reason', 'B1: sin evidencia')))->>'brief_id')::uuid;
  v_p := pg_temp.pid(v_brief, 'E1');
  v_rej := pg_temp.pid(v_brief, 'E1 rechazada');
  -- Propuestas de antes de B8.2 (sin versiones) y en cada estado.
  insert into public.marketing_proposals (brief_id, title, hook, effort, created_at)
  values (v_brief, 'E1 vieja', 'gancho viejo', 'medio', v_old_at) returning id into v_old;
  insert into public.marketing_proposals (brief_id, title, status)
  values (v_brief, 'E1 publicada', 'publicada') returning id into v_pub;
  insert into public.marketing_proposals (brief_id, title, status, decline_reason)
  values (v_brief, 'E1 descartada', 'descartada', 'no va') returning id into v_disc;
  insert into public.marketing_proposals (brief_id, title, superseded_at)
  values (v_brief, 'E1 reemplazada', now()) returning id into v_sup;
  insert into public.menu_items (name, category, price, is_active, sort_order)
  values ('PRUEBA B8.2 plato', (select key from public.menu_categories order by key limit 1), 5.00, false, 996)
  returning id into v_dish;
  insert into public.menu_items (name, category, price, is_active, sort_order, archived_at)
  values ('PRUEBA B8.2 archivado', (select key from public.menu_categories order by key limit 1), 5.00, false, 996, now())
  returning id into v_arch;

  -- 2a) La primera edición: versión 2 con la foto completa; la 1 queda.
  perform pg_temp.as_admin(v_admin);
  set local role authenticated;
  v_r := public.ai_edit_proposal(v_p, jsonb_build_object('title', 'E1 editada', 'hook', E'  gancho nuevo \n', 'version', 1));
  reset role;
  if v_r is distinct from jsonb_build_object('ok', true, 'id', v_p, 'version', 2, 'changed', true)
     or (select (title, hook, edited_by) from public.marketing_proposals where id = v_p)
        is distinct from ('E1 editada'::text, 'gancho nuevo'::text, v_admin)
     or (select edited_at from public.marketing_proposals where id = v_p) is null
     or pg_temp.nver(v_p) <> 2
     or (pg_temp.ver(v_p, 1)).content->>'title' <> 'E1' or (pg_temp.ver(v_p, 1)).author <> 'ia'
     or (pg_temp.ver(v_p, 2)).content is distinct from
        (select public.ai_proposal_snapshot(mp) from public.marketing_proposals mp where mp.id = v_p)
     or (pg_temp.ver(v_p, 2)).author <> 'equipo' or (pg_temp.ver(v_p, 2)).created_by <> v_admin then
    raise exception 'FALLA §2a: la edición deja su versión → %', v_r;
  end if;
  if not exists (select 1 from public.audit_log
                  where action = 'marketing.proposal_edited' and target_id = v_p::text and actor = v_admin
                    and detail->'fields' = '["title", "hook"]'::jsonb and (detail->>'version')::int = 2
                    and detail->>'name' = 'E1 editada') then
    raise exception 'FALLA §2a: la edición va a la bitácora';
  end if;

  -- 2b) Sin cambios no hay versión; 2c) una versión vieja no pisa; 2d) sin
  -- versión, se acepta.
  perform pg_temp.as_admin(v_admin);
  set local role authenticated;
  v_r := public.ai_edit_proposal(v_p, jsonb_build_object('title', 'E1 editada', 'hook', 'gancho nuevo'));
  if v_r->>'changed' <> 'false' or (v_r->>'version')::int <> 2 then
    reset role;
    raise exception 'FALLA §2b: sin cambios no hay versión → %', v_r;
  end if;
  v_r := public.ai_edit_proposal(v_p, jsonb_build_object('title', 'Pisada', 'version', 1));
  if v_r->>'error' is distinct from 'invalid_state' then
    reset role;
    raise exception 'FALLA §2c: una edición con la versión vieja no pisa → %', v_r;
  end if;
  v_r := public.ai_edit_proposal(v_p, jsonb_build_object('why', 'Porque sí', 'effort', null, 'format', 'carrusel'));
  reset role;
  if (v_r->>'version')::int <> 3 or pg_temp.nver(v_p) <> 3
     or (select (title, why, effort, format) from public.marketing_proposals where id = v_p)
        is distinct from ('E1 editada'::text, 'Porque sí'::text, null::text, 'carrusel'::text) then
    raise exception 'FALLA §2d: editar sin versión y vaciar un campo → %', v_r;
  end if;

  -- 2e) Una propuesta de antes de B8.2 recibe su versión 1 (de la IA, con su fecha).
  perform pg_temp.as_admin(v_admin);
  set local role authenticated;
  v_r := public.ai_edit_proposal(v_old, jsonb_build_object('hook', 'gancho corregido', 'version', 1));
  reset role;
  if (v_r->>'version')::int <> 2 or pg_temp.nver(v_old) <> 2
     or (pg_temp.ver(v_old, 1)).content->>'hook' <> 'gancho viejo'
     or (pg_temp.ver(v_old, 1)).author <> 'ia' or (pg_temp.ver(v_old, 1)).created_at <> v_old_at
     or (pg_temp.ver(v_old, 2)).content->>'hook' <> 'gancho corregido' then
    raise exception 'FALLA §2e: la propuesta vieja conserva su foto como versión 1 → %', v_r;
  end if;

  -- 2f) Lo que no entra, y nada de eso deja versión.
  v_n := pg_temp.nver(v_p);
  perform pg_temp.as_admin(v_admin);
  set local role authenticated;
  for v_bad in select * from jsonb_array_elements(jsonb_build_array(
      jsonb_build_object('title', ''), jsonb_build_object('title', '   '),
      jsonb_build_object('title', null), jsonb_build_object('title', repeat('x', 201)),
      jsonb_build_object('hook', repeat('x', 301)), jsonb_build_object('script_outline', repeat('x', 2001)),
      jsonb_build_object('best_time', repeat('x', 61)), jsonb_build_object('why', repeat('x', 1201)),
      jsonb_build_object('effort', 'mucho'), jsonb_build_object('format', 'tiktok'),
      jsonb_build_object('status', 'publicada'), jsonb_build_object('title', 5),
      jsonb_build_object('hook', jsonb_build_object('a', 1)), jsonb_build_object('version', 'x'),
      jsonb_build_object('version', 1.5), jsonb_build_object('menu_item_id', 'no es un uuid'),
      jsonb_build_object('menu_item_id', gen_random_uuid()), jsonb_build_object('menu_item_id', v_arch),
      '[]'::jsonb))
  loop
    v_r := public.ai_edit_proposal(v_p, v_bad);
    if v_r->>'error' is distinct from 'invalid_input' then
      reset role;
      raise exception 'FALLA §2f: % debía ser invalid_input → %', v_bad, v_r;
    end if;
  end loop;
  -- El plato de la carta sí (escrito en mayúsculas es el mismo).
  v_r := public.ai_edit_proposal(v_p, jsonb_build_object('menu_item_id', upper(v_dish::text)));
  reset role;
  if pg_temp.nver(v_p) <> v_n + 1 or (v_r->>'ok')::boolean is not true
     or (select menu_item_id from public.marketing_proposals where id = v_p) <> v_dish
     or (pg_temp.ver(v_p, v_n + 1)).content->>'menu_item_id' <> v_dish::text then
    raise exception 'FALLA §2f: lo inválido no deja versión y el plato de la carta entra → %', v_r;
  end if;

  -- 2g) Lo que ya no se edita.
  perform pg_temp.as_admin(v_admin);
  set local role authenticated;
  if public.ai_edit_proposal(v_pub, '{"title":"x"}')->>'error' is distinct from 'invalid_state'
     or public.ai_edit_proposal(v_disc, '{"title":"x"}')->>'error' is distinct from 'invalid_state'
     or public.ai_edit_proposal(v_sup, '{"title":"x"}')->>'error' is distinct from 'invalid_state'
     or public.ai_edit_proposal(v_rej, '{"title":"x"}')->>'error' is distinct from 'invalid_state'
     or public.ai_edit_proposal(gen_random_uuid(), '{"title":"x"}')->>'error' is distinct from 'not_found' then
    reset role;
    raise exception 'FALLA §2g: lo publicado, descartado, reemplazado o rechazado no se edita';
  end if;
  reset role;
  raise notice 'OK §2: cada edición deja su versión y su bitácora; sin cambios nada; la versión vieja no pisa; lo inválido no entra';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) El guion: versiones de la IA y del equipo
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_brief uuid;
  v_g1    uuid;
  v_g2    uuid;
  v_g3    uuid;
  v_prop  uuid;
  v_r     jsonb;
  v_bad   jsonb;
  v_scene jsonb := jsonb_build_object('from_s', 0, 'to_s', 3, 'shot', 'plano', 'on_screen', 'texto', 'voice', 'voz');
  v_script jsonb;
begin
  v_brief := (pg_temp.week('2024-02-05', jsonb_build_array(
    jsonb_build_object('title', 'G1'), jsonb_build_object('title', 'G2'),
    jsonb_build_object('title', 'G3'), jsonb_build_object('title', 'G sin elegir')))->>'brief_id')::uuid;
  v_g1 := pg_temp.pid(v_brief, 'G1');
  v_g2 := pg_temp.pid(v_brief, 'G2');
  v_g3 := pg_temp.pid(v_brief, 'G3');
  v_prop := pg_temp.pid(v_brief, 'G sin elegir');
  update public.marketing_proposals set status = 'aprobada' where id in (v_g1, v_g2, v_g3);
  v_script := jsonb_build_object('scenes', jsonb_build_array(v_scene), 'caption', 'Texto IA',
                                 'hashtags', '["#ojo"]'::jsonb, 'duration_s', 15);

  -- La IA escribe el guion: versión 1; otra vez: versión 2.
  perform pg_temp.as_service();
  v_r := public.ai_save_script(v_script || jsonb_build_object('proposal_id', v_g1));
  if (v_r->>'version')::int <> 1 then raise exception 'FALLA §3: el guion de la IA es la versión 1 → %', v_r; end if;
  v_r := public.ai_save_script(v_script || jsonb_build_object('proposal_id', v_g1, 'caption', 'Texto IA 2'));
  if (v_r->>'version')::int <> 2 or pg_temp.nver(v_g1, 'script') <> 2
     or (pg_temp.ver(v_g1, 1, 'script')).content->>'caption' <> 'Texto IA'
     or (pg_temp.ver(v_g1, 2, 'script')).author <> 'ia' then
    raise exception 'FALLA §3: volver a escribir el guion agrega versión → %', v_r;
  end if;

  -- El dueño lo edita con su versión; vuelve a escribirlo la IA y deja de estar «editado».
  perform pg_temp.as_admin(v_admin);
  set local role authenticated;
  v_r := public.ai_edit_script(v_g1, jsonb_build_object('caption', 'Texto del equipo', 'hashtags', '["#quito"]'::jsonb, 'version', 2));
  reset role;
  if (v_r->>'version')::int <> 3 or (v_r->>'changed')::boolean is not true
     or (select (caption, hashtags, edited_by) from public.proposal_scripts where proposal_id = v_g1)
        is distinct from ('Texto del equipo'::text, '["#quito"]'::jsonb, v_admin)
     or (pg_temp.ver(v_g1, 3, 'script')).author <> 'equipo'
     or not exists (select 1 from public.audit_log where action = 'marketing.script_edited'
                     and target_id = v_g1::text and actor = v_admin) then
    raise exception 'FALLA §3: el equipo edita el guion con su versión → %', v_r;
  end if;
  perform pg_temp.as_admin(v_admin);
  set local role authenticated;
  v_r := public.ai_edit_script(v_g1, jsonb_build_object('duration_s', 20, 'version', 2));
  reset role;
  if v_r->>'error' is distinct from 'invalid_state' then
    raise exception 'FALLA §3: una edición del guion con la versión vieja no pisa → %', v_r;
  end if;
  perform pg_temp.as_service();
  v_r := public.ai_save_script(v_script || jsonb_build_object('proposal_id', v_g1));
  if (v_r->>'version')::int <> 4
     or (select edited_at from public.proposal_scripts where proposal_id = v_g1) is not null then
    raise exception 'FALLA §3: un guion nuevo de la IA es la versión 4 y ya no está editado → %', v_r;
  end if;

  -- Un guion de antes de B8.2: el editado y el que se vuelve a escribir conservan el suyo como 1.
  insert into public.proposal_scripts (proposal_id, scenes, caption, created_at)
  values (v_g2, jsonb_build_array(v_scene), 'Guion viejo', now() - interval '2 days'),
         (v_g3, jsonb_build_array(v_scene), 'Guion viejo 3', now() - interval '2 days');
  perform pg_temp.as_admin(v_admin);
  set local role authenticated;
  v_r := public.ai_edit_script(v_g2, jsonb_build_object('caption', 'Corregido', 'version', 1));
  reset role;
  if (v_r->>'version')::int <> 2 or (pg_temp.ver(v_g2, 1, 'script')).content->>'caption' <> 'Guion viejo'
     or (pg_temp.ver(v_g2, 1, 'script')).author <> 'ia' then
    raise exception 'FALLA §3: el guion viejo editado conserva su foto → %', v_r;
  end if;
  perform pg_temp.as_service();
  v_r := public.ai_save_script(v_script || jsonb_build_object('proposal_id', v_g3));
  if (v_r->>'version')::int <> 2 or (pg_temp.ver(v_g3, 1, 'script')).content->>'caption' <> 'Guion viejo 3' then
    raise exception 'FALLA §3: el guion viejo que se vuelve a escribir conserva el suyo → %', v_r;
  end if;

  -- Lo que no entra.
  perform pg_temp.as_admin(v_admin);
  set local role authenticated;
  for v_bad in select * from jsonb_array_elements(jsonb_build_array(
      jsonb_build_object('scenes', '[]'::jsonb),
      jsonb_build_object('scenes', jsonb_build_array(v_scene || '{"from_s": "0"}')),
      jsonb_build_object('scenes', jsonb_build_array(v_scene || '{"extra": 1}')),
      jsonb_build_object('scenes', jsonb_build_array(v_scene - 'voice')),
      jsonb_build_object('scenes', jsonb_build_array(v_scene || '{"from_s": 5, "to_s": 2}')),
      jsonb_build_object('scenes', jsonb_build_array(v_scene || '{"to_s": 601}')),
      jsonb_build_object('scenes', jsonb_build_array(v_scene || jsonb_build_object('voice', repeat('x', 1001)))),
      jsonb_build_object('scenes', (select jsonb_agg(v_scene) from generate_series(1, 31))),
      jsonb_build_object('scenes', 'no'), jsonb_build_object('hashtags', '[1]'::jsonb),
      jsonb_build_object('hashtags', '[""]'::jsonb),
      jsonb_build_object('hashtags', (select jsonb_agg('#h' || i) from generate_series(1, 31) i)),
      jsonb_build_object('duration_s', 0), jsonb_build_object('duration_s', 601),
      jsonb_build_object('duration_s', 1.5), jsonb_build_object('duration_s', '15'),
      jsonb_build_object('caption', repeat('x', 2201)), jsonb_build_object('caption', 5),
      jsonb_build_object('estado', 'x')))
  loop
    v_r := public.ai_edit_script(v_g1, v_bad);
    if v_r->>'error' is distinct from 'invalid_input' then
      reset role;
      raise exception 'FALLA §3: % debía ser invalid_input → %', v_bad, v_r;
    end if;
  end loop;
  -- Solo el guion de una propuesta elegida, y que exista.
  if public.ai_edit_script(v_prop, '{"caption":"x"}')->>'error' is distinct from 'invalid_state'
     or public.ai_edit_script(gen_random_uuid(), '{"caption":"x"}')->>'error' is distinct from 'not_found' then
    reset role;
    raise exception 'FALLA §3: el guion de una propuesta sin elegir no se edita';
  end if;
  reset role;
  update public.marketing_proposals set status = 'aprobada' where id = v_prop;
  perform pg_temp.as_admin(v_admin);
  set local role authenticated;
  v_r := public.ai_edit_script(v_prop, '{"caption":"x"}');
  reset role;
  if v_r->>'error' is distinct from 'not_found' or pg_temp.nver(v_g1, 'script') <> 4 then
    raise exception 'FALLA §3: sin guion no hay qué editar y lo inválido no dejó versión → %', v_r;
  end if;
  raise notice 'OK §3: el guion tiene versiones de la IA y del equipo; lo viejo queda como 1; se valida';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) Los estados
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_brief uuid;
  v_a     uuid;
  v_b     uuid;
  v_c     uuid;
  v_rej   uuid;
  v_sup   uuid;
  v_row   public.marketing_proposals;
begin
  v_brief := (pg_temp.week('2024-02-05',
    jsonb_build_array(jsonb_build_object('title', 'S1'), jsonb_build_object('title', 'S2'),
                      jsonb_build_object('title', 'S3')),
    jsonb_build_array(jsonb_build_object('title', 'S rechazada', 'rejected_reason', 'B5: legal')))->>'brief_id')::uuid;
  v_a := pg_temp.pid(v_brief, 'S1');
  v_b := pg_temp.pid(v_brief, 'S2');
  v_c := pg_temp.pid(v_brief, 'S3');
  v_rej := pg_temp.pid(v_brief, 'S rechazada');
  insert into public.marketing_proposals (brief_id, title, superseded_at)
  values (v_brief, 'S reemplazada', now()) returning id into v_sup;

  perform pg_temp.as_admin(v_admin);
  set local role authenticated;
  if public.ai_decide_proposal(v_a, 'enviada', null)->>'error' is distinct from 'invalid_state'
     or (public.ai_decide_proposal(v_a, 'aprobada', null)->>'ok')::boolean is not true
     or public.ai_decide_proposal(v_a, 'aprobada', null)->>'error' is distinct from 'invalid_state'
     or (public.ai_decide_proposal(v_a, 'enviada', null)->>'ok')::boolean is not true
     or public.ai_decide_proposal(v_a, 'aprobada', null)->>'error' is distinct from 'invalid_state'
     or (public.ai_decide_proposal(v_a, 'publicada', null)->>'ok')::boolean is not true
     or public.ai_decide_proposal(v_a, 'descartada', 'ya no')->>'error' is distinct from 'invalid_state'
     or public.ai_decide_proposal(v_b, 'x', null)->>'error' is distinct from 'invalid_input'
     or (public.ai_decide_proposal(v_b, 'aprobada', null)->>'ok')::boolean is not true
     or (public.ai_decide_proposal(v_b, 'publicada', null)->>'ok')::boolean is not true
     or (public.ai_decide_proposal(v_c, 'aprobada', null)->>'ok')::boolean is not true
     or (public.ai_decide_proposal(v_c, 'enviada', null)->>'ok')::boolean is not true
     or public.ai_decide_proposal(v_c, 'descartada', '')->>'error' is distinct from 'invalid_input'
     or (public.ai_decide_proposal(v_c, 'descartada', 'No salió bien')->>'ok')::boolean is not true
     or public.ai_decide_proposal(v_rej, 'aprobada', null)->>'error' is distinct from 'invalid_state'
     or public.ai_decide_proposal(v_sup, 'aprobada', null)->>'error' is distinct from 'invalid_state' then
    reset role;
    raise exception 'FALLA §4: los estados';
  end if;
  reset role;
  select * into v_row from public.marketing_proposals where id = v_a;
  if v_row.status <> 'publicada' or v_row.chosen_by <> v_admin or v_row.chosen_at is null
     or v_row.published_at is null or v_row.decided_by <> v_admin then
    raise exception 'FALLA §4: quién eligió y cuándo se publicó → %', to_jsonb(v_row);
  end if;
  if (select (status, decline_reason) from public.marketing_proposals where id = v_c)
     is distinct from ('descartada'::text, 'No salió bien'::text)
     or (select status from public.marketing_proposals where id = v_rej) <> 'descartada'
     or (select status from public.marketing_proposals where id = v_sup) <> 'propuesta' then
    raise exception 'FALLA §4: lo descartado y lo del historial';
  end if;
  raise notice 'OK §4: propuesta → aprobada → (enviada →) publicada; lo publicado no se descarta; el historial no se decide';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 5) Quién: las versiones y la edición, por la API
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin  uuid := pg_temp.mk_admin();
  v_client uuid := gen_random_uuid();
  v_staff  uuid := pg_temp.mk_staff(array['marketing.view']);
  v_brief  uuid;
  v_p      uuid;
  v_who    uuid;
  v_role   text;
  v_call   text;
begin
  insert into auth.users (id, email) values (v_client, 'b82-cliente-' || v_client || '@ci.test');
  -- Los privilegios mismos (sin ellos, RLS también daría 42501 y no se notaría):
  -- con RLS, authenticated solo lee y anon nada.
  if not (select relrowsecurity from pg_class where oid = 'public.proposal_versions'::regclass)
     or has_table_privilege('authenticated', 'public.proposal_versions', 'insert, update, delete, truncate, references, trigger')
     or has_table_privilege('anon', 'public.proposal_versions', 'select, insert, update, delete, truncate, references, trigger')
     or not has_table_privilege('authenticated', 'public.proposal_versions', 'select') then
    raise exception 'FALLA §5: proposal_versions con RLS, solo lectura para authenticated y nada para anon';
  end if;
  v_brief := (pg_temp.week('2024-02-05', jsonb_build_array(jsonb_build_object('title', 'Q1')))->>'brief_id')::uuid;
  v_p := pg_temp.pid(v_brief, 'Q1');
  update public.marketing_proposals set status = 'aprobada' where id = v_p;
  insert into public.proposal_scripts (proposal_id, scenes) values (v_p, '[{"from_s":0,"to_s":1,"shot":"a","on_screen":"b","voice":"c"}]');

  -- anon: nada (42501).
  foreach v_call in array array[
    'select count(*) from public.proposal_versions',
    format('select public.ai_edit_proposal(%L, ''{}'')', v_p),
    format('select public.ai_edit_script(%L, ''{}'')', v_p)] loop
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

  -- Un cliente y el personal con marketing.view: no editan y no ven las versiones.
  foreach v_who in array array[v_client, v_staff] loop
    perform pg_temp.as_admin(v_who);
    set local role authenticated;
    if public.ai_edit_proposal(v_p, '{"title":"x"}')->>'error' is distinct from 'forbidden'
       or public.ai_edit_script(v_p, '{"caption":"x"}')->>'error' is distinct from 'forbidden'
       or (select count(*) from public.proposal_versions) <> 0 then
      reset role;
      raise exception 'FALLA §5: % no edita ni ve las versiones', v_who;
    end if;
    reset role;
  end loop;

  -- El dueño ve las versiones, pero ni él las escribe por la API; lo interno no sale.
  foreach v_call in array array[
    format('insert into public.proposal_versions (proposal_id, kind, version, content, author) values (%L, ''proposal'', 9, ''{}'', ''equipo'')', v_p),
    'update public.proposal_versions set version = version',
    'delete from public.proposal_versions',
    format('select public.ai_insert_proposal(%L, ''{}'', null, ''resumen'', null)', v_brief),
    format('select public.ai_add_version(%L, ''proposal'', ''{}'', ''equipo'')', v_p),
    'select public.ai_proposal_snapshot(mp) from public.marketing_proposals mp limit 1',
    'select public.ai_script_snapshot(ps) from public.proposal_scripts ps limit 1'] loop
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
  perform pg_temp.as_admin(v_admin);
  set local role authenticated;
  if (select count(*) from public.proposal_versions where proposal_id = v_p) <> 1 then
    reset role;
    raise exception 'FALLA §5: el dueño ve las versiones';
  end if;
  reset role;
  raise notice 'OK §5: anon no (42501); cliente y personal no editan ni ven; nadie escribe las versiones por la API';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 6) Los prompts del guion (B8.4, migración 20261026020000)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin  uuid := pg_temp.mk_admin();
  v_brief  uuid;
  v_g      uuid;
  v_r      jsonb;
  v_bad    jsonb;
  v_scenes jsonb := '[{"from_s":0,"to_s":2,"shot":"a","on_screen":"","voice":""},{"from_s":2,"to_s":8,"shot":"b","on_screen":"","voice":""}]';
  v_images jsonb := '[{"scene_index":0,"prompt":"El plato"},{"scene_index":1,"prompt":"La parrilla"},{"scene_index":1,"prompt":"El corte"}]';
begin
  v_brief := (pg_temp.week('2024-02-05', jsonb_build_array(jsonb_build_object('title', 'P1')))->>'brief_id')::uuid;
  v_g := pg_temp.pid(v_brief, 'P1');
  update public.marketing_proposals set status = 'aprobada' where id = v_g;

  -- La IA guarda el guion con sus prompts; la foto de la versión los lleva.
  perform pg_temp.as_service();
  v_r := public.ai_save_script(jsonb_build_object('proposal_id', v_g, 'scenes', v_scenes,
    'caption', 'Texto', 'hashtags', '[]'::jsonb, 'duration_s', 8,
    'image_prompts', v_images, 'video_prompt', 'Video vertical'));
  if (v_r->>'version')::int <> 1
     or (select (jsonb_array_length(image_prompts), video_prompt) from public.proposal_scripts where proposal_id = v_g)
        is distinct from (3, 'Video vertical'::text)
     or (pg_temp.ver(v_g, 1, 'script')).content->'image_prompts' <> v_images
     or (pg_temp.ver(v_g, 1, 'script')).content->>'video_prompt' <> 'Video vertical' then
    raise exception 'FALLA §6: el guion con sus prompts → %', v_r;
  end if;
  -- Una Edge Function vieja que no los manda deja la lista vacía y el video en null.
  v_r := public.ai_save_script(jsonb_build_object('proposal_id', v_g, 'scenes', v_scenes, 'duration_s', 8));
  if (v_r->>'ok')::boolean is not true
     or (select (image_prompts, video_prompt) from public.proposal_scripts where proposal_id = v_g)
        is distinct from ('[]'::jsonb, null::text) then
    raise exception 'FALLA §6: sin prompts → %', v_r;
  end if;
  -- Lo que no entra al guardar.
  for v_bad in select * from jsonb_array_elements(jsonb_build_array(
      jsonb_build_object('image_prompts', '[{"scene_index":2,"prompt":"x"}]'::jsonb),
      jsonb_build_object('image_prompts', '[{"scene_index":0,"prompt":"   "}]'::jsonb),
      jsonb_build_object('image_prompts', '[{"scene_index":"0","prompt":"x"}]'::jsonb),
      jsonb_build_object('image_prompts', '[{"scene_index":0.5,"prompt":"x"}]'::jsonb),
      jsonb_build_object('image_prompts', '[{"scene_index":0,"prompt":"x","extra":1}]'::jsonb),
      jsonb_build_object('image_prompts', v_images || '[{"scene_index":0,"prompt":"cuarta"}]'::jsonb),
      jsonb_build_object('image_prompts', jsonb_build_array(jsonb_build_object('scene_index', 0, 'prompt', repeat('x', 1001)))),
      jsonb_build_object('image_prompts', '{"a":1}'::jsonb),
      jsonb_build_object('video_prompt', repeat('v', 1501)),
      jsonb_build_object('video_prompt', ''),
      jsonb_build_object('video_prompt', 5)))
  loop
    v_r := public.ai_save_script(jsonb_build_object('proposal_id', v_g, 'scenes', v_scenes) || v_bad);
    if v_r->>'error' is distinct from 'invalid_input' then
      raise exception 'FALLA §6: guardar % debía ser invalid_input → %', v_bad, v_r;
    end if;
  end loop;

  -- El dueño corrige los prompts: versión nueva con la foto; los inválidos no entran.
  perform pg_temp.as_admin(v_admin);
  set local role authenticated;
  v_r := public.ai_edit_script(v_g, jsonb_build_object('image_prompts', v_images, 'video_prompt', ' Otro video '));
  if (v_r->>'ok')::boolean is not true then
    reset role;
    raise exception 'FALLA §6: corregir los prompts → %', v_r;
  end if;
  for v_bad in select * from jsonb_array_elements(jsonb_build_array(
      jsonb_build_object('image_prompts', '[{"scene_index":5,"prompt":"x"}]'::jsonb),
      jsonb_build_object('image_prompts', 'null'::jsonb),
      jsonb_build_object('video_prompt', jsonb_build_array('x')),
      -- Quitar una escena deja un prompt apuntando a la que ya no existe.
      jsonb_build_object('scenes', '[{"from_s":0,"to_s":2,"shot":"a","on_screen":"","voice":""}]'::jsonb)))
  loop
    v_r := public.ai_edit_script(v_g, v_bad);
    if v_r->>'error' is distinct from 'invalid_input' then
      reset role;
      raise exception 'FALLA §6: editar % debía ser invalid_input → %', v_bad, v_r;
    end if;
  end loop;
  reset role;
  if (select video_prompt from public.proposal_scripts where proposal_id = v_g) <> 'Otro video'
     or (select content->>'video_prompt' from public.proposal_versions
          where proposal_id = v_g and kind = 'script' order by version desc limit 1) <> 'Otro video'
     or not exists (select 1 from public.audit_log where action = 'marketing.script_edited'
                     and target_id = v_g::text and detail->'fields' = '["image_prompts", "video_prompt"]'::jsonb) then
    raise exception 'FALLA §6: la corrección de los prompts y su bitácora';
  end if;
  raise notice 'OK §6: los prompts se guardan, se versionan y se corrigen; lo que no tiene forma no entra';
end $$;
rollback;
