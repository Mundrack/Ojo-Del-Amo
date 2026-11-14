-- =====================================================================
-- D68 · Las provisiones de la nómina se liquidan contra su pasivo (F-278,
-- F-279; NIC 19 §11-16; decisión del dueño del 29-oct, 22:15: «para lo de
-- la nómina en sí, todo como diga la ley»).
--
-- Antes, cada mes se provisionaba lo ganado / 24 (5.2.07 contra 2.1.11) y
-- los días de vacaciones gozadas se pagaban otra vez como sueldo (5.2.01):
-- el costo de las vacaciones entraba dos veces y 2.1.11 crecía sin tope
-- (241,38 al año en la sonda contabilidad-4). Y el mes en que se paga un
-- décimo acumulado el asiento debitaba 2.1.09 / 2.1.10 por «lo pagado − el
-- décimo del mes» y no por lo provisionado: quedaban 0,02-0,04 por persona y
-- año o, si el SBU subía dentro del periodo del D14 (470 → 482), 4,96 al
-- debe que nunca llegaban a 5.2.05, al costo del empleador ni a Finanzas.
--
-- La regla vive en G12 (CLAUDE.md, «sin duplicar reglas de negocio»; D54):
-- payroll_calculate_slip escribe el gasto del mes en el rol y las funciones
-- contables solo lo leen.
-- 1) payroll_calculate_slip v2 = v1 (20261013060000) con cuatro cambios:
--    a) «vacation_taken» (lado del empleador): de los días pagados del mes,
--       los de vacaciones que paga el empleador (base × días / 30, lo que
--       G12 paga hoy; F-200 sigue abierta), que salen de la provisión;
--    b) y c) el mes del pago de un décimo acumulado (y quien pasó a mensual
--       con meses provisionados), «d13_settlement» / «d14_settlement» = lo
--       pagado − lo provisionado en el periodo (el décimo de este mes, los
--       centavos del redondeo o el alza del SBU): es el gasto del mes. Van
--       como conceptos propios y no como d13_provision / d14_provision: el
--       registro del MDT (mdt_dataset), la liquidación
--       (employee_earnings_months) y G12 leen esas líneas como «mes
--       aprovisionado y sin pagar» (desviación del plan, docs/09 D68);
--    d) employer_cost = lo ganado − lo gozado + el gasto del mes de los
--       décimos + los fondos + lo patronal (el gasto del mes, NIC 19).
--    Nada más cambia: el IR, el IESS, los fondos, las multas, la huella.
-- 2) payroll_slip_month_costs v2: lee el rol (no recalcula) y devuelve
--    también vacation_taken. Cambia la forma que devuelve: se borra y se
--    crea otra vez (no la usa ninguna vista; la llaman acct_payroll_target
--    y payroll_run_export, que la serializa con to_jsonb).
-- 3) acct_payroll_target v3: Sueldos por lo ganado − lo gozado y 2.1.11 por
--    lo gozado − la provisión del mes; la guarda compara el costo del
--    empleador con sus piezas. El D13 y el D14 por pagar, con la misma
--    fórmula de la v2, valen ahora lo provisionado el mes del pago.
-- 4) acct_termination_target v2: cada décimo sale de su provisión por lo
--    provisionado (en este RUC, en nóminas cerradas) en los meses que paga
--    la liquidación (meta.from / meta.to de sus líneas, de
--    termination_compute), y las vacaciones por lo que la persona provisionó
--    menos lo que gozó desde su ingreso; la diferencia con lo pagado es
--    gasto (5.2.04, 5.2.05, 5.2.07). Lo de antes del sistema, lo de otro RUC
--    y lo que RRHH declaró pagado por fuera lo ajusta el contador.
--
-- En la base del dueño y en producción no hay nóminas (payroll_runs = 0;
-- producción se vació el 27-oct): ningún rol calculado con la v1 queda por
-- leer con la v2. Un rol de la v1 del mes del pago de un acumulado no trae
-- su liquidación: la guarda de acct_payroll_target v3 lo rechaza («revisa
-- G12») en vez de armar un asiento equivocado.
--
-- Idempotente (create or replace; la función que cambia de forma, con drop
-- if exists antes) y no destructiva: no cambia ninguna fila.
-- =====================================================================

