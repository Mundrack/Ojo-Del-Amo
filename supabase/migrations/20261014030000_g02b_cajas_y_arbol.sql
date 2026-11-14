-- =====================================================================
-- G02b · Cajas que se borran si nunca se usaron, bitácora que dice cuál,
-- y el árbol de la cadena que se acomoda moviendo bloques
-- (pedido del dueño al probar Sucursales, 2026-10-13/14; docs/25 §6.1).
--
-- Siete funciones, todas `create or replace` (idempotente, sin DDL ni
-- datos: no destructiva), `security definer` con `search_path = public`,
-- `is_admin()` primero y sus privilegios justo debajo:
--   · save_cash_register: la misma de G02, pero la bitácora distingue
--     «creó» de «guardó», lleva el nombre y la sucursal, y al renombrar
--     guarda «antes «X»». REGLA NUEVA: la única caja «pos» activa de una
--     sucursal abierta no se desactiva (la factura del local la necesita).
--   · delete_cash_register (nueva): borra una caja solo si nunca se usó
--     (sin turnos, sin punto de emisión del SRI, sin asientos); nunca la
--     web ni la única caja activa de una sucursal abierta. El mensaje dice
--     las causas reales y las dos salidas: renombrar o desactivar.
--   · move_org_unit y move_branch (nuevas): solo mueven un nivel debajo de
--     otro (o arriba de todo) y una sucursal a un nivel (o a «sin nivel»).
--     Si el destino es el de hoy devuelven `unchanged` sin escribir ni
--     registrar. El trigger de G02 sigue impidiendo ciclos.
--   · save_org_unit, delete_org_unit y save_branch: la lógica de G02 con la
--     bitácora que ahora guarda nombres (nivel, tipo, padre, sucursal,
--     estado) para que Gerencia → Bitácora diga cuál. REGLAS NUEVAS: un
--     nivel que es alcance de roles del personal (staff_roles.org_unit_id)
--     no se borra (el mensaje pide cambiarlos); una sucursal pasa a 'active'
--     solo si tiene una caja «pos» activa (la principal nunca sale de
--     'active', así que no la toca); y save_branch solo cambia org_unit_id
--     si la clave viene en p (ausente = se conserva, null = sin nivel;
--     mover es cosa de move_branch).
-- Columnas usadas (comprobadas en las migraciones): cash_registers(id,
-- tenant_id, branch_id, name, kind, active), branches(name, status,
-- org_unit_id, is_default, legal_entity_id), org_units(id, tenant_id,
-- parent_id, kind_id, name), org_unit_kinds(id, name), cash_sessions /
-- sri_emission_points / journal_lines.cash_register_id, staff_roles.org_unit_id.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) save_cash_register · crear o editar, con bitácora útil y la guarda
--    de la última caja activa
-- ---------------------------------------------------------------------
create or replace function public.save_cash_register(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_id     uuid := public.try_uuid(p->>'id');
  v_branch uuid := public.try_uuid(p->>'branch_id');
  v_name   text := btrim(coalesce(p->>'name', ''));
  v_active boolean;
  v_kind   text;
  v_was    boolean;
  v_old    text;
  v_bname  text;
  v_bstat  text;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador cambia las cajas.');
  end if;
  if char_length(v_name) not between 1 and 60
     or jsonb_typeof(p->'active') is distinct from 'boolean' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El nombre de la caja va de 1 a 60 caracteres.');
  end if;
  v_active := (p->>'active')::boolean;
  if v_id is null then
    if v_branch is null or not exists (select 1 from public.branches
                                        where id = v_branch and tenant_id = public.current_tenant_id()) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Esa sucursal no existe.');
    end if;
  else
    select branch_id, kind, active, name into v_branch, v_kind, v_was, v_old from public.cash_registers
     where id = v_id and tenant_id = public.current_tenant_id();
    if not found then
      return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa caja no existe.');
    end if;
    if v_kind = 'web' and not v_active then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'La caja web no se desactiva: recibe los pedidos de la página.');
    end if;
  end if;
  select name, status into v_bname, v_bstat from public.branches where id = v_branch;
  -- La factura del local busca una caja «pos» activa de la sucursal: la
  -- última que queda en una sucursal abierta no se apaga.
  if v_id is not null and v_kind = 'pos' and v_was and not v_active and v_bstat = 'active'
     and not exists (select 1 from public.cash_registers
                      where branch_id = v_branch and kind = 'pos' and active and id <> v_id) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Es la única caja activa de la sucursal: activa otra antes de desactivar esta.');
  end if;
  if exists (select 1 from public.cash_registers
              where branch_id = v_branch and lower(btrim(name)) = lower(v_name)
                and id is distinct from v_id) then
    return jsonb_build_object('ok', false, 'error', 'duplicate',
      'message', 'Esa sucursal ya tiene una caja con ese nombre.');
  end if;
  if v_id is null then
    insert into public.cash_registers (branch_id, name, kind, active)
    values (v_branch, v_name, 'pos', v_active) returning id into v_id;
    perform public.log_audit('branch.cash_register_created', 'cash_register', v_id::text,
      jsonb_build_object('name', v_name, 'branch', v_bname, 'active', v_active));
  else
    update public.cash_registers set name = v_name, active = v_active where id = v_id;
    perform public.log_audit('branch.cash_register_saved', 'cash_register', v_id::text,
      jsonb_build_object('name', v_name, 'branch', v_bname, 'active', v_active)
        || case when v_old is distinct from v_name then jsonb_build_object('renamed_from', v_old)
                else '{}'::jsonb end);
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.save_cash_register(jsonb) from public, anon;
grant execute on function public.save_cash_register(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 2) delete_cash_register · borrar una caja que nunca se usó
-- ---------------------------------------------------------------------
create or replace function public.delete_cash_register(p_id uuid)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_reg    record;
  v_bname  text;
  v_bstat  text;
  v_causes text[] := '{}';
  v_list   text;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador cambia las cajas.');
  end if;
  select r.id, r.name, r.kind, r.active, r.branch_id into v_reg from public.cash_registers r
   where r.id = p_id and r.tenant_id = public.current_tenant_id();
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa caja no existe.');
  end if;
  if v_reg.kind = 'web' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La caja web no se borra: recibe los pedidos de la página.');
  end if;
  -- Las causas reales, en el orden en que aparecen en la vida de una caja.
  -- Los puntos de emisión no se borran (no existe delete_sri_emission_point:
  -- la numeración del SRI se conserva).
  if exists (select 1 from public.cash_sessions where cash_register_id = p_id) then
    v_causes := array_append(v_causes, 'turnos de caja');
  end if;
  if exists (select 1 from public.sri_emission_points where cash_register_id = p_id) then
    v_causes := array_append(v_causes, 'un punto de emisión del SRI');
  end if;
  if exists (select 1 from public.journal_lines where cash_register_id = p_id) then
    v_causes := array_append(v_causes, 'asientos contables');
  end if;
  if cardinality(v_causes) > 0 then
    v_list := case when cardinality(v_causes) = 1 then v_causes[1]
                   else array_to_string(v_causes[1:cardinality(v_causes) - 1], ', ')
                        || ' y ' || v_causes[cardinality(v_causes)] end;
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Esa caja ya tiene ' || v_list || ': no se puede borrar. Si el nombre está mal, '
                 || 'cámbialo desde la caja; si ya no la usas, desactívala (su historial se conserva).');
  end if;
  select name, status into v_bname, v_bstat from public.branches where id = v_reg.branch_id;
  if v_bstat = 'active' and v_reg.active and not exists (
       select 1 from public.cash_registers
        where branch_id = v_reg.branch_id and kind = 'pos' and active and id <> p_id) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Es la única caja activa de la sucursal: crea o activa otra antes de borrar esta.');
  end if;
  -- Red para cualquier tabla futura que cuelgue de la caja.
  begin
    delete from public.cash_registers where id = p_id;
  exception when foreign_key_violation then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Esa caja ya se usó: no se puede borrar. Cámbiale el nombre o desactívala; su historial se conserva.');
  end;
  perform public.log_audit('branch.cash_register_deleted', 'cash_register', p_id::text,
    jsonb_build_object('name', v_reg.name, 'branch', v_bname));
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.delete_cash_register(uuid) from public, anon;
grant execute on function public.delete_cash_register(uuid) to authenticated;

