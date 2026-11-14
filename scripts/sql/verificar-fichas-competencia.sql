-- =====================================================================
-- Las fichas de la competencia (D87; migración 20261030032000) · pruebas
-- como postgres (CI y npm run ci:local). Cada bloque va en una transacción
-- que se deshace. Las sesiones se fabrican con los claims (solo contraseña,
-- aal1), como verificar-perfil-de-marca.sql.
--
-- 1) competitor_profiles: el dueño lee las suyas y no las escribe por la
--    API; el personal con marketing.view no las ve y anon recibe 42501.
-- 2) save_competitor_profile: solo el dueño; valida cada campo antes de
--    castear (sin escribir nada que no sirva); ni cuentas propias ni
--    archivadas ni de otro negocio; el día nunca es futuro; sin cambios no
--    escribe; deja marketing.competitor_profile_saved con lo que cambió.
-- 3) ai_week_input v5 (solo service_role; D87 sobre la v4 de D86) manda las
--    fichas de las cuentas activas, de la competencia y sin archivar, sin
--    las notas, y conserva todas las claves de la v3 (la v4 no suma ninguna).
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.session(p_uid uuid, p_aal text, p_amr jsonb)
returns void language sql as $$
  select set_config('request.jwt.claims',
    (jsonb_build_object('sub', p_uid, 'role', 'authenticated', 'aal', p_aal)
      || case when p_amr is null then '{}'::jsonb else jsonb_build_object('amr', p_amr) end)::text,
    true);
$$;
create or replace function pg_temp.weak(p_uid uuid) returns void language sql as $$
  select pg_temp.session(p_uid, 'aal1', jsonb_build_array(jsonb_build_object(
    'method', 'password', 'timestamp', floor(extract(epoch from now())))));
$$;
create or replace function pg_temp.mk_admin() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'd87c-admin-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- Una persona del equipo con los permisos dados (en la sucursal principal).
create or replace function pg_temp.mk_staff(p_keys text[]) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid(); v_role uuid; k text;
begin
  insert into auth.users (id, email) values (v_id, 'd87c-staff-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA D87', 'd87c-staff-' || v_id || '@ci.test', 'active', false);
  insert into public.roles (name) values ('PRUEBA D87 ' || v_id) returning id into v_role;
  foreach k in array p_keys loop
    insert into public.role_permissions (role_id, permission_key) values (v_role, k);
  end loop;
  insert into public.staff_roles (user_id, role_id, branch_id)
  values (v_id, v_role, (select id from public.branches where is_default));
  return v_id;
end $$;
-- Una cuenta vigilada (de la competencia salvo que se diga).
create or replace function pg_temp.account(p_name text, p_own boolean default false)
returns uuid language sql as $$
  insert into public.competitors (name, platform, handle, is_own)
  values ('PRUEBA D87 ' || p_name, 'instagram', 'd87_' || replace(gen_random_uuid()::text, '-', ''), p_own)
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
  v_r := public.save_competitor_profile(p);
  reset role;
  return v_r;
end $$;
create or replace function pg_temp.card(p_id uuid) returns public.competitor_profiles language sql as $$
  select * from public.competitor_profiles where competitor_id = p_id;
$$;

-- ---------------------------------------------------------------------
-- 1) La tabla: el dueño la lee y nadie la escribe por la API
-- ---------------------------------------------------------------------
begin;
update public.app_settings set value = 'false'::jsonb where key = 'admin_mfa_required';
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_staff uuid := pg_temp.mk_staff(array['marketing.view']);
  v_acc   uuid := pg_temp.account('Ficha sembrada');
  v_call  text;
  v_n     int;
begin
  insert into public.competitor_profiles (competitor_id, sector) values (v_acc, 'Antes');
  perform pg_temp.weak(v_admin);
  for v_call in select unnest(array[
      format('insert into public.competitor_profiles (competitor_id, sector) values (%L, ''x'')', pg_temp.account('Otra')),
      'update public.competitor_profiles set sector = ''Por la API''',
      'delete from public.competitor_profiles']) loop
    set local role authenticated;
    begin
      execute v_call;
      reset role;
      raise exception 'FALLA §1: el dueño pudo % por la API', v_call;
    exception when insufficient_privilege then
      reset role;
    end;
  end loop;
  if (pg_temp.card(v_acc)).sector <> 'Antes' then
    raise exception 'FALLA §1: la ficha cambió por la API';
  end if;
  set local role authenticated;
  v_n := (select count(*) from public.competitor_profiles where competitor_id = v_acc);
  reset role;
  if v_n <> 1 then
    raise exception 'FALLA §1: el dueño no lee su ficha (% filas)', v_n;
  end if;
  perform pg_temp.weak(v_staff);
  set local role authenticated;
  v_n := (select count(*) from public.competitor_profiles);
  reset role;
  if v_n <> 0 then
    raise exception 'FALLA §1: el personal con marketing.view lee las fichas';
  end if;
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  begin
    perform count(*) from public.competitor_profiles;
    reset role;
    raise exception 'FALLA §1: anon lee las fichas';
  exception when insufficient_privilege then
    reset role;
  end;
  raise notice 'OK §1: el dueño lee las fichas y no las escribe por la API; el personal no las ve; anon, 42501';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) save_competitor_profile
