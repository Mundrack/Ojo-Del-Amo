/**
 * Panel → Órdenes → Reservas (6.1, parte B-3, docs/42): lo que se lee de una
 * reserva por cuentas y las cuentas de su dinero. Sin React ni Supabase. Los
 * montos los fija la base; aquí solo se suman para mostrarlos: lo pagado de
 * una cuenta es lo que el anticipo dejó en sus platos (`order_items.prepaid`).
 */

import type { ReservationRefund } from "@/lib/reservation-refund-pure";
import { ACCOUNT_MERGED_REASON } from "@/lib/reservation-merge-pure";

/** Un plato de la cuenta, con lo que ya pagó el anticipo. */
export interface ReservationLine {
  id: string;
  name: string;
  variant_label: string | null;
  quantity: number;
  subtotal: number;
  prepaid: number;
  preordered: boolean;
  line_kind: string;
}

/** El pedido de una cuenta (uno por cuenta, desde su primer plato). */
export interface ReservationOrder {
  id: string;
  total: number;
  status: string;
  payment_status: string;
  /** B6.7: `account_merged` si la cuenta se juntó con otra. */
  cancel_reason_code?: string | null;
  items?: ReservationLine[];
}

export interface ReservationAccount {
  id: string;
  name: string;
  position: number;
  orders: ReservationOrder[];
}

/** Un pago de «Pagos de la reserva». */
export interface ReservationPayment {
  id: string;
  amount: number;
  method: string;
  status: "por_verificar" | "verificado" | "rechazado" | "devuelto";
  receipt_url?: string | null;
  note?: string | null;
  rejected_reason?: string | null;
  created_at?: string;
  verified_at?: string | null;
}

export interface ReservationRow {
  id: string;
  reserved_at: string;
  people_count: number;
  holder_name: string;
  holder_phone: string | null;
  advance_plan: "total" | "mitad" | "ninguno";
  status: "abierta" | "cerrada" | "cancelada";
  channel: "web" | "panel";
  notes?: string | null;
  seen_at: string | null;
  created_at: string;
  branch: { name: string } | null;
  accounts: ReservationAccount[];
  payments: ReservationPayment[];
  /** B11.5: las devoluciones del anticipo (solo las ve quien cobra o autoriza). */
  refunds?: ReservationRefund[];
  /** B11.5: lo retenido cuando el cliente no llegó. */
  advance_retained?: number;
  /** F-189: lo que queda del anticipo para devolver o retener (null si no cobra ni autoriza). */
  advance_unused?: number | null;
}

const LIST_ORDER = "id, total, status, payment_status, cancel_reason_code";
const DETAIL_LINES =
  "items:order_items(id, name, variant_label, quantity, subtotal, prepaid, preordered, line_kind)";

/** La lista: lo justo para cada tarjeta. */
export const RESERVATION_LIST_SELECT =
  "id, reserved_at, people_count, holder_name, holder_phone, advance_plan, status, channel, seen_at, created_at, " +
  `branch:branches(name), accounts:reservation_accounts(id, name, position, orders(${LIST_ORDER})), ` +
  "payments:reservation_payments(id, amount, method, status)";

/** Una reserva abierta: sus cuentas con sus platos y sus pagos completos. */
export const RESERVATION_DETAIL_SELECT =
  "id, reserved_at, people_count, holder_name, holder_phone, advance_plan, status, channel, notes, seen_at, created_at, " +
  `branch:branches(name), accounts:reservation_accounts(id, name, position, orders(${LIST_ORDER}, ${DETAIL_LINES})), ` +
  "payments:reservation_payments(id, amount, method, status, receipt_url, note, rejected_reason, created_at, verified_at), " +
  // B11.5: las devoluciones del anticipo y lo retenido («No llegó»); F-189: lo que queda.
  "advance_retained, advance_unused, " +
  "refunds:reservation_refund_requests(id, amount, method, status, reason_code, requested_at)";

/** Cuántas reservas trae la lista (las abiertas que vienen). */
export const RESERVATIONS_PAGE_SIZE = 100;

const round2 = (n: number) => Math.round(n * 100) / 100;

/** Cómo va el anticipo de una reserva, por sus pagos. */
export type AdvanceState = "verificado" | "por_verificar" | "rechazado" | "sin_pago";

/** El estado del anticipo por sus pagos: lo por verificar manda, después lo verificado. */
export function advanceState(payments: readonly ReservationPayment[]): AdvanceState {
  if (payments.some((p) => p.status === "por_verificar")) return "por_verificar";
  if (payments.some((p) => p.status === "verificado")) return "verificado";
  if (payments.some((p) => p.status === "rechazado")) return "rechazado";
  return "sin_pago";
}

/** El dinero de una cuenta: su pedido, el total, lo pagado por el anticipo y lo que falta. */
export interface AccountMoney {
  order: ReservationOrder | null;
  total: number;
  paid: number;
  due: number;
  charged: boolean;
  cancelled: boolean;
  /** B6.7: cancelada porque se juntó con otra cuenta. */
  merged: boolean;
}

/** Lo pagado de una cuenta (lo que el anticipo dejó en sus platos) y lo que le falta. */
export function accountMoney(account: ReservationAccount): AccountMoney {
  const order = account.orders[0] ?? null;
  if (!order)
    return {
      order,
      total: 0,
      paid: 0,
      due: 0,
      charged: false,
      cancelled: false,
      merged: false,
    };
  const paid = round2(
    (order.items ?? [])
      .filter((l) => l.line_kind === "normal")
      .reduce((s, l) => s + Number(l.prepaid ?? 0), 0)
  );
  const total = Number(order.total ?? 0);
  return {
    order,
    total,
    paid,
    due: round2(Math.max(0, total - paid)),
    charged: order.payment_status === "pagada",
    cancelled: order.status === "cancelada",
    merged:
      order.status === "cancelada" && order.cancel_reason_code === ACCOUNT_MERGED_REASON,
  };
}

