-- =====================================================================
-- G12 · Nómina mensual (R26; docs/21 G12, docs/25 §5.3 y §5.4).
--
-- El rol de pagos de cada mes, calculado en Postgres con los parámetros
-- legales vigentes (G07), las horas clasificadas (G11) y la ficha (G09):
--   · payroll_runs: una nómina por mes, con su flujo
--       borrador → revisada (RRHH, payroll.review)
--                → aprobada (contabilidad, payroll.approve; quien revisó no
--                  aprueba) → cerrada (cuando el mes ya terminó).
--     Al calcular guarda la versión de cada parámetro usado y una huella de
--     lo que mueve el mes (marcaciones, novedades, fichas, ajustes,
--     sucursales, las nóminas de los 12 meses anteriores y las versiones de
--     los valores legales del mes): si algo cambia después, no se revisa,
--     aprueba ni cierra sin recalcular. Una que salió del borrador no se
--     borra, y una cerrada ya no cambia (un trigger lo impide, incluso por
--     SQL interno);
--   · payroll_slips: el rol de cada persona, con una copia de sus datos
--     (nombre, cédula, cargo, empleador) para que el rol cerrado no cambie,
--     sus avisos y lo que impide revisar (blockers);
--   · payroll_lines: un rubro por fila, con su cantidad, su valor y la
--     fórmula con la que salió;
--   · payroll_adjustments: bonos, anticipos, descuentos autorizados por
--     escrito, multas y faltantes de caja (solo con reglamento interno
--     aprobado y, juntos, hasta el tope legal) y décimos de meses que no
--     pasaron por el sistema.
--
-- Reglas (casos de libro de docs/25 §5.3, que son las pruebas):
--   · días comerciales (30); de cada día se resta la parte que no paga el
--     empleador (IESS, sin sueldo o la parte del IESS de una mixta);
--   · el sueldo no baja del SBU proporcional a la jornada: si baja, la
--     nómina no se revisa hasta actualizar la ficha;
--   · valor hora = sueldo / 240 (proporcional a la jornada parcial);
--     suplementarias × 1,5; de 24:00 a 06:00 y en descanso o feriado × 2;
--     recargo nocturno 25 % sobre las horas ordinarias de 19:00 a 06:00;
--     contratos eventual y ocasional con su recargo (35 %);
--   · aporte personal 9,45 % y patronal 11,15 % sobre lo ganado en el mes
--     (sueldo, horas, recargos y bonos); IECE y SECAP 0,5 % cada uno;
--   · décimo tercero = lo ganado / 12; décimo cuarto = SBU / 12 (por la
--     jornada y los días). Mensuales, o acumulados con el pedido escrito de
--     la persona: entonces se pagan en el último mes de su periodo
--     (noviembre el D13; julio o febrero el D14, según la región), antes de
--     la fecha límite. Lo acumulado se paga ese mes aunque la persona haya
--     pasado después a mensual; si sale antes, lo paga su liquidación (G13);
--   · fondos de reserva 8,33 % desde el mes 13 (en el rol o al IESS);
--   · provisión de vacaciones = lo ganado / 24;
--   · retención del IR por proyección del año trabajado, con lo ya
--     retenido (aquí, por otro empleador o presunto antes del sistema), la
--     rebaja por gastos personales y las exoneraciones (tercera edad,
--     discapacidad). Si otro empleador paga más, retiene él.
-- El 10 % de servicio no se reparte todavía (falta que el contador confirme
-- que sigue vigente, docs/25 §5.3): si se cobró, la nómina lo avisa.
-- Idempotente y no destructiva.
-- =====================================================================

create table if not exists public.payroll_runs (
  id                 uuid primary key default gen_random_uuid(),
  tenant_id          uuid not null default public.current_tenant_id()
                     references public.tenants(id) on delete cascade,
  period             date not null check (period = date_trunc('month', period)::date),
  status             text not null default 'draft' check (status in ('draft', 'reviewed', 'approved', 'closed')),
  -- La versión de cada parámetro legal con la que se calculó.
  params             jsonb not null default '{}'::jsonb,
  warnings           jsonb not null default '[]'::jsonb,
  blockers           jsonb not null default '[]'::jsonb,
  -- Huella de los datos del mes al calcular (payroll_inputs_fingerprint).
  inputs_fingerprint text,
  calculated_at      timestamptz,
  calculated_by      uuid,
  reviewed_at        timestamptz,
  reviewed_by        uuid,
  approved_at        timestamptz,
  approved_by        uuid,
  closed_at          timestamptz,
  closed_by          uuid,
  created_by         uuid,
  created_at         timestamptz not null default now(),
  unique (tenant_id, period)
);
alter table public.payroll_runs add column if not exists blockers jsonb not null default '[]'::jsonb;
alter table public.payroll_runs add column if not exists inputs_fingerprint text;

create table if not exists public.payroll_slips (
  id              uuid primary key default gen_random_uuid(),
  tenant_id       uuid not null default public.current_tenant_id()
                  references public.tenants(id) on delete cascade,
  run_id          uuid not null references public.payroll_runs(id) on delete cascade,
  employee_id     uuid not null references public.employees(id) on delete restrict,
  branch_id       uuid not null references public.branches(id) on delete restrict,
  -- Los datos de la persona y del empleador como estaban al calcular.
  snapshot        jsonb not null,
  paid_days       numeric(5,2) not null,
  gross           numeric(12,2) not null,   -- materia gravada del IESS
  taxable         numeric(12,2) not null,   -- lo ganado menos el aporte personal (IR)
  income_tax      numeric(12,2) not null default 0,
  income_total    numeric(12,2) not null,
  deduction_total numeric(12,2) not null,
  net             numeric(12,2) not null,
  employer_cost   numeric(12,2) not null,
  warnings        jsonb not null default '[]'::jsonb,
  blockers        jsonb not null default '[]'::jsonb,
  unique (run_id, employee_id)
);
alter table public.payroll_slips add column if not exists blockers jsonb not null default '[]'::jsonb;
create index if not exists payroll_slips_employee_idx on public.payroll_slips (employee_id);

create table if not exists public.payroll_lines (
  id        uuid primary key default gen_random_uuid(),
  tenant_id uuid not null default public.current_tenant_id()
            references public.tenants(id) on delete cascade,
  slip_id   uuid not null references public.payroll_slips(id) on delete cascade,
  position  smallint not null,
  concept   text not null check (concept ~ '^[a-z0-9_]{2,40}$'),
  side      text not null check (side in ('income', 'deduction', 'employer')),
  quantity  numeric(10,2),
  amount    numeric(12,2) not null,
  formula   text not null check (char_length(formula) <= 300)
);
create index if not exists payroll_lines_slip_idx on public.payroll_lines (slip_id, position);

