import type { AssetDisposal, FiscalClass } from "@/lib/assets-pure";

/**
 * Activos fijos (G15a y G15b, docs/37): los tipos de los reportes del
 * ejercicio, de las líneas de un mes cerrado y de la toma física, tal como
 * los devuelven `asset_reports`, `asset_period_lines` y `asset_count_detail`.
 */
export interface AssetMovementRow {
  fiscal_class: FiscalClass;
  assets_open: number;
  assets_close: number;
  cost_open: number;
  additions: number;
  disposals_cost: number;
  cost_close: number;
  dep_open: number;
  dep_charge: number;
  dep_disposed: number;
  dep_close: number;
  net_close: number;
}

export interface AssetReportsData {
  fiscal_year: number;
  legal_entity_id: string;
  entities: { id: string; legal_name: string }[];
  months_closed: number;
  /**
   * Lote 4 (p3): los meses del ejercicio desde el primer mes del sistema
   * (6 si empezó en julio; 12 si empezó antes; 0 si el ejercicio es anterior).
   */
  months_expected: number;
  /** El primer mes del ejercicio con depreciación del sistema (`YYYY-MM-01`), o null. */
  first_period: string | null;
  /** Diciembre cerrado en la depreciación: la regla de `asset_close_year`. */
  year_ready: boolean;
  /**
   * La fecha del saldo inicial de la depreciación (`YYYY-MM-DD`): el 31-dic
   * anterior o, en el ejercicio en que empieza el sistema, el día antes de
   * su primer mes (lo anterior es saldo de apertura, docs/37 §4).
   */
  opening_at: string;
  movement: AssetMovementRow[];
  reconciliation: {
    book_depreciation: number;
    deductible_depreciation: number;
    permanent_difference: number;
    temporary_generated: number;
    temporary_reversed: number;
    catch_up_lines: number;
  };
  disposals: (AssetDisposal & { asset_id: string; code: string; name: string })[];
  year_close: {
    closed_at: string;
    rate: number;
    assets: number;
    temporary_generated: number;
    temporary_reversed: number;
    tax_generated: number;
    tax_reversed: number;
    ledger: {
      asset_id: string;
      code: string;
      name: string;
      generated: number;
      reversed: number;
      tax_generated: number;
      tax_reversed: number;
      source: "depreciation" | "disposal" | "both";
    }[];
  } | null;
  deferred_rate: number;
  municipal: {
    net_fixed_assets: number;
    total_assets: number;
    current_liabilities: number;
    books: boolean;
  };
}

/** Qué dice el bloque del cierre del ejercicio de Activos → Reportes. */
export type AssetYearCloseState = "closed" | "ready" | "no_permission" | "incomplete";

/**
 * Lote 4 (p3): el ejercicio se cierra con diciembre cerrado (`year_ready`,
 * la regla de la base), no con doce meses: en el primer ejercicio el
 * sistema puede tener menos.
 */
export function assetYearCloseState(
  data: Pick<AssetReportsData, "year_close" | "year_ready">,
  canClose: boolean
): AssetYearCloseState {
  if (data.year_close) return "closed";
  if (!data.year_ready) return "incomplete";
  return canClose ? "ready" : "no_permission";
}

/**
 * Lote 4 (p3): el saldo inicial de la depreciación no es el del 31-dic
 * anterior, sino el del día antes del primer mes del sistema (el ejercicio
 * en que empieza): la columna y la nota lo dicen.
 */
export function openingIsSystemStart(
  data: Pick<AssetReportsData, "fiscal_year" | "opening_at">
): boolean {
  return data.opening_at !== `${data.fiscal_year - 1}-12-31`;
}

export interface AssetPeriodLine {
  asset_id: string;
  code: string;
  name: string;
  branch: string;
  legal_entity_id: string;
  month_index: number;
  schedule_period: string;
  book_amount: number;
  deductible_amount: number;
  temporary_difference: number;
  permanent_difference: number;
  catch_up: boolean;
}

export interface AssetPeriodLinesData {
  period: string;
  lines: AssetPeriodLine[];
  totals: { book: number; deductible: number; lines: number };
}

export interface AssetCountItem {
  asset_id: string;
  code: string;
  name: string;
  branch: string;
  seen_at?: string;
  condition?: "ok" | "damaged";
  note?: string | null;
  location?: string | null;
}

export interface AssetCountData {
  count: {
    id: string;
    fiscal_year: number;
    branch_id: string | null;
    branch: string | null;
    note: string | null;
    started_at: string;
    closed_at: string | null;
    found: number | null;
    missing: number | null;
    seen: AssetCountItem[];
    pending: AssetCountItem[];
  } | null;
  recent: {
    id: string;
    fiscal_year: number;
    branch: string | null;
    started_at: string;
    closed_at: string | null;
    found: number | null;
    missing: number | null;
  }[];
  can_manage: boolean;
}
