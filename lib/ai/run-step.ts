/**
 * Una llamada del lote semanal con sus topes y su registro (H22): mira el
 * peor caso contra los topes, lo reserva en la base si hay con qué
 * (`reserve`), llama, anota el costo real y avisa con `onRun` para que quede
 * en `ai_runs` apenas ocurre.
 *
 * Cómo se acepta una respuesta (docs/16 §8, arreglo del 2026-10-15; el
 * prompt y el juicio están en `step-reply.ts`): vale si trae la herramienta
 * y cumple su esquema original. Si no la trae o no lo cumple, se reintenta
 * una vez (`<paso>_reintento` en `ai_runs`); una respuesta cortada no se
 * reintenta. Ante una negativa de los clasificadores, la llamada se repite
 * una vez en el modelo de respaldo (`<paso>_respaldo`), con su propio peor
 * caso y solo si cabe en los topes y en el tiempo. Cada llamada cuenta en el
 * gasto. Con `deadline` (la Edge Function), ninguna llamada empieza sin el
 * mínimo de tiempo de su paso (`StepSettings.minStartMs`, también la primera
 * y el respaldo) y la que se pasa se corta; si lo que no cabe es el
 * reintento o el respaldo, el motivo dice por qué falló el intento anterior.
 * Si la llamada tiene una que la sigue (`followUp`, el crítico), cada intento
 * le deja lugar y su reserva aparta, en su propia parte (`followup_usd`), el
 * peor caso de ese crítico. Los montos van a la base hacia arriba
 * (`ledgerUsd`). Toda corrida que se frena o no sirve (un tope, el tiempo,
 * la IA) lleva su motivo legible en `note`, que llega a `ai_runs.note` y al
 * panel (fila 1.8).
 */
import { BudgetExceeded } from "./budget.ts";
import {
  AI_MODEL,
  fallbackModelFor,
  ledgerUsd,
  runTokens,
  worstCaseUsd,
} from "./models.ts";
import { AiUnknownCost, type AiRequest, type AiResponse } from "./provider.ts";
import { runIoRecord } from "./run-io.ts";
import { judge, promptOf, requestChars, type StepCall } from "./step-reply.ts";
import {
  StopRun,
  type RunLogged,
  type RunRecord,
  type StepDeps,
  type StepOutput,
} from "./step-types.ts";

export type { StepCall } from "./step-reply.ts";
export {
  StopRun,
  type RunLogged,
  type RunRecord,
  type StepDeps,
  type StepOutput,
} from "./step-types.ts";

/** El peor caso del primer intento de un paso, en su modelo, para mirar varias llamadas juntas (la variante con su crítico). */
export function stepWorstCaseUsd(call: StepCall): number {
  const chars = requestChars(call.system, promptOf(call, null), call.tool);
  return worstCaseUsd(call.model ?? AI_MODEL, chars, call.maxTokens);
}

/** Lo que queda hasta la hora límite (ms); sin hora límite, infinito. */
function timeLeft(deps: Pick<StepDeps, "deadline">): number {
  return deps.deadline === undefined ? Infinity : deps.deadline - Date.now();
}

/** Una corrida sin llamada (un tope o un paso que no empieza): sin tokens ni costo. */
function emptyRun(step: string, status: RunRecord["status"], model = AI_MODEL) {
  return { step, model, input_tokens: 0, output_tokens: 0, cost_usd: 0, status };
}

/** Un fallo del registro del gasto en la base detiene el paso como «registro». */
const ledgerStop = (err: unknown, what: string): StopRun =>
  err instanceof StopRun
    ? new StopRun(err.message, "registro")
    : new StopRun(`${what}: ${(err as Error).message}`, "registro");

/** Anota la corrida y, si la base dice cuánto va gastado en la semana (y en el mes), lo toma; si no se puede anotar, detiene el paso. */
async function log(deps: StepDeps, run: RunRecord): Promise<void> {
  let logged: RunLogged | void;
  try {
    logged = await deps.onRun?.(run);
  } catch (err) {
    throw ledgerStop(err, "No se pudo anotar el gasto de la IA");
  }
  if (logged && typeof logged.spent === "number")
    deps.budget.sync(logged.spent, logged.monthSpent);
}

