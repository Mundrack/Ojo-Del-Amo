/**
 * El lote semanal (H22, docs/16 pasos 4 y 6): resumen y propuestas con
 * evidencia, pasada de crítico y, si hace falta, una sola ronda de
 * reescritura con su crítico. Los números los pone SQL; si el resumen o el
 * primer crítico fallan o llegan a un tope, la semana queda «fallido» y el
 * tablero sigue disponible. La reescritura es opcional: si no queda tiempo
 * en la invocación, llega a un tope o falla, la semana se queda con las
 * propuestas que ya pasaron el crítico (docs/16 §8). Cada paso deja lugar a
 * su crítico: el resumen y la reescritura no empiezan si después no queda
 * tiempo para revisarlos, y la reescritura tampoco si no cabe su revisión en
 * el tope. Un paso que no llega a llamar a la IA (la reescritura sin tiempo,
 * o el resumen de una semana sin publicaciones, con datos personales en el
 * tablero o con una respuesta que no se pudo leer) queda en `ai_runs` sin
 * costo y con su motivo (fila 1.8), para que el panel diga por qué la semana
 * trae menos o quedó «fallido».
 *
 * Desde B8.2 nada de lo que escribe la IA se pierde: cada propuesta lleva su
 * paso (`origin`) y su corrida (`runId`), y las que no entran (`dropped`) y
 * las originales que se reescribieron (`rewritten`) van con lo que mandó la
 * IA, para que el historial las guarde «descartadas» con su motivo.
 */
import { critique, criticCall, decide, evidenceProblems } from "./critic.ts";
import { STEP_SETTINGS } from "./models.ts";
import type { PostMetrics, WeeklyPayload } from "./payload.ts";
import { personalDataIn } from "./privacy.ts";
import {
  noteSkippedStep,
  runStepTracked,
  stepWorstCaseUsd,
  StopRun,
  type StepDeps,
} from "./run-step.ts";
import {
  BRIEF_TOOL,
  MAX_PROPOSALS,
  parseRewrites,
  parseWeeklyBrief,
  REWRITE_TOOL,
  type Proposal,
} from "./schemas.ts";
import type { Skills } from "./skills-pure.ts";
import {
  droppedEntry,
  joinNotes,
  notReviewed,
  traceOf,
  type ProposalTrace,
  type WeekResult,
} from "./week-result.ts";

type BriefDeps = StepDeps & {
  skills: Skills;
  payload: WeeklyPayload;
  refs: Map<string, PostMetrics>;
};
type ToRewrite = { proposal: Proposal; fixes: string[] }[];

const json = (v: unknown) => JSON.stringify(v);
/** El crítico que sigue a un paso: su mínimo de tiempo. */
const CRITIC_FOLLOW_UP_MS = STEP_SETTINGS.critic.minStartMs;
const NO_TIME_FOR_REWRITE =
  "La reescritura quedó fuera: no alcanzaba el tiempo de la función.";

/**
 * ¿Cabe otra ronda? La reescritura con su crítico tarda más o menos lo que
 * ya tomó la primera ronda, y nunca menos que sus dos mínimos.
 */
function hasTimeForRound(deadline: number | undefined, startedAt: number): boolean {
  if (deadline === undefined) return true;
  const now = Date.now();
  const floor = STEP_SETTINGS.rewrite.minStartMs + CRITIC_FOLLOW_UP_MS;
  return deadline - now >= Math.max(now - startedAt, floor);
}

