-- =====================================================================
-- Activos fijos · pruebas como postgres (CI, docs/37). Cada bloque va en
-- una transacción que se deshace.
--
-- 1) G15a: el calendario de los casos de libro de docs/25 §5.8 (la cocina
--    56,25 / 47,50 con su recuperación de 420 por año; el POS 33,33 / 33,00
--    y 12,00 en el mes 37), el saldo de apertura, el cierre de mes en orden
--    y sin saltos, el bien que se registra tarde y se pone al día, lo
--    congelado, el vehículo sobre el avalúo tope, el bien de antes de 2023,
--    el terreno, las validaciones, los permisos y el módulo. D92 (F-320;
--    migración 20261030048000): un vehículo de 2022 bajo el tope deduce
--    como los demás bienes de antes de 2023, y uno sobre el tope, nada.
-- 2) G15b: las bajas, los documentos, el diferido, los reportes y la toma.
--    D91 (F-321; migración 20261030048000): una baja con fecha de un mes
--    que la depreciación ya cerró, o de antes del primer mes del sistema,
--    se rechaza con el primer mes abierto y el bien sigue activo.
-- 3) Lote 4 (p3; migración 20261103123000): el primer ejercicio a mitad de
--    año (los meses esperados, diciembre basta para cerrar, el saldo
--    inicial al día antes del primer mes del sistema y las bajas de antes
--    de ese mes, que cuadran con la base municipal).
-- =====================================================================
\set ON_ERROR_STOP on

-- Una sesión simulada (auth.uid() lee el «sub» de los claims).
create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
$$;
create or replace function pg_temp.mk_admin()
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'assets-admin-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- Una persona del personal con un rol del sistema.
create or replace function pg_temp.mk_member(p_system_key text, p_ced text)
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'assets-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (tenant_id, user_id, full_name, cedula, email, status, must_change_password)
  values (public.current_tenant_id(), v_id, 'CI activos', p_ced, 'assets-' || v_id || '@ci.test', 'active', false);
  insert into public.staff_roles (user_id, role_id)
  values (v_id, (select id from public.roles where system_key = p_system_key limit 1));
  return v_id;
end $$;
-- La categoría del sistema de una clase fiscal.
create or replace function pg_temp.cat(p_class text) returns uuid language sql as $$
  select id from public.asset_categories
   where tenant_id = public.current_tenant_id() and fiscal_class = p_class and system limit 1;
$$;
-- Un bien en la sucursal principal.
create or replace function pg_temp.asset(p_name text, p_class text, p_cost numeric, p_residual numeric, p_life int,
                                        p_available date, p_extra jsonb default '{}'::jsonb)
returns uuid language plpgsql as $$
declare v_r jsonb;
begin
  v_r := public.asset_save(jsonb_build_object('name', p_name, 'category_id', pg_temp.cat(p_class),
           'branch_id', (select id from public.branches where is_default limit 1), 'cost', p_cost,
           'residual_value', p_residual, 'useful_life_months', p_life, 'available_for_use_on', p_available) || p_extra);
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'no se guardó el bien %: %', p_name, v_r;
  end if;
  return (v_r->>'id')::uuid;
end $$;
-- Un mes del calendario como texto: contable/deducible/temporaria/permanente.
create or replace function pg_temp.sched(p_asset uuid, p_month int) returns text language sql as $$
  select book_amount::text || '/' || deductible_amount::text || '/' || temporary_difference::text || '/'
         || permanent_difference::text
    from public.asset_schedule(p_asset) where month_index = p_month;
$$;
create or replace function pg_temp.close_month(p_period date) returns jsonb language sql as $$
  select public.asset_close_month(jsonb_build_object('period', p_period));
$$;

-- ---------------------------------------------------------------------
-- 1) G15a. Sin bienes previos de la base (dentro de la transacción).
-- ---------------------------------------------------------------------
begin;
set local session_replication_role = replica;
delete from public.asset_depreciation_lines;
delete from public.depreciation_periods;
delete from public.asset_events;
delete from public.fixed_assets;
update public.asset_settings set start_period = null, capitalization_threshold = null;
set local session_replication_role = origin;
do $$
declare
  v_owner uuid := pg_temp.mk_admin();
  v_acct  uuid;
  v_emp   uuid;
  v_k     uuid;
  v_pos   uuid;
  v_late  uuid;
  v_mesa  uuid;
  v_horno uuid;
  v_veh   uuid;
  v_veh2  uuid;
  v_veh3  uuid;
  v_veh4  uuid;
  v_viejo uuid;
  v_land  uuid;
  v_r     jsonb;
  v_n     int;
  v_sum   numeric;
  v_sum2  numeric;
  v_today date := (now() at time zone 'America/Guayaquil')::date;
