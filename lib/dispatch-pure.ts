/**
 * Envíos asistidos (H17, docs/21): qué se puede despachar, los enlaces a
 * Google Maps y Waze y el mensaje para el motorizado. Módulo puro y probado:
 * lo usan la tarjeta del pedido y Configuración → Envíos.
 *
 * El mensaje solo lleva el código corto, la dirección, la referencia, el
 * enlace al pin, el monto y la forma de pago. **Nunca** cédula, alergias ni
 * datos de factura (minimización: el motorizado es un tercero).
 */
import { shortCode } from "@/lib/order-tracking";
import type { WithReceiptMissing } from "@/lib/receipt-later-pure";
import type { Order } from "@/lib/types";
import { formatMoney } from "@/lib/utils";

/** Datos de `order_delivery` que necesita el panel (ubicación y despacho). */
export interface OrderDelivery {
  lat: number | null;
  lng: number | null;
  driver_id: string | null;
  driver_cost: number | null;
  dispatched_at: string | null;
  delivered_at: string | null;
  driver_paid_at: string | null;
}

/** Pedido del panel con su fila de `order_delivery` (H15a y H17), si la tiene. */
/** El pedido del panel con su envío y, desde 6.4, si le falta la captura. */
export type DeliveredOrder = Order & {
  delivery?: OrderDelivery | null;
} & WithReceiptMissing;

export interface DispatchDriver {
  id: string;
  alias: string;
  phone: string;
  active: boolean;
}

/** Lo que la página de órdenes carga una vez si `module_envios` está encendido. */
export interface DispatchContext {
  drivers: DispatchDriver[];
  template: string;
}

/**
 * El despacho que ve la tarjeta (H17; D118): si `module_envios` está
 * encendido (un domicilio sale a «En camino» solo con `dispatch_order`, y la
 * base no deja dárselo por la API) y, solo para el dueño, los motorizados y
 * la plantilla del panel de envío. `degraded`: es el dueño y su panel no se
 * pudo leer (C11: fallo ≠ «no es tuyo»).
 */
export interface DispatchState {
  enabled: boolean;
  context: DispatchContext | null;
  degraded: boolean;
}

/**
 * El estado del despacho a partir del interruptor y de lo que se leyó: el
 * panel solo para el dueño, y `degraded` si es el dueño y su lectura falló
 * (`context` null). Sin Envíos, nada.
 */
export function dispatchState(
  enabled: boolean,
  admin: boolean,
  context: DispatchContext | null
): DispatchState {
  if (!enabled) return { enabled: false, context: null, degraded: false };
  const own = admin ? context : null;
  return { enabled: true, context: own, degraded: admin && own === null };
}

/** Lo que la tarjeta de un domicilio muestra del despacho (D118). */
export type DispatchView = "panel" | "owner_only" | "load_failed";

/**
 * El panel de envío si lo tiene (el dueño, en todo domicilio); si no, en un
 * domicilio que todavía sale, el aviso de que lo despacha el administrador
 * o, para el dueño cuyo panel no se pudo leer, el error de carga. Sin Envíos
 * o en otro tipo, nada (`null`).
 */
export function dispatchView(
  dispatch: DispatchState | null,
  order: { order_type: string; status: string } & WithReceiptMissing
): DispatchView | null {
  if (order.order_type !== "domicilio" || dispatch?.enabled !== true) return null;
  if (dispatch.context) return "panel";
  if (!canDispatch(order)) return null;
  return dispatch.degraded ? "load_failed" : "owner_only";
}

/** Igual que la migración (`delivery_message_template` por defecto). */
export const DEFAULT_DELIVERY_TEMPLATE =
  "Pedido {codigo}: {direccion}{referencia}. Ubicación: {mapa}. Cobrar {monto} ({pago}).";
/** Tope del costo por envío, igual que `dispatch_order` y el CHECK de la base. */
export const MAX_DRIVER_COST = 1000;
/** Marcadores que acepta la plantilla (los mismos que valida `validate_app_setting`). */
export const TEMPLATE_PLACEHOLDERS = [
  "codigo",
  "direccion",
  "referencia",
  "mapa",
  "monto",
  "pago",
] as const;
/** Plazo de los motorizados desactivados (DR20 provisional): mismos topes que la base. */
export const DRIVER_RETENTION_LIMITS = { min: 7, max: 365 } as const;
export const DEFAULT_DRIVER_RETENTION_DAYS = 30;

/**
 * Igual que `dispatch_order`: solo domicilio y desde «nueva» o «preparando».
 * Desde 6.4, no sin la captura de la transferencia (la base no deja salir el
 * pedido: `receipt_missing`, F-89).
 */
export function canDispatch(
  order: { order_type: string; status: string } & WithReceiptMissing
): boolean {
  return (
    order.order_type === "domicilio" &&
    (order.status === "nueva" || order.status === "preparando") &&
    !order.receipt_missing
  );
}

type Place = Pick<OrderDelivery, "lat" | "lng"> | null | undefined;

function hasPin(place: Place): place is { lat: number; lng: number } {
  return place?.lat != null && place?.lng != null;
}

/** Google Maps: el pin si lo hay; si no, el texto de la dirección. */
export function mapsHref(place: Place, address: string | null): string | null {
  if (hasPin(place)) {
    return `https://www.google.com/maps/search/?api=1&query=${place.lat},${place.lng}`;
  }
  const text = address?.trim();
  return text
    ? `https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(text)}`
    : null;
}

/** Waze con navegación: el pin si lo hay; si no, el texto de la dirección. */
export function wazeHref(place: Place, address: string | null): string | null {
  if (hasPin(place))
    return `https://waze.com/ul?ll=${place.lat},${place.lng}&navigate=yes`;
  const text = address?.trim();
  return text ? `https://waze.com/ul?q=${encodeURIComponent(text)}&navigate=yes` : null;
}

/** Solo lo que el mensaje puede usar: así no hay forma de colar otro dato. */
export interface MessageOrder {
  id: string;
  address: string | null;
  delivery_reference: string | null;
  total: number;
  payment_method: string | null;
  payment_status: string | null;
  delivery?: Place;
}

const PAYMENT_LABEL: Record<string, string> = {
  efectivo: "efectivo",
  transferencia: "transferencia",
  tarjeta: "tarjeta",
};

/** Mensaje para el motorizado a partir de la plantilla de Configuración → Envíos. */
export function driverMessage(template: string, order: MessageOrder): string {
  const paid = order.payment_status === "pagada";
  const method = PAYMENT_LABEL[order.payment_method ?? ""] ?? "por definir";
  const values: Record<(typeof TEMPLATE_PLACEHOLDERS)[number], string> = {
    codigo: shortCode(order.id),
    direccion: order.address?.trim() ?? "",
    referencia: order.delivery_reference?.trim()
      ? ` (ref.: ${order.delivery_reference.trim()})`
      : "",
    mapa: mapsHref(order.delivery, order.address) ?? "",
    // En español, como el resto de la plantilla («por definir», «ya pagado»).
    monto: formatMoney(paid ? 0 : Number(order.total), "es"),
    pago: `${method}, ${paid ? "ya pagado" : "por cobrar"}`,
  };
  return template.replace(
    /\{(codigo|direccion|referencia|mapa|monto|pago)\}/g,
    (_, key: keyof typeof values) => values[key]
  );
}
