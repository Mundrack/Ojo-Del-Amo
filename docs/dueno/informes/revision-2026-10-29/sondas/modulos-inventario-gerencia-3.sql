-- Sonda modulos-inventario-gerencia-3 (revisión E5, 29-oct): Activos fijos. Se deshace sola.
-- (m) Un vehículo de antes de 2023 con avalúo BAJO el tope: ¿deduce?
--     El mismo vehículo sin avalúo, como control.
-- (n) Una baja fechada en un mes ya cerrado (la base tiene 07, 08 y 09/2026
--     cerrados): ¿el valor en libros incluye la depreciación posterior a la baja?
-- (o) El orden del cierre y el mes que no terminó.
-- (p) La toma física: una abierta a la vez; el año fiscal sin validar.
\set ON_ERROR_STOP on
\pset footer off

create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
$$;
create temp table t_ids (k text primary key, v uuid);
grant all on t_ids to authenticated;
do $$
declare v_admin uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_admin, 'prueba-admin-' || v_admin || '@ci.test');
  update public.profiles set role = 'admin' where id = v_admin;
  insert into t_ids values ('admin', v_admin);
end $$;
update public.module_switches set enabled = true where key = 'module_activos';

set local role authenticated;
select pg_temp.as_user((select v from t_ids where k = 'admin'));

-- (m) Dos camionetas de 20 000, 60 meses, disponibles el 01/06/2022 (tope 20 %).
select 'm1 con avalúo 20 000' as paso, public.asset_save(jsonb_build_object(
  'name', 'PRUEBA camioneta con avalúo', 'category_id', (select id from public.asset_categories where fiscal_class = 'vehicles'),
  'branch_id', (select id from public.branches limit 1), 'available_for_use_on', '2022-06-01',
  'cost', 20000, 'residual_value', 0, 'useful_life_months', 60, 'vehicle_appraisal', 20000))->>'ok' as ok;
select 'm2 sin avalúo' as paso, public.asset_save(jsonb_build_object(
  'name', 'PRUEBA camioneta sin avalúo', 'category_id', (select id from public.asset_categories where fiscal_class = 'vehicles'),
  'branch_id', (select id from public.branches limit 1), 'available_for_use_on', '2022-06-01',
  'cost', 20000, 'residual_value', 0, 'useful_life_months', 60))->>'ok' as ok;
reset role;
select 'm3 mes 1 del calendario' as paso, a.name, s.book_amount, s.deductible_amount, s.permanent_difference,
       round(20000 * public.legal_num('dep_cap_vehicles_pct', date '2022-06-01') / 100 / 12, 2) as tope_mensual
  from public.fixed_assets a cross join lateral public.asset_schedule(a.id) s
 where a.name like 'PRUEBA camioneta %' and s.month_index = 1 order by a.name;

-- (n) Baja de la cocina AF-0001 el 15/08/2026 (julio, agosto y septiembre ya cerrados).
select 'n0 líneas cerradas de AF-0001' as paso, p.period, l.book_amount
  from public.asset_depreciation_lines l join public.depreciation_periods p on p.id = l.period_id
  join public.fixed_assets a on a.id = l.asset_id where a.code = 'AF-0001' order by p.period;
set local role authenticated;
select pg_temp.as_user((select v from t_ids where k = 'admin'));
select 'n1 baja el 15/08/2026' as paso, r->>'ok' as ok, r->>'book_value' as valor_en_libros_congelado,
       r->>'book_gain_loss' as resultado, r->>'temporary_reversed' as temporaria_revertida
  from (select public.asset_dispose(jsonb_build_object('id', (select id from public.fixed_assets where code = 'AF-0001'),
          'kind', 'scrap', 'disposed_on', '2026-08-15', 'notes', 'PRUEBA')) as r) x;
reset role;
select 'n2 lo que debía ser (deprecia hasta julio)' as paso,
       5700 - (select sum(book_amount) from public.asset_schedule((select id from public.fixed_assets where code = 'AF-0001'))
                where period <= date '2026-07-01') as valor_en_libros_esperado;

-- (o) El cierre: fuera de orden y un mes que no terminó.
set local role authenticated;
select pg_temp.as_user((select v from t_ids where k = 'admin'));
select 'o1 cerrar 11/2026 (salta octubre)' as paso, public.asset_close_month('{"period":"2026-11-01"}')->>'message' as msg;
select 'o2 cerrar 10/2026 (no terminó)' as paso, public.asset_close_month('{"period":"2026-10-01"}')->>'message' as msg;

-- (p) La toma física.
select 'p1 primera toma' as paso, public.asset_count_start('{}')->>'ok' as ok;
select 'p2 segunda toma' as paso, public.asset_count_start('{}')->>'message' as msg;
reset role;
