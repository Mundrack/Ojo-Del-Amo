/**
 * Validaciones puras de los formularios del panel (H06d, docs/21; hallazgos
 * validacion-entradas-4, -5 y -7 de docs/26). Sin React ni Supabase, para
 * probarlas: la base vuelve a validar (regla B12), pero el aviso inmediato
 * evita guardar un 0 por un campo vacío o perder un ingrediente en silencio.
 */

/** Cantidad de stock escrita a mano: número finito y no negativo, o `null`. */
export function parseQuantityInput(raw: string): number | null {
  const text = raw.trim();
  if (text === "") return null;
  const value = Number(text);
  return Number.isFinite(value) && value >= 0 ? value : null;
}

/** Un precio de la carta tiene que ser un número mayor que cero. */
export function isPositivePrice(raw: string | number): boolean {
  const text = String(raw).trim();
  if (text === "") return false;
  const value = Number(text);
  return Number.isFinite(value) && value > 0;
}

export interface RecipeRowInput {
  inventory_item_id: string;
  quantity_needed: number | string;
}

/**
 * Una receta se guarda completa o no se guarda: cada fila con su insumo y una
 * cantidad mayor que cero. Devuelve el índice de la primera fila a medias o
 * `-1` si todas están bien (sacar una fila se hace con «Quitar», no borrando
 * la cantidad).
 */
export function firstIncompleteRecipeRow(rows: RecipeRowInput[]): number {
  return rows.findIndex((r) => !r.inventory_item_id || !(Number(r.quantity_needed) > 0));
}
