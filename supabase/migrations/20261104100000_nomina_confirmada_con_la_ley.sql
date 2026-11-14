-- =====================================================================
-- D114 · La nómina confirmada con la ley (frente del 4-nov-2026; el dueño:
-- «NO PUEDES INVENTARTE NADA, TIENES QUE VERIFICAR TODO»). Dos
-- investigaciones independientes leyeron las normas el 4-nov-2026; aquí va
-- solo lo que las dos leen igual, con confianza alta o media y fuente
-- oficial, y que el sistema no cumplía. Lo demás quedó como pregunta al
-- contador (preguntas.md, sección H).
--
-- 1) work_suspension_days 2026: falta el jueves 30-abr-2026 (D.E. 354, 4-abr-
--    2026; RO 3.er Supl. 258, 6-abr-2026: «Suspender la jornada de trabajo
--    en todo el territorio nacional, para el sector público y privado, el
--    día jueves 30 de abril de 2026»; «no será recuperable»). La versión con
--    los cuatro días reemplaza a la del mismo día (como F-199) y cada
--    negocio recibe el aviso. Sigue provisional por el 20-nov (D66).
-- 2) reserve_fund_pct: el 8,33 % deja de ser provisional (página de fondos
--    de reserva del IESS y CT arts. 196 y 201): versión nueva del mismo día,
--    con su aviso.
-- 3) Citas corregidas en su lugar, sin versión nueva (D65 descartó una
--    versión solo para la cita: sería otro aviso con el mismo valor); la
--    cita anterior queda en decision_note: holidays y local_holidays (CT
--    art. 65, no la LOSEP), max_consecutive_work_days (CT art. 50 y
--    MDT-2026-059 art. 3, no el art. 52), temporary_contract_surcharge_pct
--    (CT art. 17, RO Supl. 351 de 2010), ir_personal_expense_caps y
--    ir_personal_expense_rebate_pct (LRTI, art. innumerado tras el art. 10:
--    D.E. 742 y RO Supl. 461 de 2023) e ir_disability_exemption_table (la
--    ley de 2012 está derogada). Solo si la cita sigue siendo la sembrada.
-- 4) Parámetros nuevos del tiempo de espera del IESS (LSS art. 107) y de lo
--    que paga el empleador sin él (CT art. 42 num. 19).
-- 5) payroll_monthly_remuneration (interna): el sueldo de la ficha más el
--    recargo del eventual, la regla que G12 ya usaba para proyectar el IR.
-- 6) payroll_calculate_slip v3: enero no lleva retención del IR y el
--    impuesto del año se reparte desde febrero en 11 (RLRTI art. 104, D.E.
--    876, RO 401-4S, 21-sep-2023); lo presunto de los meses previos al
--    sistema tampoco cuenta enero.
-- 7) employee_dependents_count v2: para el SRI, un hijo sin discapacidad
--    cuenta todo el año en que cumple 21 y ningún mes del año en que cumple
--    22 (RLRTI art. 34; F-202).
-- 8) employee_protected_status v2: también protege a quien tiene a su cargo
--    a una persona con discapacidad (Ley Orgánica de las Personas con
--    Discapacidad, art. 56; CT art. 195.3; F-204).
-- 9) termination_compute v3: la remuneración de referencia es la última
--    mejor, la del último mes completo con rol o la del mes de la salida
--    (precedente de la Corte Nacional, triple reiteración n.º 2, RO Supl.
--    745, 17-feb-2025, en la nota del CT art. 188).
-- 10) save_employee_leave v2: avisa (no bloquea) cuando una enfermedad o una
--    maternidad empieza antes del tiempo de espera del IESS en este trabajo.
--
-- Idempotente (on conflict, where not exists, create or replace, updates
-- que comparan con lo sembrado) y no destructiva: la versión reemplazada
-- queda «superseded» y las citas anteriores, en decision_note.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) Las suspensiones de jornada de 2026, con el 30 de abril
-- ---------------------------------------------------------------------
do $$
declare
  c_dates constant jsonb := '["2026-01-02", "2026-04-30", "2026-06-26", "2026-11-20"]';
  v_old public.legal_parameter_versions%rowtype;
  v_new uuid;
