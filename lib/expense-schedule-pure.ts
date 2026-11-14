import type { Expense, ExpenseFrequency } from "@/lib/expense-types";
import { formatMonthName } from "@/lib/format-dates";

/**
 * F-329: lo que dice la fila de un gasto (Gastos → Restaurante) debajo de su
 * nombre. Antes caía en «Se reparte en los días del mes» todo gasto sin
 * próximo pago (`nextPayment` da null): también el que ya terminó, el único
 * que ya se pagó, el que todavía no empieza y el de día fijo sin más pagos
 * antes de su fin. La regla del cobro no cambia: la sigue `amountOnDay`.
 */
export type ExpenseSchedule =
  | { kind: "ended"; date: string }
  | { kind: "paid"; date: string }
  | { kind: "next"; date: string }
  | { kind: "starts"; date: string }
  | { kind: "no_more"; date: string }
  | { kind: "spread" };

type ScheduleTerms = Pick<Expense, "frequency" | "start_date" | "end_date" | "bill_day">;

/** Las frecuencias en que el día de pago cuenta (`amountOnDay`: mensual y anual). */
const FIXED_DAY_FREQUENCIES: readonly ExpenseFrequency[] = ["mensual", "anual"];

/**
 * El estado de la fila con `todayKey` (YYYY-MM-DD de Ecuador) y el próximo
 * pago que calculó el servidor (`nextPayment`), en este orden: terminó,
 * pagado (único ya pasado), próximo pago, empieza, sin más pagos (día fijo
 * con su fin antes del próximo) o se reparte.
 */
export function expenseScheduleLabel(
  e: ScheduleTerms,
  todayKey: string,
  next: string | null
): ExpenseSchedule {
  if (e.end_date && e.end_date < todayKey) return { kind: "ended", date: e.end_date };
  if (e.frequency === "unico" && e.start_date < todayKey) {
    return { kind: "paid", date: e.start_date };
  }
  if (next) return { kind: "next", date: next };
  if (e.start_date > todayKey) return { kind: "starts", date: e.start_date };
  if (e.bill_day != null && FIXED_DAY_FREQUENCIES.includes(e.frequency) && e.end_date) {
    return { kind: "no_more", date: e.end_date };
  }
  return { kind: "spread" };
}

/** El día de pago como lo cobra `amountOnDay`: cada mes, o cada año en el mes en que inicia. */
export type BillDay =
  { kind: "monthly"; day: number } | { kind: "yearly"; day: number; month: number };

/** null si no tiene día de pago o si su frecuencia no lo usa (semanal, único). */
export function billDayLabel(
  e: Pick<Expense, "frequency" | "start_date" | "bill_day">
): BillDay | null {
  if (e.bill_day == null) return null;
  if (e.frequency === "mensual") return { kind: "monthly", day: e.bill_day };
  if (e.frequency === "anual") {
    return { kind: "yearly", day: e.bill_day, month: Number(e.start_date.slice(5, 7)) };
  }
  return null;
}

/**
 * El nombre del mes (1 a 12) en el idioma del panel: «marzo», «March». Lo
 * escribe `formatMonthName` (D109), con la etiqueta del idioma.
 */
export function monthName(month: number, locale: string): string {
  return formatMonthName(month, locale);
}
