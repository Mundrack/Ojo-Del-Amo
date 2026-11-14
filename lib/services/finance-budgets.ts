import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import type { Json } from "@/lib/database.types";
import type { ServiceResult } from "@/lib/services/settings";
import type { RpcResult } from "@/lib/types";

/**
 * El presupuesto mensual (H35): un monto por mes y rubro, que la base
 * valida (`save_budget`; el dueño o quien administra los gastos). Quien
 * llama revisa `error` y `result.ok` y muestra el `message` del servidor.
 */
export async function saveBudget(p: Json): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("save_budget", { p });
  return { result: (data as RpcResult | null) ?? null, error };
}
