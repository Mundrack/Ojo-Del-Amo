-- =====================================================================
-- F-166 · Una factura rechazada en producción se emite de nuevo, y el
-- texto del comprador no rompe el XML (migración 20261027410000, docs/02)
-- · pruebas como postgres (CI). Cada bloque va en una transacción que se
-- deshace.
--
-- Un salto de línea en el nombre o la dirección del comprador (la API lo
-- acepta) pasaba tal cual a la factura y el XML no cumplía el esquema del
-- SRI: la factura quedaba devuelta o no autorizada con el secuencial
-- gastado, y en producción no había cómo emitirla de nuevo (no se borra ni
-- se cambia). Además, prepare_invoice facturaba a mano una reserva todavía
-- no servida, que el disparador no factura (F-167).
-- 1) xml_safe_text quita los saltos de línea, los tabuladores y lo que el
--    XML no admite.
-- 2) La factura de un comprador con salto de línea sale en una sola línea.
-- 3) Una factura de producción rechazada se emite de nuevo: la vieja queda
--    «reemplazada», sin pedido, y no vuelve a cambiar ni se reenvía; la
--    nueva es del pedido, con otro secuencial.
-- 4) prepare_invoice no factura una reserva todavía no servida.
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    case when p_uid is null then ''
         else json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text end, true);
$$;
create or replace function pg_temp.mk_owner() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'f166-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- El emisor en un ambiente, con el punto de emisión de la caja principal.
create or replace function pg_temp.billing(p_env smallint) returns void language plpgsql as $$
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
  update public.module_switches set enabled = false where key = 'module_caja';
  update public.legal_entities set ruc = '1790000000001' where id = v_entity;
  insert into public.sri_issuer_settings (legal_entity_id, head_office_address, environment, final_consumer_cap)
  values (v_entity, 'Prueba de la CI', p_env, 50)
  on conflict (legal_entity_id) do update
    set environment = p_env, tourism_registry = false, service_charge_pct = 0, final_consumer_cap = 50;
  insert into public.sri_establishments (branch_id, code, address)
  values (v_branch, '001', 'Prueba de la CI')
  on conflict (branch_id) do update set address = excluded.address
  returning id into v_estab;
  insert into public.sri_emission_points (establishment_id, cash_register_id, code, environment, doc_type)
  values (v_estab, v_register, '931', p_env, '01')
  on conflict (cash_register_id, environment, doc_type) do nothing;
end $$;
-- Un pedido cobrado con datos de factura; devuelve su id (la factura sale
-- sola al pasar a «immediate»).
create or replace function pg_temp.paid_order(p_name text, p_type text default 'restaurante',
                                              p_status text default 'entregado')
returns uuid language plpgsql as $$
declare v_id uuid;
begin
  set constraints all deferred;
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal, total,
                             branch_id, billing_type, billing_id, billing_name, billing_address, billing_email,
                             reservation_at, people_count)
  values ('PRUEBA F-166', p_type::public.order_type, p_status::public.order_status, 'pagada', 'efectivo', 10, 10,
          (select id from public.branches where is_default limit 1), 'factura', '1710034065', p_name,
          E'Calle 1\nPiso 2', 'f166@ci.test',
          case when p_type = 'reserva' then now() + interval '1 day' end,
          case when p_type = 'reserva' then 2 end)
  returning id into v_id;
  insert into public.order_items (order_id, name, quantity, unit_price, subtotal)
  values (v_id, E'Plato\tde prueba', 1, 10, 10);
  set constraints all immediate;
  return v_id;
end $$;

-- ---------------------------------------------------------------------
-- 1) y 2)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_order uuid;
  v_inv   public.electronic_invoices%rowtype;
