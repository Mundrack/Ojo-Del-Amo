// Las llamadas del vigilante a la Edge Function `legal-watch` (G08), con el
// token de Vault en x-watch-token. El vigilante no tiene la clave secreta
// de Supabase ni la dirección de la base (S14): solo esta puerta. Un corte
// de red o un 502/503/504 se reintenta dos veces (la base deduplica).

const RETRY_WAITS_MS = [3_000, 10_000];
const RETRY_STATUS = new Set([502, 503, 504]);

const wait = (ms) => new Promise((r) => setTimeout(r, ms));

/** El cliente de legal-watch. Cualquier respuesta que no sea ok lanza un error. */
export function makeApi({ url, token, fetchImpl = fetch, sleep = wait }) {
  async function call(action, body = {}) {
    let res = null;
    let lastError = null;
    for (let attempt = 0; attempt <= RETRY_WAITS_MS.length; attempt++) {
      try {
        res = await fetchImpl(url, {
          method: "POST",
          headers: { "Content-Type": "application/json", "x-watch-token": token },
          body: JSON.stringify({ action, ...body }),
        });
        lastError = null;
        if (!RETRY_STATUS.has(res.status)) break;
      } catch (e) {
        lastError = e;
      }
      if (attempt < RETRY_WAITS_MS.length) await sleep(RETRY_WAITS_MS[attempt]);
    }
    if (lastError)
      throw new Error(`legal-watch ${action}: ${lastError.message ?? lastError}`);
    const json = await res.json().catch(() => null);
    if (!res.ok || !json?.ok) {
      throw new Error(`legal-watch ${action}: ${json?.message ?? `HTTP ${res.status}`}`);
    }
    return json;
  }

  /** Sube una copia con el token de subida que dio legal-watch (sin la clave). */
  async function upload(path, uploadToken, bytes, contentType) {
    const base = new URL(url).origin;
    const target = `${base}/storage/v1/object/upload/sign/legal-evidence/${path}?token=${encodeURIComponent(uploadToken)}`;
    const res = await fetchImpl(target, {
      method: "PUT",
      headers: { "Content-Type": contentType, "x-upsert": "false" },
      body: bytes,
    });
    if (!res.ok) throw new Error(`no se pudo subir la copia (HTTP ${res.status})`);
  }

  return {
    sources: () => call("sources"),
    sourceResult: (result) => call("source_result", { result }),
    record: (runId, items) => call("record", { run_id: runId, items }),
    checks: (on) => call("checks", { on }),
    pendingAlerts: (severities, limit, { alerted = false } = {}) =>
      call("pending_alerts", { severities, limit, alerted }),
    markAlerted: (ids, issueUrl, { realert = false } = {}) =>
      call("mark_alerted", { ids, issue_url: issueUrl, realert }),
    evidencePrepare: (p) => call("evidence_prepare", p),
    evidenceFinalize: (path) => call("evidence_finalize", { path }),
    upload,
  };
}
