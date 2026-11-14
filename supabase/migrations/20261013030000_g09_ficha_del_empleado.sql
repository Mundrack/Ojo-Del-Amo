-- =====================================================================
-- G09 · Ficha del empleado (R24, R30; docs/21 G09, docs/25 §5.4 y §6.5).
--
-- Todo lo que RRHH sabe de cada persona desde su ingreso y que cambia algún
-- cálculo, en tres niveles con permisos distintos:
--   · employees: el registro que exige el Código del Trabajo (art. 42.7).
--     Lo ven quien tiene hr.view o los permisos de nómina;
--   · employee_payroll: sueldo, contrato, jornada, décimos, fondos de
--     reserva, IESS, SRI y los últimos 4 dígitos de la cuenta. Lo ven
--     payroll.review, payroll.approve y hr.manage;
--   · employee_sensitive: discapacidad, enfermedad catastrófica, la cuenta
--     completa y el «récord policial verificado» (solo sí/no, fecha y quién).
--     Nadie la lee por REST: read_employee_sensitive pide hr.sensitive y un
--     motivo, y deja huella en la bitácora.
-- Además:
--   · employee_dependents: las cargas, con las dos definiciones que pide la
--     ley (SRI y utilidades) calculadas, no tecleadas;
--   · branches.labor_region: la región laboral de cada sucursal (cambia el
--     décimo cuarto; Galápagos es «insular»);
--   · job_positions: los cargos, con «crear nueva opción» (R30);
--   · confidentiality_agreements: sin un acuerdo vigente (LOPDP art. 47.10)
--     el personal no lee fichas ni datos de clientes;
--   · employee_requests: el autoservicio pide correcciones, que se responden
--     en 15 días;
--   · el permiso nuevo hr.manage (llevar las fichas), para el rol RRHH.
-- Todo con module_rrhh, apagado por defecto. Nada de biometría.
-- Idempotente y no destructiva.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) Permiso nuevo y región laboral de la sucursal
-- ---------------------------------------------------------------------
insert into public.permissions (key, area, sort_order) values ('hr.manage', 'hr', 17)
on conflict (key) do nothing;
insert into public.role_permissions (role_id, permission_key)
select r.id, 'hr.manage' from public.roles r where r.system_key = 'hr'
on conflict do nothing;

alter table public.branches add column if not exists labor_region text not null default 'sierra'
  check (labor_region in ('sierra', 'amazonia', 'costa', 'insular'));
comment on column public.branches.labor_region is
  'Región laboral (G09): cambia el calendario del décimo cuarto; insular = Galápagos (IPCEG).';

-- El cantón de los feriados locales de la sucursal (por ejemplo «quito»):
-- con la región forma el ámbito de esos feriados (EC-sierra-quito, G11).
alter table public.branches add column if not exists holiday_canton text
  check (holiday_canton is null or holiday_canton ~ '^[a-z_]{2,40}$');

-- El ámbito de los parámetros legales para una sucursal (EC-sierra…).
create or replace function public.labor_scope(p_branch uuid)
returns text
language sql stable security definer
set search_path = public
as $$
  select 'EC-' || coalesce((select labor_region from public.branches where id = p_branch), 'sierra');
$$;
revoke all on function public.labor_scope(uuid) from public, anon, authenticated;

-- El ámbito de los feriados de una sucursal: la región y, si tiene, su
-- cantón (EC-sierra-quito); sin cantón, solo los nacionales.
create or replace function public.holiday_scope(p_branch uuid)
returns text
language sql stable security definer
set search_path = public
as $$
  select public.labor_scope(p_branch)
         || coalesce('-' || (select holiday_canton from public.branches where id = p_branch), '');
$$;
revoke all on function public.holiday_scope(uuid) from public, anon, authenticated;

