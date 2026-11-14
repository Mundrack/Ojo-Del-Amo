-- =====================================================================
-- Acceso en vivo (G03b) · pruebas como postgres (CI, docs/25 §4b). Cada
-- bloque va en una transacción que se deshace.
--
-- 1) panel_access_signals está publicada en supabase_realtime.
-- 2) Los disparadores suben el contador de la persona correcta: el rol del
--    perfil; asignar, cambiar y quitar un rol; dar y quitar un permiso
--    temporal; editar los permisos de un rol (todas las personas que lo
--    tienen); el estado de la ficha. Nunca el de otra persona.
-- 3) Como authenticated, cada persona lee solo su fila y nadie llama
--    bump_panel_access.
-- 4) my_permissions devuelve next_change_at: el fin del permiso temporal
--    vigente, o el día siguiente al fin del rol (medianoche de Quito).
-- =====================================================================
\set ON_ERROR_STOP on

-- 1) La publicación --------------------------------------------------
do $$
begin
  if not exists (select 1 from pg_publication_tables
                  where pubname = 'supabase_realtime' and schemaname = 'public'
                    and tablename = 'panel_access_signals') then
    raise exception 'FALLA §1: panel_access_signals no está en supabase_realtime';
  end if;
  raise notice 'OK §1: la señal se publica por Realtime';
end $$;

-- 2) Los disparadores --------------------------------------------------
begin;
do $$
declare
  v_a      uuid := gen_random_uuid();
  v_b      uuid := gen_random_uuid();
  v_role   uuid;
  v_branch uuid;
  v_sr     uuid;
  v_tg     uuid;
  v_staff  uuid;
  ver_a    bigint;
  ver_b    bigint;
begin
  -- Al crear la cuenta en auth, el disparador de la base crea el perfil (cliente).
  insert into auth.users (id, email) values (v_a, 'vivo-a-' || v_a || '@ci.test');
  insert into auth.users (id, email) values (v_b, 'vivo-b-' || v_b || '@ci.test');
  if exists (select 1 from public.panel_access_signals where user_id in (v_a, v_b)) then
    raise exception 'FALLA §2: crear la cuenta no debe subir la señal';
  end if;
  select id into v_role from public.roles where system_key = 'employee' limit 1;
  select id into v_branch from public.branches where is_default limit 1;
  if v_role is null or v_branch is null then
    raise exception 'FALLA §2: faltan el rol Empleado o la sucursal principal';
  end if;

  -- a) el rol del perfil: la cuenta pasa a personal (una señal a cada una)
  update public.profiles set role = 'personal' where id in (v_a, v_b);
  update public.profiles set full_name = 'Vivo A' where id = v_a;  -- no avisa
  select version into ver_a from public.panel_access_signals where user_id = v_a;
  select version into ver_b from public.panel_access_signals where user_id = v_b;
  if ver_a is distinct from 1 or ver_b is distinct from 1 then
    raise exception 'FALLA §2a: el rol del perfil → % / %', ver_a, ver_b;
  end if;

  -- b) asignar, cambiar y quitar un rol: tres señales a A, ninguna a B
  insert into public.staff_roles (user_id, role_id, branch_id) values (v_a, v_role, v_branch) returning id into v_sr;
  update public.staff_roles set ends_on = current_date + 1 where id = v_sr;
  delete from public.staff_roles where id = v_sr;
  if (select version from public.panel_access_signals where user_id = v_a) <> ver_a + 3
     or (select version from public.panel_access_signals where user_id = v_b) <> ver_b then
    raise exception 'FALLA §2b: asignar, cambiar y quitar un rol';
  end if;
  select version into ver_a from public.panel_access_signals where user_id = v_a;

  -- c) permiso temporal: dar y quitar (quitar es un update de ends_at)
  insert into public.temporary_grants (user_id, permission_key, branch_id, starts_at, ends_at, reason)
  values (v_a, 'cash.operate', v_branch, now() - interval '1 minute', now() + interval '2 hours', 'prueba §2c')
  returning id into v_tg;
  update public.temporary_grants set ends_at = now() where id = v_tg;
  if (select version from public.panel_access_signals where user_id = v_a) <> ver_a + 2 then
    raise exception 'FALLA §2c: dar y quitar un permiso temporal';
  end if;

  -- d) editar los permisos de un rol: una señal por cada persona que lo tiene
  insert into public.staff_roles (user_id, role_id, branch_id) values (v_a, v_role, v_branch);
  insert into public.staff_roles (user_id, role_id, branch_id) values (v_b, v_role, v_branch);
  select version into ver_a from public.panel_access_signals where user_id = v_a;
  select version into ver_b from public.panel_access_signals where user_id = v_b;
  delete from public.role_permissions where role_id = v_role and permission_key = 'orders.view';
  insert into public.role_permissions (role_id, permission_key) values (v_role, 'orders.view');
  if (select version from public.panel_access_signals where user_id = v_a) <> ver_a + 2
     or (select version from public.panel_access_signals where user_id = v_b) <> ver_b + 2 then
    raise exception 'FALLA §2d: editar el rol no avisó a todas las personas que lo tienen';
  end if;

  -- e) la ficha del personal: suspender avisa; cambiar el teléfono no
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_a, 'Vivo A', 'vivo-a-' || v_a || '@ci.test', 'active', false) returning id into v_staff;
  select version into ver_a from public.panel_access_signals where user_id = v_a;
  update public.staff_members set status = 'suspended' where id = v_staff;
  update public.staff_members set phone = '0999999999' where id = v_staff;
  if (select version from public.panel_access_signals where user_id = v_a) <> ver_a + 1 then
    raise exception 'FALLA §2e: la ficha del personal';
  end if;
  raise notice 'OK §2: cada cambio sube el contador de la persona correcta y de nadie más';
