// Importaciones relativas con extensión: el script local de H10 carga este
// módulo en Node sin compilar (y sin resolver el alias `@/`).
import { DEFAULT_LOCALE } from "../i18n/config.ts";
import { optionField } from "./translate/fingerprint.ts";
import type { MenuItem } from "./types.ts";

/**
 * Textos traducibles de un plato; las columnas originales son el español.
 * Es un alias (no interface) para que encaje en el tipo `Json` de la base.
 */
export type MenuItemTranslation = {
  name?: string;
  description?: string;
  combo_description?: string;
  availability_note?: string;
  /** B7.4: el título de las opciones («Tamaño»). */
  variant_title?: string;
} & {
  /** B7.4: el nombre de cada opción, por su clave (`optionField`). */
  [option: `opt_${string}`]: string | undefined;
};

/** `menu_items.translations`: una entrada por idioma, p. ej. `{"en": {...}}` (docs/20). */
export type MenuTranslations = Record<string, MenuItemTranslation>;

/**
 * Fila 2.4: lo que el panel sabe del traductor de un plato. La carta pública
 * no lo recibe (`menu-loader.ts` lo quita).
 */
export interface MenuItemTranslationMeta {
  /** Qué traducciones hizo el traductor (huella del español) y cuáles corrigió el dueño («manual»). */
  translations_auto?: MenuTranslations | null;
  /** El plato tiene español sin traducir (lo traduce el panel en una computadora). */
  translation_pending?: boolean;
  /** Para guardar las traducciones solo si nadie cambió el plato mientras tanto. */
  updated_at?: string;
}

/** Campos de un plato que se traducen; el resto (precio, categoría…) es dato. */
export const TRANSLATABLE_FIELDS = [
  "name",
  "description",
  "combo_description",
  "availability_note",
] as const;

/**
 * Aplica sobre los textos en español la traducción del idioma pedido. Lo que
 * falte (campo vacío o idioma sin traducir) se queda en español: la carta
 * nunca muestra huecos (docs/20).
 */
export function localizeMenuItem(item: MenuItem, locale: string): MenuItem {
  if (locale === DEFAULT_LOCALE) return item;
  const translation = item.translations?.[locale];
  const textOf = (value: unknown) =>
    typeof value === "string" && value.trim() ? value.trim() : null;
  // H28: el nombre de cada ingrediente también se traduce; sin traducción queda en español.
  const components = item.components?.map((c) => {
    const name = c.translations?.[locale]?.name;
    return typeof name === "string" && name.trim() ? { ...c, name: name.trim() } : c;
  });
  const out: MenuItem = { ...item, ...(components ? { components } : {}) };
  if (!translation) return out;
  for (const field of TRANSLATABLE_FIELDS) {
    const value = textOf(translation[field]);
    if (value) out[field] = value;
  }
  // B7.4: el título de las opciones y el nombre de cada una. El pedido manda
  // la clave de la opción (`variant_key`), así que la etiqueta traducida es
  // solo lo que se ve.
  const title = textOf(translation.variant_title);
  if (title) out.variant_title = title;
  if (item.variants)
    out.variants = item.variants.map((v) => {
      const label = textOf(translation[optionField(v.key)]);
      return label ? { ...v, label } : v;
    });
  return out;
}

/** La carta en el idioma pedido; en español la deja igual. */
export function localizeMenu(items: MenuItem[], locale: string): MenuItem[] {
  return locale === DEFAULT_LOCALE
    ? items
    : items.map((i) => localizeMenuItem(i, locale));
}

/** ¿Un campo que se guarda? Los de siempre, el título de las opciones y el de cada opción (B7.4). */
const KEPT_FIELD =
  /^(name|description|combo_description|availability_note|variant_title|opt_[a-z0-9_]{1,32})$/;

/**
 * Quita campos vacíos e idiomas sin ningún texto antes de guardar en la
 * base. Desde B7.4 conserva las opciones y su título: antes el editor y el
 * traductor del panel los borraban al guardar.
 */
export function compactTranslations(value: MenuTranslations): MenuTranslations {
  const out: MenuTranslations = {};
  for (const [locale, fields] of Object.entries(value)) {
    const clean: Record<string, string> = {};
    for (const [field, text] of Object.entries(fields ?? {})) {
      if (KEPT_FIELD.test(field) && typeof text === "string" && text.trim())
        clean[field] = text.trim();
    }
    if (Object.keys(clean).length > 0) out[locale] = clean as MenuItemTranslation;
  }
  return out;
}
