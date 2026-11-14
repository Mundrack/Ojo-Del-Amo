// Edge Function `ai-media` (B8.6 del plan de cierre; docs/16 §8 y §14): las
// imágenes con IA de una propuesta. El dueño pide una para una escena del
// guion desde Marketing → Contenido, con su sesión: la base decide si se
// puede (`ai_request_media`: propuesta elegida, plato con foto, escena con
// prompt, hasta 3 activas) y esta función toma el pedido una sola vez
// (`ai_media_context`), reserva su peor caso en el tope semanal de las
// imágenes (`ai_reserve` con `provider: "google"`), baja la foto del plato
// del bucket de la carta (nunca una URL de afuera), llama a Google, revisa
// por sus primeros bytes que lo que volvió sea una imagen, la sube al bucket
// privado `marketing-media` y cierra el pedido y la reserva con lo que
// costó. A Google solo salen la foto del plato y el prompt (con las reglas
// fijas). La clave sale de Configuración → IA (Vault, regla S14): sin clave,
// en la pila local responde el simulado (una imagen fija) y en producción el
// pedido queda «fallido» con el motivo. `process_queue` pasa a «fallido» lo
// que quedó colgado más de 15 minutos (el despertador la usa desde B8.7).
import { preflight } from "../_shared/cors.ts";
import { detectMime } from "../_shared/files.ts";
import { MENU_IMAGES_BUCKET, storagePathFromUrl } from "../_shared/menu-images.ts";
import {
  base64ToBytes,
  bytesToBase64,
  dishPhotoMime,
  GEMINI_IMAGE_MODEL,
  GEMINI_INTERACTIONS_URL,
  httpFailureNote,
  IMAGE_STEP,
  imageCostUsd,
  imageExtension,
  imageRequest,
  imageWorstCaseUsd,
  MAX_MEDIA_BYTES,
  parseImageReply,
  SIMULATED_MODEL,
  simulatedImageReply,
  type DishPhoto,
  type ImageSize,
  type ImageUsage,
} from "../_shared/ai/gemini.ts";
import {
  admin,
  authorize,
  callerClient,
  fail,
  googleKey,
  LOCAL,
  NO_GOOGLE_KEY_NOTE,
  reply,
  rpcJson,
  type Json,
} from "../_shared/edge-admin.ts";

const MEDIA_BUCKET = "marketing-media";
/**
 * Cuánto se espera a Google: dentro de los 150 s del worker, con margen para
 * bajar la foto, subir la imagen y anotar el gasto.
 */
const GOOGLE_TIMEOUT_MS = 100_000;
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const FAILED_NOTE = "La imagen no se pudo generar.";

/** Lo que devuelve `ai_media_context` al tomar un pedido. */
interface MediaContext {
  ok: true;
  id: string;
  proposal_id: string;
  tenant_id: string;
  scene_index: number;
  prompt: string;
  dish_photo_url: string | null;
  image_size: ImageSize;
  week_start: string;
}

/** Lo que pasó con la llamada: la imagen (sus bytes y su tipo real) o el motivo, y lo que costó. */
interface Outcome {
  note: string | null;
  cost: number;
  usage: ImageUsage | null;
  image: { mime: string; bytes: Uint8Array } | null;
}

/** Lee la respuesta de Google; sin el uso, lo que costó es el peor caso (ante la duda, se cobra). */
function readReply(raw: unknown, worst: number): Outcome {
  const parsed = parseImageReply(raw);
  const cost = parsed.usage ? imageCostUsd(parsed.usage) : worst;
  if (!parsed.ok) return { note: parsed.note, cost, usage: parsed.usage, image: null };
  const bytes = base64ToBytes(parsed.data);
  // El tipo real por los primeros bytes, no por lo que dice la respuesta.
  const mime = bytes ? detectMime(bytes) : null;
  if (!bytes || !mime || !imageExtension(mime) || bytes.length > MAX_MEDIA_BYTES)
    return {
      note: "Lo que devolvió Google no es una imagen que se pueda guardar.",
      cost,
      usage: parsed.usage,
      image: null,
    };
  return { note: null, cost, usage: parsed.usage, image: { mime, bytes } };
}

