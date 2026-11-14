import { describe, expect, it } from "vitest";
import { BudgetExceeded, createBudget } from "@/lib/ai/budget";
import { buildPayload, type BoardPost } from "@/lib/ai/payload";
import { criticCall } from "@/lib/ai/critic";
import {
  AI_MODEL,
  costUsd,
  FALLBACK_MODEL,
  ledgerUsd,
  STEP_SETTINGS,
  worstCaseUsd,
  type AiUsage,
} from "@/lib/ai/models";
import { AiUnknownCost, type AiProvider, type AiRequest } from "@/lib/ai/provider";
import {
  runStep,
  stepWorstCaseUsd,
  StopRun,
  type RunRecord,
  type StepDeps,
} from "@/lib/ai/run-step";
import { REWRITE_TOOL, type Proposal } from "@/lib/ai/schemas";
import { requestVariant } from "@/lib/ai/variant";
import {
  CALL,
  CALL_COST,
  charsOf,
  GOOD,
  NO_TOOL,
  refusal,
  setup,
  tool,
  verdict,
} from "./ia-proveedor-falso";

/**
 * La reserva en la base y lo que se le manda (docs/16 §8, revisión del
 * 2026-10-15): antes de cada llamada se reserva su peor caso (`ai_reserve`) y
 * el registro la cierra (`ai_log_run`), también cuando la llamada falla; el
 * respaldo reserva el suyo; los montos van hacia arriba con 6 decimales como
 * mucho (los precios de la caché dan 7 u 8); y la variante reserva también
 * el peor caso de su crítico. Base falsa en memoria; sin red ni costo.
 */

/**
 * Una base falsa: reserva si cabe en `cap` la llamada más la parte de su
 * crítico, como `ai_reserve`, y cierra con `ai_log_run` (que suelta las dos
 * y anota el costo real).
 */
function ledger(cap: number, spentBefore = 0) {
  type Hold = { step: string; model: string; usd: number; followup_usd?: number };
  const holds: (Hold & { id: string })[] = [];
  const runs: RunRecord[] = [];
  let spent = spentBefore;
  const held = (h: Hold | undefined) => (h ? h.usd + (h.followup_usd ?? 0) : 0);
  const deps: Pick<StepDeps, "reserve" | "onRun"> = {
    async reserve(hold) {
      if (spent + held(hold) > cap) throw new BudgetExceeded("weekly", "tope de la base");
      spent += held(hold);
      const id = `reserva-${holds.length + 1}`;
      holds.push({ ...hold, id });
      return { id };
    },
    async onRun(run) {
      runs.push(run);
      spent += run.cost_usd - held(holds.find((h) => h.id === run.reservation_id));
      return { spent };
    },
  };
  /** Otra invocación que reserva a la vez (el cron y un botón). */
  const other = (usd: number) => deps.reserve!({ step: "otra", model: AI_MODEL, usd });
  return { holds, runs, deps, other, spentNow: () => spent };
}

/** Lo que acepta la base sin perder nada: un número con 6 decimales como mucho. */
const LEDGER_AMOUNT = /^\d+(\.\d{1,6})?$/;

