import { createHash } from "node:crypto";
import { describe, expect, it } from "vitest";
import {
  encodeText,
  generateFilingFile,
  sha256Hex,
  storedFilingFile,
  type FilingExport,
} from "@/supabase/functions/compliance-files/generate";
import {
  RDEP_AMOUNTS,
  RDEP_DEDUCTIONS,
  RDEP_SUMMARY,
} from "@/supabase/functions/compliance-files/rdep";

/** Una fila del anexo como la entrega `compliance_filing_export` (inventada). */
function rdepRow(over: Record<string, unknown> = {}) {
  const amounts = Object.fromEntries(
    [...RDEP_AMOUNTS, ...RDEP_DEDUCTIONS, ...RDEP_SUMMARY].map((k) => [k, 0])
  );
  return {
    galapagos: false,
    catastrophic: false,
    dependents: 0,
    idType: "C",
    id: "99" + "00000201",
    lastNames: "Prueba",
    firstNames: "Anexo",
    establishment: "001",
    disabilityType: "01",
    disabilityPct: 0,
    disabledIdType: "N",
    disabledId: null,
    amounts: { ...amounts, suelSal: 18000, ingGravConEsteEmpl: 18000, basImp: 16299 },
    ...over,
  };
}

const RDEP: FilingExport = {
  id: "00000000-0000-0000-0000-000000000001",
  kind: "sri_rdep",
  ruc: "9900000010001",
  year: 2025,
  region: null,
  period_start: "2025-01-01",
  rows: [rdepRow()],
  header_line: null,
};

const HEADER =
  "Cédula,Nombres,Apellidos,Género,Días laborados,Tipo de pago,Valor,Información MDT";
const MDT: FilingExport = {
  id: "00000000-0000-0000-0000-000000000002",
  kind: "mdt_d14_registration",
  ruc: "9900000010001",
  year: 2026,
  region: "sierra",
  period_start: "2025-08-01",
  rows: [
    {
      idType: "C",
      id: "99" + "00000201",
      firstNames: "Anexo",
      lastNames: "Prueba",
      gender: "F",
      sectoralCode: null,
      days: 360,
      paymentType: "A",
      partTime: false,
      weeklyHours: 0,
      disability: false,
      monthly: false,
      amount: 482,
      dependents: 0,
      withheld: 0,
    },
  ],
  header_line: HEADER,
};

