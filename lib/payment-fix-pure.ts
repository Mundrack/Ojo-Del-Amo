import type { OrderInvoiceBadge } from "@/lib/sri-pure";
import type { OrderRefundRequest } from "@/lib/refund-pure";
import type { BillingType, PaymentMethod } from "@/lib/types";

/**
 * Corregir el cobro (D100, F-256): la forma de pago de un pedido cobrado se
 * corrige en dos pasos (`request_payment_fix` y `decide_refund`), y la base
 * decide qué pasa con la factura según la ley. Aquí solo lo que la pantalla
 * necesita para ofrecerlo y explicarlo; si algo difiere, manda la base y su
 * `message`.
 */

/** Las formas de pago a las que se puede corregir un cobro. */
const FIXABLE_METHODS = ["efectivo", "tarjeta", "transferencia"] as const;
export type FixableMethod = (typeof FIXABLE_METHODS)[number];

/**
 * Los casos de la factura (`order_payment_fix_case` y `order_payment_fix_apply`):
 * sin factura; por enviar (se corrige antes de salir); devuelta o no
 * autorizada (se rectifica con el mismo número y la misma clave); en camino
 * al SRI (no se toca); autorizada con datos (factura nueva y nota de crédito
 * por el total de la anterior); autorizada a consumidor final (solo la caja);
 * y, al autorizar, la factura que ya decía la forma correcta (no se toca).
 */
export const PAYMENT_FIX_CASES = [
  "no_invoice",
  "invoice_pending",
  "invoice_rejected",
  "invoice_in_flight",
  "invoice_authorized",
  "invoice_final_consumer",
  "invoice_unchanged",
] as const;
export type PaymentFixCase = (typeof PAYMENT_FIX_CASES)[number];

/** ¿Es un caso conocido? Un texto que no lo es se trata como «sin factura». */
export function isPaymentFixCase(value: unknown): value is PaymentFixCase {
  return (PAYMENT_FIX_CASES as readonly unknown[]).includes(value);
}

/** Las formas a las que se puede pasar un cobro hecho con `current`. */
export function paymentFixTargets(current: PaymentMethod | null): FixableMethod[] {
  return FIXABLE_METHODS.filter((m) => m !== current);
}

const IN_FLIGHT = new Set(["firmada", "recibida"]);
const REJECTED = new Set(["devuelta", "no_autorizada"]);

/**
 * El caso que la tarjeta anticipa con lo que ya sabe (la etiqueta de la
 * factura y el comprobante del pedido), solo como aviso: el de verdad lo
 * dice la base al pedir y al autorizar (la factura puede avanzar entre
 * medio). Una factura reemplazada o anulada no es la del pedido.
 */
export function anticipatedPaymentFixCase(order: {
  invoice_badge?: OrderInvoiceBadge | null;
  billing_type: BillingType | null;
}): PaymentFixCase {
  const badge = order.invoice_badge;
  if (!badge?.number) return "no_invoice";
  if (badge.status === "pendiente") return "invoice_pending";
  if (REJECTED.has(badge.status)) return "invoice_rejected";
  if (IN_FLIGHT.has(badge.status)) return "invoice_in_flight";
  if (badge.status === "autorizada")
    return order.billing_type === "factura"
      ? "invoice_authorized"
      : "invoice_final_consumer";
  return "no_invoice";
}

/**
 * «Revisar…» de una solicitud pendiente: el cuadro que abre y el texto del
 * botón (clave de `admin.orders`).
 */
export function reviewFor(kind: OrderRefundRequest["kind"]): {
  dialog: "payment_fix" | "revert" | "refund";
  label: string;
} {
  if (kind === "payment_fix")
    return { dialog: "payment_fix", label: "payment_fix.open_review" };
  if (kind === "revert") return { dialog: "revert", label: "revert.open_review" };
  return { dialog: "refund", label: "refund.open_review" };
}

/** La etiqueta de la tarjeta con una solicitud pendiente (clave de `admin.orders`). */
export function pendingChipKey(kind: OrderRefundRequest["kind"]): string {
  if (kind === "payment_fix") return "payment_fix.chip";
  if (kind === "revert") return "revert.chip";
  return kind === "removal" ? "remove.chip" : "refund.chip";
}

/**
 * ¿Se ofrece «Corregir el cobro»? Lo pide quien cobra o devuelve en un pedido
 * cobrado con dinero, no cancelado, no pagado en línea y sin otra solicitud
 * pendiente; con o sin factura. La base vuelve a revisar todo.
 */
export function offersPaymentFix(order: {
  status: string;
  total: number;
  online_payment?: boolean | null;
  paid: boolean;
  pending: boolean;
  canRequest: boolean;
}): boolean {
  return (
    order.canRequest &&
    order.paid &&
    order.status !== "cancelada" &&
    order.total > 0 &&
    !order.online_payment &&
    !order.pending
  );
}
