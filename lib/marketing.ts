import { createClient } from "@/lib/supabase/server";
import { logError } from "@/lib/log";
import { rowsOrDegraded } from "@/lib/query-result";
import type { BoardRow, CoverageRow } from "@/lib/competition-pure";
import type {
  ExplorerQuery,
  ExplorerResult,
  ExplorerRow,
  SavedQuery,
} from "@/lib/explorer-pure";
import {
  toRpcFilters,
  type AffinityPair,
  type CustomerInsight,
  type HeatCell,
  type ItemSales,
  type MarketingFilters,
  type PrepSuggestion,
  type TopBuyersItem,
  type WeekdayPattern,
  type WeekdayRegularity,
} from "@/lib/marketing-pure";

/**
 * Marketing I (H11): lectura de las RPC `mkt_*`. Nunca lanza: si la base
 * no responde o rechaza, devuelve `degraded: true` con el mensaje del
 * servidor y la página lo muestra en vez de ceros que parezcan reales
 * (regla C11). Solo servidor (`lib/supabase/server.ts`).
 */
export interface MarketingResult<T> {
  data: T;
  degraded: boolean;
  message?: string;
}

interface RpcOk<T> {
  ok: true;
  data: T;
  sample?: Sample;
}
interface RpcFail {
  ok: false;
  error: string;
  message: string;
}
export interface Sample {
  orders?: number;
  days?: number;
  weeks?: number;
  enough?: boolean;
}

function isFail(value: unknown): value is RpcFail {
  return (
    typeof value === "object" &&
    value !== null &&
    (value as { ok?: unknown }).ok === false
  );
}
function isOk<T>(value: unknown): value is RpcOk<T> {
  return (
    typeof value === "object" && value !== null && (value as { ok?: unknown }).ok === true
  );
}

type MktFunction =
  | "mkt_sales_by_item"
  | "mkt_sales_heatmap"
  | "mkt_weekday_patterns"
  | "mkt_item_affinity"
  | "mkt_customer_insights"
  | "mkt_top_customers_by_item"
  | "mkt_customer_weekday_regularity";

async function callRanged<T>(
  fn: MktFunction,
  f: MarketingFilters,
  fallback: T
): Promise<MarketingResult<T> & { sample?: Sample }> {
  try {
    const supabase = await createClient();
    const { data, error } = await supabase.rpc(fn, {
      p_from: f.from,
      p_to: f.to,
      p_filters: toRpcFilters(f),
    });
    if (error) throw error;
    if (isFail(data)) return { data: fallback, degraded: true, message: data.message };
    if (isOk<T>(data)) return { data: data.data, degraded: false, sample: data.sample };
    throw new Error(`${fn}: respuesta sin forma conocida`);
  } catch (err) {
    logError(`marketing.${fn}`, err);
    return { data: fallback, degraded: true };
  }
}

/** Ventas por plato en el rango y los filtros (`mkt_sales_by_item`). */
export function fetchSalesByItem(f: MarketingFilters) {
  return callRanged<ItemSales[]>("mkt_sales_by_item", f, []);
}

/** Ventas por día de la semana y hora (`mkt_sales_heatmap`). */
export function fetchHeatmap(f: MarketingFilters) {
  return callRanged<HeatCell[]>("mkt_sales_heatmap", f, []);
}

/** Patrón de ventas por día de la semana (`mkt_weekday_patterns`). */
export function fetchWeekdayPatterns(f: MarketingFilters) {
  return callRanged<WeekdayPattern[]>("mkt_weekday_patterns", f, []);
}

/** Platos que se piden juntos (`mkt_item_affinity`). */
export function fetchAffinity(f: MarketingFilters) {
  return callRanged<AffinityPair[]>("mkt_item_affinity", f, []);
}

/** H19: quién pide qué, cada cuánto y qué día, solo con consentimiento (`mkt_customer_insights`). */
export function fetchCustomerInsights(f: MarketingFilters) {
  return callRanged<CustomerInsight[]>("mkt_customer_insights", f, []);
}

/** H19: los clientes que más compran cada plato (`mkt_top_customers_by_item`). */
export function fetchTopCustomersByItem(f: MarketingFilters) {
  return callRanged<TopBuyersItem[]>("mkt_top_customers_by_item", f, []);
}

/** H19: «viene casi todos los viernes» (`mkt_customer_weekday_regularity`). */
export function fetchWeekdayRegularity(f: MarketingFilters) {
  return callRanged<WeekdayRegularity[]>("mkt_customer_weekday_regularity", f, []);
}

/**
 * Explorador (H12): `mkt_explore` con la lista blanca de dimensiones y
 * métricas. Las filas llegan con una clave por dimensión y por métrica.
 */
