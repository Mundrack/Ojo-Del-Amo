-- =====================================================================
-- G11 · Horarios, marcaciones y novedades (R24; docs/21 G11, docs/25 §5.3).
--
-- Las horas trabajadas separadas como pide la ley para pagarlas bien:
--   · ordinarias, hasta la jornada del día (8 h, o 10 h con la jornada de
--     4 días; 6 h para un adolescente o durante la lactancia) y de la semana
--     (40 h, o las horas pactadas en una jornada parcial; 30 h para un
--     adolescente). De ellas, las de 19:00 a 06:00 llevan recargo nocturno;
--   · suplementarias: lo que pasa de esas jornadas, al 50 %, y al 100 % las
--     de 24:00 a 06:00;
--   · extraordinarias: los días de descanso de la persona (sábado y domingo
--     si no se dice otra cosa) y los feriados, al 100 %.
-- La jornada del día se cuenta sumando TODAS las marcaciones del día (un
-- turno partido de almuerzo y cena es un solo día de trabajo), en orden, y
-- la de la semana igual, de lunes a domingo. Se cuenta por minuto, con la
-- hora de Ecuador; los umbrales, la franja nocturna y los feriados salen
-- de los parámetros legales (G07). Avisa (no bloquea) si pasa de 4
-- suplementarias al día o 12 a la semana, y si un adolescente trabajó de
-- noche o con horas suplementarias.
--
--   · work_shifts: los turnos planeados por sucursal, con aviso si alguien
--     trabaja más de 5 días seguidos (necesita autorización del ministerio);
--   · time_entries: las marcaciones, sin biometría: un botón en el panel o
--     a mano por RRHH (con huella de quién corrigió);
--   · employee_leaves: vacaciones, permisos, maternidad, paternidad,
--     lactancia, enfermedad (quién paga) y licencias, sin diagnóstico. Quién
--     paga depende del tipo; la enfermedad que paga el IESS se parte sola:
--     los primeros días los paga el empleador; la maternidad es mixta;
--   · classify_interval, employee_hours_detail y employee_month_hours: lo que
--     usa la nómina (G12), en minutos para no perder centavos al redondear;
--   · employee_payroll.rest_days: los días de descanso de cada persona. Un
--     restaurante abre el fin de semana: si el descanso de alguien es otro
--     (horario especial, CT art. 52), su sábado es ordinario;
--   · payroll_period_locked: un mes con la nómina ya revisada o cerrada no
--     acepta marcaciones ni novedades a mano (G12 la completa);
--   · dos marcaciones de la misma persona no se cruzan, y lo que mueve el
--     pago propio lo registra otra persona (is_own_employee, G09).
-- Idempotente y no destructiva.
-- =====================================================================

-- Días de descanso (ISO: 1 lunes … 7 domingo). Por defecto sábado y domingo.
alter table public.employee_payroll
  add column if not exists rest_days smallint[] not null default '{6,7}';
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'employee_payroll_rest_days') then
    alter table public.employee_payroll add constraint employee_payroll_rest_days
      check (rest_days <@ '{1,2,3,4,5,6,7}'::smallint[] and cardinality(rest_days) between 1 and 2);
  end if;
end $$;

