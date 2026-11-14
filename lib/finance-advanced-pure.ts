import { csvAmount, csvNumber } from "@/lib/csv-pure";
import type { DayPoint } from "@/lib/finance-periods-pure";
import { toCsv } from "@/lib/marketing-pure";

/**
 * Finanzas avanzadas (H35 y H36, docs/17): los tipos de lo que devuelven
 * las RPC (`finance_pnl`, `finance_dish_margin`, `finance_cashflow`,
 * `finance_budget_report`, `finance_projection`, `finance_household`) y lo
 * puro de las pantallas (rangos por defecto, CSV, puntos del gráfico). Las
 * cuentas viven en SQL; aquí no se recalcula nada.
 */
/** Las pestañas de Finanzas: las de siempre, las cinco de H36 y «Cuándo vendo» (D49), más el hogar. */
const FINANCE_TABS = [
  { key: "summary", slug: "" },
  { key: "compare", slug: "comparativo" },
  { key: "diary", slug: "diario" },
  { key: "pnl", slug: "resultados" },
  { key: "dishes", slug: "platos" },
  { key: "losses", slug: "perdidas" },
  { key: "cashflow", slug: "flujo" },
  { key: "budget", slug: "presupuesto" },
  { key: "projection", slug: "proyeccion" },
  { key: "heatmap", slug: "cuando-vendo" },
  { key: "household", slug: "hogar" },
] as const;

/** Las pestañas que ve la persona: el hogar es solo del dueño (DR34, F-149). */
export function financeTabsFor(admin: boolean) {
  return admin
    ? [...FINANCE_TABS]
    : FINANCE_TABS.filter((tab) => tab.key !== "household");
}

export const BUDGET_KINDS = [
  "sales",
  "cogs",
  "expenses",
  "purchases",
  "delivery",
  "waste",
] as const;
export type BudgetKind = (typeof BUDGET_KINDS)[number];

// El estado de resultados vive en su módulo (F-212); se reexporta para no
// cambiar a quien ya lo importa de aquí.
export { PNL_LINES, pnlCsv, type PnlLine, type PnlMonth } from "@/lib/finance-pnl-pure";
export {
  defaultDayRange,
  defaultMonthRange,
  neighbourMonths,
  parseMonthKey,
  wholeMonthRange,
} from "@/lib/finance-ranges-pure";

export interface DishMargin {
  id: string;
  name: string;
  category: string;
  active: boolean;
  /** El precio de la carta, con IVA. */
  price: number | null;
  /** D119: el precio sin IVA (la tarifa de hoy), del que salen el margen y su %. */
  price_ex_vat?: number | null;
  has_recipe: boolean;
  cost_incomplete: boolean;
  recipe_cost: number | null;
  margin: number | null;
  margin_pct: number | null;
  units: number;
  /** Lo vendido con IVA. */
  revenue: number;
  /** D119: lo vendido sin IVA (las ventas netas de Resultados), del que sale la contribución. */
  revenue_ex_vat?: number;
  cogs: number | null;
  contribution: number | null;
}

export interface DishMarginReport {
  data: DishMargin[];
  units: number;
  revenue: number;
  /** D119: lo vendido sin IVA. */
  revenue_ex_vat: number;
  contribution: number;
  without_recipe: number;
}

export interface CashflowDay {
  day: string;
  by_method: Record<string, number>;
  inflow: number;
  purchases: number;
  expenses: number;
  drivers: number;
  /** D73: la nómina cerrada en RRHH, por su neto, el último día de su mes (estimada). */
  payroll?: number;
  /** F-198 y D73: lo devuelto (del anticipo y de los pedidos, sin el 10 %), el día que salió. */
  refunds?: number;
  outflow: number;
  net: number;
  balance: number;
}

export interface CashflowReport {
  data: CashflowDay[];
  inflow: number;
  /** D73: la nómina cerrada del rango (estimada). */
  payroll: number;
  outflow: number;
  net: number;
  receivable: number;
  payable_30: number;
  /** D119: el neto diario sin los gastos del restaurante (van enteros en `payable_30`). */
  daily_trend: number;
  /** D119: los días que promedia el ritmo (28, o los del rango si es más corto). */
  trend_days: number;
  projected_30: number;
}

/**
 * Las formas de pago que llegan en `by_method` del flujo: la del pedido o la
 * del anticipo (el enum `payment_method`) y «otro» para un cobro sin forma de
 * pago (`finance_cashflow`).
 */
const CASHFLOW_METHODS = [
  "efectivo",
  "tarjeta",
  "transferencia",
  "pendiente",
  "otro",
] as const;
export type CashflowMethod = (typeof CASHFLOW_METHODS)[number];

/**
 * La forma de pago de una entrada, para su texto en el idioma del panel; una
 * que la lista no conoce va como «otro» (nunca la clave cruda de la base).
 */
