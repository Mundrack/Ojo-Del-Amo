/**
 * Totales de Finanzas a partir de lo que devuelve la base (H31a parte
 * `lib/finance.ts`): los puntos diarios y el desglose de gastos. Módulo puro:
 * las reglas de reparto de los gastos son las de `finance-pure.ts` (docs/05).
 * La proyección del inventario que vivía aquí (`stockProjection`) la calcula
 * la base desde D48 (`inventory_production_possible`).
 */
import { amountOnDay, splitExpensesOnDay } from "@/lib/finance-pure";
import type { DayPoint } from "@/lib/finance-periods-pure";
import type { Expense } from "@/lib/types";

/**
 * Fila de la RPC `daily_points` (agregada en SQL): ventas, lo cobrado de
 * ellas (D71), compras, pedidos, el IVA incluido y la nómina del mes por día
 * (D72).
 */
export interface DailyPointsRow {
  day: string;
  revenue: number | string;
  collected: number | string;
  purchases: number | string;
  orders_count: number;
  vat: number | string;
  payroll: number | string;
}

export interface ExpenseBreakdown {
  stock: number;
  restaurante: number;
  hogar: number;
  total: number;
}

/** Un punto en cero por día (cuando la base no responde). */
export function zeroPoints(keys: string[]): DayPoint[] {
  return keys.map((date) => ({ date, revenue: 0, expenses: 0, household: 0, net: 0 }));
}

/**
 * Un punto por día: ventas y compras de SQL más los gastos recurrentes
 * prorrateados; el hogar va aparte y nunca resta del negocio (ETI-07). Copia
 * también lo cobrado (D71), el IVA y la nómina (D72), que usa el Resumen;
 * `net` sigue siendo ventas − gastos del día (el Contraste y el Diario).
 */
export function buildDayPoints(
  keys: string[],
  rows: DailyPointsRow[],
  expenses: Expense[],
  householdByDay: Map<string, number>
): DayPoint[] {
  const byDay = new Map(rows.map((r) => [String(r.day), r]));
  return keys.map((date) => {
    const row = byDay.get(date);
    const revenue = Number(row?.revenue ?? 0);
    const split = splitExpensesOnDay(expenses, date);
    const dayExpenses = Number(row?.purchases ?? 0) + split.restaurant;
    return {
      date,
      revenue,
      expenses: dayExpenses,
      household: split.household + (householdByDay.get(date) ?? 0),
      net: revenue - dayExpenses,
      purchases: Number(row?.purchases ?? 0),
      collected: Number(row?.collected ?? 0),
      vat: Number(row?.vat ?? 0),
      payroll: Number(row?.payroll ?? 0),
    };
  });
}

/** Desglose del período con las mismas reglas que el diario (siempre cuadran). */
export function expenseBreakdown(
  keys: string[],
  rows: DailyPointsRow[],
  expenses: Expense[],
  householdByDay: Map<string, number>
): ExpenseBreakdown {
  const stock = rows.reduce((s, r) => s + Number(r?.purchases ?? 0), 0);
  let restaurante = 0;
  let hogar = 0;
  for (const e of expenses) {
    if (!e) continue;
    const contribution = keys.reduce((s, key) => s + amountOnDay(e, key), 0);
    if (e.scope === "restaurante") restaurante += contribution;
    else if (e.scope === "hogar") hogar += contribution;
  }
  for (const value of householdByDay.values()) hogar += value;
  return { stock, restaurante, hogar, total: stock + restaurante + hogar };
}
