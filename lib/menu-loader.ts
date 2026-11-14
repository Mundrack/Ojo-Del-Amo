import { createClient } from "@/lib/supabase/server";
import { supabaseEnv } from "@/lib/env";
import { logError } from "@/lib/log";
import { DEFAULT_LOCALE } from "@/i18n/config";
import { FALLBACK_MENU } from "@/lib/menu-fallback";
import { localizeMenu } from "@/lib/menu-i18n";
import type { Allergen, MenuItem, MenuItemModel } from "@/lib/types";
import type { MenuComponent } from "@/lib/customization-pure";

/** Fila de `menu_items` con los alérgenos y los ingredientes embebidos por PostgREST. */
type ComponentRow = Omit<MenuComponent, "allergens"> & {
  component_allergens?: { allergen: Allergen }[] | null;
};
type MenuRow = Omit<
  MenuItem,
  "allergens" | "components" | "model" | "is_addon" | "reservation_only"
> & {
  menu_item_allergens?: { allergen: Allergen }[] | null;
  /** 6.1: las marcas de su categoría (`menu_items.category` → `menu_categories.key`). */
  menu_categories?: { is_addon: boolean; reservation_only: boolean } | null;
  menu_item_components?: ComponentRow[] | null;
  /** PostgREST devuelve un objeto en una relación uno a uno; por si acaso, también una lista. */
  menu_item_models?: MenuItemModel[] | MenuItemModel | null;
};

/** Convierte las relaciones embebidas en los arreglos planos que usa la interfaz. */
function withAllergens(row: MenuRow): MenuItem {
  const {
    menu_item_allergens,
    menu_item_components,
    menu_item_models,
    menu_categories,
    ...rest
  } = row;
  return {
    ...rest,
    // 6.1: lo de «Agrégale» y lo de reservas grandes lo marca la categoría en la base.
    is_addon: menu_categories?.is_addon === true,
    reservation_only: menu_categories?.reservation_only === true,
    // H29: el modelo 3D del plato, si lo hay.
    model: Array.isArray(menu_item_models)
      ? (menu_item_models[0] ?? null)
      : (menu_item_models ?? null),
    allergens: (menu_item_allergens ?? []).map((a) => a.allergen),
    // H28: solo los ingredientes activos, en su orden.
    components: (menu_item_components ?? [])
      .filter((c) => c.is_active)
      .sort((a, b) => a.sort_order - b.sort_order)
      .map(({ component_allergens, ...c }) => ({
        ...c,
        allergens: (component_allergens ?? []).map((a) => a.allergen),
      })),
  };
}
/** Las relaciones que acompañan a cada plato (alérgenos e ingredientes con los suyos). */
const MENU_RELATIONS =
  "menu_item_allergens(allergen),menu_item_components(*,component_allergens(allergen)),menu_item_models(path,size_kb,layer_offsets),menu_categories(is_addon,reservation_only)";

/** Etiqueta de caché que `refreshPublicMenu()` invalida cuando el panel edita la carta. */
export const MENU_CACHE_TAG = "menu";
/** Si nadie edita, la carta cacheada se renueva sola cada minuto. */
const MENU_REVALIDATE_SECONDS = 60;
const ACTIVE_MENU_QUERY = `select=*,${MENU_RELATIONS}&is_active=eq.true&order=sort_order.asc`;

/**
 * Platos activos con sus alérgenos, con la clave pública y SIN cookies: la
 * carta no depende de quién la mira (RLS deja leer a anon solo lo activo), así
 * que Next la cachea y la comparte entre visitantes (H33, PERF-04). Se guarda
 * sin traducir; cada petición la pasa a su idioma, así la caché no mezcla
 * idiomas.
 */
async function fetchActiveMenu(): Promise<MenuRow[]> {
  const { url, anonKey } = supabaseEnv();
  const res = await fetch(`${url}/rest/v1/menu_items?${ACTIVE_MENU_QUERY}`, {
    headers: { apikey: anonKey },
    next: { tags: [MENU_CACHE_TAG], revalidate: MENU_REVALIDATE_SECONDS },
  });
  if (!res.ok) throw new Error(`HTTP ${res.status}`);
  return ((await res.json()) as MenuRow[]).map(withoutTranslationMarks);
}

/**
 * Fila 2.4: las marcas del traductor son del panel; la carta pública no las
 * necesita y viajarían en el HTML de cada página con platos.
 */
function withoutTranslationMarks(row: MenuRow): MenuRow {
  const out = { ...row };
  delete out.translations_auto;
  delete out.translation_pending;
  return out;
}

export interface MenuResult {
  items: MenuItem[];
  /**
   * true cuando la base falló y `items` es el catálogo estático de respaldo
   * (ids `local-…`): sirve para mostrar la carta, no para pedir
   * (hallazgo rutas-errores-8 de docs/26; regla C11).
   */
  degraded: boolean;
}

/**
 * Catálogo activo desde Supabase, con sus alérgenos y con los textos en el
 * idioma pedido (español si falta la traducción). Si la base falla, cae al
 * catálogo estático y lo marca como degradado; si la base responde pero no
 * hay platos activos, devuelve la lista vacía de verdad.
 */
export async function loadMenuResult(
  locale: string = DEFAULT_LOCALE
): Promise<MenuResult> {
  try {
    const rows = await fetchActiveMenu();
    return { items: localizeMenu(rows.map(withAllergens), locale), degraded: false };
  } catch (err) {
    logError("menu", err);
    return { items: localizeMenu(FALLBACK_MENU, locale), degraded: true };
  }
}

/** Solo los platos (carta y portada): el modo degradado lo decide quien pide. */
export async function loadMenu(locale: string = DEFAULT_LOCALE): Promise<MenuItem[]> {
  return (await loadMenuResult(locale)).items;
}

/**
 * Panel → Menú (H31b): todos los platos, también los ocultos, con sus
 * alérgenos y sin traducir. Si falla, lista vacía con `degraded` (nunca la
 * carta de respaldo: aquí se edita la base, no se mira).
 */
export async function loadAdminMenu(): Promise<MenuResult> {
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("menu_items")
    .select(`*, ${MENU_RELATIONS}`)
    .order("category", { ascending: true })
    .order("sort_order", { ascending: true });
  if (error) {
    logError("menu", error);
    return { items: [], degraded: true };
  }
  return { items: ((data ?? []) as MenuRow[]).map(withAllergens), degraded: false };
}
