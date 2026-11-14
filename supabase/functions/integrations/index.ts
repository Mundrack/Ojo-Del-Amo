// Edge Function `integrations` (Configuración → Integraciones): guarda la
// clave de un servicio externo y prueba la conexión al instante. Igual que
// `sri-certificate` (regla S14), la clave secreta de Supabase solo vive aquí:
//   1. is_admin con el JWT de quien llama (solo el dueño);
//   2. integration_input_error valida el formato;
//   3. se prueba la conexión con el proveedor; si la rechaza, no se guarda;
//   4. store_integration_secret (solo service_role) la guarda en Vault.
// Acciones: save {provider, value, config} y check {provider}. Desde H24
// también youtube (clave de API) y meta (token + ID de Instagram de negocio);
// desde B8.5, google (la clave de Gemini, para las imágenes y el video).
// La clave nunca se devuelve ni se registra en ningún log.
import { createClient } from "jsr:@supabase/supabase-js@2.117.3";
import {
  checkAnthropic,
  checkGoogleAi,
  checkMeta,
  checkPayphone,
  checkResend,
  checkSmtp,
  checkYoutube,
  type CheckResult,
} from "./check.ts";
import { smtpTransport } from "../_shared/smtp.ts";
import { payphoneApi } from "../_shared/payphone.ts";

const URL = Deno.env.get("SUPABASE_URL") ?? "";
const ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
/** En la pila local (y la CI) la puerta es `kong`: el SMTP es Mailpit. */
const LOCAL = (() => {
  try {
    return new globalThis.URL(URL).hostname === "kong";
  } catch {
    return false;
  }
})();
const PROVIDERS = ["anthropic", "email", "youtube", "meta", "payphone", "google"];

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const reply = (body: Record<string, unknown>, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, "Content-Type": "application/json", "Cache-Control": "no-store" },
  });
const fail = (error: string, message: string, status = 200) =>
  reply({ ok: false, error, message }, status);

const admin = createClient(URL, SERVICE_KEY, {
  auth: { persistSession: false, autoRefreshToken: false },
});

interface EmailConfig {
  mode?: string;
  sender?: string;
  host?: string;
  port?: number | string;
  /** H24, meta: la cuenta de Instagram de negocio. */
  ig_user_id?: string;
}

/** Prueba la conexión de una clave con su proveedor. */
function test(
  provider: string,
  value: string,
  config: EmailConfig
): Promise<CheckResult> {
  if (provider === "anthropic") return checkAnthropic(value, fetch);
  if (provider === "youtube") return checkYoutube(value, fetch);
  if (provider === "google") return checkGoogleAi(value, fetch);
  if (provider === "meta")
    return checkMeta(value, String(config.ig_user_id ?? ""), fetch);
  // 3b: el token de PayPhone (en la pila local, contra el simulado).
  if (provider === "payphone")
    return checkPayphone(value, payphoneApi(LOCAL, URL), fetch);
  if (config.mode === "resend") return checkResend(value, config.sender ?? "", fetch);
  const smtp = smtpTransport(
    { host: config.host ?? "", port: Number(config.port), sender: config.sender ?? "" },
    value,
    LOCAL
  );
  return checkSmtp(() => smtp.verify(), config.host ?? "");
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return fail("invalid_input", "Usa POST.", 405);
  const auth = req.headers.get("Authorization") ?? "";
  if (!auth.startsWith("Bearer ")) return fail("forbidden", "Inicia sesión.", 401);
  const asCaller = createClient(URL, ANON_KEY, {
    global: { headers: { Authorization: auth } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const isAdmin = await asCaller.rpc("is_admin");
  if (isAdmin.data !== true)
    return fail("forbidden", "Solo el dueño configura las integraciones.", 403);

  let body: { action?: unknown; provider?: unknown; value?: unknown; config?: unknown };
  try {
    body = await req.json();
  } catch {
    return fail("invalid_input", "La petición no es válida.", 400);
  }
  const provider = typeof body.provider === "string" ? body.provider : "";
  if (!PROVIDERS.includes(provider))
    return fail("invalid_input", "Integración no válida.");

  if (body.action === "save") {
    const value = typeof body.value === "string" ? body.value.replace(/\s+/g, "") : "";
    const config = (
      body.config && typeof body.config === "object" ? body.config : {}
    ) as EmailConfig;
    const invalid = await admin.rpc("integration_input_error", {
      p_provider: provider,
      p_value: value,
      p_config: config,
    });
    if (invalid.error) return fail("server_error", "No se pudo validar la clave.", 500);
    if (invalid.data) return fail("invalid_input", String(invalid.data));
    const check = await test(provider, value, config);
    if (check.rejected) return fail("rejected", check.note);
    const actor = (await asCaller.auth.getUser()).data.user?.id ?? null;
    const stored = await admin.rpc("store_integration_secret", {
      p_provider: provider,
      p_value: value,
      p_config: config,
      p_check: { ok: check.ok, note: check.note },
      p_actor: actor,
    });
    const result = stored.data as {
      ok?: boolean;
      error?: string;
      message?: string;
    } | null;
    if (!result?.ok) return reply(result ?? { ok: false, error: "server_error" });
    return reply({ ok: true, connected: check.ok, message: check.note });
  }

  if (body.action === "check") {
    const found = await admin.rpc("integration_for", { p_provider: provider });
    const stored = found.data as { value?: string; config?: EmailConfig } | null;
    if (!stored?.value) return fail("not_found", "Esa clave no está cargada.");
    const check = await test(provider, stored.value, stored.config ?? {});
    await admin.rpc("record_integration_check", {
      p_provider: provider,
      p_check: { ok: check.ok, note: check.note },
    });
    return reply({ ok: true, connected: check.ok, message: check.note });
  }

  return fail("invalid_input", "Acción no válida.", 400);
});
