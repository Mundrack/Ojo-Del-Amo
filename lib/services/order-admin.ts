import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import type { OrderStatus } from "@/lib/types";

/**
 * Cambios que el admin hace sobre un pedido desde su tarjeta (H17 parte
 * `OrderCard.tsx`). Cada cambio lleva la precondición de lo que la pantalla
 * vio: si otra pantalla ya lo movió, no se pisa (0 filas → `changed:
 * false`). El cobro y su reversión ya no van por aquí: desde 3.3 y 3.4 son
 * RPC (`payments.ts`) y la base rechaza el PATCH del cobro.
 */
export interface ChangeResult {
  changed: boolean;
  error: unknown;
}

/**
 * Cambia el estado de cocina solo si el pedido sigue en `from` y con la
 * revisión de los platos que vio la pantalla (`seenRevision`, la columna
 * `items_revision` que leyó). Si otra pantalla ya lo movió o le agregó,
 * quitó o rehízo un plato (D95, F-267), la base no cambia nada y `changed`
 * es false. Un rechazo de la base (por ejemplo, un paso fuera de orden, D52)
 * vuelve en `error`.
 */
export async function updateOrderStatus(
  orderId: string,
  from: OrderStatus,
  to: OrderStatus,
  seenRevision: number
): Promise<ChangeResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase
    .from("orders")
    .update({ status: to })
    .eq("id", orderId)
    .eq("status", from)
    .eq("items_revision", seenRevision)
    .select("id");
  return { changed: !!data && data.length > 0, error };
}
