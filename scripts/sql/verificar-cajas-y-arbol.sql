-- =====================================================================
-- Cajas y árbol (G02b) · pruebas como postgres (CI, docs/25 §6.1). Cada
-- bloque va en una transacción que se deshace.
--
-- 1) delete_cash_register: nunca la web; no la única caja activa de la
--    Matriz; no una caja con turnos (el mensaje dice «turnos de caja»); una
--    caja limpia sí, y la bitácora trae su nombre y su sucursal.
-- 2) save_cash_register: la única caja activa no se desactiva; con otra
--    activa sí; crear, desactivar y renombrar dejan name/branch/active y
--    renamed_from en la bitácora; el nombre repetido se rechaza.
-- 3) move_org_unit: el ciclo se rechaza; al subir un nivel su path deja el
--    prefijo del padre; soltarlo donde estaba no escribe ni registra; la
--    bitácora lleva los nombres de los dos padres; sin el módulo no.
-- 4) delete_org_unit: un nivel con roles de alcance no se borra; vacío sí,
--    con name/kind/parent en la bitácora.
-- 5) move_branch: la Matriz cuelga de un nivel y vuelve, con bitácora;
--    save_branch: abrir una sucursal exige una caja «pos» activa y la ficha
--    sin la clave org_unit_id conserva el nivel; anon no ejecuta las tres
--    funciones nuevas y un cliente recibe forbidden.
-- 6) Todo pedido tiene sucursal (8.2): sin ella toma la principal y un
--    null se rechaza.
-- =====================================================================
\set ON_ERROR_STOP on

-- Una sesión simulada (auth.uid() lee el «sub» de los claims).
create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
$$;
-- Una cuenta nueva con ese rol de perfil (el disparador de auth crea el perfil).
create or replace function pg_temp.mk_user(p_role text) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'cajas-' || v_id || '@ci.test');
  update public.profiles set role = p_role::public.profile_role where id = v_id;
  return v_id;
end $$;
-- El detalle de la fila más reciente de la bitácora con esa acción y ese objetivo.
create or replace function pg_temp.last_audit(p_action text, p_target text) returns jsonb language sql as $$
  select detail from public.audit_log where action = p_action and target_id = p_target order by id desc limit 1;
$$;
-- Deja a la Matriz con una sola caja «pos» activa y la devuelve (la base de la CI ya está así).
create or replace function pg_temp.main_pos() returns uuid language plpgsql as $$
declare v_branch uuid; v_pos uuid;
begin
  select id into v_branch from public.branches where is_default;
  select id into v_pos from public.cash_registers
   where branch_id = v_branch and kind = 'pos' and active order by created_at limit 1;
  if v_pos is null then
    raise exception 'la Matriz no tiene ninguna caja «pos» activa';
  end if;
  update public.cash_registers set active = false where branch_id = v_branch and kind = 'pos' and id <> v_pos;
  return v_pos;
end $$;
-- El primer tipo de nivel del árbol (País en la base sembrada).
create or replace function pg_temp.first_kind() returns uuid language sql as $$
  select id from public.org_unit_kinds where tenant_id = public.current_tenant_id() order by sort_order, name limit 1;
$$;

-- 1) delete_cash_register --------------------------------------------
begin;
do $$
declare
  v_admin  uuid := pg_temp.mk_user('admin');
  v_branch uuid;
  v_bname  text;
  v_web    uuid;
  v_pos    uuid;
  v_new    uuid;
  v_r      jsonb;
  v_d      jsonb;
