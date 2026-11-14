-- =====================================================================
-- Sonda ordenes-permisos-datos-4 · E3, lente «Permisos y datos personales»
-- (plan maestro del 29-oct, fila O17 e invariante 9; qué ve cada rol). Solo
-- con
--   node ../herramientas-claude/sonda-rollback.mjs <este archivo>
-- (una transacción que SIEMPRE se deshace). Datos: solo «PRUEBA …».
--
-- Dos sucursales; pedidos de prueba: T (hoy, principal, domicilio cobrado con
-- teléfono, factura, alergias y su permiso), Y_cerrado (hace 2 días,
-- entregado y cobrado), Y_abierto (hace 2 días, en la cocina sin cobrar),
-- T_otra (hoy, otra sucursal) y W (hoy, web de un cliente con cuenta, con su
-- entrega y un ajuste de la caja).
--   1) Empleado, Encargado de caja y Contabilidad (roles del sistema, en la
--      principal), el dueño y el cliente: qué filas leen de orders,
--      order_items, order_events, order_delivery y order_adjustments, y de la
--      vista order_history.
--   2) R31: qué columnas de contacto y salud lee el Empleado de T.
--   3) Lo interno que el cliente lee de su propio pedido por la API.
-- =====================================================================

create or replace function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    case when p_uid is null then ''
         else json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text end, true);
end $$;
create or replace function pg_temp.mk_user(p_tag text) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'prueba-o17-' || p_tag || '-' || v_id || '@ci.test');
  return v_id;
end $$;
create or replace function pg_temp.mk_system_staff(p_key text, p_branch uuid) returns uuid language plpgsql as $$
declare v_id uuid := pg_temp.mk_user(p_key);
begin
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA ' || p_key, 'prueba-o17-' || v_id || '@ci.test', 'active', false);
  insert into public.staff_roles (user_id, role_id, branch_id)
  values (v_id, (select id from public.roles where system_key = p_key limit 1), p_branch);
  return v_id;
end $$;
create or replace function pg_temp.mk_order(p_branch uuid, p_at timestamptz, p_status text, p_paid boolean,
                                            p_name text, p_customer uuid default null) returns uuid
language plpgsql as $$
declare v_id uuid;
begin
  insert into public.orders (customer_name, customer_phone, customer_id, order_type, status, payment_status,
                             payment_method, subtotal, total, address, branch_id, channel, created_at,
                             billing_type, billing_id, billing_name, billing_email, billing_address,
                             allergy_notes, health_consent_at, consent_version, consent_at, stock_consumed)
  values (p_name, '0990000003', p_customer, 'domicilio', p_status::public.order_status,
          (case when p_paid then 'pagada' else 'pendiente' end)::public.payment_status, 'efectivo', 10, 10,
          'PRUEBA calle', p_branch, case when p_customer is null then 'delivery' else 'web' end, p_at,
          'factura', '3000000046', p_name, 'prueba.o17@ci.test', 'PRUEBA calle factura',
          'PRUEBA alergia', p_at, to_char(p_at, 'YYYY-MM-DD'), p_at,
          jsonb_build_object(gen_random_uuid()::text, 1))
  returning id into v_id;
  insert into public.order_items (order_id, name, quantity, unit_price, subtotal)
  values (v_id, 'PRUEBA plato O17', 1, 10, 10);
  insert into public.order_delivery (order_id, lat, lng, source, driver_cost) values (v_id, -0.18, -78.48, 'pin', 3);
  insert into public.order_adjustments (order_id, kind, item_snapshot, quantity, cost, reason_code, note, authorized_by)
  values (v_id, 'courtesy', '{}'::jsonb, 1, 2.75, 'prueba', 'PRUEBA nota que escribió la caja',
          (select id from auth.users order by created_at limit 1));
  return v_id;
end $$;
-- Qué lee la sesión de un pedido: [pedido, platos, eventos, entrega, ajustes, historial].
create or replace function pg_temp.seen(p_order uuid) returns int[] language sql stable as $$
  select array[
    (select (count(*) > 0)::int from public.orders where id = p_order),
    (select (count(*) > 0)::int from public.order_items where order_id = p_order),
    (select (count(*) > 0)::int from public.order_events where order_id = p_order),
    (select (count(*) > 0)::int from public.order_delivery where order_id = p_order),
    (select (count(*) > 0)::int from public.order_adjustments where order_id = p_order),
    (select (count(*) > 0)::int from public.order_history where id = p_order)];
