/**
 * Gerencia → Roles (G03): tipos y reglas puras de la pantalla. La base vuelve
 * a validar todo (`save_role`, `assign_staff_role`, `staff_access_overview`).
 */

/** Un permiso del catálogo fijo (`permissions`). */
export interface Permission {
  key: string;
  area: string;
  sort_order: number;
}

/** Un rol: del sistema (`system_key`) o propio del negocio. */
export interface Role {
  id: string;
  name: string;
  system_key: string | null;
  permissions: string[];
}

/** Quién tiene qué rol, dónde y hasta cuándo. */
export interface StaffAssignment {
  id: string;
  user_id: string;
  email: string | null;
  full_name: string | null;
  role_id: string;
  branch_id: string | null;
  org_unit_id: string | null;
  starts_on: string;
  ends_on: string | null;
}

/** Una opción de alcance (sucursal o nivel del árbol). */
export interface ScopeOption {
  id: string;
  name: string;
}

/** Áreas en el orden del catálogo, para agrupar las casillas. */
const PERMISSION_AREAS = [
  "orders",
  "cash",
  "menu",
  "inventory",
  "finance",
  "marketing",
  "customers",
  "staff",
  "hr",
  "accounting",
  "management",
] as const;

/** Los permisos agrupados por área, cada grupo en el orden del catálogo. */
export function groupPermissions(
  permissions: readonly Permission[]
): { area: string; keys: string[] }[] {
  return PERMISSION_AREAS.map((area) => ({
    area,
    keys: permissions
      .filter((p) => p.area === area)
      .sort((a, b) => a.sort_order - b.sort_order)
      .map((p) => p.key),
  })).filter((g) => g.keys.length > 0);
}

/** Los del sistema primero (en su orden), después los propios por nombre. */
export function sortRoles(roles: readonly Role[]): Role[] {
  const SYSTEM = ["cashier", "employee", "hr", "accounting"];
  const rank = (r: Role) => (r.system_key ? SYSTEM.indexOf(r.system_key) : SYSTEM.length);
  return [...roles].sort(
    (a, b) => rank(a) - rank(b) || a.name.localeCompare(b.name, "es")
  );
}

/** true si la asignación ya venció (la fecha de hoy en Quito, `YYYY-MM-DD`). */
export function assignmentExpired(a: StaffAssignment, todayKey: string): boolean {
  return a.ends_on !== null && a.ends_on < todayKey;
}

/** Valor del selector de alcance: «all», «branch:<id>» o «unit:<id>». */
export type ScopeValue = string;

/** El alcance elegido en el formulario, como lo espera `assign_staff_role`. */
export function scopeFromValue(value: ScopeValue): {
  branch_id: string | null;
  org_unit_id: string | null;
} {
  if (value.startsWith("branch:"))
    return { branch_id: value.slice(7), org_unit_id: null };
  if (value.startsWith("unit:")) return { branch_id: null, org_unit_id: value.slice(5) };
  return { branch_id: null, org_unit_id: null };
}

/** Lo que devuelve `staff_access_overview`, con lo que no sirve descartado. */
export function parseOverview(raw: unknown): {
  assignments: StaffAssignment[];
  branches: ScopeOption[];
  orgUnits: ScopeOption[];
} | null {
  const r = raw as {
    ok?: boolean;
    assignments?: unknown;
    branches?: unknown;
    org_units?: unknown;
  } | null;
  if (!r?.ok) return null;
  const list = <T>(v: unknown): T[] => (Array.isArray(v) ? (v as T[]) : []);
  return {
    assignments: list<StaffAssignment>(r.assignments),
    branches: list<ScopeOption>(r.branches),
    orgUnits: list<ScopeOption>(r.org_units),
  };
}
