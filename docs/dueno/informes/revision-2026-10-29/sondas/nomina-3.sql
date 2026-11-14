-- =====================================================================
-- Sonda nomina-3 · revisión del 29-oct, lente «Nómina (RRHH)»
--
-- El flujo completo de una nómina sintética por las RPC del panel, con
-- personas del personal simuladas: RRHH crea y calcula (create_payroll_run)
-- → RRHH revisa → RRHH no puede aprobar → Contabilidad no puede aprobar con
-- el aviso legal del IR sin confirmar (el que hoy está pendiente en esta
-- base) → se confirma por RRHH y por contabilidad → un dato cambiado vuelve
-- vieja la nómina → se devuelve, se recalcula y se revisa → Contabilidad
-- aprueba → Contabilidad cierra (septiembre de 2026, mes terminado) → la
-- nómina cerrada no cambia → su asiento cuadra con el costo del empleador →
-- la persona ve su rol en Mi ficha y otra no.
--
-- Dos personas «PRUEBA …»: N-2 con todo mensual y N-2b con décimos
-- acumulados y fondos al IESS. Las fichas de la base quedan fuera del mes
-- dentro de la transacción (como verificar-rrhh.sql §4e), para que la nómina
-- tenga solo a las dos de la prueba. Los módulos se encienden dentro de la
-- transacción. Nada se muestra de la base.
--
-- Se corre SOLO con:
--   node ../herramientas-claude/sonda-rollback.mjs docs/dueno/informes/revision-2026-10-29/sondas/nomina-3.sql
-- =====================================================================

create temp table paso (ord serial, paso text, esperado text, obtenido text);

create or replace function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
declare v_factor uuid; v_session uuid;
begin
  select f.id into v_factor from auth.mfa_factors f where f.user_id = p_uid and f.status = 'verified' limit 1;
  if v_factor is null then
    v_factor := gen_random_uuid();
    insert into auth.mfa_factors (id, user_id, friendly_name, factor_type, status, created_at, updated_at)
    values (v_factor, p_uid, 'PRUEBA ' || v_factor, 'totp', 'verified', now() - interval '48 hours', now());
  end if;
  select s.id into v_session from auth.sessions s where s.user_id = p_uid and s.factor_id = v_factor limit 1;
  if v_session is null then
    v_session := gen_random_uuid();
    insert into auth.sessions (id, user_id, created_at, updated_at, factor_id, aal)
    values (v_session, p_uid, now(), now(), v_factor, 'aal2');
  end if;
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2',
    'session_id', v_session,
    'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', floor(extract(epoch from now()))),
                            json_build_object('method', 'password', 'timestamp', floor(extract(epoch from now())))))::text,
    true);
end $$;

