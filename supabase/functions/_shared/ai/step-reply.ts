/**
 * Cómo pide un paso su respuesta y cómo se juzga lo que vuelve (docs/16 §8,
 * arreglo del 2026-10-15). Opus 5.5 no deja forzar la herramienta: el
 * prompt la nombra y la respuesta vale solo si la trae y cumple su esquema
 * original, con las mayúsculas de los valores de lista ya corregidas. Lo usa
 * `run-step.ts`, que decide si reintenta, si pasa al modelo de respaldo o
 * si se detiene.
 */
import type { AiEffort } from "./models.ts";
import type { AiOutcome, AiTool } from "./provider.ts";
import { normalizeEnums, schemaProblems, toolDefinition } from "./tool-schema.ts";

/**
 * La llamada obligatoria que viene después de un paso (el crítico de la
 * variante, del resumen o de la reescritura): cada intento del paso tiene que
 * dejarle lugar, en tiempo y, si se conoce su peor caso, en dinero.
 */
export interface StepFollowUp {
  /** Su peor caso (USD): se mira en el tope y se reserva junto con el paso. */
  usd?: number;
  /** Su mínimo para empezar (ms, `StepSettings.minStartMs`). */
  ms: number;
}

/** Lo que pide un paso: los textos, la herramienta y cómo se llama (`STEP_SETTINGS`). */
export interface StepCall {
  system: string;
  prompt: string;
  tool: AiTool;
  maxTokens: number;
  effort: AiEffort;
  /** Lo mínimo que tiene que quedar hasta la hora límite para empezar cada llamada (ms). */
  minStartMs: number;
  followUp?: StepFollowUp;
  /** El modelo del paso; sin esto, `AI_MODEL` (B7.2: la traducción va con Haiku 5.5). */
  model?: string;
  /**
   * Con false, una negativa no se repite en el modelo de respaldo (B7.2: el
   * respaldo de Opus costaría 40 veces más que traducir con Haiku; el texto
   * vuelve a la cola).
   */
  fallback?: boolean;
}

/** Cuántos problemas del esquema se citan en la nota o en el reintento. */
const PROBLEMS_SHOWN = 3;

const toolInstruction = (tool: AiTool) =>
  `Entrega tu respuesta llamando una sola vez a la herramienta \`${tool.name}\`, con todos los campos de su esquema. ` +
  "No escribas el JSON como texto: el formato que piden las instrucciones va como argumentos de la herramienta.";

const retryReminder = (problems: string[]) =>
  "La respuesta anterior no llamó a la herramienta o no cumplió su esquema" +
  (problems.length ? ` (${problems.slice(0, PROBLEMS_SHOWN).join("; ")})` : "") +
  ": esta vez responde solo con la llamada a la herramienta.";

/** El prompt de un intento: el del paso, la instrucción de la herramienta y, en el reintento, qué faltó. */
export const promptOf = (call: StepCall, problems: string[] | null): string =>
  [
    call.prompt,
    toolInstruction(call.tool),
    ...(problems ? [retryReminder(problems)] : []),
  ].join("\n\n");

/** Los caracteres que cuenta el peor caso: sistema, prompt y la herramienta tal como viaja. */
export const requestChars = (system: string, prompt: string, tool: AiTool): number =>
  system.length + prompt.length + JSON.stringify(toolDefinition(tool)).length;

export type Verdict =
  | { ok: true; input: unknown }
  | { ok: false; retry: boolean; note: string; problems: string[] };

/** ¿Sirve la respuesta? Sin herramienta o fuera del esquema se reintenta; una negativa o un corte, no. */
export function judge(outcome: AiOutcome, call: StepCall): Verdict {
  switch (outcome.kind) {
    case "refusal":
      return {
        ok: false,
        retry: false,
        note: `La IA no quiso responder (${outcome.category ? `categoría ${outcome.category}` : "sin categoría"})`,
        problems: [],
      };
    case "truncated":
      return {
        ok: false,
        retry: false,
        note: `Respuesta cortada: la IA llegó al tope de ${call.maxTokens} tokens`,
        problems: [],
      };
    case "no_tool":
      return {
        ok: false,
        retry: true,
        note: `La IA respondió sin la herramienta ${call.tool.name}`,
        problems: [],
      };
    case "tool": {
      const input = normalizeEnums(call.tool.inputSchema, outcome.input);
      const problems = schemaProblems(call.tool.inputSchema, input);
      if (!problems.length) return { ok: true, input };
      const shown = problems.slice(0, PROBLEMS_SHOWN).join("; ");
      return {
        ok: false,
        retry: true,
        note: `La respuesta no cumplió el esquema (${shown})`,
        problems,
      };
    }
  }
}