-- 1) G12 v2: el rol con el gasto del mes.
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
  'G12 v2 (D68; F-278, F-279): el rol de una persona en una nómina. Escribe el gasto del mes: las vacaciones gozadas que salen de la provisión (vacation_taken) y, el mes del pago de un décimo acumulado, lo pagado menos lo provisionado (d13_settlement, d14_settlement); employer_cost = lo ganado − lo gozado + décimos + fondos + lo patronal. Interna.';

-- 2) El gasto del mes de un rol, leído del rol.
drop function if exists public.payroll_slip_month_costs(uuid);
create or replace function public.payroll_slip_month_costs(p_slip uuid)
returns table (d13 numeric, d14 numeric, reserve_fund numeric, vacation_taken numeric)
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_s record;
begin
  -- D68: G12 escribe el gasto del mes en el rol (en el rol, provisionado
  -- o, el mes del pago, la liquidación); aquí solo se suma.
  select coalesce(sum(l.amount) filter (where l.concept in ('d13_monthly', 'd13_provision', 'd13_settlement')), 0) as x13,
         coalesce(sum(l.amount) filter (where l.concept in ('d14_monthly', 'd14_provision', 'd14_settlement')), 0) as x14,
         coalesce(sum(l.amount) filter (where l.concept in ('reserve_fund_monthly', 'reserve_fund_iess')), 0) as xfr,
         coalesce(sum(l.amount) filter (where l.concept = 'vacation_taken'), 0) as xvt
    into v_s
    from public.payroll_slips s
    left join public.payroll_lines l on l.slip_id = s.id
   where s.id = p_slip
   group by s.id;
  if not found then
    return;
  end if;
  d13 := v_s.x13;
  d14 := v_s.x14;
  reserve_fund := v_s.xfr;
  vacation_taken := v_s.xvt;
  return next;
end $$;
revoke all on function public.payroll_slip_month_costs(uuid) from public, anon, authenticated;
comment on function public.payroll_slip_month_costs(uuid) is
  'D54 y D68 (F-298, F-278, F-279): el gasto del mes del décimo tercero, del décimo cuarto y de los fondos de reserva de un rol, y las vacaciones gozadas que salen de la provisión. Lee el rol: la regla vive en G12 (payroll_calculate_slip v2). La usan acct_payroll_target y payroll_run_export. Interna.';

-- 3) La nómina cerrada en los libros (G16b), con las vacaciones gozadas
--    contra su provisión. v3 = v2 (20261029210000) con la cuarta cifra de
--    payroll_slip_month_costs, la guarda del costo por sus piezas y las dos
--    líneas de las vacaciones; lo demás, igual.
create or replace function public.acct_payroll_target(p_id text)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_run    public.payroll_runs%rowtype;
  v_entity uuid := public.try_uuid(split_part(p_id, ':', 2));
  v_date   date;
  v_s      record;
  v_d13    numeric;
  v_d14    numeric;
  v_fr     numeric;
  v_vt     numeric;
  v_rest   numeric;
  v_check  numeric;
  v_slips  int := 0;
  v_cost   numeric := 0;
  v_lines  jsonb := '[]'::jsonb;
  v_warn   jsonb := '[]'::jsonb;
  v_prior  boolean := false;
