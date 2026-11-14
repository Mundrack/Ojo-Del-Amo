-- =====================================================================
-- 6.4 · El comprobante de la transferencia, después (B6.1, migración
-- 20261024010000, docs/03) · pruebas como postgres (CI). Cada bloque va en
-- una transacción que se deshace.
--
-- 1) create_order: la transferencia del público nace sin captura con su
--    plazo (2 horas; 24 si es una reserva; el de Configuración si se
--    cambió); con captura, o del personal, sin plazo; los topes del ajuste.
-- 2) attach_order_receipt en un pedido: liga un archivo recién subido una
--    sola vez (el mismo, otra vez, responde ok); no acepta un archivo que no
--    existe, viejo o de otro pedido, ni pisa una captura; no toca lo
--    cobrado, lo cancelado ni lo que no es transferencia; el sexto intento
--    de la hora responde rate_limited; los permisos.
-- 3) Sin captura no hay cocina (receipt_missing); con ella, cobrado o del
--    personal, sí; la cuenta de una reserva de la web, con su anticipo.
-- 4) cancel_expired_unpaid: al vencer el plazo anula con «No llegó el pago»
--    y devuelve el stock; antes del plazo o con captura, no; la reserva de
--    la web sin captura vence a su plazo (no 24 horas antes de la fecha) y
--    la vieja sin plazo sigue la regla de antes.
-- 5) cancel_order (F-40): con una captura sin verificar, solo con el motivo
--    «No llegó el pago»; sin captura, como siempre.
-- 6) track_orders_v2 dice si hay captura y el plazo, nunca la URL.
-- 7) La reserva de la web sin captura: nace con plazo y sin pago; el tope
--    de 3 por teléfono; la captura llega por la cuenta y crea el anticipo
--    por verificar (la mitad); no se repite ni pisa lo verificado.
-- 8) La revisión adversaria (F-82 a F-89): un rechazo da otro plazo a la
--    reserva; deshacer la anulación da otro plazo al pedido y el mensaje
--    dice qué hacer; el seguimiento dice cuánto transferir de anticipo; lo
--    que ya no es transferencia no vence; order_receipt_missing corre con
--    los permisos de quien la llama; el reintento trae el plazo.
-- 9) F-85 (migración 20261028010000): crear un pedido o una reserva con su
--    captura sigue la regla de attach_order_receipt: una URL sin archivo,
--    un archivo de hace más de una hora o uno que ya está en otro pedido o
--    pago no entran ni dejan nada (tampoco del personal); uno recién
--    subido, sí; el reintento con la misma clave devuelve lo que ya existe;
--    las dos funciones de la regla son internas. Sin la migración, falla.
-- =====================================================================
\set ON_ERROR_STOP on

-- D123 (docs/09): el público pide solo dentro del horario, y esta suite corre
-- a cualquier hora. Lo que prueba no es el horario (eso es
-- verificar-horario-de-pedidos.sql): cada bloque que crea pedidos o reservas
-- de la web abre el local todo el día (00:00 a 00:00) dentro de su
-- transacción, que se deshace.
create or replace function pg_temp.open_all_day() returns void language sql as $$
  update public.business_hours set opens_at = '00:00', closes_at = '00:00', closed = false
   where tenant_id = public.current_tenant_id();
  delete from public.app_settings where key = 'closed_on_holidays';
  -- D125: ni la decisión de un feriado (la base nueva no trae ninguna).
  delete from public.business_hours_exceptions where tenant_id = public.current_tenant_id();
$$;

-- Claims de una sesión (null = el público) con la contraseña de hace p_age
-- segundos; la sesión existe en auth.sessions, como pide recent_password_auth.
create or replace function pg_temp.as_user(p_uid uuid, p_age int default 30) returns void language plpgsql as $$
declare v_session uuid;
begin
  if p_uid is null then
    perform set_config('request.jwt.claims', '', true);
    return;
  end if;
  select id into v_session from auth.sessions where user_id = p_uid limit 1;
  if v_session is null then
    v_session := gen_random_uuid();
    insert into auth.sessions (id, user_id, created_at, updated_at, aal) values (v_session, p_uid, now(), now(), 'aal1');
  end if;
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2', 'session_id', v_session,
      'amr', jsonb_build_array(jsonb_build_object('method', 'password',
                                                   'timestamp', floor(extract(epoch from now())) - p_age)))::text,
    true);
end $$;
create or replace function pg_temp.mk_admin() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'comprobante-admin-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
create or replace function pg_temp.reset() returns void language plpgsql as $$
begin
  delete from public.rate_limits;
  delete from public.app_settings where key in ('receipt_deadline_hours_order', 'receipt_deadline_hours_reservation');
  perform pg_temp.open_all_day();
  perform pg_temp.as_user(null);
end $$;
-- El plato de las pruebas, con su receta: 1 de un insumo con 1000 (la base
-- sembrada puede no tener stock de lo que hay en la carta). Se crea una vez
-- por transacción.
create or replace function pg_temp.dish() returns uuid language plpgsql as $$
declare v_dish uuid; v_inv uuid;
begin
  select id into v_dish from public.menu_items where name = 'PRUEBA plato comprobante';
  if v_dish is null then
    insert into public.menu_items (name, category, price, is_active)
    values ('PRUEBA plato comprobante', (select category from public.menu_items where is_active order by id limit 1), 5.00, true)
    returning id into v_dish;
    insert into public.inventory_items (name, unit, quantity, avg_cost) values ('PRUEBA insumo comprobante', 'kg', 1000, 2)
    returning id into v_inv;
    insert into public.recipes (menu_item_id, inventory_item_id, quantity_needed) values (v_dish, v_inv, 1);
  end if;
  return v_dish;
end $$;
create or replace function pg_temp.stock() returns numeric language sql as $$
  select quantity from public.inventory_items where name = 'PRUEBA insumo comprobante';