create or replace function public.set_branch_labor_region(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_branch uuid := public.try_uuid(p->>'branch_id');
  v_region text := p->>'region';
  -- El cantón de los feriados locales es opcional: sin la clave no cambia;
  -- vacío, se quita.
  v_canton text := nullif(lower(btrim(coalesce(p->>'holiday_canton', ''))), '');
begin
  if not public.has_tenant_permission('hr.manage') then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo RRHH cambia la región laboral.');
  end if;
  if v_region not in ('sierra', 'amazonia', 'costa', 'insular') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Región laboral no válida.');
  end if;
  if v_canton is not null and v_canton !~ '^[a-z_]{2,40}$' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El cantón va en minúsculas y sin espacios (por ejemplo, quito).');
  end if;
  update public.branches set labor_region = v_region,
         holiday_canton = case when p ? 'holiday_canton' then v_canton else holiday_canton end
   where id = v_branch and tenant_id = public.current_tenant_id();
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa sucursal no existe.');
  end if;
  perform public.log_audit('hr.branch_region_set', 'branch', v_branch::text,
    jsonb_build_object('region', v_region) || case when p ? 'holiday_canton'
                                                   then jsonb_build_object('holiday_canton', v_canton) else '{}'::jsonb end);
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.set_branch_labor_region(jsonb) from public, anon;
grant execute on function public.set_branch_labor_region(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 2) Acuerdo de confidencialidad (LOPDP art. 47.10)
-- ---------------------------------------------------------------------
create table if not exists public.confidentiality_agreements (
  id          uuid primary key default gen_random_uuid(),
  tenant_id   uuid not null default public.current_tenant_id()
              references public.tenants(id) on delete cascade,
  user_id     uuid not null references auth.users(id) on delete cascade,
  version     text not null check (version ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'),
  accepted_at timestamptz not null default now(),
  unique (tenant_id, user_id, version)
);
alter table public.confidentiality_agreements enable row level security;
revoke all on public.confidentiality_agreements from anon;
revoke insert, update, delete, truncate on public.confidentiality_agreements from authenticated;
drop policy if exists confidentiality_agreements_read on public.confidentiality_agreements;
create policy confidentiality_agreements_read on public.confidentiality_agreements for select to authenticated
  using (user_id = (select auth.uid()) or (select public.is_admin()));

insert into public.app_settings (key, value) values ('confidentiality_version', '"2026-10-13"'::jsonb)
on conflict (key) do nothing;

-- El dueño es el responsable del tratamiento: no firma consigo mismo.
create or replace function public.has_confidentiality()
returns boolean
language sql stable security definer
set search_path = public
as $$
  select public.is_admin() or exists (
    select 1 from public.confidentiality_agreements c
     where c.user_id = auth.uid() and c.tenant_id = public.current_tenant_id()
       and c.version = (select value #>> '{}' from public.app_settings where key = 'confidentiality_version'));
$$;
revoke all on function public.has_confidentiality() from public, anon;
grant execute on function public.has_confidentiality() to authenticated;

create or replace function public.accept_confidentiality()
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare v_version text := (select value #>> '{}' from public.app_settings where key = 'confidentiality_version');
begin
  if auth.uid() is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Inicia sesión.');
  end if;
  insert into public.confidentiality_agreements (user_id, version) values (auth.uid(), v_version)
  on conflict do nothing;
  perform public.log_audit('hr.confidentiality_accepted', 'profile', auth.uid()::text,
    jsonb_build_object('version', v_version));
  return jsonb_build_object('ok', true, 'version', v_version);
end $$;
revoke all on function public.accept_confidentiality() from public, anon;
grant execute on function public.accept_confidentiality() to authenticated;

-- ---------------------------------------------------------------------
-- 3) Cargos (catálogo del negocio, «crear nueva opción»)
-- ---------------------------------------------------------------------
create table if not exists public.job_positions (
  id             uuid primary key default gen_random_uuid(),
  tenant_id      uuid not null default public.current_tenant_id()
                 references public.tenants(id) on delete cascade,
  name           text not null check (char_length(btrim(name)) between 2 and 80),
  -- El código de la ocupación del ministerio (13 dígitos; mdt-7).
  sectoral_code  text check (sectoral_code is null or sectoral_code ~ '^[0-9]{13}$'),
  trusted        boolean not null default false,
  created_at     timestamptz not null default now()
);
create unique index if not exists job_positions_name_uidx on public.job_positions (tenant_id, lower(name));

-- ---------------------------------------------------------------------
-- 4) Los tres niveles de la ficha
-- ---------------------------------------------------------------------
create table if not exists public.employees (
  id              uuid primary key default gen_random_uuid(),
  tenant_id       uuid not null default public.current_tenant_id()
                  references public.tenants(id) on delete cascade,
  branch_id       uuid not null references public.branches(id) on delete restrict,
  user_id         uuid references auth.users(id) on delete set null,
  first_names     text not null check (char_length(btrim(first_names)) between 2 and 100),
  last_names      text not null check (char_length(btrim(last_names)) between 2 and 100),
  id_type         text not null default 'cedula' check (id_type in ('cedula', 'pasaporte')),
  id_number       text not null check (char_length(id_number) between 5 and 20),
  birth_date      date not null,
  origin          text check (origin is null or char_length(origin) <= 100),
  marital_status  text check (marital_status in ('soltero', 'casado', 'divorciado', 'viudo', 'union_de_hecho')),
  position_id     uuid references public.job_positions(id) on delete set null,
  hired_on        date not null,
  terminated_on   date,
  address         text check (address is null or char_length(address) <= 300),
  email           text check (email is null or email ~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'),
  phone           text check (phone is null or phone ~ '^[0-9+ ]{7,20}$'),
  status          text not null default 'active' check (status in ('active', 'terminated')),
  -- La ficha se conserva mientras dure la relación y 5 años después (docs/25 §5.1).
  retention_until date,
  created_by      uuid,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  constraint employees_dates check (terminated_on is null or terminated_on >= hired_on)
);
-- El género (G14b: lo pide el CSV de Salarios en Línea del ministerio).
alter table public.employees add column if not exists gender text check (gender is null or gender in ('M', 'F'));
create unique index if not exists employees_id_number_uidx on public.employees (tenant_id, id_type, id_number);
create unique index if not exists employees_user_uidx on public.employees (user_id) where user_id is not null;
create index if not exists employees_branch_idx on public.employees (branch_id);

-- Los cambios de sucursal con fecha (revisión de G14a, critic-1): hasta qué
-- día estuvo cada persona en cada sucursal, con el RUC y la región que esa
-- sucursal tenía entonces. La vigente es la de la ficha. El calendario de
-- obligaciones (G14a) decide con esto y con los roles quién tuvo personal
-- en un mes pasado, no con la ficha de hoy. Solo por RPC (sin policies): la
-- escriben save_employee y el cambio de RUC o de región de una sucursal.
create table if not exists public.employee_branch_history (
  id              uuid primary key default gen_random_uuid(),
  tenant_id       uuid not null default public.current_tenant_id()
                  references public.tenants(id) on delete cascade,
  employee_id     uuid not null references public.employees(id) on delete cascade,
  branch_id       uuid not null references public.branches(id) on delete restrict,
  legal_entity_id uuid not null references public.legal_entities(id) on delete restrict,
  labor_region    text not null check (labor_region in ('sierra', 'amazonia', 'costa', 'insular')),
  valid_until     date not null,
  recorded_at     timestamptz not null default now(),
  recorded_by     uuid,
  unique (employee_id, valid_until)
);
alter table public.employee_branch_history enable row level security;
revoke all on public.employee_branch_history from anon, authenticated;

-- La sucursal y el RUC de una persona en una fecha: el tramo de la historia
-- que la contiene; sin cambios después de esa fecha, la ficha. Los usan la
-- nómina (G12: el rol de un mes es de la sucursal de ese mes), la
-- liquidación (G13) y el calendario (G14a).
create or replace function public.employee_branch_on(p_employee uuid, p_on date)
returns uuid
language sql stable security definer
set search_path = public
as $$
  select coalesce(
    (select h.branch_id from public.employee_branch_history h
      where h.employee_id = p_employee and h.valid_until >= p_on order by h.valid_until limit 1),
    (select e.branch_id from public.employees e where e.id = p_employee));
$$;
revoke all on function public.employee_branch_on(uuid, date) from public, anon, authenticated;

create or replace function public.employee_entity_on(p_employee uuid, p_on date)
returns uuid
language sql stable security definer
set search_path = public
as $$
  select coalesce(
    (select h.legal_entity_id from public.employee_branch_history h
      where h.employee_id = p_employee and h.valid_until >= p_on order by h.valid_until limit 1),
    (select b.legal_entity_id from public.employees e join public.branches b on b.id = e.branch_id
      where e.id = p_employee));
$$;
revoke all on function public.employee_entity_on(uuid, date) from public, anon, authenticated;

-- Los cambios de RUC o de región de cada sucursal (con la fecha): un
-- traslado con fecha anterior a uno de ellos no se acepta (hist-14).
create table if not exists public.branch_assignment_changes (
  id              uuid primary key default gen_random_uuid(),
  tenant_id       uuid not null default public.current_tenant_id()
                  references public.tenants(id) on delete cascade,
  branch_id       uuid not null references public.branches(id) on delete cascade,
  changed_on      date not null,
  legal_entity_id uuid not null references public.legal_entities(id) on delete restrict,
  labor_region    text not null check (labor_region in ('sierra', 'amazonia', 'costa', 'insular')),
  recorded_by     uuid
);
create index if not exists branch_assignment_changes_idx on public.branch_assignment_changes (branch_id, changed_on);
alter table public.branch_assignment_changes enable row level security;
revoke all on public.branch_assignment_changes from anon, authenticated;

-- Si una sucursal pasa a otro RUC o cambia de región, quien trabajó en ella
-- estuvo hasta ayer con lo anterior: el calendario no rehace el pasado
-- (tampoco el de quien ya salió).
create or replace function public.branch_assignment_history_trigger()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  if new.legal_entity_id is distinct from old.legal_entity_id or new.labor_region is distinct from old.labor_region then
    insert into public.employee_branch_history (tenant_id, employee_id, branch_id, legal_entity_id, labor_region,
                                                valid_until, recorded_by)
    select e.tenant_id, e.id, old.id, old.legal_entity_id, old.labor_region,
           (now() at time zone 'America/Guayaquil')::date - 1, auth.uid()
      from public.employees e
     where e.branch_id = old.id
       and not exists (select 1 from public.employee_branch_history h
                        where h.employee_id = e.id and h.valid_until >= (now() at time zone 'America/Guayaquil')::date - 1)
    on conflict (employee_id, valid_until) do nothing;
    insert into public.branch_assignment_changes (tenant_id, branch_id, changed_on, legal_entity_id, labor_region,
                                                  recorded_by)
    values (old.tenant_id, old.id, (now() at time zone 'America/Guayaquil')::date, old.legal_entity_id,
            old.labor_region, auth.uid());
  end if;
  return null;
end $$;
revoke all on function public.branch_assignment_history_trigger() from public, anon, authenticated;
drop trigger if exists trg_branch_assignment_history on public.branches;
create trigger trg_branch_assignment_history
  after update of legal_entity_id, labor_region on public.branches
  for each row execute function public.branch_assignment_history_trigger();

create table if not exists public.employee_payroll (
  employee_id          uuid primary key references public.employees(id) on delete cascade,
  tenant_id            uuid not null default public.current_tenant_id()
                       references public.tenants(id) on delete cascade,
  base_salary          numeric(12,2) not null check (base_salary > 0 and base_salary <= 100000),
  contract_type        text not null default 'indefinido'
                       check (contract_type in ('indefinido', 'eventual', 'ocasional', 'temporada', 'juvenil')),
  hours_per_week       numeric(5,2) not null default 40 check (hours_per_week > 0 and hours_per_week <= 40),
  efficient_schedule   boolean not null default false,
  d13_mode             text not null default 'monthly' check (d13_mode in ('monthly', 'accumulated')),
  d14_mode             text not null default 'monthly' check (d14_mode in ('monthly', 'accumulated')),
  decimos_request_on   date,
  reserve_fund_mode    text not null default 'monthly' check (reserve_fund_mode in ('monthly', 'accumulated')),
  iess_affiliated_on   date,
  mdt_registered_on    date,
  trusted_position     boolean not null default false,
  service_charge       boolean not null default true,
  bank_name            text check (bank_name is null or char_length(bank_name) <= 80),
  bank_account_last4   text check (bank_account_last4 is null or bank_account_last4 ~ '^[0-9]{4}$'),
  -- Desde cuándo rige el sueldo de la ficha (G14a: el aviso al IESS).
  salary_since         date,
  -- Impuesto a la renta: la proyección anual de gastos personales y otros ingresos.
  ir_personal_expenses numeric(12,2) not null default 0 check (ir_personal_expenses >= 0),
  ir_other_income      numeric(12,2) not null default 0 check (ir_other_income >= 0),
  updated_at           timestamptz not null default now()
);

-- Impuesto a la renta con otros empleadores (formulario 107 del anterior o
-- el que paga más, docs/25 §5.4): lo que ya le retuvieron este año y quién
-- es el agente de retención.
alter table public.employee_payroll
  add column if not exists ir_other_withheld numeric(12,2) not null default 0 check (ir_other_withheld >= 0);
alter table public.employee_payroll
  add column if not exists ir_withholding_agent boolean not null default true;
-- El aporte personal al IESS que hizo con esos otros empleadores: la base
-- del IR es lo ganado menos ese aporte (formulario 107).
alter table public.employee_payroll
  add column if not exists ir_other_iess numeric(12,2) not null default 0 check (ir_other_iess >= 0);
-- El año de esos datos del IR (proyección de gastos personales y formulario
-- 107 de otros empleadores): la nómina de otro año no los usa.
alter table public.employee_payroll
  add column if not exists ir_year int check (ir_year is null or ir_year between 2016 and 2100);

alter table public.employee_payroll add column if not exists salary_since date;

create table if not exists public.employee_sensitive (
  employee_id               uuid primary key references public.employees(id) on delete cascade,
  tenant_id                 uuid not null default public.current_tenant_id()
                            references public.tenants(id) on delete cascade,
  disability                boolean not null default false,
  disability_pct            numeric(5,2) check (disability_pct is null or disability_pct between 0 and 100),
  disability_substitute     boolean not null default false,
  catastrophic_illness      boolean not null default false,
  bank_account              text check (bank_account is null or bank_account ~ '^[0-9]{6,20}$'),
  police_record_verified    boolean not null default false,
  police_record_verified_on date,
  police_record_verified_by uuid,
  updated_at                timestamptz not null default now()
);
-- G14b: la identificación de la persona con discapacidad a quien sustituye
-- (el anexo RDEP la pide con el tipo 03). Dato de un tercero: aquí, sin REST.
alter table public.employee_sensitive add column if not exists substituted_id_type text
  check (substituted_id_type is null or substituted_id_type in ('cedula', 'pasaporte'));
alter table public.employee_sensitive add column if not exists substituted_id text
  check (substituted_id is null or substituted_id ~ '^[0-9A-Za-z]{5,13}$');

create table if not exists public.employee_dependents (
  id           uuid primary key default gen_random_uuid(),
  tenant_id    uuid not null default public.current_tenant_id()
               references public.tenants(id) on delete cascade,
  employee_id  uuid not null references public.employees(id) on delete cascade,
  relationship text not null check (relationship in ('conyuge', 'conviviente', 'hijo', 'padre', 'madre')),
  birth_date   date,
  disability   boolean not null default false,
  created_at   timestamptz not null default now()
);
create index if not exists employee_dependents_employee_idx on public.employee_dependents (employee_id);

create table if not exists public.employee_requests (
  id          uuid primary key default gen_random_uuid(),
  tenant_id   uuid not null default public.current_tenant_id()
              references public.tenants(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  kind        text not null check (kind in ('correction', 'copy')),
  detail      text not null check (char_length(btrim(detail)) between 5 and 1000),
  due_on      date not null,
  answered_at timestamptz,
  answered_by uuid,
  answer      text check (answer is null or char_length(answer) <= 1000),
  created_at  timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- 5) RLS por nivel (y nada sin el acuerdo de confidencialidad)
-- ---------------------------------------------------------------------
do $$
declare t text;
begin
  foreach t in array array['job_positions', 'employees', 'employee_payroll', 'employee_sensitive',
                           'employee_dependents', 'employee_requests'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('revoke insert, update, delete, truncate on public.%I from authenticated', t);
  end loop;
end $$;
-- El tercer nivel no se lee por REST: solo read_employee_sensitive, con huella.
revoke select on public.employee_sensitive from authenticated;

drop policy if exists job_positions_read on public.job_positions;
create policy job_positions_read on public.job_positions for select to authenticated
  using (tenant_id = public.current_tenant_id());

drop policy if exists employees_read on public.employees;
create policy employees_read on public.employees for select to authenticated
  using (tenant_id = public.current_tenant_id()
         and (user_id = (select auth.uid())
              or ((select public.has_confidentiality())
                  and (public.has_permission('hr.view', branch_id) or (select public.has_tenant_permission('payroll.review'))
                       or (select public.has_tenant_permission('payroll.approve'))))));

drop policy if exists employee_payroll_read on public.employee_payroll;
create policy employee_payroll_read on public.employee_payroll for select to authenticated
  using (tenant_id = public.current_tenant_id()
         and (exists (select 1 from public.employees e where e.id = employee_id and e.user_id = (select auth.uid()))
              or ((select public.has_confidentiality())
                  and ((select public.has_tenant_permission('payroll.review')) or (select public.has_tenant_permission('payroll.approve'))
                       or (select public.has_tenant_permission('hr.manage'))))));

drop policy if exists employee_dependents_read on public.employee_dependents;
create policy employee_dependents_read on public.employee_dependents for select to authenticated
  using (tenant_id = public.current_tenant_id()
         and (exists (select 1 from public.employees e where e.id = employee_id and e.user_id = (select auth.uid()))
              or ((select public.has_confidentiality())
                  and ((select public.has_tenant_permission('hr.manage')) or (select public.has_tenant_permission('payroll.review'))
                       or (select public.has_tenant_permission('payroll.approve'))))));

drop policy if exists employee_requests_read on public.employee_requests;
create policy employee_requests_read on public.employee_requests for select to authenticated
  using (tenant_id = public.current_tenant_id()
         and (exists (select 1 from public.employees e where e.id = employee_id and e.user_id = (select auth.uid()))
              or ((select public.has_confidentiality()) and (select public.has_tenant_permission('hr.manage')))));

-- ---------------------------------------------------------------------
-- 6) Las reglas que cambian los cálculos
-- ---------------------------------------------------------------------
-- Años cumplidos a una fecha.
create or replace function public.age_on(p_birth date, p_on date)
returns int
language sql immutable
set search_path = ''
as $$
  select extract(year from age(p_on, p_birth))::int;
$$;
revoke all on function public.age_on(date, date) from public, anon, authenticated;

-- Las cargas de una persona para cada fin (calculadas, no tecleadas):
--   · utilidades (5 %): cónyuge o conviviente, hijos menores de 18 e hijos
--     con discapacidad; los padres no cuentan (MDT-2023-140, art. 16);
--   · SRI (rebaja de gastos personales): padres, cónyuge e hijos hasta 21
--     años o con discapacidad.
create or replace function public.employee_dependents_count(p_employee uuid, p_purpose text, p_on date)
returns int
language sql stable security definer
set search_path = public
as $$
  select count(*)::int from public.employee_dependents d
   where d.employee_id = p_employee
     and case p_purpose
           -- Un hijo cuenta desde que nace (no uno nacido después de la fecha).
           when 'profit_share' then d.relationship in ('conyuge', 'conviviente')
                or (d.relationship = 'hijo' and d.birth_date <= p_on
                    and (d.disability or public.age_on(d.birth_date, p_on) < 18))
           when 'sri' then d.relationship in ('conyuge', 'conviviente', 'padre', 'madre')
                or (d.relationship = 'hijo' and d.birth_date <= p_on
                    and (d.disability or public.age_on(d.birth_date, p_on) <= 21))
           else false end;
$$;
revoke all on function public.employee_dependents_count(uuid, text, date) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 7) Escribir la ficha (hr.manage)
-- ---------------------------------------------------------------------
create or replace function public.rrhh_guard(p_perm text)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
begin
  -- Primero el permiso: quien no es del personal recibe siempre «forbidden»,
  -- esté o no encendido el módulo.
  if not public.has_tenant_permission(p_perm) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No tienes permiso para esto en RRHH.');
  end if;
  if not public.is_module_enabled('module_rrhh') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'El módulo de RRHH está apagado (Configuración → Módulos).');
  end if;
  if not public.has_confidentiality() then
    return jsonb_build_object('ok', false, 'error', 'confidentiality_required',
      'message', 'Primero acepta el acuerdo de confidencialidad (LOPDP art. 47.10).');
  end if;
  return null;
end $$;
revoke all on function public.rrhh_guard(text) from public, anon, authenticated;

create or replace function public.save_job_position(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.rrhh_guard('hr.manage');
  v_id    uuid := public.try_uuid(p->>'id');
  v_name  text := btrim(coalesce(p->>'name', ''));
  v_code  text := nullif(btrim(coalesce(p->>'sectoral_code', '')), '');
  v_old   public.job_positions%rowtype;
begin
  if v_guard is not null then return v_guard; end if;
  if v_code is not null and v_code !~ '^[0-9]{13}$' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El código sectorial del ministerio tiene 13 dígitos.');
  end if;
  -- El código de un cargo que ya existe (desde el panel, mdt-7).
  if v_id is not null then
    select * into v_old from public.job_positions where id = v_id and tenant_id = public.current_tenant_id();
    if v_old.id is null then
      return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese cargo no existe.');
    end if;
    update public.job_positions set sectoral_code = v_code where id = v_id;
    perform public.log_audit('hr.job_position_saved', 'job_position', v_id::text,
      jsonb_build_object('sectoral_code_from', v_old.sectoral_code, 'sectoral_code_to', v_code));
    return jsonb_build_object('ok', true, 'id', v_id);
  end if;
  if char_length(v_name) not between 2 and 80 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El cargo va de 2 a 80 caracteres.');
  end if;
  -- «Crear nueva opción» con un nombre que ya existe no le borra el código.
  insert into public.job_positions (name, sectoral_code, trusted)
  values (v_name, v_code, coalesce((p->>'trusted')::boolean, false))
  on conflict (tenant_id, (lower(name))) do update
     set sectoral_code = coalesce(excluded.sectoral_code, public.job_positions.sectoral_code)
  returning id into v_id;
  perform public.log_audit('hr.job_position_saved', 'job_position', v_id::text,
    jsonb_build_object('name', v_name, 'sectoral_code', v_code));
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.save_job_position(jsonb) from public, anon;
grant execute on function public.save_job_position(jsonb) to authenticated;

-- Alta o edición de una ficha (niveles 1 y 2) con las validaciones de la ley.
-- Las cédulas conocidas de quien está en sesión: la de su cuenta del
-- personal (G04) y la de su perfil (una cuenta asignada por correo en G03
-- no tiene ficha del personal).
create or replace function public.my_known_cedulas()
returns text[]
language sql stable security definer
set search_path = public
as $$
  select coalesce(array_agg(distinct c) filter (where c is not null), '{}'::text[])
    from (select sm.cedula as c from public.staff_members sm
           where sm.user_id = auth.uid() and sm.tenant_id = public.current_tenant_id()
          union all
          select pr.cedula from public.profiles pr where pr.id = auth.uid()) x;
$$;
revoke all on function public.my_known_cedulas() from public, anon, authenticated;

-- ¿Es una cédula de quien está en sesión? (una ficha propia sin ligar
-- también es propia).
create or replace function public.is_own_id_number(p_id_number text)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select p_id_number = any (public.my_known_cedulas());
$$;
revoke all on function public.is_own_id_number(text) from public, anon, authenticated;

-- ¿Es la ficha de quien está en sesión? Lo que mueve su propio pago (la
-- ficha, las cargas, los datos sensibles, las marcaciones a mano, las
-- novedades, los ajustes y la salida) lo registra otra persona de RRHH o el
-- dueño (segregación de funciones, D35). Sin ninguna cédula conocida no se
-- puede saber cuál es la suya: se niega todo (falla cerrada).
create or replace function public.is_own_employee(p_employee uuid)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select not public.is_admin()
     and (cardinality(public.my_known_cedulas()) = 0
          or exists (select 1 from public.employees e
                      where e.id = p_employee
                        and (e.user_id = auth.uid() or public.is_own_id_number(e.id_number))));
$$;
revoke all on function public.is_own_employee(uuid) from public, anon, authenticated;

create or replace function public.own_employee_refusal()
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select jsonb_build_object('ok', false, 'error', 'forbidden',
    'message', case when not public.is_admin() and cardinality(public.my_known_cedulas()) = 0
                    then 'Registra tu cédula en tu cuenta del personal: sin ella no se sabe qué ficha es la tuya (D35).'
                    else 'Lo que mueve tu propio pago lo registra otra persona de RRHH o el dueño.' end);
$$;
revoke all on function public.own_employee_refusal() from public, anon, authenticated;

create or replace function public.save_employee(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard    jsonb := public.rrhh_guard('hr.manage');
  v_id       uuid := public.try_uuid(p->>'id');
  v_branch   uuid := public.try_uuid(p->>'branch_id');
  v_birth    date := public.try_date(p->>'birth_date');
  v_hired    date := public.try_date(p->>'hired_on');
  v_id_type  text := coalesce(p->>'id_type', 'cedula');
  v_id_num   text := regexp_replace(coalesce(p->>'id_number', ''), '\s', '', 'g');
  v_salary   numeric := public.try_numeric(p->>'base_salary');
  v_hours    numeric := coalesce(public.try_numeric(p->>'hours_per_week'), 40);
  v_account  text := nullif(regexp_replace(coalesce(p->>'bank_account', ''), '\D', '', 'g'), '');
  v_age      int;
  v_age_now  int;
  v_min      numeric;
  v_warnings jsonb := '[]'::jsonb;
  v_today    date := (now() at time zone 'America/Guayaquil')::date;
  v_user     uuid := public.try_uuid(p->>'user_id');
  v_old      public.employees%rowtype;
  v_d13      text := coalesce(p->>'d13_mode', 'monthly');
  v_d14      text := coalesce(p->>'d14_mode', 'monthly');
  v_request  date := public.try_date(p->>'decimos_request_on');
  v_old_pay  public.employee_payroll%rowtype;
  v_salary_since date;
  v_branch_since date;
  v_branch_floor date;
  v_branch_prev  date;
  v_last_exit    date;
  v_move_entity  boolean;
begin
  if v_guard is not null then return v_guard; end if;
  if v_id is not null then
    select * into v_old from public.employees where id = v_id and tenant_id = public.current_tenant_id();
    select * into v_old_pay from public.employee_payroll where employee_id = v_old.id;
  end if;
  -- La propia ficha (con su sueldo y su IR) la cambia otra persona de RRHH
  -- o el dueño, nunca la misma persona.
  if public.is_own_employee(v_old.id) then
    return public.own_employee_refusal();
  end if;
  if not exists (select 1 from public.branches where id = v_branch and tenant_id = public.current_tenant_id()) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige la sucursal.');
  end if;
  if v_birth is null or v_hired is null or v_salary is null
     or char_length(btrim(coalesce(p->>'first_names', ''))) < 2 or char_length(btrim(coalesce(p->>'last_names', ''))) < 2 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Faltan nombres, fecha de nacimiento, fecha de ingreso o sueldo.');
  end if;
  if v_id_type = 'cedula' and not public.is_valid_cedula(v_id_num) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'La cédula no es válida.');
  end if;
  if v_id_type = 'pasaporte' and v_id_num !~ '^[A-Za-z0-9]{5,20}$' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El pasaporte no es válido.');
  end if;
  -- Una ficha (nueva o editada) con la cédula de la propia cuenta también es
  -- propia: nadie pone su cédula en una ficha para cambiar su sueldo.
  if not public.is_admin() and public.is_own_id_number(v_id_num) then
    return public.own_employee_refusal();
  end if;
  -- Lo que la tabla exige, con un mensaje claro (no un error de la base).
  if v_hours <= 0 or v_hours > public.legal_num('weekly_hours', v_today) or v_salary <= 0 or v_salary > 100000
     or coalesce(public.try_numeric(p->>'ir_personal_expenses'), 0) < 0
     or coalesce(public.try_numeric(p->>'ir_other_income'), 0) < 0
     or coalesce(public.try_numeric(p->>'ir_other_iess'), 0) < 0
     or coalesce(public.try_numeric(p->>'ir_other_withheld'), 0) < 0 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('Revisa las horas (más de 0 y hasta %s a la semana), el sueldo y los valores del IR (sin negativos).',
                        trim_scale(public.legal_num('weekly_hours', v_today))));
  end if;
  if nullif(btrim(coalesce(p->>'phone', '')), '') !~ '^[0-9+ ]{7,20}$' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El teléfono lleva solo números, espacios y «+» (de 7 a 20).');
  end if;
  if char_length(coalesce(p->>'address', '')) > 300 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'La dirección va hasta 300 caracteres.');
  end if;
  if nullif(lower(btrim(coalesce(p->>'email', ''))), '') !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El correo no es válido.');
  end if;
  -- Edad (Código de la Niñez y Adolescencia): por debajo de la edad mínima
  -- no; los adolescentes, con jornada reducida. Las edades salen de G07.
  v_age := public.age_on(v_birth, v_hired);
  if v_age < public.legal_num('min_work_age', v_hired) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('No se puede contratar a menores de %s años.', trim_scale(public.legal_num('min_work_age', v_hired))));
  end if;
  -- La jornada de un adolescente se mira con su edad de hoy (o al ingresar,
  -- si es futuro): al cumplir la mayoría de edad puede trabajar la semana
  -- completa.
  v_age_now := public.age_on(v_birth, greatest(v_hired, v_today));
  if coalesce(p->>'contract_type', 'indefinido') = 'juvenil'
     and v_age not between public.legal_num('juvenile_contract_min_age', v_hired)
                       and public.legal_num('juvenile_contract_max_age', v_hired) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('El contrato juvenil es de %s a %s años al ingresar.',
                        trim_scale(public.legal_num('juvenile_contract_min_age', v_hired)),
                        trim_scale(public.legal_num('juvenile_contract_max_age', v_hired))));
  end if;
  if v_age_now < public.legal_num('adult_age', v_today) and v_hours > public.legal_num('minor_max_weekly_hours', v_hired) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('Un adolescente trabaja como máximo %s horas a la semana.', public.legal_num('minor_max_weekly_hours', v_hired)));
  end if;
  -- El sueldo no baja del SBU proporcional a la jornada, con el SBU que rige
  -- hoy (o al ingreso, si es futuro): al subir el SBU en enero, las fichas
  -- se actualizan.
  v_min := round(public.legal_num('sbu', greatest(v_hired, v_today)) * v_hours
                 / public.legal_num('weekly_hours', greatest(v_hired, v_today)), 2);
  if v_salary < v_min then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('El sueldo no puede ser menor que %s (SBU proporcional a %s horas).', v_min, v_hours));
  end if;
  -- Ligar una cuenta del panel: nadie se liga a sí mismo una ficha (vería
  -- los roles de otra persona) y cambiar una cuenta ya ligada es de quien
  -- administra el personal (G04). Queda en la bitácora (abajo).
  if v_user is not null and v_user = auth.uid() and v_user is distinct from v_old.user_id
     and not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Nadie liga su propia cuenta a una ficha.');
  end if;
  if v_old.user_id is not null and v_user is distinct from v_old.user_id
     and not (public.is_admin() or public.has_tenant_permission('staff.manage')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Cambiar la cuenta ligada a una ficha lo hace quien administra el personal.');
  end if;
  -- Los décimos se acumulan solo con el pedido escrito de la persona.
  if (v_d13 = 'accumulated' or v_d14 = 'accumulated') and v_request is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Para acumular los décimos hace falta la fecha del pedido escrito de la persona.');
  end if;
  -- Una fecha de ingreso que cae en un mes con la nómina ya revisada o cerrada.
  if v_old.id is not null and v_old.hired_on <> v_hired
     and public.payroll_period_locked(least(v_old.hired_on, v_hired), greatest(v_old.hired_on, v_hired)) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La nueva fecha de ingreso cae en un mes con la nómina ya revisada o cerrada: devuélvela primero.');
  end if;
  -- La cuenta del panel que se liga debe ser del personal de este negocio.
  if public.try_uuid(p->>'user_id') is not null
     and not exists (select 1 from public.staff_members s
                      where s.user_id = public.try_uuid(p->>'user_id') and s.tenant_id = public.current_tenant_id())
     and not exists (select 1 from public.staff_roles r
                      where r.user_id = public.try_uuid(p->>'user_id') and r.tenant_id = public.current_tenant_id()) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Esa cuenta no es del personal de este negocio.');
  end if;
  if v_account is not null and v_account !~ '^[0-9]{6,20}$' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'La cuenta bancaria tiene de 6 a 20 dígitos.');
  end if;
  v_salary_since := case when v_old_pay.employee_id is null then v_hired
                         else coalesce(public.try_date(p->>'salary_since'), v_today) end;
  if v_old_pay.employee_id is not null and nullif(p->>'salary_since', '') is not null
     and (public.try_date(p->>'salary_since') is null or public.try_date(p->>'salary_since') < v_hired
          or public.try_date(p->>'salary_since') > v_today + 366) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'La fecha desde la que rige el sueldo va desde el ingreso y hasta un año adelante.');
  end if;
  -- Un ingreso nuevo no cae dentro de un contrato anterior (hist-15).
  if v_old.id is not null then
    select max(t.terminated_on) into v_last_exit from public.employee_terminations t
     where t.employee_id = v_old.id and t.status <> 'cancelled' and t.terminated_on < coalesce(v_old.terminated_on, 'infinity'::date);
    if v_hired <= v_last_exit then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'La fecha del nuevo ingreso va después de la salida anterior.');
    end if;
  end if;
  if nullif(p->>'branch_since', '') is not null and public.try_date(p->>'branch_since') is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'La fecha del cambio de sucursal no es válida.');
  end if;
  -- Cambiar de sucursal: desde cuándo (vacío: hoy). La sucursal anterior
  -- queda en la historia hasta el día antes; con la fecha de ingreso es una
  -- corrección (la nueva vale para todo el contrato; también para quien
  -- todavía no ingresa, hist-13). Revisión de G14a, critic-1: el calendario
  -- mira esta historia, no la ficha de hoy.
  if v_old.id is not null and v_branch is distinct from v_old.branch_id then
    v_branch_since := coalesce(public.try_date(p->>'branch_since'),
                               case when v_hired > v_today then v_hired else v_today end);
    if v_branch_since < v_hired or (v_branch_since > v_today and v_branch_since <> v_hired) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'La fecha del cambio de sucursal va desde el ingreso hasta hoy.');
    end if;
    select max(h.valid_until) into v_branch_floor from public.employee_branch_history h where h.employee_id = v_old.id;
    if v_branch_since <= v_branch_floor then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', format('Ya hay un cambio de sucursal registrado hasta el %s: elige una fecha posterior.',
                          to_char(v_branch_floor, 'DD/MM/YYYY')));
    end if;
    -- Los meses con la nómina revisada o cerrada ya los pagó la sucursal de
    -- entonces: el traslado no va antes (los roles mandan, D39; critic-1).
    if v_branch_since <= v_today and public.payroll_period_locked(v_branch_since, v_today) then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'El cambio de sucursal cae en un mes con la nómina ya revisada o cerrada: elige una fecha posterior o devuélvela primero.');
    end if;
    -- Un traslado a otro RUC rige desde el día 1 de un mes: la nómina no
    -- parte un mes entre dos empleadores (revisión de G14b, hist-1).
    v_move_entity := (select b.legal_entity_id from public.branches b where b.id = v_branch)
                     is distinct from public.employee_entity_on(v_old.id, v_branch_since - 1);
    if v_move_entity and v_branch_since > v_hired and extract(day from v_branch_since) <> 1 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Un traslado a otra empresa (otro RUC) rige desde el día 1 de un mes: la nómina no parte un mes entre dos empleadores.');
    end if;
    -- La sucursal nueva no cambió de RUC ni de región después de esa fecha (hist-14).
    if v_branch_since > v_hired and exists (select 1 from public.branch_assignment_changes c
                                             where c.branch_id = v_branch and c.changed_on > v_branch_since) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Esa sucursal cambió de RUC o de región después de esa fecha: registra el traslado desde ese cambio.');
    end if;
  elsif v_old.id is not null and nullif(p->>'branch_since', '') is not null then
    -- Misma sucursal con fecha: corrige la fecha del último cambio (hist-9).
    select max(h.valid_until) into v_branch_floor from public.employee_branch_history h
     where h.employee_id = v_old.id and h.valid_until >= v_old.hired_on - 1;
    select max(h.valid_until) into v_branch_prev from public.employee_branch_history h
     where h.employee_id = v_old.id and h.valid_until < v_branch_floor;
    v_branch_since := public.try_date(p->>'branch_since');
    if v_branch_floor is null then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'No hay un cambio de sucursal que corregir en este contrato.');
    end if;
    if v_branch_since - 1 = v_branch_floor then
      v_branch_since := null;
    elsif v_branch_since <= coalesce(v_branch_prev, v_hired - 1) or v_branch_since < v_hired
          or v_branch_since > v_today then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'La fecha corregida va después del cambio anterior, desde el ingreso y hasta hoy.');
    elsif public.payroll_period_locked(least(v_branch_since, v_branch_floor + 1),
                                       greatest(v_branch_since, v_branch_floor + 1)) then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'La fecha corregida mueve meses con la nómina ya revisada o cerrada: devuélvela primero.');
    elsif (select b.legal_entity_id from public.branches b where b.id = v_branch)
            is distinct from (select h.legal_entity_id from public.employee_branch_history h
                               where h.employee_id = v_old.id and h.valid_until = v_branch_floor)
          and v_branch_since > v_hired and extract(day from v_branch_since) <> 1 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Un traslado a otra empresa (otro RUC) rige desde el día 1 de un mes: la nómina no parte un mes entre dos empleadores.');
    else
      update public.employee_branch_history set valid_until = v_branch_since - 1, recorded_at = now(),
             recorded_by = auth.uid()
       where employee_id = v_old.id and valid_until = v_branch_floor;
      perform public.log_audit('hr.branch_since_corrected', 'employee', v_old.id::text,
        jsonb_build_object('from', v_branch_floor + 1, 'to', v_branch_since));
      v_branch_since := null;
    end if;
  end if;
  if nullif(p->>'gender', '') is not null and p->>'gender' not in ('M', 'F') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El género es M o F (como lo pide el ministerio).');
  end if;

  if v_id is null then
    insert into public.employees (branch_id, user_id, first_names, last_names, id_type, id_number, birth_date,
      origin, marital_status, gender, position_id, hired_on, address, email, phone, created_by)
    values (v_branch, public.try_uuid(p->>'user_id'), btrim(p->>'first_names'), btrim(p->>'last_names'),
      v_id_type, v_id_num, v_birth, nullif(btrim(coalesce(p->>'origin', '')), ''), nullif(p->>'marital_status', ''),
      nullif(p->>'gender', ''),
      public.try_uuid(p->>'position_id'), v_hired, nullif(btrim(coalesce(p->>'address', '')), ''),
      nullif(lower(btrim(coalesce(p->>'email', ''))), ''), nullif(btrim(coalesce(p->>'phone', '')), ''), auth.uid())
    returning id into v_id;
  else
    -- La sucursal anterior, hasta el día antes del cambio.
    if v_branch_since is not null then
      insert into public.employee_branch_history (tenant_id, employee_id, branch_id, legal_entity_id, labor_region,
                                                  valid_until, recorded_by)
      select v_old.tenant_id, v_old.id, b.id, b.legal_entity_id, b.labor_region, v_branch_since - 1, auth.uid()
        from public.branches b where b.id = v_old.branch_id
      on conflict (employee_id, valid_until) do nothing;
    end if;
    update public.employees set branch_id = v_branch, user_id = public.try_uuid(p->>'user_id'),
      first_names = btrim(p->>'first_names'), last_names = btrim(p->>'last_names'), id_type = v_id_type,
      id_number = v_id_num, birth_date = v_birth, origin = nullif(btrim(coalesce(p->>'origin', '')), ''),
      marital_status = nullif(p->>'marital_status', ''), gender = nullif(p->>'gender', ''),
      position_id = public.try_uuid(p->>'position_id'),
      hired_on = v_hired, address = nullif(btrim(coalesce(p->>'address', '')), ''),
      email = nullif(lower(btrim(coalesce(p->>'email', ''))), ''), phone = nullif(btrim(coalesce(p->>'phone', '')), ''),
      updated_at = now()
     where id = v_id and tenant_id = public.current_tenant_id() and status = 'active';
    if not found then
      return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa ficha no existe o ya está cerrada.');
    end if;
  end if;

  insert into public.employee_payroll (employee_id, base_salary, contract_type, hours_per_week, efficient_schedule,
    d13_mode, d14_mode, decimos_request_on, reserve_fund_mode, iess_affiliated_on, mdt_registered_on,
    trusted_position, service_charge, bank_name, bank_account_last4, ir_personal_expenses, ir_other_income,
    ir_other_withheld, ir_withholding_agent, ir_other_iess, ir_year, salary_since)
  values (v_id, round(v_salary, 2), coalesce(p->>'contract_type', 'indefinido'), v_hours,
    coalesce((p->>'efficient_schedule')::boolean, false), v_d13,
    v_d14, v_request,
    coalesce(p->>'reserve_fund_mode', 'monthly'), public.try_date(p->>'iess_affiliated_on'),
    public.try_date(p->>'mdt_registered_on'), coalesce((p->>'trusted_position')::boolean, false),
    coalesce((p->>'service_charge')::boolean, true), nullif(btrim(coalesce(p->>'bank_name', '')), ''),
    case when v_account is not null then right(v_account, 4) end,
    coalesce(public.try_numeric(p->>'ir_personal_expenses'), 0), coalesce(public.try_numeric(p->>'ir_other_income'), 0),
    greatest(0, coalesce(public.try_numeric(p->>'ir_other_withheld'), 0)),
    coalesce((p->>'ir_withholding_agent')::boolean, true),
    greatest(0, coalesce(public.try_numeric(p->>'ir_other_iess'), 0)),
    -- El año de los datos del IR lo indica RRHH; sin él, se queda el que
    -- tenía (o el de hoy, en una ficha nueva): guardar otro dato no lo cambia.
    coalesce((case when (p->>'ir_year') ~ '^[0-9]{4}$' then (p->>'ir_year')::int end),
             v_old_pay.ir_year, extract(year from v_today)::int),
    -- Una ficha nueva: el sueldo rige desde el ingreso; uno que cambia,
    -- desde la fecha que dice RRHH (o hoy).
    v_salary_since)
  on conflict (employee_id) do update set
    base_salary = excluded.base_salary, contract_type = excluded.contract_type, hours_per_week = excluded.hours_per_week,
    efficient_schedule = excluded.efficient_schedule, d13_mode = excluded.d13_mode, d14_mode = excluded.d14_mode,
    decimos_request_on = excluded.decimos_request_on, reserve_fund_mode = excluded.reserve_fund_mode,
    iess_affiliated_on = excluded.iess_affiliated_on, mdt_registered_on = excluded.mdt_registered_on,
    trusted_position = excluded.trusted_position, service_charge = excluded.service_charge,
    bank_name = excluded.bank_name,
    bank_account_last4 = coalesce(excluded.bank_account_last4, public.employee_payroll.bank_account_last4),
    ir_personal_expenses = excluded.ir_personal_expenses, ir_other_income = excluded.ir_other_income,
    ir_other_withheld = excluded.ir_other_withheld, ir_withholding_agent = excluded.ir_withholding_agent,
    ir_other_iess = excluded.ir_other_iess, ir_year = excluded.ir_year,
    salary_since = case when public.employee_payroll.base_salary is distinct from excluded.base_salary
                        then excluded.salary_since else public.employee_payroll.salary_since end,
    updated_at = now();
  if v_account is not null then
    insert into public.employee_sensitive (employee_id, bank_account) values (v_id, v_account)
    on conflict (employee_id) do update set bank_account = excluded.bank_account, updated_at = now();
  end if;

  -- Avisos (no bloquean): cuotas de la ley que se cuentan sobre el total.
  if (select count(*) from public.employees where tenant_id = public.current_tenant_id() and status = 'active')
       >= public.legal_num('disability_quota_min_workers', v_today) then
    v_warnings := v_warnings || to_jsonb(format('Con %s o más trabajadores, el %s %% debe ser personas con discapacidad.',
      trim_scale(public.legal_num('disability_quota_min_workers', v_today)),
      trim_scale(public.legal_num('disability_quota_pct', v_today))));
  end if;
  if v_age_now < public.legal_num('adult_age', v_today) then
    v_warnings := v_warnings || to_jsonb('Adolescente: sin jornada nocturna, con jornada y vacaciones propias de su edad.'::text);
  end if;
  -- Una ficha nueva con ingreso en meses de nómina ya cerrada: lo de esos
  -- meses no pasó por el sistema.
  if v_old.id is null and public.payroll_period_locked(v_hired, v_today) then
    v_warnings := v_warnings || to_jsonb('La fecha de ingreso cae en meses con la nómina ya revisada o cerrada: si no se le pagó por fuera, regístralo como ajuste en la nómina siguiente.'::text);
  end if;
  -- Pasar de acumulados a mensuales no borra lo ya provisionado: se paga en
  -- el último mes del periodo (G12).
  if (v_old_pay.d13_mode = 'accumulated' and v_d13 = 'monthly')
     or (v_old_pay.d14_mode = 'accumulated' and v_d14 = 'monthly') then
    v_warnings := v_warnings || to_jsonb('Lo acumulado de los décimos hasta ahora se paga en el último mes de su periodo; desde ahora van en cada rol.'::text);
  end if;
  -- El pedido de acumular los décimos va del 1 al 15 de enero, o en los 15
  -- días desde el ingreso (aviso, no bloquea: puede ser de un año anterior).
  if v_request is not null
     and not (extract(month from v_request) = 1
              and extract(day from v_request) <= public.legal_num('decimos_request_days', v_request))
     and not (v_request between v_hired and v_hired + public.legal_num('decimos_request_days', v_hired)::int) then
    v_warnings := v_warnings || to_jsonb(format(
      'El pedido de acumular los décimos va en los primeros %s días de enero o en los %s días desde el ingreso.',
      trim_scale(public.legal_num('decimos_request_days', v_request)),
      trim_scale(public.legal_num('decimos_request_days', v_hired))));
  end if;
  -- La bitácora guarda el cambio de cuenta y el de sueldo, jornada o contrato.
  perform public.log_audit('hr.employee_saved', 'employee', v_id::text,
    case when v_user is distinct from v_old.user_id
         then jsonb_build_object('user_from', v_old.user_id, 'user_to', v_user) else '{}'::jsonb end
    || case when v_old_pay.employee_id is not null
                 and (v_old_pay.base_salary, v_old_pay.hours_per_week, v_old_pay.contract_type)
                     is distinct from (round(v_salary, 2), v_hours, coalesce(p->>'contract_type', 'indefinido'))
            then jsonb_build_object('salary_from', v_old_pay.base_salary, 'salary_to', round(v_salary, 2),
                                    'hours_from', v_old_pay.hours_per_week, 'hours_to', v_hours,
                                    'contract_from', v_old_pay.contract_type,
                                    'contract_to', coalesce(p->>'contract_type', 'indefinido'))
            else '{}'::jsonb end
    || case when v_branch_since is not null
            then jsonb_build_object('branch_from', v_old.branch_id, 'branch_to', v_branch, 'branch_since', v_branch_since)
            else '{}'::jsonb end);
  return jsonb_build_object('ok', true, 'id', v_id, 'warnings', v_warnings);