end $$;
rollback;

-- 3) RLS: solo la fila propia; nadie sube la señal por la API ---------
begin;
do $$
declare
  v_a uuid := gen_random_uuid();
  v_b uuid := gen_random_uuid();
  v_n int;
  v_denied boolean := false;
begin
  insert into auth.users (id, email) values (v_a, 'vivo-rls-a-' || v_a || '@ci.test');
  insert into auth.users (id, email) values (v_b, 'vivo-rls-b-' || v_b || '@ci.test');
  perform public.bump_panel_access(v_a);
  perform public.bump_panel_access(v_b);
  perform set_config('request.jwt.claims', json_build_object('sub', v_a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select count(*) into v_n from public.panel_access_signals;
  if v_n <> 1 or not exists (select 1 from public.panel_access_signals where user_id = v_a) then
    raise exception 'FALLA §3: authenticated ve % filas (debe ver solo la suya)', v_n;
  end if;
  begin
    perform public.bump_panel_access(v_b);
  exception when insufficient_privilege then
    v_denied := true;
  end;
  reset role;
  if not v_denied then
    raise exception 'FALLA §3: authenticated pudo llamar bump_panel_access';
  end if;
  raise notice 'OK §3: cada persona lee solo su fila y nadie sube la señal por la API';
end $$;
rollback;

-- 4) next_change_at ----------------------------------------------------
begin;
do $$
declare
  v_a      uuid := gen_random_uuid();
  v_role   uuid;
  v_branch uuid;
  v_end    timestamptz := date_trunc('minute', now()) + interval '3 hours';
  v_r      jsonb;
begin
  insert into auth.users (id, email) values (v_a, 'vivo-next-' || v_a || '@ci.test');
  update public.profiles set role = 'personal' where id = v_a;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_a, 'Vivo Next', 'vivo-next-' || v_a || '@ci.test', 'active', false);
  select id into v_role from public.roles where system_key = 'employee' limit 1;
  select id into v_branch from public.branches where is_default limit 1;
  insert into public.staff_roles (user_id, role_id, branch_id, ends_on)
  values (v_a, v_role, v_branch, current_date + 10);
  insert into public.temporary_grants (user_id, permission_key, branch_id, starts_at, ends_at, reason)
  values (v_a, 'cash.operate', v_branch, now() - interval '1 minute', v_end, 'prueba §4');
  perform set_config('request.jwt.claims', json_build_object('sub', v_a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_r := public.my_permissions();
  reset role;
  if (v_r->>'ok')::boolean is not true or (v_r->>'admin')::boolean is not false
     or (v_r->>'next_change_at')::timestamptz <> v_end
     or not (v_r->'permissions') ? 'cash.operate' then
    raise exception 'FALLA §4: my_permissions → %', v_r;
  end if;
  delete from public.temporary_grants where user_id = v_a;
  perform set_config('request.jwt.claims', json_build_object('sub', v_a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_r := public.my_permissions();
  reset role;
  if (v_r->>'next_change_at')::timestamptz
     <> ((current_date + 11)::timestamp at time zone 'America/Guayaquil') then
    raise exception 'FALLA §4: sin temporal, el próximo cambio es el fin del rol → %', v_r->>'next_change_at';
  end if;
  raise notice 'OK §4: next_change_at es el fin del permiso temporal o del rol';
end $$;
rollback;
