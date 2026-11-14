-- =====================================================================
-- D115 · El formulario 107 de quien sale, a los 30 días (frente «La nómina
-- confirmada con la ley», 4-nov-2026).
--
-- RLRTI art. 96, inciso 2 (edición de Ediciones Legales, última reforma
-- 5.º Supl. RO 305, 15-jun-2026; leído por las dos investigaciones del
-- 4-nov): «Cuando el trabajador deje de prestar servicios en relación de
-- dependencia en una fecha anterior al cierre del ejercicio económico, el
-- agente de retención entregará el respectivo comprobante dentro de los
-- treinta días siguientes a la terminación de la relación laboral». El
-- calendario de G14a solo tenía el 107 anual de enero (LRTI art. 50), así
-- que a quien sale en el año nadie le recordaba el suyo.
--
-- 1) sri_107_exit_days = 30 (RLRTI art. 96), parámetro nuevo; la cita de
--    sri_107_deadline pasa a la LRTI art. 50 (en enero), en su lugar y con
--    la anterior en decision_note (D65: sin versión nueva solo por la cita).
-- 2) compliance_kinds: 'sri_107_exit' (sri, de un evento, comprobante
--    opcional, sin declaración; después de pagar la liquidación).
-- 3) compliance_dates v3: la rama de los eventos suma la clase, con el día
--    de la salida más sri_107_exit_days, sin traslado (días calendario).
-- 4) compliance_employee_sync v2: la clase en las obligaciones de cada
--    salida (no en los traslados a otro RUC: eso lo pregunta preguntas.md).
--
-- Idempotente (on conflict, where not exists, create or replace, una cita
-- que compara con la sembrada) y no destructiva: las obligaciones nacen en
-- la próxima sincronización. El nombre del correo de recordatorio está en
-- la Edge Function compliance-reminders (text.ts), igual al del panel.
-- =====================================================================

-- 1) Los días y la cita del 107 anual.
insert into public.legal_parameters (key, label, value_kind, unit, affects)
values ('sri_107_exit_days', 'Días desde la salida para entregar el formulario 107 a quien sale en el año', 'number',
        'días', '{calendario,liquidacion}')
on conflict (key) do nothing;
insert into public.legal_parameter_versions (key, scope, value, applies_from, legal_basis, source_url, evidence_excerpt,
                                             status, provisional, justification, approved_at)
select 'sri_107_exit_days', 'EC', '30'::jsonb, date '2016-01-01',
       'RLRTI art. 96, inciso 2 (el comprobante de retención a quien sale antes del cierre del ejercicio)',
       'https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/fe699a5c-a49a-42e1-a71f-61d66e752ed8/Reglamento%20para%20la%20Aplicaci%C3%B3n%20de%20la%20Ley%20de%20R%C3%A9gimen%20Tributario%20Interno.pdf',
       'RLRTI art. 96: «Cuando el trabajador deje de prestar servicios en relación de dependencia en una fecha anterior al cierre del ejercicio económico, el agente de retención entregará el respectivo comprobante dentro de los treinta días siguientes a la terminación de la relación laboral. En el caso que el trabajador reinicie su actividad con otro empleador, aquel entregará el comprobante de retención a su nuevo empleador para que efectúe el cálculo de las retenciones a realizarse en lo que resta del año.»',
       'approved', false,
       'D115 (4-nov-2026): las dos investigaciones del 4-nov leen el mismo inciso (edición del SRI, última reforma 15-jul-2025, y de Ediciones Legales, 15-jun-2026). Días calendario, contados desde el día siguiente a la salida.',
       now()
 where not exists (select 1 from public.legal_parameter_versions where key = 'sri_107_exit_days');
update public.legal_parameter_versions
   set legal_basis = 'LRTI art. 50 (en relación de dependencia, el comprobante se entrega dentro del mes de enero de cada año por las rentas del año precedente)',
       source_url = coalesce(source_url, 'https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/12c884d5-c8d9-4171-becc-1513b990b87a/LEY_DE_REGIMEN_TRIBUTARIO_INTERNO_LRTI.pdf'),
       decision_note = left(coalesce(decision_note || ' · ', '')
                            || 'D115 (4-nov-2026): cita corregida; antes «RLRTI art. 96 (el formulario 107 se entrega durante enero)»', 500)
 where key = 'sri_107_deadline' and scope = 'EC' and applies_from = date '2016-01-01' and status = 'approved'
   and legal_basis = 'RLRTI art. 96 (el formulario 107 se entrega durante enero)';

