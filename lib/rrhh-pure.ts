/**
 * RRHH (bloque 11b): tipos y opciones de la ficha del empleado (G09). Las
 * reglas (cédula, SBU proporcional, edad, cargas) las decide la base; aquí
 * solo se ordena y se muestra.
 */

export const LABOR_REGIONS = ["sierra", "amazonia", "costa", "insular"] as const;
export type LaborRegion = (typeof LABOR_REGIONS)[number];

export const CONTRACT_TYPES = [
  "indefinido",
  "eventual",
  "ocasional",
  "temporada",
  "juvenil",
] as const;
export const MARITAL_STATUSES = [
  "soltero",
  "casado",
  "divorciado",
  "viudo",
  "union_de_hecho",
] as const;
export const RELATIONSHIPS = [
  "conyuge",
  "conviviente",
  "hijo",
  "padre",
  "madre",
] as const;
export type Relationship = (typeof RELATIONSHIPS)[number];

export interface EmployeePayroll {
  base_salary: number;
  contract_type: string;
  hours_per_week: number;
  efficient_schedule: boolean;
  d13_mode: "monthly" | "accumulated";
  d14_mode: "monthly" | "accumulated";
  decimos_request_on: string | null;
  reserve_fund_mode: "monthly" | "accumulated";
  iess_affiliated_on: string | null;
  mdt_registered_on: string | null;
  trusted_position: boolean;
  service_charge: boolean;
  bank_name: string | null;
  bank_account_last4: string | null;
  /** El año de los datos del IR (gastos personales y otros empleadores). */
  ir_year: number | null;
  ir_personal_expenses: number;
  /** Lo ganado con otros empleadores este año (formulario 107). */
  ir_other_income: number;
  /** Su aporte personal al IESS con esos empleadores (se resta de lo ganado). */
  ir_other_iess: number;
  /** Lo que ya le retuvo otro empleador este año (formulario 107). */
  ir_other_withheld: number;
  /** false si otro empleador paga más: entonces retiene él. */
  ir_withholding_agent: boolean;
}

export interface EmployeeRow {
  id: string;
  first_names: string;
  last_names: string;
  id_type: "cedula" | "pasaporte";
  id_number: string;
  /** null para quien solo ve la nómina (F-156): los datos personales son de RRHH. */
  birth_date: string | null;
  origin: string | null;
  marital_status: string | null;
  gender?: "M" | "F" | null;
  branch_id: string;
  branch: string;
  labor_region: LaborRegion;
  position_id: string | null;
  position: string | null;
  hired_on: string;
  terminated_on: string | null;
  status: "active" | "terminated";
  address: string | null;
  email: string | null;
  phone: string | null;
  user_id: string | null;
  age: number;
  d14_start_month: number;
  dependents_profit_share: number;
  dependents_sri: number;
  /** Solo con permiso de nómina (la base lo manda en null si no). */
  payroll: EmployeePayroll | null;
}

export interface EmployeesOverview {
  can_pay: boolean;
  can_manage: boolean;
  /** Registrar salidas: fichas y nómina (como la base). */
  can_terminate: boolean;
  can_sensitive: boolean;
  branches: {
    id: string;
    name: string;
    labor_region: LaborRegion;
    /** Cantón de los feriados locales (G11), o null. */
    holiday_canton: string | null;
  }[];
  /** Los cantones con feriados locales cargados (G07), por región. */
  holiday_cantons: { region: LaborRegion; canton: string }[];
  /** El código sectorial del ministerio (13 dígitos; mdt-7). */
  positions: { id: string; name: string; sectoral_code?: string | null }[];
  employees: EmployeeRow[];
  requests:
    | { id: string; employee: string; kind: string; detail: string; due_on: string }[]
    | null;
}

export interface DependentInput {
  relationship: Relationship;
  birth_date: string | null;
  disability: boolean;
}

