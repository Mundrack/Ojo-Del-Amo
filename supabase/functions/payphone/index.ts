// Edge Function `payphone` (3b, docs/39 §10): el pago con tarjeta en línea.
// La llama el navegador del cliente (sin sesión: el pedido se prueba con su
// client_ref) y habla con PayPhone con el token guardado en Vault
// (Configuración → Integraciones). En la base escribe solo con sus funciones
// (service_role):
//   · prepare {order_id, client_ref, lang}: online_payment_prepare → Prepare
//     → la URL del formulario de PayPhone para pagar con tarjeta;
//   · confirm {id, client_tx_id}: Confirm → online_payment_confirm; si el
//     monto no cuadra o el pedido ya no se podía cobrar, lo anula (Reverse)
//     y lo anota (online_payment_voided);
//   · reverse {request_id} (3b.3): con la sesión de quien acaba de autorizar
//     la devolución, online_payment_reverse_info → Reverse (el total y el
//     mismo día) → online_payment_voided; si no se puede, dice que se
//     devuelva por transferencia;
//   · reverse_pending (F-140): el despertador de la base (x-dispatch-token,
//     tarea payphone-reverse) anula las devoluciones de hoy que la pantalla
//     de quien autorizó no alcanzó a anular (online_payments_reverse_due).
// A PayPhone solo van el monto y un número opaco, nunca el nombre ni la
// cédula. Construida apagada: sin las claves y el interruptor de
// Configuración → Pagos, prepare responde module_disabled.
import { createClient } from "jsr:@supabase/supabase-js@2.117.3";
import { CORS_HEADERS, preflight } from "../_shared/cors.ts";
import {
  allowedReturnOrigin,
  callerIp,
  payphoneApi,
  payphonePost,
  prepareAmounts,
  siteOrigins,
  type PreparedAmounts,
} from "../_shared/payphone.ts";

const URL = Deno.env.get("SUPABASE_URL") ?? "";
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
/** En la pila local (y la CI) la puerta es `kong`: PayPhone es el simulado. */
const LOCAL = (() => {
  try {
    return new globalThis.URL(URL).hostname === "kong";
  } catch {
    return false;
  }
})();
const API = payphoneApi(LOCAL, URL);
const HTTP_OK = 200;
const CLIENT_TX = /^[a-z0-9-]{8,50}$/;
/** El sitio publicado (el mismo de `BRAND.publishedUrl`, lib/brand.ts). */
const PUBLISHED_ORIGIN = "https://ojo-del-amo.vercel.app";
/** F-185: a qué sitios vuelve el pago; con dominio propio, SITE_ORIGINS. */
const SITES = siteOrigins(Deno.env.get("SITE_ORIGINS"), PUBLISHED_ORIGIN);
/** F-185: cada confirmación gasta el token de la tienda: 30 por IP cada 10 minutos. */
const CONFIRM_LIMIT = 30;
const CONFIRM_WINDOW_S = 600;
const DISABLED =
  "El pago con tarjeta en línea no está disponible ahora. Llama al local para pagar de otra forma.";
/** 3b.3: lo que lee el dueño si la anulación no se pudo confirmar. */
const REVERSE_UNKNOWN =
  "No pudimos confirmar la anulación en PayPhone: revisa en su consola si se anuló y, si no, devuelve el dinero por transferencia.";

const admin = createClient(URL, SERVICE_KEY, {
  auth: { persistSession: false, autoRefreshToken: false },
});

const reply = (body: Record<string, unknown>, status = HTTP_OK) =>
  new Response(JSON.stringify(body), {
    status,
    headers: {
      ...CORS_HEADERS,
      "Content-Type": "application/json",
      "Cache-Control": "no-store",
    },
  });
const fail = (error: string, message: string) => reply({ ok: false, error, message });

/** Una función de la base (solo service_role); su `{ok, error, message}` va tal cual. */
async function rpc(
  name: string,
  p: Record<string, unknown>
): Promise<Record<string, unknown>> {
  const { data, error } = await admin.rpc(name, { p });
  if (error) throw new Error(`${name}: ${error.message}`);
  return (data ?? {}) as Record<string, unknown>;
}

