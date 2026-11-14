-- =====================================================================
-- Lote 4 de los arreglos, frente p3 («Finanzas, Contabilidad y Activos:
-- cifras que cuadran y estados claros»), sobre la revisión visual del
-- 3-nov-2026. Solo cambia lo que se lee: ningún asiento ni monto guardado.
--
-- 1) D111: una sola proyección al cierre. El Resumen decía «Al ritmo actual
--    $165,00 · proyección al cierre» (lineal: lo vendido ÷ los días que van
--    × los del mes) y la pestaña Proyección «Proyección al cierre
--    $6.713,46» (por día de la semana, 8 semanas), con la misma etiqueta, y
--    la pista de Proyección decía que sustituía a la del Resumen. Desde D111
--    la meta del Resumen usa la de finance_projection, medida sin IVA como
--    la meta (D72). finance_projection v4 = v3 (20261027600000:240) más
--    actual_ex_vat (lo real del mes menos el IVA incluido, de
--    finance_vat_between, la regla de daily_points y finance_pnl) y
--    projected_ex_vat (eso más, por cada día que falta, el promedio sin IVA
--    de su día de la semana), y avg_ex_vat en cada día de by_weekday. Las
--    cifras con IVA (actual, projected, low, high, avg, sd) no cambian.
-- 2) Finanzas → Resultados: la depreciación de un mes cuyo periodo no se
--    cerró en Activos sale en 0 sin aviso (en la base del dueño, octubre de
--    2026 con siete bienes activos: el resultado va sin unos 750 dólares de
--    depreciación hasta que se cierre). finance_pnl v9 = v8
--    (20261029290000:420) más depreciation_pending por mes: el mes terminó,
--    Activos deprecia desde ese mes o antes, hay un bien que no es terreno
--    en uso y el periodo no está cerrado. Ninguna cifra cambia; la pantalla
--    lo dice.
--
-- Idempotente (create or replace) y no destructiva: no toca datos.
-- Reversible con las versiones anteriores citadas.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) La proyección del mes, también sin IVA.
-- ---------------------------------------------------------------------
create or replace function public.finance_projection(p_month date default null)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_weeks   constant int := 8;
  v_guard   jsonb := public.finance_guard();
  v_today   date := (now() at time zone 'America/Guayaquil')::date;
  v_m       date := date_trunc('month', coalesce(p_month, v_today))::date;
  v_m_end   date := (v_m + interval '1 month - 1 day')::date;
  v_cut     date;                      -- el último día con cifras reales
  v_actual  numeric;
  v_vat     numeric;
  v_by_dow  jsonb;
  v_rest    numeric := 0;
  v_rest_ex numeric := 0;
  v_sd      numeric := 0;
  v_days_left int;
