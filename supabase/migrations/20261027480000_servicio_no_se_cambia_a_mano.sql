-- =====================================================================
-- F-136 (4) · El servicio de un pedido tampoco se cambia a mano
--
-- orders.service_charge (20261027450000) es dinero: lo fija create_order y
-- lo bajan quitar o mover un plato. Como el resto de los montos (F-47), por
-- la API nadie lo cambia, tampoco el dueño: subirlo bajaría los ingresos de
-- Finanzas y movería la propina de la factura y el pasivo de los libros.
-- orders_amounts_guard lo suma a su lista y el disparador lo vigila.
--
-- Idempotente y no destructiva.
-- =====================================================================

create or replace function public.orders_amounts_guard()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if current_user = 'authenticated'
     and (new.subtotal is distinct from old.subtotal
          or new.total is distinct from old.total
          or new.delivery_fee is distinct from old.delivery_fee
          or new.delivery_fee_source is distinct from old.delivery_fee_source
          or new.online_payment is distinct from old.online_payment
          -- F-136: el servicio en el local.
          or new.service_charge is distinct from old.service_charge) then
    raise exception 'Los montos del pedido los calcula la base: no se cambian a mano.'
      using errcode = '42501';
  end if;
  return new;
end $$;
revoke all on function public.orders_amounts_guard() from public, anon, authenticated;
comment on function public.orders_amounts_guard() is
  'F-47: rechaza por la API (rol authenticated, también el dueño) los cambios de orders.subtotal, total, delivery_fee, delivery_fee_source, desde 3b online_payment y desde F-136 service_charge; los calculan las RPC.';
drop trigger if exists trg_orders_amounts_guard on public.orders;
create trigger trg_orders_amounts_guard
  before update of subtotal, total, delivery_fee, delivery_fee_source, online_payment, service_charge
  on public.orders
  for each row execute function public.orders_amounts_guard();