begin
  select * into v_old from public.legal_parameter_versions
   where key = 'work_suspension_days' and scope = 'EC' and status = 'approved' and applies_from = date '2026-01-01';
  -- Sin la versión 2026 (D66) o ya con el 30 de abril (esta migración o la
  -- consola), nada.
  if not found or v_old.value ? '2026-04-30' then
    return;
  end if;
  update public.legal_parameter_versions
     set status = 'superseded',
         decision_note = left(coalesce(decision_note || ' · ', '') || 'D114: reemplazada por la lista con el 30-abr (D.E. 354)', 500)
   where id = v_old.id;
  insert into public.legal_parameter_versions (key, scope, value, applies_from, applies_to, legal_basis, source_url,
                                               evidence_excerpt, justification, status, provisional, decision_note,
                                               approved_at)
  values ('work_suspension_days', 'EC', c_dates, date '2026-01-01', v_old.applies_to,
          'D.E. 249 (17-dic-2025), 354 (4-abr-2026; RO 3.er Supl. 258), 431 (25-jun-2026) y 507 (22-sep-2026): jornada suspendida, no recuperable, sector público y privado (Disp. Gral. 5.ª, RO Supl. 906, 20-dic-2016); lo trabajado, como descanso obligatorio (MDT, 1-jul-2026; CT 55.4)',
          'https://esacc.corteconstitucional.gob.ec/storage/api/v1/10_DWL_FL/eyJjYXJwZXRhIjoicm8iLCJ1dWlkIjoiODZiYzA5NzktZDI4MC00YWFlLTg4NTktMzk2ZDdjMWUxMjk4LnBkZiJ9',
          left('D.E. 354 (dado el 4-abr-2026; Registro Oficial, Tercer Suplemento n.º 258, 6-abr-2026), arts. 1 y 2: «Artículo 1.- Suspender la jornada de trabajo en todo el territorio nacional, para el sector público y privado, el día jueves 30 de abril de 2026; a fin de incorporar este día al feriado nacional del 01 de mayo de 2026, extendiéndose así los días de descanso obligatorio del 30 de abril al 03 de mayo de 2026. Artículo 2.- La jornada de trabajo suspendida en el artículo 1 del presente Decreto Ejecutivo, no será recuperable.» '
               || coalesce(v_old.evidence_excerpt, ''), 4000),
          'D114 (4-nov-2026): faltaba el jueves 30-abr-2026 (D.E. 354, leído en el Registro Oficial); las dos investigaciones del 4-nov coinciden. Sigue provisional porque el MDT no se pronunció sobre lo trabajado el 20-nov-2026 (D66). Una nómina de abril de 2026 ya cerrada guarda la versión anterior en su copia: revisa si alguien trabajó ese día. Solo la usa la clasificación de las horas (is_non_working_day): no mueve plazos.',
          'approved', true, 'D114 (4-nov-2026): cargada por la migración 20261104100000; RRHH y contabilidad la confirman',
          now())
  returning id into v_new;
  insert into public.legal_param_notices (tenant_id, version_id)
  select t.id, v_new from public.tenants t
  on conflict do nothing;
end $$;

-- ---------------------------------------------------------------------
-- 2) Fondos de reserva: el 8,33 % confirmado
-- ---------------------------------------------------------------------
do $$
declare
  v_old public.legal_parameter_versions%rowtype;
  v_new uuid;
begin
  select * into v_old from public.legal_parameter_versions
   where key = 'reserve_fund_pct' and scope = 'EC' and status = 'approved' and applies_from = date '2009-07-29';
  -- Solo la sembrada provisional con 8,33 (si ya se confirmó o cambió, nada).
  if not found or not v_old.provisional or v_old.value <> '8.33'::jsonb then
    return;
  end if;
  update public.legal_parameter_versions
     set status = 'superseded',
         decision_note = left(coalesce(decision_note || ' · ', '') || 'D114: confirmada sin cambio de valor', 500)
   where id = v_old.id;
  insert into public.legal_parameter_versions (key, scope, value, applies_from, applies_to, legal_basis, source_url,
                                               evidence_excerpt, justification, status, provisional, decision_note,
                                               approved_at)
  values ('reserve_fund_pct', 'EC', v_old.value, v_old.applies_from, v_old.applies_to,
          'Código del Trabajo, arts. 196 y 201 (reforma del RO Supl. 644, 29-jul-2009); IESS, fondos de reserva: el 8,33 % de la remuneración de aportación',
          'https://www.iess.gob.ec/en/web/afiliado/fondos-de-reserva',
          'IESS, página de fondos de reserva (consulta del 4-nov-2026): el fondo es el «ocho coma treinta y tres por ciento (8,33%) de la remuneración de aportación», cada mes desde agosto de 2009, pagado con el sueldo o depositado en el IESS con la planilla mensual. CT art. 196: a quien trabaja más de un año, un mes de remuneración por cada año completo después del primero.',
          'D114 (4-nov-2026): las dos investigaciones del 4-nov leen el 8,33 % en la página del IESS y el CT art. 196; ya lo decía la revisión del 29-oct (parametros-2026.md, P4, con la Res. C.D. 316). Sigue sin fuente el pago proporcional por días en el mes del aniversario (pregunta al contador).',
          'approved', false, 'D114 (4-nov-2026): confirmada por la migración 20261104100000; RRHH y contabilidad la confirman',
          now())
  returning id into v_new;
  insert into public.legal_param_notices (tenant_id, version_id)
  select t.id, v_new from public.tenants t
  on conflict do nothing;
