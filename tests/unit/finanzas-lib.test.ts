import { afterAll, beforeAll, beforeEach, describe, expect, it, vi } from "vitest";
import { amountOnDay, monthlyBurn } from "@/lib/finance-pure";
import type { Expense } from "@/lib/types";

/**
 * Pruebas de caracterización de `lib/finance.ts` (H31a, docs/21): fijan lo
 * que hoy calcula cada lectura de Finanzas ANTES de partir el archivo, con
 * una base simulada y el «hoy» de Ecuador fijo en 2026-10-11. Las cifras
 * esperadas salen de `amountOnDay` / `monthlyBurn`, que ya tienen sus
 * propias pruebas (docs/05).
 */
const db = vi.hoisted(() => ({
  daily: [] as {
    day: string;
    revenue: number;
    collected: number;
    purchases: number;
    orders_count: number;
    vat: number;
    payroll: number;
  }[],
  expenses: [] as unknown[],
  household: new Map<string, number>(),
  failDaily: false,
  failExpenses: false,
  // F-212 / F-309: lo que responde finance_payroll_estimate.
  payroll: { ok: true, period: "2026-09", employer_cost: 1000 } as unknown,
  failPayroll: false,
}));

vi.mock("@/lib/log", () => ({ logError: () => undefined }));
vi.mock("@/lib/services/expenses", () => ({
  householdPurchaseTotals: async (_client: unknown, from: string, to: string) =>
    new Map([...db.household].filter(([day]) => day >= from && day <= to)),
}));
vi.mock("@/lib/supabase/server", () => ({
  createClient: async () => ({
    rpc: async (fn: string, args: { p_from: string; p_to: string }) => {
      if (fn === "finance_payroll_estimate")
        return db.failPayroll
          ? { data: null, error: new Error("sin base") }
          : { data: db.payroll, error: null };
      return fn === "daily_points" && db.failDaily
        ? { data: null, error: new Error("sin base") }
        : {
            data: db.daily.filter((r) => r.day >= args.p_from && r.day <= args.p_to),
            error: null,
          };
    },
    from: (table: string) => ({
      select: () => {
        // D48: la proyección del stock la calcula la base; aquí solo se leen gastos.
        const rows: unknown[] = table === "expenses" ? db.expenses : [];
        // R6b-2: los gastos se leen con `.is("voided_at", null)`.
        return Object.assign(Promise.resolve({ data: rows, error: null }), {
          is: async (column: string, value: null) =>
            db.failExpenses
              ? { data: null, error: new Error("sin base") }
              : {
                  data: rows.filter(
                    (r) => (r as Record<string, unknown>)[column] == value
                  ),
                  error: null,
                },
        });
      },
    }),
  }),
}));

const finance = await import("@/lib/finance");

function expense(partial: Partial<Expense>): Expense {
  return {
    id: "e",
    scope: "restaurante",
    name: "Gasto",
    amount: 310,
    frequency: "mensual",
    start_date: "2026-01-01",
    end_date: null,
    bill_day: null,
    notes: null,
    created_at: "2026-01-01T00:00:00Z",
    updated_at: "2026-01-01T00:00:00Z",
    ...partial,
  };
}
const RENT = expense({ id: "rent", amount: 310 });
const HOME = expense({ id: "home", scope: "hogar", amount: 62 });
// R6b-2: un gasto anulado está en la tabla pero no cuenta en ninguna cifra.
const VOIDED = expense({
  id: "voided",
  amount: 999,
  voided_at: "2026-10-01T00:00:00Z",
  void_reason: "Lo registré dos veces",
});
// D71/D72: daily_points v9 trae también collected, vat y payroll.
const row = (day: string, revenue: number, purchases = 0) => ({
  day,
  revenue,
  collected: revenue,
  purchases,
  orders_count: 1,
  vat: 0,
  payroll: 0,
});

