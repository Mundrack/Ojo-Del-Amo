import { supabaseEnv } from "@/lib/env";
import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import type { Json } from "@/lib/database.types";
import { callRpc, type ServiceResult } from "@/lib/services/rpc";
import {
  strongRpc,
  withStrongAuth,
  type StrongCredentials,
} from "@/lib/services/strong-auth";
import type { RpcResult } from "@/lib/types";

/**
 * Consola de la plataforma (G07): cada acción es una RPC que solo ejecuta
 * el desarrollador y que valida en la base (evidencia, vigencia, solape).
 */

/** Un valor nuevo de un parámetro, en borrador (todavía no rige). */
export const draftLegalParam = (p: Json) => callRpc("platform_param_draft", { p });
/**
 * Aprobar (cierra la versión anterior y avisa) o rechazar un borrador. Cambia
 * un valor legal: desde 2.5 la base pide la reautenticación fuerte de los
 * últimos 5 minutos, que se hace antes en un cliente aparte.
 */
export const decideLegalParam = (p: Json, c: StrongCredentials) =>
  withStrongAuth(c, (client) => strongRpc(client, "platform_param_decide", { p }));
/** Revisar, descartar (con nota) o reabrir una detección del vigilante (G08). */
export const decideDetection = (p: Json) => callRpc("platform_detection_decide", { p });

/**
 * Abre la copia privada de la evidencia de una detección (enlace de 60 s,
 * armado con la dirección de Supabase de la consola). Si la Edge Function
 * responde con error, se lee su mensaje (no se reescribe); si falló la red,
 * el error queda tal cual (nunca lanza).
 */
export async function openLegalEvidence(
  detectionId: string
): Promise<ServiceResult & { url: string | null }> {
  try {
    const supabase = await loadBrowserClient();
    const { data, error } = await supabase.functions.invoke("legal-watch", {
      body: { action: "open_evidence", detection_id: detectionId },
    });
    if (!error) {
      const result = (data as RpcResult | null) ?? null;
      const path = (data as { signed_path?: unknown } | null)?.signed_path;
      return {
        result,
        error: null,
        url: typeof path === "string" ? `${supabaseEnv().url}${path}` : null,
      };
    }
    const context = (error as { context?: unknown }).context;
    const body =
      context instanceof Response
        ? ((await context.json().catch(() => null)) as RpcResult | null)
        : null;
    return body
      ? { result: body, error: null, url: null }
      : { result: null, error, url: null };
  } catch (e) {
    return { result: null, error: e as Error, url: null };
  }
}
