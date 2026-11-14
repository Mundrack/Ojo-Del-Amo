import type { Order, OrderStatus } from "@/lib/types";
import { toEcuadorDateKey } from "@/lib/utils";
import { parseUuid } from "@/lib/validation";

/**
 * Reglas de Panel → Órdenes sin base (H33): qué pestaña pidió la dirección,
 * desde dónde sigue la lista y en qué orden se ven las activas. La consulta
 * vive en `lib/admin-orders.ts`; esto se prueba solo. Desde 2.3 Órdenes
 * muestra solo lo de hoy, lo abierto de días anteriores y las reservas que
 * vienen. Esa regla vive en la base (`order_visible_without_history`, la
 * misma que usan las policies) y la pantalla la pide como columna calculada
 * (`VISIBLE_TODAY_FIELD`); el historial completo está en Gerencia → Órdenes
 * (`lib/order-history.ts`); cada fila abre aquí su pedido (`orderHref`).
 */

/** Ruta de Panel → Órdenes. */
export const ORDERS_PATH = "/admin/ordenes";

/**
 * Columna calculada de PostgREST con la regla de 2.3: hoy (día de Órdenes),
 * o abierto, o reserva que viene. Filtrar por `eq.true` deja que la base use
 * sus índices (`docs/02`, «Órdenes de hoy e historial»).
 */
export const VISIBLE_TODAY_FIELD = "order_visible_without_history";

/**
 * Hora de Quito en que cambia el día de Órdenes (revisión de 2.3): hasta las
 * 05:59 siguen a la vista los pedidos de ayer, así el turno de la noche
 * corrige lo que cerró antes de medianoche. La base la usa en
 * `orders_day_start` («6 hours»); una unitaria compara las dos.
 */
export const ORDERS_DAY_CHANGE_HOUR = 6;

/** «06:00»: la hora del cambio de día como se muestra en Órdenes. */
export const ORDERS_DAY_CHANGE_LABEL = `${String(ORDERS_DAY_CHANGE_HOUR).padStart(2, "0")}:00`;

/** Pestañas de `?estado=`. Sin valor o con uno desconocido: «activas». */
export const ORDERS_FILTERS = [
  "activas",
  "nuevas",
  "preparando",
  "camino",
  "entregadas",
  "sin_pagar",
  "pagadas",
  "canceladas",
  "todas",
] as const;
export type OrdersFilter = (typeof ORDERS_FILTERS)[number];

/** 6.1 B: el valor de `?estado=` de la pestaña Reservas de Órdenes. */
export const RESERVATIONS_TAB = "reservas";

/** 6.1 B: dirección de la pestaña Reservas, o de una reserva. */
export function reservationsHref(id?: string): string {
  return id
    ? `${ORDERS_PATH}?estado=${RESERVATIONS_TAB}&reserva=${id}`
    : `${ORDERS_PATH}?estado=${RESERVATIONS_TAB}`;
}

/** Estados de cocina que siguen abiertos (los valores del enum `order_status`). */
export const KITCHEN_OPEN: readonly OrderStatus[] = [
  "nueva",
  "preparando",
  "motorizado",
  "retirada",
];

/** Cuántas órdenes trae cada página de la lista. */
export const ORDERS_PAGE_SIZE = 50;

/** Columnas de `orders` que usa el panel: las del tipo `Order`, ni una más. */
export const ORDER_FIELDS = [
  "id",
  "customer_name",
  "customer_phone",
  "customer_id",
  "order_type",
  "status",
  "payment_status",
  "payment_method",
  // 3b: se paga con tarjeta en línea (PayPhone).
  "online_payment",
  "subtotal",
  "total",
  "notes",
  "reservation_at",
  "address",
  "delivery_reference",
  "delivery_distance_km",
  "delivery_fee",
  "delivery_fee_source",
  "service_charge",
  "people_count",
  "table_number",
  "paid_at",
  "billing_type",
  "billing_name",
  "billing_id",
  "billing_email",
  "billing_address",
  "payment_verified_at",
  "payment_receipt_url",
  "receipt_deadline_at",
  "consent_version",
  "consent_at",
  "allergy_notes",
  "health_consent_at",
  "anonymized_at",
  "cancel_kind",
  "cancel_reason_code",
  "not_picked_up_at",
  "items_revision",
  "branch_id", // D117: agregar platos mira las porciones de su stock.
  "created_at",
] as const satisfies readonly (keyof Order)[];

