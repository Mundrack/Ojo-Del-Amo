/**
 * Las cuentas del resumen de Finanzas (H31a parte `finanzas/page.tsx`): las
 * cifras del mes, la meta mensual, los meses de costos cubiertos y el balance
 * de 60 días. Módulo puro y probado; el mes es siempre el calendario de
 * Ecuador. Desde D71 el Inicio usa esta misma función (una sola «Utilidad del
 * mes»); desde D72 la utilidad, el margen, la meta y los meses de costos van
 * sin IVA y con la nómina del mes, como Resultados.
 */
import type { DayPoint } from "@/lib/finance-periods-pure";

/** Meta saludable: 30 % por encima del costo mensual esperado. */
const HEALTHY_FACTOR = 1.3;
/** Meta ambiciosa: 50 % por encima. */
const AMBITIOUS_FACTOR = 1.5;
/** El marcador de proyección se dibuja hasta 150 % de la meta. */
const PROJECTION_CAP_PCT = 150;
const FULL_PCT = 100;
/** Margen neto del mes que se considera bueno (verde). */
export const GOOD_MARGIN_PCT = 15;
/** Meses de costos cubiertos que se consideran sanos (verde) y el mínimo (amarillo). */
export const HEALTHY_RUNWAY_MONTHS = 3;
export const MIN_RUNWAY_MONTHS = 1;

export interface FinanceKeys {
  today: string;
  weekStart: string;
  monthStart: string;
}

/**
 * D111: la proyección al cierre que dibuja la meta. Si llega, la de
 * `finance_projection` sin IVA (por día de la semana, `weeks` semanas): la
 * misma de Finanzas → Proyección. Si esa lectura falla, la lineal.
 */
export interface SeasonalProjection {
  projectedExVat: number;
  weeks: number;
}

export interface MonthGoal {
  daysInMonth: number;
  dayOfMonth: number;
  daysRemaining: number;
  dailyPace: number;
  monthEndProjection: number;
  /** D111: «weekday» si la proyección es la de Finanzas → Proyección; «linear», el respaldo. */
  projectionMethod: "weekday" | "linear";
  /** Las semanas del patrón por día de la semana (null con la lineal). */
  projectionWeeks: number | null;
  fixedMonthly: number;
  /** F-212: la última nómina de RRHH (costo del empleador); los sueldos no van en Gastos. */
  payrollMonthly: number;
  stockThisMonth: number;
  stockMonthProjected: number;
  totalMonthlyCost: number;
  breakEven: number;
  healthyGoal: number;
  ambitiousGoal: number;
  progressPct: number;
  projectionPct: number;
}

export interface FinanceSummary {
  /** Ingresos de hoy, de la semana y del mes: lo vendido con IVA (lo que pagó el cliente). */
  revToday: number;
  revWeek: number;
  revMonth: number;
  /** D72: el IVA incluido en las ventas del mes; no es del negocio. */
  vatMonth: number;
  /** D72: las ventas del mes sin IVA, con las que se miden la utilidad, el margen y la meta. */
  netSalesMonth: number;
  /** Compras y gastos del restaurante del mes hasta hoy (sin nómina ni hogar). */
  expMonth: number;
  /** D72: la nómina aprobada o cerrada del mes, hasta hoy (prorrateada por día). */
  payrollMonth: number;
  /** D72: gastos del restaurante más nómina del mes. */
  costsMonth: number;
  /** «Utilidad del mes» (D72): ventas sin IVA − gastos − nómina. */
  netMonth: number;
  /** Margen de la utilidad sobre las ventas sin IVA (%). */
  marginMonth: number;
  /** D71: lo cobrado de las ventas del mes, con lo que ya pagó el anticipo. */
  collectedMonth: number;
  /** D71: lo que falta cobrar de las ventas del mes. */
  pendingMonth: number;
  householdMonth: number;
  afterHousehold: number;
  totalRev: number;
  totalExp: number;
  /** D72: las ventas sin IVA de todo el rango (60 días en el Resumen). */
  totalNetSales: number;
  /** D72: gastos del restaurante y nómina de todo el rango. */
  totalCosts: number;
  /** Resultado del rango: ventas sin IVA − gastos − nómina. */
  totalNet: number;
  /**
   * Meses de gastos fijos vigentes y nómina que cubre el resultado del rango
   * (D72: con la nómina en los dos lados y sin IVA); null sin costos. No es la
   * caja.
   */
  runwayMonths: number | null;
  goal: MonthGoal;
}

const sumOf = (
  points: DayPoint[],
  key:
    "revenue" | "expenses" | "household" | "purchases" | "vat" | "payroll" | "collected"
) => points.reduce((s, p) => s + Number(p?.[key] ?? 0), 0);

/** Días del mes de una clave YYYY-MM-DD (calendario, no la zona del servidor). */
export function daysInMonthOf(key: string): number {
  const [y, m] = key.split("-").map(Number);
  return new Date(Date.UTC(y, m, 0)).getUTCDate();
}

