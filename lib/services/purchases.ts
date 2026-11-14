import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import type { ExpenseScope, InventoryItem, RpcResult } from "@/lib/types";

/**
 * Compras desde el panel (H05). Las llamadas a Supabase viven aquí, no en
 * los componentes (regla del boy scout de docs/21). Todo lo que toca dinero
 * o inventario pasa por RPC del servidor.
 */

export interface PurchaseInput {
  itemName: string;
  inventoryItemId: string | null;
  quantity: number;
  unit: string;
  unitPrice: number;
  /** ISO UTC (ya convertido desde la hora de Ecuador). */
  purchasedAt: string;
  notes: string | null;
  scope: ExpenseScope;
  /** Sumar al inventario; el servidor lo ignora si la compra es del hogar. */
  applyStock: boolean;
  /** D117: la sucursal a cuyo stock entra (null: la principal; el hogar, siempre la principal). */
  branchId?: string | null;
}

/** Insumos para elegir en una compra, por categoría y nombre. */
export async function listInventoryForPurchase(): Promise<InventoryItem[]> {
  const supabase = await loadBrowserClient();
  const { data } = await supabase
    .from("inventory_items")
    .select(
      "id, name, unit, quantity, min_quantity, category, updated_at, purchase_unit, purchase_factor"
    )
    .is("archived_at", null)
    .order("category", { ascending: true })
    .order("name", { ascending: true });
  return (data ?? []) as InventoryItem[];
}

/** Registra la compra y, si corresponde, suma al inventario en la misma transacción. */
export async function registerPurchase(input: PurchaseInput) {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("register_purchase", {
    p: {
      item_name: input.itemName,
      inventory_item_id: input.inventoryItemId,
      quantity: input.quantity,
      unit: input.unit,
      unit_price: input.unitPrice,
      purchased_at: input.purchasedAt,
      notes: input.notes,
      scope: input.scope,
      ...(input.branchId ? { branch_id: input.branchId } : {}),
    },
    p_apply_stock: input.applyStock,
  });
  return { result: data as RpcResult | null, error };
}

/**
 * R6b-2: anula una compra con su motivo (`void_purchase`; nunca se borra):
 * devuelve al inventario lo que sumó y sale de Finanzas. El mensaje de la
 * base dice si el stock se devolvió.
 */
export async function voidPurchase(purchaseId: string, reason: string) {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("void_purchase", {
    p_purchase_id: purchaseId,
    p_reason: reason,
  });
  return { result: (data as RpcResult | null) ?? null, error };
}
