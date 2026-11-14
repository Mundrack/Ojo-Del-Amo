-- =====================================================================
-- G13 · Liquidaciones, vacaciones, utilidades y salario digno (R26;
-- docs/21 G13, docs/25 §5.3 y §5.4).
--
-- Lo que se calcula al salir una persona y una vez al año, en SQL y con los
-- parámetros legales vigentes (G07):
--   · employee_terminations y employee_termination_lines: la salida con su
--     liquidación según la causa (renuncia, mutuo acuerdo, despido
--     intempestivo, despido ineficaz, despido de una persona con
--     discapacidad u otra), con cuatro ojos: borrador → revisada (RRHH) →
--     aprobada (contabilidad; quien revisó no aprueba) → pagada; se puede
--     cancelar mientras no esté aprobada. Registrar la salida pone la fecha
--     en la ficha (status 'terminated' y retención de 5 años); cancelarla
--     la devuelve;
--   · la liquidación lleva solo lo propio de la salida (D34): décimos
--     acumulados proporcionales, vacaciones no gozadas y proporcionales,
--     desahucio e indemnizaciones. El sueldo, las horas y los décimos o
--     fondos mensuales del último mes van en la nómina (G12) de ese mes;
--   · employee_vacation_balance: el saldo de vacaciones por año de servicio
--     (15 días, más uno por año desde el sexto; adolescentes 18 o 20) con su
--     valor (lo ganado en el año / 24);
--   · profit_sharing_runs y profit_sharing_lines: las utilidades de un RUC y
--     un ejercicio (10 % por días y 5 % por cargas, solo si lleva
--     contabilidad) con la compensación del salario digno.
-- Las dudas del contador quedan como parámetros provisionales (la fracción
-- de año del desahucio y el proporcional del décimo cuarto), que se cambian
-- en la consola sin deploy.
-- Idempotente y no destructiva.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) Parámetros legales nuevos (G07)
-- ---------------------------------------------------------------------
insert into public.legal_parameters (key, label, value_kind, unit, affects) values
  ('disability_dismissal_salaries', 'Indemnización por despido de una persona con discapacidad (sueldos)', 'number', 'sueldos', '{liquidacion}'),
  ('ineffective_dismissal_salaries', 'Indemnización por despido ineficaz (sueldos)', 'number', 'sueldos', '{liquidacion}'),
  ('desahucio_year_fraction', 'Fracción de año del desahucio (años completos o proporcional)', 'json', '', '{liquidacion}'),
  ('d14_proration', 'Proporcional del décimo cuarto (días comerciales o de calendario)', 'json', '', '{liquidacion}'),
  ('vacation_minor_under16_days', 'Días de vacaciones de un adolescente menor de 16 años', 'number', 'días', '{vacaciones}'),
  ('vacation_minor_16_17_days', 'Días de vacaciones de un adolescente de 16 o 17 años', 'number', 'días', '{vacaciones}'),
  ('vacation_art74_surcharge_pct', 'Recargo de las vacaciones negadas por el empleador (art. 74)', 'percent', '%', '{vacaciones,liquidacion}'),
  ('vacation_max_accumulation_years', 'Años de vacaciones que se pueden acumular', 'number', 'años', '{vacaciones}'),
  ('employer_pension_partial_years', 'Años desde los que hay jubilación patronal proporcional', 'number', 'años', '{liquidacion}'),
  ('employer_pension_full_years', 'Años desde los que hay jubilación patronal completa', 'number', 'años', '{liquidacion}'),
  ('d13_payment_deadline', 'Fecha límite del décimo tercero (mes-día)', 'json', '', '{decimo_tercero,liquidacion}'),
  ('d14_payment_deadline', 'Fecha límite del décimo cuarto (mes-día)', 'json', '', '{decimo_cuarto,liquidacion}'),
  ('dignified_wage_cap_pct', 'Tope de la compensación del salario digno (% de las utilidades)', 'percent', '%', '{salario_digno}'),
  ('finiquito_registration_days', 'Días para registrar el acta de finiquito en el SUT', 'number', 'días', '{liquidacion,calendario}'),
  ('resignation_notice_days', 'Días de aviso de la renuncia', 'number', 'días', '{liquidacion}'),
  ('probation_days', 'Días del periodo de prueba', 'number', 'días', '{liquidacion}'),
  ('vacation_minor_split_age', 'Edad que separa las vacaciones de los adolescentes (menores de ella, más días)', 'number', 'años', '{vacaciones}'),
  ('profit_sharing_payment_deadline', 'Fecha límite del pago de utilidades (mes-día del año siguiente al ejercicio)', 'json', '', '{utilidades,liquidacion,calendario}')
on conflict (key) do nothing;

do $$
declare r record;
begin
  for r in select * from (values
    ('disability_dismissal_salaries', 'EC', '18'::jsonb, date '2016-01-01', 'Ley Orgánica de las Personas con Discapacidad (2025), art. 56', false),
    ('ineffective_dismissal_salaries', 'EC', '12'::jsonb, date '2016-01-01', 'Código del Trabajo, art. 195.3', false),
    ('desahucio_year_fraction', 'EC', '"complete_years"'::jsonb, date '2016-01-01', 'Código del Trabajo, art. 185 (fracción de año: DUDOSO, pregunta 5 de docs/25 §8)', true),
    ('d14_proration', 'EC', '"commercial_days"'::jsonb, date '2016-01-01', 'Código del Trabajo, art. 113 (días comerciales o de calendario: DUDOSO, pregunta 5)', true),
    ('vacation_minor_under16_days', 'EC', '20'::jsonb, date '2016-01-01', 'Código del Trabajo, art. 69', false),
    ('vacation_minor_16_17_days', 'EC', '18'::jsonb, date '2016-01-01', 'Código del Trabajo, art. 69', false),
    ('vacation_art74_surcharge_pct', 'EC', '100'::jsonb, date '2016-01-01', 'Código del Trabajo, art. 74', false),
    ('vacation_max_accumulation_years', 'EC', '3'::jsonb, date '2016-01-01', 'Código del Trabajo, art. 75', false),
    ('employer_pension_partial_years', 'EC', '20'::jsonb, date '2016-01-01', 'Código del Trabajo, art. 188', false),
    ('employer_pension_full_years', 'EC', '25'::jsonb, date '2016-01-01', 'Código del Trabajo, art. 216', false),
    ('d13_payment_deadline', 'EC', '"12-24"'::jsonb, date '2016-01-01', 'Código del Trabajo, art. 111', false),
    ('d14_payment_deadline', 'EC-sierra', '"08-15"'::jsonb, date '2016-01-01', 'Código del Trabajo, art. 113; Acuerdo MDT-2023-140, art. 10', false),
    ('d14_payment_deadline', 'EC-amazonia', '"08-15"'::jsonb, date '2016-01-01', 'Código del Trabajo, art. 113; Acuerdo MDT-2023-140, art. 10', false),
    ('d14_payment_deadline', 'EC-costa', '"03-15"'::jsonb, date '2016-01-01', 'Código del Trabajo, art. 113; Acuerdo MDT-2023-140, art. 10', false),
    ('d14_payment_deadline', 'EC-insular', '"03-15"'::jsonb, date '2016-01-01', 'Código del Trabajo, art. 113; Acuerdo MDT-2023-140, art. 10', false),
    ('dignified_wage_cap_pct', 'EC', '100'::jsonb, date '2016-01-01', 'Acuerdo MDT-2026-087 (base del tope: DUDOSO, pregunta 34 de docs/25 §8)', true),
    ('finiquito_registration_days', 'EC', '15'::jsonb, date '2016-01-01', 'Acuerdo MDT-2023-140, art. 19 (reforma MDT-2025-053)', false),
    ('resignation_notice_days', 'EC', '15'::jsonb, date '2016-01-01', 'Código del Trabajo, art. 184', false),
    ('probation_days', 'EC', '90'::jsonb, date '2016-01-01', 'Código del Trabajo, art. 15', false),
    ('vacation_minor_split_age', 'EC', '16'::jsonb, date '2016-01-01', 'Código del Trabajo, art. 69', false),
    ('profit_sharing_payment_deadline', 'EC', '"04-15"'::jsonb, date '2016-01-01',
     'Código del Trabajo, art. 105 (15 días desde la liquidación del 31 de marzo)', false)
  ) as t(key, scope, value, applies_from, basis, provisional) loop
    if not exists (select 1 from public.legal_parameter_versions v where v.key = r.key and v.scope = r.scope) then
      insert into public.legal_parameter_versions (key, scope, value, applies_from, legal_basis, status, provisional,
        justification, approved_at)
      values (r.key, r.scope, r.value, r.applies_from, r.basis, 'approved', r.provisional,
        'Valor de arranque de G13 (2026-10-13), con su estado según docs/25 §5 y la investigación de nómina.', now());
    end if;
  end loop;
end $$;

-- Vacaciones al día hasta una fecha: los años de servicio que terminan ese
-- día o antes cuentan como gozados o pagados (las vacaciones de antes de
-- usar el sistema no están registradas como novedades).
alter table public.employee_payroll add column if not exists vacations_settled_until date;

-- El comprobante de pago va con el acta de finiquito (G10).
insert into public.employee_document_types (code, name, sensitivity, retention, legal_basis, system)
select 'comprobante_finiquito', 'Comprobante de pago de la liquidación', 'normal', 'payroll_7y',
       'MDT-2023-140 art. 19 (reforma MDT-2025-053): el acta se registra con el comprobante de pago', true
 where not exists (select 1 from public.employee_document_types t
                    where t.tenant_id = public.current_tenant_id() and t.code = 'comprobante_finiquito');

-- El acta y el comprobante prueban un pago: se conservan como la nómina.
update public.employee_document_types set retention = 'payroll_7y'
 where system and code in ('finiquito', 'comprobante_finiquito') and retention = 'termination_5y';

-- ---------------------------------------------------------------------
-- 2) Las tablas
-- ---------------------------------------------------------------------
create table if not exists public.employee_terminations (
  id                     uuid primary key default gen_random_uuid(),
  tenant_id              uuid not null default public.current_tenant_id()
                         references public.tenants(id) on delete cascade,
  employee_id            uuid not null references public.employees(id) on delete restrict,
  terminated_on          date not null,
  notice_on              date,
  cause                  text not null check (cause in ('resignation', 'mutual_agreement', 'unjustified_dismissal',
                                                        'ineffective_dismissal', 'disability_dismissal', 'other')),
  cause_note             text check (cause_note is null or char_length(cause_note) <= 500),
  -- {prev_d13_paid, prev_d14_paid, vacation_art74, reference_override, override_note}
  options                jsonb not null default '{}'::jsonb,
  status                 text not null default 'draft'
                         check (status in ('draft', 'reviewed', 'approved', 'paid', 'cancelled')),
  -- Los datos de la persona como estaban al calcular, y cómo estaba la
  -- ficha antes de la salida (para devolverla si se cancela).
  snapshot               jsonb not null default '{}'::jsonb,
  previous_state         jsonb not null default '{}'::jsonb,
  service                jsonb not null default '{}'::jsonb,
  reference_remuneration numeric(12,2),
  reference_source       text,
  best_remuneration      numeric(12,2),
  income_total           numeric(12,2) not null default 0,
  deduction_total        numeric(12,2) not null default 0,
  net                    numeric(12,2) not null default 0,
  params                 jsonb not null default '{}'::jsonb,
  notes                  jsonb not null default '[]'::jsonb,
  warnings               jsonb not null default '[]'::jsonb,
  calculated_at          timestamptz,
  calculated_by          uuid,
  reviewed_at            timestamptz,
  reviewed_by            uuid,
  approved_at            timestamptz,
  approved_by            uuid,
  paid_at                timestamptz,
  paid_by                uuid,
  paid_on                date,
  payment_reference      text check (payment_reference is null or char_length(payment_reference) between 3 and 120),
  cancelled_at           timestamptz,
  cancelled_by           uuid,
  cancel_reason          text check (cancel_reason is null or char_length(cancel_reason) <= 300),
  -- Huella de los datos al calcular (termination_inputs_fingerprint).
  inputs_fingerprint     text,
  created_by             uuid,
  created_at             timestamptz not null default now()
);
alter table public.employee_terminations add column if not exists inputs_fingerprint text;
-- Una salida abierta por persona (la pagada queda en la historia: la
-- persona puede volver a entrar y salir, g13sec-14).
drop index if exists public.employee_terminations_live_uidx;
create unique index if not exists employee_terminations_open_uidx
  on public.employee_terminations (employee_id) where status in ('draft', 'reviewed', 'approved');
create index if not exists employee_terminations_tenant_idx on public.employee_terminations (tenant_id, terminated_on desc);

create table if not exists public.employee_termination_lines (
  id             uuid primary key default gen_random_uuid(),
  tenant_id      uuid not null default public.current_tenant_id()
                 references public.tenants(id) on delete cascade,
  termination_id uuid not null references public.employee_terminations(id) on delete cascade,
  position       smallint not null,
  concept        text not null check (concept ~ '^[a-z0-9_]{2,40}$'),
  side           text not null check (side in ('income', 'deduction')),
  source         text not null default 'calc' check (source in ('calc', 'manual')),
  quantity       numeric(10,4),
  base           numeric(12,2),
  amount         numeric(12,2) not null check (amount >= 0),
  formula        text not null check (char_length(formula) <= 300),
  meta           jsonb not null default '{}'::jsonb,
  note           text check (note is null or char_length(note) <= 300),
  created_by     uuid
);
create index if not exists employee_termination_lines_idx on public.employee_termination_lines (termination_id, position);

create table if not exists public.profit_sharing_runs (
  id                    uuid primary key default gen_random_uuid(),
  tenant_id             uuid not null default public.current_tenant_id()
                        references public.tenants(id) on delete cascade,
  legal_entity_id       uuid not null references public.legal_entities(id) on delete restrict,
  fiscal_year           int not null check (fiscal_year between 2016 and 2100),
  profit_base           numeric(14,2) not null check (profit_base >= 0),
  profit_source_note    text not null check (char_length(btrim(profit_source_note)) between 3 and 300),
  keeps_books           boolean not null default false,
  status                text not null default 'draft' check (status in ('draft', 'reviewed', 'approved', 'paid')),
  participation_total   numeric(14,2) not null default 0,
  pool_days             numeric(14,2) not null default 0,
  pool_dependents       numeric(14,2) not null default 0,
  total_days            numeric(12,4) not null default 0,
  total_days_dependents numeric(14,4) not null default 0,
  dignified_wage        numeric(12,2),
  dignified_cap         numeric(14,2),
  dignified_total       numeric(12,2) not null default 0,
  params                jsonb not null default '{}'::jsonb,
  notes                 jsonb not null default '[]'::jsonb,
  warnings              jsonb not null default '[]'::jsonb,
  calculated_at         timestamptz,
  calculated_by         uuid,
  reviewed_at           timestamptz,
  reviewed_by           uuid,
  approved_at           timestamptz,
  approved_by           uuid,
  paid_at               timestamptz,
  paid_by               uuid,
  paid_on               date,
  -- Huella de los datos al calcular (profit_sharing_inputs_fingerprint).
  inputs_fingerprint    text,
  created_by            uuid,
  created_at            timestamptz not null default now(),
  unique (tenant_id, legal_entity_id, fiscal_year)
);
alter table public.profit_sharing_runs add column if not exists inputs_fingerprint text;

create table if not exists public.profit_sharing_lines (
  id                uuid primary key default gen_random_uuid(),
  tenant_id         uuid not null default public.current_tenant_id()
                    references public.tenants(id) on delete cascade,
  run_id            uuid not null references public.profit_sharing_runs(id) on delete cascade,
  employee_id       uuid not null references public.employees(id) on delete restrict,
  snapshot          jsonb not null,
  days_worked       numeric(6,2) not null default 0,
  days_effective    numeric(8,4) not null default 0,
  dependents        int not null default 0,
  days_x_dependents numeric(10,4) not null default 0,
  share_days        numeric(12,2) not null default 0,
  share_dependents  numeric(12,2) not null default 0,
  share_total       numeric(12,2) not null default 0,
  sd_months         numeric(6,4) not null default 0,
  sd_target         numeric(12,2) not null default 0,
  sd_components     jsonb not null default '{}'::jsonb,
  sd_income         numeric(12,2) not null default 0,
  sd_compensation   numeric(12,2) not null default 0,
  net_to_pay        numeric(12,2) not null default 0,
  warnings          jsonb not null default '[]'::jsonb,
  unique (run_id, employee_id)
);