end $$;

-- ---------------------------------------------------------------------
-- 3) Citas corregidas (el valor y la vigencia no cambian)
-- ---------------------------------------------------------------------
do $$
declare
  c_ct   constant text := 'https://portal.compraspublicas.gob.ec/sercop/wp-content/uploads/2026/08/CODIGO-DEL-TRABAJO.pdf';
  c_lrti constant text := 'https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/12c884d5-c8d9-4171-becc-1513b990b87a/LEY_DE_REGIMEN_TRIBUTARIO_INTERNO_LRTI.pdf';
  c_lopd constant text := 'https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/d62849ad-7ecd-4435-98b4-4070fedb1917/Ley%20Org%C3%A1nica%20de%20las%20Personas%20con%20Discapacidad.pdf';
  v_c record;
begin
  for v_c in
    select * from (values
      ('holidays', 'EC', date '2026-01-01',
       'Ley Orgánica de Servicio Público, art. 25 y su régimen de traslados',
       'Código del Trabajo, art. 65 (reformado por el RO Supl. 906, 20-dic-2016) y su régimen de traslados', c_ct),
      ('local_holidays', 'EC-sierra-quito', date '2026-01-01',
       'Fundación de Quito (6 de diciembre) con la regla de traslados de la Ley Orgánica de Servicio Público, art. 25',
       'Fundación de Quito (6 de diciembre) con la regla de traslados del Código del Trabajo, art. 65 (el feriado local en domingo pasa al lunes)', c_ct),
      ('max_consecutive_work_days', 'EC', date '2016-01-01',
       'Código del Trabajo, art. 52, y Acuerdo MDT-2026-059 (horarios especiales)',
       'Código del Trabajo, art. 50 (no más de cinco jornadas a la semana), y Acuerdo MDT-2026-059, art. 3 (más de 5 días seguidos es un turno especial con autorización)', c_ct),
      ('temporary_contract_surcharge_pct', 'EC', date '2015-04-20',
       'Código del Trabajo, art. 17 (Ley Orgánica para la Justicia Laboral, 2015)',
       'Código del Trabajo, art. 17, incisos 2.º y 3.º (reformados por el RO Supl. 351, 29-dic-2010): 35 % del valor hora del salario básico del sector', c_ct),
      ('ir_personal_expense_caps', 'EC', date '2023-01-01',
       'Ley Orgánica de Simplificación y Progresividad Tributaria (topes en canastas; -1 = discapacidad o enfermedad catastrófica)',
       'LRTI, art. innumerado tras el art. 10 (sustituido por el art. 3 del D.E. 742, RO Supl. 335, 20-jun-2023; lit. c, por el art. 7 de la Ley s/n, RO Supl. 461, 20-dic-2023): topes en canastas; -1 = 100 canastas (discapacidad o enfermedad catastrófica)', c_lrti),
      ('ir_personal_expense_rebate_pct', 'EC', date '2023-01-01',
       'Ley Orgánica de Simplificación y Progresividad Tributaria; rebaja del 18 %',
       'LRTI, art. innumerado tras el art. 10 (sustituido por el art. 3 del D.E. 742, RO Supl. 335, 20-jun-2023): rebaja del 18 %', c_lrti),
      ('ir_disability_exemption_table', 'EC', date '2016-01-01',
       'Reglamento de la Ley Orgánica de Discapacidades de 2012, art. 21 (la ley de 2025 aún sin reglamento)',
       'Reglamento de la Ley Orgánica de Discapacidades de 2012, art. 21; esa ley la derogó la Ley Orgánica de las Personas con Discapacidad (4.º Supl. RO 73, 3-jul-2025), sin reglamento nuevo encontrado al 4-nov-2026', c_lopd)
    ) as t(key, scope, applies_from, old_basis, new_basis, url)
  loop
    update public.legal_parameter_versions
       set legal_basis = v_c.new_basis,
           source_url = coalesce(source_url, v_c.url),
           decision_note = left(coalesce(decision_note || ' · ', '') || 'D114 (4-nov-2026): cita corregida; antes «'
                                || v_c.old_basis || '»', 500)
     where key = v_c.key and scope = v_c.scope and applies_from = v_c.applies_from and status = 'approved'
       and legal_basis = v_c.old_basis;
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- 4) El tiempo de espera del IESS y lo que paga el empleador sin él
-- ---------------------------------------------------------------------
insert into public.legal_parameters (key, label, value_kind, unit, affects) values
  ('iess_sick_waiting_months', 'Enfermedad: aportes mensuales seguidos para el subsidio del IESS', 'number', 'meses',
   '{horarios,validaciones}'),
  ('iess_maternity_waiting_months', 'Maternidad: aportes mensuales seguidos antes del parto para el subsidio del IESS',
   'number', 'meses', '{horarios,validaciones}'),
  ('sick_uninsured_employer_pct', 'Enfermedad sin derecho al IESS: parte de la remuneración que paga el empleador',
   'percent', '%', '{horarios,validaciones}'),
  ('sick_uninsured_max_months', 'Enfermedad sin derecho al IESS: meses al año que paga el empleador', 'number', 'meses',
   '{horarios,validaciones}')
