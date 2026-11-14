-- =====================================================================
-- F-296 (D67): el salario digno cuenta las utilidades del ejercicio anterior
-- pagadas en el año y se paga hasta el 31 de marzo (frente «La nómina como
-- dice la ley», 30-oct; el dueño, 29-oct: «todo como diga la ley»).
--
-- El Acuerdo MDT-2026-087 (leído entero) dice en su art. 5 e) que en el
-- ingreso del año cuenta «La participación de utilidades a personas
-- trabajadoras o extrabajadoras del ejercicio fiscal 2024 y pagadas en el
-- año 2025», y en su art. 7 que la compensación «deberá pagarse … hasta el
-- 31 de marzo de 2026». profit_sharing_compute sumaba las utilidades de la
-- misma corrida y solo existía el plazo de las utilidades (15 de abril).
--
-- 1) dignified_wage_payment_deadline («mes-día» del año siguiente al
--    ejercicio): "03-31", aprobado y provisional (lo fija el acuerdo de cada
--    año; solo se leyó el de 2026), con su aviso a RRHH y contabilidad de
--    cada negocio, como F-199.
-- 2) profit_sharing_param_keys v2: + esa clave (sus avisos se confirman
--    antes de aprobar unas utilidades).
-- 3) profit_sharing_inputs_fingerprint v2: + esa clave en la firma y las
--    corridas del ejercicio anterior del mismo RUC (pagarlas después de
--    calcular deja «vieja» la corrida).
-- 4) profit_sharing_compute v2: el ingreso de cada persona suma las
--    utilidades (share_total) de la corrida del ejercicio anterior del mismo
--    RUC pagada en el año (status 'paid' y paid_on en el año: la regla de
--    rdep_dataset) en vez de las de esta corrida; sd_components guarda cuánto
--    y de qué ejercicio. Si hay compensación, avisa cuando no consta ese pago
--    (el ingreso lo omite y la compensación sale mayor) y el plazo del 31 de
--    marzo; params guarda la versión del plazo. Los repartos, los residuos,
--    el tope y el prorrateo no cambian.
--
-- Idempotente (create or replace, on conflict, la versión solo si no existe)
-- y no destructiva: no cambia datos. Una corrida abierta calculada antes
-- pedirá recalcular (su huella cambia), como debe.
-- =====================================================================

-- 1) El plazo de la compensación.
insert into public.legal_parameters (key, label, value_kind, unit, affects)
values ('dignified_wage_payment_deadline',
        'Fecha límite del pago de la compensación del salario digno (mes-día del año siguiente al ejercicio)',
        'json', '', '{salario_digno,calendario}')
on conflict (key) do nothing;

do $$
declare v_id uuid;
begin
  if exists (select 1 from public.legal_parameter_versions
              where key = 'dignified_wage_payment_deadline' and scope = 'EC') then
    return;
  end if;
  insert into public.legal_parameter_versions (key, scope, value, applies_from, legal_basis, source_url,
                                               evidence_excerpt, justification, status, provisional, decision_note,
                                               approved_at)
  values ('dignified_wage_payment_deadline', 'EC', '"03-31"'::jsonb, date '2016-01-01',
          'Acuerdo MDT-2026-087, art. 7 (la compensación del salario digno 2025 se paga hasta el 31 de marzo de 2026); el acuerdo de cada año la confirma',
          'https://www.trabajo.gob.ec/wp-content/uploads/2026/04/2.3-Acuerdo-Ministerial-MDT-2026-087.pdf',
          'Acuerdo MDT-2026-087 (30-mar-2026), art. 7: «La compensación económica para alcanzar el salario digno deberá pagarse a las personas trabajadoras o extrabajadoras hasta el 31 de marzo de 2026.» Art. 5 e): en el ingreso mensual cuenta «La participación de utilidades a personas trabajadoras o extrabajadoras del ejercicio fiscal 2024 y pagadas en el año 2025».',
          'F-296 (D67): la compensación tiene su propio plazo, antes que el de las utilidades (15 de abril). Rige desde 2016 como las demás fechas de G13; solo se leyó el acuerdo de 2026 (salario digno 2025): la fecha de cada año la confirma su acuerdo, por eso es provisional.',
          'approved', true, 'F-296 (30-oct-2026): cargada por la migración 20261029255000; RRHH y contabilidad la confirman',
          now())
  returning id into v_id;
  insert into public.legal_param_notices (tenant_id, version_id)
  select t.id, v_id from public.tenants t
  on conflict do nothing;
end $$;

-- 2) Los valores legales de unas utilidades (su huella y sus avisos), con el
-- plazo de la compensación.
create or replace function public.profit_sharing_param_keys()
returns text[]
language sql immutable
set search_path = ''
as $$
  select array['profit_share_days_pct', 'profit_share_dependents_pct', 'dignified_wage', 'dignified_wage_cap_pct',
               'sbu', 'weekly_hours', 'dignified_wage_payment_deadline'];
$$;
revoke all on function public.profit_sharing_param_keys() from public, anon, authenticated;

