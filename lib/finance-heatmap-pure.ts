import { csvAmount, csvNumber } from "@/lib/csv-pure";
import { toCsv } from "@/lib/marketing-pure";
import { ORDER_TYPES, type OrderType } from "@/lib/types";
import { parseUuid } from "@/lib/validation";
import { WEEKDAYS_MONDAY_FIRST } from "@/lib/heat-grid-pure";
import { DAY_MS } from "@/lib/time-pure";

/**
 * Finanzas → Cuándo vendo (D49, pedido 5b): lo que devuelve
 * `finance_sales_heatmap`, ya leído, los filtros de la dirección y el CSV.
 * Módulo puro: la regla (ventas sin el 10 % por la hora de la venta en
 * Quito, la misma de `daily_points`) vive en la base (docs/38 §9); aquí no se
 * recalcula nada.
 */

/** Lo que pinta el color: las ventas, los pedidos, el ticket o las ventas por semana. */
export const HEATMAP_METRICS = ["revenue", "orders", "avg_ticket", "per_week"] as const;
export type HeatmapMetric = (typeof HEATMAP_METRICS)[number];

/** Los canales de `orders.channel` (G02): en el local, para llevar, domicilio y web. */
export const HEATMAP_CHANNELS = ["dine_in", "takeaway", "delivery", "web"] as const;
export type HeatmapChannel = (typeof HEATMAP_CHANNELS)[number];

/** Por omisión, 8 semanas exactas (56 días con hoy): cada día de la semana cae 8 veces. */
const DEFAULT_WEEKS = 8;
const DAYS_PER_WEEK = 7;

export interface SalesHeatCell {
  weekday: number;
  hour: number;
  revenue: number;
  orders: number;
  avg_ticket: number | null;
  /** Cuántas veces cae ese día de la semana en el rango. */
  weeks: number;
  per_week: number | null;
}

export interface SalesHeatmap {
  from: string;
  to: string;
  days: number;
  /** El eje que sugiere el horario del negocio (o el día entero). */
  hours: { from: number; to: number; source: "business_hours" | "default" };
  weekdays: { weekday: number; weeks: number }[];
  cells: SalesHeatCell[];
  total_revenue: number;
  total_orders: number;
  branches: { id: string; name: string }[];
}

export interface HeatmapFilters {
  branchId?: string;
  orderType?: OrderType;
  channel?: HeatmapChannel;
  metric: HeatmapMetric;
}

type Obj = Record<string, unknown>;

const isObj = (v: unknown): v is Obj =>
  typeof v === "object" && v !== null && !Array.isArray(v);
const num = (v: unknown): number | null => {
  const n =
    typeof v === "number"
      ? v
      : typeof v === "string" && v.trim() !== ""
        ? Number(v)
        : NaN;
  return Number.isFinite(n) ? n : null;
};

function parseCell(v: unknown): SalesHeatCell | null {
  if (!isObj(v)) return null;
  const weekday = num(v.weekday);
  const hour = num(v.hour);
  const revenue = num(v.revenue);
  const orders = num(v.orders);
  const weeks = num(v.weeks);
  if (
    weekday === null ||
    hour === null ||
    revenue === null ||
    orders === null ||
    weeks === null
  )
    return null;
  return {
    weekday,
    hour,
    revenue,
    orders,
    avg_ticket: num(v.avg_ticket),
    weeks,
    per_week: num(v.per_week),
  };
}

/**
 * La respuesta de `finance_sales_heatmap` con `ok: true`, o null si no tiene
 * la forma esperada (quien la lee lo trata como un fallo, nunca como «sin
 * ventas»: regla C11).
 */
export function parseSalesHeatmap(v: unknown): SalesHeatmap | null {
  if (!isObj(v) || !isObj(v.hours) || !Array.isArray(v.cells)) return null;
  const hoursFrom = num(v.hours.from);
  const hoursTo = num(v.hours.to);
  const days = num(v.days);
  const totalRevenue = num(v.total_revenue);
  const totalOrders = num(v.total_orders);
  if (
    typeof v.from !== "string" ||
    typeof v.to !== "string" ||
    hoursFrom === null ||
    hoursTo === null ||
    days === null ||
    totalRevenue === null ||
    totalOrders === null
  )
    return null;
  const cells = v.cells.map(parseCell);
  if (cells.some((c) => c === null)) return null;
  const weekdays = (Array.isArray(v.weekdays) ? v.weekdays : [])
    .filter(isObj)
    .map((w) => ({ weekday: num(w.weekday) ?? -1, weeks: num(w.weeks) ?? 0 }))
    .filter((w) => w.weekday >= 0);
  const branches = (Array.isArray(v.branches) ? v.branches : [])
    .filter(isObj)
    .filter((b) => typeof b.id === "string" && typeof b.name === "string")
    .map((b) => ({ id: b.id as string, name: b.name as string }));
  return {
    from: v.from,
    to: v.to,
    days,
    hours: {
      from: hoursFrom,
      to: hoursTo,
      source: v.hours.source === "business_hours" ? "business_hours" : "default",
    },
    weekdays,
    cells: cells as SalesHeatCell[],
    total_revenue: totalRevenue,
    total_orders: totalOrders,
    branches,
  };
}