begin
  -- Apagado: module_disabled; sin permiso: forbidden (el permiso va primero).
  -- F-365: el módulo nace apagado (la base de la CI), pero la del dueño lo
  -- encendió el 3-nov-2026; la prueba lo apaga ella misma.
  update public.module_switches set enabled = false where key = 'module_activos';
  perform pg_temp.as_user(v_owner);
  if public.asset_overview()->>'error' is distinct from 'module_disabled' then
    raise exception 'G15a: con el módulo apagado no dijo module_disabled';
  end if;
  update public.module_switches set enabled = true where key = 'module_activos';
  v_emp := pg_temp.mk_member('employee', '9900003101');
  perform pg_temp.as_user(v_emp);
  if public.asset_overview()->>'error' is distinct from 'forbidden' then
    raise exception 'G15a: un empleado vio los activos';
  end if;
  v_acct := pg_temp.mk_member('accounting', '9900003102');
  perform pg_temp.as_user(v_acct);
  v_r := public.asset_overview();
  if v_r->>'ok' is distinct from 'true' or (v_r->>'can_close')::boolean is not true
     or jsonb_array_length(v_r->'categories') < 9 then
    raise exception 'G15a: contabilidad no abre los activos: %', v_r;
  end if;

  -- 1) El calendario de la cocina (5.700, residual 300, 8 años, maquinaria
  --    10 %): 56,25 contable y 47,50 deducible; 8,75 temporaria al mes.
  v_k := pg_temp.asset('Cocina industrial CI', 'machinery', 5700, 300, 96, date '2025-01-01');
  if pg_temp.sched(v_k, 1) <> '56.25/47.50/8.75/0.00' or pg_temp.sched(v_k, 96) <> '56.25/47.50/8.75/0.00' then
    raise exception 'cocina: mes 1 % · mes 96 %', pg_temp.sched(v_k, 1), pg_temp.sched(v_k, 96);
  end if;
  select sum(book_amount), sum(deductible_amount) into v_sum, v_sum2 from public.asset_schedule(v_k) where month_index <= 96;
  if v_sum <> 5400 or v_sum2 <> 4560 then
    raise exception 'cocina, vida contable: % contable, % deducible', v_sum, v_sum2;
  end if;
  -- La recuperación: 24 meses de 35,00 (420 por año en 2033 y 2034); total deducible 5.400.
  select count(*), sum(deductible_amount) into v_n, v_sum from public.asset_schedule(v_k) where month_index > 96;
  if v_n <> 24 or v_sum <> 840 or pg_temp.sched(v_k, 97) <> '0.00/35.00/-35.00/0.00'
     or (select sum(deductible_amount) from public.asset_schedule(v_k) where period between date '2033-01-01' and date '2033-12-31') <> 420 then
    raise exception 'cocina, recuperación: % meses, %, mes 97 %', v_n, v_sum, pg_temp.sched(v_k, 97);
  end if;
  select sum(deductible_amount), sum(temporary_difference) into v_sum, v_sum2 from public.asset_schedule(v_k);
  if v_sum <> 5400 or v_sum2 <> 0 then
    raise exception 'cocina, total: % deducible, % temporaria neta', v_sum, v_sum2;
  end if;

  -- El POS (1.200, 36 meses, cómputo 33 %): 33,33 y 33,00; el mes 36 absorbe
  -- el redondeo (33,45) y el 37 recupera los 12,00 de exceso.
  v_pos := pg_temp.asset('POS CI', 'it', 1200, 0, 36, date '2025-01-01');
  if pg_temp.sched(v_pos, 1) <> '33.33/33.00/0.33/0.00' or pg_temp.sched(v_pos, 36) <> '33.45/33.00/0.45/0.00'
     or pg_temp.sched(v_pos, 37) <> '0.00/12.00/-12.00/0.00'
     or exists (select 1 from public.asset_schedule(v_pos) where month_index > 37) then
    raise exception 'POS: % · % · %', pg_temp.sched(v_pos, 1), pg_temp.sched(v_pos, 36), pg_temp.sched(v_pos, 37);
  end if;
  select sum(book_amount), sum(deductible_amount) into v_sum, v_sum2 from public.asset_schedule(v_pos);
  if v_sum <> 1200 or v_sum2 <> 1200 then
    raise exception 'POS, total: % contable, % deducible', v_sum, v_sum2;
  end if;

  -- 2) El cierre de mes: primero el primer mes del sistema; luego en orden.
  v_r := pg_temp.close_month(date '2025-01-01');
  if v_r->>'error' is distinct from 'not_configured' then
    raise exception 'cerró sin primer mes: %', v_r;
  end if;
  v_r := public.asset_settings_save(jsonb_build_object('start_period', '2025-01-15'));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'el primer mes aceptó un día 15: %', v_r;
  end if;
  v_r := public.asset_settings_save(jsonb_build_object('start_period', '2025-01-01', 'capitalization_threshold', 100));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'no se guardó el primer mes: %', v_r;
  end if;
  v_r := pg_temp.close_month(date '2025-02-01');
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'cerró un mes salteado: %', v_r;
  end if;
  v_r := pg_temp.close_month(date '2025-01-01');
  if v_r->>'ok' is distinct from 'true' or (v_r->>'lines')::int <> 2 or (v_r->>'book_total')::numeric <> 89.58
     or (v_r->>'deductible_total')::numeric <> 80.50 or v_r->>'next' <> '2025-02-01' then
    raise exception 'enero: %', v_r;
  end if;
  v_r := pg_temp.close_month(date '2025-01-01');
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'enero cerró dos veces: %', v_r;
  end if;
  -- El primer mes ya no cambia; lo cerrado no se toca (B14).
  v_r := public.asset_settings_save(jsonb_build_object('start_period', '2025-02-01'));
  if v_r->>'error' is distinct from 'invalid_state' then
    raise exception 'el primer mes cambió con un mes cerrado: %', v_r;
  end if;
  begin
    update public.asset_depreciation_lines set book_amount = 1;
    raise exception 'se cambió una línea cerrada';
  exception when check_violation then null;
  end;
  begin
    delete from public.depreciation_periods;
    raise exception 'se borró un mes cerrado';
  exception when check_violation then null;
  end;
  begin
    update public.asset_events set event = 'missing';
    raise exception 'se cambió un evento';
  exception when check_violation then null;
  end;

  -- 3) Lo congelado: el costo de la cocina ya no cambia; el nombre sí.
  v_r := public.asset_save(jsonb_build_object('id', v_k, 'name', 'Cocina industrial CI', 'category_id', pg_temp.cat('machinery'),
           'branch_id', (select id from public.branches where is_default limit 1), 'cost', 5800, 'residual_value', 300,
           'useful_life_months', 96, 'available_for_use_on', '2025-01-01'));
  if v_r->>'error' is distinct from 'invalid_state' then
    raise exception 'el costo cambió con un mes cerrado: %', v_r;
  end if;
  v_r := public.asset_save(jsonb_build_object('id', v_k, 'name', 'Cocina industrial CI (2)', 'category_id', pg_temp.cat('machinery'),
           'branch_id', (select id from public.branches where is_default limit 1), 'cost', 5700, 'residual_value', 300,
           'useful_life_months', 96, 'available_for_use_on', '2025-01-01', 'location', 'Cocina principal'));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'no se cambió el nombre: %', v_r;
  end if;
  v_r := public.asset_detail(jsonb_build_object('id', v_k));
  if v_r->'asset'->>'name' <> 'Cocina industrial CI (2)' or (v_r->>'frozen')::boolean is not true
     or v_r->'asset'->>'code' <> 'AF-0001'
     or not exists (select 1 from jsonb_array_elements(v_r->'events') e
                     where e->>'event' = 'updated' and e->'details'->'fields' ? 'name' and e->'details'->'fields' ? 'location') then
    raise exception 'detalle de la cocina: % · %', v_r->'asset'->>'name', v_r->'events';
  end if;

  -- 4) Un bien que se registra tarde se pone al día en el primer mes
  --    abierto: la freidora quedó disponible el 15/01 (primer mes febrero).
  v_late := pg_temp.asset('Freidora CI', 'machinery', 1200, 0, 120, date '2025-01-15');
  v_r := pg_temp.close_month(date '2025-02-01');
  if (v_r->>'lines')::int <> 3 or (v_r->>'catch_up')::int <> 0 then
    raise exception 'febrero: %', v_r;
  end if;
  -- La mesa quedó disponible en enero, pero se registra ahora: marzo trae
  -- enero, febrero y marzo (dos de ellos puestos al día).
  v_mesa := pg_temp.asset('Mesa CI', 'furniture', 600, 0, 120, date '2025-01-01');
  v_r := pg_temp.close_month(date '2025-03-01');
  if (v_r->>'lines')::int <> 6 or (v_r->>'catch_up')::int <> 2 then
    raise exception 'marzo: %', v_r;
  end if;
  if (select count(*) from public.asset_depreciation_lines l join public.depreciation_periods p on p.id = l.period_id
       where l.asset_id = v_mesa and p.period = date '2025-03-01') <> 3 then
    raise exception 'la mesa no se puso al día en marzo';
  end if;

  -- 5) El saldo de apertura: el horno (2.400 a 48 meses, 50 al mes) quedó
  --    disponible el 01/06/2024, siete meses antes del sistema.
  v_horno := pg_temp.asset('Horno CI', 'machinery', 2400, 0, 48, date '2024-06-01');
  select opening_book, book_accumulated, net_value into v_sum, v_sum2, v_n from public.asset_balances() where asset_id = v_horno;
  if v_sum <> 350 or v_sum2 <> 350 or v_n <> 2050 then
    raise exception 'horno, apertura: % / % / %', v_sum, v_sum2, v_n;
  end if;
  v_r := pg_temp.close_month(date '2025-04-01');
  if (v_r->>'lines')::int <> 8 or (v_r->>'catch_up')::int <> 3 then
    raise exception 'abril: %', v_r;
  end if;
  select opening_book, book_accumulated, net_value, months_closed into v_sum, v_sum2, v_n, v_r
    from (select opening_book, book_accumulated, net_value, to_jsonb(months_closed) as months_closed
            from public.asset_balances() where asset_id = v_horno) x;
  if v_sum <> 350 or v_sum2 <> 550 or v_n <> 1850 or v_r <> '4'::jsonb then
    raise exception 'horno, tras abril: % / % / % / %', v_sum, v_sum2, v_n, v_r;
  end if;
  -- El calendario del detalle marca lo de apertura y lo cerrado.
  v_r := public.asset_detail(jsonb_build_object('id', v_horno));
  if (select count(*) from jsonb_array_elements(v_r->'schedule') s where (s->>'opening')::boolean) <> 7
     or (select count(*) from jsonb_array_elements(v_r->'schedule') s where (s->>'closed')::boolean) <> 4
     or (v_r->'balances'->>'start_period') <> '2025-01-01' then
    raise exception 'horno, detalle: %', v_r->'balances';
  end if;

  -- 6) Un vehículo sobre el avalúo tope no deduce nada (permanente); uno
  --    por debajo deduce todo (20 % > su ritmo contable).
  v_veh := pg_temp.asset('Camioneta CI', 'vehicles', 40000, 4000, 60, date '2025-01-01', '{"vehicle_appraisal": 40000}');
  if pg_temp.sched(v_veh, 1) <> '600.00/0.00/0.00/600.00' then
    raise exception 'camioneta sobre el tope: %', pg_temp.sched(v_veh, 1);
  end if;
  v_veh2 := pg_temp.asset('Moto CI', 'vehicles', 3000, 300, 60, date '2025-01-01', '{"vehicle_appraisal": 3000}');
  if pg_temp.sched(v_veh2, 1) <> '45.00/45.00/0.00/0.00' or exists (select 1 from public.asset_schedule(v_veh2) where month_index > 60) then
    raise exception 'moto: %', pg_temp.sched(v_veh2, 1);
  end if;
  -- Un bien de antes de 2023: el exceso se pierde (permanente) y no se recupera.
  v_viejo := pg_temp.asset('Licuadora CI', 'machinery', 1200, 0, 36, date '2022-06-01');
  if pg_temp.sched(v_viejo, 1) <> '33.33/10.00/0.00/23.33' or exists (select 1 from public.asset_schedule(v_viejo) where month_index > 36) then
    raise exception 'licuadora de 2022: %', pg_temp.sched(v_viejo, 1);
  end if;
  -- El revalúo se deprecia y nunca se deduce: 1.000 de costo con 400 de
  -- revalúo a 10 meses, tope 10 %: 100 contable, 60 elegible, 5 deducible.
  v_r := public.asset_save(jsonb_build_object('name', 'Vitrina CI', 'category_id', pg_temp.cat('furniture'),
           'branch_id', (select id from public.branches where is_default limit 1), 'cost', 1000, 'residual_value', 0,
           'revaluation_amount', 400, 'useful_life_months', 10, 'available_for_use_on', '2025-01-01'));
  if pg_temp.sched((v_r->>'id')::uuid, 1) <> '100.00/5.00/55.00/40.00' then
    raise exception 'vitrina con revalúo: %', pg_temp.sched((v_r->>'id')::uuid, 1);
  end if;

  -- 7) El terreno no se deprecia; una categoría nueva nace con su clase.
  v_land := pg_temp.asset('Terreno CI', 'land', 50000, 0, null, date '2025-01-01');
  if exists (select 1 from public.asset_schedule(v_land))
     or (select useful_life_months from public.fixed_assets where id = v_land) is not null then
    raise exception 'el terreno se deprecia';
  end if;
  v_r := public.asset_category_save(jsonb_build_object('name', 'Hornos CI', 'fiscal_class', 'machinery', 'default_life_months', 120));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'no se creó la categoría: %', v_r;
  end if;
  if public.asset_category_save(jsonb_build_object('name', 'hornos ci', 'fiscal_class', 'it', 'default_life_months', 36))->>'error'
       is distinct from 'duplicate' then
    raise exception 'categoría repetida';
  end if;
  if public.asset_category_save(jsonb_build_object('name', 'Sin clase', 'fiscal_class', 'otra', 'default_life_months', 36))->>'error'
       is distinct from 'invalid_input' then
    raise exception 'categoría sin clase fiscal';
  end if;
  if public.asset_category_save(jsonb_build_object('id', pg_temp.cat('machinery'), 'name', 'Maquinaria', 'fiscal_class', 'it'))->>'error'
       is distinct from 'invalid_state' then
    raise exception 'la clase cambió con bienes';
  end if;

  -- 8) Validaciones del bien y el aviso del umbral.
  if public.asset_save(jsonb_build_object('name', 'Mal', 'category_id', pg_temp.cat('it'),
       'branch_id', (select id from public.branches where is_default limit 1), 'cost', 100, 'residual_value', 100,
       'useful_life_months', 36, 'available_for_use_on', '2025-01-01'))->>'error' is distinct from 'invalid_input' then
    raise exception 'residual igual al costo';
  end if;
  if public.asset_save(jsonb_build_object('name', 'Mal', 'category_id', pg_temp.cat('it'),
       'branch_id', (select id from public.branches where is_default limit 1), 'cost', 100,
       'useful_life_months', 36, 'available_for_use_on', v_today + 1))->>'error' is distinct from 'invalid_input' then
    raise exception 'disponible en el futuro';
  end if;
  if public.asset_save(jsonb_build_object('name', 'Mal', 'category_id', pg_temp.cat('it'),
       'branch_id', (select id from public.branches where is_default limit 1), 'cost', 100,
       'useful_life_months', 36, 'available_for_use_on', '2025-01-01', 'invoice_access_key', repeat('1', 48)))->>'error'
       is distinct from 'invalid_input' then
    raise exception 'clave de acceso de 48 dígitos';
  end if;
  v_r := public.asset_save(jsonb_build_object('name', 'Calculadora CI', 'category_id', pg_temp.cat('it'),
           'branch_id', (select id from public.branches where is_default limit 1), 'cost', 25,
           'useful_life_months', 36, 'available_for_use_on', '2025-01-01'));
  if v_r->>'ok' is distinct from 'true' or v_r->>'warning' is null then
    raise exception 'sin aviso del umbral: %', v_r;
  end if;

  -- 9) La lista y el resumen.
  v_r := public.asset_list('{}'::jsonb);
  if (v_r->>'total')::int <> 11 or (select count(*) from jsonb_array_elements(v_r->'assets') a where a->>'code' = 'AF-0001') <> 1 then
    raise exception 'lista: %', v_r->>'total';
  end if;
  v_r := public.asset_list(jsonb_build_object('q', 'horno'));
  if (v_r->>'total')::int <> 1 then
    raise exception 'búsqueda: %', v_r->>'total';
  end if;
  v_r := public.asset_overview();
  if v_r->>'next_period' <> '2025-05-01' or jsonb_array_length(v_r->'periods') <> 4
     or (v_r->'counts'->>'active')::int <> 11
     or (select count(*) from jsonb_array_elements(v_r->'by_class')) < 4 then
    raise exception 'resumen: % · %', v_r->>'next_period', v_r->'counts';
  end if;
  -- Un empleado sin permiso tampoco lee las tablas por la API.
  perform pg_temp.as_user(v_emp);
  set local role authenticated;
  if exists (select 1 from public.fixed_assets) then
    raise exception 'un empleado leyó los bienes por la API';
  end if;
  reset role;
  perform pg_temp.as_user(v_acct);
  set local role authenticated;
  if (select count(*) from public.fixed_assets) <> 11 then
    raise exception 'contabilidad no leyó los bienes por la API';
  end if;
  reset role;
  -- D92 (F-320; LRTI art. 10 num. 18), después de las cuentas de la lista:
  -- bajo el tope, un vehículo de antes de 2023 deduce como los demás bienes
  -- de antes de 2023 (sin diferido: 300 contable, 20 % anual = 333,33 de
  -- tope); sobre el tope, nada.
  perform pg_temp.as_user(v_owner);
  v_veh3 := pg_temp.asset('Camioneta vieja CI', 'vehicles', 20000, 2000, 60, date '2022-06-01', '{"vehicle_appraisal": 20000}');
  if pg_temp.sched(v_veh3, 1) is distinct from '300.00/300.00/0.00/0.00'
     or exists (select 1 from public.asset_schedule(v_veh3) where month_index > 60) then
    raise exception 'camioneta de 2022 bajo el tope: %', pg_temp.sched(v_veh3, 1);
  end if;
  v_veh4 := pg_temp.asset('Camioneta vieja cara CI', 'vehicles', 40000, 4000, 60, date '2022-06-01', '{"vehicle_appraisal": 40000}');
  if pg_temp.sched(v_veh4, 1) is distinct from '600.00/0.00/0.00/600.00'
     or exists (select 1 from public.asset_schedule(v_veh4) where month_index > 60) then
    raise exception 'camioneta de 2022 sobre el tope: %', pg_temp.sched(v_veh4, 1);
  end if;
  raise notice 'G15a activos fijos (1): OK';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) G15b: la baja (meses previos cerrados, cifras congeladas, sin deshacer),
