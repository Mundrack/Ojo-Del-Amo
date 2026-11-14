-- =====================================================================
-- P6a · Quitar un plato con devolución, en dos pasos · F-24 · pruebas
-- como postgres (CI; migración 20261016060000). Cada bloque va en una
-- transacción que se deshace.
--
-- 1) Antes de la cocina (R2): la caja pide quitar 1 de 2 con «el cliente lo
--    pidió»; quien pidió no lo autoriza; un gerente con payments.refund y
--    orders.adjust sí. La línea y el total bajan, el stock vuelve, la
--    devolución queda parcial (sin movimiento: el turno del cobro sigue
--    abierto) y cuenta en las alertas de quien la pidió.
-- 2) Con la cocina empezada (R1): por arrepentimiento no; por falla del
--    restaurante sí, y lo hecho es merma. Una línea quitada entera queda
--    «quitada» a 0 (R6). Quitar el último plato es cancelar. Un gerente sin
--    orders.adjust no autoriza.
-- 3) Con el turno del cobro cerrado, el efectivo sale del turno de quien
--    pide (un movimiento) y el asiento salda «valores por devolver».
-- 4) La factura: sin autorizar, o con datos del cliente y anterior a P6b,
--    bloquea; a consumidor final se puede, y en los libros la venta y el IVA
--    se quedan y lo devuelto es pérdida (F-24). Igual con una devolución
--    completa.
-- 5) P6b (migración 20261016120000): con factura con datos, quitar un plato
--    pide su nota de crédito parcial; la nota acredita solo esa unidad, con
--    sus líneas y totales, y en los libros cubre lo devuelto; las notas no
--    pasan la factura; cancelar después pide una por lo que queda, y con
--    eso la factura queda acreditada entera.
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_user(p_uid uuid, p_session uuid) returns void
language sql as $$
  select set_config('request.jwt.claims',
    jsonb_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal1', 'session_id', p_session,
      'amr', jsonb_build_array(jsonb_build_object('method', 'password',
                                                   'timestamp', floor(extract(epoch from now())))))::text,
    true);
$$;
create or replace function pg_temp.nobody() returns void language sql as $$
  select set_config('request.jwt.claims', '', true);
$$;
create or replace function pg_temp.mk_owner() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'quitar-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
create or replace function pg_temp.mk_staff(p_keys text[]) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid(); v_role uuid; k text;
begin
  insert into auth.users (id, email) values (v_id, 'quitar-staff-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA personal', 'quitar-staff-' || v_id || '@ci.test', 'active', false);
  insert into public.roles (name) values ('PRUEBA rol ' || v_id) returning id into v_role;
  foreach k in array p_keys loop
    insert into public.role_permissions (role_id, permission_key) values (v_role, k);
  end loop;
  insert into public.staff_roles (user_id, role_id, branch_id)
  values (v_id, v_role, (select id from public.branches where is_default));
  return v_id;
end $$;
create or replace function pg_temp.sess(p_uid uuid) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.sessions (id, user_id, created_at, updated_at, aal) values (v_id, p_uid, now(), now(), 'aal1');
  return v_id;
end $$;
create or replace function pg_temp.shift(p_owner uuid, p_open boolean) returns uuid language plpgsql as $$
declare v_id uuid;
begin
  insert into public.cash_sessions (cash_register_id, branch_id, opened_by, opening_float, status,
                                    expected_cash, counted_cash, closed_at, closed_by)
  select r.id, b.id, p_owner, 10,
         case when p_open then 'open' else 'closed' end,
         case when p_open then null else 0 end, case when p_open then null else 0 end,
         case when p_open then null else now() end, case when p_open then null else p_owner end
    from public.branches b join public.cash_registers r on r.branch_id = b.id and r.kind = 'pos'
   where b.is_default
   order by r.created_at limit 1
  returning id into v_id;
  return v_id;