begin
  perform pg_temp.as_user(v_admin);
  select id, name into v_branch, v_bname from public.branches where is_default;
  select id into v_web from public.cash_registers where branch_id = v_branch and kind = 'web';
  v_pos := pg_temp.main_pos();

  -- a) la web nunca
  v_r := public.delete_cash_register(v_web);
  if v_r->>'error' is distinct from 'invalid_state' then
    raise exception 'FALLA §1a: la web se borró → %', v_r;
  end if;
  -- b) la única caja activa de la Matriz (abierta) tampoco: una caja nueva
  --    que se queda sola (la principal puede tener historial en la base)
  v_r := public.save_cash_register(jsonb_build_object('branch_id', v_branch, 'name', 'CI caja única', 'active', true));
  v_new := (v_r->>'id')::uuid;
  if v_new is null then
    raise exception 'FALLA §1b: no se creó la caja → %', v_r;
  end if;
  update public.cash_registers set active = false where branch_id = v_branch and kind = 'pos' and id <> v_new;
  v_r := public.delete_cash_register(v_new);
  if v_r->>'error' is distinct from 'invalid_state' or v_r->>'message' not like '%única caja activa%' then
    raise exception 'FALLA §1b: la única caja activa se borró → %', v_r;
  end if;
  update public.cash_registers set active = true where id = v_pos;
  -- c) una caja con un turno: el mensaje dice la causa y la caja sigue ahí
  v_r := public.save_cash_register(jsonb_build_object('branch_id', v_branch, 'name', 'CI caja con turno', 'active', true));
  v_new := (v_r->>'id')::uuid;
  if v_new is null then
    raise exception 'FALLA §1c: no se creó la caja → %', v_r;
  end if;
  insert into public.cash_sessions (cash_register_id, branch_id, opened_by, opening_float)
  values (v_new, v_branch, v_admin, 0);
  v_r := public.delete_cash_register(v_new);
  if v_r->>'error' is distinct from 'invalid_state' or v_r->>'message' not like '%turnos de caja%' then
    raise exception 'FALLA §1c: una caja con turno se borró o el mensaje no dice la causa → %', v_r;
  end if;
  if not exists (select 1 from public.cash_registers where id = v_new) then
    raise exception 'FALLA §1c: la caja con turno desapareció';
  end if;
  -- d) una caja limpia sí, y la bitácora dice cuál y en qué sucursal
  v_r := public.save_cash_register(jsonb_build_object('branch_id', v_branch, 'name', 'CI caja limpia', 'active', false));
  v_new := (v_r->>'id')::uuid;
  v_r := public.delete_cash_register(v_new);
  if (v_r->>'ok')::boolean is not true or exists (select 1 from public.cash_registers where id = v_new) then
    raise exception 'FALLA §1d: la caja limpia no se borró → %', v_r;
  end if;
  v_d := pg_temp.last_audit('branch.cash_register_deleted', v_new::text);
  if v_d->>'name' is distinct from 'CI caja limpia' or v_d->>'branch' is distinct from v_bname then
    raise exception 'FALLA §1d: la bitácora no dice cuál → %', v_d;
  end if;
  -- e) una caja que no existe
  v_r := public.delete_cash_register(gen_random_uuid());
  if v_r->>'error' is distinct from 'not_found' then
    raise exception 'FALLA §1e: una caja inexistente → %', v_r;
  end if;
  raise notice 'OK §1: la web, la única activa y la que tiene turnos no se borran; la limpia sí, con su nombre en la bitácora';
end $$;
rollback;

-- 2) save_cash_register ----------------------------------------------
begin;
do $$
declare
  v_admin  uuid := pg_temp.mk_user('admin');
  v_branch uuid;
  v_bname  text;
  v_web    uuid;
  v_pos    uuid;
  v_pname  text;
  v_two    uuid;
  v_r      jsonb;
  v_d      jsonb;
