/**
 * Lote 6 (r4): la red de seguridad de la corrida e2e. Varias pruebas
 * encienden o apagan interruptores globales de la base (los módulos, la
 * tarjeta en el local, la tarjeta en línea); cada una los devuelve en su
 * `afterEach` (`undo.ts`), y `global-setup.ts` además compara al final con
 * cómo estaban al empezar: si algo quedó cambiado lo devuelve y la corrida
 * falla diciendo cuál, para que se arregle la prueba que no limpió (como F-73
 * y F-450). Aquí, lo puro y la devolución con una RPC que se le pasa.
 */

/** Interruptores: la clave y si está encendido. */
export type Switches = Record<string, boolean>;

/** Las formas de pago públicas de `get_payment_options` que la red devuelve. */
export const PAYMENT_SWITCHES = ["card_on_site", "cash_on_pickup", "cash_on_delivery"];

/**
 * La tarjeta en línea. `get_payment_options` la da encendida solo si además
 * hay claves de PayPhone (las junta con «and»), así que no dice lo guardado:
 * la red lee `payment_settings.card_online` con service_role
 * (`tarjeta-en-linea.spec` la enciende; el dueño la quiere apagada).
 */
export const CARD_ONLINE = "card_online";

/** Un interruptor que terminó distinto de como empezó. */
export interface Drift {
  key: string;
  before: boolean;
  after: boolean | undefined;
}

/** Un interruptor que la red no pudo devolver y por qué. */
export interface RestoreFailure {
  key: string;
  reason: string;
}

/** Una RPC con la sesión del dueño: el nombre, los argumentos y el JSON que responde. */
export type OwnerCall = (fn: string, data: object) => Promise<unknown>;

/**
 * Los interruptores de `before` que terminaron distintos en `after`. Uno que
 * aparece solo en `after` no se cuenta: no hay a qué devolverlo.
 */
export function switchDrift(before: Switches, after: Switches): Drift[] {
  return Object.keys(before)
    .sort()
    .filter((key) => after[key] !== before[key])
    .map((key) => ({ key, before: before[key], after: after[key] }));
}

/** Solo las claves pedidas que son booleanas (`get_payment_options` trae más). */
export function pickSwitches(
  source: Record<string, unknown> | null | undefined,
  keys: readonly string[]
): Switches {
  const out: Switches = {};
  for (const key of keys) {
    const value = source?.[key];
    if (typeof value === "boolean") out[key] = value;
  }
  return out;
}

/**
 * Null si la RPC respondió `ok: true`; si no, por qué (el `message` de la
 * base, su `error` o lo que haya llegado).
 */
export function rpcFailure(response: unknown): string | null {
  const r = (response ?? {}) as Record<string, unknown>;
  if (r.ok === true) return null;
  if (typeof r.message === "string" && r.message) return r.message;
  if (typeof r.error === "string" && r.error) return r.error;
  return `respuesta inesperada: ${JSON.stringify(response) ?? String(response)}`;
}

/**
 * Devuelve cada interruptor a como empezó, de a uno (una forma de pago que no
 * vuelve no frena a las demás), y mira cada respuesta. Sin la sesión del
 * dueño (`call` null) no devuelve nada y lo dice de cada uno.
 */
export async function restoreSwitches(
  modules: Drift[],
  payments: Drift[],
  call: OwnerCall | null
): Promise<RestoreFailure[]> {
  if (!call)
    return [...modules, ...payments].map((d) => ({
      key: d.key,
      reason: "no se pudo entrar con el admin de las e2e",
    }));
  const attempt = async (key: string, fn: string, data: object) => {
    const reason = rpcFailure(
      await call(fn, data).catch((error: unknown) => ({
        message: error instanceof Error ? error.message : String(error),
      }))
    );
    return reason ? [{ key, reason }] : [];
  };
  const failures: RestoreFailure[] = [];
  for (const d of modules)
    failures.push(
      ...(await attempt(d.key, "set_module_switch", {
        p_key: d.key,
        p_enabled: d.before,
      }))
    );
  for (const d of payments)
    failures.push(
      ...(await attempt(d.key, "update_payment_options", { p: { [d.key]: d.before } }))
    );
  return failures;
}

