import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import type { ServiceResult } from "@/lib/services/settings";
import type { RpcResult } from "@/lib/types";
import type { IntegrationProvider } from "@/lib/integrations-pure";

/** HTTP de la función que no está publicada en este proyecto de Supabase. */
const NOT_FOUND = 404;

/** Lo que responde la Edge Function `integrations`. */
export interface IntegrationReply {
  ok: boolean;
  error?: string;
  message?: string;
  connected?: boolean;
}

async function invoke(body: Record<string, unknown>): Promise<IntegrationReply> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.functions.invoke("integrations", { body });
  if (!error) return data ?? { ok: false, error: "server_error" };
  const response = (error as { context?: Response }).context;
  if (response?.status === NOT_FOUND) return { ok: false, error: "not_deployed" };
  return (await response?.json().catch(() => null)) ?? { ok: false, error: "network" };
}

/**
 * Guarda (o reemplaza) la clave de un proveedor: la Edge Function prueba la
 * conexión y, si el proveedor no la rechaza, la guarda en Vault. El valor
 * no vuelve al navegador.
 */
export const saveIntegration = (
  provider: IntegrationProvider,
  value: string,
  config: Record<string, string | number> = {}
) => invoke({ action: "save", provider, value, config });

/** Vuelve a probar la conexión con la clave guardada. */
export const checkIntegration = (provider: IntegrationProvider) =>
  invoke({ action: "check", provider });

/** Quita la clave de un proveedor (borra el secreto de Vault). */
export async function removeIntegrationSecret(
  provider: IntegrationProvider
): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("remove_integration_secret", {
    p_provider: provider,
  });
  return { result: (data as RpcResult | null) ?? null, error };
}
