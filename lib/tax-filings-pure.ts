/**
 * Lo anual de las declaraciones (G14b): el anexo RDEP y el formulario 107,
 * Salarios en Línea y los datos del IR de cada año. Tipos de lo que
 * devuelven las RPC y ayudantes para mostrarlo; los montos los decide la
 * base y el archivo lo arma la Edge Function `compliance-files`.
 */
import type { FilingKind, FilingRow, FilingStatus } from "@/lib/compliance-pure";

/** Las claves de los datos del IR de un año (employee_tax_years). */
export const TAX_YEAR_KEYS = [
  "gp_housing",
  "gp_health",
  "gp_education",
  "gp_food",
  "gp_clothing",
  "gp_tourism",
  "opening_gross",
  "opening_other_taxable",
  "opening_iess",
  "opening_d13",
  "opening_d14",
  "opening_reserve",
  "opening_withheld",
  "other_income",
  "other_iess",
  "other_withheld",
] as const;
export type TaxYearKey = (typeof TAX_YEAR_KEYS)[number];

/** El encabezado del CSV de ejemplo del portal, por registro. */
export interface MdtTemplate {
  kind: string;
  header_line: string;
  file_name: string | null;
  uploaded_at: string;
}

/** Un formulario 107 (la fila congelada del anexo aprobado). */
export interface TaxCertificate {
  ruc: string;
  legal_name: string;
  year: number;
  filing_id: string;
  filing_status: FilingStatus;
  version: number;
  row: RdepRow;
}
/** Los registros del ministerio (van en `?registro=` de la vista «salarios»). */
export const MDT_REGISTRATIONS = {
  d13: "mdt_d13_registration",
  d14: "mdt_d14_registration",
  utilidades: "mdt_profit_sharing_registration",
} as const;
export type MdtRegistration = keyof typeof MDT_REGISTRATIONS;

/** El registro de Salarios en Línea de una declaración (null si no es uno). */
export function registrationOf(kind: string): MdtRegistration | null {
  return (
    (Object.keys(MDT_REGISTRATIONS) as MdtRegistration[]).find(
      (r) => MDT_REGISTRATIONS[r] === kind
    ) ?? null
  );
}

/**
 * El enlace a la vista de una declaración. En Salarios en Línea lleva el
 * registro: sin él la página abre el décimo tercero (revisión de G14b, mdt-9).
 */
export function filingHref(
  view: string,
  year: number | string,
  kind: string,
  id?: string | null
): string {
  const registration = registrationOf(kind);
  return (
    `/admin/rrhh/declaraciones?vista=${view}&anio=${year}` +
    (registration ? `&registro=${registration}` : "") +
    (id ? `&declaracion=${id}` : "")
  );
}

/** Los estados del anexo de los que sale el 107 (aprobado o presentado). */
export const CERTIFICATE_STATUSES: readonly string[] = ["approved", "filed", "closed"];

/** Las declaraciones anuales: se piden por año (el D14, además por región) y tienen archivo. */
export const ANNUAL_FILING_KINDS: readonly string[] = [
  "sri_rdep",
  ...Object.values(MDT_REGISTRATIONS),
];

/** Lo que devuelve la Edge Function al generar el archivo. */
export interface GeneratedFileReply {
  ok: boolean;
  name?: string;
  mime?: string;
  sha256?: string;
  base64?: string;
  error?: string;
  message?: string;
  details?: string[];
}

/** Las casillas del anexo, en el orden del esquema (para el 107 y la tabla). */
export const RDEP_LINES = [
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
  "basImp",
  "impRentCaus",
  "rebajaGastosPersonales",
  "impuestoRentaRebajaGastosPersonales",
  "valRetAsuOtrosEmpls",
  "valImpAsuEsteEmpl",
  "valRet",
] as const;

/** Una fila del anexo como la guarda la base (la misma del XML). */
export interface RdepRow {
  employee_id?: string;
  idType: "C" | "P" | "E";
  id: string;
  lastNames: string;
  firstNames: string;
  establishment: string;
  disabilityType: "01" | "02" | "03";
  amounts: Record<(typeof RDEP_LINES)[number], number>;
}

/** Una fila de Salarios en Línea como la guarda la base. */
export interface MdtDatasetRow {
  employee_id?: string;
  idType: "C" | "P";
  id: string;
  firstNames: string;
  lastNames: string;
  gender: string | null;
  sectoralCode: string | null;
  paymentType: string;
  weeklyHours: number;
  /** Sin el permiso de datos sensibles no llega (seg-1). */
  disability?: boolean;
  monthly: boolean;
  days: number;
  amount: number;
  dependents: number;
}