create table if not exists public.work_shifts (
  id          uuid primary key default gen_random_uuid(),
  tenant_id   uuid not null default public.current_tenant_id()
              references public.tenants(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  branch_id   uuid not null references public.branches(id) on delete restrict,
  starts_at   timestamptz not null,
  ends_at     timestamptz not null,
  created_by  uuid,
  created_at  timestamptz not null default now(),
  constraint work_shifts_dates check (ends_at > starts_at and ends_at - starts_at <= interval '16 hours')
);
create index if not exists work_shifts_employee_idx on public.work_shifts (employee_id, starts_at);

create table if not exists public.time_entries (
  id          uuid primary key default gen_random_uuid(),
  tenant_id   uuid not null default public.current_tenant_id()
              references public.tenants(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  branch_id   uuid not null references public.branches(id) on delete restrict,
  clock_in    timestamptz not null,
  clock_out   timestamptz,
  source      text not null default 'panel' check (source in ('panel', 'manual')),
  note        text check (note is null or char_length(note) <= 300),
  created_by  uuid,
  created_at  timestamptz not null default now(),
  edited_by   uuid,
  edited_at   timestamptz,
  constraint time_entries_dates check (clock_out is null or (clock_out > clock_in and clock_out - clock_in <= interval '24 hours'))
);
create index if not exists time_entries_employee_idx on public.time_entries (employee_id, clock_in);
-- Cuándo se marcó la salida desde el panel (la nómina avisa si fue después
-- de revisar el mes).
alter table public.time_entries add column if not exists clocked_out_at timestamptz;
-- Dos marcaciones de la misma persona no se cruzan (una abierta llega hasta
-- el infinito).
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'time_entries_no_overlap') then
    alter table public.time_entries add constraint time_entries_no_overlap exclude using gist (
      employee_id with =, tstzrange(clock_in, coalesce(clock_out, 'infinity'::timestamptz), '[)') with &&);
  end if;
end $$;
-- Una sola marcación abierta por persona.
create unique index if not exists time_entries_one_open_uidx on public.time_entries (employee_id) where clock_out is null;

create table if not exists public.employee_leaves (
  id           uuid primary key default gen_random_uuid(),
  tenant_id    uuid not null default public.current_tenant_id()
               references public.tenants(id) on delete cascade,
  employee_id  uuid not null references public.employees(id) on delete cascade,
  kind         text not null check (kind in ('vacaciones', 'permiso', 'maternidad', 'paternidad', 'lactancia',
                                             'enfermedad', 'calamidad', 'licencia_sin_sueldo')),
  starts_on    date not null,
  ends_on      date not null,
  -- Quién paga: el empleador, el IESS (enfermedad desde el día 4), los dos
  -- (maternidad: employer_pct es la parte del empleador) o nadie.
  paid_by      text not null default 'empleador' check (paid_by in ('empleador', 'iess', 'mixto', 'sin_pago')),
  employer_pct numeric(5,2) check (employer_pct is null or employer_pct between 0 and 100),
  note         text check (note is null or char_length(note) <= 300),
  document_id  uuid references public.employee_documents(id) on delete set null,
  created_by   uuid,
  created_at   timestamptz not null default now(),
  constraint employee_leaves_dates check (ends_on >= starts_on)
);
create index if not exists employee_leaves_employee_idx on public.employee_leaves (employee_id, starts_on);

do $$
declare t text;
begin
  foreach t in array array['work_shifts', 'time_entries', 'employee_leaves'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('revoke insert, update, delete, truncate on public.%I from authenticated', t);
    execute format('drop policy if exists %I on public.%I', t || '_read', t);
    execute format($p$create policy %I on public.%I for select to authenticated using (
      tenant_id = public.current_tenant_id() and (
        exists (select 1 from public.employees e where e.id = employee_id and e.user_id = (select auth.uid()))
        or ((select public.has_confidentiality())
            and (exists (select 1 from public.employees e
                          where e.id = employee_id and public.has_permission('hr.view', e.branch_id))
                 or (select public.has_tenant_permission('hr.manage'))
                 or (select public.has_tenant_permission('payroll.review'))
                 or (select public.has_tenant_permission('payroll.approve'))))))$p$, t || '_read', t);
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- 1) La clasificación de las horas (por minuto, hora de Ecuador)
-- ---------------------------------------------------------------------
-- Un feriado: los nacionales y, con el ámbito de la sucursal (región y
-- cantón, holiday_scope de G09), los locales de su cantón. Sin lista
-- cargada no es feriado: la nómina exige la lista de su mes (G12).
drop function if exists public.is_holiday(date);
create or replace function public.is_holiday(p_day date, p_scope text default 'EC')
returns boolean
language sql stable security definer
set search_path = public
as $$
  select coalesce(public.legal_param('holidays', p_day) ? to_char(p_day, 'YYYY-MM-DD'), false)
      or (coalesce(p_scope, 'EC') <> 'EC'
          and coalesce(public.legal_param('local_holidays', p_day, p_scope) ? to_char(p_day, 'YYYY-MM-DD'), false));
$$;
revoke all on function public.is_holiday(date, text) from public, anon, authenticated;

-- Los minutos de UNA marcación, sabiendo cuánto se trabajó antes ese mismo
-- día (p_day_worked) y cuánto le queda de jornada ordinaria a la semana
-- (p_week_left, null = sin tope semanal). El día del turno es el de la
-- entrada: una noche que cruza la medianoche es un solo turno, pero un
-- minuto que cae en un día de descanso o feriado es extraordinario.
-- Devuelve minutos y los contadores actualizados.
create or replace function public.classify_interval(
  p_start timestamptz, p_end timestamptz,
  p_day_cap numeric, p_week_left numeric, p_day_worked numeric,
  p_special_1 boolean, p_special_2 boolean,
  p_night_from int, p_night_to int)
returns jsonb
language plpgsql stable
set search_path = ''
as $$
declare
  v_local_start timestamp := p_start at time zone 'America/Guayaquil';
  v_local_end   timestamp := p_end at time zone 'America/Guayaquil';
  v_first_day   date := (p_start at time zone 'America/Guayaquil')::date;
  v_worked      numeric := coalesce(p_day_worked, 0);
  v_left        numeric := p_week_left;
  v_ord         numeric := 0;
  v_night       numeric := 0;
  v_supp        numeric := 0;
  v_late        numeric := 0;
  v_extra       numeric := 0;
  v_minute      timestamp;
  v_day         date;
  v_hour        int;
begin
  if p_end is not null and p_end > p_start then
    for v_minute in select generate_series(v_local_start, v_local_end - interval '1 minute', interval '1 minute') loop
      v_day := v_minute::date;
      v_hour := extract(hour from v_minute)::int;
      if (v_day = v_first_day and p_special_1) or (v_day > v_first_day and p_special_2) then
        v_extra := v_extra + 1;
      elsif v_worked < p_day_cap and (v_left is null or v_left > 0) then
        v_ord := v_ord + 1;
        v_worked := v_worked + 1;
        if v_left is not null then v_left := v_left - 1; end if;
        if v_hour >= p_night_from or v_hour < p_night_to then v_night := v_night + 1; end if;
      else
        -- Suplementarias: al 100 % las de 24:00 a 06:00 (CT art. 55 num. 2).
        v_worked := v_worked + 1;
        if v_hour < p_night_to then v_late := v_late + 1; else v_supp := v_supp + 1; end if;
      end if;
    end loop;
  end if;
  return jsonb_build_object('ordinary', v_ord, 'night', v_night, 'supplementary', v_supp,
    'late_supplementary', v_late, 'extraordinary', v_extra, 'day_worked', v_worked, 'week_left', v_left);
end $$;
revoke all on function public.classify_interval(timestamptz, timestamptz, numeric, numeric, numeric, boolean, boolean, int, int)
  from public, anon, authenticated;

-- Una marcación sola, sin el resto del día ni de la semana (para pruebas y
-- consultas sueltas), en horas con dos decimales.
drop function if exists public.classify_work_hours(timestamptz, timestamptz, numeric, smallint[]);
create or replace function public.classify_work_hours(p_start timestamptz, p_end timestamptz,
                                                      p_daily_hours numeric default null,
                                                      p_rest_days smallint[] default '{6,7}',
                                                      p_holiday_scope text default 'EC')
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_day  date := (p_start at time zone 'America/Guayaquil')::date;
  v_rest smallint[] := coalesce(p_rest_days, '{6,7}');
  v_c    jsonb;
begin
  v_c := public.classify_interval(p_start, p_end,
    coalesce(p_daily_hours, public.legal_num('daily_hours', v_day)) * 60, null, 0,
    extract(isodow from v_day)::smallint = any (v_rest) or public.is_holiday(v_day, p_holiday_scope),
    extract(isodow from v_day + 1)::smallint = any (v_rest) or public.is_holiday(v_day + 1, p_holiday_scope),
    public.legal_num('night_start_hour', v_day)::int, public.legal_num('night_end_hour', v_day)::int);
  return jsonb_build_object(
    'ordinary', round((v_c->>'ordinary')::numeric / 60, 2), 'night', round((v_c->>'night')::numeric / 60, 2),
    'supplementary', round((v_c->>'supplementary')::numeric / 60, 2),
    'late_supplementary', round((v_c->>'late_supplementary')::numeric / 60, 2),
    'extraordinary', round((v_c->>'extraordinary')::numeric / 60, 2));
end $$;
revoke all on function public.classify_work_hours(timestamptz, timestamptz, numeric, smallint[], text) from public, anon, authenticated;

-- Las marcaciones cerradas de una persona entre dos fechas (por el día de la
-- entrada), cada una con sus minutos. Recorre en orden desde el lunes de la
-- primera semana para llevar bien los topes del día y de la semana, y deja
-- fuera (inside = false, sin minutos) lo que cae fuera de la relación
-- laboral.
create or replace function public.employee_hours_detail(p_employee uuid, p_from date, p_to date)
returns table (entry_id uuid, work_day date, entry_in timestamptz, entry_out timestamptz, inside boolean,
               minor boolean, ordinary numeric, night numeric, supplementary numeric,
               late_supplementary numeric, extraordinary numeric)
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_e        public.employees%rowtype;
  v_p        public.employee_payroll%rowtype;
  v_rest     smallint[];
  v_entry    record;
  v_day      date;
  v_cur_day  date;
  v_cur_week date;
  v_worked   numeric := 0;
  v_left     numeric;
  v_cap      numeric;
  v_minor    boolean := false;
  v_s1       boolean;
  v_s2       boolean;
  v_nf       int;
  v_nt       int;
  v_c        jsonb;
  v_hscope   text;
begin
  select * into v_e from public.employees where id = p_employee;
  if v_e.id is null then
    return;
  end if;
  select * into v_p from public.employee_payroll where employee_id = p_employee;
  v_rest := coalesce(v_p.rest_days, '{6,7}');
  v_hscope := public.holiday_scope(v_e.branch_id);
  for v_entry in
    select t.id, t.clock_in, t.clock_out, (t.clock_in at time zone 'America/Guayaquil')::date as d
      from public.time_entries t
     where t.employee_id = p_employee and t.clock_out is not null
       and (t.clock_in at time zone 'America/Guayaquil')::date between date_trunc('week', p_from)::date and p_to
     order by t.clock_in
  loop
    v_day := v_entry.d;
    if v_day < v_e.hired_on or v_day > coalesce(v_e.terminated_on, 'infinity'::date) then
      if v_day >= p_from then
        entry_id := v_entry.id; work_day := v_day; entry_in := v_entry.clock_in; entry_out := v_entry.clock_out;
        inside := false; minor := false;
        ordinary := 0; night := 0; supplementary := 0; late_supplementary := 0; extraordinary := 0;
        return next;
      end if;
      continue;
    end if;
    if v_cur_day is distinct from v_day then
      v_cur_day := v_day;
      v_worked := 0;
      v_minor := public.age_on(v_e.birth_date, v_day) < public.legal_num('adult_age', v_day);
      v_cap := public.legal_num(case when coalesce(v_p.efficient_schedule, false) then 'efficient_daily_hours'
                                     else 'daily_hours' end, v_day) * 60;
      if v_minor then
        v_cap := least(v_cap, public.legal_num('minor_max_daily_hours', v_day) * 60);
      end if;
      if exists (select 1 from public.employee_leaves l
                  where l.employee_id = p_employee and l.kind = 'lactancia' and v_day between l.starts_on and l.ends_on) then
        v_cap := least(v_cap, public.legal_num('lactation_daily_hours', v_day) * 60);
      end if;
      v_s1 := extract(isodow from v_day)::smallint = any (v_rest) or public.is_holiday(v_day, v_hscope);
      v_s2 := extract(isodow from v_day + 1)::smallint = any (v_rest) or public.is_holiday(v_day + 1, v_hscope);
      v_nf := public.legal_num('night_start_hour', v_day)::int;
      v_nt := public.legal_num('night_end_hour', v_day)::int;
    end if;
    if v_cur_week is distinct from date_trunc('week', v_day)::date then
      v_cur_week := date_trunc('week', v_day)::date;
      -- La semana: 40 h, o las horas pactadas en una jornada parcial; un
      -- adolescente, 30 como máximo.
      v_left := least(coalesce(v_p.hours_per_week, public.legal_num('weekly_hours', v_day)),
                      public.legal_num('weekly_hours', v_day)) * 60;
      if v_minor then
        v_left := least(v_left, public.legal_num('minor_max_weekly_hours', v_day) * 60);
      end if;
    end if;
    v_c := public.classify_interval(v_entry.clock_in, v_entry.clock_out, v_cap, v_left, v_worked, v_s1, v_s2, v_nf, v_nt);
    v_worked := (v_c->>'day_worked')::numeric;
    v_left := (v_c->>'week_left')::numeric;
    if v_day >= p_from then
      entry_id := v_entry.id; work_day := v_day; entry_in := v_entry.clock_in; entry_out := v_entry.clock_out;
      inside := true; minor := v_minor;
      ordinary := (v_c->>'ordinary')::numeric; night := (v_c->>'night')::numeric;
      supplementary := (v_c->>'supplementary')::numeric;
      late_supplementary := (v_c->>'late_supplementary')::numeric;
      extraordinary := (v_c->>'extraordinary')::numeric;
      return next;
    end if;
  end loop;
end $$;
revoke all on function public.employee_hours_detail(uuid, date, date) from public, anon, authenticated;

-- Minutos a horas para mostrar (dos decimales).
create or replace function public.minutes_to_hours(p jsonb)
returns jsonb
language sql immutable
set search_path = ''
as $$
  select jsonb_build_object(
    'ordinary', round(coalesce((p->>'ordinary')::numeric, 0) / 60, 2),
    'night', round(coalesce((p->>'night')::numeric, 0) / 60, 2),
    'supplementary', round(coalesce((p->>'supplementary')::numeric, 0) / 60, 2),
    'late_supplementary', round(coalesce((p->>'late_supplementary')::numeric, 0) / 60, 2),
    'extraordinary', round(coalesce((p->>'extraordinary')::numeric, 0) / 60, 2));
$$;
revoke all on function public.minutes_to_hours(jsonb) from public, anon, authenticated;

-- Las horas de una persona en un mes (lo que usa la nómina): las horas para
-- mostrar, los minutos exactos para pagar, los avisos y lo que impide
-- revisar la nómina (blockers): marcaciones fuera de la relación laboral, en
-- días de una novedad (vacaciones, licencia, enfermedad, o un permiso que no
-- paga el empleador), abiertas o cruzadas. El tope semanal de suplementarias
-- se mira con la semana entera, aunque empiece el mes anterior.
create or replace function public.employee_month_hours(p_employee uuid, p_month date)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_from     date := date_trunc('month', p_month)::date;
  v_to       date := (date_trunc('month', p_month) + interval '1 month' - interval '1 day')::date;
  v_trusted  boolean;
  v_ord      numeric := 0;
  v_night    numeric := 0;
  v_supp     numeric := 0;
  v_late     numeric := 0;
  v_extra    numeric := 0;
  v_by_day   jsonb := '{}'::jsonb;
  v_by_week  jsonb := '{}'::jsonb;
  v_warn     jsonb := '[]'::jsonb;
  v_block    jsonb := '[]'::jsonb;
  v_max_day  numeric := public.legal_num('max_supplementary_day', v_from);
  v_max_week numeric := public.legal_num('max_supplementary_week', v_from);
  v_r        record;
  v_k        text;
  v_wk       text;
  v_s        numeric;
begin
  select ep.trusted_position into v_trusted from public.employee_payroll ep where ep.employee_id = p_employee;
  for v_r in select * from public.employee_hours_detail(p_employee, date_trunc('week', v_from)::date, v_to) loop
    -- Los días del mes anterior solo cuentan para su semana.
    if v_r.work_day < v_from then
      if v_r.inside then
        v_wk := to_char(date_trunc('week', v_r.work_day), 'YYYY-MM-DD');
        v_by_week := v_by_week || jsonb_build_object(v_wk,
          coalesce((v_by_week->>v_wk)::numeric, 0) + v_r.supplementary + v_r.late_supplementary);
      end if;
      continue;
    end if;
    if not v_r.inside then
      -- Después de la salida no se paga (y no bloquea el mes de todos);
      -- antes del ingreso, la fecha de ingreso de la ficha está mal.
      if v_r.work_day > coalesce((select terminated_on from public.employees where id = p_employee), 'infinity'::date) then
        v_warn := v_warn || to_jsonb(format('Marcación del %s después de la salida: no se paga.',
                                            to_char(v_r.work_day, 'DD/MM')));
      else
        v_block := v_block || to_jsonb(format(
          'Marcación del %s antes del ingreso: corrige la fecha de ingreso de la ficha.',
          to_char(v_r.work_day, 'DD/MM')));
      end if;
      continue;
    end if;
    if exists (select 1 from public.employee_leaves l
                where l.employee_id = p_employee and l.kind not in ('lactancia', 'permiso')
                  and v_r.work_day between l.starts_on and l.ends_on) then
      v_block := v_block || to_jsonb(format(
        'Marcación del %s en un día de vacaciones, licencia o enfermedad: corrige una de las dos.',
        to_char(v_r.work_day, 'DD/MM')));
    end if;
    -- Un permiso sin sueldo descuenta el día entero: con marcaciones ese día,
    -- las horas trabajadas no se pagarían.
    if exists (select 1 from public.employee_leaves l
                where l.employee_id = p_employee and l.kind = 'permiso' and l.paid_by <> 'empleador'
                  and v_r.work_day between l.starts_on and l.ends_on) then
      v_block := v_block || to_jsonb(format(
        'Marcación del %s en un permiso sin sueldo (se descuenta el día entero): registra el permiso por horas como un descuento o quita la marcación.',
        to_char(v_r.work_day, 'DD/MM')));
    end if;
    v_ord := v_ord + v_r.ordinary;
    v_night := v_night + v_r.night;
    v_supp := v_supp + v_r.supplementary;
    v_late := v_late + v_r.late_supplementary;
    v_extra := v_extra + v_r.extraordinary;
    v_k := to_char(v_r.work_day, 'YYYY-MM-DD');
    v_wk := to_char(date_trunc('week', v_r.work_day), 'YYYY-MM-DD');
    v_by_day := v_by_day || jsonb_build_object(v_k,
      coalesce((v_by_day->>v_k)::numeric, 0) + v_r.supplementary + v_r.late_supplementary);
    v_by_week := v_by_week || jsonb_build_object(v_wk,
      coalesce((v_by_week->>v_wk)::numeric, 0) + v_r.supplementary + v_r.late_supplementary);
    -- Adolescentes: sin jornada nocturna ni horas suplementarias (Código de
    -- la Niñez y Adolescencia, art. 84).
    if v_r.minor and v_r.night + v_r.late_supplementary > 0 then
      v_warn := v_warn || to_jsonb(format('Un adolescente trabajó de noche el %s: la ley lo prohíbe.',
                                          to_char(v_r.work_day, 'DD/MM')));
    end if;
    if v_r.minor and v_r.supplementary + v_r.late_supplementary > 0 then
      v_warn := v_warn || to_jsonb(format('Un adolescente hizo horas suplementarias el %s: la ley no lo permite.',
                                          to_char(v_r.work_day, 'DD/MM')));
    end if;
  end loop;
  if not coalesce(v_trusted, false) then
    for v_k, v_s in select key, value::numeric from jsonb_each_text(v_by_day) order by key loop
      if v_s > v_max_day * 60 then
        v_warn := v_warn || to_jsonb(format('El %s pasó de %s horas suplementarias.',
                    to_char(v_k::date, 'DD/MM'), v_max_day));
      end if;
    end loop;
    for v_k, v_s in select key, value::numeric from jsonb_each_text(v_by_week) order by key loop
      if v_s > v_max_week * 60 then
        v_warn := v_warn || to_jsonb(format('La semana del %s pasó de %s horas suplementarias.',
                    to_char(v_k::date, 'DD/MM'), v_max_week));
      end if;
    end loop;
  end if;
  -- Una marcación abierta no se cuenta: la nómina no se revisa hasta cerrarla.
  for v_r in select t.clock_in from public.time_entries t
              where t.employee_id = p_employee and t.clock_out is null
                and (t.clock_in at time zone 'America/Guayaquil')::date between v_from and v_to loop
    v_block := v_block || to_jsonb(format('Hay una marcación abierta desde el %s: ciérrala antes de revisar la nómina.',
                to_char(v_r.clock_in at time zone 'America/Guayaquil', 'DD/MM')));
  end loop;
  -- Dos marcaciones que se cruzan contarían dos veces las mismas horas.
  for v_r in select distinct a.clock_in from public.time_entries a join public.time_entries b
                on b.employee_id = a.employee_id
               and (b.clock_in > a.clock_in or (b.clock_in = a.clock_in and b.id > a.id))
               and tstzrange(a.clock_in, coalesce(a.clock_out, 'infinity'::timestamptz), '[)')
                   && tstzrange(b.clock_in, coalesce(b.clock_out, 'infinity'::timestamptz), '[)')
              where a.employee_id = p_employee
                and (a.clock_in at time zone 'America/Guayaquil')::date between v_from and v_to loop
    v_block := v_block || to_jsonb(format('Hay marcaciones que se cruzan el %s: corrígelas.',
                to_char(v_r.clock_in at time zone 'America/Guayaquil', 'DD/MM')));
  end loop;
  -- Un cargo de confianza no genera horas extra (CT art. 58): todo cuenta como ordinario.
  if coalesce(v_trusted, false) then
    v_ord := v_ord + v_supp + v_late + v_extra;
    v_supp := 0; v_late := 0; v_extra := 0;
  end if;
  return public.minutes_to_hours(jsonb_build_object('ordinary', v_ord, 'night', v_night, 'supplementary', v_supp,
           'late_supplementary', v_late, 'extraordinary', v_extra))
    || jsonb_build_object(
         'minutes', jsonb_build_object('ordinary', v_ord, 'night', v_night, 'supplementary', v_supp,
                                       'late_supplementary', v_late, 'extraordinary', v_extra),
         'warnings', v_warn, 'blockers', v_block);
end $$;
revoke all on function public.employee_month_hours(uuid, date) from public, anon, authenticated;

-- ¿Hay en [desde, hasta] un mes cuya nómina ya salió del borrador? Aquí
-- siempre no: G12 (nómina) la reemplaza con la consulta real.
create or replace function public.payroll_period_locked(p_from date, p_to date)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select false;
$$;
revoke all on function public.payroll_period_locked(date, date) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 2) Marcar (la persona, desde el panel) y corregir (RRHH)
-- ---------------------------------------------------------------------
create or replace function public.clock_in_out()
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_emp  public.employees%rowtype;
  v_open public.time_entries%rowtype;
