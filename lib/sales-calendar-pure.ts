import { WEEKDAYS_MONDAY_FIRST } from "@/lib/heat-grid-pure";

/**
 * Finanzas → Cuándo vendo → Calendario del mes (D49): los ingresos y los
 * pedidos de cada día de un mes (los de `daily_points`: con el IVA incluido y
 * sin el 10 %, por el día de la venta, como el Diario) acomodados en semanas
 * que empiezan el lunes, con la intensidad de cada día frente al mejor del
 * mes. Módulo puro: la cifra viene de la base; aquí solo se acomoda.
 */

const DAYS_PER_WEEK = 7;
const CENTS = 100;
const MONTH_KEY = /^\d{4}-(0[1-9]|1[0-2])$/;
const DATE_KEY_LENGTH = 10;

/** Lo que vendió un día: los ingresos y los pedidos de `daily_points`. */
export interface DaySales {
  /** `YYYY-MM-DD`. */
  date: string;
  revenue: number;
  orders: number;
}

/** Un día del mes en el calendario. */
export interface CalendarDay extends DaySales {
  /** El número del día (1 a 31). */
  day: number;
  /** De 0 a 1: el día frente al mejor del mes (0 sin ingresos). */
  intensity: number;
}

/** Un día listo para dibujar: con lo que lee el lector de pantalla y el monto corto. */
export interface CalendarCell {
  date: string;
  day: number;
  intensity: number;
  /** Lo que dice el botón del día, completo y traducido. */
  label: string;
  /** El monto que se ve en el cuadro; vacío sin ingresos. */
  text: string;
}

/** El mes en semanas (lunes primero); `null` completa la semana con días de otro mes. */
export interface SalesCalendarModel {
  month: string;
  weeks: (CalendarDay | null)[][];
  /** Los ingresos del mes, redondeados al centavo. */
  total: number;
  orders: number;
  /** El día con más ingresos (en un empate, el primero); null sin ingresos. */
  best: CalendarDay | null;
}

const finite = (v: unknown): number => {
  const n = typeof v === "number" ? v : typeof v === "string" ? Number(v) : NaN;
  return Number.isFinite(n) ? n : 0;
};

/** Los días de un mes `YYYY-MM` como `YYYY-MM-DD`, del 1 al último; vacío si el mes no es válido. */
export function monthDays(month: string): string[] {
  if (!MONTH_KEY.test(month)) return [];
  const [y, m] = month.split("-").map(Number);
  const count = new Date(Date.UTC(y, m, 0)).getUTCDate();
  return Array.from(
    { length: count },
    (_, i) => `${month}-${String(i + 1).padStart(2, "0")}`
  );
}

/**
 * Las filas de `daily_points` como lo que vendió cada día (`day`, `revenue`,
 * `orders_count`); una cifra que no es un número cuenta 0 y una fila sin día
 * se descarta.
 */
export function parseDaySales(rows: unknown[]): DaySales[] {
  return rows.flatMap((r) => {
    if (typeof r !== "object" || r === null) return [];
    const row = r as Record<string, unknown>;
    if (typeof row.day !== "string" || row.day.length < DATE_KEY_LENGTH) return [];
    return [
      {
        date: row.day.slice(0, DATE_KEY_LENGTH),
        revenue: finite(row.revenue),
        orders: finite(row.orders_count),
      },
    ];
  });
}

/**
 * El calendario de un mes con lo que vendió cada día: un día sin fila cuenta
 * 0 y las filas de otro mes no entran.
 */
export function salesCalendar(points: DaySales[], month: string): SalesCalendarModel {
  const dates = monthDays(month);
  if (dates.length === 0) return { month, weeks: [], total: 0, orders: 0, best: null };
  const byDate = new Map(points.map((p) => [p.date, p]));
  const sold = dates.map((date, i) => {
    const p = byDate.get(date);
    return { date, revenue: finite(p?.revenue), orders: finite(p?.orders), day: i + 1 };
  });
  const max = sold.reduce((m, s) => Math.max(m, s.revenue), 0);
  const days: CalendarDay[] = sold.map((s) => ({
    ...s,
    intensity: max > 0 && s.revenue > 0 ? s.revenue / max : 0,
  }));
  // Los días de otro mes que van antes del 1 (0 = domingo, como getUTCDay).
  const first = new Date(`${dates[0]}T00:00:00Z`).getUTCDay();
  const lead = (WEEKDAYS_MONDAY_FIRST as readonly number[]).indexOf(first);
  const cells: (CalendarDay | null)[] = [...Array<null>(lead).fill(null), ...days];
  while (cells.length % DAYS_PER_WEEK !== 0) cells.push(null);
  const weeks = Array.from({ length: cells.length / DAYS_PER_WEEK }, (_, w) =>
    cells.slice(w * DAYS_PER_WEEK, (w + 1) * DAYS_PER_WEEK)
  );
  const best = days.reduce<CalendarDay | null>(
    (b, d) => (d.revenue > 0 && (b === null || d.revenue > b.revenue) ? d : b),
    null
  );
  const total = Math.round(days.reduce((s, d) => s + d.revenue, 0) * CENTS) / CENTS;
  const orders = days.reduce((s, d) => s + d.orders, 0);
  return { month, weeks, total, orders, best };
}
