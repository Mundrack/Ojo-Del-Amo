import type { Category, MenuItem } from "./types";

/**
 * El nombre en español de cada categoría de la carta: el respaldo cuando
 * `messages` no trae la categoría (`categories.*`, B7.6). El panel la nombra
 * con `tc.has(c) ? tc(c) : CATEGORY_LABELS[c]` (Carta, el formulario del plato
 * y «Nueva orden»). El orden de aparición es `CATEGORY_ORDER`, abajo; desde
 * H31b la carta de respaldo vive en `lib/menu-fallback.ts`.
 */
export const CATEGORY_LABELS: Record<Category, string> = {
  especiales_reserva: "Especiales para reservas",
  especialidades: "Especialidades de la Casa",
  tradicion: "Tradición Ecuatoriana",
  parrilla: "Parrilla",
  entradas: "Entradas",
  hamburguesas_cordero: "Hamburguesas de Cordero",
  hamburguesas_res: "Hamburguesas de Res",
  hamburguesas_pollo: "Hamburguesas de Pollo",
  menu_infantil: "Menú Infantil",
  extras: "Extras para hamburguesas",
  porciones: "Porciones",
  bebidas: "Bebidas",
  cocteles: "Cócteles y Vinos",
  cervezas: "Cervezas",
  micheladas: "Micheladas",
};

/**
 * 6.1: ¿sale en la carta normal? Lo de una categoría «solo para reservas
 * grandes» no, salvo que el plato diga «también en la carta normal». La regla
 * de verdad la aplica `create_order` (item_not_available).
 */
export function isRegular(
  item: Pick<MenuItem, "reservation_only" | "also_regular">
): boolean {
  return !item.reservation_only || item.also_regular === true;
}

/** La carta normal: sin los especiales que son solo para reservas grandes. */
export function regularMenu<
  T extends Pick<MenuItem, "reservation_only" | "also_regular">,
>(items: T[]): T[] {
  return items.filter(isRegular);
}

export const CATEGORY_ORDER: Category[] = [
  "especiales_reserva",
  "especialidades",
  "tradicion",
  "parrilla",
  "entradas",
  "hamburguesas_cordero",
  "hamburguesas_res",
  "hamburguesas_pollo",
  "menu_infantil",
  "extras",
  "porciones",
  "bebidas",
  "cocteles",
  "cervezas",
  "micheladas",
];

/** Platos agrupados por categoría en el orden de la carta (sin categorías vacías). */
export function groupByCategory(items: MenuItem[]) {
  const grouped = new Map<Category, MenuItem[]>();
  for (const cat of CATEGORY_ORDER) grouped.set(cat, []);
  for (const item of items) {
    if (!grouped.has(item.category)) grouped.set(item.category, []);
    grouped.get(item.category)!.push(item);
  }
  for (const [k, arr] of grouped) {
    arr.sort((a, b) => a.sort_order - b.sort_order);
    if (arr.length === 0) grouped.delete(k);
  }
  return grouped;
}