/**
 * El aviso de la corrida: qué quedó cambiado y, de cada uno, si se devolvió
 * (la RPC respondió ok) o por qué no.
 */
export function driftMessage(
  modules: Drift[],
  payments: Drift[],
  failures: RestoreFailure[] = []
): string | null {
  const all = [...modules, ...payments];
  if (!all.length) return null;
  const failed = new Map(failures.map((f) => [f.key, f.reason]));
  const state = (on: boolean | undefined) =>
    on === undefined ? "sin valor" : on ? "encendido" : "apagado";
  const line = (d: Drift) => {
    const reason = failed.get(d.key);
    return `- ${d.key}: empezó ${state(d.before)} y terminó ${state(d.after)}${
      reason === undefined ? "" : ` · no se pudo devolver: ${reason}`
    }`;
  };
  const head = failed.size
    ? "Una e2e dejó cambiados interruptores globales y no todos se pudieron devolver (míralos abajo):"
    : "Una e2e dejó cambiados interruptores globales (ya se devolvieron a como estaban):";
  return [
    head,
    ...all.map(line),
    "Busca la prueba que los cambia y pasa su limpieza a test.afterEach (tests/e2e/undo.ts).",
  ].join("\n");
}

/** Un día de `business_hours` como lo lee el dueño por REST. */
export interface HoursRow {
  weekday: number;
  opens_at: string | null;
  closes_at: string | null;
  closed: boolean;
}

/** Un día como lo pide `update_business_profile` (`HH:MM`, o vacío si cierra). */
export interface HoursEntry {
  weekday: number;
  closed: boolean;
  opens: string;
  closes: string;
}

const WEEK = [0, 1, 2, 3, 4, 5, 6] as const;

/** Los siete días de 00:00 a 00:00: el día entero (D123). */
export const ALL_DAY_HOURS: readonly HoursEntry[] = WEEK.map((weekday) => ({
  weekday,
  closed: false,
  opens: "00:00",
  closes: "00:00",
}));

/** Los siete días cerrados: la web no recibe nada y no hay próxima apertura (D123). */
export const ALL_CLOSED_HOURS: readonly HoursEntry[] = WEEK.map((weekday) => ({
  weekday,
  closed: true,
  opens: "",
  closes: "",
}));

const hhmm = (time: string | null) => (time ? String(time).slice(0, 5) : "");

/**
 * La ficha del negocio y su horario como los pide `update_business_profile`
 * (los opcionales vacíos van como texto vacío), para guardarla igual o con
 * otro horario.
 */
export function businessPayload(
  row: Record<string, unknown>,
  hours: readonly HoursRow[]
): Record<string, unknown> {
  return {
    ...row,
    founded_year: row.founded_year ?? "",
    lat: row.lat ?? "",
    lng: row.lng ?? "",
    hours: hours.map((h) => ({
      weekday: h.weekday,
      closed: h.closed,
      opens: hhmm(h.opens_at),
      closes: hhmm(h.closes_at),
    })),
  };
}

/** Si el horario ya abre los siete días todo el día (no hay nada que abrir). */
export function isAllDay(hours: readonly HoursRow[]): boolean {
  return (
    hours.length === WEEK.length &&
    hours.every(
      (h) => !h.closed && hhmm(h.opens_at) === "00:00" && hhmm(h.closes_at) === "00:00"
    )
  );
}

/** Solo el Supabase local de la CI o de la laptop (regla B13: lo global, nunca en otro). */
export function isLocalSupabase(url: string): boolean {
  try {
    return ["127.0.0.1", "localhost"].includes(new URL(url).hostname);
  } catch {
    return false;
  }
}
