-- =====================================================================
-- G03 (2/2) · Roles y permisos en Postgres (docs/21 G03, docs/25 §4 y §6.2)
-- Expand + cambio de policies de pedidos. Idempotente y no destructiva.
-- Toca orders (columna paid_by y policies): va con respaldo previo.
--
-- Quién puede qué lo decide la base, no el menú:
--   · el dueño (profiles.role = 'admin') puede todo, como hasta ahora: sus
--     policies siguen con is_admin(), así que no pierde nada;
--   · el personal (profiles.role = 'personal') puede lo que digan sus roles
--     (staff_roles → role_permissions), dentro de su alcance (una sucursal, un
--     nivel del árbol o todo), más los permisos temporales de caja vigentes;
--   · con staff_mfa_required encendido, ningún permiso del personal vale sin
--     sesión aal2 (R21, amplía H09).
-- Decisiones del dueño (docs/25 §4): el encargado de caja crea pedidos y
-- confirma cobros; el empleado solo los ve; si el encargado falta, el dueño
-- o RRHH dan un permiso temporal de caja con inicio, fin y motivo.
-- Nadie puede dar permisos que no tiene ni dárselos a sí mismo.
-- Los demás módulos (carta, inventario, finanzas…) siguen solo del dueño:
-- sus funciones validan is_admin() y pasan a permisos módulo por módulo.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) Catálogo de permisos (fijo: lo cambia una migración, no el panel)
-- ---------------------------------------------------------------------
create table if not exists public.permissions (
  key        text primary key check (key ~ '^[a-z_]+\.[a-z_]+$'),
  area       text not null check (area ~ '^[a-z_]+$'),
  sort_order smallint not null default 0
);
insert into public.permissions (key, area, sort_order) values
  ('orders.view', 'orders', 1), ('orders.create', 'orders', 2),
  ('orders.update_status', 'orders', 3), ('payments.confirm', 'orders', 4),
  ('cash.operate', 'cash', 5), ('cash.grant_temporary', 'cash', 6),
  ('menu.manage', 'menu', 7), ('inventory.view', 'inventory', 8),
  ('inventory.manage', 'inventory', 9), ('finance.view', 'finance', 10),
  ('expenses.manage', 'finance', 11), ('marketing.view', 'marketing', 12),
  ('customers.view', 'customers', 13), ('customers.export', 'customers', 14),
  ('staff.manage', 'staff', 15), ('staff.reset_password', 'staff', 16),
  ('hr.view', 'hr', 17), ('hr.sensitive', 'hr', 18),
  ('payroll.review', 'hr', 19), ('payroll.approve', 'hr', 20),
  ('audit.view', 'management', 21), ('settings.manage', 'management', 22)
on conflict (key) do update set area = excluded.area, sort_order = excluded.sort_order;
alter table public.permissions enable row level security;
revoke all on public.permissions from anon;
revoke insert, update, delete, truncate on public.permissions from authenticated;
drop policy if exists permissions_read on public.permissions;
create policy permissions_read on public.permissions for select to authenticated using (true);

-- ---------------------------------------------------------------------
-- 2) roles, role_permissions, staff_roles y temporary_grants
-- ---------------------------------------------------------------------
create table if not exists public.roles (
  id         uuid primary key default gen_random_uuid(),
  tenant_id  uuid not null default public.current_tenant_id()
             references public.tenants(id) on delete cascade,
  name       text not null check (char_length(btrim(name)) between 1 and 60),
  system_key text check (system_key is null or system_key in ('hr', 'accounting', 'cashier', 'employee')),
  created_at timestamptz not null default now()
);
create unique index if not exists roles_name_key on public.roles (tenant_id, lower(btrim(name)));
create unique index if not exists roles_system_key on public.roles (tenant_id, system_key)
  where system_key is not null;

create table if not exists public.role_permissions (
  role_id        uuid not null references public.roles(id) on delete cascade,
  permission_key text not null references public.permissions(key) on delete cascade,
  primary key (role_id, permission_key)
);

create table if not exists public.staff_roles (
  id          uuid primary key default gen_random_uuid(),
  tenant_id   uuid not null default public.current_tenant_id()
              references public.tenants(id) on delete cascade,
  user_id     uuid not null references auth.users(id) on delete cascade,
  role_id     uuid not null references public.roles(id) on delete restrict,
  branch_id   uuid references public.branches(id) on delete restrict,
  org_unit_id uuid references public.org_units(id) on delete restrict,
  starts_on   date not null default ((now() at time zone 'America/Guayaquil')::date),
  ends_on     date,
  created_by  uuid,
  created_at  timestamptz not null default now(),
  constraint staff_roles_one_scope check (branch_id is null or org_unit_id is null),
  constraint staff_roles_dates check (ends_on is null or ends_on >= starts_on)
);
create index if not exists staff_roles_user_idx on public.staff_roles (user_id);

create table if not exists public.temporary_grants (
  id             uuid primary key default gen_random_uuid(),
  tenant_id      uuid not null default public.current_tenant_id()
                 references public.tenants(id) on delete cascade,
  user_id        uuid not null references auth.users(id) on delete cascade,
  permission_key text not null references public.permissions(key)
                 check (permission_key in ('orders.create', 'payments.confirm', 'orders.update_status', 'cash.operate')),
  branch_id      uuid not null references public.branches(id) on delete restrict,
  starts_at      timestamptz not null,
  ends_at        timestamptz not null,
  reason         text not null check (char_length(btrim(reason)) between 3 and 300),
  granted_by     uuid,
  created_at     timestamptz not null default now(),
  constraint temporary_grants_window check (ends_at > starts_at and ends_at - starts_at <= interval '31 days')
);
create index if not exists temporary_grants_user_idx on public.temporary_grants (user_id, ends_at);

do $$
declare t text;
begin
  foreach t in array array['roles', 'role_permissions', 'staff_roles', 'temporary_grants'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('revoke insert, update, delete, truncate on public.%I from authenticated', t);
  end loop;
end $$;
-- Cada persona ve sus propios roles y permisos temporales; el dueño, todos.
drop policy if exists staff_roles_select on public.staff_roles;
create policy staff_roles_select on public.staff_roles for select to authenticated
  using (user_id = (select auth.uid()) or (select public.is_admin()));
drop policy if exists temporary_grants_select on public.temporary_grants;
create policy temporary_grants_select on public.temporary_grants for select to authenticated
  using (user_id = (select auth.uid()) or (select public.is_admin()));

-- Roles de sistema con sus permisos (docs/25 §6.2; el dueño confirma, DR34).
insert into public.roles (name, system_key)
select v.name, v.key
  from (values ('RRHH', 'hr'), ('Contabilidad', 'accounting'),
               ('Encargado de caja', 'cashier'), ('Empleado', 'employee')) as v(name, key)
 where not exists (select 1 from public.roles r
                    where r.tenant_id = public.current_tenant_id() and r.system_key = v.key);
insert into public.role_permissions (role_id, permission_key)
select r.id, v.perm
  from public.roles r
  join (values
    ('hr', 'staff.manage'), ('hr', 'staff.reset_password'), ('hr', 'hr.view'),
    ('hr', 'hr.sensitive'), ('hr', 'payroll.review'), ('hr', 'cash.grant_temporary'),
    ('hr', 'audit.view'),
    ('accounting', 'orders.view'), ('accounting', 'inventory.view'), ('accounting', 'finance.view'),
    ('accounting', 'hr.view'), ('accounting', 'payroll.approve'), ('accounting', 'staff.reset_password'),
    ('accounting', 'audit.view'),
    ('cashier', 'orders.view'), ('cashier', 'orders.create'), ('cashier', 'orders.update_status'),
    ('cashier', 'payments.confirm'), ('cashier', 'cash.operate'),
    ('employee', 'orders.view')
  ) as v(key, perm) on v.key = r.system_key
 where r.tenant_id = public.current_tenant_id()
on conflict do nothing;

-- MFA obligatoria para el personal: nace apagada, como la del dueño (H09).
insert into public.app_settings (key, value) values ('staff_mfa_required', 'false'::jsonb)
on conflict (key) do nothing;

-- ---------------------------------------------------------------------
-- 3) Las preguntas a la base: has_permission y permission_branches
-- ---------------------------------------------------------------------
-- ¿El personal en sesión tiene vigente este permiso (en esa sucursal)?
create or replace function public.staff_permission_ok()
returns boolean
language sql stable security definer
set search_path = public
as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role = 'personal')
     and (coalesce((select value = 'true'::jsonb from public.app_settings where key = 'staff_mfa_required'), false) = false
          or coalesce(auth.jwt() ->> 'aal', 'aal1') = 'aal2');
