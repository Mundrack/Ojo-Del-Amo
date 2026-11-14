-- =====================================================================
-- Sonda ordenes-estados-concurrencia-4 · E3 (O22 y O1 al crear) · 29-oct
--
-- create_order con la sesión del personal (orders.create y
-- payments.confirm, el rol «cashier»): el estado inicial lo manda quien
-- llama (`p_order.status`), aunque desde F-246 la tarjeta solo manda
-- «preparando». Una «reserva» creada así ya «entregada» nunca descuenta su
-- stock (order_status_guard solo corre en UPDATE OF status). Y la regla
-- de inv. 7 (sin customer_id) y menu_portions_available.
--
-- Datos «PRUEBA»; la herramienta sonda-rollback deshace todo al final.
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
  insert into auth.users (id, email) values (v_id, 'sonda-ec4-' || p_tag || '-' || v_id || '@prueba.test');
  return v_id;
end $$;
create or replace function pg_temp.mk_staff(p_key text) returns uuid language plpgsql as $$
declare v_id uuid := pg_temp.mk_user('caja');
begin
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (tenant_id, user_id, full_name, email, status, must_change_password)
  values (public.current_tenant_id(), v_id, 'PRUEBA sonda caja', 'sonda-ec4-' || v_id || '@prueba.test',
          'active', false);
  insert into public.staff_roles (user_id, role_id, branch_id)
  values (v_id, (select id from public.roles where system_key = p_key limit 1), pg_temp.main());
  return v_id;
end $$;

do $$
declare
  v_cashier uuid := pg_temp.mk_staff('cashier');
  v_client  uuid := pg_temp.mk_user('cliente');
  v_inv     uuid;
  v_dish    uuid;
  v_r       jsonb;
  v_o       uuid;
  v_q0      numeric;
  c         record;
begin
  perform pg_temp.as_user(null);
  update public.module_switches set enabled = false where key = 'module_facturacion';
  insert into public.inventory_items (name, unit, quantity, avg_cost)
  values ('PRUEBA sonda O22 insumo', 'u', 5, 1) returning id into v_inv;
  insert into public.menu_categories (key, label, sort_order) values ('prueba_sonda_ovdos', 'PRUEBA sonda O22', 997);
  insert into public.menu_items (name, category, price, is_active, tax_category)
  values ('PRUEBA sonda O22 plato', 'prueba_sonda_ovdos', 10, true, 'general') returning id into v_dish;
  insert into public.recipes (menu_item_id, inventory_item_id, quantity_needed) values (v_dish, v_inv, 1);

  -- 1) El estado inicial que manda el personal.
  for c in select * from (values
      ('reserva',     'entregado',  'reserva ya «entregada» al crearla'),
      ('restaurante', 'entregado',  'en mesa ya «entregada» al crearla, sin cobrar'),
      ('domicilio',   'motorizado', 'a domicilio ya «en camino» al crearla, sin despacho')
    ) as t(kind, st, label) loop
    v_q0 := (select quantity from public.inventory_items where id = v_inv);
    perform pg_temp.as_user(v_cashier);
    v_r := public.create_order(
      jsonb_build_object('customer_name', 'PRUEBA sonda O22', 'order_type', c.kind,
        'payment_method', 'efectivo', 'status', c.st, 'payment_status', 'pendiente',
        'branch_id', pg_temp.main(),
        'table_number', case when c.kind = 'restaurante' then 3 end,
        'address', case when c.kind = 'domicilio' then 'PRUEBA calle' end,
        'customer_phone', '0990000000',
        'reservation_at', case when c.kind = 'reserva' then (now() + interval '1 day')::text end,
        'people_count', case when c.kind = 'reserva' then 2 end,
        -- inv. 7: un pedido del panel nunca lleva cliente, aunque lo mande.
        'customer_id', v_client),
      jsonb_build_array(jsonb_build_object('menu_item_id', v_dish, 'quantity', 2)));
    perform pg_temp.as_user(null);
    v_o := public.try_uuid(v_r->>'order_id');
    insert into sonda_r (caso, quien, resultado)
    select format('1) %s', c.label), 'caja',
           case when v_o is null then 'RECHAZADO: ' || coalesce(v_r->>'error', '?') || ' · ' || coalesce(v_r->>'message', '')
                else format('ok · status=%s stock_deferred=%s stock_consumed=%s · insumo %s → %s · customer_id=%s',
                            o.status, o.stock_deferred, coalesce(o.stock_consumed::text, 'null'), v_q0,
                            (select quantity from public.inventory_items where id = v_inv),
                            coalesce(o.customer_id::text, 'null')) end
      from (select 1) x left join public.orders o on o.id = v_o;
  end loop;

  -- 2) menu_portions_available: la caja ve lo que queda; un cliente, no.
  perform pg_temp.as_user(v_cashier);
  insert into sonda_r (caso, quien, resultado)
  values ('2a) menu_portions_available (el plato de prueba)', 'caja',
          coalesce((public.menu_portions_available()->'portions'->(v_dish::text))::text,
                   left(public.menu_portions_available()::text, 160)));
  perform pg_temp.as_user(v_client);
  insert into sonda_r (caso, quien, resultado)
  values ('2b) menu_portions_available', 'cliente', left(public.menu_portions_available()::text, 160));
end $$;

select n, caso, quien, resultado from sonda_r order by n;
