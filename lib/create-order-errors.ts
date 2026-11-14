// Los códigos de error de `create_order`, aparte de lib/types.ts para que ese
// archivo no pase de 300 líneas (regla de tamaño, docs/00). Se reexportan desde
// lib/types.ts: quien los importa de ahí no cambia.

/** Códigos que devuelve `create_order` (ver docs/03). Deben coincidir con la función SQL. */
export type CreateOrderError =
  | "invalid_input"
  | "invalid_order_type"
  | "invalid_payment_method"
  | "invalid_billing_type"
  | "missing_name"
  | "invalid_billing_id"
  | "invalid_reservation"
  | "empty_cart"
  | "too_many_items"
  | "invalid_quantity"
  | "invalid_items"
  | "invalid_total"
  | "out_of_stock"
  | "rate_limited"
  | "too_many_unpaid"
  | "missing_consent"
  | "invalid_location"
  | "out_of_coverage"
  | "payment_not_allowed"
  | "billing_required"
  | "item_not_available"
  // F-85: la captura que llega al crear, con la regla de attach_order_receipt.
  | "receipt_not_found"
  | "in_use"
  // D123: fuera del horario del local (un pedido de ahora, o la hora reservada).
  | "closed_now"
  | "reservation_closed"
  // D126: un plato que no se vende ese día (el de la reserva u hoy).
  | "item_not_on_day"
  | "internal_error";
