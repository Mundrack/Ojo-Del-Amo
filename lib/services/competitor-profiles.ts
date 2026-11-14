import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import type { CompetitorProfilePayload } from "@/lib/competitor-profile-pure";
import type { ServiceResult } from "@/lib/services/settings";
import type { RpcResult } from "@/lib/types";

/**
 * La ficha de un competidor desde Marketing → Competencia (D87). La base
 * valida todo y no escribe si nada cambió; quien llama revisa `error` y
 * `result.ok` (`failureMessage`) y muestra el `message` de la base tal cual.
 */
export async function saveCompetitorProfile(
  p: CompetitorProfilePayload
): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("save_competitor_profile", { p });
  return { result: (data as RpcResult | null) ?? null, error };
}
