import { describe, expect, it } from "vitest";
import {
  groupByCategory,
  looksLikeSalary,
  monthAgenda,
  nextPayment,
} from "@/lib/expense-categories-pure";
import type { Expense } from "@/lib/types";

/** F-214 y F-212: los rubros de los gastos, su próximo pago y el aviso de sueldo. */
const e = (over: Partial<Expense>): Expense => ({
  id: over.name ?? "x",
  scope: "restaurante",
  name: "Gasto",
  amount: 100,
  frequency: "mensual",
  start_date: "2026-01-01",
  end_date: null,
  bill_day: null,
  notes: null,
  created_at: "2026-01-01T00:00:00Z",
  updated_at: "2026-01-01T00:00:00Z",
  ...over,
});

describe("el próximo pago de un gasto (F-214)", () => {
  it("mensual con día: este mes si no pasó, si no el siguiente; el día 31 en un mes corto", () => {
    expect(nextPayment(e({ bill_day: 5 }), "2026-10-03")).toBe("2026-10-05");
    expect(nextPayment(e({ bill_day: 5 }), "2026-10-05")).toBe("2026-10-05");
    expect(nextPayment(e({ bill_day: 5 }), "2026-10-06")).toBe("2026-11-05");
    expect(nextPayment(e({ bill_day: 31 }), "2026-11-02")).toBe("2026-11-30");
    expect(nextPayment(e({ bill_day: 10 }), "2026-12-20")).toBe("2027-01-10");
  });

  it("anual en el mes de su inicio; único si todavía no llega; sin día, se reparte", () => {
    const annual = e({ frequency: "anual", bill_day: 15, start_date: "2025-03-01" });
    expect(nextPayment(annual, "2026-02-01")).toBe("2026-03-15");
    expect(nextPayment(annual, "2026-04-01")).toBe("2027-03-15");
    expect(
      nextPayment(e({ frequency: "unico", start_date: "2026-11-20" }), "2026-10-27")
    ).toBe("2026-11-20");
    expect(
      nextPayment(e({ frequency: "unico", start_date: "2026-09-20" }), "2026-10-27")
    ).toBeNull();
    expect(nextPayment(e({ bill_day: null }), "2026-10-27")).toBeNull();
    expect(nextPayment(e({ frequency: "semanal" }), "2026-10-27")).toBeNull();
  });

  it("un gasto que terminó, que todavía no empieza o anulado no tiene próximo pago", () => {
    expect(
      nextPayment(e({ bill_day: 5, end_date: "2026-10-31" }), "2026-10-27")
    ).toBeNull();
    expect(
      nextPayment(e({ bill_day: 5, start_date: "2026-12-01" }), "2026-10-27")
    ).toBeNull();
    expect(
      nextPayment(e({ bill_day: 30, voided_at: "2026-10-01" }), "2026-10-27")
    ).toBeNull();
  });

  it("la agenda del mes: lo que cae de hoy a fin de mes, por fecha", () => {
    const rows = [
      e({ name: "Luz", bill_day: 28 }),
      e({ name: "Arriendo", bill_day: 5 }),
      e({ name: "Internet", bill_day: 30 }),
      e({ name: "Gas", bill_day: null }),
    ];
    expect(monthAgenda(rows, "2026-10-27").map((x) => [x.date, x.expense.name])).toEqual([
      ["2026-10-28", "Luz"],
      ["2026-10-30", "Internet"],
    ]);
  });
});

describe("los rubros y el aviso de sueldo", () => {
  it("agrupa en el orden de la lista y deja fuera los vacíos; sin rubro es «otros»", () => {
    const groups = groupByCategory([
      { category: "otros" },
      { category: "arriendo" },
      { category: undefined },
      { category: "servicios" },
    ]);
    expect(groups.map((g) => [g.category, g.rows.length])).toEqual([
      ["arriendo", 1],
      ["servicios", 1],
      ["otros", 2],
    ]);
  });

  it("un nombre de sueldo avisa que va en RRHH (F-212); un arriendo no", () => {
    expect(looksLikeSalary("Sueldo de Juan")).toBe(true);
    expect(looksLikeSalary("Nómina de octubre")).toBe(true);
    expect(looksLikeSalary("Décimo tercero")).toBe(true);
    expect(looksLikeSalary("Aporte IESS")).toBe(true);
    expect(looksLikeSalary("Arriendo del local")).toBe(false);
    expect(looksLikeSalary("Honorarios del contador")).toBe(false);
  });
});