-- ---------------------------------------------------------------------
begin;
update public.app_settings set value = 'false'::jsonb where key = 'admin_mfa_required';
do $$
declare
  v_admin   uuid := pg_temp.mk_admin();
  v_staff   uuid := pg_temp.mk_staff(array['marketing.view']);
  v_acc     uuid := pg_temp.account('Parrilla vecina');
  v_own     uuid := pg_temp.account('Cuenta propia', true);
  v_arch    uuid := pg_temp.account('Archivada');
  v_other   uuid := gen_random_uuid();
  v_foreign uuid;
  v_today   date := (now() at time zone 'America/Guayaquil')::date;
  v_before  bigint := (select coalesce(max(id), 0) from public.audit_log);
  v_good    jsonb;
  v_bad     jsonb;
  v_r       jsonb;
  v_c       public.competitor_profiles;
  v_audit   public.audit_log%rowtype;
begin
  update public.competitors set archived_at = now() where id = v_arch;
  v_good := jsonb_build_object(
    'competitor_id', v_acc,
    'sector', '  La Carolina ',
    'cuisine', 'Hamburguesas y parrilla',
    'price_range', 'medio',
    'typical_price_usd', 9.5,
    'signature_dishes', jsonb_build_array(
      jsonb_build_object('name', ' Doble queso ', 'price_usd', 8.75),
      jsonb_build_object('name', 'Costillas BBQ')),
    'delivery_apps', jsonb_build_array(' App uno ', 'App dos'),
    'rating', 4.6,
    'rating_count', 812,
    'rating_source', 'google',
    'positioning', 'Se presenta como la parrilla del barrio.',
    'notes', 'Abre los domingos.',
    'observed_on', (v_today - 1)::text);

  -- Quién: el personal (aunque vea Marketing) no llena fichas.
  perform pg_temp.weak(v_staff);
  if pg_temp.code(pg_temp.save(v_good)) <> 'forbidden' then
    raise exception 'FALLA §2: el personal guardó una ficha';
  end if;

  -- Todo lo que no sirve responde invalid_input, sin castear ni escribir.
  perform pg_temp.weak(v_admin);
  foreach v_bad in array array[
      '"no es un objeto"'::jsonb,
      v_good - 'competitor_id',
      v_good || '{"competitor_id": 5}',
      v_good || '{"competitor_id": "no-es-un-uuid"}',
      v_good || jsonb_build_object('competitor_id', v_own),
      v_good || '{"sector": 3}',
      v_good || jsonb_build_object('sector', repeat('s', 121)),
      v_good || jsonb_build_object('cuisine', repeat('c', 121)),
      v_good || jsonb_build_object('positioning', repeat('p', 301)),
      v_good || jsonb_build_object('notes', repeat('n', 1001)),
      v_good || '{"price_range": "carísimo"}',
      v_good || '{"typical_price_usd": "9.50"}',
      v_good || '{"typical_price_usd": 500.01}',
      v_good || '{"typical_price_usd": -1}',
      v_good || '{"typical_price_usd": 9.555}',
      v_good || '{"signature_dishes": "Doble queso"}',
      v_good || '{"signature_dishes": ["Doble queso"]}',
      v_good || '{"signature_dishes": [{"name": ""}]}',
      v_good || '{"signature_dishes": [{"name": 7}]}',
      v_good || '{"signature_dishes": [{"name": "Uno", "price_usd": "8"}]}',
      v_good || '{"signature_dishes": [{"name": "Uno", "price_usd": 501}]}',
      v_good || '{"signature_dishes": [{"name": "Uno"}, {"name": "uno"}]}',
      v_good || jsonb_build_object('signature_dishes', (select jsonb_agg(jsonb_build_object('name', 'Plato ' || g)) from generate_series(1, 11) g)),
      v_good || jsonb_build_object('signature_dishes', jsonb_build_array(jsonb_build_object('name', repeat('d', 81)))),
      v_good || '{"delivery_apps": "App uno"}',
      v_good || '{"delivery_apps": ["A"]}',
      v_good || '{"delivery_apps": ["Uno", "uno"]}',
      v_good || '{"delivery_apps": ["a1", "a2", "a3", "a4", "a5", "a6"]}',
      v_good || '{"rating": "4.6"}',
      v_good || '{"rating": 0.5}',
      v_good || '{"rating": 5.5}',
      v_good || '{"rating": 4.65}',
      v_good || '{"rating_source": "yelp"}',
      v_good || '{"rating_source": null}',
      (v_good - 'rating' - 'rating_source') || '{"rating_count": 3}',
      v_good || '{"rating_count": -1}',
      v_good || '{"rating_count": 2.5}',
      v_good || '{"rating_count": 10000001}',
      v_good || jsonb_build_object('observed_on', (v_today + 1)::text),
      v_good || '{"observed_on": "30/10/2026"}',
      v_good || '{"observed_on": 20261030}',
      jsonb_build_object('competitor_id', v_acc, 'observed_on', v_today::text)
    ] loop
    v_r := pg_temp.save(v_bad);
    if pg_temp.code(v_r) <> 'invalid_input' or v_r->>'message' is null then
      raise exception 'FALLA §2: % debía ser invalid_input → %', v_bad, v_r;
    end if;
  end loop;
  if exists (select 1 from public.competitor_profiles where competitor_id in (v_acc, v_own)) then
    raise exception 'FALLA §2: lo que no sirve se guardó';
  end if;
  -- Una cuenta archivada, una que no existe y la de otro negocio.
  if pg_temp.code(pg_temp.save(v_good || jsonb_build_object('competitor_id', v_arch))) <> 'invalid_state' then
    raise exception 'FALLA §2: se guardó la ficha de una cuenta archivada';
  end if;
  if pg_temp.code(pg_temp.save(v_good || jsonb_build_object('competitor_id', gen_random_uuid()))) <> 'not_found' then
    raise exception 'FALLA §2: una cuenta que no existe no respondió not_found';
  end if;
  insert into public.tenants (id, slug, name)
  values (v_other, 'prueba-d87-' || left(v_other::text, 8), 'PRUEBA D87 otro negocio');
  insert into public.competitors (tenant_id, name, platform, handle)
  values (v_other, 'PRUEBA D87 de otro negocio', 'instagram', 'd87_otro') returning id into v_foreign;
  if pg_temp.code(pg_temp.save(v_good || jsonb_build_object('competitor_id', v_foreign))) <> 'not_found'
     or exists (select 1 from public.competitor_profiles where competitor_id = v_foreign) then
    raise exception 'FALLA §2: se guardó la ficha de una cuenta de otro negocio';
  end if;

  -- Con todo bien: guarda limpio y deja la bitácora con lo que cambió.
  v_r := pg_temp.save(v_good);
  v_c := pg_temp.card(v_acc);
  if pg_temp.code(v_r) <> 'ok'
     or v_c.sector <> 'La Carolina' or v_c.price_range <> 'medio' or v_c.typical_price_usd <> 9.5
     or v_c.signature_dishes <> '[{"name": "Doble queso", "price_usd": 8.75}, {"name": "Costillas BBQ"}]'::jsonb
     or v_c.delivery_apps <> '["App uno", "App dos"]'::jsonb
     or v_c.rating <> 4.6 or v_c.rating_count <> 812 or v_c.rating_source <> 'google'
     or v_c.notes <> 'Abre los domingos.' or v_c.observed_on <> v_today - 1
     or v_c.updated_by <> v_admin or v_c.tenant_id <> public.current_tenant_id() then
    raise exception 'FALLA §2: guardar la ficha → % / %', v_r, to_jsonb(v_c);
  end if;
  select * into v_audit from public.audit_log
   where id > v_before and action = 'marketing.competitor_profile_saved' order by id desc limit 1;
  if v_audit.id is null or v_audit.actor <> v_admin or v_audit.target_id <> v_acc::text
     or v_audit.detail->>'name' <> 'PRUEBA D87 Parrilla vecina'
     or not (v_audit.detail->'changed') @> '["sector", "rating", "notes", "observed_on"]'::jsonb then
    raise exception 'FALLA §2: la bitácora de la ficha → %', to_jsonb(v_audit);
  end if;

  -- Lo mismo otra vez: ok sin escribir ni anotar. Un campo: solo ese.
  v_before := (select max(id) from public.audit_log);
  v_r := pg_temp.save(v_good);
  if pg_temp.code(v_r) <> 'ok' or v_r->'changed' <> '[]'::jsonb
     or exists (select 1 from public.audit_log where id > v_before and action = 'marketing.competitor_profile_saved') then
    raise exception 'FALLA §2: guardar lo mismo escribió → %', v_r;
  end if;
  v_r := pg_temp.save(v_good || '{"price_range": "alto"}');
  if pg_temp.code(v_r) <> 'ok' or v_r->'changed' <> '["price_range"]'::jsonb then
    raise exception 'FALLA §2: cambiar un campo → %', v_r;
  end if;
  -- Sin fecha: hoy en Quito.
  v_r := pg_temp.save((v_good - 'observed_on') || '{"price_range": "alto"}');
  if pg_temp.code(v_r) <> 'ok' or (pg_temp.card(v_acc)).observed_on <> v_today then
    raise exception 'FALLA §2: sin fecha no quedó la de hoy en Quito → %', v_r;
  end if;
  raise notice 'OK §2: solo el dueño; valida antes de castear; ni propias ni archivadas; nunca futura; sin cambios no escribe; bitácora';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) El lote semanal recibe las fichas (sin las notas)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_week   date := (date_trunc('week', now() at time zone 'America/Guayaquil'))::date;
  v_good   uuid := pg_temp.account('Va al lote');
  v_paused uuid := pg_temp.account('En pausa');
  v_arch   uuid := pg_temp.account('Archivada');
  v_own    uuid := pg_temp.account('Propia', true);
  v_other  uuid := gen_random_uuid();
  v_r      jsonb;
  v_cards  jsonb;
  v_key    text;