create table if not exists public.payroll_adjustments (
  id          uuid primary key default gen_random_uuid(),
  tenant_id   uuid not null default public.current_tenant_id()
              references public.tenants(id) on delete cascade,
  run_id      uuid not null references public.payroll_runs(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  kind        text not null,
  amount      numeric(12,2) not null check (amount > 0 and amount <= 100000),
  note        text not null check (char_length(btrim(note)) between 3 and 300),
  created_by  uuid,
  created_at  timestamptz not null default now()
);
alter table public.payroll_adjustments drop constraint if exists payroll_adjustments_kind_check;
alter table public.payroll_adjustments add constraint payroll_adjustments_kind_check
  check (kind in ('bonus', 'advance', 'discount', 'fine', 'shortfall', 'decimos_prior'));
create index if not exists payroll_adjustments_run_idx on public.payroll_adjustments (run_id, employee_id);

-- Sin reglamento interno aprobado no hay multas (CT art. 44): la fecha en
-- que el ministerio lo aprobó, por RUC.
alter table public.legal_entities add column if not exists internal_regulation_approved_on date;

-- RLS: RRHH y contabilidad leen (con el acuerdo de confidencialidad y el
-- permiso para todo el negocio); cada persona lee solo su propio rol, y
-- solo cuando la nómina está cerrada. Nadie escribe por REST.
do $$
declare t text;
begin
  foreach t in array array['payroll_runs', 'payroll_slips', 'payroll_lines', 'payroll_adjustments'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('revoke insert, update, delete, truncate on public.%I from authenticated', t);
    execute format('drop policy if exists %I on public.%I', t || '_read', t);
  end loop;
end $$;

-- ¿Este rol es de quien pregunta y su nómina está cerrada? La policy de los
-- roles la usa: la persona no puede leer payroll_runs, así que la consulta
-- va con los privilegios de la función (solo responde sí o no).
create or replace function public.payroll_slip_is_own_closed(p_run uuid, p_employee uuid)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select exists (select 1 from public.employees e join public.payroll_runs r on r.id = p_run
                  where e.id = p_employee and e.user_id = auth.uid() and r.status = 'closed');
$$;
revoke all on function public.payroll_slip_is_own_closed(uuid, uuid) from public, anon;
grant execute on function public.payroll_slip_is_own_closed(uuid, uuid) to authenticated;

create policy payroll_runs_read on public.payroll_runs for select to authenticated
  using (tenant_id = public.current_tenant_id() and (select public.has_confidentiality())
         and ((select public.has_tenant_permission('payroll.review'))
              or (select public.has_tenant_permission('payroll.approve'))));
create policy payroll_adjustments_read on public.payroll_adjustments for select to authenticated
  using (tenant_id = public.current_tenant_id() and (select public.has_confidentiality())
         and ((select public.has_tenant_permission('payroll.review'))
              or (select public.has_tenant_permission('payroll.approve'))));
create policy payroll_slips_read on public.payroll_slips for select to authenticated
  using (tenant_id = public.current_tenant_id() and (
    ((select public.has_confidentiality())
      and ((select public.has_tenant_permission('payroll.review'))
           or (select public.has_tenant_permission('payroll.approve'))))
    or public.payroll_slip_is_own_closed(payroll_slips.run_id, payroll_slips.employee_id)));
create policy payroll_lines_read on public.payroll_lines for select to authenticated
  using (tenant_id = public.current_tenant_id() and exists (
    select 1 from public.payroll_slips s where s.id = payroll_lines.slip_id));

-- Una nómina que salió del borrador no se toca: ni sus roles, ni sus rubros,
-- ni sus ajustes; y una cerrada no cambia nunca (tampoco por SQL interno).
-- Una fila tampoco se muda de nómina, de rol ni de persona.
create or replace function public.payroll_lock_guard()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare
  v_run    uuid;
  v_status text;
begin
  if tg_table_name = 'payroll_runs' then
    if old.status = 'closed' then
      raise exception 'Una nómina cerrada no se modifica.' using errcode = 'check_violation';
    end if;
    if tg_op = 'DELETE' and old.status <> 'draft' then
      raise exception 'Una nómina que salió del borrador no se borra: devuélvela primero.' using errcode = 'check_violation';
    end if;
    return case when tg_op = 'DELETE' then old else new end;
  end if;
  if tg_op = 'UPDATE' then
    if tg_table_name = 'payroll_lines' then
      if new.slip_id is distinct from old.slip_id or new.tenant_id is distinct from old.tenant_id then
        raise exception 'Un rubro no cambia de rol.' using errcode = 'check_violation';
      end if;
    elsif new.run_id is distinct from old.run_id or new.tenant_id is distinct from old.tenant_id
          or new.employee_id is distinct from old.employee_id then
      raise exception 'No cambia de nómina ni de persona.' using errcode = 'check_violation';
    end if;
  end if;
  if tg_table_name = 'payroll_lines' then
    select s.run_id into v_run from public.payroll_slips s
     where s.id = case when tg_op = 'DELETE' then old.slip_id else new.slip_id end;
  elsif tg_op = 'DELETE' then
    v_run := old.run_id;
  else
    v_run := new.run_id;
  end if;
  select status into v_status from public.payroll_runs where id = v_run;
  if v_status is not null and v_status <> 'draft' then
    raise exception 'Esta nómina ya no está en borrador.' using errcode = 'check_violation';
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end $$;
revoke all on function public.payroll_lock_guard() from public, anon, authenticated;

create or replace function public.payroll_no_truncate()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  raise exception 'Las tablas de nómina no se vacían de golpe.' using errcode = 'check_violation';
end $$;
revoke all on function public.payroll_no_truncate() from public, anon, authenticated;

do $$
declare t text;
begin
  foreach t in array array['payroll_runs', 'payroll_slips', 'payroll_lines', 'payroll_adjustments'] loop
    execute format('drop trigger if exists %I on public.%I', t || '_lock', t);
    execute format('create trigger %I before %s on public.%I for each row execute function public.payroll_lock_guard()',
                   t || '_lock', case when t = 'payroll_runs' then 'update or delete' else 'insert or update or delete' end, t);
    execute format('drop trigger if exists %I on public.%I', t || '_no_truncate', t);
    execute format('create trigger %I before truncate on public.%I for each statement execute function public.payroll_no_truncate()',
                   t || '_no_truncate', t);
  end loop;
end $$;

-- G11 pregunta si un mes ya tiene la nómina revisada o cerrada: entonces
-- no acepta marcaciones ni novedades a mano en esas fechas.
create or replace function public.payroll_period_locked(p_from date, p_to date)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select exists (select 1 from public.payroll_runs r
                  where r.tenant_id = public.current_tenant_id() and r.status <> 'draft'
                    and r.period between date_trunc('month', p_from::timestamp)::date
                                     and date_trunc('month', p_to::timestamp)::date);
$$;
revoke all on function public.payroll_period_locked(date, date) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 1) Ayudantes del cálculo (internos)
-- ---------------------------------------------------------------------
-- Cuánto vale un día en el mes comercial de 30: el 31 no cuenta y el último
-- día de febrero completa hasta 30.
create or replace function public.payroll_day_units(p_day date)
returns numeric
language plpgsql immutable
set search_path = ''
as $$
declare
  c_month_days constant numeric := 30;
  v_last date := (date_trunc('month', p_day::timestamp) + interval '1 month' - interval '1 day')::date;
begin
  if p_day = v_last then
    return greatest(0, c_month_days - extract(day from p_day) + 1);
  end if;
  return case when extract(day from p_day) > c_month_days then 0 else 1 end;
end $$;
revoke all on function public.payroll_day_units(date) from public, anon, authenticated;

-- Días comerciales pagados por el empleador entre dos fechas: cada día vale
-- lo que dice payroll_day_units, menos la parte que no paga el empleador
-- (la mayor si hay dos novedades ese día).
create or replace function public.payroll_paid_units(p_employee uuid, p_from date, p_to date)
returns numeric
language sql stable security definer
set search_path = public
as $$
  select coalesce(sum(public.payroll_day_units(g.d::date) * (1 - coalesce((
           select max(case l.paid_by when 'mixto' then 1 - coalesce(l.employer_pct, 0) / 100 else 1 end)
             from public.employee_leaves l
            where l.employee_id = p_employee and l.paid_by in ('iess', 'sin_pago', 'mixto')
              and l.kind <> 'lactancia'
              and g.d::date between l.starts_on and l.ends_on), 0))), 0)
    from generate_series(p_from::timestamp, p_to::timestamp, interval '1 day') g(d)
   where p_from <= p_to;
$$;
revoke all on function public.payroll_paid_units(uuid, date, date) from public, anon, authenticated;

-- El impuesto anual de una base con la tabla vigente (G07).
create or replace function public.payroll_income_tax(p_base numeric, p_on date)
returns numeric
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_table jsonb := public.legal_param('ir_table', p_on);
  v_row   jsonb;
begin
  if v_table is null or jsonb_typeof(v_table) <> 'array' then
    raise exception 'Falta el parámetro legal ir_table vigente al %.', p_on using errcode = 'P0001';
  end if;
  select r into v_row from jsonb_array_elements(v_table) r
   where p_base >= (r->>'from')::numeric and (r->>'to' is null or p_base < (r->>'to')::numeric)
   order by (r->>'from')::numeric desc
   limit 1;
  if v_row is null then
    return 0;
  end if;
  return round((v_row->>'base_tax')::numeric
               + (p_base - (v_row->>'from')::numeric) * (v_row->>'rate')::numeric / 100, 2);
end $$;
revoke all on function public.payroll_income_tax(numeric, date) from public, anon, authenticated;

-- Las claves que usa el cálculo; su versión queda guardada en la nómina.
create or replace function public.payroll_param_keys()
returns text[]
language sql immutable
set search_path = ''
as $$
  select array['sbu', 'hour_divisor', 'weekly_hours', 'daily_hours', 'night_surcharge_pct', 'supplementary_pct',
               'late_night_supplementary_pct', 'extraordinary_pct', 'night_start_hour', 'night_end_hour',
               'lactation_daily_hours', 'minor_max_daily_hours', 'minor_max_weekly_hours',
               'temporary_contract_surcharge_pct', 'iess_personal_pct', 'iess_employer_pct', 'iece_pct', 'secap_pct',
               'reserve_fund_pct', 'reserve_fund_from_month', 'vacation_divisor', 'ir_table', 'ir_basic_fraction',
               'ir_personal_expense_rebate_pct', 'ir_personal_expense_caps', 'family_basket', 'ir_senior_age',
               'ir_senior_fractions', 'ir_disability_max_fractions', 'ir_disability_exemption_table', 'fine_cap_pct',
               'holidays', 'max_supplementary_day', 'max_supplementary_week', 'efficient_daily_hours',
               'd13_period_start_month', 'adult_age'];
$$;
revoke all on function public.payroll_param_keys() from public, anon, authenticated;

-- Las versiones aprobadas de unos valores legales que rigen en unas fechas:
-- si se aprueba o se reemplaza una de esos días, la firma cambia (cerrar la
-- vigencia de otra fuera de esos días no la cambia).
-- ¿Aplica una versión a este negocio? La nacional, o la de una región o
-- cantón de alguna de sus sucursales (de lo particular a lo general).
create or replace function public.legal_scope_in_use(p_scope text)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select p_scope = 'EC' or exists (
    select 1 from public.branches b
     where b.tenant_id = public.current_tenant_id()
       and (public.holiday_scope(b.id) = p_scope or public.holiday_scope(b.id) like p_scope || '-%'));
$$;
revoke all on function public.legal_scope_in_use(text) from public, anon, authenticated;

create or replace function public.legal_versions_signature(p_keys text[], p_from date, p_to date)
returns text
language sql stable security definer
set search_path = public
as $$
  select coalesce(md5(string_agg(v.id::text, ',' order by v.id)), '')
    from public.legal_parameter_versions v
   where v.key = any (p_keys) and v.status = 'approved'
     and v.applies_from <= p_to and coalesce(v.applies_to, 'infinity'::date) >= p_from
     and public.legal_scope_in_use(v.scope);
$$;
revoke all on function public.legal_versions_signature(text[], date, date) from public, anon, authenticated;

-- Huella de lo que mueve la nómina del mes: marcaciones (con la semana
-- anterior, que cuenta para el tope semanal), novedades, fichas, cargas,
-- datos sensibles del IR, ajustes, reglamentos, sucursales (región, RUC y
-- cantón), las nóminas de los 12 meses anteriores (el IR del año y los
-- décimos acumulados leen las cerradas) y las versiones de los valores
-- legales del mes y del día siguiente. Si cambia después de calcular, hay
-- que recalcular.
create or replace function public.payroll_inputs_fingerprint(p_run uuid)
returns text
language sql stable security definer
set search_path = public
as $$
  select md5(concat_ws('|',
    (select count(*) || ':' || coalesce(max(greatest(t.created_at, coalesce(t.edited_at, t.created_at),
                                                     coalesce(t.clocked_out_at, t.created_at)))::text, '') || ':'
            || coalesce(sum(extract(epoch from t.clock_out - t.clock_in))::text, '')
       from public.time_entries t
      where t.tenant_id = r.tenant_id
        and (t.clock_in at time zone 'America/Guayaquil')::date
            between r.period - 7 and (r.period + interval '1 month' - interval '1 day')::date),
    (select count(*) || ':' || coalesce(max(l.created_at)::text, '')
       from public.employee_leaves l
      where l.tenant_id = r.tenant_id and l.ends_on >= r.period - 7
        and l.starts_on <= (r.period + interval '1 month' - interval '1 day')::date),
    -- Solo las personas que entran en el mes (y sus cambios).
    (select count(*) || ':' || coalesce(max(e.updated_at)::text, '') || ':'
            || coalesce(string_agg(e.id::text || e.status || e.hired_on || coalesce(e.terminated_on::text, '')
                                   || coalesce(e.position_id::text, '') || coalesce(e.branch_id::text, ''),
                                   ',' order by e.id), '') || ':'
            || coalesce(md5(string_agg((to_jsonb(ep) - array['updated_at', 'iess_affiliated_on', 'mdt_registered_on',
                                                             'bank_name', 'bank_account_last4', 'salary_since'])::text,
                                       ',' order by e.id)), '') || ':'
            || coalesce(max(es.updated_at)::text, '') || ':'
            || coalesce(sum((select count(*) from public.employee_dependents d where d.employee_id = e.id)), 0) || ':'
            || coalesce(max((select max(d.created_at) from public.employee_dependents d where d.employee_id = e.id))::text, '')
       from public.employees e
       left join public.employee_payroll ep on ep.employee_id = e.id
       left join public.employee_sensitive es on es.employee_id = e.id
      where e.tenant_id = r.tenant_id and e.hired_on <= (r.period + interval '1 month' - interval '1 day')::date
        and (e.terminated_on is null or e.terminated_on >= r.period)),
    (select count(*) || ':' || coalesce(max(a.created_at)::text, '')
       from public.payroll_adjustments a where a.run_id = r.id),
    -- Lo que se copia en el rol: la razón social, el RUC, la sucursal y el cargo.
    (select coalesce(string_agg(le.id::text || coalesce(le.internal_regulation_approved_on::text, '') || ':'
                                || le.legal_name || ':' || coalesce(le.ruc, ''), ',' order by le.id), '')
       from public.legal_entities le where le.tenant_id = r.tenant_id),
    (select coalesce(string_agg(b.id::text || ':' || b.labor_region || ':' || b.legal_entity_id::text || ':'
                                || coalesce(b.holiday_canton, '') || ':' || b.name, ',' order by b.id), '')
       from public.branches b where b.tenant_id = r.tenant_id),
    (select coalesce(string_agg(jp.id::text || ':' || jp.name, ',' order by jp.id), '')
       from public.job_positions jp where jp.tenant_id = r.tenant_id),
    (select coalesce(string_agg(x.id::text || ':' || x.status, ',' order by x.period), '')
       from public.payroll_runs x
      where x.tenant_id = r.tenant_id and x.period < r.period and x.period >= (r.period - interval '12 months')::date),
    -- Las versiones legales de los días del mes; los feriados, también del
    -- día siguiente (una noche que pasa al mes que viene).
    public.legal_versions_signature(public.payroll_param_keys() || array['d14_period_start_month', 'local_holidays'],
                                    r.period - 7, (r.period + interval '1 month' - interval '1 day')::date),
    -- Los feriados del día siguiente, solo si el cálculo los usó (una noche
    -- que pasa al mes que viene).
    case when r.params ? 'holidays@next'
         then public.legal_versions_signature(array['holidays', 'local_holidays'],
                                              (r.period + interval '1 month')::date, (r.period + interval '1 month')::date)
         else '' end))
    from public.payroll_runs r where r.id = p_run;
$$;
revoke all on function public.payroll_inputs_fingerprint(uuid) from public, anon, authenticated;

-- ¿Cambió algún parámetro legal del mes desde que se calculó? También los
-- de cada región o cantón («clave@ámbito») y los feriados del día siguiente
-- («holidays@next»).
create or replace function public.payroll_params_changed(p_run uuid)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select exists (
    select 1 from public.payroll_runs r, unnest(public.payroll_param_keys()) k
     where r.id = p_run
       and (r.params->k->>'id') is distinct from (public.legal_param_full(k, r.period)->>'id'))
  or exists (
    select 1 from public.payroll_runs r, jsonb_each(r.params) e
     where r.id = p_run and e.key like '%@%'
       and (e.value->>'id') is distinct from (case
             when split_part(e.key, '@', 2) = 'next'
               then public.legal_param_full(split_part(e.key, '@', 1), (r.period + interval '1 month')::date)
             else public.legal_param_full(split_part(e.key, '@', 1), r.period, split_part(e.key, '@', 2)) end->>'id'));
$$;
revoke all on function public.payroll_params_changed(uuid) from public, anon, authenticated;

-- Avisos de valores legales (G07) que RRHH o contabilidad aún no
-- confirman, de unas claves y unas fechas: los de la nómina del mes, los de
-- una liquidación o los de unas utilidades. Solo las versiones vigentes y de
-- un ámbito del negocio.
create or replace function public.legal_pending_notices(p_keys text[], p_from date, p_to date)
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', n.id, 'key', v.key, 'label', lp.label, 'value', v.value,
           'applies_from', v.applies_from, 'hr_confirmed', n.hr_confirmed_at is not null,
           'accounting_confirmed', n.accounting_confirmed_at is not null) order by v.key, v.applies_from), '[]'::jsonb)
    from public.legal_param_notices n
    join public.legal_parameter_versions v on v.id = n.version_id
    join public.legal_parameters lp on lp.key = v.key
   where n.tenant_id = public.current_tenant_id()
     and (n.hr_confirmed_at is null or n.accounting_confirmed_at is null)
     and v.status = 'approved' and public.legal_scope_in_use(v.scope)
     and v.key = any (p_keys)
     and v.applies_from <= p_to and coalesce(v.applies_to, 'infinity'::date) >= p_from;
