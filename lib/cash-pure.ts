/**
 * Gerencia → Caja (G05): tipos y reglas puras de los turnos de caja y de
 * los permisos temporales. La base calcula el esperado y la diferencia; aquí
 * solo se ordena y se muestra.
 */

/** Tipos de movimiento de efectivo (`cash_movements.kind`). */
export type MovementKind = "in" | "out" | "withdrawal" | "refund";

/**
 * Los que la caja registra a mano. Una devolución («refund») solo nace de un
 * pedido, en dos pasos (P4b; `register_cash_movement` v2 la rechaza).
 */
export const MANUAL_MOVEMENT_KINDS = ["in", "out", "withdrawal"] as const;

/** Permisos que se pueden dar por un tiempo (`temporary_grants`, G03). */
export const TEMPORARY_PERMISSIONS = [
  "payments.confirm",
  "orders.create",
  "orders.update_status",
  "cash.operate",
] as const;

export interface CashRegisterOption {
  id: string;
  name: string;
  branch_id: string;
  branch_name: string;
  busy: boolean;
}

export interface CashMovement {
  id: string;
  kind: MovementKind;
  amount: number;
  reason: string;
  created_at: string;
  state: "ok" | "pending" | "rejected";
}

/** El turno abierto de la persona: sin el esperado (conteo ciego). */
export interface OpenShift {
  id: string;
  register_name: string;
  branch_name: string;
  opened_at: string;
  opening_float: number;
  cash_orders: number;
  attempts: number;
  open_tabs: number;
  movements: CashMovement[];
}

export interface PendingApproval {
  id: string;
  kind: MovementKind;
  amount: number;
  reason: string;
  created_at: string;
  by: string | null;
  register_name: string;
  /**
   * D118 §2: una salida o un retiro que, autorizado ahora, dejaría lo
   * esperado del turno bajo 0 (`my_cash_context` v4 lo calcula al leer; solo
   * lo recibe quien autoriza, nunca la caja).
   */
  over_expected: boolean;
}

/** Lo que devuelve `my_cash_context`. */
export interface CashContext {
  module_on: boolean;
  default_float: number;
  approval_threshold: number;
  /** G05b: solo para quien revisa las finanzas o el dueño (null para el cajero). */
  difference_threshold: number | null;
  registers: CashRegisterOption[];
  session: OpenShift | null;
  approvals: PendingApproval[];
}

/** Un turno en la lista de revisión (`cash_sessions_overview`). */
export interface CashSessionRow {
  id: string;
  status: "open" | "closed";
  register_name: string;
  branch_name: string;
  opened_by: string | null;
  opened_at: string;
  closed_at: string | null;
  opening_float: number;
  /** F-137: el fondo menos lo contado al cerrar el turno anterior de la caja (solo con finanzas). */
  float_gap: number | null;
  expected_cash: number | null;
  counted_cash: number | null;
  difference: number | null;
  forced: boolean;
  needs_review: boolean;
  reviewed_at: string | null;
  review_note: string | null;
  mine: boolean;
}

export interface TemporaryGrant {
  id: string;
  email: string | null;
  full_name: string | null;
  permission_key: string;
  branch_name: string;
  starts_at: string;
  ends_at: string;
  reason: string;
  active: boolean;
}

/** Lo que devuelve `temporary_grants_overview`. */
export interface GrantsOverview {
  grants: TemporaryGrant[];
  people: { user_id: string; email: string | null; full_name: string | null }[];
  branches: { id: string; name: string }[];
}

/** Cómo salió el efectivo de la caja (`cash_voids`, G05b). */
export type VoidKind =
  | "cancelado"
  | "reembolsado"
  | "eliminado"
  | "cambio_de_pago"
  | "devolucion_caja"
  | "cobro_revertido"
  | "plato_quitado";

/**
 * Quién, en una fila de Caja: su nombre o su correo; null si no hay perfil
 * (cash_voids_report v3, revisión visual del 3-nov). `person_deleted` dice
 * si había una persona cuya cuenta ya no existe; sin el indicador (los
 * turnos, donde la persona es obligatoria) un null es una cuenta borrada.
 */
export interface PersonRef {
  person: string | null;
  person_deleted?: boolean;
}

/** Lo que se pinta de la persona: los textos los da la pantalla, en su idioma. */
export function personText(
  ref: PersonRef,
  labels: { deleted: string; none: string }
): string {
  if (ref.person) return ref.person;
  return ref.person_deleted === false ? labels.none : labels.deleted;
}

/** Una anulación en efectivo: quién, cuánto y en qué caja. */
export interface CashVoidEvent extends PersonRef {
  at: string;
  kind: VoidKind;
  order_code: string | null;
  total: number;
  branch: string | null;
  register: string | null;
  note: string | null;
}

/** Una alerta de caja: N anulaciones o N faltantes de una persona en D días. */
export interface CashAlert extends PersonRef {
  id: string;
  kind: "voids" | "shortages";
  events: number;
  amount: number;
  window_days: number;
  threshold: number;
  first_at: string | null;
  last_at: string | null;
  reviewed_at: string | null;
  review_note: string | null;
  own: boolean;
}

/** Lo que devuelve `cash_voids_report`. */
export interface CashVoidsReport {
  days: number;
  alert_count: number;
  alert_days: number;
  events: CashVoidEvent[];
  people: (PersonRef & { events: number; amount: number; owner: boolean | null })[];
  alerts: CashAlert[];
}

/** El efecto de un movimiento en la caja: las entradas suman, el resto resta. */
export function signedAmount(m: Pick<CashMovement, "kind" | "amount">): number {
  return m.kind === "in" ? m.amount : -m.amount;
}

/** Turnos por revisar primero; después, los más recientes. */
export function sortSessions(rows: readonly CashSessionRow[]): CashSessionRow[] {
  const pending = (r: CashSessionRow) => (r.needs_review && !r.reviewed_at ? 0 : 1);
  return [...rows].sort(
    (a, b) => pending(a) - pending(b) || b.opened_at.localeCompare(a.opened_at)
  );
}

/** Lo que no es una respuesta buena de la base queda como fallo (null). */
export function okData<T>(raw: unknown): (T & { ok: true }) | null {
  const r = raw as ({ ok?: boolean } & T) | null;
  return r?.ok ? (r as T & { ok: true }) : null;
}

/** Valor de un `datetime-local` (hora del navegador) para una fecha. */
export function localInputValue(date: Date): string {
  const pad = (n: number) => String(n).padStart(2, "0");
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}T${pad(
    date.getHours()
  )}:${pad(date.getMinutes())}`;
}
