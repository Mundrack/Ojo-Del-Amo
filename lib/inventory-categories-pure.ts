/**
 * Las categorías del inventario (D110; revisión visual del 3-nov, hallazgo
 * 19). El valor que se guarda sigue siendo el código sin tildes de siempre
 * (`lacteos`, el de la semilla y de lo que ya existe: agrupa y se elige
 * igual); la pantalla muestra su nombre («Lácteos») desde
 * `admin.inventory.categories`. Una categoría que creó el dueño se muestra
 * tal como la escribió.
 */

/** Categorías por defecto siempre disponibles, con su nombre en messages. */
export const DEFAULT_INVENTORY_CATEGORIES = [
  "proteinas",
  "verduras",
  "frutas",
  "lacteos",
  "panaderia",
  "salsas",
  "bebidas",
  "cervezas",
  "licores",
  "empaques",
  "otros",
] as const;

/** La clave (relativa a `admin.inventory.categories`) del nombre de una categoría, o null. */
function inventoryCategoryKey(category: string): string | null {
  return (DEFAULT_INVENTORY_CATEGORIES as readonly string[]).includes(category)
    ? category
    : null;
}

/** El nombre de una categoría con el traductor de `admin.inventory.categories`. */
export function inventoryCategoryLabel(
  category: string,
  t: (key: string) => string
): string {
  const key = inventoryCategoryKey(category);
  return key ? t(key) : category;
}
