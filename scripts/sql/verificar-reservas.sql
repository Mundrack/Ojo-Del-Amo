-- =====================================================================
-- Las reservas por cuentas, parte B-1 (6.1, docs/42) · pruebas como
-- postgres (CI). Cada bloque va en una transacción que se deshace.
--
-- 1) La web crea una reserva de dos cuentas: un pedido por cuenta con
--    platos, la cuenta sin platos sin pedido, el anticipo por verificar por
--    lo que calcula la base (todo o la mitad) y el mismo intento no crea dos.
-- 2) Lo que no se acepta: nombres repetidos, más de 8 cuentas, sin platos,
--    sin transferencia (sin comprobante, desde 6.4, nace con plazo); si una
--    cuenta falla (un especial que no corresponde) no queda nada.
-- 3) Verificar reparte lo pagado en los platos pedidos al reservar (la
--    mitad, en proporción, con el centavo en el plato más grande); rechazar
--    pide el motivo; el personal registra un pago hasta lo que falta.
-- 4) Agregar en el local: se suma al pedido de la cuenta (sin anticipo),
--    nace el pedido de una cuenta vacía, un plato servido vuelve a la cocina
--    y una cuenta cobrada no recibe más.
-- 5) Cobrar una cuenta: la caja espera solo lo que faltaba, los libros bajan
--    el anticipo de «Anticipos de clientes», la factura lleva dos formas de
--    pago que suman su total y la reserva se cierra al pagar la última.
-- 6) Una cuenta con anticipo no se cancela, anula ni devuelve suelta; una
--    reserva con anticipo verificado no se cancela sin devolverlo; sin él,
--    se cancela con motivo y contraseña.
-- 7) Las tareas: la reserva web sin pago se cancela 24 horas antes; con un
--    comprobante por verificar, no; el comprobante de la reserva no se
--    descarta; el seguimiento muestra la cuenta y lo que falta; y los
--    permisos de cada función.
-- 8) La revisión adversaria de B: una prueba por cada falla (F-58 a F-70).
-- 9) Dividir la cuenta al llegar (22-oct): cuentas nuevas (hasta 20, sin
--    repetir nombres), cambiar el nombre y pasar platos con lo que pagó el
--    anticipo, sin vaciar una cuenta y en la misma etapa de cocina (lo
--    descontado pasa con el plato).
-- 10) B6.7 · Cambiar la fecha: la reserva y sus cuentas, en la ventana de
--    90 días, con evento y bitácora, antes de que la cocina empiece.
-- 11) B6.7 · Cancelar una cuenta sola: motivo y contraseña (R35); su parte
--    del anticipo pasa a las otras cuentas; no con una transferencia por
--    verificar, ni la última, ni si el anticipo no cabe en las otras.
-- 12) B6.7 · Juntar dos cuentas: los platos pasan con lo que pagó el
--    anticipo y lo descontado; la que se junta queda cancelada
--    (account_merged); en la misma etapa de cocina y sin cortesías.
-- 13) B6.7 · El flujo de caja: el anticipo entra el día que se verifica, la
--    cuenta suma solo lo que faltaba y lo por cobrar resta lo ya pagado.
-- 14) La revisión de B6.7 (F-100): pasar o juntar platos entre una cuenta
--    que descuenta al momento y otra que aplaza no pierde ni duplica stock;
--    entre dos que descuentan al momento, lo descontado viaja con el plato;
--    un «juntar» rechazado no cambia nada (F-102). La cuenta juntada no se
--    reactiva (F-101, §12c) y la fecha nueva llega a las canceladas (§10e).
--    F-272 (§14e y §14f): un plato con alergias lleva el permiso de salud a
--    la cuenta que lo recibe y se borra con él; sin permiso en ninguna de las
--    dos, pasa sin sus alergias y con su aviso.
-- 15) F-68 (B9.1): lo agregado con la cocina empezada se descuenta con el
--     pedido de la cuenta, no con uno inventado.
-- 16) F-69 (B9.1): cobrar, cancelar, anular y decidir una devolución
--     bloquean la reserva de la cuenta antes que el pedido (el cruce con dos
--     sesiones lo prueba scripts/verificar-bloqueo-reservas.mjs).
-- 17) F-262 (D75, migración 20261029300000): con «Cobrar» abierto en una
--     cuenta, otra persona registra un pago del anticipo; confirm_payment con
--     lo que faltaba (expected_due) responde invalid_state con lo que falta
--     ahora y no cobra; un texto que no es número, invalid_input; con lo que
--     falta ahora cobra, y sin expected_due cobra como antes.
-- 18) F-270 (D76, migración 20261029305000): verificar y registrar un pago
--     del anticipo, la captura que llega por attach_order_receipt y el pago
--     al motorizado reescriben la orden (otro ctid) sin cambiar ningún
--     valor, para que el panel en vivo (que escucha orders) se entere; un
--     pedido que no existe no toca nada.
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
  insert into auth.users (id, email) values (v_id, 'reservas-admin-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
create or replace function pg_temp.reset() returns void language plpgsql as $$
begin
  delete from public.rate_limits;
  perform pg_temp.open_all_day();
  perform pg_temp.as_user(null);
end $$;
create or replace function pg_temp.item(p_name text) returns uuid language sql as $$
  select id from public.menu_items where name = p_name and archived_at is null order by created_at limit 1;
$$;
-- Una captura recién subida al bucket: desde F-85 (migración 20261028010000)
-- create_reservation exige que el archivo exista, como attach_order_receipt.
create or replace function pg_temp.receipt() returns text language plpgsql as $$
declare
  v_path text := to_char(now() at time zone 'America/Guayaquil', 'YYYY-MM-DD') || '/'
                 || replace(gen_random_uuid()::text, '-', '') || '.png';
begin
  insert into storage.objects (bucket_id, name) values ('payment-receipts', v_path);
  return public.app_storage_host() || '/storage/v1/object/public/payment-receipts/' || v_path;
end $$;
-- Una reserva de la web: dos cuentas con platos y una vacía.
create or replace function pg_temp.web_reservation(p_extra jsonb, p_accounts jsonb) returns jsonb language sql as $$
  select public.create_reservation(
    jsonb_build_object(
      'client_ref', gen_random_uuid(),
      'customer_name', 'CI Reserva', 'customer_phone', '0990000071',
      'reservation_at', now() + interval '3 days', 'people_count', 6,
      'advance_plan', 'mitad', 'payment_method', 'transferencia', 'payment_receipt_url', pg_temp.receipt(),
      'consent_version', (select value #>> '{}' from public.app_settings where key = 'privacy_version')
    ) || coalesce(p_extra, '{}'::jsonb),
    p_accounts);
$$;
create or replace function pg_temp.accounts_two() returns jsonb language sql as $$
  select jsonb_build_array(
    jsonb_build_object('name', 'Ana', 'items', jsonb_build_array(
      jsonb_build_object('menu_item_id', pg_temp.item('Rack de Cordero'), 'quantity', 1),
      jsonb_build_object('menu_item_id', pg_temp.item('Limonada'), 'quantity', 2))),
    jsonb_build_object('name', 'Luis', 'items', jsonb_build_array(
      jsonb_build_object('menu_item_id', pg_temp.item('Limonada'), 'quantity', 1))),
    jsonb_build_object('name', 'Familia Pérez', 'items', '[]'::jsonb));
$$;
-- El pedido de una cuenta por su nombre.
create or replace function pg_temp.acc_order(p_res uuid, p_name text) returns uuid language sql as $$
  select o.id from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
   where a.reservation_id = p_res and a.name = p_name;
$$;
-- Un turno abierto de la caja principal para p_uid.
create or replace function pg_temp.shift(p_uid uuid) returns uuid language plpgsql as $$
declare v_id uuid;
begin
  insert into public.cash_sessions (cash_register_id, branch_id, opened_by, opening_float, status)
  select r.id, b.id, p_uid, 10, 'open'
    from public.branches b join public.cash_registers r on r.branch_id = b.id and r.kind = 'pos'
   where b.is_default order by r.created_at limit 1
  returning id into v_id;
  return v_id;
end $$;

-- ---------------------------------------------------------------------
-- 1) La web crea la reserva con sus cuentas
-- ---------------------------------------------------------------------
begin;
do $$
declare
  r     jsonb;
  r2    jsonb;
  v_res uuid;
  v_ana uuid;
  v_ref uuid := gen_random_uuid();
begin
  perform pg_temp.reset();
  r := pg_temp.web_reservation(jsonb_build_object('client_ref', v_ref), pg_temp.accounts_two());
  v_res := (r->>'reservation_id')::uuid;
  if (r->>'ok')::boolean is not true or jsonb_array_length(r->'orders') <> 2 or (r->>'total')::numeric <> 22.50 then
    raise exception 'FALLA §1a: dos cuentas con platos dan dos pedidos por 22,50: %', r;
  end if;
  if (select count(*) from public.reservation_accounts where reservation_id = v_res) <> 3
     or exists (select 1 from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
                 where a.reservation_id = v_res and a.name = 'Familia Pérez') then
    raise exception 'FALLA §1b: la cuenta sin platos existe pero sin pedido';
  end if;
  v_ana := pg_temp.acc_order(v_res, 'Ana');
  -- La forma de pago de la cuenta se elige al cobrarla en el local.
  if (select row(o.status, o.payment_status, o.payment_method, o.order_type, o.customer_name)::text
        from public.orders o where o.id = v_ana) <> '(nueva,pendiente,pendiente,reserva,Ana)'
     or exists (select 1 from public.order_items where order_id = v_ana and not preordered) then
    raise exception 'FALLA §1c: la cuenta nace sin cobrar ni forma de pago, en «nueva», a su nombre y con sus platos pedidos al reservar';
  end if;
  if (select row(p.amount, p.method, p.status)::text from public.reservation_payments p
       where p.reservation_id = v_res) <> '(11.25,transferencia,por_verificar)' then
    raise exception 'FALLA §1d: la mitad de 22,50 queda por verificar con su comprobante';
  end if;
  if (select seen_at from public.reservations where id = v_res) is not null
     or (select channel from public.reservations where id = v_res) <> 'web' then
    raise exception 'FALLA §1e: la reserva de la web nace sin ver (la pestaña titila)';
  end if;
  r2 := pg_temp.web_reservation(jsonb_build_object('client_ref', v_ref), pg_temp.accounts_two());
  if (r2->>'reservation_id')::uuid <> v_res or (r2->>'duplicate')::boolean is not true
     or (select count(*) from public.reservations where client_ref = v_ref) <> 1 then
    raise exception 'FALLA §1f: el mismo intento devuelve la misma reserva: %', r2;
  end if;
  raise notice 'OK §1: la web crea la reserva, un pedido por cuenta con platos y el anticipo por verificar';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) Lo que no se acepta, y si una cuenta falla no queda nada
-- ---------------------------------------------------------------------
begin;
do $$
declare
  r      jsonb;
  v_one  jsonb := jsonb_build_array(jsonb_build_object('name', 'Ana', 'items', jsonb_build_array(
                    jsonb_build_object('menu_item_id', pg_temp.item('Limonada')))));
  v_before int := (select count(*) from public.reservations);
begin
  perform pg_temp.reset();
  r := pg_temp.web_reservation(null, jsonb_build_array(
         jsonb_build_object('name', 'Ana', 'items', '[]'::jsonb), jsonb_build_object('name', ' ana ', 'items', '[]'::jsonb)));
  if r->>'error' <> 'invalid_input' then
    raise exception 'FALLA §2a: dos cuentas con el mismo nombre: %', r;
  end if;
  r := pg_temp.web_reservation(null, (select jsonb_agg(jsonb_build_object('name', 'C' || g, 'items', '[]'::jsonb))
                                        from generate_series(1, 9) g));
  if r->>'error' <> 'invalid_input' then
    raise exception 'FALLA §2b: más de 8 cuentas: %', r;
  end if;
  r := pg_temp.web_reservation(null, jsonb_build_array(jsonb_build_object('name', 'Ana', 'items', '[]'::jsonb)));
  if r->>'error' <> 'empty_cart' then
    raise exception 'FALLA §2c: el público reserva con platos: %', r;
  end if;
  r := pg_temp.web_reservation(jsonb_build_object('payment_method', 'efectivo'), v_one);
  if r->>'error' <> 'payment_not_allowed' then
    raise exception 'FALLA §2d: la web paga el anticipo por transferencia: %', r;
  end if;
  r := pg_temp.web_reservation(jsonb_build_object('advance_plan', 'ninguno'), v_one);
  if r->>'error' <> 'invalid_input' then
    raise exception 'FALLA §2f: la web paga todo o la mitad: %', r;
  end if;
  -- La segunda cuenta pide el especial con 6 personas (hace falta 20): nada queda.
  r := pg_temp.web_reservation(null, jsonb_build_array(
         jsonb_build_object('name', 'Ana', 'items', jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.item('Limonada')))),
         jsonb_build_object('name', 'Luis', 'items', jsonb_build_array(jsonb_build_object(
           'menu_item_id', pg_temp.item('Parrillada de pollo'), 'variant_label', 'Papas fritas')))));
  if r->>'error' <> 'item_not_available' or r->>'account' <> 'Luis'
     or (select count(*) from public.reservations) <> v_before
     or exists (select 1 from public.orders where customer_name = 'Ana' and created_at > now() - interval '1 minute') then
    raise exception 'FALLA §2g: si una cuenta falla no queda ni la reserva ni la otra cuenta: %', r;
  end if;
  -- 6.4 (B6.1): sin comprobante la reserva nace con su plazo para subirlo
  -- (lo prueba entero verificar-comprobante-despues.sql; va al final porque
  -- sí crea una reserva y §2g cuenta las que hay).
  r := pg_temp.web_reservation(jsonb_build_object('payment_receipt_url', null), v_one);
  if (r->>'ok')::boolean is not true or r->>'receipt_deadline_at' is null then
    raise exception 'FALLA §2e: sin comprobante la reserva nace con su plazo: %', r;
  end if;
  raise notice 'OK §2: lo que no se acepta se rechaza y una cuenta que falla no deja nada';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) Verificar reparte lo pagado; rechazar pide el motivo; registrar
-- ---------------------------------------------------------------------
begin;
do $$
declare
  r       jsonb;
  v_res   uuid;
  v_pay   uuid;
  v_admin uuid := pg_temp.mk_admin();
  v_rack  numeric;
  v_sum   numeric;
