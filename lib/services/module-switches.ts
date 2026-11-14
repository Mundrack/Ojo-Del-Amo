import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import { parseModuleSwitches, type ModuleSwitches } from "@/lib/modules-pure";

/**
 * Interruptores leídos desde el navegador (H15b): el flujo de pedido los
 * consulta al montar, así no depende de la caché de la página. Si falla,
 * todo cuenta como apagado (el módulo no aparece). Está aparte de
 * `modules.ts` (lo del panel, con la reautenticación fuerte) para que la web
 * pública no cargue lo del panel (W6, D107).
 */
export async function getModuleSwitches(): Promise<ModuleSwitches> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("get_module_switches");
  const payload = data as { ok?: boolean; data?: unknown } | null;
  return parseModuleSwitches(error || !payload?.ok ? null : payload.data);
}
