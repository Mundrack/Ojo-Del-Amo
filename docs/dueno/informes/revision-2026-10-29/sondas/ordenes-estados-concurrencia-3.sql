-- =====================================================================
-- Sonda ordenes-estados-concurrencia-3 · E3 (O3, O5 y O11) · 29-oct
--
-- O3: qué anula cancel_expired_unpaid (la tarea unpaid-expiry, apagada en
--     la base del dueño) y qué no, también una orden del panel guardada
--     sin cobrar (desde F-246 nace «preparando»).
-- O5: «Agregar platos» (append_order_items) y «Cobrar» (confirm_payment con
--     expected_total, F-249) uno detrás del otro, como dos pantallas, y el
--     doble envío de la misma petición (sin clave de idempotencia).
-- O11: «Volver a la cocina» de un cobrado entregado y la devolución (F-93).
--
-- Facturación se apaga dentro de la sonda para que cobrar no prepare
-- facturas. Datos «PRUEBA»; la herramienta sonda-rollback deshace todo.
-- =====================================================================

create temp table sonda_r (n int generated always as identity, caso text, quien text, resultado text);

create or replace function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    case when p_uid is null then ''
         else json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text end, true);
end $$;
create or replace function pg_temp.main() returns uuid language sql as $$
  select id from public.branches where is_default and tenant_id = public.current_tenant_id() limit 1;
$$;
create or replace function pg_temp.mk_user(p_tag text) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'sonda-ec3-' || p_tag || '-' || v_id || '@prueba.test');
  return v_id;
end $$;
create or replace function pg_temp.mk_owner() returns uuid language plpgsql as $$
declare v_id uuid := pg_temp.mk_user('dueno');
begin
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
create or replace function pg_temp.mk_staff(p_key text) returns uuid language plpgsql as $$
declare v_id uuid := pg_temp.mk_user('caja');
begin
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (tenant_id, user_id, full_name, email, status, must_change_password)
  values (public.current_tenant_id(), v_id, 'PRUEBA sonda caja', 'sonda-ec3-' || v_id || '@prueba.test',
          'active', false);
  insert into public.staff_roles (user_id, role_id, branch_id)
  values (v_id, (select id from public.roles where system_key = p_key limit 1), pg_temp.main());
  return v_id;
end $$;
-- Un pedido sembrado como postgres (sin sesión), con fecha p_at.
create or replace function pg_temp.mk_order(p_type text, p_status text, p_paid boolean, p_method text,
                                           p_channel text, p_at timestamptz, p_receipt text default null,
                                           p_deadline timestamptz default null)
returns uuid language plpgsql as $$
declare v_id uuid;
begin
  perform pg_temp.as_user(null);
  insert into public.orders (customer_name, customer_phone, order_type, status, payment_status, payment_method,
                             subtotal, total, paid_at, branch_id, channel, created_at, state_changed_at,
                             payment_receipt_url, receipt_deadline_at)
  values ('PRUEBA sonda vencidos', '0990000000', p_type::public.order_type, p_status::public.order_status,
          case when p_paid then 'pagada' else 'pendiente' end::public.payment_status,
          p_method::public.payment_method, 9, 9, case when p_paid then p_at end, pg_temp.main(), p_channel,
          p_at, p_at, p_receipt, p_deadline)
  returning id into v_id;
  insert into public.order_items (order_id, name, quantity, unit_price, subtotal)
  values (v_id, 'PRUEBA plato', 1, 9, 9);
  return v_id;
end $$;

do $$
declare
  v_owner   uuid := pg_temp.mk_owner();
  v_cashier uuid := pg_temp.mk_staff('cashier');
  v_waiter  uuid := pg_temp.mk_staff('cashier');
  v_url     text := public.app_storage_host()
                    || '/storage/v1/object/public/payment-receipts/2026-10-24/1111aaaa-bbbb-cccc.jpg';
  v_ids     uuid[] := '{}';
  v_labels  text[] := '{}';
  v_o       uuid;
  v_inv     uuid;
  v_dish    uuid;
  v_r       jsonb;
  v_seen    numeric;
  v_n       int;
  i         int;