begin
  perform pg_temp.as_user(v_admin);
  select id, name into v_branch, v_bname from public.branches where is_default;
  select id into v_web from public.cash_registers where branch_id = v_branch and kind = 'web';
  v_pos := pg_temp.main_pos();
  select name into v_pname from public.cash_registers where id = v_pos;

  -- a) la única caja activa no se desactiva (y sigue activa)
  v_r := public.save_cash_register(jsonb_build_object('id', v_pos, 'name', v_pname, 'active', false));
  if v_r->>'error' is distinct from 'invalid_state' or v_r->>'message' not like '%única caja activa%' then
    raise exception 'FALLA §2a: la única caja activa se desactivó → %', v_r;
  end if;
  if not (select active from public.cash_registers where id = v_pos) then
    raise exception 'FALLA §2a: la caja quedó desactivada';
  end if;
  -- b) la web tampoco (regla de G02)
  v_r := public.save_cash_register(jsonb_build_object('id', v_web, 'name', 'Web', 'active', false));
  if v_r->>'error' is distinct from 'invalid_state' then
    raise exception 'FALLA §2b: la web se desactivó → %', v_r;
  end if;
  -- c) crear otra caja activa deja «creó» con name/branch/active
  v_r := public.save_cash_register(jsonb_build_object('branch_id', v_branch, 'name', 'CI caja dos', 'active', true));
  v_two := (v_r->>'id')::uuid;
  v_d := pg_temp.last_audit('branch.cash_register_created', v_two::text);
  if v_two is null or v_d->>'name' is distinct from 'CI caja dos' or v_d->>'branch' is distinct from v_bname
     or (v_d->>'active')::boolean is not true or v_d ? 'renamed_from' then
    raise exception 'FALLA §2c: crear una caja → % / %', v_r, v_d;
  end if;
  -- d) con otra activa, la primera sí se desactiva: «guardó … desactivada»
  v_r := public.save_cash_register(jsonb_build_object('id', v_pos, 'name', v_pname, 'active', false));
  v_d := pg_temp.last_audit('branch.cash_register_saved', v_pos::text);
  if (v_r->>'ok')::boolean is not true or (select active from public.cash_registers where id = v_pos)
     or (v_d->>'active')::boolean is not false or v_d ? 'renamed_from' then
    raise exception 'FALLA §2d: desactivar con otra activa → % / %', v_r, v_d;
  end if;
  -- e) ahora la nueva es la única activa: no se desactiva ni se borra
  v_r := public.save_cash_register(jsonb_build_object('id', v_two, 'name', 'CI caja dos', 'active', false));
  if v_r->>'error' is distinct from 'invalid_state' then
    raise exception 'FALLA §2e: la nueva única activa se desactivó → %', v_r;
  end if;
  v_r := public.delete_cash_register(v_two);
  if v_r->>'error' is distinct from 'invalid_state' then
    raise exception 'FALLA §2e: la nueva única activa se borró → %', v_r;
  end if;
  -- f) renombrar guarda el nombre anterior
  v_r := public.save_cash_register(jsonb_build_object('id', v_two, 'name', 'CI caja dos b', 'active', true));
  v_d := pg_temp.last_audit('branch.cash_register_saved', v_two::text);
  if (v_r->>'ok')::boolean is not true or v_d->>'renamed_from' is distinct from 'CI caja dos'
     or v_d->>'name' is distinct from 'CI caja dos b' or (v_d->>'active')::boolean is not true then
    raise exception 'FALLA §2f: renombrar → % / %', v_r, v_d;
  end if;
  -- g) un nombre repetido en la misma sucursal (sin distinguir mayúsculas)
  v_r := public.save_cash_register(jsonb_build_object('branch_id', v_branch, 'name', upper(v_pname), 'active', true));
  if v_r->>'error' is distinct from 'duplicate' then
    raise exception 'FALLA §2g: nombre repetido → %', v_r;
  end if;
  raise notice 'OK §2: la última caja activa no se apaga; crear, desactivar y renombrar quedan en la bitácora con nombres';
end $$;
rollback;

-- 3) move_org_unit ---------------------------------------------------
begin;
do $$
declare
  v_admin  uuid := pg_temp.mk_user('admin');
  v_kind   uuid := pg_temp.first_kind();
  v_kname  text;
  v_pais   uuid;
  v_ciudad uuid;
  v_zona   uuid;
  v_r      jsonb;
  v_d      jsonb;
  v_n      bigint;
