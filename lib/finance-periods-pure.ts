/**
 * Fechas, agrupación y comparación de períodos de Finanzas (H31a parte
 * `lib/finance.ts`). Módulo puro: recibe el «hoy» de Ecuador en vez de
 * leer el reloj, así se prueba sin depender de la zona del servidor.
 */
import { formatMonthKey, toEcuadorDateKey } from "@/lib/utils";
import { DAY_MS } from "@/lib/time-pure";

export interface DayPoint {
  date: string; // YYYY-MM-DD (Ecuador)
  revenue: number;
  /** Compras de stock + gastos recurrentes del restaurante (sin hogar). */
  expenses: number;
  /** Gastos del hogar del día: meta personal del dueño, aparte del negocio (ETI-07). */
  household: number;
  net: number;
  /** F-208: las compras de stock del día (sin los gastos fijos). */
  purchases?: number;
  /**
   * D71: lo cobrado de las ventas del día: las cuentas pagadas enteras y, de
   * las que faltan, lo que ya pagó el anticipo (la regla del flujo de caja).
   */
  collected?: number;
  /** D72: el IVA incluido en `revenue`, con la regla de la factura. */
  vat?: number;
  /**
   * D72: la nómina aprobada o cerrada del mes, prorrateada al día (el mes
   * entero suma su costo del empleador); 0 para quien no ve Finanzas.
   */
  payroll?: number;
}

/** Comparación de dos ventanas: métricas del período actual y del anterior, y sus deltas (%). */
export interface PeriodComparison {
  currentRevenue: number;
  previousRevenue: number;
  currentExpenses: number;
  previousExpenses: number;
  currentNet: number;
  previousNet: number;
  revenueDelta: number;
  expensesDelta: number;
  netDelta: number;
  bestDay: DayPoint | null;
  worstDay: DayPoint | null;
}

/**
 * Una comparación con los puntos del período actual (los del gráfico del
 * Contraste, F-308) y `degraded` si alguna lectura falló (C11, F-309).
 */
export type ComparisonResult = PeriodComparison & {
  current: DayPoint[];
  degraded: boolean;
};

export interface CalendarPeriod {
  label: string;
  currentStart: string;
  currentEnd: string;
  previousStart: string;
  previousEnd: string;
}

const utcKey = (t: number) => new Date(t).toISOString().slice(0, 10);
function utcOf(key: string): number {
  const [y, m, d] = key.split("-").map(Number);
  return Date.UTC(y, m - 1, d);
}

/** Las últimas N claves YYYY-MM-DD terminando en `todayKey` (inclusive). */
export function lastDaysKeys(days: number, todayKey: string): string[] {
  const today = utcOf(todayKey);
  return Array.from({ length: days }, (_, i) => utcKey(today - (days - 1 - i) * DAY_MS));
}

/** Claves YYYY-MM-DD entre dos fechas (inclusive), sin depender de la zona del servidor. */
export function dateKeysBetween(fromKey: string, toKey: string): string[] {
  const keys: string[] = [];
  for (let t = utcOf(fromKey); t <= utcOf(toKey); t += DAY_MS) keys.push(utcKey(t));
  return keys;
}

/** El rango del mismo tamaño que termina el día anterior a `fromKey`. */
export function previousRange(
  fromKey: string,
  toKey: string
): { from: string; to: string } {
  const days = Math.max(1, Math.round((utcOf(toKey) - utcOf(fromKey)) / DAY_MS) + 1);
  const prevTo = utcOf(fromKey) - DAY_MS;
  return { from: utcKey(prevTo - (days - 1) * DAY_MS), to: utcKey(prevTo) };
}

const pad2 = (n: number) => String(n).padStart(2, "0");
/** El último día de un mes (1 a 12) de un año. */
const lastDayOf = (year: number, month: number) =>
  new Date(Date.UTC(year, month, 0)).getUTCDate();

/**
 * «Mes actual vs anterior» o «año actual vs anterior», calendario, hasta hoy.
 * D119 (la línea de D69: lo comparable compara lo mismo): el periodo anterior
 * va hasta el mismo día, no completo. El 4 de noviembre, del 1 al 4 de
 * noviembre contra del 1 al 4 de octubre (antes, contra el 1 al 31: cuatro
 * días contra treinta y uno, y los gastos «bajaban» un 88 %); el 31 de marzo,
 * contra febrero entero. El año, del 1-ene a hoy contra lo mismo del año
 * pasado. El nombre del mes sale en `locale` (el idioma del panel).
 */
