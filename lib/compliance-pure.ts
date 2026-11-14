/**
 * Declaraciones y calendario de obligaciones (G14a): tipos de lo que
 * devuelven las RPC y ayudantes para mostrarlo. Las fechas, los permisos,
 * los cuatro ojos y las sumas los decide la base.
 */
import type { EntityTaxHistoryRow, EntityTaxYear, Regime } from "@/lib/branches-pure";

/** Las vistas de la pestaña (van en `?vista=`). */
export const FILINGS_VIEWS = [
  "calendario",
  "retenciones",
  "iess",
  "rdep",
  "salarios",
  "ajustes",
] as const;
export type FilingsView = (typeof FILINGS_VIEWS)[number];

/** Las declaraciones con resumen y cuatro ojos, por vista. */
export const FILING_KIND_BY_VIEW = {
  retenciones: "sri_withholding",
  iess: "iess_contributions",
  rdep: "sri_rdep",
} as const;
export type FilingKind =
  | (typeof FILING_KIND_BY_VIEW)[keyof typeof FILING_KIND_BY_VIEW]
  | "mdt_d13_registration"
  | "mdt_d14_registration"
  | "mdt_profit_sharing_registration";

export type ComplianceAuthority = "sri" | "iess" | "mdt" | "employer";
export type ObligationStatus = "pending" | "done" | "not_applicable";
export type FilingStatus = "draft" | "reviewed" | "approved" | "filed" | "closed";
export type ReceiptStatus = "uploading" | "pending_scan" | "clean" | "deleted";

/** Las regiones laborales (el décimo cuarto y el domicilio tributario). */
export const LABOR_REGIONS = ["sierra", "amazonia", "costa", "insular"] as const;
export type LaborRegion = (typeof LABOR_REGIONS)[number];

/** Las obligaciones que nacen de un evento de una persona (tienen hoja de datos). */
export const EVENT_KINDS: readonly string[] = [
  "iess_entry",
  "mdt_worker_registration",
  "iess_salary_change",
  "iess_exit",
  "mdt_finiquito",
  "liquidation_payment",
];

/** Un comprobante subido (el archivo nunca viene: solo su ficha). */
export interface ReceiptRef {
  id: string;
  status: ReceiptStatus;
  file_name: string;
  uploaded_at?: string;
  /** La base dice si se puede descartar (no lo que ya respaldó algo). */
  can_discard?: boolean;
}

/** Cómo salió la fecha: el parámetro, el dígito y el traslado. */
export interface ObligationRule {
  param?: string;
  provisional?: boolean;
  digit?: number;
  shift?: "none" | "next_business_day" | "same_month_or_back";
  shifted?: boolean;
  holidays_loaded?: boolean;
  special?: boolean;
  galapagos?: boolean;
  semiannual?: boolean;
}

/** Una obligación del calendario. */
export interface Obligation {
  id: string;
  kind: string;
  authority: ComplianceAuthority;
  receipt_required: boolean;
  has_filing: boolean;
  legal_basis: string;
  legal_entity_id: string;
  legal_name: string;
  region: LaborRegion | null;
  employee_id: string | null;
  employee_name: string | null;
  period_start: string;
  period_end: string;
  opens_on: string | null;
  nominal_due_on: string;
  due_on: string;
  rule: ObligationRule;
  status: ObligationStatus;
  done_on: string | null;
  reference: string | null;
  note: string | null;
  days_left: number;
  threshold: number | null;
  overdue: boolean;
  receipt: ReceiptRef | null;
  receipts: ReceiptRef[];
  filing: { id: string; status: FilingStatus; version: number } | null;
}

/** Un RUC con lo que cambia sus fechas. */
export interface ComplianceEntity {
  id: string;
  legal_name: string;
  ruc: string | null;
  ninth_digit: string | null;
  regime: Regime;
  keeps_books: boolean;
  special_taxpayer: boolean;
  domicile_region: LaborRegion;
  domicile_canton: string | null;
  regions: LaborRegion[];
  /** D110: las regiones de sus sucursales abiertas de hoy (`regions` trae también las de antes). */
  current_regions?: LaborRegion[];
  /** La historia del régimen (hasta qué ejercicio rigió cada cosa). */
  tax_history: EntityTaxHistoryRow[];
  /** El régimen de los últimos ejercicios, por año ("2026"). */
  tax_years: Record<string, EntityTaxYear>;
}

/** Lo que devuelve `compliance_overview`. */
export interface ComplianceOverview {
  today: string;
  can_review: boolean;
  can_approve: boolean;
  is_owner: boolean;
  thresholds: number[];
  settings: {
    start_on: string | null;
    email_reminders: boolean;
    last_reminder_at?: string | null;
    last_reminder_ok?: boolean | null;
    last_reminder_note?: string | null;
  };
  /** ¿Hay un correo configurado en Integraciones? (sin él no sale ningún aviso) */
  mail_configured: boolean;
  entities: ComplianceEntity[];
  /** D110: los cantones con feriados locales aprobados, por región. */
  holiday_cantons?: { region: string; canton: string }[];
  counts: { overdue: number; soon: number };
}