/** El dinero de toda la reserva, para su tarjeta y su detalle. */
export interface ReservationMoney {
  total: number;
  verified: number;
  pending: number;
  accounts: number;
  charged: number;
}

/** El total de las cuentas vivas, lo verificado, lo por verificar y cuántas se cobraron. */
export function reservationMoney(r: ReservationRow): ReservationMoney {
  const orders = r.accounts
    .flatMap((a) => a.orders)
    .filter((o) => o.status !== "cancelada");
  const sum = (status: ReservationPayment["status"]) =>
    round2(
      r.payments
        .filter((p) => p.status === status)
        .reduce((s, p) => s + Number(p.amount), 0)
    );
  return {
    total: round2(orders.reduce((s, o) => s + Number(o.total ?? 0), 0)),
    verified: sum("verificado"),
    pending: sum("por_verificar"),
    accounts: r.accounts.length,
    charged: orders.filter((o) => o.payment_status === "pagada").length,
  };
}

/** Hasta cuántas cuentas lleva una reserva desde el panel (la web, 8). */
export const MAX_RESERVATION_ACCOUNTS = 20;

/** Dividir al llegar (22-oct): si la reserva admite otra cuenta. */
export function canAddAccount(r: Pick<ReservationRow, "status" | "accounts">): boolean {
  return r.status !== "cancelada" && r.accounts.length < MAX_RESERVATION_ACCOUNTS;
}

/** La etapa de cocina de una cuenta: sin pedido, sin empezar o ya en la cocina. */
export type KitchenStage = "none" | "waiting" | "started";

/** En qué etapa de cocina está la cuenta (la de su pedido; sin pedido, «none»). */
export function kitchenStage(account: ReservationAccount): KitchenStage {
  const order = account.orders[0];
  if (!order) return "none";
  return order.status === "nueva" ? "waiting" : "started";
}

/**
 * Cuántas porciones de un plato se pueden pasar a otra cuenta: ninguna si la
 * cuenta está cobrada o cancelada, o si no es un plato pedido; y la cuenta no
 * se queda sin platos (la base vuelve a revisarlo todo).
 */
export function movableQuantity(
  account: ReservationAccount,
  line: ReservationLine
): number {
  const m = accountMoney(account);
  if (m.charged || m.cancelled || line.line_kind !== "normal") return 0;
  const others = (m.order?.items ?? []).some(
    (l) => l.id !== line.id && l.line_kind === "normal"
  );
  return others ? line.quantity : line.quantity - 1;
}

/**
 * Las cuentas que pueden recibir un plato de `from`: sin cobrar ni cancelar y
 * en la misma etapa de cocina (o todavía sin pedido).
 */
export function moveTargets(
  accounts: readonly ReservationAccount[],
  from: ReservationAccount
): ReservationAccount[] {
  const stage = kitchenStage(from);
  return accounts.filter((a) => {
    if (a.id === from.id) return false;
    const m = accountMoney(a);
    if (m.charged || m.cancelled) return false;
    const s = kitchenStage(a);
    return s === "none" || s === stage;
  });
}

/** Las cuentas en su orden (la base no garantiza el orden de lo embebido). */
export function sortedAccounts(
  r: Pick<ReservationRow, "accounts">
): ReservationAccount[] {
  return [...r.accounts].sort((a, b) => a.position - b.position);
}

/**
 * B6.7: la reserva cambia de fecha mientras está abierta y la cocina no
 * empezó ninguna cuenta (la base lo vuelve a revisar con el historial).
 */
export function canReschedule(r: Pick<ReservationRow, "status" | "accounts">): boolean {
  return (
    r.status === "abierta" &&
    r.accounts.every((a) => accountMoney(a).cancelled || kitchenStage(a) !== "started")
  );
}

/**
 * B6.7: una cuenta se cancela sola si la reserva está abierta, su pedido no
 * está cobrado, cancelado ni en la cocina, y queda otra cuenta con pedido.
 */
export function canCancelAccount(
  r: Pick<ReservationRow, "status" | "accounts">,
  account: ReservationAccount
): boolean {
  const m = accountMoney(account);
  if (r.status !== "abierta" || !m.order || m.charged || m.cancelled) return false;
  if (kitchenStage(account) !== "waiting") return false;
  return r.accounts.some(
    (a) => a.id !== account.id && !!a.orders[0] && !accountMoney(a).cancelled
  );
}

/**
 * B6.7: las cuentas con las que se puede juntar `from`: con platos, sin
 * cobrar ni cancelar y en su misma etapa de cocina; `from` sin cortesías ni
 * platos quitados (como al pasar un plato).
 */
export function mergeTargets(
  accounts: readonly ReservationAccount[],
  from: ReservationAccount
): ReservationAccount[] {
  const m = accountMoney(from);
  if (!m.order || m.charged || m.cancelled) return [];
  if ((m.order.items ?? []).some((l) => l.line_kind !== "normal")) return [];
  const stage = kitchenStage(from);
  return accounts.filter((a) => {
    if (a.id === from.id) return false;
    const t = accountMoney(a);
    return !!t.order && !t.charged && !t.cancelled && kitchenStage(a) === stage;
  });
}
