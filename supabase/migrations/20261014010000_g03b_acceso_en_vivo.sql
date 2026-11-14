-- =====================================================================
-- G03b · Acceso en vivo: el menú del panel se actualiza solo
-- (pedido del dueño, 2026-10-13: «que los módulos aparezcan y desaparezcan
-- al instante, y que me saque del módulo que ya no tengo»; docs/25 §4b).
--
-- La seguridad no cambia: la base sigue decidiendo cada lectura y cada
-- acción (RLS, has_permission y los gates del servidor). Esto solo avisa al
-- navegador de la persona para que vuelva a preguntar `my_permissions`:
--   · panel_access_signals: una fila por persona con un contador. Por
--     Realtime no viaja ningún permiso, solo «algo cambió»;
--   · disparadores en staff_roles, temporary_grants, role_permissions
--     (todas las personas del rol), staff_members (estado y primera
--     contraseña) y profiles.role suben el contador de quien corresponde;
--   · la tabla entra en la publicación supabase_realtime; su policy deja
--     leer solo la fila propia (Realtime aplica RLS por suscriptor);
--   · my_permissions devuelve además next_change_at: cuándo empieza o vence
--     por reloj el próximo rol o permiso temporal, para que el panel vuelva
--     a preguntar justo entonces.
-- Idempotente y no destructiva.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) La señal: un contador por persona
-- ---------------------------------------------------------------------
create table if not exists public.panel_access_signals (
  user_id    uuid primary key references auth.users(id) on delete cascade,
  tenant_id  uuid not null default public.current_tenant_id()
             references public.tenants(id) on delete cascade,
  version    bigint not null default 1,
  updated_at timestamptz not null default now()
);
comment on table public.panel_access_signals is
  'G03b: contador por persona que sube cuando cambian sus permisos; el panel lo escucha por Realtime y vuelve a preguntar my_permissions.';

alter table public.panel_access_signals enable row level security;
revoke all on public.panel_access_signals from anon;
revoke insert, update, delete, truncate on public.panel_access_signals from authenticated;
drop policy if exists panel_access_signals_select_own on public.panel_access_signals;
create policy panel_access_signals_select_own on public.panel_access_signals
  for select to authenticated using (user_id = (select auth.uid()));

-- Sube el contador de una persona (interna: la llaman los disparadores).
create or replace function public.bump_panel_access(p_user uuid)
returns void
language plpgsql security definer
set search_path = public
as $$
begin
  if p_user is null or not exists (select 1 from auth.users where id = p_user) then
    return;
  end if;
  insert into public.panel_access_signals (user_id)
  values (p_user)
  on conflict (user_id) do update
    set version = public.panel_access_signals.version + 1, updated_at = now();
end $$;
revoke all on function public.bump_panel_access(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 2) Los disparadores
-- ---------------------------------------------------------------------
-- Filas con user_id: roles asignados, permisos temporales y fichas del personal.
create or replace function public.panel_access_touch()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  perform public.bump_panel_access(coalesce(new.user_id, old.user_id));
  return null;
end $$;
revoke all on function public.panel_access_touch() from public, anon, authenticated;

-- El perfil: la cuenta pasa de cliente a personal (o al revés).
create or replace function public.panel_access_touch_profile()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  perform public.bump_panel_access(new.id);
  return null;
end $$;
revoke all on function public.panel_access_touch_profile() from public, anon, authenticated;

-- Los permisos de un rol: una señal por cada persona que lo tiene (por
-- sentencia, con la tabla de transición, para no repetir por fila).
create or replace function public.panel_access_touch_role()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare
  v_user uuid;
begin
  for v_user in
    select distinct sr.user_id
      from changed c
      join public.staff_roles sr on sr.role_id = c.role_id
  loop
    perform public.bump_panel_access(v_user);
  end loop;
  return null;
end $$;
revoke all on function public.panel_access_touch_role() from public, anon, authenticated;

drop trigger if exists trg_staff_roles_access on public.staff_roles;
create trigger trg_staff_roles_access
  after insert or update or delete on public.staff_roles
  for each row execute function public.panel_access_touch();

drop trigger if exists trg_temporary_grants_access on public.temporary_grants;
create trigger trg_temporary_grants_access
  after insert or update or delete on public.temporary_grants
  for each row execute function public.panel_access_touch();

drop trigger if exists trg_role_permissions_access_ins on public.role_permissions;
create trigger trg_role_permissions_access_ins
  after insert on public.role_permissions
  referencing new table as changed
  for each statement execute function public.panel_access_touch_role();

drop trigger if exists trg_role_permissions_access_del on public.role_permissions;
create trigger trg_role_permissions_access_del
  after delete on public.role_permissions
  referencing old table as changed
  for each statement execute function public.panel_access_touch_role();

drop trigger if exists trg_staff_members_access on public.staff_members;
create trigger trg_staff_members_access
  after update of status, must_change_password, user_id on public.staff_members
  for each row
  when (old.status is distinct from new.status
        or old.must_change_password is distinct from new.must_change_password
        or old.user_id is distinct from new.user_id)
  execute function public.panel_access_touch();

drop trigger if exists trg_profiles_access on public.profiles;
create trigger trg_profiles_access
  after update of role on public.profiles
  for each row
  when (old.role is distinct from new.role)
  execute function public.panel_access_touch_profile();

-- ---------------------------------------------------------------------
-- 3) Realtime: la señal se publica; RLS deja ver solo la fila propia
-- ---------------------------------------------------------------------
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public'
      and tablename = 'panel_access_signals'
  ) then
    alter publication supabase_realtime add table public.panel_access_signals;
  end if;
exception when undefined_object then
  raise warning 'La publicación supabase_realtime no existe todavía';
end $$;

-- ---------------------------------------------------------------------
-- 4) my_permissions: lo mismo de G03 más next_change_at
-- ---------------------------------------------------------------------
create or replace function public.my_permissions()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_keys  jsonb;
  v_next  timestamptz;
  v_today date := (now() at time zone 'America/Guayaquil')::date;
begin
  if auth.uid() is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Inicia sesión.');
  end if;
  if public.is_admin() then
    select jsonb_agg(key order by sort_order) into v_keys from public.permissions;
    return jsonb_build_object('ok', true, 'admin', true,
      'permissions', coalesce(v_keys, '[]'::jsonb), 'next_change_at', null);
  end if;
  select coalesce(jsonb_agg(p.key order by p.sort_order), '[]'::jsonb) into v_keys
    from public.permissions p
   where cardinality(public.permission_branches(p.key)) > 0;
  -- El próximo momento en que un rol o un permiso temporal empieza o vence
  -- por reloj (los roles van por día de Quito; los temporales, por hora).
  select min(t) into v_next from (
    select tg.starts_at as t from public.temporary_grants tg
     where tg.user_id = auth.uid() and tg.starts_at > now()
    union all
    select tg.ends_at from public.temporary_grants tg
     where tg.user_id = auth.uid() and tg.ends_at > now()
    union all
    select (sr.starts_on::timestamp at time zone 'America/Guayaquil') from public.staff_roles sr
     where sr.user_id = auth.uid() and sr.starts_on > v_today
    union all
    select ((sr.ends_on + 1)::timestamp at time zone 'America/Guayaquil') from public.staff_roles sr
     where sr.user_id = auth.uid() and sr.ends_on is not null and sr.ends_on >= v_today
  ) x;
  return jsonb_build_object('ok', true, 'admin', false, 'permissions', v_keys,
    'next_change_at', v_next);
end $$;
revoke all on function public.my_permissions() from public, anon;
grant execute on function public.my_permissions() to authenticated;