$$;
revoke all on function public.legal_pending_notices(text[], date, date) from public, anon, authenticated;

-- Los de la nómina del mes: sin confirmarlos, no se aprueba ni se cierra.
create or replace function public.payroll_pending_notices(p_run uuid)
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select public.legal_pending_notices(public.payroll_param_keys() || array['d14_period_start_month', 'local_holidays'],
                                      r.period, (r.period + interval '1 month' - interval '1 day')::date)
    from public.payroll_runs r where r.id = p_run;
$$;
revoke all on function public.payroll_pending_notices(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 2) El rol de una persona (interna; la llama calculate_payroll)
-- ---------------------------------------------------------------------
-- El RUC de un rol: el que se copió al calcularlo; un rol de antes de esa
-- copia, el de su sucursal (lo usan las utilidades y las declaraciones).
create or replace function public.slip_legal_entity(p_slip uuid)
returns uuid
language sql stable security definer
set search_path = public
as $$
  select coalesce(public.try_uuid(s.snapshot->>'legal_entity_id'), b.legal_entity_id)
    from public.payroll_slips s join public.branches b on b.id = s.branch_id
   where s.id = p_slip;
$$;
revoke all on function public.slip_legal_entity(uuid) from public, anon, authenticated;

-- Las exoneraciones del IR de una persona (la nómina y el anexo RDEP de
-- G14b): tercera edad, por su edad en p_age_on, y discapacidad o su
-- sustituto, por la tabla de G07. Se aplica la mayor; el anexo informa las
-- dos casillas.
create or replace function public.ir_exemptions(p_employee uuid, p_age_on date, p_on date)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_birth  date := (select birth_date from public.employees where id = p_employee);
  v_s      public.employee_sensitive%rowtype;
  v_fb     numeric := public.legal_num('ir_basic_fraction', p_on);
  v_senior numeric := 0;
  v_dis    numeric := 0;
  v_share  numeric;
begin
  select * into v_s from public.employee_sensitive where employee_id = p_employee;
  if public.age_on(v_birth, p_age_on) >= public.legal_num('ir_senior_age', p_on) then
    v_senior := public.legal_num('ir_senior_fractions', p_on) * v_fb;
  end if;
  if coalesce(v_s.disability, false) or coalesce(v_s.disability_substitute, false) then
    select coalesce(max((r->>'share_pct')::numeric)
                      filter (where (r->>'from_pct')::numeric <= coalesce(v_s.disability_pct, 0)), 0)
      into v_share
      from jsonb_array_elements(coalesce(public.legal_param('ir_disability_exemption_table', p_on), '[]'::jsonb)) r;
    v_dis := public.legal_num('ir_disability_max_fractions', p_on) * v_fb * v_share / 100;
  end if;
  return jsonb_build_object('senior', v_senior, 'disability', v_dis);
end $$;
revoke all on function public.ir_exemptions(uuid, date, date) from public, anon, authenticated;

-- La rebaja del IR por gastos personales (la nómina y el anexo RDEP): lo
-- proyectado, hasta el tope en canastas familiares según las cargas del SRI
-- (o el tope especial con discapacidad o enfermedad catastrófica de la
-- persona, o una carga con discapacidad), por el porcentaje de G07.
create or replace function public.ir_personal_expense_rebate(p_employee uuid, p_expenses numeric, p_on date,
                                                             p_dependents_on date)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_s       public.employee_sensitive%rowtype;
  v_caps    jsonb := public.legal_param('ir_personal_expense_caps', p_on);
  v_deps    int;
  v_special boolean;
  v_baskets numeric;
  v_factor  numeric := 1;
begin
  select * into v_s from public.employee_sensitive where employee_id = p_employee;
  -- En Galápagos el tope se multiplica por el IPCEG (ficha técnica del RDEP;
  -- revisión de G14b, rdep-7), con la sucursal de esa fecha.
  if (select b.labor_region from public.branches b
       where b.id = public.employee_branch_on(p_employee, p_dependents_on)) = 'insular' then
    v_factor := public.legal_num('ipceg_index', p_on, 'EC-insular');
  end if;
  v_deps := least(public.employee_dependents_count(p_employee, 'sri', p_dependents_on),
                  (select max((c->>'dependents')::int) from jsonb_array_elements(v_caps) c));
  v_special := coalesce(v_s.disability, false) or coalesce(v_s.catastrophic_illness, false)
               or exists (select 1 from public.employee_dependents d where d.employee_id = p_employee and d.disability);
  v_baskets := (select (c->>'baskets')::numeric from jsonb_array_elements(v_caps) c
                 where (c->>'dependents')::int = case when v_special then -1 else v_deps end);
  return jsonb_build_object(
    'rebate', round(least(greatest(coalesce(p_expenses, 0), 0),
                          coalesce(v_baskets, 0) * public.legal_num('family_basket', p_on) * v_factor)
                    * public.legal_num('ir_personal_expense_rebate_pct', p_on) / 100, 2),
    'dependents', v_deps, 'special', v_special, 'baskets', coalesce(v_baskets, 0));
end $$;
revoke all on function public.ir_personal_expense_rebate(uuid, numeric, date, date) from public, anon, authenticated;

create or replace function public.payroll_calculate_slip(p_run uuid, p_employee uuid)
returns void
language plpgsql security definer
set search_path = public
as $$
declare
  -- Días del mes comercial y meses del año.
  c_month_days  constant numeric := 30;
  c_year_months constant numeric := 12;
  v_run         public.payroll_runs%rowtype;
  v_e           public.employees%rowtype;
  v_p           public.employee_payroll%rowtype;
  v_s           public.employee_sensitive%rowtype;
  v_from        date;
  v_to          date;
  v_start       date;
  v_stop        date;
  v_scope       text;
  v_days        numeric;
  v_paid        numeric;
  v_weekly      numeric;
  v_factor      numeric;
  v_div         numeric;
  v_sbu         numeric;
  v_min         numeric;
  v_hours       jsonb;
  v_mins        jsonb;
  v_qty         numeric;
  v_amt         numeric;
  v_pct         numeric;
  v_k           text;
  v_lines       jsonb := '[]'::jsonb;
  v_warn        jsonb := '[]'::jsonb;
  v_block       jsonb := '[]'::jsonb;
  v_gross       numeric := 0;
  v_iess_pct    numeric;
  v_iess        numeric;
  v_d13         numeric;
  v_d14         numeric;
  v_d14_month   int;
  v_last_d14    int;
  v_d13_month   int;
  v_last_d13    int;
  v_pending     numeric;
  v_cur         numeric;
  v_period_from date;
  v_missing     int;
  v_fr          numeric := 0;
  v_fr_days     numeric := 0;
  v_anniv       date;
  v_taxable     numeric;
  v_recurring   numeric;
  v_prev_tx     numeric;
  v_prev_ir     numeric;
  v_prev_n      int;
  v_first_m     numeric;
  v_before      numeric;
  v_future      numeric;
  v_left        numeric;
  v_worked_m    numeric;
  v_leaving     boolean;
  v_project     numeric;
  v_project_rec numeric;
  v_ex          jsonb;
  v_exempt      numeric := 0;
  v_tax         numeric;
  v_tax_rec     numeric;
  v_rebate      numeric := 0;
  v_due         numeric;
  v_due_rec     numeric;
  v_presumed    numeric := 0;
  v_withheld    numeric;
  v_ir          numeric := 0;
  v_bonus       numeric;
  v_advance     numeric;
  v_discount    numeric;
  v_fine        numeric;
  v_short       numeric;
  v_ir_ok       boolean;
  v_ir_income   numeric;
  v_ir_iess     numeric;
  v_ir_withheld numeric;
  v_ir_expenses numeric;
  v_pending_from date;
  v_open_months text;
  v_prior       numeric;
  v_fine_cap    numeric;
  v_regulation  date;
  v_income      numeric;
  v_deduct      numeric;
  v_employer    numeric;
  v_slip        uuid;
