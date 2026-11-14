-- =====================================================================
-- F-160 (B9.3, auditoría final parte 6): quien confirma los cobros ve los
-- comprobantes de su sucursal.
--
-- El bucket privado payment-receipts solo se leía con is_admin()
-- (receipts_select_admin, Fase 4, cuando solo el dueño cobraba). Desde G03
-- el encargado de caja confirma los cobros por transferencia (docs/25
-- §6.2), pero el botón «Ver comprobante» de su tarjeta siempre fallaba: o
-- confirmaba sin ver la captura o llamaba al dueño.
--
-- receipts_select_staff: el personal lee un comprobante si es de un pedido
-- o de un pago de reserva de una sucursal donde tiene payments.confirm
-- (receipt_visible_to_staff, que la policy llama). Un archivo suelto, que
-- no es de ningún pedido ni reserva, sigue siendo solo del dueño. Dos
-- índices parciales para que la búsqueda por URL no recorra la tabla.
--
-- Idempotente y no destructiva.
-- =====================================================================

create index if not exists orders_payment_receipt_url_idx
  on public.orders (payment_receipt_url) where payment_receipt_url is not null;
create index if not exists reservation_payments_receipt_url_idx
  on public.reservation_payments (receipt_url) where receipt_url is not null;

-- El comprobante (su ruta en el bucket) es de un pedido o de un pago de
-- reserva de una sucursal donde quien consulta confirma cobros.
create or replace function public.receipt_visible_to_staff(p_name text)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select p_name is not null and (
    exists (select 1 from public.orders o
              join public.branches b on b.id = o.branch_id
             where b.tenant_id = public.current_tenant_id()
               and o.payment_receipt_url
                   = public.app_storage_host() || '/storage/v1/object/public/payment-receipts/' || p_name
               and public.has_permission('payments.confirm', o.branch_id))
    or exists (select 1 from public.reservation_payments rp
                 join public.reservations r on r.id = rp.reservation_id
                where r.tenant_id = public.current_tenant_id()
                  and rp.receipt_url
                      = public.app_storage_host() || '/storage/v1/object/public/payment-receipts/' || p_name
                  and public.has_permission('payments.confirm', r.branch_id)));
$$;

revoke all on function public.receipt_visible_to_staff(text) from public, anon;
grant execute on function public.receipt_visible_to_staff(text) to authenticated;

drop policy if exists receipts_select_staff on storage.objects;
create policy receipts_select_staff on storage.objects for select to authenticated
  using (bucket_id = 'payment-receipts' and public.receipt_visible_to_staff(name));