begin
  select * into v_run from public.payroll_runs
   where id = public.try_uuid(split_part(p_id, ':', 1)) and tenant_id = public.current_tenant_id();
  if v_run.id is null or v_entity is null then
    return null;
  end if;
  v_date := (v_run.period + interval '1 month')::date - 1;
  if v_run.status = 'closed' then
    for v_s in
      select s.id, s.branch_id, s.gross, s.net, s.employer_cost,
             coalesce(sum(l.amount) filter (where l.concept = 'iess_employer'), 0) as iess_e,
             coalesce(sum(l.amount) filter (where l.concept = 'iece'), 0) as iece,
             coalesce(sum(l.amount) filter (where l.concept = 'secap'), 0) as secap,
             coalesce(sum(l.amount) filter (where l.concept = 'vacation_provision'), 0) as vac,
             coalesce(sum(l.amount) filter (where l.concept = 'reserve_fund_monthly'), 0) as rf_m,
             coalesce(sum(l.amount) filter (where l.concept = 'reserve_fund_iess'), 0) as rf_iess,
             coalesce(sum(l.amount) filter (where l.concept = 'd13_monthly'), 0) as d13_m,
             coalesce(sum(l.amount) filter (where l.concept = 'd13_provision'), 0) as d13_prov,
             coalesce(sum(l.amount) filter (where l.concept = 'd13_accumulated'), 0) as d13_acc,
             coalesce(sum(l.amount) filter (where l.concept = 'd14_monthly'), 0) as d14_m,
             coalesce(sum(l.amount) filter (where l.concept = 'd14_provision'), 0) as d14_prov,
             coalesce(sum(l.amount) filter (where l.concept = 'd14_accumulated'), 0) as d14_acc,
             coalesce(sum(l.amount) filter (where l.concept = 'decimos_prior'), 0) as prior,
             coalesce(sum(l.amount) filter (where l.concept = 'iess_personal'), 0) as iess_p,
             coalesce(sum(l.amount) filter (where l.concept = 'income_tax'), 0) as ir,
             coalesce(sum(l.amount) filter (where l.concept = 'advance'), 0) as adv,
             coalesce(sum(l.amount) filter (where l.concept = 'discount'), 0) as disc,
             coalesce(sum(l.amount) filter (where l.concept = 'fine'), 0) as fine,
             coalesce(sum(l.amount) filter (where l.concept = 'shortfall'), 0) as short
        from public.payroll_slips s
        left join public.payroll_lines l on l.slip_id = s.id
       where s.run_id = v_run.id
         and coalesce(public.try_uuid(s.snapshot->>'legal_entity_id'),
                      (select b.legal_entity_id from public.branches b where b.id = s.branch_id)) = v_entity
       group by s.id, s.branch_id, s.gross, s.net, s.employer_cost
    loop
      v_slips := v_slips + 1;
      v_cost := v_cost + v_s.employer_cost;
      -- El gasto del mes del décimo tercero, del décimo cuarto, de los fondos
      -- y las vacaciones gozadas: los escribe G12 en el rol (D68) y los lee
      -- payroll_slip_month_costs (D54), que usa también el rol general.
      select mc.d13, mc.d14, mc.reserve_fund, mc.vacation_taken into strict v_d13, v_d14, v_fr, v_vt
        from public.payroll_slip_month_costs(v_s.id) mc;
      -- El costo del empleador de G12 es la suma de sus piezas: lo ganado sin
      -- lo gozado, lo patronal y el gasto del mes de los décimos y los fondos.
      -- Si no, G12 cambió (o el rol es de antes de D68 y le falta su
      -- liquidación): el asiento no se arma.
      v_rest := v_s.employer_cost - (v_s.gross - v_vt) - (v_s.iess_e + v_s.iece + v_s.secap + v_s.vac) - v_d13 - v_fr;
      if v_rest <> v_d14 or v_vt < 0 or v_vt > v_s.gross then
        raise exception 'La nómina de % no cuadra con su costo del empleador en un rol: revisa G12 antes de pasarla a los libros.',
          to_char(v_run.period, 'MM/YYYY') using errcode = 'P0001';
      end if;
      v_check := (v_s.gross + v_s.iess_e + v_s.iece + v_s.secap + v_d13 + v_d14 + v_fr + v_s.vac)
               - (v_s.net + v_s.iess_p + v_s.iess_e + v_s.iece + v_s.secap + v_s.rf_iess + v_s.ir + v_s.adv
                  + v_s.disc + v_s.fine + v_s.short + v_s.vac)
               + (v_s.d13_m + v_s.d13_acc - v_d13 + v_s.prior) + (v_s.d14_m + v_s.d14_acc - v_d14);
      if v_check <> 0 then
        raise exception 'La nómina de % no cuadra en un rol (diferencia %): revisa G12 antes de pasarla a los libros.',
          to_char(v_run.period, 'MM/YYYY'), v_check using errcode = 'P0001';
      end if;
      -- D68 (F-279): lo gozado sale de la provisión de vacaciones (2.1.11) y
      -- no de Sueldos; la provisión del mes entra igual (una línea neta).
      v_lines := v_lines || jsonb_build_array(
        jsonb_build_object('key', 'payroll_salaries', 'branch_id', v_s.branch_id, 'amt', v_s.gross - v_vt),
        jsonb_build_object('key', 'payroll_employer_iess', 'branch_id', v_s.branch_id, 'amt', v_s.iess_e),
        jsonb_build_object('key', 'payroll_iece_secap', 'branch_id', v_s.branch_id, 'amt', v_s.iece + v_s.secap),
        jsonb_build_object('key', 'payroll_d13', 'branch_id', v_s.branch_id, 'amt', v_d13),
        jsonb_build_object('key', 'payroll_d14', 'branch_id', v_s.branch_id, 'amt', v_d14),
        jsonb_build_object('key', 'payroll_reserve_fund', 'branch_id', v_s.branch_id, 'amt', v_fr),
        jsonb_build_object('key', 'payroll_vacation', 'branch_id', v_s.branch_id, 'amt', v_s.vac),
        jsonb_build_object('key', 'salaries_payable', 'branch_id', v_s.branch_id, 'amt', -v_s.net),
        jsonb_build_object('key', 'iess_payable', 'branch_id', v_s.branch_id,
                           'amt', -(v_s.iess_p + v_s.iess_e + v_s.iece + v_s.secap + v_s.rf_iess)),
        jsonb_build_object('key', 'ir_withholding_payable', 'branch_id', v_s.branch_id, 'amt', -v_s.ir),
        jsonb_build_object('key', 'employee_advances', 'branch_id', v_s.branch_id, 'amt', -v_s.adv),
        jsonb_build_object('key', 'payroll_other_payable', 'branch_id', v_s.branch_id, 'amt', -v_s.disc),
        jsonb_build_object('key', 'other_income_fines', 'branch_id', v_s.branch_id, 'amt', -v_s.fine),
        jsonb_build_object('key', 'cash_shortage', 'branch_id', v_s.branch_id, 'amt', -v_s.short),
        jsonb_build_object('key', 'vacation_provision', 'branch_id', v_s.branch_id, 'amt', v_vt - v_s.vac),
        -- El mes del pago, lo pagado menos su gasto del mes = lo provisionado
        -- en el periodo (D68): la provisión vuelve a cero.
        jsonb_build_object('key', 'd13_payable', 'branch_id', v_s.branch_id,
                           'amt', v_s.d13_m + v_s.d13_acc - v_d13 + v_s.prior),
        jsonb_build_object('key', 'd14_payable', 'branch_id', v_s.branch_id, 'amt', v_s.d14_m + v_s.d14_acc - v_d14));
      if v_s.prior > 0 and not v_prior then
        v_prior := true;
        v_warn := v_warn || to_jsonb(
          'Incluye décimos de meses previos al sistema: van contra la provisión del décimo tercero; el contador decide si corresponden al décimo cuarto o al gasto.'::text);
      end if;
    end loop;
  end if;
  return jsonb_build_object('entity', v_entity, 'branch', null, 'family', 'payroll', 'group', 'payroll:' || v_run.id,
    'memo', format('Nómina de %s', to_char(v_run.period, 'MM/YYYY')), 'date', v_date, 'change_date', null,
    'lines', (select coalesce(jsonb_agg(x), '[]'::jsonb) from jsonb_array_elements(v_lines) x
               where (x->>'amt')::numeric <> 0),
    'state', jsonb_build_object('period', to_char(v_run.period, 'YYYY-MM'), 'slips', v_slips, 'employer_cost', v_cost,
                                'warnings', v_warn));
