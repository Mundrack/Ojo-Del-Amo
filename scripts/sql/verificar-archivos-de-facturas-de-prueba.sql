-- =====================================================================
-- F-182 · Los archivos de una factura de prueba borrada también se van
-- (migración 20261027530000, docs/02) · pruebas como postgres (CI). El
-- bloque va en una transacción que se deshace.
--
-- invoice_orphan_files da los archivos del ambiente de pruebas de más de un
-- día cuya factura ya no existe; nunca los de una factura que existe (aunque
-- su ruta no se haya anotado), ni los recientes, ni los de producción.
-- =====================================================================
\set ON_ERROR_STOP on

begin;
do $$
declare
  v_inv  public.electronic_invoices%rowtype;
  v_gone text := '1/' || lpad((floor(random() * 1e15))::bigint::text, 49, '9');
  v_list jsonb;
begin
  select * into v_inv from public.electronic_invoices where environment = 1 order by created_at limit 1;
  insert into storage.objects (bucket_id, name, created_at)
  -- Más viejos que lo que ya haya en el bucket: la lista va de lo más viejo a lo nuevo.
  values ('invoices', v_gone || '.xml', now() - interval '400 days'),
         ('invoices', v_gone || '-firmado.xml', now() - interval '400 days'),
         ('invoices', v_gone || '.pdf', now() - interval '400 days'),
         ('invoices', '1/' || lpad('7', 49, '8') || '.xml', now() - interval '1 hour'),
         ('invoices', '2/' || lpad('5', 49, '6') || '.xml', now() - interval '400 days');
  if v_inv.id is not null then
    insert into storage.objects (bucket_id, name, created_at)
    values ('invoices', '1/' || v_inv.access_key || '.xml', now() - interval '400 days');
  end if;
  v_list := public.invoice_orphan_files(200);
  if not (v_list @> jsonb_build_array(v_gone || '.xml', v_gone || '-firmado.xml', v_gone || '.pdf')) then
    raise exception 'FALLA: debía dar los tres archivos de la factura que ya no existe: %', v_list;
  end if;
  if v_list @> jsonb_build_array('1/' || lpad('7', 49, '8') || '.xml')
     or v_list @> jsonb_build_array('2/' || lpad('5', 49, '6') || '.xml')
     or (v_inv.id is not null and v_list @> jsonb_build_array('1/' || v_inv.access_key || '.xml')) then
    raise exception 'FALLA: no debía dar lo reciente, lo de producción ni el archivo de una factura que existe: %',
      v_list;
  end if;
  raise notice 'OK: da los archivos de pruebas sin factura; no los recientes, ni los de producción, ni los de una factura que existe';
end $$;
rollback;