begin
  perform pg_temp.reset();
  r := pg_temp.web_reservation(null, pg_temp.accounts_two());
  v_res := (r->>'reservation_id')::uuid;
  select id into v_pay from public.reservation_payments where reservation_id = v_res;
  perform pg_temp.as_user(null);
  r := public.verify_reservation_payment(jsonb_build_object('payment_id', v_pay, 'approve', true));
  if r->>'error' <> 'forbidden' then
    raise exception 'FALLA §3a: el público no verifica pagos: %', r;
  end if;
  perform pg_temp.as_user(v_admin);
  r := public.verify_reservation_payment(jsonb_build_object('payment_id', v_pay, 'approve', false));
  if r->>'error' <> 'invalid_input' then
    raise exception 'FALLA §3b: rechazar pide el motivo: %', r;
  end if;
  r := public.verify_reservation_payment(jsonb_build_object('payment_id', v_pay, 'approve', true));
  if (r->>'ok')::boolean is not true then
    raise exception 'FALLA §3c: el dueño verifica: %', r;
  end if;
  select sum(i.prepaid) into v_sum from public.order_items i
    join public.orders o on o.id = i.order_id join public.reservation_accounts a on a.id = o.reservation_account_id
   where a.reservation_id = v_res;
  select i.prepaid into v_rack from public.order_items i where i.order_id = pg_temp.acc_order(v_res, 'Ana')
     and i.name = 'Rack de Cordero';
  if v_sum <> 11.25 or v_rack not in (8.25, 8.26)
     or exists (select 1 from public.order_items i join public.orders o on o.id = i.order_id
                 join public.reservation_accounts a on a.id = o.reservation_account_id
                where a.reservation_id = v_res and i.prepaid > i.subtotal) then
    raise exception 'FALLA §3d: la mitad se reparte en proporción (suma 11,25; rack ~8,25): suma % rack %', v_sum, v_rack;
  end if;
  r := public.verify_reservation_payment(jsonb_build_object('payment_id', v_pay, 'approve', true));
  if r->>'error' <> 'invalid_state' then
    raise exception 'FALLA §3e: un pago se revisa una vez: %', r;
  end if;
  -- Lo que falta del anticipo son 11,25: más no se registra.
  r := public.register_reservation_payment(jsonb_build_object('reservation_id', v_res, 'amount', 12, 'method', 'tarjeta'));
  if r->>'error' <> 'invalid_input' then
    raise exception 'FALLA §3f: el anticipo no pasa de lo pedido al reservar: %', r;
  end if;
  r := public.register_reservation_payment(jsonb_build_object('reservation_id', v_res, 'amount', 11.25, 'method', 'tarjeta'));
  select sum(i.prepaid) into v_sum from public.order_items i
    join public.orders o on o.id = i.order_id join public.reservation_accounts a on a.id = o.reservation_account_id
   where a.reservation_id = v_res;
  if (r->>'ok')::boolean is not true or v_sum <> 22.50
     or exists (select 1 from public.order_items i join public.orders o on o.id = i.order_id
                 join public.reservation_accounts a on a.id = o.reservation_account_id
                where a.reservation_id = v_res and i.prepaid <> i.subtotal) then
    raise exception 'FALLA §3g: con el resto en tarjeta, todo lo pedido queda pagado: % %', r, v_sum;
  end if;
  raise notice 'OK §3: verificar reparte lo pagado en proporción; rechazar pide motivo; registrar hasta lo que falta';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) Agregar en el local
-- ---------------------------------------------------------------------
begin;
do $$
declare
  r       jsonb;
  v_res   uuid;
  v_ana   uuid;
  v_admin uuid := pg_temp.mk_admin();
  v_acc   uuid;
  v_total numeric;
begin
  perform pg_temp.reset();
  r := pg_temp.web_reservation(null, pg_temp.accounts_two());
  v_res := (r->>'reservation_id')::uuid;
  v_ana := pg_temp.acc_order(v_res, 'Ana');
  select total into v_total from public.orders where id = v_ana;
  perform pg_temp.as_user(null);
  r := public.add_order_items(jsonb_build_object('account_id',
         (select id from public.reservation_accounts where reservation_id = v_res and name = 'Ana'),
         'items', jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.item('Limonada')))));
  if r->>'error' <> 'forbidden' then
    raise exception 'FALLA §4a: el público no agrega platos: %', r;
  end if;
  perform pg_temp.as_user(v_admin);
  -- Ya están comiendo: la reserva era hace dos horas y el plato ya salió.
  update public.orders set reservation_at = now() - interval '2 hours', status = 'entregado' where id = v_ana;
  r := public.add_order_items(jsonb_build_object('account_id',
         (select id from public.reservation_accounts where reservation_id = v_res and name = 'Ana'),
         'items', jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.item('Limonada'), 'quantity', 2))));
  if (r->>'ok')::boolean is not true or (r->>'order_id')::uuid <> v_ana or (r->>'added')::numeric <> 4
     or (select total from public.orders where id = v_ana) <> v_total + 4
     or (select status from public.orders where id = v_ana) <> 'preparando'
     or (select count(*) from public.order_items where order_id = v_ana and not preordered) <> 1 then
    raise exception 'FALLA §4b: se suma al pedido de la cuenta, sin anticipo, y vuelve a la cocina: %', r;
  end if;
  -- La cuenta vacía también recibe su pedido aunque la hora ya pasó.
  update public.reservations set reserved_at = now() - interval '2 hours' where id = v_res;
  select id into v_acc from public.reservation_accounts where reservation_id = v_res and name = 'Familia Pérez';
  r := public.add_order_items(jsonb_build_object('account_id', v_acc,
         'items', jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.item('Limonada')))));
  if (r->>'ok')::boolean is not true
     or (select reservation_account_id from public.orders where id = (r->>'order_id')::uuid) <> v_acc
     or (select customer_name from public.orders where id = (r->>'order_id')::uuid) <> 'Familia Pérez' then
    raise exception 'FALLA §4c: la cuenta vacía recibe su pedido: %', r;
  end if;
  update public.orders set payment_status = 'pagada', payment_method = 'efectivo' where id = v_ana;
  r := public.add_order_items(jsonb_build_object('account_id',
         (select id from public.reservation_accounts where reservation_id = v_res and name = 'Ana'),
         'items', jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.item('Limonada')))));
  if r->>'error' <> 'invalid_state' then
    raise exception 'FALLA §4d: una cuenta cobrada no recibe más: %', r;
  end if;
  raise notice 'OK §4: agregar en el local suma al pedido de la cuenta o le crea el suyo; cobrada, no';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 5) Cobrar una cuenta: caja, libros, factura y cierre de la reserva
-- ---------------------------------------------------------------------
create or replace function pg_temp.billing_ready() returns void language plpgsql as $$
declare
  v_branch   uuid := (select id from public.branches where is_default limit 1);
  v_entity   uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_estab    uuid;
begin
  insert into public.module_switches (key, enabled) values ('module_facturacion', true)
  on conflict (tenant_id, key) do update set enabled = true;
  update public.legal_entities set ruc = '1790000000001' where id = v_entity;
  insert into public.sri_issuer_settings (legal_entity_id, head_office_address, environment, final_consumer_cap)
  values (v_entity, 'Prueba de la CI', 1, 50)
  on conflict (legal_entity_id) do update
    set head_office_address = excluded.head_office_address, environment = 1,
        final_consumer_cap = 50, tourism_registry = false, service_charge_pct = 0;
  insert into public.sri_establishments (branch_id, code, address)
  values (v_branch, '001', 'Prueba de la CI')
  on conflict (branch_id) do update set address = excluded.address
  returning id into v_estab;
  -- Cada caja activa del local con su punto de emisión, como en la configuración
  -- real: la cuenta de una reserva hecha en la web se factura por la caja «Web».
  -- (En una base nueva solo la de la caja no alcanzaba: lo tapaba el emisor que
  -- la base del dueño ya tenía configurado.)
  insert into public.sri_emission_points (establishment_id, cash_register_id, code, environment, doc_type)
  select v_estab, r.id, (930 + row_number() over (order by r.kind, r.created_at))::text, 1, '01'
    from public.cash_registers r
   where r.branch_id = v_branch and r.active
  on conflict do nothing;
end $$;

begin;
do $$
declare
  r       jsonb;
  v_res   uuid;
  v_ana   uuid;
  v_luis  uuid;
  v_pay   uuid;
  v_owner uuid := pg_temp.mk_admin();
  v_shift uuid;
  v_adv   numeric;
  v_t     jsonb;
  v_inv   public.electronic_invoices%rowtype;
begin
  perform pg_temp.billing_ready();
  insert into public.module_switches (key, enabled) values ('module_caja', true)
  on conflict (tenant_id, key) do update set enabled = true;
  perform pg_temp.reset();
  r := pg_temp.web_reservation(null, pg_temp.accounts_two());
  v_res := (r->>'reservation_id')::uuid;
  v_ana := pg_temp.acc_order(v_res, 'Ana');
  v_luis := pg_temp.acc_order(v_res, 'Luis');
  select id into v_pay from public.reservation_payments where reservation_id = v_res;
  perform pg_temp.as_user(v_owner);
  v_shift := pg_temp.shift(v_owner);
  -- Con la transferencia por verificar, la cuenta no se cobra (el anticipo
  -- se cobraría dos veces) y el cuadro «Cobrar» lo sabe.
  r := public.confirm_payment(jsonb_build_object('order_id', v_ana, 'payment_method', 'efectivo'));
  if r->>'error' is distinct from 'reservation_payment_pending'
     or (public.get_charge_rule(v_ana)->>'advance_pending')::boolean is not true then
    raise exception 'FALLA §5a0: con la transferencia por verificar la cuenta no se cobra: %', r;
  end if;
  perform public.verify_reservation_payment(jsonb_build_object('payment_id', v_pay, 'approve', true));
  v_adv := public.order_advance_applied(v_ana);
  r := public.get_charge_rule(v_ana);
  if (r->>'advance_pending')::boolean or (r->>'advance_applied')::numeric <> v_adv
     or (r->>'amount_due')::numeric <> 20.50 - v_adv or v_adv <= 0 then
    raise exception 'FALLA §5a1: «Cobrar» lee lo que pagó el anticipo y lo que falta: %', r;
  end if;
  -- El anticipo en los libros: entra al banco y queda en «Anticipos de clientes».
  v_t := public.acct_reservation_payment_target(v_pay);
  if (select (l->>'amt')::numeric from jsonb_array_elements(v_t->'lines') l where l->>'key' = 'bank') <> 11.25
     or (select (l->>'amt')::numeric from jsonb_array_elements(v_t->'lines') l where l->>'key' = 'customer_advances') <> -11.25 then
    raise exception 'FALLA §5a: el pago verificado entra al banco contra «Anticipos de clientes»: %', v_t;
  end if;
  -- Ana come y paga lo que le falta en efectivo.
  set constraints all deferred;
  update public.orders set status = 'entregado' where id = v_ana;
  r := public.confirm_payment(jsonb_build_object('order_id', v_ana, 'payment_method', 'efectivo'));
  if (r->>'ok')::boolean is not true then
    raise exception 'FALLA §5b: se cobra la cuenta de Ana: %', r;
  end if;
  set constraints all immediate;
  if public.cash_expected(v_shift) <> 10 + 20.50 - v_adv then
    raise exception 'FALLA §5c: la caja espera solo lo que faltaba: % (anticipo %)', public.cash_expected(v_shift), v_adv;
  end if;
  v_t := public.acct_order_target(v_ana);
  if (select (l->>'amt')::numeric from jsonb_array_elements(v_t->'lines') l where l->>'key' = 'cash_on_hand') <> 20.50 - v_adv
     or (select (l->>'amt')::numeric from jsonb_array_elements(v_t->'lines') l where l->>'key' = 'customer_advances') <> v_adv
     or not exists (select 1 from jsonb_array_elements(v_t->'lines') l where l->>'key' like 'sales_revenue%')
     or (select sum((l->>'amt')::numeric) from jsonb_array_elements(v_t->'lines') l) <> 0 then
    raise exception 'FALLA §5d: el cobro baja el anticipo de «Anticipos de clientes» y el asiento cuadra: %', v_t->'lines';
  end if;
  select * into v_inv from public.electronic_invoices where order_id = v_ana and doc_type = '01';
  if v_inv.id is null or jsonb_array_length(v_inv.payments) <> 2
     or (select sum((x->>'total')::numeric) from jsonb_array_elements(v_inv.payments) x) <> v_inv.total
     or (select (x->>'total')::numeric from jsonb_array_elements(v_inv.payments) x where x->>'code' = '20') <> v_adv
     or not exists (select 1 from jsonb_array_elements(v_inv.payments) x where x->>'code' = '01') then
    raise exception 'FALLA §5e: la factura lleva el anticipo (20) y lo de ahora (01) y suman su total: % / %',
      v_inv.payments, v_inv.total;
  end if;
  if (select status from public.reservations where id = v_res) <> 'abierta' then
    raise exception 'FALLA §5f: con Luis sin pagar la reserva sigue abierta';
  end if;
  set constraints all deferred;
  update public.orders set status = 'entregado' where id = v_luis;
  r := public.confirm_payment(jsonb_build_object('order_id', v_luis, 'payment_method', 'transferencia'));
  set constraints all immediate;
  if (select status from public.reservations where id = v_res) <> 'cerrada' then
    raise exception 'FALLA §5g: al pagar la última cuenta la reserva se cierra: %', r;
  end if;
  raise notice 'OK §5: la caja espera lo que faltaba, los libros bajan el anticipo, la factura lleva dos formas de pago y la reserva se cierra';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 6) Cancelar, anular y devolver
-- ---------------------------------------------------------------------
begin;
do $$
declare
  r       jsonb;
  v_res   uuid;
  v_ana   uuid;
  v_pay   uuid;
  v_owner uuid := pg_temp.mk_admin();