begin
  if v_guard is not null then return v_guard; end if;
  v_cut := least(v_today, v_m_end);
  if v_cut < v_m then
    v_cut := v_m - 1;
  end if;
  -- F-210: sin el servicio (se debe al personal), como las ventas.
  select coalesce(round(sum(o.total - o.service_charge), 2), 0) into v_actual
    from public.orders o
   where o.status <> 'cancelada'
     and public.order_sale_at(o) >= (v_m::timestamp at time zone 'America/Guayaquil')
     and public.order_sale_at(o) <  ((v_cut + 1)::timestamp at time zone 'America/Guayaquil');
  -- D111: el IVA incluido en lo que va del mes (la regla de la factura,
  -- finance_vat_between, como daily_points y finance_pnl).
  select coalesce(round(sum(t.tax), 2), 0) into v_vat
    from public.finance_vat_between(v_m, v_cut) t;
  -- El patrón: cada día de las últimas 8 semanas antes del corte (con los días
  -- en 0); D111: también sin el IVA de cada día.
  with days as (
    select g::date as day from generate_series((v_cut - c_weeks * 7 + 1)::timestamp, v_cut::timestamp, interval '1 day') g
  ),
  vat as (
    select t.day, t.tax from public.finance_vat_between(v_cut - c_weeks * 7 + 1, v_cut) t
  ),
  daily as (
    select d.day, extract(dow from d.day)::int as dow,
           coalesce((select sum(o.total - o.service_charge) from public.orders o
                      where o.status <> 'cancelada'
                        and public.order_sale_at(o) >= (d.day::timestamp at time zone 'America/Guayaquil')
                        and public.order_sale_at(o) <  ((d.day + 1)::timestamp at time zone 'America/Guayaquil')), 0) as revenue,
           coalesce(v.tax, 0) as vat
      from days d
      left join vat v on v.day = d.day
  )
  select coalesce(jsonb_object_agg(x.dow, jsonb_build_object('avg', round(x.a, 2), 'sd', round(x.s, 2), 'n', x.n,
                                                             'avg_ex_vat', round(x.a_ex, 2))), '{}'::jsonb)
    into v_by_dow
    from (select dow, avg(revenue) as a, coalesce(stddev_samp(revenue), 0) as s, count(*) as n,
                 avg(revenue - vat) as a_ex
            from daily group by dow) x;
  v_days_left := greatest(v_m_end - v_cut, 0);
  select coalesce(sum((v_by_dow->(extract(dow from g)::int)::text->>'avg')::numeric), 0),
         coalesce(sum((v_by_dow->(extract(dow from g)::int)::text->>'sd')::numeric), 0),
         coalesce(sum((v_by_dow->(extract(dow from g)::int)::text->>'avg_ex_vat')::numeric), 0)
    into v_rest, v_sd, v_rest_ex
    from generate_series((v_cut + 1)::timestamp, v_m_end::timestamp, interval '1 day') g;
  return jsonb_build_object('ok', true, 'month', to_char(v_m, 'YYYY-MM'), 'cut', v_cut,
    'days_elapsed', greatest(v_cut - v_m + 1, 0), 'days_left', v_days_left,
    'actual', v_actual, 'projected', round(v_actual + v_rest, 2),
    'low', round(greatest(v_actual + v_rest - v_sd, v_actual), 2), 'high', round(v_actual + v_rest + v_sd, 2),
    'actual_ex_vat', round(v_actual - v_vat, 2), 'projected_ex_vat', round(v_actual - v_vat + v_rest_ex, 2),
    'by_weekday', v_by_dow, 'weeks', c_weeks);
end $$;
revoke all on function public.finance_projection(date) from public, anon;
grant execute on function public.finance_projection(date) to authenticated;
comment on function public.finance_projection(date) is
  'H35 (docs/38 §6): lo real del mes hasta el corte más, por cada día que falta, el promedio de su día de la semana en las 8 semanas anteriores, con una banda de una desviación; sin el 10 % de servicio (F-210). D111 (lote 4, p3): también sin IVA (actual_ex_vat, projected_ex_vat, avg_ex_vat), la que usa la meta del Resumen. El dueño o finance.view.';

-- ---------------------------------------------------------------------
-- 2) El estado de resultados de gestión avisa la depreciación sin cerrar.
-- ---------------------------------------------------------------------
create or replace function public.finance_pnl(p_from date, p_to date)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.finance_guard();
  v_err   text := public.finance_months_error(p_from, p_to);
  v_months jsonb;