/** Anota un paso que no llega a llamar a la IA (la reescritura sin tiempo, o el resumen de una semana que queda «fallido» antes, `brief.ts`) con costo 0 y su motivo, para que el panel diga por qué se frenó. */
async function logSkippedStep(deps: StepDeps, step: string, note: string) {
  await log(deps, { ...emptyRun(step, "fallido"), note });
}

/** Igual, pero «omitido»: no hacía falta llamar (F-03: una semana sin publicaciones no es un fallo). */
const logOmittedStep = (deps: StepDeps, step: string, note: string) =>
  log(deps, { ...emptyRun(step, "omitido"), note });

/**
 * Anota en `ai_runs` un paso que no llega a llamar a la IA, sin costo y con
 * su motivo (fila 1.8). Si la base no responde, no hay gasto que se pierda:
 * devuelve por qué no se pudo anotar, para sumarlo a la nota de la semana
 * (vacío si se anotó).
 */
export async function noteSkippedStep(
  deps: StepDeps,
  step: string,
  note: string,
  status: "fallido" | "omitido" = "fallido"
): Promise<string> {
  try {
    await (status === "omitido" ? logOmittedStep : logSkippedStep)(deps, step, note);
    return "";
  } catch (err) {
    if (!(err instanceof StopRun)) throw err;
    return err.message;
  }
}

/** Revisa los topes locales con el peor caso (y lo que necesita la llamada que sigue); si se pasa, lo anota como «tope» y detiene el paso. */
async function checkBudget(
  deps: StepDeps,
  step: string,
  model: string,
  chars: number,
  call: StepCall
): Promise<number> {
  try {
    const worst = deps.budget.assertCanCall(model, chars, call.maxTokens);
    if (call.followUp?.usd) deps.budget.assertRoom(worst + call.followUp.usd);
    return worst;
  } catch (err) {
    if (!(err instanceof BudgetExceeded)) throw err;
    await log(deps, { ...emptyRun(step, "tope", model), note: err.message });
    throw new StopRun(err.message, "tope");
  }
}

/**
 * Reserva en la base (si hay con qué) el peor caso de la llamada y, aparte,
 * el del crítico que la sigue: así una reserva huérfana no deja apartado
 * toda la semana un crítico que nunca corrió. Si no cabe, lo anota como
 * «tope» y detiene el paso.
 */
async function reserveCall(
  deps: StepDeps,
  step: string,
  model: string,
  usd: number,
  followUpUsd = 0
): Promise<string | undefined> {
  if (!deps.reserve) return undefined;
  const followUp = followUpUsd > 0 ? { followup_usd: ledgerUsd(followUpUsd) } : {};
  try {
    return (await deps.reserve({ step, model, usd: ledgerUsd(usd), ...followUp })).id;
  } catch (err) {
    if (err instanceof BudgetExceeded) {
      await log(deps, { ...emptyRun(step, "tope", model), note: err.message });
      throw new StopRun(err.message, "tope");
    }
    throw ledgerStop(err, `No se pudo reservar el gasto del paso «${step}»`);
  }
}

/** Llama al proveedor; si falla, lo anota (con el peor caso si el costo no se conoce) y detiene el paso. */
async function callProvider(
  deps: StepDeps,
  step: string,
  request: AiRequest,
  worst: number,
  reservation: string | undefined
): Promise<{ res: AiResponse; ms: number }> {
  const started = Date.now();
  try {
    return { res: await deps.provider.complete(request), ms: Date.now() - started };
  } catch (err) {
    const unknownCost = err instanceof AiUnknownCost;
    const note = unknownCost
      ? `${err.message} en el paso «${step}».`
      : `Falló la llamada ${step}: ${(err as Error).message}`;
    const failed: RunRecord = {
      ...emptyRun(step, "fallido", request.model),
      duration_ms: Date.now() - started,
      note,
      ...(reservation ? { reservation_id: reservation } : {}),
    };
    // Si pudo cobrarse sin que se sepa cuánto, el peor caso: el tope nunca queda corto.
    await log(
      deps,
      unknownCost ? { ...failed, cost_usd: ledgerUsd(deps.budget.charge(worst)) } : failed
    );
    throw new StopRun(note);
  }
}