exception
  when unique_violation then
    return jsonb_build_object('ok', false, 'error', 'duplicate', 'message', 'Ya hay una ficha con esa identificación.');
  when check_violation then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Algún dato de la ficha no es válido: revisa los campos y vuelve a guardar.');
end $$;
revoke all on function public.save_employee(jsonb) from public, anon;
grant execute on function public.save_employee(jsonb) to authenticated;

-- Las cargas familiares de una persona (se reemplazan todas).
create or replace function public.save_employee_dependents(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.rrhh_guard('hr.manage');
  v_emp   uuid := public.try_uuid(p->>'employee_id');
  v_row   jsonb;
begin
  if v_guard is not null then return v_guard; end if;
  if not exists (select 1 from public.employees where id = v_emp and tenant_id = public.current_tenant_id()) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa ficha no existe.');
  end if;
  if public.is_own_employee(v_emp) then
    return public.own_employee_refusal();
  end if;
  if jsonb_typeof(p->'dependents') is distinct from 'array' or jsonb_array_length(p->'dependents') > 20 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Las cargas van en una lista (hasta 20).');
  end if;
  for v_row in select * from jsonb_array_elements(p->'dependents') loop
    if v_row->>'relationship' not in ('conyuge', 'conviviente', 'hijo', 'padre', 'madre')
       or (v_row->>'relationship' = 'hijo' and public.try_date(v_row->>'birth_date') is null) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Cada carga lleva su parentesco; los hijos, su fecha de nacimiento.');
    end if;
    if public.try_date(v_row->>'birth_date') > (now() at time zone 'America/Guayaquil')::date then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Un hijo se registra cuando ya nació (la fecha no puede ser futura).');
    end if;
  end loop;
  -- Una sola pareja: cónyuge o conviviente (CT art. 97).
  if (select count(*) from jsonb_array_elements(p->'dependents') d
       where d->>'relationship' in ('conyuge', 'conviviente')) > 1 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Solo una pareja: cónyuge o conviviente.');
  end if;
  delete from public.employee_dependents where employee_id = v_emp;
  insert into public.employee_dependents (employee_id, relationship, birth_date, disability)
  select v_emp, d->>'relationship', public.try_date(d->>'birth_date'), coalesce((d->>'disability')::boolean, false)
    from jsonb_array_elements(p->'dependents') d;
  perform public.log_audit('hr.dependents_saved', 'employee', v_emp::text,
    jsonb_build_object('count', jsonb_array_length(p->'dependents')));
  return jsonb_build_object('ok', true,
    'profit_share', public.employee_dependents_count(v_emp, 'profit_share', current_date),
    'sri', public.employee_dependents_count(v_emp, 'sri', current_date));
end $$;
revoke all on function public.save_employee_dependents(jsonb) from public, anon;
grant execute on function public.save_employee_dependents(jsonb) to authenticated;

-- El tercer nivel: escribir y leer con hr.sensitive (la lectura pide motivo y deja huella).
create or replace function public.save_employee_sensitive(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.rrhh_guard('hr.sensitive');
  v_emp   uuid := public.try_uuid(p->>'employee_id');
  v_pct   numeric := public.try_numeric(p->>'disability_pct');
  v_subst boolean := coalesce((p->>'disability_substitute')::boolean, false);
  v_sid_t text := case when v_subst then nullif(p->>'substituted_id_type', '') end;
  v_sid   text := case when v_subst then nullif(upper(btrim(coalesce(p->>'substituted_id', ''))), '') end;
begin
  if v_guard is not null then return v_guard; end if;
  if not exists (select 1 from public.employees where id = v_emp and tenant_id = public.current_tenant_id()) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa ficha no existe.');
  end if;
  if public.is_own_employee(v_emp) then
    return public.own_employee_refusal();
  end if;
  -- Con discapacidad o como sustituto, el porcentaje del carné desde el
  -- mínimo de la ley (el primero de la tabla de exoneraciones; rdep-14).
  if (coalesce((p->>'disability')::boolean, false) or v_subst)
     and (v_pct is null or v_pct > 100
          or v_pct < (select min((x->>'from_pct')::numeric)
                        from jsonb_array_elements(public.legal_param('ir_disability_exemption_table')) x)) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('Escribe el porcentaje de discapacidad del carné (de %s a 100).',
                        (select min((x->>'from_pct')::numeric)
                           from jsonb_array_elements(public.legal_param('ir_disability_exemption_table')) x)));
  end if;
  -- Sustituto (G14b): la identificación de la persona con discapacidad.
  if v_subst and (v_sid_t is null or v_sid_t not in ('cedula', 'pasaporte') or v_sid is null
                  or v_sid !~ '^[0-9A-Z]{5,13}$'
                  or (v_sid_t = 'cedula' and not public.is_valid_cedula(v_sid))) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Un sustituto lleva la cédula (o el pasaporte) de la persona con discapacidad a quien sustituye.');
  end if;
  insert into public.employee_sensitive (employee_id, disability, disability_pct, disability_substitute,
    catastrophic_illness, police_record_verified, police_record_verified_on, police_record_verified_by,
    substituted_id_type, substituted_id)
  values (v_emp, coalesce((p->>'disability')::boolean, false), v_pct,
    v_subst, coalesce((p->>'catastrophic_illness')::boolean, false),
    coalesce((p->>'police_record_verified')::boolean, false),
    case when coalesce((p->>'police_record_verified')::boolean, false) then current_date end,
    case when coalesce((p->>'police_record_verified')::boolean, false) then auth.uid() end,
    v_sid_t, v_sid)
  on conflict (employee_id) do update set
    substituted_id_type = excluded.substituted_id_type, substituted_id = excluded.substituted_id,
    disability = excluded.disability, disability_pct = excluded.disability_pct,
    disability_substitute = excluded.disability_substitute, catastrophic_illness = excluded.catastrophic_illness,
    police_record_verified = excluded.police_record_verified,
    police_record_verified_on = coalesce(public.employee_sensitive.police_record_verified_on, excluded.police_record_verified_on),
    police_record_verified_by = coalesce(public.employee_sensitive.police_record_verified_by, excluded.police_record_verified_by),
    updated_at = now();
  perform public.log_audit('hr.sensitive_saved', 'employee', v_emp::text, '{}'::jsonb);
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.save_employee_sensitive(jsonb) from public, anon;
grant execute on function public.save_employee_sensitive(jsonb) to authenticated;

create or replace function public.read_employee_sensitive(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard  jsonb := public.rrhh_guard('hr.sensitive');
  v_emp    uuid := public.try_uuid(p->>'employee_id');
  v_reason text := btrim(coalesce(p->>'reason', ''));
  v_row    public.employee_sensitive%rowtype;
begin
  if v_guard is not null then return v_guard; end if;
  if char_length(v_reason) not between 5 and 200 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe para qué necesitas ver estos datos.');
  end if;
  select s.* into v_row from public.employee_sensitive s join public.employees e on e.id = s.employee_id
   where s.employee_id = v_emp and e.tenant_id = public.current_tenant_id();
  -- La huella: quién, de quién, cuándo y para qué (nunca el contenido).
  perform public.log_audit('hr.sensitive_read', 'employee', v_emp::text, jsonb_build_object('reason', v_reason));
  return jsonb_build_object('ok', true, 'data', case when v_row.employee_id is null then null else jsonb_build_object(
    'disability', v_row.disability, 'disability_pct', v_row.disability_pct,
    'disability_substitute', v_row.disability_substitute, 'catastrophic_illness', v_row.catastrophic_illness,
    'bank_account', v_row.bank_account, 'police_record_verified', v_row.police_record_verified,
    'police_record_verified_on', v_row.police_record_verified_on,
    'substituted_id_type', v_row.substituted_id_type, 'substituted_id', v_row.substituted_id) end);
end $$;
revoke all on function public.read_employee_sensitive(jsonb) from public, anon;
grant execute on function public.read_employee_sensitive(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 8) Autoservicio: la persona ve lo suyo, lo descarga y pide correcciones
-- ---------------------------------------------------------------------
create or replace function public.my_employee_record()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare v_emp public.employees%rowtype;
begin
  select * into v_emp from public.employees where user_id = auth.uid() and tenant_id = public.current_tenant_id();
  if not found then
    return jsonb_build_object('ok', true, 'employee', null);
  end if;
  return jsonb_build_object('ok', true,
    'employee', to_jsonb(v_emp) - 'created_by' - 'tenant_id',
    'payroll', (select to_jsonb(ep) - 'tenant_id' from public.employee_payroll ep where ep.employee_id = v_emp.id),
    'dependents', coalesce((select jsonb_agg(jsonb_build_object('relationship', d.relationship,
                    'birth_date', d.birth_date, 'disability', d.disability))
                      from public.employee_dependents d where d.employee_id = v_emp.id), '[]'::jsonb),
    'requests', coalesce((select jsonb_agg(to_jsonb(r) - 'tenant_id' order by r.created_at desc)
                    from public.employee_requests r where r.employee_id = v_emp.id), '[]'::jsonb));
end $$;
revoke all on function public.my_employee_record() from public, anon;
grant execute on function public.my_employee_record() to authenticated;

create or replace function public.request_employee_correction(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_emp    uuid;
  v_detail text := btrim(coalesce(p->>'detail', ''));
  v_kind   text := coalesce(p->>'kind', 'correction');
  v_id     uuid;
begin
  select id into v_emp from public.employees where user_id = auth.uid() and tenant_id = public.current_tenant_id();
  if v_emp is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'No tienes ficha de empleado.');
  end if;
  if v_kind not in ('correction', 'copy') or char_length(v_detail) not between 5 and 1000 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Explica qué hay que corregir (5 a 1000 caracteres).');
  end if;
  insert into public.employee_requests (employee_id, kind, detail, due_on)
  values (v_emp, v_kind, v_detail, (now() at time zone 'America/Guayaquil')::date
          + public.legal_num('data_rights_response_days')::int)
  returning id into v_id;
  perform public.log_audit('hr.request_created', 'employee_request', v_id::text, jsonb_build_object('kind', v_kind));
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.request_employee_correction(jsonb) from public, anon;
grant execute on function public.request_employee_correction(jsonb) to authenticated;

create or replace function public.answer_employee_request(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard  jsonb := public.rrhh_guard('hr.manage');
  v_id     uuid := public.try_uuid(p->>'request_id');
  v_answer text := btrim(coalesce(p->>'answer', ''));
begin
  if v_guard is not null then return v_guard; end if;
  if char_length(v_answer) not between 3 and 1000 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe la respuesta.');
  end if;
  update public.employee_requests set answer = v_answer, answered_at = now(), answered_by = auth.uid()
   where id = v_id and answered_at is null and tenant_id = public.current_tenant_id();
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa solicitud ya se respondió.');
  end if;
  perform public.log_audit('hr.request_answered', 'employee_request', v_id::text, '{}'::jsonb);
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.answer_employee_request(jsonb) from public, anon;
grant execute on function public.answer_employee_request(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 9) Lo que muestra RRHH → Personal, según el permiso de quien mira
-- ---------------------------------------------------------------------
create or replace function public.employees_overview()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_pay  boolean := public.has_tenant_permission('payroll.review') or public.has_tenant_permission('payroll.approve')
                    or public.has_tenant_permission('hr.manage');
  v_today date := (now() at time zone 'America/Guayaquil')::date;
begin
  if not (public.has_permission('hr.view') or v_pay) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No tienes permiso para ver al personal.');
  end if;
  if not public.is_module_enabled('module_rrhh') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'El módulo de RRHH está apagado (Configuración → Módulos).');
  end if;
  if not public.has_confidentiality() then
    return jsonb_build_object('ok', false, 'error', 'confidentiality_required',
      'message', 'Primero acepta el acuerdo de confidencialidad (LOPDP art. 47.10).');
  end if;
  return jsonb_build_object('ok', true,
    'can_pay', v_pay,
    'can_manage', public.has_tenant_permission('hr.manage'),
    'can_terminate', public.has_tenant_permission('hr.manage') and public.has_tenant_permission('payroll.review'),
    'can_sensitive', public.has_tenant_permission('hr.sensitive'),
    'branches', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name, 'labor_region', b.labor_region,
                                                               'holiday_canton', b.holiday_canton)
                  order by b.is_default desc, b.name)
                  from public.branches b where b.tenant_id = public.current_tenant_id() and b.status <> 'closed'), '[]'::jsonb),
    -- Los cantones con feriados locales cargados (G07), por región.
    'holiday_cantons', coalesce((select jsonb_agg(distinct jsonb_build_object('region', split_part(v.scope, '-', 2),
                                                                             'canton', split_part(v.scope, '-', 3)))
                  from public.legal_parameter_versions v
                 where v.key = 'local_holidays' and v.status = 'approved' and v.scope ~ '^EC-[a-z_]+-[a-z_]+$'), '[]'::jsonb),
    'positions', coalesce((select jsonb_agg(jsonb_build_object('id', j.id, 'name', j.name,
                                                              'sectoral_code', j.sectoral_code) order by j.name)
                  from public.job_positions j where j.tenant_id = public.current_tenant_id()), '[]'::jsonb),
    'employees', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', e.id, 'first_names', e.first_names, 'last_names', e.last_names, 'id_type', e.id_type,
               'id_number', e.id_number, 'birth_date', e.birth_date, 'origin', e.origin,
               'marital_status', e.marital_status, 'gender', e.gender, 'branch_id', e.branch_id, 'branch', b.name,
               'labor_region', b.labor_region, 'position_id', e.position_id, 'position', j.name,
               'hired_on', e.hired_on, 'terminated_on', e.terminated_on, 'status', e.status,
               'address', e.address, 'email', e.email, 'phone', e.phone, 'user_id', e.user_id,
               'age', public.age_on(e.birth_date, v_today),
               'd14_start_month', public.legal_num('d14_period_start_month', v_today, 'EC-' || b.labor_region),
               'dependents_profit_share', public.employee_dependents_count(e.id, 'profit_share', v_today),
               'dependents_sri', public.employee_dependents_count(e.id, 'sri', v_today),
               'payroll', case when v_pay then (select to_jsonb(ep) - 'tenant_id' from public.employee_payroll ep
                                                  where ep.employee_id = e.id) end)
             order by e.status, e.last_names, e.first_names)
        from public.employees e
        join public.branches b on b.id = e.branch_id
        left join public.job_positions j on j.id = e.position_id
       where e.tenant_id = public.current_tenant_id()
         and (public.has_permission('hr.view', e.branch_id) or v_pay)), '[]'::jsonb),
    'requests', case when public.has_tenant_permission('hr.manage') then coalesce((
      select jsonb_agg(jsonb_build_object('id', r.id, 'employee', e.first_names || ' ' || e.last_names,
               'kind', r.kind, 'detail', r.detail, 'due_on', r.due_on, 'created_at', r.created_at)
             order by r.due_on)
        from public.employee_requests r join public.employees e on e.id = r.employee_id
       where r.tenant_id = public.current_tenant_id() and r.answered_at is null), '[]'::jsonb) end);
