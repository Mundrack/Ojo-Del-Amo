import { describe, expect, it } from "vitest";
import {
  calendarPeriods,
  comparePoints,
  dateKeysBetween,
  lastDaysKeys,
  previousRange,
} from "@/lib/finance-periods-pure";

/** Fechas y comparaciones de Finanzas (H31a): bordes de mes y de año, y deltas. */
describe("fechas de Finanzas", () => {
  it("los últimos N días cruzan el fin de mes y de año sin depender de la zona", () => {
    expect(lastDaysKeys(3, "2026-03-01")).toEqual([
      "2026-02-27",
      "2026-02-28",
      "2026-03-01",
    ]);
    expect(lastDaysKeys(2, "2027-01-01")).toEqual(["2026-12-31", "2027-01-01"]);
    expect(dateKeysBetween("2028-02-28", "2028-03-01")).toEqual([
      "2028-02-28",
      "2028-02-29",
      "2028-03-01",
    ]);
    expect(dateKeysBetween("2026-10-02", "2026-10-01")).toEqual([]);
  });

  it("el rango anterior tiene el mismo tamaño y termina el día antes", () => {
    expect(previousRange("2026-09-01", "2026-09-15")).toEqual({
      from: "2026-08-17",
      to: "2026-08-31",
    });
    expect(previousRange("2026-10-11", "2026-10-11")).toEqual({
      from: "2026-10-10",
      to: "2026-10-10",
    });
  });

  it("en enero, el mes anterior es diciembre del año pasado", () => {
    // D119 (docs/09): hasta el mismo día, no el mes completo (antes, «2026-12-31»).
    expect(calendarPeriods("month", "2027-01-20")).toMatchObject({
      currentStart: "2027-01-01",
      currentEnd: "2027-01-20",
      previousStart: "2026-12-01",
      previousEnd: "2026-12-20",
    });
  });

  it("sin período anterior el delta es 0 y no infinito", () => {
    const p = (date: string, revenue: number, expenses: number) => ({
      date,
      revenue,
      expenses,
      household: 0,
      net: revenue - expenses,
    });
    const c = comparePoints([p("2026-10-10", 100, 40), p("2026-10-11", 20, 50)], []);
    expect(c).toMatchObject({
      currentRevenue: 120,
      currentExpenses: 90,
      currentNet: 30,
      revenueDelta: 0,
    });
    expect(c.bestDay?.date).toBe("2026-10-10");
    expect(c.worstDay?.date).toBe("2026-10-11");
    expect(comparePoints([], []).bestDay).toBeNull();
  });
});
