import { REASON_MAX, REASON_MIN } from "@/lib/strong-auth-pure";

/**
 * Los motivos de la lista del bloque 3 (filas 3.4 y 3.5): revertir un cobro
 * y, desde P4 a P6, cancelar, anular, rehacer un plato, dar una cortesía y
 * quitar un plato; desde B6.6 (F-46), volver un pedido a la cocina. Espejo
 * de la tabla `order_action_reasons` (migración 20261016020000), que es la
 * que manda: `request_revert` y las demás RPC que reciben un motivo
 * (`cancel_order`, `void_order`, `request_refund`, `request_item_removal`,
 * `correct_order_item`, `add_courtesy_item`, `reopen_order` y, desde D62,
 * `remove_unpaid_item`) vuelven a validar el código y la nota con
 * `order_reason_ok`; `decide_refund` no
 * recibe motivo de la lista: autoriza o rechaza lo pedido, y al rechazar pide
 * su nota. `tests/unit/motivos.test.ts` compara
 * esta lista con la migración y con las claves `admin.orders.reasons.*`.
 */

/** Las acciones con motivo, como las nombra la base. */
export const ORDER_ACTIONS = [
  "cancel",
  "revert",
  "void",
  "remake",
  "courtesy",
  "removal",
  "reopen",
] as const;
export type OrderAction = (typeof ORDER_ACTIONS)[number];

/** Un motivo de la lista; `needsNote` pide además una nota (el «Otro motivo»). */
export interface OrderReason {
  code: string;
  needsNote: boolean;
}

const OTHER: OrderReason = { code: "other", needsNote: true };
const plain = (...codes: string[]): OrderReason[] =>
  codes.map((code) => ({ code, needsNote: false }));

/** Los motivos de cada acción, en el orden en que se muestran («Otro» al final). */
export const ORDER_REASONS: Record<OrderAction, readonly OrderReason[]> = {
  cancel: [
    ...plain(
      "customer_request",
      "duplicate",
      "out_of_stock",
      "payment_not_received",
      "no_show",
      "entry_error"
    ),
    OTHER,
  ],
  revert: [
    ...plain(
      "marked_by_mistake",
      "transfer_not_received",
      "duplicate_charge",
      "wrong_method"
    ),
    OTHER,
  ],
  // D61: «Error al registrar el pedido» también al anular y al quitar un plato
  // (lo descontado vuelve sin merma; con la cocina empezada, solo el dueño).
  void: [
    ...plain(
      "restaurant_error",
      "customer_left",
      "unpaid_left",
      "duplicate",
      "entry_error"
    ),
    OTHER,
  ],
  remake: [...plain("wrong_dish", "defective", "quality"), OTHER],
  courtesy: [
    ...plain("service_recovery", "regular_customer", "promotion", "guest"),
    OTHER,
  ],
  // D62 (respuesta del dueño del 30-oct): «Salió otro plato» también al
  // quitar un plato (ya se preparó y el cliente no se lo queda: merma).
  removal: [
    ...plain(
      "customer_request",
      "rejected_replacement",
      "defective_not_replaceable",
      "out_of_stock_after_payment",
      "entry_error",
      "wrong_dish"
    ),
    OTHER,
  ],
  reopen: [...plain("status_by_mistake", "items_missing"), OTHER],
};

/** Largo de la nota que acepta la base (`order_reason_ok`): el mismo del motivo de 2.5. */
export const REASON_NOTE_MIN = REASON_MIN;
export const REASON_NOTE_MAX = REASON_MAX;

/** El motivo de la lista con ese código, o undefined si no es de esa acción. */
export function reasonOf(action: OrderAction, code: string): OrderReason | undefined {
  return ORDER_REASONS[action].find((r) => r.code === code);
}

/**
 * true si el motivo es de la lista de la acción y la nota cumple: con
 * «Otro motivo», de 3 a 300 caracteres; con cualquiera, no más de 300.
 * Misma regla que `order_reason_ok`.
 */
export function reasonChoiceOk(action: OrderAction, code: string, note: string): boolean {
  const reason = reasonOf(action, code);
  if (!reason) return false;
  const length = [...note.trim()].length;
  if (length > REASON_NOTE_MAX) return false;
  return !reason.needsNote || length >= REASON_NOTE_MIN;
}

/** Forma de un código de motivo (`order_action_reasons.code`). */
const REASON_CODE = /^[a-z_]{1,40}$/;

/**
 * El motivo de la lista que guardó la bitácora (3.4: revertir un cobro),
 * para traducirlo con `admin.orders.reasons.*`; null si no trae.
 */
export function auditReasonCode(detail: Record<string, unknown>): string | null {
  const code = detail.reason_code;
  return typeof code === "string" && REASON_CODE.test(code) ? code : null;
}
