import { createClient } from "@/lib/supabase/server";
import { logError } from "@/lib/log";
import type { IntegrationStatus } from "@/lib/integrations-pure";

/**
 * Las claves cargadas en Configuración → Integraciones: el proveedor, sus
 * datos no secretos, los últimos 4 caracteres y la última prueba de
 * conexión (RLS: solo el dueño). El valor vive en Vault y no se lee desde
 * aquí. Un fallo deja `degraded` (regla C11).
 */
export async function loadIntegrations(): Promise<{
  statuses: IntegrationStatus[];
  degraded: boolean;
}> {
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("integration_secrets")
    .select("provider, last4, set_at, config, check_ok, check_note, checked_at");
  if (error) logError("configuracion.integraciones", error);
  return {
    statuses: (data ?? []) as IntegrationStatus[],
    degraded: !!error,
  };
}
