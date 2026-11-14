/**
 * Contabilidad (G16a, docs/36): los tipos de lo que devuelven las RPC y las
 * reglas puras del panel (sumas del editor, montos para el CSV, el árbol del
 * plan de cuentas). La base decide y vuelve a validar todo; aquí solo se
 * ayuda a escribir y a leer.
 */
import type {
  EntrySource,
  SyncInfo,
  UnclassifiedCounts,
} from "@/lib/accounting-auto-pure";

export type AccountType = "asset" | "liability" | "equity" | "income" | "expense";
export type AccountSection =
  | "current"
  | "non_current"
  | "equity"
  | "operating_income"
  | "other_income"
  | "cost_of_sales"
  | "operating_expense"
  | "other_expense";

/** Las secciones de cada tipo de cuenta (la base exige la misma regla). */
export const SECTIONS_BY_TYPE: Record<AccountType, readonly AccountSection[]> = {
  asset: ["current", "non_current"],
  liability: ["current", "non_current"],
  equity: ["equity"],
  income: ["operating_income", "other_income"],
  expense: ["cost_of_sales", "operating_expense", "other_expense"],
};
export const ACCOUNT_TYPES = Object.keys(SECTIONS_BY_TYPE) as AccountType[];

export type EntryFamily =
  | "sales"
  | "cash"
  | "purchases"
  | "expenses"
  | "delivery"
  | "payroll"
  | "depreciation"
  | "assets"
  | "inventory"
  | "manual"
  | "opening"
  | "closing";
export type EntryStatus = "draft" | "posted";
export const ENTRY_FAMILIES: readonly EntryFamily[] = [
  "sales",
  "cash",
  "purchases",
  "expenses",
  "delivery",
  "payroll",
  "depreciation",
  "assets",
  "inventory",
  "manual",
  "opening",
  "closing",
];

export interface AccountingEntity {
  id: string;
  legal_name: string;
  ruc: string | null;
  keeps_books: boolean;
  is_default: boolean;
}

export interface AccountingBranch {
  id: string;
  name: string;
  legal_entity_id: string;
}

export interface AccountingPeriod {
  legal_entity_id: string;
  period: string;
  status: "open" | "closed";
  closed_at: string | null;
  reopened_at: string | null;
  reopen_reason: string | null;
}

/** Lo que devuelve `acct_overview`. */
export interface AccountingOverview {
  today: string;
  is_owner: boolean;
  can_manage: boolean;
  can_approve: boolean;
  can_close: boolean;
  settings: {
    start_date: string | null;
    inventory_method: "periodic" | "perpetual";
    chart_validated_at: string | null;
  };
  has_posted: boolean;
  /** G16b: cuándo corrió la generación y qué dejó; lo que espera clasificación. */
  sync: SyncInfo;
  unclassified: UnclassifiedCounts;
  entities: AccountingEntity[];
  branches: AccountingBranch[];
  drafts: {
    family: EntryFamily;
    origin: "auto" | "manual";
    count: number;
    debit: number;
  }[];
  suspense: {
    account_id: string;
    code: string;
    name: string;
    legal_entity_id: string;
    balance: number;
  }[];
  unmapped_roles: string[];
  periods: AccountingPeriod[];
}

export interface LedgerAccount {
  id: string;
  code: string;
  name: string;
  parent_id: string | null;
  type: AccountType;
  section: AccountSection;
  is_postable: boolean;
  active: boolean;
  is_suspense: boolean;
  seeded: boolean;
  has_lines: boolean;
}

export interface LedgerRole {
  key: string;
  expected_type: AccountType;
  is_suspense: boolean;
  family: string;
  account_id: string | null;
  /** Retirado (D70, F-290): ningún asiento lo usa; sale solo si ya tenía cuenta. */
  retired: boolean;
}

/** Lo que devuelve `acct_chart`. */
export interface ChartData {
  can_manage: boolean;
  accounts: LedgerAccount[];
  roles: LedgerRole[];
}

export interface EntrySummary {
  id: string;
  seq: number;
  number: number | null;
  entry_date: string;
  family: EntryFamily;
  origin: "auto" | "manual";
  memo: string;
  status: EntryStatus;
  legal_entity_id: string;
  branch_id: string | null;
  reversal_of: string | null;
  reversed_by: string | null;
  warnings: number;
  debit: number;
  credit: number;
}

