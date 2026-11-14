import { parseOrderHours, type OrderHours } from "@/lib/order-hours-pure";
import { callRpc } from "@/lib/services/rpc";

/**
 * El horario de una sucursal (D123, `order_hours_status`): sin `branchId`,
 * la principal; con `at` (ISO), el de esa hora, para una reserva. null si la
 * base no respondió o no se entiende: la web sigue sin aviso y la base
 * decide al crear el pedido. Nunca lanza.
 */
export async function fetchOrderHours(
  branchId: string | null,
  at: string | null = null
): Promise<OrderHours | null> {
  try {
    const { result, error } = await callRpc("order_hours_status", {
      p: { ...(branchId ? { branch_id: branchId } : {}), ...(at ? { at } : {}) },
    });
    return error ? null : parseOrderHours(result);
  } catch {
    return null;
  }
}
