/**
 * La semana del lote de punta a punta y sin red (H23b, docs/16 §7 y §8):
 * de lo que devuelve `ai_week_input` al resumen, las propuestas y las
 * compras que guarda `ai_save_week` (el aviso por correo, en `notice.ts`). Lo comparten
 * la Edge Function `ai-weekly` (Deno) y `npm run ai:week` (Node): aquí no
 * hay `node:` ni Supabase, solo el pipeline de H22.
 */
import { runWeeklyBrief } from "./brief.ts";
import { createBudget, type Budget, type MonthlyBudget } from "./budget.ts";
import { PER_CALL_CAP_USD } from "./models.ts";
import {
  buildPayload,
  isProfileFilled,
  profileForModel,
  type BoardPost,
  type CoverageItem,
  type DishSales,
  type MarketingProfile,
  type WeeklyPayload,
} from "./payload.ts";
import type { CompetitorProfileInput } from "./competitors.ts";
import { purchaseReason, type CoverageForReason } from "./purchases.ts";
import type { StepDeps } from "./run-step.ts";
import { DB_TEXT_LENGTHS as DB_LENGTH, fitText } from "./schemas.ts";
import type { Skills } from "./skills-pure.ts";
import { proposalRow, rejectedRow, REJECTED_MAX } from "./proposal-rows.ts";
import type { WeekResult } from "./week-result.ts";

// La Edge Function y las pruebas las toman de aquí, con el resto de la semana.
export { proposalRow, rejectedRow } from "./proposal-rows.ts";

const DAY_MS = 86_400_000;
/** Ecuador continental no cambia de hora: siempre UTC−5. */
const ECUADOR_UTC_OFFSET_H = 5;
const HOUR_MS = 3_600_000;
const ISO_DATE_LENGTH = 10;
/**
 * Tiempo de la Edge Function `ai-weekly` (docs/16 §8): el plan gratuito de
 * Supabase corta cada **worker** a los 150 s de reloj desde que arrancó, y un
 * worker atiende varias peticiones mientras vive (documentación de Supabase,
 * «functions/limits»: «the duration an Edge Function worker will stay
 * active. During this period, a worker can serve multiple requests»). Se
 * reservan 20 s para guardar la semana, anotar las corridas y mandar el
 * correo; el resto es para la IA (`StepDeps.deadline`, `edgeDeadline`).
 */
const EDGE_WALL_CLOCK_MS = 150_000;
const EDGE_SAVE_MARGIN_MS = 20_000;
export const EDGE_RUN_BUDGET_MS = EDGE_WALL_CLOCK_MS - EDGE_SAVE_MARGIN_MS;

/**
 * La hora límite de una petición de `ai-weekly`: 130 s desde que arrancó el
 * worker, porque el corte es por worker y no por petición (una variante
 * pedida mientras corre un guion cae en el mismo worker). Con `perRequest`
 * (la pila local, que corta a los 400 s y no a los 150), se cuenta desde la
 * petición.
 */
export function edgeDeadline(
  workerBootMs: number,
  nowMs: number,
  perRequest: boolean
): number {
  return (perRequest ? nowMs : Math.min(nowMs, workerBootMs)) + EDGE_RUN_BUDGET_MS;
}

/**
 * ¿Se guarda la semana que salió? Una corrida fallida o sin publicaciones
 * (F-03) no pisa una semana que ya estaba lista (la base tampoco lo deja,
 * `ai_save_week`): rehacerla y fallar conserva el resumen y las propuestas.
 */
export function keepsReadyWeek(
  result: Pick<WeekResult, "status">,
  existing: { status: string } | null | undefined
): boolean {
  return result.status !== "listo" && existing?.status === "listo";
}

/** Lo que el lote necesita de una semana (la forma de `ai_week_input`). */
export interface WeekInput {
  week_start: string;
  posts: BoardPost[];
  sales: DishSales[];
  /** Las filas de `inventory_coverage_rows` (H21): la carga y el porqué de cada compra. */
  coverage: (CoverageItem & CoverageForReason)[];
  profile: MarketingProfile | null;
  /** El tope semanal (`ai_weekly_cap`: lo de Configuración, de 0 a 1,50 USD). */
  cap: number;
  /**
   * Lo gastado en la semana real de Quito (`ai_spent_this_week`): todo lo de
   * esta semana, aunque se haya anotado a la semana de una propuesta vieja.
   */
  spent: number;
  /**
   * El tope mensual (`ai_monthly_cap`: de 0 a 6 USD) y lo gastado en el mes
   * calendario de Quito (`ai_spent_this_month`), fila 1.8. Una base sin esa
   * migración no los manda: entonces el mensual lo mira solo la base.
   */
  month_cap?: number;
  month_spent?: number;
  /**
   * D87: las fichas de la competencia (`ai_week_input` v5, sin las notas).
   * Una base sin esa migración no las manda: entonces el modelo no las ve.
   */
  competitor_profiles?: CompetitorProfileInput[];
}

