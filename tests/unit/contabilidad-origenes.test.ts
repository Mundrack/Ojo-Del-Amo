import { describe, expect, it } from "vitest";
import {
  sourceLabel,
  type EntrySource,
  type SourceType,
} from "@/lib/accounting-auto-pure";
import { formatMoney } from "@/lib/utils";

/**
 * F-354 (D107): Contabilidad → Orígenes nombra cada origen con
 * `sourceLabel` (`EntrySourcesList.tsx`). `contabilidad.test.ts` prueba el
 * pedido, el cierre de caja y la compra; aquí van los demás tipos. Los montos
 * salen con `formatMoney` en el idioma del panel (D109).
 */
const base = {
  source_id: "x",
  revision: 1,
  effective_date: "2026-10-01",
  debit: 0,
  credit: 0,
};
const label = (source_type: SourceType, state: Record<string, unknown>) =>
  sourceLabel({ ...base, source_type, state }, "es");

describe("el nombre de cada origen (sourceLabel)", () => {
  it("envío, movimiento de caja y gasto: el dato y su monto", () => {
    expect(label("driver_cost", { code: "ABCD1234", driver_cost: 2.5 })).toBe(
      `ABCD1234 · ${formatMoney(2.5, "es")}`
    );
    expect(label("cash_movement", { kind: "retiro", amount: 40 })).toBe(
      `retiro · ${formatMoney(40, "es")}`
    );
    expect(label("expense", { month: "2026-10", amount: 1234.5 })).toBe(
      `2026-10 · ${formatMoney(1234.5, "es")}`
    );
  });

  it("la nómina dice cuántos roles, si los trae", () => {
    expect(label("payroll_run", { period: "2026-10", slips: 3 })).toBe(
      "2026-10 · 3 roles"
    );
    expect(label("payroll_run", { period: "2026-10" })).toBe("2026-10");
  });

  it("la liquidación da la fecha y la causa, sin datos de la persona", () => {
    expect(
      label("termination", {
        terminated_on: "2026-10-15",
        cause: "renuncia",
        employee: "no va",
      })
    ).toBe("2026-10-15 · renuncia");
  });

  it("las utilidades dan el año, venga como texto o como número", () => {
    expect(label("profit_sharing", { fiscal_year: "2025" })).toBe("2025");
    expect(label("profit_sharing", { fiscal_year: 2025 })).toBe("2025");
    expect(label("profit_sharing", {})).toBe("");
  });

  it("la depreciación y el evento de un bien", () => {
    expect(label("depreciation_period", { period: "2026-10", book_total: 87.5 })).toBe(
      `2026-10 · ${formatMoney(87.5, "es")}`
    );
    expect(
      label("asset_event", { code: "AF-0001", kind: "baja", fiscal_year: 2026 })
    ).toBe("AF-0001 · baja · 2026");
    expect(label("asset_event", { code: "AF-0001", kind: "alta" })).toBe(
      "AF-0001 · alta"
    );
  });

  it("un dato que falta no deja separadores sueltos, y un tipo desconocido no se nombra", () => {
    expect(label("expense", { amount: 10 })).toBe(formatMoney(10, "es"));
    expect(label("driver_cost", {})).toBe("");
    const unknown = { ...base, source_type: "otro", state: {} } as unknown as EntrySource;
    expect(sourceLabel(unknown, "es")).toBe("");
  });
});
