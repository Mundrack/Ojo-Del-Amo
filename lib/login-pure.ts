import { BRAND } from "@/lib/brand";
import { safeInternalPath } from "@/lib/safe-redirect";

/**
 * Login único (G01, R18): una sola pantalla para todos. Después de entrar,
 * `app/ingreso/route.ts` decide el destino con el rol guardado en la base;
 * estas reglas son puras para probarlas. El personal va al panel y el
 * cliente vuelve a donde estaba, pero nunca al panel.
 */

/** Ruta de entrada al panel cuando no hay sesión. */
export const PANEL_LOGIN = "/login?next=%2Fadmin";

/**
 * Roles que entran al panel: el dueño y, desde G03, el personal. Qué ve cada
 * persona adentro lo deciden sus permisos (`my_permissions`).
 */
const PANEL_ROLES: ReadonlySet<string> = new Set(["admin", "personal"]);

/** true si el rol guardado en la base entra al panel. */
export function isPanelRole(role: string | null | undefined): boolean {
  return role != null && PANEL_ROLES.has(role);
}

/** Destino después de entrar: el `next` pedido si le corresponde a ese rol. */
export function destinationAfterLogin(
  role: string | null | undefined,
  rawNext: string | null | undefined
): string {
  const next = safeInternalPath(rawNext, "/pedido");
  const wantsPanel =
    next === "/admin" || next.startsWith("/admin/") || next.startsWith("/admin?");
  if (isPanelRole(role)) return wantsPanel ? next : "/admin";
  return wantsPanel ? "/" : next;
}

/** «Admin» sin arroba es el correo del admin de la marca (costumbre del panel). */
export function loginEmail(value: string): string {
  const v = value.trim();
  return v.toLowerCase() === "admin" ? `admin@${BRAND.adminEmailDomain}` : v;
}