/** Llama a Google (o al simulado) y lee la respuesta; nunca lanza. */
async function callGoogle(
  key: string | null,
  ctx: MediaContext,
  photo: DishPhoto,
  worst: number
): Promise<Outcome> {
  if (!key) return readReply(simulatedImageReply(ctx.image_size), worst);
  let res: Response;
  try {
    res = await fetch(GEMINI_INTERACTIONS_URL, {
      method: "POST",
      headers: { "Content-Type": "application/json", "x-goog-api-key": key },
      body: JSON.stringify(imageRequest(ctx.prompt, photo, ctx.image_size)),
      signal: AbortSignal.timeout(GOOGLE_TIMEOUT_MS),
    });
  } catch (err) {
    // Sin respuesta no se sabe si Google la cobró: se anota el peor caso.
    const late = (err as Error).name === "TimeoutError";
    return {
      note: late
        ? "Google no respondió a tiempo: se anotó el peor caso."
        : "No se pudo hablar con Google: se anotó el peor caso.",
      cost: worst,
      usage: null,
      image: null,
    };
  }
  // Google no cobra lo que no responde con 200.
  if (!res.ok)
    return { note: httpFailureNote(res.status), cost: 0, usage: null, image: null };
  return readReply(await res.json().catch(() => null), worst);
}

/** Cierra el pedido en la base; si no se puede, lo cierra ai_media_fail_stale a los 15 minutos. */
async function finish(id: string, p: Json) {
  const closed = await rpcJson<{ ok: true }>("ai_media_finish", { p: { id, ...p } });
  if (!closed.ok)
    console.error(JSON.stringify({ "ai-media": "finish", id, error: closed.message }));
}

/** Genera la imagen de un pedido ya tomado y lo cierra, con el gasto anotado. */
async function generate(ctx: MediaContext): Promise<Json> {
  const failed = async (note: string, extra: Json = {}) => {
    await finish(ctx.id, { ok: false, cost_usd: 0, note, ...extra });
    return { ok: false, error: "media_failed", message: note, id: ctx.id };
  };
  const key = await googleKey();
  if (!key && !LOCAL) return failed(NO_GOOGLE_KEY_NOTE);
  const path = storagePathFromUrl(ctx.dish_photo_url);
  const photoMime = path ? dishPhotoMime(path) : null;
  if (!path || !photoMime)
    return failed(
      "La foto del plato no está en la carta del sistema: súbela desde la Carta y vuelve a pedirla."
    );
  const download = await admin.storage.from(MENU_IMAGES_BUCKET).download(path);
  if (download.error || !download.data)
    return failed("No se pudo leer la foto del plato.");
  const photo = {
    mime: photoMime,
    base64: bytesToBase64(new Uint8Array(await download.data.arrayBuffer())),
  };

  // El peor caso se reserva en el tope semanal de las imágenes (B8.5); un
  // freno queda en ai_runs con su motivo, para «Últimos frenos».
  const worst = imageWorstCaseUsd(ctx.image_size);
  const model = key ? GEMINI_IMAGE_MODEL : SIMULATED_MODEL;
  const run = { week_start: ctx.week_start, step: IMAGE_STEP, model, provider: "google" };
  const hold = await rpcJson<{ ok: true; id: string }>("ai_reserve", {
    p: { ...run, usd: worst },
  });
  if (!hold.ok) {
    if (hold.error === "tope")
      await admin.rpc("ai_log_run", {
        p: {
          ...run,
          input_tokens: 0,
          output_tokens: 0,
          cost_usd: 0,
          status: "tope",
          note: hold.message,
        },
      });
    return failed(hold.message);
  }
  const started = Date.now();
  const outcome = await callGoogle(key, ctx, photo, worst);
  let note = outcome.note;
  let stored: string | null = null;
  if (outcome.image) {
    const target = `${ctx.tenant_id}/${ctx.proposal_id}/${ctx.id}.${imageExtension(outcome.image.mime)}`;
    const up = await admin.storage
      .from(MEDIA_BUCKET)
      .upload(target, outcome.image.bytes, {
        contentType: outcome.image.mime,
        upsert: false,
      });
    if (up.error) note = "La imagen salió pero no se pudo guardar: pídela otra vez.";
    else stored = target;
  }
  // La reserva pasa a ser la corrida, con lo que de verdad costó. Si no se
  // puede anotar, la reserva sigue a su peor caso: nunca por debajo.
  const logged = await rpcJson<{ ok: true }>("ai_log_run", {
    p: {
      ...run,
      input_tokens: outcome.usage?.inputTokens ?? 0,
      output_tokens:
        (outcome.usage?.outputTokens ?? 0) + (outcome.usage?.thoughtTokens ?? 0),
      cost_usd: outcome.cost,
      status: stored ? "ok" : "fallido",
      duration_ms: Date.now() - started,
      reservation_id: hold.id,
      note: stored ? null : note,
    },
  });
  if (!logged.ok)
    console.error(
      JSON.stringify({ "ai-media": "log_run", id: ctx.id, error: logged.message })
    );
  const closing = { cost_usd: outcome.cost, model, run_id: hold.id };
  if (!stored || !outcome.image) return failed(note ?? FAILED_NOTE, closing);
  await finish(ctx.id, {
    ok: true,
    storage_path: stored,
    mime: outcome.image.mime,
    bytes: outcome.image.bytes.length,
    ...closing,
  });
  return {
    ok: true,
    id: ctx.id,
    status: "listo",
    mode: key ? "real" : "simulado",
    cost_usd: outcome.cost,
  };
}

