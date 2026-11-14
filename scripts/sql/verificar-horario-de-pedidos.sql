-- =====================================================================
-- Los pedidos de la web, solo dentro del horario (D123, migración
-- 20261104170000) · pruebas como postgres (CI). Cada bloque va en una
-- transacción que se deshace.
--
-- 1) branch_hours_state con instantes fijos (hora de Quito): dentro y fuera,
--    la apertura cuenta y el cierre no, un cierre pasada la medianoche
--    (viernes 18:00 a 02:00) es del día que abre aunque el sábado esté
--    cerrado, el día entero (00:00 a 00:00), un día sin fila y sin ninguna
--    fila (no_hours: no se frena nada).
-- 2) Los feriados: con «Cerrar en los feriados» apagado no cambian nada;
--    encendido, la franja que abre en un feriado nacional no cuenta (la del
--    día anterior que pasa la medianoche, sí), y uno del cantón solo en la
--    sucursal de ese cantón. validate_app_setting acepta solo true o false.
-- 3) Los mensajes de order_hours_check: «Estamos cerrados. Abrimos …» (hoy,
--    mañana o el día), el del feriado y los de una reserva (el horario de ese
--    día o cuándo abre); null si atiende o no hay horario.
-- 4) create_order con el reloj de verdad (el horario se arma alrededor de
--    ahora): el público pide dentro del horario; fuera, closed_now sin
--    escribir nada, y lo que no tiene forma sigue con su error; el dueño, el
--    personal con orders.create y lo que el personal agrega a un ticket, sí;
--    un cliente con sesión, no. Una reserva directa se juzga por la hora
--    reservada.
-- 5) create_reservation: la del público para una hora cerrada responde
--    reservation_closed sin crear nada, aunque ahora esté abierto; para una
--    hora abierta entra aunque ahora esté cerrado; el personal reserva a
--    cualquier hora. Una reserva después de la medianoche de una franja que
--    la pasa, entra.
-- 6) order_hours_status: lo que leen la web y el panel (la principal sin
--    branch_id, at en la ventana de 90 días, una sucursal sin web_orders
--    solo para el personal) y sus permisos (anon y authenticated sí; las
--    internas, nadie de la API).
-- 7) Por la API: con el rol anon (la clave publicable) y con la sesión de un
--    cliente, fuera del horario closed_now sin escribir nada y dentro entra;
--    sin ninguna fila de horario entran el pedido y la reserva a cualquier
--    hora; el público no agrega platos (add_order_items, append_order_items).
-- 8) Los feriados uno por uno (D125, migración 20261105100000), con
--    instantes fijos: la decisión de un feriado manda sobre «Cerrar en los
--    feriados» (cerrado aunque el valor por omisión esté apagado; abierto con
--    su horario, también pasada la medianoche, aunque esté encendido), los
--    mensajes de siempre, una fila de un día que no es feriado no cuenta y
--    la de un feriado del cantón solo en su sucursal. holiday_hours_list y
--    save_holiday_hours (con un feriado de prueba a 20 días de hoy): solo el
--    administrador, validan antes de castear, default borra la fila y todo
--    queda en la bitácora; anon no lee la tabla.
-- =====================================================================
\set ON_ERROR_STOP on

-- Una sesión simulada (auth.uid() lee el «sub» de los claims). Null = el público.
create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    case when p_uid is null then ''
         else json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text end, true);
$$;
create or replace function pg_temp.mk_user() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'd123-' || v_id || '@ci.test');
  return v_id;
end $$;
create or replace function pg_temp.mk_admin() returns uuid language plpgsql as $$
declare v_id uuid := pg_temp.mk_user();
begin
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- Personal con solo esos permisos en la sucursal principal.
create or replace function pg_temp.mk_staff(p_keys text[]) returns uuid language plpgsql as $$
declare v_id uuid := pg_temp.mk_user(); v_role uuid; k text;
begin
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA personal D123', 'd123-' || v_id || '@ci.test', 'active', false);
  insert into public.roles (name) values ('PRUEBA rol D123 ' || v_id) returning id into v_role;
  foreach k in array p_keys loop
    insert into public.role_permissions (role_id, permission_key) values (v_role, k);
  end loop;
  insert into public.staff_roles (user_id, role_id, branch_id) values (v_id, v_role, public.default_branch_id());
  return v_id;
end $$;
-- Sin límites de intentos, sin sesión y sin cerrar en los feriados.
create or replace function pg_temp.reset() returns void language plpgsql as $$
begin
  insert into public.app_settings (key, value)
  values ('rate_limits_disabled_until', to_jsonb((now() + interval '1 hour')::text))
  on conflict (key) do update set value = excluded.value;
  delete from public.app_settings where key = 'closed_on_holidays';
  perform pg_temp.as_user(null);
end $$;
-- El mismo horario los siete días (un cierre igual o anterior a la apertura
-- es del día siguiente).
create or replace function pg_temp.every_day(p_opens time, p_closes time) returns void language sql as $$
  insert into public.business_hours (weekday, opens_at, closes_at, closed)
  select d, p_opens, p_closes, false from generate_series(0, 6) d
  on conflict (tenant_id, weekday) do update
    set opens_at = excluded.opens_at, closes_at = excluded.closes_at, closed = false;
$$;
-- Un día de la semana (0 = domingo): con horas, o cerrado si van null.
create or replace function pg_temp.day(p_weekday int, p_opens time, p_closes time) returns void language sql as $$
  update public.business_hours
     set opens_at = p_opens, closes_at = p_closes, closed = p_opens is null
   where tenant_id = public.current_tenant_id() and weekday = p_weekday;
$$;
-- Ahora, en hora de Quito (el horario se arma alrededor del reloj de verdad).
create or replace function pg_temp.local_now() returns timestamp language sql stable as $$
  select now() at time zone 'America/Guayaquil';
$$;
-- Un instante de Quito escrito a mano.
create or replace function pg_temp.q(p_local text) returns timestamptz language sql immutable as $$
  select p_local::timestamp at time zone 'America/Guayaquil';
$$;
create or replace function pg_temp.state(p_local text) returns jsonb language sql stable as $$
  select public.branch_hours_state(public.default_branch_id(), pg_temp.q(p_local));
$$;
-- Un plato sin receta (no toca el stock): lo que se prueba es el horario.
create or replace function pg_temp.dish() returns uuid language sql as $$
  insert into public.menu_items (name, category, price, is_active)
  values ('PRUEBA D123 plato', 'entradas', 5, true) returning id;
