-- =====================================================================
-- F-296 (D67): el plazo de la compensación del salario digno, en el
-- calendario de obligaciones (frente «La nómina como dice la ley», 30-oct;
-- el dueño, 29-oct: «todo como diga la ley»).
--
-- El Acuerdo MDT-2026-087 manda pagar la compensación del salario digno
-- «hasta el 31 de marzo» (art. 7) y solo obliga a quien lleva contabilidad
-- (art. 2). 20261029255000 creó el parámetro dignified_wage_payment_deadline
-- («03-31», provisional) y el aviso en la corrida de utilidades; aquí entra
-- en el calendario de G14a como el pago de las utilidades: una obligación
-- anual del empleador para cada RUC que llevó contabilidad en el ejercicio y
-- tuvo personal en él, con la fecha del parámetro y sin traslado.
--
-- 1) compliance_kinds: 'dignified_wage_payment' (employer, annual,
--    comprobante opcional, sin declaración; antes del pago de las
--    utilidades, sort_order 145).
-- 2) compliance_dates v2: la rama del ejercicio anterior suma la clase, con
--    dignified_wage_payment_deadline y legal_month_day.
-- 3) compliance_sync v2: la clase en la lista anual, solo si el RUC llevaba
--    contabilidad en el ejercicio (la misma regla de las utilidades).
--
-- Idempotente (on conflict, create or replace) y no destructiva: las
-- obligaciones nacen en la próxima sincronización del calendario. El nombre
-- del correo de recordatorio está en la Edge Function compliance-reminders
-- (text.ts), igual al del panel.
-- =====================================================================

insert into public.compliance_kinds (code, authority, recurrence, receipt, has_filing, legal_basis, sort_order) values
  ('dignified_wage_payment', 'employer', 'annual', 'optional', false,
   'COPCI arts. 8 a 10; Acuerdo MDT-2026-087, arts. 2 y 7 (la compensación del salario digno se paga hasta el 31 de marzo; si lleva contabilidad)',
   145)
on conflict (code) do update set authority = excluded.authority, recurrence = excluded.recurrence,
  receipt = excluded.receipt, has_filing = excluded.has_filing, legal_basis = excluded.legal_basis,
  sort_order = excluded.sort_order;

-- Las fechas de una obligación: la compensación del salario digno vence el
-- año siguiente al ejercicio, con dignified_wage_payment_deadline (D67).
create or replace function public.compliance_dates(p_kind text, p_entity uuid, p_region text,
                                                   p_period_start date, p_scope text default null)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_semester_months constant int := 6;
  v_le      public.legal_entities%rowtype;
  v_special boolean;
  v_digit   int;
  v_escope  text;
  v_scope   text;
  v_start   date := p_period_start;
  v_end     date;
  v_on      date;
  v_year    int;
  v_opens   date;
  v_nominal date;
  v_due     date;
  v_shift   text := 'none';
  v_param   text;
  v_full    jsonb;
  v_window  daterange;
  v_rimpe   boolean;
  v_day     int;
  v_md      text;
  v_sparam  text;
  v_sfull   jsonb;
