-- =====================================================================
-- D54 (A9 del plan de arreglos del 29-oct; F-298 y N8): el rol general
-- para el contador, con el gasto del mes de los décimos en una sola regla.
--
-- 1) payroll_slip_month_costs(rol): el gasto del mes del décimo tercero, del
--    décimo cuarto y de los fondos de reserva de un rol, con la regla que
--    acct_payroll_target tenía adentro (G16b): el D13 del mes es el del rol
--    o el provisionado o, el mes en que se paga el acumulado, la doceava
--    parte de lo ganado; los fondos, los del rol más los del IESS; el D14, lo
--    que queda del costo del empleador. Hacía falta porque ese mes el rol
--    trae lo pagado (d13_accumulated) y no la provisión, y el costo del
--    empleador sí suma el D13 del mes: un rol general armado solo con las
--    líneas no cuadra, y calcularlo en el navegador duplicaría la regla (C2).
--    Interna (sin EXECUTE para la API).
-- 2) acct_payroll_target v2: la v1 con esas tres cifras tomadas de la nueva
--    función, y nada más; las dos comprobaciones contra G12 (el D14 que
--    escribió el rol y el cuadre de cada rol) siguen igual.
-- 3) payroll_run_export(p): el rol general de una nómina para descargarlo en
--    CSV. Con permiso de nómina (payroll_read_guard: payroll.review o
--    payroll.approve, con el módulo y el acuerdo de confidencialidad), un
--    motivo de 5 a 200 caracteres (las filas llevan las cédulas y los
--    sueldos de todos) que queda en la bitácora sin datos personales
--    (payroll.run.exported: el mes, el estado y cuántos roles). Se baja en
--    cualquier estado (el estado va en el archivo), salvo una nómina
--    «vieja» o sin roles. Devuelve cada rol como payroll_run_detail
--    (payroll_slip_json) más su month_costs.
--
-- Idempotente (create or replace) y no destructiva: no cambia datos.
-- =====================================================================

-- 1) El gasto del mes de los décimos y los fondos de un rol.
create or replace function public.payroll_slip_month_costs(p_slip uuid)
returns table (d13 numeric, d14 numeric, reserve_fund numeric)
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_year_months constant int := 12;
  v_s record;
begin
  select s.gross, s.employer_cost,
         coalesce(sum(l.amount) filter (where l.concept = 'iess_employer'), 0) as iess_e,
         coalesce(sum(l.amount) filter (where l.concept = 'iece'), 0) as iece,
         coalesce(sum(l.amount) filter (where l.concept = 'secap'), 0) as secap,
         coalesce(sum(l.amount) filter (where l.concept = 'vacation_provision'), 0) as vac,
         coalesce(sum(l.amount) filter (where l.concept = 'reserve_fund_monthly'), 0) as rf_m,
         coalesce(sum(l.amount) filter (where l.concept = 'reserve_fund_iess'), 0) as rf_iess,
         coalesce(sum(l.amount) filter (where l.concept = 'd13_monthly'), 0) as d13_m,
         coalesce(sum(l.amount) filter (where l.concept = 'd13_provision'), 0) as d13_prov
    into v_s
    from public.payroll_slips s
    left join public.payroll_lines l on l.slip_id = s.id
   where s.id = p_slip
   group by s.id, s.gross, s.employer_cost;
  if not found then
    return;
  end if;
  -- El décimo tercero del mes: el pagado o provisionado, o (el mes del pago
  -- del acumulado) la doceava parte de lo ganado, como en G12.
  d13 := case when v_s.d13_m > 0 then v_s.d13_m when v_s.d13_prov > 0 then v_s.d13_prov
              else round(v_s.gross / c_year_months, 2) end;
  reserve_fund := v_s.rf_m + v_s.rf_iess;
  -- El décimo cuarto del mes: lo que queda del costo del empleador (en G12,
  -- el costo es lo ganado más los décimos y los fondos del mes y lo patronal).
  d14 := v_s.employer_cost - v_s.gross - (v_s.iess_e + v_s.iece + v_s.secap + v_s.vac) - d13 - reserve_fund;
  return next;
end $$;
revoke all on function public.payroll_slip_month_costs(uuid) from public, anon, authenticated;
comment on function public.payroll_slip_month_costs(uuid) is
  'D54 (F-298): el gasto del mes del décimo tercero, del décimo cuarto y de los fondos de reserva de un rol; la regla vive solo aquí y la usan acct_payroll_target y payroll_run_export. Interna.';