/** La única ronda de reescritura con su crítico: si no cabe o falla, quedan las que ya pasaron. */
async function rewriteRound(
  deps: BriefDeps,
  result: WeekResult,
  toRewrite: ToRewrite,
  passB1: (list: Proposal[], trace: ProposalTrace) => Proposal[],
  startedAt: number,
  fromBrief: ProposalTrace
): Promise<void> {
  const giveUp = (reason: string, note: string) => {
    for (const { proposal } of toRewrite)
      result.dropped.push(droppedEntry(proposal, reason, fromBrief));
    result.note = joinNotes(result.note, note);
  };
  if (!hasTimeForRound(deps.deadline, startedAt)) {
    // Queda en ai_runs con su motivo, como un paso que no empieza.
    giveUp(
      "sin tiempo para reescribirla",
      joinNotes(
        NO_TIME_FOR_REWRITE,
        await noteSkippedStep(deps, "reescritura", NO_TIME_FOR_REWRITE)
      )
    );
    return;
  }
  // Su crítico se estima con las propuestas originales: las reescritas miden lo mismo.
  const originals = toRewrite.map(({ proposal }) => proposal);
  const followUpUsd = stepWorstCaseUsd(criticCall(deps.skills, deps.payload, originals));
  let output: unknown;
  let runId: string | undefined;
  try {
    ({ output, runId } = await runStepTracked(deps, "reescritura", {
      system: deps.skills.strategist,
      prompt:
        `Tablero de la semana:\n${json(deps.payload)}\n\nReescribe estas propuestas aplicando los arreglos:\n` +
        json(toRewrite),
      tool: REWRITE_TOOL,
      ...STEP_SETTINGS.rewrite,
      followUp: { usd: followUpUsd, ms: CRITIC_FOLLOW_UP_MS },
    }));
  } catch (err) {
    if (!(err instanceof StopRun)) throw err;
    giveUp("no se pudo reescribir", err.message);
    return;
  }
  // Las originales se reescribieron: van al historial con lo que pidió el crítico.
  for (const { proposal, fixes } of toRewrite)
    result.rewritten.push(
      droppedEntry(proposal, `se reescribió: ${fixes.join("; ")}`, fromBrief)
    );
  const fromRewrite = traceOf("reescritura", runId);
  const parsed = parseRewrites(output);
  result.dropped.push(...parsed.dropped.map((d) => ({ ...d, ...fromRewrite })));
  const candidates = passB1(parsed.proposals, fromRewrite);
  if (!candidates.length) return;
  try {
    const verdicts = await critique(
      deps,
      deps.skills,
      deps.payload,
      candidates,
      "critico_2"
    );
    candidates.forEach((p, i) => {
      const d = decide(verdicts.get(i));
      if (d.action === "show")
        result.proposals.push({ ...p, rubric_score: d.score, ...fromRewrite });
      else
        result.dropped.push(droppedEntry(p, "no pasó la segunda revisión", fromRewrite));
    });
  } catch (err) {
    if (!(err instanceof StopRun)) throw err;
    for (const p of candidates)
      result.dropped.push(droppedEntry(p, notReviewed(err.message), fromRewrite));
    result.note = joinNotes(result.note, err.message);
  }
}

