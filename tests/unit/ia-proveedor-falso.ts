/**
 * Proveedor de IA falso para las pruebas de una llamada del lote (docs/16
 * §8): responde lo que diga cada prueba según la herramienta pedida y la
 * vuelta (y puede mover el reloj), y cada llamada cobra lo mismo en tokens,
 * al precio del modelo pedido. Lo usan `ia-paso`, `ia-respaldo` e
 * `ia-tiempo`. Sin red ni costo.
 */
import { createBudget } from "@/lib/ai/budget";
import { AI_MODEL, costUsd, FALLBACK_MODEL, STEP_SETTINGS } from "@/lib/ai/models";
import type { AiOutcome, AiProvider, AiRequest } from "@/lib/ai/provider";
import type { RunRecord, StepDeps } from "@/lib/ai/run-step";
import { toolDefinition } from "@/lib/ai/tool-schema";
import { CRITIC_TOOL } from "@/lib/ai/verdict-schema";

const USAGE = { inputTokens: 1000, outputTokens: 500 };
/** Lo que cuesta cada llamada del proveedor falso a Opus 5.5. */
export const CALL_COST = costUsd(AI_MODEL, USAGE);
/** Lo mismo en el modelo de respaldo (Opus 5). */
export const FALLBACK_CALL_COST = costUsd(FALLBACK_MODEL, USAGE);
const OK_BLOCKERS = { B2: true, B3: true, B4: true, B5: true, B6: true };

/** Un veredicto del crítico que cumple el esquema. */
export const verdict = (
  index: number,
  total: number,
  extra: Record<string, unknown> = {}
) => ({
  index,
  blockers: OK_BLOCKERS,
  total,
  fixes: [],
  verdict: "mostrar",
  ...extra,
});
export const GOOD = { verdicts: [verdict(0, 8)] };
/** Una llamada de crítico con su configuración real. */
export const CALL = {
  system: "crítico",
  prompt: "Propuestas",
  tool: CRITIC_TOOL,
  ...STEP_SETTINGS.critic,
};

export const tool = (input: unknown): AiOutcome => ({ kind: "tool", input });
export const NO_TOOL: AiOutcome = { kind: "no_tool", stopReason: "end_turn" };
export const refusal = (category: string | null): AiOutcome => ({
  kind: "refusal",
  category,
});

type Answer = (request: AiRequest, n: number) => AiOutcome | Error;

/** Un proveedor que responde, en cada vuelta, lo que diga `answer` (un error se lanza). */
export function scripted(answer: Answer) {
  const calls: AiRequest[] = [];
  const provider: AiProvider & { calls: AiRequest[] } = {
    calls,
    async complete(request) {
      calls.push(request);
      const next = answer(request, calls.length);
      if (next instanceof Error) throw next;
      return {
        outcome: next,
        model: request.model,
        attempts: [{ model: request.model, usage: USAGE }],
      };
    },
  };
  return provider;
}

/** El proveedor, un presupuesto amplio y las corridas que se anotan. */
export function setup(answer: Answer, deadline?: number, extra: Partial<StepDeps> = {}) {
  const runs: RunRecord[] = [];
  const provider = scripted(answer);
  const budget = createBudget(5, 0);
  const onRun = (run: RunRecord) => {
    runs.push(run);
  };
  const deps: StepDeps = { provider, budget, onRun, deadline, ...extra };
  return { runs, provider, budget, deps };
}

/** Los caracteres que cuenta el peor caso de una petición. */
export const charsOf = (r: AiRequest) =>
  r.system.length + r.prompt.length + JSON.stringify(toolDefinition(r.tool)).length;
