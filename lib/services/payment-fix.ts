import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import type { ServiceResult } from "@/lib/services/settings";
import type { RpcResult } from "@/lib/types";

/** Lo que pide «Corregir el cobro» (D100): el pedido, la forma correcta y qué pasó. */
export interface PaymentFixInput {
  orderId: string;
  newMethod: string;
  note: string;
}

/**
 * Paso 1 de «Corregir el cobro» (D100, F-256): la caja lo pide con SU sesión
 * del panel (`request_payment_fix`), como revertir un cobro. La base toma esa
 * sesión como quien pide y fija qué turno de caja se afecta; responde
 * `request_id` y el caso de la factura (`case`). Lo autoriza otra persona,
 * o el dueño, con `decideRefund` (tipo `payment_fix`). El error del
 * transporte llega en `error` y el de la base en `result`.
 */
export async function requestPaymentFix(input: PaymentFixInput): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("request_payment_fix", {
    p: {
      order_id: input.orderId,
      new_method: input.newMethod,
      note: input.note.trim(),
    },
  });
  return { result: (data as RpcResult | null) ?? null, error };
}
