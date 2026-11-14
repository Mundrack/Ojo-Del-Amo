import type { Allergen, MenuItem, MenuTranslations } from "@/lib/types";

/** H28: un ingrediente que el cliente puede quitar, agregar o pedir extra (docs/14). */
export interface MenuComponent {
  id: string;
  name: string;
  /** H29: la malla del GLB que representa este ingrediente. */
  layer_key: string | null;
  /** D127: el grupo de cambio sin costo (null = sin grupo). */
  swap_group?: string | null;
  default_included: boolean;
  removable: boolean;
  addable: boolean;
  extra_price: number;
  /** Porciones extra que admite un ingrediente incluido (0 = ninguna). */
  max_extra: number;
  inventory_item_id: string | null;
  quantity_needed: number;
  sort_order: number;
  allergens: Allergen[];
  translations?: MenuTranslations | null;
  is_active: boolean;
}

/**
 * Personalización por ingredientes (H28, docs/14): lo puro del selector y
 * del editor. El precio y el stock los recalcula `create_order`; aquí solo
 * se arma lo que se muestra y lo que viaja.
 */
export type ModifierAction = "add" | "remove" | "extra";

/** Un cambio elegido en el selector (y guardado en el carrito). */
export interface CartModifier {
  component_id: string;
  action: ModifierAction;
  /** Nombre en el idioma del selector, solo para mostrar; la base guarda el suyo. */
  name: string;
  price_delta: number;
  /** D127: el grupo de cambio sin costo del ingrediente, para el precio orientativo. */
  swap_group?: string | null;
}

/** Lo que viaja en `p_items[i].modifiers` a `create_order`. */
export type OrderModifier = {
  component_id: string;
  action: ModifierAction;
};

/** Topes de `order_item_modifiers_error`. */
const MAX_MODIFIERS_PER_LINE = 10;

/** Cuántas veces está un cambio en la lista (los extras se repiten). */
export function modifierCount(
  modifiers: CartModifier[],
  componentId: string,
  action: ModifierAction
): number {
  return modifiers.filter((m) => m.component_id === componentId && m.action === action)
    .length;
}

/** Lo que un ingrediente admite según cómo está definido. */
export function componentAbilities(c: MenuComponent) {
  return {
    remove: c.default_included && c.removable,
    add: !c.default_included && c.addable,
    extra: c.default_included && c.max_extra > 0,
  };
}

/** Un cambio de ese ingrediente, con su precio y, si lo tiene, su grupo de cambio (D127). */
function modifierOf(c: MenuComponent, action: ModifierAction): CartModifier {
  return {
    component_id: c.id,
    action,
    name: c.name,
    price_delta: c.extra_price,
    ...(c.swap_group ? { swap_group: c.swap_group } : {}),
  };
}

/** Alterna quitar / volver a poner un ingrediente incluido (quita también sus extras). */
export function toggleRemove(
  modifiers: CartModifier[],
  c: MenuComponent
): CartModifier[] {
  const removed = modifierCount(modifiers, c.id, "remove") > 0;
  const rest = modifiers.filter((m) => m.component_id !== c.id);
  return removed ? rest : [...rest, { ...modifierOf(c, "remove"), price_delta: 0 }];
}

/** Alterna agregar / no agregar un ingrediente opcional. */
export function toggleAdd(modifiers: CartModifier[], c: MenuComponent): CartModifier[] {
  const added = modifierCount(modifiers, c.id, "add") > 0;
  const rest = modifiers.filter((m) => m.component_id !== c.id);
  return added ? rest : [...rest, modifierOf(c, "add")];
}

/** Pone o quita porciones extra de un ingrediente incluido, dentro del tope. */
export function setExtra(
  modifiers: CartModifier[],
  c: MenuComponent,
  count: number
): CartModifier[] {
  const n = Math.max(0, Math.min(c.max_extra, Math.floor(count)));
  const rest = modifiers.filter(
    (m) => !(m.component_id === c.id && m.action === "extra")
  );
  if (modifierCount(rest, c.id, "remove") > 0 || n === 0) return rest;
  const extras: CartModifier[] = Array.from({ length: n }, () => modifierOf(c, "extra"));
  return [...rest, ...extras];
}