/** Lo que devuelve `compliance_calendar`. */
export interface ComplianceCalendar {
  needs_start: boolean;
  from?: string;
  to?: string;
  items: Obligation[];
  overdue: Obligation[];
}

/** Una declaración en la lista. */
export interface FilingSummary {
  id: string;
  kind: FilingKind;
  legal_entity_id: string;
  legal_name: string;
  period_start: string;
  period_end: string;
  version: number;
  status: FilingStatus;
  totals: Record<string, number>;
  blockers: number;
  warnings: number;
  filed_on: string | null;
  filed_reference: string | null;
  supersedes_id: string | null;
  /** Una versión nueva ya se presentó. */
  superseded: boolean;
  /** Hay una corrección que todavía no se presenta. */
  correction_in_progress?: boolean;
  region?: LaborRegion | null;
}

/** Lo que devuelve `compliance_filings_list`. */
export interface FilingsList {
  can_review: boolean;
  can_approve: boolean;
  filings: FilingSummary[];
}

/** Una fila por persona (cédula y montos: solo con permiso de nómina). */
export interface FilingRow {
  employee_id: string;
  id_type: string;
  id_number: string;
  last_names: string;
  first_names: string;
  [amount: string]: string | number;
}

/** Una declaración con sus filas, comprobantes y versiones. */
export interface FilingDetail {
  can_review: boolean;
  can_approve: boolean;
  filing: Omit<FilingSummary, "blockers" | "warnings" | "superseded"> & {
    legal_name: string;
    ruc: string | null;
    blockers: string[];
    warnings: string[];
    declared: Record<string, number>;
    differences: Record<string, number>;
    correction_reason: string | null;
    filed_note: string | null;
    calculated_at: string | null;
    reviewed_by: string | null;
    stale: boolean;
    reviewed_by_me: boolean;
    region: LaborRegion | null;
    /** La huella del archivo generado (G14b), si lo hay. */
    file_sha256: string | null;
    /** Desde cuándo se puede presentar (la ventana del ministerio). */
    opens_on?: string | null;
  };
  rows: FilingRow[];
  receipts: ReceiptRef[];
  versions: {
    id: string;
    version: number;
    status: FilingStatus;
    filed_on: string | null;
  }[];
}

/** La hoja de datos de un aviso (lo que devuelve `compliance_data_sheet`). */
export interface ComplianceDataSheet {
  kind: string;
  event_on: string;
  due_on: string;
  employer: { legal_name: string; ruc: string | null };
  branch: string;
  labor_region: LaborRegion;
  id_type: "cedula" | "pasaporte";
  id_number: string;
  first_names: string;
  last_names: string;
  birth_date: string;
  hired_on: string;
  terminated_on: string | null;
  position: string | null;
  sectoral_code: string | null;
  base_salary: number | null;
  contract_type: string | null;
  hours_per_week: number | null;
  termination_cause: string | null;
}

/** Las obligaciones agrupadas por el mes de su vencimiento (YYYY-MM), en orden. */
export function groupByDueMonth(items: Obligation[]): [string, Obligation[]][] {
  const groups = new Map<string, Obligation[]>();
  for (const o of items) {
    const key = o.due_on.slice(0, 7);
    groups.set(key, [...(groups.get(key) ?? []), o]);
  }
  return [...groups.entries()];
}

/** Qué tan urgente es una obligación pendiente para la pantalla. */
export function urgencyOf(o: Obligation): "overdue" | "soon" | null {
  if (o.status !== "pending") return null;
  if (o.overdue) return "overdue";
  return o.threshold === null ? null : "soon";
}

/** true si la fecha todavía puede cambiar (valor provisional o feriados sin cargar). */
export function provisionalDate(rule: ObligationRule): boolean {
  return rule.provisional === true || rule.holidays_loaded === false;
}

/** El régimen de un RUC en un ejercicio (el de su ficha si no viene en la lista). */
export function regimeIn(e: ComplianceEntity, year: number): Regime {
  return e.tax_years[String(year)]?.regime ?? e.regime;
}

/**
 * true si el RUC tiene un tramo guardado que termina en `year`: lo único que
 * «Quitar el tramo» puede borrar (`save_entity_tax_history` responde «No hay
 * un tramo hasta ese ejercicio» si no). Sin tramo, el botón no se ofrece.
 */
export function hasTaxHistoryUntil(e: ComplianceEntity, year: number): boolean {
  return e.tax_history.some((h) => h.until_year === year);
}

/** El semestre o el mes de una declaración, para pedirla (YYYY-MM-01). */
export function periodStartOf(month: string): string {
  return `${month}-01`;
}
