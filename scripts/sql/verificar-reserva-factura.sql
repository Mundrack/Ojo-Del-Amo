-- =====================================================================
-- R4 · La reserva se factura al consumirse · pruebas como postgres (CI;
-- migración 20261016049800). Todo va en una transacción que se deshace.
--
-- 1) Una reserva cobrada (el anticipo) no se factura ni queda como «venta
--    cobrada sin comprobante»; en los libros va a «Anticipos de clientes».
-- 2) Al entregarla, se factura una sola vez, por el total, y el anticipo
--    pasa a ventas e IVA.
-- 3) Un pedido para llevar se sigue facturando al cobrarlo.
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.claims(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    jsonb_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal1')::text, true);
$$;
create or replace function pg_temp.mk_owner() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'reserva-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
create or replace function pg_temp.dish() returns uuid language plpgsql as $$
declare v_id uuid;
begin
  select m.id into v_id from public.menu_items m
   where m.is_active and m.price > 0
     and not exists (select 1 from public.recipes r where r.menu_item_id = m.id)
   order by m.price, m.id limit 1;
  if v_id is null then
    -- La siembra de B5 pone recetas a toda la carta: uno de prueba, que se deshace.
    insert into public.menu_items (name, category, price, is_active)
    values ('PRUEBA plato reserva', (select category from public.menu_items where is_active order by id limit 1), 6.00, true)
    returning id into v_id;
  end if;
  return v_id;
end $$;
-- El emisor listo en el ambiente de pruebas (copia de verificar-sri.sql: el
-- corredor de ci:local pasa cada archivo por la entrada estándar).
create or replace function pg_temp.billing_ready(p_cap numeric default 50)
returns uuid language plpgsql as $$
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
  values (v_entity, 'Prueba de la CI', 1, p_cap)
  on conflict (legal_entity_id) do update
    set head_office_address = excluded.head_office_address, environment = 1,
        final_consumer_cap = p_cap, tourism_registry = false, service_charge_pct = 0;
  insert into public.sri_establishments (branch_id, code, address)
  values (v_branch, '001', 'Prueba de la CI')
  on conflict (branch_id) do update set address = excluded.address
  returning id into v_estab;
  insert into public.sri_emission_points (establishment_id, cash_register_id, code, environment, doc_type)
  values (v_estab, v_register, '931', 1, '01')
  on conflict (cash_register_id, environment, doc_type) do nothing;
  return (select id from public.sri_emission_points
           where cash_register_id = v_register and environment = 1 and doc_type = '01');
end $$;

begin;
do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  v_res   uuid;
  v_take  uuid;
  v_r     jsonb;
  v_t     jsonb;
begin
  perform pg_temp.billing_ready(50);
  update public.module_switches set enabled = false where key = 'module_caja';
  perform pg_temp.claims(v_owner);
  v_r := public.create_order(jsonb_build_object('customer_name', 'CI reserva', 'order_type', 'reserva',
           'payment_method', 'transferencia', 'reservation_at', now() + interval '2 days', 'people_count', 2),
         jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', 1)));
  v_res := (v_r->>'order_id')::uuid;
  if v_res is null then raise exception 'no se creó la reserva: %', v_r; end if;
  v_r := public.confirm_payment(jsonb_build_object('order_id', v_res));
  if v_r->>'ok' <> 'true' then raise exception 'no se cobró la reserva: %', v_r; end if;
  -- Los disparadores diferidos corren al final de la transacción: se fuerzan.
  set constraints all immediate;
  if exists (select 1 from public.electronic_invoices where order_id = v_res)
     or exists (select 1 from public.uninvoiced_sales where order_id = v_res) then
    raise exception '1) la reserva cobrada no debía facturarse ni quedar sin comprobante';
  end if;
  raise notice '1) la reserva cobrada (el anticipo) no se factura · ok';
  -- 1b) En los libros, el anticipo es un pasivo: ni venta ni IVA.
  v_t := public.acct_order_target(v_res);
  if not exists (select 1 from jsonb_array_elements(v_t->'lines') l
                  where l->>'key' = 'customer_advances'
                    and (l->>'amt')::numeric = -(select total from public.orders where id = v_res))
     or exists (select 1 from jsonb_array_elements(v_t->'lines') l
                 where l->>'key' like 'sales_revenue%' or l->>'key' = 'vat_payable') then
    raise exception '1b) el anticipo debía ir a Anticipos de clientes, sin venta ni IVA: %', v_t->'lines';
  end if;
  raise notice '1b) el anticipo queda en «Anticipos de clientes», sin venta ni IVA · ok';

  set constraints all deferred;
  update public.orders set status = 'entregado' where id = v_res;
  set constraints all immediate;
  -- Por el total: lo que la base calcula para la factura del pedido (puede
  -- diferir del total cobrado en el centavo del redondeo del IVA, docs/22 §3.9).
  if (select count(*) from public.electronic_invoices where order_id = v_res and doc_type = '01') <> 1
     or (select total from public.electronic_invoices where order_id = v_res and doc_type = '01')
          <> public.sri_order_invoice_amount(v_res) then
    raise exception '2) al entregarla, una factura por el total';
  end if;
  raise notice '2) al entregarla se factura una vez, por el total · ok';
  -- 2b) Entregada, el anticipo pasa a ventas e IVA.
  v_t := public.acct_order_target(v_res);
  if exists (select 1 from jsonb_array_elements(v_t->'lines') l where l->>'key' = 'customer_advances')
     or not exists (select 1 from jsonb_array_elements(v_t->'lines') l where l->>'key' like 'sales_revenue%') then
    raise exception '2b) entregada, el anticipo debía pasar a ventas: %', v_t->'lines';
  end if;
  raise notice '2b) entregada, el anticipo pasa a ventas e IVA · ok';

  set constraints all deferred;
  v_r := public.create_order(jsonb_build_object('customer_name', 'CI para llevar', 'order_type', 'para_llevar',
           'payment_method', 'efectivo'),
         jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', 1)));
  v_take := (v_r->>'order_id')::uuid;
  perform public.confirm_payment(jsonb_build_object('order_id', v_take));
  set constraints all immediate;
  if not exists (select 1 from public.electronic_invoices where order_id = v_take and doc_type = '01') then
    raise exception '3) un pedido para llevar se factura al cobrarlo';
  end if;
  raise notice '3) para llevar se sigue facturando al cobrar · ok';
end $$;
rollback;
