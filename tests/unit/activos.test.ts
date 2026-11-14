import { describe, expect, it } from "vitest";
import { formatMonthKey } from "@/lib/utils";
import {
  ASSETS_SECTIONS,
  assetsTabOpens,
  pendingAssetsSection,
} from "@/lib/activos-sections";
import {
  assetEventSummary,
  depreciationPreview,
  firstPeriod,
  formatMonth,
} from "@/lib/assets-calc-pure";

describe("Activos fijos (G15a): la vista previa de la depreciación", () => {
  it("da los casos de libro de docs/25 §5.8 (los mismos que asset_schedule en SQL)", () => {
    // La cocina: 5.700 con residual 300 a 8 años, tope del 10 %.
    const kitchen = depreciationPreview({
      cost: 5700,
      residual: 300,
      revaluation: 0,
      lifeMonths: 96,
      capPct: 10,
      availableOn: "2026-01-01",
    });
    expect(kitchen).toEqual({
      first_period: "2026-01-01",
      book_monthly: 56.25,
      deductible_monthly: 47.5,
      life_months: 96,
      recovery_months: 24,
      temporary_monthly: 8.75,
    });
    // El POS: 1.200 a 36 meses, tope del 33 %: 33,33 y 33,00; un mes de recuperación.
    const pos = depreciationPreview({
      cost: 1200,
      residual: 0,
      revaluation: 0,
      lifeMonths: 36,
      capPct: 33,
      availableOn: "2026-01-15",
    });
    expect(pos?.book_monthly).toBe(33.33);
    expect(pos?.deductible_monthly).toBe(33);
    expect(pos?.first_period).toBe("2026-02-01");
    expect(pos?.recovery_months).toBe(1);
  });

  it("no deprecia un terreno ni acepta un residual igual al costo; el vehículo sobre el avalúo no deduce", () => {
    expect(
      depreciationPreview({
        cost: 100,
        residual: 0,
        revaluation: 0,
        lifeMonths: null,
        capPct: 0,
        availableOn: "2026-01-01",
      })
    ).toBeNull();
    expect(
      depreciationPreview({
        cost: 100,
        residual: 100,
        revaluation: 0,
        lifeMonths: 12,
        capPct: 10,
        availableOn: "2026-01-01",
      })
    ).toBeNull();
    const truck = depreciationPreview({
      cost: 40000,
      residual: 4000,
      revaluation: 0,
      lifeMonths: 60,
      capPct: 20,
      availableOn: "2026-03-01",
      vehicleBlocked: true,
    });
    expect(truck?.book_monthly).toBe(600);
    expect(truck?.deductible_monthly).toBe(0);
    expect(truck?.temporary_monthly).toBe(0);
    expect(truck?.recovery_months).toBe(0);
  });

  it("el primer mes es el mismo si quedó disponible el día 1 y el siguiente si no", () => {
    expect(firstPeriod("2026-01-01")).toBe("2026-01-01");
    expect(firstPeriod("2026-12-15")).toBe("2027-01-01");
    expect(formatMonth("2026-01-01", "es")).toMatch(/enero de 2026/);
    expect(formatMonth("2026-01", "en")).toMatch(/January 2026/);
  });

  it("resume los eventos sin datos personales", () => {
    expect(
      assetEventSummary({
        id: 1,
        at: "",
        event: "updated",
        details: { fields: ["name", "location"] },
        actor: null,
      })
    ).toBe("name, location");
    expect(
      assetEventSummary({
        id: 2,
        at: "",
        event: "disposed",
        details: { kind: "sale", disposed_on: "2026-04-10" },
        actor: null,
      })
    ).toBe("sale · 2026-04-10");
    expect(
      assetEventSummary({ id: 3, at: "", event: "created", details: {}, actor: null })
    ).toBe("");
  });
});

describe("Activos fijos (G15a): las pestañas", () => {
  it("piden ver los bienes; ninguna queda para una fase futura", () => {
    expect(assetsTabOpens({ admin: false, permissions: ["assets.view"] })).toBe(true);
    expect(assetsTabOpens({ admin: false, permissions: ["accounting.view"] })).toBe(
      false
    );
    expect(assetsTabOpens({ admin: true, permissions: [] })).toBe(true);
    expect(pendingAssetsSection("bienes")).toBeNull();
    expect(new Set(ASSETS_SECTIONS.map((s) => s.slug)).size).toBe(ASSETS_SECTIONS.length);
  });
});

describe("El mes de Activos es el de formatMonthKey (D109)", () => {
  it("un solo formateador de meses, con la etiqueta del idioma", () => {
    expect(formatMonth("2026-01-01", "es")).toBe(formatMonthKey("2026-01", "es", "long"));
    expect(formatMonth("2026-01", "en")).toBe("January 2026");
  });
});
