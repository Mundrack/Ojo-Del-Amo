-- =====================================================================
-- F-18 · La semilla R37 sale de la base (migración 20261028017000;
-- docs/41 F-18, docs/03 «El guardián del PATCH») · pruebas como postgres
-- (CI y npm run ci:local). Cada bloque va en una transacción que se
-- deshace.
--
-- La marca de la semilla R37 (client_ref de300000-d3a0-4000-8000-…) la
-- manda el navegador; con ella y la fecha nueva en el mismo cambio, el
-- dueño se saltaba el guardián del PATCH, la factura automática y el tope
-- de consumidor final. La decisión de F-18: «quitar de la base la exención
-- de la semilla R37 y retirar su sembrador; B5 (demo:operacion) la
-- reemplaza».
--
-- 1) Un invitado crea pedidos con la marca. El dueño, con la fecha nueva en
--    el mismo PATCH, no cobra, no revierte, no reactiva un pedido anulado,
--    devuelto, juntado con otra cuenta o cancelado hace más de 30 minutos,
--    no cancela sin motivo, no escribe la cancelación a mano, no vuelve la
--    cocina atrás, no marca «No retirado» ni cambia la forma de pago de uno
--    cobrado: 42501 con el mensaje de cada regla (no un permiso que falte).
--    La cocina por PATCH sigue. Desde D51 (migración 20261029110000) por la
--    API solo se cambia el estado: con la fecha nueva, o con otra columna
--    que el estado, lo frena el privilegio por columna (42501 «permission
--    denied for table orders») antes que el guardián; sin la fecha, lo que
--    solo cambia el estado cae por su regla, con su mensaje.
-- 2) Con Facturación encendida: el pedido web con la marca, cobrado con
--    «Cobrar», se factura en el punto de emisión de la caja «Web» y no deja
--    venta sin comprobante; el que el dueño crea ya cobrado con la marca
--    también se factura y, por encima del tope, recibe billing_required.
-- 3) En producción (ambiente 2) con Facturación apagada, el pedido con la
--    marca que el dueño crea ya cobrado queda en «Ventas sin comprobante»
--    (module_disabled).
-- 4) El catálogo: las tres funciones de la semilla ya no existen y ninguna
--    función (salvo las temporales de una sesión), policy, vista, valor por
--    defecto, restricción, índice, regla, disparador o tarea de pg_cron
--    nombra la marca ni esas funciones.
--
-- Sin la migración falla en 1 (el PATCH con la fecha pasa), 2 (el pedido
-- del dueño no se factura y pasa el tope), 3 (no queda fila) y 4.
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

