import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { financeSummary } from "@/lib/finance-summary-pure";
import { netChange } from "@/lib/finance-periods-pure";
import { depreciationPendingMonths, type PnlMonth } from "@/lib/finance-pnl-pure";
import es from "@/messages/es.json";

/**
 * D111 (lote 4, frente p3; revisión visual del 3-nov-2026): las cifras de
 * Finanzas que se comparan cuadran entre pantallas. Una sola proyección al
 * cierre (el Resumen decía $165,00 lineal y Proyección $6.713,46 por día de
 * la semana, con la misma etiqueta); el neto de hoy contra ayer en dólares
 * («▲ 5018.8 % vs ayer» contra un ayer de −0,33); y Resultados avisa la
 * depreciación que Activos no cerró (octubre salía en 0 sin decirlo).
 */
const source = (path: string) => readFileSync(join(process.cwd(), path), "utf8");
const p = (date: string, revenue: number, expenses: number, vat = 0) => ({
  date,
  revenue,
  expenses,
  household: 0,
  net: revenue - expenses,
  vat,
});
// La forma de la captura del 3-nov: un pedido de 16,50 el día 3 del mes.
const keys = { today: "2026-11-03", weekStart: "2026-11-02", monthStart: "2026-11-01" };
const points = [p("2026-11-02", 0, 0.33), p("2026-11-03", 16.5, 0.33)];

describe("una sola proyección al cierre (D111)", () => {
  it("con la de Finanzas → Proyección, la meta usa esa (sin IVA), no la lineal", () => {
    const s = financeSummary(points, 3260, keys, 0, {
      projectedExVat: 6713.46,
      weeks: 8,
    });
    expect(s.goal.monthEndProjection).toBe(6713.46);
    expect(s.goal.projectionMethod).toBe("weekday");
    expect(s.goal.projectionWeeks).toBe(8);
    expect(s.goal.projectionPct).toBe(
      Math.min(150, Math.round((6713.46 / s.goal.healthyGoal) * 100))
    );
    // El ritmo de lo que va del mes no cambia: es lo vendido ÷ los días.
    expect(s.goal.dailyPace).toBeCloseTo(16.5 / 3, 9);
  });

  it("sin ella (la lectura falló), la lineal de siempre y lo dice", () => {
    const s = financeSummary(points, 3260, keys, 0, null);
    expect(s.goal.monthEndProjection).toBeCloseTo(16.5 + (16.5 / 3) * 27, 9);
    expect(s.goal.projectionMethod).toBe("linear");
    expect(s.goal.projectionWeeks).toBeNull();
    const nan = financeSummary(points, 3260, keys, 0, {
      projectedExVat: Number.NaN,
      weeks: 8,
    });
    expect(nan.goal.projectionMethod).toBe("linear");
  });

  it("la meta se mide sin IVA: lo que se proyecta es la cifra sin IVA", () => {
    const withVat = [p("2026-11-03", 23, 0, 3)];
    const s = financeSummary(withVat, 1000, keys, 0, { projectedExVat: 200, weeks: 8 });
    expect(s.netSalesMonth).toBe(20);
    expect(s.goal.monthEndProjection).toBe(200);
  });

  it("el Resumen la pide y la nombra; Proyección ya no dice que la sustituye", () => {
    const page = source("app/admin/(panel)/finanzas/page.tsx");
    expect(page).toMatch(
      /fetchProjection\(keys\.monthStart\.slice\(0, MONTH_KEY_LENGTH\)\)/
    );
    expect(page).toMatch(/projectedExVat: projection\.data\.projected_ex_vat/);
    expect(page).toMatch(/projection\.degraded/);
    const goal = source("components/admin/finance/summary/MonthSections.tsx");
    expect(goal).toMatch(/weekday \? t\("weekday_label"\) : t\("pace_label"\)/);
    expect(es.admin.finance.summary.goal.weekday_label).toBe("Proyección al cierre");
    expect(es.admin.finance.summary.goal.projection).toMatch(/lineal/);
    expect(es.admin.finance.projection.hint).not.toMatch(/Sustituye/);
    expect(source("components/admin/finance/advanced/ProjectionView.tsx")).toMatch(
      /projected: money\(p\.projected_ex_vat\)/
    );
  });
});

describe("el neto de hoy contra ayer, en dólares (D111)", () => {
  it("contra un ayer negativo da la diferencia, no un porcentaje", () => {
    // La captura: lunes −0,33 (la licencia prorrateada) y martes 16,17.
    const yesterday = {
      date: "2026-11-02",
      revenue: 0,
      expenses: 0.33,
      household: 0,
      net: -0.33,
    };
    const today = {
      date: "2026-11-03",
      revenue: 16.5,
      expenses: 0.33,
      household: 0,
      net: 16.17,
    };
    expect(netChange(today, yesterday)).toEqual({ up: true, amount: 16.5 });
    expect(netChange(yesterday, today)).toEqual({ up: false, amount: 16.5 });
    expect(netChange(today, undefined)).toBeNull();
  });

  it("el Diario la usa y su texto lleva el monto", () => {
    const page = source("app/admin/(panel)/finanzas/diario/page.tsx");
    expect(page).toMatch(/netChange\(today, yesterday\)/);
    expect(page).not.toMatch(/rawGrowth|Math\.abs\(yNet\)/);
    expect(es.admin.finance.diary.net_today).toBe("Neto hoy · {arrow} {amount} vs ayer");
  });
});

describe("Resultados avisa la depreciación sin cerrar", () => {
  const month = (m: string, pending?: boolean) =>
    ({ month: m, depreciation_pending: pending }) as unknown as PnlMonth;

  it("solo los meses que la base marca", () => {
    expect(
      depreciationPendingMonths([
        month("2026-09", false),
        month("2026-10", true),
        month("2026-11"),
      ])
    ).toEqual(["2026-10"]);
    const table = source("components/admin/finance/advanced/PnlTable.tsx");
    expect(table).toMatch(/depreciationPendingMonths\(months\)/);
    expect(table).toMatch(/t\("depreciation_pending"/);
  });
});