-- RLS: RRHH y contabilidad (nómina, para todo el negocio) con el acuerdo de
-- confidencialidad; nadie escribe por REST.
do $$
declare t text;
begin
  foreach t in array array['employee_terminations', 'employee_termination_lines', 'profit_sharing_runs',
                           'profit_sharing_lines'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('revoke insert, update, delete, truncate on public.%I from authenticated', t);
    execute format('drop policy if exists %I on public.%I', t || '_read', t);
    execute format($p$create policy %I on public.%I for select to authenticated using (
      tenant_id = public.current_tenant_id() and (select public.has_confidentiality())
      and ((select public.has_tenant_permission('payroll.review'))
           or (select public.has_tenant_permission('payroll.approve'))))$p$, t || '_read', t);
  end loop;
end $$;

-- Bloqueo: fuera del borrador no cambian los rubros ni los montos; una
-- salida pagada o cancelada y unas utilidades pagadas no cambian nunca; nada
-- se borra (las salidas se cancelan) ni se vacía; una fila no se muda.
create or replace function public.g13_lock_guard()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare
  v_status text;
begin
  -- Cada tabla en su rama: un trigger compartido no puede leer campos que
  -- su tabla no tiene.
  if tg_table_name = 'employee_terminations' then
    if tg_op = 'DELETE' then
      raise exception 'Una salida no se borra: se cancela.' using errcode = 'check_violation';
    end if;
    if old.status in ('paid', 'cancelled') then
      raise exception 'Una salida pagada o cancelada ya no cambia.' using errcode = 'check_violation';
    end if;
    -- Solo los pasos del flujo (g13sec-10).
    if new.status is distinct from old.status
       and (old.status, new.status) not in (('draft', 'reviewed'), ('reviewed', 'approved'), ('approved', 'paid'),
                                            ('reviewed', 'draft'), ('approved', 'draft'),
                                            ('draft', 'cancelled'), ('reviewed', 'cancelled')) then
      raise exception 'Ese paso no existe en el flujo de una salida.' using errcode = 'check_violation';
    end if;
    -- Fuera del borrador solo cambian el estado y la firma de cada paso.
    if old.status in ('reviewed', 'approved')
       and (to_jsonb(new) - array['status', 'reviewed_at', 'reviewed_by', 'approved_at', 'approved_by', 'paid_at',
                                  'paid_by', 'paid_on', 'payment_reference', 'cancelled_at', 'cancelled_by',
                                  'cancel_reason'])
           is distinct from
           (to_jsonb(old) - array['status', 'reviewed_at', 'reviewed_by', 'approved_at', 'approved_by', 'paid_at',
                                  'paid_by', 'paid_on', 'payment_reference', 'cancelled_at', 'cancelled_by',
                                  'cancel_reason']) then
      raise exception 'Fuera del borrador no cambian los montos de la salida.' using errcode = 'check_violation';
    end if;
    return new;
  elsif tg_table_name = 'profit_sharing_runs' then
    if tg_op = 'DELETE' then
      if old.status = 'draft' then
        return old;
      end if;
      raise exception 'Unas utilidades fuera del borrador no se borran.' using errcode = 'check_violation';
    end if;
    if old.status = 'paid' then
      raise exception 'Unas utilidades pagadas ya no cambian.' using errcode = 'check_violation';
    end if;
    if new.status is distinct from old.status
       and (old.status, new.status) not in (('draft', 'reviewed'), ('reviewed', 'approved'), ('approved', 'paid'),
                                            ('reviewed', 'draft'), ('approved', 'draft')) then
      raise exception 'Ese paso no existe en el flujo de las utilidades.' using errcode = 'check_violation';
    end if;
    if old.status in ('reviewed', 'approved')
       and (to_jsonb(new) - array['status', 'reviewed_at', 'reviewed_by', 'approved_at', 'approved_by', 'paid_at',
                                  'paid_by', 'paid_on'])
           is distinct from
           (to_jsonb(old) - array['status', 'reviewed_at', 'reviewed_by', 'approved_at', 'approved_by', 'paid_at',
                                  'paid_by', 'paid_on']) then
      raise exception 'Fuera del borrador no cambian los montos de las utilidades.' using errcode = 'check_violation';
    end if;
    return new;
  elsif tg_table_name = 'employee_termination_lines' then
    if tg_op = 'UPDATE' and new.termination_id is distinct from old.termination_id then
      raise exception 'Una línea no se muda de salida.' using errcode = 'check_violation';
    end if;
    select status into v_status from public.employee_terminations
     where id = case when tg_op = 'DELETE' then old.termination_id else new.termination_id end;
  else
    if tg_op = 'UPDATE' and (new.run_id is distinct from old.run_id or new.employee_id is distinct from old.employee_id) then
      raise exception 'Una línea no se muda de corrida ni de persona.' using errcode = 'check_violation';
    end if;
    select status into v_status from public.profit_sharing_runs
     where id = case when tg_op = 'DELETE' then old.run_id else new.run_id end;
  end if;
  if v_status is not null and v_status <> 'draft' then
    raise exception 'Ya no está en borrador.' using errcode = 'check_violation';
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end $$;
revoke all on function public.g13_lock_guard() from public, anon, authenticated;

do $$
declare t text;
begin
  foreach t in array array['employee_terminations', 'employee_termination_lines', 'profit_sharing_runs',
                           'profit_sharing_lines'] loop
    execute format('drop trigger if exists %I on public.%I', t || '_lock', t);
    execute format('create trigger %I before %s on public.%I for each row execute function public.g13_lock_guard()',
                   t || '_lock',
                   case when t in ('employee_terminations', 'profit_sharing_runs') then 'update or delete'
                        else 'insert or update or delete' end, t);
    execute format('drop trigger if exists %I on public.%I', t || '_no_truncate', t);
    execute format('create trigger %I before truncate on public.%I for each statement execute function public.payroll_no_truncate()',
                   t || '_no_truncate', t);
  end loop;
end $$;


-- ---------------------------------------------------------------------
-- 3) Ayudantes (internos)
-- ---------------------------------------------------------------------
-- Días comerciales entre dos fechas, las dos incluidas: años × 360 + meses
-- × 30 + días (del 2024-07-01 al 2026-09-30 son 810, es decir, 2,25 años).
create or replace function public.days_360(p_from date, p_to date)
returns int
language sql stable security definer
set search_path = public
as $$
  -- La suma de los días comerciales de la nómina (30 por mes; el 31 no
  -- cuenta y febrero completa 30), para que liquidación y nómina coincidan.
  select case when p_to < p_from then 0 else
    (select coalesce(sum(public.payroll_day_units(g.d::date)), 0)
       from generate_series(p_from::timestamp, p_to::timestamp, interval '1 day') g(d))::int end;
$$;
revoke all on function public.days_360(date, date) from public, anon, authenticated;

-- Un parámetro legal de texto con valores cerrados (la fracción del
-- desahucio, el proporcional del D14…): si falta o no es válido, error claro.
create or replace function public.legal_choice(p_key text, p_on date, p_scope text, p_allowed text[])
returns text
language plpgsql stable security definer
set search_path = public
as $$
declare v text := public.legal_param(p_key, p_on, p_scope) #>> '{}';
begin
  if v is null or not (v = any (p_allowed)) then
    raise exception 'Falta el parámetro legal % vigente al % (o no es válido).', p_key, p_on using errcode = 'P0001';
  end if;
  return v;
end $$;
revoke all on function public.legal_choice(text, date, text, text[]) from public, anon, authenticated;

-- La historia de ingresos de una persona por mes entre dos fechas (lo que
-- reutiliza toda la liquidación): de cada mes, los días comerciales del
-- tramo, los pagados, lo ganado, la jornada, si los décimos estaban
-- acumulados y los fondos de reserva. Un mes con rol (cualquier estado)
-- usa el rol, prorrateado si el tramo no cubre todo lo que pagó; un mes sin
-- rol se estima con el sueldo de la ficha (source = 'estimate'). Los
-- valores legales (jornada, fondos de reserva) se leen a la fecha final: una
-- historia de antes de 2016 no tiene parámetros cargados.
-- Los días comerciales de licencias sin sueldo en un tramo (no cuentan
-- para las utilidades, CT art. 97).
create or replace function public.unpaid_leave_units(p_employee uuid, p_from date, p_to date)
returns numeric
language sql stable security definer
set search_path = public
as $$
  select coalesce(sum(public.payroll_day_units(g.d::date)), 0)
    from generate_series(p_from::timestamp, p_to::timestamp, interval '1 day') g(d)
   where p_from <= p_to
     and exists (select 1 from public.employee_leaves l
                  where l.employee_id = p_employee and l.paid_by = 'sin_pago'
                    and g.d::date between l.starts_on and l.ends_on);
$$;
revoke all on function public.unpaid_leave_units(uuid, date, date) from public, anon, authenticated;

create or replace function public.employee_earnings_months(p_employee uuid, p_from date, p_to date)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_month_days constant numeric := 30;
  v_e         public.employees%rowtype;
  v_p         public.employee_payroll%rowtype;
  v_out       jsonb := '[]'::jsonb;
  v_m         date;
  v_m_end     date;
  v_seg_from  date;
  v_seg_to    date;
  v_win_from  date;
  v_win_to    date;
  v_seg_units numeric;
  v_win_units numeric;
  v_ratio     numeric;
  v_paid      numeric;
  v_gross     numeric;
  v_fr        numeric;
  v_d13       boolean;
  v_d14       boolean;
  v_factor    numeric;
  v_slip      record;
  v_anniv     date;
begin
  select * into v_e from public.employees where id = p_employee;
  select * into v_p from public.employee_payroll where employee_id = p_employee;
  if v_e.id is null or v_p.employee_id is null or p_to < p_from then
    return v_out;
  end if;
  for v_m in select g::date from generate_series(date_trunc('month', p_from::timestamp),
                                                 date_trunc('month', p_to::timestamp), interval '1 month') g loop
    v_m_end := (v_m + interval '1 month' - interval '1 day')::date;
    -- Solo el aprovisionamiento cuenta como mes acumulado (el pago del
    -- décimo, d1x_accumulated, cierra el periodo; no se suma de nuevo).
    select s.id, s.gross, s.paid_days, s.snapshot, s.branch_id, r.status as run_status,
           exists (select 1 from public.payroll_lines l where l.slip_id = s.id and l.concept = 'd13_provision') as d13_acc,
           exists (select 1 from public.payroll_lines l where l.slip_id = s.id and l.concept = 'd14_provision') as d14_acc,
           (select coalesce(sum(l.amount), 0) from public.payroll_lines l
             where l.slip_id = s.id and l.concept in ('reserve_fund_monthly', 'reserve_fund_iess')) as fr
      into v_slip
      from public.payroll_slips s join public.payroll_runs r on r.id = s.run_id
     where s.employee_id = p_employee and r.period = v_m;
    -- Un mes con rol vale por sí mismo (también el de un ingreso anterior de
    -- la misma persona); uno sin rol se estima solo dentro del ingreso
    -- vigente y hasta la salida.
    v_seg_from := greatest(v_m, p_from, case when v_slip.id is not null
                                             then coalesce((v_slip.snapshot->>'hired_on')::date, v_e.hired_on)
                                             else v_e.hired_on end);
    v_seg_to := least(v_m_end, p_to, case when v_slip.id is not null
                                          then coalesce((v_slip.snapshot->>'terminated_on')::date, v_m_end)
                                          else coalesce(v_e.terminated_on, v_m_end) end);
    continue when v_seg_to < v_seg_from;
    select coalesce(sum(public.payroll_day_units(g.d::date)), 0) into v_seg_units
      from generate_series(v_seg_from::timestamp, v_seg_to::timestamp, interval '1 day') g(d);
    if v_slip.id is not null then
      -- El rol pagó lo que va del ingreso (o el 1) a la salida (o el fin de
      -- mes): si el tramo pedido es más corto, se prorratea.
      v_win_from := greatest(v_m, coalesce((v_slip.snapshot->>'hired_on')::date, v_e.hired_on));
      v_win_to := least(v_m_end, coalesce((v_slip.snapshot->>'terminated_on')::date, v_m_end));
      select coalesce(sum(public.payroll_day_units(g.d::date)), 0) into v_win_units
        from generate_series(v_win_from::timestamp, v_win_to::timestamp, interval '1 day') g(d);
      v_ratio := case when v_win_units > 0 then least(1, v_seg_units / v_win_units) else 1 end;
      v_paid := round(v_slip.paid_days * v_ratio, 2);
      v_gross := round(v_slip.gross * v_ratio, 2);
      v_fr := round(v_slip.fr * v_ratio, 2);
      v_factor := coalesce((v_slip.snapshot->>'hours_per_week')::numeric, v_p.hours_per_week)
                  / public.legal_num('weekly_hours', p_to);
      v_out := v_out || jsonb_build_object('month', v_m, 'from', v_seg_from, 'to', v_seg_to, 'days', v_seg_units,
        'unpaid_days', public.unpaid_leave_units(p_employee, v_seg_from, v_seg_to),
        'paid_days', v_paid, 'gross', v_gross, 'factor', v_factor, 'd13_accumulated', v_slip.d13_acc,
        'd14_accumulated', v_slip.d14_acc, 'reserve_fund', v_fr, 'source', 'slip', 'run_status', v_slip.run_status,
        'legal_entity_id', public.slip_legal_entity(v_slip.id));
    else
      v_paid := public.payroll_paid_units(p_employee, v_seg_from, v_seg_to);
      v_gross := round(v_p.base_salary * v_paid / c_month_days, 2);
      v_anniv := (v_e.hired_on
                  + make_interval(months => (public.legal_num('reserve_fund_from_month', p_to) - 1)::int))::date;
      v_fr := case when v_anniv <= v_seg_from
                   then round(v_gross * public.legal_num('reserve_fund_pct', p_to) / 100, 2) else 0 end;
      v_out := v_out || jsonb_build_object('month', v_m, 'from', v_seg_from, 'to', v_seg_to, 'days', v_seg_units,
        'unpaid_days', public.unpaid_leave_units(p_employee, v_seg_from, v_seg_to),
        'paid_days', v_paid, 'gross', v_gross, 'factor', v_p.hours_per_week / public.legal_num('weekly_hours', p_to),
        'd13_accumulated', v_p.d13_mode = 'accumulated', 'd14_accumulated', v_p.d14_mode = 'accumulated',
        'reserve_fund', v_fr, 'source', 'estimate', 'run_status', null,
        'legal_entity_id', (select b.legal_entity_id from public.branches b where b.id = v_e.branch_id));
    end if;
  end loop;
  return v_out;
end $$;
revoke all on function public.employee_earnings_months(uuid, date, date) from public, anon, authenticated;

-- El saldo de vacaciones por año de servicio a una fecha (CT arts. 69 a 76):
-- de cada año, los días con derecho (15, más uno por año desde el sexto
-- hasta 15 más; un adolescente 20 o 18), los devengados (proporcionales a
-- lo trabajado), los gozados (las novedades de vacaciones, del año más
-- antiguo al más nuevo), los que faltan y su valor (lo ganado en el año /
-- 24, proporcional a los días con derecho y a los que faltan). Los días
-- de la ley se leen a la fecha del saldo.
create or replace function public.employee_vacation_balance(p_employee uuid, p_on date)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_year_days constant numeric := 360;
  v_e          public.employees%rowtype;
  v_years      jsonb := '[]'::jsonb;
  v_warn       jsonb := '[]'::jsonb;
  v_k          int := 1;
  v_from       date;
  v_to         date;
  v_seg_to     date;
  v_base       numeric;
  v_ent        numeric;
  v_acc        numeric;
  v_earn       numeric;
  v_taken_left numeric;
  v_taken      numeric;
  v_unused     numeric;
  v_value      numeric;
  v_age        int;
  v_divisor    numeric;
  v_pending_complete int := 0;
  v_available  numeric := 0;
  v_value_complete numeric := 0;
  v_acc_current numeric := 0;
  v_value_current numeric := 0;
  v_settled    date;
  v_settled_end date;
