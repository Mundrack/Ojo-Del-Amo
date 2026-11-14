-- =====================================================================
-- El rol general para el contador (D54; F-298, N8; migración
-- 20261029210000) y el gasto del mes escrito por G12 (D68; F-278, F-279;
-- migración 20261029270000) · pruebas como postgres (CI). Cada bloque va en
-- una transacción que se deshace; las nóminas que hubiera en la base se
-- apartan dentro de ella. Personas sintéticas «PRUEBA …».
--
-- 1) payroll_slip_month_costs con los casos de libro: el SBU en agosto
--    (40,17 / 40,17 / 40,15; costo 681,13), el mismo con los décimos
--    acumulados y los fondos al IESS, el mesero de diciembre (46,19 /
--    40,17 / 46,17; 777,27) y 15 días de vacaciones gozadas en marzo (D68:
--    241,00 salen de la provisión; costo 440,13). Cada costo = lo ganado −
--    lo gozado + los décimos y los fondos del mes + lo patronal.
-- 2) F-298 y D68, el mes del pago de un acumulado: en noviembre el rol
--    trae 441,83 de D13 pagado y su liquidación de 40,13 (lo pagado menos
--    los diez meses provisionados), que es el gasto del mes (costo 640,94);
--    en julio, 281,17 de D14 y 40,15 de gasto; quien pasó a mensual liquida
--    los centavos (−0,02); el gasto del asiento es el costo del empleador, y
--    el registro del MDT del D13 no ve meses aprovisionados sin pagar.
-- 3) Gemela: en las doce nóminas de 2026 de diez personas (mensual,
--    acumulado con fondos al IESS, acumulado nuevo, el mesero, quien pasa a
--    mensual, quien sale el mes del pago, con bono, anticipo y décimos
--    anteriores, quien entra a mitad de mes, un eventual y unas
--    vacaciones), cada rol da lo que la regla de D68 calcula a mano aquí
--    (los décimos y los fondos de sus líneas; el costo = lo ganado − lo
--    gozado + esas cifras + lo patronal), y el asiento de cada nómina lleva
--    en sus líneas del D13, el D14 y los fondos lo mismo.
-- 4) payroll_run_export: quién (sin permiso de nómina, forbidden; sin el
--    acuerdo; con el módulo apagado), el motivo (de 5 a 200), la nómina que
--    no existe, la vieja, la que no tiene roles; RRHH y contabilidad la
--    bajan, en borrador y cerrada (una cerrada nunca está vieja); cada rol
--    con su month_costs y por apellido; los permisos de las dos funciones.
-- 5) La bitácora: una fila payroll.run.exported por descarga, con el mes, el
--    estado, el motivo y cuántos roles, sin cédulas ni nombres; lo rechazado
--    no deja nada.
-- =====================================================================
\set ON_ERROR_STOP on