-- 2) La clase en el catálogo.
insert into public.compliance_kinds (code, authority, recurrence, receipt, has_filing, legal_basis, sort_order) values
  ('sri_107_exit', 'sri', 'event', 'optional', false,
   'RLRTI art. 96, inciso 2 (el formulario 107 a quien sale antes del cierre del ejercicio, dentro de los treinta días siguientes a la salida)',
   87)
on conflict (code) do update set authority = excluded.authority, recurrence = excluded.recurrence,
  receipt = excluded.receipt, has_filing = excluded.has_filing, legal_basis = excluded.legal_basis,
  sort_order = excluded.sort_order;

-- 3) Las fechas de una obligación: el 107 de quien sale vence a los
--    sri_107_exit_days de la salida (D115).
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
                   'decimos_request_hire', 'liquidation_payment', 'sri_107_exit') then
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
    elsif p_kind = 'sri_107_exit' then
      -- D115 (RLRTI art. 96): el 107 de quien sale, «dentro de los treinta
      -- días siguientes a la terminación» (días calendario, sin traslado).
      v_param := 'sri_107_exit_days';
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
comment on function public.compliance_dates(text, uuid, text, date, text) is
  'G14a v3 (D115; antes D67): las fechas de una obligación del calendario. El 107 de quien sale (sri_107_exit) vence a los sri_107_exit_days de la salida (RLRTI art. 96), sin traslado. Interna.';

-- 4) Las obligaciones de una persona: el 107 de cada salida (D115).
create or replace function public.compliance_employee_sync(p_employee uuid)
returns void
language plpgsql security definer
set search_path = public
as $$
declare
  c_entry_kinds    constant text[] := array['iess_entry', 'mdt_worker_registration', 'decimos_request_hire'];
  -- D115 (RLRTI art. 96): y el 107 de quien sale, a los 30 días.
  c_exit_kinds     constant text[] := array['iess_exit', 'mdt_finiquito', 'liquidation_payment', 'sri_107_exit'];
  -- Un traslado a otro RUC: aviso de salida en uno, y de entrada y registro
  -- en el SUT en el otro (PROBABLE, pregunta 42 de docs/25 §8).
  c_transfer_in    constant text[] := array['iess_entry', 'mdt_worker_registration'];
  c_transfer_out   constant text[] := array['iess_exit'];
  v_start  date := public.compliance_start_on();
  v_e      public.employees%rowtype;
  v_p      public.employee_payroll%rowtype;
  v_kind   text;
  v_keep   text[] := '{}';
  v_ev     record;
  v_d      jsonb;
  v_done   date;
  v_hire   boolean;
  v_gone   uuid[];