-- Claims de una sesión del panel (aal2 por si la base exige MFA al dueño).
create or replace function pg_temp.claims(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    jsonb_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
$$;
-- Una cuenta de dueño (perfil admin).
create or replace function pg_temp.mk_owner() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'f18-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- El código de error de una respuesta (o 'ok').
create or replace function pg_temp.code(p jsonb) returns text language sql as $$
  select case when p->>'ok' = 'true' then 'ok' else coalesce(p->>'error', 'sin_error') end;
$$;
-- Un plato activo con precio y sin receta (no depende del stock). Si la base
-- no tiene ninguno, uno de prueba dentro de la transacción, que se deshace.
create or replace function pg_temp.dish() returns uuid language plpgsql as $$
declare v_id uuid;
begin
  select m.id into v_id from public.menu_items m
   where m.is_active and m.price > 0
     and not exists (select 1 from public.recipes r where r.menu_item_id = m.id)
   order by m.price desc, m.id limit 1;
  if v_id is null then
    insert into public.menu_items (name, category, price, is_active)
    values ('PRUEBA plato F-18 sin receta', (select category from public.menu_items where is_active order by id limit 1),
            9.00, true)
    returning id into v_id;
  end if;
  return v_id;
end $$;
-- Cuántas unidades del plato pasan de p_amount USD (la base mide el importe
-- de la factura, que puede diferir del total en un centavo por línea).
create or replace function pg_temp.units_over(p_amount numeric) returns int language plpgsql as $$
declare v_dish uuid := pg_temp.dish();
begin
  -- En su propia sentencia: si dish() acaba de crear el plato de prueba, la
  -- consulta de abajo ya lo ve.
  return (select (floor(p_amount / price) + 1)::int from public.menu_items where id = v_dish);
end $$;
-- La marca de la semilla R37 con un final al azar.
create or replace function pg_temp.demo_ref() returns uuid language sql as $$
  select ('de300000-d3a0-4000-8000-' || substr(md5(clock_timestamp()::text || random()::text), 1, 12))::uuid;
$$;
-- El emisor de la sucursal principal en un ambiente (1 o 2), con el módulo
-- como se pida, el tope de consumidor final, sin recargo de servicio y la
-- caja sin turnos (el efectivo no pide turno abierto). Como pg_temp.issuer
-- de verificar-facturacion-apagada.sql: el corredor de ci:local pasa cada
-- archivo a psql por la entrada estándar, donde \ir no encuentra otro.
create or replace function pg_temp.issuer(p_env smallint, p_module boolean, p_cap numeric default 50)
returns void language plpgsql as $$
declare v_entity uuid := (select legal_entity_id from public.branches where is_default limit 1);
begin
  insert into public.module_switches (key, enabled) values ('module_facturacion', p_module)
  on conflict (tenant_id, key) do update set enabled = p_module;
  update public.module_switches set enabled = false
   where key = 'module_caja' and tenant_id = public.current_tenant_id();
  update public.legal_entities set ruc = '1790000000001' where id = v_entity;
  insert into public.sri_issuer_settings (legal_entity_id, head_office_address, environment, final_consumer_cap)
  values (v_entity, 'Prueba de la CI', p_env, p_cap)
  on conflict (legal_entity_id) do update
    set head_office_address = excluded.head_office_address, environment = p_env,
        final_consumer_cap = p_cap, tourism_registry = false, service_charge_pct = 0;
end $$;
-- El establecimiento de la sucursal principal y los puntos de emisión de su
-- caja principal y de su caja «Web» en el ambiente dado: prepare_invoice
-- factura un pedido del canal web en la caja «Web» (si la sucursal no tiene
-- una, se crea una de prueba). Devuelve el punto de la caja «Web».
create or replace function pg_temp.points(p_env smallint) returns uuid language plpgsql as $$
declare
  v_branch uuid := (select id from public.branches where is_default limit 1);
  v_pos    uuid := (select id from public.cash_registers
                     where branch_id = (select id from public.branches where is_default limit 1)
                       and kind = 'pos' and active order by created_at limit 1);
  v_web    uuid := (select id from public.cash_registers
                     where branch_id = (select id from public.branches where is_default limit 1)
                       and kind = 'web' limit 1);
  v_estab  uuid;
begin
  if v_web is null then
    insert into public.cash_registers (branch_id, name, kind) values (v_branch, 'PRUEBA F-18 web', 'web')
    returning id into v_web;
  end if;
  insert into public.sri_establishments (branch_id, code, address)
  values (v_branch, '001', 'Prueba de la CI')
  on conflict (branch_id) do update set address = excluded.address
  returning id into v_estab;
  insert into public.sri_emission_points (establishment_id, cash_register_id, code, environment, doc_type)
  values (v_estab, v_pos, '931', p_env, '01'), (v_estab, v_web, '932', p_env, '01')
  on conflict (cash_register_id, environment, doc_type) do nothing;
  return (select id from public.sri_emission_points
           where cash_register_id = v_web and environment = p_env and doc_type = '01');
end $$;

-- ---------------------------------------------------------------------
-- 1) El guardián del PATCH: la marca con la fecha nueva no exime al dueño
-- ---------------------------------------------------------------------
begin;
select pg_temp.open_all_day();
do $$
declare
  c_orders  constant int := 8;
  v_owner   uuid := pg_temp.mk_owner();
  v_consent text := (select value #>> '{}' from public.app_settings where key = 'privacy_version');
  v_dish    uuid := pg_temp.dish();
  -- Las marcas se arman antes de cambiar de rol: anon y authenticated no
  -- llaman a las funciones temporales de la sesión.
  v_refs    uuid[] := array(select pg_temp.demo_ref() from generate_series(1, c_orders));
  v_ids     uuid[] := '{}';
  v_r       jsonb;
  v_new     uuid;
  v_paid    uuid;
  v_kitchen uuid;
  v_done    uuid;
  v_void    uuid;
  v_refund  uuid;
  v_old     uuid;
  v_merged  uuid;
  v_case    record;
  v_msg     text;
  v_rows    bigint;
begin
  -- Facturación apagada en pruebas: los cobros no dejan factura, que es
  -- cuando la semilla quedaba exenta.
  perform pg_temp.issuer(1::smallint, false);
  -- Un invitado (anon, sin sesión) crea los pedidos con la marca, en la mesa
  -- y en efectivo, como los creaba la semilla web.
  for i in 1 .. c_orders loop
    perform set_config('request.jwt.claims', '', true);
    set local role anon;
    v_r := public.create_order(jsonb_build_object('customer_name', 'PRUEBA F-18 invitado ' || i,
      'order_type', 'restaurante', 'payment_method', 'efectivo', 'client_ref', v_refs[i],
      'consent_version', v_consent),
      jsonb_build_array(jsonb_build_object('menu_item_id', v_dish, 'quantity', 1)));
    reset role;
    if pg_temp.code(v_r) <> 'ok' then
      raise exception 'PREPARACIÓN §1: el invitado no creó el pedido %: %', i, v_r;
    end if;
    v_ids := v_ids || (v_r->>'order_id')::uuid;
  end loop;
  v_new := v_ids[1];
  v_paid := v_ids[2];
  v_kitchen := v_ids[3];
  v_done := v_ids[4];
  v_void := v_ids[5];
  v_refund := v_ids[6];
  v_old := v_ids[7];
  v_merged := v_ids[8];

  -- El dueño cobra dos con «Cobrar» (confirm_payment).
  perform pg_temp.claims(v_owner);
  if pg_temp.code(public.confirm_payment(jsonb_build_object('order_id', v_paid))) <> 'ok'
     or pg_temp.code(public.confirm_payment(jsonb_build_object('order_id', v_refund))) <> 'ok' then
    raise exception 'PREPARACIÓN §1: el dueño no cobró con «Cobrar»';
  end if;
  -- La cocina por PATCH sigue (el control): el dueño empieza uno.
  set local role authenticated;
  update public.orders set status = 'preparando' where id = v_kitchen;
  reset role;
  if (select status::text from public.orders where id = v_kitchen) <> 'preparando' then
    raise exception 'FALLA §1: la cocina por PATCH dejó de andar';
  end if;
  -- Los demás estados, como postgres (el guardián solo mira a authenticated):
  -- entregado, anulado, devuelto, cancelado hace 31 minutos (con la sesión del
  -- dueño, orders_state_changed_at deja la hora que se le da) y juntado con
  -- otra cuenta.
  update public.orders set status = 'entregado' where id = v_done;
  update public.orders set status = 'cancelada', cancel_kind = 'void', cancel_reason_code = 'other',
         cancelled_by = v_owner
   where id = v_void;
  update public.orders set status = 'cancelada', cancel_kind = 'cancel', payment_status = 'reembolsada',
         cancelled_by = v_owner
   where id = v_refund;
  update public.orders set status = 'cancelada', cancel_kind = 'cancel', cancel_reason_code = 'customer_request',
         cancelled_by = v_owner, state_changed_at = now() - interval '31 minutes'
   where id = v_old;
  update public.orders set status = 'cancelada', cancel_kind = 'cancel', cancel_reason_code = 'account_merged',
         cancelled_by = v_owner
   where id = v_merged;

  -- Cada PATCH va con la fecha nueva (lo que pedía la exención) y sin ella.
  -- D51 (20261029110000): por la API solo se cambia `status`. Con la fecha,
  -- o con otra columna (`by_rule` false), lo frena el privilegio por
  -- columna antes que el guardián, que sigue como defensa en profundidad;
  -- sin la fecha, lo que solo cambia el estado (`by_rule`) cae por su regla:
  -- se mira el mensaje, no solo el 42501.
  set local role authenticated;
  for v_case in
    select * from (values
      ('cobrar sin «Cobrar» (pendiente → pagada)', v_new,
       'payment_status = ''pagada'', status = ''entregado''', 'El cobro se registra con «Cobrar»', false),
      ('revertir sin los dos pasos (pagada → pendiente)', v_paid,
       'payment_status = ''pendiente''', 'Revertir un cobro va en dos pasos', false),
      ('reactivar un pedido anulado', v_void,
       'status = ''nueva''', 'Un pedido anulado o con el dinero devuelto no se reactiva', true),
      ('reactivar un pedido con el dinero devuelto', v_refund,
       'status = ''nueva'', payment_status = ''pendiente''', 'Un pedido anulado o con el dinero devuelto no se reactiva', false),
      ('cancelar sin motivo', v_new,
       'status = ''cancelada''', 'Cancelar pide el motivo y la contraseña', true),
      ('escribir la cancelación a mano', v_new,
       format('cancel_kind = ''cancel'', cancel_reason_code = ''customer_request'', cancelled_by = %L', v_owner),
       'La cancelación solo la registra «Cancelar pedido».', false),
      ('reactivar una cuenta juntada con otra', v_merged,
       'status = ''nueva''', 'Esta cuenta se juntó con otra de la reserva', true),
      ('reactivar una cancelación de hace más de 30 minutos', v_old,
       'status = ''nueva''', 'Pasaron más de 30 minutos desde que se canceló', true),
      ('volver a «Nueva» lo que la cocina empezó', v_kitchen,
       'status = ''nueva''', 'Un pedido que la cocina ya empezó no vuelve a «Nueva».', true),
      ('volver a la cocina un pedido entregado', v_done,
       'status = ''preparando''', 'Volver un pedido a la cocina pide el motivo', true),
      ('marcar «No retirado» a mano', v_new,
       'not_picked_up_at = now()', '«No retirado» se marca con «Más» → «No lo retiraron».', false),
      ('cambiar la forma de pago de un pedido cobrado', v_paid,
       'payment_method = ''tarjeta''', 'Este pedido ya está cobrado: su forma de pago no cambia.', false)
    ) as t(label, target, patch, msg, by_rule)
  loop
    begin
      execute format('update public.orders set %s, created_at = created_at - interval ''1 day'' where id = $1',
                     v_case.patch)
        using v_case.target;
      get diagnostics v_rows = row_count;
      raise exception 'FALLA §1 (F-18): % pasó con la fecha nueva (% fila)', v_case.label, v_rows;
    exception when insufficient_privilege then
      get stacked diagnostics v_msg = message_text;
      if position('permission denied for table orders' in v_msg) = 0 then
        raise exception 'FALLA §1 (D51): % con la fecha nueva se rechazó por otra razón: %', v_case.label, v_msg;
      end if;
    end;
    begin
      execute format('update public.orders set %s where id = $1', v_case.patch)
        using v_case.target;
      get diagnostics v_rows = row_count;
      raise exception 'FALLA §1 (F-18): % pasó (% fila)', v_case.label, v_rows;
    exception when insufficient_privilege then
      get stacked diagnostics v_msg = message_text;
      if position(case when v_case.by_rule then v_case.msg else 'permission denied for table orders' end
                  in v_msg) = 0 then
        raise exception 'FALLA §1 (F-18, D51): % se rechazó por otra razón: %', v_case.label, v_msg;
      end if;
    end;
  end loop;
  reset role;

  if (select status::text || '/' || payment_status::text from public.orders where id = v_new) <> 'nueva/pendiente'
     or (select payment_status::text || '/' || payment_method::text from public.orders where id = v_paid) <> 'pagada/efectivo'
     or exists (select 1 from public.orders where id = any(v_ids) and created_at < now() - interval '1 hour') then
    raise exception 'FALLA §1 (F-18): un PATCH rechazado dejó cambios';
  end if;
  raise notice 'OK §1: con la marca, con la fecha nueva o sin ella, el dueño no se salta ninguna regla (la fecha y las demás columnas, el privilegio de D51; los cambios de estado, el guardián con su mensaje); la cocina por PATCH sigue';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) Con Facturación encendida, la marca se factura y no exime del tope
