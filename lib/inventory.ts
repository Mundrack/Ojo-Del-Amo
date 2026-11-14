import { createClient } from "@/lib/supabase/server";
import { logError } from "@/lib/log";
import { rowsOrDegraded } from "@/lib/query-result";
import {
  parseProductionPossible,
  type ProductionPossible,
} from "@/lib/production-possible-pure";
import type { MenuVariant } from "@/lib/types";
import {
  parseBranchStock,
  parseInventoryBranches,
  pickInventoryBranch,
  type InventoryBranch,
  type InventoryBranches,
} from "@/lib/inventory-branches-pure";
import type {
  InventoryMovement,
  InventoryValuation,
  MovementKind,
  ProductionDish,
  RecipeLine,
  StockItem,
} from "@/lib/inventory-pure";

/**
 * Lectura de la pantalla de Inventario (H31b, solo servidor): insumos, los
 * platos activos con su objetivo de producción y las recetas. Desde H34
 * también el libro de movimientos y el inventario valorado. Nunca lanza:
 * si una consulta falla, `degraded` es true y la página lo avisa (regla C11).
 */
export interface InventoryPageData {
  items: StockItem[];
  /** R6b: los insumos archivados (no se borran), para restaurarlos. */
  archived: StockItem[];
  dishes: ProductionDish[];
  recipes: (RecipeLine & { menu_item_id: string })[];
  degraded: boolean;
  /** D117: las sucursales que la sesión ve (null si la base no respondió). */
  branches: InventoryBranches | null;
  /** D117: la sucursal que se muestra; null si la sesión ve todo el negocio y hay una sola (el total, como antes). */
  branch: InventoryBranch | null;
}

/**
 * Insumos, platos activos y recetas de la pantalla de Inventario. Desde D117,
 * con dos o más sucursales a la vista (o sin ver todo el negocio), la
 * cantidad, el promedio y el mínimo son los de la sucursal elegida
 * (`?sucursal=`; si no, la principal o la primera que ve).
 */
export async function loadInventoryPage(
  branchParam?: string | null
): Promise<InventoryPageData> {
  const supabase = await createClient();
  const [itemsResult, dishesResult, recipesResult, branchesResult] = await Promise.all([
    supabase
      .from("inventory_items")
      .select(
        "id, name, unit, quantity, min_quantity, category, avg_cost, archived_at, purchase_unit, purchase_factor"
      )
      .order("category", { ascending: true })
      .order("name", { ascending: true }),
    supabase
      .from("menu_items")
      .select("id, name, category, target_batch, variants, combo_extra_price")
      .eq("is_active", true)
      .order("sort_order", { ascending: true }),
    supabase
      .from("recipes")
      .select("menu_item_id, inventory_item_id, quantity_needed, variant_key, is_combo"),
    supabase.rpc("my_inventory_branches"),
  ]);
  const branches = parseInventoryBranches(branchesResult.data);
  const branch = pickInventoryBranch(branches, branchParam);
  let branchRows: StockItem[] | null = null;
  if (branch) {
    const res = await supabase.rpc("inventory_branch_stock", {
      p: { branch: branch.id },
    });
    branchRows = res.error ? null : parseBranchStock(res.data);
    if (res.error) logError("inventario.sucursal", res.error);
  }
  // D128: la unidad de compra es del insumo (no de la sucursal): se suma a
  // los saldos de la sucursal desde la lista de insumos.
  const packs = new Map(
    (itemsResult.data ?? []).map((i) => [
      i.id,
      { purchase_unit: i.purchase_unit, purchase_factor: i.purchase_factor },
    ])
  );
  const items = branchRows
    ? { rows: branchRows.map((r) => ({ ...r, ...packs.get(r.id) })), degraded: false }
    : rowsOrDegraded("inventario", itemsResult);
  const dishes = rowsOrDegraded("inventario.menu", dishesResult);
  const recipes = rowsOrDegraded("inventario.recetas", recipesResult);
  return {
    items: items.rows.filter((i) => !i.archived_at),
    archived: items.rows.filter((i) => !!i.archived_at),
    // F-133: sus variantes y si tiene combo, para sus recetas propias.
    dishes: dishes.rows.map(({ variants, combo_extra_price, ...d }) => ({
      ...d,
      variants: (Array.isArray(variants)
        ? (variants as unknown as MenuVariant[])
        : []
      ).map((v) => ({
        key: v.key,
        label: v.label,
      })),
      has_combo: Number(combo_extra_price ?? 0) > 0,
    })),
    recipes: recipes.rows.map(({ is_combo, ...r }) => ({ ...r, combo: !!is_combo })),
    degraded:
      items.degraded || dishes.degraded || recipes.degraded || (!!branch && !branchRows),
    branches,
    branch,
  };
}

