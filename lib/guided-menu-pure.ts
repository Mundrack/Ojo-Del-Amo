import type { Allergen, Category, MenuItem, MenuVariant } from "@/lib/types";
import { CATEGORY_ORDER, isRegular } from "@/lib/menu-catalog";
import {
  modifierCount,
  type CartModifier,
  type MenuComponent,
} from "@/lib/customization-pure";

/**
 * La carta del pedido guiado (6.1 y 6.2, docs/42): cómo se agrupa, qué sale
 * en «Agrégale» y las capas en 2D de una hamburguesa (5.3) según lo que la
 * persona quita, agrega o pide extra. Sin React; el precio lo fija la base.
 */

/** «Extras para hamburguesas» sale solo dentro del plato («Agrégale»), no como categoría. */
const HIDDEN_CATEGORIES: readonly Category[] = ["extras"];

export interface MenuSection {
  category: Category;
  items: MenuItem[];
}

/**
 * Las secciones de la carta en su orden, sin las vacías ni las ocultas. Los
 * especiales para reservas solo salen en una reserva grande (`specialsOpen`) y
 * entonces van primero; si no, solo los que dicen «también en la carta normal».
 */
export function menuSections(items: MenuItem[], specialsOpen = false): MenuSection[] {
  const shown = items.filter((i) => i.is_active && (specialsOpen || isRegular(i)));
  const sections = CATEGORY_ORDER.filter((c) => !HIDDEN_CATEGORIES.includes(c))
    .map((category) => ({
      category,
      items: shown.filter((i) => i.category === category),
    }))
    .filter((s) => s.items.length > 0);
  const special = (s: MenuSection) => s.items.some((i) => i.reservation_only);
  return specialsOpen
    ? [...sections.filter(special), ...sections.filter((s) => !special(s))]
    : sections;
}

/** Lo que se puede agregar a un plato: productos simples (sin variantes ni alcohol) de las categorías de «Agrégale». */
export function addonItems(items: MenuItem[]): MenuItem[] {
  return items.filter(
    (i) =>
      i.is_addon === true &&
      i.is_active &&
      !i.is_alcohol &&
      !i.variants?.length &&
      typeof i.price === "number" &&
      i.price > 0
  );
}

/** ¿Las opciones del plato cuestan distinto? Entonces la carta dice «desde». */
export function hasPriceRange(item: Pick<MenuItem, "variants">): boolean {
  return new Set((item.variants ?? []).map((v) => v.price)).size > 1;
}

/** El precio más bajo del plato: «desde» si tiene variantes. */
export function fromPrice(item: Pick<MenuItem, "price" | "variants">): number {
  const prices = (item.variants ?? []).map((v) => v.price);
  return prices.length > 0 ? Math.min(...prices) : (item.price ?? 0);
}

// ------------------------------------------------------------ capas en 2D (5.3)
/** Cómo se dibuja cada capa. */
export type LayerKind =
  | "bun_bottom"
  | "bun_top"
  | "patty_lamb"
  | "patty_beef"
  | "chicken"
  | "cheddar"
  | "provolone"
  | "bacon"
  | "lettuce"
  | "onion"
  | "pineapple"
  | "egg"
  | "avocado"
  | "sauce_house"
  | "sauce_dark"
  | "sauce_red"
  | "sauce_mustard"
  | "generic";

/** Una capa del dibujo, de abajo hacia arriba. */
export interface Layer {
  kind: LayerKind;
  /** El nombre que se ve al separar las capas. */
  label: string;
}

/** La clave de capa del kit 3D (docs/dueno/3d) → cómo se dibuja en 2D. */
const LAYER_KINDS: Record<string, LayerKind> = {
  pan_abajo: "bun_bottom",
  pan_arriba: "bun_top",
  carne_cordero: "patty_lamb",
  carne_res: "patty_beef",
  carne_smash: "patty_beef",
  pollo: "chicken",
  queso_cheddar: "cheddar",
  queso_provolone: "provolone",
  tocino: "bacon",
  lechuga: "lettuce",
  cebolla_caramelizada: "onion",
  pina: "pineapple",
  huevo: "egg",
  aguacate: "avocado",
  salsa_casa: "sauce_house",
  salsa_jack: "sauce_dark",
  salsa_bbq: "sauce_red",
  salsa_honey_mustard: "sauce_mustard",
};

/** Las carnes que se repiten con «Doble» y «Triple». */
const PATTY_KINDS: readonly LayerKind[] = ["patty_lamb", "patty_beef", "chicken"];
const PATTIES_BY_VARIANT: Record<string, number> = { doble: 2, triple: 3 };

/** Lo de «Agrégale» que va dentro de la hamburguesa, por el nombre del producto (A-1). */
const ADDON_LAYERS: Record<string, LayerKind> = {
  huevo: "egg",
  tocino: "bacon",
  queso: "cheddar",
  pina: "pineapple",
  "pina a la parrilla": "pineapple",
  aguacate: "avocado",
};

function normalize(name: string): string {
  return name
    .normalize("NFD")
    .replace(/\p{Diacritic}/gu, "")
    .trim()
    .toLowerCase();
}

function layerKind(layerKey: string | null): LayerKind | null {
  if (!layerKey) return null;
  return LAYER_KINDS[layerKey] ?? "generic";
}

/** ¿El plato se puede dibujar por capas? (Sus ingredientes tienen capa y hay pan.) */
export function hasLayers(components: MenuComponent[] = []): boolean {
  return components.some((c) => layerKind(c.layer_key) === "bun_top");
}

/**
 * Las capas que se ven con los cambios de la persona: lo quitado no está,
 * cada extra repite la capa, «Doble» y «Triple» repiten la carne y lo de
 * «Agrégale» que va dentro (huevo, tocino, queso, piña, aguacate) entra justo
 * debajo de la tapa.
 */
export function burgerLayers(
  components: MenuComponent[],
  modifiers: CartModifier[],
  variant: MenuVariant | null,
  addons: { name: string; label: string }[] = []
): Layer[] {
  const sorted = [...components].sort((a, b) => a.sort_order - b.sort_order);
  const patties = PATTIES_BY_VARIANT[variant?.key ?? ""] ?? 1;
  const layers: Layer[] = [];
  let top: Layer | null = null;
  for (const c of sorted) {
    const kind = layerKind(c.layer_key);
    if (!kind) continue;
    const included =
      (c.default_included && modifierCount(modifiers, c.id, "remove") === 0) ||
      modifierCount(modifiers, c.id, "add") > 0;
    if (!included) continue;
    if (kind === "bun_top") {
      top = { kind, label: c.name };
      continue;
    }
    const times =
      (PATTY_KINDS.includes(kind) ? patties : 1) +
      modifierCount(modifiers, c.id, "extra");
    for (let i = 0; i < times; i++) layers.push({ kind, label: c.name });
  }
  for (const a of addons) {
    const kind = ADDON_LAYERS[normalize(a.name)];
    if (kind) layers.push({ kind, label: a.label });
  }
  if (top) layers.push(top);
  return layers;
}

/** Los alérgenos de un ingrediente que la persona marcó para este plato. */
export function riskyAllergens(
  c: Pick<MenuComponent, "allergens">,
  marked: Allergen[]
): Allergen[] {
  return c.allergens.filter((a) => marked.includes(a));
}
