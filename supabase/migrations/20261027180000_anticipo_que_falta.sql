-- =====================================================================
-- El anticipo que falta de una reserva, con la misma base que lo reparte
-- (B9.3 del plan de cierre, auditoría final parte 2: dinero; F-132).
--
-- reservation_advance_expected sumaba el total de toda cuenta sin
-- cancelar, también las ya cobradas en el local y lo que se agregó
-- después. Cobrada una cuenta en el local y subida después la captura del
-- anticipo desde otra, attach_order_receipt pedía de más, se verificaba de
-- más y reservation_apply_advance no tenía dónde repartirlo: quedaba dinero
-- verificado sin plato. v2 usa la base de reservation_apply_advance: las
-- líneas pedidas al reservar de las cuentas sin cobrar ni cancelar (todo o
-- la mitad), menos lo que el anticipo ya pagó de ellas. En una reserva
-- recién hecha da lo mismo que create_reservation.
--
-- Idempotente y no destructiva.
-- =====================================================================

create or replace function public.reservation_advance_expected(p_reservation uuid)
returns numeric
language sql stable security definer
set search_path = public
as $$
  select greatest(0, case r.advance_plan
                       when 'total' then t.subtotal
                       when 'mitad' then round(t.subtotal / 2, 2)
                       else 0
                     end - t.prepaid)::numeric(12,2)
    from public.reservations r
    cross join lateral (
      select coalesce(sum(i.subtotal), 0)::numeric(12,2) as subtotal,
             coalesce(sum(i.prepaid), 0)::numeric(12,2) as prepaid
        from public.reservation_accounts a
        join public.orders o on o.reservation_account_id = a.id
        join public.order_items i on i.order_id = o.id
       where a.reservation_id = r.id and o.status <> 'cancelada' and o.payment_status = 'pendiente'
         and i.preordered and i.line_kind = 'normal') t
   where r.id = p_reservation
$$;

revoke all on function public.reservation_advance_expected(uuid) from public, anon, authenticated;
comment on function public.reservation_advance_expected(uuid) is
  '6.4 (F-84): el anticipo que falta de una reserva según su plan. Desde B9.3 (F-132), con la base de reservation_apply_advance: las líneas pedidas al reservar de las cuentas sin cobrar ni cancelar (todo o la mitad), menos lo que el anticipo ya pagó de ellas. La usan attach_order_receipt y track_orders_v2. Interna.';
