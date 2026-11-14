/**
 * Contabilidad (G16a, docs/36): los reportes (libro diario, mayor y balance
 * de comprobación) como los devuelven las RPC, y los ayudantes de fechas y
 * montos para mostrarlos y bajarlos en CSV.
 */
import type { AccountSection, AccountType, EntryFamily } from "@/lib/accounting-pure";
import { csvAmount } from "@/lib/csv-pure";

/** Lo que devuelve `acct_journal`. */
export interface JournalData {
  legal_entity_id: string;
  from: string;
  to: string;
  truncated: boolean;
  count: number;
  entries: {
    id: string;
    number: number | null;
    entry_date: string;
    family: EntryFamily;
    memo: string;
    provisional: boolean;
    lines: {
      code: string;
      name: string;
      debit: number;
      credit: number;
      branch: string | null;
      memo: string | null;
    }[];
  }[];
}

/** Lo que devuelve `acct_ledger`. */
export interface LedgerData {
  account: { id: string; code: string; name: string; type: AccountType };
  legal_entity_id: string;
  from: string;
  to: string;
  opening: number;
  closing: number;
  truncated: boolean;
  count: number;
  movements: {
    entry_id: string;
    number: number | null;
    entry_date: string;
    memo: string;
    line_memo: string | null;
    branch: string | null;
    debit: number;
    credit: number;
    balance: number;
  }[];
}

/** Lo que devuelve `acct_trial_balance`. */
export interface TrialBalanceData {
  legal_entity_id: string;
  from: string;
  to: string;
  accounts: {
    account_id: string;
    code: string;
    name: string;
    type: AccountType;
    opening_debit: number;
    opening_credit: number;
    debit: number;
    credit: number;
    closing_debit: number;
    closing_credit: number;
  }[];
  totals: {
    debit: number;
    credit: number;
    closing_debit: number;
    closing_credit: number;
  };
}

/** Una fila de los estados financieros (G16b). */
export interface StatementRow {
  account_id: string;
  code: string;
  name: string;
  type: AccountType;
  section: AccountSection;
  amount: number;
}

/** Lo que devuelve `acct_statements` (G16b). */
export interface StatementsData {
  legal_entity_id: string;
  from: string;
  to: string;
  income_statement: {
    rows: StatementRow[];
    income: number;
    expenses: number;
    result: number;
    ytd_result: number;
  };
  financial_position: {
    rows: StatementRow[];
    assets: number;
    liabilities: number;
    equity: number;
    open_result: number;
    balanced: boolean;
  };
}

/** Lo que devuelve `acct_reconciliation` (G16b). */
export interface ReconciliationData {
  legal_entity_id: string;
  month: string;
  drafts: number;
  sync_errors: number;
  sales: {
    paid: number;
    orders: number;
    cancelled_paid: number;
    /** El dinero de los asientos de ventas y anticipos (D69, F-277). */
    books: number;
    /**
     * Lo devuelto por la caja en el mes (a pedidos cobrados en otro turno y
     * anticipos en efectivo): lo cobrado ya lo resta y los libros lo sacan
     * por los asientos de caja (D69).
     */
    refund_movements: number;
    revenue: number;
    vat: number;
  };
  cash: {
    books: number;
    counted_total: number;
    registers: {
      register_id: string;
      register: string;
      branch: string;
      books: number;
      counted: number | null;
      counted_at: string | null;
    }[];
  };
  vat: { books: number; invoiced: number; invoices: number; credit_notes: number };
  payroll: {
    employer_cost: number;
    runs: number;
    /** 5.2.01 a 5.2.07 de los asientos de las nóminas (D69, F-277). */
    books: number;
    /** Los demás gastos de personal: salidas, utilidades, salario digno y lo clasificado a mano. */
    other_books: number;
  };
  drivers: { unpaid: number; payable: number };
  finance: {
    revenue: number;
    unpaid: number;
    delivery_fees: number;
    books_revenue: number;
    books_vat: number;
    books_returns: number;
  };
  suspense: {
    cash_unclassified: number;
    expense_unclassified: number;
    unidentified_receipts: number;
  };
}

