import { describe, expect, it } from "vitest";
import {
  buildMdtCsv,
  columnKey,
  splitCsvLine,
  type MdtRow,
} from "@/supabase/functions/compliance-files/mdt-csv";

/** Un encabezado como el del archivo de ejemplo del portal (inventado). */
const HEADER =
  "Cédula,Nombres,Apellidos,Género,Ocupación,Días laborados,Tipo de pago," +
  "Jornada parcial permanente,Horas jornada parcial,Discapacidad,Mensualiza,Valor,Información MDT";

const cocinero: MdtRow = {
  idType: "C",
  id: "99" + "00000101",
  firstNames: "José-María",
  lastNames: "Peña Núñez",
  gender: "M",
  sectoralCode: "1101111111112",
  days: 330,
  paymentType: "A",
  partTime: false,
  weeklyHours: 40,
  disability: false,
  monthly: true,
  amount: 441.87,
  dependents: 0,
  withheld: 0,
};

describe("CSV de Salarios en Línea (G14b)", () => {
  it("copia el encabezado byte a byte y usa CRLF", () => {
    const { csv, unknown } = buildMdtCsv(HEADER, [cocinero]);
    expect(unknown).toEqual([]);
    expect(csv?.startsWith(`${HEADER}\r\n`)).toBe(true);
    expect(csv?.endsWith("\r\n")).toBe(true);
    expect(csv?.split("\r\n")).toHaveLength(3);
  });

  it("escribe la fila como pide el manual: mayúsculas sin tildes, punto decimal, enteros, marcas X e «Información MDT» vacía", () => {
    const { csv } = buildMdtCsv(HEADER, [
      cocinero,
      {
        ...cocinero,
        idType: "P",
        id: "AB123",
        partTime: true,
        weeklyHours: 20,
        monthly: false,
        amount: 1234.5,
      },
    ]);
    const [, first, second] = csv!.split("\r\n");
    expect(splitCsvLine(first)).toEqual([
      "9900000101",
      "JOSE MARIA",
      "PENA NUNEZ",
      "M",
      "1101111111112",
      "330",
      "A",
      "",
      "40",
      "",
      "X",
      "441.87",
      "",
    ]);
    const cells = splitCsvLine(second);
    expect(cells[0]).toBe("#UIOAB123");
    expect(cells[7]).toBe("X");
    expect(cells[11]).toBe("1234.50");
    expect(second).not.toContain("1,234");
  });

  it("una columna que no se reconoce bloquea el archivo y se nombra", () => {
    const { csv, unknown } = buildMdtCsv(`${HEADER},Columna nueva`, [cocinero]);
    expect(csv).toBeNull();
    expect(unknown).toEqual(["Columna nueva"]);
  });

  it("reconoce las columnas sin importar tildes ni mayúsculas", () => {
    expect(columnKey("  Días  laborados ")).toBe("DIAS LABORADOS");
    expect(columnKey("Información MDT")).toBe("INFORMACION MDT");
  });
});