begin
  select * into v_le from public.legal_entities where id = p_entity;
  if v_le.id is null or v_le.ruc is null then
    return null;
  end if;
  v_digit := substr(v_le.ruc, 9, 1)::int;
  v_escope := public.entity_holiday_scope(p_entity);
  v_scope := coalesce(p_scope, v_escope);
  v_special := exists (select 1 from public.sri_issuer_settings s
                        where s.legal_entity_id = p_entity and s.special_taxpayer is not null);
  -- El régimen que regía al empezar el periodo (rige por ejercicio).
  v_rimpe := (public.legal_entity_tax_profile(p_entity, v_start)->>'regime') like 'rimpe%';

  -- v_on es el día en que se cumple la obligación (el siguiente al fin del
  -- periodo, o el 1 de enero del año en que vence): un calendario nuevo que
  -- rige desde enero ya cuenta para lo que vence en enero.
  if p_kind in ('payroll_payment', 'iess_contributions') then
    v_end := (v_start + interval '1 month' - interval '1 day')::date;
    v_on := v_end + 1;
    if p_kind = 'payroll_payment' then
      v_nominal := v_end;
    else
      v_param := 'iess_payment_day';
      v_nominal := (v_start + interval '1 month')::date
                   + (public.legal_num('iess_payment_day', v_on)::int - 1);
      v_sparam := 'iess_due_date_shift';
      v_shift := public.legal_choice(v_sparam, v_on, 'EC', array['none', 'next_business_day', 'same_month_or_back']);
    end if;
  elsif p_kind = 'sri_withholding' then
    v_end := (v_start + make_interval(months => case when v_rimpe then c_semester_months else 1 end) - interval '1 day')::date;
    v_on := v_end + 1;
    v_param := case when v_special then 'sri_special_taxpayer_due_day'
                    when v_le.domicile_region = 'insular' then 'sri_galapagos_due_day'
                    else 'sri_withholding_due_days' end;
    v_day := case when v_param = 'sri_withholding_due_days'
                  then public.legal_digit_value(v_param, v_on, v_digit)::int
                  else public.legal_num(v_param, v_on)::int end;
    v_nominal := (v_end + 1) + (v_day - 1);
    v_sparam := 'sri_due_date_shift';
    v_shift := public.legal_choice(v_sparam, v_on, 'EC', array['none', 'next_business_day', 'same_month_or_back']);
  elsif p_kind in ('sri_rdep', 'sri_107', 'profit_sharing_payment', 'mdt_profit_sharing_registration',
                   'dignified_wage_payment') then
    -- El ejercicio fiscal anterior: se cumple el año siguiente.
    v_start := make_date(extract(year from p_period_start)::int, 1, 1);
    v_end := make_date(extract(year from p_period_start)::int, 12, 31);
    v_year := extract(year from v_end)::int + 1;
    v_on := make_date(v_year, 1, 1);
    if p_kind = 'sri_rdep' then
      v_param := 'sri_rdep_due_dates';
      v_md := public.legal_digit_value(v_param, v_on, v_digit);
      if v_md !~ '^[0-9]{2}-[0-9]{2}$' then
        raise exception 'El parámetro legal % no tiene una fecha mes-día para el dígito %.', v_param, v_digit
          using errcode = 'P0001';
      end if;
      v_nominal := make_date(v_year, split_part(v_md, '-', 1)::int, split_part(v_md, '-', 2)::int);
      v_sparam := 'sri_due_date_shift';
      v_shift := public.legal_choice(v_sparam, v_on, 'EC', array['none', 'next_business_day', 'same_month_or_back']);
    elsif p_kind = 'sri_107' then
      v_param := 'sri_107_deadline';
      v_nominal := public.legal_month_day(v_param, v_on, 'EC', v_year);
      v_sparam := 'sri_due_date_shift';
      v_shift := public.legal_choice(v_sparam, v_on, 'EC', array['none', 'next_business_day', 'same_month_or_back']);
    elsif p_kind = 'profit_sharing_payment' then
      v_param := 'profit_sharing_payment_deadline';
      v_nominal := public.legal_month_day(v_param, v_on, 'EC', v_year);
    elsif p_kind = 'dignified_wage_payment' then
      -- D67 (F-296): la compensación del salario digno (MDT-2026-087, art. 7).
      v_param := 'dignified_wage_payment_deadline';
      v_nominal := public.legal_month_day(v_param, v_on, 'EC', v_year);
    else
      v_param := 'mdt_profit_sharing_registration_windows';
      v_window := public.compliance_window(v_param, v_on, 'EC', v_year, v_digit);
      v_opens := lower(v_window);
      v_nominal := upper(v_window) - 1;
    end if;
  elsif p_kind in ('sri_gp_collection', 'decimos_request') then
    -- El año en curso: se cumple al empezar.
    v_start := make_date(extract(year from p_period_start)::int, 1, 1);
    v_end := make_date(extract(year from p_period_start)::int, 12, 31);
    v_on := v_start;
    v_param := case p_kind when 'sri_gp_collection' then 'sri_gp_deadline' else 'decimos_request_deadline' end;
    v_nominal := public.legal_month_day(v_param, v_on, 'EC', extract(year from v_start)::int);
  elsif p_kind in ('d13_payment', 'mdt_d13_registration') then
    v_end := (v_start + interval '1 year' - interval '1 day')::date;
    -- El pago vence el mismo año; el registro, al año siguiente.
    v_on := case when p_kind = 'd13_payment' then v_end + 1
                 else make_date(extract(year from v_end)::int + 1, 1, 1) end;
    if p_kind = 'd13_payment' then
      v_param := 'd13_payment_deadline';
      v_nominal := public.legal_month_day(v_param, v_on, 'EC', extract(year from v_end)::int);
    else
      v_param := 'mdt_d13_registration_windows';
      v_window := public.compliance_window(v_param, v_on, 'EC', extract(year from v_end)::int + 1, v_digit);
      v_opens := lower(v_window);
      v_nominal := upper(v_window) - 1;
    end if;
  elsif p_kind in ('d14_payment', 'mdt_d14_registration') then
    v_end := (v_start + interval '1 year' - interval '1 day')::date;
    v_on := v_end + 1;
    if p_kind = 'd14_payment' then
      v_param := 'd14_payment_deadline';
      v_nominal := public.legal_month_day(v_param, v_on, 'EC-' || p_region, extract(year from v_end)::int);
    else
      v_param := 'mdt_d14_registration_windows';
      v_window := public.compliance_window(v_param, v_on, 'EC-' || p_region, extract(year from v_end)::int, v_digit);
      v_opens := lower(v_window);
      v_nominal := upper(v_window) - 1;
    end if;
  elsif p_kind in ('iess_entry', 'mdt_worker_registration', 'iess_exit', 'iess_salary_change', 'mdt_finiquito',
                   'decimos_request_hire', 'liquidation_payment') then
    -- Un evento: el periodo es el día del evento.
    v_end := v_start;
    v_on := v_start;
    if p_kind = 'decimos_request_hire' then
      -- Los días desde el ingreso (el mismo parámetro de G12 para validar
      -- el pedido), contados desde el día siguiente.
      v_param := 'decimos_request_days';
      v_nominal := v_start + public.legal_num(v_param, v_on)::int;
    elsif p_kind = 'iess_entry' then
      v_param := 'iess_entry_notice_days';
      v_nominal := v_start + (public.legal_num(v_param, v_on)::int - 1);
    elsif p_kind = 'mdt_worker_registration' then
      v_param := 'mdt_worker_registration_months';
      v_nominal := (v_start + make_interval(months => public.legal_num(v_param, v_on)::int))::date;
    elsif p_kind = 'mdt_finiquito' then
      v_param := 'finiquito_registration_days';
      v_nominal := v_start + public.legal_num(v_param, v_on)::int;
    elsif p_kind = 'liquidation_payment' then
      -- Pagarla directo o, si no se ubica a la persona, consignarla en
      -- línea (15 + 15 días; critic-5).
      v_param := 'liquidation_payment_days';
      v_nominal := v_start + public.legal_num(v_param, v_on)::int;
    else
      v_param := 'iess_novelty_business_days';
      v_nominal := public.add_business_days(v_start, public.legal_num(v_param, v_on)::int, v_scope);
    end if;
  else
    raise exception 'Obligación desconocida: %.', p_kind using errcode = 'P0001';
  end if;

  v_due := public.compliance_shift(v_nominal, v_shift, v_scope);
  v_full := public.legal_param_full(v_param, v_on,
              case when p_kind in ('d14_payment', 'mdt_d14_registration') then 'EC-' || p_region else 'EC' end);
  -- Si la fecha se movió con una regla de traslado provisional, la fecha
  -- también es provisional.
  if v_sparam is not null and v_due <> v_nominal then
    v_sfull := public.legal_param_full(v_sparam, v_on, 'EC');
  end if;
  return jsonb_build_object(
    'period_start', v_start, 'period_end', v_end, 'opens_on', v_opens,
    'nominal_due_on', v_nominal, 'due_on', v_due,
    'rule', jsonb_build_object(
      'param', v_param, 'param_version', v_full->'id',
      'provisional', coalesce((v_full->>'provisional')::boolean, false)
                     or coalesce((v_sfull->>'provisional')::boolean, false),
      'shift_param', case when v_sfull is not null then v_sparam end,
      'shift_param_version', v_sfull->'id',
      'digit', v_digit, 'shift', v_shift, 'shifted', v_due <> v_nominal,
      'scope', v_scope,
      'holidays_loaded', case when v_shift = 'none' and p_kind not in ('iess_exit', 'iess_salary_change') then true
                              else public.holidays_loaded(v_due, v_scope) end,
      'special', v_special and p_kind = 'sri_withholding',
      'galapagos', v_le.domicile_region = 'insular' and not v_special and p_kind = 'sri_withholding',
      'semiannual', v_rimpe and p_kind = 'sri_withholding'));