-- Una sesión simulada (auth.uid() lee el «sub» de los claims).
create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
$$;
-- Una persona del personal con un rol del sistema (y el acuerdo, si se pide).
create or replace function pg_temp.mk_member(p_system_key text, p_ced text, p_confidential boolean)
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'rolgen-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (tenant_id, user_id, full_name, cedula, email, status, must_change_password)
  values (public.current_tenant_id(), v_id, 'PRUEBA rol general', p_ced, 'rolgen-' || v_id || '@ci.test', 'active', false);
  insert into public.staff_roles (user_id, role_id)
  values (v_id, (select id from public.roles where system_key = p_system_key limit 1));
  if p_confidential then
    insert into public.confidentiality_agreements (tenant_id, user_id, version)
    values (public.current_tenant_id(), v_id,
            (select value #>> '{}' from public.app_settings where key = 'confidentiality_version'));
  end if;
  return v_id;
end $$;
-- Una ficha «PRUEBA» en la sucursal principal, 40 horas.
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
-- Una marcación de un día (hora de Ecuador; si sale antes de entrar, al día siguiente).
create or replace function pg_temp.day(p_emp uuid, p_day date, p_from time, p_to time)
returns void language sql as $$
  insert into public.time_entries (employee_id, branch_id, clock_in, clock_out, source)
  values (p_emp, (select branch_id from public.employees where id = p_emp),
          (p_day + p_from) at time zone 'America/Guayaquil',
          (case when p_to <= p_from then p_day + 1 else p_day end + p_to) at time zone 'America/Guayaquil', 'manual');
$$;
-- El rol de una persona en un mes, y un rubro de un rol.
create or replace function pg_temp.slip(p_emp uuid, p_period date)
returns uuid language sql as $$
  select s.id from public.payroll_slips s join public.payroll_runs r on r.id = s.run_id
   where s.employee_id = p_emp and r.period = p_period;
$$;
create or replace function pg_temp.line(p_slip uuid, p_concept text)
returns numeric language sql as $$
  select sum(amount) from public.payroll_lines where slip_id = p_slip and concept = p_concept;
$$;
-- month_costs de un rol como texto «d13 / d14 / fondos».
create or replace function pg_temp.mc(p_slip uuid)
returns text language sql as $$
  select mc.d13 || ' / ' || mc.d14 || ' / ' || mc.reserve_fund from public.payroll_slip_month_costs(p_slip) mc;
$$;
-- El costo de un rol armado con sus piezas: lo ganado, el gasto del mes de
-- los décimos y los fondos, y lo patronal (aporte, IECE, SECAP y vacaciones).
-- D68 (docs/09): sin las vacaciones gozadas, que salen de la provisión.
create or replace function pg_temp.cost_from_parts(p_slip uuid)
returns numeric language sql as $$
  select s.gross - mc.vacation_taken + mc.d13 + mc.d14 + mc.reserve_fund
         + coalesce((select sum(l.amount) from public.payroll_lines l
                      where l.slip_id = s.id and l.concept in ('iess_employer', 'iece', 'secap', 'vacation_provision')), 0)
    from public.payroll_slips s, public.payroll_slip_month_costs(s.id) mc where s.id = p_slip;
$$;
-- Lo que lleva el asiento de una nómina en un rol (suma de sus líneas).
create or replace function pg_temp.amt(p_target jsonb, p_key text)
returns numeric language sql as $$
  select coalesce(sum((x->>'amt')::numeric), 0) from jsonb_array_elements(p_target->'lines') x where x->>'key' = p_key;
$$;

-- ---------------------------------------------------------------------
-- 1), 2) y 3): las doce nóminas de 2026 de nueve personas, cerradas mes a mes.
-- ---------------------------------------------------------------------
begin;
set local session_replication_role = replica;
delete from public.payroll_lines;
delete from public.payroll_slips;
delete from public.payroll_adjustments;
delete from public.payroll_runs;
set local session_replication_role = origin;
-- F-365: los casos de libro son de una sucursal de la Sierra sin feriados
-- locales, como la base de la CI (y verificar-rrhh.sql). La del dueño está en
-- Quito desde el 3-nov-2026 y el 7 de diciembre de 2026 es feriado de Quito:
-- el mesero de diciembre daba 822,68 en vez de 777,27. La región, solo si
-- cambió (sus disparadores de historial corren con cualquier UPDATE de ella).
update public.branches set holiday_canton = null where holiday_canton is not null;
update public.branches set labor_region = 'sierra' where labor_region <> 'sierra';
create temp table rg_emp (k text primary key, id uuid) on commit drop;
do $$
declare
  v_run uuid;
  v_m   date;
  v_e   record;
  v_i   int;
