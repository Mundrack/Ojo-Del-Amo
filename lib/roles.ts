import { createClient } from "@/lib/supabase/server";
import { logError } from "@/lib/log";
import {
  parseOverview,
  sortRoles,
  type Permission,
  type Role,
  type ScopeOption,
  type StaffAssignment,
} from "@/lib/roles-pure";

/** Todo lo de Gerencia → Roles en una lectura (solo servidor). */
export interface RolesData {
  permissions: Permission[];
  roles: Role[];
  assignments: StaffAssignment[];
  branches: ScopeOption[];
  orgUnits: ScopeOption[];
  degraded: boolean;
}

/**
 * Lee el catálogo de permisos, los roles con sus permisos y quién tiene cada
 * rol (G03). La base deja leer roles al dueño y a quien tiene `staff.manage`;
 * un fallo deja `degraded` (regla C11) y listas vacías.
 */
export async function loadRolesData(): Promise<RolesData> {
  const supabase = await createClient();
  const [permissions, roles, overview] = await Promise.all([
    supabase.from("permissions").select("key, area, sort_order").order("sort_order"),
    supabase
      .from("roles")
      .select("id, name, system_key, role_permissions(permission_key)"),
    supabase.rpc("staff_access_overview"),
  ]);
  const parsed = parseOverview(overview.data);
  [permissions.error, roles.error, overview.error].forEach(
    (e, i) => e && logError(`gerencia.roles.${i}`, e)
  );
  return {
    permissions: (permissions.data ?? []) as Permission[],
    roles: sortRoles(
      (roles.data ?? []).map((r) => ({
        id: r.id,
        name: r.name,
        system_key: r.system_key,
        permissions: (r.role_permissions ?? []).map((p) => p.permission_key),
      }))
    ),
    assignments: parsed?.assignments ?? [],
    branches: parsed?.branches ?? [],
    orgUnits: parsed?.orgUnits ?? [],
    degraded: !!(permissions.error || roles.error || overview.error || !parsed),
  };
}