begin
  if not public.is_module_enabled('module_rrhh') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'El módulo de RRHH está apagado (Configuración → Módulos).');
  end if;
  select * into v_emp from public.employees
   where user_id = auth.uid() and tenant_id = public.current_tenant_id() and status = 'active';
  if v_emp.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'No tienes ficha de empleado activa.');
  end if;
  select * into v_open from public.time_entries where employee_id = v_emp.id and clock_out is null;
  if v_open.id is null then
    insert into public.time_entries (employee_id, branch_id, clock_in, source, created_by)
    values (v_emp.id, v_emp.branch_id, now(), 'panel', auth.uid());
    return jsonb_build_object('ok', true, 'state', 'in');
  end if;
  -- Una marcación abierta de más de 24 horas no se cierra sola: la corrige
  -- RRHH. Marcar no depende de la nómina: si el mes ya se revisó, la
  -- marcación nueva la vuelve vieja (hay que devolverla y recalcular) y una
  -- abierta impide revisarla; así ninguna hora se pierde.
  if now() - v_open.clock_in > interval '24 hours' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', format('Tienes una marcación abierta desde el %s: pide a RRHH que la corrija.',
                        to_char(v_open.clock_in at time zone 'America/Guayaquil', 'DD/MM HH24:MI')));
  end if;
  update public.time_entries set clock_out = greatest(now(), clock_in + interval '1 minute'), clocked_out_at = now()
   where id = v_open.id;
  return jsonb_build_object('ok', true, 'state', 'out');
