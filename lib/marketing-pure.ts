import { csvSafeText } from "@/lib/csv-pure";
import { MAX_RANGE_DAYS, parseDateKey, parseOrderType } from "@/lib/validation";
import type { OrderType } from "@/lib/types";
import { DAY_MS } from "@/lib/time-pure";

/**
 * Marketing I (H11): filtros que viajan en la URL, forma de las respuestas
 * de las RPC `mkt_*` y utilidades puras (CSV, nombres de días). Sin
 * dependencias de servidor: lo usan las páginas, los componentes cliente y
 * las pruebas unitarias.
 */
export const CHANNELS = ["web", "local"] as const;
export type Channel = (typeof CHANNELS)[number];

export interface MarketingFilters {
  /** YYYY-MM-DD (calendario de Ecuador), inclusive. */
  from: string;
  to: string;
  /** 0 = domingo … 6 = sábado. */
  weekday?: number;
  hourFrom?: number;
  hourTo?: number;
  orderType?: OrderType;
  channel?: Channel;
  category?: string;
  menuItemId?: string;
  /** H19: una persona con consentimiento, «p:<cuenta>» o «m:<miembro>». */
  person?: string;
  /** H20: un sector de entrega (id de `delivery_zones`). */
  zone?: string;
}

/** Parámetros tal como los entrega Next (`searchParams`). */
export type SearchParams = Record<string, string | string[] | undefined>;

export const DEFAULT_RANGE_DAYS = 90;
const MAX_HOUR = 23;
const MAX_WEEKDAY = 6;
const MAX_CATEGORY_LENGTH = 40;
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const PERSON_RE = /^[pm]:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function first(value: string | string[] | undefined): string | undefined {
  return Array.isArray(value) ? value[0] : value;
}

function intBetween(
  value: string | undefined,
  min: number,
  max: number
): number | undefined {
  if (value === undefined || value === "") return undefined;
  const n = Number(value);
  return Number.isInteger(n) && n >= min && n <= max ? n : undefined;
}