end $$;
-- Dos platos activos, con precio y sin receta, a los que se les pone una
-- receta de prueba (0,5 y 1 de dos insumos con 20 en stock a 2,00).
create or replace function pg_temp.kitchen() returns jsonb language plpgsql as $$
declare v_a uuid; v_b uuid; v_ia uuid; v_ib uuid;
begin
  select m.id into v_a from public.menu_items m
   where m.is_active and m.price > 0 and not exists (select 1 from public.recipes r where r.menu_item_id = m.id)
   order by m.price, m.id limit 1;
  select m.id into v_b from public.menu_items m
   where m.is_active and m.price > 0 and m.id <> v_a
     and not exists (select 1 from public.recipes r where r.menu_item_id = m.id)
   order by m.price, m.id limit 1;
  -- La siembra de B5 pone recetas a toda la carta: dos de prueba, que se deshacen.
  if v_a is null then
    insert into public.menu_items (name, category, price, is_active)
    values ('PRUEBA plato A', (select category from public.menu_items where is_active order by id limit 1), 3.00, true)
    returning id into v_a;
  end if;
  if v_b is null then
    insert into public.menu_items (name, category, price, is_active)
    values ('PRUEBA plato B', (select category from public.menu_items where is_active order by id limit 1), 5.00, true)
    returning id into v_b;
  end if;
  insert into public.inventory_items (name, unit, quantity, avg_cost) values ('PRUEBA insumo A', 'kg', 20, 2) returning id into v_ia;
  insert into public.inventory_items (name, unit, quantity, avg_cost) values ('PRUEBA insumo B', 'kg', 20, 2) returning id into v_ib;
  insert into public.recipes (menu_item_id, inventory_item_id, quantity_needed) values (v_a, v_ia, 0.5), (v_b, v_ib, 1);
  return jsonb_build_object('a', v_a, 'b', v_b, 'ia', v_ia, 'ib', v_ib);
end $$;
-- Un pedido de 2 A y 1 B (create_order descuenta el stock), cobrado en
-- efectivo en ese turno.
create or replace function pg_temp.paid_order(p_owner uuid, p_sess uuid, p_k jsonb, p_shift uuid) returns uuid
language plpgsql as $$
declare v_r jsonb; v_id uuid;
begin
  perform pg_temp.as_user(p_owner, p_sess);
  v_r := public.create_order(jsonb_build_object('customer_name', 'PRUEBA quitar', 'order_type', 'para_llevar',
           'payment_method', 'efectivo'),
         jsonb_build_array(jsonb_build_object('menu_item_id', p_k->>'a', 'quantity', 2),
                           jsonb_build_object('menu_item_id', p_k->>'b', 'quantity', 1)));
  v_id := (v_r->>'order_id')::uuid;
  if v_id is null then raise exception 'no se creó el pedido: %', v_r; end if;
  perform pg_temp.nobody();
  update public.orders set payment_status = 'pagada', paid_at = now(), cash_session_id = p_shift where id = v_id;
  return v_id;
end $$;
create or replace function pg_temp.line(p_order uuid, p_dish text) returns uuid language sql as $$
  select id from public.order_items where order_id = p_order and menu_item_id = p_dish::uuid;
$$;
create or replace function pg_temp.ask(p_order uuid, p_line uuid, p_qty int, p_code text) returns jsonb
language sql as $$
  select public.request_item_removal(jsonb_build_object('order_id', p_order, 'item_id', p_line,
                                                        'quantity', p_qty, 'reason_code', p_code));
$$;
create or replace function pg_temp.decide(p_req jsonb, p_approve boolean) returns jsonb language sql as $$
  select public.decide_refund(jsonb_build_object('request_id', p_req->>'request_id', 'approve', p_approve,
                                                 'note', case when p_approve then null else 'PRUEBA no' end));
$$;
create or replace function pg_temp.stock(p_item text) returns numeric language sql as $$
  select quantity from public.inventory_items where id = p_item::uuid;
$$;

-- 1) Antes de la cocina (R2)
begin;
do $$
declare
  v_owner   uuid := pg_temp.mk_owner();
  v_osess   uuid := pg_temp.sess(v_owner);
  v_cashier uuid := pg_temp.mk_staff(array['orders.view', 'payments.confirm']);
  v_csess   uuid := pg_temp.sess(v_cashier);
  v_manager uuid := pg_temp.mk_staff(array['orders.view', 'payments.refund', 'orders.adjust']);
  v_msess   uuid := pg_temp.sess(v_manager);
  v_k       jsonb := pg_temp.kitchen();
  v_shift   uuid;
  v_order   uuid;
  v_total   numeric;
  v_line    public.order_items%rowtype;
  v_req     jsonb;
  v_r       jsonb;