begin
  select * into v_e from public.employees where id = p_employee;
  if v_e.id is null or p_on < v_e.hired_on then
    return jsonb_build_object('years', '[]'::jsonb, 'warnings', '[]'::jsonb);
  end if;
  v_divisor := public.legal_num('vacation_divisor', p_on);
  select ep.vacations_settled_until into v_settled from public.employee_payroll ep where ep.employee_id = p_employee;
  -- Lo que está al día llega al fin del último año de servicio que termina
  -- en esa fecha o antes: lo gozado después (también dentro del año en
  -- curso) se descuenta de su año (critic-04).
  select max(y.e) into v_settled_end
    from (select (v_e.hired_on + make_interval(years => k) - interval '1 day')::date as e
            from generate_series(1, greatest(1, extract(year from age(coalesce(v_settled, v_e.hired_on), v_e.hired_on))::int + 1)) k) y
   where v_settled is not null and y.e <= v_settled;
  -- Días gozados hasta la fecha (días corridos de las novedades de
  -- vacaciones), sin las de los años que ya están al día.
  select coalesce(sum(least(l.ends_on, p_on) - l.starts_on + 1), 0) into v_taken_left
    from public.employee_leaves l
   where l.employee_id = p_employee and l.kind = 'vacaciones' and l.starts_on <= p_on
     and (v_settled_end is null or l.starts_on > v_settled_end);
  loop
    v_from := (v_e.hired_on + make_interval(years => v_k - 1))::date;
    exit when v_from > p_on;
    v_to := (v_e.hired_on + make_interval(years => v_k) - interval '1 day')::date;
    v_seg_to := least(v_to, p_on);
    v_age := public.age_on(v_e.birth_date, v_from);
    v_base := public.legal_num('vacation_base_days', p_on);
    v_ent := case when v_age < public.legal_num('vacation_minor_split_age', p_on)
                    then public.legal_num('vacation_minor_under16_days', p_on)
                  when v_age < public.legal_num('adult_age', p_on) then public.legal_num('vacation_minor_16_17_days', p_on)
                  else v_base + least(greatest(v_k - public.legal_num('vacation_extra_after_years', p_on), 0),
                                      public.legal_num('vacation_extra_max_days', p_on)) end;
    v_acc := round(v_ent * public.days_360(v_from, v_seg_to) / c_year_days, 4);
    if v_settled_end is not null and v_to <= v_settled_end then
      -- Año al día (gozado o pagado antes del sistema): no queda nada que
      -- valorar, así que no hace falta lo ganado (ni parámetros de esos años).
      v_earn := 0;
      v_taken := v_acc;
    else
      select coalesce(sum((m->>'gross')::numeric), 0) into v_earn
        from jsonb_array_elements(public.employee_earnings_months(p_employee, v_from, v_seg_to)) m;
      v_taken := least(v_taken_left, v_acc);
      v_taken_left := v_taken_left - v_taken;
    end if;
    v_unused := v_acc - v_taken;
    v_value := case when v_acc > 0 then round(v_earn / v_divisor * v_ent / v_base * v_unused / v_acc, 2) else 0 end;
    v_years := v_years || jsonb_build_object('year', v_k, 'from', v_from, 'to', v_to, 'complete', v_to <= p_on,
      'settled', v_settled_end is not null and v_to <= v_settled_end,
      'entitled', v_ent, 'accrued', v_acc, 'taken', v_taken, 'unused', v_unused, 'earnings', v_earn,
      'value', v_value, 'minor', v_age < public.legal_num('adult_age', p_on));
    if v_to <= p_on then
      v_available := v_available + v_unused;
      v_value_complete := v_value_complete + v_value;
      if v_unused > 0 then v_pending_complete := v_pending_complete + 1; end if;
    else
      v_acc_current := v_unused;
      v_value_current := v_value;
    end if;
    v_k := v_k + 1;
  end loop;
  if v_pending_complete > public.legal_num('vacation_max_accumulation_years', p_on) then
    v_warn := v_warn || to_jsonb(format('Hay %s años de vacaciones sin gozar: la ley permite acumular hasta %s (CT art. 75).',
                v_pending_complete, public.legal_num('vacation_max_accumulation_years', p_on)));
  end if;
  if v_taken_left > 0 then
    v_warn := v_warn || to_jsonb(format('Gozó %s días de vacaciones antes de devengarlos (anticipadas).', trim_scale(v_taken_left)));
  end if;
  return jsonb_build_object('years', v_years, 'settled_until', v_settled,
    'available_days', v_available, 'value_complete', v_value_complete,
    'accrued_current', v_acc_current, 'value_current', v_value_current, 'warnings', v_warn);
end $$;
revoke all on function public.employee_vacation_balance(uuid, date) from public, anon, authenticated;

-- Para las listas: si a una persona le falta un parámetro (por ejemplo, años
-- de servicio de antes del sistema sin «al día hasta»), su saldo dice por
-- qué en vez de tumbar la lista de todos.
create or replace function public.employee_vacation_balance_safe(p_employee uuid, p_on date)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
begin
  return public.employee_vacation_balance(p_employee, p_on) || jsonb_build_object('unavailable', false);
exception when sqlstate 'P0001' then
  -- Sin saldo (no «0 días»): RRHH lo completa; la persona no ve la instrucción.
  return jsonb_build_object('unavailable', true, 'years', '[]'::jsonb, 'available_days', null,
    'accrued_current', null,
    'warnings', jsonb_build_array(sqlerrm || ' Marca hasta cuándo sus vacaciones están al día.'));
end $$;
revoke all on function public.employee_vacation_balance_safe(uuid, date) from public, anon, authenticated;

-- ¿La persona tiene la protección de la ley de discapacidad (ella o como
-- sustituta)? Solo sí o no: el porcentaje no sale de aquí.
create or replace function public.employee_protected_status(p_employee uuid)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select coalesce((select s.disability or s.disability_substitute
                     from public.employee_sensitive s where s.employee_id = p_employee), false);
$$;
revoke all on function public.employee_protected_status(uuid) from public, anon, authenticated;


-- ---------------------------------------------------------------------
-- 4) La liquidación (cálculo interno, sin escribir nada)
-- ---------------------------------------------------------------------
-- Las claves legales que usa una liquidación; su versión queda guardada.
create or replace function public.termination_param_keys()
returns text[]
language sql immutable
set search_path = ''
as $$
  select array['sbu', 'weekly_hours', 'desahucio_pct', 'desahucio_year_fraction', 'dismissal_min_salaries',
               'dismissal_threshold_years', 'dismissal_max_salaries', 'ineffective_dismissal_salaries',
               'disability_dismissal_salaries', 'vacation_base_days', 'vacation_extra_after_years',
               'vacation_extra_max_days', 'vacation_divisor', 'vacation_max_accumulation_years',
               'vacation_minor_under16_days', 'vacation_minor_16_17_days', 'vacation_art74_surcharge_pct',
               'd13_payment_deadline', 'd14_proration', 'reserve_fund_from_month', 'reserve_fund_pct',
               'employer_pension_partial_years', 'employer_pension_full_years', 'finiquito_registration_days',
               'resignation_notice_days', 'probation_days', 'd13_period_start_month', 'adult_age',
               'vacation_minor_split_age'];
$$;
revoke all on function public.termination_param_keys() from public, anon, authenticated;

-- Una fecha «mes-día» de un parámetro («12-24») en un año.
create or replace function public.legal_month_day(p_key text, p_on date, p_scope text, p_year int)
returns date
language plpgsql stable security definer
set search_path = public
as $$
declare v text := public.legal_param(p_key, p_on, p_scope) #>> '{}';
begin
  if v is null or v !~ '^[0-9]{2}-[0-9]{2}$' then
    raise exception 'Falta el parámetro legal % vigente al %.', p_key, p_on using errcode = 'P0001';
  end if;
  return make_date(p_year, split_part(v, '-', 1)::int, split_part(v, '-', 2)::int);
end $$;
revoke all on function public.legal_month_day(text, date, text, int) from public, anon, authenticated;

-- Las opciones de una salida (g13sec-7): solo las conocidas, con su tipo;
-- la remuneración a mano, mayor que cero, con tope y con su nota. Devuelve
-- el mensaje del error o null.
create or replace function public.termination_options_error(p_opts jsonb)
returns text
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_max_salary constant numeric := 100000;
  v_key  text;
  v_over numeric;
begin
  if p_opts is null or jsonb_typeof(p_opts) <> 'object' then
    return 'Las opciones de la salida no son válidas.';
  end if;
  for v_key in select jsonb_object_keys(p_opts) loop
    if v_key not in ('prev_d13_paid', 'prev_d14_paid', 'vacation_art74', 'reference_override', 'override_note', 'notice_on') then
      return format('Opción desconocida: %s.', v_key);
    end if;
    if v_key in ('prev_d13_paid', 'prev_d14_paid', 'vacation_art74') and jsonb_typeof(p_opts->v_key) <> 'boolean' then
      return 'Las opciones de sí o no van como sí o no.';
    end if;
  end loop;
  if p_opts ? 'reference_override' and jsonb_typeof(p_opts->'reference_override') <> 'null' then
    v_over := public.try_numeric(p_opts->>'reference_override');
    if v_over is null or v_over <= 0 or v_over > c_max_salary then
      return 'La remuneración de referencia a mano va de más de 0 hasta el tope de un sueldo.';
    end if;
    if char_length(btrim(coalesce(p_opts->>'override_note', ''))) not between 5 and 300 then
      return 'Explica por qué corriges a mano la remuneración de referencia (de 5 a 300 caracteres).';
    end if;
  end if;
  return null;
end $$;
revoke all on function public.termination_options_error(jsonb) from public, anon, authenticated;

-- Lo que corresponde al salir (D34: solo lo propio de la salida; el último
-- mes va en la nómina de G12). Devuelve el tiempo de servicio, la
-- remuneración de referencia, los rubros con su fórmula, los totales, las
-- notas, los avisos y la versión de cada parámetro.
create or replace function public.termination_compute(p_employee uuid, p_on date, p_cause text, p_opts jsonb)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_year_days          constant numeric := 360;
  c_year_months        constant numeric := 12;
  c_month_days         constant numeric := 30;
  c_year_calendar_days constant numeric := 365;
  v_e        public.employees%rowtype;
  v_p        public.employee_payroll%rowtype;
  v_scope    text;
  v_params   jsonb := '{}'::jsonb;
  v_key      text;
  v_d360     int;
  v_years    numeric;
  v_full     int;
  v_r        numeric;
  v_r_source text;
  v_best     numeric;
  v_lines    jsonb := '[]'::jsonb;
  v_notes    jsonb := '[]'::jsonb;
  v_warn     jsonb := '[]'::jsonb;
  v_sbu      numeric;
  v_from     date;
  v_prev_from date;
  v_prev_to  date;
  v_deadline date;
  v_base     numeric;
  v_units    numeric;
  v_amt      numeric;
  v_months   int;
  v_n        numeric;
  v_frac     text;
  v_prorate  text;
  v_d14_start int;
  v_d13_start int;
  v_vac      jsonb;
  v_y        jsonb;
  v_estimated int;
  v_income   numeric;
  v_deduct   numeric;
  v_after    date;
  v_start    date;
  v_base_prev numeric;
  v_units_prev numeric;
  v_closed   text;
