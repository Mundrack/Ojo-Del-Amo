-- =====================================================================
-- F-182 · Los archivos de una factura de prueba borrada también se van
--
-- delete_test_invoice borra la fila, pero el XML, el XML firmado y el RIDE
-- quedaban en el bucket invoices, con la cédula, el nombre, el correo y la
-- dirección del comprador (B9.3, parte 4: 92 de 100 facturas de prueba
-- borradas seguían con sus archivos). invoices_expired solo ve las de
-- producción vencidas y el bucket no deja borrar desde SQL.
--
-- invoice_orphan_files (solo service_role) da los archivos del ambiente de
-- pruebas (1/<clave de acceso>…) de más de un día cuya factura ya no existe;
-- la limpieza diaria (receipt-cleanup) los borra del bucket. Se compara la
-- clave de acceso, no las rutas guardadas: un archivo de una factura que
-- existe nunca se toca, aunque su ruta no se haya anotado. Producción nunca:
-- sus facturas no se borran (se purgan a los 7 años con sus archivos).
--
-- Idempotente y no destructiva.
-- =====================================================================

create or replace function public.invoice_orphan_files(p_limit int)
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select coalesce(jsonb_agg(q.name order by q.created_at), '[]'::jsonb)
    from (select o.name, o.created_at
            from storage.objects o
           where o.bucket_id = 'invoices'
             and o.name ~ '^1/[0-9]{49}(\.xml|\.pdf|-firmado\.xml)$'
             and o.created_at < now() - interval '1 day'
             and not exists (select 1 from public.electronic_invoices i
                              where i.environment = 1
                                and i.access_key = substring(o.name from '^1/([0-9]{49})'))
           order by o.created_at
           limit greatest(least(coalesce(p_limit, 50), 200), 1)) q;
$$;
revoke all on function public.invoice_orphan_files(int) from public, anon, authenticated;
grant execute on function public.invoice_orphan_files(int) to service_role;
comment on function public.invoice_orphan_files(int) is
  'F-182: los archivos del ambiente de pruebas (1/<clave de acceso>.xml, -firmado.xml y .pdf) de más de un día cuya factura ya no existe; los borra la limpieza diaria (receipt-cleanup). Solo service_role.';
