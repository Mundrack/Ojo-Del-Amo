import type { OrderStatus } from "@/lib/types";

/**
 * «Volver a la cocina» (F-46, B6.6): lo que la tarjeta ofrece. La regla vive
 * en `reopen_order` (v3, D94) y la base la vuelve a exigir; aquí solo lo que
 * la pantalla necesita para no ofrecer un botón que la base rechaza.
 */

/** Lo entregado, listo para retirar o en camino. */
const REOPENABLE: readonly OrderStatus[] = ["entregado", "retirada", "motorizado"];
/** D94 (F-268): un domicilio en estos estados ya salió con el motorizado. */
const LEFT_WITH_DRIVER: readonly OrderStatus[] = ["motorizado", "entregado"];

/**
 * Si la tarjeta ofrece «Volver a la cocina» para este pedido: entregado,
 * listo o en camino, que no se cerró como «No retirado» y, desde D94, que no
 * sea un domicilio que ya salió («En camino» o entregado: se entrega lo que
 * se pidió, respuesta 6 del dueño). El permiso y la pausa por una devolución
 * los mira la tarjeta. Sin efectos; nunca lanza.
 */
export function canReopenToKitchen(order: {
  order_type: string;
  status: OrderStatus;
  not_picked_up_at?: string | null;
}): boolean {
  if (!REOPENABLE.includes(order.status) || order.not_picked_up_at) return false;
  return !(order.order_type === "domicilio" && LEFT_WITH_DRIVER.includes(order.status));
}
