-- =====================================================================
-- F-169 · No se quita un plato de un pedido con la factura no autorizada
-- (migración 20261027440000, docs/02) · pruebas como postgres (CI). Todo
-- va en una transacción que se deshace.
--
-- order_removal_blocker frenaba las facturas pendientes, firmadas,
-- recibidas o devueltas, pero no las no autorizadas: el plato se quitaba y
-- se devolvía sin pedir la nota de crédito, y la factura podía reenviarse
-- por el total de antes.
-- 1) Con la factura no autorizada, quitar un plato se frena con el aviso.
-- 2) Con la factura devuelta, como antes.
-- =====================================================================
\set ON_ERROR_STOP on

-- El emisor listo en pruebas, con el punto de emisión de la caja principal.
create or replace function pg_temp.point() returns uuid language plpgsql as $$
declare
  v_branch   uuid := (select id from public.branches where is_default limit 1);
  v_entity   uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_register uuid := (select id from public.cash_registers
                       where branch_id = (select id from public.branches where is_default limit 1)
                         and kind = 'pos' and active order by created_at limit 1);
  v_estab    uuid;
begin
  update public.legal_entities set ruc = '1790000000001' where id = v_entity;
  insert into public.sri_issuer_settings (legal_entity_id, head_office_address, environment)
  values (v_entity, 'Prueba de la CI', 1)
  on conflict (legal_entity_id) do update set environment = 1;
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
  v_entity uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_branch uuid := (select id from public.branches where is_default limit 1);
  v_point  uuid := pg_temp.point();
  v_order  public.orders%rowtype;
  v_inv    uuid;
begin
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal, total, branch_id)
  values ('PRUEBA F-169', 'restaurante', 'preparando', 'pagada', 'efectivo', 10, 10, v_branch)
  returning * into v_order;
  insert into public.electronic_invoices (order_id, legal_entity_id, emission_point_id, environment, establishment_code,
    emission_point_code, sequential, access_key, issue_date, status, issuer, buyer_id_type, buyer_id, buyer_name,
    subtotal, tax_total, total, payment_code, totals_by_rate)
  select v_order.id, v_entity, p.id, 1, e.code, p.code, 940000001, '71' || lpad('1', 47, '0'), current_date,
         'no_autorizada', '{}', '05', '1710034065', 'PRUEBA COMPRADOR F-169', 10, 0, 10, '01', '[]'
    from public.sri_emission_points p join public.sri_establishments e on e.id = p.establishment_id
   where p.id = v_point
  returning id into v_inv;
  if public.order_removal_blocker(v_order) is null then
    raise exception 'FALLA 1: con la factura no autorizada, quitar un plato debía frenarse';
  end if;
  raise notice 'OK 1: con la factura no autorizada, quitar un plato se frena';
  update public.electronic_invoices set status = 'devuelta' where id = v_inv;
  if public.order_removal_blocker(v_order) is null then
    raise exception 'FALLA 2: con la factura devuelta, quitar un plato debía frenarse';
  end if;
  raise notice 'OK 2: con la factura devuelta, como antes';
end $$;
rollback;