/** D85: guarda lo que se mandó y lo que volvió; si no se puede, el paso sigue (el gasto ya quedó en `ai_runs`). */
async function saveIo(
  onIo: NonNullable<StepDeps["onIo"]>,
  runId: string,
  step: string,
  request: AiRequest,
  res: AiResponse
): Promise<void> {
  try {
    await onIo({ runId, ...runIoRecord(step, request, res) });
  } catch {
    // Quien guarda la copia ya dejó el motivo en sus registros (`ai-weekly`).
  }
}

/** Una llamada a la IA para un paso del lote: revisa topes y tiempo, registra cada llamada con tokens y costo y devuelve la salida ya validada. */
export async function runStep(
  deps: StepDeps,
  step: string,
  call: StepCall
): Promise<unknown> {
  return (await runStepTracked(deps, step, call)).output;
}

/** Como `runStep`, con la corrida del intento que se aceptó (B8.2, `marketing_proposals.run_id`). */
export async function runStepTracked(
  deps: StepDeps,
  step: string,
  call: StepCall
): Promise<StepOutput> {
  let model: string = call.model ?? AI_MODEL;
  let name = step;
  let retried = false;
  let fellBack = false;
  let problems: string[] = [];
  let lastMs = 0;
  /** Por qué no sirvió el intento anterior (vacío en el primero). */
  let lastNote = "";
  for (;;) {
    // Sin el mínimo del paso (o lo que tardó el intento anterior, si fue más),
    // más el de la llamada que sigue, no se empieza: se cortaría y se anotaría
    // su peor caso.
    const needed = Math.max(call.minStartMs, lastMs) + (call.followUp?.ms ?? 0);
    if (timeLeft(deps) < needed) {
      const note = lastNote
        ? `No quedó tiempo para reintentar el paso «${step}» (límite de tiempo de la función). El intento anterior falló: ${lastNote}.`
        : `No quedó tiempo para el paso «${step}» (límite de tiempo de la función).`;
      await log(deps, { ...emptyRun(name, "fallido", model), note });
      throw new StopRun(note);
    }
    const prompt = promptOf(call, retried ? problems : null);
    const chars = requestChars(call.system, prompt, call.tool);
    const worst = await checkBudget(deps, name, model, chars, call);
    // La reserva aparta también la llamada que sigue: otra invocación no le quita el lugar mientras esta corre.
    const reservation = await reserveCall(deps, name, model, worst, call.followUp?.usd);
    const timeoutMs = Math.min(timeLeft(deps), deps.callTimeoutMs ?? Infinity);
    const request: AiRequest = {
      model,
      system: call.system,
      prompt,
      maxTokens: call.maxTokens,
      effort: call.effort,
      tool: call.tool,
      timeoutMs: Number.isFinite(timeoutMs) ? timeoutMs : undefined,
    };
    const { res, ms } = await callProvider(deps, name, request, worst, reservation);
    lastMs = ms;
    const verdict = judge(res.outcome, call);
    await log(deps, {
      step: name,
      model: res.model,
      ...runTokens(res.attempts),
      cost_usd: ledgerUsd(deps.budget.record(res.attempts, worst)),
      status: verdict.ok ? "ok" : "fallido",
      duration_ms: ms,
      ...(reservation ? { reservation_id: reservation } : {}),
      ...(verdict.ok ? {} : { note: verdict.note }),
    });
    // D85: lo que se mandó y lo que volvió, también si no sirvió (el reintento es otra corrida).
    if (reservation && deps.onIo)
      await saveIo(deps.onIo, reservation, name, request, res);
    if (verdict.ok)
      return { output: verdict.input, ...(reservation ? { runId: reservation } : {}) };
    lastNote = verdict.note;
    const fallback =
      call.fallback !== false && !fellBack && res.outcome.kind === "refusal"
        ? fallbackModelFor(res.outcome.category)
        : null;
    if (fallback) {
      fellBack = true;
      model = fallback;
      name = `${step}_respaldo`;
      continue;
    }
    if (!verdict.retry || retried)
      throw new StopRun(`${verdict.note} en el paso «${step}».`);
    retried = true;
    problems = verdict.problems;
    name = `${step}_reintento`;
  }
}
