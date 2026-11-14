-- =====================================================================
-- F-136 · El 10 % de servicio va en el pedido, solo en el local
-- (migraciones 20261027450000 a 480000; docs/02 y docs/03) ·
-- pruebas como postgres (CI). Cada bloque va en una transacción que se
-- deshace.
--
-- Un plato de 11,50 con IVA del 15 % tiene base 10,00: con el 10 % de
-- servicio, 1,00 por plato.
-- 1) En mesa: dos platos suman 23,00 + 2,00 de servicio = 25,00. Para
--    llevar, sin servicio: 23,00.
-- 2) La factura del pedido en mesa lleva 2,00 de propina y suma lo mismo
--    que se cobró (25,00); el importe para el tope de consumidor final
--    también.
-- 3) Quitar un plato devuelve 11,50 + 1,00 y deja 12,50 (servicio 1,00);
--    aprobarlo no lo da por vencido (lo pedido incluye el servicio).
-- 4) En los libros el servicio va a «Servicio por distribuir» y el asiento
--    cuadra; en Finanzas los ingresos del día no cuentan el servicio.
-- 5) Sin IVA (RIMPE negocio popular) la base es el precio: 2,30 sobre 23,00.
-- 6) get_payment_options da el porcentaje para que la web lo avise.
-- 7) Por la API nadie cambia orders.service_charge, tampoco el dueño (42501).
-- =====================================================================
\set ON_ERROR_STOP on

-- Una sesión con la contraseña recién puesta (aprobar una devolución la pide).
create or replace function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
declare v_sess uuid := gen_random_uuid();
begin
  insert into auth.sessions (id, user_id, created_at, updated_at, aal) values (v_sess, p_uid, now(), now(), 'aal2');
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2', 'session_id', v_sess,
      'amr', jsonb_build_array(jsonb_build_object('method', 'password',
                                                   'timestamp', floor(extract(epoch from now())))))::text,
    true);
end $$;
create or replace function pg_temp.mk_owner() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'f136-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- El emisor en pruebas (régimen general, con IVA) con el 10 % de servicio y
-- su punto de emisión; el plato de 11,50 (IVA general, sin receta).
-- Devuelve el plato.
create or replace function pg_temp.setup(p_billing boolean) returns uuid language plpgsql as $$
declare
  v_branch   uuid := (select id from public.branches where is_default limit 1);
  v_entity   uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_register uuid := (select id from public.cash_registers
                       where branch_id = (select id from public.branches where is_default limit 1)
                         and kind = 'pos' and active order by created_at limit 1);
  v_estab    uuid;
  v_dish     uuid;
begin
  insert into public.module_switches (key, enabled) values ('module_facturacion', p_billing)
  on conflict (tenant_id, key) do update set enabled = p_billing;
  update public.module_switches set enabled = false where key = 'module_caja';
  update public.legal_entities set ruc = '1790000000001', regime = 'general' where id = v_entity;
  insert into public.sri_issuer_settings (legal_entity_id, head_office_address, environment, service_charge_pct,
                                          final_consumer_cap)
  values (v_entity, 'Prueba de la CI', 1, 10, 500)
  on conflict (legal_entity_id) do update set environment = 1, service_charge_pct = 10, final_consumer_cap = 500,
    tourism_registry = false;
  insert into public.sri_establishments (branch_id, code, address)
  values (v_branch, '001', 'Prueba de la CI')
  on conflict (branch_id) do update set address = excluded.address
  returning id into v_estab;
  insert into public.sri_emission_points (establishment_id, cash_register_id, code, environment, doc_type)
  values (v_estab, v_register, '931', 1, '01')
  on conflict (cash_register_id, environment, doc_type) do nothing;
  insert into public.menu_items (name, category, price, is_active, tax_category)
  values ('PRUEBA F-136 plato', (select category from public.menu_items where is_active order by id limit 1),
          11.50, true, 'general')
  returning id into v_dish;
  return v_dish;
end $$;
create or replace function pg_temp.new_order(p_type text, p_dish uuid) returns jsonb language sql as $$
  select public.create_order(jsonb_build_object('customer_name', 'PRUEBA F-136', 'order_type', p_type,
           'payment_method', 'efectivo'),
         jsonb_build_array(jsonb_build_object('menu_item_id', p_dish, 'quantity', 2)));
