/**
 * Marketing III · sectores (H20, docs/15): los tipos de `mkt_sales_by_zone`
 * y `mkt_zone_stats`, la métrica que colorea el mapa, los tramos de la
 * leyenda (cuantiles sobre los sectores con cifras) y la caja que encuadra
 * los polígonos. Sin React ni MapLibre, para probarlo.
 */
export type ZoneMetric = "revenue" | "orders" | "avg_ticket";
export const ZONE_METRICS: readonly ZoneMetric[] = ["revenue", "orders", "avg_ticket"];
const DEFAULT_ZONE_METRIC: ZoneMetric = "revenue";
/** Métricas en dinero: se formatean como moneda. */
export const MONEY_ZONE_METRICS: readonly ZoneMetric[] = ["revenue", "avg_ticket"];
/** Tramos de color de la leyenda (tokens `--ojo-zone-1` … `--ojo-zone-5` en globals.css). */
export const ZONE_BINS = 5;

export interface ZoneProperties {
  zone_id: string;
  name: string;
  kind: string;
  /** false: menos de k pedidos de k clientes distintos (o ninguno): sin cifras y sin color. */
  shown: boolean;
  orders: number | null;
  revenue: number | null;
  avg_ticket: number | null;
  delivery_minutes: number | null;
  driver_cost: number | null;
  delivery_fee: number | null;
  peak_hour: number | null;
  top_items: { item: string; units: number }[];
  /**
   * Mapa por sectores: los clientes del programa (consentimiento vigente,
   * H19) que pidieron al sector, con `frequent_min` pedidos o más en el
   * rango (frecuentes) o con menos (ocasionales). Un invitado o una cuenta
   * sin consentimiento no cuenta. null con el programa apagado, sin cifras
   * del sector o si algún grupo tiene entre 1 y k − 1 personas.
   */
  customers_frequent: number | null;
  customers_occasional: number | null;
}

/** Un polígono de sector (GeoJSON simplificado por la base). */
export interface ZoneFeature {
  type: "Feature";
  id: string;
  geometry: { type: string; coordinates: unknown };
  properties: ZoneProperties;
}

export interface ZoneCollection {
  type: "FeatureCollection";
  features: ZoneFeature[];
}

export interface ZoneSalesData {
  data: ZoneCollection;
  /** Solo de los sectores con cifras: los demás no suman (regla k). */
  totals: { orders: number; revenue: number; zones_shown: number };
  /** Sectores con pedidos que no llegan a k pedidos de k clientes distintos. */
  hidden: number;
  k: number;
  /** Domicilios del rango con los filtros, con o sin ubicación (el aviso los usa). */
  delivery_orders: number;
  /** Pedidos en el rango desde los que un cliente es frecuente (H19). */
  frequent_min: number;
  /** El programa de clientes frecuentes está encendido: el detalle puede separar a sus clientes. */
  program_on: boolean;
}

export interface ZoneStatRow {
  zone_id: string;
  name: string;
  orders: number;
  revenue: number;
  avg_ticket: number;
  delivery_minutes: number | null;
  driver_cost: number;
  delivery_fee: number;
  days: number;
}

export interface ZoneStatsData {
  data: ZoneStatRow[];
  hidden: number;
  k: number;
  refreshed_at: string | null;
}

/** La métrica de la dirección, o la de siempre. */
export function parseZoneMetric(value: string | string[] | undefined): ZoneMetric {
  const v = Array.isArray(value) ? value[0] : value;
  return (ZONE_METRICS as readonly string[]).includes(v ?? "")
    ? (v as ZoneMetric)
    : DEFAULT_ZONE_METRIC;
}

/**
 * Los bordes superiores de los tramos (cuantiles sobre los valores con
 * cifras, sin repetir). Con menos valores distintos que tramos, hay menos
 * tramos; sin valores, ninguno.
 */
export function zoneBinEdges(values: number[], bins = ZONE_BINS): number[] {
  const sorted = [...new Set(values.filter((v) => Number.isFinite(v)))].sort(
    (a, b) => a - b
  );
  if (sorted.length === 0) return [];
  const n = Math.min(bins, sorted.length);
  const edges: number[] = [];
  for (let i = 1; i <= n; i += 1) {
    const idx = Math.min(sorted.length - 1, Math.ceil((i * sorted.length) / n) - 1);
    const edge = sorted[idx];
    if (edges[edges.length - 1] !== edge) edges.push(edge);
  }
  return edges;
}

/** El tramo (1 … n) de un valor; 0 si no hay valor (sector sin cifras). */
export function zoneBin(value: number | null | undefined, edges: number[]): number {
  if (
    value === null ||
    value === undefined ||
    !Number.isFinite(value) ||
    edges.length === 0
  )
    return 0;
  const i = edges.findIndex((e) => value <= e);
  // Por encima del último borde (no pasa: el borde mayor es el máximo) queda en el último tramo.
  return i === -1 ? edges.length : i + 1;
}

/** El valor de la métrica elegida en un sector (null si no se muestra). */
export function zoneValue(p: ZoneProperties, metric: ZoneMetric): number | null {
  if (!p.shown) return null;
  const v = p[metric];
  return typeof v === "number" ? v : null;
}

/** La caja [oeste, sur, este, norte] que encuadra todos los polígonos. */
export function zoneBounds(
  collection: ZoneCollection
): [number, number, number, number] | null {
  let west = Infinity;
  let south = Infinity;
  let east = -Infinity;
  let north = -Infinity;
  const walk = (c: unknown) => {
    if (!Array.isArray(c)) return;
    if (c.length >= 2 && typeof c[0] === "number" && typeof c[1] === "number") {
      west = Math.min(west, c[0]);
      east = Math.max(east, c[0]);
      south = Math.min(south, c[1]);
      north = Math.max(north, c[1]);
      return;
    }
    for (const x of c) walk(x);
  };
  for (const f of collection.features) walk(f.geometry.coordinates);
  return Number.isFinite(west) ? [west, south, east, north] : null;
}

/**
 * La caja a la que se acerca el mapa: la de los sectores con cifras, que es
 * donde está la información (con las 65 parroquias del DMQ, el norte de la
 * ciudad quedaba diminuto); sin ninguno, la de todos los polígonos.
 */
export function zoneFocusBounds(
  collection: ZoneCollection
): [number, number, number, number] | null {
  const shown = collection.features.filter((f) => f.properties.shown);
  return zoneBounds(shown.length > 0 ? { ...collection, features: shown } : collection);
}

/** Las etiquetas de la leyenda: «hasta X» por tramo, con el formato de la métrica. */
export function zoneLegend(edges: number[], format: (n: number) => string): string[] {
  return edges.map((e, i) =>
    i === 0 ? `≤ ${format(e)}` : `${format(edges[i - 1])} – ${format(e)}`
  );
}
