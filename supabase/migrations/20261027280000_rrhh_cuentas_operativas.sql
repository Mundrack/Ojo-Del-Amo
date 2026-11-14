-- =====================================================================
-- F-153 (B9.3, auditoría final parte 6): RRHH administra las cuentas
-- operativas, como dice la tabla del dueño (docs/25 §6.2, DR34).
--
-- La tabla dice que RRHH crea y da de baja las cuentas del personal,
-- restablece las contraseñas de los empleados y de los encargados de caja
-- y da el permiso temporal de caja. La regla de D31 («nadie da más de lo
-- que tiene, ni en un alcance mayor que el suyo») se lo impedía: RRHH no
-- tiene los permisos de la operación (ver pedidos, cobrar, operar la caja),
-- así que no podía crear un Empleado ni un Encargado de caja, ni
-- restablecerle la contraseña a un empleado, ni dar el permiso temporal.
--
-- Un rol operativo es el que solo tiene permisos de la operación diaria
-- (operational_permission_keys: ver y crear pedidos, cambiar su estado,
-- confirmar cobros y operar la caja; son los mismos que se dan como permiso
-- temporal, más ver pedidos). Ese rol lo da, y administra a quien solo
-- tiene roles así, quien tiene staff.manage en ese alcance, aunque no tenga
-- esos permisos. Los demás roles siguen con la regla de D31: RRHH no crea
-- ni asigna Contabilidad (podría aprobar la nómina que ella misma revisa)
-- ni le restablece la contraseña. Dar el permiso temporal pide
-- cash.grant_temporary en esa sucursal (la lista de permisos ya es solo
-- operativa); nadie se lo da a sí mismo.
--
-- CREATE OR REPLACE conserva los permisos de cada función (se repiten tal
-- cual). Idempotente y no destructiva.
-- =====================================================================

create or replace function public.operational_permission_keys()
returns text[]
language sql immutable
set search_path = public
as $$
  select array['orders.view', 'orders.create', 'orders.update_status', 'payments.confirm', 'cash.operate']::text[];
$$;

revoke all on function public.operational_permission_keys() from public, anon, authenticated;

-- La persona tiene al menos un rol vigente o futuro y todos son operativos.
create or replace function public.staff_roles_all_operational(p_user uuid)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select exists (select 1 from public.staff_roles sr
                  where sr.user_id = p_user and sr.tenant_id = public.current_tenant_id()
                    and (sr.ends_on is null or sr.ends_on >= (now() at time zone 'America/Guayaquil')::date))
     and not exists (select 1 from public.staff_roles sr
                       join public.role_permissions rp on rp.role_id = sr.role_id
                      where sr.user_id = p_user and sr.tenant_id = public.current_tenant_id()
                        and (sr.ends_on is null or sr.ends_on >= (now() at time zone 'America/Guayaquil')::date)
                        and not (rp.permission_key = any (public.operational_permission_keys())));
$$;

revoke all on function public.staff_roles_all_operational(uuid) from public, anon, authenticated;

