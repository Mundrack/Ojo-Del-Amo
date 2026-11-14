import { createClient } from "@/lib/supabase/server";
import { logError } from "@/lib/log";
import {
  parseSalesHeatmap,
  toRpcHeatmapFilters,
  type HeatmapFilters,
  type SalesHeatmap,
} from "@/lib/finance-heatmap-pure";
import { monthDays, parseDaySales, type DaySales } from "@/lib/sales-calendar-pure";

/**
 * Finanzas → Cuándo vendo (D49): la lectura de `finance_sales_heatmap` y la
 * del calendario del mes (`daily_points`). Como el resto de Finanzas, nunca
 * lanza (regla C11): si la base no responde o responde sin forma,
 * `degraded: true`; si rechaza con un mensaje, ese mensaje tal cual (C7).
 * Solo servidor.
 */
export interface SalesHeatmapRead {
  data: SalesHeatmap | null;
  degraded: boolean;
  message?: string;
}

/** El mapa de calor de ventas del rango con sus filtros. */
export async function fetchSalesHeatmap(
  from: string,
  to: string,
  filters: HeatmapFilters
): Promise<SalesHeatmapRead> {
  try {
    const supabase = await createClient();
    const { data, error } = await supabase.rpc("finance_sales_heatmap", {
      p_from: from,
      p_to: to,
      p_filters: toRpcHeatmapFilters(filters),
    });
    if (error) throw error;
    const r = data as { ok?: boolean; message?: string } | null;
    if (r?.ok === false) return { data: null, degraded: !r.message, message: r.message };
    const parsed = r?.ok === true ? parseSalesHeatmap(r) : null;
    if (!parsed) throw new Error("finance_sales_heatmap: respuesta sin forma conocida");
    return { data: parsed, degraded: false };
  } catch (err) {
    logError("finanzas.finance_sales_heatmap", err);
    return { data: null, degraded: true };
  }
}

/**
 * Lo que vendió cada día de un mes `YYYY-MM` (el calendario de Cuándo vendo):
 * los ingresos y los pedidos de `daily_points`, la misma cifra del Diario,
 * sumada en la base (B9). `daily_points` trae una fila por día del rango a
 * quien ve Finanzas; si falta alguna (sin permiso, o la base no respondió) es
 * un fallo, nunca un mes «sin ventas» (C11). Nunca lanza.
 */
export async function fetchMonthSales(
  month: string
): Promise<{ days: DaySales[]; degraded: boolean }> {
  const keys = monthDays(month);
  if (keys.length === 0) return { days: [], degraded: true };
  try {
    const supabase = await createClient();
    const { data, error } = await supabase.rpc("daily_points", {
      p_from: keys[0],
      p_to: keys[keys.length - 1],
    });
    if (error) throw error;
    const days = parseDaySales(Array.isArray(data) ? data : []);
    if (days.length !== keys.length)
      throw new Error(`daily_points: ${days.length} días de ${keys.length}`);
    return { days, degraded: false };
  } catch (err) {
    logError("finanzas.daily_points_mes", err);
    return { days: [], degraded: true };
  }
}
