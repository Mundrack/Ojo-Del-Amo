-- =====================================================================
-- Sonda ordenes-estados-concurrencia-6 · E3 (O2 y O11) · 29-oct
--
-- a) Dos pantallas con «Agregar platos» (F-247): la mesa sigue en
--    «preparando» cuando se le agrega un plato, así que la precondición de
--    la cocina (`.eq("status", "preparando")`, lib/services/order-admin.ts)
--    no ve que la orden cambió: una cocina con la vista de antes la marca
--    «Entregado» con el plato nuevo adentro.
-- b) «Volver a la cocina» de un pedido con una devolución pedida: la
--    responde orders_refund_hold con una excepción, no con {ok:false}.
--
-- Facturación se apaga dentro de la sonda. Datos «PRUEBA»; la herramienta
-- sonda-rollback deshace todo al final.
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
create or replace function pg_temp.mk_staff(p_key text) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'sonda-ec6-' || v_id || '@prueba.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (tenant_id, user_id, full_name, email, status, must_change_password)
  values (public.current_tenant_id(), v_id, 'PRUEBA sonda caja', 'sonda-ec6-' || v_id || '@prueba.test',
          'active', false);
  insert into public.staff_roles (user_id, role_id, branch_id)
  values (v_id, (select id from public.roles where system_key = p_key limit 1), pg_temp.main());
  return v_id;
end $$;

do $$
declare
  v_kitchen uuid := pg_temp.mk_staff('cashier');
  v_waiter  uuid := pg_temp.mk_staff('cashier');
  v_inv     uuid;
  v_dish    uuid;
  v_r       jsonb;
  v_o       uuid;
  v_n       int;
  v_seen_status text;
begin
  perform pg_temp.as_user(null);
  update public.module_switches set enabled = false where key = 'module_facturacion';
  insert into public.inventory_items (name, unit, quantity, avg_cost)
  values ('PRUEBA sonda seis insumo', 'u', 50, 1) returning id into v_inv;
  insert into public.menu_categories (key, label, sort_order) values ('prueba_sonda_seis', 'PRUEBA sonda seis', 998);
  insert into public.menu_items (name, category, price, is_active, tax_category)
  values ('PRUEBA sonda seis plato', 'prueba_sonda_seis', 10, true, 'general') returning id into v_dish;
  insert into public.recipes (menu_item_id, inventory_item_id, quantity_needed) values (v_dish, v_inv, 1);

  -- a) La mesa 4 con un plato, en la cocina.
  perform pg_temp.as_user(v_waiter);
  v_r := public.create_order(
    jsonb_build_object('customer_name', 'PRUEBA sonda mesa 4', 'order_type', 'restaurante',
      'payment_method', 'efectivo', 'status', 'preparando', 'payment_status', 'pendiente',
      'branch_id', pg_temp.main(), 'table_number', 4),
    jsonb_build_array(jsonb_build_object('menu_item_id', v_dish, 'quantity', 1)));
  v_o := (v_r->>'order_id')::uuid;
  -- La cocina carga la lista: ve «preparando» con 1 plato.
  v_seen_status := (select status::text from public.orders where id = v_o);
  -- El mesero agrega otro plato (la orden sigue «preparando»).
  v_r := public.append_order_items(jsonb_build_object('order_id', v_o,
           'items', jsonb_build_array(jsonb_build_object('menu_item_id', v_dish, 'quantity', 1))));
  insert into sonda_r (caso, quien, resultado) values ('a1) el mesero agrega un plato', 'mesero',
    format('ok=%s · status=%s', v_r->>'ok', (select status from public.orders where id = v_o)));
  -- La cocina, con la vista de antes, marca «Entregado» con su precondición.
  perform pg_temp.as_user(v_kitchen);
  set local role authenticated;
  execute format('update public.orders set status = %L where id = %L and status = %L',
                 'entregado', v_o, v_seen_status);
  get diagnostics v_n = row_count;
  reset role;
  insert into sonda_r (caso, quien, resultado) values ('a2) la cocina (vista vieja) marca «Entregado» con .eq(status, ' || v_seen_status || ')', 'cocina',
    format('%s fila(s) · status=%s · platos en la orden=%s', v_n, (select status from public.orders where id = v_o),
           (select count(*) from public.order_items where order_id = v_o)));

  -- b) Un para llevar cobrado, listo para retirar, con la devolución pedida
  --    (falla del local): «Volver a la cocina».
  perform pg_temp.as_user(null);
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal, total,
                             paid_at, branch_id, channel)
  values ('PRUEBA sonda devolución', 'para_llevar', 'retirada', 'pagada', 'tarjeta', 10, 10, now(),
          pg_temp.main(), 'takeaway')
  returning id into v_o;
  insert into public.order_items (order_id, name, quantity, unit_price, subtotal) values (v_o, 'PRUEBA plato', 1, 10, 10);
  perform pg_temp.as_user(v_kitchen);
  v_r := public.request_refund(jsonb_build_object('order_id', v_o, 'reason_code', 'restaurant_error'));
  insert into sonda_r (caso, quien, resultado) values ('b1) pedir la devolución (falla del local)', 'caja',
    format('ok=%s kind=%s', v_r->>'ok', v_r->>'kind'));
  begin
    v_r := public.reopen_order(jsonb_build_object('order_id', v_o, 'reason_code', 'status_by_mistake'));
    insert into sonda_r (caso, quien, resultado) values ('b2) «Volver a la cocina» con la devolución pedida', 'caja', v_r::text);
  exception when others then
    insert into sonda_r (caso, quien, resultado) values ('b2) «Volver a la cocina» con la devolución pedida', 'caja',
      'EXCEPCIÓN (' || sqlstate || '): ' || sqlerrm);
  end;
end $$;

select n, caso, quien, resultado from sonda_r order by n;
