-- =====================================================================
-- 6.5 · Las alergias en la cuenta, «listas pero apagadas» (B6.3, migración
-- 20261024030000, docs/02) · pruebas como postgres (CI). Cada bloque va en
-- una transacción que se deshace.
--
-- 1) Apagado: leer y guardar responden feature_off; revocar sí funciona;
--    los permisos (el público no ejecuta nada; lo interno, nadie).
-- 2) Encendido: guardar pide la autorización y alergias de la lista (sin
--    repetir, tantas como tenga el tipo: 14 desde D129); leer devuelve lo propio.
-- 3) RLS: cada quien lee solo su fila; ni el personal ni el dueño leen las
--    ajenas; nadie escribe la tabla por la API.
-- 4) Revocar y guardar «ninguna» borran en el acto.
-- 5) La conservación borra las de 24 meses sin pedidos ni cambios y deja
--    las demás; eliminar la cuenta las borra; export_my_data las incluye.
-- 6) F-491: la cuenta guarda todas las alergias del tipo (la tabla las
--    admite; sin la migración 20261105150000, 13 o 14 rompían la restricción).
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    case when p_uid is null then ''
         else jsonb_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal1')::text end,
    true);
$$;
create or replace function pg_temp.mk_user(p_role text) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'alergias-' || v_id || '@ci.test');
  update public.profiles set role = p_role::public.profile_role where id = v_id;
  return v_id;
end $$;
-- Personal con permisos de Órdenes en la sucursal principal.
create or replace function pg_temp.mk_staff() returns uuid language plpgsql as $$
declare v_id uuid := pg_temp.mk_user('personal'); v_role uuid;
begin
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA personal', 'alergias-staff-' || v_id || '@ci.test', 'active', false);
  insert into public.roles (name) values ('PRUEBA rol ' || v_id) returning id into v_role;
  insert into public.role_permissions (role_id, permission_key)
  values (v_role, 'orders.view'), (v_role, 'orders.history');
  insert into public.staff_roles (user_id, role_id, branch_id)
  values (v_id, v_role, (select id from public.branches where is_default));
  return v_id;
end $$;
create or replace function pg_temp.switch(p_on boolean) returns void language sql as $$
  insert into public.app_settings (key, value) values ('allergens_in_account_enabled', to_jsonb(p_on))
  on conflict (key) do update set value = excluded.value;
$$;
create or replace function pg_temp.save(p_list text[], p_consent boolean) returns jsonb language sql as $$
  select public.save_my_allergens(jsonb_build_object('allergens', to_jsonb(p_list), 'consent', p_consent));
$$;

-- ---------------------------------------------------------------------
-- 1) Apagado
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_cli uuid := pg_temp.mk_user('cliente');
  f     text;
  r     jsonb;
begin
  perform pg_temp.switch(false);
  perform pg_temp.as_user(v_cli);
  if public.get_my_allergens()->>'error' <> 'feature_off'
     or pg_temp.save(array['gluten'], true)->>'error' <> 'feature_off' then
    raise exception 'FALLA §1a: apagado, leer y guardar responden feature_off';
  end if;
  -- Una fila de antes de apagarlo: revocar igual la borra.
  insert into public.profile_allergens (user_id, allergens) values (v_cli, array['mani']::public.allergen[]);
  -- Apagado, Mi cuenta igual sabe que hay algo guardado (para ofrecer borrarlo).
  if (public.get_my_allergens()->>'has_saved')::boolean is not true then
    raise exception 'FALLA §1b: apagado, has_saved dice que hay alergias guardadas';
  end if;
  -- Primero la llamada y después la mirada: en un «or» Postgres no promete el orden.
  r := public.forget_my_allergens();
  if (r->>'forgotten')::boolean is not true
     or exists (select 1 from public.profile_allergens where user_id = v_cli) then
    raise exception 'FALLA §1b: revocar funciona también apagado';
  end if;
  perform pg_temp.as_user(null);
  if public.get_my_allergens()->>'error' <> 'forbidden' then
    raise exception 'FALLA §1c: sin sesión, forbidden';
  end if;
  foreach f in array array['public.get_my_allergens()', 'public.save_my_allergens(jsonb)', 'public.forget_my_allergens()'] loop
    if has_function_privilege('anon', f, 'EXECUTE') or not has_function_privilege('authenticated', f, 'EXECUTE') then
      raise exception 'FALLA §1d: % es solo para quien inicia sesión', f;
    end if;
  end loop;
  if has_function_privilege('anon', 'public.allergens_in_account_enabled()', 'EXECUTE')
     or has_function_privilege('authenticated', 'public.allergens_in_account_enabled()', 'EXECUTE') then
    raise exception 'FALLA §1e: allergens_in_account_enabled es interna';
  end if;
  if has_table_privilege('anon', 'public.profile_allergens', 'SELECT')
     or has_table_privilege('authenticated', 'public.profile_allergens', 'INSERT')
     or has_table_privilege('authenticated', 'public.profile_allergens', 'UPDATE')
     or has_table_privilege('authenticated', 'public.profile_allergens', 'DELETE') then
    raise exception 'FALLA §1f: la tabla no se escribe por la API ni la lee el público';
  end if;
  if public.validate_app_setting('allergens_in_account_enabled', to_jsonb(true)) is not null
     or public.validate_app_setting('allergens_in_account_enabled', to_jsonb('si'::text)) is null then
    raise exception 'FALLA §1g: el interruptor es true o false';
  end if;
  raise notice 'OK §1: apagado responde feature_off, revocar funciona, permisos y el interruptor';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) Encendido: guardar y leer
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_cli uuid := pg_temp.mk_user('cliente');
  r     jsonb;
