import { clsx, type ClassValue } from "clsx";
import { twMerge } from "tailwind-merge";
import { EC_TZ } from "@/lib/format";
import { formatDate, formatTime } from "@/lib/format-dates";

/** Une clases de Tailwind sin conflictos. */
export function cn(...inputs: ClassValue[]) {
  return twMerge(clsx(inputs));
}

// Los formateadores viven en lib/format.ts y lib/format-dates.ts (D109); se
// reexportan aquí porque las pantallas los piden a `@/lib/utils`.
export {
  formatNumber,
  formatBounds,
  formatQuantity,
  formatPercent,
  formatMoney,
  formatMoneyShort,
} from "@/lib/format";
export {
  formatDate,
  formatShortDate,
  formatDayKey,
  formatDateKey,
  formatLongDateKey,
  formatMonthKey,
  formatWeekdayName,
  formatWeekdayList,
  formatDayMoment,
  formatTime,
} from "@/lib/format-dates";

/**
 * La hora si `iso` es de hoy en Ecuador; si es de otro día, la fecha con la
 * hora (`formatDate`). Para las listas de «lo último» que mezclan días: un
 * pedido del 28 de octubre no se lee como uno de hoy (revisión visual del
 * 3-nov, Panel → Últimas órdenes). Pide el idioma, como los de D109.
 */
export function formatTimeOrDate(iso: string, locale: string, now: Date = new Date()) {
  if (!iso) return "";
  return toEcuadorDateKey(iso) === toEcuadorDateKey(now)
    ? formatTime(iso, locale)
    : formatDate(iso, locale);
}

/** YYYY-MM-DD del día en Ecuador (útil para agrupaciones diarias). */
export function toEcuadorDateKey(iso: string | Date) {
  const d = typeof iso === "string" ? new Date(iso) : iso;
  const s = new Intl.DateTimeFormat("en-CA", {
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    timeZone: EC_TZ,
  }).format(d);
  return s; // "2026-08-15"
}

/** Formato ISO local (yyyy-MM-ddTHH:mm) apto para <input type="datetime-local"> en hora Ecuador */
export function ecuadorInputValue(d: Date = new Date()): string {
  const parts = new Intl.DateTimeFormat("en-CA", {
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    hour12: false,
    timeZone: EC_TZ,
  }).formatToParts(d);
  const get = (t: string) => parts.find((p) => p.type === t)?.value ?? "";
  return `${get("year")}-${get("month")}-${get("day")}T${get("hour")}:${get("minute")}`;
}

/**
 * Convierte un valor local (yyyy-MM-ddTHH:mm ingresado por el usuario en Ecuador)
 * a un ISO UTC correcto para guardar en la base.
 */
export function ecuadorLocalToUTC(local: string): string {
  if (!local) return new Date().toISOString();
  // Ecuador continental siempre en UTC-5 (sin horario de verano).
  return new Date(`${local}:00-05:00`).toISOString();
}

/** Inicio del día en Ecuador (retorna Date en UTC equivalente a las 00:00 EC) */
export function startOfDay(d: Date = new Date()) {
  const key = toEcuadorDateKey(d);
  return new Date(`${key}T00:00:00-05:00`);
}

/** Lunes 00:00 de Ecuador de la semana que contiene `d` (semana ISO). */
export function startOfWeek(d: Date = new Date()) {
  // `base` son las 00:00 de Ecuador = 05:00 UTC: su día UTC coincide con el
  // día de Ecuador, así que getUTCDay() es el día de la semana en Ecuador.
  const base = startOfDay(d);
  const day = base.getUTCDay(); // 0 = domingo
  const diff = day === 0 ? -6 : 1 - day;
  const out = new Date(base);
  out.setUTCDate(out.getUTCDate() + diff);
  return out;
}

/** Primer día del mes de Ecuador, a medianoche. */
export function startOfMonth(d: Date = new Date()) {
  const key = toEcuadorDateKey(d); // YYYY-MM-DD
  const [y, m] = key.split("-");
  return new Date(`${y}-${m}-01T00:00:00-05:00`);
}
