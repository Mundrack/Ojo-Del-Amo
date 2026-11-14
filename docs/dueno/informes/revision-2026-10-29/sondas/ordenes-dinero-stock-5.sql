-- =====================================================================
-- Sonda ordenes-dinero-stock-5 (E3, lente «Dinero y stock», fila O21)
-- Se corre SOLO con: node ../herramientas-claude/sonda-rollback.mjs <este archivo>
-- (una transacción que siempre se deshace). Datos «PRUEBA …». Enciende
-- Caja (module_caja) SOLO dentro de la transacción; no envía nada al SRI.
--
-- Qué reproduce: con Caja encendida, una cajera (cash.operate, orders.create,
-- payments.confirm, orders.update_status; sin orders.adjust) abre su turno y
-- guarda una mesa sin cobrar (desde F-246 nace «preparando»). Al contar la
-- caja: «Tienes pedidos sin cobrar ni cancelar: ciérralos antes…». El manual
-- de Caja dice «Cobra o cancela esos pedidos», pero cancelar ya no se puede
-- («La cocina ya empezó») y anular pide orders.adjust (y manda todo a merma):
-- la cajera queda sin cerrar hasta que la mesa pague o alguien con
-- cash.supervise fuerce el cierre.
-- =====================================================================
\set ON_ERROR_STOP on
select set_config('ojo.sri_dispatched', '1', true);

create or replace function pg_temp.branch() returns uuid language sql stable as $$
  select id from public.branches where is_default and tenant_id = public.current_tenant_id() limit 1;
$$;
create or replace function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
declare v_session uuid;
begin
  if p_uid is null then
    perform set_config('request.jwt.claims', '', true);
    return;
  end if;
  select id into v_session from auth.sessions where user_id = p_uid limit 1;
  if v_session is null then
    v_session := gen_random_uuid();
    insert into auth.sessions (id, user_id, created_at, updated_at, aal) values (v_session, p_uid, now(), now(), 'aal1');
  end if;
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2', 'session_id', v_session,
      'amr', jsonb_build_array(jsonb_build_object('method', 'password',
                                                   'timestamp', floor(extract(epoch from now())) - 30)))::text,
    true);
end $$;
create or replace function pg_temp.mk_staff(p_keys text[]) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid(); v_role uuid; k text;
begin
  insert into auth.users (id, email) values (v_id, 'sonda-ds5-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA cajera sonda', 'sonda-ds5-' || v_id || '@ci.test', 'active', false);
  insert into public.roles (name) values ('PRUEBA rol sonda ' || v_id) returning id into v_role;
  foreach k in array p_keys loop
    insert into public.role_permissions (role_id, permission_key) values (v_role, k);
  end loop;
  insert into public.staff_roles (user_id, role_id, branch_id) values (v_id, v_role, pg_temp.branch());
  return v_id;
end $$;

do $$
declare
  v_cashier uuid := pg_temp.mk_staff(array['orders.view', 'orders.create', 'orders.update_status',
                                           'payments.confirm', 'cash.operate']);
  v_dish uuid;
  v_reg  uuid := (select r.id from public.cash_registers r where r.branch_id = pg_temp.branch() and r.kind = 'pos'
                   and r.active order by r.created_at limit 1);
  v_t    uuid;
  r      jsonb;
begin
  perform pg_temp.as_user(null);
  update public.module_switches set enabled = true where key = 'module_caja' and tenant_id = public.current_tenant_id();
  insert into public.menu_categories (key, label, sort_order) values ('prueba_sonda_dinero_cinco', 'PRUEBA sonda ds5', 994);
  insert into public.menu_items (name, category, price, is_active, tax_category)
  values ('PRUEBA ds5 plato', 'prueba_sonda_dinero_cinco', 7.00, true, 'general') returning id into v_dish;

  perform pg_temp.as_user(v_cashier);
  r := public.open_cash_session(jsonb_build_object('register_id', v_reg, 'opening_float', 20));
  raise notice '1 abrir turno: %', r - 'id';
  r := public.create_order(
    jsonb_build_object('client_ref', gen_random_uuid(), 'customer_name', 'PRUEBA sonda mesa abierta',
      'order_type', 'restaurante', 'status', 'preparando', 'payment_status', 'pendiente',
      'payment_method', 'efectivo', 'billing_type', 'consumidor_final',
      'branch_id', pg_temp.branch(), 'table_number', 1),
    jsonb_build_array(jsonb_build_object('menu_item_id', v_dish, 'quantity', 1)));
  v_t := (r->>'order_id')::uuid;
  raise notice '2 «Guardar sin cobrar» de la mesa: ok=% status=%', r->>'ok', (select status from public.orders where id = v_t);
  r := public.submit_cash_count(jsonb_build_object('counted', 20));
  raise notice '3 contar la caja: %', r;
  r := public.cancel_order(jsonb_build_object('order_id', v_t, 'reason_code', 'other', 'note', 'PRUEBA cerrar el turno'));
  raise notice '4 cancelar la mesa para poder cerrar: %', r;
  r := public.void_order(jsonb_build_object('order_id', v_t, 'reason_code', 'other', 'note', 'PRUEBA cerrar el turno'));
  raise notice '5 anularla (sin orders.adjust): %', r;
end $$;
