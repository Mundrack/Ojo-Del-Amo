import { csvAmount } from "@/lib/accounting-reports-pure";
import { toCsv } from "@/lib/marketing-pure";
import type { MonthCosts, PayrollSlip } from "@/lib/payroll-pure";

/**
 * El rol general para el contador (D54; F-298, N8): una fila por persona y
 * una columna por rubro, como la hoja «ROL GRAL.» de su Excel (las 55
 * columnas de `docs/dueno/informes/revision-2026-10-29/excel-del-contador.md`
 * §10.3: las 52 de D54 y, desde D68, la liquidación de cada décimo y las
 * vacaciones gozadas), con una fila de total por RUC si la nómina tiene más
 * de uno y la del total. Cada cifra viene de la base (`payroll_run_export`),
 * también el gasto del mes de los décimos (`month_costs`, la regla del
 * asiento): aquí solo se ordena, se suma por columna y se escribe. «;», coma decimal
 * (`csvAmount`) y las celdas de texto a salvo de fórmulas (`toCsv` con
 * `csvSafeText`, S17). Puro: lo prueba `tests/unit/rol-general-csv.test.ts`.
 */

/** El motivo para descargarlo: de 5 a 200 caracteres, como lo valida `payroll_run_export`. */
export const PAYROLL_CSV_REASON_MIN = 5;
export const PAYROLL_CSV_REASON_MAX = 200;

/** Las 55 columnas, en el orden del archivo. */
export const PAYROLL_CSV_COLUMNS = [
  "ruc",
  "branch",
  "status",
  "last_names",
  "first_names",
  "id_type",
  "id_number",
  "position",
  "hired_on",
  "terminated_on",
  "contract_type",
  "hours_per_week",
  "base_salary",
  "paid_days",
  "salary",
  "temporary_surcharge",
  "supplementary_hours",
  "supplementary",
  "late_supplementary_hours",
  "late_supplementary",
  "extraordinary_hours",
  "extraordinary",
  "night_hours",
  "night_surcharge",
  "bonus",
  "gross",
  "d13_monthly",
  "d13_accumulated",
  "d14_monthly",
  "d14_accumulated",
  "reserve_fund_monthly",
  "decimos_prior",
  "income_total",
  "iess_personal",
  "taxable",
  "income_tax",
  "advance",
  "discount",
  "fine",
  "shortfall",
  "deduction_total",
  "net",
  "iess_employer",
  "iece",
  "secap",
  "d13_provision",
  "d13_settlement",
  "d14_provision",
  "d14_settlement",
  "reserve_fund_iess",
  "vacation_provision",
  "vacation_taken",
  "d13_month_cost",
  "d14_month_cost",
  "employer_cost",
] as const;
export type PayrollCsvColumn = (typeof PAYROLL_CSV_COLUMNS)[number];

/** Un rol como lo trae `payroll_run_export`. */
export type PayrollCsvSlip = PayrollSlip & { month_costs: MonthCosts };

/** Los textos del archivo, en el idioma de quien lo descarga. */
export interface PayrollCsvLabels {
  /** El encabezado de cada columna. */
  columns: Record<PayrollCsvColumn, string>;
  /** El estado de la nómina («Revisada por RRHH»…), en cada fila. */
  status: string;
  /** El contrato y el tipo de identificación por su código; si falta, va el código. */
  contract: Record<string, string>;
  idType: Record<string, string>;
  /** El rótulo de la fila del total y el de la de cada RUC. */
  total: string;
  totalByRuc: string;
}

/**
 * Cómo sale cada columna: un texto; un dato de la ficha (no se suma en los
 * totales); o un monto o unas horas del mes (se suman).
 */
type Column =
  | { kind: "text"; get: (s: PayrollCsvSlip, l: PayrollCsvLabels) => string | null }
  | { kind: "info" | "sum"; get: (s: PayrollCsvSlip) => number };

/** Los montos se suman en centavos: dos decimales exactos. */
const CENTS = 100;

const toCents = (n: number) => Math.round(Number(n) * CENTS);

/** Lo que suma un campo de los rubros de un concepto (0 si no está). */
function fromLines(s: PayrollCsvSlip, concept: string, field: "amount" | "quantity") {
  const cents = s.lines
    .filter((l) => l.concept === concept)
    .reduce((acc, l) => acc + toCents(l[field] ?? 0), 0);
  return cents / CENTS;
}

const text = (get: (s: PayrollCsvSlip) => string | null): Column => ({
  kind: "text",
  get,
});
const info = (get: (s: PayrollCsvSlip) => number): Column => ({ kind: "info", get });
const sum = (get: (s: PayrollCsvSlip) => number): Column => ({ kind: "sum", get });
const amount = (concept: string) => sum((s) => fromLines(s, concept, "amount"));
const hours = (concept: string) => sum((s) => fromLines(s, concept, "quantity"));

