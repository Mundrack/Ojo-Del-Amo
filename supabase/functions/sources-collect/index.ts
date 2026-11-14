// Edge Function `sources-collect` (H24, docs/16 §5): trae las publicaciones
// recientes de las cuentas vigiladas por las APIs oficiales (YouTube Data
// API v3; Instagram por Business Discovery de Meta) y las guarda en
// competitor_posts con collector_upsert_posts (la misma URL se actualiza).
// La despierta pg_cron los lunes a las 05:30 de Quito (jobs_dispatch, token
// de Vault) o el dueño desde Marketing → Competencia con su sesión. Las
// claves salen de Integraciones (Vault, regla S14); sin clave, en la pila
// local corre el recolector simulado y en producción la corrida queda
// «sin_clave». Cada corrida se anota en source_runs. Sin scraping.
import { createClient, type SupabaseClient } from "jsr:@supabase/supabase-js@2.117.3";
import { CORS_HEADERS, preflight } from "../_shared/cors.ts";
import { fetchInstagramPosts } from "./instagram.ts";
import { dedupeByUrl, withinWindow, type CollectedPost } from "./shared.ts";
import { simulatedPosts } from "./simulated.ts";
import { fetchYoutubePosts } from "./youtube.ts";

const URL = Deno.env.get("SUPABASE_URL") ?? "";
const ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
/** En la pila local (y la CI) la puerta es `kong`: sin clave, recolector simulado. */
const LOCAL = (() => {
  try {
    return new globalThis.URL(URL).hostname === "kong";
  } catch {
    return false;
  }
})();
type Platform = "instagram" | "youtube";
const PLATFORMS: Platform[] = ["youtube", "instagram"];
/** Qué clave de Integraciones usa cada red. */
const PROVIDER_OF: Record<Platform, "youtube" | "meta"> = {
  youtube: "youtube",
  instagram: "meta",
};
const NOTE_MAX = 300;
const FAILURES_SHOWN = 3;

type Json = Record<string, unknown>;
interface Account {
  id: string;
  name: string;
  handle: string;
  is_own: boolean;
}
interface Targets {
  ok: true;
  since: string;
  limit: number;
  accounts: Account[];
}
interface RunSummary {
  platform: Platform;
  status: "ok" | "fallido" | "sin_clave";
  competitors: number;
  fetched: number;
  inserted: number;
  updated: number;
  note: string;
}

const reply = (body: Json, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: {
      ...CORS_HEADERS,
      "Content-Type": "application/json",
      "Cache-Control": "no-store",
    },
  });
const fail = (error: string, message: string, status = 200) =>
  reply({ ok: false, error, message }, status);

const admin = createClient(URL, SERVICE_KEY, {
  auth: { persistSession: false, autoRefreshToken: false },
});