begin
  perform pg_temp.reset();
  r := pg_temp.web_reservation(null, pg_temp.accounts_two());
  v_res := (r->>'reservation_id')::uuid;
  v_ana := pg_temp.acc_order(v_res, 'Ana');
  select id into v_pay from public.reservation_payments where reservation_id = v_res;
  -- Cancelar pide la contraseña de hace poco (R35).
  perform pg_temp.as_user(v_owner, 3600);
  r := public.cancel_reservation(jsonb_build_object('reservation_id', v_res, 'reason_code', 'customer_request'));
  if (r->>'ok')::boolean is true then
    raise exception 'FALLA §6a: cancelar pide la contraseña reciente: %', r;
  end if;
  perform pg_temp.as_user(v_owner);
  perform public.verify_reservation_payment(jsonb_build_object('payment_id', v_pay, 'approve', true));
  r := public.cancel_reservation(jsonb_build_object('reservation_id', v_res, 'reason_code', 'customer_request'));
  if r->>'error' <> 'refund_request_required' then
    raise exception 'FALLA §6b: con anticipo verificado primero se devuelve: %', r;
  end if;
  r := public.cancel_order(jsonb_build_object('order_id', v_ana, 'reason_code', 'customer_request'));
  if r->>'error' <> 'reservation_advance' then
    raise exception 'FALLA §6c: una cuenta con anticipo no se cancela suelta: %', r;
  end if;
  update public.orders set status = 'preparando' where id = v_ana;
  r := public.void_order(jsonb_build_object('order_id', v_ana, 'reason_code', 'restaurant_error'));
  if r->>'error' <> 'reservation_advance' then
    raise exception 'FALLA §6d: ni se anula suelta: %', r;
  end if;
  update public.orders set payment_status = 'pagada', payment_method = 'efectivo' where id = v_ana;
  r := public.request_refund(jsonb_build_object('order_id', v_ana, 'reason_code', 'restaurant_error'));
  if r->>'error' <> 'reservation_advance' then
    raise exception 'FALLA §6e: ni se devuelve suelta: %', r;
  end if;
  raise notice 'OK §6: una cuenta con anticipo va por la reserva; la reserva con anticipo se devuelve antes de cancelar';
end $$;
rollback;

begin;
do $$
declare
  r       jsonb;
  v_res   uuid;
  v_owner uuid := pg_temp.mk_admin();
begin
  perform pg_temp.reset();
  r := pg_temp.web_reservation(null, pg_temp.accounts_two());
  v_res := (r->>'reservation_id')::uuid;
  perform pg_temp.as_user(v_owner);
  -- Revisión de B (#6): con la transferencia por verificar no se cancela
  -- (alguien tiene que mirar el banco: verificarla o rechazarla).
  r := public.cancel_reservation(jsonb_build_object('reservation_id', v_res, 'reason_code', 'customer_request'));
  if r->>'error' is distinct from 'invalid_state' then
    raise exception 'FALLA §6f: con una transferencia por verificar no se cancela: %', r;
  end if;
  perform public.verify_reservation_payment(jsonb_build_object(
    'payment_id', (select id from public.reservation_payments where reservation_id = v_res),
    'approve', false, 'reason', 'No llegó al banco'));
  r := public.cancel_reservation(jsonb_build_object('reservation_id', v_res, 'reason_code', 'customer_request'));
  if (r->>'ok')::boolean is not true or (r->>'orders')::int <> 2
     or (select status from public.reservations where id = v_res) <> 'cancelada'
     or exists (select 1 from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
                 where a.reservation_id = v_res and o.status <> 'cancelada')
     or (select status from public.reservation_payments where reservation_id = v_res) <> 'rechazado' then
    raise exception 'FALLA §6g: rechazada la transferencia, se cancela todo: %', r;
  end if;
  raise notice 'OK §6b: sin anticipo verificado ni por verificar, la reserva se cancela entera';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 7) Las tareas, el comprobante, el seguimiento y los permisos
-- ---------------------------------------------------------------------
begin;
do $$
declare
  r       jsonb;
  v_res   uuid;
  v_res2  uuid;
  v_path  text;
  v_track jsonb;
  f       text;
begin
  perform pg_temp.reset();
  -- Una reserva para dentro de 20 horas cuyo comprobante se rechazó.
  r := pg_temp.web_reservation(jsonb_build_object('reservation_at', now() + interval '20 hours'), pg_temp.accounts_two());
  v_res := (r->>'reservation_id')::uuid;
  update public.reservation_payments set status = 'rechazado', rejected_reason = 'No llegó' where reservation_id = v_res;
  -- Otra con su comprobante por verificar: no se toca (R7).
  perform pg_temp.reset();
  r := pg_temp.web_reservation(jsonb_build_object('reservation_at', now() + interval '20 hours'), pg_temp.accounts_two());
  v_res2 := (r->>'reservation_id')::uuid;
  perform public.cancel_expired_unpaid();
  if (select status from public.reservations where id = v_res) <> 'cancelada'
     or exists (select 1 from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
                 where a.reservation_id = v_res and o.status <> 'cancelada')
     or (select status from public.reservations where id = v_res2) <> 'abierta' then
    raise exception 'FALLA §7a: sin pago se cancela 24 horas antes; con comprobante por verificar, no';
  end if;
  select public.receipt_path(receipt_url) into v_path from public.reservation_payments where reservation_id = v_res2;
  insert into storage.objects (bucket_id, name) values ('payment-receipts', v_path) on conflict do nothing;
  r := public.discard_receipt(v_path);
  if r->>'error' <> 'in_use' then
    raise exception 'FALLA §7b: el comprobante de la reserva no se descarta: %', r;
  end if;
  v_track := public.track_orders_v2(array[pg_temp.acc_order(v_res2, 'Ana')]);
  if v_track->'orders'->0->'reservation'->>'account' <> 'Ana'
     or v_track->'orders'->0->'reservation'->>'advance' <> 'por_verificar'
     or (v_track->'orders'->0->'reservation'->>'accounts')::int <> 3 then
    raise exception 'FALLA §7c: el seguimiento muestra la cuenta y su anticipo: %', v_track;
  end if;
  -- Permisos: lo público y lo interno.
  if not has_function_privilege('anon', 'public.create_reservation(jsonb, jsonb)', 'EXECUTE') then
    raise exception 'FALLA §7d: la web crea reservas';
  end if;
  foreach f in array array['public.order_advance_applied(uuid)', 'public.reservation_apply_advance(uuid)',
                           'public.reservation_summary(uuid)', 'public.acct_reservation_payment_target(uuid)',
                           'public.reservations_close_when_paid()'] loop
    if has_function_privilege('anon', f, 'EXECUTE') or has_function_privilege('authenticated', f, 'EXECUTE') then
      raise exception 'FALLA §7e: % es interna', f;
    end if;
  end loop;
  foreach f in array array['public.add_order_items(jsonb)', 'public.register_reservation_payment(jsonb)',
                           'public.verify_reservation_payment(jsonb)', 'public.mark_reservation_seen(uuid)',
                           'public.cancel_reservation(jsonb)'] loop
    if has_function_privilege('anon', f, 'EXECUTE') or not has_function_privilege('authenticated', f, 'EXECUTE') then
      raise exception 'FALLA §7f: % es solo para quien inicia sesión', f;
    end if;
  end loop;
  if has_table_privilege('anon', 'public.reservations', 'SELECT')
     or has_table_privilege('authenticated', 'public.reservations', 'INSERT')
     or has_table_privilege('authenticated', 'public.reservation_payments', 'UPDATE') then
    raise exception 'FALLA §7g: las tablas se escriben solo por las funciones';
  end if;
  raise notice 'OK §7: las tareas no tocan lo que tiene comprobante, el comprobante no se descarta, el seguimiento y los permisos';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 8) Revisión adversaria de B (22-oct): cada falla con su prueba
-- ---------------------------------------------------------------------
-- Una persona del personal con el rol de fábrica «employee» (orders.view,
-- sin orders.history) en la sucursal principal.
create or replace function pg_temp.mk_employee() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'reservas-emp-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (tenant_id, user_id, full_name, email, status, must_change_password)
  values (public.current_tenant_id(), v_id, 'CI reservas', 'reservas-emp-' || v_id || '@ci.test', 'active', false);
  insert into public.staff_roles (user_id, role_id, branch_id)
  values (v_id, (select id from public.roles where system_key = 'employee' limit 1),
          (select id from public.branches where is_default limit 1));
  return v_id;
end $$;

-- #1 Las alergias del grupo llegan a la cocina aunque la primera cuenta no
-- tenga platos; las notas van en el primer pedido; la cuenta vacía que pide
-- en el local también las lleva.
begin;
do $$
declare
  r     jsonb;
  v_res uuid;
begin
  perform pg_temp.reset();
  r := pg_temp.web_reservation(
    jsonb_build_object('allergy_notes', 'Alergia al maní', 'health_consent', true,
                       'notes', 'Mesa junto a la ventana'),
    jsonb_build_array(
      jsonb_build_object('name', 'Ana', 'items', '[]'::jsonb),
      jsonb_build_object('name', 'Luis', 'items', jsonb_build_array(
        jsonb_build_object('menu_item_id', pg_temp.item('Limonada'), 'quantity', 1))),
      jsonb_build_object('name', 'Eva', 'items', jsonb_build_array(
        jsonb_build_object('menu_item_id', pg_temp.item('Limonada'), 'quantity', 1)))));
  v_res := (r->>'reservation_id')::uuid;
  if (r->>'ok')::boolean is not true
     or (select allergy_notes from public.orders where id = pg_temp.acc_order(v_res, 'Luis')) is distinct from 'Alergia al maní'
     or (select allergy_notes from public.orders where id = pg_temp.acc_order(v_res, 'Eva')) is distinct from 'Alergia al maní'
     or (select notes from public.orders where id = pg_temp.acc_order(v_res, 'Luis')) is distinct from 'Mesa junto a la ventana'
     or (select notes from public.orders where id = pg_temp.acc_order(v_res, 'Eva')) is not null then
    raise exception 'FALLA §8a: las alergias van en cada cuenta con platos y las notas en la primera: %', r;
  end if;
  perform pg_temp.as_user(pg_temp.mk_admin());
  r := public.add_order_items(jsonb_build_object(
    'account_id', (select id from public.reservation_accounts where reservation_id = v_res and name = 'Ana'),
    'items', jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.item('Limonada')))));
  if (r->>'ok')::boolean is not true
     or (select allergy_notes from public.orders where id = pg_temp.acc_order(v_res, 'Ana')) is distinct from 'Alergia al maní' then
    raise exception 'FALLA §8b: la cuenta vacía que pide en el local lleva las alergias del grupo: %', r;
  end if;
  raise notice 'OK §8a: las alergias llegan a cada comanda, también a la cuenta que pide después';
end $$;
rollback;

-- #2 Un anticipo por encima del tope se rechaza con su mensaje (no con un
-- error de la base que deshacía el conteo de intentos). #8 El dueño que
-- reserva desde la web con su comprobante deja el pago por verificar.
begin;
do $$
declare
  r       jsonb;
  v_owner uuid := pg_temp.mk_admin();
begin
  perform pg_temp.reset();
  update public.menu_items set price = 60000 where id = pg_temp.item('Rack de Cordero');
  r := pg_temp.web_reservation(jsonb_build_object('advance_plan', 'total'), jsonb_build_array(
    jsonb_build_object('name', 'Ana', 'items', jsonb_build_array(
      jsonb_build_object('menu_item_id', pg_temp.item('Rack de Cordero'), 'quantity', 2)))));
  if r->>'error' is distinct from 'invalid_input' or not exists (select 1 from public.rate_limits) then
    raise exception 'FALLA §8c: un anticipo enorme se rechaza con su mensaje y el intento queda contado: %', r;
  end if;
  update public.menu_items set price = 16.50 where id = pg_temp.item('Rack de Cordero');
  perform pg_temp.as_user(v_owner);
  r := pg_temp.web_reservation(null, pg_temp.accounts_two());
  if (r->>'ok')::boolean is not true
     or (select row(amount, status)::text from public.reservation_payments
          where reservation_id = (r->>'reservation_id')::uuid) <> '(11.25,por_verificar)' then
    raise exception 'FALLA §8d: el dueño que reserva desde la web con su comprobante deja el pago por verificar: %', r;
  end if;
  raise notice 'OK §8c: el tope del anticipo responde su mensaje; el dueño desde la web no pierde el pago';
end $$;
rollback;

-- #3 Con una transferencia por verificar, una cuenta con platos pedidos al
-- reservar no se cancela suelta (el anticipo quedaba sin platos).
begin;
do $$
declare
  r       jsonb;
  v_res   uuid;
  v_owner uuid := pg_temp.mk_admin();
begin
  perform pg_temp.reset();
  r := pg_temp.web_reservation(null, pg_temp.accounts_two());
  v_res := (r->>'reservation_id')::uuid;
  perform pg_temp.as_user(v_owner);
  r := public.cancel_order(jsonb_build_object('order_id', pg_temp.acc_order(v_res, 'Luis'),
                                              'reason_code', 'customer_request'));
  if r->>'error' is distinct from 'reservation_advance' then
    raise exception 'FALLA §8e: con el anticipo por verificar la cuenta no se cancela suelta: %', r;
  end if;
  raise notice 'OK §8e: una cuenta con anticipo por verificar se resuelve desde la reserva';
end $$;
rollback;

-- #4 La reserva se cierra cuando sus cuentas con pedido pagaron, aunque una
-- esté vacía; si esa pide después, se vuelve a abrir; y se cierra también
-- cuando la última pendiente se cancela.
begin;
do $$
declare
  r       jsonb;
  v_res   uuid;
  v_owner uuid := pg_temp.mk_admin();
  v_fam   uuid;
begin
  perform pg_temp.reset();
  perform pg_temp.as_user(v_owner);
  r := public.create_reservation(
    jsonb_build_object('client_ref', gen_random_uuid(), 'customer_name', 'CI Cierre', 'customer_phone', '0990000072',
                       'reservation_at', now() + interval '2 hours', 'people_count', 4, 'advance_plan', 'ninguno'),
    jsonb_build_array(
      jsonb_build_object('name', 'Ana', 'items', jsonb_build_array(
        jsonb_build_object('menu_item_id', pg_temp.item('Limonada'), 'quantity', 1))),
      jsonb_build_object('name', 'Familia', 'items', '[]'::jsonb)));
  v_res := (r->>'reservation_id')::uuid;
  set constraints all deferred;
  update public.orders set status = 'entregado' where id = pg_temp.acc_order(v_res, 'Ana');
  r := public.confirm_payment(jsonb_build_object('order_id', pg_temp.acc_order(v_res, 'Ana'),
                                                 'payment_method', 'tarjeta'));
  set constraints all immediate;
  if (r->>'ok')::boolean is not true or (select status from public.reservations where id = v_res) <> 'cerrada' then
    raise exception 'FALLA §8f: pagada la única cuenta con pedido, la reserva se cierra: %', r;
  end if;
  select id into v_fam from public.reservation_accounts where reservation_id = v_res and name = 'Familia';
  r := public.add_order_items(jsonb_build_object('account_id', v_fam,
         'items', jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.item('Limonada')))));
  if (r->>'ok')::boolean is not true or (select status from public.reservations where id = v_res) <> 'abierta' then
    raise exception 'FALLA §8g: la cuenta vacía que pide después vuelve a abrir la reserva: %', r;
  end if;
  r := public.cancel_order(jsonb_build_object('order_id', pg_temp.acc_order(v_res, 'Familia'),
                                              'reason_code', 'customer_request'));
  if (r->>'ok')::boolean is not true or (select status from public.reservations where id = v_res) <> 'cerrada' then
    raise exception 'FALLA §8h: cancelada la última pendiente, la reserva se cierra: %', r;
  end if;
  raise notice 'OK §8f: el cierre mira las cuentas con pedido, se reabre al pedir y se cierra al cancelar';