$$;
revoke all on function public.staff_permission_ok() from public, anon, authenticated;

-- Las sucursales donde la persona en sesión tiene un permiso. El dueño, todas.
create or replace function public.permission_branches(p_key text)
returns uuid[]
language sql stable security definer
set search_path = public, extensions
as $$
  select case
    when auth.uid() is null then '{}'::uuid[]
    when public.is_admin() then
      coalesce((select array_agg(id) from public.branches where tenant_id = public.current_tenant_id()), '{}')
    when not public.staff_permission_ok() then '{}'::uuid[]
    else coalesce((
      select array_agg(distinct b.id)
        from public.branches b
       where b.tenant_id = public.current_tenant_id()
         and (
           exists (
             select 1 from public.staff_roles sr
               join public.role_permissions rp on rp.role_id = sr.role_id
              where sr.user_id = auth.uid() and sr.tenant_id = b.tenant_id
                and rp.permission_key = p_key
                and sr.starts_on <= (now() at time zone 'America/Guayaquil')::date
                and (sr.ends_on is null or sr.ends_on >= (now() at time zone 'America/Guayaquil')::date)
                and (
                  (sr.branch_id is null and sr.org_unit_id is null)
                  or sr.branch_id = b.id
                  or (sr.org_unit_id is not null and exists (
                        select 1 from public.org_units bu, public.org_units su
                         where bu.id = b.org_unit_id and su.id = sr.org_unit_id
                           and bu.path <@ su.path))
                )
           )
           or exists (
             select 1 from public.temporary_grants tg
              where tg.user_id = auth.uid() and tg.tenant_id = b.tenant_id
                and tg.permission_key = p_key and tg.branch_id = b.id
                and now() >= tg.starts_at and now() < tg.ends_at
           )
         )), '{}')
  end;
$$;
revoke all on function public.permission_branches(text) from public, anon;
grant execute on function public.permission_branches(text) to authenticated;

-- La usan las policies y las funciones (por eso authenticated la ejecuta).
create or replace function public.has_permission(p_key text, p_branch uuid default null)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select case
    when auth.uid() is null then false
    when public.is_admin() then true
    when p_branch is null then cardinality(public.permission_branches(p_key)) > 0
    else p_branch = any(public.permission_branches(p_key))
  end;
$$;
revoke all on function public.has_permission(text, uuid) from public, anon;
grant execute on function public.has_permission(text, uuid) to authenticated;

-- Lo que la persona en sesión puede hacer, para armar el menú del panel.
create or replace function public.my_permissions()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_keys jsonb;
begin
  if auth.uid() is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Inicia sesión.');
  end if;
  if public.is_admin() then
    select jsonb_agg(key order by sort_order) into v_keys from public.permissions;
    return jsonb_build_object('ok', true, 'admin', true, 'permissions', coalesce(v_keys, '[]'::jsonb));
  end if;
  select coalesce(jsonb_agg(p.key order by p.sort_order), '[]'::jsonb) into v_keys
    from public.permissions p
   where cardinality(public.permission_branches(p.key)) > 0;
  return jsonb_build_object('ok', true, 'admin', false, 'permissions', v_keys);
end $$;
revoke all on function public.my_permissions() from public, anon;
grant execute on function public.my_permissions() to authenticated;

-- Los roles los ven el dueño y quien los administra (staff.manage).
drop policy if exists roles_admin_select on public.roles;
create policy roles_admin_select on public.roles for select to authenticated
  using (((select public.is_admin()) or (select public.has_permission('staff.manage')))
         and tenant_id = public.current_tenant_id());
drop policy if exists role_permissions_admin_select on public.role_permissions;
create policy role_permissions_admin_select on public.role_permissions for select to authenticated
  using ((select public.is_admin()) or (select public.has_permission('staff.manage')));

-- ---------------------------------------------------------------------
-- 4) Pedidos: quién cobró, policies por permiso y el guardián del personal
-- ---------------------------------------------------------------------
alter table public.orders add column if not exists paid_by uuid;
comment on column public.orders.paid_by is
  'Quién confirmó el cobro (G03): la cuenta en sesión cuando el pedido pasó a pagada.';

create or replace function public.orders_payment_timestamps()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.payment_status is distinct from old.payment_status then
    if new.payment_status = 'pagada' then
      new.paid_at := now();
      new.payment_verified_at := case when new.payment_method = 'transferencia' then now() end;
      new.paid_by := auth.uid();
    elsif new.payment_status = 'pendiente' then
      new.paid_at := null;
      new.payment_verified_at := null;
      new.paid_by := null;
    else
      -- reembolsada: se conserva cuándo y quién cobró
      new.paid_at := old.paid_at;
      new.payment_verified_at := old.payment_verified_at;
      new.paid_by := old.paid_by;
    end if;
  else
    new.paid_at := old.paid_at;
    new.payment_verified_at := old.payment_verified_at;
    new.paid_by := old.paid_by;
  end if;
  return new;
end $$;

-- El personal solo cambia el estado y el cobro, y solo con su permiso en
-- la sucursal del pedido. Vigila los cambios directos por la API (el rol
-- authenticated): las funciones de la base (anonimizar, borrar la cuenta,
-- despachar…) corren como su dueño y ya validan por dentro. Por eso esta
-- función NO es SECURITY DEFINER: necesita ver quién hace el cambio.
create or replace function public.orders_staff_guard()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
declare
  c_staff_columns constant text[] := array[
    'status', 'payment_status', 'payment_method', 'paid_at', 'payment_verified_at',
    'paid_by', 'stock_restored_at'];
begin
  if current_user <> 'authenticated' or auth.uid() is null or public.is_admin() then
    return new;
  end if;
  if (to_jsonb(new) - c_staff_columns) is distinct from (to_jsonb(old) - c_staff_columns) then
    raise exception 'El personal solo cambia el estado y el cobro del pedido.' using errcode = '42501';
  end if;
  if new.status is distinct from old.status
     and not public.has_permission('orders.update_status', old.branch_id) then
    raise exception 'No tienes permiso para cambiar el estado de este pedido.' using errcode = '42501';
  end if;
  if (new.payment_status is distinct from old.payment_status
      or new.payment_method is distinct from old.payment_method)
     and not public.has_permission('payments.confirm', old.branch_id) then
    raise exception 'No tienes permiso para registrar cobros en esta sucursal.' using errcode = '42501';
  end if;
  return new;
