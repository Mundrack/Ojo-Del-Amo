/**
 * Anexo RDEP (G14b, docs/21 G14): el XML del «Esquema RDEP 2023» del SRI.
 * Puro y sin dependencias: lo usan la Edge Function (Deno) y las pruebas
 * (Node), que lo validan contra el XSD oficial de `xsd/`. Los montos ya
 * vienen calculados por la base (`rdep_dataset`); aquí solo se validan y se
 * escriben en el orden que exige el esquema.
 *
 * Reglas que vienen de la ficha técnica 2024 y del ejemplo oficial:
 *   · los nombres solo con letras A-Z y espacios (sin tildes, ñ ni guiones);
 *   · tipoTrabajDiscap: 01 no aplica, 02 con discapacidad, 03 sustituto (la
 *     anotación del XSD dice otra cosa; manda la ficha, docs/25 §5.5);
 *   · siempre PRIVADO_MIXTO e IESS, y nunca el bloque viejo `contribucion`
 *     ni los campos de 2016 (`deducEduca`, `deducArtycult`).
 */

export type RdepIdType = "C" | "P" | "E";
export type RdepDisability = "01" | "02" | "03";

/** Los montos de una persona, en el orden del esquema. */
export const RDEP_AMOUNTS = [
  "suelSal",
  "sobSuelComRemu",
  "partUtil",
  "intGrabGen",
  "impRentEmpl",
  "decimTer",
  "decimCuar",
  "fondoReserva",
  "salarioDigno",
  "otrosIngRenGrav",
  "ingGravConEsteEmpl",
] as const;
export const RDEP_DEDUCTIONS = [
  "apoPerIess",
  "aporPerIessConOtrosEmpls",
  "deducVivienda",
  "deducSalud",
  "deducEducartcult",
  "deducAliement",
  "deducVestim",
  "deduccionTurismo",
  "exoDiscap",
  "exoTerEd",
] as const;
export const RDEP_SUMMARY = [
  "basImp",
  "impRentCaus",
  "rebajaGastosPersonales",
  "impuestoRentaRebajaGastosPersonales",
  "valRetAsuOtrosEmpls",
  "valImpAsuEsteEmpl",
  "valRet",
] as const;

type AmountKey =
  | (typeof RDEP_AMOUNTS)[number]
  | (typeof RDEP_DEDUCTIONS)[number]
  | (typeof RDEP_SUMMARY)[number];

/** Una persona del anexo (lo que entrega la base). */
export interface RdepEmployee {
  galapagos: boolean;
  catastrophic: boolean;
  dependents: number;
  idType: RdepIdType;
  id: string;
  lastNames: string;
  firstNames: string;
  establishment: string;
  disabilityType: RdepDisability;
  disabilityPct: number;
  disabledIdType: RdepIdType | "N";
  disabledId: string | null;
  amounts: Record<AmountKey, number>;
}

export interface RdepInput {
  ruc: string;
  year: number;
  employees: RdepEmployee[];
}

/** Lo que el esquema admite: nombres de 2 a 100 letras A-Z y espacios. */
const NAME_MAX = 100;
const NAME_MIN = 2;
const MAX_DEPENDENTS = 5;
const MAX_PCT = 100;
const MAX_MONEY = 9999999999.99;
const ID_PATTERN = /^[0-9a-zA-Z]{3,13}$/;
const RUC_PATTERN = /^[0-9]{13}$/;
const ESTAB_PATTERN = /^[0-9]{3}$/;
const FIRST_YEAR = 2004;
/** Valores fijos de un empleador privado afiliado al IESS (ficha técnica). */
const RESIDENCE_LOCAL = "01";
const COUNTRY_ECUADOR = "593";
const TREATY_NOT_APPLICABLE = "NA";
const NO_ID = "999";

/**
 * Un nombre como lo pide el esquema: sin tildes (NFD y fuera las marcas), la
 * ñ como N, en mayúsculas, y todo lo que no sea letra o espacio (guiones,
 * apóstrofos, puntos) como espacio. Más de 100 letras se corta con aviso;
 * menos de 2 es un error.
 */
export function normalizeName(raw: string): {
  value: string;
  warning?: string;
  error?: string;
} {
  const plain = raw
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .replace(/[ñÑ]/g, "N")
    .toUpperCase()
    .replace(/[^A-Z\s]/g, " ")
    .replace(/\s+/g, " ")
    .trim();
  if (plain.replace(/\s/g, "").length < NAME_MIN)
    return { value: plain, error: "name_too_short" };
  if (plain.length > NAME_MAX)
    return { value: plain.slice(0, NAME_MAX).trim(), warning: "name_truncated" };
  return { value: plain };
}

