/**
 * Reglas del inventario (H31b), sin Supabase ni React. Antes la página y cada
 * tarjeta tenían su propia copia de los rangos de alerta; ahora hay una sola.
 *
 * El mínimo efectivo de un insumo es el mayor entre el manual (`min_quantity`)
 * y el calculado: lo que piden las recetas de los platos multiplicado por el
 * objetivo de producción de cada uno (docs/04).
 */
import { csvNumber, csvSafeText } from "@/lib/csv-pure";
import { roundMoney } from "@/lib/money-pure";
import type { Recipe } from "@/lib/types";

export type StockLevel = "empty" | "critical" | "low" | "warning" | "ok";

/** Cantidad / mínimo por debajo de la cual el insumo está crítico (rojo). */
const CRITICAL_RATIO = 0.3;
/** …bajo (naranja). */
const LOW_RATIO = 0.7;
/** …en «ojo» (amarillo); desde aquí alcanza. */
const FULL_RATIO = 1;

/**
 * Una línea de receta: cuánto de un insumo lleva una unidad del plato. Desde
 * F-133 puede ser de la receta propia de una variante (`variant_key`) o de lo
 * que agrega el combo (`combo`); sin ninguna de las dos, es la del plato.
 */
export type RecipeLine = Pick<Recipe, "inventory_item_id" | "quantity_needed"> & {
  variant_key?: string | null;
  combo?: boolean;
};

/** F-133: la línea es de la receta del plato (ni de una variante ni del combo). */
function isBaseRecipe(r: RecipeLine): boolean {
  return !r.variant_key && !r.combo;
}

/** Plato con lo que necesita el panel de producción. */
export interface ProductionDish {
  id: string;
  name: string;
  category: string;
  target_batch: number | null;
  /** F-133: sus variantes, para la receta propia de cada una. */
  variants?: { key: string; label: string }[];
  /** F-133: si tiene combo (lo que agrega el combo). */
  has_combo?: boolean;
}

/** Insumo con lo que necesitan las cuentas. */
export interface StockItem {
  id: string;
  name: string;
  unit: string;
  quantity: number;
  min_quantity: number | null;
  category: string | null;
  /** H34: costo promedio ponderado vigente (0 si no se conoce). */
  avg_cost?: number;
  /** R6b: archivado (no se borra); null si está en uso. */
  archived_at?: string | null;
}

/** H34: los tipos de movimiento de inventario (`inventory_movements.kind`). */
export const MOVEMENT_KINDS = [
  "compra",
  "venta",
  "ajuste",
  "merma",
  "devolucion",
  "apertura",
  "cortesia",
  // D117: las dos patas de un traslado entre sucursales (transfer_stock).
  "traslado",
] as const;
export type MovementKind = (typeof MOVEMENT_KINDS)[number];

/** Una fila de `inventory_movements_list`. */
export interface InventoryMovement {
  id: number;
  at: string;
  item_id: string;
  item: string;
  unit: string;
  kind: MovementKind;
  quantity: number;
  unit_cost: number;
  total_cost: number;
  balance_after: number;
  avg_cost_after: number;
  purchase_id: string | null;
  order_id: string | null;
  reason: string | null;
  actor_email: string | null;
  /** D117: la sucursal cuyo stock movió y, si es un traslado, lo que une sus dos patas. */
  branch_id?: string;
  branch?: string | null;
  transfer_id?: string | null;
}

/** Lo que devuelve `inventory_valuation`. */
export interface InventoryValuation {
  total: number;
  items: number;
  without_cost: number;
}

export interface ProductionDraft {
  target: number;
  recipe: RecipeLine[];
}

export interface Requirement {
  id: string;
  /** `null` si la receta apunta a un insumo que ya no existe. */
  name: string | null;
  unit: string;
  needed: number;
  current: number;
  coverage: number;
  missing: number;
}

/** Nivel de alerta según cantidad / mínimo; sin mínimo solo importa si está en 0. */
export function stockLevel(quantity: number, minimum: number | null): StockLevel {
  if (quantity <= 0) return "empty";
  if (minimum == null || minimum <= 0) return "ok";
  const ratio = quantity / minimum;
  if (ratio < CRITICAL_RATIO) return "critical";
  if (ratio < LOW_RATIO) return "low";
  if (ratio < FULL_RATIO) return "warning";
  return "ok";
}

/** El mayor entre el mínimo manual y el calculado; `null` si ninguno pasa de 0. */
export function effectiveMinimum(manual: number | null, computed: number): number | null {
  return Math.max(manual ?? 0, computed) || null;
}

/**
 * Mínimo calculado por insumo: Σ cantidad de la receta × objetivo del plato.
 * El objetivo es por plato: cuenta la receta del plato, no las de sus
 * variantes ni la del combo (F-133).
 */
export function computedMinimums(
  recipes: (RecipeLine & { menu_item_id: string })[],
  dishes: ProductionDish[]
): Map<string, number> {
  const targets = new Map(dishes.map((d) => [d.id, Number(d.target_batch ?? 0)]));
  const out = new Map<string, number>();
  for (const r of recipes) {
    if (!isBaseRecipe(r)) continue;
    const target = targets.get(r.menu_item_id) ?? 0;
    if (target <= 0) continue;
    const need = Number(r.quantity_needed ?? 0) * target;
    if (!need) continue;
    out.set(r.inventory_item_id, (out.get(r.inventory_item_id) ?? 0) + need);
  }
  return out;
}

