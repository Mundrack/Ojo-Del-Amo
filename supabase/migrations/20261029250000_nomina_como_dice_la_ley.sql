-- =====================================================================
-- La nómina como dice la ley (frente del 30-oct; el dueño, 29-oct: «para lo
-- de la nómina en sí, todo como diga la ley»): F-293, F-294 y F-297.
--
-- 1) F-293 (D65): una enfermedad se registra repartida por omisión. La LSS
--    (art. 106) pone a cargo del empleador los 3 primeros días de
--    enfermedad no profesional y el reglamento de subsidios del IESS (Res.
--    C.S. 318, art. 16) paga desde el cuarto. El formulario de novedades
--    traía «Paga el empleador» primero y así pagaba todos los días (10 días
--    de enfermedad = 30 pagados, 482,00, en vez de 23, 369,53).
--    - leave_payers v2: para la enfermedad, 'iess' (el reparto) va primero;
--      es la omisión del formulario y de save_employee_leave, que no cambia.
--    - employee_schedule_overview v2: manda sick_employer_days y
--      sick_employer_pct, para que la etiqueta diga el reparto con los días
--      del parámetro. El 100 % de esos 3 días sigue provisional (la LSS dice
--      50 %; la Procuraduría, 100 %; la Constitución, art. 326.3, manda la
--      lectura más favorable): se cambia con una versión del parámetro.
-- 2) F-294 (D66): las suspensiones de jornada por decreto (2026: 2-ene,
--    D.E. 249; 26-jun, D.E. 431; 20-nov, D.E. 507), no recuperables y para
--    el sector público y el privado, se pagan como un día de descanso
--    obligatorio (el criterio del MDT del 1-jul-2026 sobre el 26-jun: CT
--    art. 55 num. 4, recargo del 100 %), y no mueven los plazos (ninguna
--    norma leída traslada un vencimiento del SRI o del IESS por una
--    suspensión).
--    - Una clave legal propia, work_suspension_days ('dates', nacional, por
--      año), con la versión 2026 aprobada y provisional (el D.E. 431 se leyó
--      en su PDF; el 249 y el 507, por la UTPL, la Gobernación de Loja y la
--      prensa) y su aviso a RRHH y contabilidad de cada negocio. No va en
--      «holidays»: is_holiday también decide los días hábiles de los plazos.
--    - is_non_working_day (interna): feriado nacional o local, o jornada
--      suspendida. Sin versión cargada, no hay suspensiones (no bloquea).
--    - classify_work_hours v2 y employee_hours_detail v2: la anterior con
--      is_holiday → is_non_working_day, y nada más. is_holiday e
--      is_business_day no cambian.
--    - payroll_pending_notices v2 y payroll_inputs_fingerprint v2: la clave
--      entra en los avisos de la nómina del mes y en su huella (una versión
--      aprobada después de calcular deja la nómina «vieja»). No entra en
--      payroll_param_keys: su ausencia significa «sin suspensiones».
--    - calculate_payroll v2: guarda la versión usada (work_suspension_days@EC;
--      payroll_params_changed ya compara las claves con «@»).
--    La noche que cruza al mes siguiente no guarda la suspensión del día 1:
--    las versiones son por año, así que solo diciembre pasaría a otra, y el
--    1 de enero es feriado (una suspensión es en días que no son de descanso
--    obligatorio, Disp. Gral. 5.ª de la Ley del RO Supl. 906).
-- 3) F-297 (calculate_payroll v2): avisa por cada sucursal con personal y
--    sin cantón de feriados cuando su región tiene feriados locales cargados
--    para el mes (sin nada que elegir, no avisa). La base del dueño: la
--    «Matriz» de Quito lo recibirá hasta que elija «quito» en RRHH →
--    Personal (pregunta 15). Es un aviso, no un bloqueo.
--
-- Idempotente (create or replace, on conflict, la versión solo si no existe)
-- y no destructiva: no cambia ni borra datos (las novedades guardadas y las
-- nóminas calculadas quedan como están; una abierta de 2026 calculada antes
-- pedirá recalcular, porque su huella ahora incluye la clave nueva).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) F-293 (D65): la enfermedad, repartida por omisión
-- ---------------------------------------------------------------------
-- Quién puede pagar cada tipo de novedad. El primero es la omisión del
-- formulario y de save_employee_leave: para la enfermedad, el reparto de la
-- LSS (art. 106) y del reglamento de subsidios del IESS (art. 16): los
-- primeros sick_employer_days el empleador y desde el siguiente el IESS (D65).
create or replace function public.leave_payers()
returns jsonb
language sql immutable
set search_path = ''
as $$
  select '{"vacaciones": ["empleador"], "permiso": ["empleador", "sin_pago"], "maternidad": ["mixto"],
           "paternidad": ["empleador"], "lactancia": ["empleador"], "enfermedad": ["iess", "empleador", "mixto"],
           "calamidad": ["empleador"], "licencia_sin_sueldo": ["sin_pago"]}'::jsonb;