export async function fetchExplore(
  f: MarketingFilters,
  query: ExplorerQuery
): Promise<MarketingResult<ExplorerResult>> {
  const empty: ExplorerResult = {
    data: [],
    dimensions: query.dimensions,
    metrics: query.metrics,
    truncated: false,
  };
  try {
    const supabase = await createClient();
    const { data, error } = await supabase.rpc("mkt_explore", {
      p_from: f.from,
      p_to: f.to,
      p_dimensions: query.dimensions,
      p_metrics: query.metrics,
      p_filters: toRpcFilters(f),
    });
    if (error) throw error;
    if (isFail(data)) return { data: empty, degraded: true, message: data.message };
    if (isOk<ExplorerRow[]>(data)) {
      const row = data as unknown as ExplorerResult & { ok: true };
      return {
        data: {
          data: row.data,
          dimensions: row.dimensions,
          metrics: row.metrics,
          truncated: Boolean(row.truncated),
          sample: row.sample,
        },
        degraded: false,
      };
    }
    throw new Error("mkt_explore: respuesta sin forma conocida");
  } catch (err) {
    logError("marketing.mkt_explore", err);
    return { data: empty, degraded: true };
  }
}

/**
 * Consultas guardadas del admin (H12), de la más reciente a la más antigua,
 * también las archivadas (R6b-2: la pantalla las muestra aparte).
 */
export async function fetchSavedQueries(): Promise<MarketingResult<SavedQuery[]>> {
  try {
    const supabase = await createClient();
    const { data, error } = await supabase
      .from("mkt_saved_queries")
      .select("id, name, date_from, date_to, dimensions, metrics, filters, archived_at")
      .order("created_at", { ascending: false });
    if (error) throw error;
    return { data: (data ?? []) as SavedQuery[], degraded: false };
  } catch (err) {
    logError("marketing.saved_queries", err);
    return { data: [], degraded: true };
  }
}

/** Sugerencia para una fecha (por defecto mañana en Ecuador, lo decide la base). */
export async function fetchPrepSuggestion(
  date?: string
): Promise<MarketingResult<PrepSuggestion | null>> {
  try {
    const supabase = await createClient();
    const { data, error } = await supabase.rpc("mkt_prep_suggestion", {
      p_date: date ?? undefined,
    });
    if (error) throw error;
    if (isFail(data)) return { data: null, degraded: true, message: data.message };
    if (isOk<PrepSuggestion["data"]>(data)) {
      const row = data as unknown as PrepSuggestion & { ok: true };
      return {
        data: {
          date: row.date,
          weekday: row.weekday,
          window_weeks: row.window_weeks,
          percentile: row.percentile,
          data: row.data,
        },
        degraded: false,
      };
    }
    throw new Error("mkt_prep_suggestion: respuesta sin forma conocida");
  } catch (err) {
    logError("marketing.mkt_prep_suggestion", err);
    return { data: null, degraded: true };
  }
}

/** Tablero de competencia (H21): publicaciones del rango con engagement y outlier. */
export async function fetchCompetitorBoard(range: {
  from: string;
  to: string;
}): Promise<MarketingResult<BoardRow[]>> {
  try {
    const supabase = await createClient();
    const { data, error } = await supabase.rpc("mkt_competitor_board", {
      p_from: range.from,
      p_to: range.to,
    });
    if (error) throw error;
    if (isFail(data)) return { data: [], degraded: true, message: data.message };
    if (isOk<BoardRow[]>(data)) return { data: data.data, degraded: false };
    throw new Error("mkt_competitor_board: respuesta sin forma conocida");
  } catch (err) {
    logError("marketing.mkt_competitor_board", err);
    return { data: [], degraded: true };
  }
}

/** Cobertura de inventario y compra sugerida (H21). */
export async function fetchCoverage(
  weeks: number
): Promise<MarketingResult<CoverageRow[]>> {
  try {
    const supabase = await createClient();
    const { data, error } = await supabase.rpc("mkt_inventory_coverage", {
      p_weeks: weeks,
    });
    if (error) throw error;
    if (isFail(data)) return { data: [], degraded: true, message: data.message };
    if (isOk<CoverageRow[]>(data)) return { data: data.data, degraded: false };
    throw new Error("mkt_inventory_coverage: respuesta sin forma conocida");
  } catch (err) {
    logError("marketing.mkt_inventory_coverage", err);
    return { data: [], degraded: true };
  }
}

/** Categorías de la carta para los filtros (Platos, Días y horas, Explorador). */
export async function fetchMenuCategories(): Promise<{ key: string; label: string }[]> {
  const supabase = await createClient();
  const res = await supabase
    .from("menu_categories")
    .select("key, label")
    .order("sort_order");
  return rowsOrDegraded("marketing.categorias", res).rows;
}

/** Cuentas que sigue Marketing → Competencia (propias y ajenas), por nombre. */
export async function fetchCompetitorAccounts() {
  const supabase = await createClient();
  const res = await supabase
    .from("competitors")
    .select("id, name, platform, handle, is_own, active, archived_at")
    .order("name");
  return rowsOrDegraded("marketing.competencia", res);
}

/** Clientes frecuentes con el consentimiento vigente (Marketing → Clientes). */
export async function countActiveLoyaltyMembers(): Promise<{
  count: number;
  degraded: boolean;
}> {
  const supabase = await createClient();
  const { count, error } = await supabase
    .from("loyalty_members")
    .select("id", { count: "exact", head: true })
    .is("withdrawn_at", null);
  if (error) logError("marketing.clientes.total", error);
  return { count: count ?? 0, degraded: !!error };
}