-- 2) Una nómina cerrada (G12) de un RUC («<nómina>:<RUC>»), el último día del
-- mes, con líneas por sucursal. El gasto es el costo del empleador de cada
-- rol (employer_cost); lo que se debe va a sus pasivos. El décimo del mes
-- es gasto siempre: si se acumula, va a su provisión; si se paga el
-- acumulado, sale de la provisión lo ya provisionado. Cada rol tiene que
-- cuadrar al centavo: si no, G12 cambió y el asiento no se arma. D54: el
-- gasto del mes de los décimos y los fondos sale de payroll_slip_month_costs.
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
      -- El gasto del mes del décimo tercero, del décimo cuarto y de los
      -- fondos: la regla vive en payroll_slip_month_costs (D54), que usa
      -- también el rol general. Si G12 escribió el décimo cuarto (mensual o
      -- provisionado), tiene que ser ese mismo.
      select mc.d13, mc.d14, mc.reserve_fund into strict v_d13, v_d14, v_fr
        from public.payroll_slip_month_costs(v_s.id) mc;
      if (v_s.d14_m > 0 and v_d14 <> v_s.d14_m) or (v_s.d14_prov > 0 and v_d14 <> v_s.d14_prov) then
        raise exception 'La nómina de % no cuadra con su costo del empleador en un rol: revisa G12 antes de pasarla a los libros.',
          to_char(v_run.period, 'MM/YYYY') using errcode = 'P0001';
      end if;
      v_check := (v_s.gross + v_s.iess_e + v_s.iece + v_s.secap + v_d13 + v_d14 + v_fr + v_s.vac)
               - (v_s.net + v_s.iess_p + v_s.iess_e + v_s.iece + v_s.secap + v_s.rf_iess + v_s.ir + v_s.adv
                  + v_s.disc + v_s.fine + v_s.short + v_s.vac)
               + (v_s.d13_m + v_s.d13_acc - v_d13 + v_s.prior) + (v_s.d14_m + v_s.d14_acc - v_d14);
      if v_d14 < 0 or v_check <> 0 then
        raise exception 'La nómina de % no cuadra en un rol (diferencia %): revisa G12 antes de pasarla a los libros.',
          to_char(v_run.period, 'MM/YYYY'), v_check using errcode = 'P0001';
      end if;
      v_lines := v_lines || jsonb_build_array(
        jsonb_build_object('key', 'payroll_salaries', 'branch_id', v_s.branch_id, 'amt', v_s.gross),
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
        jsonb_build_object('key', 'vacation_provision', 'branch_id', v_s.branch_id, 'amt', -v_s.vac),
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

-- 3) El rol general de una nómina, para descargarlo (CSV) con motivo.
create or replace function public.payroll_run_export(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  -- Como el archivo de una declaración (compliance_filing_export): las filas
  -- llevan las cédulas y los sueldos de todos.
  c_reason_min constant int := 5;
  c_reason_max constant int := 200;
  v_guard  jsonb := public.payroll_read_guard();
  v_reason text := btrim(coalesce(p->>'reason', ''));
  v_run    public.payroll_runs%rowtype;
  v_slips  jsonb;
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_run from public.payroll_runs
   where id = public.try_uuid(p->>'run_id') and tenant_id = public.current_tenant_id();
  if v_run.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa nómina no existe.');
  end if;
  if char_length(v_reason) not between c_reason_min and c_reason_max then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Escribe para qué descargas el rol general (de 5 a 200 caracteres).');
  end if;
  -- «Vieja»: la misma condición que `stale` en payroll_run_detail. Una
  -- cerrada nunca lo está.
  if v_run.status <> 'closed' and v_run.calculated_at is not null
     and (v_run.inputs_fingerprint is distinct from public.payroll_inputs_fingerprint(v_run.id)
          or public.payroll_params_changed(v_run.id)) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Cambiaron datos o valores legales del mes después de calcular: recalcula la nómina antes de descargarla (si ya está revisada, devuélvela).');
  end if;
  select coalesce(jsonb_agg(public.payroll_slip_json(s.id)
                            || jsonb_build_object('month_costs',
                                 (select to_jsonb(mc) from public.payroll_slip_month_costs(s.id) mc))
                            order by s.snapshot->>'last_names', s.snapshot->>'first_names', s.id), '[]'::jsonb)
    into v_slips
    from public.payroll_slips s where s.run_id = v_run.id;
  if jsonb_array_length(v_slips) = 0 then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La nómina no tiene roles: calcúlala antes de descargarla.');
  end if;
  perform public.log_audit('payroll.run.exported', 'payroll_run', v_run.id::text,
    jsonb_build_object('period', v_run.period, 'status', v_run.status, 'reason', v_reason,
                       'slips', jsonb_array_length(v_slips)));
  return jsonb_build_object('ok', true,
    'run', jsonb_build_object('id', v_run.id, 'period', v_run.period, 'status', v_run.status,
                              'calculated_at', v_run.calculated_at),
    'generated_at', now(),
    'slips', v_slips);
end $$;
revoke all on function public.payroll_run_export(jsonb) from public, anon, authenticated;
grant execute on function public.payroll_run_export(jsonb) to authenticated;
comment on function public.payroll_run_export(jsonb) is
  'D54 (F-298): el rol general de una nómina para el contador (CSV). payroll.review o payroll.approve con el módulo y el acuerdo; motivo de 5 a 200 caracteres en la bitácora (payroll.run.exported, sin datos personales); no si está vieja o sin roles.';