begin
  insert into rg_emp values
    ('A', pg_temp.mk('PRUEBA A mensual', '9933300101', date '2024-01-01', 482)),
    ('B', pg_temp.mk('PRUEBA B acumulado IESS', '9933300102', date '2024-01-01', 482)),
    ('C', pg_temp.mk('PRUEBA C acumulado nuevo', '9933300103', date '2026-01-01', 482)),
    ('D', pg_temp.mk('PRUEBA D mesero', '9933300104', date '2024-10-01', 482)),
    ('E', pg_temp.mk('PRUEBA E pasa a mensual', '9933300105', date '2024-01-01', 482)),
    ('F', pg_temp.mk('PRUEBA F sale en noviembre', '9933300106', date '2024-01-01', 482)),
    ('G', pg_temp.mk('PRUEBA G ajustes', '9933300107', date '2024-01-01', 600)),
    ('H', pg_temp.mk('PRUEBA H entra a mitad', '9933300108', date '2026-08-16', 482)),
    ('I', pg_temp.mk('PRUEBA I eventual', '9933300109', date '2025-06-01', 482)),
    ('J', pg_temp.mk('PRUEBA J vacaciones', '9933300110', date '2024-01-01', 482));
  -- D68: 15 días de vacaciones en marzo, pagados por el empleador.
  insert into public.employee_leaves (employee_id, kind, starts_on, ends_on, paid_by)
  values ((select id from rg_emp where k = 'J'), 'vacaciones', date '2026-03-02', date '2026-03-16', 'empleador');
  update public.employee_payroll set d13_mode = 'accumulated', d14_mode = 'accumulated',
         reserve_fund_mode = 'accumulated', decimos_request_on = date '2024-01-10'
   where employee_id = (select id from rg_emp where k = 'B');
  update public.employee_payroll set d13_mode = 'accumulated', d14_mode = 'accumulated',
         decimos_request_on = date '2026-01-05'
   where employee_id in (select id from rg_emp where k in ('C', 'E', 'F'));
  update public.employee_payroll set contract_type = 'eventual' where employee_id = (select id from rg_emp where k = 'I');
  update public.employees set terminated_on = date '2026-11-20' where id = (select id from rg_emp where k = 'F');
  -- El mesero de diciembre (docs/25 §5.3; verificar-rrhh.sql §4a).
  for v_i in 0..4 loop
    perform pg_temp.day((select id from rg_emp where k = 'D'), date '2026-12-07' + v_i, '08:00', '18:00');
  end loop;
  perform pg_temp.day((select id from rg_emp where k = 'D'), date '2026-12-14', '19:00', '03:00');
  perform pg_temp.day((select id from rg_emp where k = 'D'), date '2026-12-15', '19:00', '03:00');
  perform pg_temp.day((select id from rg_emp where k = 'D'), date '2026-12-16', '15:00', '23:00');
  perform pg_temp.day((select id from rg_emp where k = 'D'), date '2026-12-19', '08:00', '16:00');
  for v_m in select g::date from generate_series(date '2026-01-01', date '2026-12-01', interval '1 month') g loop
    insert into public.payroll_runs (period) values (v_m) returning id into v_run;
    if v_m = date '2026-08-01' then
      insert into public.payroll_adjustments (run_id, employee_id, kind, amount, note) values
        (v_run, (select id from rg_emp where k = 'G'), 'bonus', 50, 'PRUEBA bono'),
        (v_run, (select id from rg_emp where k = 'G'), 'advance', 20, 'PRUEBA anticipo'),
        (v_run, (select id from rg_emp where k = 'G'), 'decimos_prior', 30, 'PRUEBA décimos anteriores');
    end if;
    for v_e in select id from rg_emp order by k loop
      perform public.payroll_calculate_slip(v_run, v_e.id);
    end loop;
    update public.payroll_runs set status = 'closed', closed_at = now() where id = v_run;
    -- E pasa a mensual desde julio: lo acumulado hasta junio se paga en noviembre.
    if v_m = date '2026-06-01' then
      update public.employee_payroll set d13_mode = 'monthly' where employee_id = (select id from rg_emp where k = 'E');
    end if;
  end loop;
end $$;

-- 1) Los casos de libro.
do $$
declare
  v_a uuid := pg_temp.slip((select id from rg_emp where k = 'A'), date '2026-08-01');
  v_b uuid := pg_temp.slip((select id from rg_emp where k = 'B'), date '2026-08-01');
  v_d uuid := pg_temp.slip((select id from rg_emp where k = 'D'), date '2026-12-01');
  v_s uuid;
begin
  if pg_temp.mc(v_a) is distinct from '40.17 / 40.17 / 40.15'
     or (select employer_cost from public.payroll_slips where id = v_a) is distinct from 681.13 then
    raise exception 'FALLA 1: el SBU de agosto debía dar 40.17 / 40.17 / 40.15 y 681,13 (vino % y %)',
      pg_temp.mc(v_a), (select employer_cost from public.payroll_slips where id = v_a);
  end if;
  -- Con los décimos acumulados y los fondos al IESS, el mismo gasto (de las provisiones).
  if pg_temp.mc(v_b) is distinct from '40.17 / 40.17 / 40.15' or pg_temp.line(v_b, 'd13_provision') is distinct from 40.17
     or pg_temp.line(v_b, 'reserve_fund_iess') is distinct from 40.15
     or (select employer_cost from public.payroll_slips where id = v_b) is distinct from 681.13 then
    raise exception 'FALLA 1: el SBU acumulado de agosto debía dar 40.17 / 40.17 / 40.15 y 681,13 (vino %)', pg_temp.mc(v_b);
  end if;
  if pg_temp.mc(v_d) is distinct from '46.19 / 40.17 / 46.17'
     or (select employer_cost from public.payroll_slips where id = v_d) is distinct from 777.27 then
    raise exception 'FALLA 1: el mesero de diciembre debía dar 46.19 / 40.17 / 46.17 y 777,27 (vino % y %)',
      pg_temp.mc(v_d), (select employer_cost from public.payroll_slips where id = v_d);
  end if;
  -- D68 (F-279): 15 días de vacaciones en marzo: se pagan en el sueldo
  -- (482,00) y 241,00 salen de la provisión; el costo del mes es 681,13 − 241,00.
  v_s := pg_temp.slip((select id from rg_emp where k = 'J'), date '2026-03-01');
  if pg_temp.line(v_s, 'salary') is distinct from 482.00 or pg_temp.line(v_s, 'vacation_taken') is distinct from 241.00
     or (select mc.vacation_taken from public.payroll_slip_month_costs(v_s) mc) is distinct from 241.00
     or pg_temp.mc(v_s) is distinct from '40.17 / 40.17 / 40.15'
     or (select employer_cost from public.payroll_slips where id = v_s) is distinct from 440.13 then
    raise exception 'FALLA 1: las vacaciones de marzo debían dar 241,00 gozados y 440,13 (vino %, % y %)',
      pg_temp.line(v_s, 'vacation_taken'), pg_temp.mc(v_s), (select employer_cost from public.payroll_slips where id = v_s);
  end if;
  for v_s in select id from public.payroll_slips loop
    if pg_temp.cost_from_parts(v_s) is distinct from (select employer_cost from public.payroll_slips where id = v_s) then
      raise exception 'FALLA 1: un rol no se arma con sus piezas: % frente a %', pg_temp.cost_from_parts(v_s),
        (select employer_cost from public.payroll_slips where id = v_s);
    end if;
  end loop;
  -- Un rol que no existe no devuelve nada.
  if exists (select 1 from public.payroll_slip_month_costs(gen_random_uuid())) then
    raise exception 'FALLA 1: un rol que no existe devolvió una fila';
  end if;
  raise notice 'OK 1: month_costs de libro (SBU 40.17 / 40.17 / 40.15 → 681,13, también acumulado; mesero 46.19 / 40.17 / 46.17 → 777,27; 15 días de vacaciones → 440,13) y los % costos se arman con sus piezas',
    (select count(*) from public.payroll_slips);