$$;
-- Un pedido del público en la mesa, en efectivo, con la política vigente.
create or replace function pg_temp.web_order(p_dish uuid, p_extra jsonb default '{}') returns jsonb language sql as $$
  select public.create_order(
    jsonb_build_object(
      'customer_name', 'PRUEBA D123', 'customer_phone', '0990000123', 'order_type', 'restaurante',
      'payment_method', 'efectivo', 'table_number', 3, 'billing_type', 'consumidor_final',
      'consent_version', (select value #>> '{}' from public.app_settings where key = 'privacy_version')
    ) || p_extra,
    jsonb_build_array(jsonb_build_object('menu_item_id', p_dish)));
$$;
-- La cuenta para transferir (D82): sin ella no hay reservas por la web.
create or replace function pg_temp.bank_account() returns void language sql as $$
  insert into public.payment_settings (id, bank, account_type, account_number, holder_name)
  values (1, 'PRUEBA Banco D123', 'Ahorros', '0000001230', 'PRUEBA Titular D123')
  on conflict (id) do nothing;
$$;
-- Una reserva de la web de una cuenta, a la hora dada, sin captura (6.4).
create or replace function pg_temp.web_reservation(p_dish uuid, p_at timestamptz) returns jsonb language sql as $$
  select public.create_reservation(
    jsonb_build_object(
      'client_ref', gen_random_uuid(),
      -- Un teléfono por reserva: el tope de 3 reservas sin captura es por teléfono.
      'customer_name', 'PRUEBA D123 reserva',
      'customer_phone', '0990' || lpad(floor(random() * 1000000)::int::text, 6, '0'),
      'reservation_at', p_at, 'people_count', 4,
      'advance_plan', 'total', 'payment_method', 'transferencia',
      'consent_version', (select value #>> '{}' from public.app_settings where key = 'privacy_version')),
    jsonb_build_array(jsonb_build_object('name', 'Ana', 'items',
      jsonb_build_array(jsonb_build_object('menu_item_id', p_dish, 'quantity', 1)))));
$$;
-- Una reserva directa por create_order (sin create_reservation).
create or replace function pg_temp.web_direct_reservation(p_dish uuid, p_at timestamptz) returns jsonb language sql as $$
  select public.create_order(
    jsonb_build_object(
      'customer_name', 'PRUEBA D123 directa', 'customer_phone', '0990000125', 'order_type', 'reserva',
      'payment_method', 'transferencia', 'reservation_at', p_at, 'people_count', 2,
      'billing_type', 'consumidor_final',
      'consent_version', (select value #>> '{}' from public.app_settings where key = 'privacy_version')),
    jsonb_build_array(jsonb_build_object('menu_item_id', p_dish)));
$$;

-- ---------------------------------------------------------------------
-- 1) El estado del horario con instantes fijos
-- ---------------------------------------------------------------------
-- La semana del 3 al 8 de diciembre de 2026: jueves 3, viernes 4, sábado 5,
-- domingo 6, lunes 7 (feriado de Quito), martes 8.
begin;
do $$
declare
  s jsonb;
begin
  perform pg_temp.reset();
  perform pg_temp.every_day('12:00', '22:00');
  perform pg_temp.day(5, '18:00', '02:00');  -- viernes, pasa la medianoche
  perform pg_temp.day(6, null, null);        -- sábado cerrado

  s := pg_temp.state('2026-12-04 19:00');
  if s->>'state' <> 'open' or (s->>'closes_at')::timestamptz <> pg_temp.q('2026-12-05 02:00') then
    raise exception 'FALLA §1a: el viernes a las 19:00 está abierto hasta el sábado a las 02:00: %', s;
  end if;
  s := pg_temp.state('2026-12-05 01:30');
  if s->>'state' <> 'open' or (s->>'closes_at')::timestamptz <> pg_temp.q('2026-12-05 02:00') then
    raise exception 'FALLA §1b: la franja del viernes sigue el sábado a la 01:30 aunque el sábado esté cerrado: %', s;
  end if;
  s := pg_temp.state('2026-12-05 02:00');
  if s->>'state' <> 'closed' or s->>'reason' <> 'hours'
     or (s->>'next_open_at')::timestamptz <> pg_temp.q('2026-12-06 12:00')
     or (s->'day'->>'closed')::boolean is not true then
    raise exception 'FALLA §1c: el cierre no cuenta, y con el sábado cerrado abre el domingo a las 12:00: %', s;
  end if;
  s := pg_temp.state('2026-12-04 17:59');
  if s->>'state' <> 'closed' or (s->>'next_open_at')::timestamptz <> pg_temp.q('2026-12-04 18:00')
     or s->'day'->>'opens' <> '18:00' or s->'day'->>'closes' <> '02:00' then
    raise exception 'FALLA §1d: el viernes a las 17:59 está cerrado y abre a las 18:00: %', s;
  end if;
  if pg_temp.state('2026-12-04 18:00')->>'state' <> 'open' then
    raise exception 'FALLA §1e: la apertura cuenta (18:00 en punto, abierto)';
  end if;
  s := pg_temp.state('2026-12-03 22:00');
  if s->>'state' <> 'closed' or (s->>'next_open_at')::timestamptz <> pg_temp.q('2026-12-04 18:00') then
    raise exception 'FALLA §1f: el jueves a las 22:00 está cerrado y abre el viernes a las 18:00: %', s;
  end if;

  -- El día entero: 00:00 a 00:00, encadenado, sin cerrar en el horizonte.
  perform pg_temp.every_day('00:00', '00:00');
  s := pg_temp.state('2026-12-05 03:00');
  if s->>'state' <> 'open' or (s->>'closes_at')::timestamptz < pg_temp.q('2026-12-12 00:00') then
    raise exception 'FALLA §1g: 00:00 a 00:00 es el día entero, todos los días: %', s;
  end if;

  -- Un día sin fila es un día cerrado.
  perform pg_temp.every_day('12:00', '22:00');
  delete from public.business_hours where tenant_id = public.current_tenant_id() and weekday = 2;
  s := pg_temp.state('2026-12-08 13:00');
  if s->>'state' <> 'closed' or (s->>'next_open_at')::timestamptz <> pg_temp.q('2026-12-09 12:00')
     or s->'day'->>'opens' is not null then
    raise exception 'FALLA §1h: el martes sin fila está cerrado y abre el miércoles: %', s;
  end if;

  -- Sin ninguna fila: no se frena nada (un negocio nuevo no queda apagado).
  delete from public.business_hours where tenant_id = public.current_tenant_id();
  s := pg_temp.state('2026-12-08 03:00');
  if s->>'state' <> 'no_hours'
     or public.order_hours_check(public.default_branch_id(), pg_temp.q('2026-12-08 03:00'), false) is not null
     or public.order_hours_check(public.default_branch_id(), pg_temp.q('2026-12-08 03:00'), true) is not null then
    raise exception 'FALLA §1i: sin horario, no_hours y ningún rechazo: %', s;
  end if;
  raise notice 'OK §1: el horario en hora de Quito, la medianoche, el día entero, el día sin fila y sin horario';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) Los feriados
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_branch uuid := public.default_branch_id();
  s        jsonb;
  r        jsonb;
begin
  perform pg_temp.reset();
  perform pg_temp.every_day('12:00', '22:00');
  perform pg_temp.day(5, '18:00', '02:00');
  perform pg_temp.day(6, null, null);
  update public.branches set holiday_canton = null where id = v_branch;

  -- Apagado (de fábrica): el 25 de diciembre (viernes) se atiende.
  if pg_temp.state('2026-12-25 19:00')->>'state' <> 'open' then
    raise exception 'FALLA §2a: sin «Cerrar en los feriados», un feriado se atiende';
  end if;
  if public.validate_app_setting('closed_on_holidays', '"si"'::jsonb) is null
     or public.validate_app_setting('closed_on_holidays', 'null'::jsonb) is null
     or public.validate_app_setting('closed_on_holidays', 'true'::jsonb) is not null then
    raise exception 'FALLA §2b: closed_on_holidays acepta solo true o false';
  end if;
  insert into public.app_settings (key, value) values ('closed_on_holidays', 'true'::jsonb);
  s := pg_temp.state('2026-12-25 19:00');
  if s->>'state' <> 'closed' or s->>'reason' <> 'holiday' or (s->'day'->>'holiday')::boolean is not true
     or (s->>'next_open_at')::timestamptz <> pg_temp.q('2026-12-27 12:00') then
    raise exception 'FALLA §2c: encendido, el feriado nacional cierra y abre el domingo: %', s;
  end if;
  r := public.order_hours_check(v_branch, pg_temp.q('2026-12-25 19:00'), false);
  if r->>'error' <> 'closed_now' or r->>'message' not like 'Hoy es feriado y estamos cerrados. Abrimos %' then
    raise exception 'FALLA §2d: el mensaje del feriado: %', r;
  end if;
  r := public.order_hours_check(v_branch, pg_temp.q('2026-12-25 19:00'), true);
  if r->>'error' <> 'reservation_closed'
     or r->>'message' <> 'Ese día es feriado y no abrimos. Elige otro día para tu reserva: abrimos el domingo 27 de diciembre a las 12:00.' then
    raise exception 'FALLA §2e: la reserva para un feriado: %', r;
  end if;
  -- La franja del jueves 24 que pasa la medianoche es del jueves: sigue.
  perform pg_temp.day(4, '18:00', '02:00');
  if pg_temp.state('2026-12-25 01:00')->>'state' <> 'open' then
    raise exception 'FALLA §2f: la noche anterior al feriado es del día que abre';
  end if;

  -- El feriado del cantón (Quito, lunes 7 de diciembre) solo en su sucursal.
  if pg_temp.state('2026-12-07 19:00')->>'state' <> 'open' then
    raise exception 'FALLA §2g: sin cantón, el feriado de Quito no cierra la sucursal';
  end if;
  update public.branches set holiday_canton = 'quito', labor_region = 'sierra' where id = v_branch;
  s := pg_temp.state('2026-12-07 19:00');
  if s->>'state' <> 'closed' or s->>'reason' <> 'holiday' then
    raise exception 'FALLA §2h: con el cantón de Quito, su feriado cierra la sucursal: %', s;
  end if;
  raise notice 'OK §2: los feriados nacionales y del cantón, solo con «Cerrar en los feriados»';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) Los mensajes de order_hours_check
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_branch uuid := public.default_branch_id();
  v_open   timestamp := date_trunc('minute', pg_temp.local_now()) + interval '2 hours';
  r        jsonb;
begin
  perform pg_temp.reset();
  -- Abre dentro de dos horas: ahora está cerrado.
  perform pg_temp.every_day(v_open::time, (v_open + interval '1 hour')::time);
  r := public.order_hours_check(v_branch, now(), false);
  if r->>'error' <> 'closed_now' or (r->>'ok')::boolean is not false
     or (r->>'next_open_at')::timestamptz <> v_open at time zone 'America/Guayaquil'
     or r->>'message' <> format('Estamos cerrados. Abrimos %s a las %s.',
                                case when v_open::date = pg_temp.local_now()::date then 'hoy' else 'mañana' end,
                                to_char(v_open, 'HH24:MI')) then
    raise exception 'FALLA §3a: «Estamos cerrados. Abrimos hoy (o mañana) a las …»: %', r;
  end if;
  if public.order_hours_check(v_branch, v_open at time zone 'America/Guayaquil', false) is not null then
    raise exception 'FALLA §3b: dentro del horario no hay rechazo';
  end if;

  -- Una reserva: el horario de ese día o cuándo abre (siempre con la fecha).
  perform pg_temp.every_day('12:00', '22:00');
  perform pg_temp.day(5, '18:00', '02:00');
  perform pg_temp.day(6, null, null);
  r := public.order_hours_check(v_branch, pg_temp.q('2026-12-04 10:00'), true);
  if r->>'message' <> 'A esa hora estamos cerrados: ese día atendemos de 18:00 a 02:00. Elige otra hora para tu reserva.' then
    raise exception 'FALLA §3c: la reserva fuera de la hora de ese día: %', r;
  end if;
  r := public.order_hours_check(v_branch, pg_temp.q('2026-12-05 15:00'), true);
  if r->>'message' <> 'Ese día no abrimos. Elige otro día para tu reserva: abrimos el domingo 6 de diciembre a las 12:00.'
     or (r->>'next_open_at')::timestamptz <> pg_temp.q('2026-12-06 12:00') then
    raise exception 'FALLA §3d: la reserva en un día cerrado: %', r;
  end if;
  -- Un pedido de ahora para otro día también lleva la fecha.
  r := public.order_hours_check(v_branch, pg_temp.q('2026-12-05 15:00'), false);
  if pg_temp.local_now()::date not in (date '2026-12-05', date '2026-12-06')
     and r->>'message' <> 'Estamos cerrados. Abrimos el domingo 6 de diciembre a las 12:00.' then
    raise exception 'FALLA §3e: «Abrimos el domingo 6 de diciembre a las 12:00.»: %', r;
  end if;

  -- Toda la semana cerrada: sin próxima apertura.
  update public.business_hours set closed = true, opens_at = null, closes_at = null
   where tenant_id = public.current_tenant_id();
  r := public.order_hours_check(v_branch, now(), false);
  if r->>'error' <> 'closed_now' or r->'next_open_at' <> 'null'::jsonb
     or r->>'message' <> 'Estamos cerrados y por ahora no recibimos pedidos por la web. Escríbenos por WhatsApp.' then
    raise exception 'FALLA §3f: la semana entera cerrada: %', r;
  end if;
  raise notice 'OK §3: los mensajes dicen cuándo abre, el horario de ese día o que no hay horario';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) create_order con el reloj de verdad
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_dish    uuid := pg_temp.dish();
  v_now     timestamp := date_trunc('minute', pg_temp.local_now());
  v_admin   uuid := pg_temp.mk_admin();
  v_staff   uuid := pg_temp.mk_staff(array['orders.create']);
  v_client  uuid := pg_temp.mk_user();
  v_orders  bigint;
  v_ticket  uuid;
  r         jsonb;
begin
  perform pg_temp.reset();
  -- Abierto ahora: de una hora antes a una hora después.
  perform pg_temp.every_day((v_now - interval '1 hour')::time, (v_now + interval '1 hour')::time);
  r := pg_temp.web_order(v_dish);
  if (r->>'ok')::boolean is not true then
    raise exception 'FALLA §4a: dentro del horario, el público pide: %', r;
  end if;

  -- Cerrado ahora: abre dentro de una hora.
  perform pg_temp.every_day((v_now + interval '1 hour')::time, (v_now + interval '2 hours')::time);
  v_orders := (select count(*) from public.orders);
  r := pg_temp.web_order(v_dish);
  if r->>'error' <> 'closed_now' or r->>'message' not like 'Estamos cerrados. Abrimos %'
     or (r->>'next_open_at')::timestamptz <> (v_now + interval '1 hour') at time zone 'America/Guayaquil'
     or (select count(*) from public.orders) <> v_orders then
    raise exception 'FALLA §4b: fuera del horario, closed_now y nada escrito: %', r;
  end if;
  -- Lo que no tiene forma sigue con su error (el horario va al final).
  r := pg_temp.web_order(v_dish, jsonb_build_object('customer_name', ''));
  if r->>'error' <> 'missing_name' then
    raise exception 'FALLA §4c: sin nombre, missing_name aunque esté cerrado: %', r;
  end if;
  -- Un cliente con sesión es público.
  perform pg_temp.as_user(v_client);
  r := pg_temp.web_order(v_dish);
  if r->>'error' <> 'closed_now' then
    raise exception 'FALLA §4d: un cliente con sesión tampoco pide fuera del horario: %', r;
  end if;
  -- El dueño y el personal con orders.create registran (la venta del cierre).
  perform pg_temp.as_user(v_admin);
  r := public.create_order(
    jsonb_build_object('customer_name', 'PRUEBA D123 dueño', 'order_type', 'para_llevar', 'payment_method', 'efectivo'),
    jsonb_build_array(jsonb_build_object('menu_item_id', v_dish)));
  if (r->>'ok')::boolean is not true then
    raise exception 'FALLA §4e: el dueño registra fuera del horario: %', r;
  end if;
  perform pg_temp.as_user(v_staff);
  r := public.create_order(
    jsonb_build_object('customer_name', 'PRUEBA D123 caja', 'order_type', 'restaurante', 'payment_method', 'efectivo',
                       'table_number', 2),
    jsonb_build_array(jsonb_build_object('menu_item_id', v_dish)));
  if (r->>'ok')::boolean is not true then
    raise exception 'FALLA §4f: el personal con orders.create registra fuera del horario: %', r;
  end if;
  v_ticket := (r->>'order_id')::uuid;
  -- Y le agrega platos a su ticket sin cobrar (append_order_items).
  r := public.append_order_items(jsonb_build_object('order_id', v_ticket,
         'items', jsonb_build_array(jsonb_build_object('menu_item_id', v_dish))));
  if (r->>'ok')::boolean is not true then
    raise exception 'FALLA §4g: el personal agrega platos fuera del horario: %', r;
  end if;
  raise notice 'OK §4: el público pide solo dentro del horario; el dueño y el personal registran siempre';
end $$;
rollback;

begin;
do $$
declare
  v_dish   uuid := pg_temp.dish();
  v_now    timestamp := date_trunc('minute', pg_temp.local_now());
  v_day3   timestamp := v_now + interval '3 days';
  v_orders bigint;
  r        jsonb;
begin
  perform pg_temp.reset();
  perform pg_temp.bank_account();
  -- Ahora cerrado (abre en dos horas, por una hora); la reserva directa se
  -- juzga por su hora: dentro de tres días a la hora de abrir, entra.
  perform pg_temp.every_day((v_now + interval '2 hours')::time, (v_now + interval '3 hours')::time);
  r := pg_temp.web_direct_reservation(v_dish, (v_day3 + interval '2 hours 30 minutes') at time zone 'America/Guayaquil');
  if (r->>'ok')::boolean is not true then
    raise exception 'FALLA §4h: una reserva directa para una hora abierta entra aunque ahora esté cerrado: %', r;
  end if;
  v_orders := (select count(*) from public.orders);
  r := pg_temp.web_direct_reservation(v_dish, (v_day3 + interval '4 hours') at time zone 'America/Guayaquil');
  if r->>'error' <> 'reservation_closed' or (select count(*) from public.orders) <> v_orders then
    raise exception 'FALLA §4i: una reserva directa para una hora cerrada no entra: %', r;
  end if;
  raise notice 'OK §4b: la reserva directa por create_order se juzga por la hora reservada';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 5) create_reservation
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_dish   uuid := pg_temp.dish();
  v_now    timestamp := date_trunc('minute', pg_temp.local_now());
  v_day3   timestamp := v_now + interval '3 days';
  v_admin  uuid := pg_temp.mk_admin();
  v_res    bigint;
  v_orders bigint;
  v_sat    date;
  r        jsonb;
