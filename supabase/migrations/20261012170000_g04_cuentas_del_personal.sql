-- =====================================================================
-- G04 · Cuentas del personal (docs/21 G04, docs/25 §5.1, R19 y R21)
--
-- El admin (y quien tenga staff.manage) da de alta al personal desde el
-- panel. Crear una cuenta de Auth necesita la clave secreta de Supabase, que
-- vive solo en la Edge Function `staff-accounts` (DR33): la función valida
-- con el JWT de quien llama (staff_account_authorize), usa la clave para
-- tocar Auth y cierra con staff_account_complete, que solo ejecuta
-- service_role. La contraseña temporal no se guarda en ninguna tabla.
--
-- Idempotente y no destructiva.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) staff_members: quién tiene credenciales del panel
-- ---------------------------------------------------------------------
create table if not exists public.staff_members (
  id                   uuid primary key default gen_random_uuid(),
  tenant_id            uuid not null default public.current_tenant_id()
                       references public.tenants(id) on delete cascade,
  user_id              uuid unique references auth.users(id) on delete set null,
  full_name            text not null check (char_length(btrim(full_name)) between 2 and 120),
  cedula               text check (cedula is null or cedula ~ '^[0-9]{10}$'),
  email                text not null check (char_length(email) between 3 and 254),
  phone                text check (phone is null or phone ~ '^[0-9+ ]{7,20}$'),
  status               text not null default 'pending'
                       check (status in ('pending', 'active', 'suspended', 'terminated')),
  must_change_password boolean not null default true,
  -- Rol y alcance pedidos al dar de alta; se aplican cuando Auth crea la
  -- cuenta y se vacían (nunca guarda la contraseña).
  pending_assignment   jsonb,
  hired_on             date not null default ((now() at time zone 'America/Guayaquil')::date),
  terminated_on        date,
  created_by           uuid,
  terminated_by        uuid,
  password_reset_at    timestamptz,
  password_reset_by    uuid,
  created_at           timestamptz not null default now(),
  updated_at           timestamptz not null default now()
);
create unique index if not exists staff_members_email_key
  on public.staff_members (tenant_id, lower(email));
create unique index if not exists staff_members_cedula_key
  on public.staff_members (tenant_id, cedula) where cedula is not null;
comment on table public.staff_members is
  'Personal con credenciales del panel (G04): alta, suspensión y baja. La contraseña temporal no se guarda.';

alter table public.staff_members enable row level security;
revoke all on public.staff_members from anon;
revoke insert, update, delete, truncate on public.staff_members from authenticated;

-- ---------------------------------------------------------------------
-- 2) Sin cuenta activa o con la contraseña temporal sin cambiar, ningún
--    permiso vale (versión G03 + G04). La cuenta del personal sin ficha
--    (asignada por correo en G03) sigue igual.
-- ---------------------------------------------------------------------
create or replace function public.staff_permission_ok()
returns boolean
language sql stable security definer
set search_path = public
as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role = 'personal')
     and not exists (select 1 from public.staff_members sm
                      where sm.user_id = auth.uid()
                        and (sm.status <> 'active' or sm.must_change_password))
     and (coalesce((select value = 'true'::jsonb from public.app_settings where key = 'staff_mfa_required'), false) = false
          or coalesce(auth.jwt() ->> 'aal', 'aal1') = 'aal2');
$$;
revoke all on function public.staff_permission_ok() from public, anon, authenticated;

-- La ficha la ven la propia persona y quien administra o restablece cuentas.
drop policy if exists staff_members_select on public.staff_members;
create policy staff_members_select on public.staff_members for select to authenticated
  using (
    tenant_id = public.current_tenant_id()
    and (user_id = (select auth.uid())
         or (select public.has_permission('staff.manage'))
         or (select public.has_permission('staff.reset_password'))
         or (select public.has_permission('hr.view')))
  );

-- ---------------------------------------------------------------------
-- 3) Reglas de quién restablece a quién (docs/21 G04): RRHH y el dueño
--    (staff.manage) a todos; contabilidad (staff.reset_password sin
--    staff.manage) solo a los encargados de caja.
-- ---------------------------------------------------------------------
create or replace function public.staff_can_reset(p_user uuid)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select p_user is not null
     and p_user <> auth.uid()
     and public.has_permission('staff.reset_password')
     and not exists (select 1 from public.profiles where id = p_user and role = 'admin')
     and (public.has_permission('staff.manage')
          or (exists (select 1 from public.staff_roles sr where sr.user_id = p_user)
              and not exists (select 1 from public.staff_roles sr
                                join public.roles r on r.id = sr.role_id
                               where sr.user_id = p_user
                                 and r.system_key is distinct from 'cashier')));
$$;
revoke all on function public.staff_can_reset(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 4) staff_account_authorize: la primera mitad de cada acción, con el JWT
--    de quien llama (la Edge Function la llama así). Valida el permiso y la
--    entrada y deja todo listo para tocar Auth.
--    Acciones: create, reset_password, suspend, reactivate, terminate,
--    first_password.
-- ---------------------------------------------------------------------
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
    if not public.holds_all_permissions(v_keys) then
      return jsonb_build_object('ok', false, 'error', 'forbidden',
        'message', 'No puedes dar un rol con permisos que tú no tienes.');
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

  if not public.has_permission('staff.manage') then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para suspender ni dar de baja cuentas.');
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

