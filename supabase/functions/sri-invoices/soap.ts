/**
 * Servicios web offline del SRI (H26, docs/22 §3.4): recepción y
 * autorización. Puro: recibe `fetch` para poder probarlo sin red. Los
 * sobres salen de los WSDL; las respuestas se leen con expresiones simples
 * porque su forma es fija y no se quiere otra dependencia.
 */

export type FetchLike = (url: string, init: RequestInit) => Promise<Response>;

/**
 * Tiempo límite de cada llamada al SRI (revisión de 3.1). Si el SRI acepta la
 * conexión y no responde (pasa en los cierres de mes), la llamada se corta y
 * el intento queda como un corte, con su espera creciente; sin esto la
 * función esperaba hasta que Supabase la mataba, sin anotar nada. Una
 * factura hace como mucho dos llamadas por paso: caben en la reserva de 2
 * minutos de `sri_claim_invoices` (tests/unit/sri-xml.test.ts lo compara).
 */
export const SRI_TIMEOUT_MS = 20_000;

/** Largo máximo del resultado de un intento (`c_outcome_max` de record_invoice_result). */
const OUTCOME_MAX = 200;

/** Lo que se anota de un corte: «no respondió en N s» o el error, recortado. */
export function cutOutcome(error: unknown, timeoutMs = SRI_TIMEOUT_MS): string {
  const name = (error as { name?: unknown } | null)?.name;
  if (name === "TimeoutError" || name === "AbortError")
    return `El SRI no respondió en ${Math.round(timeoutMs / 1000)} s`;
  return String(error).slice(0, OUTCOME_MAX);
}

/** Un mensaje del SRI (error o advertencia). */
export interface SriMessage {
  identificador: string;
  mensaje: string;
  informacionAdicional?: string;
  tipo?: string;
}

/** URL de cada ambiente; en local y en la CI, el SRI simulado (`sriBaseUrl`). */
export const SRI_BASE = {
  1: "https://celcer.sri.gob.ec/comprobantes-electronicos-ws",
  2: "https://cel.sri.gob.ec/comprobantes-electronicos-ws",
} as const;

/**
 * A qué SRI va cada envío. Fuera de la pila local, al de su ambiente. En la
 * pila local y la CI, al simulado; salvo el ambiente 1 cuando el autor pide
 * el SRI de pruebas de verdad desde su PC (`SRI_REAL_TEST_FROM_LOCAL=1` en
 * las variables de `functions serve`, 22-oct). El ambiente 2 nunca sale
 * desde local.
 */
export function sriBaseUrl(target: {
  environment: number;
  local: boolean;
  realTestFromLocal: boolean;
  simulator: string;
}): string {
  if (target.local && !(target.realTestFromLocal && target.environment === 1)) {
    return target.simulator;
  }
  return target.environment === 2 ? SRI_BASE[2] : SRI_BASE[1];
}

const tag = (xml: string, name: string): string | null =>
  xml
    .match(new RegExp(`<(?:\\w+:)?${name}>([\\s\\S]*?)</(?:\\w+:)?${name}>`))?.[1]
    ?.trim() ?? null;

/**
 * Los mensajes de una respuesta (recepción o autorización). El SRI anida un
 * `<mensaje>` de texto dentro de cada `<mensaje>`, así que se leen por sus
 * hermanos en orden: identificador, mensaje, información adicional y tipo.
 */
export function parseMessages(xml: string): SriMessage[] {
  const t = (name: string) => String.raw`<(?:\w+:)?${name}>([\s\S]*?)</(?:\w+:)?${name}>`;
  const ws = String.raw`\s*`;
  const re = new RegExp(
    `${t("identificador")}${ws}${t("mensaje")}(?:${ws}${t("informacionAdicional")})?(?:${ws}${t("tipo")})?`,
    "g"
  );
  return [...xml.matchAll(re)].map((m) => ({
    identificador: m[1].trim(),
    mensaje: m[2].trim(),
    informacionAdicional: m[3]?.trim() || undefined,
    tipo: m[4]?.trim() || undefined,
  }));
}

/** El comprobante autorizado viene en CDATA o escapado, según el servicio. */
export function unwrapComprobante(raw: string | null): string | null {
  if (!raw) return null;
  const cdata = raw.replace(/^<!\[CDATA\[/, "").replace(/\]\]>$/, "");
  if (cdata !== raw) return cdata;
  return raw
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&quot;/g, '"')
    .replace(/&apos;/g, "'")
    .replace(/&amp;/g, "&");
}

/** Codifica en base64 un texto UTF-8 (Deno y Node). */
export function toBase64(text: string): string {
  const bytes = new TextEncoder().encode(text);
  let binary = "";
  for (const b of bytes) binary += String.fromCharCode(b);
  return btoa(binary);
}