end $$;
rollback;

-- #5 Quien solo ve los pedidos de hoy no lee una reserva vieja cerrada; el
-- cliente no lee las tablas de reservas (su seguimiento va por la función).
begin;
do $$
declare
  r     jsonb;
  v_res uuid;
  v_emp uuid := pg_temp.mk_employee();
  v_n   int;
begin
  perform pg_temp.reset();
  r := pg_temp.web_reservation(null, pg_temp.accounts_two());
  v_res := (r->>'reservation_id')::uuid;
  perform pg_temp.as_user(v_emp);
  set local role authenticated;
  select count(*) into v_n from public.reservations where id = v_res;
  reset role;
  if v_n <> 1 then
    raise exception 'FALLA §8i: el personal de la sucursal ve la reserva abierta';
  end if;
  update public.reservations
     set status = 'cerrada', closed_at = now() - interval '10 days', reserved_at = now() - interval '10 days',
         created_at = now() - interval '12 days'
   where id = v_res;
  perform pg_temp.as_user(v_emp);
  set local role authenticated;
  select count(*) into v_n from public.reservations where id = v_res;
  reset role;
  if v_n <> 0 then
    raise exception 'FALLA §8j: sin el historial, una reserva cerrada de hace días no se lee';
  end if;
  perform pg_temp.as_user((select customer_id from public.orders where id = pg_temp.acc_order(v_res, 'Ana')));
  set local role authenticated;
  select count(*) into v_n from public.reservation_payments where reservation_id = v_res;
  reset role;
  if v_n <> 0 then
    raise exception 'FALLA §8k: el cliente no lee los pagos de la reserva (notas internas)';
  end if;
  raise notice 'OK §8i: la lectura de las reservas sigue la regla de Órdenes y el cliente no lee las tablas';
end $$;
rollback;

-- #7 Si el anticipo cubrió todo, la factura va por la forma del anticipo, no
-- por la que se eligió al cobrar. #9 El seguimiento de una cuenta cobrada no
-- dice que falta algo. #10 La cuenta de la reserva no cambia por la API.
begin;
do $$
declare
  r       jsonb;
  v_res   uuid;
  v_ana   uuid;
  v_owner uuid := pg_temp.mk_admin();
  v_inv   public.electronic_invoices%rowtype;
begin
  perform pg_temp.billing_ready();
  perform pg_temp.reset();
  r := pg_temp.web_reservation(jsonb_build_object('advance_plan', 'total'), pg_temp.accounts_two());
  v_res := (r->>'reservation_id')::uuid;
  v_ana := pg_temp.acc_order(v_res, 'Ana');
  perform pg_temp.as_user(v_owner);
  perform public.verify_reservation_payment(jsonb_build_object(
    'payment_id', (select id from public.reservation_payments where reservation_id = v_res), 'approve', true));
  set constraints all deferred;
  update public.orders set status = 'entregado' where id = v_ana;
  r := public.confirm_payment(jsonb_build_object('order_id', v_ana, 'payment_method', 'efectivo'));
  set constraints all immediate;
  select * into v_inv from public.electronic_invoices where order_id = v_ana and doc_type = '01';
  if (r->>'ok')::boolean is not true or v_inv.id is null or v_inv.payments is not null
     or v_inv.payment_code <> '20' then
    raise exception 'FALLA §8l: con todo pagado por el anticipo, la factura va por transferencia (20): % / % / %',
      r, v_inv.payment_code, v_inv.payments;
  end if;
  if (public.track_orders_v2(array[v_ana])->'orders'->0->'reservation'->>'due')::numeric <> 0 then
    raise exception 'FALLA §8m: el seguimiento de una cuenta cobrada no dice que falta algo';
  end if;
  begin
    set local role authenticated;
    update public.orders set reservation_account_id = null where id = pg_temp.acc_order(v_res, 'Luis');
    reset role;
    raise exception 'FALLA §8n: la cuenta de la reserva de un pedido no cambia por la API';
  exception when insufficient_privilege then
    reset role;
  end;
  raise notice 'OK §8l: la factura con todo el anticipo, el seguimiento de lo cobrado y la cuenta que no cambia';
end $$;
rollback;

-- #13 La conservación retira los datos personales de las reservas cerradas
-- con el contacto vencido (el titular, las cuentas y los comprobantes).
begin;
do $$
declare
  r     jsonb;
  v_res uuid;
begin
  perform pg_temp.reset();
  r := pg_temp.web_reservation(jsonb_build_object('notes', 'Cumpleaños'), pg_temp.accounts_two());
  v_res := (r->>'reservation_id')::uuid;
  update public.orders o set status = 'cancelada'
    from public.reservation_accounts a
   where a.id = o.reservation_account_id and a.reservation_id = v_res;
  update public.reservations
     set status = 'cancelada', cancelled_at = now() - interval '400 days', reserved_at = now() - interval '400 days'
   where id = v_res;
  perform public.run_scheduled_retention('manual', 90, 7);
  if (select row(holder_name, holder_phone, notes, anonymized_at is not null)::text
        from public.reservations where id = v_res) <> '(Cliente,,,t)'
     or exists (select 1 from public.reservation_accounts where reservation_id = v_res and name in ('Ana', 'Luis'))
     or exists (select 1 from public.reservation_payments where reservation_id = v_res and receipt_url is not null) then
    raise exception 'FALLA §8o: la conservación retira el titular, las cuentas y los comprobantes de la reserva';
  end if;
  raise notice 'OK §8o: la conservación también retira los datos personales de las reservas';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 9) Dividir la cuenta al llegar (22-oct): cuentas nuevas, nombres y
--    platos que pasan de una cuenta a otra
-- ---------------------------------------------------------------------
begin;
do $$
declare
  r       jsonb;
  v_res   uuid;
  v_owner uuid := pg_temp.mk_admin();
  v_pedro uuid;
  i       int;
begin
  perform pg_temp.reset();
  r := pg_temp.web_reservation(null, pg_temp.accounts_two());
  v_res := (r->>'reservation_id')::uuid;
  r := public.add_reservation_account(jsonb_build_object('reservation_id', v_res, 'name', 'Pedro'));
  if r->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA §9a: el público no agrega cuentas: %', r;
  end if;
  perform pg_temp.as_user(v_owner);
  r := public.add_reservation_account(jsonb_build_object('reservation_id', v_res, 'name', 'Pedro'));
  v_pedro := (r->>'account_id')::uuid;
  if (r->>'ok')::boolean is not true or (r->>'position')::int <> 4
     or exists (select 1 from public.orders where reservation_account_id = v_pedro) then
    raise exception 'FALLA §9b: la cuenta nueva va cuarta y nace sin pedido: %', r;
  end if;
  r := public.add_reservation_account(jsonb_build_object('reservation_id', v_res, 'name', ' ana '));
  if r->>'error' is distinct from 'duplicate' then
    raise exception 'FALLA §9c: un nombre que ya está no entra: %', r;
  end if;
  for i in 5 .. 20 loop
    r := public.add_reservation_account(jsonb_build_object('reservation_id', v_res, 'name', 'Persona ' || i));
    if (r->>'ok')::boolean is not true then
      raise exception 'FALLA §9d: la cuenta % entra: %', i, r;
    end if;
  end loop;
  r := public.add_reservation_account(jsonb_build_object('reservation_id', v_res, 'name', 'Persona 21'));
  if r->>'error' is distinct from 'invalid_state' then
    raise exception 'FALLA §9d: una reserva llega hasta 20 cuentas: %', r;
  end if;
  r := public.rename_reservation_account(jsonb_build_object(
         'account_id', (select id from public.reservation_accounts where reservation_id = v_res and name = 'Ana'),
         'name', 'Ana María'));
  if (r->>'ok')::boolean is not true
     or (select customer_name from public.orders where id = pg_temp.acc_order(v_res, 'Ana María')) <> 'Ana María' then
    raise exception 'FALLA §9e: el nombre nuevo llega a la cuenta y a su pedido: %', r;
  end if;
  r := public.rename_reservation_account(jsonb_build_object('account_id', v_pedro, 'name', 'LUIS'));
  if r->>'error' is distinct from 'duplicate' then
    raise exception 'FALLA §9f: el nombre de otra cuenta no se repite: %', r;
  end if;
  raise notice 'OK §9a: el personal agrega cuentas (hasta 20, sin repetir nombres) y les cambia el nombre';
end $$;
rollback;

begin;
do $$
declare
  r       jsonb;
  v_res   uuid;
  v_owner uuid := pg_temp.mk_admin();
  v_pedro uuid;
  v_luisa uuid;
  v_ana   uuid;
  v_luis  uuid;
  v_lim   uuid;
  v_rack  uuid;
begin
  perform pg_temp.reset();
  r := pg_temp.web_reservation(null, pg_temp.accounts_two());
  v_res := (r->>'reservation_id')::uuid;
  perform pg_temp.as_user(v_owner);
  perform public.verify_reservation_payment(jsonb_build_object(
    'payment_id', (select id from public.reservation_payments where reservation_id = v_res), 'approve', true));
  v_ana := pg_temp.acc_order(v_res, 'Ana');
  v_luis := pg_temp.acc_order(v_res, 'Luis');
  select id into v_luisa from public.reservation_accounts where reservation_id = v_res and name = 'Luis';
  select id into v_lim from public.order_items where order_id = v_ana and menu_item_id = pg_temp.item('Limonada');
  select id into v_rack from public.order_items where order_id = v_ana and menu_item_id = pg_temp.item('Rack de Cordero');
  if (select row(quantity, subtotal, prepaid)::text from public.order_items where id = v_lim) <> '(2,4.00,2.00)' then
    raise exception 'FALLA §9g: la mitad verificada deja 2,00 en las dos limonadas de Ana';
  end if;
  r := public.add_reservation_account(jsonb_build_object('reservation_id', v_res, 'name', 'Pedro'));
  v_pedro := (r->>'account_id')::uuid;
  -- Una de las dos limonadas de Ana pasa a Pedro con lo que pagó el anticipo.
  r := public.move_reservation_item(jsonb_build_object('item_id', v_lim, 'account_id', v_pedro, 'quantity', 1));
  if (r->>'ok')::boolean is not true
     or (select row(quantity, subtotal, prepaid)::text from public.order_items where id = v_lim) <> '(1,2.00,1.00)'
     or (select row(o.status, o.payment_status, o.customer_name, o.total)::text from public.orders o
          where o.id = pg_temp.acc_order(v_res, 'Pedro')) <> '(nueva,pendiente,Pedro,2.00)'
     or (select row(i.quantity, i.subtotal, i.prepaid, i.preordered)::text from public.order_items i
          where i.order_id = pg_temp.acc_order(v_res, 'Pedro')) <> '(1,2.00,1.00,t)'
     or (select total from public.orders where id = v_ana) <> 18.50 then
    raise exception 'FALLA §9g: una porción pasa con su parte del anticipo y nace el pedido de Pedro: %', r;
  end if;
  if (select sum(i.prepaid) from public.order_items i
        join public.orders o on o.id = i.order_id
        join public.reservation_accounts a on a.id = o.reservation_account_id
       where a.reservation_id = v_res) <> 11.25 then
    raise exception 'FALLA §9h: lo que pagó el anticipo sigue sumando 11,25';
  end if;
  -- El plato entero pasa con su fila y sus 8,25 pagados.
  r := public.move_reservation_item(jsonb_build_object('item_id', v_rack, 'account_id', v_luisa, 'quantity', 1));
  if (r->>'ok')::boolean is not true
     or (select row(order_id = v_luis, prepaid)::text from public.order_items where id = v_rack) <> '(t,8.25)'
     or (select total from public.orders where id = v_luis) <> 18.50
     or (select total from public.orders where id = v_ana) <> 2.00 then
    raise exception 'FALLA §9i: el plato entero pasa con lo que pagó: %', r;
  end if;
  r := public.move_reservation_item(jsonb_build_object('item_id', v_lim, 'account_id', v_pedro, 'quantity', 1));
  if r->>'error' is distinct from 'invalid_state' then
    raise exception 'FALLA §9j: una cuenta no se queda sin platos: %', r;
  end if;
  r := public.move_reservation_item(jsonb_build_object('item_id', v_rack, 'account_id', v_pedro, 'quantity', 2));
  if r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §9k: no pasan más porciones de las que hay: %', r;
  end if;
  r := public.move_reservation_item(jsonb_build_object('item_id', v_rack, 'account_id', v_luisa, 'quantity', 1));
  if r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §9l: un plato no pasa a su misma cuenta: %', r;
  end if;
  update public.order_items set line_kind = 'cortesia'
   where order_id = v_luis and menu_item_id = pg_temp.item('Limonada');
  r := public.move_reservation_item(jsonb_build_object('item_id',
         (select id from public.order_items where order_id = v_luis and line_kind = 'cortesia'),
         'account_id', v_pedro, 'quantity', 1));
  if r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §9m: una cortesía no pasa a otra cuenta: %', r;
  end if;
  r := pg_temp.web_reservation(null, pg_temp.accounts_two());
  r := public.move_reservation_item(jsonb_build_object('item_id', v_rack, 'account_id',
         (select id from public.reservation_accounts
           where reservation_id = (r->>'reservation_id')::uuid and name = 'Ana'), 'quantity', 1));
  if r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §9n: no pasa a la cuenta de otra reserva: %', r;
  end if;
  update public.orders set status = 'cancelada' where id = pg_temp.acc_order(v_res, 'Pedro');
  r := public.move_reservation_item(jsonb_build_object('item_id', v_rack, 'account_id', v_pedro, 'quantity', 1));
  if r->>'error' is distinct from 'invalid_state' then
    raise exception 'FALLA §9o: una cuenta cancelada no recibe platos: %', r;
  end if;
  raise notice 'OK §9g: los platos pasan entre cuentas con lo que pagó el anticipo; ninguna se vacía ni recibe de otra reserva';