--    los documentos (preparar, revisar, liberar, abrir con motivo,
--    descartar, borrar vencidos), el cierre del ejercicio con el impuesto
--    diferido, los reportes, la toma física y los asientos en borrador del
--    libro diario (depreciación, baja e impuesto diferido).
-- ---------------------------------------------------------------------
-- El borrador que recibió un origen y sus líneas como texto (como en
-- verificar-contabilidad.sql).
create or replace function pg_temp.draft_of(p_type text, p_id text)
returns uuid language sql as $$
  select sp.entry_id from public.journal_source_postings sp join public.journal_entries e on e.id = sp.entry_id
   where sp.source_type = p_type and sp.source_id = p_id and e.status = 'draft' limit 1;
$$;
create or replace function pg_temp.lines_of(p_entry uuid)
returns text language sql as $$
  select string_agg(coalesce(l.role, 'account:' || a.code) || case when l.debit > 0 then ' D ' || l.debit else ' H ' || l.credit end,
                    ' · ' order by l.line_no)
    from public.journal_lines l join public.ledger_accounts a on a.id = l.account_id where l.entry_id = p_entry;
$$;
create or replace function pg_temp.approve_all()
returns int language plpgsql as $$
declare v_r jsonb;
begin
  v_r := public.acct_approve_entries(jsonb_build_object('ids',
           (select coalesce(jsonb_agg(id), '[]'::jsonb) from public.journal_entries where status = 'draft')));
  if v_r->>'ok' is distinct from 'true' or jsonb_array_length(v_r->'rejected') > 0 then
    raise exception 'no se aprobó todo: %', v_r;
  end if;
  return (v_r->>'approved')::int;