end $$;
revoke all on function public.acct_payroll_target(text) from public, anon, authenticated;
comment on function public.acct_payroll_target(text) is
  'G16b v3 (D68; F-278, F-279): el asiento de una nómina cerrada de un RUC. Lo gozado sale de la provisión de vacaciones y no de Sueldos; el mes del pago de un décimo acumulado, su provisión baja por lo provisionado. El gasto es el costo del empleador. Interna.';

-- 4) La liquidación de una salida en los libros: cada provisión por lo que
--    la persona provisionó y la diferencia al gasto. v2 = v1
--    (20261013120000) con las tres provisiones y su gasto; lo demás, igual.
create or replace function public.acct_termination_target(p_id uuid)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_t        public.employee_terminations%rowtype;
  v_entity   uuid;
  v_branch   uuid;
  v_sum      record;
  v_hired    date;
  v_f13      date;
  v_t13      date;
  v_f14      date;
  v_t14      date;
  v_prov13   numeric := 0;
  v_prov14   numeric := 0;
  v_prov_vac numeric := 0;
  v_lines    jsonb := '[]'::jsonb;
begin
  select * into v_t from public.employee_terminations where id = p_id and tenant_id = public.current_tenant_id();
  if not found then
    return null;
  end if;
  v_branch := public.employee_branch_on(v_t.employee_id, v_t.terminated_on);
  v_entity := coalesce(public.try_uuid(v_t.snapshot->>'legal_entity_id'),
                       public.employee_entity_on(v_t.employee_id, v_t.terminated_on));
  if v_t.status in ('approved', 'paid') then
    select coalesce(sum(amount) filter (where concept in ('d13_previous', 'd13_proportional')), 0) as d13,
           coalesce(sum(amount) filter (where concept in ('d14_previous', 'd14_proportional')), 0) as d14,
           coalesce(sum(amount) filter (where concept in ('vacation_unused', 'vacation_proportional')), 0) as vac,
           coalesce(sum(amount) filter (where concept in ('desahucio', 'dismissal_indemnity',
                                                          'ineffective_dismissal_indemnity', 'disability_indemnity',
                                                          'vacation_art74_surcharge')), 0) as sev,
           coalesce(sum(amount) filter (where side = 'income' and concept not in (
             'd13_previous', 'd13_proportional', 'd14_previous', 'd14_proportional', 'vacation_unused',
             'vacation_proportional', 'desahucio', 'dismissal_indemnity', 'ineffective_dismissal_indemnity',
             'disability_indemnity', 'vacation_art74_surcharge')), 0) as other,
           coalesce(sum(amount) filter (where side = 'deduction'), 0) as disc
      into v_sum
      from public.employee_termination_lines where termination_id = p_id;
    if v_sum.d13 + v_sum.d14 + v_sum.vac + v_sum.sev + v_sum.other - v_sum.disc <> v_t.net then
      raise exception 'La liquidación del % no cuadra con su neto: revísala en RRHH antes de pasarla a los libros.',
        to_char(v_t.terminated_on, 'DD/MM/YYYY') using errcode = 'P0001';
    end if;
    -- D68 (F-278): cada décimo sale de su provisión por lo que se provisionó
    -- en los meses que paga esta liquidación (el «desde» y el «hasta» que
    -- termination_compute deja en sus líneas); lo que RRHH declaró pagado por
    -- fuera no está en esas fechas y lo salda el contador. Sin fechas (una
    -- línea escrita a mano), todo lo pagado es gasto.
    select min(public.try_date(meta->>'from')), max(public.try_date(meta->>'to')) into v_f13, v_t13
      from public.employee_termination_lines
     where termination_id = p_id and concept in ('d13_previous', 'd13_proportional');
    select min(public.try_date(meta->>'from')), max(public.try_date(meta->>'to')) into v_f14, v_t14
      from public.employee_termination_lines
     where termination_id = p_id and concept in ('d14_previous', 'd14_proportional');
    -- D68 (F-279): las vacaciones, por lo que la persona provisionó desde su
    -- ingreso menos lo que gozó (vacation_taken): al salir no le queda
    -- provisión. Las vacaciones de un año se gozan casi siempre en el
    -- siguiente, así que no sirven las fechas de la línea.
    v_hired := coalesce(public.try_date(v_t.snapshot->>'hired_on'),
                        (select e.hired_on from public.employees e where e.id = v_t.employee_id));
    -- Solo lo de las nóminas cerradas de este RUC (lo que está en sus libros).
    select coalesce(sum(l.amount) filter (where l.concept = 'd13_provision'
                                            and r.period between date_trunc('month', v_f13)::date
                                                             and date_trunc('month', v_t13)::date), 0),
           coalesce(sum(l.amount) filter (where l.concept = 'd14_provision'
                                            and r.period between date_trunc('month', v_f14)::date
                                                             and date_trunc('month', v_t14)::date), 0),
           coalesce(sum(case l.concept when 'vacation_provision' then l.amount else -l.amount end)
                      filter (where l.concept in ('vacation_provision', 'vacation_taken')
                                and r.period >= date_trunc('month', v_hired)::date), 0)
      into v_prov13, v_prov14, v_prov_vac
      from public.payroll_slips s
      join public.payroll_runs r on r.id = s.run_id
      join public.payroll_lines l on l.slip_id = s.id
     where s.employee_id = v_t.employee_id and r.status = 'closed' and r.period <= v_t.terminated_on
       and coalesce(public.try_uuid(s.snapshot->>'legal_entity_id'),
                    (select b.legal_entity_id from public.branches b where b.id = s.branch_id)) = v_entity;
    v_lines := jsonb_build_array(
      jsonb_build_object('key', 'd13_payable', 'branch_id', v_branch, 'amt', v_prov13),
      jsonb_build_object('key', 'payroll_d13', 'branch_id', v_branch, 'amt', v_sum.d13 - v_prov13),
      jsonb_build_object('key', 'd14_payable', 'branch_id', v_branch, 'amt', v_prov14),
      jsonb_build_object('key', 'payroll_d14', 'branch_id', v_branch, 'amt', v_sum.d14 - v_prov14),
      jsonb_build_object('key', 'vacation_provision', 'branch_id', v_branch, 'amt', v_prov_vac),
      jsonb_build_object('key', 'payroll_vacation', 'branch_id', v_branch, 'amt', v_sum.vac - v_prov_vac),
      jsonb_build_object('key', 'severance_expense', 'branch_id', v_branch, 'amt', v_sum.sev),
      jsonb_build_object('key', 'payroll_salaries', 'branch_id', v_branch, 'amt', v_sum.other),
      jsonb_build_object('key', 'payroll_other_payable', 'branch_id', v_branch, 'amt', -v_sum.disc),
      jsonb_build_object('key', 'salaries_payable', 'branch_id', v_branch, 'amt', -v_t.net));
  end if;
  return jsonb_build_object('entity', v_entity, 'branch', v_branch, 'family', 'payroll', 'group', 'termination:' || p_id,
    'memo', 'Liquidación de una salida del {date}', 'date', v_t.terminated_on, 'change_date', null,
    'lines', (select coalesce(jsonb_agg(x), '[]'::jsonb) from jsonb_array_elements(v_lines) x
               where (x->>'amt')::numeric <> 0),
    'state', jsonb_build_object('terminated_on', v_t.terminated_on, 'cause', v_t.cause, 'net', v_t.net,
                                'warnings', to_jsonb(array[
                                  'Los décimos salen de su provisión por lo provisionado en los meses que paga esta liquidación y las vacaciones por lo que la persona provisionó menos lo que gozó; la diferencia con lo pagado es gasto (D68). Lo de antes del sistema, lo de otro RUC y lo pagado por fuera lo ajusta el contador.'])));
end $$;
revoke all on function public.acct_termination_target(uuid) from public, anon, authenticated;
comment on function public.acct_termination_target(uuid) is
  'G16b v2 (D68; F-278, F-279): el asiento de una liquidación aprobada o pagada. Cada décimo sale de su provisión por lo provisionado en los meses que paga (meta.from/to de sus líneas) y las vacaciones por lo provisionado menos lo gozado desde el ingreso, en las nóminas cerradas de su RUC; la diferencia con lo pagado es gasto. Interna.';
