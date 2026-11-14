-- =====================================================================
-- El perfil de marca (F-344, D87; migración 20261030030000) · pruebas como
-- postgres (CI y npm run ci:local). Cada bloque va en una transacción que se
-- deshace. Las sesiones se fabrican con los claims (débil: solo contraseña,
-- aal1; fuerte: contraseña y código de la app más vieja de la cuenta, aal2),
-- como verificar-reautenticacion-ajustes.sql.
--
-- 1) D55 para marketing_profile: nadie la escribe por la API, tampoco el
--    dueño con la reautenticación fuerte; él la lee; el personal con
--    marketing.view y anon, no.
-- 2) update_marketing_profile: solo el dueño; la validación va primero (sin
--    castear nada que no sirva); sin cambios no pide nada; con cambios pide
--    el motivo y la reautenticación fuerte; guarda las redes en su orden y
--    los platos insignia con el nombre de la carta; deja
--    marketing.profile_updated con el motivo y lo que cambió.
-- 3) El lote semanal (ai_week_input) recibe las columnas nuevas.
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.session(p_uid uuid, p_aal text, p_amr jsonb, p_session uuid default null)
returns void language sql as $$
  select set_config('request.jwt.claims',
    (jsonb_build_object('sub', p_uid, 'role', 'authenticated', 'aal', p_aal)
      || case when p_amr is null then '{}'::jsonb else jsonb_build_object('amr', p_amr) end
      || case when p_session is null then '{}'::jsonb else jsonb_build_object('session_id', p_session) end)::text,
    true);
$$;
create or replace function pg_temp.amr(p_method text, p_age int) returns jsonb language sql as $$
  select jsonb_build_object('method', p_method, 'timestamp', floor(extract(epoch from now())) - p_age);
$$;
-- La sesión de la app del dueño: su factor verificado de hace 48 horas, subido a aal2.
create or replace function pg_temp.owner_session(p_uid uuid) returns uuid language plpgsql as $$
declare v_factor uuid := gen_random_uuid(); v_session uuid := gen_random_uuid();
begin
  insert into auth.mfa_factors (id, user_id, friendly_name, factor_type, status, created_at, updated_at)
  values (v_factor, p_uid, 'CI D87 ' || v_factor, 'totp', 'verified', now() - interval '48 hours', now());
  insert into auth.sessions (id, user_id, created_at, updated_at, factor_id, aal)
  values (v_session, p_uid, now(), now(), v_factor, 'aal2');
  return v_session;
end $$;
create or replace function pg_temp.strong(p_uid uuid, p_session uuid) returns void language sql as $$
  select pg_temp.session(p_uid, 'aal2',
    jsonb_build_array(pg_temp.amr('totp', 0), pg_temp.amr('password', 0)), p_session);
$$;
create or replace function pg_temp.weak(p_uid uuid) returns void language sql as $$
  select pg_temp.session(p_uid, 'aal1', jsonb_build_array(pg_temp.amr('password', 0)));
$$;
create or replace function pg_temp.mk_admin() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'd87-admin-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- Una persona del equipo con los permisos dados (en la sucursal principal).
create or replace function pg_temp.mk_staff(p_keys text[]) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid(); v_role uuid; k text;
begin
  insert into auth.users (id, email) values (v_id, 'd87-staff-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA D87', 'd87-staff-' || v_id || '@ci.test', 'active', false);
  insert into public.roles (name) values ('PRUEBA D87 ' || v_id) returning id into v_role;
  foreach k in array p_keys loop
    insert into public.role_permissions (role_id, permission_key) values (v_role, k);
  end loop;
  insert into public.staff_roles (user_id, role_id, branch_id)
  values (v_id, v_role, (select id from public.branches where is_default));
  return v_id;
end $$;
create or replace function pg_temp.dish(p_name text) returns uuid language sql as $$
  insert into public.menu_items (name, category, price)
  values ('PRUEBA D87 ' || p_name, (select key from public.menu_categories order by sort_order, key limit 1), 5)
  returning id;
$$;
create or replace function pg_temp.code(p jsonb) returns text language sql as $$
  select case when p->>'ok' = 'true' then 'ok' else coalesce(p->>'error', 'sin_error') end;
$$;
-- La RPC con el rol de la API (los claims ya puestos).
create or replace function pg_temp.save(p jsonb) returns jsonb language plpgsql as $$
declare v_r jsonb;
begin
  set local role authenticated;
  v_r := public.update_marketing_profile(p);
  reset role;
  return v_r;
end $$;
create or replace function pg_temp.profile() returns public.marketing_profile language sql as $$
  select * from public.marketing_profile where tenant_id = public.current_tenant_id();