-- ---------------------------------------------------------------------
-- 5) staff_account_complete: la segunda mitad, después de tocar Auth. Solo
--    la ejecuta service_role (la Edge Function); nunca recibe la contraseña.
-- ---------------------------------------------------------------------
create or replace function public.staff_account_complete(
  p_action text, p_member uuid, p_user uuid, p_actor uuid
)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_member public.staff_members%rowtype;
  v_assign jsonb;
  v_action text;
begin
  select * into v_member from public.staff_members where id = p_member;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa cuenta del personal no existe.');
  end if;

  if p_action = 'abort' then
    -- Auth no pudo crear la cuenta: se borra la ficha pendiente.
    delete from public.staff_members where id = p_member and status = 'pending' and user_id is null;
    return jsonb_build_object('ok', true);
  end if;

  if p_action = 'create' then
    if v_member.status <> 'pending' or v_member.user_id is not null or p_user is null then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Esa ficha ya tiene cuenta.');
    end if;
    v_assign := v_member.pending_assignment;
    update public.staff_members
       set user_id = p_user, status = 'active', must_change_password = true,
           pending_assignment = null, updated_at = now()
     where id = p_member;
    -- La cuenta nace como cliente (handle_new_user); aquí pasa a personal.
    perform set_config('ojo.bypass_profile_guard', '1', true);
    update public.profiles
       set role = 'personal', full_name = v_member.full_name, phone = v_member.phone
     where id = p_user;
    perform set_config('ojo.bypass_profile_guard', '', true);
    if v_assign is not null and public.try_uuid(v_assign->>'role_id') is not null then
      insert into public.staff_roles (user_id, role_id, branch_id, org_unit_id, created_by)
      values (p_user, public.try_uuid(v_assign->>'role_id'), public.try_uuid(v_assign->>'branch_id'),
              public.try_uuid(v_assign->>'org_unit_id'), p_actor);
    end if;
    v_action := 'staff.account_created';
  elsif p_action = 'reset_password' then
    update public.staff_members
       set must_change_password = true, password_reset_at = now(), password_reset_by = p_actor, updated_at = now()
     where id = p_member;
    v_action := 'staff.password_reset';
  elsif p_action = 'first_password' then
    if v_member.user_id is distinct from p_user then
      return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Esa no es tu cuenta.');
    end if;
    update public.staff_members set must_change_password = false, updated_at = now() where id = p_member;
    v_action := 'staff.password_changed';
  else
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Acción no válida.');
  end if;

  -- Bitácora con quien hizo la acción (sin JWT aquí, auth.uid() es nulo).
  insert into public.audit_log (actor, action, target_type, target_id, detail)
  values (p_actor, v_action, 'staff_member', p_member::text, '{}'::jsonb);
  return jsonb_build_object('ok', true, 'member_id', p_member);
end $$;
revoke all on function public.staff_account_complete(text, uuid, uuid, uuid) from public, anon, authenticated;
grant execute on function public.staff_account_complete(text, uuid, uuid, uuid) to service_role;

-- ---------------------------------------------------------------------
-- 6) save_staff_member: corregir nombre, cédula o teléfono de la ficha
--    (staff.manage). El correo es el de Auth y no se cambia aquí.
-- ---------------------------------------------------------------------
create or replace function public.save_staff_member(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_id     uuid := public.try_uuid(p->>'id');
  v_name   text := btrim(coalesce(p->>'full_name', ''));
  v_cedula text := nullif(btrim(coalesce(p->>'cedula', '')), '');
  v_phone  text := nullif(btrim(coalesce(p->>'phone', '')), '');
begin
  if not public.has_permission('staff.manage') then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para editar las fichas del personal.');
  end if;
  if v_id is null or char_length(v_name) not between 2 and 120
     or v_cedula is null or not public.is_valid_cedula(v_cedula)
     or (v_phone is not null and v_phone !~ '^[0-9+ ]{7,20}$') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Revisa el nombre, la cédula y el teléfono.');
  end if;
  if exists (select 1 from public.staff_members
              where tenant_id = public.current_tenant_id() and cedula = v_cedula and id <> v_id) then
    return jsonb_build_object('ok', false, 'error', 'duplicate', 'message', 'Esa cédula ya tiene otra ficha.');
  end if;
  update public.staff_members
     set full_name = v_name, cedula = v_cedula, phone = v_phone, updated_at = now()
   where id = v_id and tenant_id = public.current_tenant_id();
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa ficha no existe.');
  end if;
  perform public.log_audit('staff.member_updated', 'staff_member', v_id::text, '{}'::jsonb);
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.save_staff_member(jsonb) from public, anon;
grant execute on function public.save_staff_member(jsonb) to authenticated;