$$;
revoke all on function public.leave_payers() from public, anon, authenticated;
comment on function public.leave_payers() is
  'G11: quién puede pagar cada tipo de novedad. El primero es la omisión del formulario y de save_employee_leave: para la enfermedad, el reparto de la LSS art. 106 y del art. 16 del reglamento de subsidios del IESS (D65, F-293). Interna.';

-- RRHH → Horarios: el mes de una persona; D65 suma los días de enfermedad que
-- paga el empleador y su parte (la etiqueta del reparto).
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
    -- D65 (F-293): los días de enfermedad que paga el empleador y su parte,
    -- para la etiqueta del reparto en el formulario de novedades.
    'sick_employer_days', public.legal_param('sick_employer_days', v_from),
    'sick_employer_pct', public.legal_param('sick_employer_pct', v_from),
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
revoke all on function public.employee_schedule_overview(jsonb) from public, anon, authenticated;
grant execute on function public.employee_schedule_overview(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 2) F-294 (D66): las suspensiones de jornada por decreto
-- ---------------------------------------------------------------------
insert into public.legal_parameters (key, label, value_kind, unit, affects)
values ('work_suspension_days', 'Suspensiones de jornada por decreto (no recuperables)', 'dates', '',
        '{horarios,nomina}')
on conflict (key) do nothing;

-- La versión 2026, aprobada y provisional, con su aviso a cada negocio (como
-- F-199). Solo si todavía no hay una de ese año.
do $$
declare v_id uuid;
begin
  if exists (select 1 from public.legal_parameter_versions
              where key = 'work_suspension_days' and scope = 'EC' and applies_from = date '2026-01-01') then
    return;
  end if;
  insert into public.legal_parameter_versions (key, scope, value, applies_from, applies_to, legal_basis, source_url,
                                               evidence_excerpt, justification, status, provisional, decision_note,
                                               approved_at)
  values ('work_suspension_days', 'EC', '["2026-01-02", "2026-06-26", "2026-11-20"]'::jsonb,
          date '2026-01-01', date '2026-12-31',
          'D.E. 249 (17-dic-2025), 431 (25-jun-2026) y 507 (22-sep-2026): jornada suspendida, no recuperable, sector público y privado (Disp. Gral. 5.ª, RO Supl. 906, 20-dic-2016); el MDT (1-jul-2026, sobre el 26-jun) pidió pagar lo trabajado como descanso obligatorio, CT 55.4',
          'https://www.primicias.ec/uploads/files/2026/06/25/Decreto_Ejecutivo_No._431.pdf',
          'D.E. 431 (25-jun-2026), arts. 1 y 2: «Artículo 1.- Suspender la jornada de trabajo en todo el territorio nacional, para el sector público y privado, el día viernes 26 de junio de 2026. Artículo 2.- La jornada de trabajo suspendida en el artículo 1 del presente Decreto Ejecutivo, no será recuperable.» Su considerando cita la Disposición General Quinta de la Ley Orgánica Reformatoria a la LOSEP y al Código del Trabajo: «El Presidente de la República, mediante decreto ejecutivo, podrá suspender la jornada de trabajo tanto para el sector público como para el privado, en días que no son de descanso obligatorio, jornada que podrá ser compensada de conformidad con lo que disponga dicho decreto.» D.E. 249 (17-dic-2025), según el boletín 29-2025 de la Procuraduría Universitaria de la UTPL: «Suspender la jornada de trabajo en todo el territorio nacional, para el sector público y privado, el viernes 02 de enero de 2026 […]. La jornada de trabajo suspendida no será recuperable.» D.E. 507 (22-sep-2026), según la Gobernación de Loja (22-sep-2026): la jornada del viernes 20 de noviembre de 2026 se suspende «tanto para el sector público como para el privado» y «no será recuperable».',
          'F-294 (D66): el texto del D.E. 431 se leyó en el PDF del decreto; el de los D.E. 249 y 507, no (boletín de la UTPL, Gobernación de Loja y prensa). Para lo trabajado el 20-nov-2026 el MDT no se pronunció al 29-oct-2026: se sigue su criterio del 1-jul-2026 sobre el 26-jun (recargo del 100 %, CT art. 55 num. 4). Provisional hasta leer los decretos en el Registro Oficial y el criterio del MDT para el 20-nov. Solo la usa la clasificación de las horas (is_non_working_day): no mueve plazos.',
          'approved', true, 'F-294 (30-oct-2026): cargada por la migración 20261029250000; RRHH y contabilidad la confirman',
          now())
  returning id into v_id;
  insert into public.legal_param_notices (tenant_id, version_id)
  select t.id, v_id from public.tenants t
  on conflict do nothing;
end $$;

