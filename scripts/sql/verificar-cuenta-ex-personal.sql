-- =====================================================================
-- F-179 · A los 5 años de la salida también se retira la cuenta del panel
-- (migración 20261027500000, docs/02 «Conservación») · pruebas como
-- postgres (CI). El bloque va en una transacción que se deshace.
--
-- hr_anonymize_expired anonimizaba la ficha (employees) pero dejaba el
-- nombre, la cédula, el correo y el teléfono en staff_members, profiles y
-- auth.users. Ahora, de quien salió hace más de 5 años:
-- 1) staff_members queda «Persona anonimizada», sin cédula ni teléfono y con
--    un correo que no es de nadie; la cuenta de Auth (y con ella su perfil,
--    sus roles y sus sesiones) se borra.
-- 2) Si su cuenta del panel volvió a estar activa (RRHH la reactivó), la
--    cuenta y su staff_members quedan como están; la ficha vieja, sí se
--    anonimiza.
-- Las personas son sintéticas (cédulas que no son de nadie).
-- =====================================================================
\set ON_ERROR_STOP on

begin;
create temp table t_f179 (who text, uid uuid, emp uuid, staff uuid);
do $$
declare
  v_branch uuid := (select id from public.branches where is_default limit 1);
  v_today  date := (now() at time zone 'America/Guayaquil')::date;
  v_old    uuid := gen_random_uuid();
  v_back   uuid := gen_random_uuid();
  v_e      uuid;
  v_s      uuid;
begin
  insert into auth.users (id, email) values (v_old, 'f179-vieja-' || v_old || '@ci.test'),
                                            (v_back, 'f179-vuelve-' || v_back || '@ci.test');
  update public.profiles set role = 'personal', full_name = 'PRUEBA F-179 Vieja', phone = '0999999179',
                             cedula = '9900000179' where id = v_old;
  update public.profiles set role = 'personal', full_name = 'PRUEBA F-179 Vuelve' where id = v_back;
  execute 'set local session_replication_role = replica';
  insert into public.staff_members (user_id, full_name, cedula, email, phone, status, must_change_password,
                                    terminated_on)
  values (v_old, 'PRUEBA F-179 Vieja', '9900000179', 'f179-vieja-' || v_old || '@ci.test', '0999999179',
          'terminated', false, v_today - interval '8 years')
  returning id into v_s;
  insert into public.employees (branch_id, first_names, last_names, id_number, birth_date, hired_on,
                                terminated_on, status, retention_until, email, phone, user_id)
  values (v_branch, 'PRUEBA F-179', 'Vieja', '9900000179', '1980-05-17', v_today - interval '12 years',
          v_today - interval '8 years', 'terminated', v_today - interval '3 years', 'f179@ci.test',
          '0999999179', v_old)
  returning id into v_e;
  insert into t_f179 values ('vieja', v_old, v_e, v_s);
  -- Quien volvió: la ficha vieja vencida y su cuenta del panel activa otra vez.
  insert into public.staff_members (user_id, full_name, cedula, email, status, must_change_password)
  values (v_back, 'PRUEBA F-179 Vuelve', '9900000180', 'f179-vuelve-' || v_back || '@ci.test', 'active', false)
  returning id into v_s;
  insert into public.employees (branch_id, first_names, last_names, id_number, birth_date, hired_on,
                                terminated_on, status, retention_until, user_id)
  values (v_branch, 'PRUEBA F-179', 'Vuelve', '9900000180', '1985-03-02', v_today - interval '12 years',
          v_today - interval '8 years', 'terminated', v_today - interval '3 years', v_back)
  returning id into v_e;
  insert into t_f179 values ('vuelve', v_back, v_e, v_s);
  execute 'set local session_replication_role = origin';
end $$;

do $$
declare
  v_old  t_f179%rowtype;
  v_back t_f179%rowtype;
  v_r    jsonb;
  v_m    public.staff_members%rowtype;
begin
  select * into v_old from t_f179 where who = 'vieja';
  select * into v_back from t_f179 where who = 'vuelve';
  v_r := public.hr_anonymize_expired();

  select * into v_m from public.staff_members where id = v_old.staff;
  if v_m.full_name <> 'Persona anonimizada' or v_m.cedula is not null or v_m.phone is not null
     or v_m.email not like 'anonimizado-%@anonimizado.invalid'
     or exists (select 1 from auth.users where id = v_old.uid)
     or exists (select 1 from public.profiles where id = v_old.uid)
     or coalesce((v_r->>'accounts')::int, 0) < 1 then
    raise exception 'FALLA 1: de quien salió hace 8 años debía quedar staff_members anónimo y sin cuenta: % · %',
      v_r, row_to_json(v_m);
  end if;
  if (select anonymized_at from public.employees where id = v_old.emp) is null then
    raise exception 'FALLA 1: la ficha también debía quedar anonimizada';
  end if;
  raise notice 'OK 1: a los 5 años de la salida, staff_members queda anónimo y la cuenta del panel se retira';

  if not exists (select 1 from auth.users where id = v_back.uid)
     or (select full_name from public.staff_members where id = v_back.staff) <> 'PRUEBA F-179 Vuelve' then
    raise exception 'FALLA 2: con la cuenta activa otra vez, se conservan la cuenta y su staff_members';
  end if;
  if (select anonymized_at from public.employees where id = v_back.emp) is null then
    raise exception 'FALLA 2: su ficha vieja sí se anonimiza';
  end if;
  raise notice 'OK 2: con la cuenta del panel activa otra vez, se conserva; la ficha vieja sí se anonimiza';
end $$;
rollback;