/**
 * Lo que suman los cambios al precio de una unidad (orientativo; la base
 * manda). D127, la gemela de `create_order` v32: dentro de un grupo de
 * cambio, cada «quitar» deja en 0 un «agregar» o «extra» del mismo grupo, el
 * más caro primero (sin tocino y con un queso extra, el queso sale gratis).
 */
export function modifiersPrice(modifiers: CartModifier[]): number {
  const removed = new Map<string, number>();
  for (const m of modifiers)
    if (m.action === "remove" && m.swap_group)
      removed.set(m.swap_group, (removed.get(m.swap_group) ?? 0) + 1);
  const priced = modifiers
    .filter((m) => m.action !== "remove")
    .sort((a, b) => b.price_delta - a.price_delta);
  let total = 0;
  for (const m of priced) {
    const free = m.swap_group ? (removed.get(m.swap_group) ?? 0) : 0;
    if (m.swap_group && free > 0) removed.set(m.swap_group, free - 1);
    else total += m.price_delta;
  }
  return total;
}

/**
 * Alérgenos que quedan con los cambios: los del plato menos los que solo
 * aportaban los ingredientes quitados, más los de los agregados. Un
 * ingrediente quitado que comparte alérgeno con otro incluido no lo quita.
 */
export function effectiveAllergens(
  item: Pick<MenuItem, "allergens" | "components">,
  modifiers: CartModifier[]
): Allergen[] {
  const components = item.components ?? [];
  const removed = new Set(
    modifiers.filter((m) => m.action === "remove").map((m) => m.component_id)
  );
  const added = new Set(
    modifiers.filter((m) => m.action === "add").map((m) => m.component_id)
  );
  const present = components.filter(
    (c) => (c.default_included && !removed.has(c.id)) || added.has(c.id)
  );
  const absent = components.filter((c) => c.default_included && removed.has(c.id));
  const kept = new Set<Allergen>(present.flatMap((c) => c.allergens));
  const onlyInAbsent = new Set<Allergen>(
    absent.flatMap((c) => c.allergens).filter((a) => !kept.has(a))
  );
  const out = new Set<Allergen>([
    ...(item.allergens ?? []).filter((a) => !onlyInAbsent.has(a)),
    ...kept,
  ]);
  return Array.from(out);
}

/** Los cambios ordenados como los guarda la base (por ingrediente y acción). */
export function sortedModifiers(
  modifiers: CartModifier[],
  components: MenuComponent[]
): CartModifier[] {
  const order = new Map(components.map((c, i) => [c.id, i]));
  return [...modifiers].sort(
    (a, b) =>
      (order.get(a.component_id) ?? 0) - (order.get(b.component_id) ?? 0) ||
      a.action.localeCompare(b.action)
  );
}

/** Los cambios como viajan a `create_order`. */
export function toOrderModifiers(modifiers: CartModifier[]): OrderModifier[] {
  return modifiers.map((m) => ({ component_id: m.component_id, action: m.action }));
}

/** Clave estable de un conjunto de cambios: dos líneas con los mismos cambios se suman. */
export function modifiersKey(modifiers: CartModifier[]): string {
  return [...modifiers]
    .map((m) => `${m.action}:${m.component_id}`)
    .sort()
    .join("|");
}

/** La forma de un cambio guardado en localStorage (entrada no confiable). */
export function sanitizeModifiers(raw: unknown): CartModifier[] {
  if (!Array.isArray(raw)) return [];
  const out: CartModifier[] = [];
  for (const entry of raw) {
    if (!entry || typeof entry !== "object") continue;
    const x = entry as Record<string, unknown>;
    const action = x.action;
    if (action !== "add" && action !== "remove" && action !== "extra") continue;
    if (typeof x.component_id !== "string" || typeof x.name !== "string") continue;
    const price = Number(x.price_delta);
    out.push({
      component_id: x.component_id,
      action,
      name: x.name.slice(0, 60),
      price_delta: Number.isFinite(price) ? Math.max(0, price) : 0,
      ...(typeof x.swap_group === "string" && x.swap_group
        ? { swap_group: x.swap_group.slice(0, 30) }
        : {}),
    });
    if (out.length >= MAX_MODIFIERS_PER_LINE) break;
  }
  return out;
}