/**
 * D110: el nombre de un cantón a partir de su código (el de los feriados
 * locales, `EC-sierra-quito`): «quito» → «Quito», «santo_domingo» → «Santo
 * Domingo». El código va sin tildes; la pantalla no inventa las que falten.
 */
export function cantonLabel(code: string): string {
  return code
    .split("_")
    .filter(Boolean)
    .map((w) => w[0].toUpperCase() + w.slice(1))
    .join(" ");
}

/** Nombre para mostrar: apellidos, nombres. */
export function employeeName(e: Pick<EmployeeRow, "first_names" | "last_names">): string {
  return `${e.last_names}, ${e.first_names}`;
}

/** Un tipo de documento del expediente (G10). */
export interface DocumentType {
  id: string;
  code: string;
  name: string;
  sensitivity: "normal" | "health";
  retention: "termination_5y" | "relationship_3y" | "vacancy_90d";
  legal_basis: string;
}

/** Un documento del empleado, sin el archivo (G10). */
export interface EmployeeDocument {
  id: string;
  type: string;
  sensitivity: "normal" | "health";
  file_name: string;
  status: "uploading" | "pending_scan" | "clean" | "infected" | "deleted";
  status_note: string | null;
  uploaded_at: string;
  valid_until: string | null;
  medical_from: string | null;
  medical_to: string | null;
  medical_days: number | null;
  iess_validated: boolean | null;
  legal_hold: boolean;
  legal_hold_reason: string | null;
}

/** Lo que devuelve `employee_documents_overview`. */
export interface DocumentsOverview {
  can_release: boolean;
  types: DocumentType[];
  documents: EmployeeDocument[];
}

/** Las horas de una marcación o de un mes por categoría (G11). */
export interface HoursBreakdown {
  ordinary: number;
  night: number;
  supplementary: number;
  late_supplementary: number;
  extraordinary: number;
}

export const LEAVE_KINDS = [
  "vacaciones",
  "permiso",
  "maternidad",
  "paternidad",
  "lactancia",
  "enfermedad",
  "calamidad",
  "licencia_sin_sueldo",
] as const;

/** Lo que devuelve `employee_schedule_overview` (G11). */
export interface ScheduleOverview {
  can_manage: boolean;
  month: string;
  /** La parte de la maternidad que paga el empleador, vigente (G07). */
  maternity_employer_pct: number | null;
  /** Los primeros días de una enfermedad que paga el empleador, vigentes (G07; D65). */
  sick_employer_days: number | null;
  /** La parte de esos días que paga el empleador, vigente (G07; provisional, D65). */
  sick_employer_pct: number | null;
  /** Quién puede pagar cada tipo de novedad (el primero es la omisión, D65). */
  leave_payers: Record<string, string[]>;
  /** Días de descanso de la persona (ISO: 1 lunes … 7 domingo). */
  rest_days: number[];
  /** Avisos y lo que impide revisar la nómina del mes (G11/G12). */
  totals: HoursBreakdown & { warnings: string[]; blockers: string[] };
  entries: {
    id: string;
    clock_in: string;
    clock_out: string | null;
    source: "panel" | "manual";
    note: string | null;
    edited_at: string | null;
    /** false si cae fuera de la relación laboral (no se paga). */
    inside: boolean;
    hours: HoursBreakdown;
  }[];
  shifts: { id: string; starts_at: string; ends_at: string }[];
  leaves: {
    id: string;
    kind: string;
    starts_on: string;
    ends_on: string;
    paid_by: string;
    /** Parte que paga el empleador en una novedad mixta. */
    employer_pct: number | null;
    note: string | null;
  }[];
}

/** Lo que devuelve `my_clock_status` (G11): solo lo de la propia persona. */
export interface ClockStatus {
  enabled: boolean;
  open_since?: string | null;
  month?: HoursBreakdown & { warnings: string[] };
}

/** Un `datetime-local` (hora de Ecuador) a ISO con su zona: «2026-10-14T14:00» → «…-05:00». */
export function ecuadorLocalToIso(value: string): string {
  return `${value}:00-05:00`;
}
