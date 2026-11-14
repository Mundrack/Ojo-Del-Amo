import { describe, expect, it } from "vitest";
import { daysInMonthOf, financeSummary, tone } from "@/lib/finance-summary-pure";

/**
 * Cuentas del resumen de Finanzas (H31a): las mismas fórmulas que tenía la
 * página, con el mes del calendario de Ecuador (antes salía de la zona del
 * servidor y fallaba la última noche de cada mes).
 */
const p = (date: string, revenue: number, expenses: number, household = 0) => ({
  date,
  revenue,
  expenses,
  household,
  net: revenue - expenses,
});
const keys = { today: "2026-10-10", weekStart: "2026-10-05", monthStart: "2026-10-01" };
const points = [
  p("2026-09-30", 500, 100),
  p("2026-10-01", 100, 40, 5),
  p("2026-10-05", 200, 60),
  p("2026-10-10", 300, 50, 10),
];

describe("resumen de Finanzas", () => {
  const s = financeSummary(points, 310, keys);

  it("cifras de hoy, semana y mes; margen y hogar aparte", () => {
    expect([s.revToday, s.revWeek, s.revMonth, s.expMonth, s.netMonth]).toEqual([
      300, 500, 600, 150, 450,
    ]);
    expect(s.marginMonth).toBeCloseTo(75, 9);
    expect([s.householdMonth, s.afterHousehold]).toEqual([15, 435]);
    expect([s.totalRev, s.totalExp, s.totalNet]).toEqual([1100, 250, 850]);
    expect(s.runwayMonths).toBeCloseTo(850 / 310, 9);
  });

  it("la meta del mes: fijo + stock proyectado, metas al 30 % y 50 %, avance y proyección", () => {
    const g = s.goal;
    expect([g.daysInMonth, g.dayOfMonth, g.daysRemaining]).toEqual([31, 10, 21]);
    expect(g.dailyPace).toBe(60);
    expect(g.monthEndProjection).toBe(600 + 60 * 21);
    expect(g.stockThisMonth).toBeCloseTo(150 - (310 / 31) * 10, 9);
    expect(g.stockMonthProjected).toBeCloseTo((g.stockThisMonth / 10) * 31, 9);
    expect(g.totalMonthlyCost).toBeCloseTo(310 + g.stockMonthProjected, 9);
    expect(g.healthyGoal).toBeCloseTo(g.totalMonthlyCost * 1.3, 9);
    expect(g.ambitiousGoal).toBeCloseTo(g.totalMonthlyCost * 1.5, 9);
    expect(g.progressPct).toBe(Math.min(100, Math.round((600 / g.healthyGoal) * 100)));
    expect(g.projectionPct).toBe(
      Math.min(150, Math.round((g.monthEndProjection / g.healthyGoal) * 100))
    );
  });

  it("F-208: un gasto con día de pago no se toma por compras en la meta", () => {
    // Arriendo de 300 que cae entero el día 5 y una compra de 40 el día 8.
    const withPurchases = [
      { ...p("2026-10-05", 100, 300), purchases: 0 },
      { ...p("2026-10-08", 100, 40), purchases: 40 },
    ];
    const g = financeSummary(withPurchases, 300, keys).goal;
    expect(g.stockThisMonth).toBe(40);
    expect(g.stockMonthProjected).toBeCloseTo((40 / 10) * 31, 9);
    // Antes: (340 − 300/31 × 10) / 10 × 31 de «compras» y una meta de más de 1 000.
    expect(g.totalMonthlyCost).toBeCloseTo(300 + 124, 9);
  });

  it("F-212: la nómina de RRHH entra en la meta y en los meses de caja", () => {
    const withPurchases = [
      { ...p("2026-10-05", 100, 300), purchases: 0 },
      { ...p("2026-10-08", 100, 40), purchases: 40 },
    ];
    const s2 = financeSummary(withPurchases, 300, keys, 1200);
    expect(s2.goal.payrollMonthly).toBe(1200);
    expect(s2.goal.totalMonthlyCost).toBeCloseTo(300 + 1200 + 124, 9);
    expect(s2.runwayMonths).toBeCloseTo(s2.totalNet / 1500, 9);
  });

  it("D72 (F-304): la utilidad, el margen y la meta van sin IVA; «Ingresos» sigue con IVA", () => {
    // 115 vendidos con 15 de IVA y 60 de gastos el día 5; 100 sin IVA el 10.
    const withVat = [
      { ...p("2026-10-05", 115, 60), vat: 15 },
      { ...p("2026-10-10", 100, 0), vat: 0 },
    ];
    const s2 = financeSummary(withVat, 310, keys);
    expect([s2.revMonth, s2.vatMonth, s2.netSalesMonth]).toEqual([215, 15, 200]);
    expect(s2.netMonth).toBe(200 - 60);
    expect(s2.marginMonth).toBeCloseTo((140 / 200) * 100, 9);
    expect(s2.goal.dailyPace).toBe(200 / 10);
    expect(s2.goal.monthEndProjection).toBe(200 + 20 * 21);
    expect(s2.goal.progressPct).toBe(
      Math.min(100, Math.round((200 / s2.goal.healthyGoal) * 100))
    );
    expect([s2.totalNetSales, s2.totalCosts, s2.totalNet]).toEqual([200, 60, 140]);
    expect(s2.runwayMonths).toBeCloseTo(140 / 310, 9);
  });

  it("D72 (F-305, F-306): la nómina del mes resta de la utilidad y del resultado de 60 días", () => {
    // La nómina aprobada de octubre (1 000) prorrateada: 1 000/31 por día.
    const perDay = 1000 / 31;
    const withPayroll = [
      { ...p("2026-09-30", 500, 100), payroll: 0 },
      { ...p("2026-10-01", 100, 40), payroll: perDay },
      { ...p("2026-10-05", 200, 60), payroll: perDay },
      { ...p("2026-10-10", 300, 50), payroll: perDay },
    ];
    const s2 = financeSummary(withPayroll, 310, keys, 1200);
    expect(s2.payrollMonth).toBeCloseTo(3 * perDay, 9);
    expect(s2.costsMonth).toBeCloseTo(150 + 3 * perDay, 9);
    expect(s2.netMonth).toBeCloseTo(600 - 150 - 3 * perDay, 9);
    expect(s2.afterHousehold).toBeCloseTo(s2.netMonth, 9);
    expect(s2.totalCosts).toBeCloseTo(250 + 3 * perDay, 9);
    expect(s2.totalNet).toBeCloseTo(1100 - 250 - 3 * perDay, 9);
    // F-306: la nómina en los dos lados (antes solo dividía).
    expect(s2.runwayMonths).toBeCloseTo(s2.totalNet / (310 + 1200), 9);
  });

  it("D71 (F-310): lo cobrado del mes cuenta lo que ya pagó el anticipo; el pendiente es lo que falta", () => {
    const withCollected = [
      { ...p("2026-09-30", 500, 0), collected: 0 },
      { ...p("2026-10-05", 100, 0), collected: 100 },
      // Una cuenta de 20 con 10 pagados por el anticipo de su reserva.
      { ...p("2026-10-10", 20, 0), collected: 10 },
    ];
    const s2 = financeSummary(withCollected, 0, keys);
    expect([s2.collectedMonth, s2.pendingMonth]).toEqual([110, 10]);
  });

  it("D72: puntos sin IVA, nómina ni cobrado (una lectura caída) dan lo de siempre", () => {
    const s2 = financeSummary(points, 310, keys);
    expect([s2.vatMonth, s2.payrollMonth, s2.netSalesMonth, s2.costsMonth]).toEqual([
      0, 0, 600, 150,
    ]);
    expect([s2.netMonth, s2.totalNetSales, s2.totalCosts]).toEqual([450, 1100, 250]);
  });

  it("sin gastos fijos no hay meta ni runway, y sin ingresos el margen es 0", () => {
    const empty = financeSummary([], 0, keys);
    expect(empty.runwayMonths).toBeNull();
    expect(empty.marginMonth).toBe(0);
    expect(empty.goal.progressPct).toBe(0);
    expect(empty.goal.totalMonthlyCost).toBe(0);
  });

  it("los días del mes salen del calendario (bisiesto incluido) y los tonos de dos umbrales", () => {
    expect([
      daysInMonthOf("2026-02-10"),
      daysInMonthOf("2028-02-10"),
      daysInMonthOf("2026-10-31"),
    ]).toEqual([28, 29, 31]);
    expect([tone(20, 15, 0), tone(5, 15, 0), tone(-1, 15, 0)]).toEqual([
      "good",
      "ok",
      "bad",
    ]);
  });
});