begin
  perform pg_temp.reset();
  perform pg_temp.bank_account();

  -- Abierto ahora (de una hora antes a una hora después, todos los días):
  -- una reserva para dentro de tres días y tres horas cae fuera.
  perform pg_temp.every_day((v_now - interval '1 hour')::time, (v_now + interval '1 hour')::time);
  v_res := (select count(*) from public.reservations);
  v_orders := (select count(*) from public.orders);
  r := pg_temp.web_reservation(v_dish, (v_day3 + interval '3 hours') at time zone 'America/Guayaquil');
  if r->>'error' <> 'reservation_closed' or r->>'message' not like 'A esa hora estamos cerrados: ese día atendemos de %'
     or (select count(*) from public.reservations) <> v_res or (select count(*) from public.orders) <> v_orders then
    raise exception 'FALLA §5a: la reserva para una hora cerrada no crea nada, aunque ahora esté abierto: %', r;
  end if;
  r := pg_temp.web_reservation(v_dish, v_day3 at time zone 'America/Guayaquil');
  if (r->>'ok')::boolean is not true then
    raise exception 'FALLA §5b: la reserva para una hora abierta entra: %', r;
  end if;

  -- Cerrado ahora (abre en dos horas): la reserva para una hora abierta entra.
  perform pg_temp.every_day((v_now + interval '2 hours')::time, (v_now + interval '3 hours')::time);
  r := pg_temp.web_reservation(v_dish, (v_day3 + interval '2 hours 30 minutes') at time zone 'America/Guayaquil');
  if (r->>'ok')::boolean is not true then
    raise exception 'FALLA §5c: con el local cerrado ahora, se reserva para cuando abre: %', r;
  end if;

  -- El personal reserva a cualquier hora (el panel avisa).
  perform pg_temp.as_user(v_admin);
  r := public.create_reservation(
    jsonb_build_object('customer_name', 'PRUEBA D123 panel', 'reservation_at',
                       (v_day3 + interval '6 hours') at time zone 'America/Guayaquil',
                       'people_count', 8, 'advance_plan', 'ninguno'),
    jsonb_build_array(jsonb_build_object('name', 'Mesa', 'items', '[]'::jsonb)));
  if (r->>'ok')::boolean is not true then
    raise exception 'FALLA §5d: el personal reserva fuera del horario: %', r;
  end if;
  perform pg_temp.as_user(null);

  -- Después de la medianoche: viernes de 18:00 a 02:00 y sábado cerrado. El
  -- próximo sábado que caiga en la ventana (desde dos días), a la 01:00 entra
  -- (es la franja del viernes) y a las 03:00 no.
  perform pg_temp.every_day('12:00', '22:00');
  perform pg_temp.day(5, '18:00', '02:00');
  perform pg_temp.day(6, null, null);
  v_sat := (select d::date from generate_series(v_now::date + 2, v_now::date + 9, interval '1 day') d
             where extract(dow from d) = 6 limit 1);
  r := pg_temp.web_reservation(v_dish, (v_sat + time '01:00') at time zone 'America/Guayaquil');
  if (r->>'ok')::boolean is not true then
    raise exception 'FALLA §5e: la reserva del sábado a la 01:00 es de la franja del viernes: %', r;
  end if;
  r := pg_temp.web_reservation(v_dish, (v_sat + time '03:00') at time zone 'America/Guayaquil');
  if r->>'error' <> 'reservation_closed'
     or r->>'message' <> format('Ese día no abrimos. Elige otro día para tu reserva: abrimos el domingo %s de %s a las 12:00.',
                                extract(day from v_sat + 1)::int,
                                (array['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto',
                                       'septiembre', 'octubre', 'noviembre', 'diciembre'])[extract(month from v_sat + 1)::int]) then
    raise exception 'FALLA §5f: el sábado a las 03:00 está cerrado y abre el domingo: %', r;
  end if;
  raise notice 'OK §5: la reserva se juzga por la hora reservada, también pasada la medianoche; el personal, siempre';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 6) order_hours_status y los permisos
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_main  uuid := public.default_branch_id();
  v_other uuid;
  v_admin uuid := pg_temp.mk_admin();
  v_now   timestamp := date_trunc('minute', pg_temp.local_now());
  r       jsonb;
