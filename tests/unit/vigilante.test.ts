import { describe, expect, it } from "vitest";
import {
  canonicalItems,
  inCriticalWindow,
  newItems,
  normalizeText,
  parseMoneyEc,
  ranRecently,
  redactExcerpt,
  severityRank,
} from "@/lib/legal-watch-pure";
import { normalizeNorm } from "./oraculos-vigilante";
import {
  detectInDocument,
  detectOnPage,
  extractIpcAnnual,
  summaryIsRelevant,
} from "@/lib/legal-watch-rules";

describe("Vigilante normativo (G08): el texto y los números", () => {
  it("normaliza: mayúsculas, sin tildes, palabras cortadas unidas y espacios simples", () => {
    expect(normalizeText("Salario  Básico\nUnifi-\ncado del año")).toBe(
      "SALARIO BASICO UNIFICADO DEL ANO"
    );
  });

  it("escribe cada número de norma en su forma única (para no duplicar)", () => {
    expect(normalizeNorm("Acuerdo Nro. MDT-2026-0155")).toBe("MDT-2026-155");
    expect(normalizeNorm("Acuerdo Nro. MTDH-2026-22")).toBe("MTDH-2026-022");
    expect(normalizeNorm("Resolución C.D. 714")).toBe("CD-714");
    expect(normalizeNorm("NAC-DGERCGC25-00000043")).toBe("NAC-DGERCGC25-00000043");
    expect(normalizeNorm("Decreto Ejecutivo No. 513")).toBe("DE-513");
    expect(normalizeNorm("sin número")).toBeNull();
  });

  it("lee los montos como se escriben en Ecuador", () => {
    expect(parseMoneyEc("US$ 482,00")).toBe(482);
    expect(parseMoneyEc("1.035,47")).toBe(1035.47);
    expect(parseMoneyEc("12.208")).toBe(12208);
    expect(parseMoneyEc("abc")).toBeNull();
  });

  it("los extractos no llevan correos ni cédulas, y tienen tope", () => {
    const out = redactExcerpt(
      "Firma: ana@correo.ec, cédula 9912345678, RUC 9912345678001"
    );
    expect(out).not.toContain("@");
    expect(out).not.toMatch(/\d{10}/);
    expect(redactExcerpt("x".repeat(2000), 100)).toHaveLength(100);
  });

  it("la ventana crítica va del 1 de diciembre al 15 de enero", () => {
    expect(inCriticalWindow("2026-12-01")).toBe(true);
    expect(inCriticalWindow("2027-01-15")).toBe(true);
    expect(inCriticalWindow("2027-01-16")).toBe(false);
    expect(inCriticalWindow("2026-11-30")).toBe(false);
  });

  it("no corre dos veces seguidas (el cron puede repetirse)", () => {
    expect(ranRecently("2026-12-01T12:00:00Z", "2026-12-01T12:30:00Z")).toBe(true);
    expect(ranRecently("2026-12-01T12:00:00Z", "2026-12-01T13:00:00Z")).toBe(false);
    expect(ranRecently(null, "2026-12-01T13:00:00Z")).toBe(false);
  });

  it("la huella de un índice no cambia con el orden, y se ve lo nuevo", () => {
    expect(canonicalItems(["b", "a", "b"])).toBe(canonicalItems(["a", "b"]));
    expect(newItems(["a", "b", "c"], ["a"])).toEqual(["b", "c"]);
    expect(severityRank("critical")).toBeLessThan(severityRank("info"));
  });
});

describe("Vigilante normativo (G08): las reglas", () => {
  const sbu =
    "ACUERDO MINISTERIAL Nro. MTDH-2099-001\nArt. 1.- Fijar a partir del 1 de enero de 2099 el " +
    "Salario Básico Unificado del trabajador en general en US$ 999,00 mensuales.";

  it("el SBU nuevo: la norma, la clave, el valor sugerido y desde cuándo rige", () => {
    const [c] = detectOnPage(sbu, 2);
    expect(c).toMatchObject({
      rule_id: "sbu_fija",
      keys: ["sbu"],
      norm_number: "MTDH-2099-001",
      suggested_value: 999,
      target_year: 2099,
      suggested_applies_from: "2099-01-01",
      evidence_page: 2,
    });
  });

  it("una multa en salarios básicos no es un SBU nuevo", () => {
    expect(
      detectOnPage("Se impondrá una multa de diez salarios básicos unificados.", 3)
    ).toEqual([]);
  });

  it("la tabla del IR sugiere solo la fracción básica", () => {
    const ir =
      "RESOLUCIÓN Nro. NAC-DGERCGC99-00000001 EL SERVICIO DE RENTAS INTERNAS ... tabla del " +
      "impuesto a la renta de personas naturales para el año 2099: Fracción básica Exceso hasta " +
      "Impuesto fracción básica % 0 12.500 0 0%";
    const [c] = detectOnPage(ir, 1);
    expect(c.keys).toEqual(["ir_table", "ir_basic_fraction"]);
    expect(c.suggested_value).toBe(12500);
    expect(c.norm_number).toBe("NAC-DGERCGC99-00000001");
  });

  it("una reforma de las horas extra es un cambio de fórmula", () => {
    const law =
      "LEY ORGÁNICA REFORMATORIA AL CÓDIGO DEL TRABAJO ... las horas suplementarias se pagarán…";
    expect(detectOnPage(law, 1)[0]).toMatchObject({
      kind: "formula_change",
      topic: "jornada",
    });
  });

  it("la canasta del INEC es provisional (CFB frente a CFBC)", () => {
    const [c] = detectOnPage(
      "En enero de 2099 la CFBC nacional alcanzó un costo de USD 828,06.",
      1
    );
    expect(c).toMatchObject({
      keys: ["family_basket"],
      suggested_value: 828.06,
      provisional: true,
    });
  });

  it("la misma norma en dos páginas cuenta una vez; el sumario filtra", () => {
    expect(detectInDocument([sbu, sbu])).toHaveLength(1);
    expect(summaryIsRelevant("SUMARIO: MINISTERIO DE TRABAJO Y DESARROLLO HUMANO")).toBe(
      true
    );
    expect(
      summaryIsRelevant("SUMARIO: GOBIERNO AUTÓNOMO DESCENTRALIZADO, ORDENANZA")
    ).toBe(false);
  });

  it("lee la inflación anual del boletín del IPC", () => {
    expect(
      extractIpcAnnual("La inflación anual en noviembre de 2099 fue de 1,05%.")
    ).toBe(1.05);
  });
});
