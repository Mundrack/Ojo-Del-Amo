/**
 * Los avisos con el teléfono bloqueado (6.9): qué cambio del pedido avisa y
 * qué dice el aviso. Es la misma regla que el sonido del seguimiento (6.7,
 * `soundEventFor(kitchenStatusKey(…))`); `tests/unit/avisos-push.test.ts`
 * las compara para todos los estados y tipos de pedido.
 */

/** Los eventos que avisan, en el orden de `SOUND_EVENTS` (lib/order-sounds-pure.ts). */
export const PUSH_EVENTS = [
  "preparing",
  "on_the_way",
  "ready_for_pickup",
  "delivered",
  "cancelled",
  "paid",
] as const;
export type PushEvent = (typeof PUSH_EVENTS)[number];

/** Los eventos tras los que el pedido ya no cambia: después, la suscripción termina. */
export const FINAL_PUSH_EVENTS: readonly PushEvent[] = ["delivered", "cancelled"];

/** Lo que manda el disparador de la base al cambiar un pedido. */
export interface OrderChange {
  order_id: string;
  status: string;
  previous_status: string | null;
  payment_status: string | null;
  previous_payment_status: string | null;
}

/** El evento del estado de cocina o logística, como lo nombra el seguimiento. */
const STATUS_EVENTS: Record<string, PushEvent> = {
  preparando: "preparing",
  motorizado: "on_the_way",
  retirada: "ready_for_pickup",
  entregado: "delivered",
  // Un estado viejo que el seguimiento todavía lee como entregado.
  pagada: "delivered",
  cancelada: "cancelled",
};

/** El evento que avisa un cambio del pedido, o null si no cambió nada que se avise. */
export function pushEventFor(change: OrderChange): PushEvent | null {
  if (change.status !== change.previous_status && STATUS_EVENTS[change.status])
    return STATUS_EVENTS[change.status];
  if (change.payment_status === "pagada" && change.previous_payment_status !== "pagada")
    return "paid";
  return null;
}

/** Lo que muestra el teléfono: el nombre del negocio, el texto del evento y el pedido. */
export interface PushPayload {
  title: string;
  body: string;
  url: string;
  tag: string;
}

/**
 * El aviso de un evento con los textos que mandó el navegador al suscribirse
 * (en su idioma, de `messages/*.json`); null si no trae el de ese evento.
 */
export function pushPayload(
  orderId: string,
  event: PushEvent,
  title: string,
  texts: Record<string, unknown>
): PushPayload | null {
  const body = texts[event];
  if (typeof body !== "string" || !body.trim()) return null;
  return { title, body, url: `/pedido/${orderId}`, tag: `pedido-${orderId}` };
}
