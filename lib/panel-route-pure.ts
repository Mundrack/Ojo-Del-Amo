import {
  PANEL_SECTIONS,
  canOpen,
  panelHome,
  type PanelAccess,
  type PanelSection,
} from "@/lib/panel-sections-pure";
import { gerenciaHome, gerenciaSection, gerenciaTabOpens } from "@/lib/gerencia-sections";
import { RRHH_SECTIONS, rrhhSection, rrhhTabOpens } from "@/lib/rrhh-sections";
import { accountingTabOpens } from "@/lib/contabilidad-sections";
import { assetsTabOpens } from "@/lib/activos-sections";

/**
 * Acceso en vivo (G03b): cuando cambian los permisos de la persona mientras
 * está dentro del panel, esto decide si la pantalla en la que está sigue
 * abierta y, si no, a dónde llevarla. Puro: lo usan el vigilante del panel y
 * las pruebas. La base vuelve a decidir cada lectura igual.
 */

/** La sección del panel que contiene la ruta (la de prefijo más largo); `/admin` solo exacto. */
export function sectionForPath(pathname: string): PanelSection | null {
  let best: PanelSection | null = null;
  for (const s of PANEL_SECTIONS) {
    const hit = s.exact
      ? pathname === s.href
      : pathname === s.href || pathname.startsWith(`${s.href}/`);
    if (hit && (!best || s.href.length > best.href.length)) best = s;
  }
  return best;
}

/** true si los dos accesos abren lo mismo (mismo dueño y mismos permisos). */
export function sameAccess(a: PanelAccess, b: PanelAccess): boolean {
  if (a.admin !== b.admin || a.permissions.length !== b.permissions.length) return false;
  const keys = new Set(a.permissions);
  return b.permissions.every((p) => keys.has(p));
}

/** Primer segmento de la ruta dentro de un módulo (`/admin/gerencia/caja/x` → `caja`). */
function tabSlug(pathname: string, href: string): string {
  return pathname.slice(href.length).replace(/^\//, "").split("/")[0] ?? "";
}

/** La primera pestaña de RRHH que la persona abre (su entrada al módulo). */
function rrhhHome(access: PanelAccess): string | null {
  const first = RRHH_SECTIONS.find((s) => !s.phase && rrhhTabOpens(access, s));
  if (!first) return null;
  return first.slug ? `/admin/rrhh/${first.slug}` : "/admin/rrhh";
}

/**
 * A dónde mandar a la persona si la ruta actual se le cerró: `null` si sigue
 * abierta. Las rutas fuera del catálogo (por ejemplo la ficha propia) no se
 * tocan; sin ninguna sección abierta se va a `/admin`, donde el servidor
 * muestra «sin permiso».
 */
export function routeAfterAccessChange(
  access: PanelAccess,
  pathname: string
): string | null {
  const section = sectionForPath(pathname);
  if (!section) return null;
  const home = panelHome(access) ?? "/admin";
  if (!canOpen(access, section)) return home;
  if (access.admin) return null;
  if (section.href === "/admin/gerencia") {
    const tab = gerenciaSection(tabSlug(pathname, section.href));
    if (tab && !gerenciaTabOpens(access, tab)) return gerenciaHome(access) ?? home;
  } else if (section.href === "/admin/rrhh") {
    const tab = rrhhSection(tabSlug(pathname, section.href));
    if (tab && !rrhhTabOpens(access, tab)) return rrhhHome(access) ?? home;
  } else if (section.href === "/admin/contabilidad" && !accountingTabOpens(access)) {
    return home;
  } else if (section.href === "/admin/activos" && !assetsTabOpens(access)) {
    return home;
  }
  return null;
}
