-- =====================================================================
-- 3.3 + 3.4 · Cobrar con comprobante y revertir con motivo y la contraseña
-- de quien autoriza · pruebas como postgres (CI, docs/03 «Cobrar y
-- revertir», migración 20261016020000). Cada bloque va en una transacción
-- que se deshace: las cuentas, las sesiones, los pedidos y la configuración
-- de prueba también. Los bloques que facturan siembran dentro de su
-- transacción el emisor, el establecimiento y el punto de emisión
-- (pg_temp.billing_ready, el de verificar-sri.sql): pasan sobre una base
-- recién creada, sin lo que deja verify:schema (revisión de P2, P2-03).
--
-- Las sesiones son claims simulados (request.jwt.claims) con `amr` y
-- `session_id` como los arma Supabase Auth; la sesión se siembra en
-- auth.sessions como la deja signInWithPassword. Por la API no se fabrica una
-- contraseña «de hace 6 minutos» en una sesión viva: ese borde vive aquí
-- (verify:schema §8u2 prueba la sesión firmada que no existe y la cerrada).
--
-- 1) recent_password_auth: lo que necesita de la base (SELECT y BYPASSRLS
--    sobre auth.sessions para su dueño), la forma del JWT (sin claims,
--    claims que no son JSON, sin `amr` o con otra forma, timestamp de texto,
--    solo el código, vieja, del futuro, el borde de la ventana, ventanas
--    absurdas) y la sesión (sin session_id, uno raro, que no existe, de otra
--    persona, vencida o cerrada).
-- 2) confirm_payment y create_order frente al tope de consumidor final de la
--    configuración vigente: el público (también con la marca de la
--    semilla), el panel cobrado y la marca de la semilla en el personal y en
--    el dueño (desde F-18 no exime a nadie: la del dueño se factura); los
--    datos de factura (las identificaciones de consumidor final no valen);
--    el número de la factura en la respuesta.
-- 3) Revertir un cobro en dos pasos (P4c, F-30): revert_payment ya no
--    revierte; el cajero pide (request_revert) y no decide lo suyo;
--    password_required; invalid_input (motivo); has_invoice con el número; el
--    evento con el motivo; la bitácora con quién lo pidió (su sesión) e
--    invalid_state; el efectivo sin turno.
-- 4) El guardián del PATCH: el dueño y el cajero no cambian el cobro, la
--    forma de pago no cambia (ni la de un pedido facturado ni, desde D51,
--    la de uno sin factura: por la API solo se cambia el estado), la cocina
--    sí, la marca de la semilla no exime ni con la fecha nueva (F-18; cada
--    regla, en verificar-semilla-r37-fuera.sql), client_ref no cambia, y
--    nadie inserta pedidos por la API.
-- 5) El importe de la factura y el tope de la sucursal del pedido: el borde
--    con el importe (no con el total), el recargo de servicio en el cobro y
--    al crear, sri_order_invoice_amount igual al total que emite
--    prepare_invoice, y get_charge_rule con el tope de otra entidad legal.
-- =====================================================================
\set ON_ERROR_STOP on

-- Claims de una sesión (amr puede ser cualquier JSON).
create or replace function pg_temp.claims(p_uid uuid, p_amr jsonb default null, p_session uuid default null)
returns void language sql as $$
  select set_config('request.jwt.claims',
    (jsonb_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal1')
      || case when p_amr is null then '{}'::jsonb else jsonb_build_object('amr', p_amr) end
      || case when p_session is null then '{}'::jsonb else jsonb_build_object('session_id', p_session) end)::text,
    true);
$$;
-- La contraseña de hace p_age segundos (negativo = en el futuro).
create or replace function pg_temp.pwd(p_age int) returns jsonb language sql as $$
  select jsonb_build_array(jsonb_build_object('method', 'password', 'timestamp', floor(extract(epoch from now())) - p_age));
$$;
-- Una sesión viva de la cuenta, como la deja signInWithPassword.
create or replace function pg_temp.sess(p_uid uuid) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.sessions (id, user_id, created_at, updated_at, aal) values (v_id, p_uid, now(), now(), 'aal1');
  return v_id;
end $$;
-- Una cuenta de prueba con su rol ('admin', 'personal' o 'cliente').
create or replace function pg_temp.mk(p_role text) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'cobro-' || v_id || '@ci.test');
  if p_role <> 'cliente' then
    update public.profiles set role = p_role::public.profile_role where id = v_id;
  end if;
  return v_id;
end $$;
-- El código de error de una respuesta (o 'ok').
create or replace function pg_temp.code(p jsonb) returns text language sql as $$
  select case when p->>'ok' = 'true' then 'ok' else coalesce(p->>'error', 'sin_error') end;
$$;
-- Un plato activo con precio y sin receta (no depende del stock). Si la base
-- ya no tiene ninguno (la siembra de B5 pone recetas a toda la carta), uno de
-- prueba dentro de la transacción del bloque, que se deshace.
create or replace function pg_temp.dish() returns uuid language plpgsql as $$
declare v_id uuid;
begin
  select m.id into v_id from public.menu_items m
   where m.is_active and m.price > 0
     and not exists (select 1 from public.recipes r where r.menu_item_id = m.id)
   order by m.price desc, m.id limit 1;
  if v_id is null then
    insert into public.menu_items (name, category, price, is_active)
    values ('PRUEBA plato CI sin receta', (select category from public.menu_items where is_active order by id limit 1),
            9.00, true)
    returning id into v_id;
  end if;
  return v_id;
end $$;
-- Otro plato así (el más barato; si hay uno solo, el mismo).
create or replace function pg_temp.dish2() returns uuid language plpgsql as $$
declare v_id uuid;
begin
  select m.id into v_id from public.menu_items m
   where m.is_active and m.price > 0
     and not exists (select 1 from public.recipes r where r.menu_item_id = m.id)
   order by m.price, m.id limit 1;
  return coalesce(v_id, pg_temp.dish());
