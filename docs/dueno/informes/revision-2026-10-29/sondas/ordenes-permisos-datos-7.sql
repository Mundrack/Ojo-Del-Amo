-- =====================================================================
-- Sonda ordenes-permisos-datos-7 · E3, lente «Permisos y datos personales»
-- (O12 y O13: ¿el arreglo que propone el plan cierra N3 sin romper 4.4?).
-- Solo con
--   node ../herramientas-claude/sonda-rollback.mjs <este archivo>
-- (una transacción que SIEMPRE se deshace: los cambios de función, de
-- disparador y de permisos de abajo viven solo dentro de ella y cada
-- variante, además, en su propio subbloque deshecho). Datos: «PRUEBA …».
--
-- Para cada variante, con reservas nuevas (3 platos, 1 de un insumo con 10):
--   (i)  la cocina (orders.view + orders.update_status) empieza la reserva
--        por la API: debe pasar y descontar 3 (4.4, verificar-reserva-stock §2);
--   (ii) la cocina hace PATCH stock_deferred = false (N3): debe frenarse;
--   (iii) el dueño hace PATCH de cash_session_id y de customer_id (N2, inv. 7).
-- Variantes: V0 hoy · VA el plan (sacar stock_deferred de c_staff_columns de
-- orders_staff_guard) · VB stock_deferred en la lista UPDATE OF de
-- trg_orders_stock_guard · VC UPDATE de orders solo en la columna status
-- para authenticated (permiso por columna).
-- =====================================================================

create or replace function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    case when p_uid is null then ''
         else json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text end, true);
end $$;
create or replace function pg_temp.patch(p_uid uuid, p_order uuid, p_set text) returns text
language plpgsql as $$
declare n int;
begin
  perform pg_temp.as_user(p_uid);
  set local role authenticated;
  execute format('update public.orders set %s where id = %L', p_set, p_order);
  get diagnostics n = row_count;
  reset role;
  perform pg_temp.as_user(null);
  return 'pasa (' || n || ')';
exception when others then
  return 'FRENADO ' || sqlstate || ': ' || left(sqlerrm, 90);
end $$;
create or replace function pg_temp.reserve(p_owner uuid, p_dish uuid) returns uuid language plpgsql as $$
declare v_r jsonb;
begin
  perform pg_temp.as_user(p_owner);
  v_r := public.create_order(jsonb_build_object('customer_name', 'PRUEBA reserva arreglo', 'order_type', 'reserva',
           'payment_method', 'transferencia', 'reservation_at', now() + interval '2 days', 'people_count', 2),
         jsonb_build_array(jsonb_build_object('menu_item_id', p_dish, 'quantity', 3)));
  perform pg_temp.as_user(null);
  if v_r->>'order_id' is null then raise exception 'PRUEBA: no se creó la reserva: %', v_r; end if;
  return (v_r->>'order_id')::uuid;
end $$;
-- Corre (i), (ii) y (iii) y lo imprime con la etiqueta de la variante.
create or replace function pg_temp.run(p_label text, p_owner uuid, p_cook uuid, p_client uuid, p_dish uuid,
                                       p_item uuid, p_paid uuid) returns void language plpgsql as $$
declare v_a uuid := pg_temp.reserve(p_owner, p_dish); v_b uuid := pg_temp.reserve(p_owner, p_dish);
        v_q0 numeric := (select quantity from public.inventory_items where id = p_item);
        v_i text; v_ii text; v_iii text; v_iv text;
begin
  v_i := pg_temp.patch(p_cook, v_a, 'status = ''preparando''');
  v_ii := pg_temp.patch(p_cook, v_b, 'stock_deferred = false');
  v_iii := pg_temp.patch(p_owner, p_paid, 'cash_session_id = null');
  v_iv := pg_temp.patch(p_owner, p_paid, format('customer_id = %L', p_client));
  raise notice '% · (i) la cocina empieza la reserva: % y el stock bajó % · (ii) PATCH stock_deferred: % · (iii) dueño cash_session_id: % · customer_id: %',
    p_label, v_i, v_q0 - (select quantity from public.inventory_items where id = p_item), v_ii, v_iii, v_iv;
end $$;