end $$;

begin;
set local session_replication_role = replica;
delete from public.deferred_tax_ledger;
delete from public.asset_year_closes;
delete from public.asset_count_items;
delete from public.asset_counts;
delete from public.asset_documents;
delete from public.asset_disposals;
delete from public.asset_depreciation_lines;
delete from public.depreciation_periods;
delete from public.asset_events;
delete from public.fixed_assets;
update public.asset_settings set start_period = null, capitalization_threshold = null, deferred_tax_rate = 25;
-- Sin libros ni datos operativos previos (la e2e local deja asientos).
delete from public.journal_lines;
delete from public.journal_source_postings;
delete from public.journal_source_accounts;
delete from public.journal_entries;
delete from public.journal_counters;
delete from public.accounting_periods;
update public.accounting_settings set start_date = null, last_synced_at = null, last_sync_result = null;
delete from public.order_delivery;
delete from public.order_events;
delete from public.order_items;
delete from public.orders;
delete from public.cash_movements;
delete from public.cash_sessions;
delete from public.purchases;
delete from public.expenses;
set local session_replication_role = origin;
do $$
declare
  v_owner  uuid := pg_temp.mk_admin();
  v_entity uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_k      uuid;
  v_pos    uuid;
  v_mesa   uuid;
  v_old    uuid;
  v_doc    uuid;
  v_e      uuid;
  v_per    uuid;
  v_r      jsonb;
  v_m      date;
  v_n      int;
