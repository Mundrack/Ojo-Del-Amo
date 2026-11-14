import { describe, expect, it } from "vitest";
import {
  renderDigest,
  renderIssue,
  type AlertDetection,
} from "@/lib/legal-watch-issue-pure";
import { compareValue, expectedBasicFraction } from "@/lib/legal-watch-validate-pure";
import {
  findLinks,
  inecBulletinUrl,
  isAllowedUrl,
  parseIessMaxCd,
  parseRss,
  parseSharedStrings,
  parseWpMedia,
} from "@/lib/legal-watch-sources-pure";
import {
  decodeRoToken,
  dignifiedWage,
  iessContribution,
  personalExpenseCap,
} from "./oraculos-vigilante";

/** Una detección de prueba (datos sintéticos). */
function detection(over: Partial<AlertDetection> = {}): AlertDetection {
  return {
    dedupe_key: "norm:MTDH-2099-001",
    kind: "new_norm",
    severity: "high",
    topic: "sbu",
    title: "Salario básico unificado",
    norm_number: "MTDH-2099-001",
    published_on: "2098-12-18",
    sources: ["ro_rss"],
    keys: [{ key: "sbu", label: "Salario básico unificado", unit: "USD" }],
    scope: "EC",
    current_value: 482,
    suggested_value: 999,
    suggested_applies_from: "2099-01-01",
    rule_id: "sbu_fija",
    evidence_url: "https://www.registroficial.gob.ec/prueba",
    evidence_excerpt:
      "FIJAR A PARTIR DEL 1 DE ENERO DE 2099 ... contacto ana@correo.ec 9912345678",
    evidence_page: 2,
    evidence_sha256: "a".repeat(64),
    has_copy: true,
    validation: null,
    impact: {
      affects: ["nomina"],
      rrhh_tenants: 1,
      active_employees: 3,
      open_payroll_runs: 0,
    },
    ...over,
  };
}

describe("Vigilante normativo (G08): el aviso al desarrollador", () => {
  it("trae las seis partes en orden y la marca, sin datos personales", () => {
    const { title, body, labels } = renderIssue(detection());
    expect(title).toBe("[ALTO] Salario básico unificado (rige 2099-01-01)");
    const parts = [
      "QUÉ:",
      "POR QUÉ:",
      "CUÁNDO:",
      "A QUIÉN:",
      "EVIDENCIA:",
      "ACCIÓN:",
    ].map((p) => body.indexOf(p));
    expect(parts.every((i) => i >= 0)).toBe(true);
    expect([...parts].sort((a, b) => a - b)).toEqual(parts);
    expect(body).toContain("<!-- vigilante:norm:MTDH-2099-001 -->");
    expect(body).not.toContain("@");
    expect(body).not.toMatch(/\d{10}/);
    expect(labels).toEqual(["vigilante", "alto", "norma-nueva"]);
  });

  it("la prueba se rotula; un cambio de fórmula pide código", () => {
    const test = renderIssue(detection(), { test: true });
    expect(test.title.startsWith("[PRUEBA] ")).toBe(true);
    expect(test.labels).toContain("vigilante-prueba");
    const formula = renderIssue(
      detection({ kind: "formula_change", severity: "critical" })
    );
    expect(formula.body).toMatch(/ACCIÓN: Hace falta código/);
    expect(formula.labels).toContain("cambio-de-formula");
  });

  it("el resumen semanal agrupa por tema", () => {
    const d = renderDigest(
      [
        detection({ severity: "medium", topic: "canasta" }),
        detection({ severity: "info", topic: "iva" }),
      ],
      "2099-01-05"
    );
    expect(d.title).toContain("2099-01-05");
    expect(d.body).toContain("### canasta");
    expect(d.body).toContain("### iva");
  });
});

describe("Vigilante normativo (G08): las validaciones aritméticas", () => {
  it("recalcula lo que se puede deducir (casos de vigilancia-normativa.md §5)", () => {
    expect(expectedBasicFraction(12081, 1.05)).toBe(12208);
    expect(expectedBasicFraction(12081, 1.0534712934405)).toBe(12208);
    expect(dignifiedWage(811.19, 1.6)).toBe(506.99);
    expect(iessContribution(482, 9.45)).toBe(45.55);
    expect(iessContribution(482, 11.15)).toBe(53.74);
    expect(personalExpenseCap(821.8, 7, 18)).toBe(1035.47);
  });

  it("marca lo que no cuadra por más de la tolerancia", () => {
    expect(compareValue("fb_ipc", 12208, 12208, 1).ok).toBe(true);
    expect(compareValue("fb_ipc", 12208, 12500, 1).ok).toBe(false);
  });
});

describe("Vigilante normativo (G08): las fuentes", () => {
  it("lee el RSS del Registro Oficial", () => {
    const xml =
      "<rss><channel><item><title>Octavo Suplemento No. 386</title><link>https://www.registroficial.gob.ec/a</link>" +
      "<guid>https://www.registroficial.gob.ec/?p=1</guid><pubDate>Fri, 09 Oct 2026 02:10:19 +0000</pubDate></item></channel></rss>";
    expect(parseRss(xml)).toEqual([
      {
        guid: "https://www.registroficial.gob.ec/?p=1",
        link: "https://www.registroficial.gob.ec/a",
        title: "Octavo Suplemento No. 386",
        pubDate: "Fri, 09 Oct 2026 02:10:19 +0000",
      },
    ]);
  });

  it("lee los archivos del ministerio y descarta lo que no tiene la forma", () => {
    const json = JSON.stringify([
      {
        id: 7,
        title: { rendered: "Acuerdo MTDH-2099-001" },
        date: "2098-12-18",
        source_url: "https://www.trabajo.gob.ec/x.pdf",
      },
      { id: "x" },
    ]);
    expect(parseWpMedia(json)).toHaveLength(1);
    expect(parseWpMedia("no es json")).toEqual([]);
  });

  it("el IESS, el SRI, el INEC y el Registro Oficial", () => {
    expect(parseIessMaxCd("<td>C.D. 713</td><td>C.D. 714</td>")).toBe(714);
    expect(
      findLinks(
        '<a href="/o/x/descargar/uuid/Catastro.xlsx">Catastro Regulatorio 2026</a>',
        /Catastro Regulatorio/
      )
    ).toHaveLength(1);
    const ss = parseSharedStrings(
      "<sst><si><t>Fecha de envío: 2026-10-05</t></si><si><t>NAC-DGERCGC25-00000043</t></si></sst>"
    );
    expect(ss).toEqual({ norms: ["NAC-DGERCGC25-00000043"], sentOn: "2026-10-05" });
    expect(inecBulletinUrl(2026, 8)).toBe(
      "https://www.ecuadorencifras.gob.ec/documentos/web-inec/Inflacion/2026/agosto/BOLETIN_TECNICO_IPC_2026_08.pdf"
    );
    const token = Buffer.from(
      JSON.stringify({ carpeta: "ro", uuid: "abc.pdf" })
    ).toString("base64");
    expect(
      decodeRoToken(
        `https://esacc.corteconstitucional.gob.ec/storage/api/v1/10_DWL_FL/${token}`
      )
    ).toEqual({
      carpeta: "ro",
      uuid: "abc.pdf",
    });
    expect(isAllowedUrl("https://www.sri.gob.ec/x")).toBe(true);
    expect(isAllowedUrl("http://www.sri.gob.ec/x")).toBe(false);
    expect(isAllowedUrl("https://evil.example/x")).toBe(false);
  });
});
