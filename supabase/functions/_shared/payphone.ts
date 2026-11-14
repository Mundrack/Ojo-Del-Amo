/**
 * PayPhone (3b, docs/39 §10): lo que comparten la Edge Function `payphone`
 * y la prueba de conexión de `integrations`. Montos en centavos; el botón de
 * pago por redirección: Prepare, Confirm (en 5 minutos o PayPhone lo reversa
 * solo) y Reverse (solo el mismo día, hasta las 23:59). En la pila local y la
 * CI (puerta `kong`) todo va a `payphone-simulado`.
 */

/** La API de PayPhone, o la simulada de la pila local. */
export function payphoneApi(local: boolean, supabaseUrl: string): string {
  return local
    ? `${supabaseUrl}/functions/v1/payphone-simulado`
    : "https://pay.payphonetodoesposible.com";
}

/**
 * F-185: los sitios a los que PayPhone puede volver: los de `SITE_ORIGINS`
 * (secreto de la función, separados por coma) o, sin él, el publicado.
 */
export function siteOrigins(raw: string | undefined, published: string): Set<string> {
  const list = (raw ?? "")
    .split(",")
    .map((s) => s.trim().replace(/\/+$/, ""))
    .filter(Boolean);
  return new Set(list.length > 0 ? list : [published]);
}

/**
 * F-185: el sitio que pide el pago, solo si es uno de los permitidos (antes
 * valía cualquier https con dominio) o el de esta máquina en la pila local.
 */
export function allowedReturnOrigin(
  origin: string | null,
  allowed: ReadonlySet<string>,
  local: boolean
): string | null {
  try {
    const url = new URL(origin ?? "");
    if (url.protocol === "https:" && allowed.has(url.origin)) return url.origin;
    if (
      local &&
      url.protocol === "http:" &&
      ["localhost", "127.0.0.1"].includes(url.hostname)
    )
      return url.origin;
  } catch {
    /* sin origen */
  }
  return null;
}

/** F-185: la IP de quien llama, en el mismo orden que `client_ip()` en la base. */
export function callerIp(headers: Headers): string {
  const cf = headers.get("cf-connecting-ip")?.trim();
  if (cf) return cf;
  const real = headers.get("x-real-ip")?.trim();
  if (real) return real;
  const forwarded = (headers.get("x-forwarded-for") ?? "")
    .split(",")
    .map((s) => s.trim());
  return forwarded[forwarded.length - 1] || "unknown";
}

/** Lo que se espera a PayPhone antes de rendirse. */
const TIMEOUT_MS = 15_000;

export interface PayphoneReply {
  status: number;
  json: unknown;
}

type FetchLike = (url: string, init?: RequestInit) => Promise<Response>;

/** Un POST a PayPhone con el token de la tienda. */
export async function payphonePost(
  api: string,
  path: string,
  token: string,
  body: unknown,
  fetchImpl: FetchLike = fetch
): Promise<PayphoneReply> {
  const res = await fetchImpl(`${api}${path}`, {
    method: "POST",
    headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
    body: JSON.stringify(body),
    signal: AbortSignal.timeout(TIMEOUT_MS),
  });
  const text = await res.text();
  try {
    return { status: res.status, json: JSON.parse(text) };
  } catch {
    return { status: res.status, json: text };
  }
}

export interface PreparedAmounts {
  amount: number;
  amount_with_tax: number;
  tax: number;
  amount_without_tax: number;
}

/**
 * Los montos de Prepare: solo las partes que no son cero (PayPhone pide que
 * sumen `amount` y que haya al menos una).
 */
export function prepareAmounts(p: PreparedAmounts): Record<string, number> {
  const parts: Record<string, number> = {
    amountWithoutTax: p.amount_without_tax,
    amountWithTax: p.amount_with_tax,
    tax: p.tax,
  };
  const out: Record<string, number> = { amount: p.amount };
  for (const [key, value] of Object.entries(parts)) if (value > 0) out[key] = value;
  if (Object.keys(out).length === 1) out.amountWithoutTax = p.amount;
  return out;
}