end $$;
drop trigger if exists trg_orders_staff_guard on public.orders;
create trigger trg_orders_staff_guard
  before update on public.orders
  for each row execute function public.orders_staff_guard();

drop policy if exists orders_select_own_or_admin on public.orders;
drop policy if exists orders_select_own_admin_or_staff on public.orders;
create policy orders_select_own_admin_or_staff on public.orders for select to authenticated
  using (customer_id = (select auth.uid())
         or (select public.is_admin())
         or branch_id = any ((select public.permission_branches('orders.view'))::uuid[]));
drop policy if exists orders_update_admin on public.orders;
drop policy if exists orders_update_admin_or_staff on public.orders;
create policy orders_update_admin_or_staff on public.orders for update to authenticated
  using ((select public.is_admin())
         or branch_id = any ((select public.permission_branches('orders.update_status'))::uuid[])
         or branch_id = any ((select public.permission_branches('payments.confirm'))::uuid[]))
  with check ((select public.is_admin())
         or branch_id = any ((select public.permission_branches('orders.update_status'))::uuid[])
         or branch_id = any ((select public.permission_branches('payments.confirm'))::uuid[]));

drop policy if exists order_items_select_own_or_admin on public.order_items;
drop policy if exists order_items_select_own_admin_or_staff on public.order_items;
create policy order_items_select_own_admin_or_staff on public.order_items for select to authenticated
  using ((select public.is_admin())
         or exists (select 1 from public.orders o
                     where o.id = order_items.order_id
                       and (o.customer_id = (select auth.uid())
                            or o.branch_id = any ((select public.permission_branches('orders.view'))::uuid[]))));

drop policy if exists order_events_select_admin on public.order_events;
drop policy if exists order_events_select_admin_or_staff on public.order_events;
create policy order_events_select_admin_or_staff on public.order_events for select to authenticated
  using ((select public.is_admin())
         or exists (select 1 from public.orders o
                     where o.id = order_events.order_id
                       and o.branch_id = any ((select public.permission_branches('orders.view'))::uuid[])));

drop policy if exists order_delivery_staff_select on public.order_delivery;
create policy order_delivery_staff_select on public.order_delivery for select to authenticated
  using (exists (select 1 from public.orders o
                  where o.id = order_delivery.order_id
                    and o.branch_id = any ((select public.permission_branches('orders.view'))::uuid[])));

-- La bitácora: el dueño y quien tenga audit.view.
create or replace function public.audit_log_can_view()
returns boolean
language sql stable security definer
set search_path = public
as $$
  select public.is_admin() or public.has_permission('audit.view');
$$;
revoke all on function public.audit_log_can_view() from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 5) Roles propios, asignaciones y permisos temporales. Reglas comunes:
--    · lo hace el dueño o quien tenga staff.manage (o cash.grant_temporary
--      para el permiso temporal);
--    · nadie da permisos que no tiene ni se da permisos a sí mismo;
--    · todo queda en la bitácora (staff.*).
-- ---------------------------------------------------------------------
-- ¿La persona en sesión tiene todos estos permisos? (no puede dar de más)
create or replace function public.holds_all_permissions(p_keys text[])
returns boolean
language sql stable security definer
set search_path = public
as $$
  select public.is_admin()
      or coalesce((select bool_and(public.has_permission(k)) from unnest(p_keys) as k), true);
$$;
revoke all on function public.holds_all_permissions(text[]) from public, anon, authenticated;

create or replace function public.save_role(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_id   uuid := public.try_uuid(p->>'id');
  v_name text := btrim(coalesce(p->>'name', ''));
  v_keys text[];
  v_sys  text;
begin
  if not public.has_permission('staff.manage') then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para cambiar los roles.');
  end if;
  if jsonb_typeof(p->'permissions') is distinct from 'array' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige los permisos del rol.');
  end if;
  select coalesce(array_agg(distinct x), '{}') into v_keys
    from jsonb_array_elements_text(p->'permissions') as x;
  if char_length(v_name) not between 1 and 60
     or exists (select 1 from unnest(v_keys) k where k not in (select key from public.permissions)) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El rol necesita un nombre (hasta 60 caracteres) y permisos que existan.');
  end if;
  if not public.holds_all_permissions(v_keys) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No puedes dar permisos que tú no tienes.');
  end if;
  if exists (select 1 from public.roles where tenant_id = public.current_tenant_id()
               and lower(btrim(name)) = lower(v_name) and id is distinct from v_id) then
    return jsonb_build_object('ok', false, 'error', 'duplicate', 'message', 'Ya hay un rol con ese nombre.');
  end if;
  if v_id is null then
    insert into public.roles (name) values (v_name) returning id into v_id;
  else
    select system_key into v_sys from public.roles where id = v_id and tenant_id = public.current_tenant_id();
    if not found then
      return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese rol no existe.');
    end if;
    if v_sys is not null then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Los roles del sistema no se editan: crea uno propio.');
    end if;
    update public.roles set name = v_name where id = v_id;
    delete from public.role_permissions where role_id = v_id;
  end if;
  insert into public.role_permissions (role_id, permission_key)
  select v_id, k from unnest(v_keys) as k;
  perform public.log_audit('staff.role_saved', 'role', v_id::text,
    jsonb_build_object('permissions', cardinality(v_keys)));
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.save_role(jsonb) from public, anon;
grant execute on function public.save_role(jsonb) to authenticated;

create or replace function public.delete_role(p_id uuid)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare v_sys text;
begin
  if not public.has_permission('staff.manage') then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para cambiar los roles.');
  end if;
  select system_key into v_sys from public.roles where id = p_id and tenant_id = public.current_tenant_id();
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese rol no existe.');
  end if;
  if v_sys is not null or exists (select 1 from public.staff_roles where role_id = p_id) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ese rol es del sistema o alguien lo tiene asignado.');
  end if;
  delete from public.roles where id = p_id;
  perform public.log_audit('staff.role_deleted', 'role', p_id::text, '{}'::jsonb);
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.delete_role(uuid) from public, anon;
grant execute on function public.delete_role(uuid) to authenticated;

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
  if not public.holds_all_permissions(v_keys) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No puedes asignar un rol con permisos que tú no tienes.');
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

create or replace function public.revoke_staff_role(p_id uuid)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare v_user uuid;
begin
  if not public.has_permission('staff.manage') then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para quitar roles.');
  end if;
  delete from public.staff_roles
   where id = p_id and tenant_id = public.current_tenant_id() and user_id <> auth.uid()
  returning user_id into v_user;
  if v_user is null then
    return jsonb_build_object('ok', false, 'error', 'not_found',
      'message', 'Esa asignación no existe (o es tuya).');
  end if;
  perform public.log_audit('staff.role_revoked', 'staff_role', p_id::text, jsonb_build_object('user', v_user));
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.revoke_staff_role(uuid) from public, anon;
grant execute on function public.revoke_staff_role(uuid) to authenticated;

-- Quién tiene qué rol y dónde, para Gerencia → Roles (staff.manage). Trae
-- también las sucursales y los niveles del árbol para elegir el alcance,
-- que por RLS solo lee el dueño.
create or replace function public.staff_access_overview()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
begin
  if not public.has_permission('staff.manage') then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para ver los roles del personal.');
  end if;
  return jsonb_build_object(
    'ok', true,
    'assignments', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', sr.id, 'user_id', sr.user_id, 'email', pr.email, 'full_name', pr.full_name,
               'role_id', sr.role_id, 'branch_id', sr.branch_id, 'org_unit_id', sr.org_unit_id,
               'starts_on', sr.starts_on, 'ends_on', sr.ends_on)
             order by pr.email, sr.created_at)
        from public.staff_roles sr
        left join public.profiles pr on pr.id = sr.user_id
       where sr.tenant_id = public.current_tenant_id()), '[]'::jsonb),
    'branches', coalesce((
      select jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name) order by b.is_default desc, b.name)
        from public.branches b
       where b.tenant_id = public.current_tenant_id() and b.status <> 'closed'), '[]'::jsonb),
    'org_units', coalesce((
      select jsonb_agg(jsonb_build_object('id', u.id, 'name', u.name) order by u.path)
        from public.org_units u
       where u.tenant_id = public.current_tenant_id()), '[]'::jsonb));
