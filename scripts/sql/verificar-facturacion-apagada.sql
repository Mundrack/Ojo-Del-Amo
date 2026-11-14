-- =====================================================================
-- F-161 · Con Facturación apagada en producción, la venta no se pierde
-- (migración 20261027360000, docs/02) · pruebas como postgres (CI). Cada
-- bloque va en una transacción que se deshace.
--
-- orders_auto_invoice salía sin rastro con el módulo apagado, y el dueño
-- lo apagaba en producción (ambiente 2) sin reautenticarse ni dar motivo:
-- las ventas cobradas quedaban sin factura y sin aviso, también al volver
-- a encenderlo.
-- 1) Ambiente 2 y el módulo apagado: la venta cobrada queda en «Ventas sin
--    comprobante» (module_disabled).
-- 2) Ambiente 1 (pruebas) y el módulo apagado: no se anota nada (apagado es
--    «todavía no se factura»).
-- 3) Apagar Facturación en el ambiente 2 pide la reautenticación fuerte y
--    un motivo (reauth_required); en el 1, no.
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.claims(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    jsonb_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal1')::text, true);
$$;
create or replace function pg_temp.mk_owner() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'f161-' || v_id || '@ci.test');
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
    insert into public.menu_items (name, category, price, is_active)
    values ('PRUEBA plato F-161', (select category from public.menu_items where is_active order by id limit 1), 6.00, true)
    returning id into v_id;
  end if;
  return v_id;
end $$;
-- El emisor en un ambiente (1 o 2) con el módulo como se pida.
create or replace function pg_temp.issuer(p_env smallint, p_module boolean) returns void language plpgsql as $$
declare v_entity uuid := (select legal_entity_id from public.branches where is_default limit 1);
begin
  insert into public.module_switches (key, enabled) values ('module_facturacion', p_module)
  on conflict (tenant_id, key) do update set enabled = p_module;
  update public.module_switches set enabled = false where key = 'module_caja';
  update public.legal_entities set ruc = '1790000000001' where id = v_entity;
  insert into public.sri_issuer_settings (legal_entity_id, head_office_address, environment)
  values (v_entity, 'Prueba de la CI', p_env)
  on conflict (legal_entity_id) do update set head_office_address = excluded.head_office_address,
    environment = p_env, service_charge_pct = 0;
end $$;
-- Un pedido para llevar cobrado en efectivo; devuelve su id.
create or replace function pg_temp.paid_order() returns uuid language plpgsql as $$
declare v_r jsonb; v_id uuid;
begin
  v_r := public.create_order(jsonb_build_object('customer_name', 'PRUEBA F-161', 'order_type', 'para_llevar',
           'payment_method', 'efectivo'),
         jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', 1)));
  v_id := (v_r->>'order_id')::uuid;
  if v_id is null then raise exception 'PREPARACIÓN: no se creó el pedido: %', v_r; end if;
  v_r := public.confirm_payment(jsonb_build_object('order_id', v_id));
  if v_r->>'ok' is distinct from 'true' then raise exception 'PREPARACIÓN: no se cobró: %', v_r; end if;
  return v_id;
end $$;

-- ---------------------------------------------------------------------
-- 1) Ambiente 2, módulo apagado
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  v_id    uuid;
begin
  perform pg_temp.issuer(2::smallint, false);
  perform pg_temp.claims(v_owner);
  v_id := pg_temp.paid_order();
  set constraints all immediate;
  if not exists (select 1 from public.uninvoiced_sales where order_id = v_id and error = 'module_disabled')
     or exists (select 1 from public.electronic_invoices where order_id = v_id) then
    raise exception 'FALLA 1: en producción con Facturación apagada, la venta cobrada debía quedar sin comprobante y a la vista: %',
      (select row_to_json(u) from public.uninvoiced_sales u where order_id = v_id);
  end if;
  raise notice 'OK 1: en producción con Facturación apagada, la venta queda en «Ventas sin comprobante»';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) Ambiente 1, módulo apagado
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  v_id    uuid;
begin
  perform pg_temp.issuer(1::smallint, false);
  perform pg_temp.claims(v_owner);
  v_id := pg_temp.paid_order();
  set constraints all immediate;
  if exists (select 1 from public.uninvoiced_sales where order_id = v_id) then
    raise exception 'FALLA 2: en pruebas con Facturación apagada no debía anotarse nada';
  end if;
  raise notice 'OK 2: en pruebas con Facturación apagada no se anota nada';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) Apagar el módulo
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  v_r     jsonb;
  v       text;
begin
  perform pg_temp.issuer(2::smallint, true);
  perform pg_temp.claims(v_owner);
  v_r := public.set_module_switch('module_facturacion', false);
  v := coalesce(v_r->>'error', 'ok') || ' '
    || (select enabled::text from public.module_switches where key = 'module_facturacion');
  perform pg_temp.issuer(1::smallint, true);
  v_r := public.set_module_switch('module_facturacion', false);
  v := v || ' ' || coalesce(v_r->>'error', 'ok');
  if v <> 'reauth_required true ok' then
    raise exception 'FALLA 3: en producción apagar Facturación debía pedir la reautenticación (y quedar encendida); en pruebas, no: %', v;
  end if;
  raise notice 'OK 3: apagar Facturación en producción pide reautenticarse y un motivo; en pruebas, no';
end $$;
rollback;
