import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import type { ServiceResult } from "@/lib/services/settings";
import type { RpcResult } from "@/lib/types";

/**
 * Sectores (H20): refrescar a pedido la vista materializada de agregados por
 * sector (de noche la refresca pg_cron). Solo el administrador; la base lo
 * vuelve a comprobar.
 */
export async function refreshZoneStats(): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("mkt_refresh_zone_stats");
  return { result: (data as RpcResult | null) ?? null, error };
}
