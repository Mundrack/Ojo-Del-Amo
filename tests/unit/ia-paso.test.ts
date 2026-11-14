import { describe, expect, it } from "vitest";
import { createBudget } from "@/lib/ai/budget";
import { AI_MODEL, FALLBACK_MODEL, ledgerUsd, worstCaseUsd } from "@/lib/ai/models";
import { AiUnknownCost } from "@/lib/ai/provider";
import { runStep, StopRun } from "@/lib/ai/run-step";
import { CRITIC_TOOL } from "@/lib/ai/verdict-schema";
import {
  CALL,
  CALL_COST,
  charsOf,
  GOOD,
  NO_TOOL,
  refusal,
  scripted,
  setup,
  tool,
  verdict,
} from "./ia-proveedor-falso";

/**
 * Una llamada del lote con Claude Opus 5.5 (docs/16 §8, arreglo del
 * 2026-10-15): la respuesta vale si trae la herramienta y cumple el esquema;
 * sin herramienta o fuera del esquema se reintenta una vez; una respuesta
 * cortada, no; cada llamada se cobra y el peor caso cuenta todo lo que
 * viaja. El respaldo ante negativas y la reserva en la base están en
 * `ia-respaldo.test.ts`; el tiempo, en `ia-tiempo.test.ts`. Sin red ni costo.
 */