end $$;
revoke all on function public.staff_access_overview() from public, anon;
grant execute on function public.staff_access_overview() to authenticated;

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
  if not public.holds_all_permissions(array[v_key]) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No puedes dar un permiso que tú no tienes.');
  end if;
  insert into public.temporary_grants (user_id, permission_key, branch_id, starts_at, ends_at, reason, granted_by)
  values (v_user, v_key, v_branch, v_from, v_to, v_reason, auth.uid())
  returning id into v_id;
  perform public.log_audit('staff.temporary_granted', 'temporary_grant', v_id::text,
    jsonb_build_object('user', v_user, 'permission', v_key));
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.grant_temporary_permission(jsonb) from public, anon;
grant execute on function public.grant_temporary_permission(jsonb) to authenticated;

create or replace function public.revoke_temporary_permission(p_id uuid)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare v_branch uuid;
begin
  select branch_id into v_branch from public.temporary_grants
   where id = p_id and tenant_id = public.current_tenant_id();
  if v_branch is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese permiso temporal no existe.');
  end if;
  if not public.has_permission('cash.grant_temporary', v_branch) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para quitar permisos temporales en esa sucursal.');
  end if;
  update public.temporary_grants set ends_at = greatest(starts_at + interval '1 second', now())
   where id = p_id and ends_at > now();
  perform public.log_audit('staff.temporary_revoked', 'temporary_grant', p_id::text, '{}'::jsonb);
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.revoke_temporary_permission(uuid) from public, anon;
grant execute on function public.revoke_temporary_permission(uuid) to authenticated;