exception when exclusion_violation then
  return jsonb_build_object('ok', false, 'error', 'invalid_state',
    'message', 'Esa marcación se cruza con otra registrada a mano: pide a RRHH que la corrija.');
end $$;
revoke all on function public.clock_in_out() from public, anon;
grant execute on function public.clock_in_out() to authenticated;

-- Lo que ve la persona junto al botón: si tiene una marcación abierta y sus
-- horas del mes (solo las propias).
create or replace function public.my_clock_status()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_emp   uuid;
  v_since timestamptz;
begin
  if not public.is_module_enabled('module_rrhh') then
    return jsonb_build_object('ok', true, 'enabled', false);
  end if;
  select id into v_emp from public.employees
   where user_id = auth.uid() and tenant_id = public.current_tenant_id() and status = 'active';
  if v_emp is null then
    return jsonb_build_object('ok', true, 'enabled', false);
  end if;
  select clock_in into v_since from public.time_entries where employee_id = v_emp and clock_out is null;
  return jsonb_build_object('ok', true, 'enabled', true, 'open_since', v_since,
    'month', public.employee_month_hours(v_emp, (now() at time zone 'America/Guayaquil')::date) - 'minutes' - 'blockers');
end $$;
revoke all on function public.my_clock_status() from public, anon;
grant execute on function public.my_clock_status() to authenticated;