begin
  select * into v_e from public.employees where id = p_employee;
  select * into v_p from public.employee_payroll where employee_id = p_employee;
  if v_e.id is null or v_p.employee_id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa ficha no existe o no tiene sueldo.');
  end if;
  if public.termination_options_error(p_opts) is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', public.termination_options_error(p_opts));
  end if;
  -- La región del día de la salida (la historia), no la de hoy: con ella
  -- se cuentan los periodos del décimo cuarto (revisión de G14b, mdt-3).
  v_scope := public.labor_scope(coalesce(public.employee_branch_on(p_employee, p_on), v_e.branch_id));
  foreach v_key in array public.termination_param_keys() loop
    if public.legal_param_full(v_key, p_on, v_scope) is null then
      raise exception 'Falta el parámetro legal % vigente al %.', v_key, p_on using errcode = 'P0001';
    end if;
    v_params := v_params || jsonb_build_object(v_key, public.legal_param_full(v_key, p_on, v_scope));
  end loop;
  v_params := v_params || jsonb_build_object(
    'd14_period_start_month@' || v_scope, public.legal_param_full('d14_period_start_month', p_on, v_scope),
    'd14_payment_deadline@' || v_scope, public.legal_param_full('d14_payment_deadline', p_on, v_scope));
  v_sbu := public.legal_num('sbu', p_on);

  -- Tiempo de servicio (comercial, 360 días al año).
  v_d360 := public.days_360(v_e.hired_on, p_on);
  v_years := round(v_d360 / c_year_days, 4);
  v_full := floor(v_d360 / c_year_days)::int;

  -- Remuneración de referencia (CT arts. 95, 185 y 188): lo ganado en el
  -- último mes completo con rol de los 12 últimos (sin décimos ni fondos);
  -- si no hay, el sueldo de la ficha. Se puede corregir a mano con nota.
  select s.gross into v_r
    from public.payroll_slips s join public.payroll_runs r on r.id = s.run_id
   where s.employee_id = p_employee and s.paid_days >= c_month_days
     and r.period > (p_on - interval '12 months')::date and r.period <= p_on
   order by r.period desc limit 1;
  v_r_source := case when v_r is null then 'record' else 'slip' end;
  v_r := coalesce(v_r, v_p.base_salary);
  if public.try_numeric(p_opts->>'reference_override') is not null then
    v_r := round(public.try_numeric(p_opts->>'reference_override'), 2);
    v_r_source := 'override';
    v_notes := v_notes || to_jsonb(format('Remuneración de referencia corregida a mano: %s.', btrim(p_opts->>'override_note')));
  end if;
  -- La mejor remuneración mensual completa de todo el tiempo de servicio
  -- (Ley de las Personas con Discapacidad, art. 56, sin ventana: pregunta 38
  -- de docs/25 §8), nunca menos que R.
  select max(s.gross) into v_best
    from public.payroll_slips s join public.payroll_runs r on r.id = s.run_id
   where s.employee_id = p_employee and s.paid_days >= c_month_days
     and r.period >= date_trunc('month', v_e.hired_on::timestamp)::date and r.period <= p_on;
  v_best := greatest(coalesce(v_best, v_r), v_r);

  -- Décimos acumulados (D34): lo aprovisionado desde su último pago, en
  -- cualquier nómina de la persona (también una sin cerrar: esa nómina lo
  -- paga), y como mucho desde el periodo anterior. Un mes con rol cuenta
  -- siempre (está aprovisionado y no se pagó); uno estimado del periodo
  -- anterior, solo si su fecha límite no pasó. Si cambió la región, lo
  -- aprovisionado bajo la anterior también se paga (D32). Que el periodo
  -- anterior ya se pagó por fuera lo declara RRHH (prev_d13_paid).
  v_d13_start := public.legal_num('d13_period_start_month', p_on)::int;
  v_from := make_date(case when extract(month from p_on) >= v_d13_start then extract(year from p_on)::int
                           else extract(year from p_on)::int - 1 end, v_d13_start, 1);
  v_prev_from := (v_from - interval '1 year')::date;
  v_deadline := public.legal_month_day('d13_payment_deadline', p_on, 'EC', extract(year from v_from - 1)::int);
  select (max(r.period) + interval '1 month')::date into v_after
    from public.payroll_slips s join public.payroll_runs r on r.id = s.run_id
   where s.employee_id = p_employee and r.period <= p_on
     and exists (select 1 from public.payroll_lines l where l.slip_id = s.id and l.concept = 'd13_accumulated');
  v_start := greatest(v_prev_from, v_e.hired_on, coalesce(v_after, v_prev_from));
  select coalesce(sum((m->>'gross')::numeric) filter (where (m->>'month')::date >= v_from), 0),
         coalesce(sum((m->>'gross')::numeric) filter (where (m->>'month')::date < v_from
                                                         and (m->>'source' = 'slip' or p_on <= v_deadline)), 0)
    into v_base, v_base_prev
    from jsonb_array_elements(public.employee_earnings_months(p_employee, v_start, p_on)) m
   where (m->>'d13_accumulated')::boolean;
  if v_base > 0 then
    v_lines := v_lines || jsonb_build_object('concept', 'd13_proportional', 'base', v_base,
      'amount', round(v_base / c_year_months, 2),
      'formula', format('%s acumulado desde el %s / 12', v_base, to_char(greatest(v_from, v_start), 'DD/MM/YYYY')),
      'meta', jsonb_build_object('from', greatest(v_from, v_start), 'to', p_on));
  end if;
  if v_base_prev > 0 and not coalesce((p_opts->>'prev_d13_paid')::boolean, false) then
    v_lines := v_lines || jsonb_build_object('concept', 'd13_previous', 'base', v_base_prev,
      'amount', round(v_base_prev / c_year_months, 2), 'formula', format('%s del periodo anterior sin pagar / 12', v_base_prev),
      'meta', jsonb_build_object('from', v_start, 'to', v_from - 1));
    v_notes := v_notes || to_jsonb('Incluye décimo tercero de antes del periodo en curso que no consta pagado en el sistema.'::text);
  elsif v_base_prev > 0 then
    v_notes := v_notes || to_jsonb('RRHH declaró pagado por fuera el décimo tercero del periodo anterior.'::text);
  end if;

  -- Décimo cuarto, igual, con el SBU vigente y la región de hoy para el
  -- periodo en curso.
  v_d14_start := public.legal_num('d14_period_start_month', p_on, v_scope)::int;
  v_prorate := public.legal_choice('d14_proration', p_on, 'EC', array['commercial_days', 'calendar_days']);
  v_from := make_date(case when extract(month from p_on) >= v_d14_start then extract(year from p_on)::int
                           else extract(year from p_on)::int - 1 end, v_d14_start, 1);
  v_prev_from := (v_from - interval '1 year')::date;
  v_deadline := public.legal_month_day('d14_payment_deadline', p_on, v_scope, extract(year from v_from)::int);
  select (max(r.period) + interval '1 month')::date into v_after
    from public.payroll_slips s join public.payroll_runs r on r.id = s.run_id
   where s.employee_id = p_employee and r.period <= p_on
     and exists (select 1 from public.payroll_lines l where l.slip_id = s.id and l.concept = 'd14_accumulated');
  v_start := greatest(v_prev_from, v_e.hired_on, coalesce(v_after, v_prev_from));
  select coalesce(sum(u) filter (where mo >= v_from), 0),
         coalesce(sum(u) filter (where mo < v_from and (src = 'slip' or p_on <= v_deadline)), 0)
    into v_units, v_units_prev
    from (select (m->>'month')::date as mo, m->>'source' as src,
                 case when v_prorate = 'calendar_days'
                      then ((m->>'to')::date - (m->>'from')::date + 1)
                           * (m->>'paid_days')::numeric / nullif((m->>'days')::numeric, 0) * (m->>'factor')::numeric
                      else (m->>'paid_days')::numeric / c_month_days * (m->>'factor')::numeric end as u
            from jsonb_array_elements(public.employee_earnings_months(p_employee, v_start, p_on)) m
           where (m->>'d14_accumulated')::boolean) x;
  -- Con días de calendario, el divisor es el largo real del periodo (366 si
  -- tiene un 29 de febrero).
  v_amt := round(v_sbu * v_units / case when v_prorate = 'calendar_days'
                                       then ((v_from + interval '1 year')::date - v_from) else c_year_months end, 2);
  if v_amt > 0 then
    v_lines := v_lines || jsonb_build_object('concept', 'd14_proportional', 'quantity', round(v_units, 4), 'amount', v_amt,
      'meta', jsonb_build_object('from', greatest(v_from, v_start), 'to', p_on),
      'formula', case when v_prorate = 'calendar_days'
                      then format('%s × %s días / %s', v_sbu, trim_scale(round(v_units, 4)), (v_from + interval '1 year')::date - v_from)
                      else format('%s × %s meses / 12', v_sbu, trim_scale(round(v_units, 4))) end);
  end if;
  v_amt := round(v_sbu * v_units_prev / case when v_prorate = 'calendar_days'
                                            then (v_from - v_prev_from) else c_year_months end, 2);
  if v_amt > 0 and not coalesce((p_opts->>'prev_d14_paid')::boolean, false) then
    v_lines := v_lines || jsonb_build_object('concept', 'd14_previous', 'quantity', round(v_units_prev, 4), 'amount', v_amt,
      'meta', jsonb_build_object('from', v_start, 'to', v_from - 1),
      'formula', case when v_prorate = 'calendar_days'
                      then format('%s × %s días / %s', v_sbu, trim_scale(round(v_units_prev, 4)), v_from - v_prev_from)
                      else format('%s × %s meses / 12', v_sbu, trim_scale(round(v_units_prev, 4))) end);
    v_notes := v_notes || to_jsonb('Incluye décimo cuarto de antes del periodo en curso que no consta pagado en el sistema.'::text);
  elsif v_amt > 0 then
    v_notes := v_notes || to_jsonb('RRHH declaró pagado por fuera el décimo cuarto del periodo anterior.'::text);
  end if;

  -- Vacaciones no gozadas (por año completo) y proporcionales (el año en curso).
  v_vac := public.employee_vacation_balance(p_employee, p_on);
  v_warn := v_warn || coalesce(v_vac->'warnings', '[]'::jsonb);
  for v_y in select y from jsonb_array_elements(v_vac->'years') y loop
    continue when (v_y->>'unused')::numeric <= 0 or (v_y->>'value')::numeric <= 0;
    v_lines := v_lines || jsonb_build_object(
      'concept', case when (v_y->>'complete')::boolean then 'vacation_unused' else 'vacation_proportional' end,
      'quantity', round((v_y->>'unused')::numeric, 4), 'base', (v_y->>'earnings')::numeric,
      'amount', (v_y->>'value')::numeric,
      'formula', format('%s / %s × %s / %s × %s días', (v_y->>'earnings'), trim_scale(public.legal_num('vacation_divisor', p_on)),
                        trim_scale((v_y->>'entitled')::numeric), trim_scale(public.legal_num('vacation_base_days', p_on)),
                        trim_scale(round((v_y->>'unused')::numeric, 4))),
      'meta', jsonb_build_object('year', (v_y->>'year')::int, 'from', v_y->>'from', 'to', v_y->>'to'));
    if coalesce((p_opts->>'vacation_art74')::boolean, false) and (v_y->>'complete')::boolean then
      v_lines := v_lines || jsonb_build_object('concept', 'vacation_art74_surcharge',
        'amount', round((v_y->>'value')::numeric * public.legal_num('vacation_art74_surcharge_pct', p_on) / 100, 2),
        'formula', format('%s × %s %% (vacaciones negadas, CT art. 74)', (v_y->>'value'),
                          trim_scale(public.legal_num('vacation_art74_surcharge_pct', p_on))),
        'meta', jsonb_build_object('year', (v_y->>'year')::int));
    end if;
  end loop;

  -- Desahucio (CT art. 185): 25 % de la remuneración por año de servicio.
  if p_cause in ('resignation', 'mutual_agreement', 'unjustified_dismissal', 'ineffective_dismissal', 'disability_dismissal') then
    v_frac := public.legal_choice('desahucio_year_fraction', p_on, 'EC', array['complete_years', 'proportional']);
    v_n := case when v_frac = 'proportional' then v_years else v_full end;
    v_amt := round(public.legal_num('desahucio_pct', p_on) / 100 * v_r * v_n, 2);
    if v_amt > 0 then
      v_lines := v_lines || jsonb_build_object('concept', 'desahucio', 'quantity', v_n, 'base', v_r, 'amount', v_amt,
        'formula', format('%s %% × %s × %s años', trim_scale(public.legal_num('desahucio_pct', p_on)), v_r, trim_scale(v_n)));
    elsif v_n = 0 then
      v_notes := v_notes || to_jsonb('Sin desahucio: no hay años completos de servicio.'::text);
    end if;
  end if;
  -- Despido intempestivo (CT art. 188): 3 sueldos hasta 3 años; después, uno
  -- por año (la fracción cuenta como año) hasta 25.
  if p_cause in ('unjustified_dismissal', 'ineffective_dismissal', 'disability_dismissal') then
    v_months := case when v_years <= public.legal_num('dismissal_threshold_years', p_on)
                     then public.legal_num('dismissal_min_salaries', p_on)::int
                     else least(ceil(v_years), public.legal_num('dismissal_max_salaries', p_on))::int end;
    v_lines := v_lines || jsonb_build_object('concept', 'dismissal_indemnity', 'quantity', v_months, 'base', v_r,
      'amount', round(v_months * v_r, 2), 'formula', format('%s sueldos × %s (%s años de servicio)', v_months, v_r, trim_scale(v_years)));
  end if;
  if p_cause = 'ineffective_dismissal' then
    v_n := public.legal_num('ineffective_dismissal_salaries', p_on);
    v_lines := v_lines || jsonb_build_object('concept', 'ineffective_dismissal_indemnity', 'quantity', v_n, 'base', v_r,
      'amount', round(v_n * v_r, 2), 'formula', format('%s sueldos × %s (CT art. 195.3)', trim_scale(v_n), v_r));
    v_warn := v_warn || to_jsonb('Despido ineficaz: que la indemnización general incluya el desahucio es PROBABLE; confírmalo con el abogado.'::text);
  end if;
  if p_cause = 'disability_dismissal' then
    v_n := public.legal_num('disability_dismissal_salaries', p_on);
    v_lines := v_lines || jsonb_build_object('concept', 'disability_indemnity', 'quantity', v_n, 'base', v_best,
      'amount', round(v_n * v_best, 2), 'formula', format('%s × la mejor remuneración %s (Ley de las Personas con Discapacidad, art. 56)', trim_scale(v_n), v_best));
  end if;

  -- Avisos.
  select count(*) into v_estimated
    from jsonb_array_elements(public.employee_earnings_months(p_employee, greatest((p_on - interval '1 year')::date, v_e.hired_on), p_on)) m
   where m->>'source' = 'estimate';
  if v_estimated > 0 then
    v_warn := v_warn || to_jsonb(format('%s meses (o partes de mes) de los últimos 12 no pasaron por la nómina: se estimaron con el sueldo de la ficha.', v_estimated));
  end if;
  -- Una nómina cerrada que le pagó más allá de la salida (uidocs-3): queda en
  -- la liquidación para que quien revisa y quien aprueba lo vean.
  select string_agg(to_char(r.period, 'MM/YYYY'), ', ' order by r.period) into v_closed
    from public.payroll_runs r join public.payroll_slips s on s.run_id = r.id and s.employee_id = p_employee
   where r.status = 'closed'
     and (r.period > date_trunc('month', p_on::timestamp)::date
          or (r.period = date_trunc('month', p_on::timestamp)::date
              and coalesce((s.snapshot->>'terminated_on')::date,
                           (r.period + interval '1 month' - interval '1 day')::date) > p_on));
  if v_closed is not null then
    v_warn := v_warn || to_jsonb(format(
      'Las nóminas cerradas de %s le pagaron más allá de la salida: descuenta lo pagado de más en la liquidación (con su autorización escrita).',
      v_closed));
  end if;
  if not exists (select 1 from public.payroll_runs r join public.payroll_slips s on s.run_id = r.id
                  where s.employee_id = p_employee and r.period = date_trunc('month', p_on::timestamp)::date) then
    v_notes := v_notes || to_jsonb('El sueldo de los días trabajados del último mes va en la nómina de ese mes (todavía no existe).'::text);
  end if;
  if v_p.contract_type <> 'indefinido' then
    v_warn := v_warn || to_jsonb('El contrato no es indefinido: revisa si corresponde otra causa o alguna regla propia del contrato.'::text);
  end if;
  -- Periodo de prueba (CT art. 15): una salida antes se registra como «otra».
  if p_on - v_e.hired_on < public.legal_num('probation_days', p_on) and p_cause <> 'other' then
    v_warn := v_warn || to_jsonb('Salió en el periodo de prueba: normalmente se registra como «otra causa», sin indemnizaciones.'::text);
  end if;
  if public.age_on(v_e.birth_date, p_on) < public.legal_num('adult_age', p_on) then
    v_warn := v_warn || to_jsonb('Es adolescente: revisa las reglas especiales con el contador.'::text);
  end if;
  if v_scope = 'EC-insular' then
    v_warn := v_warn || to_jsonb('Galápagos: el ajuste con el IPCEG no se aplica solo (DUDOSO).'::text);
  end if;
  -- Lo que se guarda no dice si la persona tiene discapacidad (dato de
  -- salud, hr.sensitive): el aviso es el mismo para todo despido; quien
  -- puede ver datos sensibles recibe aparte la pista (termination_sensitive_hint).
  if p_cause = 'unjustified_dismissal' then
    v_warn := v_warn || to_jsonb('Antes de un despido revisa con RRHH los datos sensibles: una protección especial (discapacidad o sustitución) cambia la causa y la indemnización.'::text);
    if exists (select 1 from public.employee_leaves l
                where l.employee_id = p_employee and l.kind in ('maternidad', 'lactancia')
                  and p_on between l.starts_on and l.ends_on) then
      v_warn := v_warn || to_jsonb('La salida cae en una licencia de maternidad o en la lactancia: el despido sería ineficaz (CT art. 195.1); revisa la causa con el abogado.'::text);
    end if;
  end if;
  if p_cause = 'resignation' and public.try_date(p_opts->>'notice_on') is null then
    v_warn := v_warn || to_jsonb('Sin fecha de aviso: el desahucio corresponde a la renuncia con aviso (CT arts. 184 y 185); sin aviso, revisa el art. 190 con el abogado.'::text);
  end if;
  if p_cause = 'resignation' and public.try_date(p_opts->>'notice_on') is not null
     and p_on - public.try_date(p_opts->>'notice_on') < public.legal_num('resignation_notice_days', p_on) then
    v_warn := v_warn || to_jsonb(format('El aviso de la renuncia llegó con menos de %s días (CT art. 184).',
                                        trim_scale(public.legal_num('resignation_notice_days', p_on))));
  end if;
  if v_years >= public.legal_num('employer_pension_full_years', p_on) then
    v_warn := v_warn || to_jsonb(format('Con %s años o más hay jubilación patronal completa (CT art. 216): es un cálculo actuarial aparte.',
                                        trim_scale(public.legal_num('employer_pension_full_years', p_on))));
  elsif v_years >= public.legal_num('employer_pension_partial_years', p_on) and p_cause <> 'resignation' then
    v_warn := v_warn || to_jsonb(format('Con %s años o más, el despido da jubilación patronal proporcional (CT art. 188): es un cálculo actuarial aparte.',
                                        trim_scale(public.legal_num('employer_pension_partial_years', p_on))));
  end if;
  if exists (select 1 from jsonb_array_elements(v_lines) l where l->>'concept' in ('vacation_unused', 'vacation_proportional')) then
    v_notes := v_notes || to_jsonb('Las vacaciones pagadas al salir y la reliquidación del IR van al formulario 107: revísalo con el contador.'::text);
  end if;

  -- Posición y lado de cada rubro (todos son ingresos; los descuentos son manuales).
  select coalesce(jsonb_agg(l || jsonb_build_object('side', 'income', 'position', o) order by o), '[]'::jsonb)
    into v_lines from jsonb_array_elements(v_lines) with ordinality as t(l, o);
  select coalesce(sum((l->>'amount')::numeric), 0) into v_income from jsonb_array_elements(v_lines) l;
  v_deduct := 0;
  return jsonb_build_object('ok', true,
    'service', jsonb_build_object('days_360', v_d360, 'years', v_full, 'years_decimal', v_years,
                                  'from', v_e.hired_on, 'to', p_on),
    'reference_remuneration', v_r, 'reference_source', v_r_source, 'best_remuneration', v_best,
    'lines', v_lines, 'income_total', v_income, 'deduction_total', v_deduct, 'net', v_income - v_deduct,
    'notes', v_notes, 'warnings', v_warn, 'params', v_params);
end $$;
revoke all on function public.termination_compute(uuid, date, text, jsonb) from public, anon, authenticated;

-- Huella de lo que mueve una liquidación: la ficha y su sucursal, el sueldo,
-- los datos de discapacidad, las novedades, los roles de pago y los valores
-- legales del día de salida. Si cambia después de calcular, la salida no se
-- revisa ni se aprueba sin recalcular.
create or replace function public.termination_inputs_fingerprint(p_id uuid)
returns text
language sql stable security definer
set search_path = public
as $$
  select md5(concat_ws('|',
    (select concat_ws(':', e.hired_on, e.birth_date, e.branch_id, b.labor_region, b.legal_entity_id)
       from public.employees e join public.branches b on b.id = e.branch_id where e.id = t.employee_id),
    (select ep.updated_at::text from public.employee_payroll ep where ep.employee_id = t.employee_id),
    (select coalesce(s.updated_at::text, '') from public.employee_sensitive s where s.employee_id = t.employee_id),
    (select count(*) || ':' || coalesce(max(l.created_at)::text, '')
       from public.employee_leaves l where l.employee_id = t.employee_id),
    (select count(*) || ':' || coalesce(string_agg(concat_ws(':', r.period, s.gross, s.paid_days,
              coalesce(s.snapshot->>'hours_per_week', ''), coalesce(s.snapshot->>'terminated_on', ''),
              (select string_agg(l.concept, ',' order by l.concept) from public.payroll_lines l
                where l.slip_id = s.id
                  and l.concept in ('d13_provision', 'd13_accumulated', 'd14_provision', 'd14_accumulated'))),
            ',' order by r.period), '')
       from public.payroll_slips s join public.payroll_runs r on r.id = s.run_id where s.employee_id = t.employee_id),
    public.legal_versions_signature(public.termination_param_keys()
                                    || array['d14_period_start_month', 'd14_payment_deadline'],
                                    t.terminated_on, t.terminated_on)))
    from public.employee_terminations t where t.id = p_id;
$$;
revoke all on function public.termination_inputs_fingerprint(uuid) from public, anon, authenticated;

-- Recalcula una salida en borrador: los rubros calculados se reemplazan; los
-- manuales (otros ingresos y descuentos con su nota) se conservan.
create or replace function public.termination_calculate(p_id uuid)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_t   public.employee_terminations%rowtype;
  v_c   jsonb;
  v_pos int;