/** Paso del resumen semanal: la IA arma el resumen y las propuestas de la semana a partir de la carga y las skills. */
export async function runWeeklyBrief(deps: BriefDeps): Promise<WeekResult> {
  const { skills, payload, refs } = deps;
  const result: WeekResult = {
    status: "fallido",
    summary: [],
    patterns: [],
    proposals: [],
    note: "",
    data_quality_note: "",
    dropped: [],
    rewritten: [],
  };
  // La semana queda «fallido» por algo que ninguna llamada anota (datos
  // personales, un resumen que no se pudo leer): el motivo va a ai_runs
  // igual, para que el panel diga por qué (fila 1.8).
  const failWithNote = async (note: string) => {
    result.note = joinNotes(note, await noteSkippedStep(deps, "resumen", note));
    return result;
  };
  // Sin publicaciones no hay nada que analizar: no se gasta en el modelo y
  // la semana queda «sin_datos», no «fallido» (F-03).
  if (payload.posts.length === 0) {
    const note = "No hay publicaciones registradas en la semana: se omitió la IA.";
    result.status = "sin_datos";
    result.note = joinNotes(
      note,
      await noteSkippedStep(deps, "resumen", note, "omitido")
    );
    return result;
  }
  // La nota lleva solo dónde está cada dato (la ruta en el tablero), nunca el dato.
  const leaks = personalDataIn(payload);
  if (leaks.length)
    return failWithNote(
      `No se envió: el tablero parece llevar datos personales (${leaks.slice(0, 3).join("; ")}).`
    );
  const startedAt = Date.now();
  try {
    const { output: raw, runId } = await runStepTracked(deps, "resumen", {
      system: skills.strategist,
      prompt: `Tablero de la semana (JSON). Cita la evidencia con post_ref y los valores tal cual:\n${json(payload)}`,
      tool: BRIEF_TOOL,
      ...STEP_SETTINGS.brief,
      // Sin tiempo para el crítico después, el resumen no sirve: no se empieza.
      followUp: { ms: CRITIC_FOLLOW_UP_MS },
    });
    const fromBrief = traceOf("resumen", runId);
    const parsed = parseWeeklyBrief(raw);
    if (!parsed.ok)
      return await failWithNote(
        `El resumen no cumplió el formato: ${parsed.reasons.join("; ")}.`
      );
    result.summary = parsed.brief.summary_3_lines;
    result.patterns = parsed.brief.patterns;
    result.note = parsed.brief.data_quality_note;
    // D85: la nota de calidad se guarda también como dato propio de la semana.
    result.data_quality_note = parsed.brief.data_quality_note;
    result.dropped.push(...parsed.dropped.map((d) => ({ ...d, ...fromBrief })));

    const passB1 = (list: Proposal[], trace: ProposalTrace) =>
      list.filter((p) => {
        const problems = evidenceProblems(p, refs);
        if (problems.length)
          result.dropped.push(droppedEntry(p, `B1: ${problems[0]}`, trace));
        return problems.length === 0;
      });

    const candidates = passB1(parsed.brief.proposals, fromBrief);
    const toRewrite: ToRewrite = [];
    if (candidates.length) {
      let verdicts: Awaited<ReturnType<typeof critique>>;
      try {
        verdicts = await critique(deps, skills, payload, candidates, "critico");
      } catch (err) {
        // Sin crítico no se muestra nada, pero lo que escribió la IA queda en el historial.
        if (err instanceof StopRun)
          for (const p of candidates)
            result.dropped.push(droppedEntry(p, notReviewed(err.message), fromBrief));
        throw err;
      }
      candidates.forEach((p, i) => {
        const d = decide(verdicts.get(i));
        if (d.action === "show")
          result.proposals.push({ ...p, rubric_score: d.score, ...fromBrief });
        else if (d.action === "rewrite") toRewrite.push({ proposal: p, fixes: d.fixes });
        else result.dropped.push(droppedEntry(p, d.reason, fromBrief));
      });
    }
    if (toRewrite.length && result.proposals.length < MAX_PROPOSALS)
      await rewriteRound(deps, result, toRewrite, passB1, startedAt, fromBrief);
    else
      for (const { proposal } of toRewrite)
        result.dropped.push(
          droppedEntry(proposal, `ya había ${MAX_PROPOSALS} mejores`, fromBrief)
        );
    // Solo las 5 mejores van al panel; las demás, al historial con su puntaje.
    const ranked = result.proposals.sort((a, b) => b.rubric_score - a.rubric_score);
    result.proposals = ranked.slice(0, MAX_PROPOSALS);
    for (const p of ranked.slice(MAX_PROPOSALS))
      result.dropped.push({
        ...droppedEntry(
          p,
          `quedó fuera de las ${MAX_PROPOSALS} mejores (${p.rubric_score}/10)`,
          traceOf(p.origin ?? "resumen", p.runId)
        ),
        score: p.rubric_score,
      });
    result.status = "listo";
    return result;
  } catch (err) {
    if (err instanceof StopRun) {
      result.note = err.message;
      result.stopKind = err.kind;
      return result;
    }
    throw err;
  }
}