/**
 * Las filas de un estado agrupadas por clase y sección, en el orden del plan.
 * Lote 4 (p3): «corriente» y «no corriente» son secciones del activo y del
 * pasivo a la vez; un grupo nuevo empieza cuando cambia cualquiera de las
 * dos, así el pasivo corriente no se pega al activo ni se confunde con él.
 */
export function groupBySection(
  rows: StatementRow[]
): { type: AccountType; section: AccountSection; rows: StatementRow[] }[] {
  const out: { type: AccountType; section: AccountSection; rows: StatementRow[] }[] = [];
  for (const r of rows) {
    const last = out.at(-1);
    if (last && last.type === r.type && last.section === r.section) last.rows.push(r);
    else out.push({ type: r.type, section: r.section, rows: [r] });
  }
  return out;
}

/**
 * La clave (en `admin.accounting.statements`) del nombre de una sección de
 * los estados. La NIIF para las PYMES (Sección 4, párrafos 4.4 a 4.8) pide
 * presentar los activos corrientes y no corrientes y los pasivos corrientes
 * y no corrientes como categorías separadas del estado de situación
 * financiera: en el activo y el pasivo la sección lleva su clase («Activo
 * corriente», «Pasivo corriente»…); las demás (patrimonio, ingresos, costos
 * y gastos) ya son unívocas. La usan la pantalla y el CSV.
 */
export function statementSectionKey(type: AccountType, section: AccountSection): string {
  return (type === "asset" || type === "liability") &&
    (section === "current" || section === "non_current")
    ? `sections_by_type.${type}.${section}`
    : `sections.${section}`;
}

/**
 * El monto de los CSV vive en `lib/csv-pure.ts` desde D99, con el resto del
 * formato de los CSV del panel; se reexporta para los reportes, el rol
 * general y sus pruebas, que lo toman de aquí.
 */
export { csvAmount };

/** Los textos del CSV de los estados (de `admin.accounting.statements`). */
export interface StatementsCsvLabels {
  /** El nombre de la sección; con la clase, porque «corriente» es del activo y del pasivo. */
  section: (s: AccountSection, type: AccountType) => string;
  total: string;
  income: string;
  expenses: string;
  result: string;
  ytdResult: string;
  assets: string;
  liabilities: string;
  equity: string;
  openResult: string;
  /** «Pasivo + Patrimonio + resultado sin cerrar»: igual al activo si cuadra. */
  check: string;
}

/**
 * Las filas del CSV de los estados financieros (F-287): las cuentas del
 * estado de resultados y sus cuatro totales, y las de la situación
 * financiera y sus cinco (con el resultado sin cerrar y la comprobación
 * Pasivo + Patrimonio + resultado sin cerrar, que es igual al activo). Así el
 * balance descargado cuadra solo; antes bajaban solo las cuentas. Las cifras
 * vienen de `acct_statements`: aquí no se calcula nada más que esa suma.
 */
export function statementsCsvRows(
  data: StatementsData,
  l: StatementsCsvLabels
): string[][] {
  const accounts = (rows: StatementRow[]) =>
    rows.map((r) => [
      l.section(r.section, r.type),
      r.code,
      r.name,
      csvAmount(Number(r.amount)),
    ]);
  const total = (label: string, n: number) => [l.total, "", label, csvAmount(Number(n))];
  const inc = data.income_statement;
  const pos = data.financial_position;
  return [
    ...accounts(inc.rows),
    total(l.income, inc.income),
    total(l.expenses, inc.expenses),
    total(l.result, inc.result),
    total(l.ytdResult, inc.ytd_result),
    ...accounts(pos.rows),
    total(l.assets, pos.assets),
    total(l.liabilities, pos.liabilities),
    total(l.equity, pos.equity),
    total(l.openResult, pos.open_result),
    total(
      l.check,
      Number(pos.liabilities) + Number(pos.equity) + Number(pos.open_result)
    ),
  ];
}

/** El primer día del mes de una fecha (`YYYY-MM-DD`). */
export function monthStart(day: string): string {
  return `${day.slice(0, 7)}-01`;
}

/** El último día del mes de una fecha (`YYYY-MM-DD`). */
export function monthEnd(day: string): string {
  const [y, m] = day.slice(0, 7).split("-").map(Number);
  const last = new Date(Date.UTC(y, m, 0)).getUTCDate();
  return `${day.slice(0, 7)}-${String(last).padStart(2, "0")}`;
}