create or replace function public.staff_account_authorize(p_action text, p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_uid    uuid := auth.uid();
  v_member public.staff_members%rowtype;
  v_id     uuid := public.try_uuid(p->>'member_id');
  v_name   text := btrim(coalesce(p->>'full_name', ''));
  v_email  text := lower(btrim(coalesce(p->>'email', '')));
  v_cedula text := nullif(btrim(coalesce(p->>'cedula', '')), '');
  v_phone  text := nullif(btrim(coalesce(p->>'phone', '')), '');
  v_role   uuid := public.try_uuid(p->>'role_id');
  v_branch uuid := public.try_uuid(p->>'branch_id');
  v_unit   uuid := public.try_uuid(p->>'org_unit_id');
  v_keys   text[];
  v_today  date := (now() at time zone 'America/Guayaquil')::date;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Inicia sesión.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    p := '{}'::jsonb;
  end if;

  -- Primer ingreso: la propia persona cambia su contraseña temporal.
  if p_action = 'first_password' then
    select * into v_member from public.staff_members
     where user_id = v_uid and status = 'active' and must_change_password;
    if not found then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Tu cuenta no tiene una contraseña temporal pendiente.');
    end if;
    return jsonb_build_object('ok', true, 'member_id', v_member.id, 'user_id', v_uid, 'actor', v_uid);
  end if;

  if p_action = 'create' then
    if not public.has_permission('staff.manage') then
      return jsonb_build_object('ok', false, 'error', 'forbidden',
        'message', 'No tienes permiso para crear cuentas del personal.');
    end if;
    if char_length(v_name) not between 2 and 120
       or v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' or char_length(v_email) > 254
       or v_cedula is null or not public.is_valid_cedula(v_cedula)
       or (v_phone is not null and v_phone !~ '^[0-9+ ]{7,20}$')
       or v_role is null
       or (v_branch is not null and v_unit is not null)
       or not exists (select 1 from public.roles where id = v_role and tenant_id = public.current_tenant_id())
       or (v_branch is not null and not exists (select 1 from public.branches
                                                 where id = v_branch and tenant_id = public.current_tenant_id()))
       or (v_unit is not null and not exists (select 1 from public.org_units
                                               where id = v_unit and tenant_id = public.current_tenant_id())) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Revisa el nombre, la cédula, el correo, el teléfono, el rol y la sucursal.');
    end if;
    if exists (select 1 from public.profiles where lower(email) = v_email)
       or exists (select 1 from public.staff_members
                   where tenant_id = public.current_tenant_id() and lower(email) = v_email) then
      return jsonb_build_object('ok', false, 'error', 'duplicate',
        'message', 'Ese correo ya tiene una cuenta. Si es del personal, asígnale el rol en Gerencia → Roles.');
    end if;
    if exists (select 1 from public.staff_members
                where tenant_id = public.current_tenant_id() and cedula = v_cedula) then
      return jsonb_build_object('ok', false, 'error', 'duplicate',
        'message', 'Esa cédula ya tiene una cuenta del personal.');
    end if;
    select coalesce(array_agg(permission_key), '{}') into v_keys
      from public.role_permissions where role_id = v_role;
    -- Nadie da más de lo que tiene, ni en un alcance mayor que el suyo (D31);
    -- un rol operativo lo da quien administra el personal ahí (F-153).
    if not public.holds_permissions_in_scope(
             case when v_keys <@ public.operational_permission_keys() then '{}'::text[] else v_keys end
             || array['staff.manage'], v_branch, v_unit) then
      return jsonb_build_object('ok', false, 'error', 'forbidden',
        'message', 'No puedes dar un rol con permisos que tú no tienes en ese alcance.');
    end if;
    insert into public.staff_members (full_name, cedula, email, phone, status, pending_assignment, created_by)
    values (v_name, v_cedula, v_email, v_phone, 'pending',
            jsonb_build_object('role_id', v_role, 'branch_id', v_branch, 'org_unit_id', v_unit),
            v_uid)
    returning * into v_member;
    return jsonb_build_object('ok', true, 'member_id', v_member.id, 'email', v_email,
      'full_name', v_name, 'actor', v_uid);
  end if;

  if p_action not in ('reset_password', 'suspend', 'reactivate', 'terminate') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Acción no válida.');
  end if;
  select * into v_member from public.staff_members
   where id = v_id and tenant_id = public.current_tenant_id();
  if not found or v_member.user_id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa cuenta del personal no existe.');
  end if;
  if v_member.user_id = v_uid then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Nadie cambia su propia cuenta desde aquí.');
  end if;

  if p_action = 'reset_password' then
    if not public.staff_can_reset(v_member.user_id) then
      return jsonb_build_object('ok', false, 'error', 'forbidden',
        'message', 'No tienes permiso para restablecer la contraseña de esa persona.');
    end if;
    if v_member.status <> 'active' then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Solo se restablece la contraseña de una cuenta activa.');
    end if;
    return jsonb_build_object('ok', true, 'member_id', v_member.id, 'user_id', v_member.user_id, 'actor', v_uid);
  end if;

  -- Suspender, reactivar o dar de baja: staff.manage en todo el alcance de
  -- esa persona (una sucursal no toca a quien es de todo el negocio, D31).
  if not public.covers_staff_member(v_member.user_id, array['staff.manage'], false) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para suspender ni dar de baja esa cuenta (su alcance es mayor que el tuyo).');
  end if;
  -- La base corta el acceso aquí mismo (staff_permission_ok); Auth bloquea
  -- después el ingreso.
  if p_action = 'suspend' then
    if v_member.status <> 'active' then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Solo se suspende una cuenta activa.');
    end if;
    update public.staff_members set status = 'suspended', updated_at = now() where id = v_member.id;
    perform public.log_audit('staff.account_suspended', 'staff_member', v_member.id::text, '{}'::jsonb);
  elsif p_action = 'reactivate' then
    if v_member.status <> 'suspended' then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Solo se reactiva una cuenta suspendida.');
    end if;
    update public.staff_members set status = 'active', updated_at = now() where id = v_member.id;
    perform public.log_audit('staff.account_reactivated', 'staff_member', v_member.id::text, '{}'::jsonb);
  else
    if v_member.status = 'terminated' then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Esa cuenta ya está dada de baja.');
    end if;
    update public.staff_members
       set status = 'terminated', terminated_on = v_today, terminated_by = v_uid, updated_at = now()
     where id = v_member.id;
    -- Sus roles terminan hoy; los permisos temporales, ahora.
    update public.staff_roles set ends_on = least(coalesce(ends_on, v_today), v_today)
     where user_id = v_member.user_id and starts_on <= v_today;
    delete from public.staff_roles where user_id = v_member.user_id and starts_on > v_today;
    update public.temporary_grants set ends_at = greatest(starts_at + interval '1 second', now())
     where user_id = v_member.user_id and ends_at > now();
    perform public.log_audit('staff.account_terminated', 'staff_member', v_member.id::text, '{}'::jsonb);
  end if;
  return jsonb_build_object('ok', true, 'member_id', v_member.id, 'user_id', v_member.user_id, 'actor', v_uid);
end $$;

revoke all on function public.staff_account_authorize(text, jsonb) from public, anon;
grant execute on function public.staff_account_authorize(text, jsonb) to authenticated;

create or replace function public.assign_staff_role(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_user   uuid := public.try_uuid(p->>'user_id');
  v_email  text := lower(btrim(coalesce(p->>'email', '')));
  v_role   uuid := public.try_uuid(p->>'role_id');
  v_branch uuid := public.try_uuid(p->>'branch_id');
  v_unit   uuid := public.try_uuid(p->>'org_unit_id');
  v_from   date := coalesce(public.try_date(p->>'starts_on'), (now() at time zone 'America/Guayaquil')::date);
  v_to     date := public.try_date(p->>'ends_on');
  v_target public.profile_role;
  v_keys   text[];
  v_id     uuid;
begin
  if not public.has_permission('staff.manage') then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para asignar roles.');
  end if;
  -- La persona se elige por su id o por el correo de su cuenta.
  if v_user is null and v_email <> '' then
    select id into v_user from public.profiles where lower(email) = v_email;
  end if;
  if v_user is null or v_role is null or (v_branch is not null and v_unit is not null)
     or (v_to is not null and v_to < v_from)
     or not exists (select 1 from public.roles where id = v_role and tenant_id = public.current_tenant_id())
     or (v_branch is not null and not exists (select 1 from public.branches
                                               where id = v_branch and tenant_id = public.current_tenant_id()))
     or (v_unit is not null and not exists (select 1 from public.org_units
                                             where id = v_unit and tenant_id = public.current_tenant_id())) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Revisa la persona, el rol, el alcance y las fechas.');
  end if;
  if v_user = auth.uid() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Nadie se asigna roles a sí mismo.');
  end if;
  select role into v_target from public.profiles where id = v_user;
  if v_target is null or v_target = 'admin' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Esa cuenta no existe o es la del dueño.');
  end if;
  select coalesce(array_agg(permission_key), '{}') into v_keys
    from public.role_permissions where role_id = v_role;
  -- Nadie da más de lo que tiene, ni en un alcance mayor que el suyo (D31);
  -- un rol operativo lo da quien administra el personal ahí (F-153).
  if not public.holds_permissions_in_scope(
           case when v_keys <@ public.operational_permission_keys() then '{}'::text[] else v_keys end
           || array['staff.manage'], v_branch, v_unit) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No puedes asignar un rol con permisos que tú no tienes en ese alcance.');
  end if;
  -- Solo el dueño convierte una cuenta de cliente en cuenta del personal.
  if v_target = 'cliente' then
    if not public.is_admin() then
      return jsonb_build_object('ok', false, 'error', 'forbidden',
        'message', 'Solo el dueño convierte una cuenta en cuenta del personal.');
    end if;
    update public.profiles set role = 'personal' where id = v_user;
  end if;
  insert into public.staff_roles (user_id, role_id, branch_id, org_unit_id, starts_on, ends_on, created_by)
  values (v_user, v_role, v_branch, v_unit, v_from, v_to, auth.uid())
  returning id into v_id;
  perform public.log_audit('staff.role_assigned', 'staff_role', v_id::text,
    jsonb_build_object('user', v_user, 'role', v_role));
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;

revoke all on function public.assign_staff_role(jsonb) from public, anon;
grant execute on function public.assign_staff_role(jsonb) to authenticated;

create or replace function public.staff_can_reset(p_user uuid)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select p_user is not null
     and p_user <> auth.uid()
     and public.has_permission('staff.reset_password')
     and not exists (select 1 from public.profiles where id = p_user and role = 'admin')
     and ((public.has_permission('staff.manage')
           and public.covers_staff_member(p_user, array['staff.manage', 'staff.reset_password'], true))
          -- F-153: a quien solo tiene roles operativos (empleado, caja) lo
          -- cubre quien administra el personal en su alcance (docs/25 §6.2).
          or (public.has_permission('staff.manage')
              and public.staff_roles_all_operational(p_user)
              and public.covers_staff_member(p_user, array['staff.manage', 'staff.reset_password'], false))
          or (exists (select 1 from public.staff_roles sr where sr.user_id = p_user)
              and not exists (select 1 from public.staff_roles sr
                                join public.roles r on r.id = sr.role_id
                               where sr.user_id = p_user
                                 and r.system_key is distinct from 'cashier')
              and public.covers_staff_member(p_user, array['staff.reset_password'], false)));
$$;

revoke all on function public.staff_can_reset(uuid) from public, anon, authenticated;

create or replace function public.grant_temporary_permission(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_user   uuid := public.try_uuid(p->>'user_id');
  v_branch uuid := public.try_uuid(p->>'branch_id');
  v_key    text := p->>'permission_key';
  v_from   timestamptz := public.try_timestamptz(p->>'starts_at');
  v_to     timestamptz := public.try_timestamptz(p->>'ends_at');
  v_reason text := btrim(coalesce(p->>'reason', ''));
  v_id     uuid;
begin
  if v_branch is null or not public.has_permission('cash.grant_temporary', v_branch) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para dar permisos temporales en esa sucursal.');
  end if;
  if v_user is null or v_key is null
     or v_key not in ('orders.create', 'payments.confirm', 'orders.update_status', 'cash.operate')
     or v_from is null or v_to is null or v_to <= v_from or v_to - v_from > interval '31 days'
     or char_length(v_reason) not between 3 and 300
     or not exists (select 1 from public.profiles where id = v_user and role = 'personal') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Revisa la persona del personal, el permiso, las fechas (hasta 31 días) y el motivo.');
  end if;
  if v_user = auth.uid() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Nadie se da permisos a sí mismo.');
  end if;
  -- F-153: quien tiene cash.grant_temporary en la sucursal da estos permisos
  -- operativos aunque no los tenga (RRHH, docs/25 §6.2); antes se le pedía
  -- tenerlos y RRHH nunca podía.
  insert into public.temporary_grants (user_id, permission_key, branch_id, starts_at, ends_at, reason, granted_by)
  values (v_user, v_key, v_branch, v_from, v_to, v_reason, auth.uid())
  returning id into v_id;
  perform public.log_audit('staff.temporary_granted', 'temporary_grant', v_id::text,
    jsonb_build_object('user', v_user, 'permission', v_key));
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;

revoke all on function public.grant_temporary_permission(jsonb) from public, anon;
grant execute on function public.grant_temporary_permission(jsonb) to authenticated;
