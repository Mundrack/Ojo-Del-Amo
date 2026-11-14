import { describe, expect, it } from "vitest";
import { activePurchasesTotal } from "@/lib/purchases-pure";

/**
 * F-328 (a): «Últimos N registros» de Gastos → Stock suma la lista sin las
 * compras anuladas, como «Este mes» y «Total registros» (que salen de la base
 * sin ellas). Antes sumaba todas las filas.
 */
describe("F-328 (a) · lo que suma la lista de compras", () => {
  it("deja fuera las anuladas y suma las demás", () => {
    expect(
      activePurchasesTotal([
        { total: 10.5, voided_at: null },
        { total: 4, voided_at: "2026-11-01T15:00:00Z" },
        { total: 2.25 },
      ])
    ).toBe(12.75);
  });

  it("sin compras, o solo anuladas, da 0", () => {
    expect(activePurchasesTotal([])).toBe(0);
    expect(activePurchasesTotal([{ total: 9, voided_at: "2026-11-01T15:00:00Z" }])).toBe(
      0
    );
  });
});