on conflict (key) do nothing;
insert into public.legal_parameter_versions (key, scope, value, applies_from, legal_basis, source_url, status,
                                             provisional, justification, approved_at)
select v.key, 'EC', v.value, date '2016-01-01', v.basis, v.url, 'approved', v.provisional, v.why, now()
  from (values
    ('iess_sick_waiting_months', '6'::jsonb, 'Ley de Seguridad Social, art. 107 a) y c): seis imposiciones mensuales ininterrumpidas',
     'https://www.iess.gob.ec/documents/10162/34738848/12.+Ley+de+Seguridad+Social', false,
     'D114 (4-nov-2026): LSS art. 107 (copia del IESS, última reforma 26-jun-2025), leída por las dos investigaciones. Solo da un aviso: los aportes con otros empleadores también cuentan.'),
    ('iess_maternity_waiting_months', '12'::jsonb, 'Ley de Seguridad Social, art. 107 b): doce imposiciones mensuales ininterrumpidas anteriores al parto',
     'https://www.iess.gob.ec/documents/10162/34738848/12.+Ley+de+Seguridad+Social', true,
     'D114 (4-nov-2026): LSS art. 107 b). Provisional: el reglamento de subsidios del IESS (C.S. 318, que el IESS rotula «texto histórico ilustrativo») pide 9; lo confirma el contador. Solo da un aviso.'),
    ('sick_uninsured_employer_pct', '50'::jsonb, 'Código del Trabajo, art. 42 num. 19, y Ley de Seguridad Social, art. 106: el 50 % de la remuneración',
     'https://portal.compraspublicas.gob.ec/sercop/wp-content/uploads/2026/08/CODIGO-DEL-TRABAJO.pdf', false,
     'D114 (4-nov-2026): CT art. 42 num. 19 («cuando no tenga derecho a la prestación por parte del Instituto Ecuatoriano de Seguridad Social, el cincuenta por ciento de su remuneración en caso de enfermedad no profesional, hasta por dos meses en cada año»).'),
    ('sick_uninsured_max_months', '2'::jsonb, 'Código del Trabajo, art. 42 num. 19: hasta por dos meses en cada año',
     'https://portal.compraspublicas.gob.ec/sercop/wp-content/uploads/2026/08/CODIGO-DEL-TRABAJO.pdf', false,
     'D114 (4-nov-2026): CT art. 42 num. 19.')
  ) as v(key, value, basis, url, provisional, why)
 where not exists (select 1 from public.legal_parameter_versions x where x.key = v.key);

