/**
 * 6.4 (B6.1): la captura de la transferencia, después. Cuándo el seguimiento
 * y «Mis pedidos» la piden y hasta cuándo. La regla de verdad vive en la base
 * (`create_order` pone el plazo, `attach_order_receipt` liga la captura y
 * `order_status_guard` no deja empezar la cocina sin ella; docs/03); esto
 * solo decide qué se muestra. Sin React ni Supabase.
 */
import type { TrackedOrder } from "@/lib/order-tracking";

/** Qué captura falta: la del pedido o la del anticipo de su reserva. */
export type ReceiptAsk = "order" | "advance";

/**
 * El pedido del panel con la marca de la base (`order_receipt_missing`, la
 * misma regla que no deja empezar la cocina): la tarjeta muestra «Esperando
 * la captura» en vez del paso de cocina.
 */
export type WithReceiptMissing = { receipt_missing?: boolean | null };

/**
 * La captura que el seguimiento pide, o null. Un pedido: transferencia sin
 * cobrar ni cancelar, sin captura y con plazo (solo la web lo tiene). La
 * cuenta de una reserva de la web: su anticipo sin pago por verificar ni
 * verificado (pendiente o rechazado) y la reserva abierta.
 */
export function receiptAsk(order: TrackedOrder): ReceiptAsk | null {
  if (order.status === "cancelada") return null;
  const r = order.reservation;
  if (r) {
    const missing = r.advance === "pendiente" || r.advance === "rechazado";
    return r.advance_online && r.status === "abierta" && missing ? "advance" : null;
  }
  return order.payment_method === "transferencia" &&
    order.payment_status === "pendiente" &&
    order.has_receipt === false &&
    !!order.receipt_deadline_at
    ? "order"
    : null;
}

/** El plazo para subirla (el del pedido o el de su reserva), o null. */
export function receiptDeadline(order: TrackedOrder): string | null {
  return (
    (order.reservation
      ? order.reservation.receipt_deadline_at
      : order.receipt_deadline_at) ?? null
  );
}

/** Lo que «Mis pedidos» (con cuenta) lee de su propio pedido. */
export interface OwnOrderReceiptRow {
  status: string;
  payment_method: string | null;
  payment_status: string | null;
  payment_receipt_url?: string | null;
  receipt_deadline_at?: string | null;
  reservation_account_id?: string | null;
}

/**
 * «Mis pedidos» con cuenta: ¿a este pedido le falta su captura? La cuenta de
 * una reserva se resuelve en su seguimiento (su anticipo es de la reserva).
 */
export function ownOrderNeedsReceipt(row: OwnOrderReceiptRow): boolean {
  return (
    row.status !== "cancelada" &&
    !row.reservation_account_id &&
    row.payment_method === "transferencia" &&
    row.payment_status === "pendiente" &&
    !row.payment_receipt_url &&
    !!row.receipt_deadline_at
  );
}
