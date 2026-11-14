import { describe, expect, it } from "vitest";
import type { ComplianceEntity } from "@/lib/compliance-pure";
import {
  defaultD14Region,
  lastClosedSemesterStart,
  presetFilingMonth,
  semesterStartOf,
} from "@/lib/filing-calculate-pure";

/**
 * D110 (revisión visual del 3-nov, hallazgos 60 y 65): «Calcular» de RRHH →
 * Declaraciones propone un periodo y una región que la base acepta y que
 * son los de hoy. Con el RUC del dueño (Persona Natural, RIMPE negocio
 * popular) proponía «October 2026» para el 103, que la base rechaza (solo
 * enero o julio), y la región del décimo cuarto era «Galápagos», la primera
 * en orden alfabético de todas las que el RUC tuvo alguna vez.
 */
function entity(over: Partial<ComplianceEntity>): ComplianceEntity {
  return {
    id: "le-1",
    legal_name: "Persona Natural",
    ruc: "1700000000001",
    regime: "rimpe_popular",
    keeps_books: false,
    special_taxpayer: false,
    domicile_region: "sierra",
    domicile_canton: "quito",
    regions: ["insular", "sierra"],
    tax_history: [],
    tax_years: {},
    ...over,
  } as ComplianceEntity;
}

describe("El semestre del 103 del RIMPE", () => {
  it("el semestre de un mes es enero o julio de su año", () => {
    expect(semesterStartOf("2026-10")).toBe("2026-07");
    expect(semesterStartOf("2026-03")).toBe("2026-01");
    expect(semesterStartOf("2026-07")).toBe("2026-07");
    expect(semesterStartOf("2026-01")).toBe("2026-01");
  });

  it("el último semestre cerrado con el mes anterior al de hoy", () => {
    expect(lastClosedSemesterStart("2026-10")).toBe("2026-01");
    expect(lastClosedSemesterStart("2026-06")).toBe("2026-01");
    expect(lastClosedSemesterStart("2026-12")).toBe("2026-07");
    expect(lastClosedSemesterStart("2026-03")).toBe("2025-07");
  });

  it("propone enero o julio para un RUC semestral y el mes tal cual para los demás", () => {
    const rimpe = entity({});
    const general = entity({ regime: "general" });
    // El mes anterior al de hoy (4-nov): el semestre que ya se puede declarar.
    expect(presetFilingMonth("sri_withholding", rimpe, "2026-10", false)).toBe("2026-01");
    // El de la dirección (un enlace del calendario): su semestre.
    expect(presetFilingMonth("sri_withholding", rimpe, "2026-07", true)).toBe("2026-07");
    expect(presetFilingMonth("sri_withholding", rimpe, "2026-10", true)).toBe("2026-07");
    expect(presetFilingMonth("sri_withholding", general, "2026-10", false)).toBe(
      "2026-10"
    );
    expect(presetFilingMonth("iess_contributions", rimpe, "2026-10", false)).toBe(
      "2026-10"
    );
    // El régimen es el del ejercicio del mes, no el de la ficha.
    const wasGeneral = entity({
      tax_years: { "2026": { regime: "general", keeps_books: false } },
    });
    expect(presetFilingMonth("sri_withholding", wasGeneral, "2026-10", false)).toBe(
      "2026-10"
    );
  });

  it("el semestre cerrado del año anterior, solo si ese año también era semestral", () => {
    // En marzo el último semestre cerrado es julio a diciembre del año pasado.
    expect(presetFilingMonth("sri_withholding", entity({}), "2026-03", false)).toBe(
      "2025-07"
    );
    // Verificación del 4-nov: si en 2025 el RUC era general, su 103 de ese año
    // fue mensual y no hay semestre que proponer: queda el mes.
    const rimpeSince2026 = entity({
      tax_years: { "2025": { regime: "general", keeps_books: false } },
    });
    expect(presetFilingMonth("sri_withholding", rimpeSince2026, "2026-03", false)).toBe(
      "2026-03"
    );
  });
});

describe("La región del décimo cuarto", () => {
  it("la de las sucursales de hoy antes que la primera en orden alfabético", () => {
    const e = entity({ current_regions: ["sierra"] });
    expect(defaultD14Region(e, ["insular", "sierra"], null)).toBe("sierra");
  });

  it("la de la dirección si el RUC la tuvo; si no, la de hoy", () => {
    const e = entity({ current_regions: ["sierra"] });
    expect(defaultD14Region(e, ["insular", "sierra"], "insular")).toBe("insular");
    expect(defaultD14Region(e, ["insular", "sierra"], "costa")).toBe("sierra");
  });

  it("sin las de hoy, la del domicilio; sin domicilio entre las suyas, el orden de siempre", () => {
    expect(defaultD14Region(entity({}), ["insular", "sierra"], null)).toBe("sierra");
    expect(
      defaultD14Region(
        entity({ domicile_region: "costa" }),
        ["insular", "amazonia"],
        null
      )
    ).toBe("amazonia");
    expect(defaultD14Region(undefined, [], null)).toBeUndefined();
  });
});