begin
  perform pg_temp.as_user(v_owner);
  update public.module_switches set enabled = true where key in ('module_activos', 'module_contabilidad');
  update public.accounting_settings set start_date = date '2025-01-01' where tenant_id = public.current_tenant_id();
  if exists (select 1 from public.ledger_roles r where not exists (select 1 from public.ledger_role_accounts m
               where m.tenant_id = public.current_tenant_id() and m.role = r.key)) then
    raise exception 'G15b: quedó un rol sin cuenta: %', (select string_agg(r.key, ', ') from public.ledger_roles r
      where not exists (select 1 from public.ledger_role_accounts m where m.tenant_id = public.current_tenant_id() and m.role = r.key));
  end if;
  v_r := public.asset_settings_save(jsonb_build_object('start_period', '2025-01-01'));
  v_k := pg_temp.asset('Cocina industrial CI', 'machinery', 5700, 300, 96, date '2025-01-01');
  v_pos := pg_temp.asset('POS CI', 'it', 1200, 0, 36, date '2025-01-01');
  v_mesa := pg_temp.asset('Mesa CI', 'furniture', 600, 0, 120, date '2025-01-01');

  -- 1) La baja pide los meses anteriores cerrados.
  v_r := public.asset_dispose(jsonb_build_object('id', v_pos, 'kind', 'sale', 'disposed_on', '2025-04-10', 'sale_price', 500));
  if v_r->>'error' is distinct from 'invalid_state' then
    raise exception 'la baja no pidió cerrar los meses: %', v_r;
  end if;
  for v_m in select generate_series(date '2025-01-01', date '2025-03-01', interval '1 month')::date loop
    v_r := pg_temp.close_month(v_m);
    if v_r->>'ok' is distinct from 'true' or (v_r->>'lines')::int <> 3 then
      raise exception 'cierre de %: %', v_m, v_r;
    end if;
  end loop;
  -- 1b) D91 (F-321): con enero a marzo cerrados, una baja de febrero no
  --     entra (congelaría la depreciación de marzo): va desde abril, y el
  --     bien sigue activo y sin baja.
  v_r := public.asset_dispose(jsonb_build_object('id', v_mesa, 'kind', 'scrap', 'disposed_on', '2025-02-15'));
  if v_r->>'error' is distinct from 'invalid_state' or v_r->>'message' not like '%02/2025%'
     or v_r->>'message' not like '%04/2025%'
     or (select status from public.fixed_assets where id = v_mesa) <> 'active'
     or exists (select 1 from public.asset_disposals where asset_id = v_mesa) then
    raise exception 'una baja en un mes cerrado pasó: %', v_r;
  end if;
  -- 2) El libro diario: enero trae un borrador de depreciación que cuadra
  --    (56,25 + 33,33 + 5,00 = 94,58), con el aviso de lo no deducible.
  v_r := public.acct_generate(jsonb_build_object('from', '2025-01-01', 'to', '2025-01-31'));
  if v_r->>'ok' is distinct from 'true' or (v_r->>'synced')::int <> 1 then
    raise exception 'generar enero: %', v_r;
  end if;
  select id into v_per from public.depreciation_periods where period = date '2025-01-01' and legal_entity_id = v_entity;
  v_e := pg_temp.draft_of('depreciation_period', v_per::text);
  if v_e is null or pg_temp.lines_of(v_e) <> 'depreciation_expense D 94.58 · accumulated_depreciation H 94.58'
     or (select family from public.journal_entries where id = v_e) <> 'depreciation'
     or (select entry_date from public.journal_entries where id = v_e) <> date '2025-01-31'
     or (select jsonb_array_length(warnings) from public.journal_entries where id = v_e) <> 1 then
    raise exception 'borrador de enero: %', pg_temp.lines_of(v_e);
  end if;
  if pg_temp.approve_all() <> 1 then raise exception 'no se aprobó enero'; end if;
  v_r := public.acct_generate(jsonb_build_object('from', '2025-01-01', 'to', '2025-01-31'));
  if (v_r->>'synced')::int <> 0 then
    raise exception 'enero cambió al regenerar: %', v_r;
  end if;

  -- 3) La venta del POS el 10/04 por 500: 3 meses depreciados (99,99);
  --    valor en libros 1.100,01; pérdida 600,01; fiscal 1.101,00 (601,00);
  --    0,99 de temporaria abierta que se revierte.
  v_r := public.asset_dispose(jsonb_build_object('id', v_pos, 'kind', 'theft', 'disposed_on', '2025-04-10'));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'un robo sin denuncia pasó: %', v_r;
  end if;
  v_r := public.asset_dispose(jsonb_build_object('id', v_pos, 'kind', 'sale', 'disposed_on', '2025-04-10', 'sale_price', 500,
           'invoice_number', '001-001-000000777'));
  if v_r->>'ok' is distinct from 'true' or (v_r->>'book_value')::numeric <> 1100.01
     or (v_r->>'book_gain_loss')::numeric <> -600.01 or (v_r->>'fiscal_value')::numeric <> 1101.00
     or (v_r->>'fiscal_gain_loss')::numeric <> -601.00 or (v_r->>'temporary_reversed')::numeric <> 0.99 then
    raise exception 'venta del POS: %', v_r;
  end if;
  if (select status from public.fixed_assets where id = v_pos) <> 'disposed'
     or public.asset_dispose(jsonb_build_object('id', v_pos, 'kind', 'scrap', 'disposed_on', '2025-04-11'))->>'error'
        is distinct from 'invalid_state' then
    raise exception 'el POS se dio de baja dos veces';
  end if;
  begin
    delete from public.asset_disposals where asset_id = v_pos;
    raise exception 'se borró una baja';
  exception when check_violation then null;
  end;
  -- Un bien dado de baja solo cambia sus notas.
  v_r := public.asset_save(jsonb_build_object('id', v_pos, 'name', 'POS CI vendido', 'category_id', pg_temp.cat('it'),
           'branch_id', (select id from public.branches where is_default limit 1), 'cost', 1200, 'residual_value', 0,
           'useful_life_months', 36, 'available_for_use_on', '2025-01-01'));
  if v_r->>'error' is distinct from 'invalid_state' then
    raise exception 'un bien dado de baja cambió de nombre: %', v_r;
  end if;
  -- Abril: el POS ya no deprecia; el asiento de la baja cuadra.
  v_r := pg_temp.close_month(date '2025-04-01');
  if (v_r->>'lines')::int <> 2 then raise exception 'abril: %', v_r; end if;
  v_r := public.acct_generate(jsonb_build_object('from', '2025-04-01', 'to', '2025-04-30'));
  if (v_r->>'synced')::int <> 2 then raise exception 'generar abril: %', v_r; end if;
  v_e := pg_temp.draft_of('asset_event', 'disposal:' || v_pos);
  -- (al debe, en el orden de los roles del sistema: la pérdida antes que la acumulada)
  if v_e is null or pg_temp.lines_of(v_e) <>
       'unidentified_receipts D 500.00 · gain_loss_ppe D 600.01 · accumulated_depreciation D 99.99 · ppe_cost H 1200.00'
     or (select entry_date from public.journal_entries where id = v_e) <> date '2025-04-10'
     or (select family from public.journal_entries where id = v_e) <> 'assets' then
    raise exception 'asiento de la baja: %', pg_temp.lines_of(v_e);
  end if;

  -- 4) Los documentos: preparar, el archivo llega, queda en revisión, el
  --    dueño lo libera, se abre con motivo (huella) y se descarta.
  v_r := public.asset_document_prepare(jsonb_build_object('asset_id', v_k, 'doc_type', 'invoice', 'file_name', 'factura cocina.pdf',
           'mime', 'application/pdf', 'size', 12345));
  if v_r->>'ok' is distinct from 'true' or v_r->>'path' !~ ('^' || public.current_tenant_id() || '/' || v_k || '/invoice/[0-9a-f-]{36}\.pdf$') then
    raise exception 'preparar el documento: %', v_r;
  end if;
  v_doc := (v_r->>'id')::uuid;
  if public.asset_document_open(jsonb_build_object('id', v_doc, 'reason', 'ver la factura'))->>'error' is distinct from 'invalid_state' then
    raise exception 'se abrió un documento sin archivo';
  end if;
  v_r := public.asset_document_finalize_authorize(jsonb_build_object('id', v_doc));
  if v_r->>'ok' is distinct from 'true' or v_r->>'mime' <> 'application/pdf' then
    raise exception 'autorizar el cierre del documento: %', v_r;
  end if;
  v_r := public.asset_document_finalize(v_doc, jsonb_build_object('ok', true, 'sha256', repeat('a', 64), 'size', 12000));
  if v_r->>'status' <> 'pending_scan'
     or not exists (select 1 from public.asset_events where asset_id = v_k and event = 'document_added') then
    raise exception 'cerrar el documento: %', v_r;
  end if;
  if public.asset_document_open(jsonb_build_object('id', v_doc, 'reason', 'ver la factura'))->>'error' is distinct from 'invalid_state' then
    raise exception 'se abrió un documento en revisión';
  end if;
  v_r := public.asset_document_release(jsonb_build_object('id', v_doc, 'note', 'Revisado en el navegador'));
  if v_r->>'ok' is distinct from 'true' then raise exception 'liberar: %', v_r; end if;
  if public.asset_document_open(jsonb_build_object('id', v_doc, 'reason', 'ver'))->>'error' is distinct from 'invalid_input' then
    raise exception 'se abrió sin motivo';
  end if;
  v_r := public.asset_document_open(jsonb_build_object('id', v_doc, 'reason', 'Revisar la factura de la cocina'));
  if v_r->>'ok' is distinct from 'true' or v_r->>'path' is null
     or not exists (select 1 from public.audit_log where action = 'assets.document_opened' and target_id = v_doc::text) then
    raise exception 'abrir: %', v_r;
  end if;
  if (select count(*) from jsonb_array_elements(public.asset_documents_to_remove(50))) <> 0 then
    raise exception 'un documento vigente salió a borrar';
  end if;
  v_r := public.asset_document_discard(jsonb_build_object('id', v_doc, 'note', 'Se subió la factura equivocada'));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'descartar: %', v_r;
  end if;
  v_r := public.asset_documents_to_remove(50);
  if jsonb_array_length(v_r) <> 1 or v_r->0->>'id' <> v_doc::text then
    raise exception 'por borrar: %', v_r;
  end if;
  v_n := public.asset_documents_mark_removed(array[v_doc]);
  if v_n <> 1 or (select file_removed_at from public.asset_documents where id = v_doc) is null then
    raise exception 'marcar borrado: %', v_n;
  end if;

  -- 5) El cierre del ejercicio 2025: pide diciembre cerrado; luego el
  --    impuesto diferido: la cocina genera 105,00 (12 × 8,75); el POS generó
  --    0,99 y la venta lo revierte; al 25 %: 26,50 generado y 0,25 revertido.
  v_r := public.asset_close_year(jsonb_build_object('fiscal_year', 2025));
  if v_r->>'error' is distinct from 'invalid_state' then
    raise exception 'el ejercicio cerró sin diciembre: %', v_r;
  end if;
  for v_m in select generate_series(date '2025-05-01', date '2025-12-01', interval '1 month')::date loop
    v_r := pg_temp.close_month(v_m);
    if v_r->>'ok' is distinct from 'true' then raise exception 'cierre de %: %', v_m, v_r; end if;
  end loop;
  v_r := public.asset_close_year(jsonb_build_object('fiscal_year', 2025));
  if v_r->>'ok' is distinct from 'true'
     or (v_r->'entities'->0->>'temporary_generated')::numeric <> 105.99
     or (v_r->'entities'->0->>'temporary_reversed')::numeric <> 0.99
     or (v_r->'entities'->0->>'tax_generated')::numeric <> 26.50
     or (v_r->'entities'->0->>'tax_reversed')::numeric <> 0.25
     or (v_r->'entities'->0->>'assets')::int <> 2 then
    raise exception 'cierre del ejercicio: %', v_r;
  end if;
  if (select source from public.deferred_tax_ledger where asset_id = v_pos and fiscal_year = 2025) <> 'both'
     or (select source from public.deferred_tax_ledger where asset_id = v_k and fiscal_year = 2025) <> 'depreciation' then
    raise exception 'el libro del diferido no dice de dónde sale';
  end if;
  if public.asset_close_year(jsonb_build_object('fiscal_year', 2025))->>'error' is distinct from 'invalid_state' then
    raise exception 'el ejercicio cerró dos veces';
  end if;
  v_r := public.acct_generate(jsonb_build_object('from', '2025-12-01', 'to', '2025-12-31'));
  v_e := pg_temp.draft_of('asset_event', 'deferred:' || (select id from public.asset_year_closes where fiscal_year = 2025 and legal_entity_id = v_entity));
  if v_e is null or pg_temp.lines_of(v_e) <> 'deferred_tax_asset D 26.25 · deferred_tax_expense D 0.25 · deferred_tax_income H 26.50'
     or (select entry_date from public.journal_entries where id = v_e) <> date '2025-12-31' then
    raise exception 'asiento del diferido: %', pg_temp.lines_of(v_e);
  end if;

  -- 6) Los reportes de 2025.
  v_r := public.asset_reports(jsonb_build_object('fiscal_year', 2025));
  if v_r->>'ok' is distinct from 'true' or (v_r->>'months_closed')::int <> 12
     or (v_r->'reconciliation'->>'book_depreciation')::numeric <> 834.99
     or (v_r->'reconciliation'->>'deductible_depreciation')::numeric <> 729.00
     or (v_r->'reconciliation'->>'temporary_generated')::numeric <> 105.99
     or (v_r->'municipal'->>'net_fixed_assets')::numeric <> 5565.00
     or (select x->>'cost_close' from jsonb_array_elements(v_r->'movement') x where x->>'fiscal_class' = 'it') <> '0.00'
     or (select x->>'additions' from jsonb_array_elements(v_r->'movement') x where x->>'fiscal_class' = 'machinery') <> '5700.00'
     or jsonb_array_length(v_r->'disposals') <> 1 or v_r->'year_close'->>'tax_generated' <> '26.50' then
    raise exception 'reportes: % · %', v_r->'reconciliation', v_r->'municipal';
  end if;

  -- 7) La toma física: la cocina se ve por su QR, el POS ya no cuenta, la
  --    mesa queda faltante.
  v_r := public.asset_count_start(jsonb_build_object('fiscal_year', 2025));
  if v_r->>'ok' is distinct from 'true' then raise exception 'empezar la toma: %', v_r; end if;
  if public.asset_count_start(jsonb_build_object('fiscal_year', 2025))->>'error' is distinct from 'invalid_state' then
    raise exception 'dos tomas abiertas';
  end if;
  v_r := public.asset_count_scan(jsonb_build_object('code', 'af-0001'));
  if v_r->>'ok' is distinct from 'true' or (v_r->>'seen')::int <> 1 then raise exception 'escanear: %', v_r; end if;
  if (public.asset_count_scan(jsonb_build_object('code', 'AF-0001'))->>'already')::boolean is not true
     or public.asset_count_scan(jsonb_build_object('code', 'AF-0002'))->>'error' is distinct from 'invalid_state'
     or public.asset_count_scan(jsonb_build_object('code', 'AF-9999'))->>'error' is distinct from 'not_found' then
    raise exception 'escaneos repetidos, de baja o inexistentes';
  end if;
  v_r := public.asset_count_detail('{}'::jsonb);
  if jsonb_array_length(v_r->'count'->'seen') <> 1 or jsonb_array_length(v_r->'count'->'pending') <> 1 then
    raise exception 'detalle de la toma: %', v_r->'count';
  end if;
  v_r := public.asset_count_close('{}'::jsonb);
  if v_r->>'ok' is distinct from 'true' or (v_r->>'found')::int <> 1 or (v_r->>'missing')::int <> 1
     or not exists (select 1 from public.asset_events where asset_id = v_mesa and event = 'missing') then
    raise exception 'cerrar la toma: %', v_r;
  end if;
  begin
    update public.asset_counts set note = 'x';
    raise exception 'se cambió una toma cerrada';
  exception when check_violation then null;
  end;
  -- D91 (F-321): un bien de antes del primer mes del sistema (enero de 2025)
  -- no se da de baja con una fecha de antes: es saldo de apertura.
  perform pg_temp.as_user(v_owner);
  v_old := pg_temp.asset('Mesa vieja CI', 'furniture', 300, 0, 120, date '2024-06-01');
  v_r := public.asset_dispose(jsonb_build_object('id', v_old, 'kind', 'scrap', 'disposed_on', '2024-11-15'));
  if v_r->>'error' is distinct from 'invalid_state' or v_r->>'message' not like '%01/2025%saldo de apertura%'
     or (select status from public.fixed_assets where id = v_old) <> 'active' then
    raise exception 'una baja de antes del sistema pasó: %', v_r;
  end if;
  raise notice 'G15b bajas, documentos, diferido, reportes y toma (2): OK';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) Lote 4 (p3, migración 20261103123000): el primer ejercicio empieza a
