/**
 * Pasada de crítico (H22, `ai/rubric.md`). B1 (evidencia real) y B7
 * (formato) se comprueban en código antes de gastar en el modelo; B2 a B6 y
 * el puntaje los aplica el modelo con la rúbrica. Umbrales: 7 a 10
 * recomendada, 5 a 6 opcional, 0 a 4 se descarta o se reescribe.
 */
import { STEP_SETTINGS } from "./models.ts";
import type { PostMetrics, WeeklyPayload } from "./payload.ts";
import { runStep, type StepCall, type StepDeps } from "./run-step.ts";
import type { Proposal } from "./schemas.ts";
import type { Skills } from "./skills-pure.ts";
import { CRITIC_TOOL, parseVerdicts, type Verdict } from "./verdict-schema.ts";

/** Diferencia aceptada entre el valor citado y el guardado (redondeos del engagement). */
const VALUE_TOLERANCE = 0.5;
const SHOW_MIN_SCORE = 5;

/** B1 en código: cada evidencia apunta a una referencia del tablero y su valor coincide. */
export function evidenceProblems(p: Proposal, refs: Map<string, PostMetrics>): string[] {
  if (p.evidence.length === 0) return ["sin evidencia"];
  return p.evidence.flatMap((e) => {
    const post = refs.get(e.post_ref);
    if (!post) return [`${e.post_ref} no está en el tablero`];
    const real = e.metric === "engagement" ? Number(post.engagement) : post[e.metric];
    if (real === null || real === undefined)
      return [`${e.post_ref} no tiene ${e.metric}`];
    return Math.abs(Number(real) - e.value) > VALUE_TOLERANCE
      ? [`${e.post_ref}.${e.metric} es ${real}, no ${e.value}`]
      : [];
  });
}

export type Decision =
  | { action: "show"; score: number }
  | { action: "rewrite"; fixes: string[] }
  | { action: "drop"; reason: string };

/** Qué hacer con una propuesta según su veredicto (sin veredicto no se muestra). */
export function decide(verdict: Verdict | undefined): Decision {
  if (!verdict) return { action: "drop", reason: "sin veredicto del crítico" };
  const blocked = Object.entries(verdict.blockers)
    .filter(([, ok]) => ok === false)
    .map(([code]) => code);
  if (verdict.verdict === "descartar") {
    return { action: "drop", reason: `descartada por el crítico (${verdict.total}/10)` };
  }
  if (
    blocked.length > 0 ||
    verdict.verdict === "reescribir" ||
    verdict.total < SHOW_MIN_SCORE
  ) {
    const fixes = verdict.fixes.length
      ? verdict.fixes
      : [`falla ${blocked.join(", ") || "el puntaje mínimo"}`];
    return { action: "rewrite", fixes };
  }
  return { action: "show", score: verdict.total };
}

const json = (v: unknown) => JSON.stringify(v);

/** La llamada del crítico sobre una lista de propuestas (la variante la usa también para estimar su costo antes de gastar). */
export function criticCall(
  skills: Skills,
  payload: WeeklyPayload,
  proposals: readonly unknown[]
): StepCall {
  return {
    system: skills.critic,
    prompt:
      `Perfil y tablero de la semana:\n${json({ profile: payload.profile, posts: payload.posts })}\n\n` +
      `Propuestas (por índice):\n${json(proposals.map((p, index) => Object.assign({ index }, p)))}`,
    tool: CRITIC_TOOL,
    ...STEP_SETTINGS.critic,
  };
}

/** La pasada del crítico sobre una lista de propuestas (también la usa la variante de H23b). */
export async function critique(
  deps: StepDeps,
  skills: Skills,
  payload: WeeklyPayload,
  proposals: Proposal[],
  step: string
) {
  const output = await runStep(deps, step, criticCall(skills, payload, proposals));
  return parseVerdicts(output, proposals.length);
}