/**
 * La pestaña pedida, o `fallback` si no es una de las conocidas: «activas» en
 * Órdenes y «todas» en el historial (2.3).
 */
export function parseOrdersFilter(
  value: string | undefined | null,
  fallback: OrdersFilter = "activas"
): OrdersFilter {
  return (ORDERS_FILTERS as readonly string[]).includes(value ?? "")
    ? (value as OrdersFilter)
    : fallback;
}

/**
 * Dirección de una pestaña de Órdenes (fila 2.2: enlaces en vez de botones,
 * así el selector del celular y las filas de la PC llevan al mismo lugar).
 * Conserva el resto de la consulta actual, como el botón de antes; quita `estado` para
 * «activas» (la de siempre) y siempre quita `antes`: la página anterior era
 * de otra pestaña y se vuelve a la primera (H33).
 */
export function ordersFilterHref(query: string, filter: OrdersFilter): string {
  const params = new URLSearchParams(query);
  if (filter === "activas") params.delete("estado");
  else params.set("estado", filter);
  params.delete("antes");
  const rest = params.toString();
  return rest ? `/admin/ordenes?${rest}` : "/admin/ordenes";
}

/** «Activa»: no cancelada y con cocina abierta o sin pagar (la `or` de PostgREST). */
export const ACTIVE_OR = `status.in.(${KITCHEN_OPEN.join(",")}),payment_status.neq.pagada`;

/** Lo que una consulta de pedidos necesita para filtrar por pestaña (PostgREST). */
export interface FilterableOrdersQuery<Q> {
  filter(column: string, operator: string, value: unknown): Q;
  or(filters: string): Q;
}

/**
 * Aplica la pestaña a una consulta de `orders`: la usan Órdenes y el
 * historial (2.3), así «Sin pagar» o «En camino» dicen lo mismo en las dos
 * pantallas. «todas» no filtra.
 */
export function applyOrdersFilter<Q extends FilterableOrdersQuery<Q>>(
  query: Q,
  filter: OrdersFilter
): Q {
  switch (filter) {
    case "nuevas":
      return query.filter("status", "eq", "nueva");
    case "preparando":
      return query.filter("status", "eq", "preparando");
    case "camino":
      return query.filter("status", "in", "(motorizado,retirada)");
    case "entregadas":
      return query.filter("status", "eq", "entregado");
    case "sin_pagar":
      return query
        .filter("payment_status", "neq", "pagada")
        .filter("status", "neq", "cancelada");
    case "pagadas":
      return query.filter("payment_status", "eq", "pagada");
    case "canceladas":
      return query.filter("status", "eq", "cancelada");
    case "activas":
      return query.filter("status", "neq", "cancelada").or(ACTIVE_OR);
    default:
      return query;
  }
}

/**
 * true si el pedido se creó antes de `todayKey` (día de Quito, `AAAA-MM-DD`):
 * Órdenes le pone su fecha a la vista (2.3). Una fecha que no se puede leer
 * cuenta como de hoy (sin marca).
 */
export function isFromPreviousDay(createdAt: string, todayKey: string): boolean {
  const date = new Date(createdAt);
  if (Number.isNaN(date.getTime())) return false;
  return toEcuadorDateKey(date) < todayKey;
}

/** Formato de `created_at` que manda PostgREST (con zona horaria). */
const TIMESTAMP = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{1,6})?(Z|[+-]\d{2}:\d{2})$/;

