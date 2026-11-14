/**
 * Seguimiento de pedidos para clientes (con o sin cuenta).
 *
 * - Los pedidos hechos en este dispositivo se recuerdan en localStorage
 *   (`ojo_tracked_orders`) para que un invitado pueda volver a verlos.
 * - `ojo_order_notif_state` guarda el último estado conocido de cada pedido
 *   para avisar SOLO cuando algo cambió (y no repetir avisos entre páginas).
 * - Los datos frescos llegan por la RPC `track_orders_v2(uuid[])` (SECURITY DEFINER:
 *   quien tenga el id o el enlace del pedido lo consulta sin abrir `orders` al público).
 */
import { parseUuid } from "@/lib/validation";
import { DAY_MS } from "@/lib/time-pure";

export interface TrackedOrderItem {
  name: string;
  variant_label: string | null;
  /** H28: «sin lechuga · + huevo», en el idioma en que lo guardó la cocina. */
  modifiers_label?: string | null;
  quantity: number;
  unit_price: number;
  subtotal: number;
  combo: boolean;
}

export interface TrackedOrder {
  id: string;
  created_at: string;
  order_type: string;
  status: string;
  payment_status: string | null;
  payment_method: string | null;
  payment_verified_at: string | null;
  total: number;
  table_number: number | null;
  reservation_at: string | null;
  people_count: number | null;
  customer_name: string;
  items: TrackedOrderItem[];
  /** 3b: se paga con tarjeta en línea, y cómo va el último intento. */
  online_payment?: boolean;
  online_status?: string | null;
  /** 6.1 B: la cuenta de su reserva, cómo va el anticipo, lo pagado y lo que falta. */
  reservation?: TrackedReservation | null;
  /** 6.4: si ya subió la captura (nunca la URL) y hasta cuándo puede subirla. */
  has_receipt?: boolean;
  receipt_deadline_at?: string | null;
  /** B6.6 (R1): pagado y nunca retirado; el local lo cerró como «No retirado». */
  not_picked_up?: boolean;
}

type AdvanceShown = "verificado" | "por_verificar" | "rechazado" | "pendiente";
/** La cuenta de una reserva tal como la da `track_orders_v2` (6.1 B). */
export interface TrackedReservation {
  account: string;
  accounts: number;
  status: string;
  advance: AdvanceShown | "devuelto" | "retenido"; // F-194: devuelto o «No llegó»
  paid: number;
  due: number;
  /** 6.4: el anticipo se paga por transferencia desde la web, y hasta cuándo subir su captura. */
  advance_online?: boolean;
  receipt_deadline_at?: string | null;
  /** 6.4 (F-84): cuánto transferir de anticipo (todo o la mitad de la reserva). */
  advance_expected?: number | null;
}

const TRACKED_KEY = "ojo_tracked_orders";
const NOTIF_KEY = "ojo_order_notif_state";
const MAX_TRACKED = 20;
const TRACKED_TTL_MS = 30 * DAY_MS; // 30 días
const ACTIVE_WINDOW_MS = 3 * DAY_MS; // 3 días para polling

interface TrackedRef {
  id: string;
  at: string; // ISO de cuando se creó
}

function readJSON<T>(key: string, fallback: T): T {
  if (typeof window === "undefined") return fallback;
  try {
    const raw = window.localStorage.getItem(key);
    return raw ? (JSON.parse(raw) as T) : fallback;
  } catch {
    return fallback;
  }
}

function writeJSON(key: string, value: unknown) {
  if (typeof window === "undefined") return;
  try {
    window.localStorage.setItem(key, JSON.stringify(value));
  } catch {
    // storage lleno o bloqueado — no es crítico
  }
}

/**
 * Lo guardado en localStorage es entrada no confiable (regla S11): solo pasan
 * uuids reales con fecha válida y vigente, y como máximo MAX_TRACKED. Un id
 * corrupto ya no tumba la consulta de todos los pedidos (hallazgo
 * rutas-errores-14 de docs/26).
 */
function readTracked(): TrackedRef[] {
  const raw = readJSON<unknown>(TRACKED_KEY, []);
  if (!Array.isArray(raw)) return [];
  const cutoff = Date.now() - TRACKED_TTL_MS;
  const out: TrackedRef[] = [];
  for (const entry of raw) {
    if (!entry || typeof entry !== "object") continue;
    const { id, at } = entry as Record<string, unknown>;
    const uuid = typeof id === "string" ? parseUuid(id) : null;
    const t = typeof at === "string" ? Date.parse(at) : NaN;
    if (!uuid || !Number.isFinite(t) || t < cutoff) continue;
    if (out.some((r) => r.id === uuid)) continue;
    out.push({ id: uuid, at: at as string });
    if (out.length >= MAX_TRACKED) break;
  }
  return out;
}

/** Recuerda un pedido recién creado en este dispositivo (más nuevo primero). */
export function rememberOrder(id: string) {
  const list = readTracked().filter((r) => r.id !== id);
  list.unshift({ id, at: new Date().toISOString() });
  writeJSON(TRACKED_KEY, list.slice(0, MAX_TRACKED));
  // Baseline del estado para no notificar el estado inicial
  setNotifBaseline(id, "nueva", "pendiente");
}

/** Ids de pedidos recordados en este dispositivo, más nuevos primero. */
export function trackedOrderIds(): string[] {
  return readTracked().map((r) => r.id);
}