export function cashflowMethod(key: string): CashflowMethod {
  return (CASHFLOW_METHODS as readonly string[]).includes(key)
    ? (key as CashflowMethod)
    : "otro";
}

export interface BudgetLine {
  kind: BudgetKind;
  budget: number | null;
  actual: number;
  diff: number | null;
  diff_pct: number | null;
}

export interface BreakEven {
  fixed_costs: number;
  gross_margin_pct: number | null;
  sales_needed: number | null;
  avg_unit_price: number | null;
  dishes_needed: number | null;
  net_sales: number;
  reached: boolean | null;
}

export interface BudgetReport {
  month: string;
  lines: BudgetLine[];
  budget: Partial<Record<BudgetKind, number>>;
  break_even: BreakEven;
}

export interface WeekdayStat {
  avg: number;
  sd: number;
  n: number;
  /** D111: el promedio del día sin el IVA incluido. */
  avg_ex_vat?: number;
}

export interface Projection {
  month: string;
  cut: string;
  days_elapsed: number;
  days_left: number;
  actual: number;
  projected: number;
  low: number;
  high: number;
  /** D111: lo real y lo proyectado sin IVA, con lo que se mide la meta del Resumen (D72). */
  actual_ex_vat: number;
  projected_ex_vat: number;
  by_weekday: Record<string, WeekdayStat>;
  weeks: number;
}

export interface HouseholdMonth {
  month: string;
  operating_result: number;
  household_expenses: number;
  household_purchases: number;
  household_total: number;
  after_household: number;
}

/** Una cifra que la base no conoce deja la celda vacía. */
const orEmpty = (n: number | null, cell: (n: number) => string) =>
  n == null ? null : cell(n);

/**
 * D119 (D72): el precio de un plato que se ve, sin IVA, como su margen. Una
 * respuesta sin las cifras sin IVA (una base anterior a `20261104145000`)
 * muestra el de la carta.
 */
export const dishNetPrice = (d: DishMargin): number | null => d.price_ex_vat ?? d.price;
/** D119 (D72): lo vendido de un plato, sin IVA, como su contribución (o, sin la cifra, con IVA). */
export const dishNetRevenue = (d: DishMargin): number => d.revenue_ex_vat ?? d.revenue;

/**
 * El margen por plato como CSV, con la coma decimal (D99): los montos con dos
 * decimales, y el costo de la receta (cuatro), el margen % (uno) y las
 * unidades, como los trae la base.
 */
export function dishesCsv(rows: DishMargin[], header: string[]): string {
  return toCsv(
    header,
    rows.map((d) => [
      d.name,
      d.category,
      orEmpty(dishNetPrice(d), csvAmount),
      orEmpty(d.recipe_cost, csvNumber),
      orEmpty(d.margin, csvAmount),
      orEmpty(d.margin_pct, csvNumber),
      csvNumber(d.units),
      csvAmount(dishNetRevenue(d)),
      orEmpty(d.cogs, csvAmount),
      orEmpty(d.contribution, csvAmount),
    ])
  );
}

/**
 * El flujo de caja diario como CSV, en el orden de la tabla: día, entradas,
 * compras, gastos, motorizados, nómina (D73), devoluciones, salidas, neto y
 * saldo; los montos, con la coma decimal (D99).
 */
export function cashflowCsv(rows: CashflowDay[], header: string[]): string {
  return toCsv(
    header,
    rows.map((d) => [
      d.day,
      ...[
        d.inflow,
        d.purchases,
        d.expenses,
        d.drivers,
        d.payroll ?? 0,
        d.refunds ?? 0,
        d.outflow,
        d.net,
        d.balance,
      ].map(csvAmount),
    ])
  );
}

/** El hogar mes a mes como CSV; los montos, con la coma decimal (D99). */
export function householdCsv(rows: HouseholdMonth[], header: string[]): string {
  return toCsv(
    header,
    rows.map((m) => [
      m.month,
      ...[
        m.operating_result,
        m.household_expenses,
        m.household_purchases,
        m.household_total,
        m.after_household,
      ].map(csvAmount),
    ])
  );
}

/** Los días del flujo como puntos del gráfico de barras (entradas vs salidas). */
export function cashflowPoints(rows: CashflowDay[]): DayPoint[] {
  return rows.map((d) => ({
    date: d.day,
    revenue: d.inflow,
    expenses: d.outflow,
    household: 0,
    net: d.net,
  }));
}

/** Cuánto falta para el punto de equilibrio (0 si ya se cubrió o no hay margen). */
export function breakEvenGap(b: BreakEven): number {
  if (b.sales_needed == null) return 0;
  return Math.max(0, Math.round((b.sales_needed - b.net_sales) * 100) / 100);
}