$$;

-- ---------------------------------------------------------------------
-- 1) D55: la tabla solo se lee
-- ---------------------------------------------------------------------
begin;
update public.app_settings set value = 'false'::jsonb where key = 'admin_mfa_required';
do $$
declare
  v_admin   uuid := pg_temp.mk_admin();
  v_session uuid := pg_temp.owner_session(v_admin);
  v_staff   uuid := pg_temp.mk_staff(array['marketing.view']);
  v_call    text;
  v_n       int;
begin
  delete from public.marketing_profile where tenant_id = public.current_tenant_id();
  insert into public.marketing_profile (tenant_id, audience) values (public.current_tenant_id(), 'Antes');
  perform pg_temp.strong(v_admin, v_session);
  for v_call in select unnest(array[
      'insert into public.marketing_profile (tenant_id, audience) values (gen_random_uuid(), ''x'')',
      'update public.marketing_profile set audience = ''Por la API''',
      'delete from public.marketing_profile']) loop
    set local role authenticated;
    begin
      execute v_call;
      reset role;
      raise exception 'FALLA §1: el dueño pudo % por la API', v_call;
    exception when insufficient_privilege then
      reset role;
    end;
  end loop;
  if (pg_temp.profile()).audience <> 'Antes' then
    raise exception 'FALLA §1: el perfil cambió por la API';
  end if;
  set local role authenticated;
  v_n := (select count(*) from public.marketing_profile);
  reset role;
  if v_n <> 1 then
    raise exception 'FALLA §1: el dueño no lee su perfil (% filas)', v_n;
  end if;
  perform pg_temp.weak(v_staff);
  set local role authenticated;
  v_n := (select count(*) from public.marketing_profile);
  reset role;
  if v_n <> 0 then
    raise exception 'FALLA §1: el personal lee el perfil de marca';
  end if;
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  begin
    perform count(*) from public.marketing_profile;
    reset role;
    raise exception 'FALLA §1: anon lee el perfil de marca';
  exception when insufficient_privilege then
    reset role;
  end;
  raise notice 'OK §1: nadie escribe el perfil por la API; el dueño lo lee; el personal y anon, no';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) update_marketing_profile
-- ---------------------------------------------------------------------
begin;
update public.app_settings set value = 'false'::jsonb where key = 'admin_mfa_required';
do $$
declare
  v_admin   uuid := pg_temp.mk_admin();
  v_session uuid := pg_temp.owner_session(v_admin);
  v_staff   uuid := pg_temp.mk_staff(array['marketing.view']);
  v_burger  uuid := pg_temp.dish('Hamburguesa insignia');
  v_ribs    uuid := pg_temp.dish('Costillas');
  v_gone    uuid := pg_temp.dish('Archivado');
  v_before  bigint := (select coalesce(max(id), 0) from public.audit_log);
  v_good    jsonb;
  v_bad     jsonb;
  v_r       jsonb;
  v_p       public.marketing_profile;
  v_audit   public.audit_log%rowtype;
