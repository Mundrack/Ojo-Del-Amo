/**
 * CORS de las Edge Functions que el panel llama desde el navegador con
 * `supabase.functions.invoke`. En producción el gateway de Supabase no
 * responde el preflight (`OPTIONS`) por la función: si la función no lo
 * contesta, el navegador ni siquiera manda el POST. En la pila local Kong sí
 * lo contesta, por eso las e2e no lo ven (pasó con `ai-weekly` y
 * `sources-collect`, 2026-10-15). La autorización va por el token de la
 * petición, no por cookies, así que el origen puede ser `*`, como en
 * `integrations` y `_shared/private-files.ts`.
 */
export const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
} as const;

/** Contesta el preflight (`OPTIONS`); con cualquier otro método devuelve null. */
export function preflight(req: Request): Response | null {
  return req.method === "OPTIONS" ? new Response("ok", { headers: CORS_HEADERS }) : null;
}
