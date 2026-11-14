-- =====================================================================
-- F-155 · «Eliminar mi cuenta» es solo de los clientes (migración
-- 20261027300000, docs/02) · pruebas como postgres (CI). Cada bloque va en
-- una transacción que se deshace.
--
-- delete_my_account frenaba al dueño con is_admin(), que da false sin el
-- segundo factor (aal1) cuando el dueño lo exige: con solo su contraseña se
-- borraba su cuenta. Y cualquiera del personal borraba la suya, con su
-- rastro en la nómina, la caja y la bitácora.
-- 1) El dueño, con y sin el segundo factor: forbidden y la cuenta sigue.
-- 2) Alguien del personal: forbidden y la cuenta sigue.
-- 3) Un cliente: se borra, como siempre.
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_user(p_uid uuid, p_aal text) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', p_aal)::text, true);
$$;
create or replace function pg_temp.mk_user(p_role text) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'f155-' || v_id || '@ci.test');
  update public.profiles set role = p_role::public.profile_role where id = v_id;
  if p_role = 'personal' then
    insert into public.staff_members (user_id, full_name, email, status, must_change_password)
    values (v_id, 'PRUEBA F-155', 'f155-' || v_id || '@ci.test', 'active', false);
  end if;
  return v_id;
end $$;
create or replace function pg_temp.code(p jsonb) returns text language sql as $$
  select case when p->>'ok' = 'true' then 'ok' else coalesce(p->>'error', 'sin_error') end;
$$;
create or replace function pg_temp.alive(p_uid uuid) returns text language sql as $$
  select case when exists (select 1 from auth.users where id = p_uid) then 'sigue' else 'borrada' end;
$$;

-- ---------------------------------------------------------------------
-- 1) a 3)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_owner  uuid := pg_temp.mk_user('admin');
  v_staff  uuid := pg_temp.mk_user('personal');
  v_client uuid := pg_temp.mk_user('cliente');
  v        text;
begin
  insert into public.app_settings (key, value) values ('admin_mfa_required', 'true'::jsonb)
  on conflict (key) do update set value = excluded.value;

  perform pg_temp.as_user(v_owner, 'aal1');
  v := pg_temp.code(public.delete_my_account()) || ' ' || pg_temp.alive(v_owner);
  perform pg_temp.as_user(v_owner, 'aal2');
  v := v || ' ' || pg_temp.code(public.delete_my_account()) || ' ' || pg_temp.alive(v_owner);
  if v <> 'forbidden sigue forbidden sigue' then
    raise exception 'FALLA 1: la cuenta del dueño no debía borrarse, con o sin el segundo factor: %', v;
  end if;
  raise notice 'OK 1: la cuenta del dueño no se borra desde aquí (con o sin el segundo factor)';

  perform pg_temp.as_user(v_staff, 'aal2');
  v := pg_temp.code(public.delete_my_account()) || ' ' || pg_temp.alive(v_staff);
  if v <> 'forbidden sigue' then
    raise exception 'FALLA 2: alguien del personal no debía borrar su cuenta: %', v;
  end if;
  raise notice 'OK 2: el personal no borra su cuenta (la da de baja el dueño o RRHH)';

  perform pg_temp.as_user(v_client, 'aal1');
  v := pg_temp.code(public.delete_my_account()) || ' ' || pg_temp.alive(v_client);
  if v <> 'ok borrada' then
    raise exception 'FALLA 3: un cliente debía poder borrar su cuenta: %', v;
  end if;
  raise notice 'OK 3: un cliente borra su cuenta, como siempre';
end $$;
rollback;