describe("la reserva en la base", () => {
  it("reserva el peor caso de cada llamada antes de hacerla y el registro la cierra", async () => {
    const db = ledger(5);
    const { provider, budget, deps } = setup(() => tool(GOOD), undefined, db.deps);
    await runStep(deps, "critico", CALL);
    const worst = worstCaseUsd(AI_MODEL, charsOf(provider.calls[0]), CALL.maxTokens);
    expect(db.holds).toEqual([
      { step: "critico", model: AI_MODEL, usd: ledgerUsd(worst), id: "reserva-1" },
    ]);
    expect(db.runs).toEqual([
      expect.objectContaining({ step: "critico", reservation_id: "reserva-1" }),
    ]);
    // Lo gastado según la base manda en la cuenta local.
    expect(db.spentNow()).toBeCloseTo(CALL_COST, 12);
    expect(budget.spent).toBeCloseTo(CALL_COST, 12);
  });

  it("si la base dice que no cabe (otra invocación ya gastó), no se llama", async () => {
    const db = ledger(1, 0.95);
    const { provider, deps } = setup(() => tool(GOOD), undefined, db.deps);
    await expect(runStep(deps, "critico", CALL)).rejects.toMatchObject({
      message: "tope de la base",
      kind: "tope",
    });
    expect(provider.calls).toHaveLength(0);
    expect(db.runs).toEqual([
      expect.objectContaining({ step: "critico", status: "tope", cost_usd: 0 }),
    ]);
  });

  it("si la base no responde, el paso se detiene sin gastar y el motivo es el registro", async () => {
    const { provider, deps } = setup(() => tool(GOOD), undefined, {
      reserve: async () => {
        throw new Error("sin conexión con la base");
      },
    });
    await expect(runStep(deps, "critico", CALL)).rejects.toMatchObject({
      message:
        "No se pudo reservar el gasto del paso «critico»: sin conexión con la base",
      kind: "registro",
    });
    expect(provider.calls).toHaveLength(0);
  });

  it("si no se puede anotar la corrida, el paso se detiene y el motivo es el registro", async () => {
    const { deps } = setup(() => tool(GOOD), undefined, {
      onRun: () => {
        throw new Error("ai_log_run: Datos de la corrida no válidos.");
      },
    });
    const err = await runStep(deps, "critico", CALL).catch((e: unknown) => e);
    expect(err).toBeInstanceOf(StopRun);
    expect(err).toMatchObject({
      kind: "registro",
      message:
        "No se pudo anotar el gasto de la IA: ai_log_run: Datos de la corrida no válidos.",
    });
  });

  it("un error del proveedor o un costo desconocido también cierran la reserva", async () => {
    const failed = ledger(5);
    const http = setup(() => new Error("Anthropic: HTTP 529"), undefined, failed.deps);
    await expect(runStep(http.deps, "critico", CALL)).rejects.toThrow(/HTTP 529/);
    expect(failed.runs).toEqual([
      expect.objectContaining({
        status: "fallido",
        cost_usd: 0,
        reservation_id: "reserva-1",
      }),
    ]);
    // La reserva quedó cerrada a 0: no bloquea el tope el resto de la semana.
    expect(failed.spentNow()).toBe(0);
    const lost = ledger(5);
    const cut = setup(() => new AiUnknownCost("Se cortó"), undefined, lost.deps);
    await expect(runStep(cut.deps, "critico", CALL)).rejects.toThrow(/Se cortó/);
    const worst = worstCaseUsd(AI_MODEL, charsOf(cut.provider.calls[0]), CALL.maxTokens);
    expect(lost.runs).toEqual([
      expect.objectContaining({
        status: "fallido",
        cost_usd: ledgerUsd(worst),
        reservation_id: "reserva-1",
      }),
    ]);
  });

  it("el respaldo reserva su propio peor caso, en el modelo de respaldo, y lo cierra", async () => {
    const db = ledger(5);
    const { provider, deps } = setup(
      (_r, n) => (n === 1 ? refusal("bio") : tool(GOOD)),
      undefined,
      db.deps
    );
    await runStep(deps, "critico", CALL);
    const chars = charsOf(provider.calls[1]);
    expect(db.holds.map(({ step, model }) => `${step}:${model}`)).toEqual([
      `critico:${AI_MODEL}`,
      `critico_respaldo:${FALLBACK_MODEL}`,
    ]);
    expect(db.holds[1].usd).toBe(
      ledgerUsd(worstCaseUsd(FALLBACK_MODEL, chars, CALL.maxTokens))
    );
    expect(db.runs.map((r) => r.reservation_id)).toEqual(["reserva-1", "reserva-2"]);
  });

  it("lo gastado que devuelve la base sube la cuenta local; nunca la baja", async () => {
    const { budget, deps } = setup(() => tool(GOOD), undefined, {
      onRun: () => ({ spent: 0.7 }),
    });
    await runStep(deps, "critico", CALL);
    expect(budget.spent).toBe(0.7);
    budget.sync(0.1);
    budget.sync(Number.NaN);
    expect(budget.spent).toBe(0.7);
  });

  it("cada llamada tiene su límite de tiempo aunque no haya hora límite", async () => {
    const { provider, deps } = setup(() => tool(GOOD), undefined, {
      callTimeoutMs: 240_000,
    });
    await runStep(deps, "critico", CALL);
    expect(provider.calls[0].timeoutMs).toBe(240_000);
  });
});