begin
  perform pg_temp.switch(true);
  perform pg_temp.as_user(v_cli);
  if pg_temp.save(array['gluten', 'kryptonita'], true)->>'error' <> 'invalid_input'
     or public.save_my_allergens(jsonb_build_object('allergens', jsonb_build_array(1)))->>'error' <> 'invalid_input'
     or public.save_my_allergens('{"allergens": "gluten"}'::jsonb)->>'error' <> 'invalid_input'
     or pg_temp.save(array(select unnest(enum_range(null::public.allergen))::text) || array['gluten'], true)->>'error' <> 'invalid_input' then
    raise exception 'FALLA §2a: solo alergias de la lista, como mucho 12';
  end if;
  r := pg_temp.save(array['gluten', 'mani'], false);
  if r->>'error' <> 'consent_required'
     or exists (select 1 from public.profile_allergens where user_id = v_cli) then
    raise exception 'FALLA §2b: sin la autorización no se guarda';
  end if;
  r := pg_temp.save(array['mani', 'gluten', 'mani'], true);
  if (r->>'ok')::boolean is not true
     or (select cardinality(allergens) from public.profile_allergens where user_id = v_cli) <> 2 then
    raise exception 'FALLA §2c: con la autorización se guardan, sin repetir: %', r;
  end if;
  r := public.get_my_allergens();
  if (r->>'ok')::boolean is not true or jsonb_array_length(r->'allergens') <> 2
     or r->>'consented_at' is null then
    raise exception 'FALLA §2d: leer devuelve lo propio y cuándo lo autorizó: %', r;
  end if;
  if not exists (select 1 from public.audit_log where action = 'account.allergens_saved'
                  and target_id = v_cli::text and detail ? 'count' and not detail ? 'allergens') then
    raise exception 'FALLA §2e: la bitácora sabe que cambió, no cuáles';
  end if;
  raise notice 'OK §2: encendido guarda con autorización y de la lista; leer devuelve lo propio';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) RLS: solo la propia fila
-- ---------------------------------------------------------------------
begin;
create temp table t_ids (cli uuid, other uuid, staff uuid, owner uuid);
create temp table t_seen (who text, n int);
grant select, insert on t_ids, t_seen to authenticated;
do $$
declare
  v_cli   uuid := pg_temp.mk_user('cliente');
  v_other uuid := pg_temp.mk_user('cliente');
begin
  insert into public.profile_allergens (user_id, allergens) values
    (v_cli, array['gluten']::public.allergen[]), (v_other, array['mani']::public.allergen[]);
  insert into t_ids values (v_cli, v_other, pg_temp.mk_staff(), pg_temp.mk_user('admin'));
end $$;
select pg_temp.as_user(cli) from t_ids;
set local role authenticated;
insert into t_seen select 'cliente', count(*) from public.profile_allergens;
reset role;
select pg_temp.as_user(staff) from t_ids;
set local role authenticated;
insert into t_seen select 'personal', count(*) from public.profile_allergens;
reset role;
select pg_temp.as_user(owner) from t_ids;
set local role authenticated;
insert into t_seen select 'dueño', count(*) from public.profile_allergens;
reset role;
do $$
begin
  if (select n from t_seen where who = 'cliente') <> 1
     or (select n from t_seen where who = 'personal') <> 0
     or (select n from t_seen where who = 'dueño') <> 0 then
    raise exception 'FALLA §3a: el cliente ve solo la suya; el personal y el dueño, ninguna: %',
      (select jsonb_object_agg(who, n) from t_seen);
  end if;
end $$;
select pg_temp.as_user(cli) from t_ids;
set local role authenticated;
do $$
begin
  begin
    insert into public.profile_allergens (user_id, allergens)
    values ((select cli from t_ids), array['huevo']::public.allergen[]);
    raise exception 'FALLA §3b: el cliente no escribe la tabla por la API';
  exception when insufficient_privilege then
    null;
  end;