/** Recepción: el XML firmado va en base64. RECIBIDA o DEVUELTA con mensajes. */
export async function sendToReception(
  signedXml: string,
  base: string,
  fetchImpl: FetchLike,
  timeoutMs = SRI_TIMEOUT_MS
): Promise<{ state: "RECIBIDA" | "DEVUELTA"; messages: SriMessage[] }> {
  const body =
    `<soapenv:Envelope xmlns:soapenv="http://schemas.xmlsoap.org/soap/envelope/" ` +
    `xmlns:ec="http://ec.gob.sri.ws.recepcion"><soapenv:Header/><soapenv:Body>` +
    `<ec:validarComprobante><xml>${toBase64(signedXml)}</xml></ec:validarComprobante>` +
    `</soapenv:Body></soapenv:Envelope>`;
  const res = await fetchImpl(`${base}/RecepcionComprobantesOffline`, {
    method: "POST",
    headers: { "Content-Type": "text/xml; charset=utf-8" },
    body,
    signal: AbortSignal.timeout(timeoutMs),
  });
  if (!res.ok) throw new Error(`Recepción respondió HTTP ${res.status}`);
  const text = await res.text();
  const state = tag(text, "estado");
  if (state !== "RECIBIDA" && state !== "DEVUELTA")
    throw new Error("Recepción sin estado");
  return { state, messages: parseMessages(text) };
}

/**
 * Autorización por la clave de acceso. Puede venir sin autorizaciones
 * todavía (en proceso): se vuelve a consultar después.
 */
export async function requestAuthorization(
  accessKey: string,
  base: string,
  fetchImpl: FetchLike,
  timeoutMs = SRI_TIMEOUT_MS
): Promise<{
  state: "AUTORIZADO" | "NO AUTORIZADO" | "EN PROCESO";
  number: string | null;
  date: string | null;
  xml: string | null;
  messages: SriMessage[];
}> {
  const body =
    `<soapenv:Envelope xmlns:soapenv="http://schemas.xmlsoap.org/soap/envelope/" ` +
    `xmlns:ec="http://ec.gob.sri.ws.autorizacion"><soapenv:Header/><soapenv:Body>` +
    `<ec:autorizacionComprobante><claveAccesoComprobante>${accessKey}</claveAccesoComprobante>` +
    `</ec:autorizacionComprobante></soapenv:Body></soapenv:Envelope>`;
  const res = await fetchImpl(`${base}/AutorizacionComprobantesOffline`, {
    method: "POST",
    headers: { "Content-Type": "text/xml; charset=utf-8" },
    body,
    signal: AbortSignal.timeout(timeoutMs),
  });
  if (!res.ok) throw new Error(`Autorización respondió HTTP ${res.status}`);
  const text = await res.text();
  const raw = tag(text, "estado");
  // La ficha muestra «RECHAZADO» en un ejemplo: se trata como NO AUTORIZADO.
  const state =
    raw === "AUTORIZADO"
      ? "AUTORIZADO"
      : raw === "NO AUTORIZADO" || raw === "RECHAZADO"
        ? "NO AUTORIZADO"
        : "EN PROCESO";
  return {
    state,
    number: tag(text, "numeroAutorizacion"),
    date: tag(text, "fechaAutorizacion"),
    xml: unwrapComprobante(tag(text, "comprobante")),
    messages: parseMessages(text),
  };
}

/** Errores del emisor: no son de la factura, detienen la cola (docs/22 §3.8). */
export const ISSUER_ERRORS = new Set(["2", "10", "28", "37", "56", "57", "63"]);
/** Ya entró: solo se consulta la autorización (43 clave registrada, 70 en proceso). */
export const ALREADY_IN = new Set(["43", "70"]);

/**
 * Qué hacer con la respuesta de recepción: «already» (ya entró: se consulta
 * la autorización), «issuer» (un error del emisor: la factura sigue en la
 * cola y la tanda se corta, F-170), «returned» (devuelta por su contenido)
 * o «received».
 */
export function receptionOutcome(
  state: "RECIBIDA" | "DEVUELTA",
  messages: SriMessage[]
): "already" | "issuer" | "returned" | "received" {
  if (state !== "DEVUELTA") return "received";
  if (messages.some((m) => ALREADY_IN.has(m.identificador))) return "already";
  if (messages.some((m) => ISSUER_ERRORS.has(m.identificador))) return "issuer";
  return "returned";
}

/**
 * Tope de la espera entre intentos (fila 3.1; antes, 6 horas). Gemela de
 * `c_max_minutes` en `sri_retry_delay` (migración 20261016010000);
 * tests/unit/sri-xml.test.ts compara las dos.
 */
export const RETRY_MAX_MINUTES = 15;

/** Minutos de espera para el intento `n` (1, 2, 4, 8 y después 15). */
export function retryDelayMinutes(attempt: number): number {
  return Math.min(2 ** Math.max(attempt - 1, 0), RETRY_MAX_MINUTES);
}