describe("los montos que van a la base", () => {
  it("hacia arriba y con 6 decimales como mucho", () => {
    expect(ledgerUsd(0.30625625)).toBe(0.306257);
    expect(ledgerUsd(0.0520642)).toBe(0.052065);
    expect(ledgerUsd(0.014)).toBe(0.014);
    expect(ledgerUsd(0)).toBe(0);
    expect(ledgerUsd(1e-9)).toBe(0.000001);
    for (const usd of [0.30625625, 0.0520642, 0.2562625, 0.0437204, 1 / 3, 0.1 + 0.2]) {
      expect(ledgerUsd(usd)).toBeGreaterThanOrEqual(usd);
      expect(JSON.stringify(ledgerUsd(usd))).toMatch(LEDGER_AMOUNT);
    }
  });

  it("con lectura de caché en Opus 5.5 y con el respaldo (escritura a 6,25), lo que se manda cabe y no queda corto", async () => {
    // Un crítico_2 que lee de la caché lo que escribió el primero (0,20 por millón).
    const cached: AiUsage = {
      inputTokens: 300,
      cacheReadTokens: 4321,
      outputTokens: 2500,
    };
    const real = costUsd(AI_MODEL, cached);
    expect(JSON.stringify(real)).not.toMatch(LEDGER_AMOUNT); // 0.0520642: 7 decimales
    const db = ledger(5);
    const provider: AiProvider & { calls: AiRequest[] } = {
      calls: [],
      async complete(request) {
        provider.calls.push(request);
        if (provider.calls.length === 1)
          return {
            outcome: refusal("bio"),
            model: request.model,
            attempts: [{ model: request.model, usage: cached }],
          };
        // El respaldo escribe la caché a 6,25 por millón.
        const fresh: AiUsage = {
          inputTokens: 13,
          cacheWriteTokens: 9001,
          outputTokens: 1999,
        };
        return {
          outcome: tool(GOOD),
          model: request.model,
          attempts: [{ model: request.model, usage: fresh }],
        };
      },
    };
    await runStep({ provider, budget: createBudget(5, 0), ...db.deps }, "critico_2", {
      ...CALL,
      // Un prompt de 20 001 caracteres: el peor caso en Opus 5 tiene 8 decimales.
      prompt: "x".repeat(20_001),
    });
    for (const hold of db.holds) {
      expect(JSON.stringify(hold.usd)).toMatch(LEDGER_AMOUNT);
    }
    const respaldoWorst = worstCaseUsd(
      FALLBACK_MODEL,
      charsOf(provider.calls[1]),
      CALL.maxTokens
    );
    expect(db.holds[1].usd).toBeGreaterThanOrEqual(respaldoWorst);
    expect(db.runs[0].cost_usd).toBeGreaterThanOrEqual(real);
    for (const run of db.runs)
      expect(JSON.stringify(run.cost_usd)).toMatch(LEDGER_AMOUNT);
  });
});