begin
  select * into v_t from public.employee_terminations where id = p_id for update;
  if v_t.id is null or v_t.status <> 'draft' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Solo se recalcula una salida en borrador.');
  end if;
  v_c := public.termination_compute(v_t.employee_id, v_t.terminated_on, v_t.cause,
           v_t.options || jsonb_build_object('notice_on', v_t.notice_on));
  if not coalesce((v_c->>'ok')::boolean, false) then
    return v_c;
  end if;
  delete from public.employee_termination_lines where termination_id = p_id and source = 'calc';
  insert into public.employee_termination_lines (tenant_id, termination_id, position, concept, side, source, quantity,
    base, amount, formula, meta)
  select v_t.tenant_id, p_id, (l->>'position')::int, l->>'concept', l->>'side', 'calc', (l->>'quantity')::numeric,
         (l->>'base')::numeric, (l->>'amount')::numeric, l->>'formula', coalesce(l->'meta', '{}'::jsonb)
    from jsonb_array_elements(v_c->'lines') l;
  -- Los manuales van después de los calculados.
  select coalesce(max(position), 0) into v_pos from public.employee_termination_lines where termination_id = p_id and source = 'calc';
  update public.employee_termination_lines m set position = v_pos + x.n
    from (select id, row_number() over (order by position, id) as n from public.employee_termination_lines
           where termination_id = p_id and source = 'manual') x
   where m.id = x.id;
  update public.employee_terminations t set
    service = v_c->'service',
    reference_remuneration = (v_c->>'reference_remuneration')::numeric,
    reference_source = v_c->>'reference_source',
    best_remuneration = (v_c->>'best_remuneration')::numeric,
    income_total = coalesce((select sum(amount) from public.employee_termination_lines where termination_id = p_id and side = 'income'), 0),
    deduction_total = coalesce((select sum(amount) from public.employee_termination_lines where termination_id = p_id and side = 'deduction'), 0),
    net = coalesce((select sum(case side when 'income' then amount else -amount end)
                      from public.employee_termination_lines where termination_id = p_id), 0),
    params = v_c->'params', notes = v_c->'notes', warnings = v_c->'warnings',
    snapshot = jsonb_build_object(
      'first_names', e.first_names, 'last_names', e.last_names, 'id_type', e.id_type, 'id_number', e.id_number,
      'hired_on', e.hired_on, 'position', (select jp.name from public.job_positions jp where jp.id = e.position_id),
      -- La sucursal y el RUC del día de la salida (la historia), no los de hoy
      -- (revisión de G14b, hist-5).
      'branch', (select b.name from public.branches b where b.id = public.employee_branch_on(e.id, t.terminated_on)),
      'labor_region', (select b.labor_region from public.branches b
                        where b.id = public.employee_branch_on(e.id, t.terminated_on)),
      'employer', (select le.legal_name from public.legal_entities le
                    where le.id = public.employee_entity_on(e.id, t.terminated_on)),
      'ruc', (select le.ruc from public.legal_entities le where le.id = public.employee_entity_on(e.id, t.terminated_on)),
      'legal_entity_id', public.employee_entity_on(e.id, t.terminated_on),
      'base_salary', ep.base_salary, 'hours_per_week', ep.hours_per_week, 'contract_type', ep.contract_type,
      'd13_mode', ep.d13_mode, 'd14_mode', ep.d14_mode, 'reserve_fund_mode', ep.reserve_fund_mode),
    calculated_at = now(), calculated_by = auth.uid()
    from public.employees e join public.employee_payroll ep on ep.employee_id = e.id
   where t.id = p_id and e.id = t.employee_id;
  update public.employee_terminations set inputs_fingerprint = public.termination_inputs_fingerprint(p_id)
   where id = p_id;
  return jsonb_build_object('ok', true, 'id', p_id);
end $$;
revoke all on function public.termination_calculate(uuid) from public, anon, authenticated;


-- La cuenta del panel de quien sale deja de valer al registrar la salida
-- (docs/25 §6.3): la cuenta del personal queda suspendida o, si no tiene
-- (asignada por correo en G03), sus roles terminan ese día. Devuelve lo que
-- se hizo, para deshacerlo si la salida se cancela. Darla de baja del todo
-- (Auth) sigue en Gerencia → Personal.
create or replace function public.termination_lock_account(p_employee uuid, p_on date)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_user  uuid := (select user_id from public.employees where id = p_employee);
  v_today date := (now() at time zone 'America/Guayaquil')::date;
  v_roles jsonb;
begin
  if v_user is null then
    return '{}'::jsonb;
  end if;
  if exists (select 1 from public.staff_members where user_id = v_user and status = 'active') then
    update public.staff_members set status = 'suspended', updated_at = now() where user_id = v_user;
    perform public.log_audit('staff.account_suspended', 'staff_member',
      (select id::text from public.staff_members where user_id = v_user), jsonb_build_object('reason', 'salida'));
    return jsonb_build_object('account_suspended', true);
  end if;
  -- Como la baja de G04: los roles terminan hoy y los que empezaban después
  -- se quitan (se guardan para devolverlos si la salida se cancela).
  select coalesce(jsonb_agg(to_jsonb(sr)), '[]'::jsonb) into v_roles
    from public.staff_roles sr where sr.user_id = v_user and (sr.ends_on is null or sr.ends_on > v_today);
  update public.staff_roles set ends_on = v_today
   where user_id = v_user and starts_on <= v_today and (ends_on is null or ends_on > v_today);
  delete from public.staff_roles where user_id = v_user and starts_on > v_today;
  perform public.log_audit('staff.roles_ended', 'employee', p_employee::text,
    jsonb_build_object('reason', 'salida', 'roles', jsonb_array_length(v_roles)));
  return jsonb_build_object('roles_ended', v_roles);
end $$;
revoke all on function public.termination_lock_account(uuid, date) from public, anon, authenticated;

create or replace function public.termination_unlock_account(p_employee uuid, p_state jsonb)
returns void
language plpgsql security definer
set search_path = public
as $$
declare
  v_user uuid := (select user_id from public.employees where id = p_employee);
  v_r    jsonb;
begin
  if v_user is null then
    return;
  end if;
  if coalesce((p_state->>'account_suspended')::boolean, false) then
    update public.staff_members set status = 'active', updated_at = now()
     where user_id = v_user and status = 'suspended';
  end if;
  for v_r in select * from jsonb_array_elements(coalesce(p_state->'roles_ended', '[]'::jsonb)) loop
    update public.staff_roles set ends_on = (v_r->>'ends_on')::date where id = (v_r->>'id')::uuid;
    if not found then
      insert into public.staff_roles (id, tenant_id, user_id, role_id, branch_id, org_unit_id, starts_on, ends_on,
        created_by, created_at)
      select (v_r->>'id')::uuid, (v_r->>'tenant_id')::uuid, (v_r->>'user_id')::uuid, (v_r->>'role_id')::uuid,
             (v_r->>'branch_id')::uuid, (v_r->>'org_unit_id')::uuid, (v_r->>'starts_on')::date,
             (v_r->>'ends_on')::date, (v_r->>'created_by')::uuid, (v_r->>'created_at')::timestamptz
       where exists (select 1 from public.roles where id = (v_r->>'role_id')::uuid);
    end if;
  end loop;
end $$;
revoke all on function public.termination_unlock_account(uuid, jsonb) from public, anon, authenticated;

-- La protección por discapacidad (dato de salud) solo la ve quien tiene
-- hr.sensitive, y deja huella; no se guarda en la liquidación (g13sec-4).
create or replace function public.termination_sensitive_hint(p_employee uuid, p_cause text)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
begin
  if p_cause = 'unjustified_dismissal' and public.has_tenant_permission('hr.sensitive')
     and public.employee_protected_status(p_employee) then
    perform public.log_audit('hr.sensitive_used', 'employee', p_employee::text,
      jsonb_build_object('reason', 'aviso de una salida'));
    return jsonb_build_array('La persona tiene la protección de la ley de discapacidad: corresponde la causa de despido de una persona con discapacidad.');
  end if;
  return '[]'::jsonb;
end $$;
revoke all on function public.termination_sensitive_hint(uuid, text) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 5) Las salidas (RPC). Registrar y cancelar: payroll.review y hr.manage
--    (RRHH; el dueño tiene los dos). Revisar: payroll.review. Aprobar y
--    pagar: payroll.approve, y quien revisó no aprueba.
-- ---------------------------------------------------------------------
create or replace function public.termination_guard()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare v_guard jsonb := public.rrhh_guard('payroll.review');
begin
  if v_guard is not null then return v_guard; end if;
  if not public.has_tenant_permission('hr.manage') then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Registrar una salida lo hace RRHH (fichas y nómina).');
  end if;
  return null;
end $$;
revoke all on function public.termination_guard() from public, anon, authenticated;

create or replace function public.save_termination(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_cause_note_max constant int := 500;
  v_guard  jsonb := public.termination_guard();
  v_id     uuid := public.try_uuid(p->>'id');
  v_t      public.employee_terminations%rowtype;
  v_e      public.employees%rowtype;
  v_on     date := public.try_date(p->>'terminated_on');
  v_notice date := public.try_date(p->>'notice_on');
  v_cause  text := p->>'cause';
  v_note   text := nullif(btrim(coalesce(p->>'cause_note', '')), '');
  v_opts   jsonb := coalesce(p->'options', '{}'::jsonb);
  v_today  date := (now() at time zone 'America/Guayaquil')::date;
  v_res    jsonb;
begin
  if v_guard is not null then return v_guard; end if;
  if v_id is not null then
    select * into v_t from public.employee_terminations
     where id = v_id and tenant_id = public.current_tenant_id() for update;
    if v_t.id is null then
      return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa salida no existe.');
    end if;
    if v_t.status <> 'draft' then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Solo se cambia una salida en borrador (devuélvela primero).');
    end if;
    select * into v_e from public.employees where id = v_t.employee_id;
    if public.is_own_employee(v_e.id) then
      return public.own_employee_refusal();
    end if;
  else
    select * into v_e from public.employees
     where id = public.try_uuid(p->>'employee_id') and tenant_id = public.current_tenant_id() for update;
    if v_e.id is null then
      return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa ficha no existe.');
    end if;
    if v_e.status <> 'active' then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Esa persona ya tiene registrada su salida.');
    end if;
    if public.is_own_employee(v_e.id) then
      return public.own_employee_refusal();
    end if;
  end if;
  if v_on is null or v_on < v_e.hired_on or v_on > v_today
     or v_cause is null or v_cause not in ('resignation', 'mutual_agreement', 'unjustified_dismissal',
                                           'ineffective_dismissal', 'disability_dismissal', 'other')
     or jsonb_typeof(v_opts) is distinct from 'object'
     or (v_notice is not null and v_notice > v_on) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Revisa la fecha de salida (entre el ingreso y hoy), la causa y la fecha del aviso.');
  end if;
  if v_cause in ('other', 'ineffective_dismissal') and char_length(coalesce(v_note, '')) < 5 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Explica la causa (en un despido ineficaz, la referencia de la sentencia).');
  end if;
  if char_length(coalesce(v_note, '')) > c_cause_note_max then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'La nota de la causa va hasta 500 caracteres.');
  end if;
  if public.termination_options_error(v_opts) is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', public.termination_options_error(v_opts));
  end if;
  -- Mover la fecha cruzando una nómina ya revisada o cerrada cambia lo que
  -- esa nómina pagó (g13sec-6): igual que cancelar, se devuelve primero.
  if v_t.id is not null and v_on is distinct from v_t.terminated_on
     and public.payroll_period_locked(least(v_t.terminated_on, v_on), v_today) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Entre la fecha anterior y la nueva hay una nómina revisada o cerrada: devuélvela primero (o deja la fecha y corrige con un ajuste).');
  end if;
  if v_cause = 'disability_dismissal' then
    if not public.employee_protected_status(v_e.id) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'La ficha no registra la protección por discapacidad (Datos sensibles).');
    end if;
    perform public.log_audit('hr.sensitive_used', 'employee', v_e.id::text, jsonb_build_object('reason', 'liquidación'));
  end if;
  -- Desde el mes de salida: una nómina revisada o aprobada se devuelve
  -- primero; una cerrada ya le pagó ese tiempo (se descuenta en la
  -- liquidación, con su autorización escrita).
  if exists (select 1 from public.payroll_runs r
              where r.tenant_id = public.current_tenant_id() and r.status in ('reviewed', 'approved')
                and r.period between date_trunc('month', v_on::timestamp)::date
                                 and date_trunc('month', v_today::timestamp)::date) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Una nómina desde el mes de salida ya está revisada o aprobada: devuélvela primero.');
  end if;
  begin
    if v_id is null then
      insert into public.employee_terminations (employee_id, terminated_on, notice_on, cause, cause_note, options,
        previous_state, created_by)
      values (v_e.id, v_on, v_notice, v_cause, v_note, v_opts,
        jsonb_build_object('status', v_e.status, 'terminated_on', v_e.terminated_on, 'retention_until', v_e.retention_until)
        || public.termination_lock_account(v_e.id, v_on),
        auth.uid())
      returning id into v_id;
      perform public.log_audit('hr.termination_started', 'employee_termination', v_id::text,
        jsonb_build_object('employee', v_e.id, 'cause', v_cause));
    else
      update public.employee_terminations set terminated_on = v_on, notice_on = v_notice, cause = v_cause,
             cause_note = v_note, options = v_opts
       where id = v_id;
      perform public.log_audit('hr.termination_saved', 'employee_termination', v_id::text, jsonb_build_object('cause', v_cause));
    end if;
    update public.employees set terminated_on = v_on, status = 'terminated',
           retention_until = (v_on + make_interval(years => public.legal_num('employee_record_retention_years', v_on)::int))::date,
           updated_at = now()
     where id = v_e.id;
    v_res := public.termination_calculate(v_id);
    if not coalesce((v_res->>'ok')::boolean, false) then
      raise exception using errcode = 'P0001', message = coalesce(v_res->>'message', 'No se pudo calcular la liquidación.');
    end if;
  exception when sqlstate 'P0001' then
    return jsonb_build_object('ok', false, 'error', 'not_configured', 'message', sqlerrm);
  end;
  return jsonb_build_object('ok', true, 'id', v_id,
    'warnings', (select warnings from public.employee_terminations where id = v_id)
                || public.termination_sensitive_hint(v_e.id, v_cause)
                || case when v_e.user_id is not null
                        then jsonb_build_array('Su cuenta del panel quedó sin permisos; dala de baja del todo en Gerencia → Personal.')
                        else '[]'::jsonb end,
    'has_account', v_e.user_id is not null);
end $$;
revoke all on function public.save_termination(jsonb) from public, anon;
grant execute on function public.save_termination(jsonb) to authenticated;

