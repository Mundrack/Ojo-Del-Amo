import { createClient } from "@/lib/supabase/server";
import { logError } from "@/lib/log";
import type { MarketingResult, Sample } from "@/lib/marketing";
import { toRpcFilters, type MarketingFilters } from "@/lib/marketing-pure";
import type { ZoneSalesData, ZoneStatsData } from "@/lib/zones-pure";

/**
 * Marketing III · sectores (H20): lectura de `mkt_sales_by_zone` y
 * `mkt_zone_stats`. Como las demás lecturas de Marketing, nunca lanza: si
 * la base rechaza o no responde, `degraded: true` con el mensaje del
 * servidor. Solo servidor.
 */
type Reply = { ok?: boolean; error?: string; message?: string; sample?: Sample } | null;

const failed = (r: Reply): r is Reply & { ok: false; message: string } => r?.ok === false;

/**
 * El mapa de sectores: un GeoJSON con las cifras de cada sector, con los
 * filtros del mapa (la página quita antes la persona y el sector, que la
 * base rechaza: `mapFilters`).
 */
export async function fetchSalesByZone(
  f: MarketingFilters
): Promise<MarketingResult<ZoneSalesData> & { sample?: Sample }> {
  const empty: ZoneSalesData = {
    data: { type: "FeatureCollection", features: [] },
    totals: { orders: 0, revenue: 0, zones_shown: 0 },
    hidden: 0,
    k: 0,
    delivery_orders: 0,
    frequent_min: 0,
    program_on: false,
  };
  try {
    const supabase = await createClient();
    const { data, error } = await supabase.rpc("mkt_sales_by_zone", {
      p_from: f.from,
      p_to: f.to,
      p_filters: toRpcFilters(f),
    });
    if (error) throw error;
    const r = data as Reply;
    if (failed(r)) return { data: empty, degraded: true, message: r.message };
    if (r?.ok === true) {
      const z = r as unknown as ZoneSalesData & { sample?: Sample };
      return {
        data: {
          data: z.data,
          totals: z.totals,
          hidden: z.hidden,
          k: z.k,
          delivery_orders: Number(z.delivery_orders ?? 0),
          frequent_min: Number(z.frequent_min ?? 0),
          program_on: z.program_on === true,
        },
        degraded: false,
        sample: z.sample,
      };
    }
    throw new Error("mkt_sales_by_zone: respuesta sin forma conocida");
  } catch (err) {
    logError("marketing.mkt_sales_by_zone", err);
    return { data: empty, degraded: true };
  }
}

/** La comparativa por sector desde la vista materializada. */
export async function fetchZoneStats(
  from: string,
  to: string
): Promise<MarketingResult<ZoneStatsData>> {
  const empty: ZoneStatsData = { data: [], hidden: 0, k: 0, refreshed_at: null };
  try {
    const supabase = await createClient();
    const { data, error } = await supabase.rpc("mkt_zone_stats", {
      p_from: from,
      p_to: to,
    });
    if (error) throw error;
    const r = data as Reply;
    if (failed(r)) return { data: empty, degraded: true, message: r.message };
    if (r?.ok === true) {
      const z = r as unknown as ZoneStatsData;
      return {
        data: {
          data: z.data,
          hidden: z.hidden,
          k: z.k,
          refreshed_at: typeof z.refreshed_at === "string" ? z.refreshed_at : null,
        },
        degraded: false,
      };
    }
    throw new Error("mkt_zone_stats: respuesta sin forma conocida");
  } catch (err) {
    logError("marketing.mkt_zone_stats", err);
    return { data: empty, degraded: true };
  }
}
