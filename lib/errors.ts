/**
 * Convierte errores técnicos (PostgREST, Supabase Auth, red) en mensajes
 * para la persona que usa la app. Nunca muestra el texto crudo del servidor:
 * ese texto puede revelar nombres de tablas o columnas y no ayuda al usuario.
 *
 * Excepción deliberada: los errores de negocio que nuestros propios triggers
 * lanzan con `errcode P0001` ya vienen redactados en español para el usuario
 * (p. ej. "No se puede reactivar el pedido: no alcanza el stock de …") y se
 * muestran tal cual.
 *
 * La redacción vive en `messages/*.json` (`errors.*`). La web pública la
 * traduce con `useFriendlyError` (lib/i18n/use-errors.ts); el panel y el
 * código que no es un componente usan `friendlyError`, que desde B7.6
 * (F-107) habla el idioma de la página: el `lang` de `<html>`, que pone el
 * servidor (en el servidor, el español). Este módulo llega al navegador, así
 * que lee la copia pequeña de esos textos (`lib/i18n/client-messages.json`,
 * H33) y no el archivo entero.
 */

import { DEFAULT_LOCALE, LOCALE_TAGS, type Locale } from "@/i18n/config";
import messages from "@/lib/i18n/client-messages.json";

const es = messages.es;
/** Los errores de cada idioma de la copia pequeña. */
const ERROR_TEXTS: Readonly<Record<string, Readonly<Record<string, string>>>> =
  Object.fromEntries(Object.entries(messages).map(([locale, m]) => [locale, m.errors]));

/** El idioma de la página (el `lang` de `<html>`); fuera del navegador, el español. */
function pageLocale(): Locale {
  if (typeof document === "undefined") return DEFAULT_LOCALE;
  const tag = document.documentElement.lang;
  const found = (Object.entries(LOCALE_TAGS) as [Locale, string][]).find(
    ([, value]) => value === tag
  );
  return found ? found[0] : DEFAULT_LOCALE;
}

type ErrorShape = {
  message?: string;
  code?: string;
  status?: number;
  name?: string;
};

const BUSINESS_ERROR_CODE = "P0001";
const HTTP_TOO_MANY_REQUESTS = 429;
const HTTP_UNAUTHORIZED = 401;

/** Claves de `errors.*` en `messages/*.json`. */
export type ErrorKey =
  | "network"
  | "rate_limited"
  | "duplicate"
  | "dependent_rows"
  | "constraint"
  | "invalid_format"
  | "forbidden"
  | "session_expired"
  | "not_found"
  | "default";

const CODE_KEYS: Record<string, ErrorKey> = {
  "23505": "duplicate",
  "23503": "dependent_rows",
  "23514": "constraint",
  "22P02": "invalid_format",
  "42501": "forbidden",
  PGRST301: "session_expired",
  PGRST116: "not_found",
};

/**
 * Clasifica un error técnico en una clave de mensaje. Devuelve `null` cuando
 * el servidor ya trae un mensaje de negocio redactado (P0001), que se debe
 * mostrar sin reescribir.
 */
export function errorKey(err: unknown): ErrorKey | null {
  const e = (err ?? {}) as ErrorShape;
  const msg = (e.message ?? "").toLowerCase();

  if (
    e.name === "TypeError" ||
    msg.includes("failed to fetch") ||
    msg.includes("network")
  ) {
    return "network";
  }
  if (
    e.status === HTTP_TOO_MANY_REQUESTS ||
    msg.includes("rate limit") ||
    msg.includes("too many")
  ) {
    return "rate_limited";
  }
  if (e.code === BUSINESS_ERROR_CODE && e.message) {
    return null;
  }
  if (e.code && CODE_KEYS[e.code]) {
    return CODE_KEYS[e.code];
  }
  if (msg.includes("jwt") || msg.includes("expired") || e.status === HTTP_UNAUTHORIZED) {
    return "session_expired";
  }
  return "default";
}

/** Mensaje de negocio redactado por el servidor (triggers P0001), si lo hay. */
export function businessMessage(err: unknown): string | null {
  const e = (err ?? {}) as ErrorShape;
  return e.code === BUSINESS_ERROR_CODE && e.message ? e.message : null;
}

/**
 * El mensaje para la persona, en el idioma de la página (el panel y el código
 * que no es un componente). Dentro de un componente de la web pública,
 * `useFriendlyError`.
 */
export function friendlyError(err: unknown, fallback?: string): string {
  const texts = ERROR_TEXTS[pageLocale()] ?? es.errors;
  const key = errorKey(err);
  if (key === null) return businessMessage(err) ?? fallback ?? texts.default;
  if (key === "default") return fallback ?? texts.default;
  return texts[key] ?? es.errors[key];
}

/**
 * Un `{ok:false, message}` de una RPC como error de negocio: `friendlyError`
 * lo muestra sin reescribirlo, igual que los que lanza un trigger (P0001).
 */
export function businessError(message: string): { code: string; message: string } {
  return { code: BUSINESS_ERROR_CODE, message };
}

/** Código interno de una RPC que respondió `ok:false` sin `message`. */
const RPC_WITHOUT_MESSAGE = "rpc_without_message";

/**
 * El error de una RPC que respondió `{ok:false}`: su `message` como error de
 * negocio, que `friendlyError` muestra tal cual (C7), o, si la base no lo
 * trajo, un código que `friendlyError` no reconoce y cambia por el texto
 * propio que le pasa la pantalla. F-362: `lib/services` no lleva textos
 * visibles; los pone el componente, con sus claves.
 */
export function rpcFailure(result: { message?: string } | null | undefined): {
  code: string;
  message?: string;
} {
  return result?.message ? businessError(result.message) : { code: RPC_WITHOUT_MESSAGE };
}
