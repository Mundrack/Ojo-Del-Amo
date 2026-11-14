-- =====================================================================
-- Sonda excel-descargables-1 (lente «El Excel del contador y lo
-- descargable», E4a, 29-oct-2026). Datos sintéticos «PRUEBA …».
-- Se corre SOLO con:  node ../herramientas-claude/sonda-rollback.mjs <este archivo>
-- (abre una transacción y la deshace siempre).
--
-- Caso N-2 «solo SBU» con las funciones vigentes, en agosto de 2026 (el mes
-- de la fecha de corte del Excel del contador):
--   (1) los rubros que guarda payroll_calculate_slip;
--   (2) lo que devuelve payroll_run_detail a quien tiene permiso de nómina
--       (las claves de cada rol; del snapshot se quitan el nombre legal y el
--       RUC del empleador real antes de mostrar nada);
--   (3) el asiento que arma acct_payroll_target con la nómina cerrada, con
--       la cuenta de cada rol del plan sembrado;
--   (4) lo que ve el cuadre de la planilla del IESS y el 103 de ese mes;
--   (5) la misma persona con los décimos acumulados (septiembre de 2026).
-- =====================================================================

update public.module_switches set enabled = true where key in ('module_rrhh', 'module_contabilidad');

-- Ayudantes copiados de scripts/sql/verificar-rrhh.sql (solo viven aquí).
create or replace function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
declare
  v_factor  uuid;
  v_session uuid;
begin
  if exists (select 1 from auth.users where id = p_uid) then
    select f.id into v_factor from auth.mfa_factors f
     where f.user_id = p_uid and f.status = 'verified' order by f.created_at, f.id limit 1;
    if v_factor is null then
      v_factor := gen_random_uuid();
      insert into auth.mfa_factors (id, user_id, friendly_name, factor_type, status, created_at, updated_at)
      values (v_factor, p_uid, 'PRUEBA ' || v_factor, 'totp', 'verified', now() - interval '48 hours', now());
    end if;
    select s.id into v_session from auth.sessions s
     where s.user_id = p_uid and s.factor_id = v_factor and s.aal = 'aal2' limit 1;
    if v_session is null then
      v_session := gen_random_uuid();
      insert into auth.sessions (id, user_id, created_at, updated_at, factor_id, aal)
      values (v_session, p_uid, now(), now(), v_factor, 'aal2');
    end if;
  end if;
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2',
    'session_id', v_session,
    'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', floor(extract(epoch from now()))),
                            json_build_object('method', 'password', 'timestamp', floor(extract(epoch from now())))))::text,
    true);
end $$;

create or replace function pg_temp.mk_admin()
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'prueba-admin-' || v_id || '@sonda.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;

do $$
declare
  v_admin  uuid := pg_temp.mk_admin();
  v_branch uuid := (select id from public.branches where is_default limit 1);
  v_entity uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_emp    uuid;
  v_run    uuid;
begin
  insert into public.employees (branch_id, first_names, last_names, id_number, birth_date, hired_on)
  values (v_branch, 'PRUEBA', 'PRUEBA Solo SBU', '9900000951', date '1995-01-01', date '2024-01-01')
  returning id into v_emp;
  insert into public.employee_payroll (employee_id, base_salary, hours_per_week) values (v_emp, 482, 40);
  insert into public.payroll_runs (period) values (date '2026-08-01') returning id into v_run;
  perform public.payroll_calculate_slip(v_run, v_emp);
  perform set_config('sonda.run', v_run::text, true);
  perform set_config('sonda.emp', v_emp::text, true);
  perform set_config('sonda.admin', v_admin::text, true);
  perform set_config('sonda.entity', v_entity::text, true);
end $$;

select '(1) rubros de payroll_lines, agosto de 2026' as seccion;
select l.position, l.concept, l.side, l.quantity, l.amount, l.formula
  from public.payroll_lines l join public.payroll_slips s on s.id = l.slip_id
 where s.run_id = current_setting('sonda.run')::uuid
 order by l.position;

select '(1b) totales del rol (payroll_slips)' as seccion;
select paid_days, gross, taxable, income_tax, income_total, deduction_total, net, employer_cost,
       gross - deduction_total as ganado_menos_descuentos
  from public.payroll_slips where run_id = current_setting('sonda.run')::uuid;

-- (2) La RPC, como el dueño (admin), con el rol authenticated.
select pg_temp.as_user(current_setting('sonda.admin')::uuid);
set local role authenticated;

select '(2) payroll_run_detail: claves que devuelve' as seccion;
with d as (select public.payroll_run_detail(jsonb_build_object('run_id', current_setting('sonda.run'))) as j)
select 'nivel 1' as nivel, (select string_agg(k, ', ' order by k) from jsonb_object_keys(d.j) k) as claves from d
union all
select 'ok / error', coalesce(d.j->>'ok', '') || ' / ' || coalesce(d.j->>'error', '') from d
union all
select 'run', (select string_agg(k, ', ' order by k) from jsonb_object_keys(d.j->'run') k) from d
union all
select 'cada rol (slips[])', (select string_agg(k, ', ' order by k) from jsonb_object_keys(d.j->'slips'->0) k) from d
union all
select 'snapshot del rol', (select string_agg(k, ', ' order by k) from jsonb_object_keys(d.j->'slips'->0->'snapshot') k) from d
union all
select 'cada rubro (lines[])', (select string_agg(k, ', ' order by k) from jsonb_object_keys(d.j->'slips'->0->'lines'->0) k) from d;

