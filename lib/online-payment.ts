/**
 * 3b: la tarjeta en línea en este teléfono. Pagar (o volver a intentarlo
 * desde el seguimiento) pide el `client_ref` del pedido, que solo conoce el
 * navegador que lo creó: se guarda aquí al crearlo y se olvida con los
 * pedidos viejos. Todo falla en silencio: sin almacenamiento, el seguimiento
 * dice que se pague desde el teléfono donde se pidió.
 */
const KEY = "ojo_online_refs";
const MAX = 20;

interface OnlineRef {
  id: string;
  ref: string;
  at: string;
}

function read(): OnlineRef[] {
  try {
    const value: unknown = JSON.parse(window.localStorage.getItem(KEY) ?? "[]");
    return Array.isArray(value) ? (value as OnlineRef[]) : [];
  } catch {
    return [];
  }
}

/** Guarda el client_ref de un pedido que se paga con tarjeta en línea. */
export function rememberOnlinePayment(orderId: string, clientRef: string): void {
  try {
    const list = read().filter((r) => r.id !== orderId);
    list.unshift({ id: orderId, ref: clientRef, at: new Date().toISOString() });
    window.localStorage.setItem(KEY, JSON.stringify(list.slice(0, MAX)));
  } catch {
    /* sin almacenamiento */
  }
}

/** El client_ref de un pedido hecho en este teléfono, o null. */
export function onlinePaymentRef(orderId: string): string | null {
  return read().find((r) => r.id === orderId)?.ref ?? null;
}
