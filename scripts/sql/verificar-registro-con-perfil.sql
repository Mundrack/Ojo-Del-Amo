-- =====================================================================
-- F-238 · La cuenta sin perfil y su reparación (ARQ-15 de docs/11;
-- migración 20261028016000, docs/02 y docs/06) · pruebas como postgres
-- (CI). Cada bloque va en una transacción que se deshace.
--
-- handle_new_user atrapa cualquier error para que el registro nunca falle,
-- así que una cuenta podía nacer sin perfil y nada lo reparaba.
-- 1) ensure_my_profile crea el perfil que falta (cliente, con el correo de
--    Auth); la segunda llamada no cambia nada; sin sesión, forbidden; con
--    la sesión de una cuenta borrada, not_found.
-- 2) El público no la ejecuta (anon, sin EXECUTE); quien inicia sesión sí,
--    y ve su perfil por RLS.
-- 3) staff_account_complete con una cuenta sin perfil lanza y deshace el
--    alta entera (la ficha sigue pendiente y abort la borra); con perfil,
--    la cuenta pasa a personal como siempre.
-- 4) handle_new_user con el perfil ya creado no falla ni lo pisa, y ya no
--    calla unique_violation (solo «el perfil ya existe»).
-- 5) Nadie crea perfiles por la API: una cuenta sin perfil recibe 42501
--    con cualquier correo, también con uno que ya tiene perfil (no toma un
--    correo ajeno ni sirve para saber si un correo tiene cuenta).
-- 6) Un correo que ya está en otro perfil no se repara solo:
--    ensure_my_profile responde internal_error y la cuenta sigue sin perfil.
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    case when p_uid is null then ''
         else jsonb_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal1')::text end,
    true);
$$;
-- Una cuenta de Auth; handle_new_user le crea su perfil de cliente.
create or replace function pg_temp.mk_user() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'f238-' || v_id || '@ci.test');
  return v_id;
end $$;
-- Lo que queda cuando handle_new_user no pudo crear el perfil.
create or replace function pg_temp.mk_user_without_profile() returns uuid language plpgsql as $$
declare v_id uuid := pg_temp.mk_user();
begin
  delete from public.profiles where id = v_id;
  return v_id;
end $$;

-- ---------------------------------------------------------------------
-- 1) ensure_my_profile repara una vez y después no cambia nada
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_cli   uuid := pg_temp.mk_user_without_profile();
  v_role  text;
  v_email text;
  r       jsonb;
begin
  perform pg_temp.as_user(v_cli);
  r := public.ensure_my_profile();
  select p.role::text, p.email into v_role, v_email from public.profiles p where p.id = v_cli;
  if (r->>'ok')::boolean is not true or (r->>'created')::boolean is not true
     or v_role is distinct from 'cliente' or v_email is distinct from 'f238-' || v_cli || '@ci.test' then
    raise exception 'FALLA 1a: sin perfil, ensure_my_profile lo crea como cliente con el correo de Auth: % (rol %)', r, v_role;
  end if;

  -- La persona corrige su nombre; la segunda llamada no lo pisa ni duplica nada.
  update public.profiles set full_name = 'PRUEBA F-238' where id = v_cli;
  r := public.ensure_my_profile();
  if (r->>'ok')::boolean is not true or (r->>'created')::boolean is not false
     or (select count(*) from public.profiles where id = v_cli) <> 1
     or (select full_name from public.profiles where id = v_cli) is distinct from 'PRUEBA F-238' then
    raise exception 'FALLA 1b: con el perfil ya creado, ensure_my_profile no cambia nada: %', r;
  end if;

  perform pg_temp.as_user(null);
  if public.ensure_my_profile()->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA 1c: sin sesión, forbidden';
  end if;

  -- La sesión de una cuenta que ya no existe: no hay a quién crearle perfil.
  perform pg_temp.as_user(gen_random_uuid());
  if public.ensure_my_profile()->>'error' is distinct from 'not_found' then
    raise exception 'FALLA 1d: con la sesión de una cuenta borrada, not_found';
  end if;
  raise notice 'OK 1: ensure_my_profile crea el perfil que falta (cliente, con el correo de Auth) y después no cambia nada';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) Permisos: el público no la ejecuta; quien inicia sesión, sí
-- ---------------------------------------------------------------------
begin;
do $$
begin
  if has_function_privilege('anon', 'public.ensure_my_profile()', 'EXECUTE')
     or not has_function_privilege('authenticated', 'public.ensure_my_profile()', 'EXECUTE') then
    raise exception 'FALLA 2a: ensure_my_profile es solo para quien inicia sesión';
  end if;
end $$;
set local role anon;
do $$
begin
  begin
    perform public.ensure_my_profile();
    raise exception 'FALLA 2b: anon no ejecuta ensure_my_profile';
  exception when insufficient_privilege then
    null;
  end;
