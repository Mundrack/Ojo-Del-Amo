/**
 * Devolución en dos pasos (P4b, regla R3 del dueño, `docs/39` §6): la caja la
 * pide y un gerente la autoriza. Lo decide todo la base (`request_refund`,
 * `decide_refund`); aquí solo lo que la pantalla necesita para ofrecerlo.
 */

/** La devolución pedida y pendiente de un pedido (`order_refund_request`, sin montos). */
export interface OrderRefundRequest {
  id: string;
  /**
   * cancel: la cocina no empezó (R2); void: empezó y la falla es nuestra (R1);
   * revert: revertir el cobro (P4c, F-30), que no pausa el pedido;
   * removal: quitar un plato con su devolución (P6a), que tampoco lo pausa;
   * payment_fix: corregir la forma de pago del cobro (D100), tampoco.
   */
  kind: "cancel" | "void" | "revert" | "removal" | "payment_fix";
  /** P6a: el plato y cuántos se pidió quitar (sin montos). */
  item?: { name: string; quantity: number } | null;
  /** D100: la forma de pago a la que se pidió corregir el cobro. */
  new_method?: string | null;
  reason_code: string;
  /** La nota de quien pidió: solo llega a quien decide (`payments.refund` o el dueño). */
  note?: string | null;
  /** El nombre de quien la pidió, o null si su perfil no lo tiene. */
  requested_by: string | null;
  requested_at: string;
  /** La pidió la cuenta en sesión (la base no la deja decidir, salvo al dueño). */
  mine: boolean;
}

export type WithRefundRequest = { refund_request?: OrderRefundRequest | null };

/**
 * D61: «Error al registrar el pedido». Con la cocina empezada, lo descontado
 * vuelve al inventario sin merma (nadie lo cocinó) y lo autoriza solo el
 * dueño (`void_order`, `decide_refund`); sin cobrar, también quita un plato
 * (`remove_unpaid_item`, D62).
 */
export const ENTRY_ERROR_REASON = "entry_error";

/**
 * D62 (respuesta del dueño del 30-oct): «Salió otro plato». El plato ya se
 * preparó y el cliente no se lo queda (pidió otro, que se agrega con
 * «Agregar platos»): sale de la cuenta y lo usado queda como merma.
 */
export const WRONG_DISH_REASON = "wrong_dish";

/**
 * D62: los dos motivos con que se quita un plato de una orden sin cobrar
 * (`remove_unpaid_item`): nadie lo preparó (sin merma; con la cocina
 * empezada, solo el dueño) o salió y el cliente no se lo queda (merma; el
 * dueño o quien anula). Es la lista de la base; si difieren, manda ella.
 */
export const UNPAID_REMOVAL_REASONS: readonly string[] = [
  ENTRY_ERROR_REASON,
  WRONG_DISH_REASON,
];

/**
 * R1: con la cocina empezada solo se devuelve si la falla es del restaurante,
 * el pedido está duplicado o, desde D61, se registró por error. Es la misma
 * lista que `request_refund`; si algún día difieren, manda la base y su
 * mensaje.
 */
export const AFTER_KITCHEN_REFUND_REASONS: readonly string[] = [
  "restaurant_error",
  "duplicate",
  ENTRY_ERROR_REASON,
];

/**
 * D61: true si ese motivo, con la cocina empezada, lo autoriza solo el dueño
 * (el error de registro: lo descontado vuelve sin merma). Es la regla de
 * `void_order` y `decide_refund`; el cuadro solo la avisa y la base la exige
 * a quien autoriza.
 */
export function ownerOnlyAfterKitchen(code: string, kitchenStarted: boolean): boolean {
  return kitchenStarted && code === ENTRY_ERROR_REASON;
}

/**
 * R1 al quitar un plato (P6a): con la cocina empezada no se devuelve por
 * arrepentimiento del cliente. Es la regla de `request_item_removal`.
 */
export const NOT_AFTER_KITCHEN_REMOVAL_REASONS: readonly string[] = ["customer_request"];

/** Motivos de «Cancelar» que no aplican a un pedido cobrado. */
export const NOT_FOR_PAID_REASONS: readonly string[] = ["payment_not_received"];