begin
  perform pg_temp.as_user(v_admin);
  update public.module_switches set enabled = true where key = 'module_sucursales';
  select name into v_kname from public.org_unit_kinds where id = v_kind;
  v_r := public.save_org_unit(jsonb_build_object('name', 'CI País', 'kind_id', v_kind));
  v_pais := (v_r->>'id')::uuid;
  v_r := public.save_org_unit(jsonb_build_object('name', 'CI Ciudad', 'kind_id', v_kind, 'parent_id', v_pais));
  v_ciudad := (v_r->>'id')::uuid;
  v_r := public.save_org_unit(jsonb_build_object('name', 'CI Zona', 'kind_id', v_kind, 'parent_id', v_ciudad));
  v_zona := (v_r->>'id')::uuid;
  if v_pais is null or v_ciudad is null or v_zona is null then
    raise exception 'FALLA §3: no se crearon los niveles → %', v_r;
  end if;
  -- a) crear deja «creó» con el tipo y el padre (null arriba de todo)
  v_d := pg_temp.last_audit('branch.org_unit_created', v_zona::text);
  if v_d->>'name' is distinct from 'CI Zona' or v_d->>'kind' is distinct from v_kname
     or v_d->>'parent' is distinct from 'CI Ciudad' then
    raise exception 'FALLA §3a: la bitácora de crear → %', v_d;
  end if;
  v_d := pg_temp.last_audit('branch.org_unit_created', v_pais::text);
  if not (v_d ? 'parent') or v_d->>'parent' is not null then
    raise exception 'FALLA §3a: arriba de todo el padre es null → %', v_d;
  end if;
  -- b) el ciclo: País debajo de Zona, y un nivel debajo de sí mismo
  v_r := public.move_org_unit(jsonb_build_object('id', v_pais, 'parent_id', v_zona));
  if v_r->>'error' is distinct from 'invalid_input' or v_r->>'message' not like '%debajo de sí mismo%' then
    raise exception 'FALLA §3b: el ciclo pasó → %', v_r;
  end if;
  v_r := public.move_org_unit(jsonb_build_object('id', v_pais, 'parent_id', v_pais));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §3b: debajo de sí mismo → %', v_r;
  end if;
  if (select parent_id from public.org_units where id = v_pais) is not null then
    raise exception 'FALLA §3b: País cambió de padre';
  end if;
  -- c) Zona arriba de todo: su path deja el prefijo de Ciudad
  v_r := public.move_org_unit(jsonb_build_object('id', v_zona, 'parent_id', null));
  if (v_r->>'ok')::boolean is not true or v_r ? 'unchanged' then
    raise exception 'FALLA §3c: mover arriba de todo → %', v_r;
  end if;
  if (select parent_id from public.org_units where id = v_zona) is not null
     or (select path from public.org_units where id = v_zona)
        operator(extensions.<@) (select path from public.org_units where id = v_ciudad)
     or extensions.nlevel((select path from public.org_units where id = v_zona)) <> 1 then
    raise exception 'FALLA §3c: el path de Zona sigue debajo de Ciudad';
  end if;
  v_d := pg_temp.last_audit('branch.org_unit_moved', v_zona::text);
  if v_d->>'name' is distinct from 'CI Zona' or v_d->>'from' is distinct from 'CI Ciudad'
     or not (v_d ? 'to') or v_d->>'to' is not null then
    raise exception 'FALLA §3c: la bitácora de mover → %', v_d;
  end if;
  -- d) soltarlo donde ya está: unchanged y ninguna fila nueva
  select count(*) into v_n from public.audit_log;
  v_r := public.move_org_unit(jsonb_build_object('id', v_zona, 'parent_id', ''));
  if (v_r->>'ok')::boolean is not true or (v_r->>'unchanged')::boolean is not true
     or (select count(*) from public.audit_log) <> v_n then
    raise exception 'FALLA §3d: mover al mismo sitio → %', v_r;
  end if;
  -- e) Ciudad debajo de Zona: los nombres de los dos padres y el path
  v_r := public.move_org_unit(jsonb_build_object('id', v_ciudad, 'parent_id', v_zona));
  v_d := pg_temp.last_audit('branch.org_unit_moved', v_ciudad::text);
  if (v_r->>'ok')::boolean is not true or v_d->>'from' is distinct from 'CI País' or v_d->>'to' is distinct from 'CI Zona'
     or not ((select path from public.org_units where id = v_ciudad)
             operator(extensions.<@) (select path from public.org_units where id = v_zona)) then
    raise exception 'FALLA §3e: mover debajo de otro → % / %', v_r, v_d;
  end if;
  -- f) un destino que no existe, y sin el módulo
  v_r := public.move_org_unit(jsonb_build_object('id', v_ciudad, 'parent_id', gen_random_uuid()));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §3f: destino inexistente → %', v_r;
  end if;
  update public.module_switches set enabled = false where key = 'module_sucursales';
  v_r := public.move_org_unit(jsonb_build_object('id', v_ciudad, 'parent_id', null));
  if v_r->>'error' is distinct from 'module_disabled' then
    raise exception 'FALLA §3f: sin el módulo → %', v_r;
  end if;
  raise notice 'OK §3: el ciclo se rechaza, mover arrastra el path, el mismo sitio no escribe y la bitácora lleva nombres';