end $$;
reset role;
-- La llamada de verdad, con el rol de la API.
create temp table t_case (cli uuid, res jsonb, seen int);
grant select, update on t_case to authenticated;
do $$ begin insert into t_case (cli) values (pg_temp.mk_user_without_profile()); end $$;
select pg_temp.as_user(cli) from t_case;
set local role authenticated;
update t_case set res = public.ensure_my_profile();
update t_case set seen = (select count(*) from public.profiles where id = t_case.cli and role = 'cliente');
reset role;
do $$
begin
  if (select (res->>'created')::boolean from t_case) is not true or (select seen from t_case) <> 1 then
    raise exception 'FALLA 2c: como authenticated, crea el perfil y la persona lo ve por RLS: %',
      (select to_jsonb(t) from t_case t);
  end if;
  raise notice 'OK 2: el público no ejecuta ensure_my_profile; quien inicia sesión sí y ve su perfil';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) staff_account_complete: sin perfil el alta se deshace
-- ---------------------------------------------------------------------
begin;
do $$
declare
  -- Quien da el alta: el permiso ya lo revisó staff_account_authorize.
  v_owner  uuid := pg_temp.mk_user();
  v_new    uuid := pg_temp.mk_user_without_profile();
  v_member uuid;
  v_status text;
  v_user   uuid;
  r        jsonb;
begin
  insert into public.staff_members (full_name, email, status)
  values ('PRUEBA F-238', 'f238-staff-' || v_new || '@ci.test', 'pending')
  returning id into v_member;
  begin
    r := public.staff_account_complete('create', v_member, v_new, v_owner);
    raise exception 'FALLA 3a: sin perfil, el alta no puede terminar bien: %', r;
  exception when others then
    if sqlerrm not like 'La cuenta % no tiene perfil' then
      raise;
    end if;
  end;
  select status, user_id into v_status, v_user from public.staff_members where id = v_member;
  if v_status is distinct from 'pending' or v_user is not null
     or exists (select 1 from public.profiles where id = v_new) then
    raise exception 'FALLA 3b: el alta se deshace entera (la ficha sigue pendiente, sin cuenta): % %', v_status, v_user;
  end if;
  -- Lo que hace después la Edge Function cuando borrar la cuenta de Auth sale
  -- bien: la borra y cierra con abort.
  delete from auth.users where id = v_new;
  r := public.staff_account_complete('abort', v_member, null, v_owner);
  if (r->>'ok')::boolean is not true or exists (select 1 from public.staff_members where id = v_member) then
    raise exception 'FALLA 3c: abort borra la ficha pendiente: %', r;
  end if;

  -- Con perfil, el alta termina como siempre y la cuenta pasa a personal.
  v_new := pg_temp.mk_user();
  insert into public.staff_members (full_name, email, status)
  values ('PRUEBA F-238 bis', 'f238-staff-' || v_new || '@ci.test', 'pending')
  returning id into v_member;
  r := public.staff_account_complete('create', v_member, v_new, v_owner);
  if (r->>'ok')::boolean is not true
     or (select role::text from public.profiles where id = v_new) is distinct from 'personal'
     or (select status from public.staff_members where id = v_member) is distinct from 'active' then
    raise exception 'FALLA 3d: con perfil, el alta termina y la cuenta pasa a personal: %', r;
  end if;
  raise notice 'OK 3: sin perfil, staff_account_complete lanza y el alta se deshace; con perfil, sigue como siempre';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) handle_new_user con el perfil ya creado
-- ---------------------------------------------------------------------
-- La llave foránea de profiles no deja crear el perfil antes que la cuenta,
-- así que la prueba dispara la misma función desde una tabla temporal con
-- las columnas que lee de auth.users (id, email y raw_user_meta_data).
begin;
create temp table t_new_users (id uuid, email text, raw_user_meta_data jsonb);
create trigger t_new_users_profile after insert on t_new_users
  for each row execute function public.handle_new_user();
do $$
declare
  v_id uuid := pg_temp.mk_user();
begin
  update public.profiles set full_name = 'PRUEBA F-238 original' where id = v_id;
  insert into t_new_users values (v_id, 'otra-' || v_id || '@ci.test', '{"full_name": "Otro nombre"}'::jsonb);
  if (select count(*) from public.profiles where id = v_id) <> 1
     or (select full_name from public.profiles where id = v_id) is distinct from 'PRUEBA F-238 original'
     or (select email from public.profiles where id = v_id) is distinct from 'f238-' || v_id || '@ci.test' then
    raise exception 'FALLA 4a: con el perfil ya creado, handle_new_user no falla ni lo pisa';
  end if;
  -- Solo «el perfil ya existe» pasa en silencio: otro error llega al WARNING.
  if (select position('on conflict (id) do nothing' in prosrc) = 0 or position('unique_violation' in prosrc) > 0
        from pg_proc where oid = 'public.handle_new_user()'::regprocedure) then
    raise exception 'FALLA 4b: handle_new_user ya no calla unique_violation (on conflict (id) do nothing)';
  end if;
  raise notice 'OK 4: handle_new_user con el perfil ya creado no falla ni lo pisa; ya no calla unique_violation';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 5) Nadie crea perfiles por la API
