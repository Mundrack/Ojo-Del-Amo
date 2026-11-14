import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import { refreshPublicMenu } from "@/app/actions/menu";
import { rpcFailure } from "@/lib/errors";
import type { Database } from "@/lib/database.types";
import type { Allergen, Category, MenuTranslations } from "@/lib/types";
import type { QueueDish } from "@/lib/translate/dish-queue";
import type { TranslationState } from "@/lib/translate/menu-batch";

/**
 * Escrituras de la carta desde el panel (H31b). `menu_items` lo escriben el
 * dueño y, desde DR34 (`20261027130000`), `menu.manage`; las recetas, el
 * dueño o `inventory.manage` (`set_recipe`); los alérgenos, solo con su
 * función (F-54).
 * Devuelven el error de la base (nunca su texto ni uno propio: F-360 y F-362)
 * para que la pantalla lo pase por `friendlyError` con su clave. Toda
 * escritura vence la caché de la carta pública (H33), para que la web la
 * muestre al instante.
 */
type Client = Awaited<ReturnType<typeof loadBrowserClient>>;
export type MenuItemPayload = Database["public"]["Tables"]["menu_items"]["Insert"];

/**
 * Vence la caché de la carta pública. Si la acción no llega (sin red), la
 * carta se renueva sola en un minuto: no se bloquea a quien guardó.
 */
async function refreshMenu(): Promise<void> {
  await refreshPublicMenu().catch(() => undefined);
}

/** Lo que el traductor del panel lee de un plato (fila 2.4). */
const DISH_TRANSLATION_COLUMNS =
  "id, name, description, combo_description, availability_note, translations, translations_auto, translation_pending, updated_at";
/** Tope de platos pendientes que se encolan al abrir el panel (la carta tiene 59). */
const PENDING_DISHES_LIMIT = 200;

/** Fila 2.4: un plato con sus traducciones y sus marcas, o null si no existe. */
export async function loadDishForTranslation(id: string): Promise<QueueDish | null> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase
    .from("menu_items")
    .select(DISH_TRANSLATION_COLUMNS)
    .eq("id", id)
    .maybeSingle();
  if (error) throw error;
  if (!data) return null;
  return {
    ...data,
    translations: data.translations as MenuTranslations,
    translations_auto: data.translations_auto as MenuTranslations,
  };
}

/** Fila 2.4: los platos marcados «traducción pendiente», los más viejos primero. */
export async function listPendingDishTranslations(): Promise<string[]> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase
    .from("menu_items")
    .select("id")
    .eq("translation_pending", true)
    .is("archived_at", null)
    .order("updated_at", { ascending: true })
    .limit(PENDING_DISHES_LIMIT);
  if (error) throw error;
  return (data ?? []).map((row) => row.id);
}

/**
 * Fila 2.4: guarda las traducciones de un plato y lo desmarca (salvo
 * `stillPending`, B7.3: un texto que no está en español queda esperando),
 * solo si nadie lo cambió desde `updatedAt` (si no, «conflict» y no escribe
 * nada). Lanza el error de la base si falla.
 */
export async function saveDishTranslations(
  id: string,
  state: TranslationState,
  updatedAt: string,
  stillPending = false
): Promise<"saved" | "conflict"> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase
    .from("menu_items")
    .update({ ...state, translation_pending: stillPending })
    .eq("id", id)
    .eq("updated_at", updatedAt)
    .select("id");
  if (error) throw error;
  if ((data ?? []).length === 0) return "conflict";
  await refreshMenu();
  return "saved";
}

/**
 * F-54: reemplaza los alérgenos del plato en una sola transacción
 * (`save_menu_item_allergens`): si algo falla quedan los de antes, nunca un
 * plato sin alérgenos a medias. Devuelve el error de red o el mensaje de la
 * base, que el editor muestra tal cual.
 */
async function replaceAllergens(
  supabase: Client,
  menuItemId: string,
  allergens: Allergen[]
): Promise<unknown> {
  const { data, error } = await supabase.rpc("save_menu_item_allergens", {
    p_menu_item_id: menuItemId,
    p_allergens: allergens,
  });
  if (error) return error;
  const r = data as { ok?: boolean; message?: string } | null;
  return r?.ok ? null : rpcFailure(r);
}

/**
 * Crea el plato (`id` null) o lo actualiza, y después sus alérgenos. Devuelve
 * el id con el que quedó y el primer error, si hubo. Con `expectedUpdatedAt`
 * (el editor manda traducciones, fila 2.4) solo actualiza si nadie cambió el
 * plato desde que se abrió; si cambió, `conflict` y no escribe nada.
 *
 * D59 (F-319): con `hideUntilAllergens` (un plato nuevo, o el que se creó y no
 * terminó de guardarse) el plato se escribe oculto y se muestra recién con sus
 * alérgenos guardados, si el borrador lo pide visible. Si los alérgenos
 * fallan, queda oculto, nunca a la venta sin ellos, y vuelve su `id` con el
 * error para reintentar sobre él (el alta sigue en dos llamadas, B8).
 */
