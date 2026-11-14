import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import type { ExplorerQuery } from "@/lib/explorer-pure";
import { toRpcFilters, type MarketingFilters } from "@/lib/marketing-pure";
import type { RpcResult } from "@/lib/types";

/**
 * Consultas guardadas del explorador (H12, H31b). Guardar pasa por
 * `mkt_save_query`, que valida la consulta en la base; archivar y restaurar,
 * por `mkt_archive_query` (R6b-2: no se borran; solo el admin).
 */
export async function saveExplorerQuery(
  name: string,
  filters: MarketingFilters,
  query: ExplorerQuery
): Promise<{ result: RpcResult | null; error: unknown }> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("mkt_save_query", {
    p_name: name,
    p_from: filters.from,
    p_to: filters.to,
    p_dimensions: query.dimensions,
    p_metrics: query.metrics,
    p_filters: toRpcFilters(filters),
  });
  return { result: (data as RpcResult | null) ?? null, error };
}

/** R6b-2: archiva o restaura una consulta guardada (`mkt_archive_query`). */
export async function archiveSavedQuery(
  id: string,
  archived: boolean
): Promise<{ result: RpcResult | null; error: unknown }> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("mkt_archive_query", {
    p_id: id,
    p_archived: archived,
  });
  return { result: (data as RpcResult | null) ?? null, error };
}
