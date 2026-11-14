import { describe, expect, it } from "vitest";
import { runWeeklyBrief } from "@/lib/ai/brief";
import { BudgetExceeded, createBudget } from "@/lib/ai/budget";
import {
  AI_MODEL,
  attemptsCostUsd,
  costUsd,
  estimateInputTokens,
  FALLBACK_MODEL,
  MAX_PRICE_PER_MTOK,
  PER_CALL_CAP_USD,
  PRICES_PER_MTOK,
  STEP_SETTINGS,
  worstCaseUsd,
} from "@/lib/ai/models";
import { buildPayload, type BoardPost } from "@/lib/ai/payload";
import type { AiRequest } from "@/lib/ai/provider";
import { writeScript } from "@/lib/ai/scripts";
import { simulatedProvider } from "@/lib/ai/simulated";
import { loadSkillTexts } from "@/lib/ai/skills";
import { buildSkills } from "@/lib/ai/skills-pure";
import { toolDefinition } from "@/lib/ai/tool-schema";
import { requestVariant } from "@/lib/ai/variant";
import { EDGE_RUN_BUDGET_MS } from "@/lib/ai/weekly";

/**
 * Precios, costo real y peor caso de la IA semanal (docs/16 §8 y §11,
 * arreglo del 2026-10-15): la entrada se cobra por partes y cada llamada al
 * precio de su modelo; el peor caso de una llamada (un solo intento, sin
 * respaldo en el servidor) es una cota real; los topes frenan ante la duda;
 * y cada paso cabe en el tope por llamada con una semana cargada, también
 * en el modelo de respaldo. Sin red ni costo.
 */
const M = 1_000_000;
const MAX_TOKENS_WITHOUT_STREAMING = 16_000;

describe("precios y costo real", () => {
  it("los precios son los de docs/16 §11, con la caché y los modelos del respaldo", () => {
    expect(PRICES_PER_MTOK[AI_MODEL]).toEqual({
      input: 4,
      output: 20,
      cacheWrite: 5,
      cacheRead: 0.2,
    });
    const fallback = { input: 5, output: 25, cacheWrite: 6.25, cacheRead: 0.5 };
    expect(PRICES_PER_MTOK["claude-opus-5"]).toEqual(fallback);
    expect(PRICES_PER_MTOK["claude-opus-4-8"]).toEqual(fallback);
    expect(MAX_PRICE_PER_MTOK).toEqual(fallback);
  });

  it("la entrada se cobra por partes: normal, escritura y lectura de caché", () => {
    expect(costUsd(AI_MODEL, { inputTokens: M, outputTokens: 100_000 })).toBe(6);
    expect(
      costUsd(AI_MODEL, {
        inputTokens: M,
        cacheWriteTokens: M,
        cacheReadTokens: M,
        outputTokens: M,
      })
    ).toBeCloseTo(4 + 5 + 0.2 + 20, 10);
    // Antes la lectura de caché se cobraba como entrada normal (4 USD por millón).
    expect(
      costUsd(AI_MODEL, { inputTokens: 0, cacheReadTokens: M, outputTokens: 0 })
    ).toBeCloseTo(0.2, 10);
  });

  it("un modelo desconocido se cobra al precio más caro conocido; un conteo inválido no tiene costo conocido", () => {
    expect(costUsd("claude-desconocido", { inputTokens: M, outputTokens: 0 })).toBe(5);
    expect(costUsd("simulado", { inputTokens: 0, outputTokens: 0 })).toBe(0);
    expect(costUsd(AI_MODEL, { inputTokens: -1, outputTokens: 0 })).toBeNaN();
    expect(costUsd(AI_MODEL, { inputTokens: 1, outputTokens: Number.NaN })).toBeNaN();
    expect(
      costUsd(AI_MODEL, { inputTokens: 1, outputTokens: 1, cacheReadTokens: Infinity })
    ).toBeNaN();
  });

  it("si el proveedor informa varios intentos, se suman, cada uno al precio de su modelo", () => {
    const usage = { inputTokens: 1000, cacheWriteTokens: 2000, outputTokens: 500 };
    expect(
      attemptsCostUsd([
        { model: AI_MODEL, usage: { ...usage, outputTokens: 0 } },
        { model: "claude-opus-4-8", usage },
      ])
    ).toBeCloseTo(
      (1000 * 4 + 2000 * 5) / M + (1000 * 5 + 2000 * 6.25 + 500 * 25) / M,
      12
    );
  });
});