$$;
-- Una URL de captura con la forma del bucket; con p_upload, el archivo
-- existe (subido hace p_age).
create or replace function pg_temp.receipt(p_upload boolean default true, p_age interval default '0 minutes')
returns text language plpgsql as $$
declare v_path text := to_char(now(), 'YYYY-MM-DD') || '/' || replace(gen_random_uuid()::text, '-', '') || '.png';
begin
  if p_upload then
    insert into storage.objects (bucket_id, name, created_at) values ('payment-receipts', v_path, now() - p_age);
  end if;
  return public.app_storage_host() || '/storage/v1/object/public/payment-receipts/' || v_path;
end $$;
-- Sin triggers (para fijar a mano un estado de prueba): en Supabase, postgres
-- solo cambia session_replication_role con set local dentro de plpgsql.
create or replace function pg_temp.replica(p_on boolean) returns void language plpgsql as $$
begin
  if p_on then
    set local session_replication_role = replica;
  else
    set local session_replication_role = origin;
  end if;
end $$;
create or replace function pg_temp.consent() returns text language sql as $$
  select value #>> '{}' from public.app_settings where key = 'privacy_version';
$$;
-- Un pedido de la web por transferencia (sin captura si p_receipt es null).
create or replace function pg_temp.web_order(p_type text, p_receipt text default null, p_dish uuid default null)
returns jsonb language sql as $$
  select public.create_order(
    jsonb_build_object('client_ref', gen_random_uuid(), 'customer_name', 'CI Comprobante',
      'customer_phone', '0990000081', 'order_type', p_type, 'payment_method', 'transferencia',
      'payment_receipt_url', p_receipt, 'consent_version', pg_temp.consent())
    || case when p_type = 'reserva'
            then jsonb_build_object('reservation_at', now() + interval '3 days', 'people_count', 2)
            else '{}'::jsonb end,
    jsonb_build_array(jsonb_build_object('menu_item_id', coalesce(p_dish, pg_temp.dish()), 'quantity', 1)));
$$;
create or replace function pg_temp.attach(p_order uuid, p_url text) returns jsonb language sql as $$
  select public.attach_order_receipt(jsonb_build_object('order_id', p_order, 'receipt_url', p_url));
$$;
-- Pasa el pedido a la cocina; devuelve el detalle del error (o 'ok').
create or replace function pg_temp.to_kitchen(p_order uuid) returns text language plpgsql as $$
declare v_detail text;
begin
  update public.orders set status = 'preparando' where id = p_order;
  return 'ok';
exception when sqlstate 'P0001' then
  get stacked diagnostics v_detail = pg_exception_detail;
  return coalesce(nullif(v_detail, ''), 'P0001');
