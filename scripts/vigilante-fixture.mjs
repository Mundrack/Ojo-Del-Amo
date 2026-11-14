// Genera los PDF sintéticos de las pruebas del vigilante (G08) en
// tests/fixtures/vigilante/: un Registro Oficial de prueba (sumario, el
// acuerdo del SBU 2099 en la página 2 y dos señuelos en la página 3: una
// multa y una tasa en SBU «para el año 2099»), la tabla
// de tasas del IESS y el boletín del IPC de noviembre de 2098. Sin nombres
// ni cédulas reales. Fechas fijas para que los bytes no cambien.
// Uso: node scripts/vigilante-fixture.mjs
import { writeFile } from "node:fs/promises";
import path from "node:path";
import { PDFDocument, StandardFonts } from "pdf-lib";

const DIR = path.join("tests", "fixtures", "vigilante");
const FIXED_DATE = new Date("2098-12-18T00:00:00Z");
const PAGE = [595, 842];
const MARGIN = 50;
const SIZE = 11;
const LINE = 16;

/** Un PDF con una página por texto (líneas separadas por \n). */
async function makePdf(file, pages) {
  const doc = await PDFDocument.create();
  doc.setCreationDate(FIXED_DATE);
  doc.setModificationDate(FIXED_DATE);
  doc.setProducer("vigilante-fixture");
  doc.setCreator("vigilante-fixture");
  const font = await doc.embedFont(StandardFonts.Helvetica);
  for (const text of pages) {
    const page = doc.addPage(PAGE);
    text.split("\n").forEach((line, i) => {
      page.drawText(line, {
        x: MARGIN,
        y: PAGE[1] - MARGIN - i * LINE,
        size: SIZE,
        font,
      });
    });
  }
  const bytes = await doc.save({ useObjectStreams: false });
  await writeFile(path.join(DIR, file), bytes);
  process.stdout.write(`${file}: ${bytes.length} bytes\n`);
}

await makePdf("registro-oficial-prueba.pdf", [
  [
    "REGISTRO OFICIAL - EDICIÓN DE PRUEBA (SINTÉTICA)",
    "SUMARIO",
    "FUNCIÓN EJECUTIVA",
    "MINISTERIO DE TRABAJO Y DESARROLLO HUMANO:",
    "MTDH-2099-001 Acuerdo de prueba ........................ 2",
    "GOBIERNO AUTÓNOMO DESCENTRALIZADO DE PRUEBA:",
    "Ordenanza de prueba ..................................... 3",
  ].join("\n"),
  [
    "ACUERDO MINISTERIAL Nro. MTDH-2099-001",
    "EL MINISTRO DE TRABAJO Y DESARROLLO HUMANO (PRUEBA)",
    "Considerando: que es un documento sintético para las pruebas del vigilante;",
    "Acuerda:",
    "Art. 1.- Fijar a partir del 1 de enero de 2099 el Salario Básico Unificado",
    "para el trabajador en general en US$ 999,00 mensuales.",
    "Art. 2.- Este acuerdo rige desde su publicación.",
  ].join("\n"),
  [
    "ORDENANZA DE PRUEBA",
    "Art. 10.- Quien incumpla esta ordenanza pagará una multa de diez salarios",
    "básicos unificados, sin perjuicio de otras sanciones.",
    "Art. 11.- Se establece para el año 2099 la tasa mensual equivalente al 2%",
    "del salario básico unificado vigente.",
  ].join("\n"),
]);

await makePdf("iess-tasas-prueba.pdf", [
  "INSTITUTO ECUATORIANO DE SEGURIDAD SOCIAL (PRUEBA)\nTasas de aportación: 9,45 % personal y 11,15 % patronal.",
]);

await makePdf("inec-boletin-nov.pdf", [
  "BOLETÍN TÉCNICO DEL IPC (PRUEBA)\nLa inflación anual en noviembre de 2098 fue de 1,05%.",
]);
