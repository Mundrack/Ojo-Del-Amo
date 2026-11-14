import type { SearchParams } from "@/lib/marketing-pure";
import { formatDateKey, formatMonthKey } from "@/lib/utils";

/**
 * Explorador de consultas (H12): la lista blanca de dimensiones y métricas
 * tal como la conoce la base (`mkt_explore`), la lectura de la consulta
 * desde la dirección (lo que no está en la lista se ignora, nunca se manda)
 * y utilidades puras para la tabla, el gráfico y el CSV. Sin dependencias
 * de servidor.
 */
export const EXPLORER_DIMENSIONS = [
  "day",
  "week",
  "month",
  "weekday",
  "hour",
  "item",
  "category",
  "order_type",
  "channel",
  // H19: solo quienes dieron el consentimiento de cliente frecuente.
  "person",
  // H20: el sector de entrega (solo pedidos con sector; k ≥ 3 por sector).
  "zone",
] as const;
export type ExplorerDimension = (typeof EXPLORER_DIMENSIONS)[number];

export const EXPLORER_METRICS = ["orders", "units", "revenue", "avg_ticket"] as const;
export type ExplorerMetric = (typeof EXPLORER_METRICS)[number];

/** Métricas en dinero: se formatean como moneda. */
export const MONEY_METRICS: readonly ExplorerMetric[] = ["revenue", "avg_ticket"];

export const MAX_DIMENSIONS = 3;
export const MAX_METRICS = 4;
export const DEFAULT_DIMENSIONS: ExplorerDimension[] = ["day"];
export const DEFAULT_METRICS: ExplorerMetric[] = ["orders", "revenue"];
/** Más filas que esto no caben en un gráfico legible. */
export const MAX_CHART_ROWS = 60;

export interface ExplorerQuery {
  dimensions: ExplorerDimension[];
  metrics: ExplorerMetric[];
}

/** Una fila de `mkt_explore`: la base devuelve una clave por dimensión y por métrica. */
export type ExplorerRow = Record<string, string | number | null>;

export interface ExplorerSample {
  orders?: number;
  days?: number;
}

export interface ExplorerResult {
  data: ExplorerRow[];
  dimensions: ExplorerDimension[];
  metrics: ExplorerMetric[];
  truncated: boolean;
  sample?: ExplorerSample;
}

export interface SavedQuery {
  id: string;
  name: string;
  date_from: string | null;
  date_to: string | null;
  dimensions: string[];
  metrics: string[];
  filters: Record<string, unknown>;
  /** R6b-2: archivada (no se borra); se restaura desde «Archivadas». */
  archived_at?: string | null;
}

function listOf(value: string | string[] | undefined): string[] {
  const raw = Array.isArray(value) ? value : value ? [value] : [];
  return raw.flatMap((v) => v.split(",")).map((v) => v.trim());
}

function pickKnown<T extends string>(
  values: string[],
  known: readonly T[],
  max: number,
  fallback: T[]
): T[] {
  const out: T[] = [];
  for (const v of values) {
    if ((known as readonly string[]).includes(v) && !out.includes(v as T))
      out.push(v as T);
    if (out.length === max) break;
  }
  return out.length ? out : [...fallback];
}

/**
 * Lee `dims` y `metrics` de la dirección (separados por coma o repetidos).
 * Lo desconocido o repetido se descarta; sin nada válido, los valores por
 * defecto. Así «persona», «sector» o un intento de inyección nunca llegan a
 * la base desde la pantalla (la base los rechaza igual: regla B12).
 */
export function parseExplorerQuery(params: SearchParams): ExplorerQuery {
  return {
    dimensions: pickKnown(
      listOf(params.dims),
      EXPLORER_DIMENSIONS,
      MAX_DIMENSIONS,
      DEFAULT_DIMENSIONS
    ),
    metrics: pickKnown(
      listOf(params.metrics),
      EXPLORER_METRICS,
      MAX_METRICS,
      DEFAULT_METRICS
    ),
  };
}

/** Una consulta guardada de vuelta a la dirección; sin fechas, las de hoy las pone la página. */
export function savedQueryParams(saved: SavedQuery): URLSearchParams {
  const p = new URLSearchParams();
  if (saved.date_from && saved.date_to) {
    p.set("from", saved.date_from);
    p.set("to", saved.date_to);
  }
  const f = saved.filters;
  const setIf = (key: string, value: unknown) => {
    if (value !== undefined && value !== null && value !== "") p.set(key, String(value));
  };
  setIf("weekday", f.weekday);
  setIf("hour_from", f.hour_from);
  setIf("hour_to", f.hour_to);
  setIf("type", f.order_type);
  setIf("channel", f.channel);
  setIf("category", f.category);
  setIf("item", f.menu_item_id);
  p.set("dims", saved.dimensions.join(","));
  p.set("metrics", saved.metrics.join(","));
  return p;
}

const HOUR_PAD = 2;

/** Cómo se leen en pantalla el día, la semana y el mes de una fila. */
export interface DateLabels {
  day: (key: string) => string;
  week: (key: string) => string;
  month: (key: string) => string;
}

/**
 * Las fechas de la pantalla en el idioma del panel (revisión visual del 3-nov,
 * D109): el día «06 ago 2026», la semana por su lunes («Semana del 05 oct
 * 2026», con la frase de `weekOf`) y el mes «oct 2026». `mkt_explore` da el
 * día y el lunes como `YYYY-MM-DD` y el mes como `YYYY-MM`.
 */
export function explorerDateLabels(
  locale: string,
  weekOf: (date: string) => string
): DateLabels {
  return {
    day: (key) => formatDateKey(key, locale),
    week: (key) => weekOf(formatDateKey(key, locale)),
    month: (key) => formatMonthKey(key, locale),
  };
}

/**
 * Texto de una celda de dimensión. Los nombres de los días los da la
 * traducción (`weekday`); con `dates`, el día, la semana y el mes se escriben
 * para leer (la pantalla); sin él, quedan en ISO (el CSV). El resto se
 * muestra tal cual.
 */
export function dimensionText(
  dimension: ExplorerDimension,
  value: string | number | null,
  weekday: (d: number) => string,
  dates?: DateLabels
): string {
  if (value === null || value === undefined) return "—";
  if (dimension === "weekday") return weekday(Number(value));
  if (dimension === "hour") return `${String(value).padStart(HOUR_PAD, "0")}:00`;
  if (dates && (dimension === "day" || dimension === "week" || dimension === "month"))
    return dates[dimension](String(value));
  return String(value);
}

/** Etiqueta de una fila para el eje del gráfico: sus dimensiones unidas. */
export function rowLabel(
  row: ExplorerRow,
  dimensions: ExplorerDimension[],
  weekday: (d: number) => string,
  dates?: DateLabels
): string {
  return dimensions
    .map((d) => dimensionText(d, row[d] ?? null, weekday, dates))
    .join(" · ");
}

/** Lo que pinta el gráfico: etiqueta y la primera métrica, hasta MAX_CHART_ROWS filas. */
export function chartSeries(
  result: ExplorerResult,
  weekday: (d: number) => string,
  dates?: DateLabels
): { label: string; value: number }[] {
  const metric = result.metrics[0];
  return result.data.slice(0, MAX_CHART_ROWS).map((row) => ({
    label: rowLabel(row, result.dimensions, weekday, dates),
    value: Number(row[metric] ?? 0),
  }));
}