$$;

-- ---------------------------------------------------------------------
-- 1), 2) y 4)
-- ---------------------------------------------------------------------
-- El día de Quito: Finanzas cuenta los días en hora de Ecuador (docs/05) y
-- current_date es el de UTC, que desde las 19:00 de Quito ya es el de mañana.
create or replace function pg_temp.today() returns date language sql stable as $$
  select (now() at time zone 'America/Guayaquil')::date;
$$;
begin;
do $$
declare
  v_owner  uuid := pg_temp.mk_owner();
  v_dish   uuid := pg_temp.setup(true);
  v_mesa   public.orders%rowtype;
  v_llevar public.orders%rowtype;
  v_r      jsonb;
  v_inv    public.electronic_invoices%rowtype;
  v_t      jsonb;
  v_before numeric;
  v_after  numeric;
begin
  -- Como el dueño: daily_points no devuelve filas a quien no ve las finanzas.
  perform pg_temp.as_user(v_owner);
  select coalesce(sum(revenue), 0) into v_before from public.daily_points(pg_temp.today(), pg_temp.today());
  v_r := pg_temp.new_order('restaurante', v_dish);
  select * into v_mesa from public.orders where id = (v_r->>'order_id')::uuid;
  v_r := pg_temp.new_order('para_llevar', v_dish);
  select * into v_llevar from public.orders where id = (v_r->>'order_id')::uuid;
  if v_mesa.subtotal <> 23.00 or v_mesa.service_charge <> 2.00 or v_mesa.total <> 25.00
     or v_llevar.service_charge <> 0 or v_llevar.total <> 23.00 then
    raise exception 'FALLA 1: en mesa 23,00 + 2,00 = 25,00 y para llevar 23,00: % / % / % · %',
      v_mesa.subtotal, v_mesa.service_charge, v_mesa.total, v_llevar.total;
  end if;
  raise notice 'OK 1: en mesa 23,00 + 2,00 de servicio = 25,00; para llevar, 23,00';

  if public.sri_order_invoice_amount(v_mesa.id) <> 25.00 or public.sri_order_invoice_amount(v_llevar.id) <> 23.00 then
    raise exception 'FALLA 2: el importe para el tope debía ser 25,00 en mesa y 23,00 para llevar: % / %',
      public.sri_order_invoice_amount(v_mesa.id), public.sri_order_invoice_amount(v_llevar.id);
  end if;
  set constraints all deferred;
  v_r := public.confirm_payment(jsonb_build_object('order_id', v_mesa.id));
  set constraints all immediate;
  select * into v_inv from public.electronic_invoices where order_id = v_mesa.id and doc_type = '01';
  if v_r->>'ok' is distinct from 'true' or v_inv.id is null or v_inv.tip <> 2.00 or v_inv.total <> 25.00 then
    raise exception 'FALLA 2: la factura debía llevar 2,00 de propina y sumar 25,00 como el pedido: % · % / %',
      v_r, v_inv.tip, v_inv.total;
  end if;
  raise notice 'OK 2: la factura lleva el servicio del pedido (2,00) y suma lo que se cobró (25,00)';

  v_t := public.acct_order_target(v_mesa.id);
  if not exists (select 1 from jsonb_array_elements(v_t->'lines') l
                  where l->>'key' = 'service_charge_payable' and (l->>'amt')::numeric = -2.00)
     or exists (select 1 from jsonb_array_elements(v_t->'lines') l where l->>'key' = 'rounding_differences')
     or (select round(sum((l->>'amt')::numeric), 2) from jsonb_array_elements(v_t->'lines') l) <> 0 then
    raise exception 'FALLA 4: el servicio debía ir a «Servicio por distribuir» y el asiento cuadrar: %', v_t->'lines';
  end if;
  select coalesce(sum(revenue), 0) into v_after from public.daily_points(pg_temp.today(), pg_temp.today());
  if v_after - v_before <> 46.00 then
    raise exception 'FALLA 4: los ingresos del día debían subir 46,00 (sin el servicio): %', v_after - v_before;
  end if;
  raise notice 'OK 4: el servicio va a «Servicio por distribuir», el asiento cuadra y Finanzas no lo cuenta como ingreso';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) Quitar un plato
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  v_dish  uuid := pg_temp.setup(false);
  v_order public.orders%rowtype;
  v_line  uuid;
  v_r     jsonb;
  v_req   public.refund_requests%rowtype;