export interface MovementFilters {
  item: string | null;
  /** D117: la sucursal (null: todas las que la sesión ve). */
  branch?: string | null;
  kind: MovementKind | null;
  from: string | null;
  to: string | null;
}

export interface MovementsPageData {
  rows: InventoryMovement[];
  hasMore: boolean;
  valuation: InventoryValuation | null;
  items: { id: string; name: string }[];
  degraded: boolean;
  message?: string;
  /** D117: las sucursales que la sesión ve; con dos o más, el libro dice la de cada fila. */
  branches: InventoryBranch[];
}

/** H34: el libro de movimientos con filtros, el inventario valorado y los insumos del selector. */
export async function loadInventoryMovements(
  f: MovementFilters
): Promise<MovementsPageData> {
  const empty: MovementsPageData = {
    rows: [],
    hasMore: false,
    valuation: null,
    items: [],
    degraded: true,
    branches: [],
  };
  try {
    const supabase = await createClient();
    const [list, valuation, items, branches] = await Promise.all([
      supabase.rpc("inventory_movements_list", {
        p: {
          item: f.item,
          kind: f.kind,
          from: f.from,
          to: f.to,
          branch: f.branch ?? null,
        },
      }),
      supabase.rpc("inventory_valuation"),
      supabase.from("inventory_items").select("id, name").order("name"),
      supabase.rpc("my_inventory_branches"),
    ]);
    if (list.error) throw list.error;
    const r = list.data as {
      ok?: boolean;
      message?: string;
      data?: InventoryMovement[];
      has_more?: boolean;
    } | null;
    if (!r?.ok) return { ...empty, message: r?.message };
    const v = valuation.data as ({ ok?: boolean } & InventoryValuation) | null;
    return {
      rows: r.data ?? [],
      hasMore: r.has_more === true,
      valuation: v?.ok
        ? {
            total: Number(v.total),
            items: Number(v.items),
            without_cost: Number(v.without_cost),
          }
        : null,
      items: items.data ?? [],
      degraded: Boolean(valuation.error || items.error),
      branches: parseInventoryBranches(branches.data)?.branches ?? [],
    };
  } catch (err) {
    logError("inventario.movimientos", err);
    return empty;
  }
}

export interface ProductionPossibleResult {
  data: ProductionPossible | null;
  /** La base no respondió o respondió algo sin forma: la pantalla avisa (C11). */
  degraded: boolean;
  /** El `message` de la base cuando dijo que no (se muestra tal cual). */
  message?: string;
}

/**
 * D48: la producción posible con el stock de hoy (Inventario → Producción
 * posible y la tarjeta de Finanzas → Resumen). La cifra la calcula la base;
 * nunca lanza.
 */
export async function loadProductionPossible(): Promise<ProductionPossibleResult> {
  try {
    const supabase = await createClient();
    const { data, error } = await supabase.rpc("inventory_production_possible", {});
    if (error) throw error;
    const r = data as { ok?: boolean; message?: string } | null;
    if (r?.ok !== true) return { data: null, degraded: !r?.message, message: r?.message };
    const parsed = parseProductionPossible(r);
    if (!parsed)
      throw new Error("inventory_production_possible: respuesta sin forma conocida");
    return { data: parsed, degraded: false };
  } catch (err) {
    logError("inventario.produccion", err);
    return { data: null, degraded: true };
  }
}