/** Una marca del CSV en la tabla: sí, no o reservada (dato sensible). */
const flag = (v: boolean | undefined) => (v === undefined ? "hidden" : v ? "yes" : "no");

/**
 * Las filas de cualquier declaración en la forma de la tabla del panel
 * (la del 103 y el IESS): identificación, nombres y montos planos.
 */
export function flattenFilingRows(kind: string, rows: unknown[]): FilingRow[] {
  if (kind === "sri_rdep")
    return (rows as RdepRow[]).map((r) => ({
      employee_id: r.employee_id ?? r.id,
      id_type: r.idType === "P" ? "pasaporte" : "cedula",
      id_number: r.id,
      last_names: r.lastNames,
      first_names: r.firstNames,
      ...r.amounts,
    }));
  if (kind.startsWith("mdt_"))
    return (rows as MdtDatasetRow[]).map((r) => ({
      employee_id: r.employee_id ?? r.id,
      id_type: r.idType === "P" ? "pasaporte" : "cedula",
      id_number: r.id,
      last_names: r.lastNames,
      first_names: r.firstNames,
      // Todas las columnas que van al CSV (mdt-5).
      gender: r.gender ?? "",
      sectoral_code: r.sectoralCode ?? "",
      payment_type: r.paymentType,
      weekly_hours: r.weeklyHours,
      monthly: flag(r.monthly),
      disability: flag(r.disability),
      days: r.days,
      amount: r.amount,
      dependents: r.dependents,
    }));
  return rows as FilingRow[];
}

/** El archivo generado, listo para descargar en el navegador. */
export function decodeBase64(base64: string): Uint8Array<ArrayBuffer> {
  const binary = atob(base64);
  const bytes = new Uint8Array(new ArrayBuffer(binary.length));
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes;
}

/** Las columnas de cada fila por persona, en orden. */
export const FILING_AMOUNTS: Record<FilingKind, readonly string[]> = {
  sri_withholding: ["gross", "iess_personal", "taxable", "income_tax"],
  iess_contributions: [
    "gross",
    "iess_personal",
    "iess_employer",
    "iece",
    "secap",
    "contributions",
    "reserve_fund_iess",
    "extra_pay",
    "unpaid_days",
  ],
  sri_rdep: [
    "ingGravConEsteEmpl",
    "apoPerIess",
    "basImp",
    "impuestoRentaRebajaGastosPersonales",
    "valRet",
  ],
  mdt_d13_registration: ["days", "weekly_hours", "amount"],
  mdt_d14_registration: ["days", "weekly_hours", "amount"],
  mdt_profit_sharing_registration: ["days", "weekly_hours", "dependents", "amount"],
};

/** Las columnas de texto de cada fila (las del CSV de Salarios en Línea). */
const MDT_TEXT_COLUMNS = [
  "gender",
  "sectoral_code",
  "payment_type",
  "monthly",
  "disability",
];
export const FILING_TEXT_COLUMNS: Partial<Record<FilingKind, readonly string[]>> = {
  mdt_d13_registration: MDT_TEXT_COLUMNS,
  mdt_d14_registration: MDT_TEXT_COLUMNS,
  mdt_profit_sharing_registration: MDT_TEXT_COLUMNS,
};
/** Las columnas de texto que son una marca (sí, no o reservada). */
export const FLAG_COLUMNS: readonly string[] = ["monthly", "disability"];

/** Las sumas de cada declaración (las del 103 y el IESS son sus columnas de dinero). */
export const FILING_TOTALS: Record<FilingKind, readonly string[]> = {
  ...FILING_AMOUNTS,
  iess_contributions: FILING_AMOUNTS.iess_contributions.filter(
    (k) => k !== "extra_pay" && k !== "unpaid_days"
  ),
  sri_rdep: ["income", "tax", "withheld"],
  mdt_d13_registration: ["amount"],
  mdt_d14_registration: ["amount"],
  mdt_profit_sharing_registration: ["amount"],
};

/** Las columnas que son cantidades (días, cargas), no dinero. */
export const COUNT_COLUMNS: readonly string[] = [
  "days",
  "dependents",
  "unpaid_days",
  "weekly_hours",
];