/** Ids recientes (últimos 3 días) — los únicos que vale la pena pollear. */
export function activeTrackedIds(): string[] {
  const cutoff = Date.now() - ACTIVE_WINDOW_MS;
  return readTracked()
    .filter((r) => Date.parse(r.at) >= cutoff)
    .map((r) => r.id);
}

type NotifState = Record<string, { s: string; p: string }>;

/** El último estado y pago que este dispositivo vio de cada pedido. */
export function getNotifBaseline(): NotifState {
  return readJSON<NotifState>(NOTIF_KEY, {});
}

/** Guarda el último estado y pago vistos de un pedido (se conservan los 60 más recientes). */
export function setNotifBaseline(id: string, status: string, payment: string) {
  const map = getNotifBaseline();
  map[id] = { s: status, p: payment };
  // Evita que el mapa crezca sin límite
  const keys = Object.keys(map);
  if (keys.length > 60) {
    for (const k of keys.slice(0, keys.length - 60)) delete map[k];
  }
  writeJSON(NOTIF_KEY, map);
}

/** ¿El pedido ya terminó su ciclo? (no hay más cambios que avisar) */
export function isFinalStatus(status: string): boolean {
  return status === "entregado" || status === "cancelada" || status === "pagada";
}

/**
 * Las etiquetas visibles viven en `messages/*.json` (docs/20). Estas funciones
 * solo deciden QUÉ clave corresponde a cada estado; el componente la traduce
 * con `useTranslations("tracking")`.
 */
export type KitchenStatusKey =
  | "received"
  | "preparing"
  | "on_the_way"
  | "ready_for_pickup"
  | "delivered"
  | "completed"
  | "cancelled"
  | "not_picked_up"
  | "unknown";

/** Clave (`tracking.status.*`) del estado; «No retirado» (B6.6, R1) si trae la marca. */
export function kitchenStatusKey(
  status: string,
  orderType?: string,
  notPickedUp?: boolean | null
): KitchenStatusKey {
  if (notPickedUp && status === "entregado") return "not_picked_up";
  switch (status) {
    case "nueva":
    case "pendiente":
      return "received";
    case "preparando":
      return "preparing";
    case "motorizado":
      return "on_the_way";
    case "retirada":
      return "ready_for_pickup";
    case "entregado":
    case "pagada": // legacy
      return orderType === "reserva" ? "completed" : "delivered";
    case "cancelada":
      return "cancelled";
    default:
      return "unknown";
  }
}

export type PaymentStatusKey =
  | "paid"
  | "refunded"
  | "verifying"
  | "pay_on_delivery"
  | "pay_on_site"
  | "pay_online"
  | "pending";

/**
 * Clave (`tracking.payment.*`) del estado del pago. La tarjeta pendiente se
 * paga con el datáfono del local (1.7): «Pagas en el local», no «Pago
 * pendiente».
 */
export function paymentStatusKey(
  paymentStatus: string | null,
  paymentMethod: string | null,
  online = false
): PaymentStatusKey {
  if (paymentStatus === "pagada") return "paid";
  if (paymentStatus === "reembolsada") return "refunded";
  // 3b: la tarjeta en línea pendiente se paga en PayPhone, no en el local.
  if (online && paymentMethod === "tarjeta") return "pay_online";
  if (paymentMethod === "transferencia") return "verifying";
  if (paymentMethod === "efectivo") return "pay_on_delivery";
  if (paymentMethod === "tarjeta") return "pay_on_site";
  return "pending";
}

/**
 * ¿La vista del cliente muestra la etiqueta del pago? Nunca en un pedido
 * cancelado. En una reserva solo si se paga por transferencia (desde 1.7,
 * toda reserva web paga el total así) o si el pago ya se cerró: las reservas
 * de antes y las del panel van «pendiente» y ahí la etiqueta no dice nada.
 */
export function showsPaymentBadge(
  order: Pick<
    TrackedOrder,
    "status" | "order_type" | "payment_status" | "payment_method" | "reservation"
  >
): boolean {
  if (order.status === "cancelada") return false;
  if (order.order_type !== "reserva") return true;
  // 6.1 B: la cuenta de una reserva se paga en el local; su anticipo lo cuenta su recuadro.
  if (order.reservation && order.payment_status === "pendiente") return false;
  return (
    order.payment_method === "transferencia" ||
    order.payment_status === "pagada" ||
    order.payment_status === "reembolsada"
  );
}

export type OrderTypeKey =
  "restaurant" | "delivery" | "takeaway" | "reservation" | "unknown";

/** Clave (`tracking.type.*`) del tipo de pedido. */
export function orderTypeKey(t: string): OrderTypeKey {
  switch (t) {
    case "restaurante":
      return "restaurant";
    case "domicilio":
      return "delivery";
    case "para_llevar":
      return "takeaway";
    case "reserva":
      return "reservation";
    default:
      return "unknown";
  }
}

/** Código corto legible del pedido (últimos 6 del uuid, en mayúsculas). */
export function shortCode(id: string): string {
  return id.replace(/-/g, "").slice(-6).toUpperCase();
}

/** Notificación del navegador (si el usuario dio permiso). */
export function browserNotify(title: string, body: string) {
  if (typeof window === "undefined" || !("Notification" in window)) return;
  if (Notification.permission !== "granted") return;
  try {
    new Notification(title, { body });
  } catch {
    // algunos navegadores móviles lanzan si no hay service worker — ignorar
  }
  try {
    navigator.vibrate?.(200);
  } catch {
    /* no-op */
  }
}
