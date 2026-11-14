/**
 * Funciones puras de finanzas — SIN dependencia de servidor (Supabase).
 * Este archivo lo pueden importar client components sin arrastrar
 * `next/headers` al bundle del navegador (que rompía el build en Vercel).
 *
 * El fetch de datos vive en `lib/finance.ts` (solo servidor).
 */

import type { Expense, ExpenseFrequency } from "@/lib/types";
import { isExpenseActiveOn, runningExpenses } from "@/lib/expenses-pure";

/** Lo único que miran las reglas de un día: sirve un gasto completo o uno leído con columnas justas (H31a). */
export type ExpenseTerms = Pick<
  Expense,
  "amount" | "frequency" | "start_date" | "end_date" | "bill_day"
>;

/**
 * Costo mensual estimado de los gastos que corren el día `todayKey` (D57:
 * `runningExpenses`, sin anulados, terminados ni los que empiezan después):
 * semanal × 30/7, mensual, anual ÷ 12; el único no es recurrente. La fecha es
 * obligatoria para que Gastos, Finanzas e Inicio no den dos costos mensuales.
 */
export function monthlyBurn(
  list: Expense[] | null | undefined,
  todayKey: string
): number {
  return runningExpenses(list ?? [], todayKey).reduce((sum, e) => {
    const amt = Number(e.amount ?? 0);
    const f: ExpenseFrequency = e.frequency ?? "unico";
    if (f === "semanal") return sum + amt * (30 / 7);
    if (f === "mensual") return sum + amt;
    if (f === "anual") return sum + amt / 12;
    return sum + 0;
  }, 0);
}

/** Días reales del mes que contiene `key`. */
function daysInMonthOf(key: string): number {
  const [yy, mm] = key.split("-").map(Number);
  return new Date(Date.UTC(yy, mm, 0)).getUTCDate();
}

function isLeap(y: number): boolean {
  return (y % 4 === 0 && y % 100 !== 0) || y % 400 === 0;
}

/**
 * Cuánto contribuye este gasto al día `key` (YYYY-MM-DD).
 *
 * Reglas:
 *  - Único: 100% el día exacto de start_date.
 *  - Con bill_day (mensual/anual): 100% ese día del mes. Si el mes es
 *    más corto que bill_day, se usa el último día real del mes. Anual
 *    debe además coincidir el mes de start_date (aniversario).
 *  - Sin bill_day: prorrateo por DÍAS REALES del período
 *    (semanal: /7, mensual: /días del mes actual, anual: /365 o 366).
 */
export function amountOnDay(e: ExpenseTerms, key: string): number {
  if (!isExpenseActiveOn(e, key)) return 0;
  const amt = Number(e.amount ?? 0);
  const f: ExpenseFrequency = e.frequency ?? "unico";

  if (f === "unico") {
    return e.start_date === key ? amt : 0;
  }

  const [yy, mm, dd] = key.split("-").map(Number);

  if (e.bill_day != null && e.bill_day > 0) {
    const effective = Math.min(e.bill_day, daysInMonthOf(key));
    if (f === "mensual") return dd === effective ? amt : 0;
    if (f === "anual") {
      const startM = Number((e.start_date ?? "").slice(5, 7));
      return dd === effective && mm === startM ? amt : 0;
    }
  }

  if (f === "semanal") return amt / 7;
  if (f === "mensual") return amt / daysInMonthOf(key);
  if (f === "anual") return amt / (isLeap(yy) ? 366 : 365);
  return 0;
}

/** Gastos recurrentes de un día separados por ámbito (docs/05, ETI-07). */
interface DayExpenseSplit {
  /** Gastos del restaurante: entran en el resultado del negocio. */
  restaurant: number;
  /** Gastos del hogar: meta personal del dueño, se muestran aparte. */
  household: number;
}

/**
 * Reparte los gastos recurrentes del día entre restaurante y hogar. El
 * resultado del negocio (utilidad, margen, neto) solo descuenta los del
 * restaurante; los del hogar se presentan como meta personal.
 */
export function splitExpensesOnDay(expenses: Expense[], key: string): DayExpenseSplit {
  let restaurant = 0;
  let household = 0;
  for (const e of expenses) {
    if (!e) continue;
    const amount = amountOnDay(e, key);
    if (e.scope === "hogar") household += amount;
    else restaurant += amount;
  }
  return { restaurant, household };
}
