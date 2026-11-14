-- =====================================================================
-- Sonda ordenes-permisos-datos-8 · E3, lente «Permisos y datos personales»
-- (O12: el PATCH de orders con los roles del sistema). Solo con
--   node ../herramientas-claude/sonda-rollback.mjs <este archivo>
-- (una transacción que SIEMPRE se deshace). Datos: solo «PRUEBA …».
--
-- Empleado (orders.view), Contabilidad (orders.view + orders.history…) y
-- Encargado de caja (orders.view, orders.update_status, payments.confirm,
-- orders.create, cash.operate), en la sucursal principal, sobre un pedido de
-- hoy sin cobrar en «nueva» y uno cobrado: estado, notas, stock_deferred y
-- la forma de pago (sin cobrar y cobrado).
-- =====================================================================

create or replace function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    case when p_uid is null then ''
         else json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text end, true);
end $$;
create or replace function pg_temp.mk_system_staff(p_key text) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'prueba-roles-' || p_key || '-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA ' || p_key, 'prueba-roles-' || v_id || '@ci.test', 'active', false);
  insert into public.staff_roles (user_id, role_id, branch_id)
  values (v_id, (select id from public.roles where system_key = p_key limit 1),
          (select id from public.branches where is_default limit 1));
  return v_id;
end $$;
create or replace function pg_temp.try_patch(p_uid uuid, p_order uuid, p_set text) returns text
language plpgsql as $$
declare n int; v_res text;
begin
  begin
    perform pg_temp.as_user(p_uid);
    set local role authenticated;
    execute format('update public.orders set %s where id = %L', p_set, p_order);
    get diagnostics n = row_count;
    reset role;
    v_res := case when n = 0 then '0 filas' else 'PASA' end;
    raise exception using errcode = 'P0099';
  exception when sqlstate 'P0099' then null;
            when others then v_res := 'FRENADO: ' || left(sqlerrm, 80);
  end;
  return v_res;
end $$;

do $$
declare
  v_main uuid := (select id from public.branches where is_default limit 1);
  v_new  uuid;
  v_paid uuid;
  w      record;
  c      record;
begin
  perform pg_temp.as_user(null);
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal, total,
                             branch_id, channel, table_number, stock_deferred)
  values ('PRUEBA roles nueva', 'restaurante', 'nueva', 'pendiente', 'efectivo', 8, 8, v_main, 'dine_in', 4, false)
  returning id into v_new;
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal, total,
                             branch_id, channel, table_number, paid_at)
  values ('PRUEBA roles cobrado', 'restaurante', 'entregado', 'pagada', 'efectivo', 8, 8, v_main, 'dine_in', 5, now())
  returning id into v_paid;
  for w in select * from (values ('Empleado', pg_temp.mk_system_staff('employee')),
                                 ('Contabilidad', pg_temp.mk_system_staff('accounting')),
                                 ('Encargado de caja', pg_temp.mk_system_staff('cashier'))) as x(label, uid) loop
    for c in select * from (values ('status nueva → preparando', 'new', 'status = ''preparando'''),
                                   ('notes', 'new', 'notes = ''PRUEBA'''),
                                   ('stock_deferred', 'new', 'stock_deferred = true'),
                                   ('payment_method sin cobrar', 'new', 'payment_method = ''tarjeta'''),
                                   ('payment_method cobrado (F-130)', 'paid', 'payment_method = ''tarjeta''')) as y(label, target, set_clause) loop
      raise notice '% · % → %', w.label, c.label,
        pg_temp.try_patch(w.uid, case c.target when 'new' then v_new else v_paid end, c.set_clause);
    end loop;
  end loop;
end $$;