-- ---------------------------------------------------------------------
-- 3) move_org_unit · colgar un nivel de otro (o arriba de todo)
-- ---------------------------------------------------------------------
create or replace function public.move_org_unit(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_id      uuid := public.try_uuid(p->>'id');
  v_parent  uuid := public.try_uuid(p->>'parent_id');
  v_current uuid;
  v_name    text;
  v_from    text;
  v_to      text;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador cambia el árbol de la cadena.');
  end if;
  if not public.is_module_enabled('module_sucursales') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'El árbol de la cadena se usa con Sucursales encendido (Configuración → Módulos).');
  end if;
  select u.name, u.parent_id, pu.name into v_name, v_current, v_from from public.org_units u
    left join public.org_units pu on pu.id = u.parent_id
   where u.id = v_id and u.tenant_id = public.current_tenant_id();
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese nivel no existe.');
  end if;
  if p->>'parent_id' is not null and p->>'parent_id' <> '' then
    select name into v_to from public.org_units
     where id = v_parent and tenant_id = public.current_tenant_id();
    if v_to is null then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Ese nivel de destino no existe.');
    end if;
  else
    v_parent := null;
  end if;
  if v_parent = v_id then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Un nivel no puede quedar debajo de sí mismo.');
  end if;
  -- Soltarlo donde ya estaba no escribe ni deja fila en la bitácora.
  if v_parent is not distinct from v_current then
    return jsonb_build_object('ok', true, 'id', v_id, 'unchanged', true);
  end if;
  -- El trigger org_units_set_path rechaza el ciclo con este mismo mensaje y
  -- org_units_move_children arrastra los descendientes.
  begin
    update public.org_units set parent_id = v_parent where id = v_id;
  exception when raise_exception or check_violation then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Un nivel no puede quedar debajo de sí mismo.');
  end;
  perform public.log_audit('branch.org_unit_moved', 'org_unit', v_id::text,
    jsonb_build_object('name', v_name, 'from', v_from, 'to', v_to));
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.move_org_unit(jsonb) from public, anon;
grant execute on function public.move_org_unit(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 4) move_branch · colgar una sucursal de un nivel (o dejarla sin nivel)
-- ---------------------------------------------------------------------
create or replace function public.move_branch(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_id      uuid := public.try_uuid(p->>'id');
  v_unit    uuid := public.try_uuid(p->>'org_unit_id');
  v_current uuid;
  v_name    text;
  v_from    text;
  v_to      text;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador cambia las sucursales.');
  end if;
  if not public.is_module_enabled('module_sucursales') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'El árbol de la cadena se usa con Sucursales encendido (Configuración → Módulos).');
  end if;
  select b.name, b.org_unit_id, u.name into v_name, v_current, v_from from public.branches b
    left join public.org_units u on u.id = b.org_unit_id
   where b.id = v_id and b.tenant_id = public.current_tenant_id();
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa sucursal no existe.');
  end if;
  if p->>'org_unit_id' is not null and p->>'org_unit_id' <> '' then
    select name into v_to from public.org_units
     where id = v_unit and tenant_id = public.current_tenant_id();
    if v_to is null then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Ese nivel no existe.');
    end if;
  else
    v_unit := null;
  end if;
  if v_unit is not distinct from v_current then
    return jsonb_build_object('ok', true, 'id', v_id, 'unchanged', true);
  end if;
  -- updated_at lo pone trg_branches_updated_at.
  update public.branches set org_unit_id = v_unit where id = v_id;
  perform public.log_audit('branch.moved', 'branch', v_id::text,
    jsonb_build_object('name', v_name, 'from', v_from, 'to', v_to));
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.move_branch(jsonb) from public, anon;
grant execute on function public.move_branch(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 5) save_org_unit · la de G02, con nombres en la bitácora
-- ---------------------------------------------------------------------
create or replace function public.save_org_unit(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_id     uuid := public.try_uuid(p->>'id');
  v_parent uuid := public.try_uuid(p->>'parent_id');
  v_kind   uuid := public.try_uuid(p->>'kind_id');
  v_name   text := btrim(coalesce(p->>'name', ''));
  v_new    boolean := (public.try_uuid(p->>'id') is null);
  v_kname  text;
  v_pname  text;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador cambia el árbol de la cadena.');
  end if;
  if not public.is_module_enabled('module_sucursales') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'El árbol de la cadena se usa con Sucursales encendido (Configuración → Módulos).');
  end if;
  if char_length(v_name) not between 1 and 120 or v_kind is null
     or not exists (select 1 from public.org_unit_kinds
                     where id = v_kind and tenant_id = public.current_tenant_id())
     or (p->>'parent_id' is not null and p->>'parent_id' <> '' and
         (v_parent is null or not exists (select 1 from public.org_units
                                           where id = v_parent and tenant_id = public.current_tenant_id()))) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Revisa el nombre, el nivel y de qué cuelga.');
  end if;
  -- Los nombres del tipo y del padre se leen aquí, nunca vienen del cliente.
  select name into v_kname from public.org_unit_kinds where id = v_kind;
  select name into v_pname from public.org_units where id = v_parent;
  begin
    if v_id is null then
      insert into public.org_units (parent_id, kind_id, name)
      values (v_parent, v_kind, v_name) returning id into v_id;
    else
      update public.org_units set parent_id = v_parent, kind_id = v_kind, name = v_name
       where id = v_id and tenant_id = public.current_tenant_id();
      if not found then
        return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese nivel no existe.');
      end if;
    end if;
  exception when raise_exception or check_violation then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Un nivel no puede quedar debajo de sí mismo.');
  end;
  perform public.log_audit(
    case when v_new then 'branch.org_unit_created' else 'branch.org_unit_saved' end,
    'org_unit', v_id::text,
    jsonb_build_object('name', v_name, 'kind', v_kname, 'parent', v_pname));
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.save_org_unit(jsonb) from public, anon;
grant execute on function public.save_org_unit(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 6) delete_org_unit · solo si no tiene nada debajo ni roles con alcance
-- ---------------------------------------------------------------------
create or replace function public.delete_org_unit(p_id uuid)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_name  text;
  v_kname text;
  v_pname text;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador cambia el árbol de la cadena.');
  end if;
  -- El nombre se lee antes del delete: después ya no existe.
  select u.name, k.name, pu.name into v_name, v_kname, v_pname from public.org_units u
    join public.org_unit_kinds k on k.id = u.kind_id
    left join public.org_units pu on pu.id = u.parent_id
   where u.id = p_id and u.tenant_id = public.current_tenant_id();
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese nivel no existe.');
  end if;
  if exists (select 1 from public.org_units where parent_id = p_id)
     or exists (select 1 from public.branches where org_unit_id = p_id) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ese nivel tiene otros niveles o sucursales: muévelos antes de borrarlo.');
  end if;
  -- staff_roles.org_unit_id (G03): un rol con alcance en el nivel lo sostiene.
  if exists (select 1 from public.staff_roles where org_unit_id = p_id) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ese nivel es el alcance de roles del personal: cámbialos antes de borrarlo.');
  end if;
  begin
    delete from public.org_units where id = p_id;
  exception when foreign_key_violation then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ese nivel todavía se usa en otra parte: revísalo antes de borrarlo.');
  end;
  perform public.log_audit('branch.org_unit_deleted', 'org_unit', p_id::text,
    jsonb_build_object('name', v_name, 'kind', v_kname, 'parent', v_pname));
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.delete_org_unit(uuid) from public, anon;
grant execute on function public.delete_org_unit(uuid) to authenticated;

