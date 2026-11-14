-- =====================================================================
-- G01 · Bitácora de acciones sensibles (docs/21 G01, docs/25 §6.4)
-- Expand: una tabla, funciones nuevas y triggers. Idempotente y no
-- destructiva. No toca pedidos.
--
-- 1) audit_log: quién (auth.uid()), cuándo (hora del servidor), qué acción y
--    sobre qué registro, con identificadores y nunca con contenidos (ni
--    contraseñas, ni datos de salud, ni valores bancarios). Solo se agregan
--    filas: ni el admin la edita ni la borra (trigger), y por la API no se
--    escribe. `actor` no es llave foránea a propósito: si se borra la cuenta,
--    la bitácora conserva quién fue.
-- 2) log_audit (interna): la única forma de escribir; la llaman funciones y
--    triggers, nunca la API.
-- 3) audit_log_list (admin): lectura con filtros y paginación por id.
-- 4) Lo que se registra desde ya: cambios de rol, interruptores de módulos,
--    configuración (app_settings), ficha del negocio, datos para
--    transferencias y anonimizaciones manuales. Cada fase G suma las suyas.
-- 5) Plazo: 5 años (diseño propio: ninguna norma fija uno para bitácoras,
--    docs/25 §5.1). Job mensual audit-log-monthly.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) audit_log
-- ---------------------------------------------------------------------
create table if not exists public.audit_log (
  id          bigint generated always as identity primary key,
  tenant_id   uuid not null default public.current_tenant_id()
              references public.tenants(id) on delete cascade,
  actor       uuid,
  action      text not null
              check (char_length(action) <= 80 and action ~ '^[a-z][a-z_]*(\.[a-z_]+){1,3}$'),
  target_type text check (target_type is null or target_type ~ '^[a-z_]{2,40}$'),
  target_id   text check (target_id is null or char_length(target_id) <= 120),
  detail      jsonb not null default '{}'::jsonb
              check (jsonb_typeof(detail) = 'object' and pg_column_size(detail) <= 2000),
  created_at  timestamptz not null default now()
);
create index if not exists audit_log_recent_idx on public.audit_log (tenant_id, id desc);
create index if not exists audit_log_actor_idx on public.audit_log (tenant_id, actor, id desc);
alter table public.audit_log enable row level security;
revoke all on public.audit_log from anon;
revoke insert, update, delete, truncate on public.audit_log from authenticated;
drop policy if exists audit_log_admin_select on public.audit_log;
create policy audit_log_admin_select on public.audit_log
  for select to authenticated
  using ((select public.is_admin()) and tenant_id = public.current_tenant_id());
comment on table public.audit_log is
  'Bitácora de acciones sensibles (G01): solo se agregan filas por log_audit; nadie las edita ni las borra salvo el plazo de 5 años.';

-- Solo se agregan filas. El plazo (purge_old_audit_log) es lo único que
-- borra, y lo anuncia en la sesión.
create or replace function public.audit_log_immutable()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if tg_op = 'DELETE' and current_setting('ojo.audit_purge', true) = 'on' then
    return old;
  end if;
  raise exception 'La bitácora solo admite agregar filas.';
end $$;
drop trigger if exists trg_audit_log_immutable on public.audit_log;
create trigger trg_audit_log_immutable
  before update or delete on public.audit_log
  for each row execute function public.audit_log_immutable();

-- ---------------------------------------------------------------------
-- 2) log_audit · interna
-- ---------------------------------------------------------------------
create or replace function public.log_audit(
  p_action text,
  p_target_type text default null,
  p_target_id text default null,
  p_detail jsonb default '{}'::jsonb
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if p_action is null or char_length(p_action) > 80
     or p_action !~ '^[a-z][a-z_]*(\.[a-z_]+){1,3}$' then
    raise exception 'Acción de bitácora no válida: %', p_action;
  end if;
  insert into public.audit_log (actor, action, target_type, target_id, detail)
  values (
    auth.uid(),
    p_action,
    p_target_type,
    left(p_target_id, 120),
    case when jsonb_typeof(p_detail) = 'object' then p_detail else '{}'::jsonb end
  );
end $$;
revoke all on function public.log_audit(text, text, text, jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 3) audit_log_list · admin: filtros por persona, acción y fechas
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
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador ve la bitácora.');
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
-- 4) Lo que se registra desde ya (triggers)
-- ---------------------------------------------------------------------
create or replace function public.audit_profile_role()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.role is distinct from old.role then
    perform public.log_audit('profile.role_changed', 'profile', new.id::text,
      jsonb_build_object('from', old.role, 'to', new.role));
  end if;
  return new;
end $$;
drop trigger if exists trg_audit_profile_role on public.profiles;
create trigger trg_audit_profile_role
  after update of role on public.profiles
  for each row execute function public.audit_profile_role();

create or replace function public.audit_module_switch()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'INSERT' or new.enabled is distinct from old.enabled then
    perform public.log_audit('config.module_switched', 'module', new.key,
      jsonb_build_object('enabled', new.enabled));
  end if;
  return new;
end $$;
drop trigger if exists trg_audit_module_switch on public.module_switches;
create trigger trg_audit_module_switch
  after insert or update on public.module_switches
  for each row execute function public.audit_module_switch();

-- La clave, nunca el valor: algunas (plantillas, tramos) no son sensibles,
-- pero la regla es una sola.
create or replace function public.audit_app_setting()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'INSERT' or new.value is distinct from old.value then
    perform public.log_audit('config.setting_changed', 'app_setting', new.key, '{}'::jsonb);
  end if;
  return new;
end $$;
drop trigger if exists trg_audit_app_setting on public.app_settings;
create trigger trg_audit_app_setting
  after insert or update on public.app_settings
  for each row execute function public.audit_app_setting();

create or replace function public.audit_business_change()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.log_audit(
    case tg_table_name
      when 'business_profile' then 'config.business_updated'
      else 'config.payment_updated'
    end,
    tg_table_name, null, '{}'::jsonb);
  return null;
end $$;
drop trigger if exists trg_audit_business_profile on public.business_profile;
create trigger trg_audit_business_profile
  after update on public.business_profile
  for each statement execute function public.audit_business_change();
drop trigger if exists trg_audit_payment_settings on public.payment_settings;
create trigger trg_audit_payment_settings
  after insert or update on public.payment_settings
  for each statement execute function public.audit_business_change();

create or replace function public.audit_manual_retention()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.source = 'manual' then
    perform public.log_audit('data.anonymize_manual', 'retention_run', new.id::text, '{}'::jsonb);
  end if;
  return new;
end $$;
drop trigger if exists trg_audit_manual_retention on public.retention_runs;
create trigger trg_audit_manual_retention
  after insert on public.retention_runs
  for each row execute function public.audit_manual_retention();

-- ---------------------------------------------------------------------
-- 5) Plazo de 5 años (job mensual)
-- ---------------------------------------------------------------------
create or replace function public.purge_old_audit_log()
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  c_years constant int := 5;
  v_n int;
begin
  perform set_config('ojo.audit_purge', 'on', true);
  delete from public.audit_log
   where created_at < now() - make_interval(years => c_years);
  get diagnostics v_n = row_count;
  perform set_config('ojo.audit_purge', 'off', true);
  return v_n;
end $$;
revoke all on function public.purge_old_audit_log() from public, anon, authenticated;

select cron.schedule('audit-log-monthly', '20 8 1 * *', 'select public.purge_old_audit_log()');