/** Clave YYYY-MM-DD de una fecha en el calendario de Ecuador. */
function ecuadorDateKey(date: Date): string {
  return new Intl.DateTimeFormat("en-CA", {
    timeZone: "America/Guayaquil",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(date);
}

function shiftDays(key: string, days: number): string {
  const [y, m, d] = key.split("-").map(Number);
  return new Date(Date.UTC(y, m - 1, d + days)).toISOString().slice(0, 10);
}

/**
 * Lee los filtros de la URL. Lo inválido se ignora (no se castea): sin
 * fechas, los últimos 90 días hasta hoy en Ecuador; un rango mayor a 400
 * días se recorta por el inicio.
 */
export function parseMarketingFilters(
  params: SearchParams,
  now = new Date()
): MarketingFilters {
  const today = ecuadorDateKey(now);
  let to = parseDateKey(first(params.to)) ?? today;
  let from = parseDateKey(first(params.from)) ?? shiftDays(to, -(DEFAULT_RANGE_DAYS - 1));
  if (from > to) [from, to] = [to, from];
  if (daysBetween(from, to) > MAX_RANGE_DAYS) from = shiftDays(to, -(MAX_RANGE_DAYS - 1));
  const filters: MarketingFilters = { from, to };
  const weekday = intBetween(first(params.weekday), 0, MAX_WEEKDAY);
  if (weekday !== undefined) filters.weekday = weekday;
  const hourFrom = intBetween(first(params.hour_from), 0, MAX_HOUR);
  const hourTo = intBetween(first(params.hour_to), 0, MAX_HOUR);
  if (hourFrom !== undefined && hourTo !== undefined && hourFrom <= hourTo) {
    filters.hourFrom = hourFrom;
    filters.hourTo = hourTo;
  }
  const type = first(params.type);
  if (type) filters.orderType = parseOrderType(type);
  const channel = first(params.channel);
  if (channel === "web" || channel === "local") filters.channel = channel;
  const category = first(params.category)?.trim();
  if (category && category.length <= MAX_CATEGORY_LENGTH) filters.category = category;
  const item = first(params.item);
  if (item && UUID_RE.test(item)) filters.menuItemId = item;
  const person = first(params.person);
  if (person && PERSON_RE.test(person)) filters.person = person.toLowerCase();
  const zone = first(params.zone);
  if (zone && UUID_RE.test(zone)) filters.zone = zone.toLowerCase();
  return filters;
}

/** Días entre dos claves, inclusive. */
export function daysBetween(from: string, to: string): number {
  const [fy, fm, fd] = from.split("-").map(Number);
  const [ty, tm, td] = to.split("-").map(Number);
  return Math.round((Date.UTC(ty, tm - 1, td) - Date.UTC(fy, fm - 1, fd)) / DAY_MS) + 1;
}

/** Los filtros como los espera la base (`p_filters`). */
export function toRpcFilters(f: MarketingFilters): Record<string, string | number> {
  const out: Record<string, string | number> = {};
  if (f.weekday !== undefined) out.weekday = f.weekday;
  if (f.hourFrom !== undefined) out.hour_from = f.hourFrom;
  if (f.hourTo !== undefined) out.hour_to = f.hourTo;
  if (f.orderType) out.order_type = f.orderType;
  if (f.channel) out.channel = f.channel;
  if (f.category) out.category = f.category;
  if (f.menuItemId) out.menu_item_id = f.menuItemId;
  if (f.person) out.person = f.person;
  if (f.zone) out.zone = f.zone;
  return out;
}

/** Los filtros de vuelta a la URL (para enlaces entre pestañas). */
export function toSearchParams(f: MarketingFilters): URLSearchParams {
  const p = new URLSearchParams({ from: f.from, to: f.to });
  if (f.weekday !== undefined) p.set("weekday", String(f.weekday));
  if (f.hourFrom !== undefined) p.set("hour_from", String(f.hourFrom));
  if (f.hourTo !== undefined) p.set("hour_to", String(f.hourTo));
  if (f.orderType) p.set("type", f.orderType);
  if (f.channel) p.set("channel", f.channel);
  if (f.category) p.set("category", f.category);
  if (f.menuItemId) p.set("item", f.menuItemId);
  if (f.person) p.set("person", f.person);
  if (f.zone) p.set("zone", f.zone);
  return p;
}

// ---------------------------------------------------------------- respuestas
export interface ItemSales {
  menu_item_id: string | null;
  name: string;
  category: string | null;
  units: number;
  revenue: number;
  orders: number;
}
/** P5b: cuántas veces se rehízo o se quitó un plato (`mkt_dish_quality`), solo agregados. */
export interface DishQuality {
  menu_item_id: string | null;
  name: string;
  remakes: number;
  removals: number;
}
export interface HeatCell {
  weekday: number;
  hour: number;
  units: number;
  orders: number;
}
export interface WeekdayPattern {
  menu_item_id: string;
  name: string;
  weekday: number;
  weekday_avg: number;
  overall_avg: number;
  pct_above: number;
  weeks: number;
}
export interface AffinityPair {
  a_id: string;
  a_name: string;
  b_id: string;
  b_name: string;
  orders: number;
}
export interface PrepRow {
  menu_item_id: string;
  name: string;
  avg_units: number;
  suggested_units: number;
  weeks: number;
}
export interface PrepSuggestion {
  date: string;
  weekday: number;
  window_weeks: number;
  percentile: number;
  data: PrepRow[];
}

/** Semanas mínimas para afirmar un patrón (docs/21: nunca con menos de 3). */
export const MIN_PATTERN_WEEKS = 3;
/** Un hallazgo vale la pena a partir de este porcentaje sobre el promedio. */
const MIN_PATTERN_PCT = 25;

/** Patrones que se pueden contar: suficientes semanas y una diferencia clara. */
export function notablePatterns(rows: WeekdayPattern[], limit = 5): WeekdayPattern[] {
  return rows
    .filter((r) => r.weeks >= MIN_PATTERN_WEEKS && r.pct_above >= MIN_PATTERN_PCT)
    .sort((a, b) => b.pct_above - a.pct_above)
    .slice(0, limit);
}

/**
 * CSV con separador «;» (Excel en español) y comillas donde hace falta. Los
 * textos pasan por `csvSafeText` (F-288, S17); los números, tal cual. El
 * retorno de carro va entre comillas: suelto, puede abrir una fila nueva.
 */
export function toCsv(
  headers: string[],
  rows: (string | number | null | undefined)[][]
): string {
  const cell = (v: string | number | null | undefined) => {
    if (v === null || v === undefined) return "";
    const s = typeof v === "string" ? csvSafeText(v) : String(v);
    return /[;"\n\r]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s;
  };
  return [headers, ...rows].map((r) => r.map(cell).join(";")).join("\n");
}

// ------------------------------------------------------------ H19 · personas
export type PersonKind = "web" | "local";

/** Una persona con consentimiento en el análisis (`mkt_customer_insights`). */
export interface CustomerInsight {
  person: string;
  name: string;
  kind: PersonKind;
  /** Últimos tres dígitos de la cédula de un miembro del local; nunca va al CSV. */
  tag: string | null;
  orders: number;
  revenue: number;
  avg_ticket: number;
  first_order: string;
  last_order: string;
  per_month: number;
  frequent: boolean;
  weekday: number | null;
  weekday_share: number | null;
  hour: number | null;
  top_items: { item: string; units: number }[];
}

/** Dígitos de la cédula que se muestran de un miembro del local (los que guarda la base). */
const PERSON_TAG_DIGITS = 3;

/**
 * Una persona con consentimiento (H19) como opción del filtro «Persona»:
 * «Nombre (…123)». De la cédula, a lo sumo los últimos 3 dígitos, aunque
 * llegue más (la base solo guarda esos).
 */
export function personOption(c: Pick<CustomerInsight, "person" | "name" | "tag">): {
  value: string;
  label: string;
} {
  const tag = c.tag?.replace(/\D/g, "").slice(-PERSON_TAG_DIGITS);
  return { value: c.person, label: tag ? `${c.name} (…${tag})` : c.name };
}

/** Un plato con quienes más lo compran (`mkt_top_customers_by_item`). */
export interface TopBuyersItem {
  menu_item_id: string | null;
  item: string;
  units: number;
  buyers: number;
  top: {
    person: string;
    name: string;
    kind: PersonKind;
    tag: string | null;
    units: number;
    orders: number;
  }[];
}

/** «Viene casi todos los viernes» (`mkt_customer_weekday_regularity`). */
export interface WeekdayRegularity {
  person: string;
  name: string;
  kind: PersonKind;
  tag: string | null;
  orders: number;
  weekday: number;
  share: number;
  weeks_present: number;
  weeks_total: number;
  regular: boolean;
}