create or replace function public.save_time_entry(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.rrhh_guard('hr.manage');
  v_id    uuid := public.try_uuid(p->>'id');
  v_emp   public.employees%rowtype;
  v_in    timestamptz := public.try_timestamptz(p->>'clock_in');
  v_out   timestamptz := public.try_timestamptz(p->>'clock_out');
  v_note  text := btrim(coalesce(p->>'note', ''));
  v_day   date;
  v_old   date;
  v_hours jsonb;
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
  if v_in is null or (v_out is not null and (v_out <= v_in or v_out - v_in > interval '24 hours')) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Revisa la entrada y la salida (la salida va después y en menos de 24 horas).');
  end if;
  -- Corregir a mano deja el motivo y quién lo hizo.
  if char_length(v_note) not between 3 and 300 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe el motivo de la marcación a mano.');
  end if;
  v_day := (v_in at time zone 'America/Guayaquil')::date;
  if v_day < v_emp.hired_on or v_day > coalesce(v_emp.terminated_on, 'infinity'::date) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Esa marcación cae fuera de la relación laboral (antes del ingreso o después de la salida).');
  end if;
  if v_id is not null then
    select (clock_in at time zone 'America/Guayaquil')::date into v_old
      from public.time_entries where id = v_id and employee_id = v_emp.id;
    if v_old is null then
      return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa marcación no existe.');
    end if;
  end if;
  if public.payroll_period_locked(v_day, v_day) or (v_old is not null and public.payroll_period_locked(v_old, v_old)) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La nómina de ese mes ya está revisada o cerrada: devuélvela o registra el ajuste en la nómina siguiente.');
  end if;
  if v_id is null then
    insert into public.time_entries (employee_id, branch_id, clock_in, clock_out, source, note, created_by)
    values (v_emp.id, v_emp.branch_id, v_in, v_out, 'manual', v_note, auth.uid())
    returning id into v_id;
  else
    update public.time_entries set clock_in = v_in, clock_out = v_out, note = v_note,
      edited_by = auth.uid(), edited_at = now()
     where id = v_id and employee_id = v_emp.id;
  end if;
  perform public.log_audit('hr.time_entry_saved', 'time_entry', v_id::text, jsonb_build_object('employee', v_emp.id));
  -- Las horas de esa marcación, con el resto de ese día y de esa semana.
  select public.minutes_to_hours(jsonb_build_object('ordinary', d.ordinary, 'night', d.night,
           'supplementary', d.supplementary, 'late_supplementary', d.late_supplementary,
           'extraordinary', d.extraordinary))
    into v_hours
    from public.employee_hours_detail(v_emp.id, v_day, v_day) d where d.entry_id = v_id;
  return jsonb_build_object('ok', true, 'id', v_id,
    'hours', coalesce(v_hours, public.minutes_to_hours('{}'::jsonb)));
exception
  when unique_violation then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Esa persona ya tiene una marcación abierta.');
  when exclusion_violation then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Esa marcación se cruza con otra de la misma persona: corrige la que ya está en vez de agregar otra.');
end $$;
revoke all on function public.save_time_entry(jsonb) from public, anon;
grant execute on function public.save_time_entry(jsonb) to authenticated;

create or replace function public.save_work_shift(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.rrhh_guard('hr.manage');
  v_emp   public.employees%rowtype;
  v_start timestamptz := public.try_timestamptz(p->>'starts_at');
  v_end   timestamptz := public.try_timestamptz(p->>'ends_at');
  v_id    uuid;
  v_streak int;
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_emp from public.employees
   where id = public.try_uuid(p->>'employee_id') and tenant_id = public.current_tenant_id();
  if v_emp.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa ficha no existe.');
  end if;
  if v_start is null or v_end is null or v_end <= v_start or v_end - v_start > interval '16 hours' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Revisa el inicio y el fin del turno.');
  end if;
  insert into public.work_shifts (employee_id, branch_id, starts_at, ends_at, created_by)
  values (v_emp.id, v_emp.branch_id, v_start, v_end, auth.uid())
  returning id into v_id;
  -- Días seguidos con turno alrededor del nuevo (más de 5 pide autorización del ministerio).
  select max(streak) into v_streak from (
    select count(*) over (partition by grp) as streak from (
      select d, d - (row_number() over (order by d))::int as grp from (
        select distinct (starts_at at time zone 'America/Guayaquil')::date as d
          from public.work_shifts where employee_id = v_emp.id
           and starts_at between v_start - interval '14 days' and v_start + interval '14 days') days) g) s;
  return jsonb_build_object('ok', true, 'id', v_id,
    'warnings', case when v_streak > public.legal_num('max_consecutive_work_days', (v_start at time zone 'America/Guayaquil')::date)
      then jsonb_build_array(format('Más de %s días seguidos de trabajo: ese horario necesita autorización del Ministerio de Trabajo.',
             trim_scale(public.legal_num('max_consecutive_work_days', (v_start at time zone 'America/Guayaquil')::date))))
      else '[]'::jsonb end);
end $$;
revoke all on function public.save_work_shift(jsonb) from public, anon;
grant execute on function public.save_work_shift(jsonb) to authenticated;

create or replace function public.delete_work_shift(p_id uuid)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare v_guard jsonb := public.rrhh_guard('hr.manage');
begin
  if v_guard is not null then return v_guard; end if;
  delete from public.work_shifts where id = p_id and tenant_id = public.current_tenant_id();
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese turno no existe.');
  end if;
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.delete_work_shift(uuid) from public, anon;
grant execute on function public.delete_work_shift(uuid) to authenticated;

-- Los días de descanso de la persona (CT art. 52): por defecto sábado y
-- domingo; otro descanso es un horario especial que aprueba el ministerio.
create or replace function public.save_employee_rest_days(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.rrhh_guard('hr.manage');
  v_emp   uuid := public.try_uuid(p->>'employee_id');
  v_days  smallint[];
  v_warn  jsonb := '[]'::jsonb;
begin
  if v_guard is not null then return v_guard; end if;
  if public.is_own_employee(v_emp) then
    return public.own_employee_refusal();
  end if;
  if jsonb_typeof(p->'rest_days') is distinct from 'array'
     or exists (select 1 from jsonb_array_elements_text(p->'rest_days') x where x !~ '^[1-7]$') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige uno o dos días de descanso.');
  end if;
  select array_agg(distinct x::smallint order by x::smallint) into v_days
    from jsonb_array_elements_text(p->'rest_days') x;
  if coalesce(cardinality(v_days), 0) not between 1 and 2 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige uno o dos días de descanso.');
  end if;
  update public.employee_payroll set rest_days = v_days, updated_at = now()
   where employee_id = v_emp and tenant_id = public.current_tenant_id();
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa ficha no tiene datos de nómina.');
  end if;
  if v_days <> '{6,7}'::smallint[] then
    v_warn := v_warn || to_jsonb('Un descanso distinto de sábado y domingo es un horario especial: necesita la aprobación del Ministerio de Trabajo (CT art. 52).'::text);
  end if;
  if cardinality(v_days) < 2 or (v_days[2] - v_days[1] not in (1, 6)) then
    v_warn := v_warn || to_jsonb('El descanso semanal es de 48 horas seguidas (dos días juntos).'::text);
  end if;
  perform public.log_audit('hr.rest_days_saved', 'employee', v_emp::text, jsonb_build_object('rest_days', v_days));
  return jsonb_build_object('ok', true, 'rest_days', v_days, 'warnings', v_warn);
end $$;
revoke all on function public.save_employee_rest_days(jsonb) from public, anon;
grant execute on function public.save_employee_rest_days(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 3) Novedades (sin diagnóstico)
-- ---------------------------------------------------------------------
-- Reglas de la ley (G07): quién paga depende del tipo (vacaciones,
-- paternidad, lactancia y calamidad, el empleador; la licencia sin sueldo,
-- nadie; la maternidad, el IESS y el empleador; el permiso, el empleador o
-- nadie; la enfermedad, el empleador, el IESS o los dos). La enfermedad que
-- paga el IESS se parte sola: los primeros días son del empleador. Dos
-- novedades no se cruzan (la lactancia es una jornada más corta, no una
-- ausencia). El documento de respaldo es de la misma persona.
-- Quién puede pagar cada tipo de novedad (el primero es el de siempre): la
-- regla vive aquí y la pantalla la recibe con los horarios.
create or replace function public.leave_payers()
returns jsonb
language sql immutable
set search_path = ''
as $$
  select '{"vacaciones": ["empleador"], "permiso": ["empleador", "sin_pago"], "maternidad": ["mixto"],
           "paternidad": ["empleador"], "lactancia": ["empleador"], "enfermedad": ["empleador", "iess", "mixto"],
           "calamidad": ["empleador"], "licencia_sin_sueldo": ["sin_pago"]}'::jsonb;
$$;
revoke all on function public.leave_payers() from public, anon, authenticated;

create or replace function public.save_employee_leave(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard    jsonb := public.rrhh_guard('hr.manage');
  v_emp      public.employees%rowtype;
  v_kind     text := p->>'kind';
  v_from     date := public.try_date(p->>'starts_on');
  v_to       date := public.try_date(p->>'ends_on');
  v_paid     text;
  v_pct      numeric := public.try_numeric(p->>'employer_pct');
  v_note     text := nullif(btrim(coalesce(p->>'note', '')), '');
  v_doc      uuid := public.try_uuid(p->>'document_id');
  v_days     int;
  v_sick     int;
  v_sick_pct numeric;
  v_clash    record;
  v_id       uuid;
  v_ids      jsonb := '[]'::jsonb;
  v_warn     jsonb := '[]'::jsonb;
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
  -- Quién paga depende del tipo (leave_payers); sin elegirlo, el primero.
  v_paid := coalesce(nullif(p->>'paid_by', ''), public.leave_payers() -> v_kind ->> 0);
  if v_kind is null or not public.leave_payers() ? v_kind
     or v_from is null or v_to is null or v_to < v_from or v_paid is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Revisa el tipo y las fechas de la novedad.');
  end if;
  if not (public.leave_payers() -> v_kind) ? v_paid then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Quién paga no corresponde a ese tipo de novedad (por ejemplo, la lactancia la paga el empleador y la maternidad es mixta).');
  end if;
  if p->>'document_id' is not null and (v_doc is null or not exists (
       select 1 from public.employee_documents d join public.employee_document_types t on t.id = d.type_id
        where d.id = v_doc and d.employee_id = v_emp.id and d.tenant_id = v_emp.tenant_id
          and d.status in ('pending_scan', 'clean')
          and (t.sensitivity <> 'health' or public.has_tenant_permission('hr.sensitive')))) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Ese documento no es de esta persona o no está disponible.');
  end if;
  if v_from < v_emp.hired_on or v_to > coalesce(v_emp.terminated_on, 'infinity'::date) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'La novedad cae fuera de la relación laboral (antes del ingreso o después de la salida).');
  end if;
  if public.payroll_period_locked(v_from, v_to) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Esas fechas caen en un mes con la nómina ya revisada o cerrada: devuélvela o registra el ajuste en la nómina siguiente.');
  end if;
  if v_paid = 'mixto' then
    if v_pct is null and v_kind = 'maternidad' then
      v_pct := public.legal_num('maternity_employer_pct', v_from);
    end if;
    if v_pct is null or v_pct < 0 or v_pct > 100 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Indica qué parte de esos días paga el empleador (de 0 a 100 %).');
    end if;
  else
    v_pct := null;
  end if;
  if v_kind <> 'lactancia' then
    select l.starts_on, l.ends_on into v_clash from public.employee_leaves l
     where l.employee_id = v_emp.id and l.kind <> 'lactancia' and l.starts_on <= v_to and l.ends_on >= v_from
     limit 1;
    if found then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', format('Ya hay una novedad del %s al %s en esas fechas.',
                          to_char(v_clash.starts_on, 'DD/MM/YYYY'), to_char(v_clash.ends_on, 'DD/MM/YYYY')));
    end if;
  end if;
  v_days := v_to - v_from + 1;
  -- Avisos de la ley (no bloquean).
  if v_kind = 'paternidad' and v_days <> public.legal_num('paternity_leave_days', v_from) then
    v_warn := v_warn || to_jsonb(format('La licencia de paternidad es de %s días (más en parto múltiple, cesárea o prematuro).',
                                        trim_scale(public.legal_num('paternity_leave_days', v_from))));
  end if;
  v_sick := public.legal_num('sick_employer_days', v_from)::int;
  v_sick_pct := public.legal_num('sick_employer_pct', v_from);
  if v_kind = 'enfermedad' and v_paid = 'iess' and v_sick > 0 then
    -- Los primeros días los paga el empleador; desde el siguiente, el IESS.
    insert into public.employee_leaves (employee_id, kind, starts_on, ends_on, paid_by, employer_pct, note, document_id, created_by)
    values (v_emp.id, v_kind, v_from, least(v_to, v_from + v_sick - 1),
            case when v_sick_pct >= 100 then 'empleador' else 'mixto' end,
            case when v_sick_pct >= 100 then null else v_sick_pct end, v_note, v_doc, auth.uid())
    returning id into v_id;
    v_ids := v_ids || to_jsonb(v_id);
    if v_days > v_sick then
      insert into public.employee_leaves (employee_id, kind, starts_on, ends_on, paid_by, note, document_id, created_by)
      values (v_emp.id, v_kind, v_from + v_sick, v_to, 'iess', v_note, v_doc, auth.uid())
      returning id into v_id;
      v_ids := v_ids || to_jsonb(v_id);
    end if;
    v_warn := v_warn || to_jsonb(format('Los primeros %s días de enfermedad los paga el empleador (%s %%); desde el día %s, el IESS.',
                                        v_sick, trim_scale(v_sick_pct), v_sick + 1));
  else
    if v_kind = 'enfermedad' and v_paid = 'empleador' and v_days > v_sick then
      v_warn := v_warn || to_jsonb(format('Desde el día %s de enfermedad paga el IESS (subsidio).', v_sick + 1));
    end if;
    insert into public.employee_leaves (employee_id, kind, starts_on, ends_on, paid_by, employer_pct, note, document_id, created_by)
    values (v_emp.id, v_kind, v_from, v_to, v_paid, v_pct, v_note, v_doc, auth.uid())
    returning id into v_id;
    v_ids := v_ids || to_jsonb(v_id);
  end if;
  perform public.log_audit('hr.leave_saved', 'employee_leave', (v_ids->>0), jsonb_build_object('kind', v_kind, 'rows', jsonb_array_length(v_ids)));
  return jsonb_build_object('ok', true, 'id', v_ids->>0, 'ids', v_ids, 'warnings', v_warn);