const SPEC: Record<PayrollCsvColumn, Column> = {
  ruc: text((s) => s.snapshot.ruc),
  branch: text((s) => s.snapshot.branch),
  status: { kind: "text", get: (_s, l) => l.status },
  last_names: text((s) => s.snapshot.last_names),
  first_names: text((s) => s.snapshot.first_names),
  id_type: {
    kind: "text",
    get: (s, l) => l.idType[s.snapshot.id_type] ?? s.snapshot.id_type,
  },
  id_number: text((s) => s.snapshot.id_number),
  position: text((s) => s.snapshot.position),
  hired_on: text((s) => s.snapshot.hired_on),
  terminated_on: text((s) => s.snapshot.terminated_on),
  contract_type: {
    kind: "text",
    get: (s, l) => l.contract[s.snapshot.contract_type] ?? s.snapshot.contract_type,
  },
  hours_per_week: info((s) => s.snapshot.hours_per_week),
  base_salary: info((s) => s.snapshot.base_salary),
  paid_days: info((s) => s.paid_days),
  salary: amount("salary"),
  temporary_surcharge: amount("temporary_surcharge"),
  supplementary_hours: hours("supplementary"),
  supplementary: amount("supplementary"),
  late_supplementary_hours: hours("late_supplementary"),
  late_supplementary: amount("late_supplementary"),
  extraordinary_hours: hours("extraordinary"),
  extraordinary: amount("extraordinary"),
  night_hours: hours("night_surcharge"),
  night_surcharge: amount("night_surcharge"),
  bonus: amount("bonus"),
  gross: sum((s) => s.gross),
  d13_monthly: amount("d13_monthly"),
  d13_accumulated: amount("d13_accumulated"),
  d14_monthly: amount("d14_monthly"),
  d14_accumulated: amount("d14_accumulated"),
  reserve_fund_monthly: amount("reserve_fund_monthly"),
  decimos_prior: amount("decimos_prior"),
  income_total: sum((s) => s.income_total),
  iess_personal: amount("iess_personal"),
  taxable: sum((s) => s.taxable),
  income_tax: sum((s) => s.income_tax),
  advance: amount("advance"),
  discount: amount("discount"),
  fine: amount("fine"),
  shortfall: amount("shortfall"),
  deduction_total: sum((s) => s.deduction_total),
  net: sum((s) => s.net),
  iess_employer: amount("iess_employer"),
  iece: amount("iece"),
  secap: amount("secap"),
  d13_provision: amount("d13_provision"),
  d13_settlement: amount("d13_settlement"),
  d14_provision: amount("d14_provision"),
  d14_settlement: amount("d14_settlement"),
  reserve_fund_iess: amount("reserve_fund_iess"),
  vacation_provision: amount("vacation_provision"),
  vacation_taken: amount("vacation_taken"),
  d13_month_cost: sum((s) => s.month_costs.d13),
  d14_month_cost: sum((s) => s.month_costs.d14),
  employer_cost: sum((s) => s.employer_cost),
};

/** La fila de una persona. */
function personRow(s: PayrollCsvSlip, labels: PayrollCsvLabels): (string | null)[] {
  return PAYROLL_CSV_COLUMNS.map((key) => {
    const c = SPEC[key];
    return c.kind === "text" ? c.get(s, labels) : csvAmount(c.get(s));
  });
}

/** Una fila de total: suma los montos y las horas; los datos de la ficha quedan vacíos. */
function totalRow(
  slips: PayrollCsvSlip[],
  label: string,
  ruc: string | null,
  labels: PayrollCsvLabels
): (string | null)[] {
  return PAYROLL_CSV_COLUMNS.map((key) => {
    const c = SPEC[key];
    if (c.kind === "sum")
      return csvAmount(slips.reduce((acc, s) => acc + toCents(c.get(s)), 0) / CENTS);
    if (key === "ruc") return ruc;
    if (key === "status") return labels.status;
    if (key === "last_names") return label;
    return null;
  });
}

/**
 * El texto del CSV (sin el BOM, que pone quien lo descarga): el encabezado,
 * una fila por rol en el orden de la base, una de total por RUC si hay más
 * de uno (en orden de RUC) y la del total.
 */
export function buildPayrollCsv(
  slips: PayrollCsvSlip[],
  labels: PayrollCsvLabels
): string {
  const rows = slips.map((s) => personRow(s, labels));
  const rucs = [...new Set(slips.map((s) => s.snapshot.ruc ?? ""))].sort();
  if (rucs.length > 1)
    for (const ruc of rucs)
      rows.push(
        totalRow(
          slips.filter((s) => (s.snapshot.ruc ?? "") === ruc),
          labels.totalByRuc,
          ruc,
          labels
        )
      );
  rows.push(totalRow(slips, labels.total, null, labels));
  return toCsv(
    PAYROLL_CSV_COLUMNS.map((key) => labels.columns[key]),
    rows
  );
}

/** «rol-general-2026-08-revisada.csv»: el prefijo, el mes de la nómina y su estado. */
export function payrollCsvFileName(
  prefix: string,
  period: string,
  status: string
): string {
  return `${prefix}-${period.slice(0, 7)}-${status}.csv`;
}
