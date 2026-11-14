-- =====================================================================
-- Sonda ordenes-dinero-stock-1 (E3, lente «Dinero y stock», filas O4 y O6)
-- Se corre SOLO con: node ../herramientas-claude/sonda-rollback.mjs <este archivo>
-- (una transacción que siempre se deshace). Datos «PRUEBA …», sin datos
-- personales. No envía nada al SRI: ojo.sri_dispatched = '1' hace que
-- sri_dispatch_now responda false sin llamar a jobs_post.
--
-- Qué reproduce (N1 del explorador, F-246):
--  A) Una orden de «Nueva orden» guardada sin cobrar nace «preparando»:
--     cancel_order (aun con el motivo «Error al registrar el pedido») responde
--     «La cocina ya empezó»; void_order la anula y TODO lo descontado se va
--     a merma (devolución + merma), aunque nadie cocinó.
--  B) La misma orden cobrada al crearla: cancelar responde lo mismo; anular
--     con «Otro motivo» responde R1 (no se devuelve); revertir no se puede
--     (ya tiene factura); solo «duplicado» o «error del local» la devuelven,
--     y también va todo a merma.
-- =====================================================================
\set ON_ERROR_STOP on
select set_config('ojo.sri_dispatched', '1', true);

create or replace function pg_temp.branch() returns uuid language sql stable as $$
  select id from public.branches where is_default and tenant_id = public.current_tenant_id() limit 1;
$$;
-- Claims con la contraseña de hace 30 s y una sesión viva (recent_password_auth).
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
create or replace function pg_temp.mk_owner() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'sonda-ds1-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- El p_order que arma buildAdminOrderPayload (lib/order-payload-pure.ts:207-236)
-- para una mesa: status «preparando» siempre (F-246); cobrado o no.
create or replace function pg_temp.panel_order(p_dish uuid, p_qty int, p_paid boolean) returns jsonb
language sql as $$
  select public.create_order(
    jsonb_build_object('client_ref', gen_random_uuid(), 'customer_name', 'PRUEBA sonda mesa',
      'order_type', 'restaurante', 'status', 'preparando',
      'payment_status', case when p_paid then 'pagada' else 'pendiente' end,
      'payment_method', 'efectivo', 'billing_type', 'consumidor_final',
      'branch_id', pg_temp.branch(), 'table_number', 1),
    jsonb_build_array(jsonb_build_object('menu_item_id', p_dish, 'quantity', p_qty)));
$$;
create or replace function pg_temp.moves(p_order uuid) returns text language sql as $$
  select coalesce(string_agg(m.kind::text || ' ' || m.quantity::text, ', ' order by m.at, m.kind), '(ninguno)')
    from public.inventory_movements m where m.order_id = p_order;
$$;

create temp table t (k text primary key, v text);

do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  v_dish  uuid;
  v_ins   uuid;
  r       jsonb;
  v_u     uuid;
  v_p     uuid;
  v_req   jsonb;
begin
  perform pg_temp.as_user(null);
  insert into public.menu_categories (key, label, sort_order) values ('prueba_sonda_dinero_uno', 'PRUEBA sonda ds1', 997);
  insert into public.menu_items (name, category, price, is_active, tax_category)
  values ('PRUEBA ds1 plato', 'prueba_sonda_dinero_uno', 10.00, true, 'general') returning id into v_dish;
  insert into public.inventory_items (name, unit, quantity, avg_cost)
  values ('PRUEBA ds1 insumo', 'u', 100, 1) returning id into v_ins;
  insert into public.recipes (menu_item_id, inventory_item_id, quantity_needed) values (v_dish, v_ins, 1);

  perform pg_temp.as_user(v_owner);

  -- A) Guardada sin cobrar, registrada por error.
  r := pg_temp.panel_order(v_dish, 2, false);
  v_u := (r->>'order_id')::uuid;
  raise notice 'A1 create_order (sin cobrar): ok=% status=% stock_insumo=% stock_consumed=%',
    r->>'ok', (select status from public.orders where id = v_u),
    (select quantity from public.inventory_items where id = v_ins),
    (select stock_consumed from public.orders where id = v_u);
  r := public.cancel_order(jsonb_build_object('order_id', v_u, 'reason_code', 'entry_error'));
  raise notice 'A2 cancel_order(entry_error = «Error al registrar el pedido»): %', r;
  r := public.void_order(jsonb_build_object('order_id', v_u, 'reason_code', 'other',
                                            'note', 'PRUEBA registrada por error, no se preparó'));
  raise notice 'A3 void_order(other): %', r;
  raise notice 'A4 después de anular: stock_insumo=% (antes de crear: 100) movimientos=[%] status=% stock_restored_at_puesto=%',
    (select quantity from public.inventory_items where id = v_ins), pg_temp.moves(v_u),
    (select status from public.orders where id = v_u),
    (select stock_restored_at is not null from public.orders where id = v_u);

  -- B) Cobrada al crearla (efectivo; Caja está apagada en esta base).
  r := pg_temp.panel_order(v_dish, 2, true);
  v_p := (r->>'order_id')::uuid;
  -- orders_auto_invoice es diferido (sale al confirmar la transacción de
  -- create_order); como esta sonda nunca confirma, se dispara aquí como lo
  -- hace confirm_payment (set constraints … immediate).
  set constraints public.trg_orders_auto_invoice immediate;
  set constraints public.trg_orders_auto_invoice deferred;
  raise notice 'B1 create_order (cobrada): ok=% status=% payment=% factura=% stock_insumo=%',
    r->>'ok', (select status from public.orders where id = v_p),
    (select payment_status from public.orders where id = v_p),
    (select string_agg(i.status::text, ',') from public.electronic_invoices i where i.order_id = v_p and i.doc_type = '01'),
    (select quantity from public.inventory_items where id = v_ins);
  r := public.cancel_order(jsonb_build_object('order_id', v_p, 'reason_code', 'entry_error'));
  raise notice 'B2 cancel_order(entry_error): %', r;
  r := public.void_order(jsonb_build_object('order_id', v_p, 'reason_code', 'other',
                                            'note', 'PRUEBA cobrada por error'));
  raise notice 'B3 void_order(other): %', r;
  r := public.request_revert(jsonb_build_object('order_id', v_p, 'reason_code', 'marked_by_mistake'));
  raise notice 'B4 request_revert(marked_by_mistake): %', r;
  r := public.request_refund(jsonb_build_object('order_id', v_p, 'reason_code', 'entry_error'));
  raise notice 'B5 request_refund(entry_error): %', r;
  v_req := public.request_refund(jsonb_build_object('order_id', v_p, 'reason_code', 'duplicate'));
  raise notice 'B6 request_refund(duplicate): %', v_req;
  r := public.decide_refund(jsonb_build_object('request_id', v_req->>'request_id', 'approve', true));
  raise notice 'B7 decide_refund (el dueño decide lo suyo): %', r;
  raise notice 'B8 después: status=% payment=% stock_insumo=% movimientos=[%] solicitud_nota_credito=%',
    (select status from public.orders where id = v_p), (select payment_status from public.orders where id = v_p),
    (select quantity from public.inventory_items where id = v_ins), pg_temp.moves(v_p),
    (select string_agg(c.status::text || '/' || c.cause::text, ',') from public.credit_note_requests c where c.order_id = v_p);
end $$;