/** Una imagen para una escena: la pide el dueño con su sesión; la base decide si cabe. */
async function generateAction(req: Request, body: Record<string, unknown>) {
  // El token del despertador es para la cola, no para gastar en imágenes.
  if (req.headers.get("x-dispatch-token"))
    return fail("forbidden", "Las imágenes las pide el dueño con su sesión.", 403);
  const asCaller = callerClient(req);
  if (!asCaller) return fail("forbidden", "Inicia sesión.", 401);
  const proposalId = typeof body.proposal_id === "string" ? body.proposal_id : "";
  const scene = body.scene_index;
  if (!UUID_RE.test(proposalId) || typeof scene !== "number" || !Number.isInteger(scene))
    return fail("invalid_input", "Datos del pedido no válidos.", 400);
  // Lo colgado deja su lugar en el cupo antes de mirar si cabe otra.
  await admin.rpc("ai_media_fail_stale");
  const asked = await asCaller.rpc("ai_request_media", {
    p_proposal_id: proposalId,
    p_kind: "imagen",
    p_scene_index: scene,
  });
  if (asked.error)
    return fail("server_error", `ai_request_media: ${asked.error.message}`);
  const request = (asked.data ?? {}) as Json;
  if (request.ok !== true || typeof request.id !== "string") return reply(request);
  const ctx = await rpcJson<MediaContext>("ai_media_context", { p_id: request.id });
  if (!ctx.ok) return reply(ctx);
  return reply(await generate(ctx));
}

/** Lo colgado más de 15 minutos pasa a «fallido» (desde B8.7 también mira los videos). */
async function queueAction() {
  const { data, error } = await admin.rpc("ai_media_fail_stale");
  if (error) return fail("server_error", `ai_media_fail_stale: ${error.message}`);
  return reply({ ok: true, failed: Number(data ?? 0) });
}

Deno.serve(async (req) => {
  // El dueño la llama desde el navegador: primero el preflight de CORS.
  const pre = preflight(req);
  if (pre) return pre;
  if (req.method !== "POST") return fail("invalid_input", "Usa POST.", 405);
  const denied = await authorize(req);
  if (denied) return denied;
  let body: { action?: unknown } | null;
  try {
    body = await req.json();
  } catch {
    return fail("invalid_input", "La petición no es válida.", 400);
  }
  if (!body || typeof body !== "object")
    return fail("invalid_input", "La petición no es válida.", 400);
  if (body.action === "generate")
    return generateAction(req, body as Record<string, unknown>);
  if (body.action === "process_queue") return queueAction();
  return fail("invalid_input", "Acción no válida.", 400);
});