/** El token y la tienda que el dueño guardó en Integraciones. */
async function credentials(): Promise<{ token: string; storeId: string } | null> {
  const { data } = await admin.rpc("integration_for", { p_provider: "payphone" });
  const stored = data as { value?: string; config?: { store_id?: string } } | null;
  return stored?.value && stored.config?.store_id
    ? { token: stored.value, storeId: stored.config.store_id }
    : null;
}

/** El sitio que pide el pago (para volver a él): uno de los permitidos, o el local de la pila. */
function siteOrigin(req: Request): string | null {
  return allowedReturnOrigin(req.headers.get("origin"), SITES, LOCAL);
}

async function prepare(req: Request, body: Record<string, unknown>): Promise<Response> {
  const site = siteOrigin(req);
  if (!site) return fail("invalid_input", "No se pudo saber a qué página volver.");
  const creds = await credentials();
  if (!creds) return fail("module_disabled", DISABLED);
  const prep = await rpc("online_payment_prepare", {
    order_id: body.order_id,
    client_ref: body.client_ref,
  });
  if (prep.ok !== true) return reply(prep);
  const res = await payphonePost(API, "/api/button/Prepare", creds.token, {
    ...prepareAmounts(prep as unknown as PreparedAmounts),
    currency: "USD",
    clientTransactionId: prep.client_tx_id,
    storeId: creds.storeId,
    reference: prep.reference,
    responseUrl: `${site}/pago/payphone`,
    cancellationUrl: `${site}/pedido/${prep.order_id}`,
    lang: body.lang === "en" ? "en" : "es",
    timeZone: -5,
  });
  const url = (res.json as { payWithCard?: unknown } | null)?.payWithCard;
  if (res.status !== HTTP_OK || typeof url !== "string")
    return fail(
      "provider_error",
      "PayPhone no respondió. Intenta otra vez en un momento."
    );
  return reply({ ok: true, url });
}

async function confirm(req: Request, body: Record<string, unknown>): Promise<Response> {
  const id = Number(body.id);
  const tx = typeof body.client_tx_id === "string" ? body.client_tx_id : "";
  if (!Number.isSafeInteger(id) || id <= 0 || !CLIENT_TX.test(tx))
    return fail("invalid_input", "Faltan los datos del pago.");
  // F-185: nadie inicia sesión para confirmar: tope por IP (rate_limit_hit).
  const limited = await admin.rpc("rate_limit_hit", {
    p_scope: "payphone_confirm_ip",
    p_key: callerIp(req.headers),
    p_limit: CONFIRM_LIMIT,
    p_window_seconds: CONFIRM_WINDOW_S,
  });
  if (limited.data === true)
    return fail("rate_limited", "Demasiados intentos seguidos. Espera unos minutos.");
  const creds = await credentials();
  if (!creds) return fail("module_disabled", DISABLED);
  const res = await payphonePost(API, "/api/button/V2/Confirm", creds.token, {
    id,
    clientTxId: tx,
  });
  const j = (res.json && typeof res.json === "object" ? res.json : {}) as Record<
    string,
    unknown
  >;
  // La transacción tiene que ser de este intento (el número opaco que mandamos).
  if (res.status !== HTTP_OK || j.clientTransactionId !== tx)
    return fail(
      "provider_error",
      "No pudimos confirmar el pago con PayPhone. Revisa tu pedido en un momento."
    );
  const out = await rpc("online_payment_confirm", {
    client_tx_id: tx,
    status_code: j.statusCode,
    amount: j.amount,
    currency: j.currency,
    transaction_id: j.transactionId,
    authorization_code: j.authorizationCode,
    card_brand: j.cardBrand,
    card_type: j.cardType,
    last_digits: j.lastDigits,
    message: j.message,
  });
  if (out.needs_reverse === true) {
    const rev = await payphonePost(API, "/api/Reverse", creds.token, {
      id: j.transactionId,
    });
    await rpc("online_payment_voided", {
      client_tx_id: tx,
      ok: rev.json === true,
      message:
        typeof rev.json === "object"
          ? (rev.json as { message?: unknown })?.message
          : null,
    });
  }
  return reply(out);
}

