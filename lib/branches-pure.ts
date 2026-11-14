/**
 * Sucursales y cajas (G02, docs/25 §6.1): tipos y reglas puras de la
 * pantalla Gerencia → Sucursales. La base decide y valida (`save_branch` y
 * compañía); esto ordena, arma el árbol y avisa los permisos por vencer.
 */
export type BranchStatus = "planned" | "active" | "temporarily_closed" | "closed";
export const BRANCH_STATUSES: BranchStatus[] = [
  "planned",
  "active",
  "temporarily_closed",
  "closed",
];
export type PermitKind = "luae" | "turismo" | "bomberos" | "sanitario" | "otro";
export const PERMIT_KINDS: PermitKind[] = [
  "luae",
  "turismo",
  "bomberos",
  "sanitario",
  "otro",
];
export type Regime = "general" | "rimpe_emprendedor" | "rimpe_popular";
export const REGIMES: Regime[] = ["general", "rimpe_emprendedor", "rimpe_popular"];

/** El régimen y la contabilidad de un ejercicio (rigen por ejercicio, G14a). */
export interface EntityTaxYear {
  regime: Regime;
  keeps_books: boolean;
}
/** Un tramo de la historia: «hasta el ejercicio AAAA rigió esto». */
export interface EntityTaxHistoryRow extends EntityTaxYear {
  until_year: number;
}

export interface LegalEntity {
  id: string;
  legal_name: string;
  ruc: string | null;
  keeps_books: boolean;
  regime: Regime | null;
  is_default: boolean;
}
export interface OrgUnitKind {
  id: string;
  name: string;
  sort_order: number;
}
export interface OrgUnit {
  id: string;
  parent_id: string | null;
  kind_id: string;
  name: string;
  path: string;
}
export interface Branch {
  id: string;
  legal_entity_id: string;
  org_unit_id: string | null;
  name: string;
  address: string | null;
  city: string | null;
  status: BranchStatus;
  is_default: boolean;
  /** 6.1: cuántas mesas tiene (1 a 200) y si recibe pedidos de la web. */
  table_count: number;
  web_orders: boolean;
  /** 6.1 (22-oct): su punto en el mapa (el domicilio sale del más cercano). */
  lat: number | null;
  lng: number | null;
}
export interface CashRegister {
  id: string;
  branch_id: string;
  name: string;
  kind: "pos" | "web";
  active: boolean;
}
export interface BranchPermit {
  id: string;
  branch_id: string;
  kind: PermitKind;
  label: string | null;
  number: string | null;
  expires_on: string | null;
  notes: string | null;
}

/** Días antes del vencimiento en que un permiso pasa a «por vencer». */
const PERMIT_WARNING_DAYS = 30;
const DAY_MS = 86_400_000;

export type PermitState = "expired" | "soon" | "ok" | "no_date";

/** Estado de un permiso respecto de hoy (fecha AAAA-MM-DD de Ecuador). */
export function permitState(
  expiresOn: string | null,
  todayKey: string
): { state: PermitState; days: number | null } {
  if (!expiresOn) return { state: "no_date", days: null };
  const days = Math.round((Date.parse(expiresOn) - Date.parse(todayKey)) / DAY_MS);
  if (days < 0) return { state: "expired", days };
  return { state: days <= PERMIT_WARNING_DAYS ? "soon" : "ok", days };
}

export interface OrgTreeNode extends OrgUnit {
  depth: number;
}

/** Los hijos de cada nivel (null = arriba de todo), ordenados por nombre. */
function childrenByParent(units: OrgUnit[]): Map<string | null, OrgUnit[]> {
  const byParent = new Map<string | null, OrgUnit[]>();
  for (const u of units) {
    const list = byParent.get(u.parent_id) ?? [];
    list.push(u);
    byParent.set(u.parent_id, list);
  }
  for (const list of byParent.values()) list.sort((a, b) => a.name.localeCompare(b.name));
  return byParent;
}

/** El árbol en orden de lectura (padre, luego sus hijos), con la profundidad. */
export function orgTree(units: OrgUnit[]): OrgTreeNode[] {
  const byParent = childrenByParent(units);
  const out: OrgTreeNode[] = [];
  const walk = (parent: string | null, depth: number) => {
    for (const c of byParent.get(parent) ?? []) {
      out.push({ ...c, depth });
      walk(c.id, depth + 1);
    }
  };
  walk(null, 0);
  return out;
}

/** Sucursales con la predeterminada primero y luego por nombre. */
export function sortBranches(branches: Branch[]): Branch[] {
  return [...branches].sort(
    (a, b) => Number(b.is_default) - Number(a.is_default) || a.name.localeCompare(b.name)
  );
}

/** Un nivel del tablero (G02b) con los niveles y las sucursales que cuelgan de él. */
export interface OrgForestNode {
  unit: OrgUnit;
  children: OrgForestNode[];
  branches: Branch[];
}
/** El árbol anidado del tablero y las sucursales que no cuelgan de ningún nivel. */
export interface OrgForest {
  roots: OrgForestNode[];
  unassigned: Branch[];
}
/** Lo que se está moviendo en el tablero: un nivel o una sucursal. */
export interface Moving {
  type: "unit" | "branch";
  id: string;
  name: string;
}

/**
 * El árbol anidado para el tablero (G02b): cada nivel con sus hijos por
 * nombre y sus sucursales (la principal primero); las sucursales sin nivel, o
 * cuyo nivel no está en la lista, quedan en `unassigned`.
 */
export function orgForest(units: OrgUnit[], branches: Branch[]): OrgForest {
  const byParent = childrenByParent(units);
  const known = new Set(units.map((u) => u.id));
  const byUnit = new Map<string, Branch[]>();
  const unassigned: Branch[] = [];
  for (const b of sortBranches(branches)) {
    if (b.org_unit_id && known.has(b.org_unit_id)) {
      const list = byUnit.get(b.org_unit_id) ?? [];
      list.push(b);
      byUnit.set(b.org_unit_id, list);
    } else {
      unassigned.push(b);
    }
  }
  const build = (parent: string | null): OrgForestNode[] =>
    (byParent.get(parent) ?? []).map((unit) => ({
      unit,
      children: build(unit.id),
      branches: byUnit.get(unit.id) ?? [],
    }));
  return { roots: build(null), unassigned };
}

/**
 * true si el nivel `id` puede colgar de `newParentId` (G02b): arriba de todo
 * siempre; nunca de sí mismo ni de un nivel que cuelga de él. Es solo el
 * bloqueo visual del tablero: la base lo vuelve a comprobar (trigger de G02)
 * y un destino desconocido se deja pasar para que ella responda.
 */
export function canMoveUnit(
  units: OrgUnit[],
  id: string,
  newParentId: string | null
): boolean {
  if (newParentId === null) return true;
  const parentOf = new Map(units.map((u) => [u.id, u.parent_id]));
  const seen = new Set<string>();
  let cursor: string | null = newParentId;
  while (cursor !== null && !seen.has(cursor)) {
    if (cursor === id) return false;
    seen.add(cursor);
    cursor = parentOf.get(cursor) ?? null;
  }
  return true;
}
