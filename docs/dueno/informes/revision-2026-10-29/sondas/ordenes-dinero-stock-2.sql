-- =====================================================================
-- Sonda ordenes-dinero-stock-2 (E3, lente «Dinero y stock», filas O5 y O9)
-- Se corre SOLO con: node ../herramientas-claude/sonda-rollback.mjs <este archivo>
-- (una transacción que siempre se deshace). Datos «PRUEBA …». No envía
-- nada al SRI (ojo.sri_dispatched = '1').
--
-- Qué reproduce:
--  A) F-247: un plato agregado por error a un ticket SIN cobrar no se puede
--     quitar: request_item_removal es solo para pedidos cobrados. Lo único
--     que queda es anular todo (merma) o cobrar primero y pedir «Quitar un
--     plato» (dos pasos, sin «el cliente lo pidió», y su insumo va a merma
--     porque la cocina «empezó»); con la factura ya emitida por el total.
--  B) El 10 % de servicio al agregar platos se redondea por tanda: dos
--     tandas de un plato de 6,25 suman 0,63 + 0,63 = 1,26, mientras que el
--     mismo ticket en una sola tanda lleva round(12,50 × 10 %) = 1,25.
--     (El servicio está en 0 en esta base: se pone en 10 dentro de la sonda.)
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
create or replace function pg_temp.mk_owner() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'sonda-ds2-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
create or replace function pg_temp.ticket(p_dish uuid, p_qty int) returns uuid language plpgsql as $$
declare r jsonb;
begin
  r := public.create_order(
    jsonb_build_object('client_ref', gen_random_uuid(), 'customer_name', 'PRUEBA sonda ticket',
      'order_type', 'restaurante', 'status', 'preparando', 'payment_status', 'pendiente',
      'payment_method', 'efectivo', 'billing_type', 'consumidor_final',
      'branch_id', pg_temp.branch(), 'table_number', 1),
    jsonb_build_array(jsonb_build_object('menu_item_id', p_dish, 'quantity', p_qty)));
  if r->>'ok' is distinct from 'true' then raise exception 'no se creó el ticket: %', r; end if;
  return (r->>'order_id')::uuid;
end $$;
create or replace function pg_temp.append(p_order uuid, p_dish uuid, p_qty int) returns jsonb language sql as $$
  select public.append_order_items(jsonb_build_object('order_id', p_order,
    'items', jsonb_build_array(jsonb_build_object('menu_item_id', p_dish, 'quantity', p_qty))));
$$;
create or replace function pg_temp.money(p_order uuid) returns text language sql as $$
  select format('subtotal=%s servicio=%s total=%s status=%s pago=%s', subtotal, service_charge, total, status, payment_status)
    from public.orders where id = p_order;
$$;

do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  v_entity uuid := (select legal_entity_id from public.branches where id = pg_temp.branch());
  v_dish  uuid;
  v_wrong uuid;
  v_ins   uuid;
  v_ins2  uuid;
  v_t     uuid;
  v_one   uuid;
  v_line  uuid;
  r       jsonb;
  v_req   jsonb;