/** Los errores que impiden generar el anexo (vacío si está listo). */
export function rdepErrors(input: RdepInput): string[] {
  const errors: string[] = [];
  if (!RUC_PATTERN.test(input.ruc) || !input.ruc.endsWith("001")) errors.push("ruc");
  if (!Number.isInteger(input.year) || input.year < FIRST_YEAR) errors.push("year");
  const seen = new Set<string>();
  input.employees.forEach((e, i) => {
    const at = (code: string) => errors.push(`${i}:${code}`);
    if (!ID_PATTERN.test(e.id)) at("id");
    if (seen.has(`${e.idType}:${e.id}`)) at("duplicate");
    seen.add(`${e.idType}:${e.id}`);
    if (!ESTAB_PATTERN.test(e.establishment)) at("establishment");
    if (normalizeName(e.lastNames).error || normalizeName(e.firstNames).error) at("name");
    if (
      !Number.isInteger(e.dependents) ||
      e.dependents < 0 ||
      e.dependents > MAX_DEPENDENTS
    )
      at("dependents");
    if (
      !Number.isInteger(e.disabilityPct) ||
      e.disabilityPct < 0 ||
      e.disabilityPct > MAX_PCT
    )
      at("disability_pct");
    if (
      e.disabilityType === "03" &&
      (e.disabledIdType === "N" || !e.disabledId || !ID_PATTERN.test(e.disabledId))
    )
      at("substituted_id");
    for (const k of [...RDEP_AMOUNTS, ...RDEP_DEDUCTIONS, ...RDEP_SUMMARY]) {
      const v = e.amounts[k];
      if (typeof v !== "number" || !Number.isFinite(v) || v < 0 || v > MAX_MONEY)
        at(`amount:${k}`);
    }
  });
  return errors;
}

const money = (n: number) => Number(n).toFixed(2);
const tag = (name: string, value: string | number) => `<${name}>${value}</${name}>`;

/** El bloque `empleado` de una persona. */
function employeeXml(e: RdepEmployee): string {
  const noDisability = e.disabilityType === "01";
  return (
    "<empleado>" +
    tag("benGalpg", e.galapagos ? "SI" : "NO") +
    tag("enfcatastro", e.catastrophic ? "SI" : "NO") +
    tag("numCargRebGastPers", e.dependents) +
    tag("tipIdRet", e.idType) +
    tag("idRet", e.id) +
    tag("apellidoTrab", normalizeName(e.lastNames).value) +
    tag("nombreTrab", normalizeName(e.firstNames).value) +
    tag("estab", e.establishment) +
    tag("residenciaTrab", RESIDENCE_LOCAL) +
    tag("paisResidencia", COUNTRY_ECUADOR) +
    tag("aplicaConvenio", TREATY_NOT_APPLICABLE) +
    tag("tipoTrabajDiscap", e.disabilityType) +
    tag("porcentajeDiscap", noDisability ? 0 : e.disabilityPct) +
    tag("tipIdDiscap", e.disabilityType === "03" ? e.disabledIdType : "N") +
    tag("idDiscap", e.disabilityType === "03" && e.disabledId ? e.disabledId : NO_ID) +
    "</empleado>"
  );
}

/** Una persona completa: datos, ingresos, deducciones y resumen. */
function rowXml(e: RdepEmployee): string {
  const a = e.amounts;
  return (
    "<datRetRelDep>" +
    employeeXml(e) +
    RDEP_AMOUNTS.map((k) => tag(k, money(a[k]))).join("") +
    // Sin sistema de salario neto (TABLA C: 1).
    tag("sisSalNet", 1) +
    RDEP_DEDUCTIONS.map((k) => tag(k, money(a[k]))).join("") +
    RDEP_SUMMARY.map((k) => tag(k, money(a[k]))).join("") +
    "</datRetRelDep>"
  );
}

/** El XML del anexo (ISO-8859-1: todo lo que se escribe es ASCII). */
export function buildRdepXml(input: RdepInput): string {
  return (
    '<?xml version="1.0" encoding="ISO-8859-1" standalone="yes"?>' +
    "<rdep>" +
    tag("numRuc", input.ruc) +
    tag("anio", input.year) +
    tag("tipoEmpleador", "PRIVADO_MIXTO") +
    tag("enteSegSocial", "IESS") +
    (input.employees.length > 0
      ? `<retRelDep>${input.employees.map(rowXml).join("")}</retRelDep>`
      : "") +
    "</rdep>"
  );
}

/** El nombre del archivo que pide el SRI: RDEP del año y el RUC. */
export function rdepFileName(input: Pick<RdepInput, "ruc" | "year">): string {
  return `RDEP-${input.year}-${input.ruc}.xml`;
}