-- ---------------------------------------------------------------------
begin;
select pg_temp.open_all_day();
do $$
declare
  v_owner   uuid := pg_temp.mk_owner();
  v_consent text := (select value #>> '{}' from public.app_settings where key = 'privacy_version');
  v_dish    uuid := pg_temp.dish();
  v_ref     uuid := pg_temp.demo_ref();
  v_over    int := pg_temp.units_over(51);
  v_web     uuid;
  v_r       jsonb;
  v_id      uuid;
begin
  perform pg_temp.issuer(1::smallint, true, 50);
  v_web := pg_temp.points(1::smallint);

  -- a) El invitado crea un pedido con la marca (canal web) y el dueño lo
  --    cobra con «Cobrar»: factura de la caja «Web», sin venta sin
  --    comprobante.
  perform set_config('request.jwt.claims', '', true);
  set local role anon;
  v_r := public.create_order(jsonb_build_object('customer_name', 'PRUEBA F-18 web', 'order_type', 'restaurante',
    'payment_method', 'efectivo', 'client_ref', v_ref, 'consent_version', v_consent),
    jsonb_build_array(jsonb_build_object('menu_item_id', v_dish, 'quantity', 1)));
  reset role;
  v_id := (v_r->>'order_id')::uuid;
  if v_id is null or (select channel from public.orders where id = v_id) is distinct from 'web' then
    raise exception 'PREPARACIÓN §2a: el pedido web del invitado: %', v_r;
  end if;
  perform pg_temp.claims(v_owner);
  v_r := public.confirm_payment(jsonb_build_object('order_id', v_id));
  if pg_temp.code(v_r) <> 'ok' or v_r->>'number' is null
     or not exists (select 1 from public.electronic_invoices
                     where order_id = v_id and doc_type = '01' and emission_point_id = v_web)
     or exists (select 1 from public.uninvoiced_sales where order_id = v_id) then
    raise exception 'FALLA §2a: el pedido web con la marca, cobrado con «Cobrar», no se facturó en la caja «Web»: % / %',
      v_r, (select row_to_json(u) from public.uninvoiced_sales u where order_id = v_id);
  end if;

  -- b) El dueño crea con la marca un pedido ya cobrado (lo que hacía la
  --    semilla): desde F-18 se factura.
  v_r := public.create_order(jsonb_build_object('customer_name', 'PRUEBA F-18 dueño', 'order_type', 'para_llevar',
    'payment_method', 'efectivo', 'status', 'entregado', 'payment_status', 'pagada',
    'client_ref', pg_temp.demo_ref()),
    jsonb_build_array(jsonb_build_object('menu_item_id', v_dish, 'quantity', 1)));
  v_id := (v_r->>'order_id')::uuid;
  if v_id is null then raise exception 'PREPARACIÓN §2b: el pedido cobrado del dueño: %', v_r; end if;
  set constraints public.trg_orders_auto_invoice immediate;
  set constraints public.trg_orders_auto_invoice deferred;
  if not exists (select 1 from public.electronic_invoices where order_id = v_id and doc_type = '01')
     or exists (select 1 from public.uninvoiced_sales where order_id = v_id) then
    raise exception 'FALLA §2b (F-18): el pedido con la marca que el dueño creó ya cobrado no se facturó: %',
      (select row_to_json(u) from public.uninvoiced_sales u where order_id = v_id);
  end if;

  -- c) … y por encima del tope, billing_required, como cualquier venta del
  --    panel que llega cobrada.
  v_r := public.create_order(jsonb_build_object('customer_name', 'PRUEBA F-18 dueño sobre el tope',
    'order_type', 'para_llevar', 'payment_method', 'efectivo', 'status', 'entregado', 'payment_status', 'pagada',
    'client_ref', pg_temp.demo_ref()),
    jsonb_build_array(jsonb_build_object('menu_item_id', v_dish, 'quantity', v_over)));
  if pg_temp.code(v_r) <> 'billing_required' or v_r->>'message' !~ '^Esta venta pasa de 50 USD' then
    raise exception 'FALLA §2c (F-18): la marca eximió del tope de consumidor final al dueño: %', v_r;
  end if;
  raise notice 'OK §2: la marca se factura (caja «Web» con «Cobrar»; el dueño al crear ya cobrado) y no exime del tope';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) Producción con Facturación apagada: la venta queda a la vista
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  v_r     jsonb;
  v_id    uuid;