beforeAll(() => {
  vi.useFakeTimers({ toFake: ["Date"] });
  vi.setSystemTime(new Date("2026-10-11T15:00:00Z"));
});
afterAll(() => {
  vi.useRealTimers();
});
beforeEach(() => {
  db.daily = [row("2026-10-08", 50), row("2026-10-10", 100, 20)];
  db.expenses = [RENT, HOME, VOIDED];
  db.household = new Map([["2026-10-11", 5]]);
  db.failDaily = false;
  db.failExpenses = false;
  db.payroll = { ok: true, period: "2026-09", employer_cost: 1000 };
  db.failPayroll = false;
});

describe("puntos diarios", () => {
  it("ventas, compras, gastos prorrateados y hogar aparte, terminando hoy en Ecuador", async () => {
    const { points, degraded } = await finance.fetchDailyPointsResult(3);
    const rent = (d: string) => amountOnDay(RENT, d);
    const home = (d: string) => amountOnDay(HOME, d);
    expect(degraded).toBe(false);
    // D71/D72: cada punto trae también lo cobrado, el IVA y la nómina de
    // daily_points v9 (aquí en 0 salvo el cobrado); las demás cifras, igual.
    expect(points).toEqual([
      {
        date: "2026-10-09",
        revenue: 0,
        expenses: rent("2026-10-09"),
        household: home("2026-10-09"),
        net: -rent("2026-10-09"),
        purchases: 0,
        collected: 0,
        vat: 0,
        payroll: 0,
      },
      {
        date: "2026-10-10",
        revenue: 100,
        expenses: 20 + rent("2026-10-10"),
        household: home("2026-10-10"),
        net: 80 - rent("2026-10-10"),
        // F-208: las compras del día, aparte de los gastos fijos.
        purchases: 20,
        collected: 100,
        vat: 0,
        payroll: 0,
      },
      {
        date: "2026-10-11",
        revenue: 0,
        expenses: rent("2026-10-11"),
        household: home("2026-10-11") + 5,
        net: -rent("2026-10-11"),
        purchases: 0,
        collected: 0,
        vat: 0,
        payroll: 0,
      },
    ]);
  });

  it("D71/D72: copia lo cobrado, el IVA y la nómina de daily_points en cada punto", async () => {
    db.daily = [
      { ...row("2026-10-10", 115, 20), collected: 60, vat: 15, payroll: 1000 / 31 },
      { ...row("2026-10-11", 20), collected: 10 },
    ];
    const { points } = await finance.fetchDailyPointsResult(2);
    expect(points.map((x) => [x.date, x.collected, x.vat, x.payroll])).toEqual([
      ["2026-10-10", 60, 15, 1000 / 31],
      ["2026-10-11", 10, 0, 0],
    ]);
  });

  it("si la base falla, ceros con el aviso de degradado", async () => {
    db.failDaily = true;
    const { points, degraded } = await finance.fetchDailyPointsResult(2);
    expect(degraded).toBe(true);
    expect(points.map((p) => [p.date, p.revenue, p.expenses, p.net])).toEqual([
      ["2026-10-10", 0, 0, 0],
      ["2026-10-11", 0, 0, 0],
    ]);
  });

  it("agrupa por semana (lunes) y por mes", () => {
    const pts = ["2026-10-04", "2026-10-05", "2026-10-06"].map((date, i) => ({
      date,
      revenue: 10 * (i + 1),
      expenses: 1,
      household: 0,
      net: 0,
    }));
    expect(finance.groupByWeek(pts).map((w) => [w.date, w.revenue, w.net])).toEqual([
      ["2026-09-28", 10, 9],
      ["2026-10-05", 50, 48],
    ]);
    expect(finance.groupByMonth(pts)).toEqual([
      { date: "2026-10-01", revenue: 60, expenses: 3, household: 0, net: 57 },
    ]);
    expect(
      finance.groupByWeek([{ date: "", revenue: 1, expenses: 0, household: 0, net: 0 }])
    ).toEqual([]);
  });
});

