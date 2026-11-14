import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { validateXML } from "xmllint-wasm";
import { describe, expect, it } from "vitest";
import {
  buildRdepXml,
  normalizeName,
  rdepErrors,
  rdepFileName,
  type RdepEmployee,
  type RdepInput,
} from "@/supabase/functions/compliance-files/rdep";

const XSD = join(process.cwd(), "supabase/functions/compliance-files/xsd/rdep-2023.xsd");
/** La huella del «Esquema RDEP 2023» descargado de sri.gob.ec (docs/25 §5.5). */
const XSD_SHA256 = "9067640f71c4c14549c5376e0f5c357d01f69189b24346ff70408adbb5c68046";

/** Montos en cero para armar personas de prueba. */
function zero(): RdepEmployee["amounts"] {
  return {
    suelSal: 0,
    sobSuelComRemu: 0,
    partUtil: 0,
    intGrabGen: 0,
    impRentEmpl: 0,
    decimTer: 0,
    decimCuar: 0,
    fondoReserva: 0,
    salarioDigno: 0,
    otrosIngRenGrav: 0,
    ingGravConEsteEmpl: 0,
    apoPerIess: 0,
    aporPerIessConOtrosEmpls: 0,
    deducVivienda: 0,
    deducSalud: 0,
    deducEducartcult: 0,
    deducAliement: 0,
    deducVestim: 0,
    deduccionTurismo: 0,
    exoDiscap: 0,
    exoTerEd: 0,
    basImp: 0,
    impRentCaus: 0,
    rebajaGastosPersonales: 0,
    impuestoRentaRebajaGastosPersonales: 0,
    valRetAsuOtrosEmpls: 0,
    valImpAsuEsteEmpl: 0,
    valRet: 0,
  };
}

/** Una persona de prueba (datos inventados; la cédula se arma al correr). */
function person(over: Partial<RdepEmployee>): RdepEmployee {
  return {
    galapagos: false,
    catastrophic: false,
    dependents: 0,
    idType: "C",
    id: "17" + "00000001",
    lastNames: "Pérez Muñoz",
    firstNames: "José-María",
    establishment: "001",
    disabilityType: "01",
    disabilityPct: 0,
    disabledIdType: "N",
    disabledId: null,
    amounts: zero(),
    ...over,
  };
}

/** Los casos de libro de docs/25 (ejercicio 2026, 12 meses cerrados). */
const BOOK: RdepInput = {
  ruc: "9900000010001",
  year: 2026,
  employees: [
    person({
      id: "99" + "00000101",
      lastNames: "Cocinero",
      firstNames: "Prueba",
      amounts: {
        ...zero(),
        suelSal: 5784,
        decimTer: 482.04,
        decimCuar: 482.04,
        ingGravConEsteEmpl: 5784,
        apoPerIess: 546.6,
        basImp: 5237.4,
      },
    }),
    person({
      id: "99" + "00000102",
      lastNames: "Renta",
      firstNames: "Prueba",
      amounts: {
        ...zero(),
        suelSal: 24000,
        decimTer: 2000.04,
        decimCuar: 482.04,
        fondoReserva: 1999.2,
        ingGravConEsteEmpl: 24000,
        apoPerIess: 2268,
        deducSalud: 3000,
        basImp: 21732,
        impRentCaus: 816.28,
        rebajaGastosPersonales: 540,
        impuestoRentaRebajaGastosPersonales: 276.28,
        valRet: 276.28,
      },
    }),
    person({
      id: "99" + "00000103",
      lastNames: "Sustituta",
      firstNames: "Prueba",
      disabilityType: "03",
      disabilityPct: 60,
      disabledIdType: "C",
      disabledId: "99" + "00000104",
      amounts: {
        ...zero(),
        suelSal: 24000,
        ingGravConEsteEmpl: 24000,
        exoDiscap: 17091.2,
      },
    }),
    person({ idType: "P", id: "AB1234567", lastNames: "O'Brien", firstNames: "Ann" }),
  ],
};

async function validate(xml: string) {
  return validateXML({
    xml: [{ fileName: "rdep.xml", contents: xml }],
    schema: [{ fileName: "rdep-2023.xsd", contents: readFileSync(XSD, "latin1") }],
  });
}

describe("Anexo RDEP (G14b): el XML del esquema oficial", () => {
  it("guarda el XSD oficial byte a byte", () => {
    const hash = createHash("sha256").update(readFileSync(XSD)).digest("hex");
    expect(hash).toBe(XSD_SHA256);
  });

  it("escribe los nombres como pide el esquema (sin tildes, ñ ni signos)", () => {
    expect(normalizeName("José-María Peña O'Brien").value).toBe(
      "JOSE MARIA PENA O BRIEN"
    );
    expect(normalizeName("  Ñandú  ").value).toBe("NANDU");
    expect(normalizeName("A.").error).toBe("name_too_short");
    const long = normalizeName("x".repeat(120));
    expect(long.warning).toBe("name_truncated");
    expect(long.value).toHaveLength(100);
  });

  it("el anexo de los casos de libro valida contra el XSD oficial", async () => {
    expect(rdepErrors(BOOK)).toEqual([]);
    const xml = buildRdepXml(BOOK);
    const result = await validate(xml);
    expect(result.errors).toEqual([]);
    expect(result.valid).toBe(true);
    expect(xml).toContain("<apellidoTrab>O BRIEN</apellidoTrab>");
    expect(xml).toContain(
      "<tipoTrabajDiscap>03</tipoTrabajDiscap><porcentajeDiscap>60</porcentajeDiscap>"
    );
    expect(xml).not.toContain("<contribucion>");
    expect(xml).not.toContain("<deducEduca>");
    expect(rdepFileName(BOOK)).toBe("RDEP-2026-9900000010001.xml");
  });

  it("sin personas también valida (se presenta aunque no haya retenciones)", async () => {
    const result = await validate(buildRdepXml({ ...BOOK, employees: [] }));
    expect(result.valid).toBe(true);
  });

  it("no genera con un RUC que no termina en 001, un establecimiento o un pasaporte inválidos, un sustituto sin la cédula sustituida ni un monto negativo", () => {
    expect(rdepErrors({ ...BOOK, ruc: "9900000010002" })).toContain("ruc");
    const broken: RdepInput = {
      ...BOOK,
      employees: [
        person({ establishment: "" }),
        person({ idType: "P", id: "P".repeat(14) }),
        person({ id: "99" + "00000106", disabilityType: "03", disabilityPct: 40 }),
        person({ id: "99" + "00000107", amounts: { ...zero(), suelSal: -1 } }),
      ],
    };
    const errors = rdepErrors(broken);
    expect(errors).toContain("0:establishment");
    expect(errors).toContain("1:id");
    expect(errors).toContain("2:substituted_id");
    expect(errors).toContain("3:amount:suelSal");
  });
});