end $$;
rollback;

-- 4) delete_org_unit -------------------------------------------------
begin;
do $$
declare
  v_admin  uuid := pg_temp.mk_user('admin');
  v_staff  uuid := pg_temp.mk_user('personal');
  v_kind   uuid := pg_temp.first_kind();
  v_kname  text;
  v_pais   uuid;
  v_ciudad uuid;
  v_role   uuid;
  v_r      jsonb;
  v_d      jsonb;
begin
  perform pg_temp.as_user(v_admin);
  update public.module_switches set enabled = true where key = 'module_sucursales';
  select name into v_kname from public.org_unit_kinds where id = v_kind;
  select id into v_role from public.roles where system_key = 'employee' limit 1;
  v_r := public.save_org_unit(jsonb_build_object('name', 'CI País', 'kind_id', v_kind));
  v_pais := (v_r->>'id')::uuid;
  v_r := public.save_org_unit(jsonb_build_object('name', 'CI Ciudad', 'kind_id', v_kind, 'parent_id', v_pais));
  v_ciudad := (v_r->>'id')::uuid;
  if v_pais is null or v_ciudad is null or v_role is null then
    raise exception 'FALLA §4: faltan los niveles o el rol Empleado → %', v_r;
  end if;
  -- a) con un nivel debajo no
  v_r := public.delete_org_unit(v_pais);
  if v_r->>'error' is distinct from 'invalid_state' then
    raise exception 'FALLA §4a: se borró un nivel con otro debajo → %', v_r;
  end if;
  -- b) con un rol con alcance en el nivel tampoco (antes salía el error crudo de la FK)
  insert into public.staff_roles (user_id, role_id, org_unit_id) values (v_staff, v_role, v_ciudad);
  v_r := public.delete_org_unit(v_ciudad);
  if v_r->>'error' is distinct from 'invalid_state' or v_r->>'message' not like '%roles del personal%' then
    raise exception 'FALLA §4b: se borró un nivel con roles de alcance → %', v_r;
  end if;
  delete from public.staff_roles where org_unit_id = v_ciudad;
  -- c) sin nada que lo sostenga sí, con name/kind/parent
  v_r := public.delete_org_unit(v_ciudad);
  v_d := pg_temp.last_audit('branch.org_unit_deleted', v_ciudad::text);
  if (v_r->>'ok')::boolean is not true or exists (select 1 from public.org_units where id = v_ciudad)
     or v_d->>'name' is distinct from 'CI Ciudad' or v_d->>'kind' is distinct from v_kname
     or v_d->>'parent' is distinct from 'CI País' then
    raise exception 'FALLA §4c: borrar un nivel vacío → % / %', v_r, v_d;
  end if;
  v_r := public.delete_org_unit(v_pais);
  v_d := pg_temp.last_audit('branch.org_unit_deleted', v_pais::text);
  if (v_r->>'ok')::boolean is not true or not (v_d ? 'parent') or v_d->>'parent' is not null then
    raise exception 'FALLA §4c: borrar un nivel de arriba → % / %', v_r, v_d;
  end if;
  -- d) uno que ya no existe
  v_r := public.delete_org_unit(v_pais);
  if v_r->>'error' is distinct from 'not_found' then
    raise exception 'FALLA §4d: borrar dos veces → %', v_r;
  end if;
  raise notice 'OK §4: un nivel con roles de alcance no se borra; vacío sí, con nombre, tipo y padre en la bitácora';
end $$;
rollback;

-- 5) move_branch y los privilegios de las tres funciones nuevas --------
begin;
-- D116 (4-nov): con Facturación encendida, abrir una sucursal pide además su
-- establecimiento y sus puntos de emisión (verificar-sucursales-separadas.sql
-- §3). Este bloque prueba solo la caja «pos»: Facturación, apagada como en una
-- base nueva.
update public.module_switches set enabled = false where key = 'module_facturacion';
do $$
declare
  v_admin     uuid := pg_temp.mk_user('admin');
  v_client    uuid := pg_temp.mk_user('cliente');
  v_kind      uuid := pg_temp.first_kind();
  v_pais      uuid;
  v_branch    uuid;
  v_bname     text;
  v_norte     uuid;
  v_npos      uuid;
  v_r         jsonb;
  v_d         jsonb;
  v_denied    int := 0;
  v_forbidden int := 0;