begin
  select * into v_run from public.payroll_runs where id = p_run;
  select * into v_e from public.employees where id = p_employee and tenant_id = v_run.tenant_id;
  select * into v_p from public.employee_payroll where employee_id = p_employee;
  select * into v_s from public.employee_sensitive where employee_id = p_employee;
  v_from := v_run.period;
  v_to := (v_from + interval '1 month' - interval '1 day')::date;
  v_start := greatest(v_e.hired_on, v_from);
  v_stop := least(coalesce(v_e.terminated_on, v_to), v_to);
  if v_e.id is null or v_p.employee_id is null or v_stop < v_start then
    return;
  end if;
  -- La sucursal del mes es la de la historia (G09), no la de hoy: el RUC y
  -- la región que pagan este rol (revisión de G14b, hist-1).
  v_e.branch_id := coalesce(public.employee_branch_on(p_employee, v_stop), v_e.branch_id);
  v_scope := public.labor_scope(v_e.branch_id);
  -- ¿Sale este mes? Lo que le corresponde al salir lo paga su liquidación (G13).
  v_leaving := v_e.terminated_on is not null and v_e.terminated_on <= v_to;

  -- 1) Días pagados por el empleador (comerciales).
  select coalesce(sum(public.payroll_day_units(g.d::date)), 0) into v_days
    from generate_series(v_start::timestamp, v_stop::timestamp, interval '1 day') g(d);
  v_paid := public.payroll_paid_units(p_employee, v_start, v_stop);
  if v_days = 0 then
    -- Quien entra el 31 de un mes de 31 días trabaja ese día.
    v_days := 1;
    v_paid := 1;
  end if;
  v_paid := round(greatest(0, least(v_days, v_paid)), 2);
  if exists (select 1 from public.employee_leaves l
              where l.employee_id = p_employee and l.paid_by = 'mixto' and l.employer_pct is null
                and l.starts_on <= v_stop and l.ends_on >= v_start) then
    v_block := v_block || to_jsonb('Una novedad mixta no dice qué parte paga el empleador: corrígela en Horarios.'::text);
  end if;

  -- 2) La jornada y el mínimo legal.
  v_weekly := public.legal_num('weekly_hours', v_from);
  v_factor := v_p.hours_per_week / v_weekly;
  v_div := public.legal_num('hour_divisor', v_from) * v_factor;
  v_sbu := public.legal_num('sbu', v_from);
  v_min := round(v_sbu * v_factor, 2);
  if v_p.base_salary < v_min then
    v_block := v_block || to_jsonb(format(
      'El sueldo %s es menor que el mínimo %s (SBU proporcional a %s horas): actualízalo en la ficha.',
      v_p.base_salary, v_min, trim_scale(v_p.hours_per_week)));
  end if;

  -- 3) Ingresos que forman la base del IESS.
  v_amt := round(v_p.base_salary * v_paid / c_month_days, 2);
  v_gross := v_gross + v_amt;
  v_lines := v_lines || jsonb_build_object('concept', 'salary', 'side', 'income', 'quantity', v_paid,
    'amount', v_amt, 'formula', format('%s × %s días / 30', v_p.base_salary, trim_scale(v_paid)));
  if v_p.contract_type in ('eventual', 'ocasional') then
    v_pct := public.legal_num('temporary_contract_surcharge_pct', v_from);
    v_amt := round(v_sbu * v_factor * v_paid / c_month_days * v_pct / 100, 2);
    v_gross := v_gross + v_amt;
    v_lines := v_lines || jsonb_build_object('concept', 'temporary_surcharge', 'side', 'income', 'amount', v_amt,
      'formula', format('%s × %s × %s días / 30 × %s %%', v_sbu, trim_scale(round(v_factor, 4)),
                        trim_scale(v_paid), trim_scale(v_pct)));
  end if;

  v_hours := public.employee_month_hours(p_employee, v_from);
  v_mins := coalesce(v_hours->'minutes', '{}'::jsonb);
  v_warn := v_warn || coalesce(v_hours->'warnings', '[]'::jsonb);
  v_block := v_block || coalesce(v_hours->'blockers', '[]'::jsonb);
  foreach v_k in array array['supplementary', 'late_supplementary', 'extraordinary', 'night'] loop
    -- Las horas exactas (minutos / 60): se redondea solo el dinero.
    v_qty := coalesce((v_mins->>v_k)::numeric, 0) / 60;
    continue when v_qty <= 0;
    v_pct := public.legal_num(case v_k when 'supplementary' then 'supplementary_pct'
                                       when 'late_supplementary' then 'late_night_supplementary_pct'
                                       when 'extraordinary' then 'extraordinary_pct'
                                       else 'night_surcharge_pct' end, v_from);
    -- Las horas extra se pagan completas con su recargo; las nocturnas
    -- ordinarias ya están en el sueldo: solo el recargo.
    v_pct := case when v_k = 'night' then v_pct / 100 else 1 + v_pct / 100 end;
    v_amt := round(v_p.base_salary * v_qty * v_pct / v_div, 2);
    v_gross := v_gross + v_amt;
    v_lines := v_lines || jsonb_build_object('concept', case v_k when 'night' then 'night_surcharge' else v_k end,
      'side', 'income', 'quantity', round(v_qty, 2), 'amount', v_amt,
      'formula', format('%s × %s h × %s / %s', v_p.base_salary, trim_scale(round(v_qty, 4)), trim_scale(v_pct),
                        trim_scale(round(v_div, 4))));
  end loop;

  select coalesce(sum(amount) filter (where kind = 'bonus'), 0),
         coalesce(sum(amount) filter (where kind = 'advance'), 0),
         coalesce(sum(amount) filter (where kind = 'discount'), 0),
         coalesce(sum(amount) filter (where kind = 'fine'), 0),
         coalesce(sum(amount) filter (where kind = 'shortfall'), 0),
         coalesce(sum(amount) filter (where kind = 'decimos_prior'), 0)
    into v_bonus, v_advance, v_discount, v_fine, v_short, v_prior
    from public.payroll_adjustments where run_id = p_run and employee_id = p_employee;
  if v_bonus > 0 then
    v_gross := v_gross + v_bonus;
    v_lines := v_lines || jsonb_build_object('concept', 'bonus', 'side', 'income', 'amount', v_bonus,
      'formula', 'Bonificación registrada por RRHH');
  end if;

  -- 4) Aporte personal, décimos y fondos de reserva.
  v_iess_pct := public.legal_num('iess_personal_pct', v_from);
  v_iess := round(v_gross * v_iess_pct / 100, 2);
  v_lines := v_lines || jsonb_build_object('concept', 'iess_personal', 'side', 'deduction', 'amount', v_iess,
    'formula', format('%s × %s %%', v_gross, trim_scale(v_iess_pct)));

  -- Décimo tercero: mensual, o acumulado y pagado en el último mes de su
  -- periodo (de diciembre a noviembre, G07; vence el 24 de diciembre). Lo
  -- provisionado se paga ese mes aunque la persona haya pasado después a
  -- mensual; si sale antes, va en su liquidación.
  v_d13 := round(v_gross / c_year_months, 2);
  v_d13_month := public.legal_num('d13_period_start_month', v_from)::int;
  v_last_d13 := case when v_d13_month = 1 then 12 else v_d13_month - 1 end;
  v_period_from := make_date(case when extract(month from v_from) >= v_d13_month then extract(year from v_from)::int
                                  else extract(year from v_from)::int - 1 end, v_d13_month, 1);
  select coalesce(sum(s.gross), 0) into v_pending
    from public.payroll_slips s join public.payroll_runs r on r.id = s.run_id
   where s.employee_id = p_employee and r.status = 'closed' and r.period >= v_period_from and r.period < v_from
     and exists (select 1 from public.payroll_lines l where l.slip_id = s.id and l.concept = 'd13_provision');
  if v_p.d13_mode = 'monthly' then
    v_lines := v_lines || jsonb_build_object('concept', 'd13_monthly', 'side', 'income', 'amount', v_d13,
      'formula', format('%s / 12', v_gross));
  elsif extract(month from v_from) <> v_last_d13 or v_leaving then
    v_lines := v_lines || jsonb_build_object('concept', 'd13_provision', 'side', 'employer', 'amount', v_d13,
      'formula', format('%s / 12', v_gross));
  end if;
  if extract(month from v_from) = v_last_d13 and not v_leaving then
    v_cur := case when v_p.d13_mode = 'accumulated' then v_gross else 0 end;
    if v_pending + v_cur > 0 then
      v_lines := v_lines || jsonb_build_object('concept', 'd13_accumulated', 'side', 'income',
        'amount', round((v_pending + v_cur) / c_year_months, 2),
        'formula', case when v_cur > 0 then format('(%s acumulado + %s de este mes) / 12', v_pending, v_gross)
                        else format('%s acumulado antes de pasar a mensual / 12', v_pending) end);
    end if;
    select string_agg(to_char(r.period, 'MM/YYYY'), ', ' order by r.period) into v_open_months
      from public.payroll_slips s join public.payroll_runs r on r.id = s.run_id
     where s.employee_id = p_employee and r.status <> 'closed' and r.period >= v_period_from and r.period < v_from;
    if v_open_months is not null then
      v_block := v_block || to_jsonb(format(
        'Décimo tercero: cierra antes la nómina de %s y luego recalcula esta.', v_open_months));
    end if;
    if v_p.d13_mode = 'accumulated' then
      select count(*) into v_missing
        from generate_series(greatest(v_period_from, date_trunc('month', v_e.hired_on::timestamp)::date)::timestamp,
                             (v_from - interval '1 month')::timestamp, interval '1 month') g(m)
       where not exists (select 1 from public.payroll_slips s where s.employee_id = p_employee
                            and s.run_id in (select r.id from public.payroll_runs r where r.period = g.m::date));
      if v_missing > 0 then
        v_warn := v_warn || to_jsonb(format(
          'Décimo tercero: %s meses del periodo no pasaron por el sistema; agrégalos como «décimos de meses anteriores».', v_missing));
      end if;
    end if;
  end if;
  if v_leaving and (v_p.d13_mode = 'accumulated' or v_pending > 0) then
    v_warn := v_warn || to_jsonb('Sale este mes: su décimo tercero acumulado se paga en la liquidación (Anual y salidas).'::text);
  end if;

  -- Décimo cuarto: mensual, o acumulado y pagado en el último mes de su
  -- periodo regional (julio en Sierra y Amazonía, febrero en Costa e
  -- Insular), antes de su fecha límite, con el SBU vigente.
  v_d14 := round(v_sbu * v_factor * v_paid / c_month_days / c_year_months, 2);
  v_d14_month := public.legal_num('d14_period_start_month', v_from, v_scope)::int;
  v_last_d14 := case when v_d14_month = 1 then 12 else v_d14_month - 1 end;
  v_period_from := make_date(case when extract(month from v_from) >= v_d14_month then extract(year from v_from)::int
                                  else extract(year from v_from)::int - 1 end, v_d14_month, 1);
  -- Lo pendiente empieza después del último pago del D14 acumulado: si
  -- cambió la región, los calendarios se cruzan y lo provisionado bajo la
  -- región anterior también se paga (hasta un periodo más atrás).
  select greatest((v_period_from - interval '12 months')::date,
                  date_trunc('month', v_e.hired_on::timestamp)::date,
                  coalesce((max(r.period) + interval '1 month')::date, (v_period_from - interval '12 months')::date))
    into v_pending_from
    from public.payroll_slips s join public.payroll_runs r on r.id = s.run_id
   where s.employee_id = p_employee and r.status = 'closed' and r.period < v_from
     and exists (select 1 from public.payroll_lines l where l.slip_id = s.id and l.concept = 'd14_accumulated');
  select coalesce(sum(s.paid_days / c_month_days
                      * coalesce((s.snapshot->>'hours_per_week')::numeric, v_weekly) / v_weekly), 0) into v_pending
    from public.payroll_slips s join public.payroll_runs r on r.id = s.run_id
   where s.employee_id = p_employee and r.status = 'closed' and r.period >= v_pending_from and r.period < v_from
     and exists (select 1 from public.payroll_lines l where l.slip_id = s.id and l.concept = 'd14_provision');
  if v_p.d14_mode = 'monthly' then
    v_lines := v_lines || jsonb_build_object('concept', 'd14_monthly', 'side', 'income', 'amount', v_d14,
      'formula', format('%s × %s × %s días / 30 / 12', v_sbu, trim_scale(round(v_factor, 4)), trim_scale(v_paid)));
  elsif extract(month from v_from) <> v_last_d14 or v_leaving then
    v_lines := v_lines || jsonb_build_object('concept', 'd14_provision', 'side', 'employer', 'amount', v_d14,
      'formula', format('%s × %s × %s días / 30 / 12', v_sbu, trim_scale(round(v_factor, 4)), trim_scale(v_paid)));
  end if;
  if extract(month from v_from) = v_last_d14 and not v_leaving then
    v_cur := case when v_p.d14_mode = 'accumulated' then v_paid / c_month_days * v_factor else 0 end;
    if v_pending + v_cur > 0 then
      v_lines := v_lines || jsonb_build_object('concept', 'd14_accumulated', 'side', 'income',
        'amount', round(v_sbu * (v_pending + v_cur) / c_year_months, 2),
        'formula', case when v_cur > 0
                        then format('%s × (%s meses acumulados + %s de este mes) / 12', v_sbu,
                                    trim_scale(round(v_pending, 4)), trim_scale(round(v_cur, 4)))
                        else format('%s × %s meses acumulados antes de pasar a mensual / 12', v_sbu,
                                    trim_scale(round(v_pending, 4))) end);
    end if;
    -- Un mes del periodo con nómina sin cerrar: se cierra primero (si no,
    -- se pagaría dos veces); uno sin nómina no pasó por el sistema.
    select string_agg(to_char(r.period, 'MM/YYYY'), ', ' order by r.period) into v_open_months
      from public.payroll_slips s join public.payroll_runs r on r.id = s.run_id
     where s.employee_id = p_employee and r.status <> 'closed' and r.period >= v_pending_from and r.period < v_from;
    if v_open_months is not null then
      v_block := v_block || to_jsonb(format(
        'Décimo cuarto: cierra antes la nómina de %s y luego recalcula esta.', v_open_months));
    end if;
    if v_p.d14_mode = 'accumulated' then
      select count(*) into v_missing
        from generate_series(greatest(v_pending_from, v_period_from,
                                      date_trunc('month', v_e.hired_on::timestamp)::date)::timestamp,
                             (v_from - interval '1 month')::timestamp, interval '1 month') g(m)
       where not exists (select 1 from public.payroll_slips s where s.employee_id = p_employee
                            and s.run_id in (select r.id from public.payroll_runs r where r.period = g.m::date));
      if v_missing > 0 then
        v_warn := v_warn || to_jsonb(format(
          'Décimo cuarto: %s meses del periodo no pasaron por el sistema; agrégalos como «décimos de meses anteriores».', v_missing));
      end if;
    end if;
  end if;
  if v_leaving and (v_p.d14_mode = 'accumulated' or v_pending > 0) then
    v_warn := v_warn || to_jsonb('Sale este mes: su décimo cuarto acumulado se paga en la liquidación (Anual y salidas).'::text);
  end if;
  if (v_p.d13_mode = 'accumulated' or v_p.d14_mode = 'accumulated') and v_p.decimos_request_on is null then
    v_warn := v_warn || to_jsonb('Los décimos se acumulan sin la fecha del pedido escrito en la ficha.'::text);
  end if;

  -- Fondos de reserva desde el mes 13: los días pagados desde el aniversario.
  v_anniv := (v_e.hired_on
              + make_interval(months => (public.legal_num('reserve_fund_from_month', v_from) - 1)::int))::date;
  if v_anniv <= v_stop then
    v_fr_days := least(v_paid, public.payroll_paid_units(p_employee, greatest(v_anniv, v_start), v_stop));
  end if;
  if v_fr_days > 0 and v_paid > 0 then
    v_pct := public.legal_num('reserve_fund_pct', v_from);
    v_fr := round(v_gross * v_pct / 100 * v_fr_days / v_paid, 2);
    v_lines := v_lines || jsonb_build_object(
      'concept', case v_p.reserve_fund_mode when 'monthly' then 'reserve_fund_monthly' else 'reserve_fund_iess' end,
      'side', case v_p.reserve_fund_mode when 'monthly' then 'income' else 'employer' end,
      'amount', v_fr, 'formula', case when v_fr_days = v_paid then format('%s × %s %%', v_gross, trim_scale(v_pct))
        else format('%s × %s %% × %s / %s días', v_gross, trim_scale(v_pct), trim_scale(v_fr_days),
                    trim_scale(v_paid)) end);
  end if;

  -- 5) Retención del IR (LRTI y su reglamento; tabla, fracción básica, topes
  --    y exoneraciones vienen de G07). Proyección del año trabajado:
  --    · lo cerrado aquí, con su valor real;
  --    · este mes, con lo que de verdad ganó (bonos y horas incluidos);
  --    · los meses que faltan y los que no pasaron por el sistema, con el
  --      sueldo de la ficha (un bono no se repite);
  --    · más lo ganado con otros empleadores.
  --    Lo ya retenido: lo de aquí, lo de otros empleadores y, de los meses
  --    previos al sistema, lo que correspondía con el sueldo (presunto). Lo
  --    que falta se reparte en los meses que quedan; al salir, en este mes.
  v_taxable := v_gross - v_iess;
  -- Los gastos personales y lo de otros empleadores son de un año (el que
  -- dice la ficha): en otro año no se usan y se avisa.
  v_ir_ok := v_p.ir_year is null or v_p.ir_year = extract(year from v_from)::int;
  v_ir_income := case when v_ir_ok then v_p.ir_other_income else 0 end;
  v_ir_iess := case when v_ir_ok then v_p.ir_other_iess else 0 end;
  v_ir_withheld := case when v_ir_ok then v_p.ir_other_withheld else 0 end;
  v_ir_expenses := case when v_ir_ok then v_p.ir_personal_expenses else 0 end;
  if not v_ir_ok and v_p.ir_other_income + v_p.ir_other_withheld + v_p.ir_personal_expenses > 0 then
    v_warn := v_warn || to_jsonb(format(
      'Los datos del IR de la ficha (gastos personales y otros empleadores) son de %s: actualízalos para %s.',
      v_p.ir_year, extract(year from v_from)::int));
  end if;
  v_amt := v_p.base_salary
           + case when v_p.contract_type in ('eventual', 'ocasional')
                  then round(v_sbu * v_factor * public.legal_num('temporary_contract_surcharge_pct', v_from) / 100, 2)
                  else 0 end;
  v_recurring := v_amt - round(v_amt * v_iess_pct / 100, 2);
  select coalesce(sum(s.taxable), 0), coalesce(sum(s.income_tax), 0), count(*)
    into v_prev_tx, v_prev_ir, v_prev_n
    from public.payroll_slips s join public.payroll_runs r on r.id = s.run_id
   where s.employee_id = p_employee and r.status = 'closed'
     and r.period >= date_trunc('year', v_from::timestamp)::date and r.period < v_from;
  v_first_m := extract(month from greatest(v_e.hired_on, date_trunc('year', v_from::timestamp)::date));
  v_before := greatest(0, extract(month from v_from) - v_first_m - v_prev_n);
  v_future := case when v_leaving then 0 else c_year_months - extract(month from v_from) end;
  v_left := v_future + 1;
  v_worked_m := v_prev_n + v_before + 1 + v_future;
  -- Con otros empleadores: lo ganado menos su aporte personal al IESS (107).
  v_project := v_prev_tx + v_taxable + v_recurring * (v_before + v_future) + v_ir_income - v_ir_iess;
  v_project_rec := v_prev_tx + v_recurring * (v_before + 1 + v_future) + v_ir_income - v_ir_iess;
  -- Exoneraciones: tercera edad o discapacidad (o su sustituto), la mayor
  -- (la misma regla del anexo RDEP, ir_exemptions).
  v_ex := public.ir_exemptions(p_employee, v_to, v_from);
  v_exempt := greatest((v_ex->>'senior')::numeric, (v_ex->>'disability')::numeric);
  v_tax := public.payroll_income_tax(greatest(0, v_project - v_exempt), v_from);
  v_tax_rec := public.payroll_income_tax(greatest(0, v_project_rec - v_exempt), v_from);
  if v_tax > 0 or v_tax_rec > 0 then
    v_rebate := (public.ir_personal_expense_rebate(p_employee, v_ir_expenses, v_from, v_to)->>'rebate')::numeric;
  end if;
  v_due := greatest(0, v_tax - v_rebate);
  v_due_rec := greatest(0, v_tax_rec - v_rebate);
  -- Lo presunto de los meses previos al sistema es lo que este empleador
  -- debía retener (sin lo que ya retuvo otro).
  if v_before > 0 and v_worked_m > 0 then
    v_presumed := round(greatest(0, v_due_rec - v_ir_withheld) * v_before / v_worked_m, 2);
  end if;
  v_withheld := v_prev_ir + v_ir_withheld + v_presumed;
  if v_ir_income > 0 and not v_p.ir_withholding_agent then
    v_warn := v_warn || to_jsonb('El impuesto a la renta lo retiene el otro empleador (paga más): aquí no se retiene.'::text);
  else
    v_ir := greatest(0, round((v_due - v_withheld) / v_left, 2));
    if v_leaving and v_withheld > v_due then
      v_warn := v_warn || to_jsonb('Lo retenido este año pasa del impuesto: la persona lo recupera con el formulario 107 o su declaración.'::text);
    end if;
  end if;
  if v_ir > 0 then
    v_lines := v_lines || jsonb_build_object('concept', 'income_tax', 'side', 'deduction', 'amount', v_ir,
      'formula', format('(%s impuesto del año − %s ya retenido) / %s meses', v_due, v_withheld, trim_scale(v_left)));
  end if;

  -- 6) Anticipos, descuentos autorizados, multas (con reglamento y tope) y
  --    décimos de meses anteriores al sistema.
  if v_advance > 0 then
    v_lines := v_lines || jsonb_build_object('concept', 'advance', 'side', 'deduction', 'amount', v_advance,
      'formula', 'Anticipo entregado');
  end if;
  if v_discount > 0 then
    v_lines := v_lines || jsonb_build_object('concept', 'discount', 'side', 'deduction', 'amount', v_discount,
      'formula', 'Descuento autorizado por escrito');
  end if;
  -- Multas y faltantes de caja: solo con reglamento interno aprobado y,
  -- juntos, hasta el tope de lo ganado (CT art. 44; G05 no los descuenta solo).
  if v_fine + v_short > 0 then
    select le.internal_regulation_approved_on into v_regulation
      from public.branches b join public.legal_entities le on le.id = b.legal_entity_id where b.id = v_e.branch_id;
    if v_regulation is null or v_regulation > v_to then
      v_block := v_block || to_jsonb('Hay multas o faltantes de caja sin reglamento interno aprobado (CT art. 44): quítalos o registra el reglamento.'::text);
    end if;
    v_pct := public.legal_num('fine_cap_pct', v_from);
    v_fine_cap := round(v_gross * v_pct / 100, 2);
    if v_fine + v_short > v_fine_cap then
      v_fine := round(v_fine * v_fine_cap / (v_fine + v_short), 2);
      v_short := v_fine_cap - v_fine;
      v_warn := v_warn || to_jsonb(format('Las multas y los faltantes de caja pasaban del %s %% de lo ganado: se descuenta solo el tope.', trim_scale(v_pct)));
    end if;
    if v_fine > 0 then
      v_lines := v_lines || jsonb_build_object('concept', 'fine', 'side', 'deduction', 'amount', v_fine,
        'formula', format('Multa del reglamento interno (con los faltantes, máximo %s %% de lo ganado)', trim_scale(v_pct)));
    end if;
    if v_short > 0 then
      v_lines := v_lines || jsonb_build_object('concept', 'shortfall', 'side', 'deduction', 'amount', v_short,
        'formula', format('Faltante de caja del reglamento interno (con las multas, máximo %s %% de lo ganado)', trim_scale(v_pct)));
    end if;
  end if;
  if v_prior > 0 then
    v_lines := v_lines || jsonb_build_object('concept', 'decimos_prior', 'side', 'income', 'amount', v_prior,
      'formula', 'Décimos de meses que no pasaron por el sistema');
  end if;

  -- 7) Lo que paga el empleador además.
  foreach v_k in array array['iess_employer', 'iece', 'secap'] loop
    v_pct := public.legal_num(v_k || '_pct', v_from);
    v_lines := v_lines || jsonb_build_object('concept', v_k, 'side', 'employer',
      'amount', round(v_gross * v_pct / 100, 2), 'formula', format('%s × %s %%', v_gross, trim_scale(v_pct)));
  end loop;
  v_pct := public.legal_num('vacation_divisor', v_from);
  v_lines := v_lines || jsonb_build_object('concept', 'vacation_provision', 'side', 'employer',
    'amount', round(v_gross / v_pct, 2), 'formula', format('%s / %s', v_gross, trim_scale(v_pct)));

  select coalesce(sum((l->>'amount')::numeric) filter (where l->>'side' = 'income'), 0),
         coalesce(sum((l->>'amount')::numeric) filter (where l->>'side' = 'deduction'), 0),
         coalesce(sum((l->>'amount')::numeric) filter (where l->>'side' = 'employer'
                                                         and l->>'concept' not in ('d13_provision', 'd14_provision',
                                                                                   'reserve_fund_iess')), 0)
    into v_income, v_deduct, v_employer
    from jsonb_array_elements(v_lines) l;
  if v_income - v_deduct < 0 then
    v_block := v_block || to_jsonb('El neto salió negativo: revisa los anticipos y descuentos.'::text);
  end if;

  insert into public.payroll_slips (tenant_id, run_id, employee_id, branch_id, snapshot, paid_days, gross, taxable,
    income_tax, income_total, deduction_total, net, employer_cost, warnings, blockers)
  values (v_run.tenant_id, p_run, p_employee, v_e.branch_id,
    jsonb_build_object(
      'first_names', v_e.first_names, 'last_names', v_e.last_names, 'id_type', v_e.id_type,
      'id_number', v_e.id_number, 'hired_on', v_e.hired_on, 'terminated_on', v_e.terminated_on,
      'base_salary', v_p.base_salary, 'hours_per_week', v_p.hours_per_week, 'contract_type', v_p.contract_type,
      'labor_scope', v_scope,
      'position', (select jp.name from public.job_positions jp where jp.id = v_e.position_id),
      'branch', (select b.name from public.branches b where b.id = v_e.branch_id),
      'employer', (select le.legal_name from public.branches b join public.legal_entities le on le.id = b.legal_entity_id
                    where b.id = v_e.branch_id),
      'ruc', (select le.ruc from public.branches b join public.legal_entities le on le.id = b.legal_entity_id
               where b.id = v_e.branch_id),
      -- El RUC que pagó (las declaraciones de G14 lo leen de aquí aunque la
      -- sucursal cambie de RUC después).
      'legal_entity_id', (select b.legal_entity_id from public.branches b where b.id = v_e.branch_id)),
    v_paid, v_gross, v_taxable, v_ir, v_income, v_deduct, v_income - v_deduct,
    -- Costo: lo ganado, más los décimos y los fondos de reserva de este mes
    -- (en el rol o acumulados) y lo patronal.
    v_gross + v_d13 + v_d14 + v_fr + v_employer, v_warn, v_block)
  returning id into v_slip;

  insert into public.payroll_lines (tenant_id, slip_id, position, concept, side, quantity, amount, formula)
  select v_run.tenant_id, v_slip, l.ord, l.v->>'concept', l.v->>'side', (l.v->>'quantity')::numeric,
         (l.v->>'amount')::numeric, l.v->>'formula'
    from jsonb_array_elements(v_lines) with ordinality as l(v, ord)
   where (l.v->>'amount')::numeric <> 0 or l.v->>'concept' = 'salary';