begin
  delete from public.marketing_profile where tenant_id = public.current_tenant_id();
  update public.menu_items set archived_at = now() where id = v_gone;
  v_good := jsonb_build_object(
    'voice', jsonb_build_object('adjectives', jsonb_build_array(' cercano ', 'directo'),
                                'example_yes', 'Se armó a las 12:03 y a las 12:05 ya no estaba.',
                                'example_no', 'Una experiencia gastronómica premium.'),
    'audience', 'Oficinas del sector y familias el domingo.',
    'niche', '  Parrilla de barrio con hamburguesas armadas al momento.  ',
    'pillars', jsonb_build_array('Detrás de la parrilla', 'El plato de la semana'),
    'never_say', jsonb_build_array('el mejor de Quito'),
    'goals', jsonb_build_array('Más pedidos a domicilio del sector'),
    'active_networks', jsonb_build_array('youtube', 'instagram', 'facebook'),
    'signature_dishes', jsonb_build_array(
      jsonb_build_object('menu_item_id', v_burger, 'why', 'La que más piden'),
      jsonb_build_object('menu_item_id', v_ribs)),
    'team_note', 'Dos personas; grabamos martes y jueves.');

  -- Quién: el personal (aunque vea Marketing) no cambia el perfil.
  perform pg_temp.weak(v_staff);
  if pg_temp.code(pg_temp.save(v_good)) <> 'forbidden' then
    raise exception 'FALLA §2: el personal cambió el perfil de marca';
  end if;

  -- La validación va antes que la reautenticación, y nada que no sirva se castea.
  perform pg_temp.weak(v_admin);
  foreach v_bad in array array[
      '"no es un objeto"'::jsonb,
      v_good || '{"voice": "texto"}',
      v_good || '{"voice": {"adjectives": ["a", "b", "c", "d"]}}',
      v_good || '{"voice": {"adjectives": ["Cercano", "cercano"]}}',
      v_good || '{"voice": {"adjectives": ["c"]}}',
      v_good || jsonb_build_object('voice', jsonb_build_object('example_yes', repeat('x', 201))),
      v_good || '{"voice": {"example_no": 5}}',
      v_good || '{"pillars": ["uno", "dos", "tres", "cuatro", "cinco", "seis", "siete"]}',
      v_good || '{"pillars": "Detrás de la parrilla"}',
      v_good || '{"pillars": [1]}',
      v_good || '{"never_say": ["x"]}',
      v_good || '{"goals": ["ok"]}',
      v_good || jsonb_build_object('audience', repeat('a', 2001)),
      v_good || jsonb_build_object('niche', repeat('n', 501)),
      v_good || '{"niche": 3}',
      v_good || jsonb_build_object('team_note', repeat('t', 301)),
      v_good || '{"active_networks": "instagram"}',
      v_good || '{"active_networks": ["instagram", "myspace"]}',
      v_good || '{"active_networks": [true]}',
      v_good || '{"signature_dishes": "Hamburguesa"}',
      v_good || '{"signature_dishes": ["Hamburguesa"]}',
      v_good || '{"signature_dishes": [{"menu_item_id": "no-es-un-uuid"}]}',
      v_good || jsonb_build_object('signature_dishes', jsonb_build_array(jsonb_build_object('menu_item_id', gen_random_uuid()))),
      v_good || jsonb_build_object('signature_dishes', jsonb_build_array(jsonb_build_object('menu_item_id', v_gone))),
      v_good || jsonb_build_object('signature_dishes', jsonb_build_array(
        jsonb_build_object('menu_item_id', v_burger), jsonb_build_object('menu_item_id', v_burger))),
      v_good || jsonb_build_object('signature_dishes', jsonb_build_array(
        jsonb_build_object('menu_item_id', v_burger, 'why', repeat('w', 161)))),
      v_good || jsonb_build_object('signature_dishes', (select jsonb_agg(jsonb_build_object('menu_item_id', v_burger)) from generate_series(1, 6)))
    ] loop
    v_r := pg_temp.save(v_bad);
    if pg_temp.code(v_r) <> 'invalid_input' or v_r->>'message' is null then
      raise exception 'FALLA §2: % debía ser invalid_input → %', v_bad, v_r;
    end if;
  end loop;
  if pg_temp.profile() is not null then
    raise exception 'FALLA §2: lo que no sirve se guardó';
  end if;

  -- Con cambios: sin la reautenticación fuerte (o sin motivo) se pide el cuadro.
  if pg_temp.code(pg_temp.save(v_good || '{"reason": "Lo pidió el dueño"}')) <> 'reauth_required' then
    raise exception 'FALLA §2: la sesión débil guardó el perfil';
  end if;
  perform pg_temp.strong(v_admin, v_session);
  if pg_temp.code(pg_temp.save(v_good)) <> 'reauth_required' then
    raise exception 'FALLA §2: sin motivo no se pidió el cuadro';
  end if;
  if pg_temp.code(pg_temp.save(v_good || '{"reason": "no"}')) <> 'invalid_input' then
    raise exception 'FALLA §2: un motivo de 2 caracteres pasó';
  end if;
  -- El motivo es un texto: un objeto, un arreglo o un número no pasan como
  -- su JSON (validar antes de castear), aunque la sesión sea fuerte.
  foreach v_bad in array array[
      v_good || '{"reason": {"a": 1}}',
      v_good || '{"reason": ["Lo pidió el dueño"]}',
      v_good || '{"reason": 12345}',
      v_good || '{"reason": true}'] loop
    v_r := pg_temp.save(v_bad);
    if pg_temp.code(v_r) <> 'invalid_input' or v_r->>'message' not like '%motivo%' then
      raise exception 'FALLA §2: un motivo que no es texto → % / %', v_bad, v_r;
    end if;
  end loop;
  if pg_temp.profile() is not null then
    raise exception 'FALLA §2: el perfil se guardó sin la reautenticación o sin motivo';
  end if;

  -- Con los dos: guarda limpio, las redes en su orden y los platos con su nombre.
  v_r := pg_temp.save(v_good || '{"reason": "  Primer perfil de la marca  "}');
  v_p := pg_temp.profile();
  if pg_temp.code(v_r) <> 'ok'
     or v_p.voice <> '{"adjectives": ["cercano", "directo"], "example_no": "Una experiencia gastronómica premium.", "example_yes": "Se armó a las 12:03 y a las 12:05 ya no estaba."}'::jsonb
     or v_p.niche <> 'Parrilla de barrio con hamburguesas armadas al momento.'
     or v_p.active_networks <> '["instagram", "facebook", "youtube"]'::jsonb
     or v_p.signature_dishes <> jsonb_build_array(
          jsonb_build_object('menu_item_id', v_burger, 'name', 'PRUEBA D87 Hamburguesa insignia', 'why', 'La que más piden'),
          jsonb_build_object('menu_item_id', v_ribs, 'name', 'PRUEBA D87 Costillas'))
     or v_p.team <> '[{"note": "Dos personas; grabamos martes y jueves."}]'::jsonb
     or v_p.pillars <> '["Detrás de la parrilla", "El plato de la semana"]'::jsonb
     or v_p.updated_by <> v_admin then
    raise exception 'FALLA §2: guardar el perfil → % / %', v_r, to_jsonb(v_p);
  end if;
  select * into v_audit from public.audit_log
   where id > v_before and action = 'marketing.profile_updated' order by id desc limit 1;
  if v_audit.id is null or v_audit.actor <> v_admin or v_audit.detail->>'reason' <> 'Primer perfil de la marca'
     or not (v_audit.detail->'changed') @> '["voice", "niche", "active_networks", "signature_dishes", "team"]'::jsonb then
    raise exception 'FALLA §2: la bitácora del perfil → %', to_jsonb(v_audit);
  end if;

  -- Sin cambios (ni motivo) no se pide nada ni se escribe la bitácora, aunque la sesión sea débil.
  perform pg_temp.weak(v_admin);
  v_before := (select max(id) from public.audit_log);
  v_r := pg_temp.save(v_good);
  if pg_temp.code(v_r) <> 'ok' or v_r->'changed' <> '[]'::jsonb
     or exists (select 1 from public.audit_log where id > v_before and action = 'marketing.profile_updated') then
    raise exception 'FALLA §2: guardar lo mismo pidió algo o escribió → %', v_r;
  end if;

  -- Un cambio de un campo dice solo ese campo; vaciarlo todo deja la voz en {}.
  perform pg_temp.strong(v_admin, v_session);
  v_r := pg_temp.save(v_good || '{"niche": "Otro nicho", "reason": "Cambió el nicho"}');
  if pg_temp.code(v_r) <> 'ok' or v_r->'changed' <> '["niche"]'::jsonb then
    raise exception 'FALLA §2: lo que cambió → %', v_r;
  end if;
  v_r := pg_temp.save('{"reason": "Empezar de cero"}');
  v_p := pg_temp.profile();
  if pg_temp.code(v_r) <> 'ok' or v_p.voice <> '{}'::jsonb or v_p.niche is not null
     or v_p.pillars <> '[]'::jsonb or v_p.signature_dishes <> '[]'::jsonb or v_p.team <> '[]'::jsonb then
    raise exception 'FALLA §2: vaciar el perfil → % / %', v_r, to_jsonb(v_p);
  end if;
  raise notice 'OK §2: solo el dueño; valida antes; sin cambios no pide nada; con cambios, motivo y reautenticación; bitácora';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) El lote semanal recibe el perfil con las columnas nuevas
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_week date := (date_trunc('week', now() at time zone 'America/Guayaquil'))::date;
  v_r    jsonb;
begin
  delete from public.marketing_profile where tenant_id = public.current_tenant_id();
  insert into public.marketing_profile (tenant_id, niche, active_networks, signature_dishes)
  values (public.current_tenant_id(), 'Parrilla de barrio', '["instagram"]',
          '[{"menu_item_id": "00000000-0000-0000-0000-000000000000", "name": "Plato"}]');
  perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
  v_r := public.ai_week_input(v_week);
  if (v_r->>'ok')::boolean is not true
     or v_r->'profile'->>'niche' <> 'Parrilla de barrio'
     or v_r->'profile'->'active_networks' <> '["instagram"]'::jsonb
     or v_r->'profile'->'signature_dishes'->0->>'name' <> 'Plato'
     or v_r->'profile' ? 'tenant_id' or v_r->'profile' ? 'updated_by' then
    raise exception 'FALLA §3: el perfil del lote semanal → %', v_r->'profile';
  end if;
  raise notice 'OK §3: el lote semanal recibe el nicho, las redes y los platos insignia';
end $$;
rollback;
