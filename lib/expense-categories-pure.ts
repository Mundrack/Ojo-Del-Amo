import type { Expense } from "@/lib/types";

/**
 * Los rubros de los gastos fijos y su calendario (F-214, decisión del dueño
 * del 27-oct): cada gasto con su categoría, el próximo día de pago y lo que
 * toca pagar en el mes. Los sueldos no son un rubro: viven en RRHH (F-212).
 * Sin dependencias, para probarlo sin base.
 */

/** Los rubros, en el orden de la pantalla (los mismos de expenses_category_check). */
export const EXPENSE_CATEGORIES = [
  "arriendo",
  "servicios",
  "honorarios",
  "publicidad",
  "mantenimiento",
  "impuestos",
  "otros",
] as const;
export type ExpenseCategory = (typeof EXPENSE_CATEGORIES)[number];

const SALARY_WORDS =
  /\b(sueldos?|salarios?|n[oó]minas?|quincenas?|d[eé]cimos?|iess|aguinaldo)\b/i;
/** F-212: un nombre que parece un sueldo (el aviso de Gastos: van en RRHH). */
export function looksLikeSalary(name: string): boolean {
  return SALARY_WORDS.test(name);
}

const pad = (n: number) => String(n).padStart(2, "0");
const daysIn = (y: number, m: number) => new Date(Date.UTC(y, m, 0)).getUTCDate();
const key = (y: number, m: number, d: number) =>
  `${y}-${pad(m)}-${pad(Math.min(d, daysIn(y, m)))}`;

/**
 * El próximo día de pago desde `todayKey` (incluido): la fecha si el gasto
 * cae un día fijo (o es único y todavía no llega); null si se reparte cada
 * día (semanal, o mensual y anual sin día de pago) o si ya no corre.
 */
export function nextPayment(e: Expense, todayKey: string): string | null {
  if (e.voided_at || (e.end_date && e.end_date < todayKey)) return null;
  const [y, m] = todayKey.split("-").map(Number);
  let next: string | null = null;
  if (e.frequency === "unico") {
    next = e.start_date >= todayKey ? e.start_date : null;
  } else if (e.frequency === "mensual" && e.bill_day) {
    const here = key(y, m, e.bill_day);
    next =
      here >= todayKey
        ? here
        : key(m === 12 ? y + 1 : y, m === 12 ? 1 : m + 1, e.bill_day);
  } else if (e.frequency === "anual" && e.bill_day) {
    const month = Number(e.start_date.slice(5, 7));
    const here = key(y, month, e.bill_day);
    next = here >= todayKey ? here : key(y + 1, month, e.bill_day);
  }
  if (next && next < e.start_date) next = null;
  if (next && e.end_date && next > e.end_date) return null;
  return next;
}

/** Los gastos agrupados por rubro, en el orden de EXPENSE_CATEGORIES (sin grupos vacíos). */
export function groupByCategory<T extends Pick<Expense, "category">>(
  rows: T[]
): { category: ExpenseCategory; rows: T[] }[] {
  return EXPENSE_CATEGORIES.map((category) => ({
    category,
    rows: rows.filter((r) => (r.category ?? "otros") === category),
  })).filter((g) => g.rows.length > 0);
}

/** Lo que toca pagar desde hoy hasta fin de mes, por fecha (los que caen un día fijo). */
export function monthAgenda(
  rows: Expense[],
  todayKey: string
): { date: string; expense: Expense }[] {
  const monthEnd = `${todayKey.slice(0, 8)}${pad(daysIn(Number(todayKey.slice(0, 4)), Number(todayKey.slice(5, 7))))}`;
  return rows
    .map((expense) => ({ date: nextPayment(expense, todayKey), expense }))
    .filter(
      (x): x is { date: string; expense: Expense } => !!x.date && x.date <= monthEnd
    )
    .sort(
      (a, b) =>
        a.date.localeCompare(b.date) || a.expense.name.localeCompare(b.expense.name)
    );
}
