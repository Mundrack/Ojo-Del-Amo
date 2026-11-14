import { CONTACT_RETENTION_DAYS } from "@/lib/legal";
import { MAX_TABLES, TABLES } from "@/lib/order-flow-pure";
import { parseUuid } from "@/lib/validation";

/**
 * Lo público del pedido guiado (6.1, docs/42) que da `get_guided_config()`:
 * los locales que reciben pedidos de la web con sus mesas, desde cuántas
 * personas salen los especiales para reservas y, desde F-338, el plazo de
 * Configuración → Datos que dice el permiso de salud. Qué es de «Agrégale» y
 * qué es de reservas llega con cada plato (su categoría, `menu-loader.ts`).
 * Lo que llega se lee con cuidado (regla S11); la regla de verdad la vuelve a
 * aplicar `create_order`.
 */
export interface GuidedBranch {
  id: string;
  name: string;
  address: string | null;
  tableCount: number;
  isDefault: boolean;
  /**
   * D116: el % de servicio y el tope de consumidor final de esa sucursal (los
   * de su entidad legal), para avisar lo que `create_order` va a sumar y
   * pedir en ella; null si la base no los mandó (rige el de la principal).
   */
  serviceChargePct: number | null;
  finalConsumerCap: number | null;
}

export interface GuidedConfig {
  branches: GuidedBranch[];
  specialsMinPeople: number;
  /** F-338: días que se conservan el contacto y las alergias de un pedido (`contact_retention_days`). */
  contactRetentionDays: number;
}

/** Mesas de la base (`branches.table_count`): de 1 a 200; 9 si no se sabe. */
const MIN_TABLES = 1;
/** «Reserva grande desde» (`reservation_specials_min_people`): de 2 a 50; 20 por defecto. */
const MIN_SPECIALS = 2;
const MAX_SPECIALS = 50;
const DEFAULT_SPECIALS = 20;
/** El plazo de contacto que acepta la base (`validate_app_setting`): de 30 a 3650 días. */
const MIN_RETENTION_DAYS = 30;
const MAX_RETENTION_DAYS = 3650;

/**
 * Lo de fábrica, mientras la base responde o si falla: lo mismo que la
 * migración. El plazo de `lib/legal` queda solo como respaldo (F-338).
 */
export const DEFAULT_GUIDED_CONFIG: GuidedConfig = {
  branches: [],
  specialsMinPeople: DEFAULT_SPECIALS,
  contactRetentionDays: CONTACT_RETENTION_DAYS,
};

const inRange = (n: number, min: number, max: number) =>
  Number.isInteger(n) && n >= min && n <= max;

/** Un monto de la base de 0 en adelante (número o texto numérico), o null. */
function amountOrNull(raw: unknown): number | null {
  if (typeof raw !== "number" && (typeof raw !== "string" || raw.trim() === ""))
    return null;
  const n = Number(raw);
  return Number.isFinite(n) && n >= 0 ? n : null;
}

/**
 * Una sucursal como la mandan `get_guided_config` y `my_order_branches`
 * (D116), o null si no tiene id o nombre.
 */
export function parseGuidedBranch(raw: unknown): GuidedBranch | null {
  if (!raw || typeof raw !== "object") return null;
  const x = raw as Record<string, unknown>;
  const id = typeof x.id === "string" ? parseUuid(x.id) : null;
  if (!id || typeof x.name !== "string" || !x.name.trim()) return null;
  const tables = Number(x.table_count);
  return {
    id,
    name: x.name,
    address: typeof x.address === "string" ? x.address : null,
    tableCount: inRange(tables, MIN_TABLES, MAX_TABLES) ? tables : TABLES,
    isDefault: x.is_default === true,
    serviceChargePct: amountOrNull(x.service_charge_pct),
    finalConsumerCap: amountOrNull(x.final_consumer_cap),
  };
}

/** La respuesta de `get_guided_config()`, o la de fábrica si no trae `ok`. */
export function parseGuidedConfig(raw: unknown): GuidedConfig {
  if (!raw || typeof raw !== "object" || (raw as { ok?: unknown }).ok !== true) {
    return DEFAULT_GUIDED_CONFIG;
  }
  const x = raw as Record<string, unknown>;
  const specials = Number(x.specials_min_people);
  const retention = Number(x.contact_retention_days);
  return {
    branches: Array.isArray(x.branches)
      ? x.branches.map(parseGuidedBranch).filter((b): b is GuidedBranch => b !== null)
      : [],
    specialsMinPeople: inRange(specials, MIN_SPECIALS, MAX_SPECIALS)
      ? specials
      : DEFAULT_SPECIALS,
    contactRetentionDays: inRange(retention, MIN_RETENTION_DAYS, MAX_RETENTION_DAYS)
      ? retention
      : CONTACT_RETENTION_DAYS,
  };
}

/** En una lista de sucursales: la elegida, o la principal, o la primera; null si no hay. */
export function branchIn(
  branches: GuidedBranch[],
  branchId: string | null
): GuidedBranch | null {
  return (
    branches.find((b) => b.id === branchId) ??
    branches.find((b) => b.isDefault) ??
    branches[0] ??
    null
  );
}

/** El local elegido, o el principal; null si la base no dio locales. */
export function branchFor(
  config: GuidedConfig,
  branchId: string | null
): GuidedBranch | null {
  return branchIn(config.branches, branchId);
}

/** Las mesas del local elegido (9 si la base no respondió). */
export function tablesFor(config: GuidedConfig, branchId: string | null): number {
  return branchFor(config, branchId)?.tableCount ?? TABLES;
}