do $$
declare
  v_owner  uuid := gen_random_uuid();
  v_cook   uuid := gen_random_uuid();
  v_client uuid := gen_random_uuid();
  v_role   uuid;
  v_dish   uuid;
  v_item   uuid;
  v_paid   uuid;
  v_main   uuid := (select id from public.branches where is_default limit 1);
begin
  perform pg_temp.as_user(null);
  insert into auth.users (id, email) values (v_owner, 'prueba-arreglo-duenio-' || v_owner || '@ci.test'),
                                            (v_cook, 'prueba-arreglo-cocina-' || v_cook || '@ci.test'),
                                            (v_client, 'prueba-arreglo-cliente-' || v_client || '@ci.test');
  update public.profiles set role = 'admin' where id = v_owner;
  update public.profiles set role = 'personal' where id = v_cook;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_cook, 'PRUEBA cocina arreglo', 'prueba-arreglo-cocina-' || v_cook || '@ci.test', 'active', false);
  insert into public.roles (name) values ('PRUEBA rol arreglo ' || v_cook) returning id into v_role;
  insert into public.role_permissions (role_id, permission_key) values (v_role, 'orders.view'), (v_role, 'orders.update_status');
  insert into public.staff_roles (user_id, role_id, branch_id) values (v_cook, v_role, v_main);
  insert into public.menu_items (name, category, price, is_active)
  values ('PRUEBA plato arreglo', (select category from public.menu_items where is_active order by id limit 1), 6.00, true)
  returning id into v_dish;
  insert into public.inventory_items (name, unit, quantity, avg_cost) values ('PRUEBA insumo arreglo', 'kg', 100, 2)
  returning id into v_item;
  insert into public.recipes (menu_item_id, inventory_item_id, quantity_needed) values (v_dish, v_item, 1);
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal, total,
                             branch_id, created_by, channel, paid_at, paid_by, table_number)
  values ('PRUEBA cobro arreglo', 'restaurante', 'entregado', 'pagada', 'efectivo', 12, 12, v_main, v_owner,
          'dine_in', now(), v_owner, 2)
  returning id into v_paid;

  -- V0: hoy.
  begin
    perform pg_temp.run('V0 hoy', v_owner, v_cook, v_client, v_dish, v_item, v_paid);
    raise exception using errcode = 'P0099';
  exception when sqlstate 'P0099' then null; end;

  -- VA: el arreglo del plan (stock_deferred fuera de c_staff_columns).
  begin
    execute $q$
      create or replace function public.orders_staff_guard()
       returns trigger language plpgsql set search_path to 'public' as $f$
      declare
        c_staff_columns constant text[] := array[
          'status', 'payment_status', 'payment_method', 'paid_at', 'payment_verified_at',
          'paid_by', 'stock_restored_at', 'stock_consumed'];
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
      end $f$ $q$;
    perform pg_temp.run('VA plan', v_owner, v_cook, v_client, v_dish, v_item, v_paid);
    raise exception using errcode = 'P0099';
  exception when sqlstate 'P0099' then null; end;

  -- VB: stock_deferred en la lista UPDATE OF de trg_orders_stock_guard.
  begin
    execute 'drop trigger trg_orders_stock_guard on public.orders';
    execute 'create trigger trg_orders_stock_guard before update of stock_consumed, stock_restored_at, stock_deferred'
         || ' on public.orders for each row execute function public.orders_stock_guard()';
    perform pg_temp.run('VB disparador', v_owner, v_cook, v_client, v_dish, v_item, v_paid);
    raise exception using errcode = 'P0099';
  exception when sqlstate 'P0099' then null; end;

  -- VC: UPDATE por columna, solo status, para authenticated.
  begin
    execute 'revoke update on public.orders from anon, authenticated';
    execute 'grant update (status) on public.orders to authenticated';
    perform pg_temp.run('VC permiso por columna', v_owner, v_cook, v_client, v_dish, v_item, v_paid);
    raise exception using errcode = 'P0099';
  exception when sqlstate 'P0099' then null; end;

  raise notice 'Al final (todo deshecho): orders_staff_guard tiene stock_deferred: % · authenticated tiene UPDATE en toda la tabla: %',
    position('stock_deferred' in pg_get_functiondef('public.orders_staff_guard'::regproc)) > 0,
    has_table_privilege('authenticated', 'public.orders', 'UPDATE');
end $$;