begin
  perform pg_temp.as_user(null);
  update public.sri_issuer_settings set service_charge_pct = 10 where legal_entity_id = v_entity;
  insert into public.menu_categories (key, label, sort_order) values ('prueba_sonda_dinero_dos', 'PRUEBA sonda ds2', 996);
  insert into public.menu_items (name, category, price, is_active, tax_category)
  values ('PRUEBA ds2 plato', 'prueba_sonda_dinero_dos', 6.25, true, 'general') returning id into v_dish;
  insert into public.menu_items (name, category, price, is_active, tax_category)
  values ('PRUEBA ds2 plato equivocado', 'prueba_sonda_dinero_dos', 9.00, true, 'general') returning id into v_wrong;
  insert into public.inventory_items (name, unit, quantity, avg_cost) values ('PRUEBA ds2 insumo', 'u', 100, 1)
  returning id into v_ins;
  insert into public.inventory_items (name, unit, quantity, avg_cost) values ('PRUEBA ds2 insumo equivocado', 'u', 100, 1)
  returning id into v_ins2;
  insert into public.recipes (menu_item_id, inventory_item_id, quantity_needed) values (v_dish, v_ins, 1);
  insert into public.recipes (menu_item_id, inventory_item_id, quantity_needed) values (v_wrong, v_ins2, 1);

  perform pg_temp.as_user(v_owner);

  -- B) El servicio por tandas frente a una sola tanda.
  v_t := pg_temp.ticket(v_dish, 1);
  raise notice 'B1 ticket con 1 plato de 6,25: %', pg_temp.money(v_t);
  r := pg_temp.append(v_t, v_dish, 1);
  raise notice 'B2 agregado 1 plato más (append_order_items): ok=% · %', r->>'ok', pg_temp.money(v_t);
  v_one := pg_temp.ticket(v_dish, 2);
  raise notice 'B3 el mismo ticket en una sola tanda (2 platos): %', pg_temp.money(v_one);
  raise notice 'B4 10 %% de la base total del ticket por tandas: %',
    (select round(t.bases * 10 / 100, 2) from public.orders o,
            public.sri_lines_totals(o.branch_id, (select jsonb_agg(jsonb_build_object('menu_item_id', i.menu_item_id,
              'quantity', i.quantity, 'subtotal', i.subtotal)) from public.order_items i where i.order_id = o.id), 0) t
      where o.id = v_t);

  -- A) Un plato equivocado agregado a un ticket sin cobrar.
  r := pg_temp.append(v_t, v_wrong, 1);
  raise notice 'A1 agregado por error 1 plato de 9,00: ok=% · % · insumo_equivocado=%',
    r->>'ok', pg_temp.money(v_t), (select quantity from public.inventory_items where id = v_ins2);
  select id into v_line from public.order_items where order_id = v_t and menu_item_id = v_wrong;
  r := public.request_item_removal(jsonb_build_object('order_id', v_t, 'item_id', v_line, 'quantity', 1,
                                                      'reason_code', 'other', 'note', 'PRUEBA se agregó por error'));
  raise notice 'A2 quitarlo SIN cobrar (request_item_removal): %', r;
  -- Lo único que queda: cobrar todo y después pedir que se quite.
  r := public.confirm_payment(jsonb_build_object('order_id', v_t, 'from', 'pendiente',
         'expected_total', (select total from public.orders where id = v_t)::text,
         'payment_method', 'efectivo', 'billing', jsonb_build_object('type', 'consumidor_final')));
  raise notice 'A3 cobrar el ticket con el plato equivocado: ok=% factura=% · %',
    r->>'ok', (select string_agg(i.status::text || ' total=' || i.total || ' propina=' || i.tip, ',')
                 from public.electronic_invoices i where i.order_id = v_t and i.doc_type = '01'), pg_temp.money(v_t);
  r := public.request_item_removal(jsonb_build_object('order_id', v_t, 'item_id', v_line, 'quantity', 1,
                                                      'reason_code', 'customer_request'));
  raise notice 'A4 quitarlo cobrado con «El cliente lo pidió»: %', r;
  v_req := public.request_item_removal(jsonb_build_object('order_id', v_t, 'item_id', v_line, 'quantity', 1,
                                                      'reason_code', 'other', 'note', 'PRUEBA se agregó por error'));
  raise notice 'A5 quitarlo cobrado con «Otro motivo»: %', v_req;
  -- Como si el SRI ya la hubiera autorizado (solo dentro de esta sonda).
  perform pg_temp.as_user(null);
  update public.electronic_invoices set status = 'autorizada' where order_id = v_t and doc_type = '01';
  perform pg_temp.as_user(v_owner);
  v_req := public.request_item_removal(jsonb_build_object('order_id', v_t, 'item_id', v_line, 'quantity', 1,
                                                      'reason_code', 'other', 'note', 'PRUEBA se agregó por error'));
  raise notice 'A5b con la factura autorizada, «Otro motivo»: %', v_req;
  r := public.decide_refund(jsonb_build_object('request_id', v_req->>'request_id', 'approve', true));
  raise notice 'A6 decide_refund: %', r;
  raise notice 'A7 después: % · insumo_equivocado=% movimientos_equivocado=[%] factura=% nota_credito=%',
    pg_temp.money(v_t), (select quantity from public.inventory_items where id = v_ins2),
    (select string_agg(m.kind::text || ' ' || m.quantity, ', ' order by m.at, m.kind) from public.inventory_movements m
      where m.order_id = v_t and m.inventory_item_id = v_ins2),
    (select string_agg(i.status::text || ' total=' || i.total, ',') from public.electronic_invoices i
      where i.order_id = v_t and i.doc_type = '01'),
    (select string_agg(c.status::text || '/' || c.cause::text, ',') from public.credit_note_requests c where c.order_id = v_t);
end $$;
