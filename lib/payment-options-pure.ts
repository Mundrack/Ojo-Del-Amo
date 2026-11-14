import type { FlowPayment } from "@/lib/order-flow-pure";
import type { OrderType, PaymentOptions } from "@/lib/types";

/**
 * Las formas de pago que el dueño enciende para la web (1.7), sin React ni
 * Supabase: los valores de fábrica, la lectura de la respuesta de la base y
 * qué aviso de pago en el local corresponde a cada tipo de pedido. La regla
 * de qué forma vale en cada tipo está en `allowedPayments`
 * (lib/order-flow-pure.ts), espejo de `create_order`.
 */

/** Las claves de `PaymentOptions`, en el orden en que el panel las muestra. */
export const PAYMENT_OPTION_KEYS = [
  "card_on_site",
  "cash_on_pickup",
  "cash_on_delivery",
  // 3b: la tarjeta en línea (PayPhone); una base anterior no la manda.
  "card_online",
] as const satisfies readonly (keyof PaymentOptions)[];

/** Las que toda base manda; `card_online` llegó después (3b). */
const REQUIRED_OPTION_KEYS = [
  "card_on_site",
  "cash_on_pickup",
  "cash_on_delivery",
] as const;

/**
 * Formas de pago de fábrica: las mismas que los valores por defecto de
 * `payment_settings` y de `get_payment_options()` (migración
 * `20261015050000`). La web las usa mientras la base responde; la
 * transferencia se ofrece hasta saber si hay cuenta (D82): la base decide.
 */
export const DEFAULT_PAYMENT_OPTIONS: PaymentOptions = {
  card_on_site: true,
  cash_on_pickup: false,
  cash_on_delivery: false,
  card_online: false,
  transfer: true,
};

/**
 * Lee la respuesta de `get_payment_options` (o de `update_payment_options`):
 * las tres claves tienen que ser booleanas; si falta alguna o no tiene la
 * forma esperada, devuelve null y quien llama sigue con lo que tenía. D82:
 * `transfer` (si hay cuenta para transferir) solo llega de
 * `get_payment_options`; sin la clave, la transferencia vale.
 */
export function parsePaymentOptions(raw: unknown): PaymentOptions | null {
  if (!raw || typeof raw !== "object") return null;
  const record = raw as Record<string, unknown>;
  if (!REQUIRED_OPTION_KEYS.every((k) => typeof record[k] === "boolean")) return null;
  const options: PaymentOptions = {
    card_on_site: record.card_on_site === true,
    cash_on_pickup: record.cash_on_pickup === true,
    cash_on_delivery: record.cash_on_delivery === true,
    card_online: record.card_online === true,
  };
  if (typeof record.transfer === "boolean") options.transfer = record.transfer;
  return options;
}

export type OnSiteNoteKey =
  | "cash_note"
  | "cash_note_pickup"
  | "cash_note_delivery"
  | "card_note_table"
  | "card_note_pickup";

/**
 * Clave de `checkout.*` que dice cuándo se paga en efectivo o con tarjeta en
 * el local según el tipo de pedido (en la mesa, al retirar o al recibir);
 * null para la transferencia, que tiene su propio aviso.
 */
export function onSiteNoteKey(
  orderType: OrderType,
  payment: FlowPayment
): OnSiteNoteKey | null {
  if (payment === "efectivo") {
    if (orderType === "para_llevar") return "cash_note_pickup";
    return orderType === "domicilio" ? "cash_note_delivery" : "cash_note";
  }
  if (payment === "tarjeta") {
    return orderType === "para_llevar" ? "card_note_pickup" : "card_note_table";
  }
  return null;
}
