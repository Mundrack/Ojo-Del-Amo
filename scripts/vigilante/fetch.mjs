// Descargas del vigilante normativo (G08). Lo que llega es dato no confiable:
//   · solo hosts oficiales por https, también en cada redirección;
//   · un User-Agent que se identifica, tiempo máximo, reintentos con espera
//     (respeta Retry-After) y un tope de tamaño por tipo;
//   · nada se ejecuta: se devuelven bytes.
// Con --fixture, cada dirección sale de un archivo local según
// tests/fixtures/vigilante/mapa.json ({"url": "archivo"} o {"url": {"status": 503}}).
import { readFile } from "node:fs/promises";
import path from "node:path";
import { isAllowedUrl } from "../../lib/legal-watch-sources-pure.ts";

const UA = "OjoDelAmo-Vigilante/1.0 (vigilancia normativa; github.com/ojodelamo)";
/** Tiempo máximo de una descarga: una página o un RSS, y un documento. */
const TIMEOUT_TEXT_MS = 45_000;
const TIMEOUT_DOC_MS = 120_000;
const RETRY_WAITS_MS = [5_000, 20_000, 60_000];
/** Un sitio que no contesta se reintenta una sola vez (no agota la corrida). */
const MAX_TIMEOUT_RETRIES = 1;
const MAX_RETRY_AFTER_MS = 60_000;
const MAX_REDIRECTS = 5;
/** Topes de tamaño por tipo de descarga (bytes). */
export const CAPS = {
  text: 2 * 1024 * 1024,
  pdf: 25 * 1024 * 1024,
  xlsx: 10 * 1024 * 1024,
};

const wait = (ms) => new Promise((r) => setTimeout(r, ms));

/** Una respuesta ya leída: estado, bytes, tipo, dirección final y Retry-After (s). */
function result(status, bytes, contentType, finalUrl, retryAfter = 0) {
  return {
    status,
    bytes,
    contentType,
    finalUrl,
    retryAfter,
    text: () => new TextDecoder("utf-8").decode(bytes),
  };
}

/** Lee el cuerpo con tope: si pasa, corta y avisa. */
async function readCapped(res, cap) {
  const declared = Number(res.headers.get("content-length") ?? 0);
  if (declared > cap) throw new Error(`pasa del tope (${declared} > ${cap} bytes)`);
  const reader = res.body?.getReader();
  if (!reader) return new Uint8Array();
  const chunks = [];
  let size = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    size += value.length;
    if (size > cap) {
      await reader.cancel();
      throw new Error(`pasa del tope (${cap} bytes)`);
    }
    chunks.push(value);
  }
  const out = new Uint8Array(size);
  let at = 0;
  for (const c of chunks) {
    out.set(c, at);
    at += c.length;
  }
  return out;
}

/** ¿Es un error de tiempo agotado? */
const isTimeout = (e) => e?.name === "TimeoutError" || e?.name === "AbortError";

/** El que descarga de verdad (red), con redirecciones vigiladas y reintentos. */
function networkFetcher(fetchImpl, sleep, deadline) {
  async function once(url, cap) {
    let current = url;
    for (let hop = 0; hop <= MAX_REDIRECTS; hop++) {
      if (!isAllowedUrl(current))
        throw new Error(`host no permitido: ${new URL(current).hostname}`);
      const res = await fetchImpl(current, {
        redirect: "manual",
        headers: { "User-Agent": UA, Accept: "*/*" },
        signal: AbortSignal.timeout(cap > CAPS.text ? TIMEOUT_DOC_MS : TIMEOUT_TEXT_MS),
      });
      if (res.status >= 300 && res.status < 400 && res.headers.get("location")) {
        current = new URL(res.headers.get("location"), current).toString();
        continue;
      }
      const bytes = res.ok ? await readCapped(res, cap) : new Uint8Array();
      const retryAfter = Number(res.headers.get("retry-after")) || 0;
      return result(
        res.status,
        bytes,
        res.headers.get("content-type") ?? "",
        current,
        retryAfter
      );
    }
    throw new Error("demasiadas redirecciones");
  }
  return async function get(url, { cap = CAPS.text } = {}) {
    let last;
    let timeouts = 0;
    for (let attempt = 0; attempt <= RETRY_WAITS_MS.length; attempt++) {
      if (deadline && Date.now() > deadline)
        throw new Error("sin tiempo en esta corrida");
      try {
        const r = await once(url, cap);
        if (r.status !== 429 && r.status < 500) return r;
        last = r;
      } catch (e) {
        if (
          String(e.message).startsWith("host no permitido") ||
          String(e.message).startsWith("pasa del tope")
        )
          throw e;
        if (isTimeout(e) && ++timeouts > MAX_TIMEOUT_RETRIES) throw e;
        last = e;
      }
      if (attempt === RETRY_WAITS_MS.length) break;
      const retryAfterMs = (last instanceof Error ? 0 : last.retryAfter) * 1000;
      await sleep(
        Math.min(Math.max(RETRY_WAITS_MS[attempt], retryAfterMs), MAX_RETRY_AFTER_MS)
      );
    }
    if (last instanceof Error) throw last;
    return last;
  };
}

/** El que lee de los archivos de prueba (sin red). */
async function fixtureFetcher(dir) {
  const map = JSON.parse(await readFile(path.join(dir, "mapa.json"), "utf8"));
  return async function get(url) {
    const entry = map[url];
    if (entry === undefined) return result(404, new Uint8Array(), "", url);
    if (typeof entry === "object" && entry.status)
      return result(entry.status, new Uint8Array(), "", url);
    const file = typeof entry === "string" ? entry : entry.file;
    const bytes = new Uint8Array(await readFile(path.join(dir, file)));
    return result(200, bytes, typeof entry === "object" ? (entry.type ?? "") : "", url);
  };
}

/**
 * El descargador del vigilante: de la red o, con --fixture, de los archivos
 * de prueba. Con `deadline` (ms), no empieza una descarga después de esa hora.
 */
export async function makeFetcher({
  fixtureDir = null,
  fetchImpl = fetch,
  sleep = wait,
  deadline = null,
} = {}) {
  return fixtureDir
    ? fixtureFetcher(fixtureDir)
    : networkFetcher(fetchImpl, sleep, deadline);
}
