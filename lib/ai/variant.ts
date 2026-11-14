/**
 * Una variante pedida a mano de una propuesta (H23b, docs/16 §4): el
 * estratega la reescribe con otro gancho, formato o momento sobre el mismo
 * tablero; el sistema comprueba la evidencia (B1) y el crítico la califica,
 * igual que en el lote. Si no pasa, no entra al panel.
 *
 * La variante sin su crítico no sirve: cada intento de la variante (también
 * el reintento y el respaldo) empieza solo si después caben su crítico en los
 * topes (semanal y mensual) y en el tiempo, y su reserva en la base incluye
 * el peor caso del crítico, así otra invocación no le quita el lugar mientras
 * corre (docs/16 §11). El resultado dice por qué no hubo variante, para que
 * el panel no confunda un tope con una variante floja.
 */
import { critique, criticCall, decide, evidenceProblems } from "./critic.ts";
import { STEP_SETTINGS } from "./models.ts";
import type { PostMetrics, WeeklyPayload } from "./payload.ts";
import {
  runStepTracked,
  stepWorstCaseUsd,
  StopRun,
  type StepCall,
  type StepDeps,
} from "./run-step.ts";
import { parseRewrites, REWRITE_TOOL } from "./schemas.ts";
import type { Skills } from "./skills-pure.ts";
import type { ScoredProposal } from "./week-result.ts";

const json = (v: unknown) => JSON.stringify(v);
const STEP = "variante";
const NO_EVIDENCE = "La IA no propuso una variante con evidencia real del tablero.";
const FAILED_RUBRIC = "La variante no pasó la revisión de la rúbrica.";
/** El motivo del tope (semanal o mensual) va después, con lo que lleva gastado. */
const NO_ROOM = "No alcanza el tope de gasto de la IA para la variante y su revisión.";

type VariantDeps = StepDeps & {
  skills: Skills;
  payload: WeeklyPayload;
  refs: Map<string, PostMetrics>;
  proposal: unknown;
};

/** Qué salió de pedir una variante: la propuesta calificada o el motivo de que no la haya. */
export type VariantResult =
  | { ok: true; proposal: ScoredProposal }
  | {
      ok: false;
      reason: "tope" | "sin_evidencia" | "rubrica" | "registro" | "fallo";
      message: string;
    };

function variantCall(deps: VariantDeps): StepCall {
  // El crítico se estima con la propuesta original: la variante mide lo mismo.
  const critic = criticCall(deps.skills, deps.payload, [deps.proposal]);
  return {
    system: deps.skills.strategist,
    prompt:
      `Tablero de la semana:\n${json(deps.payload)}\n\n` +
      "Reescribe esta propuesta como UNA variante: mismo plato o pilar, pero otro gancho, formato o momento. " +
      "Cita la evidencia con post_ref y los valores tal cual:\n" +
      json([{ proposal: deps.proposal, fixes: ["otra idea sobre la misma evidencia"] }]),
    tool: REWRITE_TOOL,
    ...STEP_SETTINGS.variant,
    followUp: { usd: stepWorstCaseUsd(critic), ms: critic.minStartMs },
  };
}

/** Pide una variante de la propuesta y la pasa por B1 y por el crítico. */
export async function requestVariant(deps: VariantDeps): Promise<VariantResult> {
  try {
    const { output, runId } = await runStepTracked(deps, STEP, variantCall(deps));
    const { proposals, dropped } = parseRewrites(output);
    const candidate = proposals.find((p) => evidenceProblems(p, deps.refs).length === 0);
    if (!candidate) {
      // El motivo real: un formato que no cumple no es lo mismo que una evidencia inventada.
      return proposals.length || !dropped.length
        ? { ok: false, reason: "sin_evidencia", message: NO_EVIDENCE }
        : {
            ok: false,
            reason: "fallo",
            message: `La variante no cumplió el formato (${dropped[0].reason}).`,
          };
    }
    const verdicts = await critique(
      deps,
      deps.skills,
      deps.payload,
      [candidate],
      "critico_variante"
    );
    const d = decide(verdicts.get(0));
    // Con su paso y su llamada (B8.2): el historial sabe de dónde salió.
    return d.action === "show"
      ? {
          ok: true,
          proposal: {
            ...candidate,
            rubric_score: d.score,
            origin: STEP,
            ...(runId ? { runId } : {}),
          },
        }
      : { ok: false, reason: "rubrica", message: FAILED_RUBRIC };
  } catch (err) {
    if (!(err instanceof StopRun)) throw err;
    return {
      ok: false,
      reason: err.kind,
      message: err.kind === "tope" ? `${NO_ROOM} ${err.message}` : err.message,
    };
  }
}