-- «¿Cuánto costaría esta salida?»: el cálculo sin guardar nada.
create or replace function public.simulate_termination(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  -- Hasta un año adelante, para planificar.
  c_max_ahead_days constant int := 365;
  v_guard jsonb := public.payroll_read_guard();
  v_e     public.employees%rowtype;
  v_on    date := public.try_date(p->>'terminated_on');
  v_cause text := p->>'cause';
  v_res   jsonb;
  v_opts  jsonb := coalesce(p->'options', '{}'::jsonb);
begin
  if v_guard is not null then return v_guard; end if;
  -- El aviso de la renuncia va con las opciones, como al guardar.
  if jsonb_typeof(v_opts) = 'object' and public.try_date(p->>'notice_on') is not null then
    if public.try_date(p->>'notice_on') > v_on then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El aviso va antes de la salida.');
    end if;
    v_opts := v_opts || jsonb_build_object('notice_on', p->>'notice_on');
  end if;
  select * into v_e from public.employees
   where id = public.try_uuid(p->>'employee_id') and tenant_id = public.current_tenant_id();
  if v_e.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa ficha no existe.');
  end if;
  if v_on is null or v_on < v_e.hired_on
     or v_on > (now() at time zone 'America/Guayaquil')::date + c_max_ahead_days
     or v_cause is null or v_cause not in ('resignation', 'mutual_agreement', 'unjustified_dismissal',
                                           'ineffective_dismissal', 'disability_dismissal', 'other') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Revisa la fecha y la causa.');
  end if;
  begin
    v_res := public.termination_compute(v_e.id, v_on, v_cause, v_opts);
  exception when sqlstate 'P0001' then
    return jsonb_build_object('ok', false, 'error', 'not_configured', 'message', sqlerrm);
  end;
  if not coalesce((v_res->>'ok')::boolean, false) then
    return v_res;
  end if;
  perform public.log_audit('hr.termination_simulated', 'employee', v_e.id::text, jsonb_build_object('cause', v_cause));
  return (v_res - 'params')
         || jsonb_build_object('warnings', v_res->'warnings' || public.termination_sensitive_hint(v_e.id, v_cause));
end $$;
revoke all on function public.simulate_termination(jsonb) from public, anon;
grant execute on function public.simulate_termination(jsonb) to authenticated;

create or replace function public.calculate_termination(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.rrhh_guard('payroll.review');
  v_id    uuid := public.try_uuid(p->>'termination_id');
  v_res   jsonb;
begin
  if v_guard is not null then return v_guard; end if;
  if not exists (select 1 from public.employee_terminations where id = v_id and tenant_id = public.current_tenant_id()) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa salida no existe.');
  end if;
  if public.is_own_employee((select employee_id from public.employee_terminations where id = v_id)) then
    return public.own_employee_refusal();
  end if;
  begin
    v_res := public.termination_calculate(v_id);
  exception when sqlstate 'P0001' then
    return jsonb_build_object('ok', false, 'error', 'not_configured', 'message', sqlerrm);
  end;
  if coalesce((v_res->>'ok')::boolean, false) then
    perform public.log_audit('hr.termination_calculated', 'employee_termination', v_id::text, '{}'::jsonb);
  end if;
  return v_res;
end $$;
revoke all on function public.calculate_termination(jsonb) from public, anon;
grant execute on function public.calculate_termination(jsonb) to authenticated;

-- Otro ingreso o un descuento a mano (con su nota o la autorización escrita).
create or replace function public.save_termination_line(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard  jsonb := public.rrhh_guard('payroll.review');
  v_t      public.employee_terminations%rowtype;
  v_kind   text := p->>'kind';
  v_amount numeric := round(public.try_numeric(p->>'amount'), 2);
  v_note   text := btrim(coalesce(p->>'note', ''));
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_t from public.employee_terminations
   where id = public.try_uuid(p->>'termination_id') and tenant_id = public.current_tenant_id() for update;
  if v_t.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa salida no existe.');
  end if;
  if v_t.status <> 'draft' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'La salida ya no está en borrador.');
  end if;
  if public.is_own_employee(v_t.employee_id) then
    return public.own_employee_refusal();
  end if;
  if v_kind is null or v_kind not in ('other_income', 'discount') or v_amount is null or v_amount <= 0
     or v_amount > 100000 or char_length(v_note) not between 3 and 300 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Revisa el tipo, el valor y la nota (un descuento necesita la autorización escrita).');
  end if;
  insert into public.employee_termination_lines (tenant_id, termination_id, position, concept, side, source, amount,
    formula, note, created_by)
  values (v_t.tenant_id, v_t.id,
          (select coalesce(max(position), 0) + 1 from public.employee_termination_lines where termination_id = v_t.id),
          v_kind, case v_kind when 'discount' then 'deduction' else 'income' end, 'manual', v_amount,
          case v_kind when 'discount' then 'Descuento autorizado por escrito' else 'Otro ingreso' end, v_note, auth.uid());
  perform public.log_audit('hr.termination_line_saved', 'employee_termination', v_t.id::text,
    jsonb_build_object('kind', v_kind, 'amount', v_amount));
  return public.termination_calculate(v_t.id);
end $$;
revoke all on function public.save_termination_line(jsonb) from public, anon;
grant execute on function public.save_termination_line(jsonb) to authenticated;

create or replace function public.delete_termination_line(p_id uuid)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.rrhh_guard('payroll.review');
  v_t     public.employee_terminations%rowtype;
begin
  if v_guard is not null then return v_guard; end if;
  select t.* into v_t from public.employee_terminations t
    join public.employee_termination_lines l on l.termination_id = t.id
   where l.id = p_id and l.source = 'manual' and t.tenant_id = public.current_tenant_id()
   for update of t;
  if v_t.id is null or v_t.status <> 'draft' then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa línea no existe o la salida ya no está en borrador.');
  end if;
  if public.is_own_employee(v_t.employee_id) then
    return public.own_employee_refusal();
  end if;
  delete from public.employee_termination_lines where id = p_id;
  perform public.log_audit('hr.termination_line_deleted', 'employee_termination', v_t.id::text, jsonb_build_object('line', p_id));
  return public.termination_calculate(v_t.id);
end $$;
revoke all on function public.delete_termination_line(uuid) from public, anon;
grant execute on function public.delete_termination_line(uuid) to authenticated;

-- Revisar (RRHH), aprobar (contabilidad; quien revisó no aprueba), pagar
-- (contabilidad, con fecha y referencia del pago) o devolver con motivo.
create or replace function public.advance_termination(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_action text := p->>'action';
  v_guard  jsonb;
  v_t      public.employee_terminations%rowtype;
  v_reason text := btrim(coalesce(p->>'reason', ''));
  v_paid   date := public.try_date(p->>'paid_on');
  v_ref    text := btrim(coalesce(p->>'payment_reference', ''));
  v_today  date := (now() at time zone 'America/Guayaquil')::date;
  v_open   text;
begin
  v_guard := case v_action
               when 'review' then public.rrhh_guard('payroll.review')
               when 'approve' then public.rrhh_guard('payroll.approve')
               when 'pay' then public.rrhh_guard('payroll.approve')
               else public.payroll_read_guard() end;
  if v_guard is not null then return v_guard; end if;
  if v_action is null or v_action not in ('review', 'approve', 'pay', 'return') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Acción no válida.');
  end if;
  select * into v_t from public.employee_terminations
   where id = public.try_uuid(p->>'termination_id') and tenant_id = public.current_tenant_id() for update;
  -- Una nómina sin cerrar que paga décimos acumulados de la persona puede
  -- cambiar todavía: se cierra antes de revisar o aprobar la liquidación.
  if v_t.id is not null and v_action in ('review', 'approve') then
    select string_agg(to_char(r.period, 'MM/YYYY'), ', ' order by r.period) into v_open
      from public.payroll_runs r join public.payroll_slips s on s.run_id = r.id and s.employee_id = v_t.employee_id
     where r.status <> 'closed' and r.period <= v_t.terminated_on
       and exists (select 1 from public.payroll_lines l
                    where l.slip_id = s.id and l.concept in ('d13_accumulated', 'd14_accumulated'));
    if v_open is not null then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', format('La nómina de %s paga décimos acumulados de esta persona y no está cerrada: ciérrala antes.', v_open));
    end if;
  end if;
  if v_t.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa salida no existe.');
  end if;
  if public.is_own_employee(v_t.employee_id) then
    return public.own_employee_refusal();
  end if;
  if ((v_action = 'review' and v_t.status = 'draft') or (v_action = 'approve' and v_t.status = 'reviewed')
      or (v_action = 'pay' and v_t.status = 'approved'))
     and v_t.inputs_fingerprint is distinct from public.termination_inputs_fingerprint(v_t.id) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', case when v_action = 'review'
                      then 'Cambiaron datos o valores legales después de calcular: recalcula la liquidación.'
                      else 'Cambiaron datos o valores legales después de calcular: devuélvela y recalcúlala.' end);
  end if;
  if v_action = 'review' then
    if v_t.status <> 'draft' or v_t.calculated_at is null then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Solo se revisa una salida calculada en borrador.');
    end if;
    if v_t.net < 0 then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'El neto salió negativo: revisa los descuentos.');
    end if;
    update public.employee_terminations set status = 'reviewed', reviewed_at = now(), reviewed_by = auth.uid() where id = v_t.id;
  elsif v_action = 'approve' then
    if v_t.status <> 'reviewed' then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Primero RRHH revisa la liquidación.');
    end if;
    if v_t.reviewed_by = auth.uid() then
      return jsonb_build_object('ok', false, 'error', 'forbidden',
        'message', 'Quien revisó la liquidación no puede aprobarla: la aprueba otra persona (contabilidad).');
    end if;
    if jsonb_array_length(public.legal_pending_notices(public.termination_param_keys()
                                                       || array['d14_period_start_month', 'd14_payment_deadline'],
                                                       v_t.terminated_on, v_t.terminated_on)) > 0 then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Hay cambios legales de la fecha de salida sin confirmar por RRHH y contabilidad: confírmalos antes de aprobar.');
    end if;
    update public.employee_terminations set status = 'approved', approved_at = now(), approved_by = auth.uid() where id = v_t.id;
  elsif v_action = 'pay' then
    if v_t.status <> 'approved' then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Solo se paga una liquidación aprobada.');
    end if;
    if v_paid is null or v_paid > v_today or v_paid < v_t.terminated_on or char_length(v_ref) not between 3 and 120 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Escribe la fecha del pago (desde la salida hasta hoy) y su referencia (sin números de cuenta).');
    end if;
    update public.employee_terminations set status = 'paid', paid_at = now(), paid_by = auth.uid(), paid_on = v_paid,
           payment_reference = v_ref where id = v_t.id;
  else
    if v_t.status not in ('reviewed', 'approved') then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Solo se devuelve una liquidación revisada o aprobada.');
    end if;
    if char_length(v_reason) not between 3 and 300 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El motivo va de 3 a 300 caracteres.');
    end if;
    update public.employee_terminations set status = 'draft', reviewed_at = null, reviewed_by = null,
           approved_at = null, approved_by = null where id = v_t.id;
  end if;
  perform public.log_audit('hr.termination_' || v_action, 'employee_termination', v_t.id::text,
    case when v_action = 'return' then jsonb_build_object('reason', v_reason) else '{}'::jsonb end);
  return jsonb_build_object('ok', true, 'id', v_t.id);
end $$;
revoke all on function public.advance_termination(jsonb) from public, anon;
grant execute on function public.advance_termination(jsonb) to authenticated;

-- Cancelar una salida (borrador o revisada): la ficha vuelve a como estaba.
create or replace function public.cancel_termination(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard  jsonb := public.termination_guard();
  v_t      public.employee_terminations%rowtype;
  v_reason text := btrim(coalesce(p->>'reason', ''));
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_t from public.employee_terminations
   where id = public.try_uuid(p->>'termination_id') and tenant_id = public.current_tenant_id() for update;
  if v_t.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa salida no existe.');
  end if;
  if v_t.status not in ('draft', 'reviewed') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Solo se cancela una salida en borrador o revisada (una aprobada se devuelve primero).');
  end if;
  if public.is_own_employee(v_t.employee_id) then
    return public.own_employee_refusal();
  end if;
  if char_length(v_reason) not between 3 and 300 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El motivo va de 3 a 300 caracteres.');
  end if;
  if public.payroll_period_locked(v_t.terminated_on, (now() at time zone 'America/Guayaquil')::date) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La salida cae en un mes con la nómina ya revisada o cerrada: devuélvela primero.');
  end if;
  update public.employee_terminations set status = 'cancelled', cancelled_at = now(), cancelled_by = auth.uid(),
         cancel_reason = v_reason where id = v_t.id;
  update public.employees set status = coalesce(v_t.previous_state->>'status', 'active'),
         terminated_on = (v_t.previous_state->>'terminated_on')::date,
         retention_until = (v_t.previous_state->>'retention_until')::date, updated_at = now()
   where id = v_t.employee_id;
  -- La cuenta del panel vuelve a como estaba.
  perform public.termination_unlock_account(v_t.employee_id, v_t.previous_state);
  perform public.log_audit('hr.termination_cancelled', 'employee_termination', v_t.id::text, jsonb_build_object('reason', v_reason));
  return jsonb_build_object('ok', true, 'id', v_t.id);
end $$;
revoke all on function public.cancel_termination(jsonb) from public, anon;
grant execute on function public.cancel_termination(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 6) Lecturas de salidas y vacaciones
-- ---------------------------------------------------------------------
create or replace function public.terminations_overview()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare v_guard jsonb := public.payroll_read_guard();
begin
  if v_guard is not null then return v_guard; end if;
  return jsonb_build_object('ok', true,
    'can_review', public.has_tenant_permission('payroll.review'),
    'can_approve', public.has_tenant_permission('payroll.approve'),
    'can_manage', public.has_tenant_permission('hr.manage') and public.has_tenant_permission('payroll.review'),
    'terminations', coalesce((select jsonb_agg(jsonb_build_object(
        'id', t.id, 'employee_id', t.employee_id, 'first_names', e.first_names, 'last_names', e.last_names,
        'terminated_on', t.terminated_on, 'cause', t.cause, 'status', t.status, 'net', t.net,
        'finiquito_due_on', t.terminated_on + public.legal_num('finiquito_registration_days', t.terminated_on)::int,
        'has_signed_document', exists (select 1 from public.employee_documents d
                                        join public.employee_document_types dt on dt.id = d.type_id
                                       where d.employee_id = t.employee_id and dt.code = 'finiquito'
                                         and d.status in ('pending_scan', 'clean')))
        order by t.terminated_on desc, t.created_at desc)
      from public.employee_terminations t join public.employees e on e.id = t.employee_id
     where t.tenant_id = public.current_tenant_id()), '[]'::jsonb),
    'employees', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'first_names', e.first_names,
        'last_names', e.last_names, 'hired_on', e.hired_on) order by e.last_names, e.first_names)
      from public.employees e where e.tenant_id = public.current_tenant_id() and e.status = 'active'
        and exists (select 1 from public.employee_payroll ep where ep.employee_id = e.id)), '[]'::jsonb));
end $$;
revoke all on function public.terminations_overview() from public, anon;
grant execute on function public.terminations_overview() to authenticated;

create or replace function public.termination_detail(p jsonb)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.payroll_read_guard();
  v_t     public.employee_terminations%rowtype;
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_t from public.employee_terminations
   where id = public.try_uuid(p->>'termination_id') and tenant_id = public.current_tenant_id();
  if v_t.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa salida no existe.');
  end if;
  return jsonb_build_object('ok', true,
    'can_review', public.has_tenant_permission('payroll.review'),
    'can_approve', public.has_tenant_permission('payroll.approve'),
    'can_manage', public.has_tenant_permission('hr.manage') and public.has_tenant_permission('payroll.review'),
    'reviewed_by_me', v_t.reviewed_by = auth.uid(),
    'pending_notices', public.legal_pending_notices(public.termination_param_keys()
                                                    || array['d14_period_start_month', 'd14_payment_deadline'],
                                                    v_t.terminated_on, v_t.terminated_on),
    'finiquito_due_on', v_t.terminated_on + public.legal_num('finiquito_registration_days', v_t.terminated_on)::int,
    'profit_sharing_due', public.legal_month_day('profit_sharing_payment_deadline', v_t.terminated_on, 'EC',
                                                 extract(year from v_t.terminated_on)::int + 1),
    'stale', v_t.status in ('draft', 'reviewed', 'approved') and v_t.calculated_at is not null
             and v_t.inputs_fingerprint is distinct from public.termination_inputs_fingerprint(v_t.id),
    'termination', to_jsonb(v_t) - 'tenant_id' - 'calculated_by' - 'reviewed_by' - 'approved_by' - 'paid_by'
                   - 'cancelled_by' - 'created_by' - 'previous_state' - 'inputs_fingerprint',
    'param_labels', coalesce((select jsonb_object_agg(lp.key, lp.label) from public.legal_parameters lp
                               where exists (select 1 from jsonb_object_keys(v_t.params) k
                                              where split_part(k, '@', 1) = lp.key)), '{}'::jsonb),
    'lines', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'concept', l.concept, 'side', l.side,
               'source', l.source, 'quantity', l.quantity, 'base', l.base, 'amount', l.amount,
               'formula', l.formula, 'meta', l.meta, 'note', l.note) order by l.position)
               from public.employee_termination_lines l where l.termination_id = v_t.id), '[]'::jsonb),
    'last_payroll', (select jsonb_build_object('run_id', r.id, 'period', r.period, 'status', r.status,
                       'slip_id', s.id, 'net', s.net)
                       from public.payroll_runs r left join public.payroll_slips s
                         on s.run_id = r.id and s.employee_id = v_t.employee_id
                      where r.tenant_id = v_t.tenant_id
                        and r.period = date_trunc('month', v_t.terminated_on::timestamp)::date),
    'documents', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'type', dt.code, 'file_name', d.file_name,
                   'status', d.status, 'uploaded_at', d.uploaded_at) order by d.uploaded_at)
                   from public.employee_documents d join public.employee_document_types dt on dt.id = d.type_id
                  where d.employee_id = v_t.employee_id and dt.code in ('finiquito', 'comprobante_finiquito')
                    and d.status in ('pending_scan', 'clean')), '[]'::jsonb),
    'account', (select jsonb_build_object('linked', e.user_id is not null,
                  'status', (select sm.status from public.staff_members sm where sm.user_id = e.user_id),
                  'can_terminate', public.has_tenant_permission('staff.manage'))
                  from public.employees e where e.id = v_t.employee_id));
end $$;
revoke all on function public.termination_detail(jsonb) from public, anon;
grant execute on function public.termination_detail(jsonb) to authenticated;

