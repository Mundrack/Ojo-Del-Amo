/**
 * La cola del SRI (fila 3.1, docs/22 §3.8): de dónde viene cada intento, el
 * tamaño de las tandas y cuándo se para. Puro (sin Deno ni red) para
 * probarlo con Vitest. Quién toma cada factura lo decide la base:
 * `sri_claim_invoices` la reserva con `for update skip locked`, así dos
 * corridas a la vez nunca mandan la misma. La Edge Function reserva de una
 * en una, justo antes de procesarla (revisión de 3.1): una reserva de toda la
 * tanda vencía antes de llegar a las últimas.
 */

/**
 * Lo que despertó un intento, como lo guarda
 * `electronic_invoice_attempts.origin` (el CHECK de la migración
 * 20261016010000; tests/unit/sri-xml.test.ts compara las dos listas).
 */
export const ATTEMPT_ORIGINS = ["cobro", "reloj", "manual", "reintento"] as const;
export type AttemptOrigin = (typeof ATTEMPT_ORIGINS)[number];

/** Quién pidió la corrida: el envío inmediato del cobro, el reloj de respaldo o una persona. */
export type SendTrigger = "cobro" | "reloj" | "manual";

/** La corrida: quién la pidió y, si fue una persona, su cuenta. */
export interface SendContext {
  trigger: SendTrigger;
  actor: string | null;
}

/**
 * Facturas por corrida de la cola (el reloj, el envío inmediato, «Procesar la
 * cola» y cada llamada de «Enviar todo lo pendiente»). Por el tope de CPU de
 * una Edge Function (2 s por petición): cada factura cuesta ~75 ms de CPU
 * (firma y RIDE, medido el 20-oct, docs/22 §3.8), y con 5 caben varias
 * corridas a la vez en el mismo worker. Con 10, el runtime local cortó dos
 * tandas simultáneas (503).
 */
export const QUEUE_BATCH = 5;
/**
 * La cola no empieza otra factura pasado este tiempo. Por debajo de los 30 s
 * que pg_net espera la respuesta (`c_timeout_ms` de jobs_post; el reloj y el
 * cobro llaman así), para que una corrida normal termine dentro de esa
 * espera; y con su última factura (dos tiempos límite del SRI, SRI_TIMEOUT_MS
 * de soap.ts, más el RIDE y el correo) dentro de los 150 s de una Edge
 * Function. tests/unit/sri-xml.test.ts compara los tres.
 */
export const QUEUE_BUDGET_MS = 20_000;
/** «Enviar todo lo pendiente» (una persona espera la respuesta): no se empieza otra pasado este tiempo. */
export const SEND_PENDING_BUDGET_MS = 25_000;

/** Lo que la cola manda: todavía sin respuesta final del SRI. */
export const QUEUED_STATUSES: readonly string[] = ["pendiente", "firmada", "recibida"];
/**
 * Devuelta o no autorizada: solo se reenvía cuando una persona la pide por su
 * id («Enviar»), después de corregirla (docs/22 §3.7).
 */
export const RESEND_STATUSES: readonly string[] = ["devuelta", "no_autorizada"];

/**
 * ¿Se firma y se manda? Se mira justo antes de firmar (revisión de 3.1): una
 * autorizada o anulada nunca vuelve a salir, aunque la reserva de otra
 * corrida haya vencido a mitad de camino. `explicit` = una persona la pidió
 * por su id.
 */
export function canSend(status: string, explicit: boolean): boolean {
  return (
    QUEUED_STATUSES.includes(status) || (explicit && RESEND_STATUSES.includes(status))
  );
}

/**
 * El despertador manda `origin: "cobro"` desde `sri_dispatch_now` (el envío
 * inmediato); `jobs_dispatch` (el reloj de respaldo) no manda nada.
 */
export function dispatchTrigger(origin: unknown): SendTrigger {
  return origin === "cobro" ? "cobro" : "reloj";
}

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/**
 * Las facturas que despertaron la corrida (`invoice_ids` de
 * `sri_dispatch_now`): se reservan antes que el resto de la cola. Lo que no
 * sea una lista de uuid se ignora; como mucho una tanda.
 */
export function dispatchIds(value: unknown): string[] {
  if (!Array.isArray(value)) return [];
  const ids = value.filter((v): v is string => typeof v === "string" && UUID.test(v));
  return [...new Set(ids)].slice(0, QUEUE_BATCH);
}

/**
 * Con qué origen sale el resto de la tanda: lo que no es del cobro que
 * despertó la corrida es la cola de respaldo, igual que con el reloj.
 */
export function fillTrigger(trigger: SendTrigger): SendTrigger {
  return trigger === "cobro" ? "reloj" : trigger;
}

/**
 * El origen de un intento: lo que pide una persona es «manual»; lo
 * automático (cobro o reloj) sobre una factura que ya tuvo intentos es un
 * «reintento».
 */
export function attemptOrigin(
  trigger: SendTrigger,
  previousAttempts: number
): AttemptOrigin {
  if (trigger === "manual") return "manual";
  return previousAttempts > 0 ? "reintento" : trigger;
}

/** El estado de una corrida para decidir si empieza otra factura. */
export interface RunState {
  done: number;
  max: number;
  elapsedMs: number;
  budgetMs: number;
  /** La última factura chocó con un corte (el SRI no respondió, sin firma vigente). */
  cut: boolean;
}

/**
 * ¿Se empieza otra factura? No pasado el tope ni el presupuesto de tiempo, y
 * no después de un corte: las demás chocarían con lo mismo y cargarían al
 * SRI (la corrida responde `stalled: true` y el reloj vuelve en un minuto).
 */
export function keepGoing(state: RunState): boolean {
  return !state.cut && state.done < state.max && state.elapsedMs < state.budgetMs;
}
