-- =====================================================================
-- Platos que se venden solo ciertos días (D126, migración 20261105110000)
-- · pruebas como postgres (CI). Cada bloque va en una transacción que se
-- deshace.
--
-- 1) La columna y el texto: available_weekdays acepta null o de 1 a 7 días
--    entre 0 (domingo) y 6; menu_weekdays_text dice «los sábados y
--    domingos», de lunes a domingo, y «todos los días».
-- 2) create_order del público: un plato fuera de su día responde
--    item_not_on_day con el mensaje de sus días y no escribe nada (también
--    por la API con el rol anon); en su día entra; sin días (null), siempre.
--    El dueño y el personal con orders.create registran igual.
-- 3) Una reserva se juzga por el día reservado, no por hoy: la directa
--    (create_order) y la de cuentas (create_reservation).
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    case when p_uid is null then ''
         else json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text end, true);
$$;
create or replace function pg_temp.mk_user() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'd126-' || v_id || '@ci.test');
  return v_id;
end $$;
create or replace function pg_temp.mk_admin() returns uuid language plpgsql as $$
declare v_id uuid := pg_temp.mk_user();
begin
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- Personal con solo orders.create en la sucursal principal.
create or replace function pg_temp.mk_staff() returns uuid language plpgsql as $$
declare v_id uuid := pg_temp.mk_user(); v_role uuid;
begin
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA personal D126', 'd126-' || v_id || '@ci.test', 'active', false);
  insert into public.roles (name) values ('PRUEBA rol D126 ' || v_id) returning id into v_role;
  insert into public.role_permissions (role_id, permission_key) values (v_role, 'orders.create');
  insert into public.staff_roles (user_id, role_id, branch_id) values (v_id, v_role, public.default_branch_id());
  return v_id;
end $$;
-- Sin límites de intentos, el local abierto todo el día (D123: lo que se
-- prueba no es el horario) y una cuenta para transferir (D82, las reservas).
create or replace function pg_temp.reset() returns void language plpgsql as $$
begin
  insert into public.app_settings (key, value)
  values ('rate_limits_disabled_until', to_jsonb((now() + interval '1 hour')::text))
  on conflict (key) do update set value = excluded.value;
  update public.business_hours set opens_at = '00:00', closes_at = '00:00', closed = false
   where tenant_id = public.current_tenant_id();
  delete from public.app_settings where key = 'closed_on_holidays';
  delete from public.business_hours_exceptions where tenant_id = public.current_tenant_id();
  insert into public.payment_settings (id, bank, account_type, account_number, holder_name)
  values (1, 'PRUEBA Banco D126', 'Ahorros', '0000001260', 'PRUEBA Titular D126')
  on conflict (id) do nothing;
  perform pg_temp.as_user(null);
end $$;
-- Hoy en Quito y su día de la semana (0 = domingo).
create or replace function pg_temp.today() returns date language sql stable as $$
  select (now() at time zone 'America/Guayaquil')::date;
$$;
create or replace function pg_temp.dow(p_day date) returns smallint language sql immutable as $$
  select extract(dow from p_day)::smallint;
$$;
-- Los seis días de la semana que no son ese.
create or replace function pg_temp.all_but(p_dow smallint) returns smallint[] language sql immutable as $$
  select array_agg(d::smallint order by d) from generate_series(0, 6) d where d <> p_dow;
$$;
-- Un plato sin receta (no toca el stock) que se vende esos días.
create or replace function pg_temp.dish(p_days smallint[]) returns uuid language sql as $$
  insert into public.menu_items (name, category, price, is_active, available_weekdays)
  values ('PRUEBA D126 sopa', 'entradas', 6.5, true, p_days) returning id;