-- ---------------------------------------------------------------------
-- 6) audit_log_list · versión G01 + G03 (también con audit.view)
-- ---------------------------------------------------------------------
create or replace function public.audit_log_list(p jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  c_page constant int := 50;
  v_actor  uuid;
  v_action text;
  v_from   date;
  v_to     date;
  v_before bigint;
  v_rows   jsonb;
  v_count  int;
begin
  if not public.audit_log_can_view() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para ver la bitácora.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    p := '{}'::jsonb;
  end if;
  v_actor  := public.try_uuid(p->>'actor');
  v_action := nullif(trim(coalesce(p->>'action', '')), '');
  v_from   := public.try_date(p->>'from');
  v_to     := public.try_date(p->>'to');
  if (p->>'actor' is not null and p->>'actor' <> '' and v_actor is null)
     or (v_action is not null and v_action !~ '^[a-z_.]{1,80}$')
     or (p->>'from' is not null and p->>'from' <> '' and v_from is null)
     or (p->>'to' is not null and p->>'to' <> '' and v_to is null)
     or (v_from is not null and v_to is not null and v_from > v_to)
     or (p->>'before' is not null and p->>'before' !~ '^[0-9]{1,18}$') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Los filtros de la bitácora no son válidos.');
  end if;
  v_before := (p->>'before')::bigint;

  with page as (
    select a.id, a.created_at, a.actor, pr.email as actor_email, a.action,
           a.target_type, a.target_id, a.detail
      from public.audit_log a
      left join public.profiles pr on pr.id = a.actor
     where a.tenant_id = public.current_tenant_id()
       and (v_actor is null or a.actor = v_actor)
       and (v_action is null or a.action like v_action || '%')
       and (v_from is null or a.created_at >= (v_from::timestamp at time zone 'America/Guayaquil'))
       and (v_to is null or a.created_at < ((v_to + 1)::timestamp at time zone 'America/Guayaquil'))
       and (v_before is null or a.id < v_before)
     order by a.id desc
     limit c_page + 1
  )
  select coalesce(jsonb_agg(to_jsonb(page) order by page.id desc), '[]'::jsonb), count(*)
    into v_rows, v_count
    from page;

  return jsonb_build_object(
    'ok', true,
    'rows', case when v_count > c_page then v_rows - c_page else v_rows end,
    'next_cursor', case when v_count > c_page then (v_rows -> (c_page - 1) ->> 'id') end
  );
end $$;
revoke all on function public.audit_log_list(jsonb) from public, anon;
grant execute on function public.audit_log_list(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 8) validate_app_setting · versión DR22 + G03 (staff_mfa_required)
-- ---------------------------------------------------------------------
create or replace function public.validate_app_setting(p_key text, p_value jsonb)
returns text
language plpgsql stable
set search_path = public
as $$
declare v text := p_value #>> '{}';
begin
  if p_key = 'rate_limits_disabled_until' then
    if p_value is null or jsonb_typeof(p_value) = 'null' or public.try_timestamptz(v) is not null then
      return null;
    end if;
    return 'rate_limits_disabled_until debe ser una fecha y hora, o null.';
  elsif p_key = 'privacy_version' then
    if v ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' and public.try_timestamptz(v) is not null then
      return null;
    end if;
    return 'privacy_version debe ser una fecha AAAA-MM-DD.';
  elsif p_key in ('abandoned_new_days', 'abandoned_other_days') then
    if public.try_int(v) between 1 and 60 then return null; end if;
    return 'Los días para cancelar un pedido abandonado van de 1 a 60.';
  elsif p_key = 'contact_retention_days' then
    if public.try_int(v) between 30 and 3650 then return null; end if;
    return 'El plazo de contacto va de 30 a 3650 días.';
  elsif p_key = 'billing_retention_years' then
    if public.try_int(v) between 1 and 20 then return null; end if;
    return 'El plazo de facturación va de 1 a 20 años.';
  elsif p_key = 'admin_mfa_required' then
    if p_value is not null and jsonb_typeof(p_value) = 'boolean' then return null; end if;
    return 'admin_mfa_required debe ser true o false.';
  elsif p_key = 'prep_window_weeks' then
    if public.try_int(v) between 2 and 26 then return null; end if;
    return 'La ventana de la sugerencia de preparación va de 2 a 26 semanas.';
  elsif p_key = 'prep_percentile' then
    if public.try_int(v) between 50 and 95 then return null; end if;
    return 'El percentil de la sugerencia de preparación va de 50 a 95.';
  elsif p_key = 'loyalty_consent_version' then
    if v ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' and public.try_timestamptz(v) is not null then
      return null;
    end if;
    return 'La versión del consentimiento debe ser una fecha AAAA-MM-DD.';
  elsif p_key = 'loyalty_window_months' then
    if public.try_int(v) between 6 and 36 then return null; end if;
    return 'La ventana del programa va de 6 a 36 meses.';
  elsif p_key = 'mkt_k_min' then
    if public.try_int(v) between 3 and 20 then return null; end if;
    return 'El umbral k (mínimo de personas para mostrar un número) va de 3 a 20.';
  elsif p_key = 'ai_weekly_budget_usd' then
    if jsonb_typeof(p_value) = 'number' and public.try_numeric(v) between 0 and 50 then return null; end if;
    return 'El tope semanal de la IA va de 0 a 50 dólares.';
  elsif p_key = 'purchase_lead_days' then
    if public.try_int(v) between 1 and 30 then return null; end if;
    return 'El plazo de reposición va de 1 a 30 días.';
  elsif p_key = 'purchase_safety_days' then
    if public.try_int(v) between 0 and 30 then return null; end if;
    return 'El margen de seguridad va de 0 a 30 días.';
  elsif p_key = 'driver_retention_days' then
    if public.try_int(v) between 7 and 365 then return null; end if;
    return 'El plazo de los motorizados desactivados va de 7 a 365 días.';
  elsif p_key = 'delivery_message_template' then
    -- Solo los marcadores conocidos; nada de cédula, alergias ni factura.
    if jsonb_typeof(p_value) = 'string' and char_length(v) between 10 and 500
       and regexp_replace(v, '[{](codigo|direccion|referencia|mapa|monto|pago)[}]', '', 'g') !~ '[{}]' then
      return null;
    end if;
    return 'El mensaje va de 10 a 500 caracteres y solo usa {codigo}, {direccion}, {referencia}, {mapa}, {monto} y {pago}.';
  elsif p_key = 'delivery_fee_tiers' then
    return public.delivery_fee_tiers_error(p_value);
  elsif p_key = 'staff_mfa_required' then
    if p_value is not null and jsonb_typeof(p_value) = 'boolean' then return null; end if;
    return 'staff_mfa_required debe ser true o false.';
  elsif p_key = 'delivery_fee_beyond' then
    if v in ('whatsapp', 'reject') then return null; end if;
    return 'Fuera del último tramo: «whatsapp» (se acuerda por WhatsApp) o «reject» (no se entrega).';
  end if;
  return 'Clave de configuración desconocida.';
end $$;

revoke all on function public.validate_app_setting(text, jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 7) create_order · versión H06b + H11a + H15a + H16 + DR22 + G02 + G03 (personal)
-- ---------------------------------------------------------------------
create or replace function public.create_order(p_order jsonb, p_items jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_uid          uuid := auth.uid();
  v_is_admin     boolean;
  v_order_id     uuid := gen_random_uuid();
  v_client_ref   uuid;
  v_existing     record;
  v_order_type   text;
  v_payment      text;
  v_billing_type text;
  v_status       text := 'nueva';
  v_pay_status   text := 'pendiente';
  v_name         text;
  v_phone        text;
  v_phone_raw    text;
  v_address      text;
  v_email        text;
  v_ip           text;
  v_consent      text;
  v_policy       text;
  v_allergy      text;
  v_health       boolean;
  v_reservation  timestamptz;
  v_lines        jsonb := '[]'::jsonb;
  v_total        numeric(12,2) := 0;
  v_in_count     int := 0;
  v_out_count    int := 0;
  v_ids          uuid[];
  v_needs        numeric[];
  v_consumed     jsonb := '{}'::jsonb;
  v_qty          numeric;
  v_ing          text;
  v_affected     text;
  v_bad          text;
  i              int;
  -- H15a · ubicación de entrega (opcional, detrás de module_mapa)
  v_location     jsonb;
  v_loc_info     jsonb;
  v_loc_lat      numeric;
  v_loc_lng      numeric;
  v_loc_source   text;
  v_loc_acc      numeric;
  -- H16 · cliente frecuente del local (opcional, detrás de module_clientes)
  v_loyalty      uuid;
  -- DR22 · tarifa de envío por distancia, o la que fija el admin
  v_fee          numeric(10,2) := 0;
  v_fee_source   text;
  v_fee_quote    jsonb;
  v_fee_raw      numeric;
  -- G02 · sucursal y canal, siempre del servidor
  v_branch       uuid;
  v_channel      text;
  -- G03 · el dueño puede todo; el personal, lo que digan sus permisos
  v_is_owner     boolean;
begin
  v_is_owner := public.is_admin();
  -- Desde G03, el personal con orders.create registra pedidos como el panel
  -- (sin límites de intentos ni consentimiento); su sucursal se valida abajo.
  v_is_admin := v_is_owner or public.has_permission('orders.create');

  -- ================= -1) Idempotencia (DR42) ===========================
  -- Si el navegador reintenta con la misma clave, se devuelve el pedido
  -- que ya existe sin volver a descontar stock.
  v_client_ref := public.try_uuid(p_order->>'client_ref');
  if v_client_ref is not null then
    select id, total into v_existing from public.orders where client_ref = v_client_ref;
    if found then
      return jsonb_build_object('ok', true, 'order_id', v_existing.id, 'total', v_existing.total,
        'items', (select count(*) from public.order_items where order_id = v_existing.id),
        'duplicate', true);
    end if;
  end if;

  -- ================= 0) Límite de intentos (antes de cualquier trabajo) ==
  v_phone_raw := nullif(trim(coalesce(p_order->>'customer_phone', '')), '');
  v_phone := nullif(regexp_replace(coalesce(v_phone_raw, ''), '[^0-9]', '', 'g'), '');
  if not v_is_admin then
    v_ip := public.client_ip();
    if public.rate_limit_hit('order_ip_min', v_ip, 10, 60)
       or public.rate_limit_hit('order_ip_hour', v_ip, 40, 3600)
       or (v_phone is not null and public.rate_limit_hit('order_phone_hour', v_phone, 10, 3600))
       -- Red de seguridad global: aunque alguien invente cabeceras, el
       -- total de pedidos públicos por 10 minutos tiene tope.
       or public.rate_limit_hit('order_global', 'all', 120, 600) then
      return jsonb_build_object('ok', false, 'error', 'rate_limited',
        'message', 'Has hecho demasiados intentos seguidos. Espera un minuto y vuelve a intentar.');
    end if;
  end if;

  -- ================= 1) Validación de forma (sin casts) ================
  if p_order is null or jsonb_typeof(p_order) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Los datos del pedido no tienen el formato esperado.');
  end if;

  v_order_type := p_order->>'order_type';
  if v_order_type is null or v_order_type not in ('restaurante','domicilio','reserva','para_llevar') then
    return jsonb_build_object('ok', false, 'error', 'invalid_order_type',
      'message', 'El tipo de pedido no es válido.');
  end if;

  v_payment := coalesce(p_order->>'payment_method', 'pendiente');
  if v_payment not in ('efectivo','tarjeta','transferencia','pendiente') then
    return jsonb_build_object('ok', false, 'error', 'invalid_payment_method',
      'message', 'El método de pago no es válido.');
  end if;

  v_billing_type := coalesce(p_order->>'billing_type', 'consumidor_final');
  if v_billing_type not in ('consumidor_final','factura') then
    return jsonb_build_object('ok', false, 'error', 'invalid_billing_type',
      'message', 'El tipo de comprobante no es válido.');
  end if;

  v_name := nullif(trim(coalesce(p_order->>'customer_name', '')), '');
  if v_name is null then
    return jsonb_build_object('ok', false, 'error', 'missing_name',
      'message', 'Necesitamos un nombre para el pedido.');
  end if;

  -- ================= 1a) Consentimiento informado (LOPDP) ==============
  v_consent := nullif(trim(coalesce(p_order->>'consent_version', '')), '');
  if v_consent is not null and v_consent !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then
    v_consent := null;
  end if;
  if not v_is_admin and v_consent is null then
    return jsonb_build_object('ok', false, 'error', 'missing_consent',
      'message', 'Para hacer el pedido necesitamos que aceptes la política de privacidad y los términos.');
  end if;
  -- La versión vigente vive en la base (seguridad-bd-6): una aceptación
  -- anterior no vale.
  select value #>> '{}' into v_policy from public.app_settings where key = 'privacy_version';
  if not v_is_admin and v_policy ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' and v_consent < v_policy then
    return jsonb_build_object('ok', false, 'error', 'consent_outdated',
      'message', 'La política de privacidad cambió. Vuelve a aceptarla para continuar.');
  end if;

  v_allergy := nullif(trim(coalesce(p_order->>'allergy_notes', '')), '');
  v_health  := lower(coalesce(p_order->>'health_consent', 'false')) in ('true', 't', '1');
  if v_allergy is not null and not v_health then
    return jsonb_build_object('ok', false, 'error', 'missing_consent',
      'message', 'Para guardar tus alergias necesitamos tu autorización expresa: es un dato de salud.');
  end if;

  if char_length(v_name) > 120
     or char_length(coalesce(v_phone_raw, '')) > 30
     or char_length(coalesce(p_order->>'notes', '')) > 500
     or char_length(coalesce(v_allergy, '')) > 300
     or char_length(coalesce(p_order->>'address', '')) > 300
     or char_length(coalesce(p_order->>'delivery_reference', '')) > 300
     or char_length(coalesce(p_order->>'billing_name', '')) > 120
     or char_length(coalesce(p_order->>'billing_email', '')) > 254
     or char_length(coalesce(p_order->>'billing_address', '')) > 300
     or char_length(coalesce(p_order->>'payment_receipt_url', '')) > 500 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Alguno de los datos es demasiado largo.');
  end if;

  -- ================= 1b) Teléfono y dirección (regla B12) ===============
  -- El teléfono es la llave de los límites y el único contacto en domicilio
  -- y reserva: si viene, tiene de 7 a 15 dígitos; para esos dos tipos el
  -- público lo necesita sí o sí.
  if v_phone_raw is not null and (v_phone is null or char_length(v_phone) not between 7 and 15) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El teléfono debe tener entre 7 y 15 dígitos.');
  end if;
  v_address := nullif(trim(coalesce(p_order->>'address', '')), '');
  if v_order_type = 'domicilio' and v_address is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Necesitamos la dirección de entrega.');
  end if;

  -- ================= 1b-0) Sucursal y canal (G02) ======================
  -- Los pone el servidor. La web va a la sucursal predeterminada; el personal
  -- puede indicar otra sucursal abierta. El canal sale de quién registra el
  -- pedido: «web» si es el cliente; si es el personal, según el tipo.
  v_branch := public.default_branch_id();
  if v_is_admin and coalesce(p_order->>'branch_id', '') <> '' then
    select id into v_branch from public.branches
     where id = public.try_uuid(p_order->>'branch_id')
       and tenant_id = public.current_tenant_id() and status = 'active';
    if v_branch is null then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Esa sucursal no existe o no está abierta.');
    end if;
  end if;
  -- G03: el personal solo registra en las sucursales de su alcance.
  if v_is_admin and not v_is_owner and not public.has_permission('orders.create', v_branch) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para registrar pedidos en esa sucursal.');
  end if;
  v_channel := case
    when not v_is_admin then 'web'
    when v_order_type = 'para_llevar' then 'takeaway'
    when v_order_type = 'domicilio' then 'delivery'
    else 'dine_in'
  end;

  -- ================= 1b-bis) Ubicación de entrega (H15a) ================
  -- Opcional: solo en domicilio y con el mapa encendido (module_mapa, H14).
  -- Con el módulo apagado o sin `location`, se ignora: un navegador viejo
  -- o un pedido sin pin funcionan igual. La dirección en texto sigue siendo
  -- obligatoria. Se valida aquí, antes de reservar stock o escribir nada.
  if v_order_type = 'domicilio'
     and jsonb_typeof(p_order->'location') = 'object'
     and public.is_module_enabled('module_mapa') then
    v_location   := p_order->'location';
    v_loc_lat    := round(public.try_numeric(v_location->>'lat'), 4);
    v_loc_lng    := round(public.try_numeric(v_location->>'lng'), 4);
    v_loc_source := coalesce(nullif(v_location->>'source', ''), 'pin');
    v_loc_acc    := round(public.try_numeric(v_location->>'accuracy_m'));
    if v_loc_source not in ('gps', 'pin', 'search')
       or (v_location->>'accuracy_m' is not null
           and (v_loc_acc is null or v_loc_acc not between 0 and 10000)) then
      return jsonb_build_object('ok', false, 'error', 'invalid_location',
        'message', 'No pudimos leer la ubicación del mapa. Vuelve a marcarla.');
    end if;
    v_loc_info := public.delivery_location_info(v_loc_lat, v_loc_lng);
    if not coalesce((v_loc_info->>'ok')::boolean, false) then
      return v_loc_info;
    end if;
  end if;

  -- ================= 1b-bis-2) Tarifa de envío (DR22) ==================
  -- Con ubicación, la tarifa sale de los tramos de Configuración → Envíos
  -- según la distancia en línea recta al pin del local. Fuera del último
  -- tramo manda `delivery_fee_beyond`: se acuerda por WhatsApp (sin tarifa)
  -- o se rechaza. Sin ubicación, sin pin del local o sin tramos no hay
  -- tarifa y se acuerda por WhatsApp, como antes.
  if v_loc_info is not null then
    v_fee_quote := public.delivery_fee_quote((v_loc_info->>'distance_km')::numeric);
    if v_fee_quote->>'status' = 'quoted' then
      v_fee := (v_fee_quote->>'fee')::numeric;
      v_fee_source := 'tarifa';
    elsif v_fee_quote->>'status' = 'beyond' and v_fee_quote->>'mode' = 'reject'
          and not v_is_admin then
      return jsonb_build_object('ok', false, 'error', 'out_of_delivery_range',
        'message', 'Esa dirección está fuera de nuestra zona de entrega. Puedes retirar tu pedido en el local.');
    end if;
  end if;
  -- El admin puede fijar la tarifa a mano (pedido por teléfono, un acuerdo).
  if v_is_admin and v_order_type = 'domicilio'
     and jsonb_typeof(p_order->'delivery_fee') in ('number', 'string') then
    -- Se valida en un numeric sin límite antes de pasarlo al de dos decimales.
    v_fee_raw := round(public.try_numeric(p_order->>'delivery_fee'), 2);
    if v_fee_raw is null or v_fee_raw < 0 or v_fee_raw > 100 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'La tarifa de envío va de 0 a 100 dólares.');
    end if;
    v_fee := v_fee_raw;
    v_fee_source := 'manual';
  end if;

  -- ================= 1b-ter) Cliente frecuente del local (H16) ===========
  -- Solo el admin vincula, solo con module_clientes encendido y solo si el
  -- miembro tiene vigente el consentimiento cliente_frecuente. Si no, se
  -- ignora: sin consentimiento no se vincula nada.
  if v_is_admin and public.is_module_enabled('module_clientes') then
    v_loyalty := public.try_uuid(p_order->>'loyalty_member_id');
    if v_loyalty is not null and not exists (
      select 1
      from public.customer_consents c
      join public.loyalty_members m on m.id = c.member_id
      where c.member_id = v_loyalty and c.purpose = 'cliente_frecuente'
        and c.withdrawn_at is null and m.withdrawn_at is null
    ) then
      v_loyalty := null;
    end if;
  end if;

  if v_billing_type = 'factura'
     and not public.is_valid_billing_id(p_order->>'billing_id') then
    return jsonb_build_object('ok', false, 'error', 'invalid_billing_id',
      'message', 'Para factura necesitamos una cédula (10 dígitos) o RUC (13 dígitos) válidos. Revisa los dígitos.');
  end if;

  -- El correo solo se pide (y se guarda) para la factura: minimización.
  v_email := case when v_billing_type = 'factura'
                  then nullif(trim(coalesce(p_order->>'billing_email', '')), '') end;
  if v_email is not null and v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El correo de facturación no es válido.');
  end if;

  if nullif(p_order->>'payment_receipt_url', '') is not null
     and not public.is_receipt_url(p_order->>'payment_receipt_url') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El comprobante no tiene una dirección válida.');
  end if;

  if v_order_type = 'reserva' then
    v_reservation := public.try_timestamptz(p_order->>'reservation_at');
    if v_reservation is null or not isfinite(v_reservation)
       or v_reservation < now() - interval '5 minutes'
       or v_reservation > now() + interval '90 days' then
      return jsonb_build_object('ok', false, 'error', 'invalid_reservation',
        'message', 'La reserva necesita una fecha y hora futuras, dentro de los próximos 90 días.');
    end if;
    if public.try_int(p_order->>'people_count') is null
       or public.try_int(p_order->>'people_count') not between 1 and 50 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Indica para cuántas personas es la reserva (1 a 50).');
    end if;
  end if;

  -- El teléfono es el único contacto en domicilio y reserva: el público lo
  -- necesita sí o sí. Va después de validar la fecha de la reserva para que
  -- una reserva sin fecha siga respondiendo invalid_reservation.
  if not v_is_admin and v_order_type in ('domicilio', 'reserva') and v_phone is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Necesitamos un teléfono para contactarte por tu pedido.');
  end if;

  if v_order_type = 'restaurante'
     and nullif(p_order->>'table_number', '') is not null
     and (public.try_int(p_order->>'table_number') is null
          or public.try_int(p_order->>'table_number') not between 1 and 9) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'La mesa debe ser un número del 1 al 9.');
  end if;

  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    if v_is_admin and v_order_type = 'reserva' then
      p_items := '[]'::jsonb;
    else
      return jsonb_build_object('ok', false, 'error', 'empty_cart',
        'message', 'El carrito está vacío.');
    end if;
  end if;

  if jsonb_array_length(p_items) > 50 then
    return jsonb_build_object('ok', false, 'error', 'too_many_items',
      'message', 'Máximo 50 productos distintos por pedido.');
  end if;

  select string_agg(coalesce(it->>'menu_item_id', '(vacío)'), ', ')
    into v_bad
  from jsonb_array_elements(p_items) it
  where jsonb_typeof(it) <> 'object'
     or public.try_uuid(it->>'menu_item_id') is null;
  if v_bad is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_items',
      'message', 'Alguno de los productos ya no está disponible. Actualiza la carta.');
  end if;

  if exists (
    select 1 from jsonb_array_elements(p_items) it
    where public.try_int(coalesce(it->>'quantity', '1')) is null
       or public.try_int(coalesce(it->>'quantity', '1')) not between 1 and 99
  ) then
    return jsonb_build_object('ok', false, 'error', 'invalid_quantity',
      'message', 'La cantidad de cada producto debe estar entre 1 y 99.');
  end if;

  if exists (
    select 1 from jsonb_array_elements(p_items) it
    where char_length(coalesce(it->>'notes', '')) > 300
  ) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Las notas de cada producto no pueden pasar de 300 caracteres.');
  end if;

  -- ================= 1c) Tope de pedidos sin pagar por teléfono =========
  if not v_is_admin and v_phone is not null then
    if (select count(*) from public.orders
         where regexp_replace(coalesce(customer_phone, ''), '[^0-9]', '', 'g') = v_phone
           and payment_status = 'pendiente'
           and status in ('nueva', 'preparando', 'motorizado')
           and created_at > now() - interval '24 hours') >= 5 then
      return jsonb_build_object('ok', false, 'error', 'too_many_unpaid',
        'message', 'Ya tienes varios pedidos pendientes de pago con este teléfono. Escríbenos y te ayudamos.');
    end if;
  end if;

  -- ================= 2) Estado: lo fija el servidor ====================
  if v_is_admin then
    if p_order->>'status' in ('nueva','preparando','motorizado','retirada','entregado') then
      v_status := p_order->>'status';
    end if;
    if p_order->>'payment_status' in ('pendiente','pagada','reembolsada') then
      v_pay_status := p_order->>'payment_status';
    end if;
    -- G03: registrar un cobro pide payments.confirm en la sucursal.
    if v_pay_status <> 'pendiente' and not v_is_owner
       and not public.has_permission('payments.confirm', v_branch) then
      return jsonb_build_object('ok', false, 'error', 'forbidden',
        'message', 'No tienes permiso para registrar cobros en esta sucursal.');
    end if;
  end if;

  -- ================= 3) Precios desde la base ==========================
  with raw as (
    select
      (it->>'menu_item_id')::uuid                             as menu_item_id,
      coalesce(nullif(it->>'variant_key', ''), nullif(it->>'variant_label', '')) as variant_key,
      coalesce(public.try_int(it->>'quantity'), 1)            as quantity,
      (lower(coalesce(it->>'combo', 'false')) in ('true', 't', '1')) as combo,
      nullif(trim(coalesce(it->>'notes', '')), '')            as notes
    from jsonb_array_elements(p_items) it
  ),
  resolved as (
    select
      jsonb_build_object(
        'menu_item_id',  r.menu_item_id,
        'name',          m.name || case when r.combo then ' (Combo)' else '' end,
        'variant_label', v.label,
        'quantity',      r.quantity,
        'unit_price',    u.unit_price,
        'subtotal',      round(u.unit_price * r.quantity, 2),
        'combo',         r.combo,
        'notes',         r.notes
      ) as line,
      round(u.unit_price * r.quantity, 2) as subtotal
    from raw r
    join public.menu_items m on m.id = r.menu_item_id and m.is_active
    left join lateral (
      select e->>'label' as label, (e->>'price')::numeric as price
      from jsonb_array_elements(coalesce(m.variants, '[]'::jsonb)) e
      where r.variant_key is not null
        and (e->>'key' = r.variant_key or e->>'label' = r.variant_key)
      limit 1
    ) v on true
    cross join lateral (
      select round(
        coalesce(v.price, m.price, 0)
        + case when r.combo then coalesce(m.combo_extra_price, 0) else 0 end
      , 2) as unit_price
    ) u
    where u.unit_price > 0
  )
  select coalesce(jsonb_agg(line), '[]'::jsonb), coalesce(sum(subtotal), 0)
    into v_lines, v_total
  from resolved;

  v_in_count  := jsonb_array_length(p_items);
  v_out_count := jsonb_array_length(v_lines);
  if v_out_count <> v_in_count then
    return jsonb_build_object('ok', false, 'error', 'invalid_items',
      'message', 'Alguno de los productos ya no está disponible. Actualiza la carta.');
  end if;

  if v_total <= 0 and not (v_is_admin and v_order_type = 'reserva') then
    return jsonb_build_object('ok', false, 'error', 'invalid_total',
      'message', 'No pudimos calcular el total del pedido.');
  end if;

  -- ================= 4) Reserva de stock (solo platos con receta) ======
  with raw as (
    select (it->>'menu_item_id')::uuid as menu_item_id,
           coalesce(public.try_int(it->>'quantity'), 1) as quantity
    from jsonb_array_elements(p_items) it
  )
  select array_agg(iid order by iid), array_agg(needed order by iid)
    into v_ids, v_needs
  from (
    select rc.inventory_item_id as iid,
           round(sum(rc.quantity_needed * r.quantity), 3) as needed
    from raw r
    join public.recipes rc on rc.menu_item_id = r.menu_item_id
    group by rc.inventory_item_id
    having sum(rc.quantity_needed * r.quantity) > 0
  ) n;

  if v_ids is not null and array_length(v_ids, 1) > 0 then
    perform 1 from public.inventory_items where id = any(v_ids) order by id for update;

    for i in 1 .. array_length(v_ids, 1) loop
      select quantity, name into v_qty, v_ing from public.inventory_items where id = v_ids[i];

      if v_qty is null then
        return jsonb_build_object('ok', false, 'error', 'invalid_items',
          'message', 'Un ingrediente de tu pedido ya no existe en el inventario.');
      end if;

      if v_qty < v_needs[i] then
        select string_agg(distinct m.name, ', ')
          into v_affected
        from jsonb_array_elements(p_items) it
        join public.recipes rc on rc.menu_item_id = (it->>'menu_item_id')::uuid
        join public.menu_items m on m.id = rc.menu_item_id
        where rc.inventory_item_id = v_ids[i];

        return jsonb_build_object(
          'ok', false, 'error', 'out_of_stock',
          'item', v_affected, 'ingredient', v_ing,
          'available', v_qty, 'needed', v_needs[i],
          'message', 'Hace un momento alguien pidió lo que tú querías. Se nos acabó '
                     || coalesce(v_affected, v_ing)
                     || '. Lo sentimos mucho, por favor elige otra cosa.'
        );
      end if;
    end loop;

    for i in 1 .. array_length(v_ids, 1) loop
      update public.inventory_items
         set quantity = quantity - v_needs[i], updated_at = now()
       where id = v_ids[i];
    end loop;

    select coalesce(jsonb_object_agg(t.id::text, t.n), '{}'::jsonb)
      into v_consumed
    from unnest(v_ids, v_needs) as t(id, n);
  end if;

  -- ================= 5) Escritura =====================================
  insert into public.orders (
    id, client_ref, customer_name, customer_phone, customer_id, created_by,
    order_type, status, payment_status, payment_method, paid_at, paid_by,
    subtotal, total, delivery_fee, delivery_fee_source, branch_id, channel, notes,
    reservation_at, people_count, table_number,
    address, delivery_reference,
    billing_type, billing_name, billing_id, billing_email, billing_address,
    payment_receipt_url, stock_consumed,
    consent_version, consent_at, allergy_notes, health_consent_at, loyalty_member_id
  ) values (
    v_order_id,
    v_client_ref,
    v_name,
    v_phone,
    -- H11a: un pedido que registra el admin no es suyo; queda sin cliente
    -- y con el admin como creador (canal «local»).
    case when v_is_admin then null else v_uid end,
    case when v_is_admin then v_uid end,
    v_order_type::public.order_type,
    v_status::public.order_status,
    v_pay_status::public.payment_status,
    v_payment::public.payment_method,
    case when v_pay_status = 'pagada' then now() end,
    case when v_pay_status = 'pagada' then v_uid end,
    v_total,
    v_total + v_fee,
    v_fee,
    v_fee_source,
    v_branch,
    v_channel,
    nullif(trim(coalesce(p_order->>'notes', '')), ''),
    case when v_order_type = 'reserva' then v_reservation end,
    case when v_order_type = 'reserva' then public.try_int(p_order->>'people_count') end,
    case when v_order_type = 'restaurante' then nullif(public.try_int(p_order->>'table_number'), 0)::smallint end,
    case when v_order_type = 'domicilio' then v_address end,
    case when v_order_type = 'domicilio' then nullif(trim(coalesce(p_order->>'delivery_reference', '')), '') end,
    v_billing_type::public.billing_type,
    nullif(trim(coalesce(p_order->>'billing_name', '')), ''),
    case when v_billing_type = 'factura' then p_order->>'billing_id' end,
    v_email,
    case when v_billing_type = 'factura' then nullif(trim(coalesce(p_order->>'billing_address', '')), '') end,
    nullif(p_order->>'payment_receipt_url', ''),
    case when v_consumed = '{}'::jsonb then null else v_consumed end,
    v_consent,
    case when v_consent is not null then now() end,
    v_allergy,
    case when v_allergy is not null then now() end,
    v_loyalty
  );

  insert into public.order_items (
    order_id, menu_item_id, name, variant_label, quantity, unit_price, subtotal, combo, notes
  )
  select
    v_order_id,
    (l->>'menu_item_id')::uuid,
    l->>'name',
    l->>'variant_label',
    (l->>'quantity')::int,
    (l->>'unit_price')::numeric,
    (l->>'subtotal')::numeric,
    (l->>'combo')::boolean,
    l->>'notes'
  from jsonb_array_elements(v_lines) l;

  -- H15a: la ubicación validada arriba (coordenadas ya redondeadas a ~11 m).
  if v_loc_info is not null then
    insert into public.order_delivery (order_id, lat, lng, source, accuracy_m, zone_id, cell_id, distance_km)
    values (v_order_id, v_loc_lat, v_loc_lng, v_loc_source, v_loc_acc::int,
            (v_loc_info->>'zone_id')::uuid, v_loc_info->>'cell_id',
            (v_loc_info->>'distance_km')::numeric);
  end if;

  return jsonb_build_object('ok', true, 'order_id', v_order_id, 'total', v_total + v_fee,
    'delivery_fee', v_fee, 'items', v_out_count);