-- ---------------------------------------------------------------------
-- 7) save_branch · la de G02 con el nombre en la bitácora; abrir exige una
--    caja «pos» activa y org_unit_id solo cambia si viene en p
-- ---------------------------------------------------------------------
create or replace function public.save_branch(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_id      uuid := public.try_uuid(p->>'id');
  v_entity  uuid := public.try_uuid(p->>'legal_entity_id');
  v_unit    uuid := public.try_uuid(p->>'org_unit_id');
  v_name    text := btrim(coalesce(p->>'name', ''));
  v_address text := nullif(btrim(coalesce(p->>'address', '')), '');
  v_city    text := nullif(btrim(coalesce(p->>'city', '')), '');
  v_status  text := coalesce(nullif(p->>'status', ''), 'active');
  v_old     record;
  v_new     uuid;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador cambia las sucursales.');
  end if;
  if char_length(v_name) not between 1 and 120
     or char_length(coalesce(v_address, '')) > 200 or char_length(coalesce(v_city, '')) > 80
     or v_status not in ('planned', 'active', 'temporarily_closed', 'closed')
     or (p->>'org_unit_id' is not null and p->>'org_unit_id' <> '' and
         (v_unit is null or not exists (select 1 from public.org_units
                                         where id = v_unit and tenant_id = public.current_tenant_id())))
     or (v_entity is not null and not exists (select 1 from public.legal_entities
                                               where id = v_entity and tenant_id = public.current_tenant_id())) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Revisa el nombre, la dirección, el estado y la entidad legal de la sucursal.');
  end if;
  if exists (select 1 from public.branches
              where tenant_id = public.current_tenant_id()
                and lower(btrim(name)) = lower(v_name) and id is distinct from v_id) then
    return jsonb_build_object('ok', false, 'error', 'duplicate',
      'message', 'Ya hay una sucursal con ese nombre.');
  end if;
  if v_id is null then
    if not public.is_module_enabled('module_sucursales') then
      return jsonb_build_object('ok', false, 'error', 'module_disabled',
        'message', 'Para abrir otra sucursal enciende Sucursales en Configuración → Módulos.');
    end if;
    insert into public.branches (legal_entity_id, org_unit_id, name, address, city, status)
    values (coalesce(v_entity, (select id from public.legal_entities
                                 where tenant_id = public.current_tenant_id() and is_default)),
            v_unit, v_name, v_address, v_city, v_status)
    returning id into v_new;
    insert into public.cash_registers (branch_id, name, kind)
    values (v_new, 'Caja principal', 'pos'), (v_new, 'Web', 'web');
    perform public.log_audit('branch.saved', 'branch', v_new::text,
      jsonb_build_object('name', v_name, 'status', v_status));
    return jsonb_build_object('ok', true, 'id', v_new);
  end if;
  select * into v_old from public.branches
   where id = v_id and tenant_id = public.current_tenant_id();
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa sucursal no existe.');
  end if;
  -- La predeterminada atiende la web y los pedidos sin sucursal: no se cierra.
  if v_old.is_default and v_status <> 'active' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La sucursal principal no se puede cerrar: atiende los pedidos de la web.');
  end if;
  -- La factura del local y el turno de caja buscan una caja «pos» activa de
  -- la sucursal: no se abre sin una. (Las guardas de save_cash_register y
  -- delete_cash_register solo cuidan las ya abiertas; la principal nunca
  -- sale de 'active', así que esto no la toca.)
  if v_status = 'active' and v_old.status <> 'active'
     and not exists (select 1 from public.cash_registers
                      where branch_id = v_id and kind = 'pos' and active) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Activa una caja de la sucursal antes de abrirla.');
  end if;
  -- org_unit_id solo cambia si la clave viene en p (la ficha con Sucursales
  -- apagado no la manda); null explícito = sin nivel. Mover es de move_branch.
  update public.branches
     set name = v_name, address = v_address, city = v_city, status = v_status,
         org_unit_id = case when p ? 'org_unit_id' then v_unit else org_unit_id end,
         legal_entity_id = coalesce(v_entity, legal_entity_id)
   where id = v_id;
  perform public.log_audit(
    case when v_status is distinct from v_old.status then 'branch.status_changed' else 'branch.saved' end,
    'branch', v_id::text,
    case when v_status is distinct from v_old.status
      then jsonb_build_object('name', v_name, 'from', v_old.status, 'to', v_status)
      else jsonb_build_object('name', v_name) end);
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.save_branch(jsonb) from public, anon;
grant execute on function public.save_branch(jsonb) to authenticated;
