import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import type { RpcResult } from "@/lib/types";
import type { ServiceResult } from "@/lib/services/settings";

/**
 * 6.9: las llamadas de los avisos con el teléfono bloqueado. El seguimiento
 * lee si el negocio los manda y se suscribe; el panel (solo el dueño)
 * prepara las claves con la Edge Function `push-order` (el estado lo lee el
 * servidor, `loadPushStatus`). Los
 * componentes no tocan `supabase` directamente.
 */

/** Si el negocio manda avisos y la clave pública para suscribirse; apagado si la base no responde. */
export async function loadPushConfig(): Promise<{
  enabled: boolean;
  publicKey: string | null;
}> {
  try {
    const supabase = await loadBrowserClient();
    const { data, error } = await supabase.rpc("get_push_config");
    const r = (data ?? null) as { enabled?: boolean; public_key?: string | null } | null;
    if (error || !r?.enabled || typeof r.public_key !== "string")
      return { enabled: false, publicKey: null };
    return { enabled: true, publicKey: r.public_key };
  } catch {
    return { enabled: false, publicKey: null };
  }
}

/** Guarda la suscripción de este teléfono a un pedido (`save_push_subscription`). */
export async function savePushSubscription(p: {
  order_id: string;
  endpoint: string;
  p256dh: string;
  auth: string;
  texts: Record<string, string>;
}): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("save_push_subscription", { p });
  return { result: (data as RpcResult | null) ?? null, error };
}

/** Prepara las claves de los avisos (una sola vez) con la sesión del dueño. */
export async function preparePushKeys(): Promise<ServiceResult> {
  try {
    const supabase = await loadBrowserClient();
    const { data, error } = await supabase.functions.invoke("push-order", {
      body: { action: "setup" },
    });
    return { result: (data as RpcResult | null) ?? null, error };
  } catch (error) {
    return { result: null, error };
  }
}