-- ---------------------------------------------------------------------
-- 5) La remuneración mensual de la ficha (una sola regla)
-- ---------------------------------------------------------------------
-- El sueldo más el recargo del contrato eventual u ocasional (CT art. 17)
-- de un mes completo: lo que G12 proyecta para el IR y lo que la salida
-- compara con el último mes con rol. Interna.
create or replace function public.payroll_monthly_remuneration(p_employee uuid, p_on date)
returns numeric
language sql stable security definer
set search_path = public
as $$
  select p.base_salary
         + case when p.contract_type in ('eventual', 'ocasional')
                then round(public.legal_num('sbu', p_on) * (p.hours_per_week / public.legal_num('weekly_hours', p_on))
                           * public.legal_num('temporary_contract_surcharge_pct', p_on) / 100, 2)
                else 0 end
    from public.employee_payroll p
   where p.employee_id = p_employee;
$$;
revoke all on function public.payroll_monthly_remuneration(uuid, date) from public, anon, authenticated;
comment on function public.payroll_monthly_remuneration(uuid, date) is
  'D114: la remuneración mensual de la ficha (sueldo más el recargo del eventual u ocasional, CT art. 17). La usan payroll_calculate_slip (la proyección del IR) y termination_compute (la última mejor remuneración). Interna.';

