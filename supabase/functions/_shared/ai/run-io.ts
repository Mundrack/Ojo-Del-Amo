/**
 * Lo que se le mandó a la IA y lo que volvió, por corrida (D85; F-343): la
 * copia que la Edge Function `ai-weekly` guarda en `ai_run_io` con
 * `ai_save_run_io` (180 días; solo la ve el dueño, en Marketing →
 * Contenido). Lo enviado va tal como viajó: el prompt del paso (el tablero
 * sale limpio de `buildPayload`, con `sanitizeText`, y el del resumen pasa
 * además por `personalDataIn` en `brief.ts`), el modelo, el esfuerzo, el
 * tope de tokens, la herramienta y el largo del sistema (las skills del
 * repo, versionadas en git: se guarda su largo, no el texto). Lo que volvió del modelo no pasó por ninguna
 * guardia: cada texto se limpia con `maskPersonalData`, sin recortarlo. Sin
 * `node:` ni Supabase (va al espejo de Deno).
 */
import { maskPersonalData } from "./privacy.ts";
import type { AiRequest, AiResponse } from "./provider.ts";

/** La copia de una corrida, como la recibe `ai_save_run_io`. */
export interface RunIo {
  /** La fila de `ai_runs`: la reserva que se cerró con el costo real. */
  runId: string;
  payload: Record<string, unknown>;
  response: Record<string, unknown>;
}

/** Cada texto de un valor con sus datos personales tapados («[correo]», «[número]»); lo demás, igual. */
export function scrubStrings(value: unknown): unknown {
  if (typeof value === "string") return maskPersonalData(value);
  if (Array.isArray(value)) return value.map(scrubStrings);
  if (value !== null && typeof value === "object")
    return Object.fromEntries(
      Object.entries(value).map(([key, v]) => [key, scrubStrings(v)])
    );
  return value;
}

/** Lo que volvió, según cómo terminó la llamada: los argumentos de la herramienta (limpios), la negativa o el motivo del final. */
function outcomeOf(res: AiResponse): Record<string, unknown> {
  const outcome = res.outcome;
  if (outcome.kind === "tool")
    return { outcome: "tool", input: scrubStrings(outcome.input) };
  if (outcome.kind === "refusal")
    return { outcome: "refusal", category: outcome.category };
  if (outcome.kind === "no_tool")
    return { outcome: "no_tool", stop_reason: outcome.stopReason };
  return { outcome: outcome.kind };
}

/** Lo que se mandó en un paso y lo que volvió, listo para `ai_save_run_io` (falta la corrida). */
export function runIoRecord(
  step: string,
  request: AiRequest,
  res: AiResponse
): Omit<RunIo, "runId"> {
  return {
    payload: {
      step,
      model: request.model,
      effort: request.effort,
      max_tokens: request.maxTokens,
      tool: request.tool.name,
      system_chars: request.system.length,
      prompt: request.prompt,
    },
    response: {
      model: res.model,
      attempts: res.attempts.map((a) => ({ model: a.model, usage: a.usage })),
      ...outcomeOf(res),
    },
  };
}