begin
  v_shift := pg_temp.shift(v_cashier, true);
  v_order := pg_temp.paid_order(v_owner, v_osess, v_k, v_shift);
  v_total := (select total from public.orders where id = v_order);
  select * into v_line from public.order_items where id = pg_temp.line(v_order, v_k->>'a');

  perform pg_temp.as_user(v_cashier, v_csess);
  v_req := pg_temp.ask(v_order, v_line.id, 1, 'customer_request');
  if v_req->>'ok' <> 'true' then raise exception '1) antes de la cocina se pide: %', v_req; end if;
  v_r := pg_temp.decide(v_req, true);
  if v_r->>'error' <> 'forbidden' then raise exception '1) quien pidió no autoriza: %', v_r; end if;
  raise notice '1) la caja pide quitar 1 de 2 (R2); quien pidió no lo autoriza · ok';

  perform pg_temp.as_user(v_manager, v_msess);
  v_r := pg_temp.decide(v_req, true);
  if v_r->>'ok' <> 'true' then raise exception '1) el gerente autoriza: %', v_r; end if;
  if (select quantity from public.order_items where id = v_line.id) <> 1
     or (select subtotal from public.order_items where id = v_line.id) <> round(v_line.unit_price, 2)
     or (select total from public.orders where id = v_order) <> v_total - (v_req->>'amount')::numeric
     or (v_req->>'amount')::numeric <> v_line.subtotal - round(v_line.unit_price, 2)
     or pg_temp.stock(v_k->>'ia') <> 20 - 1.0 + 0.5
     or (select (stock_consumed->>(v_k->>'ia'))::numeric from public.orders where id = v_order) <> 0.5
     or (select count(*) from public.order_refunds where order_id = v_order and kind = 'partial'
           and amount = (v_req->>'amount')::numeric and cash_movement_id is null) <> 1
     or (select count(*) from public.order_adjustments where order_id = v_order and kind = 'removal'
           and status = 'aplicado' and quantity = 1) <> 1
     or (select payment_status from public.orders where id = v_order) <> 'pagada' then
    raise exception '1) quitar 1 de 2: la línea, el total, el stock, la devolución parcial y el ajuste';
  end if;
  if not exists (select 1 from public.cash_voids(now() - interval '1 hour') v
                  where v.kind = 'plato_quitado' and v.order_id = v_order and v.person = v_cashier
                    and v.total = (v_req->>'amount')::numeric) then
    raise exception '1) la devolución en efectivo cuenta en las alertas de quien la pidió';
  end if;
  raise notice '1) autorizado: la línea y el total bajan, el stock vuelve, devolución parcial y alerta · ok';
end $$;
rollback;

-- 2) Con la cocina empezada (R1)
begin;
do $$
declare
  v_owner   uuid := pg_temp.mk_owner();
  v_osess   uuid := pg_temp.sess(v_owner);
  v_cashier uuid := pg_temp.mk_staff(array['orders.view', 'payments.confirm']);
  v_csess   uuid := pg_temp.sess(v_cashier);
  v_half    uuid := pg_temp.mk_staff(array['orders.view', 'payments.refund']);
  v_hsess   uuid := pg_temp.sess(v_half);
  v_k       jsonb := pg_temp.kitchen();
  v_order   uuid;
  v_b       uuid;
  v_a       uuid;
  v_req     jsonb;
  v_r       jsonb;