$$;

do $$
declare
  v_main   uuid := (select id from public.branches where is_default limit 1);
  v_other  uuid;
  v_owner  uuid := pg_temp.mk_user('duenio');
  v_client uuid := pg_temp.mk_user('cliente');
  v_emp    uuid;
  v_till   uuid;
  v_acct   uuid;
  v_t      uuid;
  v_yc     uuid;
  v_yo     uuid;
  v_to     uuid;
  v_w      uuid;
  v_ago    timestamptz := public.orders_day_start(now()) - interval '2 days';
  w        record;
  v_row    record;
begin
  perform pg_temp.as_user(null);
  update public.profiles set role = 'admin' where id = v_owner;
  insert into public.branches (legal_entity_id, name, address, city)
  values ((select legal_entity_id from public.branches where id = v_main), 'PRUEBA sucursal O17', 'PRUEBA', 'Quito')
  returning id into v_other;
  v_emp := pg_temp.mk_system_staff('employee', v_main);
  v_till := pg_temp.mk_system_staff('cashier', v_main);
  v_acct := pg_temp.mk_system_staff('accounting', v_main);
  v_t := pg_temp.mk_order(v_main, now(), 'entregado', true, 'PRUEBA T hoy');
  v_yc := pg_temp.mk_order(v_main, v_ago, 'entregado', true, 'PRUEBA Y cerrado');
  v_yo := pg_temp.mk_order(v_main, v_ago, 'preparando', false, 'PRUEBA Y abierto');
  v_to := pg_temp.mk_order(v_other, now(), 'entregado', true, 'PRUEBA T otra sucursal');
  v_w := pg_temp.mk_order(v_main, now(), 'entregado', true, 'PRUEBA W web', v_client);

  -- 1) La matriz: [pedido, platos, eventos, entrega, ajustes, historial].
  for w in select * from (values ('Empleado', v_emp), ('Encargado de caja', v_till), ('Contabilidad', v_acct),
                                 ('el dueño', v_owner), ('el cliente de W', v_client)) as x(label, uid) loop
    perform pg_temp.as_user(w.uid);
    set local role authenticated;
    raise notice '1 · % · T hoy % · Y cerrado % · Y abierto % · T otra % · W %', w.label,
      pg_temp.seen(v_t), pg_temp.seen(v_yc), pg_temp.seen(v_yo), pg_temp.seen(v_to), pg_temp.seen(v_w);
    reset role;
  end loop;

  -- 2) R31: lo que la Empleada (solo orders.view) lee de T.
  perform pg_temp.as_user(v_emp);
  set local role authenticated;
  select (customer_phone is not null) as phone, (address is not null) as address, (billing_id is not null) as ced,
         (billing_email is not null) as email, (allergy_notes is not null) as allergy,
         (select bool_or(lat is not null) from public.order_delivery d where d.order_id = v_t) as coords
    into v_row from public.orders where id = v_t;
  reset role;
  raise notice '2 · la Empleada lee de T: teléfono % · dirección % · cédula % · correo de factura % · alergias % · coordenadas %',
    v_row.phone, v_row.address, v_row.ced, v_row.email, v_row.allergy, v_row.coords;

  -- 3) Lo interno que el cliente lee de su propio pedido W.
  perform pg_temp.as_user(v_client);
  set local role authenticated;
  select (o.stock_consumed is not null) as stock, (o.cash_session_id is not null or true) as cols,
         (select bool_or(a.cost > 0) from public.order_adjustments a where a.order_id = v_w) as adj_cost,
         (select bool_or(a.note is not null) from public.order_adjustments a where a.order_id = v_w) as adj_note,
         (select bool_or(a.authorized_by is not null) from public.order_adjustments a where a.order_id = v_w) as adj_who,
         (select bool_or(d.driver_cost is not null) from public.order_delivery d where d.order_id = v_w) as drv_cost,
         (select count(*) from public.order_events e where e.order_id = v_w) as events
    into v_row from public.orders o where o.id = v_w;
  reset role;
  raise notice '3 · el cliente lee de su pedido: los insumos descontados (stock_consumed) % · del ajuste de la caja: costo % · nota del personal % · quién autorizó % · de la entrega: lo que se paga al motorizado % · eventos %',
    v_row.stock, v_row.adj_cost, v_row.adj_note, v_row.adj_who, v_row.drv_cost, v_row.events;
  perform pg_temp.as_user(null);
end $$;