/** Los últimos 56 días hasta el día dado, con él: cada día de la semana cae 8 veces. */
export function defaultHeatmapRange(todayKey: string): { from: string; to: string } {
  const to = Date.parse(`${todayKey}T00:00:00Z`);
  const days = DEFAULT_WEEKS * DAYS_PER_WEEK;
  const from = new Date(to - (days - 1) * DAY_MS).toISOString().slice(0, 10);
  return { from, to: todayKey };
}

/**
 * Los filtros de la dirección (`?sucursal=&tipo=&canal=&metrica=`, regla
 * S11): lo que no es válido se ignora; la métrica, por omisión, las ventas.
 */
export function parseHeatmapFilters(get: (key: string) => string | null): HeatmapFilters {
  const type = get("tipo");
  const channel = get("canal");
  const metric = get("metrica");
  return {
    branchId: parseUuid(get("sucursal")) ?? undefined,
    orderType: (ORDER_TYPES as string[]).includes(type ?? "")
      ? (type as OrderType)
      : undefined,
    channel: (HEATMAP_CHANNELS as readonly string[]).includes(channel ?? "")
      ? (channel as HeatmapChannel)
      : undefined,
    metric: (HEATMAP_METRICS as readonly string[]).includes(metric ?? "")
      ? (metric as HeatmapMetric)
      : "revenue",
  };
}

/** Los filtros como los pide la RPC (solo los que hay). */
export function toRpcHeatmapFilters(f: HeatmapFilters): Record<string, string> {
  const out: Record<string, string> = {};
  if (f.branchId) out.branch_id = f.branchId;
  if (f.orderType) out.order_type = f.orderType;
  if (f.channel) out.channel = f.channel;
  return out;
}

/** La ruta de la pestaña (FINANCE_TABS: `cuando-vendo`). */
export const HEATMAP_PATH = "/admin/finanzas/cuando-vendo";
/** La vista del calendario del mes, dentro de la misma pestaña (`?mes=YYYY-MM`). */
export const CALENDAR_PATH = `${HEATMAP_PATH}/calendario`;

/** La dirección de la pantalla con el rango, los filtros y la métrica (para los enlaces). */
export function heatmapHref(
  range: { from: string; to: string },
  f: HeatmapFilters
): string {
  const q = new URLSearchParams({ desde: range.from, hasta: range.to });
  if (f.branchId) q.set("sucursal", f.branchId);
  if (f.orderType) q.set("tipo", f.orderType);
  if (f.channel) q.set("canal", f.channel);
  if (f.metric !== "revenue") q.set("metrica", f.metric);
  return `${HEATMAP_PATH}?${q.toString()}`;
}

/** El valor de una celda según la métrica (sin dato, 0). */
export function metricValue(cell: SalesHeatCell, metric: HeatmapMetric): number {
  const v = cell[metric];
  return typeof v === "number" && Number.isFinite(v) ? v : 0;
}

/** El orden de las celdas para leerlas: lunes primero y por hora. */
function byWeekdayAndHour(a: SalesHeatCell, b: SalesHeatCell): number {
  const order = WEEKDAYS_MONDAY_FIRST as readonly number[];
  return order.indexOf(a.weekday) - order.indexOf(b.weekday) || a.hour - b.hour;
}

/**
 * Las celdas como CSV (día, hora, ventas, pedidos, ticket, veces que cae el
 * día en el rango y ventas por semana), con `toCsv` (S17: los textos pasan
 * por `csvSafeText`). D99 (y D119, que lo extiende a este CSV): los montos
 * con dos decimales y la coma (`csvAmount`), y la hora y los conteos con
 * `csvNumber`, como los otros CSV de Finanzas.
 */
export function heatmapCsv(
  cells: SalesHeatCell[],
  header: string[],
  weekdayLabel: (weekday: number) => string
): string {
  return toCsv(
    header,
    [...cells]
      .sort(byWeekdayAndHour)
      .map((c) => [
        weekdayLabel(c.weekday),
        csvNumber(c.hour),
        csvAmount(c.revenue),
        csvNumber(c.orders),
        amountOrEmpty(c.avg_ticket),
        csvNumber(c.weeks),
        amountOrEmpty(c.per_week),
      ])
  );
}

/** Un monto que la base no trae (sin pedidos, sin semanas) deja la celda vacía. */
const amountOrEmpty = (n: number | null) => (n == null ? null : csvAmount(n));
