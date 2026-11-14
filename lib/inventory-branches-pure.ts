import type { StockItem } from "@/lib/inventory-pure";
import { parseUuid } from "@/lib/validation";

/**
 * El stock por sucursal en el panel (D117). Cada sucursal lleva su stock; la
 * pantalla de Inventario muestra el de una sucursal cuando la sesión ve dos o
 * más, o cuando no ve todo el negocio (`my_inventory_branches`): el dueño con
 * una sola sucursal ve todo como antes. Las
 * reglas viven en la base (`inventory_branch_stock`, `adjust_stock`,
 * `transfer_stock`); aquí solo se lee lo que respondió y se elige qué mostrar.
 */
export interface InventoryBranch {
  id: string;
  name: string;
  status: string;
  isDefault: boolean;
  entityId: string | null;
  /** La sesión lleva el inventario de esta sucursal (`inventory.manage`). */
  canManage: boolean;
}

export interface InventoryBranches {
  branches: InventoryBranch[];
  /** Ve todo el negocio. */
  all: boolean;
}

/** Lo que responde `my_inventory_branches()`; null si no sirve (la pantalla sigue como antes). */
export function parseInventoryBranches(raw: unknown): InventoryBranches | null {
  if (!raw || typeof raw !== "object") return null;
  const r = raw as { ok?: unknown; branches?: unknown; all?: unknown };
  if (r.ok !== true || !Array.isArray(r.branches)) return null;
  const branches: InventoryBranch[] = [];
  for (const b of r.branches as Record<string, unknown>[]) {
    const id = typeof b?.id === "string" ? parseUuid(b.id) : null;
    if (!id || typeof b.name !== "string") continue;
    branches.push({
      id,
      name: b.name,
      status: typeof b.status === "string" ? b.status : "",
      isDefault: b.is_default === true,
      entityId: typeof b.legal_entity_id === "string" ? b.legal_entity_id : null,
      canManage: b.can_manage === true,
    });
  }
  return { branches, all: r.all === true };
}

/**
 * Las sucursales con stock posible: una «cerrada» no tiene (no se cierra con
 * stock, `save_branch` v6), así que no aparece en el selector; su historia
 * sigue en Movimientos.
 */
export function stockBranches(list: InventoryBranches | null): InventoryBranch[] {
  return (list?.branches ?? []).filter((b) => b.status !== "closed");
}

/**
 * La sucursal que muestra la pantalla: la pedida en la dirección si la sesión
 * la ve; si no, la principal o la primera que ve. Quien ve todo el negocio con
 * una sola sucursal abierta (o sin respuesta) no elige ninguna: la pantalla
 * muestra el total, como antes de D117. Quien ve solo algunas sucursales
 * (`all` falso) siempre ve la de una: el total sale de `inventory_items`, que
 * solo lee quien tiene el permiso en todo el negocio, y su ajuste tiene que
 * ir a una sucursal que lleva.
 */
export function pickInventoryBranch(
  list: InventoryBranches | null,
  requested: string | null | undefined
): InventoryBranch | null {
  const open = stockBranches(list);
  if (open.length === 0 || (list?.all && open.length < 2)) return null;
  const wanted = parseUuid(requested ?? "");
  return open.find((b) => b.id === wanted) ?? open.find((b) => b.isDefault) ?? open[0];
}

/**
 * A dónde se puede trasladar desde `from`: otra sucursal de la misma empresa
 * (entidad legal), que no esté cerrada y donde la sesión lleva el inventario
 * (la base lo vuelve a exigir en `transfer_stock`). Desde una que no
 * administra, a ninguna.
 */
export function transferTargets(
  list: InventoryBranches | null,
  from: InventoryBranch | null
): InventoryBranch[] {
  if (!list || !from || !from.canManage) return [];
  return list.branches.filter(
    (b) =>
      b.id !== from.id &&
      b.canManage &&
      b.status !== "closed" &&
      b.entityId !== null &&
      b.entityId === from.entityId
  );
}

/**
 * El catálogo con lo de una sucursal (`inventory_branch_stock`): la cantidad,
 * el promedio y el mínimo que rige allí. null si la respuesta no sirve.
 */
export function parseBranchStock(raw: unknown): StockItem[] | null {
  if (!raw || typeof raw !== "object") return null;
  const r = raw as { ok?: unknown; items?: unknown };
  if (r.ok !== true || !Array.isArray(r.items)) return null;
  const rows: StockItem[] = [];
  for (const it of r.items as Record<string, unknown>[]) {
    if (typeof it?.id !== "string" || typeof it.name !== "string") continue;
    rows.push({
      id: it.id,
      name: it.name,
      unit: typeof it.unit === "string" ? it.unit : "",
      quantity: Number(it.quantity ?? 0),
      min_quantity: it.min_quantity == null ? null : Number(it.min_quantity),
      category: typeof it.category === "string" ? it.category : null,
      avg_cost: Number(it.avg_cost ?? 0),
      archived_at: typeof it.archived_at === "string" ? it.archived_at : null,
    });
  }
  return rows;
}
