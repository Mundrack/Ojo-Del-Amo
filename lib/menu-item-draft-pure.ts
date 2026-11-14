import type {
  Allergen,
  Category,
  MenuItem,
  MenuTranslations,
  MenuVariant,
} from "@/lib/types";
import type { MenuSource } from "@/lib/translate/menu-batch";
import { weekdaysPayload } from "@/lib/menu-days-pure";

/**
 * El borrador del plato en el editor del panel (H28 partió `MenuItemForm`):
 * los campos como texto, tal como se escriben, y las dos conversiones desde
 * y hacia la base. Sin React, para probarlo.
 */
export interface MenuItemDraft {
  name: string;
  category: Category;
  description: string;
  hasVariants: boolean;
  price: string;
  variants: MenuVariant[];
  combo_extra_price: string;
  combo_description: string;
  weight_grams: string;
  availability_note: string;
  image_url: string;
  sort_order: string;
  is_active: boolean;
  is_alcohol: boolean;
  /** 6.1: un especial para reservas que también sale en la carta normal. */
  also_regular: boolean;
  /** B7.1 (Q-B7.3): «nombre común»: el nombre también se traduce. */
  translate_name: boolean;
  /** 6.1: el título de las opciones («Papas»); vacío = «Tamaño». */
  variant_title: string;
  allergens: Allergen[];
  translations: MenuTranslations;
  /** D126: los días en que se vende (0 = domingo); vacío = todos los días. */
  available_weekdays: number[];
}

/** Tope del título de las opciones: el de la base (`menu_items_variant_title_len`). */
export const VARIANT_TITLE_MAX = 30;

const DEFAULT_VARIANT: MenuVariant = { key: "normal", label: "Normal", price: 0 };

/**
 * Topes de los textos que se traducen, en el editor (revisión TR-02): los de
 * la base para la descripción (600), el combo (600, desde F-117:
 * `menu_items_combo_len`) y el aviso (160).
 */
export const MENU_TEXT_LIMITS = {
  description: 600,
  combo_description: 600,
  availability_note: 160,
} as const;

/** Un plato nuevo: especialidad, visible, sin variantes. */
export function emptyMenuItemDraft(): MenuItemDraft {
  return {
    name: "",
    category: "especialidades",
    description: "",
    hasVariants: false,
    price: "",
    variants: [DEFAULT_VARIANT],
    combo_extra_price: "",
    combo_description: "",
    weight_grams: "",
    availability_note: "",
    image_url: "",
    sort_order: "",
    is_active: true,
    is_alcohol: false,
    also_regular: false,
    translate_name: false,
    variant_title: "",
    allergens: [],
    translations: {},
    available_weekdays: [],
  };
}

/** Un plato guardado, listo para editarlo. */
export function menuItemToDraft(mi: MenuItem): MenuItemDraft {
  return {
    name: mi.name,
    category: mi.category,
    description: mi.description ?? "",
    hasVariants: !!(mi.variants && mi.variants.length > 0),
    price: mi.price != null ? String(mi.price) : "",
    variants: mi.variants && mi.variants.length > 0 ? mi.variants : [DEFAULT_VARIANT],
    combo_extra_price: mi.combo_extra_price != null ? String(mi.combo_extra_price) : "",
    combo_description: mi.combo_description ?? "",
    weight_grams: mi.weight_grams != null ? String(mi.weight_grams) : "",
    availability_note: mi.availability_note ?? "",
    image_url: mi.image_url ?? "",
    sort_order: String(mi.sort_order ?? 0),
    is_active: !!mi.is_active,
    is_alcohol: !!mi.is_alcohol,
    also_regular: !!mi.also_regular,
    translate_name: !!mi.translate_name,
    variant_title: mi.variant_title ?? "",
    allergens: mi.allergens ?? [],
    translations: mi.translations ?? {},
    available_weekdays: mi.available_weekdays ?? [],
  };
}

/** Las columnas de `menu_items` que escribe el editor (sin traducciones). */
export interface MenuItemDraftPayload {
  name: string;
  category: Category;
  description: string | null;
  price: number | null;
  /** Alias y no `MenuVariant` (interface): así encaja en el tipo `Json` de la base. */
  variants: { key: string; label: string; price: number }[] | null;
  combo_extra_price: number | null;
  combo_description: string | null;
  weight_grams: number | null;
  availability_note: string | null;
  image_url: string | null;
  sort_order: number;
  is_active: boolean;
  is_alcohol: boolean;
  also_regular: boolean;
  translate_name: boolean;
  variant_title: string | null;
  available_weekdays: number[] | null;
}

/** El borrador como lo guarda la base: textos sin espacios de más y números. */
export function draftToPayload(draft: MenuItemDraft): MenuItemDraftPayload {
  return {
    name: draft.name.trim(),
    category: draft.category,
    description: draft.description.trim() || null,
    price: draft.hasVariants ? null : Number(draft.price),
    variants: draft.hasVariants
      ? draft.variants.map((v) => ({
          key: v.key || v.label.toLowerCase().replace(/\s+/g, "-"),
          label: v.label,
          price: Number(v.price),
        }))
      : null,
    combo_extra_price:
      draft.combo_extra_price === "" ? null : Number(draft.combo_extra_price),
    combo_description: draft.combo_description.trim() || null,
    weight_grams: draft.weight_grams === "" ? null : Number(draft.weight_grams),
    availability_note: draft.availability_note.trim() || null,
    image_url: draft.image_url.trim() || null,
    sort_order: draft.sort_order === "" ? 0 : Number(draft.sort_order),
    is_active: draft.is_active,
    is_alcohol: draft.is_alcohol,
    also_regular: draft.also_regular,
    translate_name: draft.translate_name,
    // Sin opciones no hay título que mostrar.
    variant_title: draft.hasVariants ? draft.variant_title.trim() || null : null,
    available_weekdays: weekdaysPayload(draft.available_weekdays),
  };
}