-- Los saldos de vacaciones de las fichas activas. Con hr.view (de su
-- sucursal) se ven los días; el valor en dinero, solo con permiso de nómina.
create or replace function public.vacation_balances_overview(p jsonb default '{}'::jsonb)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_range_days constant int := 366;
  v_today date := (now() at time zone 'America/Guayaquil')::date;
  v_on  date := coalesce(public.try_date(p->>'on'), (now() at time zone 'America/Guayaquil')::date);
  v_pay boolean := public.has_tenant_permission('payroll.review') or public.has_tenant_permission('payroll.approve');
begin
  if not (public.has_permission('hr.view') or v_pay or public.has_tenant_permission('hr.manage')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No tienes permiso para ver las vacaciones.');
  end if;
  if v_on not between v_today - c_range_days and v_today + c_range_days then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'La fecha del saldo va hasta un año antes o después de hoy.');
  end if;
  if not public.is_module_enabled('module_rrhh') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'El módulo de RRHH está apagado (Configuración → Módulos).');
  end if;
  if not public.has_confidentiality() then
    return jsonb_build_object('ok', false, 'error', 'confidentiality_required',
      'message', 'Primero acepta el acuerdo de confidencialidad (LOPDP art. 47.10).');
  end if;
  return jsonb_build_object('ok', true, 'on', v_on, 'can_pay', v_pay,
    'can_manage', public.has_tenant_permission('hr.manage'),
    'balances', coalesce((select jsonb_agg(jsonb_build_object('employee_id', e.id, 'first_names', e.first_names,
        'last_names', e.last_names, 'hired_on', e.hired_on, 'balance',
        case when v_pay then b.v
             else jsonb_build_object('years', (select coalesce(jsonb_agg(y - 'value' - 'earnings'), '[]'::jsonb)
                                               from jsonb_array_elements(b.v->'years') y),
                                     'settled_until', b.v->'settled_until',
                                     'available_days', b.v->'available_days', 'accrued_current', b.v->'accrued_current',
                                     'warnings', b.v->'warnings') end)
        order by e.last_names, e.first_names)
      from public.employees e
      cross join lateral (select public.employee_vacation_balance_safe(e.id, v_on) as v) b
     where e.tenant_id = public.current_tenant_id() and e.status = 'active'
       and exists (select 1 from public.employee_payroll ep where ep.employee_id = e.id)
       and (v_pay or public.has_tenant_permission('hr.manage') or public.has_permission('hr.view', e.branch_id))), '[]'::jsonb));
end $$;
revoke all on function public.vacation_balances_overview(jsonb) from public, anon;
grant execute on function public.vacation_balances_overview(jsonb) to authenticated;

-- Vacaciones al día hasta una fecha (hr.manage): los años de servicio que
-- terminan ese día o antes cuentan como gozados o pagados. Vacía, la quita.
create or replace function public.save_vacation_settlement(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.rrhh_guard('hr.manage');
  v_emp   public.employees%rowtype;
  v_raw   text := nullif(btrim(coalesce(p->>'settled_until', '')), '');
  v_on    date := public.try_date(v_raw);
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_emp from public.employees
   where id = public.try_uuid(p->>'employee_id') and tenant_id = public.current_tenant_id();
  if v_emp.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa ficha no existe.');
  end if;
  if public.is_own_employee(v_emp.id) then
    return public.own_employee_refusal();
  end if;
  if (v_raw is not null and v_on is null) or v_on < v_emp.hired_on
     or v_on > (now() at time zone 'America/Guayaquil')::date then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'La fecha va entre el ingreso y hoy (vacía, se quita).');
  end if;
  update public.employee_payroll set vacations_settled_until = v_on, updated_at = now() where employee_id = v_emp.id;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa ficha no tiene datos de nómina.');
  end if;
  perform public.log_audit('hr.vacations_settled', 'employee', v_emp.id::text, jsonb_build_object('until', v_on));
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.save_vacation_settlement(jsonb) from public, anon;
grant execute on function public.save_vacation_settlement(jsonb) to authenticated;

-- Reingreso (por ejemplo, personal de temporada): la misma ficha vuelve a
-- estar activa con su nueva fecha de ingreso; su salida anterior (pagada o
-- cancelada) y su historia quedan. Desde ahí cuentan las vacaciones, el
-- periodo de prueba y los avisos al IESS y al ministerio (G14). Lo propio,
-- otra persona (D35).
create or replace function public.rehire_employee(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.rrhh_guard('hr.manage');
  v_e     public.employees%rowtype;
  v_on    date := public.try_date(p->>'hired_on');
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_e from public.employees
   where id = public.try_uuid(p->>'employee_id') and tenant_id = public.current_tenant_id() for update;
  if v_e.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa ficha no existe.');
  end if;
  if public.is_own_employee(v_e.id) then
    return public.own_employee_refusal();
  end if;
  if v_e.status <> 'terminated' or v_e.terminated_on is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Esa persona sigue activa.');
  end if;
  if exists (select 1 from public.employee_terminations t
              where t.employee_id = v_e.id and t.status in ('draft', 'reviewed', 'approved')) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Su salida todavía no está pagada ni cancelada: termínala primero.');
  end if;
  if v_on is null or v_on <= v_e.terminated_on then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'La fecha del nuevo ingreso va después de la salida anterior.');
  end if;
  update public.employees set status = 'active', hired_on = v_on, terminated_on = null, retention_until = null,
         updated_at = now()
   where id = v_e.id;
  update public.employee_payroll set vacations_settled_until = null, iess_affiliated_on = null,
         mdt_registered_on = null, decimos_request_on = null, updated_at = now()
   where employee_id = v_e.id;
  perform public.log_audit('hr.employee_rehired', 'employee', v_e.id::text,
    jsonb_build_object('previous_hired_on', v_e.hired_on, 'previous_terminated_on', v_e.terminated_on,
                       'hired_on', v_on));
  return jsonb_build_object('ok', true, 'id', v_e.id,
    'warnings', jsonb_build_array('Revisa el sueldo, el contrato, la jornada y los décimos de este nuevo ingreso.'));
end $$;
revoke all on function public.rehire_employee(jsonb) from public, anon;
grant execute on function public.rehire_employee(jsonb) to authenticated;

-- Mi saldo de vacaciones (Mi ficha): solo lo propio.
create or replace function public.my_vacation_balance()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare v_emp uuid;
begin
  if not public.is_module_enabled('module_rrhh') then
    return jsonb_build_object('ok', true, 'enabled', false);
  end if;
  select id into v_emp from public.employees
   where user_id = auth.uid() and tenant_id = public.current_tenant_id() and status = 'active';
  if v_emp is null then
    return jsonb_build_object('ok', true, 'enabled', false);
  end if;
  return jsonb_build_object('ok', true, 'enabled', true,
    'balance', public.employee_vacation_balance_safe(v_emp, (now() at time zone 'America/Guayaquil')::date)
               || jsonb_build_object('warnings', '[]'::jsonb));
end $$;
revoke all on function public.my_vacation_balance() from public, anon;
grant execute on function public.my_vacation_balance() to authenticated;


-- ---------------------------------------------------------------------
-- 7) Utilidades y salario digno (CT arts. 97 a 105; MDT-2023-140; Acuerdo
--    MDT-2026-087). Por RUC y ejercicio; solo si el RUC lleva contabilidad.
-- ---------------------------------------------------------------------
-- ¿El RUC llevaba contabilidad en ese ejercicio? Aquí, la ficha del RUC;
-- G14a la redefine con la historia del régimen (rige por ejercicio), y la
-- usan las utilidades de este módulo y las del calendario.
create or replace function public.entity_keeps_books(p_entity uuid, p_year int)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select coalesce((select keeps_books from public.legal_entities where id = p_entity), false);
$$;
revoke all on function public.entity_keeps_books(uuid, int) from public, anon, authenticated;

create or replace function public.profit_sharing_compute(p_run uuid)
returns void
language plpgsql security definer
set search_path = public
as $$
declare
  c_year_days   constant numeric := 360;
  c_month_days  constant numeric := 30;
  c_year_months constant numeric := 12;
  v_run       public.profit_sharing_runs%rowtype;
  v_le        public.legal_entities%rowtype;
  v_books     boolean;
  v_from      date;
  v_to        date;
  v_pool10    numeric;
  v_pool5     numeric;
  v_sum_days  numeric;
  v_sum_dd    numeric;
  v_dw        numeric;
  v_dw_cap    numeric;
  v_sbu       numeric;
  v_weekly    numeric;
  v_notes     jsonb := '[]'::jsonb;
  v_warn      jsonb := '[]'::jsonb;
  v_r         record;
  v_months    jsonb;
  v_earn      numeric;
  v_units     numeric;
  v_fr        numeric;
  v_target    numeric;
  v_income    numeric;
  v_comp_sum  numeric;
  v_rest      numeric;
  v_top       uuid;
begin
  select * into v_run from public.profit_sharing_runs where id = p_run for update;
  select * into v_le from public.legal_entities where id = v_run.legal_entity_id;
  v_books := public.entity_keeps_books(v_le.id, v_run.fiscal_year);
  v_from := make_date(v_run.fiscal_year, 1, 1);
  v_to := make_date(v_run.fiscal_year, 12, 31);
  v_sbu := public.legal_num('sbu', v_to);
  v_weekly := public.legal_num('weekly_hours', v_to);
  delete from public.profit_sharing_lines where run_id = p_run;

  -- Quiénes y cuántos días: mes a mes, los que trabajaron con ese RUC en el
  -- ejercicio (también los que salieron o se mudaron a otro RUC: cuenta la
  -- sucursal de cada rol), en días comerciales (máximo 360), menos las
  -- licencias sin sueldo; por la jornada de cada mes, días × horas / 40.
  insert into public.profit_sharing_lines (tenant_id, run_id, employee_id, snapshot, days_worked, days_effective,
    dependents, days_x_dependents)
  select v_run.tenant_id, p_run, e.id,
         jsonb_build_object('first_names', e.first_names, 'last_names', e.last_names, 'id_type', e.id_type,
           'id_number', e.id_number, 'hired_on', e.hired_on, 'terminated_on', e.terminated_on,
           'hours_per_week', ep.hours_per_week,
           'position', (select jp.name from public.job_positions jp where jp.id = e.position_id),
           'branch', b.name),
         d.days, d.eff,
         public.employee_dependents_count(e.id, 'profit_share', v_to),
         d.eff * public.employee_dependents_count(e.id, 'profit_share', v_to)
    from public.employees e
    join public.employee_payroll ep on ep.employee_id = e.id
    join public.branches b on b.id = e.branch_id
    cross join lateral (
      select least(c_year_days, greatest(0, coalesce(sum((m->>'days')::numeric - (m->>'unpaid_days')::numeric), 0))) as days,
             least(c_year_days, greatest(0, round(coalesce(sum(((m->>'days')::numeric - (m->>'unpaid_days')::numeric)
                                                               * (m->>'factor')::numeric), 0), 4))) as eff
        from jsonb_array_elements(public.employee_earnings_months(e.id, v_from, v_to)) m
       where (m->>'legal_entity_id')::uuid = v_run.legal_entity_id) d
   where e.tenant_id = v_run.tenant_id
     and ((e.hired_on <= v_to and coalesce(e.terminated_on, v_to) >= v_from)
          or exists (select 1 from public.payroll_slips s join public.payroll_runs r on r.id = s.run_id
                      where s.employee_id = e.id and r.period between v_from and v_to))
     and d.days > 0;

  select coalesce(sum(days_effective), 0), coalesce(sum(days_x_dependents), 0)
    into v_sum_days, v_sum_dd from public.profit_sharing_lines where run_id = p_run;

  if not v_books or v_run.profit_base <= 0 or v_sum_days = 0 then
    v_notes := v_notes || to_jsonb(case
      when not v_books then 'Este RUC no llevaba contabilidad en el ejercicio: no reparte utilidades (CT art. 97; Gerencia → Sucursales → Entidades y, por ejercicio, RRHH → Declaraciones → Ajustes).'
      when v_run.profit_base <= 0 then 'Sin utilidad líquida en el ejercicio: no hay reparto.'
      else 'Nadie trabajó con este RUC en el ejercicio.' end);
    v_pool10 := 0;
    v_pool5 := 0;
  else
    v_pool10 := round(v_run.profit_base * public.legal_num('profit_share_days_pct', v_to) / 100, 2);
    v_pool5 := round(v_run.profit_base * public.legal_num('profit_share_dependents_pct', v_to) / 100, 2);
    update public.profit_sharing_lines set share_days = round(v_pool10 * days_effective / v_sum_days, 2)
     where run_id = p_run;
    if v_sum_dd > 0 then
      update public.profit_sharing_lines set share_dependents = round(v_pool5 * days_x_dependents / v_sum_dd, 2)
       where run_id = p_run;
    else
      -- Sin cargas en nadie, el 5 % también va por días (PROBABLE, pregunta 32 de docs/25 §8).
      update public.profit_sharing_lines set share_dependents = round(v_pool5 * days_effective / v_sum_days, 2)
       where run_id = p_run;
      v_warn := v_warn || to_jsonb('Nadie tiene cargas: el 5 % se repartió por días (PROBABLE; confírmalo con el contador).'::text);
    end if;
    -- El residuo de centavos va a quien más recibe, para que la suma sea exacta.
    select id into v_top from public.profit_sharing_lines where run_id = p_run order by share_days desc, id limit 1;
    update public.profit_sharing_lines
       set share_days = share_days + (v_pool10 - (select sum(share_days) from public.profit_sharing_lines where run_id = p_run))
     where id = v_top;
    select id into v_top from public.profit_sharing_lines where run_id = p_run order by share_dependents desc, id limit 1;
    update public.profit_sharing_lines
       set share_dependents = share_dependents + (v_pool5 - (select sum(share_dependents) from public.profit_sharing_lines where run_id = p_run))
     where id = v_top;
  end if;
  update public.profit_sharing_lines set share_total = share_days + share_dependents where run_id = p_run;

  -- Salario digno: la compensación a quien no lo alcanzó con lo que ganó
  -- en el año (sueldo y extras, décimos, fondos de reserva y utilidades).
  v_dw := public.legal_num_or_null('dignified_wage', v_to);
  if v_dw is null then
    v_warn := v_warn || to_jsonb(format('Falta el salario digno de %s: la compensación queda pendiente (lo publica el ministerio).', v_run.fiscal_year));
  elsif v_books and v_run.profit_base > 0 then
    for v_r in select l.id, l.employee_id, l.days_effective, l.share_total
                 from public.profit_sharing_lines l where l.run_id = p_run loop
      v_months := public.employee_earnings_months(v_r.employee_id, v_from, v_to);
      select coalesce(sum((m->>'gross')::numeric), 0),
             coalesce(sum((m->>'factor')::numeric * (m->>'paid_days')::numeric / c_month_days), 0),
             coalesce(sum((m->>'reserve_fund')::numeric), 0)
        into v_earn, v_units, v_fr
        from jsonb_array_elements(v_months) m
       where (m->>'legal_entity_id')::uuid = v_run.legal_entity_id;
      v_target := round(v_dw * least(c_year_months, v_r.days_effective / c_month_days), 2);
      v_income := round(v_earn + v_earn / c_year_months + v_sbu * v_units / c_year_months + v_fr + v_r.share_total, 2);
      update public.profit_sharing_lines set
        sd_months = round(least(c_year_months, v_r.days_effective / c_month_days), 4),
        sd_target = v_target,
        sd_components = jsonb_build_object('earnings', v_earn, 'd13', round(v_earn / c_year_months, 2),
                          'd14', round(v_sbu * v_units / c_year_months, 2), 'reserve_fund', v_fr,
                          'profit_share', v_r.share_total),
        sd_income = v_income,
        sd_compensation = greatest(0, v_target - v_income)
       where id = v_r.id;
    end loop;
    -- Tope: hasta dignified_wage_cap_pct de lo que queda de la utilidad.
    v_dw_cap := round((v_run.profit_base - v_pool10 - v_pool5) * public.legal_num('dignified_wage_cap_pct', v_to) / 100, 2);
    select coalesce(sum(sd_compensation), 0) into v_comp_sum from public.profit_sharing_lines where run_id = p_run;
    if v_comp_sum > v_dw_cap and v_comp_sum > 0 then
      update public.profit_sharing_lines set sd_compensation = round(sd_compensation * v_dw_cap / v_comp_sum, 2)
       where run_id = p_run;
      -- El residuo de centavos a quien más recibe: la suma es el tope exacto.
      select id into v_top from public.profit_sharing_lines where run_id = p_run
       order by sd_compensation desc, id limit 1;
      update public.profit_sharing_lines
         set sd_compensation = sd_compensation + (v_dw_cap - (select sum(sd_compensation) from public.profit_sharing_lines
                                                              where run_id = p_run))
       where id = v_top;
      v_warn := v_warn || to_jsonb('La compensación del salario digno pasaba del tope: se prorrateó.'::text);
    end if;
  end if;
  update public.profit_sharing_lines set net_to_pay = share_total + sd_compensation where run_id = p_run;
  if v_run.fiscal_year >= extract(year from now() at time zone 'America/Guayaquil')::int then
    v_warn := v_warn || to_jsonb('El ejercicio aún no termina: es una simulación (no se revisa, no se aprueba ni se paga).'::text);
  end if;

  update public.profit_sharing_runs set
    keeps_books = v_books,
    participation_total = v_pool10 + v_pool5, pool_days = v_pool10, pool_dependents = v_pool5,
    total_days = v_sum_days, total_days_dependents = v_sum_dd,
    dignified_wage = v_dw, dignified_cap = v_dw_cap,
    dignified_total = (select coalesce(sum(sd_compensation), 0) from public.profit_sharing_lines where run_id = p_run),
    params = jsonb_build_object(
      'profit_share_days_pct', public.legal_param_full('profit_share_days_pct', v_to),
      'profit_share_dependents_pct', public.legal_param_full('profit_share_dependents_pct', v_to),
      'dignified_wage', public.legal_param_full('dignified_wage', v_to),
      'dignified_wage_cap_pct', public.legal_param_full('dignified_wage_cap_pct', v_to),
      'sbu', public.legal_param_full('sbu', v_to)),
    notes = v_notes, warnings = v_warn,
    calculated_at = now(), calculated_by = auth.uid()
   where id = p_run;
  update public.profit_sharing_runs set inputs_fingerprint = public.profit_sharing_inputs_fingerprint(p_run)
   where id = p_run;
