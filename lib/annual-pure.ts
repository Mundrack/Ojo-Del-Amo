import type { PayrollPendingNotice } from "@/lib/payroll-pure";

/**
 * Anual y salidas (G13): tipos de lo que devuelven las RPC de salidas,
 * vacaciones y utilidades, y ayudantes para mostrarlo. Todo el cálculo
 * (días de servicio, décimos, vacaciones, indemnizaciones, utilidades,
 * salario digno) lo hace la base.
 */

/** Causas de salida, en el orden en que se muestran (no se amplían desde el panel). */
export const TERMINATION_CAUSES = [
  "resignation",
  "mutual_agreement",
  "unjustified_dismissal",
  "ineffective_dismissal",
  "disability_dismissal",
  "other",
] as const;
export type TerminationCause = (typeof TERMINATION_CAUSES)[number];

/** Causas que piden una nota (la referencia de la sentencia en un despido ineficaz). */
export const CAUSES_WITH_NOTE: readonly TerminationCause[] = [
  "ineffective_dismissal",
  "other",
];

/** Los estados de una salida (cancelada solo desde borrador o revisada). */
export type TerminationStatus = "draft" | "reviewed" | "approved" | "paid" | "cancelled";

/** Las vistas de la pestaña (van en `?vista=`). */
export const ANNUAL_VIEWS = ["salidas", "vacaciones", "utilidades"] as const;
export type AnnualView = (typeof ANNUAL_VIEWS)[number];

/** Una fila de `terminations_overview`. */
export interface TerminationSummary {
  id: string;
  employee_id: string;
  first_names: string;
  last_names: string;
  terminated_on: string;
  cause: TerminationCause;
  status: TerminationStatus;
  net: number;
  finiquito_due_on: string;
  has_signed_document: boolean;
}

/** Lo que devuelve `terminations_overview`. */
export interface TerminationsOverview {
  can_review: boolean;
  can_approve: boolean;
  can_manage: boolean;
  terminations: TerminationSummary[];
  employees: { id: string; first_names: string; last_names: string; hired_on: string }[];
}

/** Un rubro de la liquidación (calculado o a mano). */
export interface TerminationLine {
  id?: string;
  concept: string;
  side: "income" | "deduction";
  source?: "calc" | "manual";
  quantity: number | null;
  base: number | null;
  amount: number;
  formula: string;
  meta?: Record<string, unknown>;
  note?: string | null;
}

/** El tiempo de servicio que calcula la base (comercial, 360 días al año). */
export interface ServiceTime {
  days_360: number;
  years: number;
  years_decimal: number;
  from: string;
  to: string;
}

/** Una salida con su liquidación. */
export interface Termination {
  id: string;
  employee_id: string;
  terminated_on: string;
  notice_on: string | null;
  cause: TerminationCause;
  cause_note: string | null;
  options: Record<string, unknown>;
  status: TerminationStatus;
  snapshot: Record<string, string | number | null>;
  service: ServiceTime;
  reference_remuneration: number | null;
  reference_source: "slip" | "record" | "override" | null;
  best_remuneration: number | null;
  income_total: number;
  deduction_total: number;
  net: number;
  params: Record<string, { value: unknown; provisional: boolean } | null>;
  notes: string[];
  warnings: string[];
  calculated_at: string | null;
  paid_on: string | null;
  payment_reference: string | null;
  cancel_reason: string | null;
}

/** Lo que devuelve `termination_detail`. */
export interface TerminationDetail {
  /** Cambios legales de la fecha de salida sin confirmar (sin ellos no se aprueba). */
  pending_notices: PayrollPendingNotice[];
  can_review: boolean;
  can_approve: boolean;
  can_manage: boolean;
  reviewed_by_me: boolean;
  /** Cambiaron datos o valores legales después de calcular: hay que recalcular. */
  stale: boolean;
  termination: Termination;
  param_labels: Record<string, string>;
  lines: TerminationLine[];
  last_payroll: {
    run_id: string;
    period: string;
    status: string;
    slip_id: string | null;
    net: number | null;
  } | null;
  documents: {
    id: string;
    type: string;
    file_name: string;
    status: string;
    uploaded_at: string;
  }[];
  account: { linked: boolean; status: string | null; can_terminate: boolean } | null;
  /** El plazo del acta en el SUT y el del pago de utilidades (de la base). */
  finiquito_due_on: string;
  profit_sharing_due: string;
}

