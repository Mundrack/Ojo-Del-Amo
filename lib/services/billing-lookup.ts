import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import { parseBuyerLookup, type BuyerData } from "@/lib/billing-lookup-pure";
import { failureMessage } from "@/lib/services/settings";
import type { RpcResult } from "@/lib/types";

/** Lo que respondió la consulta: el comprador, nadie o el mensaje para mostrar. */
export type BuyerLookupOutcome =
  | { kind: "found"; buyer: BuyerData }
  | { kind: "not_found" }
  | { kind: "failed"; message: string };

/**
 * Los datos de la última factura de un comprador por su cédula o RUC exactos
 * (`billing_buyer_lookup`, pedido del dueño del 28-oct). La base revisa el
 * permiso de cobrar, valida la identificación, aplica el tope por persona y
 * deja la consulta en la bitácora; aquí se revisan `error` y `result.ok`, y
 * si falló vuelve el `message` de la base tal cual (o el amable si no hubo
 * red). Nunca lanza.
 */
export async function lookupBillingBuyer(id: string): Promise<BuyerLookupOutcome> {
  try {
    const supabase = await loadBrowserClient();
    const { data, error } = await supabase.rpc("billing_buyer_lookup", { p_id: id });
    const result = (data as RpcResult | null) ?? null;
    const failure = failureMessage({ result, error });
    if (failure) return { kind: "failed", message: failure };
    const buyer = parseBuyerLookup(data);
    return buyer ? { kind: "found", buyer } : { kind: "not_found" };
  } catch (error) {
    return { kind: "failed", message: failureMessage({ result: null, error }) ?? "" };
  }
}