end $$;
revoke all on function public.profit_sharing_compute(uuid) from public, anon, authenticated;

-- Los valores legales de unas utilidades (su huella y sus avisos).
create or replace function public.profit_sharing_param_keys()
returns text[]
language sql immutable
set search_path = ''
as $$
  select array['profit_share_days_pct', 'profit_share_dependents_pct', 'dignified_wage', 'dignified_wage_cap_pct',
               'sbu', 'weekly_hours'];
$$;
revoke all on function public.profit_sharing_param_keys() from public, anon, authenticated;

-- Huella de lo que mueve unas utilidades: el RUC, las fichas y sueldos, las
-- cargas, las licencias y los roles del ejercicio, las sucursales y los
-- valores legales del año. Si cambia después de calcular, no se revisan ni
-- aprueban sin recalcular.
create or replace function public.profit_sharing_inputs_fingerprint(p_run uuid)
returns text
language sql stable security definer
set search_path = public
as $$
  select md5(concat_ws('|', r.profit_base::text,
    (select concat_ws(':', public.entity_keeps_books(le.id, r.fiscal_year), le.updated_at)
       from public.legal_entities le where le.id = r.legal_entity_id),
    (select count(*) || ':' || coalesce(string_agg(concat_ws(':', e.id, e.hired_on, e.terminated_on, e.branch_id,
                                                             ep.updated_at), ',' order by e.id), '')
       from public.employees e join public.employee_payroll ep on ep.employee_id = e.id
      where e.tenant_id = r.tenant_id),
    (select count(*) || ':' || coalesce(max(d.created_at)::text, '')
       from public.employee_dependents d where d.tenant_id = r.tenant_id),
    (select count(*) || ':' || coalesce(max(l.created_at)::text, '')
       from public.employee_leaves l
      where l.tenant_id = r.tenant_id and l.ends_on >= make_date(r.fiscal_year, 1, 1)
        and l.starts_on <= make_date(r.fiscal_year, 12, 31)),
    (select count(*) || ':' || coalesce(string_agg(s.id::text || pr.status || s.gross::text, ',' order by s.id), '')
       from public.payroll_slips s join public.payroll_runs pr on pr.id = s.run_id
      where s.tenant_id = r.tenant_id and pr.period between make_date(r.fiscal_year, 1, 1)
                                                          and make_date(r.fiscal_year, 12, 1)),
    (select coalesce(string_agg(b.id::text || b.legal_entity_id::text, ',' order by b.id), '')
       from public.branches b where b.tenant_id = r.tenant_id),
    public.legal_versions_signature(array['profit_share_days_pct', 'profit_share_dependents_pct', 'dignified_wage',
                                          'dignified_wage_cap_pct', 'sbu', 'weekly_hours', 'reserve_fund_pct',
                                          'reserve_fund_from_month'],
                                    make_date(r.fiscal_year, 1, 1), make_date(r.fiscal_year, 12, 31))))
    from public.profit_sharing_runs r where r.id = p_run;
$$;
revoke all on function public.profit_sharing_inputs_fingerprint(uuid) from public, anon, authenticated;

-- Un valor numérico que puede faltar todavía (el salario digno del año lo
-- publica el ministerio meses después): null en vez de error.
create or replace function public.legal_num_or_null(p_key text, p_on date, p_scope text default 'EC')
returns numeric
language sql stable security definer
set search_path = public
as $$
  select case when jsonb_typeof(public.legal_param(p_key, p_on, p_scope)) = 'number'
              then (public.legal_param(p_key, p_on, p_scope) #>> '{}')::numeric end;
$$;
revoke all on function public.legal_num_or_null(text, date, text) from public, anon, authenticated;

create or replace function public.create_profit_sharing_run(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.rrhh_guard('payroll.review');
  v_le    uuid := public.try_uuid(p->>'legal_entity_id');
  v_year  int := (case when (p->>'fiscal_year') ~ '^[0-9]{4}$' then (p->>'fiscal_year')::int end);
  v_base  numeric := round(public.try_numeric(p->>'profit_base'), 2);
  v_note  text := btrim(coalesce(p->>'profit_source_note', ''));
  v_id    uuid;
begin
  if v_guard is not null then return v_guard; end if;
  if not exists (select 1 from public.legal_entities where id = v_le and tenant_id = public.current_tenant_id()) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese RUC no existe.');
  end if;
  if v_year is null or v_year < 2016 or v_year > extract(year from now() at time zone 'America/Guayaquil')
     or v_base is null or v_base < 0 or char_length(v_note) not between 3 and 300 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Revisa el ejercicio, la utilidad líquida y de dónde sale (por ejemplo, el formulario 101).');
  end if;
  insert into public.profit_sharing_runs (legal_entity_id, fiscal_year, profit_base, profit_source_note, created_by)
  values (v_le, v_year, v_base, v_note, auth.uid())
  on conflict (tenant_id, legal_entity_id, fiscal_year) do nothing
  returning id into v_id;
  if v_id is null then
    return jsonb_build_object('ok', false, 'error', 'duplicate', 'message', 'Ya hay utilidades de ese RUC y ese ejercicio.');
  end if;
  begin
    perform public.profit_sharing_compute(v_id);
  exception when sqlstate 'P0001' then
    delete from public.profit_sharing_runs where id = v_id;
    return jsonb_build_object('ok', false, 'error', 'not_configured', 'message', sqlerrm);
  end;
  perform public.log_audit('hr.profit_sharing_created', 'profit_sharing_run', v_id::text,
    jsonb_build_object('year', v_year, 'legal_entity', v_le));
  return jsonb_build_object('ok', true, 'id', v_id,
    'warnings', case when v_year = extract(year from now() at time zone 'America/Guayaquil')::int
                     then jsonb_build_array('El ejercicio aún no termina: es una simulación.') else '[]'::jsonb end);
end $$;
revoke all on function public.create_profit_sharing_run(jsonb) from public, anon;
grant execute on function public.create_profit_sharing_run(jsonb) to authenticated;

create or replace function public.calculate_profit_sharing(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.rrhh_guard('payroll.review');
  v_run   public.profit_sharing_runs%rowtype;
  v_base  numeric := round(public.try_numeric(p->>'profit_base'), 2);
  v_note  text := nullif(btrim(coalesce(p->>'profit_source_note', '')), '');
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_run from public.profit_sharing_runs
   where id = public.try_uuid(p->>'run_id') and tenant_id = public.current_tenant_id() for update;
  if v_run.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esas utilidades no existen.');
  end if;
  if v_run.status <> 'draft' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Solo se recalcula en borrador.');
  end if;
  if (v_base is not null and v_base < 0) or (v_note is not null and char_length(v_note) not between 3 and 300) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Revisa la utilidad y de dónde sale.');
  end if;
  begin
    update public.profit_sharing_runs set profit_base = coalesce(v_base, profit_base),
           profit_source_note = coalesce(v_note, profit_source_note) where id = v_run.id;
    perform public.profit_sharing_compute(v_run.id);
  exception when sqlstate 'P0001' then
    return jsonb_build_object('ok', false, 'error', 'not_configured', 'message', sqlerrm);
  end;
  perform public.log_audit('hr.profit_sharing_calculated', 'profit_sharing_run', v_run.id::text, '{}'::jsonb);
  return jsonb_build_object('ok', true, 'id', v_run.id);
end $$;
revoke all on function public.calculate_profit_sharing(jsonb) from public, anon;
grant execute on function public.calculate_profit_sharing(jsonb) to authenticated;

create or replace function public.advance_profit_sharing_run(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_action text := p->>'action';
  v_guard  jsonb;
  v_run    public.profit_sharing_runs%rowtype;
  v_reason text := btrim(coalesce(p->>'reason', ''));
  v_paid   date := public.try_date(p->>'paid_on');
begin
  v_guard := case v_action
               when 'review' then public.rrhh_guard('payroll.review')
               when 'approve' then public.rrhh_guard('payroll.approve')
               when 'pay' then public.rrhh_guard('payroll.approve')
               else public.payroll_read_guard() end;
  if v_guard is not null then return v_guard; end if;
  if v_action is null or v_action not in ('review', 'approve', 'pay', 'return') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Acción no válida.');
  end if;
  select * into v_run from public.profit_sharing_runs
   where id = public.try_uuid(p->>'run_id') and tenant_id = public.current_tenant_id() for update;
  if v_run.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esas utilidades no existen.');
  end if;
  if v_action in ('review', 'approve', 'pay')
     and v_run.fiscal_year >= extract(year from now() at time zone 'America/Guayaquil')::int then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'El ejercicio todavía no termina: es una simulación; se revisa cuando termine el año.');
  end if;
  if ((v_action = 'review' and v_run.status = 'draft') or (v_action = 'approve' and v_run.status = 'reviewed'))
     and v_run.inputs_fingerprint is distinct from public.profit_sharing_inputs_fingerprint(v_run.id) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', case when v_action = 'review'
                      then 'Cambiaron datos o valores legales después de calcular: recalcula las utilidades.'
                      else 'Cambiaron datos o valores legales después de calcular: devuélvelas y recalcúlalas.' end);
  end if;
  if v_action = 'review' then
    if v_run.status <> 'draft' or v_run.calculated_at is null then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Solo se revisan utilidades calculadas en borrador.');
    end if;
    update public.profit_sharing_runs set status = 'reviewed', reviewed_at = now(), reviewed_by = auth.uid() where id = v_run.id;
  elsif v_action = 'approve' then
    if v_run.status <> 'reviewed' then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Primero RRHH las revisa.');
    end if;
    if v_run.reviewed_by = auth.uid() then
      return jsonb_build_object('ok', false, 'error', 'forbidden',
        'message', 'Quien revisó las utilidades no puede aprobarlas: las aprueba otra persona (contabilidad).');
    end if;
    if jsonb_array_length(public.legal_pending_notices(public.profit_sharing_param_keys(),
                                                       make_date(v_run.fiscal_year, 1, 1),
                                                       make_date(v_run.fiscal_year, 12, 31))) > 0 then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Hay cambios legales del ejercicio sin confirmar por RRHH y contabilidad: confírmalos antes de aprobar.');
    end if;
    update public.profit_sharing_runs set status = 'approved', approved_at = now(), approved_by = auth.uid() where id = v_run.id;
  elsif v_action = 'pay' then
    if v_run.status <> 'approved' then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Solo se pagan utilidades aprobadas.');
    end if;
    if v_paid is null or v_paid > (now() at time zone 'America/Guayaquil')::date then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe la fecha del pago (hasta hoy).');
    end if;
    update public.profit_sharing_runs set status = 'paid', paid_at = now(), paid_by = auth.uid(), paid_on = v_paid where id = v_run.id;
  else
    if v_run.status not in ('reviewed', 'approved') then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Solo se devuelven utilidades revisadas o aprobadas.');
    end if;
    if char_length(v_reason) not between 3 and 300 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El motivo va de 3 a 300 caracteres.');
    end if;
    update public.profit_sharing_runs set status = 'draft', reviewed_at = null, reviewed_by = null,
           approved_at = null, approved_by = null where id = v_run.id;
  end if;
  perform public.log_audit('hr.profit_sharing_' || v_action, 'profit_sharing_run', v_run.id::text,
    case when v_action = 'return' then jsonb_build_object('reason', v_reason) else '{}'::jsonb end);
  return jsonb_build_object('ok', true, 'id', v_run.id);
end $$;
revoke all on function public.advance_profit_sharing_run(jsonb) from public, anon;
grant execute on function public.advance_profit_sharing_run(jsonb) to authenticated;

create or replace function public.delete_profit_sharing_run(p_id uuid)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare v_guard jsonb := public.rrhh_guard('payroll.review');
begin
  if v_guard is not null then return v_guard; end if;
  delete from public.profit_sharing_runs
   where id = p_id and tenant_id = public.current_tenant_id() and status = 'draft';
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esas utilidades no existen o ya no están en borrador.');
  end if;
  perform public.log_audit('hr.profit_sharing_deleted', 'profit_sharing_run', p_id::text, '{}'::jsonb);
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.delete_profit_sharing_run(uuid) from public, anon;
grant execute on function public.delete_profit_sharing_run(uuid) to authenticated;

create or replace function public.profit_sharing_runs_overview()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare v_guard jsonb := public.payroll_read_guard();
begin
  if v_guard is not null then return v_guard; end if;
  return jsonb_build_object('ok', true,
    'can_review', public.has_tenant_permission('payroll.review'),
    'can_approve', public.has_tenant_permission('payroll.approve'),
    'legal_entities', coalesce((select jsonb_agg(jsonb_build_object('id', le.id, 'legal_name', le.legal_name,
        'keeps_books', le.keeps_books) order by le.legal_name)
      from public.legal_entities le where le.tenant_id = public.current_tenant_id()), '[]'::jsonb),
    'runs', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'legal_entity_id', r.legal_entity_id,
        'legal_name', le.legal_name, 'fiscal_year', r.fiscal_year, 'status', r.status, 'profit_base', r.profit_base,
        'participation_total', r.participation_total, 'dignified_total', r.dignified_total)
        order by r.fiscal_year desc, le.legal_name)
      from public.profit_sharing_runs r join public.legal_entities le on le.id = r.legal_entity_id
     where r.tenant_id = public.current_tenant_id()), '[]'::jsonb));
end $$;
revoke all on function public.profit_sharing_runs_overview() from public, anon;
grant execute on function public.profit_sharing_runs_overview() to authenticated;

create or replace function public.profit_sharing_run_detail(p jsonb)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.payroll_read_guard();
  v_run   public.profit_sharing_runs%rowtype;
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_run from public.profit_sharing_runs
   where id = public.try_uuid(p->>'run_id') and tenant_id = public.current_tenant_id();
  if v_run.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esas utilidades no existen.');
  end if;
  return jsonb_build_object('ok', true,
    'can_review', public.has_tenant_permission('payroll.review'),
    'can_approve', public.has_tenant_permission('payroll.approve'),
    'reviewed_by_me', v_run.reviewed_by = auth.uid(),
    'pending_notices', public.legal_pending_notices(public.profit_sharing_param_keys(),
                                                    make_date(v_run.fiscal_year, 1, 1), make_date(v_run.fiscal_year, 12, 31)),
    'stale', v_run.status in ('draft', 'reviewed') and v_run.calculated_at is not null
             and v_run.inputs_fingerprint is distinct from public.profit_sharing_inputs_fingerprint(v_run.id),
    'legal_name', (select legal_name from public.legal_entities where id = v_run.legal_entity_id),
    'run', to_jsonb(v_run) - 'tenant_id' - 'calculated_by' - 'reviewed_by' - 'approved_by' - 'paid_by' - 'created_by'
           - 'inputs_fingerprint',
    'param_labels', coalesce((select jsonb_object_agg(lp.key, lp.label) from public.legal_parameters lp
                               where exists (select 1 from jsonb_object_keys(v_run.params) k
                                              where split_part(k, '@', 1) = lp.key)), '{}'::jsonb),
    'lines', coalesce((select jsonb_agg(to_jsonb(l) - 'tenant_id' order by l.snapshot->>'last_names', l.snapshot->>'first_names')
                        from public.profit_sharing_lines l where l.run_id = v_run.id), '[]'::jsonb));
end $$;
revoke all on function public.profit_sharing_run_detail(jsonb) from public, anon;
grant execute on function public.profit_sharing_run_detail(jsonb) to authenticated;