describe("desglose y comparaciones", () => {
  it("el desglose suma compras, restaurante y hogar con las mismas reglas que el diario", async () => {
    const days = ["2026-10-09", "2026-10-10", "2026-10-11"];
    const b = await finance.fetchExpenseBreakdown(3);
    const restaurante = days.reduce((s, d) => s + amountOnDay(RENT, d), 0);
    const hogar = days.reduce((s, d) => s + amountOnDay(HOME, d), 0) + 5;
    expect(b.stock).toBe(20);
    expect(b.restaurante).toBeCloseTo(restaurante, 9);
    expect(b.hogar).toBeCloseTo(hogar, 9);
    expect(b.total).toBeCloseTo(20 + restaurante + hogar, 9);
    expect(b.degraded).toBe(false);
  });

  it("F-309 (C11): si la lectura de los gastos falla, el desglose avisa en vez de dar ceros reales", async () => {
    db.failExpenses = true;
    expect(await finance.fetchExpenseBreakdown(3)).toEqual({
      stock: 0,
      restaurante: 0,
      hogar: 0,
      total: 0,
      degraded: true,
    });
  });

  it("F-308: un rango pasado trae sus propios puntos para el gráfico, y el aviso si la base falla", async () => {
    const c = await finance.fetchCustomRangeComparison("2026-10-08", "2026-10-09");
    expect(c.current.map((x) => [x.date, x.revenue])).toEqual([
      ["2026-10-08", 50],
      ["2026-10-09", 0],
    ]);
    expect(c.currentRevenue).toBe(50);
    expect(c.degraded).toBe(false);
    db.failDaily = true;
    const down = await finance.fetchCustomRangeComparison("2026-10-08", "2026-10-09");
    expect(down.degraded).toBe(true);
    expect(down.current.map((x) => x.revenue)).toEqual([0, 0]);
  });

  it("F-308: las comparaciones de N días y de calendario devuelven los puntos del período actual", async () => {
    const last = await finance.fetchPeriodComparison(2);
    expect(last.current.map((x) => x.date)).toEqual(["2026-10-10", "2026-10-11"]);
    expect(last.degraded).toBe(false);
    const month = await finance.fetchCalendarComparison("month");
    expect(month.current[0].date).toBe("2026-10-01");
    expect(month.current.at(-1)?.date).toBe("2026-10-11");
    expect(month.current).toHaveLength(11);
    db.failDaily = true;
    expect((await finance.fetchPeriodComparison(2)).degraded).toBe(true);
    expect((await finance.fetchCalendarComparison("month")).degraded).toBe(true);
  });

  it("un rango personalizado se compara con el anterior del mismo tamaño", async () => {
    const c = await finance.fetchCustomRangeComparison("2026-10-10", "2026-10-11");
    const rent = (d: string) => amountOnDay(RENT, d);
    const curExp = 20 + rent("2026-10-10") + rent("2026-10-11");
    const prevExp = rent("2026-10-08") + rent("2026-10-09");
    expect([c.prevFromKey, c.prevToKey]).toEqual(["2026-10-08", "2026-10-09"]);
    expect(c.currentRevenue).toBe(100);
    expect(c.previousRevenue).toBe(50);
    expect(c.currentExpenses).toBeCloseTo(curExp, 9);
    expect(c.previousExpenses).toBeCloseTo(prevExp, 9);
    expect(c.revenueDelta).toBeCloseTo(100, 9);
    expect(c.netDelta).toBeCloseTo(
      ((100 - curExp - (50 - prevExp)) / Math.abs(50 - prevExp)) * 100,
      9
    );
    expect(c.bestDay?.date).toBe("2026-10-10");
    expect(c.worstDay?.date).toBe("2026-10-11");
  });

  it("la comparación de N días parte 2N días en dos mitades", async () => {
    const c = await finance.fetchPeriodComparison(2);
    expect(c.currentRevenue).toBe(100);
    expect(c.previousRevenue).toBe(50);
    expect(c.bestDay?.date).toBe("2026-10-10");
  });

  it("la comparación calendario usa el mes actual hasta hoy y los mismos días del anterior", async () => {
    // D119 (docs/09): el anterior va hasta el mismo día (antes, completo:
    // «2026-09-30» y «2025-12-31»).
    const c = await finance.fetchCalendarComparison("month");
    expect(c.period).toMatchObject({
      currentStart: "2026-10-01",
      currentEnd: "2026-10-11",
      previousStart: "2026-09-01",
      previousEnd: "2026-09-11",
    });
    expect(c.period.label).toMatch(/octubre.*2026/);
    expect(c.currentRevenue).toBe(150);
    expect(c.previousRevenue).toBe(0);
    expect(c.revenueDelta).toBe(0);
    const year = await finance.fetchCalendarComparison("year");
    expect(year.period).toMatchObject({
      label: "2026",
      currentStart: "2026-01-01",
      previousStart: "2025-01-01",
      previousEnd: "2025-10-11",
    });
  });
});

