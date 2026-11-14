// Lógica pura de `scripts/auditar-dependencias.mjs` (F-361, D107.8): cuándo
// un fallo de `npm audit` es solo la falta de red. `npm run check` corre la
// auditoría con `--sin-red-avisa`: sin red avisa y sale 0, para que la
// laptop sin conexión no quede sin poder revisar el resto; cualquier otro
// fallo sigue saliendo con código 2 (falla cerrado). La CI la corre sin la
// bandera y falla cerrado también sin red. No lee archivos ni corre nada,
// para probarla en tests/unit/auditar-dependencias.test.ts.

/** La bandera de `npm run check` (audit:deps:check). */
export const OFFLINE_FLAG = "--sin-red-avisa";

/** Con la bandera, npm no reintenta ni espera de más: sin red, falla rápido. */
export const OFFLINE_FETCH_ARGS = "--fetch-retries=1 --fetch-timeout=20000";

/** Lo que imprime la auditoría cuando no hubo red y se corrió con la bandera. */
export const OFFLINE_MESSAGE =
  "Auditoría de dependencias: sin red; no se auditó (la CI la corre con red y falla cerrado).";

// Lo que escribe npm (minipass-fetch) cuando la petición no llegó: «request
// to <url> failed, reason: <error del sistema>» o «network timeout at: <url>».
const REQUEST_FAILED = /^request to \S+ failed, reason: /;
const NETWORK_TIMEOUT = /^network timeout at: \S+/;
const NETWORK_CODES =
  /\b(?:ENOTFOUND|EAI_AGAIN|ECONNREFUSED|ECONNRESET|ETIMEDOUT|ENETUNREACH)\b/;

/** ¿Se corrió con la bandera de `npm run check`? */
export function offlineAllowed(argv) {
  return argv.includes(OFFLINE_FLAG);
}

/**
 * ¿El reporte de `npm audit --json` dice que la petición no llegó por falta
 * de red? Un reporte válido, un error del registro (4xx, 5xx) o cualquier
 * otro mensaje no lo son.
 */
export function offlineFailure(report) {
  // Un reporte que npm pudo armar trae su versión: ese no es un fallo.
  if (!report || typeof report !== "object" || report.auditReportVersion) return false;
  const message = typeof report.message === "string" ? report.message : "";
  if (NETWORK_TIMEOUT.test(message)) return true;
  return REQUEST_FAILED.test(message) && NETWORK_CODES.test(message);
}