begin
  v_order := pg_temp.paid_order(v_owner, v_osess, v_k, pg_temp.shift(v_cashier, true));
  v_a := pg_temp.line(v_order, v_k->>'a');
  v_b := pg_temp.line(v_order, v_k->>'b');
  update public.orders set status = 'preparando' where id = v_order;

  perform pg_temp.as_user(v_cashier, v_csess);
  v_r := pg_temp.ask(v_order, v_b, 1, 'customer_request');
  if v_r->>'error' <> 'invalid_state' then raise exception '2) R1: por arrepentimiento no: %', v_r; end if;
  v_req := pg_temp.ask(v_order, v_b, 1, 'defective_not_replaceable');
  if v_req->>'ok' <> 'true' then raise exception '2) por falla del restaurante sí: %', v_req; end if;
  perform pg_temp.as_user(v_half, v_hsess);
  v_r := pg_temp.decide(v_req, true);
  if v_r->>'error' <> 'forbidden' then raise exception '2) sin orders.adjust no autoriza: %', v_r; end if;
  perform pg_temp.as_user(v_owner, v_osess);
  v_r := pg_temp.decide(v_req, true);
  if v_r->>'ok' <> 'true' or (v_r->>'waste')::boolean is not true then
    raise exception '2) el dueño autoriza y lo hecho es merma: %', v_r;
  end if;
  if (select line_kind from public.order_items where id = v_b) <> 'quitada'
     or (select subtotal from public.order_items where id = v_b) <> 0
     or not exists (select 1 from public.inventory_movements m where m.order_id = v_order
                     and m.inventory_item_id = (v_k->>'ib')::uuid and m.kind = 'merma' and m.quantity = -1)
     or pg_temp.stock(v_k->>'ib') <> 19 then
    raise exception '2) la línea entera queda «quitada» a 0 y lo hecho es merma (el stock no vuelve)';
  end if;
  raise notice '2) R1: por arrepentimiento no; por falla sí, con merma; sin orders.adjust no; la línea queda «quitada» · ok';

  perform pg_temp.as_user(v_cashier, v_csess);
  v_req := pg_temp.ask(v_order, v_a, 1, 'defective_not_replaceable');
  perform pg_temp.as_user(v_owner, v_osess);
  v_r := pg_temp.decide(v_req, true);
  perform pg_temp.as_user(v_cashier, v_csess);
  v_r := pg_temp.ask(v_order, v_a, 1, 'defective_not_replaceable');
  if v_r->>'error' <> 'invalid_state' or v_r->>'message' not like '%Cancelar pedido%' then
    raise exception '2) quitar el último plato es cancelar: %', v_r;
  end if;
  raise notice '2) quitar el último plato es cancelar el pedido · ok';
end $$;
rollback;

-- 3) Turno del cobro cerrado: el efectivo sale del turno de quien pide
begin;
do $$
declare
  v_owner   uuid := pg_temp.mk_owner();
  v_osess   uuid := pg_temp.sess(v_owner);
  v_cashier uuid := pg_temp.mk_staff(array['orders.view', 'payments.confirm']);
  v_csess   uuid := pg_temp.sess(v_cashier);
  v_k       jsonb := pg_temp.kitchen();
  v_open    uuid;
  v_order   uuid;
  v_req     jsonb;
  v_r       jsonb;
  v_t       jsonb;
  v_amount  numeric;
begin
  v_order := pg_temp.paid_order(v_owner, v_osess, v_k, pg_temp.shift(v_owner, false));
  v_open := pg_temp.shift(v_cashier, true);
  perform pg_temp.as_user(v_cashier, v_csess);
  v_req := pg_temp.ask(v_order, pg_temp.line(v_order, v_k->>'a'), 1, 'customer_request');
  v_amount := (v_req->>'amount')::numeric;
  perform pg_temp.as_user(v_owner, v_osess);
  v_r := pg_temp.decide(v_req, true);
  if v_r->>'ok' <> 'true' or (v_r->>'cash_movement')::boolean is not true
     or not exists (select 1 from public.cash_movements m where m.session_id = v_open and m.kind = 'refund'
                     and m.amount = v_amount and m.created_by = v_cashier) then
    raise exception '3) el efectivo sale del turno abierto de quien pidió: %', v_r;
  end if;
  v_t := public.acct_order_target(v_order);
  if (select sum((l->>'amt')::numeric) from jsonb_array_elements(v_t->'lines') l where l->>'key' = 'customer_refunds_payable') <> -v_amount
     or (select sum((l->>'amt')::numeric) from jsonb_array_elements(v_t->'lines') l where l->>'key' = 'cash_on_hand')
          <> (select total from public.orders where id = v_order) + v_amount
     or (select sum((l->>'amt')::numeric) from jsonb_array_elements(v_t->'lines') l) <> 0 then
    raise exception '3) el asiento: entró el total de antes y «valores por devolver» lo salda: %', v_t->'lines';
  end if;
  raise notice '3) turno del cobro cerrado: movimiento en el turno de quien pide y el asiento cuadra · ok';
end $$;
rollback;