exception
  when unique_violation then
    -- Dos reintentos a la vez con la misma clave: el segundo devuelve el
    -- pedido que ganó la carrera (el stock ya se descontó una sola vez).
    if v_client_ref is not null then
      select id, total into v_existing from public.orders where client_ref = v_client_ref;
      if found then
        return jsonb_build_object('ok', true, 'order_id', v_existing.id, 'total', v_existing.total,
          'items', (select count(*) from public.order_items where order_id = v_existing.id),
          'duplicate', true);
      end if;
    end if;
    raise warning 'create_order falló: % / %', sqlstate, sqlerrm;
    return jsonb_build_object('ok', false, 'error', 'internal_error',
      'message', 'No pudimos procesar el pedido. Intenta de nuevo en un momento.');
  when others then
    raise warning 'create_order falló: % / %', sqlstate, sqlerrm;
    return jsonb_build_object('ok', false, 'error', 'internal_error',
      'message', 'No pudimos procesar el pedido. Intenta de nuevo en un momento.');
end;
$fn$;

revoke all on function public.create_order(jsonb, jsonb) from public;
grant execute on function public.create_order(jsonb, jsonb) to anon, authenticated;
comment on function public.create_order(jsonb, jsonb) is
  'Única vía pública para crear pedidos. Valida y recalcula todo en el servidor, exige el consentimiento vigente, guarda alergias solo con autorización, valida cédula/RUC, teléfono y dirección, limita intentos por IP, teléfono y en total, es idempotente por client_ref, reserva stock con locks ordenados y devuelve {ok:false, error, message} ante cualquier rechazo. Desde H11a, un pedido creado por el admin queda sin customer_id y con created_by = admin. Desde H15a acepta una ubicación de entrega opcional (module_mapa). Desde H16 el admin puede vincular un cliente frecuente con consentimiento vigente (module_clientes). Desde DR22 suma al total la tarifa de envío por distancia (o la que fija el admin) y la guarda en delivery_fee con su origen. Desde G02 pone la sucursal y el canal del pedido. Desde G03 el personal con orders.create registra pedidos en su alcance, y cobrar pide payments.confirm.';