end $$;
revoke all on function public.employees_overview() from public, anon;
grant execute on function public.employees_overview() to authenticated;

-- La ficha del personal (cédula, correo, teléfono) no tiene sucursal: con
-- hr.view hace falta el permiso para todo el negocio y el acuerdo de
-- confidencialidad (G09), como en las fichas de RRHH.
drop policy if exists staff_members_select on public.staff_members;
create policy staff_members_select on public.staff_members for select to authenticated
  using (
    tenant_id = public.current_tenant_id()
    and (user_id = (select auth.uid())
         or (((select public.has_permission('staff.manage'))
              or (select public.has_permission('staff.reset_password'))
              or (select public.has_tenant_permission('hr.view')))
             and (select public.has_confidentiality())))
  );

-- La bitácora (G01/G03) sin el detalle de RRHH y nómina para quien no debe verlo.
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
  -- El detalle de RRHH y nómina (sueldos, ajustes, motivos) solo para quien
  -- puede ver esos datos (G09, D31); lo sensible, con hr.sensitive.
  v_hr_ok        boolean := public.is_admin() or (public.has_confidentiality()
                              and (public.has_tenant_permission('hr.manage')
                                   or public.has_tenant_permission('payroll.review')
                                   or public.has_tenant_permission('payroll.approve')));
  v_sensitive_ok boolean := public.is_admin() or public.has_tenant_permission('hr.sensitive');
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
  select coalesce(jsonb_agg(
           case when (page.action like 'hr.%' or page.action like 'payroll.%')
                     and not (v_hr_ok and (page.action not like 'hr.sensitive%' or v_sensitive_ok))
                then to_jsonb(page) || jsonb_build_object('detail', null)
                else to_jsonb(page) end
           order by page.id desc), '[]'::jsonb), count(*)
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
