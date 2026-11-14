-- =====================================================================
-- F-169 (B9.3, auditoría final parte 3, SRI): no se quita un plato de un
-- pedido con la factura no autorizada.
--
-- order_removal_blocker frenaba las facturas pendientes, firmadas,
-- recibidas o devueltas, pero no las no autorizadas: el plato se quitaba y
-- se devolvía sin pedir la nota de crédito, y la factura podía reenviarse
-- por el total de antes. Ahora también la frena; el aviso dice que se
-- espere la autorización o se emita de nuevo (F-166).
--
-- CREATE OR REPLACE conserva los permisos (se repiten tal cual).
-- Idempotente y no destructiva.
-- =====================================================================

create or replace function public.order_removal_blocker(p_order public.orders)
returns text
language sql stable security definer
set search_path = public
as $$
  select case
    when exists (select 1 from public.electronic_invoices i
                  where i.order_id = p_order.id and i.doc_type = '01'
                    and i.status in ('pendiente', 'firmada', 'recibida', 'devuelta', 'no_autorizada')) then
      -- F-169: también la no autorizada (se reenviaría por el total de antes).
      'La factura de este pedido todavía no está autorizada por el SRI: espera a que la autorice (o emítela de nuevo en Facturación) para quitar un plato.'
    -- P6b: con datos del cliente se pide la nota de crédito parcial; solo las
    -- facturas de antes de P6b no saben de qué plato es cada línea.
    when exists (select 1 from public.electronic_invoices i
                   join public.electronic_invoice_lines l on l.invoice_id = i.id
                  where i.order_id = p_order.id and i.doc_type = '01' and i.status = 'autorizada'
                    and i.buyer_id_type <> '07' and l.main_code <> 'ENVIO' and l.order_item_id is null) then
      'La factura de este pedido es anterior a la nota de crédito parcial: no se sabe qué línea es cada plato. Cancela el pedido con su devolución.'
  end;
$$;

revoke all on function public.order_removal_blocker(public.orders) from public, anon, authenticated;
