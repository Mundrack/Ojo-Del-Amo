// Edge Function `push-order` (6.9, docs/02 «Los avisos con el teléfono
// bloqueado»): avisa a los teléfonos suscritos cada cambio de su pedido,
// cifrado (RFC 8291) y firmado (VAPID, RFC 8292) sin dependencias
// (`_shared/webpush.ts`), y prepara las claves VAPID a pedido del dueño.
//   · notify {order_id, status, previous_status, payment_status,
//     previous_payment_status}: la despierta el disparador orders_push_notify
//     (jobs_post, con el token de Vault) o service_role. Decide el evento
//     (`_shared/push-events.ts`, la regla del sonido del seguimiento), lee
//     las suscripciones (push_targets), manda y anota cómo le fue
//     (push_result); tras «entregado» o «cancelado» terminan.
//   · setup: el dueño (su sesión) pide las claves; si no existen se generan
//     aquí y se guardan con push_store_keys (la privada, en Vault): nunca
//     salen del servidor.
// Construida apagada: sin el interruptor de Configuración → Avisos,
// push_targets no devuelve a quién mandar.
import { createClient } from "jsr:@supabase/supabase-js@2.117.3";
import { CORS_HEADERS, preflight } from "../_shared/cors.ts";
import {
  FINAL_PUSH_EVENTS,
  pushEventFor,
  pushPayload,
  type OrderChange,
} from "../_shared/push-events.ts";
import { generateVapidKeys, sendPush, type PushTarget } from "../_shared/webpush.ts";

const URL = Deno.env.get("SUPABASE_URL") ?? "";
const ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
/** Un aviso que no llega en una hora ya no sirve: el pedido siguió su camino. */
const TTL_SECONDS = 3600;
const HTTP_OK = 200;
const HTTP_MULTIPLE = 300;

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
const fail = (error: string, message: string, status = HTTP_OK) =>
  reply({ ok: false, error, message }, status);

/**
 * El despertador de la base (el token de Vault) o una sesión de
 * service_role (las pruebas); nadie más. Lo de service_role lo decide la
 * base: solo ese rol ejecuta push_targets.
 */
async function internalCaller(req: Request): Promise<boolean> {
  const token = req.headers.get("x-dispatch-token");
  if (token) {
    const ok = await admin.rpc("jobs_token_ok", { p_token: token });
    return ok.data === true;
  }
  const auth = req.headers.get("Authorization") ?? "";
  if (!auth.startsWith("Bearer ")) return false;
  const asCaller = createClient(URL, ANON_KEY, {
    global: { headers: { Authorization: auth } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { error } = await asCaller.rpc("push_targets", { p: {} });
  return !error;
}

interface Subscription extends PushTarget {
  id: string;
  texts: Record<string, unknown>;
}

interface Targets {
  ok: boolean;
  enabled?: boolean;
  title?: string | null;
  subject?: string | null;
  public_key?: string | null;
  private_key?: string | null;
  subscriptions?: Subscription[];
}

const text = (value: unknown) => (typeof value === "string" ? value : null);

async function notify(body: Record<string, unknown>): Promise<Response> {
  const change: OrderChange = {
    order_id: text(body.order_id) ?? "",
    status: text(body.status) ?? "",
    previous_status: text(body.previous_status),
    payment_status: text(body.payment_status),
    previous_payment_status: text(body.previous_payment_status),
  };
  const event = pushEventFor(change);
  if (!event) return reply({ ok: true, sent: 0, skipped: "sin_evento" });
  const { data, error } = await admin.rpc("push_targets", {
    p: { order_id: change.order_id },
  });
  if (error) throw new Error(`push_targets: ${error.message}`);
  const targets = (data ?? { ok: false }) as Targets;
  if (!targets.ok) return reply(targets as unknown as Record<string, unknown>);
  if (!targets.enabled || !targets.public_key || !targets.private_key || !targets.subject)
    return reply({ ok: true, sent: 0, skipped: "apagado" });
  const keys = { publicKey: targets.public_key, privateKey: targets.private_key };
  const results: { id: string; status: number }[] = [];
  for (const sub of targets.subscriptions ?? []) {
    const payload = pushPayload(change.order_id, event, targets.title ?? "", sub.texts);
    if (!payload) continue;
    let status = 0;
    try {
      status = await sendPush(sub, payload, keys, {
        subject: targets.subject,
        ttlSeconds: TTL_SECONDS,
      });
    } catch (e) {
      // Sin red o una suscripción rota: cuenta como una falla más.
      console.error("push-order", e instanceof Error ? e.message : String(e));
    }
    results.push({ id: sub.id, status });
  }
  const final = FINAL_PUSH_EVENTS.includes(event);
  const saved = await admin.rpc("push_result", {
    p: { order_id: change.order_id, final, results },
  });
  if (saved.error) throw new Error(`push_result: ${saved.error.message}`);
  const sent = results.filter(
    (r) => r.status >= HTTP_OK && r.status < HTTP_MULTIPLE
  ).length;
  return reply({ ok: true, event, sent, tried: results.length, final });
}

async function setup(req: Request): Promise<Response> {
  const auth = req.headers.get("Authorization") ?? "";
  if (!auth.startsWith("Bearer ")) return fail("forbidden", "Inicia sesión.", 401);
  const asCaller = createClient(URL, ANON_KEY, {
    global: { headers: { Authorization: auth } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  // Solo el dueño: la base lo decide con su sesión.
  const { data } = await asCaller.rpc("get_push_status");
  const status = (data ?? {}) as { ok?: boolean; keys?: boolean };
  if (status.ok !== true) return reply(status as Record<string, unknown>);
  if (status.keys) return reply({ ok: true, created: false });
  const keys = await generateVapidKeys();
  const stored = await admin.rpc("push_store_keys", {
    p: { public_key: keys.publicKey, private_key: keys.privateKey },
  });
  if (stored.error) throw new Error(`push_store_keys: ${stored.error.message}`);
  return reply((stored.data ?? { ok: false }) as Record<string, unknown>);
}

Deno.serve(async (req) => {
  const early = preflight(req);
  if (early) return early;
  if (req.method !== "POST") return fail("invalid_input", "Usa POST.", 405);
  let body: Record<string, unknown>;
  try {
    body = (await req.json()) as Record<string, unknown>;
  } catch {
    return fail("invalid_input", "La petición no es válida.");
  }
  try {
    if (body.action === "setup") return await setup(req);
    if (body.action === "notify") {
      if (!(await internalCaller(req))) return fail("forbidden", "Token no válido.", 401);
      return await notify(body);
    }
    return fail("invalid_input", "Acción no válida.");
  } catch (e) {
    console.error("push-order", e instanceof Error ? e.message : String(e));
    return fail("server_error", "No se pudo completar el aviso.");
  }
});
