/**
 * La salud de la app (B4.3 del plan de cierre, docs/08): lo que responde
 * `/api/health` para que un monitor externo mida la disponibilidad (ISO/IEC
 * 25010, fiabilidad). Puro: la consulta a la base llega como función, así se
 * prueba sin red (tests/unit/health.test.ts).
 */

/** Cuánto vale una respuesta: el monitor llama cada pocos minutos y nadie más dispara consultas a la base. */
export const HEALTH_TTL_MS = 30_000;
/** Tiempo máximo de la consulta a la base. */
const HEALTH_TIMEOUT_MS = 5_000;
const HTTP_OK = 200;
const HTTP_UNAVAILABLE = 503;

export interface HealthBody {
  ok: boolean;
  db: "ok" | "caida";
  version: string;
  time: string;
}

/**
 * ¿Responde la base? Una lectura pública y barata por la API
 * (`get_module_switches`, de la lista blanca para `anon`), con tiempo máximo.
 * Cualquier error cuenta como «no responde».
 */
export async function databaseResponds(
  fetchFn: typeof fetch,
  url: string,
  anonKey: string,
  timeoutMs: number = HEALTH_TIMEOUT_MS
): Promise<boolean> {
  try {
    const res = await fetchFn(
      `${url.replace(/\/$/, "")}/rest/v1/rpc/get_module_switches`,
      {
        method: "POST",
        headers: {
          apikey: anonKey,
          Authorization: `Bearer ${anonKey}`,
          "Content-Type": "application/json",
        },
        body: "{}",
        cache: "no-store",
        signal: AbortSignal.timeout(timeoutMs),
      }
    );
    return res.ok;
  } catch {
    return false;
  }
}

/** La respuesta: 200 con `ok: true` o 503 con `ok: false`. Sin datos de nadie. */
export function healthResponse(
  dbOk: boolean,
  version: string,
  now: Date
): { status: number; body: HealthBody } {
  return {
    status: dbOk ? HTTP_OK : HTTP_UNAVAILABLE,
    body: { ok: dbOk, db: dbOk ? "ok" : "caida", version, time: now.toISOString() },
  };
}

/**
 * Una comprobación que se guarda HEALTH_TTL_MS: dos llamadas seguidas hacen
 * una sola consulta. Devuelve la función que la ruta llama con la hora.
 */
export function makeHealthChecker(
  check: () => Promise<boolean>,
  ttlMs: number = HEALTH_TTL_MS
): (nowMs: number) => Promise<boolean> {
  let saved: { at: number; ok: boolean } | null = null;
  return async (nowMs) => {
    if (saved && nowMs - saved.at < ttlMs) return saved.ok;
    const ok = await check();
    saved = { at: nowMs, ok };
    return ok;
  };
}
