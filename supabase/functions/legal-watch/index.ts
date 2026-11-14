// Edge Function `legal-watch` (G08): la única puerta del vigilante
// normativo a la base. El trabajo de GitHub Actions (scripts/vigilante.mjs)
// manda el token de Vault `legal_watch_token` en x-watch-token; con él solo
// puede leer las fuentes y guardar fotos, detecciones y copias de la
// evidencia (nunca aprobar un valor: eso pide el rol de plataforma con
// sesión). La consola, con la sesión del desarrollador, solo abre una copia
// por 60 s (desde el navegador: atiende CORS). La clave del servidor vive
// solo aquí (S14).
import { createClient } from "jsr:@supabase/supabase-js@2.117.3";
import { sha256Hex } from "../_shared/files.ts";
import {
  MAX_EVIDENCE_BYTES,
  evidencePath,
  matchesExtension,
  type EvidenceExt,
} from "./evidence.ts";

const URL = Deno.env.get("SUPABASE_URL") ?? "";
const ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const BUCKET = "legal-evidence";
/** Lo más grande que acepta una llamada (las detecciones van en tandas de 50). */
const MAX_BODY_BYTES = 256 * 1024;
/** Segundos que dura el enlace de una copia. */
const SIGNED_SECONDS = 60;
/** Cuántos días alrededor de hoy acepta «checks» (lo demás usa hoy). */
const CHECKS_DAYS = 1;
const DAY_MS = 86_400_000;
const ECUADOR_OFFSET_MS = 5 * 3_600_000;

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

/** El cuerpo con tope en bytes (sin leerlo entero si dice ser más grande). */
async function readBody(req: Request): Promise<string | null> {
  if (Number(req.headers.get("content-length") ?? 0) > MAX_BODY_BYTES) return null;
  const reader = req.body?.getReader();
  if (!reader) return "";
  const chunks: Uint8Array[] = [];
  let size = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    size += value.length;
    if (size > MAX_BODY_BYTES) {
      await reader.cancel();
      return null;
    }
    chunks.push(value);
  }
  const all = new Uint8Array(size);
  let at = 0;
  for (const c of chunks) {
    all.set(c, at);
    at += c.length;
  }
  return new TextDecoder().decode(all);
}

/** La fecha de «checks»: la que pide el vigilante si es de hoy ± 1 día (Ecuador); si no, hoy. */
function checksDay(raw: unknown): string | null {
  if (typeof raw !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(raw)) return null;
  const today = Date.now() - ECUADOR_OFFSET_MS;
  const asked = Date.parse(`${raw}T12:00:00Z`);
  return Math.abs(asked - today) <= (CHECKS_DAYS + 1) * DAY_MS ? raw : null;
}

const admin = createClient(URL, SERVICE_KEY, {
  auth: { persistSession: false, autoRefreshToken: false },
});

type Body = Record<string, unknown>;

/** Una RPC con la clave del servidor; responde lo que dice la base. */
async function rpc(name: string, args: Body) {
  const { data, error } = await admin.rpc(name, args);
  if (error)
    return reply(
      { ok: false, error: "rpc_failed", message: "La base no respondió." },
      502
    );
  return reply({
    ok: true,
    ...(typeof data === "object" && data !== null ? data : { data }),
  });
}

/** Prepara la subida de una copia (o dice que ya está). */
async function evidencePrepare(b: Body) {
  const size = Number(b.size);
  const path = evidencePath(
    String(b.source_id ?? ""),
    String(b.sha256 ?? ""),
    String(b.ext ?? "")
  );
  if (!path || !Number.isInteger(size) || size <= 0 || size > MAX_EVIDENCE_BYTES)
    return reply(
      {
        ok: false,
        error: "invalid_input",
        message: "La copia no es válida o pasa del tope.",
      },
      400
    );
  // Solo la copia de un documento que ya dio una foto o una detección.
  const { data: expected, error: expectedError } = await admin.rpc(
    "legal_watch_evidence_expected",
    { p_sha: String(b.sha256 ?? "") }
  );
  if (expectedError)
    return reply(
      { ok: false, error: "rpc_failed", message: "La base no respondió." },
      502
    );
  if (expected !== true)
    return reply(
      {
        ok: false,
        error: "invalid_input",
        message: "Esa copia no respalda ninguna foto ni detección.",
      },
      400
    );
  const [folder, file] = path.split("/");
  const { data: found } = await admin.storage
    .from(BUCKET)
    .list(folder, { search: file, limit: 1 });
  if (found?.some((f) => f.name === file)) return reply({ ok: true, exists: true, path });
  const { data, error } = await admin.storage.from(BUCKET).createSignedUploadUrl(path);
  if (error || !data)
    return reply(
      { ok: false, error: "storage_failed", message: "No se pudo preparar la subida." },
      502
    );
  return reply({
    ok: true,
    exists: false,
    path,
    token: data.token,
    signed_url: data.signedUrl,
  });
}

