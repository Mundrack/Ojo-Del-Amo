-- =====================================================================
-- Sonda nomina-6 · revisión del 29-oct, lente «Nómina (RRHH)»
--
-- Las diferencias de parametros-2026.md contra el código:
--  P9/D4 · la rebaja × 100 canastas: ¿mira la enfermedad catastrófica de
--          una carga? (los boletines SRI 006 y 032 de 2026 dicen que sí);
--  P18/D1 · las suspensiones de jornada de 2026 (2-ene, 26-jun y 20-nov):
--          ¿son días especiales para el sistema?;
--  R3    · el feriado local de Quito (7-dic) con la sucursal de esta base;
--  P17/D2 · el salario digno: ¿qué utilidades cuenta en el ingreso?
-- Personas, RUC y sucursal sintéticos «PRUEBA …». Todo se deshace.
--
-- Se corre SOLO con:
--   node ../herramientas-claude/sonda-rollback.mjs docs/dueno/informes/revision-2026-10-29/sondas/nomina-6.sql
-- =====================================================================

create temp table paso (ord serial, paso text, esperado text, obtenido text);
create or replace function pg_temp.p(p_paso text, p_esperado text, p_obtenido text) returns void language sql as $$
  insert into paso (paso, esperado, obtenido) values (p_paso, p_esperado, p_obtenido);
$$;

-- P9/D4
do $$
declare v_e uuid; v_r jsonb; v_kid uuid;
begin
  perform pg_temp.p('P9 columnas de employee_dependents', 'sin campo de enfermedad catastrófica',
    (select string_agg(column_name, ', ' order by ordinal_position) from information_schema.columns
      where table_schema = 'public' and table_name = 'employee_dependents'));
  insert into public.employees (branch_id, first_names, last_names, id_number, birth_date, hired_on)
  values ((select id from public.branches where is_default limit 1), 'PRUEBA', 'P9 Cargas', '9911100601',
          date '1985-01-01', date '2020-01-01') returning id into v_e;
  insert into public.employee_payroll (employee_id, base_salary, hours_per_week) values (v_e, 3000, 40);
  insert into public.employee_dependents (employee_id, relationship, birth_date, disability)
  values (v_e, 'hijo', date '2016-05-01', false) returning id into v_kid;
  v_r := public.ir_personal_expense_rebate(v_e, 20000, date '2026-10-01', date '2026-10-31');
  perform pg_temp.p('P9a un hijo, 20.000 de gastos: 9 canastas → 18 % × 7.396,20', '1331.32 (9 canastas)',
    (v_r->>'rebate') || ' (' || (v_r->>'baskets') || ' canastas)');
  update public.employee_dependents set disability = true where id = v_kid;
  v_r := public.ir_personal_expense_rebate(v_e, 20000, date '2026-10-01', date '2026-10-31');
  perform pg_temp.p('P9b el hijo con discapacidad: 100 canastas → 18 % × 20.000', '3600.00 (100 canastas)',
    (v_r->>'rebate') || ' (' || (v_r->>'baskets') || ' canastas)');
  update public.employee_dependents set disability = false where id = v_kid;
  insert into public.employee_sensitive (employee_id, catastrophic_illness) values (v_e, true);
  v_r := public.ir_personal_expense_rebate(v_e, 20000, date '2026-10-01', date '2026-10-31');
  perform pg_temp.p('P9c la persona con enfermedad catastrófica: 100 canastas', '3600.00 (100 canastas)',
    (v_r->>'rebate') || ' (' || (v_r->>'baskets') || ' canastas)');
  perform pg_temp.p('P9d el hijo con enfermedad catastrófica', 'no se puede registrar: queda en 9 canastas (1331.32)',
    'employee_dependents no tiene la columna; ir_personal_expense_rebate solo mira d.disability');
end $$;