begin
  if v_guard is not null then return v_guard; end if;
  if v_err is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', v_err);
  end if;
  with months as (
    select g::date as m_start, (g + interval '1 month - 1 day')::date as m_end
      from generate_series(date_trunc('month', p_from::timestamp), date_trunc('month', p_to::timestamp), interval '1 month') g
  ),
  per as (
    select m.m_start, m.m_end,
      m.m_start::timestamp at time zone 'America/Guayaquil' as tf,
      (m.m_end + 1)::timestamp at time zone 'America/Guayaquil' as tt
    from months m
  ),
  calc as (
    select p.m_start, p.m_end,
      (select coalesce(jsonb_object_agg(x.t, x.s), '{}'::jsonb) from (
         select o.order_type::text as t, round(sum(o.total - coalesce(o.delivery_fee, 0) - o.service_charge), 2) as s
           from public.orders o where o.status <> 'cancelada' and public.order_sale_at(o) >= p.tf and public.order_sale_at(o) < p.tt
          group by o.order_type) x) as by_channel,
      (select coalesce(round(sum(o.total - o.service_charge), 2), 0) from public.orders o
         where o.status <> 'cancelada' and public.order_sale_at(o) >= p.tf and public.order_sale_at(o) < p.tt) as gross,
      (select count(*) from public.orders o
         where o.status <> 'cancelada' and public.order_sale_at(o) >= p.tf and public.order_sale_at(o) < p.tt) as orders,
      (select coalesce(round(sum(o.delivery_fee), 2), 0) from public.orders o
         where o.status <> 'cancelada' and public.order_sale_at(o) >= p.tf and public.order_sale_at(o) < p.tt) as delivery_income,
      (select coalesce(round(sum(v.tax), 2), 0) from public.finance_vat_between(p.m_start, p.m_end) v) as vat,
      (select coalesce(round(-sum(m.total_cost), 2), 0) from public.inventory_movements m
         where m.kind in ('venta', 'devolucion') and m.at >= p.tf and m.at < p.tt) as cogs,
      (select coalesce(round(-sum(m.total_cost), 2), 0) from public.inventory_movements m
         where m.kind = 'merma' and m.at >= p.tf and m.at < p.tt) as waste,
      (select coalesce(round(-sum(m.total_cost), 2), 0) from public.inventory_movements m
         where m.kind = 'ajuste' and m.at >= p.tf and m.at < p.tt) as adjustments,
      -- P5: las cortesías, aparte (al costo de sus insumos).
      (select coalesce(round(-sum(m.total_cost), 2), 0) from public.inventory_movements m
         where m.kind = 'cortesia' and m.at >= p.tf and m.at < p.tt) as courtesies,
      (select coalesce(jsonb_agg(jsonb_build_object('name', x.name, 'amount', x.amt, 'category', x.category)
                                 order by x.amt desc), '[]'::jsonb) from (
         select e.name, e.category, public.expense_amount_between(e.id, p.m_start, p.m_end) as amt
           from public.expenses e where e.scope = 'restaurante') x where x.amt > 0) as expenses,
      (select coalesce(round(sum(public.expense_amount_between(e.id, p.m_start, p.m_end)), 2), 0)
         from public.expenses e where e.scope = 'restaurante') as expenses_total,
      (select coalesce(round(sum(pu.total), 2), 0) from public.purchases pu
         where pu.scope = 'restaurante' and pu.stock_applied is not true and pu.voided_at is null
           and pu.purchased_at >= p.tf and pu.purchased_at < p.tt) as purchases_expensed,
      (select coalesce(round(sum(d.driver_cost), 2), 0) from public.order_delivery d
         where d.dispatched_at >= p.tf and d.dispatched_at < p.tt) as delivery_cost,
      -- F-212: el costo del empleador de las nóminas aprobadas o cerradas del mes.
      (select coalesce(round(sum(s.employer_cost), 2), 0)
         from public.payroll_slips s join public.payroll_runs r on r.id = s.run_id
        where r.tenant_id = public.current_tenant_id() and r.status in ('approved', 'closed')
          and r.period = p.m_start) as payroll,
      -- D73 (F-283): las salidas y las utilidades que Contabilidad lleva a
      -- 5.2.08–5.2.10: el desahucio y las indemnizaciones de las liquidaciones
      -- aprobadas o pagadas, por la fecha de salida (la lista de conceptos de
      -- acct_termination_target), y la participación de utilidades y el
      -- salario digno aprobados o pagados, al 31-dic de su ejercicio
      -- (acct_profit_sharing_target). Los décimos y las vacaciones de una
      -- liquidación salen de sus provisiones, ya contadas en el costo del
      -- empleador de cada nómina: no se cuentan dos veces. Desde D68, lo que
      -- la provisión no cubre va en los libros a los roles payroll_d13,
      -- payroll_d14 y payroll_vacation y aquí no se resta, como el sueldo
      -- pendiente de D73: lo decide el contador (D84).
      (select coalesce(round(sum(l.amount), 2), 0)
         from public.employee_terminations t
         join public.employee_termination_lines l on l.termination_id = t.id
        where t.tenant_id = public.current_tenant_id() and t.status in ('approved', 'paid')
          and t.terminated_on between p.m_start and p.m_end
          and l.concept in ('desahucio', 'dismissal_indemnity', 'ineffective_dismissal_indemnity',
                            'disability_indemnity', 'vacation_art74_surcharge'))
      + (select coalesce(round(sum(r.participation_total + r.dignified_total), 2), 0)
           from public.profit_sharing_runs r
          where r.tenant_id = public.current_tenant_id() and r.status in ('approved', 'paid')
            and make_date(r.fiscal_year, 12, 31) between p.m_start and p.m_end) as settlements,
      -- F-212: la depreciación de Activos del mes. D69 (F-291): por el
      -- periodo de Activos en que se reconoció (period_id), como Contabilidad
      -- (acct_depreciation_target), y no por el mes programado: un mes cerrado
      -- no admite líneas tardías y la del mes pasado entra en el siguiente.
      (select coalesce(round(sum(l.book_amount), 2), 0) from public.asset_depreciation_lines l
         join public.depreciation_periods dp on dp.id = l.period_id
        where l.tenant_id = public.current_tenant_id() and dp.period = p.m_start) as depreciation,
      -- F-212: otros ingresos, los anticipos retenidos de las reservas.
      (select coalesce(round(sum(r.advance_retained), 2), 0) from public.reservations r
        where r.tenant_id = public.current_tenant_id() and r.advance_retained > 0
          and r.advance_retained_at >= p.tf and r.advance_retained_at < p.tt) as other_income,
      -- Lote 4 (p3): el mes ya terminó, Activos deprecia desde ese mes
      -- o antes, tiene un bien que no es terreno en uso ese mes y la
      -- depreciación del mes no está cerrada: `depreciation` todavía no la
      -- trae (va por el periodo cerrado, D69) y la pantalla lo avisa. No
      -- cambia ninguna cifra.
      (p.m_end < (now() at time zone 'America/Guayaquil')::date
        and exists (select 1 from public.asset_settings s
                     where s.tenant_id = public.current_tenant_id()
                       and s.start_period is not null and s.start_period <= p.m_start)
        and exists (select 1 from public.fixed_assets a
                      join public.asset_categories ac on ac.id = a.category_id
                     where a.tenant_id = public.current_tenant_id() and ac.fiscal_class <> 'land'
                       and a.available_for_use_on <= p.m_end
                       and (a.disposed_on is null or a.disposed_on >= p.m_start))
        and not exists (select 1 from public.depreciation_periods dp
                         where dp.tenant_id = public.current_tenant_id() and dp.period = p.m_start))
        as depreciation_pending
    from per p
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'month', to_char(c.m_start, 'YYYY-MM'),
           'orders', c.orders,
           'by_channel', c.by_channel,
           'gross_sales', c.gross,
           'delivery_income', c.delivery_income,
           'vat', c.vat,
           'net_sales', round(c.gross - c.vat, 2),
           'cogs', c.cogs,
           'gross_margin', round(c.gross - c.vat - c.cogs, 2),
           'gross_margin_pct', case when c.gross - c.vat > 0 then round((c.gross - c.vat - c.cogs) / (c.gross - c.vat) * 100, 1) else null end,
           'expenses', c.expenses,
           'expenses_total', c.expenses_total,
           'purchases_expensed', c.purchases_expensed,
           'waste', c.waste,
           'adjustments', c.adjustments,
           'courtesies', c.courtesies,
           'delivery_cost', c.delivery_cost,
           'payroll', c.payroll,
           'settlements', c.settlements,
           'depreciation', c.depreciation,
           'depreciation_pending', c.depreciation_pending,
           'operating_total', round(c.expenses_total + c.purchases_expensed + c.waste + c.adjustments + c.courtesies
                                    + c.delivery_cost + c.payroll + c.settlements + c.depreciation, 2),
           'operating_result', round(c.gross - c.vat - c.cogs - c.expenses_total - c.purchases_expensed - c.waste
                                     - c.adjustments - c.courtesies - c.delivery_cost - c.payroll - c.settlements
                                     - c.depreciation, 2),
           'other_income', c.other_income,
           'result', round(c.gross - c.vat - c.cogs - c.expenses_total - c.purchases_expensed - c.waste
                           - c.adjustments - c.courtesies - c.delivery_cost - c.payroll - c.settlements
                           - c.depreciation + c.other_income, 2)
         ) order by c.m_start), '[]'::jsonb)
    into v_months
    from calc c;
  return jsonb_build_object('ok', true, 'from', p_from, 'to', p_to, 'months', v_months);
end $$;
revoke all on function public.finance_pnl(date, date) from public, anon;
grant execute on function public.finance_pnl(date, date) to authenticated;
comment on function public.finance_pnl(date, date) is
  'H35 (docs/38 §2): el estado de resultados de gestión por mes, por la fecha de la venta y con lo no cobrado. F-212: la nómina (costo del empleador de las nóminas aprobadas o cerradas del mes), la depreciación y aparte los anticipos retenidos. D69 (F-291): la depreciación va por el periodo de Activos en que se reconoció (period_id), como Contabilidad. D73 (F-283): settlements, el desahucio y las indemnizaciones de las liquidaciones aprobadas o pagadas y la participación de utilidades y el salario digno aprobados o pagados (al 31-dic de su ejercicio). Lote 4 (p3): depreciation_pending, el mes terminó con bienes que deprecian y su periodo de Activos sin cerrar. El dueño o finance.view.';
