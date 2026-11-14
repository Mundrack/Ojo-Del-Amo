import { afterAll, beforeAll, beforeEach, describe, expect, it, vi } from "vitest";
import { amountOnDay, monthlyBurn } from "@/lib/finance-pure";
import { financeSummary } from "@/lib/finance-summary-pure";
import { dateKeysBetween } from "@/lib/finance-periods-pure";
import { startOfDay, startOfMonth, startOfWeek, toEcuadorDateKey } from "@/lib/utils";
import type { Expense } from "@/lib/types";

/**
 * Las cifras del Inicio (D71, F-303, F-310): el Inicio lee los mismos puntos
 * por día que Finanzas → Resumen (`fetchPointsBetween`) y los pasa por la
 * misma función (`financeSummary`), así su «Utilidad del mes» es la del
 * Resumen y su «Pendiente», lo que de verdad falta cobrar. Base simulada y el
 * «hoy» de Ecuador fijo en el 29-oct-2026.
 */
const TODAY = "2026-10-29";
const db = vi.hoisted(() => ({
  daily: [] as Record<string, unknown>[],
  expenses: [] as unknown[],
  failDaily: false,
}));

vi.mock("@/lib/log", () => ({ logError: () => undefined }));
vi.mock("@/lib/services/expenses", () => ({
  householdPurchaseTotals: async () => new Map<string, number>(),
}));
vi.mock("@/lib/supabase/server", () => ({
  createClient: async () => ({
    rpc: async (fn: string, args: { p_from: string; p_to: string }) =>
      fn === "daily_points" && db.failDaily
        ? { data: null, error: new Error("sin base") }
        : {
            data: dateKeysBetween(args.p_from, args.p_to).map(
              (day) =>
                db.daily.find((r) => r.day === day) ?? {
                  day,
                  revenue: 0,
                  collected: 0,
                  purchases: 0,
                  orders_count: 0,
                  vat: 0,
                  payroll: 0,
                }
            ),
            error: null,
          },
    from: (table: string) => ({
      select: () => {
        if (table === "expenses")
          return { is: async () => ({ data: db.expenses, error: null }) };
        // orders: el conteo de activas y los recientes.
        return {
          in: async () => ({ count: 2, error: null }),
          order: () => ({ limit: async () => ({ data: [], error: null }) }),
        };
      },
    }),
  }),
}));

const { loadDashboard } = await import("@/lib/dashboard");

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
const RENT = expense({ id: "renta", amount: 310 });
const ONE_OFF = expense({
  id: "unico",
  amount: 50,
  frequency: "unico",
  start_date: TODAY,
});

beforeAll(() => {
  vi.useFakeTimers({ toFake: ["Date"] });
  vi.setSystemTime(new Date("2026-10-29T17:00:00Z"));
});
afterAll(() => {
  vi.useRealTimers();
});
beforeEach(() => {
  // Hoy: una cuenta de 80 cobrada entera y otra de 20 sin cobrar a la que el
  // anticipo de su reserva ya le pagó 10 (lo cobrado de daily_points v9: 90),
  // y 20 de compras.
  db.daily = [
    {
      day: TODAY,
      revenue: 100,
      collected: 90,
      purchases: 20,
      orders_count: 2,
      vat: 0,
      payroll: 0,
    },
  ];
  db.expenses = [RENT, ONE_OFF];
  db.failDaily = false;
});

/** Las claves que arma la página del Inicio (las de Finanzas → Resumen). */
const homeKeys = () => ({
  today: toEcuadorDateKey(startOfDay()),
  weekStart: toEcuadorDateKey(startOfWeek()),
  monthStart: toEcuadorDateKey(startOfMonth()),
});

describe("el Inicio es el Resumen (D71)", () => {
  it("lee los puntos por día del Resumen, con los gastos prorrateados y el gasto único de hoy", async () => {
    const keys = homeKeys();
    expect(keys).toEqual({
      today: TODAY,
      weekStart: "2026-10-26",
      monthStart: "2026-10-01",
    });
    const dashboard = await loadDashboard(keys.monthStart, keys.today);
    expect(dashboard.degraded).toBe(false);
    expect(dashboard.activeCount).toBe(2);
    expect(dashboard.points).toHaveLength(29);

    const s = financeSummary(dashboard.points, 0, keys);
    const rentToDate = dateKeysBetween(keys.monthStart, TODAY).reduce(
      (sum, d) => sum + amountOnDay(RENT, d),
      0
    );
    // F-303: la renta vencida hasta hoy (no el mes entero) y el gasto único sí.
    expect(s.netMonth).toBeCloseTo(100 - 20 - rentToDate - 50, 9);
    expect(s.netMonth).not.toBeCloseTo(100 - 20 - monthlyBurn([RENT, ONE_OFF], TODAY), 2);
    expect([s.revToday, s.revMonth, s.netSalesMonth]).toEqual([100, 100, 100]);
    expect(s.costsMonth).toBeCloseTo(20 + rentToDate + 50, 9);
  });

  it("F-310: «Cobrado» cuenta lo que ya pagó el anticipo y «Pendiente» es lo que falta", async () => {
    const keys = homeKeys();
    const s = financeSummary(
      (await loadDashboard(keys.monthStart, keys.today)).points,
      0,
      keys
    );
    expect([s.collectedMonth, s.pendingMonth]).toEqual([90, 10]);
  });

  it("si la base no responde, ceros con el aviso (C11)", async () => {
    db.failDaily = true;
    const keys = homeKeys();
    const dashboard = await loadDashboard(keys.monthStart, keys.today);
    expect(dashboard.degraded).toBe(true);
    expect(dashboard.points.every((x) => x.revenue === 0 && x.expenses === 0)).toBe(true);
  });
});
