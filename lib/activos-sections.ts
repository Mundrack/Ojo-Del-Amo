import { can, type PanelAccess } from "@/lib/panel-sections-pure";

/**
 * Pestañas de Activos fijos (G15a y G15b, docs/37): todas piden ver los
 * bienes (assets.view); lo que se hace adentro lo vuelve a decidir la base
 * con su propio permiso (assets.manage o assets.close).
 */
export interface AssetsSection {
  /** Clave de `admin.assets.nav.*`. */
  key: string;
  /** Segmento de la URL; vacío = `/admin/activos`. */
  slug: string;
  /** Fase que la activa; sin fase = ya existe. */
  phase?: string;
}

const VIEW = "assets.view";

export const ASSETS_SECTIONS: AssetsSection[] = [
  { key: "summary", slug: "" },
  { key: "assets", slug: "bienes" },
  { key: "depreciation", slug: "depreciacion" },
  { key: "reports", slug: "reportes" },
  { key: "count", slug: "toma-fisica" },
  { key: "settings", slug: "ajustes" },
];

/** true si la pestaña se abre para esta persona (el dueño, siempre). */
export function assetsTabOpens(access: PanelAccess): boolean {
  return access.admin || can(access, VIEW);
}

/** Pestaña por su segmento, o `null`. */
export function assetsSection(slug: string): AssetsSection | null {
  return ASSETS_SECTIONS.find((s) => s.slug === slug) ?? null;
}

/** Pestaña futura por su segmento, o `null` (→ 404 del panel). */
export function pendingAssetsSection(slug: string): AssetsSection | null {
  return ASSETS_SECTIONS.find((s) => s.slug === slug && s.phase) ?? null;
}