select '(2b) los números del rol tal como los entrega la RPC (sin el empleador ni su RUC)' as seccion;
with d as (select public.payroll_run_detail(jsonb_build_object('run_id', current_setting('sonda.run'))) as j)
select s->>'paid_days' as dias, s->>'gross' as ganado, s->>'taxable' as base_ir, s->>'income_tax' as ir,
       s->>'income_total' as ingresos, s->>'deduction_total' as descuentos, s->>'net' as neto,
       s->>'employer_cost' as costo, s->'snapshot'->>'contract_type' as contrato,
       s->'snapshot'->>'hours_per_week' as horas, s->'snapshot'->>'labor_scope' as ambito
  from d, jsonb_array_elements(d.j->'slips') s;

select '(2c) rubros tal como los entrega la RPC' as seccion;
with d as (select public.payroll_run_detail(jsonb_build_object('run_id', current_setting('sonda.run'))) as j)
select l->>'concept' as rubro, l->>'side' as lado, l->>'quantity' as cantidad, l->>'amount' as valor
  from d, jsonb_array_elements(d.j->'slips'->0->'lines') l;

select '(2d) parámetros legales usados y si son provisionales' as seccion;
with d as (select public.payroll_run_detail(jsonb_build_object('run_id', current_setting('sonda.run'))) as j)
select k as parametro, d.j->'run'->'params'->k->>'provisional' as provisional,
       d.j->'run'->'params'->k->>'applies_from' as desde
  from d, jsonb_object_keys(d.j->'run'->'params') k order by k;

reset role;

-- (3) El asiento con la nómina cerrada (acct_payroll_target solo lee).
update public.payroll_runs set status = 'closed', closed_at = now() where id = current_setting('sonda.run')::uuid;

select '(3) acct_payroll_target: líneas del asiento con su cuenta' as seccion;
select x->>'key' as rol, a.code as cuenta, a.name as nombre,
       case when (x->>'amt')::numeric > 0 then (x->>'amt')::numeric end as debe,
       case when (x->>'amt')::numeric < 0 then -(x->>'amt')::numeric end as haber
  from jsonb_array_elements(public.acct_payroll_target(current_setting('sonda.run') || ':' || current_setting('sonda.entity'))->'lines') x
  left join public.ledger_role_accounts ra on ra.role = x->>'key' and ra.tenant_id = public.current_tenant_id()
  left join public.ledger_accounts a on a.id = ra.account_id
 order by a.code;

select '(3b) sumas del asiento' as seccion;
select sum(greatest((x->>'amt')::numeric, 0)) as debe, sum(greatest(-(x->>'amt')::numeric, 0)) as haber
  from jsonb_array_elements(public.acct_payroll_target(current_setting('sonda.run') || ':' || current_setting('sonda.entity'))->'lines') x;

-- (4) El cuadre del IESS y el 103 del mes (sin nombres ni cédulas).
select '(4) compliance_iess_dataset y compliance_withholding_dataset de agosto' as seccion;
with i as (select public.compliance_iess_dataset(current_setting('sonda.entity')::uuid, date '2026-08-01') as j),
     w as (select public.compliance_withholding_dataset(current_setting('sonda.entity')::uuid, date '2026-08-01', date '2026-08-01') as j)
select 'iess' as que, (select r->>'gross' || ' | ' || (r->>'iess_personal') || ' | ' || (r->>'iess_employer') || ' | '
                              || (r->>'iece') || ' | ' || (r->>'secap') || ' | ' || (r->>'contributions') || ' | '
                              || (r->>'reserve_fund_iess') || ' | ' || (r->>'extra_pay')
                         from jsonb_array_elements(i.j->'rows') r
                        where r->>'employee_id' = current_setting('sonda.emp')) as valores from i
union all
select '103', (select r->>'gross' || ' | ' || (r->>'iess_personal') || ' | ' || (r->>'taxable') || ' | ' || (r->>'income_tax')
                 from jsonb_array_elements(w.j->'rows') r
                where r->>'employee_id' = current_setting('sonda.emp')) from w;

-- (5) La misma persona con décimos acumulados (pedido escrito), septiembre.
do $$
declare v_run uuid;
begin
  update public.employee_payroll set d13_mode = 'accumulated', d14_mode = 'accumulated',
         decimos_request_on = date '2024-01-10' where employee_id = current_setting('sonda.emp')::uuid;
  insert into public.payroll_runs (period) values (date '2026-09-01') returning id into v_run;
  perform public.payroll_calculate_slip(v_run, current_setting('sonda.emp')::uuid);
  perform set_config('sonda.run2', v_run::text, true);
end $$;

select '(5) septiembre con décimos acumulados: rubros' as seccion;
select l.position, l.concept, l.side, l.amount
  from public.payroll_lines l join public.payroll_slips s on s.id = l.slip_id
 where s.run_id = current_setting('sonda.run2')::uuid
 order by l.position;
select gross, income_total, deduction_total, net, employer_cost
  from public.payroll_slips where run_id = current_setting('sonda.run2')::uuid;
