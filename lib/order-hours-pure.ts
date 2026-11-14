import { DAY_MS } from "@/lib/time-pure";
import type { OrderType } from "@/lib/types";
import { toEcuadorDateKey } from "@/lib/utils";

/**
 * El horario de pedidos de la web (D123, docs/03): lo que da
 * `order_hours_status` leído con cuidado (regla S11) y lo que la web decide
 * con él. Es una ayuda: la regla la aplican `create_order` y
 * `create_reservation` en la base, que responden `closed_now` o
 * `reservation_closed`. Sin Supabase ni DOM: se prueba.
 */
export type OrderHoursState = "open" | "closed" | "no_hours";

/** El horario del día del instante consultado (para el aviso de una reserva). */
export interface OrderHoursDay {
  opens: string | null;
  closes: string | null;
  closed: boolean;
  holiday: boolean;
}

export interface OrderHours {
  state: OrderHoursState;
  /** Por qué está cerrado: su horario o un feriado (con «Cerrar en los feriados»). */
  reason: "hours" | "holiday" | null;
  /** Abierto: cuándo cierra (ISO). */
  closesAt: string | null;
  /** Cerrado: cuándo abre (ISO); null si no abre en las próximas dos semanas. */
  nextOpenAt: string | null;
  day: OrderHoursDay | null;
}

const STATES: readonly OrderHoursState[] = ["open", "closed", "no_hours"];
/** Lo más que se espera para volver a leer el horario aunque no cambie: 6 horas. */
export const MAX_REFRESH_MS = DAY_MS / 4;
/** Un respiro después del cambio, para leer ya del otro lado (1 segundo). */
const AFTER_CHANGE_MS = 1000;
const HHMM = /^([01][0-9]|2[0-3]):[0-5][0-9]$/;

type Raw = Record<string, unknown>;

const isoOrNull = (v: unknown): string | null =>
  typeof v === "string" && !Number.isNaN(Date.parse(v)) ? v : null;
const hhmmOrNull = (v: unknown): string | null =>
  typeof v === "string" && HHMM.test(v) ? v : null;

function parseDay(raw: unknown): OrderHoursDay | null {
  if (!raw || typeof raw !== "object") return null;
  const d = raw as Raw;
  return {
    opens: hhmmOrNull(d.opens),
    closes: hhmmOrNull(d.closes),
    closed: d.closed === true,
    holiday: d.holiday === true,
  };
}

/** La respuesta de `order_hours_status`, o null si no trae `ok` o no se entiende. */
export function parseOrderHours(raw: unknown): OrderHours | null {
  if (!raw || typeof raw !== "object") return null;
  const r = raw as Raw;
  if (r.ok !== true) return null;
  const state = STATES.find((s) => s === r.state);
  if (!state) return null;
  return {
    state,
    reason: r.reason === "holiday" ? "holiday" : r.reason === "hours" ? "hours" : null,
    closesAt: isoOrNull(r.closes_at),
    nextOpenAt: isoOrNull(r.next_open_at),
    day: parseDay(r.day),
  };
}

/** Cerrado de verdad (con horario cargado). Sin horario o sin dato, la web no frena. */
export function isClosed(hours: OrderHours | null): boolean {
  return hours?.state === "closed";
}

/**
 * La web no deja seguir al pago: el local está cerrado ahora y el pedido es
 * para ahora (una reserva se juzga por su hora, D123).
 */
export function blocksWebOrder(
  hours: OrderHours | null,
  orderType: OrderType | null
): boolean {
  return orderType !== "reserva" && isClosed(hours);
}

/**
 * Cuánto falta para que el horario leído deje de valer (el cierre si está
 * abierto, la apertura si está cerrado), con un respiro y con tope; null si
 * no hay nada que esperar.
 */
export function msUntilChange(hours: OrderHours | null, now: Date): number | null {
  if (!hours || hours.state === "no_hours") return null;
  const at = hours.state === "open" ? hours.closesAt : hours.nextOpenAt;
  if (!at) return MAX_REFRESH_MS;
  const ms = Date.parse(at) - now.getTime() + AFTER_CHANGE_MS;
  return Math.min(Math.max(ms, AFTER_CHANGE_MS), MAX_REFRESH_MS);
}

/** Cuándo abre, para el aviso: hoy, mañana o con su fecha (en hora de Ecuador). */
export type OpeningDay = "today" | "tomorrow" | "date";

/** Si `nextOpenAt` cae hoy, mañana u otro día, contado en hora de Ecuador (no en UTC). */
export function openingDay(nextOpenAt: string, now: Date): OpeningDay {
  const key = toEcuadorDateKey(nextOpenAt);
  if (key === toEcuadorDateKey(now)) return "today";
  const tomorrow = new Date(now.getTime() + DAY_MS);
  return key === toEcuadorDateKey(tomorrow) ? "tomorrow" : "date";
}

/** El aviso bajo la hora de una reserva: la clave de `order_hours` y sus valores. */
export type ReservationNote =
  | { key: "reservation_holiday" }
  | { key: "reservation_day_closed" }
  | { key: "reservation_closed"; opens: string; closes: string };

/**
 * Por qué la hora elegida para una reserva cae fuera del horario (D123): un
 * feriado que se cierra, un día cerrado o una hora fuera de la de ese día. null
 * si atiende, no hay horario o no hay dato.
 */
export function reservationNote(hours: OrderHours | null): ReservationNote | null {
  if (!hours || !isClosed(hours)) return null;
  const day = hours.day;
  if (day?.holiday && !day.closed) return { key: "reservation_holiday" };
  if (!day || day.closed || !day.opens || !day.closes) {
    return { key: "reservation_day_closed" };
  }
  return { key: "reservation_closed", opens: day.opens, closes: day.closes };
}
