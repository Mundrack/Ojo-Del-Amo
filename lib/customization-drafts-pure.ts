import type { Allergen } from "@/lib/types";
import type { MenuComponent } from "@/lib/customization-pure";

/*
 * El editor de ingredientes del panel (H28): el borrador de cada ingrediente,
 * su validación y lo que viaja a `save_menu_item_components`. Aparte de
 * `customization-pure.ts` por su tamaño (D127 sumó el grupo de cambio).
 */

/** El borrador de un ingrediente en el editor del panel. */
export interface ComponentDraft {
  id: string | null;
  name: string;
  layer_key: string;
  /** D127: el grupo de cambio sin costo, como se escribe («tocino queso»). */
  swap_group: string;
  default_included: boolean;
  removable: boolean;
  addable: boolean;
  extra_price: string;
  max_extra: string;
  inventory_item_id: string;
  quantity_needed: string;
  allergens: Allergen[];
}

/** Un ingrediente nuevo en el editor: incluido, se puede quitar, sin precio extra. */
export function emptyComponentDraft(): ComponentDraft {
  return {
    id: null,
    name: "",
    layer_key: "",
    swap_group: "",
    default_included: true,
    removable: true,
    addable: false,
    extra_price: "",
    max_extra: "0",
    inventory_item_id: "",
    quantity_needed: "",
    allergens: [],
  };
}

/** Un ingrediente guardado, listo para editarlo. */
export function componentToDraft(c: MenuComponent): ComponentDraft {
  return {
    id: c.id,
    name: c.name,
    layer_key: c.layer_key ?? "",
    swap_group: c.swap_group ?? "",
    default_included: c.default_included,
    removable: c.removable,
    addable: c.addable,
    extra_price: c.extra_price ? String(c.extra_price) : "",
    max_extra: String(c.max_extra),
    inventory_item_id: c.inventory_item_id ?? "",
    quantity_needed: c.quantity_needed ? String(c.quantity_needed) : "",
    allergens: c.allergens,
  };
}

/** La clave de capa: la malla del GLB (H29), minúsculas, dígitos y guion bajo. */
const LAYER_KEY = /^[a-z0-9_]{1,40}$/;
/** D127: el grupo de cambio, como lo guarda la base (`menu_item_components_swap_group_check`). */
const SWAP_GROUP = /^[a-z0-9_]{1,30}$/;

/**
 * D127: el grupo como lo guarda la base: minúsculas, sin tildes, con guion
 * bajo en vez de espacios («Tocino o queso» → «tocino_o_queso»). Dos
 * ingredientes con el mismo grupo se cambian sin costo.
 */
export function normalizeSwapGroup(raw: string): string {
  return raw
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .toLowerCase()
    .trim()
    .replace(/[^a-z0-9]+/g, "_")
    .replace(/^_+|_+$/g, "");
}

/** Los datos de un ingrediente que se validan, en el orden en que salen en su fila. */
export const COMPONENT_PARTS = [
  "name",
  "layer_key",
  "swap_group",
  "extra_price",
  "max_extra",
  "quantity_needed",
] as const;
type ComponentPart = (typeof COMPONENT_PARTS)[number];

/** Qué dato de un ingrediente no sirve (el primero de su fila), o null si está bien (B9.4). */
export function invalidComponentPart(d: ComponentDraft): ComponentPart | null {
  const price = d.extra_price.trim() === "" ? 0 : Number(d.extra_price);
  const qty = d.quantity_needed.trim() === "" ? 0 : Number(d.quantity_needed);
  const max = Number(d.max_extra);
  if (d.name.trim().length < 2) return "name";
  if (d.layer_key.trim() !== "" && !LAYER_KEY.test(d.layer_key.trim()))
    return "layer_key";
  if (d.swap_group.trim() !== "" && !SWAP_GROUP.test(normalizeSwapGroup(d.swap_group)))
    return "swap_group";
  if (!Number.isFinite(price) || price < 0) return "extra_price";
  if (!Number.isInteger(max) || max < 0 || max > 3) return "max_extra";
  if (!Number.isFinite(qty) || qty < 0) return "quantity_needed";
  return null;
}

/** Índice del primer borrador inválido (sin nombre, clave de capa rara o números raros), o −1. */
export function firstInvalidComponent(drafts: ComponentDraft[]): number {
  return drafts.findIndex((d) => invalidComponentPart(d) !== null);
}

/** Lo que viaja a `save_menu_item_components`. */
export function draftsToPayload(drafts: ComponentDraft[]) {
  return drafts.map((d, i) => ({
    id: d.id,
    name: d.name.trim(),
    layer_key: d.layer_key.trim() || null,
    default_included: d.default_included,
    removable: d.removable,
    addable: d.addable,
    extra_price: d.extra_price.trim() === "" ? 0 : Number(d.extra_price),
    max_extra: Number(d.max_extra),
    inventory_item_id: d.inventory_item_id || null,
    quantity_needed: d.quantity_needed.trim() === "" ? 0 : Number(d.quantity_needed),
    sort_order: i + 1,
    allergens: d.allergens,
    // D127: sin grupo no viaja (la base lo deja en null).
    ...(normalizeSwapGroup(d.swap_group)
      ? { swap_group: normalizeSwapGroup(d.swap_group) }
      : {}),
  }));
}