/** Comprueba lo subido (huella, tipo real y tamaño) y lo liga a sus detecciones. */
async function evidenceFinalize(b: Body) {
  const path = String(b.path ?? "");
  const m = /^([a-z0-9_]{2,40})\/([0-9a-f]{64})\.(pdf|xlsx|xls|xsd|xml)$/.exec(path);
  if (!m)
    return reply(
      { ok: false, error: "invalid_input", message: "La ruta no es válida." },
      400
    );
  const { data: blob, error } = await admin.storage.from(BUCKET).download(path);
  if (error || !blob)
    return reply({ ok: false, error: "not_found", message: "La copia no llegó." }, 404);
  const bytes = new Uint8Array(await blob.arrayBuffer());
  const ok =
    bytes.length > 0 &&
    bytes.length <= MAX_EVIDENCE_BYTES &&
    (await sha256Hex(bytes)) === m[2] &&
    matchesExtension(bytes, m[3] as EvidenceExt);
  if (!ok) {
    await admin.storage.from(BUCKET).remove([path]);
    return reply(
      {
        ok: false,
        error: "invalid_file",
        message: "La copia no coincide con su huella o su tipo.",
      },
      400
    );
  }
  return rpc("legal_watch_evidence_stored", { p: { sha256: m[2], path } });
}

/** La consola: una copia por 60 s, solo para el rol de plataforma. */
async function openEvidence(req: Request, b: Body) {
  const auth = req.headers.get("Authorization") ?? "";
  if (!auth.startsWith("Bearer "))
    return reply({ ok: false, error: "forbidden", message: "Inicia sesión." }, 401);
  const asCaller = createClient(URL, ANON_KEY, {
    global: { headers: { Authorization: auth } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: isDev, error: devError } = await asCaller.rpc("is_platform_admin");
  if (devError)
    return reply(
      { ok: false, error: "rpc_failed", message: "La base no respondió." },
      502
    );
  if (isDev !== true)
    return reply(
      {
        ok: false,
        error: "forbidden",
        message: "Solo el desarrollador de la plataforma.",
      },
      403
    );
  const id = String(b.detection_id ?? "");
  if (!/^[0-9a-f-]{36}$/.test(id))
    return reply(
      { ok: false, error: "invalid_input", message: "Esa detección no es válida." },
      400
    );
  const { data: path } = await admin.rpc("legal_watch_evidence_path", {
    p_detection: id,
  });
  if (typeof path !== "string" || !path)
    return reply(
      { ok: false, error: "not_found", message: "Esa detección no tiene copia." },
      404
    );
  const { data, error } = await admin.storage
    .from(BUCKET)
    .createSignedUrl(path, SIGNED_SECONDS);
  if (error || !data)
    return reply(
      { ok: false, error: "storage_failed", message: "No se pudo abrir la copia." },
      502
    );
  // La ruta firmada, sin el host interno (en local es http://kong:8000): la
  // consola la arma con su propia dirección de Supabase.
  const signed = new globalThis.URL(data.signedUrl);
  return reply({
    ok: true,
    signed_path: signed.pathname + signed.search,
    expires_in: SIGNED_SECONDS,
  });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST")
    return reply({ ok: false, error: "invalid_input", message: "Usa POST." }, 405);
  const raw = await readBody(req);
  if (raw === null)
    return reply(
      { ok: false, error: "too_large", message: "La llamada pasa del tope." },
      413
    );
  let parsed: unknown;
  try {
    parsed = JSON.parse(raw);
  } catch {
    return reply(
      { ok: false, error: "invalid_input", message: "El cuerpo no es JSON." },
      400
    );
  }
  if (typeof parsed !== "object" || parsed === null || Array.isArray(parsed))
    return reply(
      { ok: false, error: "invalid_input", message: "El cuerpo no es un objeto." },
      400
    );
  const body = parsed as Body;
  if (typeof body.action !== "string")
    return reply({ ok: false, error: "invalid_input", message: "Falta la acción." }, 400);
  const action = body.action;
  if (action === "open_evidence") return openEvidence(req, body);

  // Lo demás es del vigilante: su token, nunca una sesión.
  const token = req.headers.get("x-watch-token");
  if (!token)
    return reply({ ok: false, error: "forbidden", message: "Falta el token." }, 401);
  const { data: tokenOk, error: tokenError } = await admin.rpc("legal_watch_token_ok", {
    p_token: token,
  });
  // Si la base no responde, no es culpa del token.
  if (tokenError)
    return reply(
      { ok: false, error: "rpc_failed", message: "La base no respondió." },
      502
    );
  if (tokenOk !== true)
    return reply({ ok: false, error: "forbidden", message: "Token no válido." }, 401);

  switch (action) {
    case "sources":
      return rpc("legal_watch_sources", {});
    case "source_result":
      return rpc("legal_watch_source_result", { p: body.result ?? {} });
    case "record":
      return rpc("legal_watch_record", { p: { run_id: body.run_id, items: body.items } });
    case "checks":
      return rpc("legal_watch_scheduled_checks", { p_on: checksDay(body.on) });
    case "pending_alerts":
      return rpc("legal_watch_pending_alerts", {
        p: {
          severities: body.severities,
          limit: body.limit,
          alerted: body.alerted === true,
        },
      });
    case "mark_alerted":
      return rpc("legal_watch_mark_alerted", {
        p: { ids: body.ids, issue_url: body.issue_url, realert: body.realert === true },
      });
    case "evidence_prepare":
      return evidencePrepare(body);
    case "evidence_finalize":
      return evidenceFinalize(body);
    default:
      return reply(
        { ok: false, error: "invalid_input", message: "Acción desconocida." },
        400
      );
  }
});
