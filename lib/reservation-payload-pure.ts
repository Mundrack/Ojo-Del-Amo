import type { CartLine } from "@/lib/cart-store";
import type { OrderDetails } from "@/lib/order-flow-pure";
import {
  buildOrderPayload,
  cartToItems,
  type CheckoutForm,
  type CreateOrderItem,
  type CreateOrderPayload,
} from "@/lib/order-payload-pure";
import {
  accountNames,
  linesByAccount,
  type ReservationPlan,
} from "@/lib/guided-reservation-pure";

/**
 * Lo que viaja a `create_reservation` desde la web (6.1, parte B, docs/03):
 * los datos de la reserva y, aparte, sus cuentas con sus platos. Los campos
 * salen de `buildOrderPayload`, así se limpian igual que un pedido; el monto
 * del anticipo no viaja: lo calcula la base con el plan (todo o la mitad).
 * Sin React ni Supabase.
 */
export type CreateReservationPayload = CreateOrderPayload;

/** Una cuenta de la reserva: su nombre y sus platos, sin precios. */
export interface CreateReservationAccount {
  [key: string]: string | CreateOrderItem[];
  name: string;
  items: CreateOrderItem[];
}

/** Lo que solo lleva la factura: con cuentas separadas, cada una la da en el local. */
const BILLING_KEYS = [
  "billing_type",
  "billing_name",
  "billing_id",
  "billing_email",
  "billing_address",
] as const;

/** El `p_reservation` de `create_reservation` a partir del pedido guiado. */
export function buildReservationPayload(
  details: OrderDetails,
  form: CheckoutForm,
  plan: ReservationPlan,
  clientRef: string,
  receiptUrl: string | null,
  privacyVersion: string
): CreateReservationPayload {
  const order = buildOrderPayload(
    { ...details, orderType: "reserva", payment: "transferencia" },
    form,
    clientRef,
    receiptUrl,
    privacyVersion
  );
  const payload: CreateReservationPayload = {
    client_ref: order.client_ref,
    customer_name: order.customer_name,
    customer_phone: order.customer_phone,
    reservation_at: order.reservation_at,
    people_count: order.people_count,
    branch_id: order.branch_id,
    advance_plan: plan.advance,
    payment_method: "transferencia",
    payment_receipt_url: order.payment_receipt_url,
    consent_version: order.consent_version,
    allergy_notes: order.allergy_notes,
    health_consent: order.health_consent,
    notes: order.notes,
  };
  if (!plan.split) {
    for (const key of BILLING_KEYS) payload[key] = order[key];
  }
  return payload;
}

/** Las cuentas con sus platos, en orden; sin cuentas separadas, una a nombre del titular. */
export function reservationAccounts(
  plan: ReservationPlan,
  holder: string,
  cart: CartLine[]
): CreateReservationAccount[] {
  const names = accountNames(plan, holder);
  const lines = linesByAccount(cart, names.length);
  return names.map((name, i) => ({ name, items: cartToItems(lines[i] ?? []) }));
}
