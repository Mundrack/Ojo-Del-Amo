-- =====================================================================
-- Sonda verif-estados-concurrencia-1 · verificación adversaria de E3
-- (estados-concurrencia-3, el arreglo que propone el revisor) · 29-oct
--
-- El revisor propone cuidar `stock_deferred` sumándolo a las columnas del
-- disparador `trg_orders_stock_guard` (BEFORE UPDATE OF stock_consumed,
-- stock_restored_at, stock_deferred) en vez de sacarlo de c_staff_columns
-- (que rompe el paso normal de la caja, sonda 7). Esta sonda ensaya ESE
-- arreglo dentro de la transacción (se deshace) y mira:
--   1) el camino normal: la caja pasa una reserva de «nueva» a «preparando»
--      (order_status_guard cambia stock_deferred por dentro; un BEFORE
--      UPDATE OF solo se dispara si el UPDATE nombra la columna);
--   2) el PATCH de la caja con stock_deferred = false (N3) → debe frenarse;
--   3) el mismo PATCH con la sesión del dueño → debe frenarse (como
--      stock_consumed hoy);
--   4) el dueño todavía puede avanzar el estado de una reserva.
-- Datos «PRUEBA»; la herramienta sonda-rollback deshace todo, también el
-- disparador ensayado.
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
create or replace function pg_temp.mk_owner() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'sonda-vec1-dueno-' || v_id || '@prueba.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
create or replace function pg_temp.mk_staff(p_key text) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'sonda-vec1-' || v_id || '@prueba.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (tenant_id, user_id, full_name, email, status, must_change_password)
  values (public.current_tenant_id(), v_id, 'PRUEBA sonda caja', 'sonda-vec1-' || v_id || '@prueba.test',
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
  values ('PRUEBA sonda verif uno', 'reserva', 'nueva', 'pendiente', 'efectivo', 10, 10, pg_temp.main(),
          now() + interval '1 hour', 2, true, 'dine_in')
  returning id into v_o;
  insert into public.order_items (order_id, menu_item_id, name, quantity, unit_price, subtotal)
  values (v_o, p_dish, 'PRUEBA sonda verif uno plato', 1, 10, 10);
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
    (select format('status=%s stock_deferred=%s stock_consumed=%s movimientos=%s', status, stock_deferred,
                   coalesce(stock_consumed::text, 'null'),
                   (select count(*) from public.inventory_movements m where m.order_id = p_order))
       from public.orders where id = p_order);
end $$;

-- El arreglo del revisor: el mismo guardián (orders_stock_guard, sin tocar
-- su cuerpo) también sobre stock_deferred.
drop trigger if exists trg_orders_stock_guard on public.orders;
create trigger trg_orders_stock_guard
  before update of stock_consumed, stock_restored_at, stock_deferred on public.orders
  for each row execute function public.orders_stock_guard();

do $$
declare
  v_cashier uuid := pg_temp.mk_staff('cashier');
  v_owner   uuid := pg_temp.mk_owner();
  v_inv     uuid;
  v_dish    uuid;
  v_o       uuid;
  v_q0      numeric;
begin
  perform pg_temp.as_user(null);
  insert into public.inventory_items (name, unit, quantity, avg_cost)
  values ('PRUEBA sonda verif uno insumo', 'u', 20, 1) returning id into v_inv;
  insert into public.menu_categories (key, label, sort_order) values ('prueba_sonda_verif_uno', 'PRUEBA sonda verif uno', 994);
  insert into public.menu_items (name, category, price, is_active, tax_category)
  values ('PRUEBA sonda verif uno plato', 'prueba_sonda_verif_uno', 10, true, 'general') returning id into v_dish;
  insert into public.recipes (menu_item_id, inventory_item_id, quantity_needed) values (v_dish, v_inv, 1);

  -- 1) El camino normal con el arreglo puesto.
  v_o := pg_temp.reservation(v_dish);
  v_q0 := (select quantity from public.inventory_items where id = v_inv);
  insert into sonda_r (caso, resultado) values ('1) con el arreglo: la caja pasa la reserva nueva → preparando',
    pg_temp.patch(v_cashier, v_o, 'status = ''preparando'''));
  insert into sonda_r (caso, resultado) values ('1b) insumo antes → después',
    format('%s → %s', v_q0, (select quantity from public.inventory_items where id = v_inv)));

  -- 2) N3 con el arreglo: la caja pone stock_deferred = false.
  v_o := pg_temp.reservation(v_dish);
  insert into sonda_r (caso, resultado) values ('2) con el arreglo: la caja PATCH stock_deferred = false (N3)',
    pg_temp.patch(v_cashier, v_o, 'stock_deferred = false'));

  -- 3) El dueño, lo mismo.
  insert into sonda_r (caso, resultado) values ('3) con el arreglo: el dueño PATCH stock_deferred = false',
    pg_temp.patch(v_owner, v_o, 'stock_deferred = false'));

  -- 4) El dueño sigue avanzando el estado (y la reserva descuenta).
  insert into sonda_r (caso, resultado) values ('4) con el arreglo: el dueño pasa esa reserva nueva → preparando',
    pg_temp.patch(v_owner, v_o, 'status = ''preparando'''));
end $$;

select n, caso, resultado from sonda_r order by n;