describe("peor caso y topes", () => {
  it("el peor caso estima la entrada con margen y la cobra como escritura de caché, al precio del modelo que se llama", () => {
    // 2500 caracteres son 1000 tokens, más 1000 por el texto de la herramienta.
    expect(estimateInputTokens(2500)).toBe(2000);
    expect(estimateInputTokens(2501)).toBe(2001);
    expect(worstCaseUsd(AI_MODEL, 2500, 1000)).toBeCloseTo(
      (2000 * 5 + 1000 * 20) / M,
      12
    );
    expect(worstCaseUsd(FALLBACK_MODEL, 2500, 1000)).toBeCloseTo(
      (2000 * 6.25 + 1000 * 25) / M,
      12
    );
    expect(worstCaseUsd("claude-desconocido", 2500, 1000)).toBe(
      worstCaseUsd(FALLBACK_MODEL, 2500, 1000)
    );
  });

  it("corta por llamada y por semana antes de gastar", () => {
    const budget = createBudget(1, 0.9);
    expect(() => budget.assertCanCall(AI_MODEL, 3_000_000, 1000)).toThrow(BudgetExceeded);
    expect(() => budget.assertCanCall(AI_MODEL, 30_000, 4000)).toThrow(/tope semanal/);
    expect(() => budget.assertRoom(0.2)).toThrow(/tope semanal/);
    expect(() => budget.assertRoom(0.1)).not.toThrow();
    const roomy = createBudget(5, 0);
    expect(roomy.assertCanCall(AI_MODEL, 30_000, 4000)).toBeCloseTo(
      worstCaseUsd(AI_MODEL, 30_000, 4000),
      12
    );
    roomy.record(
      [{ model: AI_MODEL, usage: { inputTokens: 10_000, outputTokens: 2000 } }],
      1
    );
    expect(roomy.spent).toBeCloseTo(0.08, 5);
    expect(roomy.charge(0.1)).toBe(0.1);
    expect(roomy.spent).toBeCloseTo(0.18, 5);
    // Un costo que no se puede calcular se anota a su peor caso.
    expect(
      roomy.record(
        [{ model: AI_MODEL, usage: { inputTokens: -5, outputTokens: 0 } }],
        0.3
      )
    ).toBe(0.3);
    expect(roomy.spent).toBeCloseTo(0.48, 5);
  });

  it("ante la duda frena: un tope o un gasto que no son números válidos no dejan llamar", () => {
    for (const [cap, spent] of [
      [Number.NaN, 0],
      [1, Number.NaN],
      [Infinity, 0],
      [1, -0.5],
    ]) {
      const budget = createBudget(cap, spent);
      expect(() => budget.assertCanCall(AI_MODEL, 100, 10), `${cap}/${spent}`).toThrow(
        /no son números válidos/
      );
    }
    const poisoned = createBudget(1, 0);
    poisoned.charge(Number.NaN);
    expect(() => poisoned.assertCanCall(AI_MODEL, 100, 10)).toThrow(/tope semanal/);
  });
});