-- 4) La factura: bloqueos (P6b) y F-24
create or replace function pg_temp.billing_ready() returns void language plpgsql as $$
declare
  v_branch   uuid := (select id from public.branches where is_default limit 1);
  v_entity   uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_register uuid := (select id from public.cash_registers
                       where branch_id = (select id from public.branches where is_default limit 1)
                         and kind = 'pos' and active order by created_at limit 1);
  v_estab    uuid;
begin
  insert into public.module_switches (key, enabled) values ('module_facturacion', true)
  on conflict (tenant_id, key) do update set enabled = true;
  update public.legal_entities set ruc = '1790000000001' where id = v_entity;
  insert into public.sri_issuer_settings (legal_entity_id, head_office_address, environment, final_consumer_cap)
  values (v_entity, 'Prueba de la CI', 1, 50)
  on conflict (legal_entity_id) do update
    set head_office_address = excluded.head_office_address, environment = 1,
        final_consumer_cap = 50, tourism_registry = false, service_charge_pct = 0;
  insert into public.sri_establishments (branch_id, code, address)
  values (v_branch, '001', 'Prueba de la CI')
  on conflict (branch_id) do update set address = excluded.address
  returning id into v_estab;
  insert into public.sri_emission_points (establishment_id, cash_register_id, code, environment, doc_type)
  values (v_estab, v_register, '931', 1, '01')
  on conflict (cash_register_id, environment, doc_type) do nothing;
end $$;
begin;
do $$
declare
  v_owner   uuid := pg_temp.mk_owner();
  v_osess   uuid := pg_temp.sess(v_owner);
  v_k       jsonb := pg_temp.kitchen();
  v_order   uuid;
  v_inv     uuid;
  v_req     jsonb;
  v_r       jsonb;
  v_t       jsonb;
  v_amount  numeric;
  v_rev     numeric;
begin
  perform pg_temp.billing_ready();
  update public.module_switches set enabled = false where key = 'module_caja';
  v_order := pg_temp.paid_order(v_owner, v_osess, v_k, null);
  set constraints all immediate;
  set constraints all deferred;
  select id into v_inv from public.electronic_invoices where order_id = v_order and doc_type = '01';
  if v_inv is null then raise exception '4) el cobro debía facturarse'; end if;

  perform pg_temp.as_user(v_owner, v_osess);
  v_r := pg_temp.ask(v_order, pg_temp.line(v_order, v_k->>'a'), 1, 'customer_request');
  if v_r->>'error' <> 'invalid_state' or v_r->>'message' not like '%autorice%' then
    raise exception '4) con la factura sin autorizar no se quita: %', v_r;
  end if;
  perform pg_temp.nobody();
  update public.electronic_invoices set status = 'autorizada', environment = 2,
         buyer_id_type = '05', buyer_id = '1710034065' where id = v_inv;
  -- P6b: una factura de antes no sabe qué línea es cada plato.
  update public.electronic_invoice_lines set order_item_id = null where invoice_id = v_inv;
  perform pg_temp.as_user(v_owner, v_osess);
  v_r := pg_temp.ask(v_order, pg_temp.line(v_order, v_k->>'a'), 1, 'customer_request');
  if v_r->>'error' <> 'invalid_state' or v_r->>'message' not like '%anterior a la nota de crédito parcial%' then
    raise exception '4) con factura con datos anterior a P6b se bloquea: %', v_r;
  end if;
  raise notice '4) factura sin autorizar, o con datos y anterior a P6b: no se quita · ok';

  perform pg_temp.nobody();
  update public.electronic_invoices set buyer_id_type = '07', buyer_id = '9999999999999' where id = v_inv;
  v_rev := (select sum(tax_base) from public.electronic_invoice_lines where invoice_id = v_inv);
  perform pg_temp.as_user(v_owner, v_osess);
  v_req := pg_temp.ask(v_order, pg_temp.line(v_order, v_k->>'a'), 1, 'customer_request');
  v_amount := (v_req->>'amount')::numeric;
  v_r := pg_temp.decide(v_req, true);
  if v_r->>'ok' <> 'true' then raise exception '4) a consumidor final se quita: %', v_r; end if;
  v_t := public.acct_order_target(v_order);
  if (select -sum((l->>'amt')::numeric) from jsonb_array_elements(v_t->'lines') l where l->>'key' like 'sales_revenue%') <> v_rev
     or (select sum((l->>'amt')::numeric) from jsonb_array_elements(v_t->'lines') l where l->>'key' = 'service_losses') <> v_amount
     or (select sum((l->>'amt')::numeric) from jsonb_array_elements(v_t->'lines') l) <> 0 then
    raise exception '4) F-24: la venta facturada se queda y lo devuelto es pérdida: %', v_t->'lines';
  end if;
  raise notice '4) a consumidor final: la venta y el IVA se quedan y lo devuelto es pérdida (F-24) · ok';

  -- Devolución completa del resto: la venta facturada sigue y todo es pérdida.
  perform pg_temp.nobody();
  update public.orders set status = 'cancelada', cancel_kind = 'cancel', payment_status = 'reembolsada'
   where id = v_order;
  v_t := public.acct_order_target(v_order);
  if (select -sum((l->>'amt')::numeric) from jsonb_array_elements(v_t->'lines') l where l->>'key' like 'sales_revenue%') <> v_rev
     or (select sum((l->>'amt')::numeric) from jsonb_array_elements(v_t->'lines') l where l->>'key' = 'service_losses')
          <> (select total from public.electronic_invoices where id = v_inv)
     or (select sum((l->>'amt')::numeric) from jsonb_array_elements(v_t->'lines') l) <> 0 then
    raise exception '4) F-24 con la devolución completa: %', v_t->'lines';
  end if;
  raise notice '4) devuelto todo: la venta facturada sigue en los libros y todo es pérdida (F-24) · ok';
