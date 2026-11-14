-- =====================================================================
-- Sonda nomina-2 · revisión del 29-oct, lente «Nómina (RRHH)»
--
-- N-4: la liquidación por despido intempestivo del caso de libro
-- (docs/25 §5.3 y docs/investigacion/gerencia/nomina-2026.md): ingreso el
-- 1-jul-2024, salida el 30-sep-2026, 482, décimos acumulados, Sierra, 15
-- días de vacaciones gozados en agosto de 2025. Total 2.470,25. Y las
-- otras causas del mismo caso (renuncia, ineficaz, discapacidad) y el
-- desahucio con la fracción proporcional. Persona sintética «PRUEBA …».
--
-- Se corre SOLO con:
--   node ../herramientas-claude/sonda-rollback.mjs docs/dueno/informes/revision-2026-10-29/sondas/nomina-2.sql
-- =====================================================================

create temp table res (ord serial, caso text, rubro text, esperado numeric, sistema numeric);

create or replace function pg_temp.tline(p_c jsonb, p_concept text)
returns numeric language sql as $$
  select coalesce(sum((l->>'amount')::numeric), 0) from jsonb_array_elements(p_c->'lines') l where l->>'concept' = p_concept;
$$;

create or replace function pg_temp.cmp(p_caso text, p_c jsonb, p_exp jsonb)
returns void language plpgsql as $$
declare r record;
begin
  for r in select e.key, (e.value #>> '{}')::numeric as val from jsonb_each(p_exp) e loop
    insert into res (caso, rubro, esperado, sistema)
    values (p_caso, r.key, r.val, case r.key when 'neto' then (p_c->>'net')::numeric
                                             when 'anios' then (p_c->'service'->>'years')::numeric
                                             when 'dias_360' then (p_c->'service'->>'days_360')::numeric
                                             else pg_temp.tline(p_c, r.key) end);
  end loop;
end $$;

do $$
declare v_e uuid; v_c jsonb; v_ver uuid;
begin
  insert into public.employees (branch_id, first_names, last_names, id_number, birth_date, hired_on)
  values ((select id from public.branches where is_default limit 1), 'PRUEBA', 'N4 Liquida', '9911100041',
          date '1990-01-01', date '2024-07-01')
  returning id into v_e;
  insert into public.employee_payroll (employee_id, base_salary, hours_per_week, d13_mode, d14_mode, decimos_request_on)
  values (v_e, 482, 40, 'accumulated', 'accumulated', date '2024-07-10');
  insert into public.employee_leaves (employee_id, kind, starts_on, ends_on, paid_by)
  values (v_e, 'vacaciones', date '2025-08-01', date '2025-08-15', 'empleador');

  v_c := public.termination_compute(v_e, date '2026-09-30', 'unjustified_dismissal', '{}'::jsonb);
  perform pg_temp.cmp('N-4 despido', v_c, '{"dias_360":810,"anios":2,"d13_proportional":401.67,
    "d14_proportional":80.33,"vacation_unused":241.00,"vacation_proportional":60.25,"dismissal_indemnity":1446.00,
    "desahucio":241.00,"neto":2470.25}');
  raise notice 'N-4 avisos: %', v_c->'warnings';
  raise notice 'N-4 notas: %', v_c->'notes';

  v_c := public.termination_compute(v_e, date '2026-09-30', 'resignation', '{"notice_on": "2026-09-10"}'::jsonb);
  perform pg_temp.cmp('N-4b renuncia', v_c, '{"desahucio":241.00,"dismissal_indemnity":0,"neto":1024.25}');
  v_c := public.termination_compute(v_e, date '2026-09-30', 'ineffective_dismissal', '{}'::jsonb);
  perform pg_temp.cmp('N-4c ineficaz', v_c, '{"ineffective_dismissal_indemnity":5784.00,"neto":8254.25}');
  insert into public.employee_sensitive (employee_id, disability, disability_pct) values (v_e, true, 40);
  v_c := public.termination_compute(v_e, date '2026-09-30', 'disability_dismissal', '{}'::jsonb);
  perform pg_temp.cmp('N-4d discapacidad', v_c, '{"disability_indemnity":8676.00,"neto":11146.25}');

  -- La fracción del desahucio como proporcional (pregunta 5 de docs/25 §8).
  select id into v_ver from public.legal_parameter_versions where key = 'desahucio_year_fraction' and scope = 'EC';
  update public.legal_parameter_versions set value = '"proportional"' where id = v_ver;
  v_c := public.termination_compute(v_e, date '2026-09-30', 'unjustified_dismissal', '{}'::jsonb);
  perform pg_temp.cmp('N-4e desahucio proporcional', v_c, '{"desahucio":271.13,"neto":2500.38}');
end $$;

select caso, rubro, esperado, sistema, case when esperado = sistema then 'ok' else 'DIFERENCIA' end as resultado
  from res order by ord;
