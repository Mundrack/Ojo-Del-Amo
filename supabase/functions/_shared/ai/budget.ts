/**
 * Topes de gasto de la IA (H22; el mensual desde la fila 1.8 de la fase 2):
 * semanal (`ai_weekly_budget_usd`, Configuración → Marketing, de 0 a 1,50
 * USD), mensual (`ai_monthly_budget_usd`, de 0 a 6 USD) y por llamada
 * (`PER_CALL_CAP_USD`). Antes de cada llamada se mira su peor caso; después
 * se anota el costo real (docs/16 §8 y §11). Esta es la cuenta local de una
 * invocación: con la base a mano, la reserva de cada llamada pasa además por
 * `ai_reserve`, que mira los dos topes con lo de todas las invocaciones.
 */
import {
  attemptsCostUsd,
  PER_CALL_CAP_USD,
  worstCaseUsd,
  type AiAttempt,
} from "./models.ts";

/** Qué tope frenó: el de la llamada, el de la semana, el del mes o el de la traducción (B7.1). */
export type BudgetKind = "per_call" | "weekly" | "monthly" | "translation";

export class BudgetExceeded extends Error {
  readonly kind: BudgetKind;
  constructor(kind: BudgetKind, message: string) {
    super(message);
    this.kind = kind;
    this.name = "BudgetExceeded";
  }
}

/**
 * El tope del mes y lo gastado en el mes calendario de Quito, como los
 * devuelve la base (`ai_week_input`, `ai_budget_status`). Sin ellos (la
 * evaluación y las pruebas) no hay tope mensual local.
 */
export interface MonthlyBudget {
  capUsd: number;
  spentUsd: number;
}

export interface Budget {
  readonly spent: number;
  readonly weeklyCap: number;
  /** Lo gastado en el mes; `null` si la cuenta no tiene tope mensual. */
  readonly monthSpent: number | null;
  readonly monthlyCap: number | null;
  /** Lanza `BudgetExceeded` si el peor caso de la llamada pasa algún tope; si no, devuelve ese peor caso (USD). */
  assertCanCall(model: string, promptChars: number, maxOutputTokens: number): number;
  /** Lanza `BudgetExceeded` si `usd` más ya no cabe en el tope mensual o en el semanal (para mirar varias llamadas juntas). */
  assertRoom(usd: number): void;
  /** Anota el costo real de los intentos; si no se puede calcular, anota `unknownUsd` (el peor caso). Devuelve lo anotado. */
  record(attempts: AiAttempt[], unknownUsd: number): number;
  /** Anota un monto ya calculado (el peor caso de una llamada de costo desconocido) y lo devuelve. */
  charge(usd: number): number;
  /**
   * Lo gastado según la base (`week_spent` y `month_spent` de `ai_log_run`):
   * si es más, manda (otras invocaciones también gastan).
   */
  sync(spentUsd: number, monthSpentUsd?: number): void;
}

const fmt = (usd: number) => usd.toFixed(3);
/** Un tope y lo gastado que se pueden usar: números finitos y el gasto no negativo. */
const usable = (cap: number, spent: number) =>
  Number.isFinite(cap) && Number.isFinite(spent) && spent >= 0;

/**
 * Presupuesto de la corrida: suma lo gastado y corta antes de pasar el tope
 * mensual (si se conoce), el semanal o el de la llamada. Si un tope o lo
 * gastado no son números válidos (NaN, infinito, gasto negativo), no deja
 * llamar: ante la duda, se frena. Si se pasan los dos, dice el mensual, como
 * `ai_reserve`: es el que no se libera el lunes.
 */
export function createBudget(
  weeklyCapUsd: number,
  alreadySpentUsd: number,
  perCallCapUsd = PER_CALL_CAP_USD,
  monthly?: MonthlyBudget
): Budget {
  const valid = usable(weeklyCapUsd, alreadySpentUsd);
  const monthValid = !monthly || usable(monthly.capUsd, monthly.spentUsd);
  let spent = valid ? alreadySpentUsd : 0;
  let monthSpent = monthly && monthValid ? monthly.spentUsd : 0;
  const charge = (usd: number) => {
    spent += usd;
    monthSpent += usd;
    return usd;
  };
  const assertRoom = (usd: number) => {
    if (!valid)
      throw new BudgetExceeded(
        "weekly",
        "El tope semanal o lo gastado no son números válidos: no se llama a la IA."
      );
    if (!monthValid)
      throw new BudgetExceeded(
        "monthly",
        "El tope mensual o lo gastado en el mes no son números válidos: no se llama a la IA."
      );
    // Escrito al revés a propósito: un NaN también frena.
    if (monthly && !(monthSpent + usd <= monthly.capUsd))
      throw new BudgetExceeded(
        "monthly",
        `Se pasaría el tope mensual: llevado ${fmt(monthSpent)} + hasta ${fmt(usd)} > ${monthly.capUsd} USD.`
      );
    if (!(spent + usd <= weeklyCapUsd))
      throw new BudgetExceeded(
        "weekly",
        `Se pasaría el tope semanal: llevado ${fmt(spent)} + hasta ${fmt(usd)} > ${weeklyCapUsd} USD.`
      );
  };
  return {
    get spent() {
      return spent;
    },
    weeklyCap: weeklyCapUsd,
    get monthSpent() {
      return monthly ? monthSpent : null;
    },
    monthlyCap: monthly ? monthly.capUsd : null,
    assertCanCall(model, promptChars, maxOutputTokens) {
      const worst = worstCaseUsd(model, promptChars, maxOutputTokens);
      if (!(worst <= perCallCapUsd)) {
        throw new BudgetExceeded(
          "per_call",
          `La llamada podría costar ${fmt(worst)} USD (tope por llamada ${perCallCapUsd}).`
        );
      }
      assertRoom(worst);
      return worst;
    },
    assertRoom,
    record(attempts, unknownUsd) {
      const cost = attemptsCostUsd(attempts);
      return charge(Number.isFinite(cost) && cost >= 0 ? cost : unknownUsd);
    },
    charge,
    sync(spentUsd, monthSpentUsd) {
      if (Number.isFinite(spentUsd) && spentUsd > spent) spent = spentUsd;
      if (
        monthSpentUsd !== undefined &&
        Number.isFinite(monthSpentUsd) &&
        monthSpentUsd > monthSpent
      )
        monthSpent = monthSpentUsd;
    },
  };
}