/** Lo que devuelve `acct_entries_list`. */
export interface EntriesPage {
  entries: EntrySummary[];
  page_size: number;
  can_approve: boolean;
  can_manage: boolean;
}

export interface EntryLine {
  line_no: number;
  account_id: string;
  code: string;
  name: string;
  role: string | null;
  debit: number;
  credit: number;
  branch_id: string | null;
  branch: string | null;
  cost_center: string | null;
  memo: string | null;
}

/** Lo que devuelve `acct_entry_detail`. */
export interface EntryDetail {
  entry: Omit<EntrySummary, "warnings" | "debit" | "credit"> & {
    legal_name: string;
    created_at: string;
    approved_at: string | null;
    edited_at: string | null;
    warnings: string[];
    mine: boolean;
    period_closed: boolean;
  };
  lines: EntryLine[];
  /** G16b: los orígenes de un automático (hasta 200) y cuántos son. */
  sources: EntrySource[];
  source_count: number;
  can_approve: boolean;
  can_manage: boolean;
}

/** Una línea del editor de asientos, como la escribe la persona. */
export interface DraftLine {
  account_id: string;
  debit: string;
  credit: string;
  branch_id: string;
  memo: string;
}

const CENTS = 100;
const MONEY = /^\d{1,10}([.,]\d{1,2})?$/;

/** Un monto escrito («12,50» o «12.5») en centavos; vacío = 0; inválido = null. */
export function toCents(text: string): number | null {
  const t = text.trim();
  if (t === "") return 0;
  if (!MONEY.test(t)) return null;
  const [int, dec = ""] = t.replace(",", ".").split(".");
  return Number(int) * CENTS + Number(dec.padEnd(2, "0"));
}

/** Las sumas del editor: si cuadra y si cada línea es válida (un solo lado, cuenta elegida). */
export function draftTotals(lines: readonly DraftLine[]): {
  debit: number;
  credit: number;
  diff: number;
  linesOk: boolean;
  balanced: boolean;
} {
  let debit = 0;
  let credit = 0;
  let linesOk = lines.length >= 2;
  for (const l of lines) {
    const d = toCents(l.debit);
    const c = toCents(l.credit);
    if (d === null || c === null || !l.account_id || d > 0 === c > 0) linesOk = false;
    debit += d ?? 0;
    credit += c ?? 0;
  }
  return {
    debit: debit / CENTS,
    credit: credit / CENTS,
    diff: (debit - credit) / CENTS,
    linesOk,
    balanced: debit === credit && debit > 0,
  };
}

/** Las cuentas en orden de código, con su profundidad en el árbol. */
export function chartTree(accounts: readonly LedgerAccount[]): (LedgerAccount & {
  depth: number;
})[] {
  const key = (code: string) => code.split(".").map(Number);
  const cmp = (a: LedgerAccount, b: LedgerAccount) => {
    const [x, y] = [key(a.code), key(b.code)];
    for (let i = 0; i < Math.max(x.length, y.length); i++) {
      if ((x[i] ?? -1) !== (y[i] ?? -1)) return (x[i] ?? -1) - (y[i] ?? -1);
    }
    return 0;
  };
  const byId = new Map(accounts.map((a) => [a.id, a]));
  const depth = (a: LedgerAccount): number => {
    let d = 0;
    let p = a.parent_id ? byId.get(a.parent_id) : undefined;
    while (p) {
      d += 1;
      p = p.parent_id ? byId.get(p.parent_id) : undefined;
    }
    return d;
  };
  return [...accounts].sort(cmp).map((a) => ({ ...a, depth: depth(a) }));
}

/** Las cuentas que reciben movimientos y están activas (para elegir en el editor). */
export function postableAccounts(accounts: readonly LedgerAccount[]): LedgerAccount[] {
  return chartTree(accounts).filter((a) => a.is_postable && a.active);
}

/**
 * El ejercicio que propone «Cierre del ejercicio» (Periodos): el año pasado,
 * salvo que los libros empiecen después; nunca antes del año de inicio, que
 * es el mínimo del campo (lote 4, p3: con los libros desde julio de 2026, el
 * 3-nov-2026 proponía 2025, fuera de su propio rango).
 */
export function defaultCloseYear(today: string, startDate: string | null): number {
  const thisYear = Number(today.slice(0, 4));
  const firstYear = startDate ? Number(startDate.slice(0, 4)) : thisYear;
  return Math.max(thisYear - 1, firstYear);
}