/** Recetas agrupadas por plato, para el panel de producción. */
export function recipesByDish(
  recipes: (RecipeLine & { menu_item_id: string })[]
): Record<string, RecipeLine[]> {
  const out: Record<string, RecipeLine[]> = {};
  for (const r of recipes) {
    (out[r.menu_item_id] ??= []).push({
      inventory_item_id: r.inventory_item_id,
      quantity_needed: r.quantity_needed,
      variant_key: r.variant_key ?? null,
      combo: !!r.combo,
    });
  }
  return out;
}

/** Insumos por categoría, en el orden en que llegan («otros» si no tiene). */
export function groupByCategory<T extends { category: string | null }>(
  items: T[]
): Map<string, T[]> {
  const out = new Map<string, T[]>();
  for (const it of items) {
    const key = it.category ?? "otros";
    out.set(key, [...(out.get(key) ?? []), it]);
  }
  return out;
}

/** Contadores de la cabecera: sin stock, crítico y bajo («bajo» suma también «ojo»). */
export function levelCounts(
  items: StockItem[],
  computed: Map<string, number>
): { empty: number; critical: number; low: number } {
  const counts = { empty: 0, critical: 0, low: 0 };
  for (const it of items) {
    const minimum = effectiveMinimum(it.min_quantity, computed.get(it.id) ?? 0);
    const level = stockLevel(Number(it.quantity ?? 0), minimum);
    if (level === "empty") counts.empty++;
    else if (level === "critical") counts.critical++;
    else if (level === "low" || level === "warning") counts.low++;
  }
  return counts;
}

/** Stock necesario para cumplir los objetivos en edición, de la peor cobertura a la mejor. */
export function productionRequirements(
  drafts: Record<string, ProductionDraft>,
  inventory: StockItem[]
): Requirement[] {
  const needed = new Map<string, number>();
  for (const draft of Object.values(drafts)) {
    if (draft.target <= 0) continue;
    for (const r of draft.recipe) {
      if (!r.inventory_item_id || !isBaseRecipe(r)) continue;
      const q = Number(r.quantity_needed || 0) * draft.target;
      needed.set(r.inventory_item_id, (needed.get(r.inventory_item_id) ?? 0) + q);
    }
  }
  return Array.from(needed, ([id, need]) => {
    const item = inventory.find((i) => i.id === id);
    const current = Number(item?.quantity ?? 0);
    return {
      id,
      name: item?.name ?? null,
      unit: item?.unit ?? "",
      needed: need,
      current,
      coverage: need > 0 ? current / need : Infinity,
      missing: Math.max(0, need - current),
    };
  }).sort((a, b) => a.coverage - b.coverage);
}

/** Color de la cobertura en la tabla de requerimientos. */
export function coverageTone(coverage: number): "ok" | "warn" | "danger" {
  if (coverage >= FULL_RATIO) return "ok";
  return coverage > 0 ? "warn" : "danger";
}

/** H34: lo que vale un insumo al costo promedio (0 si no se conoce). */
export function itemValue(item: Pick<StockItem, "quantity" | "avg_cost">): number {
  return Number(item.quantity ?? 0) * Number(item.avg_cost ?? 0);
}

/**
 * H34: el inventario valorado: la suma de cada insumo al costo promedio,
 * redondeada a centavos al final, como `inventory_valuation`
 * (`round(sum(quantity * avg_cost), 2)`). Redondear cada insumo antes de
 * sumar daba otra cifra que Movimientos (revisión visual del 3-nov).
 */
export function stockValue(items: Pick<StockItem, "quantity" | "avg_cost">[]): number {
  return roundMoney(items.reduce((sum, it) => sum + itemValue(it), 0));
}

/**
 * Un campo del CSV: entre comillas si lleva separador, comillas o saltos; el
 * texto, a salvo de las fórmulas (`csvSafeText`, F-288), y los números con la
 * coma decimal y los decimales de la base (`csvNumber`, D99).
 */
function csvField(value: string | number | null): string {
  if (value == null) return "";
  const text = typeof value === "string" ? csvSafeText(value) : csvNumber(value);
  return /[";\n\r]/.test(text) ? `"${text.replace(/"/g, '""')}"` : text;
}

/**
 * H34: los movimientos como CSV (separador «;» y coma decimal para que Excel
 * en español lo abra directo), con los tipos ya traducidos. Sin datos
 * personales: quién registró va por correo del panel, nunca un cliente.
 */
export function movementsCsv(
  rows: InventoryMovement[],
  kindLabels: Record<MovementKind, string>,
  header: string[],
  /** D117: con dos o más sucursales, la sucursal va después del insumo (y en `header`). */
  withBranch = false
): string {
  const lines = [header.map(csvField).join(";")];
  for (const r of rows) {
    lines.push(
      [
        r.at,
        r.item,
        ...(withBranch ? [r.branch ?? ""] : []),
        kindLabels[r.kind] ?? r.kind,
        r.quantity,
        r.unit,
        r.unit_cost,
        r.total_cost,
        r.balance_after,
        r.avg_cost_after,
        r.reason,
        r.actor_email,
      ]
        .map(csvField)
        .join(";")
    );
  }
  return lines.join("\n");
}
