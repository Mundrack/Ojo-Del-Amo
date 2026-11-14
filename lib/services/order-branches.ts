import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import { parseOrderBranches, type OrderBranches } from "@/lib/order-branches-pure";

/**
 * Las sucursales del panel (D116, `my_order_branches`): dónde registra
 * pedidos la sesión y los nombres de las que ve. null si la base no
 * respondió o negó: «Nueva orden» sigue con la principal y la base decide.
 * Nunca lanza.
 */
export async function fetchOrderBranches(): Promise<OrderBranches | null> {
  try {
    const supabase = await loadBrowserClient();
    const { data, error } = await supabase.rpc("my_order_branches");
    return error ? null : parseOrderBranches(data);
  } catch {
    return null;
  }
}
