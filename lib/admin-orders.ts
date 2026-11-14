import { createClient } from "@/lib/supabase/server";
import { logError } from "@/lib/log";
import { rowsOrDegraded, type RowsResult } from "@/lib/query-result";
import type { DeliveredOrder } from "@/lib/dispatch-pure";
import {
  applyOrdersCursor,
  applyOrdersFilter,
  ORDER_FIELDS,
  ORDERS_PAGE_SIZE,
  toOrdersPage,
  VISIBLE_TODAY_FIELD,
  type OrdersCursor,
  type OrdersFilter,
} from "@/lib/admin-orders-pure";
import {
  FAILED_ORDERS_KPIS,
  parseOrdersKpis,
  type OrdersKpis,
} from "@/lib/orders-kpis-pure";

/**
 * Lectura de Panel → Órdenes (solo servidor). Desde H33 la pestaña se filtra
 * en la consulta, se pagina por `created_at` y los indicadores se cuentan en
 * la base: antes se traían los últimos 200 pedidos y todo se calculaba sobre
 * esa ventana, así que «Sin pagar» o «Activas» mentían con más historial
 * (PERF-06 de docs/11). Un fallo deja `degraded` (regla C11).
 *
 * Desde 2.3 la lista trae solo lo de hoy, lo abierto de días anteriores y las
 * reservas que vienen (`VISIBLE_TODAY_FIELD`, la regla de la base). Al
 * personal la base ya no le da otra cosa de las tablas (desde B6.6, tampoco
 * con `orders.history`, que lee la vista `order_history`); el filtro es para
 * que el dueño vea lo mismo aquí y el historial en Gerencia → Órdenes. Un
 * pedido de cualquier día se abre por su id (`loadAdminOrder`).
 *
 * Desde 3.2 trae la etiqueta de su factura (`order_invoice_badge`: número y
 * estado, o «sin comprobante», sin datos del comprador) para todo el
 * personal que ve el pedido; antes la RLS de `electronic_invoices` solo se
 * la daba a quien puede ver facturas.
 */
const ORDER_INVOICES = "invoice_badge:order_invoice_badge";
/** P4b: la devolución pedida y pendiente (`order_refund_request`), para todo el personal. */
const ORDER_REFUND = "refund_request:order_refund_request";
/** P4c: si un cancelado se puede reactivar todavía (los primeros 30 minutos). */
const ORDER_UNDO = "can_undo:order_can_undo";
/**
 * F-93 (Q-B6.10: no): un pedido cobrado que pasó por «Entregado» no se
 * devuelve ni se anula, aunque vuelva a la cocina (`order_delivered_paid`).
 */
const ORDER_DELIVERED = "delivered_paid:order_delivered_paid";
/** F-140: si la anulación en PayPhone de un cobro devuelto está pendiente o va por transferencia. */
const ORDER_ONLINE_REVERSE = "online_reverse:order_online_reverse";
/** 6.4: a la transferencia de la web le falta su captura (la regla de la cocina). */
const ORDER_RECEIPT = "receipt_missing:order_receipt_missing";
/** P5: lo rehecho y las cortesías (la tarjeta muestra lo pendiente de rehacer). */
const ORDER_ADJUSTMENTS =
  "adjustments:order_adjustments(id, order_item_id, kind, quantity, reason_code, status, created_at)";
/** 6.1 B: la cuenta de su reserva, para llevar de la tarjeta a la reserva. */
const ORDER_RESERVATION =
  "reservation_account:reservation_accounts(name, reservation_id)";
/**
 * F-247 (28-oct): si quien mira puede agregarle platos a este ticket sin
 * cobrar (`order_accepts_items`: su permiso y la regla de la base); la
 * tarjeta muestra «Agregar platos» solo con true.
 */
const ORDER_ACCEPTS_ITEMS = "accepts_items:order_accepts_items";
const ORDER_SELECT = `${ORDER_FIELDS.join(", ")}, items:order_items(*), delivery:order_delivery(lat, lng, driver_id, driver_cost, dispatched_at, delivered_at, driver_paid_at), ${ORDER_INVOICES}, ${ORDER_REFUND}, ${ORDER_UNDO}, ${ORDER_DELIVERED}, ${ORDER_ONLINE_REVERSE}, ${ORDER_RECEIPT}, ${ORDER_ADJUSTMENTS}, ${ORDER_RESERVATION}, ${ORDER_ACCEPTS_ITEMS}`;

export interface OrdersPage extends RowsResult<DeliveredOrder> {
  /** Desde dónde sigue la lista si hay otra página; si no, null. */
  nextCursor: OrdersCursor | null;
}

/**
 * Una página de la pestaña pedida (de hoy, abiertas o reservas que vienen),
 * de la más nueva a la más vieja (por hora y, si empatan, por id).
 */
export async function loadAdminOrders(
  filter: OrdersFilter,
  before: OrdersCursor | null
): Promise<OrdersPage> {
  const supabase = await createClient();
  const query = applyOrdersCursor(
    applyOrdersFilter(
      supabase.from("orders").select(ORDER_SELECT).eq(VISIBLE_TODAY_FIELD, true),
      filter
    ),
    before
  );
  const result = await query
    .order("created_at", { ascending: false })
    .order("id", { ascending: false })
    .limit(ORDERS_PAGE_SIZE + 1);
  const page = rowsOrDegraded<DeliveredOrder>("ordenes", {
    data: result.data as DeliveredOrder[] | null,
    error: result.error,
  });
  return { ...page, ...toOrdersPage(page.rows) };
}

export interface SingleOrder {
  /** El pedido, o null si no existe o la base no se lo deja ver a quien pide. */
  order: DeliveredOrder | null;
  degraded: boolean;
}

/**
 * Un pedido por su id, con su tarjeta y sus acciones (revisión de 2.3): lo
 * abren el historial (Gerencia → Órdenes) y el inicio. Va SIN la regla del
 * día: la base decide quién lo lee (el dueño, todos; el personal con
 * `orders.view`, solo los de la regla: desde B6.6 `orders.history` ya no da
 * la fila entera de un pedido viejo) y vuelve a validar cada cambio. `id` ya
 * viene validado como uuid.
 */
export async function loadAdminOrder(id: string): Promise<SingleOrder> {
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("orders")
    .select(ORDER_SELECT)
    .eq("id", id)
    .maybeSingle();
  if (error) logError("ordenes.pedido", error);
  return { order: (data as DeliveredOrder | null) ?? null, degraded: !!error };
}

/**
 * Las cifras de la cabecera (D50, F-260): las cuenta la base en una sola
 * llamada (`orders_kpis`), sin el tope de 1 000 filas de PostgREST. Antes se
 * contaban aquí y «Ingresos hoy» sumaba `total` con el 10 % por hora de pago,
 * que no era la cifra de Finanzas. Se revisan `error` y `ok` (C5); un fallo
 * deja `degraded` (C11).
 */
export async function loadOrdersKpis(): Promise<OrdersKpis> {
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("orders_kpis");
  if (error) {
    logError("ordenes.indicadores", error);
    return FAILED_ORDERS_KPIS;
  }
  const kpis = parseOrdersKpis(data);
  if (kpis.degraded) logError("ordenes.indicadores", data);
  return kpis;
}