-- ---------------------------------------------------------------------
-- 6) G12 v3: enero no lleva retención del IR
-- ---------------------------------------------------------------------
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
  -- D68 (F-278, F-279): lo gozado que sale de la provisión de vacaciones y
  -- lo que liquida un décimo acumulado contra lo provisionado.
  v_salary      numeric;
  v_vac_units   numeric := 0;
  v_vac_taken   numeric := 0;
  v_prov13      numeric := 0;
  v_prov14      numeric := 0;
  v_paid13      numeric;
  v_paid14      numeric;
  v_settle      numeric;
  -- D114 (RLRTI art. 104): enero no lleva retención del IR.
  c_untaxed_month constant int := 1;
  v_jan_worked  int := 0;
  v_jan_before  int := 0;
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
  -- D68 (F-279): de esos días, los de vacaciones que paga el empleador ya se
  -- provisionaron mes a mes (lo ganado / 24): su valor sale de la provisión y
  -- no es gasto otra vez. Las vacaciones las paga el empleador
  -- (leave_payers); una novedad mixta cuenta en su parte, como en
  -- payroll_paid_units. La línea va con lo patronal (7).
  v_salary := v_amt;
  select coalesce(sum(public.payroll_day_units(g.d::date) * coalesce((
           select max(case l.paid_by when 'empleador' then 1
                                     when 'mixto' then coalesce(l.employer_pct, 0) / 100 else 0 end)
             from public.employee_leaves l
            where l.employee_id = p_employee and l.kind = 'vacaciones'
              and g.d::date between l.starts_on and l.ends_on), 0)), 0)
    into v_vac_units
    from generate_series(v_start::timestamp, v_stop::timestamp, interval '1 day') g(d);
  v_vac_units := round(least(v_vac_units, v_paid), 2);
  v_vac_taken := least(round(v_p.base_salary * v_vac_units / c_month_days, 2), v_salary);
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
  -- D68 (F-278): y lo que se provisionó en esos roles.
  select coalesce(sum(s.gross), 0),
         coalesce(sum((select sum(l.amount) from public.payroll_lines l
                        where l.slip_id = s.id and l.concept = 'd13_provision')), 0)
    into v_pending, v_prov13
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
      v_paid13 := round((v_pending + v_cur) / c_year_months, 2);
      v_lines := v_lines || jsonb_build_object('concept', 'd13_accumulated', 'side', 'income',
        'amount', v_paid13,
        'formula', case when v_cur > 0 then format('(%s acumulado + %s de este mes) / 12', v_pending, v_gross)
                        else format('%s acumulado antes de pasar a mensual / 12', v_pending) end);
      -- D68 (F-278): el gasto del mes es lo pagado menos lo ya provisionado:
      -- la provisión vuelve a cero y la diferencia (el décimo de este mes y
      -- los centavos del redondeo) es gasto y entra al costo del empleador.
      -- Va como concepto propio (no d13_provision): el registro del MDT y la
      -- liquidación leen d13_provision como «mes aprovisionado sin pagar».
      v_settle := v_paid13 - v_prov13;
      v_lines := v_lines || jsonb_build_object('concept', 'd13_settlement', 'side', 'employer', 'amount', v_settle,
        'formula', format('%s pagado − %s provisionado antes (D68)', v_paid13, v_prov13));
      v_d13 := case when v_p.d13_mode = 'monthly' then v_d13 + v_settle else v_settle end;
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
                      * coalesce((s.snapshot->>'hours_per_week')::numeric, v_weekly) / v_weekly), 0),
         -- D68 (F-278): y lo que se provisionó en esos roles.
         coalesce(sum((select sum(l.amount) from public.payroll_lines l
                        where l.slip_id = s.id and l.concept = 'd14_provision')), 0)
    into v_pending, v_prov14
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
      v_paid14 := round(v_sbu * (v_pending + v_cur) / c_year_months, 2);
      v_lines := v_lines || jsonb_build_object('concept', 'd14_accumulated', 'side', 'income',
        'amount', v_paid14,
        'formula', case when v_cur > 0
                        then format('%s × (%s meses acumulados + %s de este mes) / 12', v_sbu,
                                    trim_scale(round(v_pending, 4)), trim_scale(round(v_cur, 4)))
                        else format('%s × %s meses acumulados antes de pasar a mensual / 12', v_sbu,
                                    trim_scale(round(v_pending, 4))) end);
      -- D68 (F-278): como el D13; si el SBU subió dentro del periodo, el alza
      -- de los meses ya provisionados también es gasto de este mes.
      v_settle := v_paid14 - v_prov14;
      v_lines := v_lines || jsonb_build_object('concept', 'd14_settlement', 'side', 'employer', 'amount', v_settle,
        'formula', format('%s pagado − %s provisionado antes (D68)', v_paid14, v_prov14));
      v_d14 := case when v_p.d14_mode = 'monthly' then v_d14 + v_settle else v_settle end;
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
  v_amt := public.payroll_monthly_remuneration(p_employee, v_from);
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
  -- D114 (RLRTI art. 104, D.E. 876, RO 401-4S, 21-sep-2023): enero no lleva
  -- retención y el impuesto del año se reparte desde febrero (en 11 meses
  -- para quien trabaja todo el año; v_left ya da 11 en febrero). Si enero es
  -- de los meses previos al sistema, no se presume retenido nada por él.
  if v_first_m = c_untaxed_month then
    v_jan_worked := 1;
    if v_before > 0 and not exists (
         select 1 from public.payroll_slips s join public.payroll_runs r on r.id = s.run_id
          where s.employee_id = p_employee and r.status = 'closed'
            and r.period = date_trunc('year', v_from::timestamp)::date) then
      v_jan_before := 1;
    end if;
  end if;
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
  if v_before > v_jan_before and v_worked_m > v_jan_worked then
    v_presumed := round(greatest(0, v_due_rec - v_ir_withheld) * (v_before - v_jan_before)
                        / (v_worked_m - v_jan_worked), 2);
  end if;
  v_withheld := v_prev_ir + v_ir_withheld + v_presumed;
  if v_ir_income > 0 and not v_p.ir_withholding_agent then
    v_warn := v_warn || to_jsonb('El impuesto a la renta lo retiene el otro empleador (paga más): aquí no se retiene.'::text);
  elsif extract(month from v_from) = c_untaxed_month then
    -- D114: en enero no se retiene, aunque haya impuesto.
    if v_due > v_withheld then
      v_warn := v_warn || to_jsonb(case when v_leaving
        then 'Sale en enero: el impuesto a la renta no se retiene en enero (RLRTI art. 104); lo que corresponda va en su formulario 107.'
        else 'Enero no lleva retención del impuesto a la renta (RLRTI art. 104): el impuesto del año se reparte desde febrero.' end);
    end if;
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
  -- D68 (F-279): las vacaciones gozadas del mes salen de la provisión.
  if v_vac_taken > 0 then
    v_lines := v_lines || jsonb_build_object('concept', 'vacation_taken', 'side', 'employer',
      'quantity', v_vac_units, 'amount', v_vac_taken,
      'formula', format('%s × %s días / 30: vacaciones gozadas, salen de la provisión (D68)',
                        v_p.base_salary, trim_scale(v_vac_units)));
  end if;

  select coalesce(sum((l->>'amount')::numeric) filter (where l->>'side' = 'income'), 0),
         coalesce(sum((l->>'amount')::numeric) filter (where l->>'side' = 'deduction'), 0),
         coalesce(sum((l->>'amount')::numeric) filter (where l->>'side' = 'employer'
                                                         and l->>'concept' not in ('d13_provision', 'd14_provision',
                                                                                   'reserve_fund_iess',
                                                                                   'd13_settlement', 'd14_settlement',
                                                                                   'vacation_taken')), 0)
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
    -- Costo: el gasto del mes (D68, NIC 19): lo ganado sin las vacaciones
    -- gozadas (ya se provisionaron), más el gasto del mes de los décimos (en
    -- el rol, provisionado o, el mes del pago, lo pagado menos lo
    -- provisionado) y de los fondos de reserva, y lo patronal.
    v_gross - v_vac_taken + v_d13 + v_d14 + v_fr + v_employer, v_warn, v_block)
  returning id into v_slip;

  insert into public.payroll_lines (tenant_id, slip_id, position, concept, side, quantity, amount, formula)
  select v_run.tenant_id, v_slip, l.ord, l.v->>'concept', l.v->>'side', (l.v->>'quantity')::numeric,
         (l.v->>'amount')::numeric, l.v->>'formula'
    from jsonb_array_elements(v_lines) with ordinality as l(v, ord)
   where (l.v->>'amount')::numeric <> 0 or l.v->>'concept' = 'salary';
