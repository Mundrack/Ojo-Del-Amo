import { createClient } from "@/lib/supabase/server";
import { logError } from "@/lib/log";
import {
  toRpcFilters,
  type DishQuality,
  type MarketingFilters,
} from "@/lib/marketing-pure";

/**
 * P5b: los platos con más correcciones (rehechos) o devoluciones (quitados)
 * en el rango y los filtros (`mkt_dish_quality`), solo agregados. Nunca
 * lanza: si la base rechaza o no responde, una lista vacía (la tarjeta lo
 * dice). Solo servidor.
 */
export async function fetchDishQuality(f: MarketingFilters): Promise<DishQuality[]> {
  try {
    const supabase = await createClient();
    const { data, error } = await supabase.rpc("mkt_dish_quality", {
      p_from: f.from,
      p_to: f.to,
      p_filters: toRpcFilters(f),
    });
    if (error) throw error;
    const r = data as { ok?: boolean; data?: DishQuality[] } | null;
    return r?.ok === true ? (r.data ?? []) : [];
  } catch (err) {
    logError("marketing.mkt_dish_quality", err);
    return [];
  }
}