export function calendarPeriods(
  mode: "month" | "year",
  todayKey: string,
  locale = "es"
): CalendarPeriod {
  const [y, m, d] = todayKey.split("-").map(Number);
  if (mode === "month") {
    const currentStart = `${y}-${pad2(m)}-01`;
    const prevY = m === 1 ? y - 1 : y;
    const prevM = m === 1 ? 12 : m - 1;
    const label = formatMonthKey(currentStart, locale, "long");
    return {
      label,
      currentStart,
      currentEnd: todayKey,
      previousStart: `${prevY}-${pad2(prevM)}-01`,
      previousEnd: `${prevY}-${pad2(prevM)}-${pad2(Math.min(d, lastDayOf(prevY, prevM)))}`,
    };
  }
  return {
    label: String(y),
    currentStart: `${y}-01-01`,
    currentEnd: todayKey,
    previousStart: `${y - 1}-01-01`,
    previousEnd: `${y - 1}-${pad2(m)}-${pad2(Math.min(d, lastDayOf(y - 1, m)))}`,
  };
}

const sum = (arr: DayPoint[], key: "revenue" | "expenses") =>
  arr.reduce((s, p) => s + Number(p?.[key] ?? 0), 0);

function delta(curr: number, prev: number): number {
  if (!prev) return 0;
  const g = ((curr - prev) / Math.abs(prev)) * 100;
  return Number.isFinite(g) ? g : 0;
}

/** El neto se compara al centavo. */
const CENTS_PER_DOLLAR = 100;

/**
 * El neto de hoy contra el de ayer, en dólares (D111, lote 4 p3). Con un
 * porcentaje, un ayer negativo o casi cero da cifras sin sentido: el 3-nov
 * el Diario decía «▲ 5018.8 % vs ayer» porque ayer fue −0,33 (solo la
 * licencia prorrateada). Sin el día de ayer, null.
 */
export function netChange(
  today: DayPoint | undefined,
  yesterday: DayPoint | undefined
): { up: boolean; amount: number } | null {
  if (!today || !yesterday) return null;
  const cents = Math.round(
    (Number(today.net ?? 0) - Number(yesterday.net ?? 0)) * CENTS_PER_DOLLAR
  );
  return { up: cents >= 0, amount: Math.abs(cents) / CENTS_PER_DOLLAR };
}

/** Compara dos listas de puntos: totales, deltas y el mejor y el peor día del actual. */
export function comparePoints(
  current: DayPoint[],
  previous: DayPoint[]
): PeriodComparison {
  const currentRevenue = sum(current, "revenue");
  const previousRevenue = sum(previous, "revenue");
  const currentExpenses = sum(current, "expenses");
  const previousExpenses = sum(previous, "expenses");
  const currentNet = currentRevenue - currentExpenses;
  const previousNet = previousRevenue - previousExpenses;
  let bestDay: DayPoint | null = null;
  let worstDay: DayPoint | null = null;
  for (const p of current) {
    if (!bestDay || (p?.net ?? 0) > (bestDay.net ?? 0)) bestDay = p;
    if (!worstDay || (p?.net ?? 0) < (worstDay.net ?? 0)) worstDay = p;
  }
  return {
    currentRevenue,
    previousRevenue,
    currentExpenses,
    previousExpenses,
    currentNet,
    previousNet,
    revenueDelta: delta(currentRevenue, previousRevenue),
    expensesDelta: delta(currentExpenses, previousExpenses),
    netDelta: delta(currentNet, previousNet),
    bestDay,
    worstDay,
  };
}

function accumulate(map: Map<string, DayPoint>, key: string, p: DayPoint) {
  if (!map.has(key))
    map.set(key, { date: key, revenue: 0, expenses: 0, household: 0, net: 0 });
  const acc = map.get(key) as DayPoint;
  acc.revenue += Number(p.revenue ?? 0);
  acc.expenses += Number(p.expenses ?? 0);
  acc.household += Number(p.household ?? 0);
  acc.net = acc.revenue - acc.expenses;
}

const sorted = (map: Map<string, DayPoint>) =>
  Array.from(map.values()).sort((a, b) => a.date.localeCompare(b.date));

/** Agrupa en semanas ISO (clave = lunes). Ignora puntos sin fecha válida. */
export function groupByWeek(points: DayPoint[]): DayPoint[] {
  const map = new Map<string, DayPoint>();
  for (const p of points ?? []) {
    if (!p?.date) continue;
    const d = new Date(p.date + "T12:00:00-05:00");
    if (Number.isNaN(d.getTime())) continue;
    const day = d.getUTCDay();
    d.setUTCDate(d.getUTCDate() + (day === 0 ? -6 : 1 - day));
    accumulate(map, toEcuadorDateKey(d), p);
  }
  return sorted(map);
}

/** Agrupa por mes (clave YYYY-MM-01). */
export function groupByMonth(points: DayPoint[]): DayPoint[] {
  const map = new Map<string, DayPoint>();
  for (const p of points ?? []) {
    if (!p?.date || typeof p.date !== "string") continue;
    accumulate(map, p.date.slice(0, 7) + "-01", p);
  }
  return sorted(map);
}
