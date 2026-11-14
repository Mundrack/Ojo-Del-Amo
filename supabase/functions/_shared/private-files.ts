/**
 * Archivos en un bucket privado sin policies (G10 y G14a): solo la Edge
 * Function, con la clave secreta que inyecta Supabase (regla S14), toca los
 * archivos, y siempre después de que la base diga que sí con el JWT de
 * quien llama. Cada función pone su bucket y sus RPC:
 *   · prepare {…}: la fila (RPC «prepare», como quien llama) y una URL
 *     firmada para subir;
 *   · finalize {id}: el tipo real por los primeros bytes, los metadatos de
 *     las fotos fuera y la huella SHA-256 (RPC «finalize», solo
 *     service_role). Queda «en revisión» (DR37);
 *   · open {id, reason}: la huella en la bitácora (RPC «open») y una URL de
 *     60 segundos.
 */
import { createClient, type SupabaseClient } from "jsr:@supabase/supabase-js@2.117.3";
import { detectMime, sha256Hex, stripMetadata, type DocMime } from "./files.ts";

/** Vida de la URL para abrir un archivo (docs/21 G10). */
const OPEN_SECONDS = 60;

/** Lo que recibe una acción propia de la función. */
export interface ExtraContext {
  /** Cliente con el JWT de quien llama: la base decide los permisos. */
  asCaller: SupabaseClient;
  /** Cliente con la clave secreta: solo para lo que la base reserva a service_role. */
  admin: SupabaseClient;
  reply: (body: Record<string, unknown>, status?: number) => Response;
  fail: (error: string, message: string, status?: number) => Response;
}

export interface PrivateFilesConfig {
  bucket: string;
  /** Lo que dice el error de «preparar» (por ejemplo, «el documento»). */
  noun: string;
  rpc: { prepare: string; authorize: string; finalize: string; open: string };
  /** Acciones propias (G14b: generate); null si la acción no es suya. */
  extra?: (
    action: unknown,
    body: Record<string, unknown>,
    ctx: ExtraContext
  ) => Promise<Response | null>;
}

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

type Result = {
  ok?: boolean;
  error?: string;
  message?: string;
  [k: string]: unknown;
} | null;

/** Atiende las tres acciones de un bucket privado. */
export function servePrivateFiles(config: PrivateFilesConfig) {
  const URL = Deno.env.get("SUPABASE_URL") ?? "";
  const ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
  const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const admin = createClient(URL, SERVICE_KEY, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const storage = () => admin.storage.from(config.bucket);

  Deno.serve(async (req) => {
    if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
    if (req.method !== "POST") return fail("invalid_input", "Usa POST.", 405);
    const auth = req.headers.get("Authorization") ?? "";
    if (!auth.startsWith("Bearer ")) return fail("forbidden", "Inicia sesión.", 401);
    const asCaller = createClient(URL, ANON_KEY, {
      global: { headers: { Authorization: auth } },
      auth: { persistSession: false, autoRefreshToken: false },
    });
    let body: Record<string, unknown>;
    try {
      body = await req.json();
    } catch {
      return fail("invalid_input", "La petición no es válida.", 400);
    }

    if (body.action === "prepare") {
      const { data, error } = await asCaller.rpc(config.rpc.prepare, { p: body });
      const r = data as Result;
      if (error) return fail("server_error", `No se pudo preparar ${config.noun}.`, 500);
      if (!r?.ok) return reply(r ?? { ok: false, error: "server_error" });
      const signed = await storage().createSignedUploadUrl(String(r.path));
      if (signed.error) return fail("storage", "Storage no respondió.", 500);
      return reply({ ok: true, id: r.id, path: r.path, token: signed.data.token });
    }

    if (body.action === "finalize") {
      const { data } = await asCaller.rpc(config.rpc.authorize, { p: { id: body.id } });
      const r = data as Result;
      if (!r?.ok) return reply(r ?? { ok: false, error: "server_error" });
      const path = String(r.path);
      const file = await storage().download(path);
      if (!file.data) return fail("not_found", "No llegó el archivo: vuelve a subirlo.");
      const bytes = new Uint8Array(await file.data.arrayBuffer());
      const real = detectMime(bytes);
      if (real !== r.mime) {
        await storage().remove([path]);
        const note =
          "El archivo no es un PDF, JPEG o PNG de verdad (se revisan sus primeros bytes).";
        await admin.rpc(config.rpc.finalize, {
          p_id: body.id,
          p: { ok: false, note, removed: true },
        });
        return fail("invalid_file", note);
      }
      const clean = stripMetadata(bytes, real as DocMime);
      if (clean !== bytes) {
        await storage().upload(path, clean, {
          upsert: true,
          contentType: real ?? undefined,
        });
      }
      const done = await admin.rpc(config.rpc.finalize, {
        p_id: body.id,
        p: { ok: true, sha256: await sha256Hex(clean), size: clean.length },
      });
      return reply((done.data as Result) ?? { ok: false, error: "server_error" });
    }

    if (body.action === "open") {
      const { data } = await asCaller.rpc(config.rpc.open, {
        p: { id: body.id, reason: body.reason },
      });
      const r = data as Result;
      if (!r?.ok) return reply(r ?? { ok: false, error: "server_error" });
      const signed = await storage().createSignedUrl(String(r.path), OPEN_SECONDS);
      if (signed.error) return fail("storage", "Storage no respondió.", 500);
      // Solo la ruta firmada: el panel le pone su propia dirección de
      // Supabase (dentro de la función la dirección es la interna).
      const url = new globalThis.URL(signed.data.signedUrl);
      return reply({
        ok: true,
        signed_path: url.pathname + url.search,
        expires_in: OPEN_SECONDS,
      });
    }

    if (config.extra) {
      const handled = await config.extra(body.action, body, {
        asCaller,
        admin,
        reply,
        fail,
      });
      if (handled) return handled;
    }
    return fail("invalid_input", "Acción no válida.", 400);
  });
}