-- Un día no laborable para las horas: un feriado nacional o local (is_holiday,
-- con el ámbito de la sucursal) o una jornada suspendida por decreto (la lista
-- nacional del año; sin versión cargada, ninguna). Interna.
create or replace function public.is_non_working_day(p_day date, p_scope text default 'EC')
returns boolean
language sql stable security definer
set search_path = public
as $$
  select public.is_holiday(p_day, p_scope)
      or coalesce(public.legal_param('work_suspension_days', p_day) ? to_char(p_day, 'YYYY-MM-DD'), false);
$$;
revoke all on function public.is_non_working_day(date, text) from public, anon, authenticated;
comment on function public.is_non_working_day(date, text) is
  'D66 (F-294): feriado nacional o local, o jornada suspendida por decreto (work_suspension_days); la usan classify_work_hours y employee_hours_detail. Los plazos siguen con is_holiday e is_business_day. Interna.';

-- Una marcación sola (pruebas y consultas sueltas): un día no laborable
-- (feriado o suspensión) es extraordinario.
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
    extract(isodow from v_day)::smallint = any (v_rest) or public.is_non_working_day(v_day, p_holiday_scope),
    extract(isodow from v_day + 1)::smallint = any (v_rest) or public.is_non_working_day(v_day + 1, p_holiday_scope),
    public.legal_num('night_start_hour', v_day)::int, public.legal_num('night_end_hour', v_day)::int);
  return jsonb_build_object(
    'ordinary', round((v_c->>'ordinary')::numeric / 60, 2), 'night', round((v_c->>'night')::numeric / 60, 2),
    'supplementary', round((v_c->>'supplementary')::numeric / 60, 2),
    'late_supplementary', round((v_c->>'late_supplementary')::numeric / 60, 2),
    'extraordinary', round((v_c->>'extraordinary')::numeric / 60, 2));
end $$;
revoke all on function public.classify_work_hours(timestamptz, timestamptz, numeric, smallint[], text) from public, anon, authenticated;

-- Las marcaciones de una persona con los topes del día y de la semana: un día
-- no laborable (feriado o suspensión) es extraordinario.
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
      v_s1 := extract(isodow from v_day)::smallint = any (v_rest) or public.is_non_working_day(v_day, v_hscope);
      v_s2 := extract(isodow from v_day + 1)::smallint = any (v_rest) or public.is_non_working_day(v_day + 1, v_hscope);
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

-- Los avisos legales de la nómina del mes, con las suspensiones del año.
create or replace function public.payroll_pending_notices(p_run uuid)
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select public.legal_pending_notices(public.payroll_param_keys() || array['d14_period_start_month', 'local_holidays', 'work_suspension_days'],
                                      r.period, (r.period + interval '1 month' - interval '1 day')::date)
    from public.payroll_runs r where r.id = p_run;
$$;
revoke all on function public.payroll_pending_notices(uuid) from public, anon, authenticated;

-- La huella de la nómina, con las versiones de las suspensiones del año.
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
    -- D66 (F-294): también las suspensiones de jornada del año.
    public.legal_versions_signature(public.payroll_param_keys()
                                    || array['d14_period_start_month', 'local_holidays', 'work_suspension_days'],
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

-- ---------------------------------------------------------------------
-- 3) calculate_payroll v2: la versión de las suspensiones (F-294) y el aviso
--    de la sucursal sin cantón (F-297)
-- ---------------------------------------------------------------------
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
    -- D66 (F-294): las suspensiones de jornada por decreto del año, si hay una
    -- versión vigente (sin ella no hay suspensiones y la nómina no se
    -- bloquea). Queda guardada: si se aprueba otra, la nómina pide recalcular.
    if public.legal_param_full('work_suspension_days', v_run.period) is not null then
      v_params := v_params || jsonb_build_object('work_suspension_days@EC',
                                                 public.legal_param_full('work_suspension_days', v_run.period));
    end if;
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
    -- F-297: una sucursal con personal y sin cantón, cuando su región tiene
    -- feriados locales cargados para el mes: sus feriados locales (la
    -- fundación de la ciudad) se pagarían como días normales.
    for v_r in select distinct b.name from public.employees e join public.branches b on b.id = e.branch_id
                where e.tenant_id = v_run.tenant_id and b.holiday_canton is null and e.hired_on <= v_to
                  and (e.terminated_on is null or e.terminated_on >= v_run.period)
                  and exists (select 1 from public.legal_parameter_versions v
                               where v.key = 'local_holidays' and v.status = 'approved'
                                 and v.scope like public.labor_scope(b.id) || '-%'
                                 and v.applies_from <= v_to and coalesce(v.applies_to, 'infinity'::date) >= v_run.period)
                order by b.name loop
      v_warn := v_warn || to_jsonb(format(
        'La sucursal %s no tiene cantón de feriados locales: sus feriados locales (la fundación de la ciudad, por ejemplo) se pagarían como días normales. Elígelo en RRHH → Personal → «Región laboral de cada sucursal».',
        v_r.name));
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
revoke all on function public.calculate_payroll(jsonb) from public, anon, authenticated;
grant execute on function public.calculate_payroll(jsonb) to authenticated;