end $$;

-- 2) F-298 y D68: el mes del pago de un acumulado.
do $$
declare
  v_entity uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_nov uuid := pg_temp.slip((select id from rg_emp where k = 'C'), date '2026-11-01');
  v_jul uuid := pg_temp.slip((select id from rg_emp where k = 'C'), date '2026-07-01');
  v_e   uuid := pg_temp.slip((select id from rg_emp where k = 'E'), date '2026-11-01');
  v_f   uuid := pg_temp.slip((select id from rg_emp where k = 'F'), date '2026-11-01');
  v_t   jsonb;
  v_mdt jsonb;
begin
  -- D68 (F-278; docs/09): el gasto del mes del pago es lo pagado menos lo
  -- provisionado (441,83 − 10 × 40,17 = 40,13), en su propia línea
  -- (d13_settlement), y el costo baja a 640,94. Sin provisión ese mes, como
  -- antes. Antes: 40.17 de gasto y 640,98.
  if pg_temp.line(v_nov, 'd13_accumulated') is distinct from 441.83 or pg_temp.line(v_nov, 'd13_provision') is not null
     or pg_temp.line(v_nov, 'd13_settlement') is distinct from 40.13
     or pg_temp.mc(v_nov) is distinct from '40.13 / 40.17 / 0'
     or (select employer_cost from public.payroll_slips where id = v_nov) is distinct from 640.94 then
    raise exception 'FALLA 2: noviembre debía traer 441,83 pagados, sin provisión, 40.13 de gasto y 640,94 (vino %, %, % y %)',
      pg_temp.line(v_nov, 'd13_accumulated'), pg_temp.line(v_nov, 'd13_provision'), pg_temp.mc(v_nov),
      (select employer_cost from public.payroll_slips where id = v_nov);
  end if;
  -- D68: en julio, 281,17 − 6 × 40,17 = 40,15. Antes: 40.17.
  if pg_temp.line(v_jul, 'd14_accumulated') is distinct from 281.17 or pg_temp.line(v_jul, 'd14_provision') is not null
     or pg_temp.line(v_jul, 'd14_settlement') is distinct from 40.15
     or pg_temp.mc(v_jul) is distinct from '40.17 / 40.15 / 0' then
    raise exception 'FALLA 2: julio debía traer 281,17 de D14 pagados, sin provisión, y 40.15 de gasto (vino %, % y %)',
      pg_temp.line(v_jul, 'd14_accumulated'), pg_temp.line(v_jul, 'd14_provision'), pg_temp.mc(v_jul);
  end if;
  -- Quien pasó a mensual cobra el D13 del mes en el rol y lo acumulado antes:
  -- D68: el gasto del mes es el del rol más la liquidación de lo acumulado
  -- (241,00 pagados − 6 × 40,17 provisionados = −0,02). Antes: 40,17.
  if pg_temp.line(v_e, 'd13_monthly') is distinct from 40.17 or pg_temp.line(v_e, 'd13_accumulated') is distinct from 241.00
     or pg_temp.line(v_e, 'd13_settlement') is distinct from -0.02
     or split_part(pg_temp.mc(v_e), ' / ', 1) <> '40.15' then
    raise exception 'FALLA 2: quien pasó a mensual debía tener 40,15 de gasto del D13 (vino %, rol %, acumulado %)',
      pg_temp.mc(v_e), pg_temp.line(v_e, 'd13_monthly'), pg_temp.line(v_e, 'd13_accumulated');
  end if;
  -- D68: el registro del D13 en el MDT (diciembre de 2025 a noviembre de
  -- 2026) no ve meses aprovisionados sin pagar en C ni en E: su liquidación
  -- no es «d13_provision» (mdt_dataset lee esas líneas como meses por pagar).
  v_mdt := public.mdt_dataset('mdt_d13_registration', v_entity, date '2025-12-01', null);
  if v_mdt is null or exists (select 1 from jsonb_array_elements_text(v_mdt->'blockers') b
                               where b like '%C acumulado nuevo tiene décimo aprovisionado%'
                                  or b like '%E pasa a mensual tiene décimo aprovisionado%') then
    raise exception 'FALLA 2: el registro del D13 vio la liquidación como un mes aprovisionado sin pagar: %', v_mdt->'blockers';
  end if;
  -- Quien sale el mes del pago no lo cobra en el rol: queda la provisión.
  if pg_temp.line(v_f, 'd13_provision') is null or pg_temp.line(v_f, 'd13_accumulated') is not null
     or split_part(pg_temp.mc(v_f), ' / ', 1)::numeric is distinct from pg_temp.line(v_f, 'd13_provision') then
    raise exception 'FALLA 2: quien sale en noviembre debía tener su provisión como gasto del D13 (vino %)', pg_temp.mc(v_f);
  end if;
  -- El asiento de noviembre: el gasto (5.2.x) es el costo del empleador y el
  -- D13 del mes sale de la provisión (441,83 − 40,17 al debe de 2.1.09).
  v_t := public.acct_payroll_target((select run_id from public.payroll_slips where id = v_nov)::text || ':' || v_entity::text);
  if pg_temp.amt(v_t, 'payroll_salaries') + pg_temp.amt(v_t, 'payroll_employer_iess') + pg_temp.amt(v_t, 'payroll_iece_secap')
     + pg_temp.amt(v_t, 'payroll_d13') + pg_temp.amt(v_t, 'payroll_d14') + pg_temp.amt(v_t, 'payroll_reserve_fund')
     + pg_temp.amt(v_t, 'payroll_vacation')
     is distinct from (select sum(employer_cost) from public.payroll_slips where id in (select id from public.payroll_slips
                         where run_id = (select run_id from public.payroll_slips where id = v_nov))) then
    raise exception 'FALLA 2: el gasto del asiento de noviembre no es el costo del empleador: %', v_t->'lines';
  end if;
  raise notice 'OK 2: el mes del pago del acumulado (D68: noviembre 441,83 pagados → 40.13 de gasto y 640,94; julio 281,17 → 40.15), quien pasó a mensual (−0,02), quien sale, el asiento de noviembre = el costo y el registro del MDT sin meses por pagar';
