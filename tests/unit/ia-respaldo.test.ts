import { describe, expect, it } from "vitest";
import { createBudget } from "@/lib/ai/budget";
import {
  AI_MODEL,
  attemptsCostUsd,
  estimateInputTokens,
  FALLBACK_MODEL,
  fallbackModelFor,
  worstCaseUsd,
} from "@/lib/ai/models";
import type { AiProvider, AiRequest } from "@/lib/ai/provider";
import { runStep, type RunRecord } from "@/lib/ai/run-step";
import {
  CALL,
  CALL_COST,
  charsOf,
  FALLBACK_CALL_COST,
  GOOD,
  refusal,
  scripted,
  setup,
  tool,
} from "./ia-proveedor-falso";

/**
 * El respaldo ante negativas (docs/16 §8, arreglo del 2026-10-15). El
 * respaldo no se pide al proveedor (haría dos intentos en una sola llamada,
 * sin pasar por los topes): ante una negativa, la llamada se repite una vez
 * en el modelo de respaldo, con su propio peor caso, solo si cabe. Una
 * negativa que el proveedor no cobra se anota con costo 0. La reserva en la
 * base está en `ia-reserva.test.ts`. Sin red ni costo.
 */
describe("el respaldo ante negativas", () => {
  it("se reparte como el del proveedor: cyber a Opus 4.8, lo demás a Opus 5; reasoning_extraction no se repite", () => {
    expect(fallbackModelFor("cyber")).toBe("claude-opus-4-8");
    expect(fallbackModelFor("bio")).toBe(FALLBACK_MODEL);
    expect(fallbackModelFor("frontier_llm")).toBe("claude-opus-5");
    expect(fallbackModelFor("general_harms")).toBe(FALLBACK_MODEL);
    // La guía solo excluye esta: hay que cambiar el prompt, no reintentar.
    expect(fallbackModelFor("reasoning_extraction")).toBeNull();
    // Sin categoría es un valor normal: también se repite.
    expect(fallbackModelFor(null)).toBe(FALLBACK_MODEL);
    expect(fallbackModelFor("")).toBe(FALLBACK_MODEL);
  });

  it("una negativa se repite una vez en el modelo de respaldo, que se cobra a su precio", async () => {
    const { runs, provider, budget, deps } = setup((_r, n) =>
      n === 1 ? refusal("bio") : tool(GOOD)
    );
    await expect(runStep(deps, "critico", CALL)).resolves.toEqual(GOOD);
    expect(provider.calls.map((r) => r.model)).toEqual([AI_MODEL, FALLBACK_MODEL]);
    // El mismo prompt: es la misma pregunta en otro modelo.
    expect(provider.calls[1].prompt).toBe(provider.calls[0].prompt);
    expect(runs.map((r) => `${r.step}:${r.model}:${r.status}`)).toEqual([
      `critico:${AI_MODEL}:fallido`,
      `critico_respaldo:${FALLBACK_MODEL}:ok`,
    ]);
    expect(budget.spent).toBeCloseTo(CALL_COST + FALLBACK_CALL_COST, 12);
  });

  it("si el respaldo también se niega, se detiene con su nota; cyber va a Opus 4.8", async () => {
    const { provider, deps } = setup(() => refusal("cyber"));
    await expect(runStep(deps, "critico", CALL)).rejects.toThrow(
      "La IA no quiso responder (categoría cyber) en el paso «critico»."
    );
    expect(provider.calls.map((r) => r.model)).toEqual([AI_MODEL, "claude-opus-4-8"]);
  });

  it("el respaldo pasa por los topes antes de gastar: si no cabe, queda «tope» sin llamar", async () => {
    // Cabe la primera llamada (Opus 5.5), pero no la de respaldo (Opus 5, más cara).
    const probe = setup(() => tool(GOOD));
    await runStep(probe.deps, "critico", CALL);
    const chars = charsOf(probe.provider.calls[0]);
    const primary = worstCaseUsd(AI_MODEL, chars, CALL.maxTokens);
    const backup = worstCaseUsd(FALLBACK_MODEL, chars, CALL.maxTokens);
    expect(backup).toBeGreaterThan(primary);
    const runs: RunRecord[] = [];
    const provider = scripted(() => refusal("bio"));
    const budget = createBudget(CALL_COST + backup - 1e-6, 0);
    await expect(
      runStep({ provider, budget, onRun: (r) => void runs.push(r) }, "critico", CALL)
    ).rejects.toThrow(/tope semanal/);
    expect(provider.calls).toHaveLength(1);
    expect(runs.map((r) => `${r.step}:${r.status}`)).toEqual([
      "critico:fallido",
      "critico_respaldo:tope",
    ]);
    // Nunca se pasa del tope: lo gastado es solo la llamada negada.
    expect(budget.spent).toBeCloseTo(CALL_COST, 12);
  });

  it("el peor caso pone toda la entrada estimada al precio de escritura de caché y toda la salida", () => {
    // Comprueba la fórmula, no que 2,5 caracteres por token acoten los tokens
    // reales: eso es una estimación sin medir con count_tokens (docs/16 §8).
    const chars = 30_000;
    const worst = worstCaseUsd(AI_MODEL, chars, CALL.maxTokens);
    const everything = {
      model: AI_MODEL,
      usage: {
        inputTokens: 0,
        cacheWriteTokens: estimateInputTokens(chars),
        outputTokens: CALL.maxTokens,
      },
    };
    expect(attemptsCostUsd([everything])).toBeCloseTo(worst, 12);
  });
});

describe("las negativas que el proveedor no cobra", () => {
  it("se anotan con sus tokens y costo 0, y el respaldo sí se cobra", async () => {
    const usage = { inputTokens: 20_000, outputTokens: 0, cacheWriteTokens: 3_000 };
    const calls: AiRequest[] = [];
    const provider: AiProvider = {
      async complete(request) {
        calls.push(request);
        return calls.length === 1
          ? {
              outcome: refusal("cyber"),
              model: request.model,
              attempts: [{ model: request.model, usage, free: true }],
            }
          : {
              outcome: tool(GOOD),
              model: request.model,
              attempts: [
                { model: request.model, usage: { inputTokens: 1000, outputTokens: 500 } },
              ],
            };
      },
    };
    const runs: RunRecord[] = [];
    const budget = createBudget(5, 0);
    await expect(
      runStep({ provider, budget, onRun: (r) => void runs.push(r) }, "resumen", CALL)
    ).resolves.toEqual(GOOD);
    expect(runs[0]).toMatchObject({
      step: "resumen",
      status: "fallido",
      input_tokens: 23_000,
      output_tokens: 0,
      cost_usd: 0,
    });
    expect(runs[1]).toMatchObject({ step: "resumen_respaldo", model: "claude-opus-4-8" });
    expect(runs[1].cost_usd).toBeGreaterThan(0);
    // Lo gastado es solo el respaldo: la negativa no restó margen.
    expect(budget.spent).toBeCloseTo(runs[1].cost_usd, 6);
  });
});