--    mitad de año. Con el primer mes del sistema en julio de 2025 se
--    esperan seis meses (no doce), el ejercicio se cierra con diciembre
--    cerrado y el mensaje dice «hasta diciembre»; «Dep. inicial» es el
--    saldo al 30-jun-2025, también el del POS que entró en marzo (su costo
--    va en «Altas»): la depreciación final de cada clase es la acumulada de
--    asset_balances al 31-dic y el neto del movimiento da la base
--    municipal. Un ejercicio anterior al sistema no espera ningún mes. Y
--    las bajas de antes del primer mes del sistema (3g; son de antes de
--    D91, que hoy asset_dispose rechaza, así que van como dato): el horno,
--    dado de baja en abril sin meses cerrados, y la vitrina, dada de baja
--    en mayo pero registrada con julio a noviembre ya cerrados. Su costo
--    está en el inicio y en «Bajas»; su acumulada, en «Dep. inicial» y en
--    «Bajas», y su clase cierra con la acumulada de los bienes que siguen.
-- ---------------------------------------------------------------------
begin;
set local session_replication_role = replica;
delete from public.deferred_tax_ledger;
delete from public.asset_year_closes;
delete from public.asset_count_items;
delete from public.asset_counts;
delete from public.asset_documents;
delete from public.asset_disposals;
delete from public.asset_depreciation_lines;
delete from public.depreciation_periods;
delete from public.asset_events;
delete from public.fixed_assets;
update public.asset_settings set start_period = null, capitalization_threshold = null, deferred_tax_rate = 25;
set local session_replication_role = origin;
-- Una baja de antes de D91, guardada como dato con las cifras que congelaba
-- asset_dispose (asset_balances() del momento en que se registró). Con SET
-- y no con set_config(): en Supabase postgres no es superusuario, y
-- supautils le deja cambiar este parámetro con la orden SET.
create or replace function pg_temp.old_disposal(p_asset uuid, p_on date) returns void language plpgsql as $$
begin
  set local session_replication_role = replica;
  update public.fixed_assets set status = 'disposed', disposed_on = p_on where id = p_asset;
  insert into public.asset_disposals (asset_id, legal_entity_id, branch_id, kind, disposed_on, cost, book_accumulated,
    book_value, deductible_accumulated, fiscal_value, book_gain_loss, fiscal_gain_loss)
  select a.id, a.legal_entity_id, a.branch_id, 'scrap', p_on, a.cost, b.book_accumulated, a.cost - b.book_accumulated,
         b.deductible_accumulated, a.cost - a.revaluation_amount - b.deductible_accumulated,
         b.book_accumulated - a.cost, b.deductible_accumulated - (a.cost - a.revaluation_amount)
    from public.fixed_assets a join public.asset_balances() b on b.asset_id = a.id
   where a.id = p_asset;
  set local session_replication_role = origin;
