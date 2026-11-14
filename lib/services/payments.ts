import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import {
  parseChargeRule,
  type ChargeBilling,
  type ChargeRule,
} from "@/lib/billing-rule-pure";
import { moneyText } from "@/lib/money-pure";
import type { ServiceResult } from "@/lib/services/settings";
import type { PaymentMethod, RpcResult } from "@/lib/types";

/**
 * Cobrar y revertir un cobro (filas 3.3 y 3.4 del plan de la fase 2): desde
 * la migración 20261016020000 el cobro tiene un solo camino, las RPC; el
 * PATCH directo de `orders.payment_status` lo rechaza la base
 * (`orders_action_guard`), también al dueño. Quien llama revisa `error` y
 * `result.ok` y muestra el `message` de la base tal cual (C5, C7).
 */

/**
 * El tope de consumidor final de un pedido guardado (`get_charge_rule`,
 * revisión de P2): el de su sucursal y el importe de su factura, la misma
 * regla que aplica `confirm_payment`. null si la base no respondió o el
 * pedido no es de quien cobra: el cuadro no bloquea nada y la base decide
 * igual al cobrar. Nunca lanza.
 */
export async function fetchChargeRule(orderId: string): Promise<ChargeRule | null> {
  try {
    const supabase = await loadBrowserClient();
    const { data, error } = await supabase.rpc("get_charge_rule", { p_order: orderId });
    return error ? null : parseChargeRule(data);
  } catch {
    return null;
  }
}

/** Lo que pide «Cobrar»: el pedido como lo vio la tarjeta, la forma de pago y el comprobante. */
export interface ChargeInput {
  orderId: string;
  /** F-249: el total que mostró «Cobrar»; si el pedido ya suma otra cosa, la base no cobra. */
  expectedTotal: number;
  /**
   * F-262 (D75): lo que faltaba cobrar al abrir «Cobrar» (el total menos lo
   * que pagó el anticipo de su reserva); si ya es otro, la base no cobra. null
   * si el cuadro no llegó a leerlo: rige solo `expectedTotal`.
   */
  expectedDue: number | null;
  /** La forma de pago con que se cobra; null = la del pedido. */
  method: Exclude<PaymentMethod, "pendiente"> | null;
  billing: ChargeBilling;
}

/**
 * Cobra un pedido pendiente (`confirm_payment`). La base revisa el permiso
 * en la sucursal, que siga pendiente (si otra pantalla ya lo cobró responde
 * `invalid_state`), que el total sea el que vio la caja (F-249: desde F-247
 * un ticket sin cobrar suma platos con «Cobrar» abierto; si cambió,
 * `invalid_state` con el total nuevo), lo que falta cobrar (F-262: en la
 * cuenta de una reserva, un pago del anticipo con el cuadro abierto lo
 * cambia), los datos de la factura y el tope de consumidor final
 * (`billing_required`); la factura sale en la misma transacción y la
 * respuesta trae su número (`number`) o, si no se pudo, `invoice_message`.
 */
export async function confirmPayment(input: ChargeInput): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const factura = input.billing.type === "factura";
  const { data, error } = await supabase.rpc("confirm_payment", {
    p: {
      order_id: input.orderId,
      from: "pendiente",
      // En texto con centavos: la base lo valida antes de castear (try_numeric).
      expected_total: moneyText(input.expectedTotal),
      // JSON null: la base lo salta (como antes de F-262).
      expected_due: input.expectedDue === null ? null : moneyText(input.expectedDue),
      payment_method: input.method,
      billing: {
        type: input.billing.type,
        id: factura ? input.billing.id.trim() : null,
        name: factura ? input.billing.name.trim() : null,
        email: factura ? input.billing.email.trim() || null : null,
        address: factura ? input.billing.address.trim() || null : null,
      },
    },
  });
  return { result: (data as RpcResult | null) ?? null, error };
}