end $$;
rollback;

begin;
do $$
declare
  r       jsonb;
  v_res   uuid;
  v_owner uuid := pg_temp.mk_admin();
  v_ins   uuid;
  v_ana   uuid;
  v_luis  uuid;
  v_luisa uuid;
  v_lim   uuid;
  v_left  numeric;
begin
  perform pg_temp.reset();
  insert into public.inventory_items (name, unit, quantity, avg_cost)
  values ('PRUEBA limón dividir', 'kg', 10, 1)
  returning id into v_ins;
  insert into public.recipes (menu_item_id, inventory_item_id, quantity_needed)
  values (pg_temp.item('Limonada'), v_ins, 0.1);
  r := pg_temp.web_reservation(null, pg_temp.accounts_two());
  v_res := (r->>'reservation_id')::uuid;
  perform pg_temp.as_user(v_owner);
  v_ana := pg_temp.acc_order(v_res, 'Ana');
  v_luis := pg_temp.acc_order(v_res, 'Luis');
  select id into v_luisa from public.reservation_accounts where reservation_id = v_res and name = 'Luis';
  select id into v_lim from public.order_items where order_id = v_ana and menu_item_id = pg_temp.item('Limonada');
  update public.orders set status = 'preparando' where id = v_ana;
  if (select (stock_consumed->>(v_ins::text))::numeric from public.orders where id = v_ana) <> 0.2 then
    raise exception 'FALLA §9p: al empezar, la cuenta de Ana descuenta sus dos limonadas';
  end if;
  r := public.move_reservation_item(jsonb_build_object('item_id', v_lim, 'account_id', v_luisa, 'quantity', 1));
  if r->>'error' is distinct from 'invalid_state' then
    raise exception 'FALLA §9p: no pasa un plato entre una cuenta en la cocina y otra sin empezar: %', r;
  end if;
  update public.orders set status = 'entregado' where id = v_luis;
  select quantity into v_left from public.inventory_items where id = v_ins;
  r := public.move_reservation_item(jsonb_build_object('item_id', v_lim, 'account_id', v_luisa, 'quantity', 1));
  if (r->>'ok')::boolean is not true
     or (select (stock_consumed->>(v_ins::text))::numeric from public.orders where id = v_ana) <> 0.1
     or (select (stock_consumed->>(v_ins::text))::numeric from public.orders where id = v_luis) <> 0.2
     or (select quantity from public.inventory_items where id = v_ins) <> v_left
     or (select status from public.orders where id = v_luis) <> 'preparando' then
    raise exception 'FALLA §9q: lo descontado pasa con el plato, el inventario no cambia y la cuenta servida vuelve a la cocina: %', r;
  end if;
  -- A Ana le queda el rack: su última limonada puede pasar a una cuenta nueva.
  r := public.add_reservation_account(jsonb_build_object('reservation_id', v_res, 'name', 'Pedro'));
  r := public.move_reservation_item(jsonb_build_object('item_id', v_lim, 'account_id', (r->>'account_id')::uuid,
                                                       'quantity', 1));
  if (r->>'ok')::boolean is not true
     or (select status from public.orders where id = pg_temp.acc_order(v_res, 'Pedro')) <> 'preparando'
     or (select (stock_consumed->>(v_ins::text))::numeric from public.orders
          where id = pg_temp.acc_order(v_res, 'Pedro')) <> 0.1
     or (select (stock_consumed->>(v_ins::text))::numeric from public.orders where id = v_ana) <> 0 then
    raise exception 'FALLA §9r: el pedido nuevo nace en la misma etapa de cocina y se lleva lo descontado: %', r;
  end if;
  raise notice 'OK §9p: entre cuentas en la misma etapa de cocina; lo descontado pasa con el plato';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 10) Cambiar la fecha (B6.7)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  r       jsonb;
  v_res   uuid;
  v_owner uuid := pg_temp.mk_admin();
  v_new   timestamptz := date_trunc('minute', now() + interval '5 days');
begin
  perform pg_temp.reset();
  r := pg_temp.web_reservation(null, pg_temp.accounts_two());
  v_res := (r->>'reservation_id')::uuid;
  r := public.reschedule_reservation(jsonb_build_object('reservation_id', v_res, 'reservation_at', v_new));
  if r->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA §10a: el público no cambia la fecha: %', r;
  end if;
  perform pg_temp.as_user(pg_temp.mk_employee());
  r := public.reschedule_reservation(jsonb_build_object('reservation_id', v_res, 'reservation_at', v_new));
  if r->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA §10a: quien no registra pedidos no cambia la fecha: %', r;
  end if;
  perform pg_temp.as_user(v_owner);
  if public.reschedule_reservation(jsonb_build_object('reservation_id', v_res))->>'error' is distinct from 'invalid_reservation'
     or public.reschedule_reservation(jsonb_build_object('reservation_id', v_res,
          'reservation_at', now() - interval '1 hour'))->>'error' is distinct from 'invalid_reservation'
     or public.reschedule_reservation(jsonb_build_object('reservation_id', v_res,
          'reservation_at', now() + interval '91 days'))->>'error' is distinct from 'invalid_reservation'
     or public.reschedule_reservation(jsonb_build_object('reservation_id', v_res,
          'reservation_at', (select reserved_at from public.reservations where id = v_res)))->>'error'
          is distinct from 'invalid_input' then
    raise exception 'FALLA §10b: sin fecha, en el pasado, a más de 90 días o la misma, no';
  end if;
  r := public.reschedule_reservation(jsonb_build_object('reservation_id', v_res, 'reservation_at', v_new));
  if (r->>'ok')::boolean is not true or (r->>'orders')::int <> 2
     or (select reserved_at from public.reservations where id = v_res) <> v_new
     or exists (select 1 from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
                 where a.reservation_id = v_res and o.reservation_at is distinct from v_new)
     or (select count(*) from public.order_events e
          where e.order_id in (pg_temp.acc_order(v_res, 'Ana'), pg_temp.acc_order(v_res, 'Luis'))
            and e.event = 'ajuste' and e.note like 'La reserva pasó del %') <> 2
     or not exists (select 1 from public.audit_log where action = 'reservation.rescheduled' and target_id = v_res::text) then
    raise exception 'FALLA §10c: la reserva y los pedidos de sus cuentas cambian de fecha, con su evento y la bitácora: %', r;
  end if;
  -- 4.4: con una cuenta en la cocina ya no cambia.
  update public.orders set status = 'preparando' where id = pg_temp.acc_order(v_res, 'Luis');
  r := public.reschedule_reservation(jsonb_build_object('reservation_id', v_res,
         'reservation_at', v_new + interval '1 day'));
  if r->>'error' is distinct from 'invalid_state'
     or (select reserved_at from public.reservations where id = v_res) <> v_new then
    raise exception 'FALLA §10d: con una cuenta en la cocina la fecha no cambia: %', r;
  end if;
  update public.reservations set status = 'cancelada' where id = v_res;
  r := public.reschedule_reservation(jsonb_build_object('reservation_id', v_res,
         'reservation_at', v_new + interval '1 day'));
  if r->>'error' is distinct from 'invalid_state' then
    raise exception 'FALLA §10d: una reserva cancelada no cambia de fecha: %', r;
  end if;
  raise notice 'OK §10: la fecha cambia para la reserva y sus cuentas (con evento y bitácora), en la ventana de 90 días y antes de que la cocina empiece';
end $$;
rollback;

begin;
do $$
declare
  r       jsonb;
  v_res   uuid;
  v_new   timestamptz := date_trunc('minute', now() + interval '6 days');
begin
  perform pg_temp.reset();
  r := pg_temp.web_reservation(null, pg_temp.accounts_two());
  v_res := (r->>'reservation_id')::uuid;
  update public.orders set status = 'cancelada' where id = pg_temp.acc_order(v_res, 'Luis');
  perform pg_temp.as_user(pg_temp.mk_admin());
  r := public.reschedule_reservation(jsonb_build_object('reservation_id', v_res, 'reservation_at', v_new));
  if (r->>'ok')::boolean is not true or (r->>'orders')::int <> 1
     or (select reservation_at from public.orders where id = pg_temp.acc_order(v_res, 'Luis')) <> v_new then
    raise exception 'FALLA §10e: la fecha nueva llega también a la cuenta cancelada (por si se reactiva): %', r;
  end if;
  raise notice 'OK §10e: la fecha nueva llega también a una cuenta cancelada (si se deshace la cancelación, no vuelve con la vieja)';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 11) Cancelar una cuenta sola (B6.7): el anticipo se reparte
-- ---------------------------------------------------------------------
begin;
do $$
declare
  r       jsonb;
  v_res   uuid;
  v_owner uuid := pg_temp.mk_admin();
  v_ana   uuid;
  v_luis  uuid;
  v_luisa uuid;
  v_perez uuid;
begin
  perform pg_temp.reset();
  r := pg_temp.web_reservation(null, pg_temp.accounts_two());
  v_res := (r->>'reservation_id')::uuid;
  v_ana := pg_temp.acc_order(v_res, 'Ana');
  v_luis := pg_temp.acc_order(v_res, 'Luis');
  select id into v_luisa from public.reservation_accounts where reservation_id = v_res and name = 'Luis';
  select id into v_perez from public.reservation_accounts where reservation_id = v_res and name = 'Familia Pérez';
  perform pg_temp.as_user(v_owner);
  -- Con la transferencia por verificar, primero se resuelve.
  r := public.cancel_reservation_account(jsonb_build_object('account_id', v_luisa, 'reason_code', 'customer_request'));
  if r->>'error' is distinct from 'invalid_state' then
    raise exception 'FALLA §11a: con una transferencia por verificar no se cancela una cuenta: %', r;
  end if;
  perform public.verify_reservation_payment(jsonb_build_object(
    'payment_id', (select id from public.reservation_payments where reservation_id = v_res), 'approve', true));
  perform pg_temp.as_user(null);
  if public.cancel_reservation_account(jsonb_build_object('account_id', v_luisa, 'reason_code', 'customer_request'))->>'error'
       is distinct from 'forbidden' then
    raise exception 'FALLA §11b: el público no cancela cuentas';
  end if;
  perform pg_temp.as_user(pg_temp.mk_employee());
  if public.cancel_reservation_account(jsonb_build_object('account_id', v_luisa, 'reason_code', 'customer_request'))->>'error'
       is distinct from 'forbidden' then
    raise exception 'FALLA §11b: quien no cambia estados no cancela cuentas';
  end if;
  perform pg_temp.as_user(v_owner);
  if public.cancel_reservation_account(jsonb_build_object('account_id', v_luisa, 'reason_code', 'no_existe'))->>'error'
       is distinct from 'invalid_input'
     or public.cancel_reservation_account(jsonb_build_object('account_id', v_perez, 'reason_code', 'customer_request'))->>'error'
       is distinct from 'invalid_state'
     or public.cancel_reservation_account(jsonb_build_object('account_id', gen_random_uuid(), 'reason_code', 'customer_request'))->>'error'
       is distinct from 'not_found' then
    raise exception 'FALLA §11c: un motivo fuera de la lista, una cuenta sin platos o que no existe, no';
  end if;
  -- La contraseña de hace más de 5 minutos no sirve (R35).
  perform pg_temp.as_user(v_owner, 600);
  r := public.cancel_reservation_account(jsonb_build_object('account_id', v_luisa, 'reason_code', 'customer_request'));
  if r->>'error' is distinct from 'password_required' or (select status from public.orders where id = v_luis) <> 'nueva' then
    raise exception 'FALLA §11d: sin la contraseña reciente no se cancela: %', r;
  end if;
  perform pg_temp.as_user(v_owner);
  r := public.cancel_reservation_account(jsonb_build_object('account_id', v_luisa, 'reason_code', 'customer_request'));
  if (r->>'ok')::boolean is not true
     or (select row(status, cancel_kind, cancel_reason_code)::text from public.orders where id = v_luis)
        <> '(cancelada,cancel,customer_request)'
     or (select coalesce(sum(prepaid), 0) from public.order_items where order_id = v_luis) <> 0
     or (select sum(prepaid) from public.order_items where order_id = v_ana) <> 11.25
     or (select status from public.reservations where id = v_res) <> 'abierta'
     or not exists (select 1 from public.audit_log where action = 'reservation.account_cancelled' and target_id = v_res::text) then
    raise exception 'FALLA §11e: la cuenta se cancela y su parte del anticipo pasa a la otra (11,25 en Ana): %', r;
  end if;
  r := public.cancel_reservation_account(jsonb_build_object('account_id',
         (select id from public.reservation_accounts where reservation_id = v_res and name = 'Ana'),
         'reason_code', 'customer_request'));
  if r->>'error' is distinct from 'invalid_state' or (select status from public.orders where id = v_ana) <> 'nueva' then
    raise exception 'FALLA §11f: la última cuenta no se cancela sola (se cancela la reserva): %', r;
  end if;
  raise notice 'OK §11a-f: una cuenta se cancela con motivo y contraseña, su parte del anticipo pasa a las otras; no con una transferencia por verificar, ni la última, ni sin permiso';
end $$;
rollback;

begin;
do $$
declare
  r       jsonb;
  v_res   uuid;
  v_owner uuid := pg_temp.mk_admin();
begin
  perform pg_temp.reset();
  -- Todo pagado (22,50): sin Luis, lo pedido en Ana (20,50) no alcanza.
  r := pg_temp.web_reservation('{"advance_plan": "total"}', pg_temp.accounts_two());
  v_res := (r->>'reservation_id')::uuid;
  perform pg_temp.as_user(v_owner);
  perform public.verify_reservation_payment(jsonb_build_object(
    'payment_id', (select id from public.reservation_payments where reservation_id = v_res), 'approve', true));
  r := public.cancel_reservation_account(jsonb_build_object('account_id',
         (select id from public.reservation_accounts where reservation_id = v_res and name = 'Luis'),
         'reason_code', 'customer_request'));
  if r->>'error' is distinct from 'refund_request_required'
     or (select status from public.orders where id = pg_temp.acc_order(v_res, 'Luis')) <> 'nueva' then
    raise exception 'FALLA §11g: si el anticipo pasa lo pedido en las otras cuentas, primero se devuelve: %', r;
  end if;
  -- La cocina ya empezó la cuenta: se resuelve desde su tarjeta.
  update public.orders set status = 'preparando' where id = pg_temp.acc_order(v_res, 'Ana');
  r := public.cancel_reservation_account(jsonb_build_object('account_id',
         (select id from public.reservation_accounts where reservation_id = v_res and name = 'Ana'),
         'reason_code', 'customer_request'));
  if r->>'error' is distinct from 'invalid_state' then
    raise exception 'FALLA §11h: una cuenta en la cocina no se cancela desde la reserva: %', r;
  end if;
  raise notice 'OK §11g-h: si el anticipo no cabe en las otras cuentas, primero se devuelve; una cuenta en la cocina se resuelve en su tarjeta';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 12) Juntar dos cuentas (B6.7)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  r       jsonb;
  v_res   uuid;
  v_other uuid;
  v_owner uuid := pg_temp.mk_admin();
  v_ana   uuid;
  v_luis  uuid;
  v_anaa  uuid;
  v_luisa uuid;
  v_perez uuid;