export async function saveMenuItem(
  id: string | null,
  payload: MenuItemPayload,
  allergens: Allergen[],
  expectedUpdatedAt?: string,
  hideUntilAllergens = id === null
): Promise<{ id: string | null; error: unknown; conflict?: boolean }> {
  const supabase = await loadBrowserClient();
  const row = hideUntilAllergens ? { ...payload, is_active: false } : payload;
  let menuItemId = id;
  let error: unknown = null;
  if (id) {
    let query = supabase.from("menu_items").update(row).eq("id", id);
    if (expectedUpdatedAt) query = query.eq("updated_at", expectedUpdatedAt);
    const res = await query.select("id");
    error = res.error;
    if (!error && expectedUpdatedAt && (res.data ?? []).length === 0)
      return { id, error: null, conflict: true };
  } else {
    const res = await supabase.from("menu_items").insert(row).select("id").single();
    error = res.error;
    menuItemId = res.data?.id ?? null;
  }
  if (!error && menuItemId)
    error = await replaceAllergens(supabase, menuItemId, allergens);
  if (!error && menuItemId && hideUntilAllergens && payload.is_active !== false) {
    const shown = await supabase
      .from("menu_items")
      .update({ is_active: true })
      .eq("id", menuItemId);
    error = shown.error;
  }
  if (menuItemId) await refreshMenu();
  return { id: menuItemId, error };
}

/**
 * H28: reemplaza los ingredientes personalizables de un plato en una sola
 * transacción (`save_menu_item_components`; dueño o `menu.manage`). Devuelve
 * el primer error: el de red tal cual o el `message` de la base como error
 * de negocio (`rpcFailure`), para `friendlyError` (F-360: nunca el texto de
 * Postgres).
 */
export async function saveMenuItemComponents(
  menuItemId: string,
  components: ReturnType<typeof import("@/lib/customization-drafts-pure").draftsToPayload>
): Promise<{ error: unknown }> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("save_menu_item_components", {
    p: { menu_item_id: menuItemId, components },
  });
  if (error) return { error };
  const r = data as { ok?: boolean; message?: string } | null;
  if (!r?.ok) return { error: rpcFailure(r) };
  await refreshMenu();
  return { error: null };
}

/** H28: los insumos del inventario para enlazar un ingrediente (solo el nombre y la unidad). */
export async function listInventoryOptions(): Promise<
  { id: string; name: string; unit: string }[]
> {
  const supabase = await loadBrowserClient();
  const { data } = await supabase
    .from("inventory_items")
    .select("id, name, unit")
    .is("archived_at", null)
    .order("name");
  return data ?? [];
}

/** 6.1: las marcas de una categoría (`menu_categories`). */
export type CategoryFlags = { is_addon: boolean; reservation_only: boolean };

/**
 * 6.1: guarda las marcas de una categoría (la escriben el dueño, por
 * `menu_categories_admin_write`, y desde DR34 `menu.manage`, por
 * `menu_categories_update_by_permission`) y vence la caché de la carta.
 */
export async function saveCategoryFlags(
  category: Category,
  flags: CategoryFlags
): Promise<{ error: unknown }> {
  const supabase = await loadBrowserClient();
  const { error } = await supabase
    .from("menu_categories")
    .update(flags)
    .eq("key", category);
  if (!error) await refreshMenu();
  return { error };
}

/** Muestra u oculta el plato en la carta. */
export async function setMenuItemActive(
  id: string,
  active: boolean
): Promise<{ error: unknown }> {
  const supabase = await loadBrowserClient();
  const { error } = await supabase
    .from("menu_items")
    .update({ is_active: active })
    .eq("id", id);
  if (!error) await refreshMenu();
  return { error };
}

/**
 * R6b: archiva o restaura el plato (nunca se borra: su receta y sus ventas
 * se guardan). Archivado no se ve ni se vende; restaurado queda oculto hasta
 * que se muestre con el ojo. La fecha la pone la base.
 */
export async function archiveMenuItem(
  id: string,
  archived: boolean
): Promise<{ error: unknown }> {
  const supabase = await loadBrowserClient();
  const { error } = await supabase
    .from("menu_items")
    .update({ archived_at: archived ? new Date().toISOString() : null })
    .eq("id", id);
  if (!error) await refreshMenu();
  return { error };
}
