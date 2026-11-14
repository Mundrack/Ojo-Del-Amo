import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import type { IsolatedClient } from "@/lib/services/isolated-auth";
import { authorizedRpc } from "@/lib/services/authorize";
import type { AdjustInput } from "@/lib/services/order-adjust";
import type { ServiceResult } from "@/lib/services/settings";
import type { RpcResult } from "@/lib/types";

/**
 * Quitar un plato de un pedido: cobrado, con su devolución en dos pasos (P6a)
 * o, sin cobrar, el registrado por error o el que salió y el cliente no se
 * queda (D62). Aparte de `order-adjust.ts` por su tamaño (C1: con las dos
 * funciones pasaba de 300 líneas). La base decide todo y devuelve su
 * `message`.
 */

/** «Quitar un plato» (P6a): la línea y cuántas unidades, con el motivo de la lista. */
export interface RemovalInput extends AdjustInput {
  itemId: string;
  quantity: number;
}

/**
 * Paso 1 de quitar un plato con su devolución (P6a, R3): la caja lo pide con
 * SU sesión (`request_item_removal`); lo autoriza otra persona con
 * `decideRefund`. La base calcula el monto y de qué turno sale el efectivo.
 */
export async function requestItemRemoval(input: RemovalInput): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("request_item_removal", {
    p: {
      order_id: input.orderId,
      item_id: input.itemId,
      quantity: input.quantity,
      reason_code: input.reasonCode,
      note: input.note.trim() || null,
    },
  });
  return { result: (data as RpcResult | null) ?? null, error };
}

/**
 * «Quitar un plato sin cobrar» (D62): la línea, cuántas unidades, el motivo
 * (uno de `UNPAID_REMOVAL_REASONS`) y la nota.
 */
export type UnpaidRemovalInput = RemovalInput;

/**
 * D62 (F-254; respuesta del dueño del 30-oct): quita unidades de un plato de
 * una orden sin cobrar (`remove_unpaid_item`), con el cliente de QUIEN
 * AUTORIZA y su contraseña de hace menos de 5 minutos. Con «Error al
 * registrar el pedido» el insumo vuelve sin merma y, con la cocina empezada,
 * la base exige al dueño; con «Salió otro plato» lo usado queda como merma y
 * basta quien anula. Bajan el subtotal, el servicio y el total; la base
 * decide todo y devuelve su `message` (y `waste`).
 */
export function removeUnpaidItem(
  client: IsolatedClient,
  input: UnpaidRemovalInput
): Promise<ServiceResult> {
  return authorizedRpc(client, "remove_unpaid_item", {
    p: {
      order_id: input.orderId,
      item_id: input.itemId,
      quantity: input.quantity,
      reason_code: input.reasonCode,
      note: input.note.trim() || null,
    },
  });
}