end $$;

-- 3) Gemela: la regla de D68 escrita otra vez, rol por rol, y el asiento de
--    cada nómina con lo mismo en sus líneas del D13, el D14 y los fondos.
--    D68 (docs/09): la regla de G16b (el D13 del rol o la doceava parte de
--    lo ganado; el D14, lo que queda del costo) pasó a G12, que escribe el
--    gasto del mes en el rol: aquí cada cifra sale de sus líneas y el costo
--    tiene que ser la suma de sus piezas.
do $$
declare
  v_entity uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_bad    int;
  v_r      record;
  v_t      jsonb;
begin
  with r as (
    select s.id, s.gross, s.employer_cost,
           coalesce(sum(l.amount) filter (where l.concept in ('iess_employer', 'iece', 'secap', 'vacation_provision')), 0) as emp,
           coalesce(sum(l.amount) filter (where l.concept in ('reserve_fund_monthly', 'reserve_fund_iess')), 0) as fr,
           coalesce(sum(l.amount) filter (where l.concept in ('d13_monthly', 'd13_provision', 'd13_settlement')), 0) as d13,
           coalesce(sum(l.amount) filter (where l.concept in ('d14_monthly', 'd14_provision', 'd14_settlement')), 0) as d14,
           coalesce(sum(l.amount) filter (where l.concept = 'vacation_taken'), 0) as vt
      from public.payroll_slips s left join public.payroll_lines l on l.slip_id = s.id
     group by s.id, s.gross, s.employer_cost
  )
  select count(*) into v_bad
    from r, public.payroll_slip_month_costs(r.id) mc
   where (mc.d13, mc.d14, mc.reserve_fund, mc.vacation_taken) is distinct from (r.d13, r.d14, r.fr, r.vt)
      or r.employer_cost is distinct from r.gross - r.vt + r.d13 + r.d14 + r.fr + r.emp;
  if v_bad <> 0 or (select count(*) from public.payroll_slips) < 100 then
    raise exception 'FALLA 3: month_costs o el costo difieren de la regla de D68 en % de % roles', v_bad,
      (select count(*) from public.payroll_slips);
  end if;
  for v_r in
    select r.id, r.period, sum(mc.d13) as d13, sum(mc.d14) as d14, sum(mc.reserve_fund) as fr
      from public.payroll_runs r join public.payroll_slips s on s.run_id = r.id, public.payroll_slip_month_costs(s.id) mc
     group by r.id, r.period
  loop
    v_t := public.acct_payroll_target(v_r.id::text || ':' || v_entity::text);
    if (pg_temp.amt(v_t, 'payroll_d13'), pg_temp.amt(v_t, 'payroll_d14'), pg_temp.amt(v_t, 'payroll_reserve_fund'))
       is distinct from (v_r.d13, v_r.d14, v_r.fr) then
      raise exception 'FALLA 3: el asiento de % lleva % / % / % y month_costs suma % / % / %', to_char(v_r.period, 'MM/YYYY'),
        pg_temp.amt(v_t, 'payroll_d13'), pg_temp.amt(v_t, 'payroll_d14'), pg_temp.amt(v_t, 'payroll_reserve_fund'),
        v_r.d13, v_r.d14, v_r.fr;
    end if;
  end loop;
  raise notice 'OK 3: gemela en % roles de 12 nóminas: month_costs y el costo = la regla de D68, y el asiento lleva lo mismo',
    (select count(*) from public.payroll_slips);
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) y 5): payroll_run_export, quién, qué y la bitácora.
-- ---------------------------------------------------------------------
begin;
set local session_replication_role = replica;
delete from public.payroll_lines;
delete from public.payroll_slips;
delete from public.payroll_adjustments;
delete from public.payroll_runs;
set local session_replication_role = origin;
-- Las fichas de la base fuera de septiembre de 2026: la nómina tiene solo a
-- las dos de la prueba (como verificar-rrhh.sql §4e).
update public.employees set status = 'terminated', terminated_on = hired_on;
update public.module_switches set enabled = true where key = 'module_rrhh';
do $$
declare
  v_hr      uuid := pg_temp.mk_member('hr', '9933300301', true);
  v_acc     uuid := pg_temp.mk_member('accounting', '9933300302', true);
  v_cashier uuid := pg_temp.mk_member('cashier', '9933300303', true);
  v_hr_nda  uuid := pg_temp.mk_member('hr', '9933300304', false);
  v_e1      uuid := pg_temp.mk('PRUEBA N2 mensual', '9933300311', date '2024-01-01', 482);
  v_e2      uuid := pg_temp.mk('PRUEBA N2 acumulado', '9933300312', date '2024-01-01', 482);
  v_run     uuid;
  v_empty   uuid;
  v_r       jsonb;
  v_audit   bigint;
  v_a       public.audit_log%rowtype;
  v_reason  text := 'Rol general para el contador';