/** Lo que devuelve `simulate_termination` (sin guardar nada). */
export interface TerminationSimulation {
  service: ServiceTime;
  reference_remuneration: number;
  reference_source: string;
  best_remuneration: number;
  lines: TerminationLine[];
  income_total: number;
  deduction_total: number;
  net: number;
  notes: string[];
  warnings: string[];
}

/** Un año de servicio en el saldo de vacaciones. */
export interface VacationYear {
  year: number;
  from: string;
  to: string;
  complete: boolean;
  settled: boolean;
  entitled: number;
  accrued: number;
  taken: number;
  unused: number;
  minor: boolean;
  /** Solo con permiso de nómina. */
  earnings?: number;
  value?: number;
}

/** El saldo de vacaciones de una persona. */
export interface VacationBalance {
  /** El saldo no se pudo calcular: RRHH debe completarlo (no son 0 días). */
  unavailable?: boolean;
  years: VacationYear[];
  settled_until?: string | null;
  available_days: number | null;
  accrued_current: number | null;
  value_complete?: number;
  value_current?: number;
  warnings: string[];
}

/** Lo que devuelve `vacation_balances_overview`. */
export interface VacationBalancesOverview {
  on: string;
  can_pay: boolean;
  can_manage: boolean;
  balances: {
    employee_id: string;
    first_names: string;
    last_names: string;
    hired_on: string;
    balance: VacationBalance;
  }[];
}

/** Una corrida de utilidades en la lista. */
export interface ProfitSharingSummary {
  id: string;
  legal_entity_id: string;
  legal_name: string;
  fiscal_year: number;
  status: "draft" | "reviewed" | "approved" | "paid";
  profit_base: number;
  participation_total: number;
  dignified_total: number;
}

/** Lo que devuelve `profit_sharing_runs_overview`. */
export interface ProfitSharingOverview {
  can_review: boolean;
  can_approve: boolean;
  legal_entities: { id: string; legal_name: string; keeps_books: boolean }[];
  runs: ProfitSharingSummary[];
}

/** Una persona en la corrida de utilidades. */
export interface ProfitSharingLine {
  id: string;
  employee_id: string;
  snapshot: Record<string, string | number | null>;
  days_worked: number;
  days_effective: number;
  dependents: number;
  share_days: number;
  share_dependents: number;
  share_total: number;
  sd_target: number;
  sd_income: number;
  sd_compensation: number;
  net_to_pay: number;
}

/** Lo que devuelve `profit_sharing_run_detail`. */
export interface ProfitSharingDetail {
  /** Cambios legales del ejercicio sin confirmar (sin ellos no se aprueba). */
  pending_notices: PayrollPendingNotice[];
  can_review: boolean;
  can_approve: boolean;
  reviewed_by_me: boolean;
  /** Cambiaron datos o valores legales después de calcular: hay que recalcular. */
  stale: boolean;
  legal_name: string;
  run: {
    id: string;
    fiscal_year: number;
    status: ProfitSharingSummary["status"];
    profit_base: number;
    profit_source_note: string;
    keeps_books: boolean;
    participation_total: number;
    pool_days: number;
    pool_dependents: number;
    dignified_wage: number | null;
    dignified_cap: number | null;
    dignified_total: number;
    params: Record<string, { value: unknown; provisional: boolean } | null>;
    notes: string[];
    warnings: string[];
    calculated_at: string | null;
  };
  param_labels: Record<string, string>;
  lines: ProfitSharingLine[];
}

/** Los rubros de una liquidación agrupados como los muestra el acta. */
export const LINE_GROUPS = {
  proportional: ["d13_proportional", "d13_previous", "d14_proportional", "d14_previous"],
  vacations: ["vacation_unused", "vacation_proportional", "vacation_art74_surcharge"],
  indemnities: [
    "desahucio",
    "dismissal_indemnity",
    "ineffective_dismissal_indemnity",
    "disability_indemnity",
  ],
} as const;

/** En qué grupo va un rubro (los manuales, aparte). */
export function lineGroup(
  line: Pick<TerminationLine, "concept" | "source">
): keyof typeof LINE_GROUPS | "manual" {
  if (line.source === "manual") return "manual";
  for (const [group, concepts] of Object.entries(LINE_GROUPS)) {
    if ((concepts as readonly string[]).includes(line.concept)) {
      return group as keyof typeof LINE_GROUPS;
    }
  }
  return "manual";
}