/** Separa la hora del id en el cursor de la dirección (no aparece en ninguno de los dos). */
const CURSOR_SEPARATOR = "_";

/**
 * Cursor de la lista (H33; el id desde la revisión de 2.3): la hora y el id
 * de la última orden de la página anterior. Las listas se ordenan por
 * `created_at` y después por `id`, así dos pedidos con la misma hora (la
 * semilla de demostración los guarda al minuto) no se saltan en el borde de
 * una página.
 */
export interface OrdersCursor {
  /** `created_at` de la última orden vista. */
  at: string;
  /** Su id; null en una dirección de antes (solo la hora). */
  id: string | null;
}

/**
 * El cursor `?antes=` (`<hora>_<id>`, o solo la hora), o null si no es
 * válido. Viene de la dirección: se valida antes de mandarlo a la consulta
 * (regla S11).
 */
export function parseOrdersCursor(value: string | null | undefined): OrdersCursor | null {
  if (!value) return null;
  const cut = value.indexOf(CURSOR_SEPARATOR);
  const at = cut === -1 ? value : value.slice(0, cut);
  if (!TIMESTAMP.test(at) || Number.isNaN(Date.parse(at))) return null;
  if (cut === -1) return { at, id: null };
  const id = parseUuid(value.slice(cut + 1));
  return id ? { at, id } : null;
}

/** El cursor como va en `?antes=`. */
export function formatOrdersCursor(cursor: OrdersCursor): string {
  return cursor.id ? `${cursor.at}${CURSOR_SEPARATOR}${cursor.id}` : cursor.at;
}

/**
 * Sigue la lista después del cursor: lo más viejo que su hora o, con la misma
 * hora, un id menor (el mismo orden de la consulta: `created_at` y `id`, los
 * dos de mayor a menor). Los valores van entre comillas para PostgREST.
 */
export function applyOrdersCursor<Q extends FilterableOrdersQuery<Q>>(
  query: Q,
  cursor: OrdersCursor | null
): Q {
  if (!cursor) return query;
  if (!cursor.id) return query.filter("created_at", "lt", cursor.at);
  return query.or(
    `created_at.lt."${cursor.at}",and(created_at.eq."${cursor.at}",id.lt.${cursor.id})`
  );
}

/** Lo mínimo de una fila para armar el cursor. */
interface CursorRow {
  id: string;
  created_at: string;
}

/**
 * Una página a partir de lo que trajo la consulta, que pide una fila de más
 * (`ORDERS_PAGE_SIZE + 1`): si llegó, hay otra página y el cursor es la
 * última que se muestra. Así la última página nunca sale vacía.
 */
export function toOrdersPage<T extends CursorRow>(
  rows: T[]
): { rows: T[]; nextCursor: OrdersCursor | null } {
  const page = rows.slice(0, ORDERS_PAGE_SIZE);
  const last = page.at(-1);
  return {
    rows: page,
    nextCursor:
      rows.length > ORDERS_PAGE_SIZE && last
        ? { at: last.created_at, id: last.id }
        : null,
  };
}

/** La tarjeta de un pedido en Órdenes (desde el historial o el inicio). */
export function orderHref(id: string): string {
  return `${ORDERS_PATH}?pedido=${encodeURIComponent(id)}`;
}

const KITCHEN_PRIORITY: Record<string, number> = {
  nueva: 0,
  preparando: 1,
  motorizado: 2,
  retirada: 2,
  entregado: 3,
};
const LAST = 9;

/** Activas: primero lo que falta preparar, después lo que va en camino. */
export function sortByKitchenPriority<T extends { status: string }>(orders: T[]): T[] {
  return [...orders].sort(
    (a, b) => (KITCHEN_PRIORITY[a.status] ?? LAST) - (KITCHEN_PRIORITY[b.status] ?? LAST)
  );
}