end $$;
revoke all on function public.save_employee_leave(jsonb) from public, anon;
grant execute on function public.save_employee_leave(jsonb) to authenticated;

create or replace function public.delete_employee_leave(p_id uuid)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.rrhh_guard('hr.manage');
  v_leave public.employee_leaves%rowtype;
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_leave from public.employee_leaves where id = p_id and tenant_id = public.current_tenant_id();
  if v_leave.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa novedad no existe.');
  end if;
  if public.is_own_employee(v_leave.employee_id) then
    return public.own_employee_refusal();
  end if;
  if public.payroll_period_locked(v_leave.starts_on, v_leave.ends_on) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Esa novedad cae en un mes con la nómina ya revisada o cerrada: devuélvela o registra el ajuste en la nómina siguiente.');
  end if;
  delete from public.employee_leaves where id = p_id;
  -- La bitácora guarda qué se borró (la fila ya no existe).
  perform public.log_audit('hr.leave_deleted', 'employee_leave', p_id::text,
    jsonb_build_object('employee', v_leave.employee_id, 'kind', v_leave.kind, 'starts_on', v_leave.starts_on,
                       'ends_on', v_leave.ends_on, 'paid_by', v_leave.paid_by));
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.delete_employee_leave(uuid) from public, anon;
grant execute on function public.delete_employee_leave(uuid) to authenticated;