end $$;
revoke all on function public.compliance_dates(text, uuid, text, date, text) from public, anon, authenticated;

-- El calendario de cada RUC: la compensación del salario digno, como las
-- utilidades, solo si ese ejercicio llevaba contabilidad (D67).
create or replace function public.compliance_sync(p_from date, p_to date)
returns int
language plpgsql security definer
set search_path = public
as $$
declare
  c_lookback_months  constant int := 8;
  c_max_span_days    constant int := 800;
  -- Lo más que un evento tarda en vencer (el registro en el SUT: un mes) y
  -- un margen: los eventos de ese lapso se vuelven a calcular.
  c_event_lookback   constant int := 62;
  v_start   date := public.compliance_start_on();
  v_from    date;
  v_le      record;
  v_kind    text;
  v_region  text;
  v_m       date;
  v_y       int;
  v_d       jsonb;
  v_keep    jsonb := '[]'::jsonb;
  v_count   int := 0;
  v_d13     int;
  v_d14     int;
  v_emp     uuid;
  v_o       record;
  v_ent     uuid;
  v_gone    uuid[];
begin
  if v_start is null or p_from is null or p_to is null then
    return 0;
  end if;
  v_from := greatest(p_from, v_start);
  if p_to < v_from or p_to - v_from > c_max_span_days then
    return 0;
  end if;
  for v_le in select le.id from public.legal_entities le
               where le.tenant_id = public.current_tenant_id() and le.ruc is not null loop
    -- Mensuales (y el 103 semestral del RIMPE que regía en el periodo).
    v_m := (date_trunc('month', v_from) - make_interval(months => c_lookback_months))::date;
    while v_m <= p_to loop
      foreach v_kind in array array['payroll_payment', 'iess_contributions', 'sri_withholding'] loop
        continue when v_kind = 'sri_withholding'
                      and (public.legal_entity_tax_profile(v_le.id, v_m)->>'regime') like 'rimpe%'
                      and extract(month from v_m) not in (1, 7);
        v_d := public.compliance_dates(v_kind, v_le.id, null, v_m);
        continue when (v_d->>'due_on')::date not between v_from and p_to;
        continue when not public.entity_has_staff(v_le.id, (v_d->>'period_start')::date, (v_d->>'period_end')::date);
        perform public.compliance_upsert(v_kind, v_le.id, null, null, v_d);
        v_keep := v_keep || jsonb_build_object('k', v_kind, 'e', v_le.id, 'p', v_d->>'period_start', 'r', null);
      end loop;
      v_m := (v_m + interval '1 month')::date;
    end loop;
    -- Anuales: desde el año anterior al inicio (lo que se presenta en enero
    -- del primer año), nunca antes.
    for v_y in greatest(extract(year from v_from)::int - 2, extract(year from v_start)::int - 1)
               .. extract(year from p_to)::int + 1 loop
      foreach v_kind in array array['sri_rdep', 'sri_107', 'sri_gp_collection', 'decimos_request',
                                    'dignified_wage_payment', 'profit_sharing_payment',
                                    'mdt_profit_sharing_registration'] loop
        -- Las utilidades y la compensación del salario digno (D67), si ese
        -- ejercicio llevaba contabilidad.
        continue when v_kind in ('dignified_wage_payment', 'profit_sharing_payment',
                                 'mdt_profit_sharing_registration')
                      and not public.entity_keeps_books(v_le.id, v_y);
        v_d := public.compliance_dates(v_kind, v_le.id, null, make_date(v_y, 1, 1));
        continue when (v_d->>'due_on')::date not between v_from and p_to;
        -- Lo que vence al empezar el año (SRI-GP, pedido de décimos) pide
        -- personal ese día; lo demás, en el ejercicio (fechas-8).
        if v_kind in ('sri_gp_collection', 'decimos_request') then
          continue when not public.entity_has_staff(v_le.id, (v_d->>'due_on')::date, (v_d->>'due_on')::date);
        else
          continue when not public.entity_has_staff(v_le.id, (v_d->>'period_start')::date, (v_d->>'period_end')::date);
        end if;
        perform public.compliance_upsert(v_kind, v_le.id, null, null, v_d);
        v_keep := v_keep || jsonb_build_object('k', v_kind, 'e', v_le.id, 'p', v_d->>'period_start', 'r', null);
      end loop;
      -- Décimo tercero: de diciembre a noviembre (el mes de inicio es parámetro).
      v_d13 := public.legal_num('d13_period_start_month', make_date(v_y, 1, 1))::int;
      foreach v_kind in array array['d13_payment', 'mdt_d13_registration'] loop
        v_d := public.compliance_dates(v_kind, v_le.id, null, make_date(v_y - 1, v_d13, 1));
        continue when (v_d->>'due_on')::date not between v_from and p_to;
        continue when not public.entity_has_staff(v_le.id, (v_d->>'period_start')::date, (v_d->>'period_end')::date);
        -- El pago aparte, solo si alguien lo acumula.
        continue when v_kind = 'd13_payment'
                      and not public.entity_accumulates(v_le.id, 'd13', (v_d->>'period_start')::date,
                                                        (v_d->>'period_end')::date);
        perform public.compliance_upsert(v_kind, v_le.id, null, null, v_d);
        v_keep := v_keep || jsonb_build_object('k', v_kind, 'e', v_le.id, 'p', v_d->>'period_start', 'r', null);
      end loop;
      -- Décimo cuarto: por cada región con personal (también las que el RUC
      -- tuvo antes: la historia de sucursales).
      for v_region in select b.labor_region from public.branches b where b.legal_entity_id = v_le.id
                      union
                      select h.labor_region from public.employee_branch_history h
                       where h.legal_entity_id = v_le.id loop
        v_d14 := public.legal_num('d14_period_start_month', make_date(v_y, 1, 1), 'EC-' || v_region)::int;
        foreach v_kind in array array['d14_payment', 'mdt_d14_registration'] loop
          v_d := public.compliance_dates(v_kind, v_le.id, v_region, make_date(v_y - 1, v_d14, 1));
          continue when (v_d->>'due_on')::date not between v_from and p_to;
          continue when not public.entity_has_staff(v_le.id, (v_d->>'period_start')::date,
                                                    (v_d->>'period_end')::date, v_region);
          continue when v_kind = 'd14_payment'
                        and not public.entity_accumulates(v_le.id, 'd14', (v_d->>'period_start')::date,
                                                          (v_d->>'period_end')::date, v_region);
          perform public.compliance_upsert(v_kind, v_le.id, v_region, null, v_d);
          v_keep := v_keep || jsonb_build_object('k', v_kind, 'e', v_le.id, 'p', v_d->>'period_start', 'r', v_region);
        end loop;
      end loop;
    end loop;
    v_count := v_count + 1;
  end loop;

  select coalesce(array_agg(o.id), '{}') into v_gone
    from public.compliance_obligations o
   where o.tenant_id = public.current_tenant_id() and o.employee_id is null and o.status = 'pending'
     and o.due_on between v_from and p_to
     and not exists (select 1 from jsonb_array_elements(v_keep) k
                      where k->>'k' = o.kind and (k->>'e')::uuid = o.legal_entity_id
                        and (k->>'p')::date = o.period_start
                        and (k->>'r') is not distinct from o.region);
  perform public.compliance_retire(v_gone,
    'Ya no corresponde (sin personal en el periodo, o cambió la fecha de inicio): tenía un comprobante, por eso no se borra.');

  -- Los eventos de las personas de este lapso se vuelven a calcular: el RUC
  -- o la lista de feriados pudieron llegar después (fechas-3).
  for v_emp in
    select e.id from public.employees e
     where e.tenant_id = public.current_tenant_id()
       and (e.hired_on between v_from - c_event_lookback and p_to
            or e.terminated_on between v_from - c_event_lookback and p_to
            or exists (select 1 from public.employee_terminations t
                        where t.employee_id = e.id and t.status <> 'cancelled'
                          and t.terminated_on between v_from - c_event_lookback and p_to)
            -- Y quien cambió de sucursal en el lapso (hist-2).
            or exists (select 1 from public.employee_branch_history h
                        where h.employee_id = e.id and h.valid_until between v_from - c_event_lookback - 1 and p_to))
  loop
    perform public.compliance_employee_sync(v_emp);
  end loop;
  -- Y los avisos de cambio de sueldo: los pendientes, con sus fechas al
  -- día, y los que se retiraron al mover la fecha de inicio, si vuelven a
  -- vencer desde ella (seg-1).
  for v_o in
    select o.id, o.legal_entity_id, o.employee_id, o.period_start, o.event, o.status
      from public.compliance_obligations o
     where o.tenant_id = public.current_tenant_id() and o.kind = 'iess_salary_change'
       and (o.status = 'pending' or (o.status = 'not_applicable' and o.auto_retired))
       and o.due_on between v_from - c_event_lookback and p_to
  loop
    -- Salió antes de que rigiera el sueldo nuevo: no hay aviso (hist-10).
    if exists (select 1 from public.employees e where e.id = v_o.employee_id
                and e.terminated_on is not null and e.terminated_on <= v_o.period_start) then
      perform public.compliance_retire(array[v_o.id], 'Salió antes de que rigiera el sueldo nuevo.');
      continue;
    end if;
    v_ent := public.employee_entity_on(v_o.employee_id, v_o.period_start);
    v_d := public.compliance_dates('iess_salary_change', v_ent, null, v_o.period_start,
                                   public.holiday_scope(public.employee_branch_on(v_o.employee_id, v_o.period_start)));
    continue when v_d is null or (v_o.status <> 'pending' and (v_d->>'due_on')::date < v_start);
    -- Un traslado con fecha anterior lo pasa al RUC de ese día.
    if v_ent is distinct from v_o.legal_entity_id then
      perform public.compliance_retire(array[v_o.id], 'El aviso pasó al RUC de esa fecha (traslado).');
    end if;
    perform public.compliance_upsert('iess_salary_change', v_ent, null, v_o.employee_id,
                                     v_d || jsonb_build_object('event', v_o.event));
  end loop;
  return v_count;
end $$;
revoke all on function public.compliance_sync(date, date) from public, anon, authenticated;