begin
  if v_start is null then
    return;
  end if;
  select * into v_e from public.employees where id = p_employee;
  if v_e.id is null then
    return;
  end if;
  select * into v_p from public.employee_payroll where employee_id = p_employee;
  for v_ev in
    select x.what, x.on_date, x.transfer, x.termination_id,
           coalesce(x.entity, public.employee_entity_on(v_e.id, x.on_date)) as entity,
           t.cause, t.status as t_status, t.paid_on,
           public.holiday_scope(public.employee_branch_on(v_e.id, x.on_date)) as scope
      from (
        -- El ingreso vigente.
        select 'entry'::text as what, v_e.hired_on as on_date, false as transfer, null::uuid as termination_id,
               null::uuid as entity
        union all
        -- Cada salida que no se canceló (la vigente y las de contratos
        -- anteriores: reingresar no borra lo que se debe, fechas-2), con el RUC
        -- con que se liquidó, y el ingreso de cada contrato anterior.
        select 'exit', t.terminated_on, false, t.id, public.employee_entity_on(v_e.id, t.terminated_on)
          from public.employee_terminations t
         where t.employee_id = v_e.id and t.status <> 'cancelled'
        union all
        select 'entry', (t.snapshot->>'hired_on')::date, false, null, null
          from public.employee_terminations t
         where t.employee_id = v_e.id and t.status <> 'cancelled' and t.snapshot ? 'hired_on'
        union all
        -- Una salida en la ficha sin su liquidación registrada.
        select 'exit', v_e.terminated_on, false, null, null
         where v_e.terminated_on is not null
           and not exists (select 1 from public.employee_terminations t
                            where t.employee_id = v_e.id and t.status <> 'cancelled'
                              and t.terminated_on = v_e.terminated_on)
        union all
        -- Los traslados a otro RUC dentro de un contrato.
        select tr.what, tr.on_date, true, null, tr.entity
          from (select h.valid_until, h.legal_entity_id as from_entity,
                       coalesce(lead(h.legal_entity_id) over (order by h.valid_until),
                                (select b.legal_entity_id from public.branches b where b.id = v_e.branch_id))
                         as to_entity
                  from public.employee_branch_history h
                 where h.employee_id = v_e.id) s
         cross join lateral (values ('exit', s.valid_until, s.from_entity),
                                    ('entry', s.valid_until + 1, s.to_entity)) tr(what, on_date, entity)
         where s.from_entity <> s.to_entity
           and exists (select 1 from public.employee_contracts(v_e.id) c
                        where s.valid_until >= c.c_from and s.valid_until < c.c_to)
      ) x
      left join public.employee_terminations t on t.id = x.termination_id
     where x.on_date is not null
  loop
    continue when (select ruc from public.legal_entities where id = v_ev.entity) is null;
    v_hire := v_ev.what = 'entry' and not v_ev.transfer and v_ev.on_date = v_e.hired_on;
    foreach v_kind in array case when v_ev.transfer and v_ev.what = 'entry' then c_transfer_in
                                 when v_ev.transfer then c_transfer_out
                                 when v_ev.what = 'entry' then c_entry_kinds
                                 else c_exit_kinds end loop
      -- Quien entra pide los décimos acumulados solo en su ingreso vigente.
      continue when v_kind = 'decimos_request_hire' and not v_hire;
      -- Pagar o consignar, solo si hay una liquidación registrada.
      continue when v_kind = 'liquidation_payment' and v_ev.termination_id is null;
      v_d := public.compliance_dates(v_kind, v_ev.entity, null, v_ev.on_date, v_ev.scope);
      -- La misma regla de las periódicas: cuenta lo que vence desde el inicio
      -- del calendario, aunque el evento sea anterior (fechas-4).
      continue when (v_d->>'due_on')::date < v_start;
      v_d := v_d || jsonb_build_object('event', jsonb_strip_nulls(jsonb_build_object(
        'on', v_ev.on_date, 'cause', case when v_ev.transfer then 'transfer' else v_ev.cause end,
        'base_salary', case when v_hire then v_p.base_salary end,
        'hours_per_week', case when v_hire then v_p.hours_per_week end,
        'contract_type', case when v_hire then v_p.contract_type end)));
      perform public.compliance_upsert(v_kind, v_ev.entity, null, p_employee, v_d);
      v_keep := v_keep || (v_kind || '@' || v_ev.on_date || '@' || v_ev.entity);
      -- Lo que la ficha (del ingreso vigente) o la liquidación pagada ya
      -- dicen que se hizo nace hecho con esa fecha (fechas-7, decl-7).
      v_done := case
        when v_hire then case v_kind when 'iess_entry' then v_p.iess_affiliated_on
                                     when 'mdt_worker_registration' then v_p.mdt_registered_on
                                     else case when v_p.decimos_request_on >= v_e.hired_on
                                               then v_p.decimos_request_on end end
        when v_kind = 'liquidation_payment' and v_ev.t_status = 'paid' then v_ev.paid_on
      end;
      if v_done is not null then
        update public.compliance_obligations
           set status = 'done', done_on = v_done, status_at = now(), updated_at = now(),
               note = case when v_kind = 'liquidation_payment' then 'Liquidación pagada (RRHH → Personal → salida).'
                           else 'Registrado en la ficha del empleado.' end
         where employee_id = p_employee and kind = v_kind and period_start = v_ev.on_date
           and legal_entity_id = v_ev.entity and status = 'pending';
      end if;
    end loop;
  end loop;
  select coalesce(array_agg(o.id), '{}') into v_gone
    from public.compliance_obligations o
   where o.employee_id = p_employee and o.status = 'pending'
     and o.kind = any (c_entry_kinds || c_exit_kinds)
     and not ((o.kind || '@' || o.period_start || '@' || o.legal_entity_id) = any (v_keep));
  perform public.compliance_retire(v_gone,
    'El evento se canceló o cambió de fecha: tenía un comprobante, por eso no se borra.');
end $$;
revoke all on function public.compliance_employee_sync(uuid) from public, anon, authenticated;
comment on function public.compliance_employee_sync(uuid) is
  'G14a v2 (D115): las obligaciones de los eventos de una persona (ingreso, salida, traslado a otro RUC). Cada salida suma el formulario 107 de quien sale (sri_107_exit, RLRTI art. 96). Interna.';