end $$;
-- Cuántas unidades del plato pasan de p_amount USD. Las pruebas del tope de
-- 50 piden más de 51: la base mide el importe de la factura, que puede
-- diferir del total en un centavo por línea.
create or replace function pg_temp.units_over(p_amount numeric) returns int language plpgsql as $$
declare v_dish uuid := pg_temp.dish();
begin
  -- En su propia sentencia: si dish() acaba de crear el plato de prueba, la
  -- consulta de abajo ya lo ve.
  return (select (floor(p_amount / price) + 1)::int from public.menu_items where id = v_dish);
end $$;
-- La marca de la semilla con un final al azar (la base local puede tener la
-- semilla cargada).
create or replace function pg_temp.demo_ref() returns uuid language sql as $$
  select ('de300000-d3a0-4000-8000-' || substr(md5(clock_timestamp()::text || random()::text), 1, 12))::uuid;
$$;
-- El emisor listo para facturar en el ambiente de pruebas, con el tope de
-- consumidor final que pida la prueba y sin recargo de servicio: el
-- módulo, el RUC, el emisor, el establecimiento de la sucursal principal y el
-- punto de emisión de su caja principal (el que usa prepare_invoice para un
-- pedido del local). Copia de pg_temp.billing_ready de verificar-sri.sql: el
-- corredor de ci:local pasa cada archivo a psql por la entrada estándar,
-- donde \ir no encuentra el archivo compartido.
create or replace function pg_temp.billing_ready(p_cap numeric default 50)
returns uuid language plpgsql as $$
declare
  v_branch   uuid := (select id from public.branches where is_default limit 1);
  v_entity   uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_register uuid := (select id from public.cash_registers
                       where branch_id = (select id from public.branches where is_default limit 1)
                         and kind = 'pos' and active order by created_at limit 1);
  v_estab    uuid;
begin
  insert into public.module_switches (key, enabled) values ('module_facturacion', true)
  on conflict (tenant_id, key) do update set enabled = true;
  update public.legal_entities set ruc = '1790000000001' where id = v_entity;
  insert into public.sri_issuer_settings (legal_entity_id, head_office_address, environment, final_consumer_cap)
  values (v_entity, 'Prueba de la CI', 1, p_cap)
  on conflict (legal_entity_id) do update
    set head_office_address = excluded.head_office_address, environment = 1,
        final_consumer_cap = p_cap, tourism_registry = false, service_charge_pct = 0;
  insert into public.sri_establishments (branch_id, code, address)
  values (v_branch, '001', 'Prueba de la CI')
  on conflict (branch_id) do update set address = excluded.address
  returning id into v_estab;
  insert into public.sri_emission_points (establishment_id, cash_register_id, code, environment, doc_type)
  values (v_estab, v_register, '931', 1, '01')
  on conflict (cash_register_id, environment, doc_type) do nothing;
  return (select id from public.sri_emission_points
           where cash_register_id = v_register and environment = 1 and doc_type = '01');
end $$;

-- ---------------------------------------------------------------------
-- 1) recent_password_auth
-- ---------------------------------------------------------------------
-- Lo que necesita de la base (revisión de P2, P2-12): su dueño (postgres)
-- lee auth.sessions, que tiene RLS sin policies para él. Sin BYPASSRLS la
-- función no ve ninguna sesión y responde siempre falso, sin error: nadie
-- revierte y nada dice por qué. Se corta aquí con el motivo.
do $$
declare
  v_owner  text;
  v_bypass boolean;
  v_select boolean;
begin
  select r.rolname, r.rolsuper or r.rolbypassrls, has_table_privilege(r.oid, 'auth.sessions', 'select')
    into v_owner, v_bypass, v_select
    from pg_proc p join pg_roles r on r.oid = p.proowner
   where p.oid = 'public.recent_password_auth(int)'::regprocedure;
  if not coalesce(v_bypass, false) or not coalesce(v_select, false) then
    raise exception 'El rol % (dueño de recent_password_auth) necesita SELECT y BYPASSRLS sobre auth.sessions; tiene BYPASSRLS: %, SELECT: %. Sin eso la función responde siempre falso y nadie revierte un cobro (docs/02, recent_password_auth).',
      v_owner, v_bypass, v_select;
  end if;
  raise notice '1) recent_password_auth: su dueño (%) ve auth.sessions', v_owner;
end $$;

begin;
do $$
declare
  v_uid   uuid := pg_temp.mk('cliente');
  v_other uuid := pg_temp.mk('cliente');
  v_s     uuid := pg_temp.sess(v_uid);
