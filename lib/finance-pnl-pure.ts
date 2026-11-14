import { csvAmount } from "@/lib/csv-pure";
import { toCsv } from "@/lib/marketing-pure";

/**
 * El estado de resultados de gestión de Finanzas → Resultados (H36,
 * `finance_pnl`): sus líneas en el orden de la pantalla, los totales y el
 * CSV. Desde la revisión del 27-oct (F-212) suma la nómina de RRHH y la
 * depreciación de Activos, y aparte los anticipos retenidos de las reservas.
 * Desde D73 (F-283), «Salidas y utilidades» después de la nómina: el
 * desahucio y las indemnizaciones de las liquidaciones y las utilidades y el
 * salario digno, en el orden de 5.2.08–5.2.10 de los libros, y después la
 * depreciación (5.4.01 desde D104).
 */

/** Las líneas del estado de resultados, en el orden de la pantalla. */
export const PNL_LINES = [
  "gross_sales",
  "delivery_income",
  "vat",
  "net_sales",
  "cogs",
  "gross_margin",
  "expenses_total",
  "purchases_expensed",
  "waste",
  "adjustments",
  "courtesies",
  "delivery_cost",
  "payroll",
  "settlements",
  "depreciation",
  "operating_total",
  "operating_result",
  "other_income",
  "result",
] as const;
export type PnlLine = (typeof PNL_LINES)[number];
/** Las que se muestran como totales (en negrita). */
export const PNL_TOTALS: readonly PnlLine[] = [
  "net_sales",
  "gross_margin",
  "operating_result",
  "result",
];

export interface PnlMonth extends Record<PnlLine, number> {
  month: string;
  orders: number;
  by_channel: Record<string, number>;
  gross_margin_pct: number | null;
  /** Cada gasto fijo con su rubro (F-214). */
  expenses: { name: string; amount: number; category?: string }[];
  /**
   * Lote 4 (p3): el mes terminó con bienes que deprecian y Activos no cerró su
   * depreciación: `depreciation` todavía no la trae.
   */
  depreciation_pending?: boolean;
}

type PnlExpense = PnlMonth["expenses"][number];

/** El rubro de un gasto; uno sin rubro va a «otros» (F-214). */
const expenseCategory = (e: PnlExpense): string => e.category ?? "otros";

/** Un rubro del detalle de gastos con los nombres de sus gastos, sin repetir. */
export interface PnlExpenseGroup {
  category: string;
  names: string[];
}

/**
 * Los rubros de `categories` (en ese orden) que tienen gastos en algún mes,
 * cada uno con los nombres de sus gastos en orden alfabético (F-214).
 */
export function pnlExpenseGroups(
  months: PnlMonth[],
  categories: readonly string[]
): PnlExpenseGroup[] {
  return categories
    .map((category) => ({
      category,
      names: Array.from(
        new Set(
          months.flatMap((m) =>
            m.expenses.filter((e) => expenseCategory(e) === category).map((e) => e.name)
          )
        )
      ).sort(),
    }))
    .filter((g) => g.names.length > 0);
}

/** El subtotal de un rubro en un mes. */
export function pnlCategoryTotal(m: PnlMonth, category: string): number {
  return m.expenses
    .filter((e) => expenseCategory(e) === category)
    .reduce((s, e) => s + Number(e.amount), 0);
}

/**
 * Lo de un nombre dentro de su rubro en un mes: la suma de todos los gastos
 * con ese nombre (D119). Un arriendo que cambia de precio son dos gastos con
 * el mismo nombre en el mes («Ya no se paga» en el viejo y uno nuevo): la
 * fila decía solo el primero (480,00) mientras el rubro sumaba los dos
 * (780,00).
 */
export function pnlExpenseAmount(m: PnlMonth, category: string, name: string): number {
  return m.expenses
    .filter((e) => expenseCategory(e) === category && e.name === name)
    .reduce((s, e) => s + Number(e.amount), 0);
}

/** Los meses (`YYYY-MM`) cuya depreciación todavía no se cerró en Activos. */
export function depreciationPendingMonths(months: PnlMonth[]): string[] {
  return months.filter((m) => m.depreciation_pending === true).map((m) => m.month);
}

/**
 * El estado de resultados como CSV: una fila por línea, una columna por mes,
 * y los montos con la coma decimal (D99).
 */
export function pnlCsv(
  months: PnlMonth[],
  labels: Record<PnlLine, string>,
  first: string
): string {
  const header = [first, ...months.map((m) => m.month)];
  const rows = PNL_LINES.map((line) => [
    labels[line],
    ...months.map((m) => csvAmount(m[line] ?? 0)),
  ]);
  return toCsv(header, rows);
}