begin
  perform pg_temp.reset();
  r := pg_temp.web_reservation(null, pg_temp.accounts_two());
  v_res := (r->>'reservation_id')::uuid;
  v_ana := pg_temp.acc_order(v_res, 'Ana');
  v_luis := pg_temp.acc_order(v_res, 'Luis');
  select id into v_anaa from public.reservation_accounts where reservation_id = v_res and name = 'Ana';
  select id into v_luisa from public.reservation_accounts where reservation_id = v_res and name = 'Luis';
  select id into v_perez from public.reservation_accounts where reservation_id = v_res and name = 'Familia Pérez';
  r := public.merge_reservation_accounts(jsonb_build_object('from_account_id', v_luisa, 'to_account_id', v_anaa));
  if r->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA §12a: el público no junta cuentas: %', r;
  end if;
  perform pg_temp.as_user(pg_temp.mk_employee());
  if public.merge_reservation_accounts(jsonb_build_object('from_account_id', v_luisa, 'to_account_id', v_anaa))->>'error'
       is distinct from 'forbidden' then
    raise exception 'FALLA §12a: quien no registra pedidos no junta cuentas';
  end if;
  perform pg_temp.as_user(v_owner);
  perform public.verify_reservation_payment(jsonb_build_object(
    'payment_id', (select id from public.reservation_payments where reservation_id = v_res), 'approve', true));
  r := pg_temp.web_reservation(null, pg_temp.accounts_two());
  v_other := (r->>'reservation_id')::uuid;
  if public.merge_reservation_accounts(jsonb_build_object('from_account_id', v_luisa, 'to_account_id', v_luisa))->>'error'
       is distinct from 'invalid_input'
     or public.merge_reservation_accounts(jsonb_build_object('from_account_id', v_luisa, 'to_account_id',
          (select id from public.reservation_accounts where reservation_id = v_other and name = 'Ana')))->>'error'
       is distinct from 'invalid_input'
     or public.merge_reservation_accounts(jsonb_build_object('from_account_id', v_luisa, 'to_account_id', v_perez))->>'error'
       is distinct from 'invalid_state'
     or public.merge_reservation_accounts(jsonb_build_object('from_account_id', v_perez, 'to_account_id', v_anaa))->>'error'
       is distinct from 'invalid_state' then
    raise exception 'FALLA §12b: la misma cuenta, la de otra reserva o una cuenta sin platos, no';
  end if;
  r := public.merge_reservation_accounts(jsonb_build_object('from_account_id', v_luisa, 'to_account_id', v_anaa));
  if (r->>'ok')::boolean is not true or (r->>'lines')::int <> 1
     or (select row(status, cancel_reason_code, total)::text from public.orders where id = v_luis)
        <> '(cancelada,account_merged,0.00)'
     or exists (select 1 from public.order_items where order_id = v_luis)
     or (select row(total, subtotal)::text from public.orders where id = v_ana) <> '(22.50,22.50)'
     or (select sum(prepaid) from public.order_items where order_id = v_ana) <> 11.25
     or (select count(*) from public.order_items where order_id = v_ana) <> 3
     or not exists (select 1 from public.audit_log where action = 'reservation.accounts_merged' and target_id = v_res::text) then
    raise exception 'FALLA §12c: los platos de Luis pasan a Ana con lo que pagó el anticipo y la cuenta de Luis queda cancelada: %', r;
  end if;
  -- F-101: la cuenta juntada no se reactiva, ni con el botón ni por la API.
  if (select public.order_can_undo(o) from public.orders o where o.id = v_luis) then
    raise exception 'FALLA §12c: «Deshacer cancelación» se ofrece en la cuenta juntada';
  end if;
  set local role authenticated;
  begin
    update public.orders set status = 'nueva' where id = v_luis;
    reset role;
    raise exception 'FALLA §12c: un PATCH reactivó la cuenta juntada';
  exception when insufficient_privilege then
    reset role;
    if sqlerrm not like '%se juntó con otra%' then
      raise exception 'FALLA §12c: lo frenó otra regla: %', sqlerrm;
    end if;
  end;
  -- Una cuenta con una cortesía no se junta.
  r := public.add_reservation_account(jsonb_build_object('reservation_id', v_res, 'name', 'Pedro'));
  perform public.move_reservation_item(jsonb_build_object(
    'item_id', (select id from public.order_items where order_id = v_ana and menu_item_id = pg_temp.item('Limonada')
                 order by quantity desc limit 1),
    'account_id', (r->>'account_id')::uuid, 'quantity', 1));
  update public.order_items set line_kind = 'cortesia' where order_id = pg_temp.acc_order(v_res, 'Pedro');
  r := public.merge_reservation_accounts(jsonb_build_object('from_account_id',
         (select id from public.reservation_accounts where reservation_id = v_res and name = 'Pedro'),
         'to_account_id', v_anaa));
  if r->>'error' is distinct from 'invalid_state' then
    raise exception 'FALLA §12d: una cuenta con una cortesía no se junta: %', r;
  end if;
  raise notice 'OK §12a-d: dos cuentas se juntan con lo que pagó el anticipo; no la misma, de otra reserva, sin platos, con una cortesía ni sin permiso';
end $$;
rollback;

begin;
do $$
declare
  r       jsonb;
  v_res   uuid;
  v_owner uuid := pg_temp.mk_admin();
  v_ins   uuid;
  v_ana   uuid;
  v_luis  uuid;
  v_left  numeric;
begin
  perform pg_temp.reset();
  insert into public.inventory_items (name, unit, quantity, avg_cost)
  values ('PRUEBA limón juntar', 'kg', 10, 1)
  returning id into v_ins;
  insert into public.recipes (menu_item_id, inventory_item_id, quantity_needed)
  values (pg_temp.item('Limonada'), v_ins, 0.1);
  r := pg_temp.web_reservation(null, pg_temp.accounts_two());
  v_res := (r->>'reservation_id')::uuid;
  perform pg_temp.as_user(v_owner);
  v_ana := pg_temp.acc_order(v_res, 'Ana');
  v_luis := pg_temp.acc_order(v_res, 'Luis');
  update public.orders set status = 'preparando' where id = v_ana;
  r := public.merge_reservation_accounts(jsonb_build_object(
         'from_account_id', (select id from public.reservation_accounts where reservation_id = v_res and name = 'Luis'),
         'to_account_id', (select id from public.reservation_accounts where reservation_id = v_res and name = 'Ana')));
  if r->>'error' is distinct from 'invalid_state' then
    raise exception 'FALLA §12e: no se juntan una cuenta en la cocina y otra sin empezar: %', r;
  end if;
  update public.orders set status = 'entregado' where id = v_ana;
  update public.orders set status = 'preparando' where id = v_luis;
  select quantity into v_left from public.inventory_items where id = v_ins;
  r := public.merge_reservation_accounts(jsonb_build_object(
         'from_account_id', (select id from public.reservation_accounts where reservation_id = v_res and name = 'Luis'),
         'to_account_id', (select id from public.reservation_accounts where reservation_id = v_res and name = 'Ana')));
  if (r->>'ok')::boolean is not true
     or (select (stock_consumed->>(v_ins::text))::numeric from public.orders where id = v_ana) <> 0.3
     or (select stock_consumed from public.orders where id = v_luis) <> '{}'::jsonb
     or (select quantity from public.inventory_items where id = v_ins) <> v_left
     or (select status from public.orders where id = v_ana) <> 'preparando' then
    raise exception 'FALLA §12f: lo descontado pasa con los platos, el inventario no cambia y la cuenta servida vuelve a la cocina: %', r;
  end if;
  raise notice 'OK §12e-f: se juntan en la misma etapa de cocina; lo descontado pasa con los platos';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 13) El flujo de caja con los anticipos (B6.7, docs/38 §4)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  r       jsonb;
  v_res   uuid;
  v_owner uuid := pg_temp.mk_admin();
  v_today date := (now() at time zone 'America/Guayaquil')::date;
  v0      jsonb;
  v1      jsonb;
  v2      jsonb;
  d0      jsonb;
  d2      jsonb;
begin
  perform pg_temp.reset();
  perform pg_temp.as_user(v_owner);
  v0 := public.finance_cashflow(v_today, v_today);
  r := pg_temp.web_reservation(null, pg_temp.accounts_two());
  v_res := (r->>'reservation_id')::uuid;
  perform pg_temp.as_user(v_owner);
  perform public.verify_reservation_payment(jsonb_build_object(
    'payment_id', (select id from public.reservation_payments where reservation_id = v_res), 'approve', true));
  v1 := public.finance_cashflow(v_today, v_today);
  -- Luis: 2,00 con 1,00 pagado por el anticipo; en la caja paga lo que falta.
  r := public.confirm_payment(jsonb_build_object('order_id', pg_temp.acc_order(v_res, 'Luis'), 'payment_method', 'efectivo'));
  if (r->>'ok')::boolean is not true then
    raise exception 'FALLA §13: no se pudo cobrar la cuenta de Luis: %', r;
  end if;
  v2 := public.finance_cashflow(v_today, v_today);
  d0 := v0->'data'->0;
  d2 := v2->'data'->0;
  if (v1->>'inflow')::numeric - (v0->>'inflow')::numeric <> 11.25
     or (v1->>'advances')::numeric - (v0->>'advances')::numeric <> 11.25 then
    raise exception 'FALLA §13a: el anticipo verificado entra el día que se verifica: % → %', v0->>'inflow', v1->>'inflow';
  end if;
  if (v2->>'inflow')::numeric - (v1->>'inflow')::numeric <> 1.00
     or (v2->>'advances')::numeric <> (v1->>'advances')::numeric
     or coalesce((d2->'by_method'->>'transferencia')::numeric, 0) - coalesce((d0->'by_method'->>'transferencia')::numeric, 0) <> 11.25
     or coalesce((d2->'by_method'->>'efectivo')::numeric, 0) - coalesce((d0->'by_method'->>'efectivo')::numeric, 0) <> 1.00 then
    raise exception 'FALLA §13b: al cobrar la cuenta entra solo lo que faltaba (1,00), por su forma de pago: % → %',
      v1->>'inflow', v2->>'inflow';
  end if;
  -- Por cobrar: lo de Ana menos lo que ya pagó el anticipo (20,50 − 10,25).
  if (v2->>'receivable')::numeric - (v0->>'receivable')::numeric <> 10.25 then
    raise exception 'FALLA §13c: lo por cobrar resta lo que ya pagó el anticipo: % → %', v0->>'receivable', v2->>'receivable';
  end if;
  raise notice 'OK §13: el anticipo entra el día que se verifica, la cuenta suma solo lo que faltaba y lo por cobrar resta lo ya pagado';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 14) Revisión de B6.7 (F-100): el stock de cuentas que se mezclan
-- ---------------------------------------------------------------------
-- Luis nace solo con un plato sin receta: no aplaza su stock y lo que se le
-- agrega se descuenta al momento; Ana aplaza el suyo al día de la reserva.
-- La Limonada usa solo un insumo de la prueba (con 10 kg).
create or replace function pg_temp.mixed_reservation() returns jsonb language plpgsql as $$
declare
  v_ins  uuid;
  v_agua uuid;
  r      jsonb;
begin
  insert into public.inventory_items (name, unit, quantity, avg_cost)
  values ('PRUEBA limón mezclar', 'kg', 10, 1) returning id into v_ins;
  delete from public.recipes where menu_item_id = pg_temp.item('Limonada');
  insert into public.recipes (menu_item_id, inventory_item_id, quantity_needed)
  values (pg_temp.item('Limonada'), v_ins, 0.1);
  insert into public.menu_items (name, category, price, is_active)
  values ('PRUEBA agua sin receta', (select category from public.menu_items where is_active order by id limit 1), 1.00, true)
  returning id into v_agua;
  r := pg_temp.web_reservation(null, jsonb_build_array(
    jsonb_build_object('name', 'Ana', 'items', jsonb_build_array(
      jsonb_build_object('menu_item_id', pg_temp.item('Limonada'), 'quantity', 2))),
    jsonb_build_object('name', 'Luis', 'items', jsonb_build_array(
      jsonb_build_object('menu_item_id', v_agua, 'quantity', 1)))));
  return r || jsonb_build_object('ins', v_ins, 'agua', v_agua);
end $$;
create or replace function pg_temp.qty(p_ins uuid) returns numeric language sql as $$
  select quantity from public.inventory_items where id = p_ins;
$$;
create or replace function pg_temp.account(p_res uuid, p_name text) returns uuid language sql as $$
  select id from public.reservation_accounts where reservation_id = p_res and name = p_name;
$$;

begin;
do $$
declare
  r       jsonb;
  v_res   uuid;
  v_ins   uuid;
  v_owner uuid := pg_temp.mk_admin();
  v_ana   uuid;
  v_luis  uuid;
  v_lim   uuid;
