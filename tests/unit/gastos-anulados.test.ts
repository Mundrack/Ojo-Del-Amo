import { describe, expect, it } from "vitest";
import { runningExpenses, splitExpenses } from "@/lib/expenses-pure";
import { monthAgenda } from "@/lib/expense-categories-pure";
import { monthlyBurn } from "@/lib/finance-pure";
import type { Expense } from "@/lib/types";

const base: Expense = {
  id: "a",
  scope: "restaurante",
  name: "Renta",
  amount: 300,
  frequency: "mensual",
  start_date: "2026-01-01",
  end_date: null,
  bill_day: null,
  notes: null,
  created_at: "2026-01-01T00:00:00Z",
  updated_at: "2026-01-01T00:00:00Z",
};

describe("gastos que terminan o se anulan (R6b-2)", () => {
  const rows: Expense[] = [
    base,
    { ...base, id: "b", end_date: "2026-09-30" },
    { ...base, id: "c", voided_at: "2026-10-21T10:00:00Z", void_reason: "Duplicado" },
  ];

  it("separa los anulados de los vigentes", () => {
    const { active, voided } = splitExpenses(rows);
    expect(active.map((r) => r.id)).toEqual(["a", "b"]);
    expect(voided.map((r) => r.id)).toEqual(["c"]);
  });

  it("el costo mensual solo toma lo que sigue corriendo hoy", () => {
    expect(runningExpenses(rows, "2026-10-21").map((r) => r.id)).toEqual(["a"]);
    // El último día todavía cuenta.
    expect(runningExpenses(rows, "2026-09-30").map((r) => r.id)).toEqual(["a", "b"]);
  });

  it("D57 (F-328 b): un gasto que empieza mañana no corre hoy; el que empieza hoy sí", () => {
    const starts: Expense[] = [
      { ...base, id: "hoy", start_date: "2026-10-29" },
      { ...base, id: "manana", start_date: "2026-10-30" },
    ];
    expect(runningExpenses(starts, "2026-10-29").map((r) => r.id)).toEqual(["hoy"]);
    expect(monthlyBurn(starts, "2026-10-29")).toBe(300);
  });

  it("D57: la agenda del mes sí muestra el gasto que empieza más adelante en el mes", () => {
    const later: Expense[] = [
      { ...base, id: "luz", name: "Luz", bill_day: 30, start_date: "2026-10-30" },
    ];
    expect(runningExpenses(later, "2026-10-29")).toEqual([]);
    expect(monthAgenda(later, "2026-10-29").map((x) => [x.date, x.expense.id])).toEqual([
      ["2026-10-30", "luz"],
    ]);
  });
});
