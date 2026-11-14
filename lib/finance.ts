import { logError } from "@/lib/log";
import { createClient } from "@/lib/supabase/server";
import { householdPurchaseTotals } from "@/lib/services/expenses";
import type { Expense } from "@/lib/types";
import { toEcuadorDateKey } from "@/lib/utils";
import { monthlyBurn } from "@/lib/finance-pure";
import {
  calendarPeriods,
  comparePoints,
  dateKeysBetween,
  groupByMonth,
  groupByWeek,
  lastDaysKeys,
  previousRange,
  type CalendarPeriod,
  type ComparisonResult,
  type DayPoint,
} from "@/lib/finance-periods-pure";
import {
  buildDayPoints,
  expenseBreakdown,
  zeroPoints,
  type DailyPointsRow,
  type ExpenseBreakdown,
} from "@/lib/finance-totals-pure";

/**
 * Lecturas de Finanzas (solo servidor). Desde H31a las cuentas viven en
 * `finance-periods-pure.ts` y `finance-totals-pure.ts`; aquí solo se trae lo
 * que hace falta de la base y se arma la respuesta. Ninguna función lanza:
 * ante un error devuelven ceros (y, donde importa, `degraded: true`).
 */

// Se reexportan para que quien ya importa de `@/lib/finance` siga funcionando.
export { monthlyBurn, groupByMonth, groupByWeek };
export type { CalendarPeriod, DayPoint, ExpenseBreakdown };

export interface DailyPointsResult {
  points: DayPoint[];
  /**
   * `true` cuando la base no respondió: los puntos vienen en cero y la
   * interfaz debe avisarlo en vez de mostrar "0" como si fuera real (D10).
   */
  degraded: boolean;
}

const todayKey = () => toEcuadorDateKey(new Date());

/**
 * Puntos diarios entre dos fechas (calendario Ecuador, inclusive). Ventas,
 * cobrado, compras, IVA y nómina los agrega Postgres (RPC `daily_points`, sin
 * el tope de 1 000 filas de PostgREST); los gastos recurrentes se prorratean
 * en `buildDayPoints`. La usan el Resumen y, desde D71, el Inicio: las dos
 * pantallas leen lo mismo. Si la base falla, ceros con `degraded`.
 */
export async function fetchPointsBetween(
  fromKey: string,
  toKey: string
): Promise<DailyPointsResult> {
  const keys = dateKeysBetween(fromKey, toKey);
  try {
    const supabase = await createClient();
    const [dailyRes, expensesRes, householdByDay] = await Promise.all([
      supabase.rpc("daily_points", { p_from: fromKey, p_to: toKey }),
      supabase
        .from("expenses")
        .select("id, amount, frequency, start_date, end_date, scope, bill_day")
        // R6b-2: un gasto anulado no cuenta en ninguna cifra.
        .is("voided_at", null),
      // Compras del hogar (H05): meta personal, nunca en el resultado del negocio.
      householdPurchaseTotals(supabase, fromKey, toKey),
    ]);
    if (dailyRes.error) throw dailyRes.error;
    if (expensesRes.error) throw expensesRes.error;
    const points = buildDayPoints(
      keys,
      (dailyRes.data ?? []) as DailyPointsRow[],
      (expensesRes.data ?? []) as Expense[],
      householdByDay
    );
    return { points, degraded: false };
  } catch (err) {
    logError("finanzas.fetchPointsBetween", err);
    return { points: zeroPoints(keys), degraded: true };
  }
}

/** Puntos de un rango (vacío y sin aviso si está al revés). */
async function pointsForRange(from: string, to: string): Promise<DailyPointsResult> {
  return from > to ? { points: [], degraded: false } : fetchPointsBetween(from, to);
}

/** Últimos N días (incluido hoy en Ecuador), con el aviso `degraded`. */
export async function fetchDailyPointsResult(days = 30): Promise<DailyPointsResult> {
  const keys = lastDaysKeys(days, todayKey());
  return fetchPointsBetween(keys[0], keys[keys.length - 1]);
}

/**
 * Desglose de gastos de los últimos N días: stock, restaurante y hogar. Si
 * una de sus lecturas falla, ceros con `degraded` (C11, F-309): un fallo no
 * se pinta como «no gastaste nada».
 */
export async function fetchExpenseBreakdown(
  days = 30
): Promise<ExpenseBreakdown & { degraded: boolean }> {
  try {
    const supabase = await createClient();
    const keys = lastDaysKeys(days, todayKey());
    const [fromKey, toKey] = [keys[0], keys[keys.length - 1]];
    const [purchasesRes, expensesRes, householdByDay] = await Promise.all([
      supabase.rpc("daily_points", { p_from: fromKey, p_to: toKey }),
      supabase.from("expenses").select("*").is("voided_at", null),
      householdPurchaseTotals(supabase, fromKey, toKey),
    ]);
    if (purchasesRes.error) throw purchasesRes.error;
    if (expensesRes.error) throw expensesRes.error;
    return {
      ...expenseBreakdown(
        keys,
        (purchasesRes.data ?? []) as DailyPointsRow[],
        (expensesRes.data ?? []) as Expense[],
        householdByDay
      ),
      degraded: false,
    };
  } catch (err) {
    logError("finanzas.fetchExpenseBreakdown", err);
    return { stock: 0, restaurante: 0, hogar: 0, total: 0, degraded: true };
  }
}