begin
  update public.employee_payroll set d13_mode = 'accumulated', d14_mode = 'accumulated',
         reserve_fund_mode = 'accumulated', decimos_request_on = date '2024-01-10' where employee_id = v_e2;
  perform pg_temp.as_user(v_hr);
  v_r := public.create_payroll_run(jsonb_build_object('period', '2026-09'));
  v_run := (v_r->>'id')::uuid;
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA 4: no se abrió la nómina de septiembre: %', v_r;
  end if;
  select count(*) into v_audit from public.audit_log where action = 'payroll.run.exported';

  -- Quién: sin permiso de nómina, forbidden; sin el acuerdo, no.
  perform pg_temp.as_user(v_cashier);
  v_r := public.payroll_run_export(jsonb_build_object('run_id', v_run, 'reason', v_reason));
  if v_r->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA 4: la caja (sin permiso de nómina) debía recibir forbidden: %', v_r;
  end if;
  perform pg_temp.as_user(v_hr_nda);
  v_r := public.payroll_run_export(jsonb_build_object('run_id', v_run, 'reason', v_reason));
  if v_r->>'error' is distinct from 'confidentiality_required' then
    raise exception 'FALLA 4: RRHH sin el acuerdo de confidencialidad debía recibir confidentiality_required: %', v_r;
  end if;
  -- El motivo, la nómina que no existe.
  perform pg_temp.as_user(v_hr);
  v_r := public.payroll_run_export(jsonb_build_object('run_id', v_run, 'reason', '  abcd  '));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA 4: un motivo de 4 letras debía ser invalid_input: %', v_r;
  end if;
  v_r := public.payroll_run_export(jsonb_build_object('run_id', v_run, 'reason', repeat('x', 201)));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA 4: un motivo de 201 letras debía ser invalid_input: %', v_r;
  end if;
  v_r := public.payroll_run_export(jsonb_build_object('run_id', 'no-es-un-id', 'reason', v_reason));
  if v_r->>'error' is distinct from 'not_found' then
    raise exception 'FALLA 4: una nómina que no existe debía ser not_found: %', v_r;
  end if;
  v_r := public.payroll_run_export(jsonb_build_object('run_id', gen_random_uuid(), 'reason', v_reason));
  if v_r->>'error' is distinct from 'not_found' then
    raise exception 'FALLA 4: una nómina que no existe debía ser not_found: %', v_r;
  end if;

  -- RRHH la baja en borrador: cada rol con su month_costs, por apellido.
  v_r := public.payroll_run_export(jsonb_build_object('run_id', v_run, 'reason', v_reason));
  if v_r->>'ok' is distinct from 'true' or v_r->'run'->>'status' <> 'draft' or v_r->'run'->>'period' <> '2026-09-01'
     or jsonb_array_length(v_r->'slips') <> 2 then
    raise exception 'FALLA 4: RRHH debía bajar el borrador con sus 2 roles: %', v_r;
  end if;
  if v_r->'slips'->0->'snapshot'->>'last_names' <> 'PRUEBA N2 acumulado'
     or v_r->'slips'->1->'snapshot'->>'last_names' <> 'PRUEBA N2 mensual' then
    raise exception 'FALLA 4: los roles debían ir por apellido: % y %',
      v_r->'slips'->0->'snapshot'->>'last_names', v_r->'slips'->1->'snapshot'->>'last_names';
  end if;
  -- D68 (docs/09): month_costs trae también las vacaciones gozadas (0 aquí).
  if v_r->'slips'->0->'month_costs' is distinct from '{"d13": 40.17, "d14": 40.17, "reserve_fund": 40.15, "vacation_taken": 0}'::jsonb
     or v_r->'slips'->1->'month_costs' is distinct from '{"d13": 40.17, "d14": 40.17, "reserve_fund": 40.15, "vacation_taken": 0}'::jsonb
     or (v_r->'slips'->0->>'employer_cost')::numeric + (v_r->'slips'->1->>'employer_cost')::numeric <> 1362.26 then
    raise exception 'FALLA 4: month_costs o el costo de los dos roles no son los de libro: % y %',
      v_r->'slips'->0->'month_costs', v_r->'slips'->1->'month_costs';
  end if;
  -- Cada rol es el de payroll_run_detail (payroll_slip_json) más month_costs.
  if (v_r->'slips'->0) - 'month_costs' is distinct from public.payroll_slip_json((v_r->'slips'->0->>'id')::uuid)
     or not (v_r->'slips'->0->'snapshot' ? 'id_number')
     or jsonb_array_length(v_r->'slips'->0->'lines') = 0 then
    raise exception 'FALLA 4: el rol exportado no es el de payroll_slip_json con month_costs: %', v_r->'slips'->0;
  end if;

  -- 5) La bitácora: una fila con el mes, el estado, el motivo y el conteo, sin cédulas ni nombres.
  if (select count(*) from public.audit_log where action = 'payroll.run.exported') <> v_audit + 1 then
    raise exception 'FALLA 5: lo rechazado no debía dejar huella y la descarga, una sola (antes %, ahora %)', v_audit,
      (select count(*) from public.audit_log where action = 'payroll.run.exported');
  end if;
  select * into v_a from public.audit_log where action = 'payroll.run.exported' order by id desc limit 1;
  if v_a.actor is distinct from v_hr or v_a.target_type <> 'payroll_run' or v_a.target_id <> v_run::text
     or v_a.detail is distinct from jsonb_build_object('period', '2026-09-01', 'status', 'draft', 'reason', v_reason, 'slips', 2)
     or v_a.detail::text like '%9933300311%' or v_a.detail::text like '%9933300312%' or v_a.detail::text like '%N2%' then
    raise exception 'FALLA 5: la fila de la bitácora no es la esperada: % %', v_a.target_id, v_a.detail;
  end if;

  -- Contabilidad (payroll.approve) también la baja.
  perform pg_temp.as_user(v_acc);
  v_r := public.payroll_run_export(jsonb_build_object('run_id', v_run, 'reason', 'Para cuadrar el asiento'));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA 4: contabilidad debía poder bajarla: %', v_r;
  end if;

  -- Vieja: un dato que cambia después de calcular la bloquea hasta recalcular.
  update public.employee_payroll set ir_personal_expenses = 100 where employee_id = v_e1;
  perform pg_temp.as_user(v_hr);
  select count(*) into v_audit from public.audit_log where action = 'payroll.run.exported';
  v_r := public.payroll_run_export(jsonb_build_object('run_id', v_run, 'reason', v_reason));
  if v_r->>'error' is distinct from 'invalid_state' or v_r->>'message' not like 'Cambiaron datos%' then
    raise exception 'FALLA 4: una nómina vieja no debía bajarse: %', v_r;
  end if;
  v_r := public.calculate_payroll(jsonb_build_object('run_id', v_run));
  v_r := public.payroll_run_export(jsonb_build_object('run_id', v_run, 'reason', v_reason));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA 4: recalculada debía bajarse: %', v_r;
  end if;
  -- Cerrada nunca está vieja (no cambia nunca más).
  update public.payroll_runs set status = 'closed', closed_at = now() where id = v_run;
  update public.employee_payroll set ir_personal_expenses = 200 where employee_id = v_e1;
  v_r := public.payroll_run_export(jsonb_build_object('run_id', v_run, 'reason', v_reason));
  if v_r->>'ok' is distinct from 'true' or v_r->'run'->>'status' <> 'closed' then
    raise exception 'FALLA 4: una cerrada debía bajarse aunque cambie una ficha: %', v_r;
  end if;
  if (select detail->>'status' from public.audit_log where action = 'payroll.run.exported'
       order by id desc limit 1) <> 'closed'
     or (select count(*) from public.audit_log where action = 'payroll.run.exported') <> v_audit + 2 then
    raise exception 'FALLA 5: la vieja no debía dejar huella y la recalculada y la cerrada, una cada una';
  end if;
  -- Sin roles (un mes sin calcular), no.
  insert into public.payroll_runs (period) values (date '2026-10-01') returning id into v_empty;
  v_r := public.payroll_run_export(jsonb_build_object('run_id', v_empty, 'reason', v_reason));
  if v_r->>'error' is distinct from 'invalid_state' or v_r->>'message' not like 'La nómina no tiene roles%' then
    raise exception 'FALLA 4: una nómina sin roles no debía bajarse: %', v_r;
  end if;
  -- Con el módulo apagado, RRHH no la baja (y el permiso va primero: la caja sigue en forbidden).
  update public.module_switches set enabled = false where key = 'module_rrhh';
  v_r := public.payroll_run_export(jsonb_build_object('run_id', v_run, 'reason', v_reason));
  if v_r->>'error' is distinct from 'module_disabled' then
    raise exception 'FALLA 4: con el módulo apagado debía ser module_disabled: %', v_r;
  end if;
  perform pg_temp.as_user(v_cashier);
  v_r := public.payroll_run_export(jsonb_build_object('run_id', v_run, 'reason', v_reason));
  if v_r->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA 4: la caja debía seguir en forbidden con el módulo apagado: %', v_r;
  end if;
  perform set_config('request.jwt.claims', '', true);

  -- Los permisos: la exportación, solo authenticated; month_costs, nadie por la API.
  if has_function_privilege('anon', 'public.payroll_run_export(jsonb)', 'execute')
     or not has_function_privilege('authenticated', 'public.payroll_run_export(jsonb)', 'execute')
     or has_function_privilege('anon', 'public.payroll_slip_month_costs(uuid)', 'execute')
     or has_function_privilege('authenticated', 'public.payroll_slip_month_costs(uuid)', 'execute')
     or has_function_privilege('authenticated', 'public.acct_payroll_target(text)', 'execute') then
    raise exception 'FALLA 4: los permisos de las funciones no son los esperados';
  end if;
  raise notice 'OK 4: payroll_run_export (forbidden sin permiso de nómina, el acuerdo, el módulo, el motivo de 5 a 200, not_found, la vieja, sin roles; RRHH y contabilidad, en borrador y cerrada; cada rol con su month_costs y por apellido; los permisos)';
  raise notice 'OK 5: la bitácora (una fila por descarga con el mes, el estado, el motivo y 2 roles; sin cédulas ni nombres; lo rechazado no deja nada)';
end $$;
rollback;
