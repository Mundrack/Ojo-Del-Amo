import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import type { RecipeLine } from "@/lib/inventory-pure";
import type { ServiceResult } from "@/lib/services/rpc";
import type { RpcResult } from "@/lib/types";

/**
 * Escrituras del inventario desde el panel (H31b). Escriben el dueño y, desde
 * DR34, `inventory.manage` (sus policies por permiso); la receta con su
 * objetivo va en una transacción (`set_recipe`). Desde H34 la cantidad en
 * stock no se edita directo: un ajuste o una merma son movimientos
 * (`adjust_stock`; la merma, con su motivo). Quien llama revisa `error` (y
 * `result.ok` en la RPC) y muestra el `message` del servidor.
 */
export interface WriteResult {
  error: unknown;
}

export interface NewInventoryItem {
  name: string;
  unit: string;
  quantity: number;
  min_quantity: number | null;
  category: string | null;
  image_url: string | null;
  /** D128: la unidad de compra y cuánto trae (las dos o ninguna; la base lo valida). */
  purchase_unit?: string | null;
  purchase_factor?: number | null;
}

/** Alta de un insumo (con stock inicial, la base registra su apertura). */
export async function createInventoryItem(item: NewInventoryItem): Promise<WriteResult> {
  const supabase = await loadBrowserClient();
  const { error } = await supabase.from("inventory_items").insert(item);
  return { error };
}

async function adjust(p: {
  id: string;
  kind: "ajuste" | "merma";
  quantity: number;
  reason: string;
  /** D117: la sucursal (sin ella, la principal). */
  branch_id?: string;
}): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("adjust_stock", { p });
  return { result: (data as RpcResult | null) ?? null, error };
}

/** Cantidad real contada a mano (H34: un movimiento de ajuste por la diferencia). */
export function updateInventoryQuantity(
  id: string,
  quantity: number,
  reason = "",
  branchId?: string | null
): Promise<ServiceResult> {
  return adjust({
    id,
    kind: "ajuste",
    quantity,
    reason,
    ...(branchId ? { branch_id: branchId } : {}),
  });
}

/** Lo que se perdió o se dañó (H34: una merma, siempre con motivo). */
export function registerStockWaste(
  id: string,
  quantity: number,
  reason: string,
  branchId?: string | null
): Promise<ServiceResult> {
  return adjust({
    id,
    kind: "merma",
    quantity,
    reason,
    ...(branchId ? { branch_id: branchId } : {}),
  });
}

/**
 * D117: traslada stock de un insumo entre dos sucursales de la misma empresa
 * (`transfer_stock`: al costo, con motivo y bitácora; la base exige el
 * permiso en las dos y que haya stock en el origen).
 */
export async function transferStock(p: {
  item: string;
  from_branch: string;
  to_branch: string;
  quantity: number;
  reason: string;
}): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("transfer_stock", { p });
  return { result: (data as RpcResult | null) ?? null, error };
}

/** Alerta manual: desde qué cantidad avisar (`null` la quita). */
export async function updateInventoryMinimum(
  id: string,
  minimum: number | null
): Promise<WriteResult> {
  const supabase = await loadBrowserClient();
  const { error } = await supabase
    .from("inventory_items")
    .update({ min_quantity: minimum, updated_at: new Date().toISOString() })
    .eq("id", id);
  return { error };
}

/**
 * D128: la unidad en que se compra un insumo y cuánto trae (null las quita).
 * La base exige las dos o ninguna, el factor mayor que 0 y otra unidad que la
 * del insumo (`inventory_items_purchase_unit_check`); las compras ya hechas
 * guardan su propio factor.
 */
export async function updateInventoryPurchaseUnit(
  id: string,
  purchaseUnit: string | null,
  purchaseFactor: number | null
): Promise<WriteResult> {
  const supabase = await loadBrowserClient();
  const { error } = await supabase
    .from("inventory_items")
    .update({ purchase_unit: purchaseUnit, purchase_factor: purchaseFactor })
    .eq("id", id);
  return { error };
}

/**
 * R6b: archiva o restaura un insumo (nunca se borra: se perdería su
 * historial de movimientos). Si está en la receta de un plato vigente, la
 * base no lo archiva y dice en cuál. La fecha la pone la base.
 */
export async function archiveInventoryItem(
  id: string,
  archived: boolean
): Promise<WriteResult> {
  const supabase = await loadBrowserClient();
  const { error } = await supabase
    .from("inventory_items")
    .update({ archived_at: archived ? new Date().toISOString() : null })
    .eq("id", id);
  return { error };
}

/** Objetivo de producción y receta completa de un plato, en una sola transacción. */
export async function saveRecipe(
  menuItemId: string,
  target: number,
  rows: RecipeLine[]
): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("set_recipe", {
    p_menu_item_id: menuItemId,
    p_target_batch: Math.max(0, Math.floor(target)),
    // F-133: cada fila con su variante y si es del combo; set_recipe reemplaza todas.
    p_rows: rows.map((r) => ({
      inventory_item_id: r.inventory_item_id,
      quantity_needed: Number(r.quantity_needed),
      variant_key: r.variant_key ?? null,
      combo: !!r.combo,
    })),
  });
  return { result: (data as RpcResult | null) ?? null, error };
}