describe("El archivo de una declaración (G14b)", () => {
  it("la huella es SHA-256 de los bytes", async () => {
    expect(await sha256Hex(new TextEncoder().encode("anexo"))).toBe(
      createHash("sha256").update("anexo").digest("hex")
    );
  });

  it("el anexo RDEP sale comprimido, con el XML adentro y su huella", async () => {
    const file = await generateFilingFile(RDEP);
    expect(file.ok).toBe(true);
    if (!file.ok) return;
    expect(file.name).toBe("RDEP-2025-9900000010001.zip");
    expect(file.mime).toBe("application/zip");
    expect(file.content).toContain("<numRuc>9900000010001</numRuc>");
    expect(file.content).toContain("<suelSal>18000.00</suelSal>");
    expect(file.sha256).toBe(createHash("sha256").update(file.content).digest("hex"));
    // El ZIP guarda el XML sin comprimir con su nombre.
    const view = new DataView(file.bytes.buffer, file.bytes.byteOffset);
    const nameLength = view.getUint16(26, true);
    expect(new TextDecoder().decode(file.bytes.subarray(30, 30 + nameLength))).toBe(
      "RDEP-2025-9900000010001.xml"
    );
  });

  it("un anexo que el esquema no acepta no se genera y dice por qué", async () => {
    const file = await generateFilingFile({ ...RDEP, ruc: "9900000010002" });
    expect(file.ok).toBe(false);
    if (file.ok) return;
    expect(file.error).toBe("invalid_file");
    expect(file.details).toContain("ruc");
  });

  it("el CSV de Salarios en Línea copia el encabezado del portal y pone su nombre", async () => {
    const file = await generateFilingFile(MDT);
    expect(file.ok).toBe(true);
    if (!file.ok) return;
    // El año que muestra la pantalla: el del fin del periodo (mdt-11).
    expect(file.name).toBe("decimocuarta-2026-sierra-9900000010001.csv");
    expect(file.content.startsWith(`${HEADER}\r\n`)).toBe(true);
    expect(file.content).toContain("ANEXO,PRUEBA,F,360,A,482.00,");
  });

  it("la huella es la de los bytes que se descargan, en la codificación del ejemplo (mdt-6)", async () => {
    const digest = (b: Uint8Array) => createHash("sha256").update(b).digest("hex");
    const ansi = await generateFilingFile(MDT);
    const utf8 = await generateFilingFile({ ...MDT, encoding: "utf-8" });
    const bom = await generateFilingFile({ ...MDT, encoding: "utf-8-bom" });
    if (!ansi.ok || !utf8.ok || !bom.ok) throw new Error("no se generó");
    // «Cé»: 43 e9 en Windows-1252; 43 c3 a9 en UTF-8; con BOM, ef bb bf antes.
    expect([...ansi.bytes.subarray(0, 2)]).toEqual([0x43, 0xe9]);
    expect([...utf8.bytes.subarray(0, 3)]).toEqual([0x43, 0xc3, 0xa9]);
    expect([...bom.bytes.subarray(0, 4)]).toEqual([0xef, 0xbb, 0xbf, 0x43]);
    for (const f of [ansi, utf8, bom]) expect(f.sha256).toBe(digest(f.bytes));
    expect(encodeText("€", "windows-1252")).toEqual(new Uint8Array([0x80]));
  });

  it("lo presentado se entrega tal cual: la codificación es la que da su huella (mdt-8)", async () => {
    const utf8 = await generateFilingFile({ ...MDT, encoding: "utf-8" });
    if (!utf8.ok) throw new Error("no se generó");
    const stored = await storedFilingFile({
      ...MDT,
      header_line: "otro encabezado",
      stored_content: utf8.content,
      stored_sha256: utf8.sha256,
    });
    expect(stored.ok).toBe(true);
    if (!stored.ok) return;
    expect(stored.bytes).toEqual(utf8.bytes);
    const wrong = await storedFilingFile({
      ...MDT,
      stored_content: utf8.content,
      stored_sha256: "0".repeat(64),
    });
    expect(wrong.ok).toBe(false);
  });

  it("una celda con comas o que empieza como fórmula no se escribe (seg-4, mdt-7)", async () => {
    const header = "Cedula,Nombres,Apellidos,Genero,Ocupacion,Dias laborados,Valor";
    for (const sectoralCode of ["1101,111111112", "=1+1"]) {
      const file = await generateFilingFile({
        ...MDT,
        header_line: header,
        rows: [{ ...(MDT.rows[0] as object), sectoralCode }],
      });
      expect(file.ok).toBe(false);
      if (file.ok) return;
      expect(file.error).toBe("invalid_file");
      expect(file.details).toEqual(["0:sectoralCode"]);
    }
  });

  it("sin el encabezado o con una columna desconocida, no hay CSV", async () => {
    const missing = await generateFilingFile({ ...MDT, header_line: null });
    expect(missing.ok).toBe(false);
    const unknown = await generateFilingFile({
      ...MDT,
      header_line: `${HEADER},Columna nueva`,
    });
    expect(unknown.ok).toBe(false);
    if (unknown.ok) return;
    expect(unknown.details).toEqual(["Columna nueva"]);
  });

  it("una declaración sin archivo no genera nada", async () => {
    const file = await generateFilingFile({ ...RDEP, kind: "sri_withholding" });
    expect(file.ok).toBe(false);
  });
});