end $$;
revoke all on function public.payroll_calculate_slip(uuid, uuid) from public, anon, authenticated;
comment on function public.payroll_calculate_slip(uuid, uuid) is
  'G12 v3 (D114; antes D68): el rol de una persona en una nómina. Enero no lleva retención del IR y el impuesto del año se reparte desde febrero (RLRTI art. 104); lo presunto de los meses previos al sistema no cuenta enero; la proyección usa payroll_monthly_remuneration. Escribe el gasto del mes (D68): vacation_taken, d13_settlement y d14_settlement; employer_cost = lo ganado − lo gozado + décimos + fondos + lo patronal. Interna.';

-- ---------------------------------------------------------------------
-- 7) Las cargas del SRI por año (F-202)
-- ---------------------------------------------------------------------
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
           -- D114 (RLRTI art. 34; F-202): para el SRI, un hijo sin
           -- discapacidad cuenta «hasta el año en el que cumplan 21 años»:
           -- todo ese año, y ningún mes del año en que cumple 22.
           when 'sri' then d.relationship in ('conyuge', 'conviviente', 'padre', 'madre')
                or (d.relationship = 'hijo' and d.birth_date <= p_on
                    and (d.disability
                         or extract(year from p_on)::int - extract(year from d.birth_date)::int <= 21))
           else false end;
$$;
revoke all on function public.employee_dependents_count(uuid, text, date) from public, anon, authenticated;
comment on function public.employee_dependents_count(uuid, text, date) is
  'G09 v2 (D114; F-202): las cargas de una persona a una fecha. Utilidades (CT art. 97): cónyuge o conviviente e hijos menores de 18 o con discapacidad. SRI (RLRTI art. 34; LRTI, art. innumerado tras el art. 10): padres, cónyuge o conviviente e hijos hasta el año en que cumplen 21 (por año calendario) o con discapacidad. Interna.';

-- ---------------------------------------------------------------------
-- 8) La protección de quien mantiene a una persona con discapacidad (F-204)
-- ---------------------------------------------------------------------
create or replace function public.employee_protected_status(p_employee uuid)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select coalesce((select s.disability or s.disability_substitute
                     from public.employee_sensitive s where s.employee_id = p_employee), false)
         -- D114 (Ley Orgánica de las Personas con Discapacidad, art. 56; CT
         -- art. 195.3; F-204): también quien tiene a su cargo la manutención
         -- de una persona con discapacidad (una carga registrada con ella).
         or exists (select 1 from public.employee_dependents d
                     where d.employee_id = p_employee and d.disability);
$$;
revoke all on function public.employee_protected_status(uuid) from public, anon, authenticated;
comment on function public.employee_protected_status(uuid) is
  'G13 v2 (D114; F-204): ¿la persona tiene la protección de la ley de discapacidad? Sí si tiene discapacidad, es sustituta o tiene una carga con discapacidad (LOPD art. 56: «o de quien tenga a su cargo la manutención de la persona con discapacidad»). Solo sí o no. Interna.';

