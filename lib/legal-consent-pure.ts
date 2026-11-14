/**
 * 6.6 (B6.2): los términos se aceptan una vez, también sin cuenta. Con cuenta,
 * manda `profiles.consent_version` (como antes); sin cuenta, el teléfono
 * recuerda `{version, at}` (como el borrador del pedido, 6.3) y no vuelve a
 * pedir la casilla mientras la versión siga vigente. Cada pedido igual guarda
 * en la base la versión que se aceptó (`orders.consent_version`, docs/02).
 * Aquí, la lectura defensiva de lo guardado (entrada no confiable, regla S11)
 * y qué pide la pantalla de confirmar. Sin React ni `localStorage`.
 */

/** Dónde lo guarda el teléfono (`lib/legal-consent.ts`). */
export const CONSENT_STORAGE_KEY = "ojo_terms_consent";
/** Las versiones son fechas `AAAA-MM-DD` (`PRIVACY_VERSION`, `lib/legal.ts`). */
const VERSION_RE = /^\d{4}-\d{2}-\d{2}$/;
/** Un reloj del teléfono adelantado no invalida lo aceptado; uno de días, sí. */
const MAX_CLOCK_SKEW_MS = 24 * 60 * 60 * 1000;

/** Lo que recuerda el teléfono: qué versión aceptó y cuándo. */
export interface RememberedConsent {
  version: string;
  at: string;
}

/** Lo guardado si tiene la forma esperada; si no, null (y se vuelve a preguntar). */
export function parseRememberedConsent(
  raw: unknown,
  now: Date
): RememberedConsent | null {
  if (!raw || typeof raw !== "object") return null;
  const { version, at } = raw as Record<string, unknown>;
  if (typeof version !== "string" || !VERSION_RE.test(version)) return null;
  if (typeof at !== "string") return null;
  const time = Date.parse(at);
  if (!Number.isFinite(time) || time > now.getTime() + MAX_CLOCK_SKEW_MS) return null;
  return { version, at: new Date(time).toISOString() };
}

/** Lo que se recuerda al aceptar la versión vigente. */
export function rememberedNow(version: string, now: Date): RememberedConsent {
  return { version, at: now.toISOString() };
}

/**
 * Qué muestra «Confirmar»: la línea «Aceptaste los términos…» (sin casilla) o
 * la casilla; con la casilla, la versión que aceptó antes (si cambió desde
 * entonces), para el enlace «Qué cambió».
 */
export type ConsentNeed =
  | { kind: "accepted"; version: string; at: string | null }
  | { kind: "ask"; previous: string | null };

export interface ConsentContext {
  /** La versión vigente (`PRIVACY_VERSION`). */
  current: string;
  /** Hay sesión: manda el perfil (la constancia vive en la cuenta). */
  signedIn: boolean;
  profileVersion: string | null;
  profileAt: string | null;
  /** Lo que recuerda este teléfono (solo cuenta sin sesión). */
  remembered: RememberedConsent | null;
}

/**
 * Con sesión manda el perfil; sin sesión, lo que recuerda el teléfono. La
 * versión vigente aceptada no vuelve a pedir la casilla; otra anterior sí, y
 * se ofrece como «anterior» solo si es una fecha más vieja que la vigente.
 */
export function consentNeed(ctx: ConsentContext): ConsentNeed {
  const [version, at] = ctx.signedIn
    ? [ctx.profileVersion, ctx.profileAt]
    : [ctx.remembered?.version ?? null, ctx.remembered?.at ?? null];
  if (version === ctx.current) return { kind: "accepted", version, at };
  const previous =
    version && VERSION_RE.test(version) && version < ctx.current ? version : null;
  return { kind: "ask", previous };
}

/** La clave de `legal.changelog` de una versión (sin guiones: «v2026_10_09»). */
export function changelogKey(version: string): string {
  return `v${version.replaceAll("-", "_")}`;
}
