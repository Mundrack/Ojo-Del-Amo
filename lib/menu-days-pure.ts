import type { MenuItem } from "@/lib/types";
import { toEcuadorDateKey } from "@/lib/utils";

/**
 * Los platos que se venden solo ciertos días (D126, docs/03): lo que la web
 * y el panel muestran. La regla la aplica `create_order` (item_not_on_day,
 * solo al público); esto la anticipa para decir «No disponible hoy» antes de
 * pedir. Sin Supabase ni DOM: se prueba.
 */

/** Los días de la semana de lunes a domingo (0 = domingo, como `extract(dow)`). */
export const WEEK_FROM_MONDAY: readonly number[] = [1, 2, 3, 4, 5, 6, 0];

const DAY = /^(\d{4})-(\d{2})-(\d{2})/;

/**
 * El día de la semana de un instante en hora de Ecuador (0 = domingo): desde
 * las 19:00 de Quito, en UTC ya es mañana (trampa 15 de docs/10).
 *
 * @param at el instante (por omisión, ahora)
 */
export function quitoWeekday(at: Date = new Date()): number {
  return localDateWeekday(toEcuadorDateKey(at)) ?? at.getUTCDay();
}

/**
 * El día de la semana de una fecha local `YYYY-MM-DD` (o de la hora de una
 * reserva, `YYYY-MM-DDTHH:MM`, que ya es de Ecuador), o null si no se lee.
 */
export function localDateWeekday(local: string): number | null {
  const m = DAY.exec(local);
  if (!m) return null;
  const d = new Date(Date.UTC(Number(m[1]), Number(m[2]) - 1, Number(m[3])));
  return Number.isNaN(d.getTime()) ? null : d.getUTCDay();
}

/** ¿El plato se vende ese día de la semana? Sin días (null o vacío), todos. */
export function isOnDay(
  item: Pick<MenuItem, "available_weekdays">,
  weekday: number
): boolean {
  const days = item.available_weekdays;
  return !days || days.length === 0 || days.includes(weekday);
}

/**
 * Los días del plato de lunes a domingo, para mostrarlos con el nombre del
 * idioma (`formatWeekdayName`); vacío si se vende todos los días.
 */
export function sortedWeekdays(item: Pick<MenuItem, "available_weekdays">): number[] {
  const days = item.available_weekdays;
  if (!days || days.length === 0 || new Set(days).size >= WEEK_FROM_MONDAY.length)
    return [];
  return WEEK_FROM_MONDAY.filter((d) => days.includes(d));
}

/**
 * Lo que se guarda en `menu_items.available_weekdays`: null si son los siete
 * o ninguno (todos los días), si no, los elegidos sin repetir y en orden.
 */
export function weekdaysPayload(days: readonly number[]): number[] | null {
  const chosen = WEEK_FROM_MONDAY.filter((d) => days.includes(d));
  return chosen.length === 0 || chosen.length === WEEK_FROM_MONDAY.length ? null : chosen;
}