-- P18/D1 y R3
do $$
declare v_scope text := public.holiday_scope((select id from public.branches where is_default limit 1));
begin
  perform pg_temp.p('P18 ámbito de feriados de la sucursal principal', 'EC-sierra-quito (la ciudad es Quito)',
    v_scope || ' · ciudad: ' || coalesce((select city from public.branches where is_default limit 1), '-'));
  perform pg_temp.p('P18a ¿2-ene, 26-jun y 20-nov-2026 son días especiales?', 'sí (D.E. 249, 431 y 507)',
    public.is_holiday(date '2026-01-02', v_scope)::text || ', ' || public.is_holiday(date '2026-06-26', v_scope)::text
    || ', ' || public.is_holiday(date '2026-11-20', v_scope)::text);
  perform pg_temp.p('P18b 8 h trabajadas el viernes 20-nov-2026 (08:00–16:00)', 'extraordinarias (si el MDT aplica el 55.4)',
    public.classify_work_hours('2026-11-20 08:00-05', '2026-11-20 16:00-05', null, '{6,7}', v_scope)::text);
  perform pg_temp.p('P18c el mismo turno el 9-oct-2026 (feriado cargado)', 'extraordinarias 8',
    public.classify_work_hours('2026-10-09 08:00-05', '2026-10-09 16:00-05', null, '{6,7}', v_scope)::text);
  perform pg_temp.p('R3 el 7-dic-2026 (fundación de Quito) con la sucursal principal', 'feriado (Quito)',
    public.is_holiday(date '2026-12-07', v_scope)::text);
  perform pg_temp.p('R3b el 7-dic-2026 si la sucursal tuviera el cantón de Quito', 'feriado',
    public.is_holiday(date '2026-12-07', 'EC-sierra-quito')::text);
end $$;

-- P17/D2: un RUC y una sucursal de prueba con una sola persona; ejercicio
-- 2025, utilidad de 1.000 (15 % = 150).
do $$
declare v_le uuid; v_b uuid; v_e uuid; v_run uuid; v_l record;
begin
  insert into public.legal_entities (legal_name, ruc, keeps_books, regime)
  values ('PRUEBA RUC utilidades', '9911100600001', true, 'general') returning id into v_le;
  insert into public.branches (legal_entity_id, name, labor_region, status)
  values (v_le, 'PRUEBA sucursal utilidades', 'sierra', 'active') returning id into v_b;
  insert into public.employees (branch_id, first_names, last_names, id_number, birth_date, hired_on)
  values (v_b, 'PRUEBA', 'P17 Utilidades', '9911100602', date '1990-01-01', date '2025-01-01') returning id into v_e;
  insert into public.employee_payroll (employee_id, base_salary, hours_per_week) values (v_e, 482, 40);
  insert into public.profit_sharing_runs (legal_entity_id, fiscal_year, profit_base, profit_source_note)
  values (v_le, 2025, 1000, 'PRUEBA utilidad 2025') returning id into v_run;
  perform public.profit_sharing_compute(v_run);
  select share_total, sd_components, sd_income, sd_target, sd_compensation into v_l
    from public.profit_sharing_lines where run_id = v_run and employee_id = v_e;
  perform pg_temp.p('P17a utilidades de la persona en la corrida 2025', '150.00', v_l.share_total::text);
  perform pg_temp.p('P17b utilidades que entran al ingreso del salario digno 2025',
    'las del ejercicio 2024 pagadas en 2025 (MDT-2026-087 art. 5 e): 0, no hubo',
    (v_l.sd_components->>'profit_share') || ' (las del mismo ejercicio 2025)');
  perform pg_temp.p('P17c ingreso / meta / compensación', 'compensación 0 con o sin D2 (SBU + décimos > 506,99)',
    v_l.sd_income::text || ' / ' || v_l.sd_target::text || ' / ' || v_l.sd_compensation::text);
end $$;

select ord, paso, esperado, obtenido from paso order by ord;
