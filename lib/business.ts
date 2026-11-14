import { supabaseEnv } from "@/lib/env";
import { logError } from "@/lib/log";
import { type BusinessData, fallbackBusiness, parseBusiness } from "@/lib/business-pure";

/** Etiqueta de caché que `revalidateBusiness()` invalida al guardar en el panel. */
export const BUSINESS_CACHE_TAG = "business";
const BUSINESS_REVALIDATE_SECONDS = 300;

/**
 * Datos públicos del negocio para la web (H07): una llamada a
 * `get_public_business_profile()` con la clave pública, cacheada por Next y
 * etiquetada para invalidarla cuando el dueño guarda en Configuración. Sin
 * cookies a propósito: así la respuesta se puede cachear y compartir entre
 * visitantes. Si la base no responde, el respaldo de `lib/legal.ts`.
 */
export async function getBusiness(): Promise<BusinessData> {
  try {
    const { url, anonKey } = supabaseEnv();
    const res = await fetch(`${url}/rest/v1/rpc/get_public_business_profile`, {
      method: "POST",
      headers: { apikey: anonKey, "Content-Type": "application/json" },
      body: "{}",
      next: { tags: [BUSINESS_CACHE_TAG], revalidate: BUSINESS_REVALIDATE_SECONDS },
    });
    if (!res.ok) throw new Error(`HTTP ${res.status}`);
    const raw: unknown = await res.json();
    return parseBusiness(raw);
  } catch (err) {
    logError("business", err);
    return fallbackBusiness();
  }
}