/** Lo que el traductor mira de un plato guardado (fila 2.4). */
export function menuItemToSource(mi: MenuItem): MenuSource {
  return {
    id: mi.id,
    name: mi.name,
    description: mi.description,
    combo_description: mi.combo_description,
    availability_note: mi.availability_note,
    translations: mi.translations ?? {},
    translations_auto: mi.translations_auto ?? {},
  };
}

/** Igualdad por contenido (los borradores son datos planos: textos, números, listas). */
function same(a: unknown, b: unknown): boolean {
  return JSON.stringify(a) === JSON.stringify(b);
}

/**
 * Mezcla de tres vías: si el dueño no tocó el valor (`mine` igual a `base`),
 * gana lo nuevo de la base (`theirs`); si lo tocó, gana lo suyo.
 */
export function threeWay<T>(mine: T, base: T, theirs: T): T {
  return same(mine, base) ? theirs : mine;
}

/** Lo mismo, campo por campo e idioma por idioma, para las traducciones. */
function rebaseTranslations(
  mine: MenuTranslations,
  base: MenuTranslations,
  theirs: MenuTranslations
): MenuTranslations {
  const out: MenuTranslations = {};
  const locales = new Set([
    ...Object.keys(mine),
    ...Object.keys(base),
    ...Object.keys(theirs),
  ]);
  for (const locale of locales) {
    const fields = new Set([
      ...Object.keys(mine[locale] ?? {}),
      ...Object.keys(base[locale] ?? {}),
      ...Object.keys(theirs[locale] ?? {}),
    ]) as Set<keyof MenuTranslations[string]>;
    const merged: MenuTranslations[string] = {};
    for (const field of fields) {
      const own = mine[locale]?.[field] ?? "";
      const touched = own.trim() !== (base[locale]?.[field] ?? "").trim();
      const value = touched ? own : (theirs[locale]?.[field] ?? "");
      if (value) merged[field] = value;
    }
    if (Object.keys(merged).length > 0) out[locale] = merged;
  }
  return out;
}

/**
 * El borrador sobre la versión nueva del plato (revisión TR-01 y TR-03): el
 * plato cambió con el editor abierto (terminó de traducirse, lo guardó otra
 * pestaña). Cada campo que el dueño no tocó toma lo nuevo; lo que escribió
 * se conserva. `base` es el plato como se abrió y `theirs`, el de ahora.
 */
export function rebaseDraft(
  mine: MenuItemDraft,
  base: MenuItemDraft,
  theirs: MenuItemDraft
): MenuItemDraft {
  const out = { ...mine };
  for (const key of Object.keys(mine) as (keyof MenuItemDraft)[]) {
    if (key === "translations") continue;
    (out as Record<keyof MenuItemDraft, unknown>)[key] = threeWay(
      mine[key],
      base[key],
      theirs[key]
    );
  }
  out.translations = rebaseTranslations(
    mine.translations,
    base.translations,
    theirs.translations
  );
  return out;
}

/** Lo que el traductor lee de un plato (`loadDishForTranslation`). */
export interface FreshDishText {
  name: string;
  description?: string | null;
  combo_description?: string | null;
  availability_note?: string | null;
  translations?: MenuTranslations | null;
  translations_auto?: MenuTranslations | null;
  translation_pending: boolean;
  updated_at: string;
}

/** El plato abierto con los textos, las traducciones y la versión que tiene ahora la base. */
export function withFreshText(item: MenuItem, fresh: FreshDishText): MenuItem {
  return {
    ...item,
    name: fresh.name,
    description: fresh.description ?? null,
    combo_description: fresh.combo_description ?? null,
    availability_note: fresh.availability_note ?? null,
    translations: fresh.translations ?? {},
    translations_auto: fresh.translations_auto ?? {},
    translation_pending: fresh.translation_pending,
    updated_at: fresh.updated_at,
  };
}

/**
 * true si `next` es una versión más nueva del mismo plato que `current`
 * (por `updated_at`): un refresco viejo que llega tarde no pisa uno nuevo.
 */
export function isNewerVersion(current: MenuItem, next: MenuItem): boolean {
  if (current.id !== next.id || !next.updated_at) return false;
  if (!current.updated_at) return true;
  return Date.parse(next.updated_at) > Date.parse(current.updated_at);
}

/** Lo que el traductor miraría del plato tal como quedará al guardar el borrador. */
export function draftToSource(
  draft: MenuItemDraft,
  payload: MenuItemDraftPayload,
  item?: MenuItem
): MenuSource {
  return {
    id: item?.id ?? "draft",
    name: payload.name,
    description: payload.description,
    combo_description: payload.combo_description,
    availability_note: payload.availability_note,
    translations: draft.translations,
    translations_auto: item?.translations_auto ?? {},
  };
}