end $$;
reset role;
do $$ begin raise notice 'OK §3: cada quien lee solo su fila; ni el personal ni el dueño; nadie escribe por la API'; end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) Revocar y guardar «ninguna»
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_cli uuid := pg_temp.mk_user('cliente');
  r     jsonb;
  r2    jsonb;
begin
  perform pg_temp.switch(true);
  perform pg_temp.as_user(v_cli);
  perform pg_temp.save(array['gluten'], true);
  r := pg_temp.save(array[]::text[], false);
  if r->>'ok' <> 'true' or exists (select 1 from public.profile_allergens where user_id = v_cli) then
    raise exception 'FALLA §4a: guardar ninguna las olvida (sin pedir autorización)';
  end if;
  perform pg_temp.save(array['huevo'], true);
  r := public.forget_my_allergens();
  r2 := public.forget_my_allergens();
  if (r->>'forgotten')::boolean is not true
     or exists (select 1 from public.profile_allergens where user_id = v_cli)
     or (r2->>'forgotten')::boolean is not false then
    raise exception 'FALLA §4b: revocar borra en el acto (y otra vez no hay nada)';
  end if;
  raise notice 'OK §4: revocar y guardar «ninguna» borran en el acto';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 5) Conservación, eliminar la cuenta y exportar
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_old    uuid := pg_temp.mk_user('cliente');
  v_buyer  uuid := pg_temp.mk_user('cliente');
  v_recent uuid := pg_temp.mk_user('cliente');
  v_leave  uuid := pg_temp.mk_user('cliente');
  r        jsonb;
  v_run    jsonb;
begin
  insert into public.profile_allergens (user_id, allergens, consented_at, updated_at) values
    (v_old,    array['gluten']::public.allergen[], now() - interval '25 months', now() - interval '25 months'),
    (v_buyer,  array['mani']::public.allergen[],   now() - interval '25 months', now() - interval '25 months'),
    (v_recent, array['huevo']::public.allergen[],  now() - interval '1 month',   now() - interval '1 month'),
    (v_leave,  array['soya']::public.allergen[],   now(), now());
  -- Quien pidió hace un mes conserva las suyas aunque las guardó hace 25.
  insert into public.orders (customer_name, order_type, payment_method, status, subtotal, total, customer_id, created_at)
  values ('PRUEBA alergias', 'para_llevar', 'efectivo', 'entregado', 4, 4, v_buyer, now() - interval '1 month');
  v_run := public.run_scheduled_retention('manual');
  if (v_run->>'ok')::boolean is not true
     or exists (select 1 from public.profile_allergens where user_id = v_old)
     or not exists (select 1 from public.profile_allergens where user_id = v_buyer)
     or not exists (select 1 from public.profile_allergens where user_id = v_recent)
     or (v_run->>'allergen_profiles_deleted')::int < 1
     or (select allergen_profiles_deleted from public.retention_runs where id = (v_run->>'run_id')::bigint) < 1 then
    raise exception 'FALLA §5a: la conservación borra las de 24 meses sin pedidos ni cambios y deja las demás: %', v_run;
  end if;
  -- Lo exporta quien las tiene.
  perform pg_temp.as_user(v_leave);
  r := public.export_my_data();
  if r->'allergens'->'allergens' <> '["soya"]'::jsonb or r->'allergens'->>'consented_at' is null then
    raise exception 'FALLA §5b: export_my_data incluye las alergias y cuándo se autorizaron: %', r->'allergens';
  end if;
  -- Eliminar la cuenta las borra.
  r := public.delete_my_account();
  perform pg_temp.as_user(null);
  if (r->>'ok')::boolean is not true or exists (select 1 from public.profile_allergens where user_id = v_leave) then
    raise exception 'FALLA §5c: eliminar la cuenta borra sus alergias: %', r;
  end if;
  raise notice 'OK §5: la conservación (24 meses sin pedidos), exportar y eliminar la cuenta';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 6) F-491: la cuenta guarda todas las alergias del tipo (migración 20261105150000)
-- ---------------------------------------------------------------------
-- save_my_allergens acepta tantas como tenga el tipo (D129) y la tabla
-- también: con todas las del tipo se guarda y responde {ok:true}, no un error
-- de la restricción. Si el tipo crece y profile_allergens_count no, falla aquí.
begin;
do $$
declare
  v_cli uuid := pg_temp.mk_user('cliente');
  v_all text[] := array(select unnest(enum_range(null::public.allergen))::text);
  r     jsonb;
begin
  perform pg_temp.switch(true);
  perform pg_temp.as_user(v_cli);
  r := pg_temp.save(v_all, true);
  if (r->>'ok')::boolean is not true
     or (select cardinality(allergens) from public.profile_allergens where user_id = v_cli) <> cardinality(v_all) then
    raise exception 'FALLA §6: la cuenta guarda las % alergias del tipo: %', cardinality(v_all), r;
  end if;
  raise notice 'OK §6: la cuenta guarda todas las alergias del tipo (F-491)';
end $$;
rollback;