begin
  perform pg_temp.as_user(v_owner);
  v_r := pg_temp.new_order('restaurante', v_dish);
  set constraints all deferred;
  perform public.confirm_payment(jsonb_build_object('order_id', (v_r->>'order_id')::uuid));
  set constraints all immediate;
  select * into v_order from public.orders where id = (v_r->>'order_id')::uuid;
  select id into v_line from public.order_items where order_id = v_order.id limit 1;
  v_r := public.request_item_removal(jsonb_build_object('order_id', v_order.id, 'item_id', v_line, 'quantity', 1,
           'reason_code', 'customer_request'));
  select * into v_req from public.refund_requests where id = (v_r->>'request_id')::uuid;
  if v_req.amount is distinct from 12.50 then
    raise exception 'FALLA 3: quitar un plato debía devolver 11,50 + 1,00 de servicio: % / %', v_r, v_req.amount;
  end if;
  -- Aprobarla: lo pedido (plato + su parte del servicio) sigue valiendo.
  v_r := public.decide_refund(jsonb_build_object('request_id', v_req.id, 'approve', true));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA 3: aprobar la devolución del plato con su servicio debía pasar: %', v_r;
  end if;
  select * into v_order from public.orders where id = v_order.id;
  if v_order.subtotal <> 11.50 or v_order.service_charge <> 1.00 or v_order.total <> 12.50
     or (select service_share from public.order_adjustments where refund_request_id = v_req.id) <> 1.00 then
    raise exception 'FALLA 3: después de quitarlo debía quedar 11,50 + 1,00 = 12,50: % / % / %',
      v_order.subtotal, v_order.service_charge, v_order.total;
  end if;
  raise notice 'OK 3: quitar un plato devuelve 11,50 + 1,00 y deja 12,50 (servicio 1,00)';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 5) Sin IVA
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  v_dish  uuid := pg_temp.setup(false);
  v_order public.orders%rowtype;
  v_r     jsonb;
begin
  update public.legal_entities set regime = 'rimpe_popular'
   where id = (select legal_entity_id from public.branches where is_default limit 1);
  perform pg_temp.as_user(v_owner);
  v_r := pg_temp.new_order('restaurante', v_dish);
  select * into v_order from public.orders where id = (v_r->>'order_id')::uuid;
  if v_order.service_charge <> 2.30 or v_order.total <> 25.30 then
    raise exception 'FALLA 5: sin IVA el servicio debía ser 2,30 sobre 23,00: % / %',
      v_order.service_charge, v_order.total;
  end if;
  raise notice 'OK 5: sin IVA el servicio es el 10 %% del precio (2,30 sobre 23,00)';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 6) La web lo avisa
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_dish uuid := pg_temp.setup(false);
  v_r    jsonb;
begin
  perform set_config('request.jwt.claims', json_build_object('role', 'anon')::text, true);
  v_r := public.get_payment_options();
  if (v_r->>'service_charge_pct')::numeric is distinct from 10 then
    raise exception 'FALLA 6: get_payment_options debía decir el 10 %% de servicio: %', v_r;
  end if;
  raise notice 'OK 6: la web lee el porcentaje de servicio para avisarlo antes de pedir';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 7) Nadie lo cambia a mano
-- ---------------------------------------------------------------------
begin;
create temp table t_f136 (ord uuid);
do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  v_dish  uuid := pg_temp.setup(false);
  v_r     jsonb;
begin
  perform pg_temp.as_user(v_owner);
  v_r := pg_temp.new_order('restaurante', v_dish);
  insert into t_f136 values ((v_r->>'order_id')::uuid);
end $$;
grant select on t_f136 to authenticated;
set local role authenticated;
do $$
begin
  update public.orders set service_charge = 0 where id = (select ord from t_f136);
  raise exception 'FALLA 7: cambiar el servicio de un pedido por la API debía dar 42501';
exception when insufficient_privilege then
  raise notice 'OK 7: nadie cambia el servicio de un pedido por la API (42501), tampoco el dueño';
end $$;
rollback;