begin
  perform pg_temp.as_user(null);
  update public.module_switches set enabled = false where key = 'module_facturacion';

  -- ---------------------------------------------------------------
  -- O3) Los vencidos (plazo de Configuración → Datos de la base: 3 días).
  v_ids := v_ids || pg_temp.mk_order('para_llevar', 'nueva', false, 'transferencia', 'web',
                                     now() - interval '3 hours', null, now() - interval '1 hour');
  v_labels := v_labels || 'web, transferencia sin captura, plazo vencido hace 1 h'::text;
  v_ids := v_ids || pg_temp.mk_order('para_llevar', 'nueva', false, 'transferencia', 'web',
                                     now() - interval '5 days', v_url, null);
  v_labels := v_labels || 'web, transferencia CON captura, de hace 5 días'::text;
  v_ids := v_ids || pg_temp.mk_order('para_llevar', 'nueva', true, 'efectivo', 'web', now() - interval '5 days');
  v_labels := v_labels || 'web, cobrada, en «nueva», de hace 5 días'::text;
  v_ids := v_ids || pg_temp.mk_order('restaurante', 'preparando', false, 'efectivo', 'dine_in',
                                     now() - interval '5 days');
  v_labels := v_labels || 'panel, guardada sin cobrar («preparando», F-246), de hace 5 días'::text;
  v_ids := v_ids || pg_temp.mk_order('para_llevar', 'nueva', false, 'efectivo', 'web', now() - interval '5 days');
  v_labels := v_labels || 'web, efectivo al retirar sin cobrar, de hace 5 días'::text;
  insert into sonda_r (caso, quien, resultado)
  values ('O3-0) cancel_expired_unpaid() anuló (cuántos)', 'postgres', public.cancel_expired_unpaid()::text);
  for i in 1 .. array_length(v_ids, 1) loop
    insert into sonda_r (caso, quien, resultado)
    select 'O3-' || i || ') ' || v_labels[i], 'postgres',
           format('status=%s cancel_reason=%s', o.status, coalesce(o.cancel_reason_code, '-'))
      from public.orders o where o.id = v_ids[i];
  end loop;

  -- ---------------------------------------------------------------
  -- O5) El ticket de una mesa: un plato de 10 con 1 unidad de un insumo.
  insert into public.inventory_items (name, unit, quantity, avg_cost)
  values ('PRUEBA sonda O5 insumo', 'u', 50, 1) returning id into v_inv;
  insert into public.menu_categories (key, label, sort_order) values ('prueba_sonda_ocinco', 'PRUEBA sonda O5', 996);
  insert into public.menu_items (name, category, price, is_active, tax_category)
  values ('PRUEBA sonda O5 plato', 'prueba_sonda_ocinco', 10, true, 'general') returning id into v_dish;
  insert into public.recipes (menu_item_id, inventory_item_id, quantity_needed) values (v_dish, v_inv, 1);

  perform pg_temp.as_user(v_cashier);
  v_r := public.create_order(
    jsonb_build_object('customer_name', 'PRUEBA sonda mesa', 'order_type', 'restaurante',
      'payment_method', 'efectivo', 'status', 'preparando', 'payment_status', 'pendiente',
      'branch_id', pg_temp.main(), 'table_number', 1),
    jsonb_build_array(jsonb_build_object('menu_item_id', v_dish, 'quantity', 1)));
  v_o := (v_r->>'order_id')::uuid;
  insert into sonda_r (caso, quien, resultado) values ('O5-0) «Guardar sin cobrar» (create_order)', 'caja',
    format('ok=%s status=%s total=%s', v_r->>'ok',
      (select status from public.orders where id = v_o), (select total from public.orders where id = v_o)));

  -- Pantalla A abre «Cobrar» y ve el total; pantalla B agrega un plato.
  v_seen := (select total from public.orders where id = v_o);
  perform pg_temp.as_user(v_waiter);
  v_r := public.append_order_items(jsonb_build_object('order_id', v_o,
           'items', jsonb_build_array(jsonb_build_object('menu_item_id', v_dish, 'quantity', 1))));
  insert into sonda_r (caso, quien, resultado) values ('O5-1) pantalla B: «Agregar platos»', 'otra caja',
    format('ok=%s total=%s', v_r->>'ok', v_r->>'total'));
  -- A confirma con el total que vio.
  perform pg_temp.as_user(v_cashier);
  v_r := public.confirm_payment(jsonb_build_object('order_id', v_o, 'payment_method', 'efectivo',
           'expected_total', v_seen, 'billing', jsonb_build_object('type', 'consumidor_final')));
  insert into sonda_r (caso, quien, resultado) values ('O5-2) pantalla A cobra con el total viejo (' || v_seen || ')', 'caja',
    v_r::text);
  -- Con la lista al día (el total nuevo) cobra.
  v_r := public.confirm_payment(jsonb_build_object('order_id', v_o, 'payment_method', 'efectivo',
           'expected_total', (select total from public.orders where id = v_o),
           'billing', jsonb_build_object('type', 'consumidor_final')));
  insert into sonda_r (caso, quien, resultado) values ('O5-3) pantalla A cobra con el total nuevo', 'caja',
    format('ok=%s error=%s', v_r->>'ok', coalesce(v_r->>'error', '-')));
  -- B, con la vista vieja, intenta agregar otro plato y cobrar otra vez.
  perform pg_temp.as_user(v_waiter);
  v_r := public.append_order_items(jsonb_build_object('order_id', v_o,
           'items', jsonb_build_array(jsonb_build_object('menu_item_id', v_dish, 'quantity', 1))));
  insert into sonda_r (caso, quien, resultado) values ('O5-4) pantalla B agrega después del cobro', 'otra caja',
    format('ok=%s error=%s message=%s', v_r->>'ok', v_r->>'error', v_r->>'message'));
  v_r := public.confirm_payment(jsonb_build_object('order_id', v_o, 'payment_method', 'efectivo',
           'expected_total', v_seen + 10, 'billing', jsonb_build_object('type', 'consumidor_final')));
  insert into sonda_r (caso, quien, resultado) values ('O5-5) pantalla B cobra otra vez', 'otra caja',
    format('ok=%s error=%s message=%s', v_r->>'ok', v_r->>'error', v_r->>'message'));

  -- El doble envío: la misma petición de agregar llega dos veces.
  perform pg_temp.as_user(v_cashier);
  v_r := public.create_order(
    jsonb_build_object('customer_name', 'PRUEBA sonda mesa 2', 'order_type', 'restaurante',
      'payment_method', 'efectivo', 'status', 'preparando', 'payment_status', 'pendiente',
      'branch_id', pg_temp.main(), 'table_number', 2),
    jsonb_build_array(jsonb_build_object('menu_item_id', v_dish, 'quantity', 1)));
  v_o := (v_r->>'order_id')::uuid;
  for i in 1 .. 2 loop
    v_r := public.append_order_items(jsonb_build_object('order_id', v_o,
             'items', jsonb_build_array(jsonb_build_object('menu_item_id', v_dish, 'quantity', 1))));
  end loop;
  perform pg_temp.as_user(null);
  insert into sonda_r (caso, quien, resultado) values ('O5-6) la misma petición dos veces: líneas / unidades / total / bitácora', 'postgres',
    (select format('%s / %s / %s / %s', count(*), sum(quantity),
                   (select total from public.orders where id = v_o),
                   (select count(*) from public.audit_log where action = 'orders.items_added' and target_id = v_o::text))
       from public.order_items where order_id = v_o));

  -- ---------------------------------------------------------------
  -- O11) Un cobrado entregado vuelve a la cocina con motivo y no se devuelve.
  v_o := pg_temp.mk_order('restaurante', 'entregado', true, 'tarjeta', 'dine_in', now() - interval '10 minutes');
  perform pg_temp.as_user(v_cashier);
  v_r := public.reopen_order(jsonb_build_object('order_id', v_o, 'reason_code', 'status_by_mistake'));
  insert into sonda_r (caso, quien, resultado) values ('O11-1) reopen_order de un cobrado entregado', 'caja',
    format('ok=%s · queda %s', v_r->>'ok', (select status from public.orders where id = v_o)));
  v_r := public.request_refund(jsonb_build_object('order_id', v_o, 'reason_code', 'restaurant_error'));
  insert into sonda_r (caso, quien, resultado) values ('O11-2) pedir la devolución (falla del local)', 'caja',
    format('ok=%s error=%s message=%s', v_r->>'ok', v_r->>'error', v_r->>'message'));
  v_r := public.reopen_order(jsonb_build_object('order_id', v_o, 'reason_code', 'status_by_mistake'));
  insert into sonda_r (caso, quien, resultado) values ('O11-3) reopen_order otra vez (ya en la cocina)', 'caja',
    format('ok=%s error=%s', v_r->>'ok', v_r->>'error'));
end $$;

select n, caso, quien, resultado from sonda_r order by n;