const emptyComparison = (): ComparisonResult => ({
  ...comparePoints([], []),
  current: [],
  degraded: true,
});

/** Un rango cualquiera contra el anterior del mismo tamaño (modo «Personalizado»). */
export async function fetchCustomRangeComparison(
  fromKey: string,
  toKey: string
): Promise<
  ComparisonResult & {
    fromKey: string;
    toKey: string;
    prevFromKey: string;
    prevToKey: string;
  }
> {
  const prev = previousRange(fromKey, toKey);
  try {
    const [cur, previous] = await Promise.all([
      pointsForRange(fromKey, toKey),
      pointsForRange(prev.from, prev.to),
    ]);
    return {
      ...comparePoints(cur.points, previous.points),
      current: cur.points,
      degraded: cur.degraded || previous.degraded,
      fromKey,
      toKey,
      prevFromKey: prev.from,
      prevToKey: prev.to,
    };
  } catch (err) {
    logError("finanzas.fetchCustomRangeComparison", err);
    return {
      ...emptyComparison(),
      fromKey,
      toKey,
      prevFromKey: fromKey,
      prevToKey: toKey,
    };
  }
}

/** Los últimos N días contra los N anteriores, con los puntos de los últimos N. */
export async function fetchPeriodComparison(days: number): Promise<ComparisonResult> {
  try {
    const r = await fetchDailyPointsResult(days * 2);
    const current = r.points.slice(-days);
    return {
      ...comparePoints(current, r.points.slice(0, days)),
      current,
      degraded: r.degraded,
    };
  } catch (err) {
    logError("finanzas.fetchPeriodComparison", err);
    return emptyComparison();
  }
}

/**
 * Mes (o año) actual hasta hoy contra los mismos días del anterior (D119); el
 * mes, en `locale`.
 */
export async function fetchCalendarComparison(
  mode: "month" | "year",
  locale = "es"
): Promise<ComparisonResult & { period: CalendarPeriod }> {
  const period = calendarPeriods(mode, todayKey(), locale);
  try {
    const [cur, previous] = await Promise.all([
      pointsForRange(period.currentStart, period.currentEnd),
      pointsForRange(period.previousStart, period.previousEnd),
    ]);
    return {
      ...comparePoints(cur.points, previous.points),
      current: cur.points,
      degraded: cur.degraded || previous.degraded,
      period,
    };
  } catch (err) {
    logError("finanzas.fetchCalendarComparison", err);
    return { ...emptyComparison(), period };
  }
}

export interface MonthlyFixedCosts {
  /** Gastos fijos del restaurante por mes (`monthlyBurn`): la meta, la salud y la cobertura. */
  restaurant: number;
  /** Los del hogar por mes: solo los lee el dueño (F-150) y nunca restan del negocio (ETI-07). */
  household: number;
  /** La base no respondió: las cifras van en cero y la página avisa (C11). */
  degraded: boolean;
}

/**
 * Los gastos fijos del mes, del restaurante y del hogar, con `monthlyBurn`
 * de los que corren hoy (D57, F-302: ni terminados ni los que empiezan
 * después).
 */
export async function fetchMonthlyFixedCosts(): Promise<MonthlyFixedCosts> {
  try {
    const supabase = await createClient();
    const { data, error } = await supabase
      .from("expenses")
      .select("id, amount, frequency, start_date, end_date, scope, bill_day")
      .is("voided_at", null);
    if (error) throw error;
    const rows = (data ?? []) as Expense[];
    return {
      restaurant: monthlyBurn(
        rows.filter((e) => e.scope === "restaurante"),
        todayKey()
      ),
      household: monthlyBurn(
        rows.filter((e) => e.scope === "hogar"),
        todayKey()
      ),
      degraded: false,
    };
  } catch (err) {
    logError("finanzas.fijos", err);
    return { restaurant: 0, household: 0, degraded: true };
  }
}

/** La última nómina aprobada o cerrada de RRHH, para la meta y los meses de costos. */
export interface PayrollEstimate {
  /** Su costo del empleador (USD); 0 si no hay ninguna. */
  employerCost: number;
  /** Su mes (`YYYY-MM`); null si no hay ninguna. */
  period: string | null;
  /** La base no respondió: el costo va en 0 y la página avisa (C11, F-309). */
  degraded: boolean;
}

/**
 * F-212: el costo del empleador de la última nómina aprobada o cerrada de
 * RRHH, para la meta del mes (los sueldos no van en Gastos). Sin nómina, 0
 * sin aviso; si la base falla o responde `ok:false`, 0 con `degraded`.
 */
export async function fetchPayrollEstimate(): Promise<PayrollEstimate> {
  try {
    const supabase = await createClient();
    const { data, error } = await supabase.rpc("finance_payroll_estimate");
    if (error) throw error;
    const r = data as {
      ok?: boolean;
      employer_cost?: number;
      period?: string | null;
    } | null;
    if (r?.ok !== true) throw new Error("finance_payroll_estimate no respondió ok");
    return {
      employerCost: Number(r.employer_cost ?? 0),
      period: r.period ?? null,
      degraded: false,
    };
  } catch (e) {
    logError("finanzas.nomina", e);
    return { employerCost: 0, period: null, degraded: true };
  }
}