/** Lo que va a `ai_save_week`. */
export interface WeekSave {
  week_start: string;
  status: WeekResult["status"];
  summary_3_lines: string;
  evidence: WeekResult["patterns"];
  /** D85 (F-343): la nota de calidad de la IA, recortada al largo de la base. */
  data_quality_note: string;
  proposals: Record<string, unknown>[];
  /** B8.2: las que no entraron y las originales reescritas, para el historial («descartada» con su motivo). */
  rejected: Record<string, unknown>[];
  purchases: {
    inventory_item_id: string;
    suggested_qty: number;
    coverage_days: number | null;
    reason: string;
  }[];
}

export interface WeekPrepared {
  payload: WeeklyPayload;
  refs: Map<string, BoardPost>;
  budget: Budget;
}

/** Lunes de la semana de una fecha (calendario de Ecuador), como AAAA-MM-DD. */
export function mondayOf(date: Date): string {
  const ec = new Date(date.getTime() - ECUADOR_UTC_OFFSET_H * HOUR_MS);
  const day = (ec.getUTCDay() + 6) % 7;
  return new Date(ec.getTime() - day * DAY_MS).toISOString().slice(0, ISO_DATE_LENGTH);
}

/** La fecha `key` (AAAA-MM-DD) movida `days` días. */
export function shiftDay(key: string, days: number): string {
  return new Date(Date.parse(`${key}T00:00:00Z`) + days * DAY_MS)
    .toISOString()
    .slice(0, ISO_DATE_LENGTH);
}

/** ¿`key` es un lunes válido en AAAA-MM-DD? */
export function isMonday(key: string): boolean {
  return (
    /^\d{4}-\d{2}-\d{2}$/.test(key) && new Date(`${key}T12:00:00Z`).getUTCDay() === 1
  );
}

/**
 * El perfil cargado en la base manda si el dueño escribió algo
 * (`isProfileFilled`); si sigue vacío, va la nota «perfil vacío» de
 * `ai/business-profile.md` (F-344: nunca una plantilla con corchetes).
 */
export function profileOrFallback(
  profile: MarketingProfile | null,
  fallback: string
): MarketingProfile | string {
  return profile && isProfileFilled(profile) ? profile : fallback;
}

/**
 * El perfil como texto para el prompt: el JSON si viene de la base, tal como
 * lo ve el modelo en el payload (`profileForModel`: sin ids y con los textos
 * limpios), o la nota «perfil vacío».
 */
export function profileText(profile: MarketingProfile | string): string {
  return typeof profile === "string" ? profile : JSON.stringify(profileForModel(profile));
}

/**
 * El tope y lo gastado del mes para la cuenta local, si la base los mandó.
 * Si llega solo uno, el que falta es NaN y la cuenta no deja llamar.
 */
function monthlyOf(input: WeekInput): MonthlyBudget | undefined {
  if (input.month_cap === undefined && input.month_spent === undefined) return undefined;
  return { capUsd: Number(input.month_cap), spentUsd: Number(input.month_spent) };
}

/** Arma la carga del modelo, las referencias para comprobar la evidencia y el presupuesto. */
export function prepareWeek(input: WeekInput, fallbackProfile: string): WeekPrepared {
  const { payload, refs } = buildPayload({
    weekStart: input.week_start,
    profile: profileOrFallback(input.profile, fallbackProfile),
    posts: input.posts,
    dishes: input.sales,
    coverage: input.coverage,
    competitors: input.competitor_profiles,
  });
  return {
    payload,
    refs,
    budget: createBudget(input.cap, input.spent, PER_CALL_CAP_USD, monthlyOf(input)),
  };
}

/** Corre el resumen, las propuestas y el crítico, y arma lo que guarda `ai_save_week`. */
export async function runWeek(
  prepared: WeekPrepared,
  input: WeekInput,
  deps: Omit<StepDeps, "budget"> & { skills: Skills }
): Promise<{ result: WeekResult; save: WeekSave }> {
  const { payload, refs, budget } = prepared;
  const result = await runWeeklyBrief({ ...deps, budget, payload, refs });
  const save: WeekSave = {
    week_start: input.week_start,
    status: result.status,
    summary_3_lines: fitText(result.summary.join("\n"), DB_LENGTH.summary),
    evidence: result.patterns,
    data_quality_note: fitText(result.data_quality_note, DB_LENGTH.data_quality_note),
    proposals: result.proposals.map((p) => proposalRow(p, refs, input.sales)),
    rejected: [...result.rewritten, ...result.dropped]
      .slice(0, REJECTED_MAX)
      .map((d) => rejectedRow(d, refs, input.sales)),
    purchases: input.coverage
      .filter((c) => Number(c.suggested_qty) > 0)
      .map((c) => ({
        inventory_item_id: c.inventory_item_id,
        suggested_qty: Number(c.suggested_qty),
        coverage_days: c.coverage_days == null ? null : Number(c.coverage_days),
        reason: purchaseReason(c),
      })),
  };
  return { result, save };
}