begin
  if public.xml_safe_text(E'  Ana\r\nMaría\tPérez' || chr(65534) || ' ') is distinct from 'Ana María Pérez' then
    raise exception 'FALLA 1: xml_safe_text no dejó el texto en una línea limpia: %',
      public.xml_safe_text(E'  Ana\r\nMaría\tPérez' || chr(65534) || ' ');
  end if;
  raise notice 'OK 1: xml_safe_text deja el texto en una línea y sin lo que el XML no admite';

  perform pg_temp.billing(1::smallint);
  v_order := pg_temp.paid_order(E'PRUEBA\nCOMPRADOR');
  select * into v_inv from public.electronic_invoices where order_id = v_order and doc_type = '01';
  if v_inv.id is null or v_inv.buyer_name ~ '[\r\n\t]' or v_inv.buyer_address ~ '[\r\n\t]'
     or exists (select 1 from public.electronic_invoice_lines where invoice_id = v_inv.id and description ~ '[\r\n\t]') then
    raise exception 'FALLA 2: la factura guardó saltos de línea o tabuladores: % / %', v_inv.buyer_name, v_inv.buyer_address;
  end if;
  raise notice 'OK 2: la factura del comprador con salto de línea sale en una sola línea';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) Emitir de nuevo una rechazada de producción
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  v_order uuid;
  v_old   public.electronic_invoices%rowtype;
  v_new   public.electronic_invoices%rowtype;
  v_r     jsonb;
begin
  perform pg_temp.billing(2::smallint);
  v_order := pg_temp.paid_order('PRUEBA COMPRADOR');
  select * into v_old from public.electronic_invoices where order_id = v_order and doc_type = '01';
  if v_old.id is null then raise exception 'PREPARACIÓN: no salió la factura de producción'; end if;
  update public.electronic_invoices set status = 'no_autorizada', rejected_at = now() where id = v_old.id;

  perform pg_temp.as_user(v_owner);
  v_r := public.reissue_invoice(v_old.id, 'El nombre del comprador tenía un salto de línea');
  select * into v_new from public.electronic_invoices where order_id = v_order and doc_type = '01';
  if v_r->>'ok' is distinct from 'true' or v_new.id is null or v_new.id = v_old.id
     or v_new.sequential = v_old.sequential
     or (select status from public.electronic_invoices where id = v_old.id) is distinct from 'reemplazada'
     or (select order_id from public.electronic_invoices where id = v_old.id) is not null
     or (select replaced_order_id from public.electronic_invoices where id = v_old.id) is distinct from v_order then
    raise exception 'FALLA 3: la rechazada debía quedar reemplazada y salir una nueva del pedido: %', v_r;
  end if;
  -- Una respuesta tardía no la cambia, y no se reenvía.
  perform public.record_invoice_result(v_old.id, jsonb_build_object('status', 'autorizada', 'service', 'autorizacion'));
  if (select status from public.electronic_invoices where id = v_old.id) is distinct from 'reemplazada'
     or public.sri_send_authorize(v_old.id)->>'error' is distinct from 'invalid_state'
     or public.reissue_invoice(v_old.id, 'Otra vez')->>'error' is distinct from 'invalid_state' then
    raise exception 'FALLA 3: la reemplazada no debía cambiar, reenviarse ni emitirse otra vez';
  end if;
  raise notice 'OK 3: la rechazada queda reemplazada y sale otra del pedido, con otro secuencial';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) Una reserva sin servir no se factura a mano
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  v_order uuid;
  v_r     jsonb;
begin
  perform pg_temp.billing(1::smallint);
  v_order := pg_temp.paid_order('PRUEBA RESERVA', 'reserva', 'nueva');
  if exists (select 1 from public.electronic_invoices where order_id = v_order) then
    raise exception 'PREPARACIÓN: la reserva sin servir se facturó sola';
  end if;
  perform pg_temp.as_user(v_owner);
  v_r := public.prepare_invoice(v_order);
  if v_r->>'error' is distinct from 'invalid_state' then
    raise exception 'FALLA 4: una reserva sin servir no debía facturarse a mano: %', v_r;
  end if;
  raise notice 'OK 4: una reserva sin servir no se factura a mano';
end $$;
rollback;
