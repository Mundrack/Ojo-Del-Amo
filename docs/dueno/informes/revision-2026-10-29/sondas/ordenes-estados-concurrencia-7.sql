-- =====================================================================
-- Sonda ordenes-estados-concurrencia-7 · E3 (O13, el arreglo propuesto)
-- · 29-oct
--
-- El plan (§5, O13) propone arreglar N3 «sacando stock_deferred de
-- c_staff_columns» de orders_staff_guard. Esta sonda ensaya ese cambio
-- dentro de la transacción (se deshace) y mira el camino normal: la caja
-- pasa una reserva de «nueva» a «preparando». Como trg_order_status_guard
-- corre antes que trg_orders_staff_guard (orden alfabético) y pone
-- stock_deferred = false en esa misma fila (rama 4.4), el guardián
-- cambiado vería esa columna distinta y rechazaría el cambio de estado.
--
-- Datos «PRUEBA»; la herramienta sonda-rollback deshace todo al final,
-- también la versión ensayada de la función.
-- =====================================================================

create temp table sonda_r (n int generated always as identity, caso text, resultado text);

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
  insert into auth.users (id, email) values (v_id, 'sonda-ec7-' || v_id || '@prueba.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (tenant_id, user_id, full_name, email, status, must_change_password)
  values (public.current_tenant_id(), v_id, 'PRUEBA sonda caja', 'sonda-ec7-' || v_id || '@prueba.test',
          'active', false);
  insert into public.staff_roles (user_id, role_id, branch_id)
  values (v_id, (select id from public.roles where system_key = p_key limit 1), pg_temp.main());
  return v_id;
end $$;
create or replace function pg_temp.reservation(p_dish uuid) returns uuid language plpgsql as $$
declare v_o uuid;
begin
  perform pg_temp.as_user(null);
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal, total,
                             branch_id, reservation_at, people_count, stock_deferred, channel)
  values ('PRUEBA sonda siete', 'reserva', 'nueva', 'pendiente', 'efectivo', 10, 10, pg_temp.main(),
          now() + interval '1 hour', 2, true, 'dine_in')
  returning id into v_o;
  insert into public.order_items (order_id, menu_item_id, name, quantity, unit_price, subtotal)
  values (v_o, p_dish, 'PRUEBA sonda siete plato', 1, 10, 10);
  return v_o;
end $$;
create or replace function pg_temp.patch(p_uid uuid, p_order uuid, p_set text) returns text
language plpgsql as $$
declare v_n int;
begin
  perform pg_temp.as_user(p_uid);
  begin
    set local role authenticated;
    execute format('update public.orders set %s where id = %L', p_set, p_order);
    get diagnostics v_n = row_count;
    reset role;
  exception when others then
    reset role;
    return 'RECHAZADO (' || sqlstate || '): ' || left(sqlerrm, 120);
  end;
  return 'PASA: ' || v_n || ' fila(s); ' ||
    (select format('status=%s stock_deferred=%s stock_consumed=%s', status, stock_deferred,
                   coalesce(stock_consumed::text, 'null')) from public.orders where id = p_order);
end $$;

do $$
declare
  v_cashier uuid := pg_temp.mk_staff('cashier');
  v_inv     uuid;
  v_dish    uuid;
  v_o       uuid;
begin
  perform pg_temp.as_user(null);
  insert into public.inventory_items (name, unit, quantity, avg_cost)
  values ('PRUEBA sonda siete insumo', 'u', 20, 1) returning id into v_inv;
  insert into public.menu_categories (key, label, sort_order) values ('prueba_sonda_siete', 'PRUEBA sonda siete', 999);
  insert into public.menu_items (name, category, price, is_active, tax_category)
  values ('PRUEBA sonda siete plato', 'prueba_sonda_siete', 10, true, 'general') returning id into v_dish;
  insert into public.recipes (menu_item_id, inventory_item_id, quantity_needed) values (v_dish, v_inv, 1);

  v_o := pg_temp.reservation(v_dish);
  insert into sonda_r (caso, resultado) values ('1) con el guardián de hoy: la caja pasa la reserva a la cocina',
    pg_temp.patch(v_cashier, v_o, 'status = ''preparando'''));
end $$;

-- El arreglo que propone el plan: el mismo cuerpo de orders_staff_guard
-- (20261016070000:921) sin 'stock_deferred' en c_staff_columns.
create or replace function public.orders_staff_guard()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
declare
  c_staff_columns constant text[] := array[
    'status', 'payment_status', 'payment_method', 'paid_at', 'payment_verified_at',
    'paid_by', 'stock_restored_at',
    'stock_consumed'];
begin
  if current_user <> 'authenticated' or auth.uid() is null or public.is_admin() then
    return new;
  end if;
  if (to_jsonb(new) - c_staff_columns) is distinct from (to_jsonb(old) - c_staff_columns) then
    raise exception 'El personal solo cambia el estado y el cobro del pedido.' using errcode = '42501';
  end if;
  if new.status is distinct from old.status
     and not public.has_permission('orders.update_status', old.branch_id) then
    raise exception 'No tienes permiso para cambiar el estado de este pedido.' using errcode = '42501';
  end if;
  if (new.payment_status is distinct from old.payment_status
      or new.payment_method is distinct from old.payment_method)
     and not public.has_permission('payments.confirm', old.branch_id) then
    raise exception 'No tienes permiso para registrar cobros en esta sucursal.' using errcode = '42501';
  end if;
  return new;
end $$;

do $$
declare
  v_cashier uuid := (select user_id from public.staff_members where full_name = 'PRUEBA sonda caja'
                      and email like 'sonda-ec7-%' limit 1);
  v_dish    uuid := (select id from public.menu_items where name = 'PRUEBA sonda siete plato' limit 1);
  v_o       uuid;
begin
  v_o := pg_temp.reservation(v_dish);
  insert into sonda_r (caso, resultado) values ('2) con el arreglo del plan: la caja pasa otra reserva a la cocina',
    pg_temp.patch(v_cashier, v_o, 'status = ''preparando'''));
  v_o := pg_temp.reservation(v_dish);
  insert into sonda_r (caso, resultado) values ('3) con el arreglo del plan: la caja pone stock_deferred = false (N3)',
    pg_temp.patch(v_cashier, v_o, 'stock_deferred = false'));
end $$;

select n, caso, resultado from sonda_r order by n;