-- 3) La huella de unas utilidades, con el plazo y las corridas del ejercicio
-- anterior del mismo RUC.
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
    -- D67 (F-296): las utilidades del ejercicio anterior del RUC (pagarlas
    -- cambia el ingreso del salario digno).
    (select count(*) || ':' || coalesce(string_agg(pr.id::text || pr.status || coalesce(pr.paid_on::text, ''),
                                                   ',' order by pr.id), '')
       from public.profit_sharing_runs pr
      where pr.legal_entity_id = r.legal_entity_id and pr.fiscal_year = r.fiscal_year - 1),
    public.legal_versions_signature(array['profit_share_days_pct', 'profit_share_dependents_pct', 'dignified_wage',
                                          'dignified_wage_cap_pct', 'sbu', 'weekly_hours', 'reserve_fund_pct',
                                          'reserve_fund_from_month', 'dignified_wage_payment_deadline'],
                                    make_date(r.fiscal_year, 1, 1), make_date(r.fiscal_year, 12, 31))))
    from public.profit_sharing_runs r where r.id = p_run;
$$;
revoke all on function public.profit_sharing_inputs_fingerprint(uuid) from public, anon, authenticated;

-- 4) El cálculo: el salario digno con las utilidades del ejercicio anterior
-- pagadas en el año, y sus avisos.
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
  v_prior     numeric;
  v_prior_year int;
begin
  select * into v_run from public.profit_sharing_runs where id = p_run for update;
  select * into v_le from public.legal_entities where id = v_run.legal_entity_id;
  v_books := public.entity_keeps_books(v_le.id, v_run.fiscal_year);
  v_from := make_date(v_run.fiscal_year, 1, 1);
  v_to := make_date(v_run.fiscal_year, 12, 31);
  -- D67 (F-296): el ejercicio cuyas utilidades, pagadas en este año, entran en
  -- el ingreso del salario digno (art. 5 e del Acuerdo MDT-2026-087).
  v_prior_year := v_run.fiscal_year - 1;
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
      -- D67 (F-296): las utilidades del ejercicio anterior que este RUC pagó en
      -- el año (la regla «pagado en el año» de rdep_dataset), no las de esta
      -- corrida.
      select coalesce(sum(pl.share_total), 0) into v_prior
        from public.profit_sharing_lines pl join public.profit_sharing_runs pr on pr.id = pl.run_id
       where pl.employee_id = v_r.employee_id and pr.legal_entity_id = v_run.legal_entity_id
         and pr.fiscal_year = v_prior_year and pr.status = 'paid' and pr.paid_on between v_from and v_to;
      v_income := round(v_earn + v_earn / c_year_months + v_sbu * v_units / c_year_months + v_fr + v_prior, 2);
      update public.profit_sharing_lines set
        sd_months = round(least(c_year_months, v_r.days_effective / c_month_days), 4),
        sd_target = v_target,
        sd_components = jsonb_build_object('earnings', v_earn, 'd13', round(v_earn / c_year_months, 2),
                          'd14', round(v_sbu * v_units / c_year_months, 2), 'reserve_fund', v_fr,
                          'profit_share', v_prior, 'profit_share_year', v_prior_year),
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
    -- D67 (F-296): si hay compensación, avisa si no consta el pago de las
    -- utilidades del ejercicio anterior (el ingreso las omite) y su plazo, que
    -- vence antes que el de las utilidades (dignified_wage_payment_deadline).
    if v_comp_sum > 0 then
      if not exists (select 1 from public.profit_sharing_runs pr
                      where pr.legal_entity_id = v_run.legal_entity_id and pr.fiscal_year = v_prior_year
                        and pr.status = 'paid' and pr.paid_on between v_from and v_to) then
        v_warn := v_warn || to_jsonb(format(
          'Salario digno: no consta un pago de utilidades de %s hecho en %s por este RUC; si se pagaron fuera del sistema, el ingreso de cada persona las omite y la compensación sale mayor (art. 5 e del Acuerdo MDT-2026-087).',
          v_prior_year, v_run.fiscal_year));
      end if;
      v_warn := v_warn || to_jsonb(format(
        'La compensación del salario digno se paga hasta el %s, antes que las utilidades (en 2026 lo fijó el art. 7 del Acuerdo MDT-2026-087; el acuerdo de cada año lo confirma).',
        to_char(public.legal_month_day('dignified_wage_payment_deadline', v_to, 'EC', v_run.fiscal_year + 1),
                'DD/MM/YYYY')));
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
      'dignified_wage_payment_deadline', public.legal_param_full('dignified_wage_payment_deadline', v_to),
      'sbu', public.legal_param_full('sbu', v_to)),
    notes = v_notes, warnings = v_warn,
    calculated_at = now(), calculated_by = auth.uid()
   where id = p_run;
  update public.profit_sharing_runs set inputs_fingerprint = public.profit_sharing_inputs_fingerprint(p_run)
   where id = p_run;
end $$;
revoke all on function public.profit_sharing_compute(uuid) from public, anon, authenticated;