-- RRHH → Horarios: el mes de una persona (marcaciones clasificadas, turnos y novedades).
create or replace function public.employee_schedule_overview(p jsonb)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_emp   public.employees%rowtype;
  v_from  date := date_trunc('month', coalesce(public.try_date(p->>'month'), (now() at time zone 'America/Guayaquil')::date))::date;
  v_to    date;
begin
  v_to := (v_from + interval '1 month' - interval '1 day')::date;
  if not public.is_module_enabled('module_rrhh') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'El módulo de RRHH está apagado (Configuración → Módulos).');
  end if;
  select * into v_emp from public.employees
   where id = public.try_uuid(p->>'employee_id') and tenant_id = public.current_tenant_id();
  if v_emp.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa ficha no existe.');
  end if;
  if not (v_emp.user_id = auth.uid() or (public.has_confidentiality() and (public.has_permission('hr.view', v_emp.branch_id)
          or public.has_tenant_permission('hr.manage') or public.has_tenant_permission('payroll.review')
          or public.has_tenant_permission('payroll.approve')))) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No tienes permiso para ver estos horarios.');
  end if;
  return jsonb_build_object('ok', true,
    'can_manage', public.has_tenant_permission('hr.manage') and not public.is_own_employee(v_emp.id),
    'month', v_from,
    'maternity_employer_pct', public.legal_param('maternity_employer_pct', v_from),
    'leave_payers', public.leave_payers(),
    'rest_days', coalesce((select ep.rest_days from public.employee_payroll ep where ep.employee_id = v_emp.id),
                          '{6,7}'::smallint[]),
    'totals', public.employee_month_hours(v_emp.id, v_from) - 'minutes',
    'entries', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'clock_in', t.clock_in, 'clock_out', t.clock_out,
                 'source', t.source, 'note', t.note, 'edited_at', t.edited_at, 'inside', coalesce(d.inside, true),
                 'hours', public.minutes_to_hours(jsonb_build_object('ordinary', d.ordinary, 'night', d.night,
                            'supplementary', d.supplementary, 'late_supplementary', d.late_supplementary,
                            'extraordinary', d.extraordinary))) order by t.clock_in)
                 from public.time_entries t
                 left join public.employee_hours_detail(v_emp.id, v_from, v_to) d on d.entry_id = t.id
                where t.employee_id = v_emp.id
                  and (t.clock_in at time zone 'America/Guayaquil')::date between v_from and v_to), '[]'::jsonb),
    'shifts', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'starts_at', s.starts_at, 'ends_at', s.ends_at)
                 order by s.starts_at)
                 from public.work_shifts s where s.employee_id = v_emp.id
                  and (s.starts_at at time zone 'America/Guayaquil')::date between v_from and v_to), '[]'::jsonb),
    'leaves', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'kind', l.kind, 'starts_on', l.starts_on,
                 'ends_on', l.ends_on, 'paid_by', l.paid_by, 'employer_pct', l.employer_pct, 'note', l.note)
                 order by l.starts_on)
                 from public.employee_leaves l where l.employee_id = v_emp.id
                  and l.ends_on >= v_from and l.starts_on <= v_to), '[]'::jsonb));
end $$;
revoke all on function public.employee_schedule_overview(jsonb) from public, anon;
grant execute on function public.employee_schedule_overview(jsonb) to authenticated;