begin
  perform pg_temp.as_user(v_admin);
  update public.module_switches set enabled = true where key = 'module_sucursales';
  select id, name into v_branch, v_bname from public.branches where is_default;
  update public.branches set org_unit_id = null where id = v_branch;
  v_r := public.save_org_unit(jsonb_build_object('name', 'CI País', 'kind_id', v_kind));
  v_pais := (v_r->>'id')::uuid;
  if v_pais is null then
    raise exception 'FALLA §5: no se creó el nivel → %', v_r;
  end if;
  -- a) la Matriz cuelga del nivel, con bitácora
  v_r := public.move_branch(jsonb_build_object('id', v_branch, 'org_unit_id', v_pais));
  v_d := pg_temp.last_audit('branch.moved', v_branch::text);
  if (v_r->>'ok')::boolean is not true or v_r ? 'unchanged'
     or (select org_unit_id from public.branches where id = v_branch) is distinct from v_pais
     or v_d->>'name' is distinct from v_bname or v_d->>'to' is distinct from 'CI País'
     or not (v_d ? 'from') or v_d->>'from' is not null then
    raise exception 'FALLA §5a: colgar la Matriz → % / %', v_r, v_d;
  end if;
  -- b) el mismo nivel: unchanged
  v_r := public.move_branch(jsonb_build_object('id', v_branch, 'org_unit_id', v_pais));
  if (v_r->>'unchanged')::boolean is not true then
    raise exception 'FALLA §5b: el mismo nivel → %', v_r;
  end if;
  -- c) y vuelve a «sin nivel»
  v_r := public.move_branch(jsonb_build_object('id', v_branch, 'org_unit_id', null));
  v_d := pg_temp.last_audit('branch.moved', v_branch::text);
  if (v_r->>'ok')::boolean is not true
     or (select org_unit_id from public.branches where id = v_branch) is not null
     or v_d->>'from' is distinct from 'CI País' or not (v_d ? 'to') or v_d->>'to' is not null then
    raise exception 'FALLA §5c: dejar la Matriz sin nivel → % / %', v_r, v_d;
  end if;
  -- d) abrir una sucursal exige una caja «pos» activa (G02b): nace planificada,
  --    su caja se apaga sin guarda, y a 'active' no pasa hasta encenderla
  v_r := public.save_branch(jsonb_build_object('name', 'CI Norte', 'status', 'planned'));
  v_norte := (v_r->>'id')::uuid;
  select id into v_npos from public.cash_registers where branch_id = v_norte and kind = 'pos';
  if v_norte is null or v_npos is null then
    raise exception 'FALLA §5d: no se creó la sucursal con su caja → %', v_r;
  end if;
  v_r := public.save_cash_register(jsonb_build_object('id', v_npos, 'name', 'Caja principal', 'active', false));
  if (v_r->>'ok')::boolean is not true then
    raise exception 'FALLA §5d: la caja de una sucursal planificada no se desactivó → %', v_r;
  end if;
  v_r := public.save_branch(jsonb_build_object('id', v_norte, 'name', 'CI Norte', 'status', 'active'));
  if v_r->>'error' is distinct from 'invalid_state' or v_r->>'message' not like '%Activa una caja%'
     or (select status from public.branches where id = v_norte) <> 'planned' then
    raise exception 'FALLA §5d: la sucursal se abrió sin ninguna caja activa → %', v_r;
  end if;
  v_r := public.save_cash_register(jsonb_build_object('id', v_npos, 'name', 'Caja principal', 'active', true));
  v_r := public.save_branch(jsonb_build_object('id', v_norte, 'name', 'CI Norte', 'status', 'active'));
  v_d := pg_temp.last_audit('branch.status_changed', v_norte::text);
  if (v_r->>'ok')::boolean is not true or (select status from public.branches where id = v_norte) <> 'active'
     or v_d->>'from' is distinct from 'planned' or v_d->>'to' is distinct from 'active' then
    raise exception 'FALLA §5d: con la caja activa no se abrió → % / %', v_r, v_d;
  end if;
  -- e) la ficha sin la clave org_unit_id conserva el nivel; con null lo quita
  v_r := public.move_branch(jsonb_build_object('id', v_norte, 'org_unit_id', v_pais));
  if (v_r->>'ok')::boolean is not true then
    raise exception 'FALLA §5e: no se colgó la sucursal nueva → %', v_r;
  end if;
  v_r := public.save_branch(jsonb_build_object('id', v_norte, 'name', 'CI Norte', 'status', 'active', 'city', 'CI ciudad'));
  if (v_r->>'ok')::boolean is not true
     or (select org_unit_id from public.branches where id = v_norte) is distinct from v_pais then
    raise exception 'FALLA §5e: guardar la ficha sin org_unit_id quitó el nivel → %', v_r;
  end if;
  v_r := public.save_branch(jsonb_build_object('id', v_norte, 'name', 'CI Norte', 'status', 'active', 'org_unit_id', null));
  if (v_r->>'ok')::boolean is not true
     or (select org_unit_id from public.branches where id = v_norte) is not null then
    raise exception 'FALLA §5e: org_unit_id en null no dejó la sucursal sin nivel → %', v_r;
  end if;
  -- f) un nivel que no existe, y sin el módulo
  v_r := public.move_branch(jsonb_build_object('id', v_branch, 'org_unit_id', gen_random_uuid()));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §5f: nivel inexistente → %', v_r;
  end if;
  update public.module_switches set enabled = false where key = 'module_sucursales';
  v_r := public.move_branch(jsonb_build_object('id', v_branch, 'org_unit_id', v_pais));
  if v_r->>'error' is distinct from 'module_disabled' then
    raise exception 'FALLA §5f: sin el módulo → %', v_r;
  end if;
  -- g) anon no ejecuta ninguna de las tres funciones nuevas
  set local role anon;
  begin
    perform public.delete_cash_register(gen_random_uuid());
  exception when insufficient_privilege then v_denied := v_denied + 1;
  end;
  begin
    perform public.move_org_unit('{}'::jsonb);
  exception when insufficient_privilege then v_denied := v_denied + 1;
  end;
  begin
    perform public.move_branch('{}'::jsonb);
  exception when insufficient_privilege then v_denied := v_denied + 1;
  end;
  reset role;
  if v_denied <> 3 then
    raise exception 'FALLA §5g: anon ejecutó alguna de las tres funciones nuevas (% de 3 negadas)', v_denied;
  end if;
  -- h) un cliente las ejecuta pero recibe forbidden
  perform pg_temp.as_user(v_client);
  set local role authenticated;
  if public.delete_cash_register(gen_random_uuid())->>'error' = 'forbidden' then v_forbidden := v_forbidden + 1; end if;
  if public.move_org_unit('{}'::jsonb)->>'error' = 'forbidden' then v_forbidden := v_forbidden + 1; end if;
  if public.move_branch('{}'::jsonb)->>'error' = 'forbidden' then v_forbidden := v_forbidden + 1; end if;
  reset role;
  if v_forbidden <> 3 then
    raise exception 'FALLA §5h: un cliente no recibió forbidden en las tres (% de 3)', v_forbidden;
  end if;
  raise notice 'OK §5: la sucursal cuelga y vuelve con bitácora; abrir exige una caja activa y la ficha sin org_unit_id conserva el nivel; anon no ejecuta y un cliente recibe forbidden';
end $$;
rollback;

-- 6) Todo pedido tiene sucursal (8.2) ----------------------------------
begin;
do $$
declare
  v_branch uuid;
begin
  if (select is_nullable from information_schema.columns
       where table_schema = 'public' and table_name = 'orders' and column_name = 'branch_id') <> 'NO' then
    raise exception 'FALLA §6a: orders.branch_id debió quedar obligatoria';
  end if;
  insert into public.orders (customer_name) values ('CI sin sucursal') returning branch_id into v_branch;
  if v_branch is null or v_branch is distinct from public.default_branch_id() then
    raise exception 'FALLA §6b: un pedido sin sucursal debió tomar la principal (%)', v_branch;
  end if;
  begin
    insert into public.orders (customer_name, branch_id) values ('CI sucursal null', null);
    raise exception 'FALLA §6c: un pedido con la sucursal en null debió rechazarse';
  exception when not_null_violation then null;
  end;
  raise notice 'OK §6: todo pedido tiene sucursal; sin ella, la principal; null se rechaza';
end $$;
rollback;
