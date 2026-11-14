import type { PayrollLine, PayrollSlip } from "@/lib/payroll-pure";

/**
 * Lo que la tabla de la nómina (`PayrollSlipsTable`) y el rol impreso
 * (`PayslipSheet`) muestran de cada rol, con las mismas cifras que el rol
 * general CSV (D54) y los libros: todo sale de `payroll_slip_json`
 * (`payroll_slips` y `payroll_lines`) y aquí no se recalcula nada (D99;
 * F-299, F-301). Puro: lo prueba `tests/unit/nomina-pantalla.test.ts`.
 */

/**
 * Las columnas de dinero de la tabla de la nómina, en orden. «Total de
 * ingresos» va entre lo ganado y los descuentos, como en el rol general
 * (F-299): con décimos o fondos en el rol, ganado − descuentos no es el neto.
 */
export const PAYROLL_TABLE_TOTALS = [
  "gross",
  "income_total",
  "deduction_total",
  "net",
  "employer_cost",
] as const;
export type PayrollTableTotal = (typeof PAYROLL_TABLE_TOTALS)[number];

/** Las cifras se suman en centavos: dos decimales exactos, como el rol general. */
const CENTS = 100;

/** La fila de totales de la tabla: cada columna de dinero sumada en centavos. */
export function slipTotals(
  slips: Pick<PayrollSlip, PayrollTableTotal>[]
): Record<PayrollTableTotal, number> {
  const cents = (k: PayrollTableTotal) =>
    slips.reduce((acc, s) => acc + Math.round(Number(s[k]) * CENTS), 0);
  return Object.fromEntries(
    PAYROLL_TABLE_TOTALS.map((k) => [k, cents(k) / CENTS])
  ) as Record<PayrollTableTotal, number>;
}

/**
 * Los rubros cuya cantidad son horas en `payroll_calculate_slip` (minutos /
 * 60, a dos decimales): las suplementarias, las de madrugada, las de descanso
 * o feriado y el recargo nocturno (`night` en la base). `salary` y
 * `vacation_taken` llevan días y no se muestran como horas.
 */
export const HOUR_CONCEPTS: ReadonlySet<string> = new Set([
  "supplementary",
  "late_supplementary",
  "extraordinary",
  "night_surcharge",
]);

/** Las horas pagadas de un rubro para el rol impreso; null si no es de horas o no las trae. */
export function lineHours(
  line: Pick<PayrollLine, "concept" | "quantity">
): number | null {
  return HOUR_CONCEPTS.has(line.concept) && line.quantity != null
    ? Number(line.quantity)
    : null;
}