end $$;
-- Una reserva de la web: dos cuentas con platos, la mitad del anticipo.
create or replace function pg_temp.web_reservation(p_extra jsonb) returns jsonb language sql as $$
  select public.create_reservation(
    jsonb_build_object(
      'client_ref', gen_random_uuid(),
      'customer_name', 'CI Reserva comprobante', 'customer_phone', '0990000082',
      'reservation_at', now() + interval '3 days', 'people_count', 4,
      'advance_plan', 'mitad', 'payment_method', 'transferencia',
      'consent_version', pg_temp.consent()
    ) || coalesce(p_extra, '{}'::jsonb),
    jsonb_build_array(
      jsonb_build_object('name', 'Ana', 'items', jsonb_build_array(
        jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', 2))),
      jsonb_build_object('name', 'Luis', 'items', jsonb_build_array(
        jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', 1)))));
$$;
create or replace function pg_temp.acc_order(p_res uuid, p_name text) returns uuid language sql as $$
  select o.id from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
   where a.reservation_id = p_res and a.name = p_name;
$$;

-- ---------------------------------------------------------------------
-- 1) create_order: sin captura, con plazo
-- ---------------------------------------------------------------------
begin;
do $$
declare
  r       jsonb;
  v_owner uuid := pg_temp.mk_admin();
  v_at    timestamptz;
begin
  perform pg_temp.reset();
  r := pg_temp.web_order('para_llevar');
  select receipt_deadline_at into v_at from public.orders where id = (r->>'order_id')::uuid;
  if (r->>'ok')::boolean is not true or v_at <> now() + interval '2 hours'
     or (r->>'receipt_deadline_at')::timestamptz <> v_at
     or (select payment_status from public.orders where id = (r->>'order_id')::uuid) <> 'pendiente' then
    raise exception 'FALLA §1a: la transferencia sin captura nace pendiente con 2 horas de plazo: % / %', r, v_at;
  end if;
  r := pg_temp.web_order('reserva');
  if (select receipt_deadline_at from public.orders where id = (r->>'order_id')::uuid) <> now() + interval '24 hours' then
    raise exception 'FALLA §1b: la reserva sin captura tiene 24 horas: %', r;
  end if;
  r := pg_temp.web_order('para_llevar', pg_temp.receipt());
  if (r->>'ok')::boolean is not true or r ? 'receipt_deadline_at'
     or (select receipt_deadline_at from public.orders where id = (r->>'order_id')::uuid) is not null then
    raise exception 'FALLA §1c: con captura no hay plazo: %', r;
  end if;
  -- El personal registra una transferencia sin captura: sin plazo.
  perform pg_temp.as_user(v_owner);
  r := public.create_order(jsonb_build_object('customer_name', 'CI local', 'order_type', 'para_llevar',
         'payment_method', 'transferencia'),
       jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', 1)));
  if (r->>'ok')::boolean is not true
     or (select row(channel, receipt_deadline_at is null)::text from public.orders where id = (r->>'order_id')::uuid)
        <> '(takeaway,t)' then
    raise exception 'FALLA §1d: lo del personal no tiene plazo: %', r;
  end if;
  -- El plazo de Configuración → Datos manda; sus topes.
  perform pg_temp.as_user(null);
  insert into public.app_settings (key, value) values ('receipt_deadline_hours_order', to_jsonb(3));
  r := pg_temp.web_order('para_llevar');
  if (select receipt_deadline_at from public.orders where id = (r->>'order_id')::uuid) <> now() + interval '3 hours' then
    raise exception 'FALLA §1e: el plazo de Configuración manda: %', r;
  end if;
  if public.validate_app_setting('receipt_deadline_hours_order', to_jsonb(0)) is null
     or public.validate_app_setting('receipt_deadline_hours_order', to_jsonb(13)) is null
     or public.validate_app_setting('receipt_deadline_hours_order', to_jsonb(12)) is not null
     or public.validate_app_setting('receipt_deadline_hours_reservation', to_jsonb(1)) is null
     or public.validate_app_setting('receipt_deadline_hours_reservation', to_jsonb(73)) is null
     or public.validate_app_setting('receipt_deadline_hours_reservation', to_jsonb(48)) is not null
     or public.validate_app_setting('receipt_deadline_hours_order', to_jsonb('2'::text)) is null then
    raise exception 'FALLA §1f: los plazos van de 1 a 12 horas (pedido) y de 2 a 72 (reserva), en número';
  end if;
  raise notice 'OK §1: sin captura nace con su plazo (2 h, 24 h la reserva, el de Configuración); con captura o del personal, sin plazo';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) attach_order_receipt en un pedido
-- ---------------------------------------------------------------------
begin;
do $$
declare
  r       jsonb;
  v_id    uuid;
  v_other uuid;
  v_cash  uuid;
  v_url   text;
  f       text;
  i       int;
begin
  perform pg_temp.reset();
  v_id := (pg_temp.web_order('para_llevar')->>'order_id')::uuid;
  if pg_temp.attach(v_id, 'https://otro.sitio/x.png')->>'error' <> 'invalid_input'
     or public.attach_order_receipt(jsonb_build_object('order_id', 'no-es-un-id', 'receipt_url', pg_temp.receipt()))->>'error' <> 'invalid_input'
     or public.attach_order_receipt(null)->>'error' <> 'invalid_input' then
    raise exception 'FALLA §2a: lo que no tiene forma se rechaza';
  end if;
  if pg_temp.attach(v_id, pg_temp.receipt(false))->>'error' <> 'receipt_not_found'
     or pg_temp.attach(v_id, pg_temp.receipt(true, '2 hours'))->>'error' <> 'receipt_not_found' then
    raise exception 'FALLA §2b: un archivo que no existe o de hace más de una hora no se liga';
  end if;
  if pg_temp.attach(gen_random_uuid(), pg_temp.receipt())->>'error' <> 'not_found' then
    raise exception 'FALLA §2c: un pedido que no existe';
  end if;
  v_url := pg_temp.receipt();
  r := pg_temp.attach(v_id, v_url);
  if (r->>'ok')::boolean is not true
     or (select payment_receipt_url from public.orders where id = v_id) is distinct from v_url
     or not exists (select 1 from public.order_events where order_id = v_id and event = 'comprobante' and actor is null) then
    raise exception 'FALLA §2d: la captura queda en el pedido con su evento: %', r;
  end if;
  r := pg_temp.attach(v_id, v_url);
  if (r->>'ok')::boolean is not true or (r->>'duplicate')::boolean is not true then
    raise exception 'FALLA §2e: la misma captura otra vez responde ok: %', r;
  end if;
  r := pg_temp.attach(v_id, pg_temp.receipt());
  if r->>'error' <> 'receipt_exists'
     or (select payment_receipt_url from public.orders where id = v_id) is distinct from v_url then
    raise exception 'FALLA §2f: una captura subida no se reemplaza desde la web: %', r;
  end if;
  -- La captura de otro pedido no sirve.
  v_other := (pg_temp.web_order('para_llevar')->>'order_id')::uuid;
  r := pg_temp.attach(v_other, v_url);
  if r->>'error' <> 'in_use' or (select payment_receipt_url from public.orders where id = v_other) is not null then
    raise exception 'FALLA §2g: la captura de otro pedido no se liga: %', r;
  end if;
  -- Sin cabeceras, client_ip() es «unknown» para todos: el tope por minuto
  -- de la conexión (10) se reinicia antes de seguir.
  delete from public.rate_limits;
  -- Lo cobrado, lo cancelado y lo que no es transferencia.
  v_other := (pg_temp.web_order('para_llevar')->>'order_id')::uuid;
  perform pg_temp.replica(true);
  update public.orders set payment_status = 'pagada', paid_at = now() where id = v_other;
  perform pg_temp.replica(false);
  if pg_temp.attach(v_other, pg_temp.receipt())->>'error' <> 'already_paid' then
    raise exception 'FALLA §2h: lo cobrado no pide captura';
  end if;
  v_other := (pg_temp.web_order('para_llevar')->>'order_id')::uuid;
  v_cash := (pg_temp.web_order('para_llevar')->>'order_id')::uuid;
  perform pg_temp.replica(true);
  update public.orders set status = 'cancelada' where id = v_other;
  update public.orders set payment_method = 'efectivo' where id = v_cash;
  perform pg_temp.replica(false);
  if pg_temp.attach(v_other, pg_temp.receipt())->>'error' <> 'invalid_state'
     or pg_temp.attach(v_cash, pg_temp.receipt())->>'error' <> 'not_transfer' then
    raise exception 'FALLA §2i: lo cancelado y lo que no es transferencia no reciben captura';
  end if;
  delete from public.rate_limits;
  -- El sexto intento de la hora por pedido.
  v_other := (pg_temp.web_order('para_llevar')->>'order_id')::uuid;
  for i in 1 .. 5 loop
    r := pg_temp.attach(v_other, pg_temp.receipt(false));
  end loop;
  r := pg_temp.attach(v_other, pg_temp.receipt());
  if r->>'error' <> 'rate_limited' then
    raise exception 'FALLA §2j: el sexto intento de la hora espera: %', r;
  end if;
  -- Permisos: la web la llama; lo interno no.
  if not has_function_privilege('anon', 'public.attach_order_receipt(jsonb)', 'EXECUTE')
     or not has_function_privilege('authenticated', 'public.attach_order_receipt(jsonb)', 'EXECUTE') then
    raise exception 'FALLA §2k: la web liga su captura';
  end if;
  if has_function_privilege('anon', 'public.receipt_deadline_hours(text)', 'EXECUTE')
     or has_function_privilege('authenticated', 'public.receipt_deadline_hours(text)', 'EXECUTE') then
    raise exception 'FALLA §2l: receipt_deadline_hours es interna';
  end if;
  -- La marca de la tarjeta del panel: el personal sí, el público no.
  if has_function_privilege('anon', 'public.order_receipt_missing(public.orders)', 'EXECUTE')
     or not has_function_privilege('authenticated', 'public.order_receipt_missing(public.orders)', 'EXECUTE') then
    raise exception 'FALLA §2l: order_receipt_missing es del panel, no del público';
  end if;
  raise notice 'OK §2: la captura se liga una vez, recién subida y de nadie más; lo cobrado, cancelado o en efectivo no; el sexto intento espera; permisos';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) Sin captura no hay cocina
-- ---------------------------------------------------------------------
begin;
do $$
declare
  r       jsonb;
  v_id    uuid;
  v_owner uuid := pg_temp.mk_admin();
  v_res   uuid;
  v_out   text;
begin
  perform pg_temp.reset();
  v_id := (pg_temp.web_order('para_llevar')->>'order_id')::uuid;
  v_out := pg_temp.to_kitchen(v_id);
  if v_out <> 'receipt_missing' or (select status from public.orders where id = v_id) <> 'nueva' then
    raise exception 'FALLA §3a: sin captura la cocina no empieza: %', v_out;
  end if;
  perform pg_temp.attach(v_id, pg_temp.receipt());
  if pg_temp.to_kitchen(v_id) <> 'ok' then
    raise exception 'FALLA §3b: con la captura (sin verificar) la cocina empieza';
  end if;
  -- Cobrado por otra vía: pasa.
  v_id := (pg_temp.web_order('para_llevar')->>'order_id')::uuid;
  perform pg_temp.replica(true);
  update public.orders set payment_status = 'pagada', paid_at = now() where id = v_id;
  perform pg_temp.replica(false);
  if pg_temp.to_kitchen(v_id) <> 'ok' then
    raise exception 'FALLA §3c: lo cobrado pasa a la cocina sin captura';
  end if;
  -- Lo del personal no la pide.
  perform pg_temp.as_user(v_owner);
  r := public.create_order(jsonb_build_object('customer_name', 'CI local', 'order_type', 'para_llevar',
         'payment_method', 'transferencia'),
       jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', 1)));
  perform pg_temp.as_user(null);
  if pg_temp.to_kitchen((r->>'order_id')::uuid) <> 'ok' then
    raise exception 'FALLA §3d: el pedido del personal no pide captura';
  end if;
  -- La cuenta de una reserva de la web: sin anticipo no; con su captura sí.
  r := pg_temp.web_reservation(null);
  v_res := (r->>'reservation_id')::uuid;
  if pg_temp.to_kitchen(pg_temp.acc_order(v_res, 'Ana')) <> 'receipt_missing' then
    raise exception 'FALLA §3e: la cuenta de una reserva sin anticipo no pasa a la cocina';
  end if;
  r := pg_temp.attach(pg_temp.acc_order(v_res, 'Luis'), pg_temp.receipt());
  if (r->>'ok')::boolean is not true or pg_temp.to_kitchen(pg_temp.acc_order(v_res, 'Ana')) <> 'ok' then
    raise exception 'FALLA §3f: con la captura del anticipo por cualquier cuenta, sí: %', r;
  end if;
  raise notice 'OK §3: sin captura no hay cocina (receipt_missing); con captura, cobrado o del personal, sí; la reserva, con su anticipo';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) cancel_expired_unpaid: al vencer el plazo
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_late  uuid;
  v_soon  uuid;
  v_with  uuid;
  v_res   uuid;
  v_res2  uuid;
  v_old   uuid;
  v_row   record;
  v_event record;
begin
  perform pg_temp.reset();
  -- El plato de prueba lleva 1 de su insumo (1000): cada pedido descuenta 1.
  v_late := (pg_temp.web_order('para_llevar')->>'order_id')::uuid;
  v_soon := (pg_temp.web_order('para_llevar')->>'order_id')::uuid;
  v_with := (pg_temp.web_order('para_llevar')->>'order_id')::uuid;
  perform pg_temp.attach(v_with, pg_temp.receipt());
  if pg_temp.stock() <> 997 then
    raise exception 'FALLA §4 (preparación): los tres pedidos descuentan 3';
  end if;
  update public.orders set receipt_deadline_at = now() - interval '1 minute' where id in (v_late, v_with);
  perform public.cancel_expired_unpaid();
  select status, cancel_kind, cancel_reason_code, stock_restored_at into v_row from public.orders where id = v_late;
  select reason_code, note into v_event from public.order_events
   where order_id = v_late and event = 'estado' and to_status = 'cancelada';
  if v_row.status <> 'cancelada' or v_row.cancel_reason_code <> 'payment_not_received' or v_row.stock_restored_at is null
     or v_event.note not like '%comprobante%' or pg_temp.stock() <> 998 then
    raise exception 'FALLA §4a: al vencer se anula con «No llegó el pago», la nota del plazo y el stock vuelve: % / %',
      row_to_json(v_row), row_to_json(v_event);
  end if;
  if (select status from public.orders where id = v_soon) <> 'nueva'
     or (select status from public.orders where id = v_with) <> 'nueva' then
    raise exception 'FALLA §4b: antes del plazo, o con la captura subida, no se anula';
  end if;
  -- La reserva de la web sin captura: vence a su plazo, no 24 horas antes de la fecha.
  v_res := (pg_temp.web_reservation(jsonb_build_object('reservation_at', now() + interval '20 hours'))->>'reservation_id')::uuid;
  v_res2 := (pg_temp.web_reservation(jsonb_build_object('reservation_at', now() + interval '20 hours',
                                                         'customer_phone', '0990000083'))->>'reservation_id')::uuid;
  update public.reservations set receipt_deadline_at = now() - interval '1 minute' where id = v_res2;
  -- Una vieja (sin plazo) para dentro de 20 horas cuya captura se rechazó hace
  -- más de 24 horas y no llegó otra: se anula (F-82: el rechazo da otro plazo).
  v_old := (pg_temp.web_reservation(jsonb_build_object('reservation_at', now() + interval '20 hours',
                                                        'customer_phone', '0990000084',
                                                        'payment_receipt_url', pg_temp.receipt()))->>'reservation_id')::uuid;
  update public.reservation_payments
     set status = 'rechazado', rejected_reason = 'No llegó', verified_at = now() - interval '25 hours'
   where reservation_id = v_old;
  perform public.cancel_expired_unpaid();
  if (select status from public.reservations where id = v_res) <> 'abierta' then
    raise exception 'FALLA §4c: la reserva sin captura dentro de su plazo sigue, aunque falten menos de 24 horas';
  end if;
  if (select status from public.reservations where id = v_res2) <> 'cancelada'
     or exists (select 1 from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
                 where a.reservation_id = v_res2 and o.status <> 'cancelada')
     or not exists (select 1 from public.order_events e
                     where e.order_id = pg_temp.acc_order(v_res2, 'Ana') and e.to_status = 'cancelada'
                       and e.note like '%comprobante del anticipo%') then
    raise exception 'FALLA §4d: al vencer su plazo, la reserva y sus cuentas se anulan con la nota del comprobante';
  end if;
  if (select status from public.reservations where id = v_old) <> 'cancelada' then
    raise exception 'FALLA §4e: la reserva rechazada hace más de un plazo, sin otra captura, se anula';
  end if;
  raise notice 'OK §4: al vencer se anula y el stock vuelve; antes o con captura, no; las reservas, a su plazo o con la regla de antes';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 5) cancel_order con una captura sin verificar (F-40)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  r       jsonb;
  v_owner uuid := pg_temp.mk_admin();
  v_with  uuid;
  v_none  uuid;
begin
  perform pg_temp.reset();
  v_with := (pg_temp.web_order('para_llevar', pg_temp.receipt())->>'order_id')::uuid;
  v_none := (pg_temp.web_order('para_llevar')->>'order_id')::uuid;
  perform pg_temp.as_user(v_owner);
  r := public.cancel_order(jsonb_build_object('order_id', v_with, 'reason_code', 'customer_request'));
  if r->>'error' <> 'receipt_unverified' or (select status from public.orders where id = v_with) <> 'nueva' then
    raise exception 'FALLA §5a: con captura sin verificar no se cancela por otro motivo: %', r;
  end if;
  r := public.cancel_order(jsonb_build_object('order_id', v_with, 'reason_code', 'payment_not_received'));
  if (r->>'ok')::boolean is not true or (select cancel_reason_code from public.orders where id = v_with) <> 'payment_not_received' then
    raise exception 'FALLA §5b: con «No llegó el pago» sí: %', r;
  end if;
  r := public.cancel_order(jsonb_build_object('order_id', v_none, 'reason_code', 'customer_request'));
  if (r->>'ok')::boolean is not true then
    raise exception 'FALLA §5c: sin captura se cancela como siempre: %', r;
  end if;
  raise notice 'OK §5: F-40, una captura sin verificar se cancela sin cobrar solo con «No llegó el pago»';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 6) El seguimiento: si hay captura y el plazo, nunca la URL
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_id    uuid;
  v_track jsonb;
  v_res   uuid;
begin
  perform pg_temp.reset();
  v_id := (pg_temp.web_order('para_llevar')->>'order_id')::uuid;
  v_track := public.track_orders_v2(array[v_id])->'orders'->0;
  if (v_track->>'has_receipt')::boolean is not false
     or (v_track->>'receipt_deadline_at')::timestamptz <> now() + interval '2 hours' then
    raise exception 'FALLA §6a: sin captura y con su plazo: %', v_track;
  end if;
  perform pg_temp.attach(v_id, pg_temp.receipt());
  v_track := public.track_orders_v2(array[v_id])->'orders'->0;
  if (v_track->>'has_receipt')::boolean is not true or v_track::text like '%payment-receipts%' then
    raise exception 'FALLA §6b: con captura, sin mostrar su dirección: %', v_track;
  end if;
  v_res := (pg_temp.web_reservation(null)->>'reservation_id')::uuid;
  v_track := public.track_orders_v2(array[pg_temp.acc_order(v_res, 'Ana')])->'orders'->0->'reservation';
  if (v_track->>'advance_online')::boolean is not true or v_track->>'advance' <> 'pendiente'
     or (v_track->>'receipt_deadline_at')::timestamptz <> now() + interval '24 hours' then
    raise exception 'FALLA §6c: la reserva dice que su anticipo se paga en línea, está pendiente y su plazo: %', v_track;
  end if;
  raise notice 'OK §6: el seguimiento dice si hay captura y su plazo, sin la URL';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 7) La reserva de la web sin captura
-- ---------------------------------------------------------------------
begin;
do $$
declare
  r       jsonb;
  v_res   uuid;
  v_url   text;
  v_owner uuid := pg_temp.mk_admin();
  v_pay   uuid;
begin
  perform pg_temp.reset();
  r := pg_temp.web_reservation(null);
  v_res := (r->>'reservation_id')::uuid;
  if (r->>'ok')::boolean is not true
     or (r->>'receipt_deadline_at')::timestamptz <> now() + interval '24 hours'
     or (select receipt_deadline_at from public.reservations where id = v_res) <> now() + interval '24 hours'
     or exists (select 1 from public.reservation_payments where reservation_id = v_res) then
    raise exception 'FALLA §7a: la reserva sin captura nace con 24 horas y sin pago: %', r;
  end if;
  -- Hasta 3 esperando la captura por teléfono.
  perform pg_temp.web_reservation(null);
  perform pg_temp.web_reservation(null);
  r := pg_temp.web_reservation(null);
  if r->>'error' <> 'too_many_unpaid' then
    raise exception 'FALLA §7b: la cuarta reserva sin captura del mismo teléfono espera: %', r;
  end if;
  -- La captura por la cuenta de Luis: el anticipo de toda la reserva (la mitad de 3 limonadas).
  v_url := pg_temp.receipt();
  r := pg_temp.attach(pg_temp.acc_order(v_res, 'Luis'), v_url);
  select id into v_pay from public.reservation_payments where reservation_id = v_res;
  if (r->>'ok')::boolean is not true
     or (select row(amount, method, status, receipt_url = v_url)::text from public.reservation_payments where id = v_pay)
        <> row(round((select sum(o.total) from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
                       where a.reservation_id = v_res) / 2, 2), 'transferencia', 'por_verificar', true)::text then
    raise exception 'FALLA §7c: la captura crea el anticipo por verificar por la mitad: % / %', r,
      (select row_to_json(p) from public.reservation_payments p where id = v_pay);
  end if;
  if (pg_temp.attach(pg_temp.acc_order(v_res, 'Ana'), v_url)->>'duplicate')::boolean is not true
     or pg_temp.attach(pg_temp.acc_order(v_res, 'Ana'), pg_temp.receipt())->>'error' <> 'receipt_exists' then
    raise exception 'FALLA §7d: la misma captura responde ok; otra no se suma mientras esa espera';
  end if;
  -- Verificada, no pide otra; rechazada, sí.
  perform pg_temp.as_user(v_owner);
  r := public.verify_reservation_payment(jsonb_build_object('payment_id', v_pay, 'approve', true));
  perform pg_temp.as_user(null);
  if (r->>'ok')::boolean is not true
     or pg_temp.attach(pg_temp.acc_order(v_res, 'Ana'), pg_temp.receipt())->>'error' <> 'already_paid' then
    raise exception 'FALLA §7e: con el anticipo verificado no hace falta otra captura: %', r;
  end if;
  r := pg_temp.web_reservation(jsonb_build_object('customer_phone', '0990000085'));
  v_res := (r->>'reservation_id')::uuid;
  perform pg_temp.attach(pg_temp.acc_order(v_res, 'Ana'), pg_temp.receipt());
  update public.reservation_payments set status = 'rechazado', rejected_reason = 'No llegó' where reservation_id = v_res;
  r := pg_temp.attach(pg_temp.acc_order(v_res, 'Ana'), pg_temp.receipt());
  if (r->>'ok')::boolean is not true
     or (select count(*) from public.reservation_payments where reservation_id = v_res and status = 'por_verificar') <> 1 then
    raise exception 'FALLA §7f: tras un rechazo, la nueva captura vuelve a quedar por verificar: %', r;
  end if;
  raise notice 'OK §7: la reserva sin captura nace con plazo; 3 por teléfono; la captura llega por la cuenta como anticipo por verificar';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 8) La revisión adversaria de B6.1 (F-82 a F-89)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  r        jsonb;
  r2       jsonb;
  v_owner  uuid := pg_temp.mk_admin();
  v_res    uuid;
  v_pay    uuid;
  v_id     uuid;
  v_cash   uuid;
  v_out    text;
  v_msg    text;
  v_ref    uuid := gen_random_uuid();
  v_track  jsonb;
  v_total  numeric;
