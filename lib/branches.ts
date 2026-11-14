import { createClient } from "@/lib/supabase/server";
import { logError } from "@/lib/log";
import type {
  Branch,
  BranchPermit,
  CashRegister,
  LegalEntity,
  OrgUnit,
  OrgUnitKind,
} from "@/lib/branches-pure";

/** Todo lo de Gerencia → Sucursales en una lectura (solo servidor, solo admin por RLS). */
export interface BranchesData {
  entities: LegalEntity[];
  kinds: OrgUnitKind[];
  units: OrgUnit[];
  branches: Branch[];
  registers: CashRegister[];
  permits: BranchPermit[];
  degraded: boolean;
}

/**
 * Lee entidades legales, árbol, sucursales, cajas y permisos (G02). La base
 * filtra por negocio y solo deja leer al admin; un fallo deja `degraded`
 * (regla C11) y listas vacías.
 */
export async function loadBranchesData(): Promise<BranchesData> {
  const supabase = await createClient();
  const [entities, kinds, units, branches, registers, permits] = await Promise.all([
    supabase
      .from("legal_entities")
      .select("id, legal_name, ruc, keeps_books, regime, is_default"),
    supabase.from("org_unit_kinds").select("id, name, sort_order").order("sort_order"),
    supabase.from("org_units").select("id, parent_id, kind_id, name, path"),
    supabase
      .from("branches")
      .select(
        "id, legal_entity_id, org_unit_id, name, address, city, status, is_default, table_count, web_orders, lat, lng"
      ),
    supabase
      .from("cash_registers")
      .select("id, branch_id, name, kind, active")
      .order("kind"),
    supabase
      .from("branch_permits")
      .select("id, branch_id, kind, label, number, expires_on, notes")
      .order("expires_on", { nullsFirst: false }),
  ]);
  const all = [entities, kinds, units, branches, registers, permits];
  all.forEach((r, i) => r.error && logError(`gerencia.sucursales.${i}`, r.error));
  return {
    entities: (entities.data ?? []) as LegalEntity[],
    kinds: (kinds.data ?? []) as OrgUnitKind[],
    units: (units.data ?? []) as OrgUnit[],
    branches: (branches.data ?? []) as Branch[],
    registers: (registers.data ?? []) as CashRegister[],
    permits: (permits.data ?? []) as BranchPermit[],
    degraded: all.some((r) => !!r.error),
  };
}
