-- =====================================================================
-- F-157 · Lo propio no se decide con datos que la persona cambia
-- (migración 20261027320000, docs/02) · pruebas como postgres (CI). Cada
-- bloque va en una transacción que se deshace.
--
-- La regla «nadie toca su propia ficha, sus ajustes, su salida ni su
-- sueldo» (D35) reconocía la ficha propia por la cédula del perfil, que la
-- persona cambia en «Mi cuenta», y por la cédula de su cuenta del
-- personal, que quien tiene staff.manage cambiaba también en la suya.
-- 1) Alguien de RRHH sin cuenta del personal (un cliente convertido) cambia
--    la cédula de su perfil: su ficha sigue siendo suya (y sin cédula
--    conocida, todo cuenta como propio).
-- 2) Alguien de RRHH no cambia su propia cuenta del personal (ni su
--    cédula); la de otra persona que cubre, sí.
-- 3) Una ficha vinculada a la cuenta cuenta como propia.
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
$$;
-- Una cédula válida (módulo 10) que no esté usada.
create or replace function pg_temp.cedula() returns text language plpgsql as $$
declare v text; s int; d int; i int;
begin
  loop
    v := '17' || (floor(random() * 6))::int::text || lpad((floor(random() * 1000000))::text, 6, '0');
    s := 0;
    for i in 1..9 loop
      d := substr(v, i, 1)::int * case when i % 2 = 1 then 2 else 1 end;
      s := s + case when d > 9 then d - 9 else d end;
    end loop;
    v := v || ((10 - s % 10) % 10)::text;
    exit when not exists (select 1 from public.staff_members where cedula = v)
          and not exists (select 1 from public.employees where id_number = v)
          and not exists (select 1 from public.profiles where cedula = v);
  end loop;
  return v;
end $$;
-- Alguien con el rol RRHH del sistema; con cuenta del personal (p_cedula) o
-- sin ella (un cliente convertido, con la cédula solo en el perfil).
create or replace function pg_temp.mk_hr(p_staff_cedula text, p_profile_cedula text) returns uuid
language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'f157-' || v_id || '@ci.test');
  update public.profiles set role = 'personal', cedula = p_profile_cedula where id = v_id;
  if p_staff_cedula is not null then
    insert into public.staff_members (user_id, full_name, cedula, email, status, must_change_password)
    values (v_id, 'PRUEBA F-157', p_staff_cedula, 'f157-' || v_id || '@ci.test', 'active', false);
  end if;
  insert into public.staff_roles (user_id, role_id)
  values (v_id, (select id from public.roles where system_key = 'hr' limit 1));
  insert into public.confidentiality_agreements (user_id, version)
  values (v_id, (select value #>> '{}' from public.app_settings where key = 'confidentiality_version'));
  return v_id;
end $$;
create or replace function pg_temp.mk_employee(p_id_number text, p_user uuid default null) returns uuid
language plpgsql as $$
declare v_id uuid;
begin
  insert into public.employees (branch_id, first_names, last_names, id_number, birth_date, hired_on, user_id)
  values ((select id from public.branches where is_default), 'PRUEBA', 'F-157', p_id_number, date '1990-01-01',
          date '2024-01-02', p_user)
  returning id into v_id;
  return v_id;
end $$;
create or replace function pg_temp.code(p jsonb) returns text language sql as $$
  select case when p->>'ok' = 'true' then 'ok' else coalesce(p->>'error', 'sin_error') end;
$$;

-- ---------------------------------------------------------------------
-- 1) a 3)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  c_mine   text := pg_temp.cedula();
  v_conv   uuid := pg_temp.mk_hr(null, c_mine);
  v_own    uuid := pg_temp.mk_employee(c_mine);
  v_other  uuid := pg_temp.mk_employee(pg_temp.cedula());
  c_hr     text := pg_temp.cedula();
  v_hr     uuid := pg_temp.mk_hr(c_hr, null);
  v_hr2    uuid := pg_temp.mk_hr(pg_temp.cedula(), null);
  v_linked uuid;
  v        text;
begin
  -- 1) El cliente convertido cambia la cédula de su perfil.
  perform pg_temp.as_user(v_conv);
  update public.profiles set cedula = pg_temp.cedula() where id = v_conv;
  v := public.is_own_employee(v_own)::text || ' ' || public.is_own_employee(v_other)::text;
  if v <> 'true true' then
    raise exception 'FALLA 1: cambiar la cédula del perfil no debía volver ajena su ficha (sin cédula conocida, todo es propio): %', v;
  end if;
  raise notice 'OK 1: la cédula del perfil ya no decide qué ficha es propia';

  -- 2) RRHH y su propia cuenta del personal.
  perform pg_temp.as_user(v_hr);
  v := pg_temp.code(public.save_staff_member(jsonb_build_object(
         'id', (select id from public.staff_members where user_id = v_hr),
         'full_name', 'PRUEBA F-157', 'cedula', pg_temp.cedula())))
    || ' ' || ((select cedula from public.staff_members where user_id = v_hr) = c_hr)::text
    || ' ' || pg_temp.code(public.save_staff_member(jsonb_build_object(
         'id', (select id from public.staff_members where user_id = v_hr2),
         'full_name', 'PRUEBA F-157 otra', 'cedula', pg_temp.cedula())));
  if v <> 'forbidden true ok' then
    raise exception 'FALLA 2: RRHH no debía cambiar su propia cuenta del personal, y sí la de otra persona: %', v;
  end if;
  raise notice 'OK 2: nadie cambia su propia cuenta del personal; la de otra persona que cubre, sí';

  -- 3) Una ficha vinculada a la cuenta es propia, aunque la cédula difiera.
  v_linked := pg_temp.mk_employee(pg_temp.cedula(), v_hr);
  if not public.is_own_employee(v_linked) or public.is_own_employee(v_other) then
    raise exception 'FALLA 3: la ficha vinculada debía ser propia y otra ficha no';
  end if;
  raise notice 'OK 3: la ficha vinculada a la cuenta es propia';
end $$;
rollback;