/** F-140: solo el despertador de la base (su token de Vault) pide anular lo pendiente. */
async function fromDispatcher(req: Request): Promise<boolean> {
  const token = req.headers.get("x-dispatch-token");
  if (!token) return false;
  const ok = await admin.rpc("jobs_token_ok", { p_token: token });
  return ok.data === true;
}

/** Cuántas anulaciones pendientes se intentan en cada despertar. */
const REVERSE_BATCH = 20;

/**
 * F-140: las anulaciones que quedaron debidas al autorizar una devolución
 * (el total, el mismo día). Cada intento queda anotado: el bueno saca el
 * cobro de la cola y el fallido suma un intento (la base deja de
 * reintentarlo a los 12 o al cambiar el día, y la tarjeta lo avisa).
 */
async function reversePending(req: Request): Promise<Response> {
  if (!(await fromDispatcher(req))) return fail("forbidden", "Token no válido.");
  const creds = await credentials();
  if (!creds) return reply({ ok: true, due: 0, done: 0 });
  const { data, error } = await admin.rpc("online_payments_reverse_due", {
    p_limit: REVERSE_BATCH,
  });
  if (error) throw new Error(`online_payments_reverse_due: ${error.message}`);
  const due = (Array.isArray(data) ? data : []) as {
    client_tx_id: string;
    provider_tx_id: number;
  }[];
  let done = 0;
  for (const d of due) {
    const rev = await payphonePost(API, "/api/Reverse", creds.token, {
      id: d.provider_tx_id,
    });
    const ok = rev.json === true;
    await rpc("online_payment_voided", {
      client_tx_id: d.client_tx_id,
      ok,
      message:
        typeof rev.json === "object"
          ? (rev.json as { message?: unknown })?.message
          : null,
    });
    if (ok) done += 1;
  }
  return reply({ ok: true, due: due.length, done });
}

async function reverse(req: Request, body: Record<string, unknown>): Promise<Response> {
  const auth = req.headers.get("Authorization") ?? "";
  if (!auth.startsWith("Bearer ")) return fail("forbidden", "Inicia sesión.");
  // La base decide con la sesión de quien llama: solo quien autorizó esa devolución.
  const asCaller = createClient(URL, ANON_KEY, {
    global: { headers: { Authorization: auth } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data, error } = await asCaller.rpc("online_payment_reverse_info", {
    p: { request_id: body.request_id },
  });
  if (error) throw new Error(`online_payment_reverse_info: ${error.message}`);
  const info = (data ?? {}) as Record<string, unknown>;
  if (info.ok !== true) return reply(info);
  const creds = await credentials();
  if (!creds)
    return fail(
      "module_disabled",
      "Faltan las claves de PayPhone (Configuración → Integraciones): devuelve el dinero por transferencia."
    );
  const rev = await payphonePost(API, "/api/Reverse", creds.token, {
    id: info.provider_tx_id,
  });
  const reversed = rev.json === true;
  await rpc("online_payment_voided", {
    client_tx_id: info.client_tx_id,
    ok: reversed,
    message:
      typeof rev.json === "object" ? (rev.json as { message?: unknown })?.message : null,
  });
  return reversed
    ? reply({
        ok: true,
        reversed: true,
        message: "Cobro anulado en PayPhone: el dinero vuelve a la tarjeta del cliente.",
      })
    : fail(
        "provider_error",
        "PayPhone no anuló el cobro: devuelve el dinero por transferencia."
      );
}

Deno.serve(async (req) => {
  const early = preflight(req);
  if (early) return early;
  if (req.method !== "POST") return fail("invalid_input", "Usa POST.");
  let body: Record<string, unknown>;
  try {
    body = (await req.json()) as Record<string, unknown>;
  } catch {
    return fail("invalid_input", "La petición no es válida.");
  }
  try {
    if (body.action === "prepare") return await prepare(req, body);
    if (body.action === "confirm") return await confirm(req, body);
    if (body.action === "reverse") return await reverse(req, body);
    if (body.action === "reverse_pending") return await reversePending(req);
    return fail("invalid_input", "Acción no válida.");
  } catch (e) {
    console.error("payphone", e instanceof Error ? e.message : String(e));
    return fail(
      "server_error",
      body.action === "reverse"
        ? REVERSE_UNKNOWN
        : "No se pudo completar el pago. Intenta otra vez en un momento."
    );
  }
});