begin
  perform pg_temp.reset();
  -- F-82: la captura llegó a tiempo, el plazo venció y el personal la rechaza
  -- ahora: la reserva no se anula al instante; otro plazo desde el rechazo.
  v_res := (pg_temp.web_reservation(jsonb_build_object('customer_phone', '0990000091'))->>'reservation_id')::uuid;
  perform pg_temp.attach(pg_temp.acc_order(v_res, 'Ana'), pg_temp.receipt());
  update public.reservations set receipt_deadline_at = now() - interval '1 minute' where id = v_res;
  select id into v_pay from public.reservation_payments where reservation_id = v_res;
  perform pg_temp.as_user(v_owner);
  r := public.verify_reservation_payment(jsonb_build_object('payment_id', v_pay, 'approve', false,
                                                            'reason', 'La captura está borrosa'));
  perform pg_temp.as_user(null);
  perform public.cancel_expired_unpaid();
  if (r->>'ok')::boolean is not true or (select status from public.reservations where id = v_res) <> 'abierta'
     or public.reservation_receipt_deadline(v_res) <> now() + interval '24 hours' then
    raise exception 'FALLA §8a: rechazar después del plazo da otro plazo completo (F-82): % / %', r,
      public.reservation_receipt_deadline(v_res);
  end if;
  update public.reservation_payments set verified_at = now() - interval '25 hours' where id = v_pay;
  perform public.cancel_expired_unpaid();
  if (select status from public.reservations where id = v_res) <> 'cancelada'
     or not exists (select 1 from public.order_events e
                     where e.order_id = pg_temp.acc_order(v_res, 'Ana') and e.to_status = 'cancelada'
                       and e.note like '%rechazó la captura%') then
    raise exception 'FALLA §8b: sin otra captura en el plazo nuevo, se anula diciendo que se rechazó';
  end if;

  -- F-83: deshacer la anulación por plazo da otro plazo; a la cocina, el mensaje propio.
  delete from public.rate_limits;
  v_id := (pg_temp.web_order('para_llevar')->>'order_id')::uuid;
  update public.orders set receipt_deadline_at = now() - interval '1 minute' where id = v_id;
  perform public.cancel_expired_unpaid();
  begin
    update public.orders set status = 'preparando' where id = v_id;
    v_msg := 'pasó';
  exception when sqlstate 'P0001' then
    get stacked diagnostics v_msg = message_text;
  end;
  if (select status from public.orders where id = v_id) <> 'cancelada' or v_msg not like '%reactívalo como «Nueva»%' then
    raise exception 'FALLA §8c: un anulado sin captura no va a la cocina y el mensaje dice reactivarlo como «Nueva» (F-83): %', v_msg;
  end if;
  -- El reloj de la transacción no avanza: la reactivación se mira como de dentro de 2 h 30.
  update public.orders set status = 'nueva' where id = v_id;
  update public.orders set receipt_deadline_at = now() - interval '3 hours' where id = v_id;
  perform pg_temp.replica(true);
  update public.orders set state_changed_at = now() - interval '30 minutes' where id = v_id;
  perform pg_temp.replica(false);
  perform public.cancel_expired_unpaid();
  if (select status from public.orders where id = v_id) <> 'nueva'
     or public.order_receipt_deadline((select o from public.orders o where o.id = v_id)) <> now() + interval '90 minutes' then
    raise exception 'FALLA §8d: reactivado tiene otro plazo desde la reactivación y no se vuelve a anular (F-83)';
  end if;

  -- F-84: el seguimiento dice cuánto transferir de anticipo (la mitad).
  v_res := (pg_temp.web_reservation(jsonb_build_object('customer_phone', '0990000092'))->>'reservation_id')::uuid;
  select sum(o.total) into v_total from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
   where a.reservation_id = v_res;
  v_track := public.track_orders_v2(array[pg_temp.acc_order(v_res, 'Luis')])->'orders'->0->'reservation';
  if (v_track->>'advance_expected')::numeric <> round(v_total / 2, 2) then
    raise exception 'FALLA §8e: el seguimiento dice el anticipo esperado (F-84): % / %', v_track, v_total;
  end if;

  -- F-86: si el personal cambió la forma de pago, el plazo de la captura ya no vence.
  delete from public.rate_limits;
  v_cash := (pg_temp.web_order('para_llevar')->>'order_id')::uuid;
  perform pg_temp.replica(true);
  update public.orders set payment_method = 'efectivo', receipt_deadline_at = now() - interval '1 minute' where id = v_cash;
  perform pg_temp.replica(false);
  perform public.cancel_expired_unpaid();
  if (select status from public.orders where id = v_cash) <> 'nueva' then
    raise exception 'FALLA §8f: lo que ya no es transferencia no vence por la captura (F-86)';
  end if;

  -- F-87: order_receipt_missing corre con los permisos de quien la llama.
  if (select prosecdef from pg_proc where oid = 'public.order_receipt_missing(public.orders)'::regprocedure) then
    raise exception 'FALLA §8g: order_receipt_missing no es security definer (F-87)';
  end if;

  -- F-89: el reintento con la misma clave trae también el plazo.
  delete from public.rate_limits;
  r := public.create_order(jsonb_build_object('client_ref', v_ref, 'customer_name', 'CI Reintento',
         'customer_phone', '0990000093', 'order_type', 'para_llevar', 'payment_method', 'transferencia',
         'consent_version', pg_temp.consent()),
       jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', 1)));
  r2 := public.create_order(jsonb_build_object('client_ref', v_ref, 'customer_name', 'CI Reintento',
          'customer_phone', '0990000093', 'order_type', 'para_llevar', 'payment_method', 'transferencia',
          'consent_version', pg_temp.consent()),
        jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', 1)));
  if (r2->>'duplicate')::boolean is not true or r2->>'receipt_deadline_at' is distinct from r->>'receipt_deadline_at' then
    raise exception 'FALLA §8h: el reintento devuelve el mismo plazo (F-89): % / %', r, r2;
  end if;
  raise notice 'OK §8: F-82 a F-89 (rechazo con otro plazo, deshacer con otro plazo, anticipo esperado, forma de pago, permisos, reintento)';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 9) F-85: la captura que llega al crear sigue la regla de attach_order_receipt
-- ---------------------------------------------------------------------
-- Se compara con «is distinct from»: con «<>», una respuesta ok (sin
-- error) daría null y la prueba pasaría sin la migración.
begin;
do $$
declare
  r        jsonb;
  r2       jsonb;
  v_owner  uuid := pg_temp.mk_admin();
  v_url    text;
  v_paid   text;
  v_body   jsonb;
  v_other  uuid;
  v_res    uuid;
  v_ref    uuid := gen_random_uuid();
  v_orders bigint;
  v_resvs  bigint;
  v_stock  numeric;
begin
  perform pg_temp.reset();
  perform pg_temp.dish();
  v_stock := pg_temp.stock();
  select count(*) into v_orders from public.orders;
  select count(*) into v_resvs from public.reservations;

  -- Un pedido de la web: una URL sin archivo o un archivo de hace más de una
  -- hora no entran, y no dejan pedido ni descuentan stock.
  r := pg_temp.web_order('para_llevar', pg_temp.receipt(false));
  r2 := pg_temp.web_order('para_llevar', pg_temp.receipt(true, '2 hours'));
  if r->>'error' is distinct from 'receipt_not_found'
     or r->>'message' is distinct from 'No encontramos la captura que subiste: vuelve a subirla.'
     or r2->>'error' is distinct from 'receipt_not_found'
     or (select count(*) from public.orders) <> v_orders or pg_temp.stock() <> v_stock then
    raise exception 'FALLA §9a: al crear, una URL sin archivo o un archivo viejo no entran (receipt_not_found): % / %', r, r2;
  end if;
  -- El personal tampoco: la regla es del archivo, no de quien llama.
  perform pg_temp.as_user(v_owner);
  r := public.create_order(jsonb_build_object('customer_name', 'CI local', 'order_type', 'para_llevar',
         'payment_method', 'transferencia', 'payment_receipt_url', pg_temp.receipt(false)),
       jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', 1)));
  perform pg_temp.as_user(null);
  if r->>'error' is distinct from 'receipt_not_found' or (select count(*) from public.orders) <> v_orders then
    raise exception 'FALLA §9b: el personal tampoco crea con una captura que no existe: %', r;
  end if;

  -- Recién subida: entra con su captura y sin plazo; el reintento con la
  -- misma clave devuelve el mismo pedido (DR42), no in_use.
  v_url := pg_temp.receipt();
  v_body := jsonb_build_object('client_ref', v_ref, 'customer_name', 'CI Comprobante al crear',
    'customer_phone', '0990000094', 'order_type', 'para_llevar', 'payment_method', 'transferencia',
    'payment_receipt_url', v_url, 'consent_version', pg_temp.consent());
  r := public.create_order(v_body, jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', 1)));
  r2 := public.create_order(v_body, jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', 1)));
  if (r->>'ok')::boolean is not true or r ? 'receipt_deadline_at'
     or (select payment_receipt_url from public.orders where id = (r->>'order_id')::uuid) is distinct from v_url
     or (r2->>'duplicate')::boolean is not true or r2->>'order_id' is distinct from r->>'order_id'
     or pg_temp.stock() <> v_stock - 1 then
    raise exception 'FALLA §9c: con un archivo recién subido entra; el reintento devuelve el mismo pedido: % / %', r, r2;
  end if;

  -- Ese archivo ya no sirve para otro pedido ni para una reserva, tampoco
  -- ligado después (in_use, con los mensajes de attach_order_receipt).
  delete from public.rate_limits;
  select count(*) into v_orders from public.orders;
  r := pg_temp.web_order('para_llevar', v_url);
  r2 := pg_temp.web_reservation(jsonb_build_object('payment_receipt_url', v_url));
  if r->>'error' is distinct from 'in_use'
     or r->>'message' is distinct from 'Esa captura ya está en otro pedido: sube la de este pedido.'
     or r2->>'error' is distinct from 'in_use'
     or r2->>'message' is distinct from 'Esa captura ya está en otro pedido: sube la de esta reserva.'
     or (select count(*) from public.orders) <> v_orders
     or (select count(*) from public.reservations) <> v_resvs then
    raise exception 'FALLA §9d: la captura de un pedido no crea otro pedido ni una reserva (in_use): % / %', r, r2;
  end if;
  v_other := (pg_temp.web_order('para_llevar')->>'order_id')::uuid;
  r := pg_temp.attach(v_other, v_url);
  if r->>'error' is distinct from 'in_use' then
    raise exception 'FALLA §9e: la captura con la que se creó un pedido no se liga a otro: %', r;
  end if;

  -- Una reserva de la web: lo mismo con la captura del anticipo.
  delete from public.rate_limits;
  select count(*) into v_orders from public.orders;
  r := pg_temp.web_reservation(jsonb_build_object('payment_receipt_url', pg_temp.receipt(false)));
  r2 := pg_temp.web_reservation(jsonb_build_object('payment_receipt_url', pg_temp.receipt(true, '2 hours')));
  if r->>'error' is distinct from 'receipt_not_found' or r2->>'error' is distinct from 'receipt_not_found'
     or (select count(*) from public.reservations) <> v_resvs
     or (select count(*) from public.orders) <> v_orders then
    raise exception 'FALLA §9f: la reserva con una URL sin archivo o un archivo viejo no entra ni deja nada: % / %', r, r2;
  end if;
  v_paid := pg_temp.receipt();
  v_ref := gen_random_uuid();
  r := pg_temp.web_reservation(jsonb_build_object('client_ref', v_ref, 'payment_receipt_url', v_paid));
  r2 := pg_temp.web_reservation(jsonb_build_object('client_ref', v_ref, 'payment_receipt_url', v_paid));
  v_res := (r->>'reservation_id')::uuid;
  if (r->>'ok')::boolean is not true
     or (select string_agg(row(status, receipt_url = v_paid)::text, ',') from public.reservation_payments
          where reservation_id = v_res) is distinct from row('por_verificar', true)::text
     or (r2->>'duplicate')::boolean is not true or r2->>'reservation_id' is distinct from r->>'reservation_id' then
    raise exception 'FALLA §9g: con un archivo recién subido la reserva entra con su anticipo por verificar; el reintento devuelve la misma: % / %', r, r2;
  end if;
  -- El archivo del anticipo ya no sirve para otra reserva ni para un pedido.
  r := pg_temp.web_reservation(jsonb_build_object('payment_receipt_url', v_paid));
  r2 := pg_temp.web_order('para_llevar', v_paid);
  if r->>'error' is distinct from 'in_use' or r2->>'error' is distinct from 'in_use'
     or (select count(*) from public.reservations) <> v_resvs + 1 then
    raise exception 'FALLA §9h: la captura de un anticipo no crea otra reserva ni un pedido (in_use): % / %', r, r2;
  end if;

  -- La regla vive en dos funciones internas.
  if has_function_privilege('anon', 'public.receipt_claim(text)', 'EXECUTE')
     or has_function_privilege('authenticated', 'public.receipt_claim(text)', 'EXECUTE')
     or has_function_privilege('anon', 'public.receipt_in_use(text)', 'EXECUTE')
     or has_function_privilege('authenticated', 'public.receipt_in_use(text)', 'EXECUTE') then
    raise exception 'FALLA §9i: receipt_claim y receipt_in_use son internas';
  end if;
  raise notice 'OK §9: F-85, al crear la captura vale si existe, es de la última hora y es de nadie más (pedido y reserva, también el personal); el reintento devuelve lo que ya existe';
end $$;
rollback;
