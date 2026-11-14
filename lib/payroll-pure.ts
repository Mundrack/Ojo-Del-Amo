import { formatMonthKey } from "@/lib/format-dates";
import type { EmployeeRow } from "@/lib/rrhh-pure";

/**
 * Nómina mensual (G12): tipos de lo que devuelven las RPC y ayudantes para
 * mostrarlo. Todo el cálculo (días, horas, décimos, IR, bloqueos) lo hace la
 * base; aquí solo se ordena y se muestra.
 */

/** Estados de una nómina: RRHH revisa, contabilidad aprueba y cierra. */
export const PAYROLL_STATUSES = ["draft", "reviewed", "approved", "closed"] as const;
export type PayrollStatus = (typeof PAYROLL_STATUSES)[number];

/** Ajustes de una nómina en borrador. */
export const PAYROLL_ADJUSTMENT_KINDS = [
  "bonus",
  "advance",
  "discount",
  "fine",
  "shortfall",
  "decimos_prior",
] as const;

/** Un RUC con la fecha de su reglamento interno (sin ella no hay multas). */
export interface PayrollLegalEntity {
  id: string;
  legal_name: string;
  internal_regulation_approved_on: string | null;
}

/** Una fila de `payroll_runs_overview`. */
export interface PayrollRunSummary {
  id: string;
  period: string;
  status: PayrollStatus;
  calculated_at: string | null;
  employees: number;
  net: number;
  cost: number;
}

/** Lo que devuelve `payroll_runs_overview`. */
export interface PayrollRunsOverview {
  can_review: boolean;
  can_approve: boolean;
  can_manage: boolean;
  legal_entities: PayrollLegalEntity[];
  runs: PayrollRunSummary[];
}

/** Un rubro del rol, con la fórmula con la que salió. */
export interface PayrollLine {
  concept: string;
  side: "income" | "deduction" | "employer";
  quantity: number | null;
  amount: number;
  formula: string;
}

/** El rol de una persona (con la copia de sus datos al calcular). */
export interface PayrollSlip {
  id: string;
  run_id: string;
  employee_id: string;
  snapshot: {
    first_names: string;
    last_names: string;
    id_type: string;
    id_number: string;
    hired_on: string;
    terminated_on: string | null;
    base_salary: number;
    hours_per_week: number;
    contract_type: string;
    /** El ámbito laboral de la sucursal del mes («EC-sierra»…). */
    labor_scope: string;
    position: string | null;
    branch: string | null;
    employer: string | null;
    ruc: string | null;
    /** El RUC que pagó el rol (las declaraciones lo leen de aquí). */
    legal_entity_id: string | null;
  };
  paid_days: number;
  gross: number;
  /** Base del impuesto a la renta del mes (lo ganado menos el aporte personal). */
  taxable: number;
  income_tax: number;
  income_total: number;
  deduction_total: number;
  net: number;
  employer_cost: number;
  warnings: string[];
  blockers: string[];
  lines: PayrollLine[];
}

/** Un valor legal que el vigilante (G08) avisa que falta para la nómina. */
export interface PayrollLegalAlert {
  severity: "critical" | "high";
  title: string;
  applies_from: string | null;
}

/** Un aviso de parámetro legal del mes que falta confirmar (G07). */
export interface PayrollPendingNotice {
  id: string;
  key: string;
  label: string;
  value: unknown;
  applies_from: string;
  hr_confirmed: boolean;
  accounting_confirmed: boolean;
}

/** Lo que devuelve `payroll_run_detail`. */
export interface PayrollRunDetail {
  can_review: boolean;
  can_approve: boolean;
  can_manage: boolean;
  reviewed_by_me: boolean;
  /** Cambiaron datos o valores legales del mes después de calcular. */
  stale: boolean;
  /** Personas de la nómina con sueldo menor al mínimo de su jornada. */
  below_minimum: number;
  pending_notices: PayrollPendingNotice[];
  /** Nombre de cada parámetro legal usado (de la base, en español). */
  param_labels: Record<string, string>;
  run: {
    id: string;
    period: string;
    status: PayrollStatus;
    /** La versión de cada parámetro; null si no había (un cantón sin feriados locales). */
    params: Record<
      string,
      { value: unknown; provisional: boolean; applies_from: string } | null
    >;
    warnings: string[];
    blockers: string[];
    calculated_at: string | null;
    reviewed_at: string | null;
    approved_at: string | null;
    closed_at: string | null;
  };
  slips: PayrollSlip[];
  /** Con el nombre: puede ser de alguien que ya no entra en la nómina. */
  adjustments: {
    id: string;
    employee_id: string;
    first_names: string;
    last_names: string;
    kind: string;
    amount: number;
    note: string;
  }[];
  employees: Pick<EmployeeRow, "id" | "first_names" | "last_names">[];
}

/**
 * El gasto del mes de los décimos y de los fondos de reserva de un rol
 * (`payroll_slip_month_costs`, D54 y D68): lo escribe G12 en el rol (en el
 * rol, provisionado o, el mes en que se paga un acumulado, lo pagado menos
 * lo provisionado) y es la cifra que suma el costo del empleador y lleva el
 * asiento.
 */
export interface MonthCosts {
  d13: number;
  d14: number;
  /** Los del rol más los depositados en el IESS. */
  reserve_fund: number;
  /** Lo gozado que salió de la provisión de vacaciones (D68): no es gasto del mes. */
  vacation_taken: number;
}

/** Lo que devuelve `payroll_run_export` (D54): el rol general para el contador. */
export interface PayrollRunExport {
  run: {
    id: string;
    period: string;
    status: PayrollStatus;
    calculated_at: string | null;
  };
  generated_at: string;
  /** Por apellido, como `payroll_run_detail`. */
  slips: (PayrollSlip & { month_costs: MonthCosts })[];
}

/** Lo que devuelve `payslip_detail`: un rol para imprimir. */
export interface PayslipDetail {
  period: string;
  status: PayrollStatus;
  slip: PayrollSlip;
}

/** Un rol en «Mis roles de pago». */
export interface MyPayslip {
  id: string;
  period: string;
  net: number;
}

/**
 * «2026-10-01» → «octubre de 2026»: el mes largo de `formatMonthKey` (D109,
 * un solo formateador de meses). Antes armaba el suyo con mayúscula inicial,
 * y dentro de una frase quedaba «Nómina de Octubre de 2026».
 */
export function formatPeriod(period: string, locale: string): string {
  return formatMonthKey(period, locale, "long");
}

/**
 * Las claves de los parámetros provisionales con los que se calculó algo
 * (nómina, liquidación, utilidades): sin el ámbito («d14…@EC-sierra») y
 * sin repetir.
 */
export function provisionalKeys(
  params: Record<string, { provisional: boolean } | null>
): string[] {
  return [
    ...new Set(
      Object.entries(params)
        .filter(([, v]) => v?.provisional)
        .map(([k]) => k.split("@")[0])
    ),
  ];
}

/** El último día del mes de una nómina («2026-02-01» → «2026-02-28»). */
export function periodEnd(period: string): string {
  const [year, month] = period.slice(0, 7).split("-").map(Number);
  return new Date(Date.UTC(year, month, 0)).toISOString().slice(0, 10);
}