begin
  perform pg_temp.issuer(2::smallint, false);
  perform pg_temp.claims(v_owner);
  v_r := public.create_order(jsonb_build_object('customer_name', 'PRUEBA F-18 producción', 'order_type', 'para_llevar',
    'payment_method', 'efectivo', 'status', 'entregado', 'payment_status', 'pagada',
    'client_ref', pg_temp.demo_ref()),
    jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', 1)));
  v_id := (v_r->>'order_id')::uuid;
  if v_id is null then raise exception 'PREPARACIÓN §3: el pedido cobrado del dueño: %', v_r; end if;
  set constraints all immediate;
  if not exists (select 1 from public.uninvoiced_sales where order_id = v_id and error = 'module_disabled')
     or exists (select 1 from public.electronic_invoices where order_id = v_id) then
    raise exception 'FALLA §3 (F-18): en producción con Facturación apagada, el pedido con la marca debía quedar en «Ventas sin comprobante»: %',
      (select row_to_json(u) from public.uninvoiced_sales u where order_id = v_id);
  end if;
  raise notice 'OK §3: en producción con Facturación apagada, el pedido con la marca queda sin comprobante y a la vista';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) El catálogo ya no nombra la semilla R37
-- ---------------------------------------------------------------------
begin;
do $$
declare
  c_re    constant text := 'de300000|is_demo_order|demo_(set|clear)_delivery';
  v_found text;