// D48 (F-307): la proyección del stock («Con el stock actual podrías
// generar…», que sumaba el máximo de cada plato y esperaba 25 donde lo posible
// era 20) la calcula la base (`inventory_production_possible`), y su caso de
// libro pasó a `scripts/sql/verificar-produccion-posible.sql` §1. Aquí quedan
// los gastos fijos del mes que la meta y la tarjeta del Resumen siguen leyendo.
describe("gastos fijos del mes", () => {
  it("el restaurante y el hogar con monthlyBurn, sin los anulados", async () => {
    // D57: monthlyBurn exige el día (el «hoy» fijo; los dos corren sin fin).
    expect(await finance.fetchMonthlyFixedCosts()).toEqual({
      restaurant: monthlyBurn([RENT], "2026-10-11"),
      household: monthlyBurn([HOME], "2026-10-11"),
      degraded: false,
    });
  });

  it("D57 (F-302): un gasto que terminó o que todavía no empieza no suma a los fijos", async () => {
    db.expenses = [
      RENT,
      HOME,
      expense({ id: "ended", amount: 60, end_date: "2026-08-31" }),
      expense({ id: "later", amount: 40, start_date: "2026-11-01" }),
    ];
    expect((await finance.fetchMonthlyFixedCosts()).restaurant).toBe(310);
  });

  it("si la base no responde, ceros con el aviso (C11)", async () => {
    db.failExpenses = true;
    expect(await finance.fetchMonthlyFixedCosts()).toEqual({
      restaurant: 0,
      household: 0,
      degraded: true,
    });
  });
});

// F-212: la última nómina de RRHH para la meta; F-309: si la base falla, el
// Resumen lo avisa en vez de tomar el 0 por real.
describe("la nómina de la meta", () => {
  it("el costo del empleador y el mes de la última nómina aprobada o cerrada", async () => {
    expect(await finance.fetchPayrollEstimate()).toEqual({
      employerCost: 1000,
      period: "2026-09",
      degraded: false,
    });
  });

  it("sin nóminas, 0 sin aviso", async () => {
    db.payroll = { ok: true, period: null, employer_cost: 0 };
    expect(await finance.fetchPayrollEstimate()).toEqual({
      employerCost: 0,
      period: null,
      degraded: false,
    });
  });

  it("si la base falla o responde ok:false, 0 con el aviso", async () => {
    db.failPayroll = true;
    expect(await finance.fetchPayrollEstimate()).toEqual({
      employerCost: 0,
      period: null,
      degraded: true,
    });
    db.failPayroll = false;
    db.payroll = { ok: false, error: "forbidden", message: "Sin permiso." };
    expect((await finance.fetchPayrollEstimate()).degraded).toBe(true);
  });
});