begin
  update public.competitors set active = false where id = v_paused;
  update public.competitors set archived_at = now() where id = v_arch;
  insert into public.competitor_profiles (competitor_id, sector, rating, rating_source, notes, observed_on)
  select id, 'Sector ' || id, 4.2, 'google', 'Nota privada', current_date - 2
    from unnest(array[v_good, v_paused, v_arch, v_own]) id;
  -- Una ficha de otro negocio tampoco va.
  insert into public.tenants (id, slug, name)
  values (v_other, 'prueba-d87-' || left(v_other::text, 8), 'PRUEBA D87 otro negocio');
  with c as (
    insert into public.competitors (tenant_id, name, platform, handle)
    values (v_other, 'PRUEBA D87 de otro negocio', 'instagram', 'd87_otro') returning id)
  insert into public.competitor_profiles (competitor_id, tenant_id, sector)
  select id, v_other, 'Ajeno' from c;

  -- Solo service_role la ejecuta.
  perform pg_temp.weak(gen_random_uuid());
  set local role authenticated;
  begin
    perform public.ai_week_input(v_week);
    reset role;
    raise exception 'FALLA §3: authenticated ejecutó ai_week_input';
  exception when insufficient_privilege then
    reset role;
  end;

  perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
  set local role service_role;
  v_r := public.ai_week_input(v_week);
  reset role;
  v_cards := (select coalesce(jsonb_agg(e), '[]'::jsonb)
                from jsonb_array_elements(v_r->'competitor_profiles') e
               where e->>'name' like 'PRUEBA D87 %');
  if (v_r->>'ok')::boolean is not true or jsonb_array_length(v_cards) <> 1
     or v_cards->0->>'name' <> 'PRUEBA D87 Va al lote' or v_cards->0->>'platform' <> 'instagram'
     or (v_cards->0->>'rating')::numeric <> 4.2 or v_cards->0->>'rating_source' <> 'google'
     or v_cards->0 ? 'notes' or v_cards->0 ? 'competitor_id' or v_cards->0 ? 'tenant_id' then
    raise exception 'FALLA §3: las fichas del lote → %', v_r->'competitor_profiles';
  end if;
  -- La v5 conserva todas las claves de la v3 (la v4 de D86 no suma ninguna).
  foreach v_key in array array['ok', 'week_start', 'from', 'to', 'posts', 'sales', 'coverage', 'profile',
                               'cap', 'spent', 'month_cap', 'month_spent', 'existing', 'scripts_used',
                               'variants_used', 'quotas', 'notify_email', 'business'] loop
    if not v_r ? v_key then
      raise exception 'FALLA §3: ai_week_input perdió la clave %', v_key;
    end if;
  end loop;
  raise notice 'OK §3: el lote recibe solo las fichas de las cuentas activas de la competencia, sin las notas, y las claves de la v3';
end $$;
rollback;