begin
  if to_regprocedure('public.is_demo_order(uuid)') is not null
     or to_regprocedure('public.demo_set_delivery_locations(jsonb)') is not null
     or to_regprocedure('public.demo_clear_delivery_locations(uuid[])') is not null then
    raise exception 'FALLA §4a (F-18): sigue alguna de las funciones de la semilla R37';
  end if;

  -- Funciones de cualquier esquema, salvo las temporales de una sesión (las
  -- de esta prueba y las del sembrador de B5 llevan la marca). Un cuerpo
  -- SQL estándar (BEGIN ATOMIC) no tiene prosrc: se lee con su definición.
  select string_agg(p.oid::regprocedure::text, ', ') into v_found
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname !~ '^pg_(toast_)?temp_'
     and (p.proname ~ c_re or coalesce(p.prosrc, '') ~ c_re
          or case when p.prosqlbody is not null then pg_get_functiondef(p.oid) ~ c_re else false end);
  if v_found is not null then raise exception 'FALLA §4b (F-18): funciones que nombran la semilla: %', v_found; end if;

  select string_agg(format('%s.%s: %s', schemaname, tablename, policyname), ', ') into v_found
    from pg_policies
   where coalesce(qual, '') ~ c_re or coalesce(with_check, '') ~ c_re;
  if v_found is not null then raise exception 'FALLA §4c (F-18): policies que nombran la semilla: %', v_found; end if;

  select string_agg(c.oid::regclass::text, ', ') into v_found
    from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where c.relkind in ('v', 'm') and n.nspname !~ '^pg_(toast_)?temp_'
     and pg_get_viewdef(c.oid) ~ c_re;
  if v_found is not null then raise exception 'FALLA §4d (F-18): vistas que nombran la semilla: %', v_found; end if;

  select string_agg(format('%s.%s', d.adrelid::regclass, a.attname), ', ') into v_found
    from pg_attrdef d join pg_attribute a on a.attrelid = d.adrelid and a.attnum = d.adnum
   where pg_get_expr(d.adbin, d.adrelid) ~ c_re;
  if v_found is not null then raise exception 'FALLA §4e (F-18): valores por defecto que nombran la semilla: %', v_found; end if;

  select string_agg(format('%s: %s', c.conrelid::regclass, c.conname), ', ') into v_found
    from pg_constraint c
   where pg_get_constraintdef(c.oid) ~ c_re;
  if v_found is not null then raise exception 'FALLA §4f (F-18): restricciones que nombran la semilla: %', v_found; end if;

  select string_agg(i.indexrelid::regclass::text, ', ') into v_found
    from pg_index i
   where pg_get_indexdef(i.indexrelid) ~ c_re;
  if v_found is not null then raise exception 'FALLA §4g (F-18): índices que nombran la semilla: %', v_found; end if;

  select string_agg(format('%s.%s: %s', schemaname, tablename, rulename), ', ') into v_found
    from pg_rules
   where definition ~ c_re;
  if v_found is not null then raise exception 'FALLA §4h (F-18): reglas que nombran la semilla: %', v_found; end if;

  select string_agg(format('%s.%s', t.tgrelid::regclass, t.tgname), ', ') into v_found
    from pg_trigger t
   where not t.tgisinternal and pg_get_triggerdef(t.oid) ~ c_re;
  if v_found is not null then raise exception 'FALLA §4i (F-18): disparadores que nombran la semilla: %', v_found; end if;

  if to_regclass('cron.job') is not null then
    execute 'select string_agg(jobname, '', '') from cron.job where command ~ $1' into v_found using c_re;
    if v_found is not null then raise exception 'FALLA §4j (F-18): tareas de pg_cron que nombran la semilla: %', v_found; end if;
  end if;
  raise notice 'OK §4: ni funciones, policies, vistas, valores por defecto, restricciones, índices, reglas, disparadores ni tareas de pg_cron nombran la semilla R37';
end $$;
rollback;