-- Una persona del personal con un rol del sistema y el acuerdo de
-- confidencialidad (como verificar-contabilidad.sql).
create or replace function pg_temp.mk_member(p_system_key text, p_ced text)
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'prueba-nomina-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (tenant_id, user_id, full_name, cedula, email, status, must_change_password)
  values (public.current_tenant_id(), v_id, 'PRUEBA ' || p_system_key, p_ced, 'prueba-nomina-' || v_id || '@ci.test',
          'active', false);
  insert into public.staff_roles (user_id, role_id)
  values (v_id, (select id from public.roles where system_key = p_system_key limit 1));
  insert into public.confidentiality_agreements (tenant_id, user_id, version)
  values (public.current_tenant_id(), v_id, (select value #>> '{}' from public.app_settings where key = 'confidentiality_version'));
  return v_id;
end $$;

create or replace function pg_temp.mk(p_last text, p_id text, p_hired date, p_salary numeric)
returns uuid language plpgsql as $$
declare v uuid;
begin
  insert into public.employees (branch_id, first_names, last_names, id_number, birth_date, hired_on)
  values ((select id from public.branches where is_default limit 1), 'PRUEBA', p_last, p_id, date '1995-01-01', p_hired)
  returning id into v;
  insert into public.employee_payroll (employee_id, base_salary, hours_per_week) values (v, p_salary, 40);
  return v;
end $$;

create or replace function pg_temp.p(p_paso text, p_esperado text, p_obtenido text) returns void language sql as $$
  insert into paso (paso, esperado, obtenido) values (p_paso, p_esperado, p_obtenido);
$$;

update public.module_switches set enabled = true where key in ('module_rrhh', 'module_contabilidad');
-- Las fichas de la base fuera de septiembre de 2026 (dentro de la transacción).
update public.employees set status = 'terminated', terminated_on = hired_on;

do $$
declare
  v_hr     uuid := pg_temp.mk_member('hr', '9911100301');
  v_acc    uuid := pg_temp.mk_member('accounting', '9911100302');
  v_worker uuid := gen_random_uuid();
  v_e1     uuid := pg_temp.mk('N2 Flujo mensual', '9911100311', date '2024-01-01', 482);
  v_e2     uuid := pg_temp.mk('N2 Flujo acumulado', '9911100312', date '2024-01-01', 482);
  v_entity uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_run    uuid;
  v_r      jsonb;
  v_t      jsonb;
  v_n      jsonb;
  v_err    text;
  v_cost   numeric;
begin
  update public.employee_payroll set d13_mode = 'accumulated', d14_mode = 'accumulated',
         reserve_fund_mode = 'accumulated', decimos_request_on = date '2024-01-10' where employee_id = v_e2;
  insert into auth.users (id, email) values (v_worker, 'prueba-nomina-' || v_worker || '@ci.test');
  update public.employees set user_id = v_worker where id = v_e1;

  -- 1) RRHH crea y calcula septiembre.
  perform pg_temp.as_user(v_hr);
  v_r := public.create_payroll_run(jsonb_build_object('period', '2026-09'));
  v_run := (v_r->>'id')::uuid;
  perform pg_temp.p('1 RRHH crea y calcula 2026-09', 'ok, 2 roles', concat_ws(' ', v_r->>'ok', v_r->>'slips', 'roles', v_r->>'message'));
  perform pg_temp.p('1b parámetros guardados en la nómina', '>= 37 claves',
    (select count(*)::text || ' claves' from jsonb_object_keys((select params from public.payroll_runs where id = v_run))));
  perform pg_temp.p('1c costo del empleador de los dos roles', '1362.26',
    (select sum(employer_cost)::text from public.payroll_slips where run_id = v_run));

  -- 2) RRHH revisa; RRHH no aprueba.
  v_r := public.advance_payroll_run(jsonb_build_object('run_id', v_run, 'action', 'review'));
  perform pg_temp.p('2 RRHH revisa', 'ok', coalesce(v_r->>'ok', '') || ' ' || coalesce(v_r->>'message', ''));
  v_r := public.advance_payroll_run(jsonb_build_object('run_id', v_run, 'action', 'approve'));
  perform pg_temp.p('2b RRHH intenta aprobar', 'forbidden', concat_ws(' · ', v_r->>'error', v_r->>'message'));

  -- 3) Contabilidad no aprueba con el aviso legal sin confirmar.
  perform pg_temp.as_user(v_acc);
  perform pg_temp.p('3 avisos legales pendientes del mes', '>= 1 (tabla del IR 2026)',
    (select string_agg(n->>'key', ', ') from jsonb_array_elements(public.payroll_pending_notices(v_run)) n));
  v_r := public.advance_payroll_run(jsonb_build_object('run_id', v_run, 'action', 'approve'));
  perform pg_temp.p('3b Contabilidad aprueba con el aviso sin confirmar', 'invalid_state', concat_ws(' · ', v_r->>'error', v_r->>'message'));

  -- 4) Se confirman por RRHH y por contabilidad (R8).
  for v_n in select n from jsonb_array_elements(public.payroll_pending_notices(v_run)) n loop
    perform pg_temp.as_user(v_hr);
    v_r := public.confirm_legal_notice(jsonb_build_object('notice_id', v_n->>'id', 'as', 'hr'));
    perform pg_temp.p('4 RRHH confirma ' || (v_n->>'key'), 'ok', v_r->>'ok');
    v_r := public.confirm_legal_notice(jsonb_build_object('notice_id', v_n->>'id', 'as', 'accounting'));
    perform pg_temp.p('4b RRHH intenta confirmar por contabilidad', 'forbidden', v_r->>'error');
    perform pg_temp.as_user(v_acc);
    v_r := public.confirm_legal_notice(jsonb_build_object('notice_id', v_n->>'id', 'as', 'accounting'));
    perform pg_temp.p('4c Contabilidad confirma ' || (v_n->>'key'), 'ok', v_r->>'ok');
  end loop;

  -- 5) Un dato que cambia después de revisar vuelve vieja la nómina.
  update public.employee_payroll set ir_personal_expenses = 100 where employee_id = v_e1;
  perform pg_temp.as_user(v_acc);
  v_r := public.advance_payroll_run(jsonb_build_object('run_id', v_run, 'action', 'approve'));
  perform pg_temp.p('5 aprobar con un dato cambiado', 'invalid_state (recalcular)', concat_ws(' · ', v_r->>'error', v_r->>'message'));
  v_r := public.advance_payroll_run(jsonb_build_object('run_id', v_run, 'action', 'return', 'reason', 'PRUEBA dato cambiado'));
  perform pg_temp.p('5b Contabilidad la devuelve con motivo', 'ok', v_r->>'ok');
  perform pg_temp.as_user(v_hr);
  v_r := public.calculate_payroll(jsonb_build_object('run_id', v_run));
  perform pg_temp.p('5c RRHH recalcula', 'ok', v_r->>'ok');
  v_r := public.advance_payroll_run(jsonb_build_object('run_id', v_run, 'action', 'review'));
  perform pg_temp.p('5d RRHH revisa otra vez', 'ok', v_r->>'ok');

  -- 6) Contabilidad aprueba y cierra.
  perform pg_temp.as_user(v_acc);
  v_r := public.advance_payroll_run(jsonb_build_object('run_id', v_run, 'action', 'approve'));
  perform pg_temp.p('6 Contabilidad aprueba', 'ok', coalesce(v_r->>'ok', '') || ' ' || coalesce(v_r->>'message', ''));
  v_r := public.advance_payroll_run(jsonb_build_object('run_id', v_run, 'action', 'close'));
  perform pg_temp.p('6b Contabilidad cierra (el mes ya terminó)', 'ok', coalesce(v_r->>'ok', '') || ' ' || coalesce(v_r->>'message', ''));
  perform pg_temp.p('6c estado y quiénes', 'closed · revisó RRHH · aprobó y cerró contabilidad',
    (select status || ' · ' || (reviewed_by = v_hr)::text || ' · ' || (approved_by = v_acc)::text || ' · ' || (closed_by = v_acc)::text
       from public.payroll_runs where id = v_run));

  -- 7) Cerrada no cambia, ni como postgres.
  perform set_config('request.jwt.claims', '', true);
  begin
    update public.payroll_slips set net = net + 1 where run_id = v_run;
    v_err := 'cambió';
  exception when others then v_err := sqlerrm;
  end;
  perform pg_temp.p('7 cambiar un rol de la nómina cerrada (postgres)', 'rechazado', v_err);
  begin
    update public.payroll_runs set status = 'draft' where id = v_run;
    v_err := 'cambió';
  exception when others then v_err := sqlerrm;
  end;
  perform pg_temp.p('7b reabrir la nómina cerrada (postgres)', 'rechazado', v_err);

  -- 8) El asiento: cuadra con el costo del empleador.
  select sum(employer_cost) into v_cost from public.payroll_slips where run_id = v_run;
  v_t := public.acct_payroll_target(v_run::text || ':' || v_entity::text);
  perform pg_temp.p('8 debe del asiento = costo del empleador', v_cost::text,
    (select sum((l->>'amt')::numeric)::text from jsonb_array_elements(v_t->'lines') l where (l->>'amt')::numeric > 0));
  perform pg_temp.p('8b haber del asiento', v_cost::text,
    (select (-sum((l->>'amt')::numeric))::text from jsonb_array_elements(v_t->'lines') l where (l->>'amt')::numeric < 0));
  perform pg_temp.p('8c líneas por rol (D +, H −)',
    'payroll_salaries 964.00, payroll_employer_iess 107.48, payroll_iece_secap 9.64, payroll_d13 80.34, payroll_d14 80.34, payroll_reserve_fund 80.30, payroll_vacation 40.16, salaries_payable -993.39, iess_payable -248.37, vacation_provision -40.16, d13_payable -40.17, d14_payable -40.17',
    (select string_agg(k || ' ' || a::text, ', ' order by o) from (
       select l->>'key' as k, sum((l->>'amt')::numeric) as a, min(o) as o
         from jsonb_array_elements(v_t->'lines') with ordinality x(l, o) group by 1) g));
  perform pg_temp.p('8d fecha del asiento', '2026-09-30', v_t->>'date');
  v_r := public.acct_sync_one('payroll_run', v_run::text || ':' || v_entity::text);
  perform pg_temp.p('8e pasa a los libros (borrador)', 'synced', v_r->>'result');
  perform pg_temp.p('8f el borrador: fecha, debe y haber (septiembre está cerrado en esta base)', '1362.26 = 1362.26',
    (select e.entry_date::text || ' · ' || e.status || ' · ' || sum(jl.debit)::text || ' = ' || sum(jl.credit)::text
       from public.journal_source_postings sp join public.journal_entries e on e.id = sp.entry_id
       join public.journal_lines jl on jl.entry_id = e.id
      where sp.source_type = 'payroll_run' and sp.source_id = v_run::text || ':' || v_entity::text
      group by e.entry_date, e.status));
  perform pg_temp.p('8g cuentas del borrador',
    '5.2.01…5.2.07 al debe; 2.1.07, 2.1.08, 2.1.09, 2.1.10, 2.1.11 al haber',
    (select string_agg(a.code || case when jl.debit > 0 then ' D ' || jl.debit else ' H ' || jl.credit end, ', ' order by jl.line_no)
       from public.journal_source_postings sp join public.journal_lines jl on jl.entry_id = sp.entry_id
       join public.ledger_accounts a on a.id = jl.account_id
      where sp.source_type = 'payroll_run' and sp.source_id = v_run::text || ':' || v_entity::text));

  -- 9) Mi ficha: la persona ve su rol cerrado; otra, nada.
  perform pg_temp.as_user(v_worker);
  v_r := public.my_payslips();
  perform pg_temp.p('9 la persona ve su rol (Mi ficha)', '1 rol, neto 556.94',
    jsonb_array_length(v_r->'payslips')::text || ' rol, neto ' || coalesce(v_r->'payslips'->0->>'net', '-'));
  perform pg_temp.as_user(v_hr);
  v_r := public.my_payslips();
  perform pg_temp.p('9b otra persona (RRHH) en su Mi ficha', '0 roles', jsonb_array_length(v_r->'payslips')::text || ' roles');
  perform set_config('request.jwt.claims', '', true);
end $$;

select ord, paso, esperado, obtenido from paso order by ord;
