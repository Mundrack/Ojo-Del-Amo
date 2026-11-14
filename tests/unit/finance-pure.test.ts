import { describe, expect, it } from "vitest";
import { amountOnDay, monthlyBurn, splitExpensesOnDay } from "@/lib/finance-pure";
import { isExpenseActiveOn } from "@/lib/expenses-pure";
import type { Expense } from "@/lib/types";

function expense(partial: Partial<Expense>): Expense {
  return {
    id: "e1",
    scope: "restaurante",
    name: "Prueba",
    amount: 100,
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

describe("amountOnDay (docs/05 · cómo se reparte un gasto en el tiempo)", () => {
  it("un gasto único cuenta el 100 % solo el día de inicio", () => {
    const e = expense({ frequency: "unico", amount: 50, start_date: "2026-03-10" });
    expect(amountOnDay(e, "2026-03-10")).toBe(50);
    expect(amountOnDay(e, "2026-03-11")).toBe(0);
    expect(amountOnDay(e, "2026-03-09")).toBe(0);
  });

  it("mensual sin día de pago se prorratea por los días reales del mes", () => {
    const e = expense({ amount: 310 });
    expect(amountOnDay(e, "2026-01-15")).toBeCloseTo(10, 6); // enero: 31 días
    expect(amountOnDay(e, "2026-02-15")).toBeCloseTo(310 / 28, 6); // 2026 no es bisiesto
    expect(amountOnDay(e, "2028-02-15")).toBeCloseTo(310 / 29, 6); // 2028 sí lo es
  });

  it("mensual con día de pago carga todo ese día y usa el último día si el mes es corto", () => {
    const e = expense({ amount: 400, bill_day: 31 });
    expect(amountOnDay(e, "2026-01-31")).toBe(400);
    expect(amountOnDay(e, "2026-01-30")).toBe(0);
    expect(amountOnDay(e, "2026-02-28")).toBe(400); // febrero no tiene 31
    expect(amountOnDay(e, "2026-04-30")).toBe(400); // abril no tiene 31
  });

  it("anual con día de pago solo cuenta en el mes aniversario", () => {
    const e = expense({
      frequency: "anual",
      amount: 1200,
      bill_day: 5,
      start_date: "2025-09-01",
    });
    expect(amountOnDay(e, "2026-09-05")).toBe(1200);
    expect(amountOnDay(e, "2026-10-05")).toBe(0);
  });

  it("anual sin día de pago se prorratea por 365 o 366 días", () => {
    const e = expense({ frequency: "anual", amount: 366, start_date: "2025-01-01" });
    expect(amountOnDay(e, "2026-06-01")).toBeCloseTo(366 / 365, 6);
    expect(amountOnDay(e, "2028-06-01")).toBeCloseTo(1, 6);
  });

  it("semanal se prorratea entre 7", () => {
    const e = expense({ frequency: "semanal", amount: 70 });
    expect(amountOnDay(e, "2026-05-05")).toBe(10);
  });

  it("no cuenta antes de start_date ni después de end_date", () => {
    const e = expense({ amount: 300, start_date: "2026-03-01", end_date: "2026-03-31" });
    expect(amountOnDay(e, "2026-02-28")).toBe(0);
    expect(amountOnDay(e, "2026-03-15")).toBeGreaterThan(0);
    expect(amountOnDay(e, "2026-04-01")).toBe(0);
  });
});

describe("monthlyBurn", () => {
  // D57: monthlyBurn exige el día; estos gastos corren desde el 1-ene-2026 sin
  // fin, así que el valor esperado es el de antes de la fecha.
  it("convierte cada frecuencia a su equivalente mensual", () => {
    const list = [
      expense({ frequency: "mensual", amount: 100 }),
      expense({ frequency: "semanal", amount: 7 }),
      expense({ frequency: "anual", amount: 120 }),
      expense({ frequency: "unico", amount: 999 }),
    ];
    expect(monthlyBurn(list, "2026-10-29")).toBeCloseTo(100 + 30 + 10, 6);
  });

  it("tolera listas vacías o nulas", () => {
    expect(monthlyBurn(null, "2026-10-29")).toBe(0);
    expect(monthlyBurn([], "2026-10-29")).toBe(0);
  });

  it("D57 (F-302): solo cuenta lo que corre ese día; el primero y el último día cuentan", () => {
    const ended = [expense({ amount: 100, end_date: "2026-09-30" })];
    expect(monthlyBurn(ended, "2026-10-29")).toBe(0);
    expect(monthlyBurn(ended, "2026-09-30")).toBe(100);
    const future = [expense({ amount: 100, start_date: "2026-11-01" })];
    expect(monthlyBurn(future, "2026-10-29")).toBe(0);
    expect(monthlyBurn(future, "2026-11-01")).toBe(100);
  });

  it("D57: un gasto anulado no suma aunque esté vigente (R6b-2)", () => {
    const list = [
      expense({ amount: 100 }),
      expense({ id: "v", amount: 999, voided_at: "2026-10-01T00:00:00Z" }),
    ];
    expect(monthlyBurn(list, "2026-10-29")).toBe(100);
  });
});

describe("isExpenseActiveOn (D57: la única regla de vigencia)", () => {
  it("corre desde start_date hasta end_date, los dos incluidos", () => {
    const e = { start_date: "2026-03-01", end_date: "2026-03-31" };
    expect(isExpenseActiveOn(e, "2026-02-28")).toBe(false);
    expect(isExpenseActiveOn(e, "2026-03-01")).toBe(true);
    expect(isExpenseActiveOn(e, "2026-03-31")).toBe(true);
    expect(isExpenseActiveOn(e, "2026-04-01")).toBe(false);
    expect(
      isExpenseActiveOn({ start_date: "2026-03-01", end_date: null }, "2030-01-01")
    ).toBe(true);
  });
});

describe("splitExpensesOnDay (docs/05 · el hogar es meta personal, no gasto del negocio)", () => {
  it("separa los gastos del restaurante de los del hogar", () => {
    const list = [
      expense({ amount: 310 }),
      expense({ id: "h", scope: "hogar", amount: 620 }),
    ];
    const split = splitExpensesOnDay(list, "2026-01-15");
    expect(split.restaurant).toBeCloseTo(10, 6);
    expect(split.household).toBeCloseTo(20, 6);
  });
});
