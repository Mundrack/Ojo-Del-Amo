import { ecuadorInputValue } from "@/lib/utils";
import { DAY_MS } from "@/lib/time-pure";

/**
 * Cuándo se puede reservar desde la web (1.7, hallazgo flujo-1 de la
 * revisión). Desde 1.7 la reserva se paga por transferencia ANTES de que
 * `create_order` valide la fecha: si la base la rechaza después
 * (`invalid_reservation`), la persona ya transfirió por una reserva que no se
 * creó. Por eso la web revisa la fecha al continuar y otra vez antes de
 * mostrar los datos bancarios. Sin React ni Supabase; la regla de verdad
 * sigue en la base.
 */

/**
 * Anticipación mínima de una reserva web, en minutos. Es más estricta que la
 * base (que acepta hasta 5 minutos en el pasado) a propósito: entre revisar
 * la fecha y confirmar el pedido la persona transfiere en su banco y sube el
 * comprobante, y la reserva tiene que seguir siendo futura cuando llegue a
 * la base. Valor provisional: lo decide el dueño.
 */
export const RESERVATION_MIN_LEAD_MINUTES = 60;
/** Hasta cuántos días adelante se reserva: el mismo tope de `create_order`. */
export const RESERVATION_MAX_DAYS = 90;

const MINUTE_MS = 60_000;
/** Lo que da un `<input type="datetime-local">` sin segundos (hora de Ecuador). */
const LOCAL_VALUE = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/;
/** Ecuador continental, siempre UTC-5 (sin horario de verano), como `ecuadorLocalToUTC`. */
const ECUADOR_OFFSET = "-05:00";

export type ReservationWindowError =
  "reservation_datetime_required" | "reservation_datetime_invalid";

/** Los valores que llevan los textos del aviso (`order.reservation_datetime_invalid`). */
export const RESERVATION_WINDOW_VALUES = {
  minutes: RESERVATION_MIN_LEAD_MINUTES,
  days: RESERVATION_MAX_DAYS,
} as const;

/**
 * El instante de un valor `datetime-local` de Ecuador, o null si no es una
 * fecha. Se revisa antes de convertir: `ecuadorLocalToUTC` lanza RangeError
 * con un valor que no es una fecha.
 */
export function reservationInstant(local: string): Date | null {
  if (!LOCAL_VALUE.test(local)) return null;
  const ms = Date.parse(`${local}:00${ECUADOR_OFFSET}`);
  return Number.isNaN(ms) ? null : new Date(ms);
}

/**
 * Por qué la fecha de una reserva web no sirve todavía, o null: vacía, que
 * no es una fecha, antes de `RESERVATION_MIN_LEAD_MINUTES` desde `now` o
 * después de `RESERVATION_MAX_DAYS`.
 */
export function reservationWindowError(
  local: string,
  now: Date = new Date()
): ReservationWindowError | null {
  if (!local) return "reservation_datetime_required";
  const at = reservationInstant(local);
  if (!at) return "reservation_datetime_invalid";
  const earliest = now.getTime() + RESERVATION_MIN_LEAD_MINUTES * MINUTE_MS;
  const latest = now.getTime() + RESERVATION_MAX_DAYS * DAY_MS;
  return at.getTime() < earliest || at.getTime() > latest
    ? "reservation_datetime_invalid"
    : null;
}

/**
 * `min` y `max` del campo de la fecha (formato `datetime-local`, hora de
 * Ecuador) para la ventana de `reservationWindowError`. El mínimo se redondea
 * al minuto siguiente: el campo no tiene segundos y elegir justo el mínimo
 * tiene que valer.
 */
export function reservationInputBounds(now: Date = new Date()): {
  min: string;
  max: string;
} {
  const earliest = now.getTime() + RESERVATION_MIN_LEAD_MINUTES * MINUTE_MS;
  const latest = now.getTime() + RESERVATION_MAX_DAYS * DAY_MS;
  return {
    min: ecuadorInputValue(new Date(Math.ceil(earliest / MINUTE_MS) * MINUTE_MS)),
    max: ecuadorInputValue(new Date(latest)),
  };
}