/**
 * Resumen del mes. `monthlyFixedRestaurant` = gastos fijos del restaurante
 * por mes (el hogar va aparte, ETI-07); `payrollMonthly`, la última nómina de
 * RRHH (F-212), para la meta y los meses de costos. La parte de stock del mes
 * es lo comprado, proyectado al mes completo. Puntos sin `vat`, `payroll` ni
 * `collected` (los ceros de una lectura caída) dan IVA y nómina en 0.
 * `seasonal` (D111): la proyección sin IVA de `finance_projection`; sin ella
 * (o si no es un número), la lineal de siempre.
 */
export function financeSummary(
  points: DayPoint[],
  monthlyFixedRestaurant: number,
  keys: FinanceKeys,
  payrollMonthly = 0,
  seasonal: SeasonalProjection | null = null
): FinanceSummary {
  const month = points.filter((p) => p.date >= keys.monthStart);
  const revToday = points.find((p) => p.date === keys.today)?.revenue ?? 0;
  const revWeek = sumOf(
    points.filter((p) => p.date >= keys.weekStart),
    "revenue"
  );
  const revMonth = sumOf(month, "revenue");
  const vatMonth = sumOf(month, "vat");
  const netSalesMonth = revMonth - vatMonth;
  const expMonth = sumOf(month, "expenses");
  const payrollMonth = sumOf(month, "payroll");
  const costsMonth = expMonth + payrollMonth;
  // D72: la utilidad del mes, sin el IVA (es del SRI) y con la nómina de RRHH.
  const netMonth = netSalesMonth - costsMonth;
  const collectedMonth = sumOf(month, "collected");
  const householdMonth = sumOf(month, "household");
  const rawMargin = netSalesMonth > 0 ? (netMonth / netSalesMonth) * FULL_PCT : 0;
  const totalRev = sumOf(points, "revenue");
  const totalExp = sumOf(points, "expenses");
  const totalNetSales = totalRev - sumOf(points, "vat");
  const totalCosts = totalExp + sumOf(points, "payroll");
  const totalNet = totalNetSales - totalCosts;

  const daysInMonth = daysInMonthOf(keys.today);
  const dayOfMonth = Number(keys.today.slice(-2));
  const daysPassed = Math.max(1, dayOfMonth);
  const daysRemaining = Math.max(0, daysInMonth - daysPassed);
  // D72: la meta se mide con las ventas sin IVA, como los costos que cubre.
  const dailyPace = netSalesMonth / daysPassed;
  // D111: una sola proyección al cierre, la de Finanzas → Proyección (por día
  // de la semana), sin IVA como la meta; la lineal queda de respaldo.
  const weekday = seasonal !== null && Number.isFinite(seasonal.projectedExVat);
  const monthEndProjection = weekday
    ? seasonal.projectedExVat
    : netSalesMonth + dailyPace * daysRemaining;
  const fixedMonthly = monthlyFixedRestaurant;
  // F-208: las compras del mes salen de los puntos; restar lo fijo prorrateado
  // tomaba por compras un gasto con día de pago (la renta del día 5 entera).
  const knowsPurchases = month.some((p) => p.purchases !== undefined);
  const stockThisMonth = knowsPurchases
    ? sumOf(month, "purchases")
    : Math.max(0, expMonth - (fixedMonthly / daysInMonth) * daysPassed);
  const stockMonthProjected = (stockThisMonth / daysPassed) * daysInMonth;
  const totalMonthlyCost = fixedMonthly + payrollMonthly + stockMonthProjected;
  const healthyGoal = totalMonthlyCost * HEALTHY_FACTOR;
  const pctOf = (value: number, cap: number) =>
    healthyGoal > 0 ? Math.min(cap, Math.round((value / healthyGoal) * FULL_PCT)) : 0;

  return {
    revToday,
    revWeek,
    revMonth,
    vatMonth,
    netSalesMonth,
    expMonth,
    payrollMonth,
    costsMonth,
    netMonth,
    marginMonth: Number.isFinite(rawMargin) ? rawMargin : 0,
    collectedMonth,
    pendingMonth: revMonth - collectedMonth,
    householdMonth,
    afterHousehold: netMonth - householdMonth,
    totalRev,
    totalExp,
    totalNetSales,
    totalCosts,
    totalNet,
    runwayMonths:
      fixedMonthly + payrollMonthly > 0
        ? totalNet / (fixedMonthly + payrollMonthly)
        : null,
    goal: {
      daysInMonth,
      dayOfMonth,
      daysRemaining,
      dailyPace,
      monthEndProjection,
      projectionMethod: weekday ? "weekday" : "linear",
      projectionWeeks: weekday ? seasonal.weeks : null,
      fixedMonthly,
      payrollMonthly,
      stockThisMonth,
      stockMonthProjected,
      totalMonthlyCost,
      breakEven: totalMonthlyCost,
      healthyGoal,
      ambitiousGoal: totalMonthlyCost * AMBITIOUS_FACTOR,
      progressPct: pctOf(netSalesMonth, FULL_PCT),
      projectionPct: pctOf(monthEndProjection, PROJECTION_CAP_PCT),
    },
  };
}

/** Tono de un valor frente a dos umbrales: bueno, medio o malo. */
export function tone(value: number, good: number, ok: number): "good" | "ok" | "bad" {
  if (value >= good) return "good";
  if (value >= ok) return "ok";
  return "bad";
}