begin
  perform pg_temp.reset();
  perform pg_temp.every_day((v_now + interval '1 hour')::time, (v_now + interval '2 hours')::time);
  r := public.order_hours_status('{}'::jsonb);
  if (r->>'ok')::boolean is not true or (r->>'branch_id')::uuid <> v_main or r->>'state' <> 'closed'
     or (r->>'next_open_at')::timestamptz <> (v_now + interval '1 hour') at time zone 'America/Guayaquil' then
    raise exception 'FALLA §6a: sin branch_id, la principal y ahora: %', r;
  end if;
  r := public.order_hours_status(jsonb_build_object('at', (v_now + interval '1 day 1 hour 30 minutes') at time zone 'America/Guayaquil'));
  if r->>'state' <> 'open' then
    raise exception 'FALLA §6b: con at, el horario de esa hora: %', r;
  end if;
  r := public.order_hours_status(jsonb_build_object('at', now() + interval '91 days'));
  if r->>'error' <> 'invalid_input' then
    raise exception 'FALLA §6c: at fuera de la ventana de 90 días: %', r;
  end if;
  r := public.order_hours_status(jsonb_build_object('at', 'mañana'));
  if r->>'error' <> 'invalid_input' then
    raise exception 'FALLA §6d: at que no es una fecha (se valida antes de castear): %', r;
  end if;
  insert into public.branches (tenant_id, legal_entity_id, name, status, is_default, web_orders)
  select tenant_id, legal_entity_id, 'PRUEBA D123 Norte', 'active', false, false
    from public.branches where id = v_main
  returning id into v_other;
  r := public.order_hours_status(jsonb_build_object('branch_id', v_other));
  if r->>'error' <> 'invalid_input' then
    raise exception 'FALLA §6e: el público no lee una sucursal sin pedidos de la web: %', r;
  end if;
  perform pg_temp.as_user(v_admin);
  r := public.order_hours_status(jsonb_build_object('branch_id', v_other));
  if (r->>'ok')::boolean is not true or (r->>'branch_id')::uuid <> v_other then
    raise exception 'FALLA §6f: el personal lee cualquier sucursal abierta: %', r;
  end if;
  perform pg_temp.as_user(null);

  if not has_function_privilege('anon', 'public.order_hours_status(jsonb)', 'execute')
     or not has_function_privilege('authenticated', 'public.order_hours_status(jsonb)', 'execute')
     or has_function_privilege('anon', 'public.branch_hours_state(uuid, timestamptz)', 'execute')
     or has_function_privilege('authenticated', 'public.branch_hours_state(uuid, timestamptz)', 'execute')
     or has_function_privilege('anon', 'public.order_hours_check(uuid, timestamptz, boolean)', 'execute')
     or has_function_privilege('authenticated', 'public.order_hours_check(uuid, timestamptz, boolean)', 'execute') then
    raise exception 'FALLA §6g: order_hours_status es pública; branch_hours_state y order_hours_check, internas';
  end if;
  if exists (select 1 from pg_proc p
              where p.oid in ('public.order_hours_status(jsonb)'::regprocedure,
                              'public.branch_hours_state(uuid, timestamptz)'::regprocedure,
                              'public.order_hours_check(uuid, timestamptz, boolean)'::regprocedure)
                and (not p.prosecdef or not ('search_path=public' = any(p.proconfig)))) then
    raise exception 'FALLA §6h: las tres son SECURITY DEFINER con search_path = public';
  end if;
  raise notice 'OK §6: order_hours_status lee el horario de la principal o de una sucursal, y los permisos';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 7) Por la API, sin horario y los otros caminos del público
