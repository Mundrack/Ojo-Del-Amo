-- =====================================================================
-- F-136 (3) · La web avisa el servicio antes de pedir
--
-- El 10 % de servicio (20261027450000) se suma en el local (restaurante y
-- reserva). get_payment_options v4 devuelve también service_charge_pct (el
-- del emisor de la sucursal principal, 0 si no hay) para que la web y
-- «Nueva orden» lo avisen en «Tu pedido»; el monto lo calcula la base al
-- crear el pedido.
--
-- Idempotente y no destructiva.
-- =====================================================================

create or replace function public.get_payment_options()
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select jsonb_build_object(
    'card_on_site', coalesce(ps.card_on_site, true),
    'cash_on_pickup', coalesce(ps.cash_on_pickup, false),
    'cash_on_delivery', coalesce(ps.cash_on_delivery, false),
    -- 3b: la tarjeta en línea, con el interruptor y las claves de PayPhone.
    'card_online', coalesce(ps.card_online, false)
      and exists (select 1 from public.integration_secrets s
                   where s.tenant_id = public.current_tenant_id() and s.provider = 'payphone'),
    'invoicing_on', public.is_module_enabled('module_facturacion'),
    'final_consumer_cap', public.sri_final_consumer_cap(public.default_branch_id()),
    -- F-136: el porcentaje de servicio en el local, para avisarlo.
    'service_charge_pct', public.service_charge_pct(public.default_branch_id()))
  from (select 1) as one
  left join public.payment_settings ps on ps.id = 1;
$$;

revoke all on function public.get_payment_options() from public;
grant execute on function public.get_payment_options() to anon, authenticated;
comment on function public.get_payment_options() is
  '1.7: formas de pago que la web ofrece al público ({card_on_site, cash_on_pickup, cash_on_delivery}; desde 3b, card_online: el interruptor y las claves de PayPhone); sin fila, los valores por defecto. 3.3: también invoicing_on (Facturación encendida) y final_consumer_cap (el tope de consumidor final de la sucursal principal, la de la web y la de «Nueva orden»), para pedir los datos del comprador antes de cobrar. F-136: service_charge_pct, el porcentaje de servicio que se suma en el local (restaurante y reserva), para avisarlo en «Tu pedido». El cuadro «Cobrar» de un pedido guardado usa get_charge_rule (el tope de su sucursal y el importe de su factura).';