-- ---------------------------------------------------------------------
-- 9) La salida con la última mejor remuneración
-- ---------------------------------------------------------------------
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
  v_month_r  numeric;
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
  -- D114 (precedente de la Corte Nacional, triple reiteración n.º 2, RO Supl.
  -- 745, 17-feb-2025, en la nota del CT art. 188): «se preferirá siempre la
  -- última mejor remuneración, la misma que podría corresponder a la del mes
  -- previo, o la del mismo mes en que se produjo el despido». La del mes de
  -- la salida es la de la ficha (sueldo y recargo del eventual).
  v_month_r := public.payroll_monthly_remuneration(p_employee, p_on);
  if v_r is not null and v_month_r > v_r then
    v_notes := v_notes || to_jsonb(format(
      'Remuneración de referencia: la del mes de la salida (%s), mayor que la del último mes completo con rol (%s): la última mejor remuneración (Corte Nacional, triple reiteración n.º 2, RO Supl. 745, 17-feb-2025).',
      v_month_r, v_r));
    v_r_source := 'record';
  end if;
  v_r := greatest(v_r, v_month_r);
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
    v_warn := v_warn || to_jsonb(format('En el último año, %s periodos (meses o partes de mes) no pasaron por la nómina: se estimaron con el sueldo de la ficha.', v_estimated));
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
comment on function public.termination_compute(uuid, date, text, jsonb) is
  'G13 v3 (D114): la liquidación de una salida, sin escribir nada. La remuneración de referencia es la última mejor: la del último mes completo con rol o la del mes de la salida (payroll_monthly_remuneration), la mayor (precedente de la Corte Nacional, triple reiteración n.º 2, RO Supl. 745, 17-feb-2025); se corrige a mano con nota. Interna.';

-- ---------------------------------------------------------------------
-- 10) El tiempo de espera del IESS en las novedades
-- ---------------------------------------------------------------------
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
  v_since    date;
  v_wait     int;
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
  -- D114 (LSS arts. 106 y 107; CT art. 42 num. 19 y art. 153): sin el tiempo
  -- de espera del IESS (6 aportes mensuales seguidos para la enfermedad, 12
  -- antes del parto para la maternidad) el IESS no paga el subsidio y lo
  -- paga el empleador. Los aportes con otros empleadores también cuentan:
  -- se avisa cuando la novedad empieza antes de ese tiempo en este trabajo,
  -- y solo si el reparto deja días al IESS.
  if (v_kind = 'enfermedad' and v_paid = 'iess') or (v_kind = 'maternidad' and coalesce(v_pct, 0) < 100) then
    select ep.iess_affiliated_on into v_since from public.employee_payroll ep where ep.employee_id = v_emp.id;
    v_since := greatest(v_emp.hired_on, coalesce(v_since, v_emp.hired_on));
    v_wait := public.legal_num(case v_kind when 'enfermedad' then 'iess_sick_waiting_months'
                                           else 'iess_maternity_waiting_months' end, v_from)::int;
    if v_from < (v_since + make_interval(months => v_wait))::date then
      v_warn := v_warn || to_jsonb(case v_kind
        when 'enfermedad' then format(
          'Empieza antes de %s meses de aportes al IESS en este trabajo: si no suma %s aportes mensuales seguidos (con los de empleadores anteriores), el IESS no paga el subsidio y el empleador paga el %s %% de la remuneración, hasta %s meses al año (LSS arts. 106 y 107; CT art. 42 num. 19). En ese caso, regístrala como «Mixto» con %s %%.',
          v_wait, v_wait, trim_scale(public.legal_num('sick_uninsured_employer_pct', v_from)),
          trim_scale(public.legal_num('sick_uninsured_max_months', v_from)),
          trim_scale(public.legal_num('sick_uninsured_employer_pct', v_from)))
        else format(
          'Empieza antes de %s meses de aportes al IESS en este trabajo: si no suma %s aportes mensuales seguidos antes del parto (con los de empleadores anteriores), el IESS no paga el subsidio y el empleador paga la remuneración completa (LSS arts. 106 y 107; CT art. 153). En ese caso, regístrala con 100 %% para el empleador.',
          v_wait, v_wait) end);
    end if;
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
revoke all on function public.save_employee_leave(jsonb) from public, anon, authenticated;
grant execute on function public.save_employee_leave(jsonb) to authenticated;
comment on function public.save_employee_leave(jsonb) is
  'G11 v2 (D114): registra una novedad (hr.manage; nunca la propia). La enfermedad se reparte por omisión (D65). Avisa, sin bloquear, si una enfermedad que deja días al IESS o una maternidad empiezan antes del tiempo de espera del IESS en este trabajo (LSS art. 107: iess_sick_waiting_months, iess_maternity_waiting_months): sin esos aportes paga el empleador (LSS art. 106; CT art. 42 num. 19 y art. 153).';
