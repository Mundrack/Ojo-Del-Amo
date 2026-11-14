/**
 * La cuadrícula de un mapa de calor día × hora (D49): lo puro de `HeatGrid`,
 * que comparten Finanzas → Cuándo vendo y Marketing → Días y horas. Arma las
 * filas (lunes primero), el eje de horas (el que sugiere el servidor,
 * ensanchado si hay valores fuera de él: nunca se esconde una venta) y la
 * intensidad de cada celda. Sin textos propios: lo que se lee llega ya
 * traducido. Los días van como `extract(dow)` de Postgres (0 = domingo).
 */

/** Los días de la semana, lunes primero (0 = domingo). */
export const WEEKDAYS_MONDAY_FIRST = [1, 2, 3, 4, 5, 6, 0] as const;
const FIRST_HOUR = 0;
const LAST_HOUR = 23;
/** Opacidad mínima de una celda con valor (para que siempre se vea) y la máxima. */
const MIN_ALPHA = 15;
const MAX_ALPHA = 100;
/** Cuadritos de la leyenda, de menos a más. */
const LEGEND_STEPS = 5;
const HOUR_DIGITS = 2;

export interface HeatGridCell {
  weekday: number;
  hour: number;
  value: number;
  /** De 0 a 1: el valor frente al mayor de la cuadrícula (0 sin valor). */
  intensity: number;
  /** Lo que dice la celda, completo (para el lector de pantalla); vacío si no hay nada. */
  description: string;
  /** El valor corto que se ve al enfocar o pasar el ratón; vacío sin valor. */
  text: string;
}

export interface HeatGridRow {
  weekday: number;
  label: string;
  cells: HeatGridCell[];
}

export interface HeatGridModel {
  hours: number[];
  rows: HeatGridRow[];
  max: number;
}

export interface HeatGridOptions<T> {
  /** El eje que sugiere el servidor (p. ej. el horario del negocio); null = el día entero. */
  hours: { from: number; to: number } | null;
  weekdayLabel: (weekday: number) => string;
  /** Lo que pinta el color. */
  value: (item: T) => number;
  /** Lo que dice la celda, completo. */
  describe: (item: T) => string;
  /** El valor corto. */
  text: (item: T) => string;
}

/** Una hora dentro de 0..23 (un valor raro no rompe el eje). */
function clampHour(hour: number): number {
  if (!Number.isFinite(hour)) return FIRST_HOUR;
  return Math.min(LAST_HOUR, Math.max(FIRST_HOUR, Math.trunc(hour)));
}

/**
 * Las horas del eje: las sugeridas (o el día entero) ensanchadas hasta cubrir
 * todas las horas que tienen valor.
 */
export function heatGridHours(
  suggested: { from: number; to: number } | null,
  withValue: number[]
): number[] {
  let from = suggested ? clampHour(suggested.from) : FIRST_HOUR;
  let to = suggested ? clampHour(suggested.to) : LAST_HOUR;
  if (from > to) [from, to] = [FIRST_HOUR, LAST_HOUR];
  for (const h of withValue) {
    from = Math.min(from, clampHour(h));
    to = Math.max(to, clampHour(h));
  }
  return Array.from({ length: to - from + 1 }, (_, i) => from + i);
}

/** La hora como se lee en el panel: «09:00». */
export function hourText(hour: number): string {
  return `${String(clampHour(hour)).padStart(HOUR_DIGITS, "0")}:00`;
}

/**
 * La cuadrícula de días × horas: una fila por día (lunes primero) y una celda
 * por hora del eje; la intensidad es el valor frente al mayor.
 */
export function buildHeatGrid<T extends { weekday: number; hour: number }>(
  items: T[],
  opts: HeatGridOptions<T>
): HeatGridModel {
  const byKey = new Map(items.map((item) => [`${item.weekday}-${item.hour}`, item]));
  const positive = items.filter((item) => opts.value(item) > 0);
  const max = positive.reduce((m, item) => Math.max(m, opts.value(item)), 0);
  const hours = heatGridHours(
    opts.hours,
    positive.map((item) => item.hour)
  );
  const rows = WEEKDAYS_MONDAY_FIRST.map((weekday) => ({
    weekday,
    label: opts.weekdayLabel(weekday),
    cells: hours.map((hour): HeatGridCell => {
      const item = byKey.get(`${weekday}-${hour}`);
      const value = item ? opts.value(item) : 0;
      const shown = item !== undefined && value > 0;
      return {
        weekday,
        hour,
        value: shown ? value : 0,
        intensity: shown && max > 0 ? value / max : 0,
        description: item ? opts.describe(item) : "",
        text: shown ? opts.text(item) : "",
      };
    }),
  }));
  return { hours, rows, max };
}

/** La opacidad (en %) del color de una celda según su intensidad; 0 sin valor. */
export function heatAlpha(intensity: number): number {
  if (!(intensity > 0)) return 0;
  return MIN_ALPHA + Math.round((MAX_ALPHA - MIN_ALPHA) * Math.min(1, intensity));
}

/**
 * El fondo de un cuadro: el dorado de la marca con esa opacidad (sin color
 * fijo, sirve en los dos temas); sin opacidad, sin fondo. Lo usan la
 * cuadrícula, su leyenda y el calendario del mes.
 */
export function heatFill(alpha: number): { backgroundColor: string } | undefined {
  return alpha > 0
    ? { backgroundColor: `color-mix(in srgb, var(--ojo-gold) ${alpha}%, transparent)` }
    : undefined;
}

/** Las opacidades de los cuadritos de la leyenda, de menos a más (la misma regla). */
export function legendAlphas(): number[] {
  return Array.from({ length: LEGEND_STEPS }, (_, i) =>
    heatAlpha(Math.max(Number.EPSILON, i / (LEGEND_STEPS - 1)))
  );
}

/** El orden de un día con el lunes primero (0 = lunes … 6 = domingo). */
function mondayFirst(weekday: number): number {
  const i = (WEEKDAYS_MONDAY_FIRST as readonly number[]).indexOf(weekday);
  return i < 0 ? WEEKDAYS_MONDAY_FIRST.length : i;
}

/**
 * La celda con el valor más alto (null si ninguna tiene valor); en un empate,
 * la del primer día (lunes primero) y la hora más temprana.
 */
export function bestCell<T extends { weekday: number; hour: number }>(
  items: T[],
  value: (item: T) => number
): T | null {
  let best: T | null = null;
  for (const item of items) {
    const v = value(item);
    if (!(v > 0)) continue;
    if (best === null) {
      best = item;
      continue;
    }
    const b = value(best);
    const earlier =
      mondayFirst(item.weekday) < mondayFirst(best.weekday) ||
      (mondayFirst(item.weekday) === mondayFirst(best.weekday) && item.hour < best.hour);
    if (v > b || (v === b && earlier)) best = item;
  }
  return best;
}
