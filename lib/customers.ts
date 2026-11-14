import { createClient } from "@/lib/supabase/server";
import { logError } from "@/lib/log";
import type { RequestsOverview } from "@/lib/customers-pure";

/**
 * Gerencia → Clientes (G06): la lectura de los requerimientos de autoridad
 * para la página. Nunca lanza: si la base rechaza o no responde,
 * `degraded: true` con el mensaje del servidor. Solo servidor.
 */
export async function fetchAuthorityRequests(): Promise<{
  data: RequestsOverview | null;
  degraded: boolean;
  message?: string;
}> {
  try {
    const supabase = await createClient();
    const { data, error } = await supabase.rpc("authority_requests_list");
    if (error) throw error;
    const r = data as ({ ok?: boolean; message?: string } & RequestsOverview) | null;
    if (r?.ok === false) return { data: null, degraded: true, message: r.message };
    if (r?.ok === true) {
      return {
        data: {
          data: r.data ?? [],
          can_export: r.can_export === true,
          can_release: r.can_release === true,
          mfa: r.mfa === true,
        },
        degraded: false,
      };
    }
    throw new Error("authority_requests_list: respuesta sin forma conocida");
  } catch (err) {
    logError("customers.authority_requests_list", err);
    return { data: null, degraded: true };
  }
}
