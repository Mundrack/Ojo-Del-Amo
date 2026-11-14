-- =====================================================================
-- F-93 (Q-B6.10, 25-oct): un pedido cobrado que pasó por «Entregado» no se
-- devuelve ni se anula, aunque vuelva a la cocina; se prepara y se entrega.
--
-- La base ya lo rechaza (request_refund, void_order y decide_refund miran
-- order_was_delivered), pero la tarjeta seguía ofreciendo «Cancelar pedido».
-- order_was_delivered es interna (sin EXECUTE para la API): esta columna
-- calculada le da a la tarjeta solo el sí o el no, y solo al personal, como
-- order_can_undo. El público recibe false.
--
-- Idempotente y no destructiva.
-- =====================================================================

create or replace function public.order_delivered_paid(o public.orders)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select o.payment_status = 'pagada'
     and public.order_was_delivered(o)
     and exists (select 1 from public.profiles me where me.id = auth.uid() and me.role in ('admin', 'personal'));
$$;

revoke all on function public.order_delivered_paid(public.orders) from public, anon;
grant execute on function public.order_delivered_paid(public.orders) to authenticated;
comment on function public.order_delivered_paid(public.orders) is
  'F-93: si un pedido está cobrado y pasó por «Entregado» (ya no se devuelve ni se anula, Q-B6.10), como columna calculada para la tarjeta; solo al personal.';