describe("una llamada del lote", () => {
  it("pide la herramienta por su nombre, con el esfuerzo del paso, y anota el costo", async () => {
    const { runs, provider, deps } = setup(() => tool(GOOD));
    await expect(runStep(deps, "critico", CALL)).resolves.toEqual(GOOD);
    const [request] = provider.calls;
    expect(request.prompt).toContain("Propuestas");
    expect(request.prompt).toContain(`\`${CRITIC_TOOL.name}\``);
    expect(request).toMatchObject({ model: AI_MODEL, effort: "low", maxTokens: 8000 });
    expect(request.timeoutMs).toBeUndefined();
    expect(runs).toEqual([
      {
        step: "critico",
        model: AI_MODEL,
        input_tokens: 1000,
        output_tokens: 500,
        cost_usd: CALL_COST,
        status: "ok",
        duration_ms: expect.any(Number),
      },
    ]);
  });

  it("una negativa sin respaldo posible no se repite, se cobra y deja la nota con la categoría", async () => {
    const { runs, provider, budget, deps } = setup(() => refusal("reasoning_extraction"));
    await expect(runStep(deps, "critico", CALL)).rejects.toThrow(
      new StopRun(
        "La IA no quiso responder (categoría reasoning_extraction) en el paso «critico»."
      )
    );
    expect(provider.calls).toHaveLength(1);
    expect(runs).toEqual([
      expect.objectContaining({ status: "fallido", cost_usd: CALL_COST }),
    ]);
    expect(budget.spent).toBe(CALL_COST);
    // Sin categoría sí se repite en el respaldo (la guía no la excluye); si
    // también se niega, la nota lo dice.
    const unnamed = setup(() => refusal(null));
    await expect(runStep(unnamed.deps, "guion", CALL)).rejects.toThrow(
      /\(sin categoría\)/
    );
    expect(unnamed.provider.calls.map((r) => r.model)).toEqual([
      AI_MODEL,
      FALLBACK_MODEL,
    ]);
  });

  it("una respuesta cortada no se reintenta", async () => {
    const { provider, deps } = setup(() => ({ kind: "truncated" }));
    await expect(runStep(deps, "critico", CALL)).rejects.toThrow(
      "Respuesta cortada: la IA llegó al tope de 8000 tokens en el paso «critico»."
    );
    expect(provider.calls).toHaveLength(1);
  });

  it("sin la herramienta se reintenta una vez y cada intento se cobra", async () => {
    const { runs, provider, budget, deps } = setup((_r, n) =>
      n === 1 ? NO_TOOL : tool(GOOD)
    );
    await expect(runStep(deps, "critico", CALL)).resolves.toEqual(GOOD);
    expect(provider.calls[1].prompt).toContain(
      "La respuesta anterior no llamó a la herramienta"
    );
    expect(runs.map((r) => `${r.step}:${r.status}`)).toEqual([
      "critico:fallido",
      "critico_reintento:ok",
    ]);
    expect(runs.every((r) => r.cost_usd === CALL_COST)).toBe(true);
    expect(budget.spent).toBeCloseTo(2 * CALL_COST, 12);
  });

  it("si vuelve a faltar la herramienta, falla con la nota", async () => {
    const { provider, deps } = setup(() => NO_TOOL);
    await expect(runStep(deps, "critico", CALL)).rejects.toThrow(
      `La IA respondió sin la herramienta ${CRITIC_TOOL.name} en el paso «critico».`
    );
    expect(provider.calls).toHaveLength(2);
  });

  it("fuera del esquema también se reintenta, citando el problema", async () => {
    const bad = { verdicts: [verdict(0, 11)] };
    const { provider, deps } = setup((_r, n) => tool(n === 1 ? bad : GOOD));
    await expect(runStep(deps, "critico", CALL)).resolves.toEqual(GOOD);
    expect(provider.calls[1].prompt).toContain(
      "entrada.verdicts[0].total es mayor que 10"
    );
  });

  it("las mayúsculas de un valor de lista se corrigen sin gastar un reintento", async () => {
    const shouted = { verdicts: [verdict(0, 8, { verdict: "Mostrar" })] };
    const { provider, deps } = setup(() => tool(shouted));
    await expect(runStep(deps, "critico", CALL)).resolves.toEqual(GOOD);
    expect(provider.calls).toHaveLength(1);
  });

  it("si el costo no se conoce, se anota el peor caso; un error del proveedor no cuesta", async () => {
    const lost = setup(() => new AiUnknownCost("La llamada a la IA se cortó por tiempo"));
    await expect(runStep(lost.deps, "critico", CALL)).rejects.toThrow(
      "La llamada a la IA se cortó por tiempo en el paso «critico»."
    );
    const worst = worstCaseUsd(AI_MODEL, charsOf(lost.provider.calls[0]), CALL.maxTokens);
    // A la base va hacia arriba (6 decimales); la cuenta local, tal cual.
    expect(lost.runs).toEqual([
      expect.objectContaining({ status: "fallido", cost_usd: ledgerUsd(worst) }),
    ]);
    expect(lost.budget.spent).toBe(worst);
    const failed = setup(() => new Error("Anthropic: HTTP 529"));
    await expect(runStep(failed.deps, "critico", CALL)).rejects.toThrow(
      "Falló la llamada critico: Anthropic: HTTP 529"
    );
    expect(failed.runs).toEqual([
      expect.objectContaining({ status: "fallido", cost_usd: 0 }),
    ]);
  });

  it("un uso ilegible se anota a su peor caso", async () => {
    const odd = scripted(() => tool(GOOD));
    const complete = odd.complete.bind(odd);
    odd.complete = async (request) => ({
      ...(await complete(request)),
      attempts: [{ model: AI_MODEL, usage: { inputTokens: -1, outputTokens: 5 } }],
    });
    const budget = createBudget(5, 0);
    await runStep({ provider: odd, budget }, "critico", CALL);
    expect(budget.spent).toBe(
      worstCaseUsd(AI_MODEL, charsOf(odd.calls[0]), CALL.maxTokens)
    );
  });

  it("el peor caso cuenta el sistema, el prompt con la instrucción y la herramienta", async () => {
    const probe = setup(() => tool(GOOD));
    await runStep(probe.deps, "critico", CALL);
    const worst = worstCaseUsd(
      AI_MODEL,
      charsOf(probe.provider.calls[0]),
      CALL.maxTokens
    );
    const tight = scripted(() => tool(GOOD));
    const blocked = createBudget(5, 0, worst - 1e-9);
    await expect(
      runStep({ provider: tight, budget: blocked }, "critico", CALL)
    ).rejects.toThrow(/tope por llamada/);
    expect(tight.calls).toHaveLength(0);
    const enough = createBudget(5, 0, worst + 1e-9);
    await expect(
      runStep({ provider: tight, budget: enough }, "critico", CALL)
    ).resolves.toEqual(GOOD);
  });
});
