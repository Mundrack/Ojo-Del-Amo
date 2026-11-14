-- =====================================================================
-- F-47 · Los montos de un pedido no se cambian por la API
-- =====================================================================
-- La investigación de P6 (21-oct) encontró que el dueño podía cambiar por la
-- API (un PATCH a orders) el subtotal, el total y el envío de un pedido,
-- también de uno facturado: orders_staff_guard limita al personal, pero el
-- dueño pasa, y orders_action_guard no mira los montos. Ninguna pantalla lo
-- hace: los montos los calcula la base (create_order y, desde P6, quitar un
-- plato con devolución).
--
-- Mismo patrón que orders_stock_guard: el rol authenticated (también el
-- dueño) no los cambia; las RPC (postgres) sí. Idempotente.
-- =====================================================================

create or replace function public.orders_amounts_guard()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
begin
  if current_user = 'authenticated'
     and (new.subtotal is distinct from old.subtotal
          or new.total is distinct from old.total
          or new.delivery_fee is distinct from old.delivery_fee
          or new.delivery_fee_source is distinct from old.delivery_fee_source) then
    raise exception 'Los montos del pedido los calcula la base: no se cambian a mano.'
      using errcode = '42501';
  end if;
  return new;
end $$;
revoke all on function public.orders_amounts_guard() from public, anon, authenticated;
comment on function public.orders_amounts_guard() is
  'F-47: rechaza por la API (rol authenticated, también el dueño) los cambios de orders.subtotal, total, delivery_fee y delivery_fee_source; los calculan las RPC.';

drop trigger if exists trg_orders_amounts_guard on public.orders;
create trigger trg_orders_amounts_guard
  before update of subtotal, total, delivery_fee, delivery_fee_source on public.orders
  for each row execute function public.orders_amounts_guard();
