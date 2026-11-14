-- =====================================================================
-- F-166, complemento: replaced_order_id sin llave foránea.
--
-- La migración 20261027410000 ligó electronic_invoices.replaced_order_id a
-- orders con una llave foránea: PostgREST vio dos relaciones entre las dos
-- tablas y dejó de poder incrustar las facturas de un pedido sin pista
-- («more than one relationship was found»), lo que rompía Mis pedidos y
-- cualquier lectura que pide orders con electronic_invoices(...). La
-- columna queda como referencia simple: los pedidos no se borran (R6), así
-- que la llave no protegía nada.
--
-- Idempotente y no destructiva.
-- =====================================================================

alter table public.electronic_invoices
  drop constraint if exists electronic_invoices_replaced_order_id_fkey;

comment on column public.electronic_invoices.replaced_order_id is
  'F-166: el pedido de una factura «reemplazada» (su order_id queda vacío para que la nueva sea la del pedido). Sin llave foránea a propósito: con dos relaciones, PostgREST no incrusta las facturas de un pedido.';