end $$;
-- El movimiento de una clase fiscal en los reportes.
create or replace function pg_temp.movement(p_r jsonb, p_class text) returns jsonb language sql as $$
  select x from jsonb_array_elements(p_r->'movement') x where x->>'fiscal_class' = p_class;
$$;
do $$
declare
  v_owner   uuid := pg_temp.mk_admin();
  v_k       uuid;
  v_pos     uuid;
  v_mesa    uuid;
  v_horno   uuid;
  v_vitrina uuid;
  v_r       jsonb;
  v_m       date;
  v_bal     numeric;
  v_open    numeric;
  v_disp    numeric;
  v_x       jsonb;
  v_class   text;
  v_asset   uuid;
begin
  perform pg_temp.as_user(v_owner);
  update public.module_switches set enabled = true where key = 'module_activos';
  v_r := public.asset_settings_save(jsonb_build_object('start_period', '2025-07-01'));
  if v_r->>'ok' is distinct from 'true' then raise exception '3) el primer mes: %', v_r; end if;
  -- La cocina es de antes del ejercicio; el POS, de marzo (antes del primer
  -- mes del sistema); la mesa, de septiembre.
  v_k := pg_temp.asset('Cocina CI', 'machinery', 5700, 300, 96, date '2024-01-01');
  v_pos := pg_temp.asset('POS CI', 'it', 1200, 0, 36, date '2025-03-01');
  v_mesa := pg_temp.asset('Mesa CI', 'furniture', 600, 0, 120, date '2025-09-01');
  -- El horno y la vitrina son de 2024; el horno se dio de baja en abril de
  -- 2025, antes de cerrar ningún mes (3g).
  v_horno := pg_temp.asset('Horno CI', 'machinery', 2400, 0, 60, date '2024-01-01');
  v_vitrina := pg_temp.asset('Vitrina CI', 'furniture', 900, 0, 60, date '2024-06-01');
  perform pg_temp.old_disposal(v_horno, date '2025-04-15');

  -- 3a) Sin meses cerrados: 0 de 6, sin poder cerrar; el saldo inicial al 30-jun.
  v_r := public.asset_reports(jsonb_build_object('fiscal_year', 2025));
  if v_r->>'ok' is distinct from 'true' or (v_r->>'months_expected')::int is distinct from 6
     or (v_r->>'months_closed')::int is distinct from 0 or (v_r->>'year_ready')::boolean is not false
     or v_r->>'opening_at' is distinct from '2025-06-30' or v_r->>'first_period' is distinct from '2025-07-01' then
    raise exception '3a) los reportes sin meses: % · % · % · % · %', v_r->>'months_expected', v_r->>'months_closed',
      v_r->>'year_ready', v_r->>'opening_at', v_r->>'first_period';
  end if;

  -- 3b) Julio a noviembre cerrados: el ejercicio todavía no cierra, y el
  --     mensaje pide diciembre, no doce meses.
  for v_m in select generate_series(date '2025-07-01', date '2025-11-01', interval '1 month')::date loop
    v_r := pg_temp.close_month(v_m);
    if v_r->>'ok' is distinct from 'true' then raise exception '3b) cierre de %: %', v_m, v_r; end if;
  end loop;
  v_r := public.asset_close_year(jsonb_build_object('fiscal_year', 2025));
  if v_r->>'error' is distinct from 'invalid_state' or v_r->>'message' not like '%2025 hasta diciembre%'
     or v_r->>'message' like '%doce%' then
    raise exception '3b) el cierre sin diciembre: %', v_r;
  end if;
  v_r := public.asset_reports(jsonb_build_object('fiscal_year', 2025));
  if (v_r->>'months_closed')::int is distinct from 5 or (v_r->>'year_ready')::boolean is not false then
    raise exception '3b) los reportes con cinco meses: % · %', v_r->>'months_closed', v_r->>'year_ready';
  end if;
  -- La vitrina se depreció de julio a noviembre y entonces se registró su
  -- baja de mayo (3g): diciembre ya no la deprecia.
  if (select count(*) from public.asset_depreciation_lines where asset_id = v_vitrina) is distinct from 5::bigint
     or exists (select 1 from public.asset_depreciation_lines where asset_id = v_horno) then
    raise exception '3g) las líneas antes de la baja de la vitrina: %',
      (select count(*) from public.asset_depreciation_lines where asset_id = v_vitrina);
  end if;
  perform pg_temp.old_disposal(v_vitrina, date '2025-05-10');

  -- 3c) Con diciembre: seis de seis y se puede cerrar.
  v_r := pg_temp.close_month(date '2025-12-01');
  if v_r->>'ok' is distinct from 'true' then raise exception '3c) cierre de diciembre: %', v_r; end if;
  v_r := public.asset_reports(jsonb_build_object('fiscal_year', 2025));
  if (v_r->>'months_closed')::int is distinct from 6 or (v_r->>'months_expected')::int is distinct from 6
     or (v_r->>'year_ready')::boolean is not true then
    raise exception '3c) los reportes con diciembre: % de % · %', v_r->>'months_closed', v_r->>'months_expected',
      v_r->>'year_ready';
  end if;

  -- 3d) El POS de marzo: su saldo de apertura (marzo a junio) está en «Dep.
  --     inicial» y su clase cierra con la acumulada de asset_balances.
  select opening_book into v_open from public.asset_balances(date '2025-06-30') where asset_id = v_pos;
  select book_accumulated into v_bal from public.asset_balances(date '2025-12-31') where asset_id = v_pos;
  if v_open is null or v_open <= 0 then
    raise exception '3d) el POS no tiene saldo de apertura: %', v_open;
  end if;
  if (select (x->>'dep_open')::numeric from jsonb_array_elements(v_r->'movement') x where x->>'fiscal_class' = 'it')
       is distinct from v_open
     or (select (x->>'dep_close')::numeric from jsonb_array_elements(v_r->'movement') x where x->>'fiscal_class' = 'it')
       is distinct from v_bal
     or (select (x->>'additions')::numeric from jsonb_array_elements(v_r->'movement') x where x->>'fiscal_class' = 'it')
       is distinct from 1200.00 then
    raise exception '3d) la clase del POS: % (apertura %, al 31-dic %)',
      (select x from jsonb_array_elements(v_r->'movement') x where x->>'fiscal_class' = 'it'), v_open, v_bal;
  end if;
  -- 3e) El neto del movimiento es la base municipal (los mismos bienes al 31-dic).
  if (select sum((x->>'net_close')::numeric) from jsonb_array_elements(v_r->'movement') x)
       is distinct from (v_r->'municipal'->>'net_fixed_assets')::numeric then
    raise exception '3e) el neto del movimiento % no da la base municipal %',
      (select sum((x->>'net_close')::numeric) from jsonb_array_elements(v_r->'movement') x),
      v_r->'municipal'->>'net_fixed_assets';
  end if;
  v_r := public.asset_close_year(jsonb_build_object('fiscal_year', 2025));
  if v_r->>'ok' is distinct from 'true' then raise exception '3e) el cierre con diciembre: %', v_r; end if;

  -- 3f) Un ejercicio anterior al sistema no espera meses ni se cierra; el
  --     siguiente espera los doce y su saldo inicial es el 31-dic.
  v_r := public.asset_reports(jsonb_build_object('fiscal_year', 2024));
  if (v_r->>'months_expected')::int is distinct from 0 or (v_r->>'year_ready')::boolean is not false
     or v_r->>'opening_at' is distinct from '2023-12-31' or v_r->'first_period' is distinct from 'null'::jsonb then
    raise exception '3f) 2024: % · % · %', v_r->>'months_expected', v_r->>'year_ready', v_r->>'opening_at';
  end if;
  v_r := public.asset_reports(jsonb_build_object('fiscal_year', 2026));
  if (v_r->>'months_expected')::int is distinct from 12 or v_r->>'opening_at' is distinct from '2025-12-31' then
    raise exception '3f) 2026: % · %', v_r->>'months_expected', v_r->>'opening_at';
  end if;

  -- 3g) Las bajas de antes del primer mes del sistema: cada una sale en
  --     «Dep. inicial» con su acumulada al 30-jun (la del calendario anterior
  --     al primer mes) y en «Bajas» con la que congeló; la de la vitrina
  --     incluye julio a noviembre, que van en el cargo del año. Su clase
  --     cierra con la acumulada al 31-dic de los bienes que siguen.
  v_r := public.asset_reports(jsonb_build_object('fiscal_year', 2025));
  for v_class, v_asset in select * from (values ('machinery', v_horno), ('furniture', v_vitrina)) t(c, a) loop
    v_x := pg_temp.movement(v_r, v_class);
    select coalesce(sum(b.book_accumulated), 0) into v_bal
      from public.fixed_assets a
      join public.asset_categories c on c.id = a.category_id
      join public.asset_balances(date '2025-12-31') b on b.asset_id = a.id
     where c.fiscal_class = v_class and a.available_for_use_on <= date '2025-12-31' and a.disposed_on is null;
    select coalesce(sum(b.book_accumulated), 0) into v_open
      from public.fixed_assets a
      join public.asset_categories c on c.id = a.category_id
      join public.asset_balances(date '2025-06-30') b on b.asset_id = a.id
     where c.fiscal_class = v_class and a.available_for_use_on <= date '2025-06-30';
    select d.book_accumulated into v_disp from public.asset_disposals d where d.asset_id = v_asset;
    if (v_x->>'dep_close')::numeric is distinct from v_bal or (v_x->>'dep_open')::numeric is distinct from v_open
       or (v_x->>'dep_disposed')::numeric is distinct from v_disp
       or (v_x->>'disposals_cost')::numeric is distinct from (select cost from public.fixed_assets where id = v_asset)
       or (v_x->>'assets_open')::int is distinct from (case v_class when 'machinery' then 2 else 1 end)
       or (v_x->>'assets_close')::int is distinct from 1 then
      raise exception '3g) la clase % con la baja de antes del sistema: % (apertura %, baja %, al 31-dic %)',
        v_class, v_x, v_open, v_disp, v_bal;
    end if;
  end loop;
  -- La vitrina se registró con meses cerrados: lo que congeló es más que su
  -- apertura, y la diferencia es su cargo de julio a noviembre.
  if (select d.book_accumulated from public.asset_disposals d where d.asset_id = v_vitrina)
       is distinct from (select b.book_accumulated from public.asset_balances(date '2025-06-30') b where b.asset_id = v_vitrina)
                        + (select sum(l.book_amount) from public.asset_depreciation_lines l where l.asset_id = v_vitrina) then
    raise exception '3g) la baja de la vitrina no es su apertura más julio a noviembre';
  end if;
  raise notice 'Lote 4 (p3) el primer ejercicio a mitad de año (3): OK';
end $$;
rollback;