begin
  perform pg_temp.reset();
  r := pg_temp.mixed_reservation();
  v_res := (r->>'reservation_id')::uuid;
  v_ins := (r->>'ins')::uuid;
  v_ana := pg_temp.acc_order(v_res, 'Ana');
  v_luis := pg_temp.acc_order(v_res, 'Luis');
  perform pg_temp.as_user(v_owner);
  r := public.add_order_items(jsonb_build_object('account_id', pg_temp.account(v_res, 'Luis'),
    'items', jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.item('Limonada'), 'quantity', 1))));
  if (r->>'ok')::boolean is not true or pg_temp.qty(v_ins) <> 9.9
     or (select stock_deferred from public.orders where id = v_luis)
     or not (select stock_deferred from public.orders where id = v_ana) then
    raise exception 'FALLA §14a: Luis descuenta al momento y Ana aplaza: %', r;
  end if;
  -- Pasar la limonada de Luis a Ana: las dos pasan a aplazar y lo descontado vuelve.
  select id into v_lim from public.order_items where order_id = v_luis and menu_item_id = pg_temp.item('Limonada');
  r := public.move_reservation_item(jsonb_build_object('item_id', v_lim,
         'account_id', pg_temp.account(v_res, 'Ana'), 'quantity', 1));
  if (r->>'ok')::boolean is not true or pg_temp.qty(v_ins) <> 10
     or (select stock_deferred and stock_consumed is null from public.orders where id = v_luis) is not true
     or (select stock_deferred and stock_consumed is null from public.orders where id = v_ana) is not true then
    raise exception 'FALLA §14a: al pasar el plato, las dos cuentas aplazan y lo descontado vuelve: %', r;
  end if;
  -- Al empezar la cocina, Ana descuenta sus tres limonadas (antes: dos veces la de Luis, o ninguna).
  update public.orders set status = 'preparando' where id = v_ana;
  if pg_temp.qty(v_ins) <> 9.7 then
    raise exception 'FALLA §14a: al empezar, Ana descuenta sus tres limonadas: quedan %', pg_temp.qty(v_ins);
  end if;
  raise notice 'OK §14a: pasar un plato entre una cuenta que descuenta al momento y otra que aplaza no pierde ni duplica el stock';
end $$;
rollback;

begin;
do $$
declare
  r       jsonb;
  v_res   uuid;
  v_ins   uuid;
  v_owner uuid := pg_temp.mk_admin();
  v_ana   uuid;
begin
  perform pg_temp.reset();
  r := pg_temp.mixed_reservation();
  v_res := (r->>'reservation_id')::uuid;
  v_ins := (r->>'ins')::uuid;
  v_ana := pg_temp.acc_order(v_res, 'Ana');
  perform pg_temp.as_user(v_owner);
  perform public.add_order_items(jsonb_build_object('account_id', pg_temp.account(v_res, 'Luis'),
    'items', jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.item('Limonada'), 'quantity', 1))));
  r := public.merge_reservation_accounts(jsonb_build_object(
         'from_account_id', pg_temp.account(v_res, 'Luis'), 'to_account_id', pg_temp.account(v_res, 'Ana')));
  if (r->>'ok')::boolean is not true or pg_temp.qty(v_ins) <> 10
     or (select stock_deferred and stock_consumed is null from public.orders where id = v_ana) is not true then
    raise exception 'FALLA §14b: al juntar, la cuenta que recibe aplaza y lo descontado vuelve: %', r;
  end if;
  update public.orders set status = 'preparando' where id = v_ana;
  if pg_temp.qty(v_ins) <> 9.7 then
    raise exception 'FALLA §14b: al empezar, Ana descuenta las tres limonadas: quedan %', pg_temp.qty(v_ins);
  end if;
  raise notice 'OK §14b: juntar una cuenta que descuenta al momento con otra que aplaza no pierde el stock';
end $$;
rollback;

begin;
do $$
declare
  r       jsonb;
  v_res   uuid;
  v_ins   uuid;
  v_owner uuid := pg_temp.mk_admin();
  v_luis  uuid;
  v_pedro uuid;
  v_lim   uuid;
begin
  perform pg_temp.reset();
  r := pg_temp.mixed_reservation();
  v_res := (r->>'reservation_id')::uuid;
  v_ins := (r->>'ins')::uuid;
  v_luis := pg_temp.acc_order(v_res, 'Luis');
  perform pg_temp.as_user(v_owner);
  perform public.add_order_items(jsonb_build_object('account_id', pg_temp.account(v_res, 'Luis'),
    'items', jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.item('Limonada'), 'quantity', 2))));
  -- Pedro también nace sin receta: las dos descuentan al momento.
  perform public.add_reservation_account(jsonb_build_object('reservation_id', v_res, 'name', 'Pedro'));
  perform public.add_order_items(jsonb_build_object('account_id', pg_temp.account(v_res, 'Pedro'),
    'items', jsonb_build_array(jsonb_build_object('menu_item_id',
      (select id from public.menu_items where name = 'PRUEBA agua sin receta'), 'quantity', 1))));
  v_pedro := pg_temp.acc_order(v_res, 'Pedro');
  select id into v_lim from public.order_items where order_id = v_luis and menu_item_id = pg_temp.item('Limonada');
  r := public.move_reservation_item(jsonb_build_object('item_id', v_lim,
         'account_id', pg_temp.account(v_res, 'Pedro'), 'quantity', 1));
  if (r->>'ok')::boolean is not true or pg_temp.qty(v_ins) <> 9.8
     or (select (stock_consumed->>(v_ins::text))::numeric from public.orders where id = v_luis) <> 0.1
     or (select (stock_consumed->>(v_ins::text))::numeric from public.orders where id = v_pedro) <> 0.1 then
    raise exception 'FALLA §14c: sin empezar, lo descontado al momento viaja con el plato: %', r;
  end if;
  raise notice 'OK §14c: entre dos cuentas que descuentan al momento, lo descontado viaja con el plato (y vuelve si una se cancela)';
end $$;
rollback;

begin;
do $$
declare
  r       jsonb;
  v_res   uuid;
  v_ins   uuid;
  v_owner uuid := pg_temp.mk_admin();
  v_luis  uuid;
begin
  perform pg_temp.reset();
  r := pg_temp.mixed_reservation();
  v_res := (r->>'reservation_id')::uuid;
  v_ins := (r->>'ins')::uuid;
  v_luis := pg_temp.acc_order(v_res, 'Luis');
  perform pg_temp.as_user(v_owner);
  perform public.add_order_items(jsonb_build_object('account_id', pg_temp.account(v_res, 'Luis'),
    'items', jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.item('Limonada'), 'quantity', 1))));
  -- Luis tiene una cortesía: juntar se rechaza y nada cambia.
  update public.order_items set line_kind = 'cortesia'
   where order_id = v_luis and menu_item_id = (r->>'agua')::uuid;
  r := public.merge_reservation_accounts(jsonb_build_object(
         'from_account_id', pg_temp.account(v_res, 'Luis'), 'to_account_id', pg_temp.account(v_res, 'Ana')));
  if r->>'error' is distinct from 'invalid_state' or pg_temp.qty(v_ins) <> 9.9
     or (select stock_deferred from public.orders where id = v_luis) then
    raise exception 'FALLA §14d: un «juntar» rechazado no cambia el stock ni el estado de la cuenta: %', r;
  end if;
  raise notice 'OK §14d: un «juntar» rechazado no cambia el stock (F-102)';
end $$;
rollback;

-- 14e) F-272: un plato con alergias que pasa a otra cuenta lleva el permiso
-- de salud. Ana pide dos limonadas con alergia al maní (con el permiso y sin
-- notas de alergias del grupo, como la web) y el rack; Luis, una limonada
-- sin alergias ni permiso; Pedro y Eva todavía no tienen pedido.
begin;
do $$
declare
  r       jsonb;
  v_res   uuid;
  v_owner uuid := pg_temp.mk_admin();
  v_ana   uuid;
  v_luis  uuid;
  v_pedro uuid;
  v_lim   uuid;
  v_given timestamptz;
begin
  perform pg_temp.reset();
  r := pg_temp.web_reservation(jsonb_build_object('health_consent', true), jsonb_build_array(
    jsonb_build_object('name', 'Ana', 'items', jsonb_build_array(
      jsonb_build_object('menu_item_id', pg_temp.item('Limonada'), 'quantity', 2,
                         'allergens', jsonb_build_array('mani')),
      jsonb_build_object('menu_item_id', pg_temp.item('Rack de Cordero'), 'quantity', 1))),
    jsonb_build_object('name', 'Luis', 'items', jsonb_build_array(
      jsonb_build_object('menu_item_id', pg_temp.item('Limonada'), 'quantity', 1))),
    jsonb_build_object('name', 'Pedro', 'items', '[]'::jsonb),
    jsonb_build_object('name', 'Eva', 'items', '[]'::jsonb)));
  v_res := (r->>'reservation_id')::uuid;
  v_ana := pg_temp.acc_order(v_res, 'Ana');
  v_luis := pg_temp.acc_order(v_res, 'Luis');
  select health_consent_at into v_given from public.orders where id = v_ana;
  select id into v_lim from public.order_items where order_id = v_ana and allergens = '{mani}';
  if (r->>'ok')::boolean is not true or v_given is null or v_lim is null
     or (select health_consent_at from public.orders where id = v_luis) is not null then
    raise exception 'FALLA §14e (preparación): Ana reserva con el permiso de salud y Luis sin él: %', r;
  end if;
  perform pg_temp.as_user(v_owner);
  -- a) Una de las dos limonadas con alergia pasa a Luis, que ya tenía pedido.
  r := public.move_reservation_item(jsonb_build_object('item_id', v_lim,
         'account_id', pg_temp.account(v_res, 'Luis'), 'quantity', 1));
  if (r->>'ok')::boolean is not true
     or not exists (select 1 from public.order_items where order_id = v_luis and allergens = '{mani}')
     or (select health_consent_at from public.orders where id = v_luis) is distinct from v_given then
    raise exception 'FALLA §14e: la cuenta que ya tenía pedido toma el permiso de salud con el plato: %', r;
  end if;
  -- b) La otra pasa a Pedro: su pedido nace con el permiso aunque el grupo no
  --    tenga notas de alergias (la v3 lo buscaba solo en una cuenta con notas).
  r := public.move_reservation_item(jsonb_build_object('item_id', v_lim,
         'account_id', pg_temp.account(v_res, 'Pedro'), 'quantity', 1));
  v_pedro := pg_temp.acc_order(v_res, 'Pedro');
  if (r->>'ok')::boolean is not true
     or (select row(order_id = v_pedro, allergens = '{mani}')::text from public.order_items where id = v_lim) <> '(t,t)'
     or (select health_consent_at from public.orders where id = v_pedro) is distinct from v_given then
    raise exception 'FALLA §14e: el pedido que nace al recibir un plato con alergias trae el permiso: %', r;
  end if;
  -- c) Un plato sin alergias no lleva el permiso: la limonada de Luis pasa a Eva.
  r := public.move_reservation_item(jsonb_build_object('item_id',
         (select id from public.order_items where order_id = v_luis and allergens = '{}'),
         'account_id', pg_temp.account(v_res, 'Eva'), 'quantity', 1));
  if (r->>'ok')::boolean is not true
     or (select health_consent_at from public.orders where id = pg_temp.acc_order(v_res, 'Eva')) is not null then
    raise exception 'FALLA §14e: un plato sin alergias no lleva el permiso de salud: %', r;
  end if;
  -- d) Como la conservación o «Borrar mi cuenta»: al retirar el permiso de las
  --    cuentas que recibieron, sus alergias se borran (F-248).
  perform pg_temp.as_user(null);
  update public.orders set health_consent_at = null, allergy_notes = null where id in (v_luis, v_pedro);
  if exists (select 1 from public.order_items where order_id in (v_luis, v_pedro) and allergens <> '{}') then
    raise exception 'FALLA §14e: al retirar el permiso, las alergias que pasaron se borran';
  end if;
  raise notice 'OK §14e: un plato con alergias lleva el permiso de salud a la cuenta que lo recibe y se borra con él (F-272)';
end $$;
rollback;

-- 14f) F-272: si ninguna de las dos cuentas tiene el permiso, el plato pasa
-- sin sus alergias y queda el aviso. create_order no guarda alergias sin
-- permiso: la línea se fuerza aquí como postgres, como las que dejaba la v3.
begin;
do $$
declare
  r      jsonb;
  v_res  uuid;
  v_ana  uuid;
  v_luis uuid;
  v_lim  uuid;
begin
  perform pg_temp.reset();
  r := pg_temp.web_reservation(null, pg_temp.accounts_two());
  v_res := (r->>'reservation_id')::uuid;
  v_ana := pg_temp.acc_order(v_res, 'Ana');
  v_luis := pg_temp.acc_order(v_res, 'Luis');
  select id into v_lim from public.order_items where order_id = v_ana and menu_item_id = pg_temp.item('Limonada');
  update public.order_items set allergens = '{mani}' where id = v_lim;
  if (r->>'ok')::boolean is not true
     or (select health_consent_at from public.orders where id = v_ana) is not null
     or (select health_consent_at from public.orders where id = v_luis) is not null then
    raise exception 'FALLA §14f (preparación): ninguna de las dos cuentas tiene el permiso de salud: %', r;
  end if;
  perform pg_temp.as_user(pg_temp.mk_admin());
  r := public.move_reservation_item(jsonb_build_object('item_id', v_lim,
         'account_id', pg_temp.account(v_res, 'Luis'), 'quantity', 2));
  if (r->>'ok')::boolean is not true
     or (select row(order_id = v_luis, allergens = '{}')::text from public.order_items where id = v_lim) <> '(t,t)'
     or (select health_consent_at from public.orders where id = v_luis) is not null
     or not exists (select 1 from public.order_events
                     where order_id = v_luis and event = 'ajuste' and note like '%pasó sin sus alergias%') then
    raise exception 'FALLA §14f: sin permiso en ninguna cuenta, el plato pasa sin sus alergias y con su aviso: %', r;
  end if;
  raise notice 'OK §14f: sin permiso de salud en ninguna de las dos cuentas, el plato pasa sin sus alergias y con su aviso (F-272)';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 15) F-68 (B9.1): agregar platos a una cuenta con la cocina empezada
-- ---------------------------------------------------------------------
-- Antes, el movimiento de inventario de lo agregado quedaba con un pedido
-- inventado y su devolución no encontraba la venta. Ana aplaza su stock; al
-- empezar la cocina lo descuenta, y lo que se le agrega después se descuenta
-- al momento con el pedido de su cuenta.
begin;
do $$
declare
  r       jsonb;
  v_res   uuid;
  v_ins   uuid;
  v_owner uuid := pg_temp.mk_admin();
  v_ana   uuid;
  v_moves bigint;
