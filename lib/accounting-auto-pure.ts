/**
 * Contabilidad, los asientos automáticos (G16b, docs/36): los tipos de lo
 * que devuelven las RPC de generar, simular y clasificar, y lo puro para
 * mostrarlo. La base decide y vuelve a validar todo.
 */
import type { EntryFamily } from "@/lib/accounting-pure";
import { formatMoney } from "@/lib/utils";

/** Los orígenes que entran a los libros. */
export type SourceType =
  | "order"
  | "driver_cost"
  | "cash_movement"
  | "cash_close"
  | "purchase"
  | "expense"
  | "payroll_run"
  | "termination"
  | "profit_sharing"
  | "depreciation_period"
  | "asset_event";

/** Lo que dejó una corrida de `acct_generate_core` (manual, del cron o del cierre). */
export interface SyncResult {
  ok: boolean;
  from?: string;
  to?: string;
  synced?: number;
  unchanged?: number;
  skipped?: number;
  error_count?: number;
  drafts?: number;
  /** El cursor de la tanda cuando queda más por procesar (`acct_generate`). */
  next?: string | null;
  error?: string;
  message?: string;
}

/** Suma lo que dejaron las tandas de una misma generación; lo demás, de la última. */
export function mergeSyncResults(acc: SyncResult | null, r: SyncResult): SyncResult {
  if (!acc) return r;
  return {
    ...r,
    synced: (acc.synced ?? 0) + (r.synced ?? 0),
    unchanged: (acc.unchanged ?? 0) + (r.unchanged ?? 0),
    skipped: (acc.skipped ?? 0) + (r.skipped ?? 0),
    error_count: (acc.error_count ?? 0) + (r.error_count ?? 0),
  };
}

export interface SyncError {
  source_type: SourceType;
  source_id: string;
  /**
   * El sqlstate del fallo (F-360, `acct_generate_core` v9): con P0001 el
   * `message` es el propio de la base; con otro, un texto propio con ese
   * código, sin el de Postgres.
   */
  code?: string;
  message: string;
}

/** El estado de la generación que trae `acct_overview`. */
export interface SyncInfo {
  last_synced_at: string | null;
  result: SyncResult | Record<string, never>;
  errors: SyncError[];
}

/** Lo que espera clasificación (conteos del resumen). */
export interface UnclassifiedCounts {
  expenses: number;
  cash_movements: number;
}

/** Una parte de la frase «sin cuenta»: su clave en `admin.accounting.summary` y cuántos. */
export interface UnclassifiedPart {
  key: "unclassified_expenses" | "unclassified_cash";
  count: number;
}

/**
 * Lote 4 (p3): los orígenes sin cuenta que no son cero, en orden, para armar
 * «Hay 2 movimientos de caja sin cuenta…» sin enumerar «0 gastos fijos». Son
 * orígenes todavía sin asiento (`acct_overview`), no el saldo de una cuenta
 * «por clasificar» de los libros (`suspense`): por eso la tarjeta de los
 * libros los dice aparte.
 */
export function unclassifiedParts(u: UnclassifiedCounts): UnclassifiedPart[] {
  const parts: UnclassifiedPart[] = [
    { key: "unclassified_expenses", count: Number(u.expenses) },
    { key: "unclassified_cash", count: Number(u.cash_movements) },
  ];
  return parts.filter((p) => p.count > 0);
}

/** Un origen de un asiento automático (lo guardado en el puente, sin datos personales). */
export interface EntrySource {
  source_type: SourceType;
  source_id: string;
  revision: number;
  effective_date: string;
  debit: number;
  credit: number;
  /** Lo que se sabe del origen: el código corto del pedido y su total, el mes de la nómina… */
  state: Record<string, unknown>;
}

/** Un asiento como quedaría (lo que devuelve `acct_preview`). */
export interface PreviewEntry {
  family: EntryFamily;
  entry_date: string;
  memo: string;
  warnings: string[];
  lines: {
    code: string;
    name: string;
    debit: number;
    credit: number;
    branch: string | null;
  }[];
}

export interface PreviewData {
  simulated: true;
  /** El rango tenía más orígenes que una tanda: se simularon los primeros. */
  partial?: boolean;
  result: SyncResult;
  entries: PreviewEntry[];
}

/** Lo que devuelve `acct_classification_list`. */
export interface ClassificationData {
  days: number;
  can_manage: boolean;
  expenses: {
    id: string;
    name: string;
    amount: number;
    frequency: string;
    start_date: string;
    end_date: string | null;
    account_id: string | null;
  }[];
  cash_movements: {
    id: string;
    kind: "in" | "out" | "refund";
    amount: number;
    reason: string;
    at: string;
    branch: string;
    register: string;
    account_id: string | null;
  }[];
  purchases: {
    id: string;
    item: string;
    total: number;
    at: string;
    inventory_item_id: string | null;
    account_id: string | null;
  }[];
}

/**
 * Un resumen legible de un origen para la pantalla (sin datos personales),
 * con los montos en el idioma del panel (D109; antes «17.00»).
 */
export function sourceLabel(s: EntrySource, locale: string): string {
  const st = s.state;
  const text = (k: string) => (typeof st[k] === "string" ? (st[k] as string) : null);
  const num = (k: string) => (typeof st[k] === "number" ? (st[k] as number) : null);
  const amount = (k: string) => (num(k) === null ? null : formatMoney(num(k), locale));
  switch (s.source_type) {
    case "order":
      return [text("code"), amount("total"), text("method")].filter(Boolean).join(" · ");
    case "driver_cost":
      return [text("code"), amount("driver_cost")].filter(Boolean).join(" · ");
    case "cash_movement":
      return [text("kind"), amount("amount")].filter(Boolean).join(" · ");
    case "cash_close":
      return num("difference") !== null ? `Δ ${amount("difference")}` : "";
    case "purchase":
      return [text("item"), amount("total")].filter(Boolean).join(" · ");
    case "expense":
      return [text("month"), amount("amount")].filter(Boolean).join(" · ");
    case "payroll_run":
      return [text("period"), num("slips") !== null ? `${num("slips")} roles` : null]
        .filter(Boolean)
        .join(" · ");
    case "termination":
      return [text("terminated_on"), text("cause")].filter(Boolean).join(" · ");
    case "profit_sharing":
      return text("fiscal_year") ?? String(num("fiscal_year") ?? "");
    case "depreciation_period":
      return [text("period"), amount("book_total")].filter(Boolean).join(" · ");
    case "asset_event":
      return [
        text("code"),
        text("kind"),
        num("fiscal_year") !== null ? String(num("fiscal_year")) : null,
      ]
        .filter(Boolean)
        .join(" · ");
    default:
      return "";
  }
}

/** El rango por defecto de «Generar»: desde el inicio del mes de hoy hasta hoy. */
export function defaultGenerateRange(today: string): { from: string; to: string } {
  return { from: `${today.slice(0, 7)}-01`, to: today };
}