describe("la variante reserva también su crítico", () => {
  const post = (id: string, comments: number): BoardPost => ({
    id,
    competitor: "competidor-1",
    platform: "instagram",
    is_own: false,
    post_type: "video_corto",
    published_at: "2026-10-05T19:00:00-05:00",
    views: 1000,
    likes: 100,
    comments,
    shares: null,
    saves: null,
    topic: "proceso",
    hook_type: "pregunta",
    tone: "cercano",
    engagement: 200 + 3 * comments,
    is_outlier: false,
    caption_public: "¿Con o sin ají?",
  });
  const { payload, refs } = buildPayload({
    weekStart: "2026-10-12",
    profile: "Perfil de prueba",
    posts: [post("a", 120)],
    dishes: [],
    coverage: [],
  });
  const original: Proposal = {
    title: "Original",
    format: "video_corto",
    pillar: "proceso",
    hook: "Pregunta",
    script_outline: ["a", "b"],
    cta: "¿Con o sin ají?",
    best_time: "viernes 19h",
    effort: "bajo",
    menu_item: null,
    business_reason: "Plato con margen",
    why: ["porque sí"],
    evidence: [{ post_ref: "p01", metric: "comments", value: 120 }],
    success_metric: "comentarios",
    // D85 (docs/09): el esquema estricto exige la red y el texto listo para pegar.
    platforms: ["instagram"],
    post_text: "¿Con o sin ají? Cuéntanos en comentarios. #quito",
  };
  const SKILLS = { strategist: "estratega", critic: "crítico", scripts: "guiones" };
  /** La variante y su crítico; `during` corre mientras la IA escribe la variante. */
  const answer = (during?: () => Promise<unknown>) => async (request: AiRequest) => {
    if (request.tool.name === REWRITE_TOOL.name) {
      await during?.();
      return tool({ proposals: [{ ...original, title: "Variante" }] });
    }
    return tool({ verdicts: [verdict(0, 8)] });
  };
  function providerOf(reply: (request: AiRequest) => Promise<ReturnType<typeof tool>>) {
    const calls: AiRequest[] = [];
    const provider: AiProvider = {
      async complete(request) {
        calls.push(request);
        return {
          outcome: await reply(request),
          model: request.model,
          attempts: [
            { model: request.model, usage: { inputTokens: 1000, outputTokens: 500 } },
          ],
        };
      },
    };
    return { provider, calls };
  }

  /** Los peores casos de la variante y de su crítico, con una corrida de prueba. */
  async function worstCases() {
    const { provider, calls } = providerOf(answer());
    await requestVariant({
      provider,
      budget: createBudget(100, 0),
      skills: SKILLS,
      payload,
      refs,
      proposal: original,
    });
    return {
      variant: worstCaseUsd(AI_MODEL, charsOf(calls[0]), STEP_SETTINGS.variant.maxTokens),
      critic: stepWorstCaseUsd(criticCall(SKILLS, payload, [original])),
    };
  }

  it("otra invocación que reserva mientras se escribe la variante choca con el tope, no el crítico", async () => {
    const worst = await worstCases();
    const cap = 1;
    const db = ledger(cap);
    let otherResult: unknown = null;
    const { provider } = providerOf(
      answer(async () => {
        // Cabría si la reserva de la variante no incluyera a su crítico.
        otherResult = await db
          .other(cap - worst.variant - worst.critic / 2)
          .catch((e: unknown) => e);
      })
    );
    const result = await requestVariant({
      provider,
      budget: createBudget(cap, 0),
      ...db.deps,
      skills: SKILLS,
      payload,
      refs,
      proposal: original,
    });
    expect(result.ok).toBe(true);
    expect(otherResult).toBeInstanceOf(BudgetExceeded);
    // La parte del crítico va aparte: si la reserva quedara huérfana, la base
    // la deja de contar (ese crítico nunca corrió); la de la variante, no.
    expect(db.holds[0]).toEqual({
      id: "reserva-1",
      step: "variante",
      model: AI_MODEL,
      usd: ledgerUsd(worst.variant),
      followup_usd: ledgerUsd(worst.critic),
    });
    // El crítico reserva solo lo suyo, sin parte de otro.
    expect(db.holds[1]).toMatchObject({ step: "critico_variante" });
    expect(db.holds[1].followup_usd).toBeUndefined();
  });

  it("un paso sin crítico en dinero (el resumen solo deja tiempo) no aparta parte del crítico", async () => {
    const db = ledger(5);
    const { deps } = setup(() => tool(GOOD), undefined, db.deps);
    await runStep(deps, "critico", { ...CALL, followUp: { ms: 30_000 } });
    expect(db.holds).toHaveLength(1);
    expect(db.holds[0].followup_usd).toBeUndefined();
  });

  it("si otra invocación gasta justo entre la variante y su crítico, el motivo es el tope y el tope no se pasa", async () => {
    const cap = 1;
    const db = ledger(cap);
    const { provider } = providerOf(answer());
    const onRun = db.deps.onRun!;
    const result = await requestVariant({
      provider,
      budget: createBudget(cap, 0),
      ...db.deps,
      // Al anotar la variante se libera el lugar del crítico y otra invocación lo toma.
      onRun: async (run) => {
        const logged = await onRun(run);
        if (run.step === "variante") await db.other(cap - db.spentNow() - 1e-9);
        return logged;
      },
      skills: SKILLS,
      payload,
      refs,
      proposal: original,
    });
    expect(result).toMatchObject({ ok: false, reason: "tope" });
    expect(db.spentNow()).toBeLessThanOrEqual(cap);
  });

  it("el reintento de la variante también deja lugar a su crítico", async () => {
    const worst = await worstCases();
    let n = 0;
    const provider: AiProvider = {
      async complete(request) {
        n += 1;
        return {
          outcome: n === 1 ? NO_TOOL : tool({ proposals: [original] }),
          model: request.model,
          attempts: [
            { model: request.model, usage: { inputTokens: 1000, outputTokens: 500 } },
          ],
        };
      },
    };
    const runs: RunRecord[] = [];
    // Cabe la variante con su crítico; después del primer intento (pagado), el
    // reintento con el crítico ya no.
    const result = await requestVariant({
      provider,
      budget: createBudget(worst.variant + worst.critic + CALL_COST / 2, 0),
      onRun: (r) => void runs.push(r),
      skills: SKILLS,
      payload,
      refs,
      proposal: original,
    });
    expect(result).toMatchObject({ ok: false, reason: "tope" });
    expect(runs.map((r) => `${r.step}:${r.status}`)).toEqual([
      "variante:fallido",
      "variante_reintento:tope",
    ]);
    expect(n).toBe(1);
  });
});