begin
  perform pg_temp.reset();
  r := pg_temp.mixed_reservation();
  v_res := (r->>'reservation_id')::uuid;
  v_ins := (r->>'ins')::uuid;
  v_ana := pg_temp.acc_order(v_res, 'Ana');
  perform pg_temp.as_user(v_owner);
  update public.orders set status = 'preparando' where id = v_ana;
  if pg_temp.qty(v_ins) <> 9.8 then
    raise exception 'FALLA §15: al empezar la cocina, Ana descuenta sus dos limonadas: quedan %', pg_temp.qty(v_ins);
  end if;
  select count(*) into v_moves from public.inventory_movements where inventory_item_id = v_ins;
  r := public.add_order_items(jsonb_build_object('account_id', pg_temp.account(v_res, 'Ana'),
    'items', jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.item('Limonada'), 'quantity', 1))));
  if (r->>'ok')::boolean is not true or (r->>'order_id')::uuid <> v_ana or pg_temp.qty(v_ins) <> 9.7 then
    raise exception 'FALLA §15: lo agregado con la cocina empezada se descuenta al momento en el pedido de Ana: % (quedan %)',
      r, pg_temp.qty(v_ins);
  end if;
  -- Toda venta del insumo de la prueba es del pedido de Ana: ninguna inventada
  -- (la apertura, al crear el insumo, no tiene pedido).
  if (select count(*) from public.inventory_movements where inventory_item_id = v_ins) <= v_moves
     or exists (select 1 from public.inventory_movements
                 where inventory_item_id = v_ins and kind <> 'apertura' and order_id is distinct from v_ana) then
    raise exception 'FALLA §15: un movimiento del insumo no es del pedido de la cuenta: %',
      (select jsonb_agg(jsonb_build_object('kind', kind, 'quantity', quantity, 'order_id', order_id))
         from public.inventory_movements where inventory_item_id = v_ins);
  end if;
  raise notice 'OK §15: lo agregado con la cocina empezada se descuenta con el pedido de la cuenta (F-68)';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 16) F-69 (B9.1): la reserva de la cuenta, antes que el pedido
-- ---------------------------------------------------------------------
-- Agregar platos, registrar y verificar pagos, mover, juntar y cancelar
-- cuentas toman primero la reserva. Si cancelar (o anular, o decidir una
-- devolución) toma primero el pedido, el cierre automático de la reserva se
-- cruza con quien ya la tiene (migración 20261027100000; el cruce con dos
-- sesiones, en scripts/verificar-bloqueo-reservas.mjs).
begin;
do $$
declare
  v_fn    text;
  v_def   text;
  v_res   int;
  v_order int;
  v_wrong text[] := '{}';
begin
  foreach v_fn in array array['confirm_payment(jsonb)', 'cancel_order(jsonb)', 'void_order(jsonb)',
                              'decide_refund(jsonb)'] loop
    v_def := pg_get_functiondef(('public.' || v_fn)::regprocedure);
    v_res := position('for update of r' in v_def);
    v_order := position('select * into v_order from public.orders where id = ' in v_def);
    if v_res = 0 or v_order = 0 or v_res > v_order then
      v_wrong := v_wrong || v_fn;
    end if;
  end loop;
  if cardinality(v_wrong) > 0 then
    raise exception 'FALLA §16: no bloquean la reserva antes que el pedido: %', array_to_string(v_wrong, ', ');
  end if;
  raise notice 'OK §16: cobrar, cancelar, anular y decidir una devolución toman la reserva antes que el pedido (F-69)';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 17) F-262 (D75): «Cobrar» de una cuenta con lo que faltaba cobrar
-- ---------------------------------------------------------------------
-- La caja abre «Cobrar» en la cuenta de Ana: lee su total y lo que falta
-- (get_charge_rule, lo que muestra el cuadro). Con el cuadro abierto, otra
-- persona registra un pago del anticipo: lo que falta baja y el total no
-- cambia, así que F-249 (expected_total) no lo ve.
begin;
do $$
declare
  r          jsonb;
  v_res      uuid;
  v_ana      uuid;
  v_luis     uuid;
  v_pay      uuid;
  v_owner    uuid := pg_temp.mk_admin();
  v_total    numeric;
  v_seen_due numeric;
  v_due_now  numeric;
  v_text     text;
begin
  -- Sin facturación ni turnos de caja: aquí solo cuenta lo que se cobra.
  update public.module_switches set enabled = false
   where key in ('module_facturacion', 'module_caja') and tenant_id = public.current_tenant_id();
  perform pg_temp.reset();
  r := pg_temp.web_reservation(null, pg_temp.accounts_two());
  v_res := (r->>'reservation_id')::uuid;
  v_ana := pg_temp.acc_order(v_res, 'Ana');
  v_luis := pg_temp.acc_order(v_res, 'Luis');
  select id into v_pay from public.reservation_payments where reservation_id = v_res;
  perform pg_temp.as_user(v_owner);
  r := public.verify_reservation_payment(jsonb_build_object('payment_id', v_pay, 'approve', true));
  v_total := (select total from public.orders where id = v_ana);
  v_seen_due := (public.get_charge_rule(v_ana)->>'amount_due')::numeric;
  if (r->>'ok')::boolean is not true or v_seen_due is null or v_seen_due >= v_total then
    raise exception 'FALLA §17 (preparación): el anticipo verificado ya pagó parte de Ana (total %, falta %): %',
      v_total, v_seen_due, r;
  end if;
  -- Otra persona registra 5,00 del anticipo (cabe: faltaban 11,25).
  r := public.register_reservation_payment(jsonb_build_object('reservation_id', v_res, 'amount', 5,
         'method', 'efectivo'));
  v_due_now := v_total - public.order_advance_applied(v_ana);
  if (r->>'ok')::boolean is not true or (select total from public.orders where id = v_ana) <> v_total
     or v_due_now >= v_seen_due then
    raise exception 'FALLA §17 (preparación): el pago nuevo baja lo que falta de Ana sin cambiar su total (falta % y antes %): %',
      v_due_now, v_seen_due, r;
  end if;

  -- a) Con lo que faltaba al abrir: no cobra y dice lo que falta ahora.
  v_text := case when v_due_now = trunc(v_due_now) then trunc(v_due_now)::text
                 else replace(to_char(v_due_now, 'FM999999990.00'), '.', ',') end;
  r := public.confirm_payment(jsonb_build_object('order_id', v_ana, 'from', 'pendiente',
         'payment_method', 'efectivo', 'expected_total', to_char(v_total, 'FM999999990.00'),
         'expected_due', to_char(v_seen_due, 'FM999999990.00')));
  if r->>'ok' is distinct from 'false' or r->>'error' is distinct from 'invalid_state'
     or r->>'message' is distinct from
          'Lo que falta cobrar cambió mientras cobrabas: ahora falta ' || v_text || ' USD. Revísalo y vuelve a cobrar.'
     or (select payment_status from public.orders where id = v_ana) <> 'pendiente' then
    raise exception 'FALLA §17a: con lo que faltaba al abrir no se cobra (invalid_state con lo que falta ahora, %): %',
      v_text, r;
  end if;
  -- b) Un texto que no es número: invalid_input, y tampoco cobra.
  r := public.confirm_payment(jsonb_build_object('order_id', v_ana, 'payment_method', 'efectivo',
         'expected_total', to_char(v_total, 'FM999999990.00'), 'expected_due', 'cinco'));
  if r->>'error' is distinct from 'invalid_input'
     or r->>'message' is distinct from 'Lo que falta cobrar no tiene el formato esperado.'
     or (select payment_status from public.orders where id = v_ana) <> 'pendiente' then
    raise exception 'FALLA §17b: un expected_due que no es un número es invalid_input: %', r;
  end if;
  -- c) Con lo que falta ahora (lo que el cuadro muestra al volver a leer), cobra.
  r := public.confirm_payment(jsonb_build_object('order_id', v_ana, 'from', 'pendiente',
         'payment_method', 'efectivo', 'expected_total', to_char(v_total, 'FM999999990.00'),
         'expected_due', to_char(v_due_now, 'FM999999990.00')));
  if r->>'ok' is distinct from 'true'
     or (select payment_status from public.orders where id = v_ana) <> 'pagada' then
    raise exception 'FALLA §17c: con lo que falta ahora, cobra: %', r;
  end if;
  -- d) Sin expected_due (la API y las pruebas), como antes.
  r := public.confirm_payment(jsonb_build_object('order_id', v_luis, 'payment_method', 'efectivo'));
  if r->>'ok' is distinct from 'true'
     or (select payment_status from public.orders where id = v_luis) <> 'pagada' then
    raise exception 'FALLA §17d: sin expected_due cobra como antes: %', r;
  end if;
  raise notice 'OK §17: con lo que faltaba al abrir «Cobrar» no se cobra si un pago del anticipo lo cambió (invalid_state con lo que falta ahora); un texto, invalid_input; con lo de ahora o sin expected_due, cobra (F-262)';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 18) F-270 (D76): el panel en vivo se entera de los pagos
-- ---------------------------------------------------------------------
-- El panel escucha solo orders (RealtimeOrders). Toda actualización de una
-- fila deja otra versión de la tupla (otro ctid) aunque los valores queden
-- iguales, y eso es lo que Realtime entrega: se compara el ctid de las
-- cuentas antes y después de cada llamada, y sus valores, que no cambian.
create or replace function pg_temp.res_rows(p_res uuid) returns jsonb language sql as $$
  select jsonb_build_object(
    'ctid', string_agg(o.ctid::text, ',' order by o.id),
    'rows', jsonb_agg(to_jsonb(o) order by o.id))
    from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
   where a.reservation_id = p_res;
$$;

begin;
do $$
declare
  r        jsonb;
  v_res    uuid;
  v_res2   uuid;
  v_pay    uuid;
  v_ana2   uuid;
  v_owner  uuid := pg_temp.mk_admin();
  v_seen   jsonb;
  v_now    jsonb;
  v_order  uuid;
  v_ctid   tid;
  v_all    text;
begin
  update public.module_switches set enabled = false
   where key in ('module_facturacion', 'module_caja') and tenant_id = public.current_tenant_id();
  perform pg_temp.reset();
  r := pg_temp.web_reservation(null, pg_temp.accounts_two());
  v_res := (r->>'reservation_id')::uuid;
  select id into v_pay from public.reservation_payments where reservation_id = v_res;
  -- Una hora fija en state_changed_at (solo el dueño la fija a mano): si el
  -- toque la pusiera en now(), los valores cambiarían.
  perform pg_temp.as_user(v_owner);
  update public.orders o set state_changed_at = now() - interval '1 hour'
    from public.reservation_accounts a
   where a.id = o.reservation_account_id and a.reservation_id = v_res;

  -- a) Verificar la transferencia del anticipo.
  v_seen := pg_temp.res_rows(v_res);
  r := public.verify_reservation_payment(jsonb_build_object('payment_id', v_pay, 'approve', true));
  v_now := pg_temp.res_rows(v_res);
  if r->>'ok' is distinct from 'true' or v_now->>'ctid' is not distinct from v_seen->>'ctid'
     or v_now->'rows' is distinct from v_seen->'rows' then
    raise exception 'FALLA §18a: verificar el anticipo reescribe las cuentas sin cambiar valores (ctid % → %): %',
      v_seen->>'ctid', v_now->>'ctid', r;
  end if;
  -- b) Registrar un pago del anticipo en el local.
  v_seen := v_now;
  r := public.register_reservation_payment(jsonb_build_object('reservation_id', v_res, 'amount', 2,
         'method', 'tarjeta'));
  v_now := pg_temp.res_rows(v_res);
  if r->>'ok' is distinct from 'true' or v_now->>'ctid' is not distinct from v_seen->>'ctid'
     or v_now->'rows' is distinct from v_seen->'rows' then
    raise exception 'FALLA §18b: registrar un pago del anticipo reescribe las cuentas sin cambiar valores: %', r;
  end if;

  -- c) La captura del anticipo que llega después, sin sesión (la web).
  perform pg_temp.reset();
  r := pg_temp.web_reservation(jsonb_build_object('payment_receipt_url', null), pg_temp.accounts_two());
  v_res2 := (r->>'reservation_id')::uuid;
  v_ana2 := pg_temp.acc_order(v_res2, 'Ana');
  v_seen := pg_temp.res_rows(v_res2);
  r := public.attach_order_receipt(jsonb_build_object('order_id', v_ana2, 'receipt_url', pg_temp.receipt()));
  v_now := pg_temp.res_rows(v_res2);
  if r->>'ok' is distinct from 'true' or r->>'reservation_id' is distinct from v_res2::text
     or v_now->>'ctid' is not distinct from v_seen->>'ctid'
     or v_now->'rows' is distinct from v_seen->'rows'
     or not exists (select 1 from public.reservation_payments
                     where reservation_id = v_res2 and status = 'por_verificar') then
    raise exception 'FALLA §18c: la captura del anticipo reescribe las cuentas sin cambiar valores: %', r;
  end if;

  -- d) El pago al motorizado de un domicilio despachado (sembrado aquí).
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method,
                             subtotal, total, address, branch_id)
  values ('CI F-270 domicilio', 'domicilio', 'motorizado', 'pendiente', 'efectivo', 10, 10, 'CI F-270',
          (select id from public.branches where is_default limit 1))
  returning id into v_order;
  insert into public.order_delivery (order_id, driver_cost, dispatched_at) values (v_order, 2, now());
  select string_agg(ctid::text, ',' order by id) into v_all from public.orders;
  -- Un pedido que no existe: not_found y no se toca ninguna orden.
  perform pg_temp.as_user(v_owner);
  r := public.mark_driver_paid(gen_random_uuid(), true);
  if r->>'error' is distinct from 'not_found'
     or (select string_agg(ctid::text, ',' order by id) from public.orders) is distinct from v_all then
    raise exception 'FALLA §18d: un pedido que no existe no toca ninguna orden: %', r;
  end if;
  select ctid into v_ctid from public.orders where id = v_order;
  v_seen := (select to_jsonb(o) from public.orders o where o.id = v_order);
  r := public.mark_driver_paid(v_order, true);
  if r->>'ok' is distinct from 'true'
     or (select ctid from public.orders where id = v_order) = v_ctid
     or (select to_jsonb(o) from public.orders o where o.id = v_order) is distinct from v_seen
     or (select driver_paid_at from public.order_delivery where order_id = v_order) is null then
    raise exception 'FALLA §18d: pagar al motorizado reescribe la orden sin cambiar valores y anota el pago: %', r;
  end if;
  raise notice 'OK §18: verificar o registrar un pago del anticipo, la captura que llega después y el pago al motorizado reescriben la orden sin cambiar valores (el panel en vivo se entera); un pedido que no existe no toca nada (F-270)';
end $$;
rollback;
