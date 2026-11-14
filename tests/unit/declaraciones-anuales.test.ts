import { describe, expect, it } from "vitest";
import { filingHref, flattenFilingRows, registrationOf } from "@/lib/tax-filings-pure";
import { decodeHeader } from "@/lib/mdt-template-pure";

describe("Declaraciones anuales (revisión de G14b): el panel", () => {
  it("los enlaces de Salarios en Línea conservan el registro (mdt-9)", () => {
    expect(registrationOf("mdt_d14_registration")).toBe("d14");
    expect(registrationOf("sri_rdep")).toBeNull();
    expect(filingHref("salarios", 2026, "mdt_d14_registration", "f1")).toBe(
      "/admin/rrhh/declaraciones?vista=salarios&anio=2026&registro=d14&declaracion=f1"
    );
    expect(filingHref("rdep", "2025", "sri_rdep")).toBe(
      "/admin/rrhh/declaraciones?vista=rdep&anio=2025"
    );
  });

  it("el encabezado del portal se lee en su codificación (mdt-6)", () => {
    const utf8 = new TextEncoder().encode("Cédula,Valor\r\n1,2");
    expect(decodeHeader(utf8)).toEqual({ line: "Cédula,Valor", encoding: "utf-8" });
    const bom = new Uint8Array([0xef, 0xbb, 0xbf, ...utf8]);
    expect(decodeHeader(bom)).toEqual({ line: "Cédula,Valor", encoding: "utf-8-bom" });
    // «Cé» en Windows-1252 (como guarda Excel en español).
    const ansi = new Uint8Array([0x43, 0xe9, 0x64, 0x75, 0x6c, 0x61, 0x2c, 0x56, 0x0a]);
    expect(decodeHeader(ansi)).toEqual({ line: "Cédula,V", encoding: "windows-1252" });
  });

  it("la revisión muestra todas las columnas del CSV; lo sensible, reservado (mdt-5, seg-1)", () => {
    const [row] = flattenFilingRows("mdt_d13_registration", [
      {
        idType: "C",
        id: "99" + "00000201",
        firstNames: "Ana",
        lastNames: "Prueba",
        gender: "F",
        sectoralCode: null,
        paymentType: "A",
        weeklyHours: 20,
        monthly: true,
        days: 360,
        amount: 240.96,
        dependents: 0,
      },
    ]);
    expect(row).toMatchObject({
      gender: "F",
      sectoral_code: "",
      payment_type: "A",
      weekly_hours: 20,
      monthly: "yes",
      disability: "hidden",
      days: 360,
      amount: 240.96,
    });
  });
});
