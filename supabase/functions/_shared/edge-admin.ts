// Lo común de las Edge Functions que despierta pg_cron con el token de Vault
// y que también llama el dueño con su sesión (H23b; aparte desde B7.2 para
// que lo compartan `ai-weekly` y `translate`): el cliente de service_role,
// las respuestas JSON, quién llama y si es la pila local.
import { createClient, type SupabaseClient } from "jsr:@supabase/supabase-js@2.117.3";
import { CORS_HEADERS } from "./cors.ts";

export type Json = Record<string, unknown>;

/** Un tipo y no una interfaz, para que pase como `Json` al responder. */
export type Failure = {
  ok: false;
  error: string;
  message: string;
};

const URL = Deno.env.get("SUPABASE_URL") ?? "";
const ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
/** En la pila local (y la CI) la puerta es `kong`: sin clave, proveedor simulado. */
export const LOCAL = (() => {
  try {
    return new globalThis.URL(URL).hostname === "kong";
  } catch {
    return false;
  }
})();

export const reply = (body: Json, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: {
      ...CORS_HEADERS,
      "Content-Type": "application/json",
      "Cache-Control": "no-store",
    },
  });
export const fail = (error: string, message: string, status = 200) =>
  reply({ ok: false, error, message }, status);

export const admin = createClient(URL, SERVICE_KEY, {
  auth: { persistSession: false, autoRefreshToken: false },
});

/** Una RPC que devuelve `{ok, …}`; un error de red o de SQL se vuelve `{ok:false}`. */
export async function rpcJson<T extends { ok: true }>(
  fn: string,
  params: Json
): Promise<T | Failure> {
  const { data, error } = await admin.rpc(fn, params);
  if (error)
    return { ok: false, error: "server_error", message: `${fn}: ${error.message}` };
  const r = data as T | Failure | null;
  if (!r || typeof r !== "object")
    return { ok: false, error: "server_error", message: `${fn}: sin respuesta.` };
  return r;
}

/**
 * Un cliente con el JWT de quien llama (la base decide sus permisos), o null
 * si la petición no trae sesión. B8.6: `ai-media` pide la imagen con él.
 */
export function callerClient(req: Request): SupabaseClient | null {
  const auth = req.headers.get("Authorization") ?? "";
  if (!auth.startsWith("Bearer ")) return null;
  return createClient(URL, ANON_KEY, {
    global: { headers: { Authorization: auth } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
}

/** ¿Quién llama? El despertador (token de Vault) o el dueño con su sesión. */
export async function authorize(req: Request): Promise<Response | null> {
  const token = req.headers.get("x-dispatch-token");
  if (token) {
    const ok = await admin.rpc("jobs_token_ok", { p_token: token });
    return ok.data === true ? null : fail("forbidden", "Token no válido.", 401);
  }
  const asCaller = callerClient(req);
  if (!asCaller) return fail("forbidden", "Inicia sesión.", 401);
  const { data } = await asCaller.rpc("is_admin");
  return data === true ? null : fail("forbidden", "Solo el dueño.", 403);
}

/** La clave de un proveedor (Vault, regla S14), o null si no está cargada. */
async function integrationKey(provider: "anthropic" | "google"): Promise<string | null> {
  const found = await admin.rpc("integration_for", { p_provider: provider });
  return (found.data as { value?: string } | null)?.value ?? null;
}

/** La clave de Claude (Configuración → IA desde B8.5), o null si no está cargada. */
export const anthropicKey = () => integrationKey("anthropic");
/** B8.6: la clave de Google, para las imágenes (y el video desde B8.7). */
export const googleKey = () => integrationKey("google");

export const NO_KEY_NOTE =
  "Falta la clave de la IA: el dueño la carga en Configuración → IA.";
export const NO_GOOGLE_KEY_NOTE =
  "Falta la clave de Google: el dueño la carga en Configuración → IA.";