begin
  perform set_config('request.jwt.claims', '', true);
  if public.recent_password_auth() then raise exception 'sin claims contó'; end if;
  perform set_config('request.jwt.claims', 'esto no es json', true);
  if public.recent_password_auth() then raise exception 'claims que no son JSON contaron'; end if;
  perform pg_temp.claims(v_uid, null, v_s);
  if public.recent_password_auth() then raise exception 'sin amr contó'; end if;
  perform pg_temp.claims(v_uid, '"password"'::jsonb, v_s);
  if public.recent_password_auth() then raise exception 'un amr que no es arreglo contó'; end if;
  perform pg_temp.claims(v_uid, '["password"]'::jsonb, v_s);
  if public.recent_password_auth() then raise exception 'un amr de textos contó'; end if;
  perform pg_temp.claims(v_uid, jsonb_build_array(jsonb_build_object('method', 'password',
    'timestamp', floor(extract(epoch from now()))::text)), v_s);
  if public.recent_password_auth() then raise exception 'un timestamp de texto contó'; end if;
  perform pg_temp.claims(v_uid, jsonb_build_array(jsonb_build_object('method', 'totp',
    'timestamp', floor(extract(epoch from now())))), v_s);
  if public.recent_password_auth() then raise exception 'solo el código contó como contraseña'; end if;
  -- La ventana de 5 minutos y los relojes.
  perform pg_temp.claims(v_uid, pg_temp.pwd(299), v_s);
  if not public.recent_password_auth() then raise exception 'una contraseña de hace 299 s no contó'; end if;
  perform pg_temp.claims(v_uid, pg_temp.pwd(301), v_s);
  if public.recent_password_auth() then raise exception 'una contraseña de hace 301 s contó'; end if;
  perform pg_temp.claims(v_uid, pg_temp.pwd(360), v_s);
  if public.recent_password_auth() then raise exception 'una contraseña de hace 6 minutos contó'; end if;
  if not public.recent_password_auth(600) then raise exception 'con 600 s, la de 6 minutos no contó'; end if;
  perform pg_temp.claims(v_uid, pg_temp.pwd(-30), v_s);
  if not public.recent_password_auth() then raise exception '30 s en el futuro no contó'; end if;
  perform pg_temp.claims(v_uid, pg_temp.pwd(-120), v_s);
  if public.recent_password_auth() then raise exception '2 minutos en el futuro contó'; end if;
  perform pg_temp.claims(v_uid, pg_temp.pwd(0), v_s);
  if not public.recent_password_auth() then raise exception 'la contraseña de ahora no contó'; end if;
  if public.recent_password_auth(0) or public.recent_password_auth(null) or public.recent_password_auth(4000) then
    raise exception 'una ventana de 0 s, nula o de más de una hora contó';
  end if;
  -- La sesión: sin session_id, uno raro, que no existe, de otra persona, vencida, cerrada.
  perform pg_temp.claims(v_uid, pg_temp.pwd(0));
  if public.recent_password_auth() then raise exception 'sin session_id contó'; end if;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_uid, 'role', 'authenticated',
    'amr', pg_temp.pwd(0), 'session_id', 'no-es-un-uuid')::text, true);
  if public.recent_password_auth() then raise exception 'un session_id raro contó'; end if;
  perform pg_temp.claims(v_uid, pg_temp.pwd(0), gen_random_uuid());
  if public.recent_password_auth() then raise exception 'una sesión que no existe contó'; end if;
  perform pg_temp.claims(v_other, pg_temp.pwd(0), v_s);
  if public.recent_password_auth() then raise exception 'la sesión de otra persona contó'; end if;
  update auth.sessions set not_after = now() - interval '1 minute' where id = v_s;
  perform pg_temp.claims(v_uid, pg_temp.pwd(0), v_s);
  if public.recent_password_auth() then raise exception 'una sesión vencida contó'; end if;
  update auth.sessions set not_after = now() + interval '1 day' where id = v_s;
  if not public.recent_password_auth() then raise exception 'una sesión con not_after futuro no contó'; end if;
  delete from auth.sessions where id = v_s;
  if public.recent_password_auth() then raise exception 'una sesión cerrada contó'; end if;
  raise notice '1) recent_password_auth: OK';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) El tope de consumidor final: create_order y confirm_payment
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_owner   uuid := pg_temp.mk('admin');
  v_cashier uuid := pg_temp.mk('personal');
  v_branch  uuid := public.default_branch_id();
  v_consent text := (select value #>> '{}' from public.app_settings where key = 'privacy_version');
  v_r       jsonb;
  v_id      uuid;
  v_over    int;
  v_state   text;
begin
  perform pg_temp.billing_ready(50);
  update public.module_switches set enabled = false
   where key = 'module_caja' and tenant_id = public.current_tenant_id();
  insert into public.staff_roles (user_id, role_id, branch_id)
  select v_cashier, id, v_branch from public.roles
   where system_key = 'cashier' and tenant_id = public.current_tenant_id();
  v_over := pg_temp.units_over(51);

  v_r := public.get_payment_options();
  if v_r->>'invoicing_on' <> 'true' or (v_r->>'final_consumer_cap')::numeric <> 50 then
    raise exception 'get_payment_options v2: %', v_r;
  end if;

  -- El público por encima del tope a consumidor final: billing_required.
  perform set_config('request.jwt.claims', '', true);
  v_r := public.create_order(jsonb_build_object('customer_name', 'CI público', 'order_type', 'restaurante',
    'payment_method', 'efectivo', 'consent_version', v_consent),
    jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', v_over)));
  if pg_temp.code(v_r) <> 'billing_required' or v_r->>'message' !~ '^Tu pedido pasa de 50 USD' then
    raise exception 'público sobre el tope: %', v_r;
  end if;
  -- … también con la marca de la semilla: la manda el navegador y ya no exime
  -- al público (revisión de P2, P2-10; la semilla web trae datos de prueba).
  v_r := public.create_order(jsonb_build_object('customer_name', 'CI semilla web', 'order_type', 'restaurante',
    'payment_method', 'efectivo', 'client_ref', pg_temp.demo_ref(), 'consent_version', v_consent),
    jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', v_over)));
  if pg_temp.code(v_r) <> 'billing_required' then
    raise exception 'la marca de la semilla eximió del tope al público: %', v_r;
  end if;
  -- … y una identificación de consumidor final no sirve como RUC (P2-05).
  v_r := public.create_order(jsonb_build_object('customer_name', 'CI nueves', 'order_type', 'restaurante',
    'payment_method', 'efectivo', 'consent_version', v_consent, 'billing_type', 'factura',
    'billing_id', '9999999999999', 'billing_name', 'CI'),
    jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', v_over)));
  if pg_temp.code(v_r) <> 'invalid_billing_id' then
    raise exception '13 nueves pasaron como RUC en create_order: %', v_r;
  end if;
  if public.is_valid_billing_id('9999999999999') or public.is_valid_billing_id('9999999999')
     or not public.is_valid_billing_id('1790000000001') then
    raise exception 'is_valid_billing_id con las identificaciones de consumidor final';
  end if;

  -- La semilla del personal cobrada al crear: la marca no exime (P2-10).
  perform pg_temp.claims(v_cashier);
  v_r := public.create_order(jsonb_build_object('customer_name', 'CI semilla del cajero', 'order_type', 'para_llevar',
    'payment_method', 'tarjeta', 'status', 'entregado', 'payment_status', 'pagada',
    'client_ref', pg_temp.demo_ref()),
    jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', v_over)));
  if pg_temp.code(v_r) <> 'billing_required' or v_r->>'message' !~ '^Esta venta pasa de 50 USD' then
    raise exception 'la marca de la semilla eximió del tope al personal: %', v_r;
  end if;

  -- La semilla del dueño cobrada al crear. Desde F-18 (docs/41: «quitar de
  -- la base la exención de la semilla R37 y retirar su sembrador; B5
  -- (demo:operacion) la reemplaza») la marca tampoco exime al dueño: sobre
  -- el tope, billing_required como cualquier venta del panel cobrada; bajo
  -- el tope, se factura.
  perform pg_temp.claims(v_owner);
  v_r := public.create_order(jsonb_build_object('customer_name', 'CI semilla del dueño', 'order_type', 'para_llevar',
    'payment_method', 'efectivo', 'status', 'entregado', 'payment_status', 'pagada',
    'client_ref', pg_temp.demo_ref()),
    jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', v_over)));
  if pg_temp.code(v_r) <> 'billing_required' or v_r->>'message' !~ '^Esta venta pasa de 50 USD' then
    raise exception 'la marca de la semilla eximió del tope al dueño: %', v_r;
  end if;
  v_r := public.create_order(jsonb_build_object('customer_name', 'CI semilla del dueño', 'order_type', 'para_llevar',
    'payment_method', 'efectivo', 'status', 'entregado', 'payment_status', 'pagada',
    'client_ref', pg_temp.demo_ref()),
    jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', 1)));
  if pg_temp.code(v_r) <> 'ok' then raise exception 'la semilla del dueño bajo el tope: %', v_r; end if;
  set constraints public.trg_orders_auto_invoice immediate;
  set constraints public.trg_orders_auto_invoice deferred;
  if not exists (select 1 from public.electronic_invoices
                  where order_id = (v_r->>'order_id')::uuid and doc_type = '01') then
    raise exception 'la semilla del dueño no se facturó (F-18)';
  end if;
  -- … y cobrar con «Cobrar» un pedido con la marca también lo factura, así
  -- que confirm_payment pide los datos.
  v_r := public.create_order(jsonb_build_object('customer_name', 'CI semilla por cobrar', 'order_type', 'para_llevar',
    'payment_method', 'efectivo', 'client_ref', pg_temp.demo_ref()),
    jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', v_over)));
  if pg_temp.code(public.confirm_payment(jsonb_build_object('order_id', (v_r->>'order_id')::uuid))) <> 'billing_required' then
    raise exception 'la marca de la semilla eximió del tope a «Cobrar»';
  end if;

  -- El panel: cobrado al crear, billing_required; pendiente, pasa.
  v_r := public.create_order(jsonb_build_object('customer_name', 'CI caja', 'order_type', 'para_llevar',
    'payment_method', 'efectivo', 'status', 'entregado', 'payment_status', 'pagada'),
    jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', v_over)));
  if pg_temp.code(v_r) <> 'billing_required' or v_r->>'message' !~ '^Esta venta pasa de 50 USD' then
    raise exception 'panel cobrado sobre el tope: %', v_r;
  end if;
  v_r := public.create_order(jsonb_build_object('customer_name', 'CI grande', 'order_type', 'para_llevar',
    'payment_method', 'efectivo'),
    jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', v_over)));
  v_id := (v_r->>'order_id')::uuid;

  -- confirm_payment: a consumidor final, billing_required; cédula mala o una
  -- identificación de consumidor final (13 o 10 nueves), invalid_billing_id.
  v_r := public.confirm_payment(jsonb_build_object('order_id', v_id, 'billing', jsonb_build_object('type', 'consumidor_final')));
  if pg_temp.code(v_r) <> 'billing_required' then raise exception 'CF sobre el tope: %', v_r; end if;
  v_r := public.confirm_payment(jsonb_build_object('order_id', v_id, 'billing',
    jsonb_build_object('type', 'factura', 'id', '17-9000', 'name', 'X')));
  if pg_temp.code(v_r) <> 'invalid_billing_id' then raise exception 'cédula mala: %', v_r; end if;
  v_r := public.confirm_payment(jsonb_build_object('order_id', v_id, 'billing',
    jsonb_build_object('type', 'factura', 'id', '9999999999999', 'name', 'Consumidor final')));
  if pg_temp.code(v_r) <> 'invalid_billing_id' then raise exception '13 nueves como RUC: %', v_r; end if;
  v_r := public.confirm_payment(jsonb_build_object('order_id', v_id, 'billing',
    jsonb_build_object('type', 'factura', 'id', '9999999999', 'name', 'Consumidor final')));
  if pg_temp.code(v_r) <> 'invalid_billing_id' then raise exception '10 nueves como cédula: %', v_r; end if;
  if (select payment_status from public.orders where id = v_id) <> 'pendiente' then
    raise exception 'un rechazo dejó el pedido cobrado';
  end if;
  v_r := public.confirm_payment(jsonb_build_object('order_id', v_id, 'from', 'pendiente', 'billing',
    jsonb_build_object('type', 'factura', 'id', '1790000000001', 'name', 'Empresa CI', 'email', 'CI@Ejemplo.test')));
  if pg_temp.code(v_r) <> 'ok' or v_r->>'number' !~ '^[0-9]{3}-[0-9]{3}-[0-9]{9}$' then
    raise exception 'con datos, sin el número de la factura: %', v_r;
  end if;
  select billing_type::text || '/' || billing_email || '/' || payment_status::text into v_state
    from public.orders where id = v_id;
  if v_state <> 'factura/ci@ejemplo.test/pagada' then raise exception 'quedó %', v_state; end if;
  if (select buyer_id_type from public.electronic_invoices where order_id = v_id and doc_type = '01') <> '04' then
    raise exception 'la factura no salió con el RUC';
  end if;
  if pg_temp.code(public.confirm_payment(jsonb_build_object('order_id', v_id))) <> 'invalid_state' then
    raise exception 'cobró dos veces';
  end if;
  raise notice '2) el tope de consumidor final: OK';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) Revertir un cobro, en dos pasos desde P4c (F-30): request_revert y
--    decide_refund. revert_payment queda como aviso.
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_owner   uuid := pg_temp.mk('admin');
  v_cashier uuid := pg_temp.mk('personal');
  v_branch  uuid := public.default_branch_id();
  v_r       jsonb;
  v_q       jsonb;
  v_id      uuid;
  v_s       uuid;
  v_cs      uuid;
  v_ev      record;
  v_audit   jsonb;
begin
  -- El emisor listo para la parte con factura; el módulo, apagado hasta ahí.
  perform pg_temp.billing_ready(50);
  insert into public.staff_roles (user_id, role_id, branch_id)
  select v_cashier, id, v_branch from public.roles
   where system_key = 'cashier' and tenant_id = public.current_tenant_id();
  update public.module_switches set enabled = false
   where key in ('module_facturacion', 'module_caja') and tenant_id = public.current_tenant_id();

  perform pg_temp.claims(v_owner);
  v_r := public.create_order(jsonb_build_object('customer_name', 'CI revertir', 'order_type', 'para_llevar',
    'payment_method', 'efectivo'), jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', 1)));
  v_id := (v_r->>'order_id')::uuid;
  -- El cajero cobra (y queda quién).
  perform pg_temp.claims(v_cashier);
  if pg_temp.code(public.confirm_payment(jsonb_build_object('order_id', v_id))) <> 'ok'
     or (select paid_by from public.orders where id = v_id) <> v_cashier then
    raise exception 'el cajero no cobró';
  end if;
  -- revert_payment ya no revierte de un paso.
  if pg_temp.code(public.revert_payment(jsonb_build_object('order_id', v_id, 'reason_code', 'marked_by_mistake')))
       <> 'revert_request_required' then
    raise exception 'revert_payment todavía revierte de un paso';
  end if;
  -- El motivo se revisa al pedir: fuera de la lista, de otra acción, «Otro» sin nota.
  if pg_temp.code(public.request_revert(jsonb_build_object('order_id', v_id, 'reason_code', 'no_existe'))) <> 'invalid_input'
     or pg_temp.code(public.request_revert(jsonb_build_object('order_id', v_id, 'reason_code', 'customer_request'))) <> 'invalid_input'
     or pg_temp.code(public.request_revert(jsonb_build_object('order_id', v_id, 'reason_code', 'other', 'note', 'x'))) <> 'invalid_input' then
    raise exception 'un motivo fuera de la lista pasó';
  end if;
  -- El cajero pide; no decide lo que pidió.
  v_q := public.request_revert(jsonb_build_object('order_id', v_id, 'reason_code', 'other',
    'note', 'Se cobró la mesa equivocada'));
  if pg_temp.code(v_q) <> 'ok' then raise exception 'el cajero no pudo pedir: %', v_q; end if;
  v_cs := pg_temp.sess(v_cashier);
  perform pg_temp.claims(v_cashier, pg_temp.pwd(0), v_cs);
  if pg_temp.code(public.decide_refund(jsonb_build_object('request_id', v_q->>'request_id', 'approve', true))) <> 'forbidden' then
    raise exception 'el cajero autorizó lo que pidió';
  end if;
  -- El dueño también da su contraseña: sin ella o vieja, no.
  perform pg_temp.claims(v_owner);
  if pg_temp.code(public.decide_refund(jsonb_build_object('request_id', v_q->>'request_id', 'approve', true))) <> 'password_required' then
    raise exception 'el dueño autorizó sin contraseña';
  end if;
  v_s := pg_temp.sess(v_owner);
  perform pg_temp.claims(v_owner, pg_temp.pwd(360), v_s);
  if pg_temp.code(public.decide_refund(jsonb_build_object('request_id', v_q->>'request_id', 'approve', true))) <> 'password_required' then
    raise exception 'una contraseña de 6 minutos autorizó';
  end if;
  perform pg_temp.claims(v_owner, pg_temp.pwd(0), v_s);
  v_r := public.decide_refund(jsonb_build_object('request_id', v_q->>'request_id', 'approve', true));
  if pg_temp.code(v_r) <> 'ok' then raise exception 'con contraseña: %', v_r; end if;
  select * into v_ev from public.order_events where order_id = v_id and event = 'pago' order by id desc limit 1;
  if v_ev.reason_code is distinct from 'other' or v_ev.note is distinct from 'Se cobró la mesa equivocada'
     or v_ev.actor is distinct from v_owner or v_ev.to_payment <> 'pendiente' then
    raise exception 'el evento quedó %', row_to_json(v_ev);
  end if;
  -- Quien pidió, ahora con la sesión de la caja (ya no un dato del navegador).
  select detail into v_audit from public.audit_log
   where action = 'orders.payment_reverted' and target_id = v_id::text;
  if v_audit->>'requested_by' is distinct from v_cashier::text or v_audit->>'reason_code' <> 'other' then
    raise exception 'la bitácora quedó %', v_audit;
  end if;
  if (select payment_status::text || coalesce(paid_by::text, '-') from public.orders where id = v_id) <> 'pendiente-' then
    raise exception 'no quedó pendiente y sin quién cobró';
  end if;
  if pg_temp.code(public.request_revert(jsonb_build_object('order_id', v_id, 'reason_code', 'marked_by_mistake'))) <> 'invalid_state' then
    raise exception 'se pidió revertir dos veces';
  end if;

  -- Con factura (la del cobro, con el emisor de billing_ready), has_invoice con el número.
  update public.module_switches set enabled = true
   where key = 'module_facturacion' and tenant_id = public.current_tenant_id();
  perform pg_temp.claims(v_owner);
  v_r := public.confirm_payment(jsonb_build_object('order_id', v_id));
  if v_r->>'number' is null then raise exception 'sin factura para probar has_invoice: %', v_r; end if;
  v_q := public.request_revert(jsonb_build_object('order_id', v_id, 'reason_code', 'marked_by_mistake'));
  if pg_temp.code(v_q) <> 'has_invoice' or position((v_r->>'number') in (v_q->>'message')) = 0 then
    raise exception 'revertir con factura: %', v_q;
  end if;

  -- Caja encendida: el efectivo del personal sin turno → cash_session_required.
  update public.module_switches set enabled = false
   where key = 'module_facturacion' and tenant_id = public.current_tenant_id();
  update public.module_switches set enabled = true
   where key = 'module_caja' and tenant_id = public.current_tenant_id();
  perform pg_temp.claims(v_owner);
  v_r := public.create_order(jsonb_build_object('customer_name', 'CI sin turno', 'order_type', 'para_llevar',
    'payment_method', 'efectivo'), jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', 1)));
  perform pg_temp.claims(v_cashier);
  if pg_temp.code(public.confirm_payment(jsonb_build_object('order_id', (v_r->>'order_id')::uuid))) <> 'cash_session_required' then
    raise exception 'cobró en efectivo sin turno';
  end if;
  raise notice '3) revertir un cobro en dos pasos: OK';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) El guardián del PATCH y el INSERT por la API
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_owner     uuid := pg_temp.mk('admin');
  v_cashier   uuid := pg_temp.mk('personal');
  v_branch    uuid := public.default_branch_id();
  -- Las marcas se arman antes de cambiar de rol: authenticated no llama a
  -- las funciones temporales de la sesión.
  v_ref_new   uuid := pg_temp.demo_ref();
  v_ref_other uuid := pg_temp.demo_ref();
  v_ref_ins   uuid := pg_temp.demo_ref();
  v_id        uuid;
  v_billed    uuid;
  v_demo      uuid;
  v_demo_paid uuid;
begin
  perform pg_temp.billing_ready(50);
  insert into public.staff_roles (user_id, role_id, branch_id)
  select v_cashier, id, v_branch from public.roles
   where system_key = 'cashier' and tenant_id = public.current_tenant_id();
  update public.module_switches set enabled = false
   where key = 'module_caja' and tenant_id = public.current_tenant_id();
  perform pg_temp.claims(v_owner);
  v_id := (public.create_order(jsonb_build_object('customer_name', 'CI guardián', 'order_type', 'para_llevar',
    'payment_method', 'efectivo'), jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', 1)))->>'order_id')::uuid;
  v_billed := (public.create_order(jsonb_build_object('customer_name', 'CI facturado', 'order_type', 'para_llevar',
    'payment_method', 'efectivo'), jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', 1)))->>'order_id')::uuid;
  if (public.confirm_payment(jsonb_build_object('order_id', v_billed)))->>'number' is null then
    raise exception 'sin factura para el guardián';
  end if;
  v_demo := (public.create_order(jsonb_build_object('customer_name', 'CI semilla', 'order_type', 'para_llevar',
    'payment_method', 'efectivo', 'client_ref', pg_temp.demo_ref()),
    jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', 1)))->>'order_id')::uuid;
  -- Un pedido de la semilla cobrado con «Cobrar»: se facturó (revisión de P2, P2-01).
  v_demo_paid := (public.create_order(jsonb_build_object('customer_name', 'CI semilla cobrada', 'order_type', 'para_llevar',
    'payment_method', 'efectivo', 'client_ref', pg_temp.demo_ref()),
    jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', 1)))->>'order_id')::uuid;
  if (public.confirm_payment(jsonb_build_object('order_id', v_demo_paid)))->>'number' is null then
    raise exception 'la semilla cobrada con «Cobrar» no se facturó';
  end if;

  set local role authenticated;
  -- El dueño: ni cobrar ni revertir ni devolver por PATCH.
  begin
    update public.orders set payment_status = 'pagada' where id = v_id;
    raise exception 'GUARDIAN: el dueño cobró por PATCH';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.orders set payment_status = 'pendiente' where id = v_billed;
    raise exception 'GUARDIAN: el dueño revirtió por PATCH';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.orders set payment_status = 'reembolsada' where id = v_billed;
    raise exception 'GUARDIAN: el dueño devolvió por PATCH';
  exception when insufficient_privilege then null;
  end;
  -- La forma de pago de un pedido facturado no cambia; desde D51
  -- (20261029110000) por la API tampoco la de uno sin factura: se elige al
  -- cobrar. Las dos las frena el privilegio por columna.
  begin
    update public.orders set payment_method = 'transferencia' where id = v_billed;
    raise exception 'GUARDIAN: cambió la forma de pago de un pedido facturado';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.orders set payment_method = 'tarjeta' where id = v_id;
    raise exception 'GUARDIAN: cambió por PATCH la forma de pago de un pedido sin factura (D51)';
  exception when insufficient_privilege then null;
  end;
  -- La cocina sigue por PATCH (y cancelar, hasta la pieza P4).
  update public.orders set status = 'preparando' where id = v_id;
  -- client_ref no cambia por la API (P2-01): ni ponerle la marca de la semilla
  -- a un pedido real (facturado o no), ni quitársela o cambiarla a uno de la
  -- semilla. Desde F-18 no queda exención que falsificar, pero client_ref
  -- sigue siendo la clave de idempotencia (DR42).
  begin
    update public.orders set client_ref = v_ref_new where id = v_billed;
    raise exception 'GUARDIAN: el dueño le puso la marca de la semilla a un pedido facturado';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.orders set client_ref = v_ref_new, payment_status = 'pendiente',
           created_at = created_at + interval '1 millisecond'
     where id = v_billed;
    raise exception 'GUARDIAN: la marca puesta en el mismo PATCH eximió una reversión';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.orders set client_ref = v_ref_other where id = v_id;
    raise exception 'GUARDIAN: el dueño le puso la marca de la semilla a un pedido sin factura';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.orders set client_ref = v_ref_other where id = v_demo;
    raise exception 'GUARDIAN: cambió la marca de un pedido de la semilla';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.orders set client_ref = null where id = v_demo;
    raise exception 'GUARDIAN: le quitó la marca a un pedido de la semilla';
  exception when insufficient_privilege then null;
  end;
  -- La semilla con factura (cobrada con «Cobrar») tampoco: ni revertir ni
  -- cambiar el cobro con la fecha (P2-01, invariante 10; desde F-18 ninguna
  -- queda exenta).
  begin
    update public.orders set payment_status = 'pendiente', created_at = now() - interval '7 days'
     where id = v_demo_paid;
    raise exception 'GUARDIAN: la exención de la semilla revirtió un pedido facturado';
  exception when insufficient_privilege then null;
  end;
  -- La semilla de demostración sin factura: la marca sola no exime (la manda
  -- el navegador) y, desde F-18 (docs/41: «quitar de la base la exención de
  -- la semilla R37 y retirar su sembrador; B5 (demo:operacion) la
  -- reemplaza»), tampoco el dueño con la fecha real en el mismo cambio.
  begin
    update public.orders set payment_status = 'pagada', status = 'entregado' where id = v_demo;
    raise exception 'GUARDIAN: la marca de la semilla sola eximió del guardián';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.orders set payment_status = 'pagada', status = 'entregado',
           created_at = now() - interval '7 days'
     where id = v_demo;
    raise exception 'GUARDIAN: la marca de la semilla con la fecha nueva eximió del guardián (F-18)';
  exception when insufficient_privilege then null;
  end;
  -- Nadie inserta pedidos ni sus platos por la API, tampoco el dueño (P2-02):
  -- un pedido ya cobrado por REST se saltaría create_order y confirm_payment.
  begin
    insert into public.orders (customer_name, order_type, status, payment_status, payment_method,
                               subtotal, total, client_ref)
    values ('CI insert directo', 'para_llevar', 'entregado', 'pagada', 'efectivo', 500, 500, v_ref_ins);
    raise exception 'GUARDIAN: el dueño insertó un pedido por la API';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into public.order_items (order_id, name, quantity, unit_price, subtotal)
    values (v_id, 'CI plato directo', 1, 1, 1);
    raise exception 'GUARDIAN: el dueño insertó un plato por la API';
  exception when insufficient_privilege then null;
  end;
  reset role;
  -- F-18: la semilla sin factura sigue pendiente (el PATCH con la fecha ya
  -- no pasa).
  if (select status::text || '/' || payment_method::text from public.orders where id = v_id) <> 'preparando/efectivo'
     or (select payment_status from public.orders where id = v_demo) <> 'pendiente'
     or (select payment_status from public.orders where id = v_demo_paid) <> 'pagada'
     or (select payment_status from public.orders where id = v_billed) <> 'pagada' then
    raise exception 'la cocina, la forma de pago sin factura (D51: no cambia), la semilla o los facturados no quedaron como debían';
  end if;

  -- El cajero: tampoco, ni en la semilla, y tampoco inserta.
  perform pg_temp.claims(v_cashier);
  set local role authenticated;
  begin
    update public.orders set payment_status = 'pagada' where id = v_id;
    raise exception 'GUARDIAN: el cajero cobró por PATCH';
  exception when insufficient_privilege then null;
  end;
  -- F-18: la semilla sin factura ya no queda cobrada (arriba), así que el
  -- cajero prueba con la cobrada con «Cobrar»: tampoco la revierte por PATCH.
  begin
    update public.orders set payment_status = 'pendiente' where id = v_demo_paid;
    raise exception 'GUARDIAN: el cajero cambió la semilla';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into public.orders (customer_name, order_type, total) values ('CI insert del cajero', 'para_llevar', 1);
    raise exception 'GUARDIAN: el cajero insertó un pedido por la API';
  exception when insufficient_privilege then null;
  end;
  reset role;
  raise notice '4) el guardián del PATCH y el INSERT por la API: OK';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 5) El importe de la factura y el tope de la sucursal del pedido
--    (revisión de P2, P2-06 y P2-07)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_owner   uuid := pg_temp.mk('admin');
  v_main    uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_r       jsonb;
  v_id      uuid;
  v_amount  numeric;
  v_total   numeric;
  v_base    numeric;
  v_entity2 uuid;
  v_branch2 uuid;
begin
  perform pg_temp.billing_ready(50);
  update public.module_switches set enabled = false
   where key = 'module_caja' and tenant_id = public.current_tenant_id();
  perform pg_temp.claims(v_owner);

  -- El borde con el importe de la factura, no con el total del pedido (pueden
  -- diferir en los centavos del IVA por línea).
  v_r := public.create_order(jsonb_build_object('customer_name', 'CI borde', 'order_type', 'para_llevar',
    'payment_method', 'tarjeta'), jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', 1)));
  v_id := (v_r->>'order_id')::uuid;
  v_amount := public.sri_order_invoice_amount(v_id);
  update public.sri_issuer_settings set final_consumer_cap = v_amount - 0.01 where legal_entity_id = v_main;
  v_r := public.confirm_payment(jsonb_build_object('order_id', v_id));
  if pg_temp.code(v_r) <> 'billing_required' or (v_r->>'cap')::numeric <> v_amount - 0.01 then
    raise exception 'un centavo por encima: %', v_r;
  end if;
  update public.sri_issuer_settings set final_consumer_cap = v_amount where legal_entity_id = v_main;
  v_r := public.confirm_payment(jsonb_build_object('order_id', v_id));
  if pg_temp.code(v_r) <> 'ok'
     or (select buyer_id_type from public.electronic_invoices where order_id = v_id and doc_type = '01') <> '07'
     or (select total from public.electronic_invoices where order_id = v_id and doc_type = '01') is distinct from v_amount then
    raise exception 'igual al tope (%): %', v_amount, v_r;
  end if;

  -- El recargo de servicio cuenta (P2-06): con el 10 % y el tope igual a lo
  -- de los platos, la factura pasa del tope y el cobro pide los datos en el
  -- acto (antes pasaba a consumidor final y la venta quedaba sin
  -- comprobante); al crear el pedido ya cobrado, también. Desde F-136 el
  -- servicio va en el pedido y solo en el local, así que el pedido es en
  -- mesa y la factura es su total (F-224: el bloque seguía con la regla de
  -- antes, un pedido para llevar con la factura por encima del total).
  update public.sri_issuer_settings set service_charge_pct = 10 where legal_entity_id = v_main;
  v_r := public.create_order(jsonb_build_object('customer_name', 'CI servicio', 'order_type', 'restaurante',
    'payment_method', 'tarjeta'), jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', 1)));
  v_id := (v_r->>'order_id')::uuid;
  select total, total - service_charge into v_total, v_base from public.orders where id = v_id;
  update public.sri_issuer_settings set final_consumer_cap = v_base where legal_entity_id = v_main;
  v_amount := public.sri_order_invoice_amount(v_id);
  if v_amount <> v_total or v_amount <= v_base then
    raise exception 'con el 10 %% de servicio en mesa la factura (%) debía ser el total (%) y pasar de lo de los platos (%)',
      v_amount, v_total, v_base;
  end if;
  if pg_temp.code(public.confirm_payment(jsonb_build_object('order_id', v_id))) <> 'billing_required' then
    raise exception 'con el 10 %% de servicio el cobro pasó a consumidor final';
  end if;
  v_r := public.create_order(jsonb_build_object('customer_name', 'CI servicio cobrado', 'order_type', 'restaurante',
    'payment_method', 'tarjeta', 'status', 'entregado', 'payment_status', 'pagada'),
    jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', 1)));
  if pg_temp.code(v_r) <> 'billing_required' then
    raise exception 'con el 10 %% de servicio create_order cobrado pasó a consumidor final: %', v_r;
  end if;
  v_r := public.confirm_payment(jsonb_build_object('order_id', v_id, 'billing',
    jsonb_build_object('type', 'factura', 'id', '1790000000001', 'name', 'Empresa CI')));
  if pg_temp.code(v_r) <> 'ok' or (select total from public.electronic_invoices
                                     where order_id = v_id and doc_type = '01') is distinct from v_amount then
    raise exception 'con los datos, la factura no sumó lo calculado (%): %', v_amount, v_r;
  end if;

  -- La cuenta es la de prepare_invoice: varias líneas, una con cantidad, y la
  -- tarifa de envío (con el tope alto para que salga a consumidor final).
  -- Desde F-136 el domicilio no lleva servicio: la propina de su factura es 0.
  update public.sri_issuer_settings set final_consumer_cap = 10000 where legal_entity_id = v_main;
  v_r := public.create_order(jsonb_build_object('customer_name', 'CI envío', 'order_type', 'domicilio',
    'payment_method', 'transferencia', 'address', 'Calle de la CI 1', 'delivery_fee', 2.5),
    jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', 3),
                      jsonb_build_object('menu_item_id', pg_temp.dish2(), 'quantity', 1)));
  v_id := (v_r->>'order_id')::uuid;
  v_amount := public.sri_order_invoice_amount(v_id);
  v_r := public.confirm_payment(jsonb_build_object('order_id', v_id));
  if pg_temp.code(v_r) <> 'ok'
     or (select total from public.electronic_invoices where order_id = v_id and doc_type = '01') is distinct from v_amount
     or (select tip from public.electronic_invoices where order_id = v_id and doc_type = '01') <> 0 then
    raise exception 'sri_order_invoice_amount (%) no es el total de la factura del domicilio: %', v_amount,
      (select row_to_json(i) from public.electronic_invoices i where order_id = v_id and doc_type = '01');
  end if;
  -- En mesa, con varias líneas, la factura lleva el servicio del pedido como
  -- propina y su total sigue siendo el que se comparó con el tope.
  v_r := public.create_order(jsonb_build_object('customer_name', 'CI mesa', 'order_type', 'restaurante',
    'payment_method', 'tarjeta'),
    jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', 3),
                      jsonb_build_object('menu_item_id', pg_temp.dish2(), 'quantity', 1)));
  v_id := (v_r->>'order_id')::uuid;
  v_amount := public.sri_order_invoice_amount(v_id);
  v_r := public.confirm_payment(jsonb_build_object('order_id', v_id));
  if pg_temp.code(v_r) <> 'ok'
     or (select total from public.electronic_invoices where order_id = v_id and doc_type = '01') is distinct from v_amount
     or (select tip from public.electronic_invoices where order_id = v_id and doc_type = '01')
        is distinct from (select service_charge from public.orders where id = v_id)
     or (select tip from public.electronic_invoices where order_id = v_id and doc_type = '01') <= 0 then
    raise exception 'en mesa, la factura no es el total con el servicio como propina (%): %', v_amount,
      (select row_to_json(i) from public.electronic_invoices i where order_id = v_id and doc_type = '01');
  end if;

  -- El tope de la sucursal del pedido (P2-07): otra entidad legal con tope
  -- 10 USD más alto que la venta; la principal, con 50.
  update public.sri_issuer_settings set final_consumer_cap = 50, service_charge_pct = 0
   where legal_entity_id = v_main;
  insert into public.legal_entities (legal_name) values ('CI P2-07 entidad') returning id into v_entity2;
  insert into public.branches (legal_entity_id, name, address, city)
  values (v_entity2, 'CI P2-07 sucursal', 'Calle 2', 'Quito') returning id into v_branch2;
  v_r := public.create_order(jsonb_build_object('customer_name', 'CI otra sucursal', 'order_type', 'para_llevar',
    'payment_method', 'tarjeta', 'branch_id', v_branch2),
    jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', pg_temp.units_over(50))));
  v_id := (v_r->>'order_id')::uuid;
  if (select branch_id from public.orders where id = v_id) is distinct from v_branch2 then
    raise exception 'el pedido no quedó en la otra sucursal: %', v_r;
  end if;
  v_amount := public.sri_order_invoice_amount(v_id);
  insert into public.sri_issuer_settings (legal_entity_id, head_office_address, environment, final_consumer_cap)
  values (v_entity2, 'CI P2-07', 1, v_amount + 10);
  v_r := public.get_charge_rule(v_id);
  if pg_temp.code(v_r) <> 'ok' or (v_r->>'final_consumer_cap')::numeric <> v_amount + 10
     or (v_r->>'invoice_amount')::numeric <> v_amount or v_r->>'buyer_required' <> 'false'
     or v_r->>'invoicing_on' <> 'true' then
    raise exception 'get_charge_rule en la otra sucursal: %', v_r;
  end if;
  if (public.get_payment_options()->>'final_consumer_cap')::numeric <> 50 then
    raise exception 'get_payment_options dejó de dar el tope de la principal';
  end if;
  if pg_temp.code(public.confirm_payment(jsonb_build_object('order_id', v_id))) <> 'ok' then
    raise exception 'el cuadro y la base no coinciden: la otra sucursal no cobró a consumidor final';
  end if;
  -- En la principal, la misma venta sí pide los datos; un cliente no consulta
  -- el tope de ningún pedido.
  v_r := public.create_order(jsonb_build_object('customer_name', 'CI principal', 'order_type', 'para_llevar',
    'payment_method', 'tarjeta'),
    jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', pg_temp.units_over(51))));
  v_r := public.get_charge_rule((v_r->>'order_id')::uuid);
  if v_r->>'buyer_required' <> 'true' or (v_r->>'final_consumer_cap')::numeric <> 50 then
    raise exception 'get_charge_rule en la principal: %', v_r;
  end if;
  perform pg_temp.claims(pg_temp.mk('cliente'));
  if pg_temp.code(public.get_charge_rule(v_id)) <> 'forbidden' then
    raise exception 'un cliente leyó el tope de un pedido';
  end if;
  raise notice '5) el importe de la factura y el tope de la sucursal: OK';
end $$;
rollback;
