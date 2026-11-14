import type { Expense } from "@/lib/types";

/**
 * Gastos fijos en la pantalla de Gastos (R6b-2). Un gasto no se borra:
 * termina (su último día) o se anula con motivo. Sin dependencias, para
 * probarlo sin base.
 */

/** Las pestañas de Gastos; `/admin/gastos` lleva a la primera. */
const EXPENSE_TABS = [
  { key: "stock", slug: "stock" },
  { key: "restaurant", slug: "restaurante" },
  { key: "household", slug: "hogar" },
] as const;

/** Las pestañas que ve la persona: el hogar es solo del dueño (DR34). */
export function expenseTabsFor(admin: boolean) {
  return admin
    ? [...EXPENSE_TABS]
    : EXPENSE_TABS.filter((tab) => tab.key !== "household");
}

/** Los vigentes (la lista y sus cuentas) y los anulados (aparte, con su motivo). */
export function splitExpenses(rows: Expense[]): { active: Expense[]; voided: Expense[] } {
  return {
    active: rows.filter((r) => !r.voided_at),
    voided: rows.filter((r) => !!r.voided_at),
  };
}

/**
 * D57: ¿corre el gasto el día `key` (`YYYY-MM-DD`)? Desde su `start_date`
 * hasta su `end_date`, los dos días incluidos. Es la única regla de
 * vigencia: la usan el reparto por día (`amountOnDay`), el costo mensual
 * (`monthlyBurn`, con `runningExpenses`) y Gastos; su gemelo en SQL es
 * `expense_amount_between`.
 */
export function isExpenseActiveOn(
  e: Pick<Expense, "start_date" | "end_date">,
  key: string
): boolean {
  if (e.start_date && key < e.start_date) return false;
  if (e.end_date && key > e.end_date) return false;
  return true;
}

/**
 * Los que corren el día `todayKey`: ni anulados, ni terminados antes, ni los
 * que empiezan después (D57, F-328 b). Con ellos se estima el costo mensual
 * (`monthlyBurn`). La agenda del mes no los usa: un gasto que empieza más
 * adelante en el mes sí toca pagarlo (`nextPayment` ya mira las fechas).
 */
export function runningExpenses(rows: Expense[], todayKey: string): Expense[] {
  return rows.filter((r) => !r.voided_at && isExpenseActiveOn(r, todayKey));
}