end $$;
revoke all on function public.payroll_calculate_slip(uuid, uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 3) Calcular y el flujo (RRHH revisa, contabilidad aprueba)
-- ---------------------------------------------------------------------
-- Quien lee nóminas: payroll.review o payroll.approve (para todo el
-- negocio), con el módulo y el acuerdo de confidencialidad.
create or replace function public.payroll_read_guard()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
begin
  return public.rrhh_guard(case when public.has_tenant_permission('payroll.approve')
                                 and not public.has_tenant_permission('payroll.review')
                                then 'payroll.approve' else 'payroll.review' end);
end $$;
revoke all on function public.payroll_read_guard() from public, anon, authenticated;

create or replace function public.calculate_payroll(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard  jsonb := public.rrhh_guard('payroll.review');
  v_run    public.payroll_runs%rowtype;
  v_prev   public.payroll_runs%rowtype;
  v_to     date;
  v_params jsonb := '{}'::jsonb;
  v_warn   jsonb := '[]'::jsonb;
  v_block  jsonb := '[]'::jsonb;
  v_key    text;
  v_emp    record;
  v_r      record;
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_run from public.payroll_runs
   where id = public.try_uuid(p->>'run_id') and tenant_id = public.current_tenant_id()
   for update;
  if v_run.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa nómina no existe.');
  end if;
  if v_run.status <> 'draft' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Solo se recalcula una nómina en borrador (devuélvela primero).');
  end if;
  v_to := (v_run.period + interval '1 month' - interval '1 day')::date;
  begin
    -- La versión de cada parámetro con la que se calcula (queda guardada).
    foreach v_key in array public.payroll_param_keys() loop
      if public.legal_param_full(v_key, v_run.period) is null then
        raise exception 'Falta el parámetro legal % vigente en %. Pide al desarrollador que lo cargue en la consola.',
          v_key, to_char(v_run.period, 'MM/YYYY') using errcode = 'P0001';
      end if;
      v_params := v_params || jsonb_build_object(v_key, public.legal_param_full(v_key, v_run.period));
    end loop;
    -- El calendario del décimo cuarto de cada región con personal.
    for v_r in select distinct public.labor_scope(e.branch_id) as scope from public.employees e
                where e.tenant_id = v_run.tenant_id and e.hired_on <= v_to
                  and (e.terminated_on is null or e.terminated_on >= v_run.period) loop
      if public.legal_param_full('d14_period_start_month', v_run.period, v_r.scope) is null then
        raise exception 'Falta el parámetro legal d14_period_start_month (%) vigente en %.', v_r.scope,
          to_char(v_run.period, 'MM/YYYY') using errcode = 'P0001';
      end if;
      v_params := v_params || jsonb_build_object('d14_period_start_month@' || v_r.scope,
                                                 public.legal_param_full('d14_period_start_month', v_run.period, v_r.scope));
    end loop;
    -- Los feriados locales de cada cantón con personal (G09).
    for v_r in select distinct public.holiday_scope(e.branch_id) as scope
                 from public.employees e join public.branches b on b.id = e.branch_id
                where e.tenant_id = v_run.tenant_id and b.holiday_canton is not null and e.hired_on <= v_to
                  and (e.terminated_on is null or e.terminated_on >= v_run.period) loop
      v_params := v_params || jsonb_build_object('local_holidays@' || v_r.scope,
                                                 public.legal_param_full('local_holidays', v_run.period, v_r.scope));
    end loop;
    -- Una marcación que pasa la medianoche del último día termina en el mes
    -- siguiente: hace falta su lista de feriados (en diciembre, la del año
    -- que viene).
    if exists (select 1 from public.time_entries t
                where t.tenant_id = v_run.tenant_id and t.clock_out is not null
                  and (t.clock_in at time zone 'America/Guayaquil')::date between v_run.period and v_to
                  and (t.clock_out at time zone 'America/Guayaquil')::date > v_to) then
      if public.legal_param_full('holidays', v_to + 1) is null then
        raise exception 'Falta la lista de feriados vigente el %: pide al desarrollador que la cargue en la consola.',
          to_char(v_to + 1, 'DD/MM/YYYY') using errcode = 'P0001';
      end if;
      v_params := v_params || jsonb_build_object('holidays@next', public.legal_param_full('holidays', v_to + 1));
    end if;

    if exists (select 1 from public.payroll_runs x
                where x.tenant_id = v_run.tenant_id and x.status <> 'closed' and x.period < v_run.period
                  and x.period >= (v_run.period - interval '12 months')::date) then
      v_warn := v_warn || to_jsonb('Hay nóminas anteriores sin cerrar: el impuesto a la renta y los décimos acumulados salen de las cerradas (al cerrarlas, esta pide recalcular).'::text);
    end if;
    -- Un cantón con personal sin su lista de feriados locales del mes.
    for v_r in select distinct b.holiday_canton as canton, public.holiday_scope(b.id) as scope
                 from public.employees e join public.branches b on b.id = e.branch_id
                where e.tenant_id = v_run.tenant_id and b.holiday_canton is not null and e.hired_on <= v_to
                  and (e.terminated_on is null or e.terminated_on >= v_run.period) loop
      if public.legal_param_full('local_holidays', v_run.period, v_r.scope) is null then
        v_warn := v_warn || to_jsonb(format(
          'Falta la lista de feriados locales de %s para %s: pide al desarrollador que la cargue (sin ella, sus feriados se pagan como días normales).',
          v_r.canton, extract(year from v_run.period)::int));
      end if;
    end loop;
    if exists (select 1 from public.employees e join public.branches b on b.id = e.branch_id
                where e.tenant_id = v_run.tenant_id and b.labor_region = 'insular' and e.hired_on <= v_to
                  and (e.terminated_on is null or e.terminated_on >= v_run.period)) then
      v_warn := v_warn || to_jsonb('Galápagos: el ajuste de sueldos con el IPCEG no se aplica solo (DUDOSO); confírmalo con el contador.'::text);
    end if;
    -- El 10 % de servicio cobrado en el mes, por sucursal (el reparto espera al contador).
    for v_r in select b.name, sum(ei.tip) as tips
                 from public.electronic_invoices ei
                 join public.sri_emission_points sp on sp.id = ei.emission_point_id
                 join public.cash_registers cr on cr.id = sp.cash_register_id
                 join public.branches b on b.id = cr.branch_id
                where ei.tenant_id = v_run.tenant_id and ei.doc_type = '01' and ei.status = 'autorizada'
                  and ei.environment = 2 and ei.issue_date between v_run.period and v_to and ei.tip > 0
                group by b.name order by b.name loop
      v_warn := v_warn || to_jsonb(format('Se cobraron %s de servicio en %s: el reparto está pendiente del contador (docs/25 §8).',
                                          v_r.tips, v_r.name));
    end loop;
    -- Marcaciones del mes anterior registradas después de revisar su nómina.
    select * into v_prev from public.payroll_runs
     where tenant_id = v_run.tenant_id and period = (v_run.period - interval '1 month')::date and status <> 'draft';
    if v_prev.id is not null and v_prev.reviewed_at is not null and exists (
         select 1 from public.time_entries t
          where t.tenant_id = v_run.tenant_id
            and (t.clock_in at time zone 'America/Guayaquil')::date between v_prev.period and v_run.period - 1
            and greatest(t.created_at, coalesce(t.edited_at, t.created_at), coalesce(t.clocked_out_at, t.created_at))
                > v_prev.reviewed_at) then
      v_warn := v_warn || to_jsonb('Hay marcaciones del mes anterior registradas después de revisar su nómina: págalas aquí con una bonificación si corresponde.'::text);
    end if;

    delete from public.payroll_slips where run_id = v_run.id;
    for v_emp in
      select e.id, e.first_names, e.last_names,
             exists (select 1 from public.employee_payroll ep where ep.employee_id = e.id) as has_payroll
        from public.employees e
       where e.tenant_id = v_run.tenant_id and e.hired_on <= v_to
         and (e.terminated_on is null or e.terminated_on >= v_run.period)
       order by e.last_names, e.first_names
    loop
      if not v_emp.has_payroll then
        v_warn := v_warn || to_jsonb(format('%s %s no tiene sueldo en su ficha: no entra en la nómina.',
                                            v_emp.first_names, v_emp.last_names));
        continue;
      end if;
      perform public.payroll_calculate_slip(v_run.id, v_emp.id);
    end loop;
    -- Ajustes de alguien que no tiene rol (salió o perdió su sueldo).
    for v_r in select distinct e.first_names, e.last_names
                 from public.payroll_adjustments a join public.employees e on e.id = a.employee_id
                where a.run_id = v_run.id
                  and not exists (select 1 from public.payroll_slips s where s.run_id = v_run.id and s.employee_id = a.employee_id) loop
      v_block := v_block || to_jsonb(format('%s %s tiene ajustes pero no entra en esta nómina: quítalos.',
                                            v_r.first_names, v_r.last_names));
    end loop;
  exception
    when sqlstate 'P0001' then
      update public.payroll_runs set calculated_at = null where id = v_run.id;
      return jsonb_build_object('ok', false, 'error', 'not_configured', 'message', sqlerrm);
    when unique_violation or check_violation or foreign_key_violation then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Otra persona cambió esta nómina; vuelve a cargarla.');
  end;
  update public.payroll_runs
     set params = v_params,
         warnings = v_warn || coalesce((select jsonb_agg(to_jsonb(format('%s %s: %s', s.snapshot->>'first_names',
                                                s.snapshot->>'last_names', w #>> '{}')))
                                         from public.payroll_slips s, jsonb_array_elements(s.warnings) w
                                        where s.run_id = v_run.id), '[]'::jsonb),
         blockers = v_block || coalesce((select jsonb_agg(to_jsonb(format('%s %s: %s', s.snapshot->>'first_names',
                                                s.snapshot->>'last_names', w #>> '{}')))
                                          from public.payroll_slips s, jsonb_array_elements(s.blockers) w
                                         where s.run_id = v_run.id), '[]'::jsonb),
         inputs_fingerprint = public.payroll_inputs_fingerprint(v_run.id),
         calculated_at = now(), calculated_by = auth.uid()
   where id = v_run.id;
  perform public.log_audit('payroll.calculated', 'payroll_run', v_run.id::text,
    jsonb_build_object('period', v_run.period));
  return jsonb_build_object('ok', true, 'id', v_run.id,
    'slips', (select count(*) from public.payroll_slips where run_id = v_run.id));
end $$;
revoke all on function public.calculate_payroll(jsonb) from public, anon;
grant execute on function public.calculate_payroll(jsonb) to authenticated;

-- Abre la nómina de un mes y la calcula; si el cálculo falla, no queda nada.
create or replace function public.create_payroll_run(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard  jsonb := public.rrhh_guard('payroll.review');
  v_raw    text := btrim(coalesce(p->>'period', ''));
  v_period date;
  v_id     uuid;
  v_res    jsonb;
begin
  if v_guard is not null then return v_guard; end if;
  -- «2026-10» (lo que da un <input type=month>) o una fecha completa.
  v_period := date_trunc('month', public.try_date(case when v_raw ~ '^[0-9]{4}-[0-9]{2}$' then v_raw || '-01' else v_raw end))::date;
  if v_period is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe el mes como AAAA-MM (por ejemplo, 2026-10).');
  end if;
  if v_period > date_trunc('month', now() at time zone 'America/Guayaquil')::date then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige un mes que ya empezó.');
  end if;
  begin
    insert into public.payroll_runs (period, created_by) values (v_period, auth.uid())
    on conflict (tenant_id, period) do nothing
    returning id into v_id;
    if v_id is null then
      return jsonb_build_object('ok', false, 'error', 'duplicate', 'message', 'Ya existe la nómina de ese mes.');
    end if;
    v_res := public.calculate_payroll(jsonb_build_object('run_id', v_id));
    if not coalesce((v_res->>'ok')::boolean, false) then
      raise exception using errcode = 'P0001', message = coalesce(v_res->>'message', 'No se pudo calcular la nómina.');
    end if;
    perform public.log_audit('payroll.created', 'payroll_run', v_id::text, jsonb_build_object('period', v_period));
  exception when sqlstate 'P0001' then
    -- Se deshace la nómina recién abierta: no queda un borrador sin calcular.
    return v_res;
  end;
  return v_res || jsonb_build_object('id', v_id);
end $$;
revoke all on function public.create_payroll_run(jsonb) from public, anon;
grant execute on function public.create_payroll_run(jsonb) to authenticated;

-- Borrar un borrador abierto por error (lo que salió del borrador queda).
create or replace function public.delete_payroll_run(p_id uuid)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard  jsonb := public.rrhh_guard('payroll.review');
  v_period date;
begin
  if v_guard is not null then return v_guard; end if;
  delete from public.payroll_runs
   where id = p_id and tenant_id = public.current_tenant_id() and status = 'draft'
  returning period into v_period;
  if v_period is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa nómina no existe o ya no está en borrador.');
  end if;
  perform public.log_audit('payroll.deleted', 'payroll_run', p_id::text, jsonb_build_object('period', v_period));
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.delete_payroll_run(uuid) from public, anon;
grant execute on function public.delete_payroll_run(uuid) to authenticated;

-- Bonos, anticipos, descuentos, multas y décimos de meses anteriores: solo
-- en borrador, de alguien que entra en la nómina; recalcula, y si el
-- cálculo falla el ajuste no queda.
create or replace function public.save_payroll_adjustment(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard      jsonb := public.rrhh_guard('payroll.review');
  v_run        public.payroll_runs%rowtype;
  v_kind       text := p->>'kind';
  v_amount     numeric := round(public.try_numeric(p->>'amount'), 2);
  v_note       text := btrim(coalesce(p->>'note', ''));
  v_emp        public.employees%rowtype;
  v_to         date;
  v_regulation date;
  v_res        jsonb;
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_run from public.payroll_runs
   where id = public.try_uuid(p->>'run_id') and tenant_id = public.current_tenant_id()
   for update;
  if v_run.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa nómina no existe.');
  end if;
  if v_run.status <> 'draft' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'La nómina ya no está en borrador.');
  end if;
  v_to := (v_run.period + interval '1 month' - interval '1 day')::date;
  select * into v_emp from public.employees
   where id = public.try_uuid(p->>'employee_id') and tenant_id = v_run.tenant_id;
  if v_emp.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa ficha no existe.');
  end if;
  if public.is_own_employee(v_emp.id) then
    return public.own_employee_refusal();
  end if;
  if not exists (select 1 from public.employee_payroll ep where ep.employee_id = v_emp.id)
     or v_emp.hired_on > v_to or coalesce(v_emp.terminated_on, 'infinity'::date) < v_run.period then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Esa persona no entra en esta nómina (sin sueldo en la ficha o fuera del mes).');
  end if;
  if v_kind is null or v_kind not in ('bonus', 'advance', 'discount', 'fine', 'shortfall', 'decimos_prior')
     or v_amount is null or v_amount <= 0 or v_amount > 100000 or char_length(v_note) not between 3 and 300 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Revisa el tipo, el valor y el motivo (los descuentos necesitan la autorización escrita).');
  end if;
  if v_kind in ('fine', 'shortfall') then
    select le.internal_regulation_approved_on into v_regulation
      from public.branches b join public.legal_entities le on le.id = b.legal_entity_id where b.id = v_emp.branch_id;
    if v_regulation is null or v_regulation > v_to then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Sin reglamento interno aprobado no hay multas ni descuentos de faltantes de caja (CT art. 44).');
    end if;
  end if;
  begin
    insert into public.payroll_adjustments (tenant_id, run_id, employee_id, kind, amount, note, created_by)
    values (v_run.tenant_id, v_run.id, v_emp.id, v_kind, v_amount, v_note, auth.uid());
    perform public.log_audit('payroll.adjustment_saved', 'payroll_run', v_run.id::text,
      jsonb_build_object('employee', v_emp.id, 'kind', v_kind, 'amount', v_amount));
    v_res := public.calculate_payroll(jsonb_build_object('run_id', v_run.id));
    if not coalesce((v_res->>'ok')::boolean, false) then
      raise exception using errcode = 'P0001', message = coalesce(v_res->>'message', 'No se pudo recalcular.');
    end if;
  exception when sqlstate 'P0001' then
    return v_res;
  end;
  return v_res;
end $$;
revoke all on function public.save_payroll_adjustment(jsonb) from public, anon;
grant execute on function public.save_payroll_adjustment(jsonb) to authenticated;

create or replace function public.delete_payroll_adjustment(p_id uuid)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.rrhh_guard('payroll.review');
  v_run   public.payroll_runs%rowtype;
  v_adj   public.payroll_adjustments%rowtype;
  v_res   jsonb;
begin
  if v_guard is not null then return v_guard; end if;
  select r.* into v_run from public.payroll_runs r
    join public.payroll_adjustments a on a.run_id = r.id
   where a.id = p_id and a.tenant_id = public.current_tenant_id()
   for update of r;
  if v_run.id is null or v_run.status <> 'draft' then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese ajuste no existe o la nómina ya no está en borrador.');
  end if;
  select * into v_adj from public.payroll_adjustments where id = p_id;
  if public.is_own_employee(v_adj.employee_id) then
    return public.own_employee_refusal();
  end if;
  begin
    delete from public.payroll_adjustments where id = p_id;
    -- La bitácora guarda qué se borró (la fila ya no existe).
    perform public.log_audit('payroll.adjustment_deleted', 'payroll_run', v_run.id::text,
      jsonb_build_object('id', p_id, 'employee', v_adj.employee_id, 'kind', v_adj.kind, 'amount', v_adj.amount,
                         'note', v_adj.note));
    v_res := public.calculate_payroll(jsonb_build_object('run_id', v_run.id));
    if not coalesce((v_res->>'ok')::boolean, false) then
      raise exception using errcode = 'P0001', message = coalesce(v_res->>'message', 'No se pudo recalcular.');
    end if;
  exception when sqlstate 'P0001' then
    return v_res;
  end;
  return v_res;
end $$;
revoke all on function public.delete_payroll_adjustment(uuid) from public, anon;
grant execute on function public.delete_payroll_adjustment(uuid) to authenticated;

-- Subir al mínimo (SBU proporcional a la jornada) a quien quedó por debajo,
-- por ejemplo cuando sube el SBU en enero. Con una nómina, la recalcula
-- (eso pide además el permiso de nómina); si el cálculo falla, no queda
-- nada cambiado. Nadie se sube el sueldo a sí mismo.
create or replace function public.raise_salaries_to_minimum(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.rrhh_guard('hr.manage');
  v_run   public.payroll_runs%rowtype;
  v_on    date := (now() at time zone 'America/Guayaquil')::date;
  v_ids   jsonb;
  v_res   jsonb;
begin
  if v_guard is not null then return v_guard; end if;
  if not public.is_admin() and cardinality(public.my_known_cedulas()) = 0 then
    return public.own_employee_refusal();
  end if;
  if public.try_uuid(p->>'run_id') is not null then
    v_guard := public.rrhh_guard('payroll.review');
    if v_guard is not null then return v_guard; end if;
    select * into v_run from public.payroll_runs
     where id = public.try_uuid(p->>'run_id') and tenant_id = public.current_tenant_id()
     for update;
    if v_run.id is null or v_run.status <> 'draft' then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Esa nómina no está en borrador.');
    end if;
    v_on := v_run.period;
  end if;
  begin
    with raised as (
      update public.employee_payroll ep
         set base_salary = round(public.legal_num('sbu', v_on) * ep.hours_per_week / public.legal_num('weekly_hours', v_on), 2),
             -- Rige desde el mes de la nómina (el aviso al IESS se cuenta desde ahí).
             salary_since = v_on,
             updated_at = now()
        from public.employees e
       where e.id = ep.employee_id and e.tenant_id = public.current_tenant_id() and e.status = 'active'
         and not public.is_own_employee(e.id)
         and ep.base_salary < round(public.legal_num('sbu', v_on) * ep.hours_per_week / public.legal_num('weekly_hours', v_on), 2)
      returning ep.employee_id)
    select coalesce(jsonb_agg(employee_id), '[]'::jsonb) into v_ids from raised;
    perform public.log_audit('hr.salaries_raised_to_minimum', 'employee', null,
      jsonb_build_object('employees', v_ids, 'sbu', public.legal_num('sbu', v_on)));
    if v_run.id is not null then
      v_res := public.calculate_payroll(jsonb_build_object('run_id', v_run.id));
      if not coalesce((v_res->>'ok')::boolean, false) then
        raise exception using errcode = 'P0001', message = coalesce(v_res->>'message', 'No se pudo recalcular la nómina.');
      end if;
      return v_res || jsonb_build_object('raised', jsonb_array_length(v_ids));
    end if;
  exception when sqlstate 'P0001' then
    -- Se deshace la subida: el cálculo falló.
    return coalesce(v_res, jsonb_build_object('ok', false, 'error', 'not_configured', 'message', sqlerrm));
  end;
  return jsonb_build_object('ok', true, 'raised', jsonb_array_length(v_ids));
end $$;
revoke all on function public.raise_salaries_to_minimum(jsonb) from public, anon;
grant execute on function public.raise_salaries_to_minimum(jsonb) to authenticated;

-- La fecha en que el ministerio aprobó el reglamento interno de un RUC
-- (sin ella no hay multas). Vacía la quita.
create or replace function public.set_internal_regulation(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.rrhh_guard('hr.manage');
  v_raw   text := nullif(btrim(coalesce(p->>'approved_on', '')), '');
  v_on    date := public.try_date(v_raw);
begin
  if v_guard is not null then return v_guard; end if;
  if (v_raw is not null and v_on is null) or v_on > (now() at time zone 'America/Guayaquil')::date then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Revisa la fecha de aprobación del reglamento.');
  end if;
  update public.legal_entities set internal_regulation_approved_on = v_on, updated_at = now()
   where id = public.try_uuid(p->>'legal_entity_id') and tenant_id = public.current_tenant_id();
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese RUC no existe.');
  end if;
  perform public.log_audit('hr.internal_regulation_saved', 'legal_entity', p->>'legal_entity_id',
    jsonb_build_object('approved_on', v_on));
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.set_internal_regulation(jsonb) from public, anon;
grant execute on function public.set_internal_regulation(jsonb) to authenticated;

-- Avanzar o devolver la nómina. Quien revisó no aprueba (doble control);
-- nada avanza si los datos o los parámetros del mes cambiaron después de
-- calcular, si hay avisos legales sin confirmar, o si algo la bloquea.
create or replace function public.advance_payroll_run(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_action text := p->>'action';
  v_guard  jsonb;
  v_run    public.payroll_runs%rowtype;
  v_reason text := btrim(coalesce(p->>'reason', ''));
  v_today  date := (now() at time zone 'America/Guayaquil')::date;
  v_from_status text;
begin
  v_guard := case v_action
               when 'review' then public.rrhh_guard('payroll.review')
               when 'approve' then public.rrhh_guard('payroll.approve')
               when 'close' then public.rrhh_guard('payroll.approve')
               else public.payroll_read_guard() end;
  if v_guard is not null then return v_guard; end if;
  if v_action is null or v_action not in ('review', 'approve', 'close', 'return') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Acción no válida.');
  end if;
  select * into v_run from public.payroll_runs
   where id = public.try_uuid(p->>'run_id') and tenant_id = public.current_tenant_id()
   for update;
  if v_run.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa nómina no existe.');
  end if;
  -- El estado del que parte cada paso (en una variable: el IF de plpgsql no
  -- admite un CASE con THEN dentro de la condición).
  v_from_status := case v_action when 'review' then 'draft' when 'approve' then 'reviewed'
                                 when 'close' then 'approved' end;
  if v_from_status is not null then
    if v_run.status = v_from_status
       and (v_run.inputs_fingerprint is distinct from public.payroll_inputs_fingerprint(v_run.id)
            or public.payroll_params_changed(v_run.id)) then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', case when v_action = 'review'
                        then 'Cambiaron datos o valores legales del mes después de calcular: recalcula la nómina.'
                        else 'Cambiaron datos o valores legales del mes después de calcular: devuélvela y recalcúlala.' end);
    end if;
  end if;
  if v_action = 'review' then
    if v_run.status <> 'draft' or v_run.calculated_at is null then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Solo se revisa una nómina calculada en borrador.');
    end if;
    if not exists (select 1 from public.payroll_slips where run_id = v_run.id) then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'La nómina no tiene roles: revisa que las fichas tengan sueldo.');
    end if;
    if jsonb_array_length(v_run.blockers) > 0 then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Hay problemas que impiden revisarla: ' || (v_run.blockers->>0)
                   || case when jsonb_array_length(v_run.blockers) > 1
                           then format(' (y %s más).', jsonb_array_length(v_run.blockers) - 1) else '' end);
    end if;
    update public.payroll_runs set status = 'reviewed', reviewed_at = now(), reviewed_by = auth.uid() where id = v_run.id;
  elsif v_action = 'approve' then
    if v_run.status <> 'reviewed' then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Primero RRHH revisa la nómina.');
    end if;
    if v_run.reviewed_by = auth.uid() then
      return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Quien revisó la nómina no puede aprobarla: la aprueba otra persona (contabilidad).');
    end if;
    if jsonb_array_length(public.payroll_pending_notices(v_run.id)) > 0 then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Hay cambios legales de este mes sin confirmar por RRHH y contabilidad: confírmalos antes de aprobar.');
    end if;
    update public.payroll_runs set status = 'approved', approved_at = now(), approved_by = auth.uid() where id = v_run.id;
  elsif v_action = 'close' then
    if v_run.status <> 'approved' then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Solo se cierra una nómina aprobada.');
    end if;
    if v_today <= (v_run.period + interval '1 month' - interval '1 day')::date then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'La nómina de un mes se cierra cuando el mes ya terminó.');
    end if;
    if jsonb_array_length(public.payroll_pending_notices(v_run.id)) > 0 then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Hay cambios legales de este mes sin confirmar por RRHH y contabilidad: confírmalos antes de cerrar.');
    end if;
    update public.payroll_runs set status = 'closed', closed_at = now(), closed_by = auth.uid() where id = v_run.id;
  else
    if v_run.status not in ('reviewed', 'approved') then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Solo se devuelve una nómina revisada o aprobada; una cerrada ya no cambia.');
    end if;
    if char_length(v_reason) not between 3 and 300 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El motivo va de 3 a 300 caracteres.');
    end if;
    update public.payroll_runs set status = 'draft', reviewed_at = null, reviewed_by = null,
           approved_at = null, approved_by = null where id = v_run.id;
  end if;
  perform public.log_audit('payroll.' || v_action, 'payroll_run', v_run.id::text,
    jsonb_build_object('period', v_run.period)
    || case when v_action = 'return' then jsonb_build_object('reason', v_reason) else '{}'::jsonb end);
  return jsonb_build_object('ok', true, 'id', v_run.id);
end $$;
revoke all on function public.advance_payroll_run(jsonb) from public, anon;
grant execute on function public.advance_payroll_run(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 4) Lecturas
-- ---------------------------------------------------------------------
create or replace function public.payroll_runs_overview()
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
    'can_manage', public.has_tenant_permission('hr.manage'),
    'legal_entities', coalesce((select jsonb_agg(jsonb_build_object('id', le.id, 'legal_name', le.legal_name,
        'internal_regulation_approved_on', le.internal_regulation_approved_on) order by le.legal_name)
      from public.legal_entities le where le.tenant_id = public.current_tenant_id()), '[]'::jsonb),
    'runs', coalesce((select jsonb_agg(jsonb_build_object(
        'id', r.id, 'period', r.period, 'status', r.status, 'calculated_at', r.calculated_at,
        'employees', (select count(*) from public.payroll_slips s where s.run_id = r.id),
        'net', (select coalesce(sum(s.net), 0) from public.payroll_slips s where s.run_id = r.id),
        'cost', (select coalesce(sum(s.employer_cost), 0) from public.payroll_slips s where s.run_id = r.id))
        order by r.period desc)
      from public.payroll_runs r where r.tenant_id = public.current_tenant_id()), '[]'::jsonb));
end $$;
revoke all on function public.payroll_runs_overview() from public, anon;
grant execute on function public.payroll_runs_overview() to authenticated;

-- Las líneas de un rol, en orden (para la pantalla y el rol impreso).
create or replace function public.payroll_slip_json(p_slip uuid)
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select to_jsonb(s) - 'tenant_id' || jsonb_build_object('lines', coalesce((
           select jsonb_agg(jsonb_build_object('concept', l.concept, 'side', l.side, 'quantity', l.quantity,
                                               'amount', l.amount, 'formula', l.formula) order by l.position)
             from public.payroll_lines l where l.slip_id = s.id), '[]'::jsonb))
    from public.payroll_slips s where s.id = p_slip;
$$;
revoke all on function public.payroll_slip_json(uuid) from public, anon, authenticated;

create or replace function public.payroll_run_detail(p jsonb)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.payroll_read_guard();
  v_run   public.payroll_runs%rowtype;
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_run from public.payroll_runs
   where id = public.try_uuid(p->>'run_id') and tenant_id = public.current_tenant_id();
  if v_run.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa nómina no existe.');
  end if;
  return jsonb_build_object('ok', true,
    'can_review', public.has_tenant_permission('payroll.review'),
    'can_approve', public.has_tenant_permission('payroll.approve'),
    'can_manage', public.has_tenant_permission('hr.manage'),
    'reviewed_by_me', v_run.reviewed_by = auth.uid(),
    'stale', v_run.status <> 'closed' and v_run.calculated_at is not null
             and (v_run.inputs_fingerprint is distinct from public.payroll_inputs_fingerprint(v_run.id)
                  or public.payroll_params_changed(v_run.id)),
    'pending_notices', case when v_run.status = 'closed' then '[]'::jsonb else public.payroll_pending_notices(v_run.id) end,
    -- Cuántas personas de la nómina ganan menos que el mínimo de su jornada.
    'below_minimum', (select count(*) from public.payroll_slips s
                        join public.employee_payroll ep on ep.employee_id = s.employee_id
                       where s.run_id = v_run.id
                         and ep.base_salary < round(public.legal_num('sbu', v_run.period) * ep.hours_per_week
                                                    / public.legal_num('weekly_hours', v_run.period), 2)),
    'run', to_jsonb(v_run) - 'tenant_id' - 'calculated_by' - 'reviewed_by' - 'approved_by' - 'closed_by'
           - 'created_by' - 'inputs_fingerprint',
    'param_labels', coalesce((select jsonb_object_agg(lp.key, lp.label) from public.legal_parameters lp
                               where exists (select 1 from jsonb_object_keys(v_run.params) k
                                              where split_part(k, '@', 1) = lp.key)), '{}'::jsonb),
    'slips', coalesce((select jsonb_agg(public.payroll_slip_json(s.id)
                         order by s.snapshot->>'last_names', s.snapshot->>'first_names')
                         from public.payroll_slips s where s.run_id = v_run.id), '[]'::jsonb),
    -- Con el nombre: un ajuste puede ser de alguien que ya no entra en la nómina.
    'adjustments', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'employee_id', a.employee_id,
                         'first_names', e.first_names, 'last_names', e.last_names,
                         'kind', a.kind, 'amount', a.amount, 'note', a.note) order by a.created_at)
                         from public.payroll_adjustments a join public.employees e on e.id = a.employee_id
                        where a.run_id = v_run.id), '[]'::jsonb),
    -- Para los ajustes: solo quien tiene rol en esta nómina.
    'employees', coalesce((select jsonb_agg(jsonb_build_object('id', s.employee_id,
                         'first_names', s.snapshot->>'first_names', 'last_names', s.snapshot->>'last_names')
                         order by s.snapshot->>'last_names', s.snapshot->>'first_names')
                         from public.payroll_slips s where s.run_id = v_run.id), '[]'::jsonb));
end $$;
revoke all on function public.payroll_run_detail(jsonb) from public, anon;
grant execute on function public.payroll_run_detail(jsonb) to authenticated;

-- Un rol para imprimir: RRHH y contabilidad, o la persona (solo cerrado).
create or replace function public.payslip_detail(p jsonb)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_slip   public.payroll_slips%rowtype;
  v_run    public.payroll_runs%rowtype;
  v_own    boolean;
begin
  select * into v_slip from public.payroll_slips
   where id = public.try_uuid(p->>'slip_id') and tenant_id = public.current_tenant_id();
  if v_slip.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese rol no existe.');
  end if;
  select * into v_run from public.payroll_runs where id = v_slip.run_id;
  v_own := exists (select 1 from public.employees e where e.id = v_slip.employee_id and e.user_id = auth.uid());
  if not ((v_own and v_run.status = 'closed') or public.payroll_read_guard() is null) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No tienes permiso para ver este rol.');
  end if;
  return jsonb_build_object('ok', true, 'period', v_run.period, 'status', v_run.status,
    'slip', public.payroll_slip_json(v_slip.id));
end $$;
revoke all on function public.payslip_detail(jsonb) from public, anon;
grant execute on function public.payslip_detail(jsonb) to authenticated;

-- Mis roles (Mi ficha): solo los de nóminas cerradas.
create or replace function public.my_payslips()
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select jsonb_build_object('ok', true, 'payslips', coalesce((
    select jsonb_agg(jsonb_build_object('id', s.id, 'period', r.period, 'net', s.net) order by r.period desc)
      from public.payroll_slips s
      join public.payroll_runs r on r.id = s.run_id
      join public.employees e on e.id = s.employee_id
     where e.user_id = auth.uid() and r.status = 'closed' and s.tenant_id = public.current_tenant_id()), '[]'::jsonb));
$$;
revoke all on function public.my_payslips() from public, anon;
grant execute on function public.my_payslips() to authenticated;
