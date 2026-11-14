import { createClient } from "@/lib/supabase/server";
import { logError } from "@/lib/log";
import type {
  BudgetReport,
  CashflowReport,
  DishMarginReport,
  HouseholdMonth,
  PnlMonth,
  Projection,
} from "@/lib/finance-advanced-pure";
import { parseLosses, type LossesReport } from "@/lib/finance-losses-pure";

/**
 * Finanzas avanzadas (H36): la lectura de las RPC de H35 para las
 * pantallas. Como el resto de Finanzas, nunca lanza: si la base rechaza o
 * no responde, `degraded: true` con el mensaje del servidor (regla C11).
 * Solo servidor.
 */
export interface Read<T> {
  data: T | null;
  degraded: boolean;
  message?: string;
}

type Reply = { ok?: boolean; error?: string; message?: string } | null;

async function read<T>(
  fn:
    | "finance_pnl"
    | "finance_dish_margin"
    | "finance_cashflow"
    | "finance_budget_report"
    | "finance_projection"
    | "finance_household"
    | "finance_losses",
  args: Record<string, string | null>,
  pick: (r: Record<string, unknown>) => T
): Promise<Read<T>> {
  try {
    const supabase = await createClient();
    const { data, error } = await supabase.rpc(fn, args as never);
    if (error) throw error;
    const r = data as Reply;
    if (r?.ok === false) return { data: null, degraded: true, message: r.message };
    if (r?.ok === true)
      return { data: pick(r as Record<string, unknown>), degraded: false };
    throw new Error(`${fn}: respuesta sin forma conocida`);
  } catch (err) {
    logError(`finanzas.${fn}`, err);
    return { data: null, degraded: true };
  }
}

/** El estado de resultados de gestión, por mes. */
export function fetchPnl(from: string, to: string): Promise<Read<PnlMonth[]>> {
  return read("finance_pnl", { p_from: from, p_to: to }, (r) => r.months as PnlMonth[]);
}

/** El margen por plato en un rango. */
export function fetchDishMargin(
  from: string,
  to: string
): Promise<Read<DishMarginReport>> {
  return read("finance_dish_margin", { p_from: from, p_to: to }, (r) => ({
    data: r.data as DishMarginReport["data"],
    units: Number(r.units),
    revenue: Number(r.revenue),
    revenue_ex_vat: Number(r.revenue_ex_vat ?? r.revenue),
    contribution: Number(r.contribution),
    without_recipe: Number(r.without_recipe),
  }));
}

/** P5b: las pérdidas del rango por tipo, plato, motivo y turno. */
export function fetchLosses(from: string, to: string): Promise<Read<LossesReport>> {
  return read("finance_losses", { p_from: from, p_to: to }, parseLosses);
}

/**
 * El flujo de caja diario con por cobrar, por pagar y el saldo proyectado; desde
 * D73, con las devoluciones de pedidos y la nómina cerrada (estimada).
 */
export function fetchCashflow(from: string, to: string): Promise<Read<CashflowReport>> {
  return read("finance_cashflow", { p_from: from, p_to: to }, (r) => ({
    data: r.data as CashflowReport["data"],
    inflow: Number(r.inflow),
    payroll: Number(r.payroll ?? 0),
    outflow: Number(r.outflow),
    net: Number(r.net),
    receivable: Number(r.receivable),
    payable_30: Number(r.payable_30),
    daily_trend: Number(r.daily_trend),
    trend_days: Number(r.trend_days ?? 0),
    projected_30: Number(r.projected_30),
  }));
}

/** Presupuesto vs real y el punto de equilibrio de un mes (`YYYY-MM`). */
export function fetchBudgetReport(month: string): Promise<Read<BudgetReport>> {
  return read("finance_budget_report", { p_month: `${month}-01` }, (r) => ({
    month: String(r.month),
    lines: r.lines as BudgetReport["lines"],
    budget: (r.budget ?? {}) as BudgetReport["budget"],
    break_even: r.break_even as BudgetReport["break_even"],
  }));
}

/** La proyección del mes por día de la semana. */
export function fetchProjection(month: string): Promise<Read<Projection>> {
  return read("finance_projection", { p_month: `${month}-01` }, (r) => ({
    month: String(r.month),
    cut: String(r.cut),
    days_elapsed: Number(r.days_elapsed),
    days_left: Number(r.days_left),
    actual: Number(r.actual),
    projected: Number(r.projected),
    low: Number(r.low),
    high: Number(r.high),
    actual_ex_vat: Number(r.actual_ex_vat),
    projected_ex_vat: Number(r.projected_ex_vat),
    by_weekday: (r.by_weekday ?? {}) as Projection["by_weekday"],
    weeks: Number(r.weeks),
  }));
}

/** El hogar del dueño mes a mes frente al resultado del restaurante. */
export function fetchHousehold(
  from: string,
  to: string
): Promise<Read<HouseholdMonth[]>> {
  return read(
    "finance_household",
    { p_from: from, p_to: to },
    (r) => r.months as HouseholdMonth[]
  );
}