-- ---------------------------------------------------------------------
-- Lo que hace PostgREST con la clave publicable (el rol anon) o con la
-- sesión de un cliente (authenticated): la regla vive en la base, aunque
-- alguien se salte la pantalla. El cuerpo se arma como postgres (el rol anon
-- no lee app_settings) y solo la llamada va con el rol de la API.
begin;
do $$
declare
  v_dish   uuid := pg_temp.dish();
  v_now    timestamp := date_trunc('minute', pg_temp.local_now());
  v_day3   timestamp := v_now + interval '3 days';
  v_client uuid := pg_temp.mk_user();
  v_body   jsonb;
  v_items  jsonb;
  v_orders bigint;
  r        jsonb;
begin
  perform pg_temp.reset();
  perform pg_temp.bank_account();
  v_body := jsonb_build_object(
    'customer_name', 'PRUEBA D123 API', 'customer_phone', '0990000127', 'order_type', 'restaurante',
    'payment_method', 'efectivo', 'table_number', 3, 'billing_type', 'consumidor_final',
    'consent_version', (select value #>> '{}' from public.app_settings where key = 'privacy_version'));
  v_items := jsonb_build_array(jsonb_build_object('menu_item_id', v_dish));

  -- Cerrado ahora (abre dentro de una hora): anon recibe closed_now y no se escribe nada.
  perform pg_temp.every_day((v_now + interval '1 hour')::time, (v_now + interval '2 hours')::time);
  v_orders := (select count(*) from public.orders);
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  r := public.create_order(v_body, v_items);
  reset role;
  if r->>'error' is distinct from 'closed_now' or (select count(*) from public.orders) <> v_orders then
    raise exception 'FALLA §7a: por la API con la clave publicable (anon), fuera del horario no entra: %', r;
  end if;
  -- Un cliente con su sesión por la API (authenticated), tampoco.
  perform set_config('request.jwt.claims',
    json_build_object('sub', v_client, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  set local role authenticated;
  r := public.create_order(v_body, v_items);
  reset role;
  if r->>'error' is distinct from 'closed_now' or (select count(*) from public.orders) <> v_orders then
    raise exception 'FALLA §7b: por la API con la sesión de un cliente, fuera del horario no entra: %', r;
  end if;

  -- Abierto ahora: por la API entra.
  perform pg_temp.every_day((v_now - interval '1 hour')::time, (v_now + interval '1 hour')::time);
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  r := public.create_order(v_body || jsonb_build_object('customer_phone', '0990000128'), v_items);
  reset role;
  if (r->>'ok')::boolean is not true then
    raise exception 'FALLA §7c: por la API, dentro del horario, el público pide: %', r;
  end if;

  -- Sin ninguna fila de horario no se frena nada (un negocio nuevo no queda
  -- apagado): el pedido de ahora y la reserva a cualquier hora entran.
  delete from public.business_hours where tenant_id = public.current_tenant_id();
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  r := public.create_order(v_body || jsonb_build_object('customer_phone', '0990000129'), v_items);
  reset role;
  if (r->>'ok')::boolean is not true then
    raise exception 'FALLA §7d: sin horario cargado, el público pide a cualquier hora: %', r;
  end if;
  perform pg_temp.as_user(null);
  r := pg_temp.web_reservation(v_dish, (v_day3::date + time '04:00') at time zone 'America/Guayaquil');
  if (r->>'ok')::boolean is not true then
    raise exception 'FALLA §7e: sin horario cargado, se reserva a cualquier hora: %', r;
  end if;

  -- Los otros caminos de alta de platos son solo del personal: el público no
  -- agrega platos a una cuenta ni a un ticket (no hay rodeo del horario).
  r := public.add_order_items(jsonb_build_object('account_id', gen_random_uuid(), 'items', v_items));
  if r->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA §7f: el público no agrega platos a la cuenta de una reserva: %', r;
  end if;
  r := public.append_order_items(jsonb_build_object('order_id', gen_random_uuid(), 'items', v_items));
  if r->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA §7g: el público no agrega platos a un ticket: %', r;
  end if;
  raise notice 'OK §7: por la API (anon y un cliente) rige el horario; sin horario no se frena; el público no agrega platos';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 8) Los feriados uno por uno (D125)
-- ---------------------------------------------------------------------
-- Instantes fijos: viernes 25 de diciembre de 2026 (feriado nacional),
-- jueves 24 (no lo es) y lunes 7 (feriado de Quito).
begin;
do $$
declare
  v_branch uuid := public.default_branch_id();
  s        jsonb;
  r        jsonb;
begin
  perform pg_temp.reset();
  delete from public.business_hours_exceptions where tenant_id = public.current_tenant_id();
  perform pg_temp.every_day('12:00', '22:00');
  update public.branches set holiday_canton = null where id = v_branch;

  -- Cerrado por su decisión, con «Cerrar en los feriados» apagado.
  insert into public.business_hours_exceptions (day, closed) values ('2026-12-25', true);
  s := pg_temp.state('2026-12-25 19:00');
  if s->>'state' <> 'closed' or s->>'reason' <> 'holiday' or (s->'day'->>'holiday')::boolean is not true
     or s->'day'->>'exception' <> 'closed'
     or (s->>'next_open_at')::timestamptz <> pg_temp.q('2026-12-26 12:00') then
    raise exception 'FALLA §8a: el feriado decidido cerrado cierra aunque el valor por omisión esté apagado: %', s;
  end if;
  r := public.order_hours_check(v_branch, pg_temp.q('2026-12-25 19:00'), false);
  if r->>'error' <> 'closed_now' or r->>'message' not like 'Hoy es feriado y estamos cerrados. Abrimos %' then
    raise exception 'FALLA §8b: el mensaje de siempre para el feriado cerrado: %', r;
  end if;
  r := public.order_hours_check(v_branch, pg_temp.q('2026-12-25 19:00'), true);
  if r->>'error' <> 'reservation_closed'
     or r->>'message' <> 'Ese día es feriado y no abrimos. Elige otro día para tu reserva: abrimos el sábado 26 de diciembre a las 12:00.' then
    raise exception 'FALLA §8c: la reserva para el feriado cerrado: %', r;
  end if;

  -- Abierto con su horario, con «Cerrar en los feriados» encendido.
  insert into public.app_settings (key, value) values ('closed_on_holidays', 'true'::jsonb);
  update public.business_hours_exceptions set closed = false, opens_at = '10:00', closes_at = '15:00'
   where tenant_id = public.current_tenant_id() and day = '2026-12-25';
  s := pg_temp.state('2026-12-25 11:00');
  if s->>'state' <> 'open' or (s->>'closes_at')::timestamptz <> pg_temp.q('2026-12-25 15:00')
     or s->'day'->>'opens' <> '10:00' or s->'day'->>'exception' <> 'open'
     or (s->'day'->>'holiday')::boolean is not false then
    raise exception 'FALLA §8d: el feriado abierto atiende con su horario aunque el valor por omisión cierre: %', s;
  end if;
  s := pg_temp.state('2026-12-25 09:59');
  if s->>'state' <> 'closed' or (s->>'next_open_at')::timestamptz <> pg_temp.q('2026-12-25 10:00') then
    raise exception 'FALLA §8e: antes de su apertura está cerrado y abre a las 10:00: %', s;
  end if;
  s := pg_temp.state('2026-12-25 16:00');
  if s->>'state' <> 'closed' or s->>'reason' <> 'hours' then
    raise exception 'FALLA §8f: después de su cierre, cerrado por el horario (no por el feriado): %', s;
  end if;
  r := public.order_hours_check(v_branch, pg_temp.q('2026-12-25 16:00'), true);
  if r->>'message' <> 'A esa hora estamos cerrados: ese día atendemos de 10:00 a 15:00. Elige otra hora para tu reserva.' then
    raise exception 'FALLA §8g: la reserva fuera del horario del feriado dice ese horario: %', r;
  end if;
  -- Pasada la medianoche, la franja es del feriado que abre.
  update public.business_hours_exceptions set opens_at = '18:00', closes_at = '02:00'
   where tenant_id = public.current_tenant_id() and day = '2026-12-25';
  s := pg_temp.state('2026-12-26 01:00');
  if s->>'state' <> 'open' or (s->>'closes_at')::timestamptz <> pg_temp.q('2026-12-26 02:00') then
    raise exception 'FALLA §8h: el feriado abierto hasta las 02:00 sigue el sábado a la 01:00: %', s;
  end if;

  -- Sin su fila, el feriado vuelve al valor por omisión (encendido: cerrado).
  delete from public.business_hours_exceptions where tenant_id = public.current_tenant_id();
  s := pg_temp.state('2026-12-25 19:00');
  if s->>'state' <> 'closed' or s->>'reason' <> 'holiday' or s->'day'->>'exception' is not null then
    raise exception 'FALLA §8i: un feriado sin decisión sigue «Cerrar en los feriados»: %', s;
  end if;

  -- Una fila de un día que no es feriado no cuenta (el calendario manda).
  insert into public.business_hours_exceptions (day, closed) values ('2026-12-24', true);
  if pg_temp.state('2026-12-24 19:00')->>'state' <> 'open' then
    raise exception 'FALLA §8j: la fila de un día que no es feriado no lo cierra';
  end if;

  -- El feriado del cantón: su fila cuenta solo en la sucursal de ese cantón.
  insert into public.business_hours_exceptions (day, closed, opens_at, closes_at)
  values ('2026-12-07', false, '18:00', '23:00');
  if pg_temp.state('2026-12-07 13:00')->>'state' <> 'open' then
    raise exception 'FALLA §8k: sin cantón, el 7 de diciembre es un lunes más (12:00 a 22:00)';
  end if;
  update public.branches set holiday_canton = 'quito', labor_region = 'sierra' where id = v_branch;
  if pg_temp.state('2026-12-07 13:00')->>'state' <> 'closed'
     or pg_temp.state('2026-12-07 22:30')->>'state' <> 'open' then
    raise exception 'FALLA §8l: en Quito, el feriado del cantón abre con su horario (18:00 a 23:00)';
  end if;
  raise notice 'OK §8 (estado): la decisión de cada feriado manda, con los mensajes de siempre';
end $$;
rollback;

-- La lista y el guardado, con un feriado de prueba a 20 días de hoy: un
-- cantón inventado con su calendario dentro de la transacción (no choca con
-- el calendario nacional cargado).
begin;
do $$
declare
  v_branch uuid := public.default_branch_id();
  v_admin  uuid := pg_temp.mk_admin();
  v_staff  uuid := pg_temp.mk_staff(array['orders.create']);
  v_today  date := (now() at time zone 'America/Guayaquil')::date;
  v_hol    date := (now() at time zone 'America/Guayaquil')::date + 20;
  v_far    date := (now() at time zone 'America/Guayaquil')::date + 400;
  v_not    date;
  v_nat    boolean;
  v_audits bigint;
  r        jsonb;
  e        jsonb;
begin
  perform pg_temp.reset();
  delete from public.business_hours_exceptions where tenant_id = public.current_tenant_id();
  perform pg_temp.every_day('12:00', '22:00');
  update public.branches set labor_region = 'sierra', holiday_canton = 'pruebad'
   where tenant_id = public.current_tenant_id();
  insert into public.legal_parameter_versions (key, scope, value, applies_from, applies_to, legal_basis, status)
  values ('local_holidays', 'EC-sierra-pruebad', jsonb_build_array(v_hol::text, v_far::text),
          v_today - 1, v_today + 500, 'PRUEBA D125 cantón de prueba', 'approved');
  -- Lo que dice el calendario nacional de ese día y el primer día después que no es feriado.
  v_nat := coalesce(public.legal_param('holidays', v_hol) ? v_hol::text, false);
  v_not := (select min(g::date) from generate_series(v_hol + 1, v_hol + 30, interval '1 day') g
             where not public.is_holiday(g::date, public.holiday_scope(v_branch)));

  -- Solo el administrador.
  if public.holiday_hours_list()->>'error' is distinct from 'forbidden'
     or public.save_holiday_hours(jsonb_build_object('day', v_hol, 'mode', 'closed'))->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA §8m: el público no lee ni guarda los feriados';
  end if;
  perform pg_temp.as_user(v_staff);
  if public.holiday_hours_list()->>'error' is distinct from 'forbidden'
     or public.save_holiday_hours(jsonb_build_object('day', v_hol, 'mode', 'closed'))->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA §8n: el personal (aunque registre pedidos) no lee ni guarda los feriados';
  end if;

  perform pg_temp.as_user(v_admin);
  r := public.holiday_hours_list();
  select x into e from jsonb_array_elements(r->'holidays') x where x->>'day' = v_hol::text;
  if (r->>'ok')::boolean is not true or (r->>'from')::date <> v_today
     or (r->>'default_closed')::boolean is not false
     or e is null or e->>'mode' <> 'default' or (e->>'national')::boolean is distinct from v_nat
     or (e->>'closed')::boolean is not false or e->'regular'->>'opens' <> '12:00'
     or exists (select 1 from jsonb_array_elements(r->'holidays') x where x->>'day' = v_far::text)
     or exists (select 1 from jsonb_array_elements(r->'holidays') x
                 where (x->>'day')::date < v_today or (x->>'day')::date > (r->>'to')::date) then
    raise exception 'FALLA §8o: la lista trae el feriado de prueba por omisión y nada fuera de los 12 meses: %', r;
  end if;
  if r->>'calendar_missing_from' is not null
     and public.holidays_loaded((r->>'calendar_missing_from')::date, public.holiday_scope(v_branch)) then
    raise exception 'FALLA §8p: calendar_missing_from es un día sin el calendario cargado: %', r->>'calendar_missing_from';
  end if;

  -- Se valida antes de castear y solo se marca un feriado de la ventana.
  for e in select * from jsonb_array_elements(jsonb_build_array(
      jsonb_build_object('day', 'mañana', 'mode', 'closed'),
      jsonb_build_object('day', '2026-13-45', 'mode', 'closed'),
      jsonb_build_object('day', v_not::text, 'mode', 'closed'),
      jsonb_build_object('day', v_far::text, 'mode', 'closed'),
      jsonb_build_object('day', (v_today - 1)::text, 'mode', 'closed'),
      jsonb_build_object('day', v_hol::text, 'mode', 'abierto'),
      jsonb_build_object('day', v_hol::text, 'mode', 'open', 'opens', '9am', 'closes', '15:00'),
      jsonb_build_object('day', v_hol::text, 'mode', 'open', 'opens', '10:00'),
      jsonb_build_object('day', v_hol::text, 'mode', 'closed', 'note', repeat('x', 201)),
      '[]'::jsonb)) loop
    r := public.save_holiday_hours(e);
    if r->>'error' is distinct from 'invalid_input' or coalesce(r->>'message', '') = '' then
      raise exception 'FALLA §8q: save_holiday_hours rechaza % con invalid_input y su mensaje: %', e, r;
    end if;
  end loop;
  if exists (select 1 from public.business_hours_exceptions where tenant_id = public.current_tenant_id()) then
    raise exception 'FALLA §8r: un rechazo no escribe nada';
  end if;

  -- Abrimos con horario, cerramos y vuelta a como los demás: cada paso en la bitácora.
  v_audits := (select count(*) from public.audit_log where action = 'config.holiday_hours_saved');
  r := public.save_holiday_hours(jsonb_build_object('day', v_hol, 'mode', 'open', 'opens', '10:00',
                                                    'closes', '15:00', 'note', 'Solo almuerzo'));
  if (r->>'ok')::boolean is not true
     or not exists (select 1 from public.business_hours_exceptions x
                     where x.day = v_hol and not x.closed and x.opens_at = '10:00' and x.closes_at = '15:00'
                       and x.note = 'Solo almuerzo' and x.updated_by = v_admin) then
    raise exception 'FALLA §8s: abrimos con horario guarda la fila: %', r;
  end if;
  e := (select x from jsonb_array_elements(public.holiday_hours_list()->'holidays') x where x->>'day' = v_hol::text);
  if e->>'mode' <> 'open' or e->>'opens' <> '10:00' or e->>'closes' <> '15:00' or e->>'note' <> 'Solo almuerzo' then
    raise exception 'FALLA §8t: la lista muestra la decisión: %', e;
  end if;
  if public.branch_hours_state(v_branch, (v_hol + time '11:00') at time zone 'America/Guayaquil')->>'state' <> 'open'
     or public.branch_hours_state(v_branch, (v_hol + time '16:00') at time zone 'America/Guayaquil')->>'state' <> 'closed' then
    raise exception 'FALLA §8u: create_order lee la decisión guardada (10:00 a 15:00)';
  end if;
  r := public.save_holiday_hours(jsonb_build_object('day', v_hol, 'mode', 'closed', 'opens', '10:00', 'closes', '15:00'));
  if (r->>'ok')::boolean is not true
     or not exists (select 1 from public.business_hours_exceptions x
                     where x.day = v_hol and x.closed and x.opens_at is null and x.closes_at is null and x.note is null) then
    raise exception 'FALLA §8v: cerramos guarda el día cerrado, sin horas: %', r;
  end if;
  r := public.save_holiday_hours(jsonb_build_object('day', v_hol, 'mode', 'default'));
  if (r->>'ok')::boolean is not true
     or exists (select 1 from public.business_hours_exceptions where tenant_id = public.current_tenant_id()) then
    raise exception 'FALLA §8w: default borra la fila: %', r;
  end if;
  if (select count(*) from public.audit_log where action = 'config.holiday_hours_saved') <> v_audits + 3
     or not exists (select 1 from public.audit_log a
                     where a.action = 'config.holiday_hours_saved' and a.actor = v_admin
                       and a.target_id = v_hol::text and a.detail->>'mode' = 'default'
                       and a.detail->>'before' = 'closed') then
    raise exception 'FALLA §8x: cada guardado queda en la bitácora con el antes';
  end if;
  perform pg_temp.as_user(null);

  -- Los permisos: la tabla, solo el administrador por RLS y nada para anon;
  -- las dos RPC, para authenticated (con is_admin dentro) y no para anon.
  if has_table_privilege('anon', 'public.business_hours_exceptions', 'select')
     or has_table_privilege('authenticated', 'public.business_hours_exceptions', 'insert')
     or has_table_privilege('authenticated', 'public.business_hours_exceptions', 'update')
     or has_table_privilege('authenticated', 'public.business_hours_exceptions', 'delete')
     or not (select relrowsecurity from pg_class where oid = 'public.business_hours_exceptions'::regclass)
     or has_function_privilege('anon', 'public.holiday_hours_list()', 'execute')
     or has_function_privilege('anon', 'public.save_holiday_hours(jsonb)', 'execute')
     or not has_function_privilege('authenticated', 'public.holiday_hours_list()', 'execute')
     or not has_function_privilege('authenticated', 'public.save_holiday_hours(jsonb)', 'execute') then
    raise exception 'FALLA §8y: la tabla y las RPC de los feriados tienen los permisos de D125';
  end if;
  if exists (select 1 from pg_proc p
              where p.oid in ('public.holiday_hours_list()'::regprocedure,
                              'public.save_holiday_hours(jsonb)'::regprocedure)
                and (not p.prosecdef or not ('search_path=public' = any(p.proconfig)))) then
    raise exception 'FALLA §8z: las dos son SECURITY DEFINER con search_path = public';
  end if;
  raise notice 'OK §8 (lista y guardado): solo el administrador, valida antes de castear, default borra y la bitácora';
end $$;
rollback;
