import { DAY_MS } from "@/lib/time-pure";

/**
 * Los rangos de fechas de Finanzas avanzadas (H36): los de omisión, el mes de
 * la dirección, los meses vecinos y, desde D119, los meses completos de
 * Resultados y Hogar. Puro: calendario, sin la zona del servidor. Salió de
 * `lib/finance-advanced-pure.ts` (D119), que lo reexporta.
 */
const DEFAULT_MONTHS = 6;
const DEFAULT_DAYS = 30;
const MONTH_KEY = /^\d{4}-(0[1-9]|1[0-2])$/;

/** Último día de un mes `YYYY-MM` (calendario, no la zona del servidor). */
function monthEnd(month: string): string {
  const [y, m] = month.split("-").map(Number);
  const last = new Date(Date.UTC(y, m, 0)).getUTCDate();
  return `${month}-${String(last).padStart(2, "0")}`;
}

/** Suma meses a un `YYYY-MM`. */
function addMonths(month: string, delta: number): string {
  const [y, m] = month.split("-").map(Number);
  const d = new Date(Date.UTC(y, m - 1 + delta, 1));
  return `${d.getUTCFullYear()}-${String(d.getUTCMonth() + 1).padStart(2, "0")}`;
}

/** Los últimos 6 meses completos hasta el del día dado (para el P&L y el hogar). */
export function defaultMonthRange(todayKey: string): { from: string; to: string } {
  const month = todayKey.slice(0, 7);
  return { from: `${addMonths(month, -(DEFAULT_MONTHS - 1))}-01`, to: monthEnd(month) };
}

/**
 * D119: Resultados y Hogar van por meses completos (`finance_pnl` suma el mes
 * entero aunque se le pida del 15 al 20). El rango del formulario se lleva al
 * primer día del primer mes y al último del último; `adjusted` dice si
 * cambió, para avisarlo en la pantalla.
 */
export function wholeMonthRange(range: { from: string; to: string }): {
  from: string;
  to: string;
  adjusted: boolean;
} {
  const from = `${range.from.slice(0, 7)}-01`;
  const to = monthEnd(range.to.slice(0, 7));
  return { from, to, adjusted: from !== range.from || to !== range.to };
}

/** Los últimos 30 días hasta el día dado (platos y flujo de caja). */
export function defaultDayRange(todayKey: string): { from: string; to: string } {
  const to = Date.parse(`${todayKey}T00:00:00Z`);
  const from = new Date(to - (DEFAULT_DAYS - 1) * DAY_MS).toISOString().slice(0, 10);
  return { from, to: todayKey };
}

/** `?mes=YYYY-MM` válido o el mes del día dado. */
export function parseMonthKey(
  value: string | null | undefined,
  todayKey: string
): string {
  const v = (value ?? "").trim();
  return MONTH_KEY.test(v) ? v : todayKey.slice(0, 7);
}

/** El mes anterior y el siguiente, para navegar. */
export function neighbourMonths(month: string): { prev: string; next: string } {
  return { prev: addMonths(month, -1), next: addMonths(month, 1) };
}
