"use server";

import { updateTag } from "next/cache";
import { loadPanelAccess } from "@/lib/panel-access";
import { can } from "@/lib/panel-sections-pure";
import { MENU_CACHE_TAG } from "@/lib/menu-loader";

/**
 * Después de editar la carta en el panel (alta, cambios, ocultar, borrar o
 * traducir), vence la caché de la carta pública para que la web la muestre al
 * instante (H33, PERF-04). No toca datos: la escritura ya la hizo el navegador
 * con RLS. Exige al dueño o a quien lleva la carta (`menu.manage`, F-160)
 * para que nadie vacíe la caché a voluntad.
 */
export async function refreshPublicMenu(): Promise<{ ok: boolean }> {
  if (!can(await loadPanelAccess(), "menu.manage")) return { ok: false };
  updateTag(MENU_CACHE_TAG);
  return { ok: true };
}