$$;
create or replace function pg_temp.body(p_phone text) returns jsonb language sql as $$
  select jsonb_build_object(
    'customer_name', 'PRUEBA D126', 'customer_phone', p_phone, 'order_type', 'restaurante',
    'payment_method', 'efectivo', 'table_number', 3, 'billing_type', 'consumidor_final',
    'consent_version', (select value #>> '{}' from public.app_settings where key = 'privacy_version'));
$$;
-- Una reserva directa por create_order para ese día, a las 13:00 de Quito.
create or replace function pg_temp.direct_reservation(p_dish uuid, p_day date) returns jsonb language sql as $$
  select public.create_order(
    jsonb_build_object(
      'customer_name', 'PRUEBA D126 directa', 'customer_phone', '0990001262', 'order_type', 'reserva',
      'payment_method', 'transferencia', 'people_count', 2, 'billing_type', 'consumidor_final',
      'reservation_at', (p_day + time '13:00') at time zone 'America/Guayaquil',
      'consent_version', (select value #>> '{}' from public.app_settings where key = 'privacy_version')),
    jsonb_build_array(jsonb_build_object('menu_item_id', p_dish)));
$$;
-- Una reserva de la web con una cuenta para ese día (create_reservation).
create or replace function pg_temp.web_reservation(p_dish uuid, p_day date) returns jsonb language sql as $$
  select public.create_reservation(
    jsonb_build_object(
      'client_ref', gen_random_uuid(),
      'customer_name', 'PRUEBA D126 reserva',
      'customer_phone', '0990' || lpad(floor(random() * 1000000)::int::text, 6, '0'),
      'reservation_at', (p_day + time '13:00') at time zone 'America/Guayaquil', 'people_count', 4,
      'advance_plan', 'total', 'payment_method', 'transferencia',
      'consent_version', (select value #>> '{}' from public.app_settings where key = 'privacy_version')),
    jsonb_build_array(jsonb_build_object('name', 'Ana', 'items',
      jsonb_build_array(jsonb_build_object('menu_item_id', p_dish, 'quantity', 1)))));
$$;

-- ---------------------------------------------------------------------
-- 1) La columna y el texto de los días
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_dish uuid;
begin
  perform pg_temp.reset();
  if public.menu_weekdays_text(array[6, 0]::smallint[]) <> 'los sábados y domingos'
     or public.menu_weekdays_text(array[5, 3, 1]::smallint[]) <> 'los lunes, miércoles y viernes'
     or public.menu_weekdays_text(array[0]::smallint[]) <> 'los domingos'
     or public.menu_weekdays_text(array[0, 1, 2, 3, 4, 5, 6]::smallint[]) <> 'todos los días' then
    raise exception 'FALLA §1a: el texto de los días: % / % / % / %',
      public.menu_weekdays_text(array[6, 0]::smallint[]), public.menu_weekdays_text(array[5, 3, 1]::smallint[]),
      public.menu_weekdays_text(array[0]::smallint[]), public.menu_weekdays_text(array[0, 1, 2, 3, 4, 5, 6]::smallint[]);
  end if;
  v_dish := pg_temp.dish(null);
  begin
    update public.menu_items set available_weekdays = array[7]::smallint[] where id = v_dish;
    raise exception 'FALLA §1b: el día 7 no existe';
  exception when check_violation then null;
  end;
  begin
    update public.menu_items set available_weekdays = '{}'::smallint[] where id = v_dish;
    raise exception 'FALLA §1c: una lista vacía no es «todos los días» (eso es null)';
  exception when check_violation then null;
  end;
  update public.menu_items set available_weekdays = array[6, 0]::smallint[] where id = v_dish;
  if has_function_privilege('anon', 'public.menu_weekdays_text(smallint[])', 'execute')
     or has_function_privilege('authenticated', 'public.menu_weekdays_text(smallint[])', 'execute') then
    raise exception 'FALLA §1d: menu_weekdays_text es interna';
  end if;
  raise notice 'OK §1: available_weekdays (null o de 1 a 7 días) y «los sábados y domingos»';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) El pedido de hoy: el público, la API, el dueño y el personal
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_today  smallint := pg_temp.dow(pg_temp.today());
  v_dish   uuid;
  v_admin  uuid := pg_temp.mk_admin();
  v_staff  uuid := pg_temp.mk_staff();
  v_orders bigint;
  v_body   jsonb;
  r        jsonb;
begin
  perform pg_temp.reset();
  v_dish := pg_temp.dish(pg_temp.all_but(v_today));
  v_orders := (select count(*) from public.orders);
  r := public.create_order(pg_temp.body('0990001261'), jsonb_build_array(jsonb_build_object('menu_item_id', v_dish)));
  if r->>'error' is distinct from 'item_not_on_day'
     or r->>'message' not like 'PRUEBA D126 sopa solo se vende los %.'
     or (select count(*) from public.orders) <> v_orders then
    raise exception 'FALLA §2a: fuera de su día, item_not_on_day con sus días y sin escribir nada: %', r;
  end if;
  -- Por la API con la clave publicable (el rol anon), igual. El cuerpo se
  -- arma como postgres (anon no lee app_settings); solo la llamada va con anon.
  v_body := pg_temp.body('0990001263');
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  r := public.create_order(v_body, jsonb_build_array(jsonb_build_object('menu_item_id', v_dish)));
  reset role;
  if r->>'error' is distinct from 'item_not_on_day' or (select count(*) from public.orders) <> v_orders then
    raise exception 'FALLA §2b: por la API (anon), fuera de su día no entra: %', r;
  end if;
  perform pg_temp.as_user(null);
  -- En su día entra; sin días, siempre.
  update public.menu_items set available_weekdays = array[v_today] where id = v_dish;
  r := public.create_order(pg_temp.body('0990001264'), jsonb_build_array(jsonb_build_object('menu_item_id', v_dish)));
  if (r->>'ok')::boolean is not true then
    raise exception 'FALLA §2c: en su día el público lo pide: %', r;
  end if;
  update public.menu_items set available_weekdays = null where id = v_dish;
  r := public.create_order(pg_temp.body('0990001265'), jsonb_build_array(jsonb_build_object('menu_item_id', v_dish)));
  if (r->>'ok')::boolean is not true then
    raise exception 'FALLA §2d: sin días (null) se vende siempre: %', r;
  end if;
  -- El dueño y el personal registran igual (el panel avisa).
  update public.menu_items set available_weekdays = pg_temp.all_but(v_today) where id = v_dish;
  perform pg_temp.as_user(v_admin);
  r := public.create_order(jsonb_build_object('customer_name', 'PRUEBA D126 dueño', 'order_type', 'para_llevar',
                                              'payment_method', 'efectivo'),
                           jsonb_build_array(jsonb_build_object('menu_item_id', v_dish)));
  if (r->>'ok')::boolean is not true then
    raise exception 'FALLA §2e: el dueño registra un plato fuera de su día: %', r;
  end if;
  perform pg_temp.as_user(v_staff);
  r := public.create_order(jsonb_build_object('customer_name', 'PRUEBA D126 personal', 'order_type', 'para_llevar',
                                              'payment_method', 'efectivo'),
                           jsonb_build_array(jsonb_build_object('menu_item_id', v_dish)));
  if (r->>'ok')::boolean is not true then
    raise exception 'FALLA §2f: el personal con orders.create registra un plato fuera de su día: %', r;
  end if;
  perform pg_temp.as_user(null);
  raise notice 'OK §2: el público no pide un plato fuera de su día (también por la API); el dueño y el personal sí';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) Una reserva se juzga por el día reservado
-- ---------------------------------------------------------------------
begin;
do $$
declare
  -- El próximo miércoles (a 7 días como mucho): la sopa es de fin de semana.
  v_wed   date := pg_temp.today() + ((3 - pg_temp.dow(pg_temp.today()) + 6) % 7 + 1);
  v_dish  uuid;
  r       jsonb;
begin
  perform pg_temp.reset();
  if pg_temp.dow(v_wed) <> 3 then
    raise exception 'el día de prueba no es miércoles: %', v_wed;
  end if;
  v_dish := pg_temp.dish(array[6, 0]::smallint[]);
  r := pg_temp.direct_reservation(v_dish, v_wed);
  if r->>'error' is distinct from 'item_not_on_day'
     or r->>'message' <> 'PRUEBA D126 sopa solo se vende los sábados y domingos.' then
    raise exception 'FALLA §3a: la reserva directa para un miércoles no lleva la sopa del fin de semana: %', r;
  end if;
  r := pg_temp.web_reservation(v_dish, v_wed);
  if r->>'error' is distinct from 'item_not_on_day' then
    raise exception 'FALLA §3b: la reserva de cuentas para un miércoles tampoco: %', r;
  end if;
  if exists (select 1 from public.reservations where holder_name = 'PRUEBA D126 reserva') then
    raise exception 'FALLA §3c: la reserva rechazada no queda escrita';
  end if;
  -- Para un día suyo entra, sea hoy el día que sea.
  update public.menu_items set available_weekdays = array[3]::smallint[] where id = v_dish;
  r := pg_temp.direct_reservation(v_dish, v_wed);
  if (r->>'ok')::boolean is not true then
    raise exception 'FALLA §3d: la reserva directa para su día entra: %', r;
  end if;
  r := pg_temp.web_reservation(v_dish, v_wed);
  if (r->>'ok')::boolean is not true then
    raise exception 'FALLA §3e: la reserva de cuentas para su día entra: %', r;
  end if;
  raise notice 'OK §3: una reserva se juzga por el día reservado (la directa y la de cuentas)';
end $$;
rollback;