-- ---------------------------------------------------------------------
begin;
do $$
begin
  if has_any_column_privilege('anon', 'public.profiles', 'INSERT')
     or has_any_column_privilege('authenticated', 'public.profiles', 'INSERT')
     or exists (select 1 from pg_policies
                 where schemaname = 'public' and tablename = 'profiles' and cmd in ('INSERT', 'ALL')) then
    raise exception 'FALLA 5a: profiles no se inserta por la API (ni el privilegio ni una policy de INSERT)';
  end if;
  -- El control: «Mi cuenta» sigue leyendo y corrigiendo el propio perfil.
  if not has_table_privilege('authenticated', 'public.profiles', 'SELECT')
     or not has_table_privilege('authenticated', 'public.profiles', 'UPDATE') then
    raise exception 'FALLA 5a: authenticated sigue leyendo y editando su perfil';
  end if;
end $$;
-- Una cuenta sin perfil prueba el INSERT directo con el rol de la API:
-- primero con el correo de otro perfil y después con uno libre. Como
-- postgres, guard_profile no corre (session_user): aquí se prueban el
-- privilegio y la policy.
create temp table t_direct (cli uuid, taken text, taken_state text, free_state text);
grant select, update on t_direct to authenticated;
do $$
declare v_other uuid := pg_temp.mk_user();
begin
  insert into t_direct (cli, taken)
  values (pg_temp.mk_user_without_profile(), 'f238-' || v_other || '@ci.test');
end $$;
select pg_temp.as_user(cli) from t_direct;
set local role authenticated;
do $$
declare
  v_cli   uuid;
  v_taken text;
begin
  select cli, taken into v_cli, v_taken from t_direct;
  begin
    insert into public.profiles (id, email) values (v_cli, v_taken);
    update t_direct set taken_state = 'creado';
  exception when others then
    update t_direct set taken_state = sqlstate;
  end;
  begin
    insert into public.profiles (id, email) values (v_cli, 'f238-ajeno-' || v_cli || '@ci.test');
    update t_direct set free_state = 'creado';
  exception when others then
    update t_direct set free_state = sqlstate;
  end;
end $$;
reset role;
do $$
begin
  -- Sin la migración: 23505 con el correo ajeno (profiles_email_key decía
  -- que existe) y 'creado' con el libre.
  if (select taken_state from t_direct) is distinct from '42501'
     or (select free_state from t_direct) is distinct from '42501'
     or exists (select 1 from public.profiles p join t_direct t on t.cli = p.id) then
    raise exception 'FALLA 5b: sin perfil, el INSERT directo da 42501 con cualquier correo y no crea nada: %',
      (select to_jsonb(t) from t_direct t);
  end if;
  raise notice 'OK 5: nadie crea perfiles por la API; la cuenta sin perfil solo se repara con ensure_my_profile';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 6) Un correo que ya está en otro perfil no se repara solo
-- ---------------------------------------------------------------------
-- La cuenta A cambia su correo en Auth y su perfil se queda con el viejo
-- (nada copia ese cambio a profiles); B se registra con el correo viejo.
-- handle_new_user choca con profiles_email_key y ensure_my_profile choca
-- igual. Los dos WARNING que deja este bloque en la salida son esperados.
begin;
do $$
declare
  v_a   uuid := pg_temp.mk_user();
  v_old text := 'f238-' || v_a || '@ci.test';
  v_b   uuid := gen_random_uuid();
  r     jsonb;
begin
  update auth.users set email = 'f238-nuevo-' || v_a || '@ci.test' where id = v_a;
  insert into auth.users (id, email) values (v_b, v_old);
  perform pg_temp.as_user(v_b);
  r := public.ensure_my_profile();
  if r->>'error' is distinct from 'internal_error'
     or exists (select 1 from public.profiles where id = v_b)
     or (select email from public.profiles where id = v_a) is distinct from v_old then
    raise exception 'FALLA 6: con el correo en otro perfil, ensure_my_profile no repara ni toca el otro perfil: %', r;
  end if;
  raise notice 'OK 6: un correo que ya está en otro perfil no se repara solo (internal_error y sin perfil)';
end $$;
rollback;