describe("cómo se llama en cada paso", () => {
  it("cada paso tiene un mínimo de tiempo para empezar, y el lunes caben el resumen y su crítico", () => {
    for (const settings of Object.values(STEP_SETTINGS))
      expect(settings.minStartMs).toBeGreaterThan(0);
    expect(
      STEP_SETTINGS.brief.minStartMs + STEP_SETTINGS.critic.minStartMs
    ).toBeLessThanOrEqual(EDGE_RUN_BUDGET_MS);
    expect(
      STEP_SETTINGS.variant.minStartMs + STEP_SETTINGS.critic.minStartMs
    ).toBeLessThanOrEqual(EDGE_RUN_BUDGET_MS);
  });

  it("esfuerzo bajo en la invocación de los lunes, medio en guion y variante", () => {
    expect(STEP_SETTINGS.brief.effort).toBe("low");
    expect(STEP_SETTINGS.critic.effort).toBe("low");
    expect(STEP_SETTINGS.rewrite.effort).toBe("low");
    expect(STEP_SETTINGS.script.effort).toBe("medium");
    expect(STEP_SETTINGS.variant.effort).toBe("medium");
    for (const settings of Object.values(STEP_SETTINGS))
      expect(settings.maxTokens).toBeLessThanOrEqual(MAX_TOKENS_WITHOUT_STREAMING);
  });
});

describe("cada paso cabe en el tope por llamada con una semana cargada", () => {
  const texts = loadSkillTexts(process.cwd());
  const skills = buildSkills(texts, texts.businessProfile);
  const CAPTION = "Texto público de la marca con el plato del día. "
    .repeat(9)
    .slice(0, 400);
  const POSTS = 60;
  const post = (i: number): BoardPost => ({
    id: `post-${i}`,
    competitor: `marca-${i % 8}`,
    platform: "instagram",
    is_own: i % 10 === 0,
    post_type: "video_corto",
    published_at: "2026-10-07T18:00:00+00:00",
    views: 1000 + i,
    likes: 50 + i,
    comments: 5 + i,
    shares: null,
    saves: null,
    topic: "producto",
    hook_type: "pregunta",
    tone: "cercano",
    engagement: 100 + i,
    is_outlier: i % 7 === 0,
    caption_public: CAPTION,
  });
  const chars = (r: AiRequest) =>
    r.system.length + r.prompt.length + JSON.stringify(toolDefinition(r.tool)).length;

  it("resumen, crítico, guion y variante con 60 publicaciones de texto mediano, también en el respaldo", async () => {
    const { payload, refs } = buildPayload({
      weekStart: "2026-10-12",
      profile: texts.businessProfile,
      posts: Array.from({ length: POSTS }, (_, i) => post(i)),
      dishes: [{ menu_item_id: "m1", name: "Oveja Negra", units: 9, revenue: 81 }],
      coverage: [],
    });
    const provider = simulatedProvider(payload);
    // Con el tope por llamada de siempre: si un paso no cupiera, se detendría con «tope».
    const budget = createBudget(100, 0);
    const deps = { provider, budget, skills, payload, refs };
    const week = await runWeeklyBrief(deps);
    expect(week.status).toBe("listo");
    expect(await writeScript({ ...deps, proposal: week.proposals[0] })).toMatchObject({
      ok: true,
    });
    const variant = await requestVariant({ ...deps, proposal: week.proposals[0] });
    expect(variant.ok).toBe(true);
    for (const request of provider.calls) {
      // Si la llamada se negara, la de respaldo (más cara) también tiene que caber.
      for (const model of [AI_MODEL, FALLBACK_MODEL])
        expect(
          worstCaseUsd(model, chars(request), request.maxTokens)
        ).toBeLessThanOrEqual(PER_CALL_CAP_USD);
    }
    // La reescritura lleva lo mismo que la variante y hasta tres propuestas más.
    const variantCall = provider.calls.find((r) => r.prompt.includes("variante"));
    const extra = 3 * JSON.stringify(week.proposals[0]).length;
    for (const model of [AI_MODEL, FALLBACK_MODEL])
      expect(
        worstCaseUsd(model, chars(variantCall!) + extra, STEP_SETTINGS.rewrite.maxTokens)
      ).toBeLessThanOrEqual(PER_CALL_CAP_USD);
  });
});
