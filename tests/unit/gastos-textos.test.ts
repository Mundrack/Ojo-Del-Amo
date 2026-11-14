import { describe, expect, it } from "vitest";
import { nextPayment } from "@/lib/expense-categories-pure";
import {
  billDayLabel,
  expenseScheduleLabel,
  monthName,
} from "@/lib/expense-schedule-pure";
import type { Expense } from "@/lib/types";
import es from "@/messages/es.json";
import en from "@/messages/en.json";

/**
 * F-329: lo que dice la fila de un gasto. Antes, todo gasto sin próximo pago
 * decía «Se reparte en los días del mes» y el anual con día de pago, «pago
 * día N de cada mes». `next` sale de `nextPayment`, como en ExpenseList.
 */
const TODAY = "2026-11-03";

function expense(over: Partial<Expense>): Expense {
  return {
    id: "e1",
    scope: "restaurante",
    name: "Renta",
    amount: 700,
    frequency: "mensual",
    start_date: "2026-01-01",
    end_date: null,
    bill_day: 5,
    notes: null,
    created_at: "2026-01-01T00:00:00Z",
    updated_at: "2026-01-01T00:00:00Z",
    ...over,
  };
}

const label = (e: Expense) => expenseScheduleLabel(e, TODAY, nextPayment(e, TODAY));

describe("F-329 · qué pasa hoy con el gasto", () => {
  it("un gasto terminado dice cuándo terminó, no que se reparte", () => {
    expect(label(expense({ end_date: "2026-09-30" }))).toEqual({
      kind: "ended",
      date: "2026-09-30",
    });
    expect(label(expense({ bill_day: null, end_date: "2026-10-31" }))).toEqual({
      kind: "ended",
      date: "2026-10-31",
    });
  });

  it("un gasto único que ya pasó está pagado; uno que viene es el próximo pago", () => {
    expect(
      label(expense({ frequency: "unico", bill_day: null, start_date: "2026-10-15" }))
    ).toEqual({ kind: "paid", date: "2026-10-15" });
    expect(
      label(expense({ frequency: "unico", bill_day: null, start_date: "2026-11-20" }))
    ).toEqual({ kind: "next", date: "2026-11-20" });
  });

  it("el de día fijo que corre dice su próximo pago, y el anual en el mes en que inicia", () => {
    expect(label(expense({}))).toEqual({ kind: "next", date: "2026-11-05" });
    expect(
      label(expense({ frequency: "anual", start_date: "2026-03-01", bill_day: 10 }))
    ).toEqual({
      kind: "next",
      date: "2027-03-10",
    });
  });

  it("uno que todavía no empieza lo dice; uno de día fijo sin más pagos antes de su fin, también", () => {
    expect(label(expense({ start_date: "2026-12-01" }))).toEqual({
      kind: "starts",
      date: "2026-12-01",
    });
    expect(label(expense({ bill_day: 2, end_date: "2026-11-20" }))).toEqual({
      kind: "no_more",
      date: "2026-11-20",
    });
  });

  it("solo el que no tiene día fijo y corre se reparte", () => {
    expect(label(expense({ bill_day: null }))).toEqual({ kind: "spread" });
    expect(label(expense({ frequency: "semanal", bill_day: null }))).toEqual({
      kind: "spread",
    });
  });
});

describe("F-329 · el día de pago", () => {
  it("mensual: cada mes; anual: ese día del mes en que inicia; semanal y único: no se muestra", () => {
    expect(billDayLabel(expense({}))).toEqual({ kind: "monthly", day: 5 });
    expect(
      billDayLabel(
        expense({ frequency: "anual", start_date: "2026-03-01", bill_day: 10 })
      )
    ).toEqual({
      kind: "yearly",
      day: 10,
      month: 3,
    });
    expect(billDayLabel(expense({ frequency: "semanal" }))).toBeNull();
    expect(billDayLabel(expense({ frequency: "unico" }))).toBeNull();
    expect(billDayLabel(expense({ bill_day: null }))).toBeNull();
  });

  it("el mes va con su nombre en el idioma del panel", () => {
    expect(monthName(3, "es")).toBe("marzo");
    expect(monthName(3, "en")).toBe("March");
  });

  it("los textos: el anual con su mes, y el subtítulo ya no pide los sueldos", () => {
    expect(es.admin.expenses.row.bill_day_yearly).toContain("{month}");
    expect(en.admin.expenses.row.bill_day_yearly).toContain("{month}");
    for (const k of ["ended", "paid", "starts", "no_more"] as const) {
      expect(es.admin.expenses.row[k], k).toContain("{date}");
      expect(en.admin.expenses.row[k], k).toContain("{date}");
    }
    expect(es.admin.expenses.restaurant_subtitle).not.toMatch(/sueldos,/);
    expect(en.admin.expenses.restaurant_subtitle).not.toMatch(/wages,/);
  });
});