end $$;
rollback;

-- 5) P6b · la nota de crédito parcial
begin;
do $$
declare
  v_owner  uuid := pg_temp.mk_owner();
  v_osess  uuid := pg_temp.sess(v_owner);
  v_k      jsonb := pg_temp.kitchen();
  v_order  uuid;
  v_inv    uuid;
  v_line   uuid;
  v_req    jsonb;
  v_r      jsonb;
  v_cnr    public.credit_note_requests%rowtype;
  v_nc     uuid;
  v_t      jsonb;
  v_billed numeric;
begin
  perform pg_temp.billing_ready();
  update public.module_switches set enabled = false where key = 'module_caja';
  -- La numeración de notas de crédito de la misma caja.
  insert into public.sri_emission_points (establishment_id, cash_register_id, code, environment, doc_type)
  select establishment_id, cash_register_id, '932', environment, '04'
    from public.sri_emission_points where code = '931' and doc_type = '01' and environment = 1
  on conflict (cash_register_id, environment, doc_type) do nothing;
  v_order := pg_temp.paid_order(v_owner, v_osess, v_k, null);
  set constraints all immediate;
  set constraints all deferred;
  select id into v_inv from public.electronic_invoices where order_id = v_order and doc_type = '01';
  v_line := pg_temp.line(v_order, v_k->>'a');
  if v_inv is null
     or exists (select 1 from public.electronic_invoice_lines
                 where invoice_id = v_inv and main_code <> 'ENVIO' and order_item_id is null)
     or not exists (select 1 from public.electronic_invoice_lines
                     where invoice_id = v_inv and order_item_id = v_line and quantity = 2) then
    raise exception '5) cada línea de la factura sabe de qué plato es';
  end if;

  perform pg_temp.nobody();
  update public.electronic_invoices set status = 'autorizada', environment = 2,
         buyer_id_type = '05', buyer_id = '1710034065' where id = v_inv;
  v_billed := (select subtotal + tax_total from public.electronic_invoices where id = v_inv);
  perform pg_temp.as_user(v_owner, v_osess);
  v_req := pg_temp.ask(v_order, v_line, 1, 'customer_request');
  v_r := pg_temp.decide(v_req, true);
  select * into v_cnr from public.credit_note_requests where invoice_id = v_inv and cause = 'item_removed';
  if v_r->>'ok' <> 'true' or v_cnr.status is distinct from 'pendiente'
     or v_cnr.amount <> (v_req->>'amount')::numeric
     or v_cnr.lines <> jsonb_build_array(jsonb_build_object('order_item_id', v_line, 'quantity', 1)) then
    raise exception '5) con factura con datos, quitar un plato pide su nota parcial: % / %', v_r, row_to_json(v_cnr);
  end if;
  raise notice '5) quitar un plato con factura con datos pide su nota de crédito parcial · ok';

  v_r := public.issue_credit_note(jsonb_build_object('request_id', v_cnr.id,
           'reason', 'Devolución de un plato quitado del pedido'));
  v_nc := (v_r->>'invoice_id')::uuid;
  if v_r->>'ok' <> 'true'
     or abs((v_r->>'total')::numeric - v_cnr.amount) > 0.01
     or (select count(*) from public.electronic_invoice_lines where invoice_id = v_nc) <> 1
     or (select quantity from public.electronic_invoice_lines where invoice_id = v_nc) <> 1
     or (select modifies_line_no from public.electronic_invoice_lines where invoice_id = v_nc)
          <> (select line_no from public.electronic_invoice_lines where invoice_id = v_inv and order_item_id = v_line)
     or (select status from public.credit_note_requests where id = v_cnr.id) <> 'emitida' then
    raise exception '5) la nota acredita solo esa unidad, con sus totales: %', v_r;
  end if;
  raise notice '5) la nota parcial acredita solo esa unidad, con sus líneas y totales · ok';

  -- En los libros, autorizada, la nota cubre lo devuelto: no queda pérdida.
  perform pg_temp.nobody();
  update public.electronic_invoices set status = 'autorizada' where id = v_nc;
  v_t := public.acct_order_target(v_order);
  if coalesce((select sum((l->>'amt')::numeric) from jsonb_array_elements(v_t->'lines') l
                where l->>'key' in ('sales_returns', 'service_losses')), 0) > 0.01
     or (select -sum((l->>'amt')::numeric) from jsonb_array_elements(v_t->'lines') l
          where l->>'key' like 'sales_revenue%')
        <> (select sum(tax_base) from public.electronic_invoice_lines where invoice_id = v_inv)
           - (select sum(tax_base) from public.electronic_invoice_lines where invoice_id = v_nc) then
    raise exception '5) en los libros la nota autorizada cubre lo devuelto: %', v_t->'lines';
  end if;
  raise notice '5) en los libros la venta baja por la nota y lo devuelto queda cubierto · ok';

  -- Las notas de una factura no pasan su total.
  begin
    insert into public.electronic_invoices (order_id, legal_entity_id, emission_point_id, environment, doc_type,
      establishment_code, emission_point_code, sequential, access_key, issue_date, issuer, buyer_id_type, buyer_id,
      buyer_name, subtotal, tax_total, total, payment_code, totals_by_rate, modifies_invoice_id, modified_number,
      modified_issue_date, reason)
    select v_order, legal_entity_id, emission_point_id, environment, '04', establishment_code, emission_point_code,
           999999, repeat('2', 49), current_date, '{}', buyer_id_type, buyer_id, buyer_name,
           subtotal, tax_total, subtotal + tax_total, payment_code, '[]', id, '001-931-000000001', current_date,
           'PRUEBA de más'
      from public.electronic_invoices where id = v_inv;
    raise exception '5) entró una nota que pasa el total de la factura';
  exception when raise_exception then
    if sqlerrm not like '%no se acredita más de lo facturado%' then raise; end if;
  end;

  -- Cancelar después pide una nota por lo que queda; con ella, nada más.
  update public.orders set status = 'cancelada', cancel_kind = 'cancel', payment_status = 'reembolsada'
   where id = v_order;
  select * into v_cnr from public.credit_note_requests
   where invoice_id = v_inv and status = 'pendiente' and lines is null;
  perform pg_temp.as_user(v_owner, v_osess);
  v_r := public.issue_credit_note(jsonb_build_object('request_id', v_cnr.id,
           'reason', 'Anulación de la venta: pedido cancelado'));
  if v_cnr.id is null or v_r->>'ok' <> 'true'
     or abs((select sum(total) from public.electronic_invoices where modifies_invoice_id = v_inv) - v_billed) > 0.005
     or (public.issue_credit_note(jsonb_build_object('invoice_id', v_inv, 'reason', 'Otra vez')))->>'error'
          is distinct from 'invalid_state' then
    raise exception '5) la nota de lo que queda completa la factura: % / %', row_to_json(v_cnr), v_r;
  end if;
  raise notice '5) cancelar después acredita lo que queda y la factura queda acreditada entera · ok';
end $$;
rollback;
