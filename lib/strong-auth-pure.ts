import type { RpcResult } from "@/lib/types";

/**
 * Reautenticación fuerte (fila 2.5 del plan de la fase 2): las reglas que el
 * cuadro del panel revisa antes de mandar nada. La base las vuelve a exigir
 * (`recent_strong_auth` y el motivo de `set_automation`, la tarifa de IVA,
 * la consola y lo demás que cambia el IVA, migración 20261015100000): aquí
 * solo se evita un viaje que la base rechazaría y se avisa antes.
 */

/** Largo del motivo que acepta la base (sin los espacios de los lados). */
export const REASON_MIN = 3;
/** Largo máximo del motivo (lo guarda la bitácora). */
export const REASON_MAX = 300;
/** Dígitos del código de la app autenticadora (TOTP). */
export const TOTP_DIGITS = 6;
/** Minutos que la base acepta una reautenticación (`recent_strong_auth`). */
export const STRONG_AUTH_WINDOW_MINUTES = 5;
/**
 * Horas que la app autenticadora debe llevar registrada para servir: el
 * `c_factor_min_age_hours` de `recent_strong_auth` (revisión adversaria,
 * SA-1). tests/unit/automatizaciones.test.ts compara las dos cifras.
 */
export const FACTOR_MIN_AGE_HOURS = 24;
const MS_PER_HOUR = 3_600_000;

/** true si el motivo, sin espacios a los lados, tiene de 3 a 300 caracteres. */
export function reasonOk(reason: string): boolean {
  const length = [...reason.trim()].length;
  return length >= REASON_MIN && length <= REASON_MAX;
}

/** true si el código son exactamente 6 dígitos. */
export function totpOk(code: string): boolean {
  return new RegExp(`^[0-9]{${TOTP_DIGITS}}$`).test(code);
}

/** Lo que se teclea en un campo de código: solo dígitos, hasta 6. */
export function cleanTotp(value: string): string {
  return value.replace(/\D/g, "").slice(0, TOTP_DIGITS);
}

/** Un factor con lo que hace falta para ordenarlo por edad. */
export interface DatedFactor {
  id: string;
  status: string;
  created_at: string;
}

/** Lo que se usa de un factor de `mfa.listFactors()` (el campo `all`). */
export interface AuthFactorLike extends DatedFactor {
  factor_type: string;
}

/** La app con la que se reautentica, desde cuándo la acepta la base y cuántas otras hay. */
export interface OwnerFactor {
  id: string;
  /** ms desde 1970: el registro de la app más 24 horas. */
  readyAtMs: number;
  /** Otras apps verificadas de la cuenta (el panel registra una sola: más es sospechoso). */
  others: number;
}

/**
 * Los factores verificados, del más viejo al más nuevo: por fecha de registro
 * y, si empatan, por id, como los compara `recent_strong_auth`. Una fecha que
 * no se puede leer queda fuera.
 */
export function verifiedByAge<F extends DatedFactor>(factors: readonly F[]): F[] {
  return factors
    .filter((f) => f.status === "verified" && Number.isFinite(Date.parse(f.created_at)))
    .sort(
      (a, b) =>
        Date.parse(a.created_at) - Date.parse(b.created_at) ||
        (a.id < b.id ? -1 : a.id > b.id ? 1 : 0)
    );
}

/**
 * La app que acepta la base: el factor verificado MÁS VIEJO de la cuenta, y
 * solo si es TOTP. null si no hay ninguno verificado o si el más viejo es de
 * otro tipo. Con otra app (por ejemplo, una segunda más nueva) la base
 * respondería reauth_required: por eso el cuadro siempre usa esta, y avisa si
 * hay otras (revisión de 2.5: una segunda app es lo que registraría un
 * intruso con una sesión robada para dejarla envejecer).
 */
export function ownerFactor(factors: readonly AuthFactorLike[]): OwnerFactor | null {
  const verified = verifiedByAge(factors);
  const oldest = verified[0];
  if (!oldest || oldest.factor_type !== "totp") return null;
  return {
    id: oldest.id,
    readyAtMs: Date.parse(oldest.created_at) + FACTOR_MIN_AGE_HOURS * MS_PER_HOUR,
    others: verified.length - 1,
  };
}

/** Por qué no se pudo reautenticar (el cuadro lo traduce con `admin.strong_auth.failure.*`). */
export type StrongAuthFailure =
  | "no_session"
  | "no_factor"
  | "wrong_password"
  | "wrong_code"
  | "rate_limited"
  | "network";

/** Estado HTTP con el que Supabase Auth dice «demasiados intentos». */
const TOO_MANY_REQUESTS = 429;
/** Desde aquí, la falla es del servidor (o de lo que hay en medio), no de quien escribe. */
const SERVER_ERROR = 500;
/** Estados con los que Supabase Auth dice que la sesión ya no vale. */
const SESSION_GONE = new Set([401, 403]);

type AuthErrorLike = { status?: number; name?: string } | null;

/** true si el error es de la red o del servidor (reintentar sirve). */
function transient(error: { status?: number; name?: string }): boolean {
  return (
    error.name === "AuthRetryableFetchError" ||
    !error.status ||
    error.status >= SERVER_ERROR
  );
}

/**
 * Traduce un error de Supabase Auth al motivo que entiende el cuadro: sin
 * respuesta del servidor (o un 5xx) es la red; 429 son demasiados intentos;
 * cualquier otro rechazo es la contraseña (`step: "password"`) o el código
 * (`"code"`).
 */
export function authFailure(
  error: AuthErrorLike,
  step: "password" | "code"
): StrongAuthFailure | null {
  if (!error) return null;
  if (transient(error)) return "network";
  if (error.status === TOO_MANY_REQUESTS) return "rate_limited";
  return step === "password" ? "wrong_password" : "wrong_code";
}

/**
 * Un error al leer la sesión o los factores del navegador (REAUTH-04): la red
 * (o un 5xx) es `network`, para reintentar; un 401/403 es que la sesión ya no
 * vale (`no_session`); lo demás también se trata como de la red.
 */
export function sessionFailure(error: AuthErrorLike): StrongAuthFailure | null {
  if (!error) return null;
  if (!transient(error) && SESSION_GONE.has(error.status ?? 0)) return "no_session";
  return "network";
}

/** true si la base pidió la reautenticación fuerte (el valor sí cambia). */
export function needsStrongAuth(result: RpcResult | null): boolean {
  return result?.ok === false && result.error === "reauth_required";
}
