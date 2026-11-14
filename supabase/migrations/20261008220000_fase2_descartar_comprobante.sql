-- =====================================================================
--  Fase 2 · discard_receipt(p_path)
--
--  El checkout sube el comprobante ANTES de llamar a create_order (la RPC
--  valida y guarda la URL en la misma transacción). Si create_order rechaza
--  el pedido, el archivo queda huérfano en el bucket y el público no puede
--  borrarlo (policy receipts_delete_admin). Esta función lo encola en
--  receipt_cleanup_queue para que el admin lo elimine por la API.
--
--  Protecciones: patrón de ruta del bucket, límite por IP y solo rutas que
--  ningún pedido referencia (si no, sería una vía para borrar comprobantes
--  ajenos). Idempotente.
-- =====================================================================
create or replace function public.discard_receipt(p_path text)
returns jsonb
language plpgsql security definer
set search_path = public
as $fn$
begin
  if p_path is null
     or p_path !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}/[0-9a-f-]{8,40}\.(jpg|jpeg|png|webp|pdf)$' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Ruta de comprobante no válida.');
  end if;
  if not public.is_admin() and public.rate_limit_hit('discard_ip_min', public.client_ip(), 20, 60) then
    return jsonb_build_object('ok', false, 'error', 'rate_limited',
      'message', 'Demasiados intentos seguidos. Espera un minuto.');
  end if;
  if exists (
    select 1 from public.orders
    where public.receipt_path(payment_receipt_url) = p_path
  ) then
    return jsonb_build_object('ok', false, 'error', 'in_use',
      'message', 'El comprobante pertenece a un pedido.');
  end if;
  insert into public.receipt_cleanup_queue (path, reason)
  values (p_path, 'orphan')
  on conflict (path) do nothing;
  return jsonb_build_object('ok', true);
end $fn$;
revoke all on function public.discard_receipt(text) from public;
grant execute on function public.discard_receipt(text) to anon, authenticated;