/** ¿Quién llama? El despertador (token de Vault) o el dueño con su sesión. */
async function authorize(req: Request): Promise<{ denied?: Response; byCron: boolean }> {
  const token = req.headers.get("x-dispatch-token");
  if (token) {
    const ok = await admin.rpc("jobs_token_ok", { p_token: token });
    return ok.data === true
      ? { byCron: true }
      : { byCron: true, denied: fail("forbidden", "Token no válido.", 401) };
  }
  const auth = req.headers.get("Authorization") ?? "";
  if (!auth.startsWith("Bearer "))
    return { byCron: false, denied: fail("forbidden", "Inicia sesión.", 401) };
  const asCaller: SupabaseClient = createClient(URL, ANON_KEY, {
    global: { headers: { Authorization: auth } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data } = await asCaller.rpc("is_admin");
  return data === true
    ? { byCron: false }
    : { byCron: false, denied: fail("forbidden", "Solo el dueño.", 403) };
}

/** Las publicaciones de una cuenta: por la API con su clave, o simuladas en local. */
async function collect(
  platform: Platform,
  account: Account,
  key: { value: string; config: { ig_user_id?: string } } | null,
  targets: Targets
) {
  if (!key) return { posts: simulatedPosts(platform, account.handle, targets.since) };
  if (platform === "youtube")
    return fetchYoutubePosts(fetch, key.value, account.handle, targets.limit);
  return fetchInstagramPosts(
    fetch,
    key.value,
    key.config.ig_user_id ?? "",
    account.handle,
    targets.limit
  );
}

async function runPlatform(platform: Platform, byCron: boolean): Promise<RunSummary> {
  const record = async (summary: RunSummary) => {
    await admin.rpc("collector_record_run", {
      p: { ...summary, triggered_by: byCron ? "cron" : "manual" },
    });
    return summary;
  };
  const base: RunSummary = {
    platform,
    status: "ok",
    competitors: 0,
    fetched: 0,
    inserted: 0,
    updated: 0,
    note: "",
  };
  const targetsRes = await admin.rpc("collector_targets", { p_platform: platform });
  const targets = targetsRes.data as Targets | { ok: false; message: string } | null;
  if (!targets?.ok)
    return record({
      ...base,
      status: "fallido",
      note: targets?.message ?? "sin cuentas",
    });
  base.competitors = targets.accounts.length;
  if (targets.accounts.length === 0)
    return { ...base, note: "sin cuentas vigiladas en esta red" };

  const found = await admin.rpc("integration_for", { p_provider: PROVIDER_OF[platform] });
  const stored = found.data as {
    value?: string;
    config?: { ig_user_id?: string };
  } | null;
  const key = stored?.value ? { value: stored.value, config: stored.config ?? {} } : null;
  if (!key && !LOCAL)
    return record({
      ...base,
      status: "sin_clave",
      note: "Falta la clave en Configuración → Integraciones.",
    });

  const failures: string[] = [];
  const posts: (CollectedPost & { competitor_id: string })[] = [];
  for (const account of targets.accounts) {
    const r = await collect(platform, account, key, targets);
    if (r.failure) failures.push(`${account.handle}: ${r.failure}`);
    for (const p of withinWindow(r.posts, targets.since, targets.limit))
      posts.push({ ...p, competitor_id: account.id });
  }
  const unique = dedupeByUrl(posts);
  const saved = await admin.rpc("collector_upsert_posts", {
    p: { platform, posts: unique },
  });
  const result = saved.data as {
    ok?: boolean;
    inserted?: number;
    updated?: number;
    message?: string;
  } | null;
  const allFailed = failures.length === targets.accounts.length;
  const note = [
    key ? "" : "(simulado)",
    `${targets.accounts.length} cuentas, ${unique.length} publicaciones (${result?.inserted ?? 0} nuevas, ${result?.updated ?? 0} actualizadas)`,
    result?.ok === false ? (result.message ?? "no se guardó") : "",
    failures.slice(0, FAILURES_SHOWN).join("; "),
  ]
    .filter(Boolean)
    .join(" · ")
    .slice(0, NOTE_MAX);
  return record({
    ...base,
    status: allFailed || result?.ok === false ? "fallido" : "ok",
    fetched: unique.length,
    inserted: result?.inserted ?? 0,
    updated: result?.updated ?? 0,
    note,
  });
}

Deno.serve(async (req) => {
  // El panel la llama desde el navegador: primero el preflight de CORS.
  const pre = preflight(req);
  if (pre) return pre;
  if (req.method !== "POST") return fail("invalid_input", "Usa POST.", 405);
  const { denied, byCron } = await authorize(req);
  if (denied) return denied;
  let body: { action?: unknown; platform?: unknown };
  try {
    body = await req.json();
  } catch {
    return fail("invalid_input", "La petición no es válida.", 400);
  }
  if (body.action !== "run" && body.action !== "process_queue")
    return fail("invalid_input", "Acción no válida.", 400);
  const wanted =
    typeof body.platform === "string" && PLATFORMS.includes(body.platform as Platform)
      ? [body.platform as Platform]
      : PLATFORMS;
  const runs: RunSummary[] = [];
  for (const platform of wanted) runs.push(await runPlatform(platform, byCron));
  return reply({ ok: true, runs });
});
