-- =====================================================================
-- F-165 · La foto de una factura borrada no guarda al comprador
-- (migración 20261027400000, docs/02) · pruebas como postgres (CI). Cada
-- bloque va en una transacción que se deshace.
--
-- audit_row_delete copiaba la fila entera a deleted_rows y una foto a la
-- bitácora (5 años): al purgar una factura a los 7 años (purge_invoice) o
-- borrar una de prueba (delete_test_invoice), el nombre, la cédula o RUC,
-- el correo y la dirección del comprador seguían ahí.
-- 1) Borrar una factura deja la foto sin los datos del comprador (y con la
--    marca buyer_redacted), en deleted_rows y en la bitácora.
-- 2) Las fotos de antes ya no los tienen (la migración las tachó).
-- 3) La bitácora sigue sin aceptar cambios fuera de esa tachadura.
-- =====================================================================
\set ON_ERROR_STOP on

-- El emisor listo en pruebas, con un punto de emisión; devuelve el punto.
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

-- ---------------------------------------------------------------------
-- 1) a 3)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_point uuid := pg_temp.point();
  v_id    uuid;
  v_row   jsonb;
  v_log   jsonb;
begin
  insert into public.electronic_invoices (legal_entity_id, emission_point_id, environment, establishment_code,
    emission_point_code, sequential, access_key, issue_date, status, issuer, buyer_id_type, buyer_id, buyer_name,
    buyer_email, buyer_address, subtotal, tax_total, total, payment_code, totals_by_rate)
  select (select legal_entity_id from public.branches where is_default limit 1), p.id, 1, e.code, p.code,
         920000001, '51' || lpad('1', 47, '0'), current_date, 'devuelta', '{}', '05', '1710034065',
         'PRUEBA COMPRADOR F-165', 'comprador-f165@ci.test', 'Calle del comprador 1', 10, 0, 10, '01', '[]'
    from public.sri_emission_points p join public.sri_establishments e on e.id = p.establishment_id
   where p.id = v_point
  returning id into v_id;
  delete from public.electronic_invoices where id = v_id;
  select row_data into v_row from public.deleted_rows
   where table_name = 'electronic_invoices' and row_id = v_id::text order by id desc limit 1;
  select detail->'row' into v_log from public.audit_log
   where action = 'electronic_invoices.deleted' and target_id = v_id::text order by id desc limit 1;
  if v_row is null or v_log is null
     or v_row ?| array['buyer_id', 'buyer_name', 'buyer_email', 'buyer_address']
     or v_log ?| array['buyer_id', 'buyer_name', 'buyer_email', 'buyer_address']
     or v_row->>'buyer_redacted' is distinct from 'true' or v_row->>'access_key' is null then
    raise exception 'FALLA 1: la foto de la factura borrada no debía guardar al comprador: % / %', v_row, v_log;
  end if;
  raise notice 'OK 1: la foto de una factura borrada no guarda al comprador (sí su clave de acceso)';

  if exists (select 1 from public.deleted_rows
              where table_name = 'electronic_invoices'
                and row_data ?| array['buyer_id', 'buyer_name', 'buyer_email', 'buyer_address'])
     or exists (select 1 from public.audit_log
                 where action = 'electronic_invoices.deleted'
                   and detail->'row' ?| array['buyer_id', 'buyer_name', 'buyer_email', 'buyer_address']) then
    raise exception 'FALLA 2: quedaron fotos anteriores con los datos del comprador';
  end if;
  raise notice 'OK 2: las fotos anteriores ya no tienen los datos del comprador';

  begin
    update public.audit_log set detail = '{}'::jsonb where action = 'electronic_invoices.deleted';
    raise exception 'FALLA 3: la bitácora aceptó un cambio';
  exception when raise_exception then
    if sqlerrm like 'FALLA 3%' then raise; end if;
  end;
  raise notice 'OK 3: la bitácora sigue sin aceptar cambios';
end $$;
rollback;
