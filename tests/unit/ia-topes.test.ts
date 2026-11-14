import { describe, expect, it } from "vitest";
import { aiSettingsFrom } from "@/lib/ai-settings-pure";
import { runWeeklyBrief } from "@/lib/ai/brief";
import { BudgetExceeded, createBudget } from "@/lib/ai/budget";
import { dbLedger, type LedgerRpc } from "@/lib/ai/ledger";
import { AI_MODEL, PER_CALL_CAP_USD } from "@/lib/ai/models";
import { refsFromPayload } from "@/lib/ai/payload";
import { runStep, StopRun, type RunRecord } from "@/lib/ai/run-step";
import { loadSkillTexts } from "@/lib/ai/skills";
import { buildSkills } from "@/lib/ai/skills-pure";
import { simulatedProvider } from "@/lib/ai/simulated";
import { requestVariant } from "@/lib/ai/variant";
import { prepareWeek, runWeek, type WeekInput } from "@/lib/ai/weekly";
import { CALL, GOOD, setup, tool } from "./ia-proveedor-falso";

/**
 * Fila 1.8 del plan de la fase 2 («IA: topes», docs/16 §8 y §11): el tope
 * mensual (6 USD) frena aunque quepa la semana, también en la cuenta local
 * de una invocación; si se pasan los dos, se dice el mensual (el que no se
 * libera el lunes), como `ai_reserve`; toda corrida que se frena (un tope o
 * un paso que no empieza por tiempo) o no sirve deja su motivo legible en
 * `note`, que llega a `ai_runs.note` por `ai_log_run`, también la semana que
 * queda «fallido» sin llamar a la IA; y el formulario de Configuración manda
 * solo lo que la base conoce. Sin red ni costo.
 */

const POST_ID = "11111111-1111-4111-8111-111111111111";
/** Una publicación del tablero (`ai_week_input`), pública y sin datos personales. */
const boardPost = (id: string, comments: number) => ({
  id,
  competitor: "Marca",
  platform: "instagram",
  is_own: false,
  post_type: "video_corto",
  published_at: "2026-10-07T18:00:00+00:00",
  views: 1000,
  likes: 50,
  comments,
  shares: null,
  saves: null,
  topic: "producto",
  hook_type: "pregunta",
  tone: "cercano",
  engagement: 100 + comments,
  is_outlier: false,
  caption_public: "Una publicación pública",
});

describe("el tope mensual en la cuenta local", () => {
  it("frena aunque quepa la semana, y dice que fue el mensual", () => {
    const budget = createBudget(1.5, 0, PER_CALL_CAP_USD, { capUsd: 6, spentUsd: 5.9 });
    expect(budget.monthlyCap).toBe(6);
    expect(budget.monthSpent).toBe(5.9);
    expect(() => budget.assertRoom(0.05)).not.toThrow();
    const err = (() => {
      try {
        budget.assertRoom(0.2);
      } catch (e) {
        return e;
      }
    })();
    expect(err).toBeInstanceOf(BudgetExceeded);
    expect(err).toMatchObject({ kind: "monthly" });
    expect((err as Error).message).toBe(
      "Se pasaría el tope mensual: llevado 5.900 + hasta 0.200 > 6 USD."
    );
  });

  it("si se pasan los dos, dice el mensual; si solo la semana, el semanal", () => {
    const both = createBudget(1, 0.95, PER_CALL_CAP_USD, { capUsd: 6, spentUsd: 5.95 });
    expect(() => both.assertRoom(0.1)).toThrow(/tope mensual/);
    const weekOnly = createBudget(1, 0.95, PER_CALL_CAP_USD, { capUsd: 6, spentUsd: 1 });
    expect(() => weekOnly.assertRoom(0.1)).toThrow(/tope semanal/);
    // Un tope mensual menor que el semanal también manda.
    const lowMonth = createBudget(1.5, 0, PER_CALL_CAP_USD, { capUsd: 0.5, spentUsd: 0 });
    expect(() => lowMonth.assertRoom(0.6)).toThrow(/tope mensual/);
  });

  it("lo que se gasta cuenta en la semana y en el mes; la base sube los dos, nunca los baja", () => {
    const budget = createBudget(1, 0.2, PER_CALL_CAP_USD, { capUsd: 6, spentUsd: 3 });
    budget.charge(0.1);
    expect(budget.spent).toBeCloseTo(0.3, 12);
    expect(budget.monthSpent).toBeCloseTo(3.1, 12);
    budget.sync(0.5, 3.4);
    expect([budget.spent, budget.monthSpent]).toEqual([0.5, 3.4]);
    budget.sync(0.1, 2);
    budget.sync(Number.NaN, Number.NaN);
    budget.sync(0.6); // una base sin el mensual: el mes queda como estaba
    expect([budget.spent, budget.monthSpent]).toEqual([0.6, 3.4]);
  });

  it("sin el mes (la evaluación, las pruebas) no hay tope mensual local", () => {
    const budget = createBudget(1, 0);
    expect(budget.monthlyCap).toBeNull();
    expect(budget.monthSpent).toBeNull();
    expect(() => budget.assertRoom(0.9)).not.toThrow();
  });

  it("ante la duda frena: un tope mensual o un gasto del mes que no son números válidos", () => {
    for (const [capUsd, spentUsd] of [
      [Number.NaN, 0],
      [6, Number.NaN],
      [Infinity, 0],
      [6, -1],
    ]) {
      const budget = createBudget(1, 0, PER_CALL_CAP_USD, { capUsd, spentUsd });
      expect(
        () => budget.assertCanCall(AI_MODEL, 100, 10),
        `${capUsd}/${spentUsd}`
      ).toThrow(/tope mensual o lo gastado en el mes no son números válidos/);
    }
  });

  it("prepareWeek arma la cuenta con el mes de la base; si llega solo uno de los dos, frena", () => {
    const base: WeekInput = {
      week_start: "2026-10-12",
      posts: [],
      sales: [],
      coverage: [],
      profile: null,
      cap: 1,
      spent: 0.1,
    };
    const withMonth = prepareWeek({ ...base, month_cap: 6, month_spent: 2 }, "perfil");
    expect([withMonth.budget.monthlyCap, withMonth.budget.monthSpent]).toEqual([6, 2]);
    expect(prepareWeek(base, "perfil").budget.monthlyCap).toBeNull();
    const half = prepareWeek({ ...base, month_cap: 6 }, "perfil");
    expect(() => half.budget.assertRoom(0.01)).toThrow(BudgetExceeded);
  });
});

describe("la nota del freno en cada corrida (ai_runs.note)", () => {
  it("un tope local se anota como «tope» con su motivo, sin llamar a la IA", async () => {
    const { runs, provider, deps } = setup(() => tool(GOOD), undefined, {
      budget: createBudget(1, 0, PER_CALL_CAP_USD, { capUsd: 0, spentUsd: 0 }),
    });
    const err = await runStep(deps, "critico", CALL).catch((e: unknown) => e);
    expect(err).toBeInstanceOf(StopRun);
    expect(err).toMatchObject({ kind: "tope" });
    expect(provider.calls).toHaveLength(0);
    expect(runs).toEqual([
      expect.objectContaining({ step: "critico", status: "tope", cost_usd: 0 }),
    ]);
    expect(runs[0].note).toMatch(/^Se pasaría el tope mensual: llevado 0\.000 \+ hasta /);
    expect(runs[0].note).toBe((err as Error).message);
  });

  it("el tope de la base (ai_reserve) llega a ai_log_run como nota, con cuál frenó", async () => {
    const calls: { fn: string; p: Record<string, unknown> }[] = [];
    const message = "Se pasaría el tope mensual: llevado 5.950 + hasta 0.231 > 6.00 USD.";
    const rpc: LedgerRpc = async (fn, { p }) => {
      calls.push({ fn, p });
      return fn === "ai_reserve"
        ? { data: { ok: false, error: "tope", cap: "mensual", message }, error: null }
        : { data: { ok: true, week_spent: 0.2, month_spent: 5.95 }, error: null };
    };
    // Con el mes en la cuenta local (como la arma prepareWeek), para ver que
    // lo que devuelve ai_log_run lo sube también.
    const { provider, deps } = setup(() => tool(GOOD), undefined, {
      ...dbLedger(rpc, "2026-10-12"),
      budget: createBudget(5, 0, PER_CALL_CAP_USD, { capUsd: 6, spentUsd: 0 }),
    });
    const err = await runStep(deps, "critico", CALL).catch((e: unknown) => e);
    expect(err).toMatchObject({ kind: "tope", message });
    expect(provider.calls).toHaveLength(0);
    expect(calls.map((c) => c.fn)).toEqual(["ai_reserve", "ai_log_run"]);
    expect(calls[1].p).toMatchObject({ step: "critico", status: "tope", note: message });
    // Lo que devuelve la base sube la cuenta local de la semana y del mes.
    expect(deps.budget.spent).toBe(0.2);
    expect(deps.budget.monthSpent).toBe(5.95);
  });

  it("un fallo del proveedor deja su motivo; una corrida que sale bien, ninguno", async () => {
    const failed = setup(() => new Error("Anthropic: HTTP 401: invalid x-api-key"));
    await expect(runStep(failed.deps, "critico", CALL)).rejects.toThrow(StopRun);
    expect(failed.runs[0]).toMatchObject({
      status: "fallido",
      note: "Falló la llamada critico: Anthropic: HTTP 401: invalid x-api-key",
    });
    const ok = setup(() => tool(GOOD));
    await runStep(ok.deps, "critico", CALL);
    expect(ok.runs[0]).toMatchObject({ status: "ok" });
    expect(ok.runs[0]).not.toHaveProperty("note");
  });

  it("el mensual agotado deja la semana fallida y el motivo en la corrida del resumen", async () => {
    const texts = loadSkillTexts(process.cwd());
    const week: WeekInput = {
      week_start: "2026-10-12",
      posts: [boardPost(POST_ID, 12)],
      sales: [],
      coverage: [],
      profile: null,
      cap: 1.5,
      spent: 0,
      month_cap: 6,
      month_spent: 6,
    };
    const prepared = prepareWeek(week, texts.businessProfile);
    const provider = simulatedProvider(prepared.payload);
    const runs: RunRecord[] = [];
    const { result } = await runWeek(prepared, week, {
      provider,
      skills: buildSkills(texts, "perfil de prueba"),
      onRun: (run) => void runs.push(run),
    });
    expect(result).toMatchObject({ status: "fallido", stopKind: "tope" });
    expect(result.note).toMatch(/tope mensual/);
    expect(provider.calls).toHaveLength(0);
    expect(runs).toEqual([
      expect.objectContaining({ step: "resumen", status: "tope", note: result.note }),
    ]);
  });

  it("la variante sin lugar en el mes dice que fue el tope, y cuál", async () => {
    const texts = loadSkillTexts(process.cwd());
    const prepared = prepareWeek(
      {
        week_start: "2026-10-12",
        posts: [],
        sales: [],
        coverage: [],
        profile: null,
        cap: 1.5,
        spent: 0,
        month_cap: 6,
        month_spent: 5.99,
      },
      texts.businessProfile
    );
    const variant = await requestVariant({
      provider: simulatedProvider(prepared.payload),
      budget: prepared.budget,
      skills: buildSkills(texts, "perfil de prueba"),
      payload: prepared.payload,
      refs: prepared.refs,
      proposal: { title: "Original" },
    });
    expect(variant).toMatchObject({ ok: false, reason: "tope" });
    expect(!variant.ok && variant.message).toMatch(
      /^No alcanza el tope de gasto de la IA para la variante y su revisión\. Se pasaría el tope mensual/
    );
  });
});

describe("una semana «fallido» sin llamar a la IA también dice por qué (fila 1.8)", () => {
  const texts = loadSkillTexts(process.cwd());
  const skills = buildSkills(texts, "perfil de prueba");
  const EMPTY_WEEK: WeekInput = {
    week_start: "2026-10-12",
    posts: [],
    sales: [],
    coverage: [],
    profile: null,
    cap: 1.5,
    spent: 0,
    month_cap: 6,
    month_spent: 0,
  };
  const NO_POSTS = "No hay publicaciones registradas en la semana: se omitió la IA.";

  it("sin publicaciones (el cron del lunes con el tablero vacío), la semana queda «sin_datos» y el paso «omitido», sin costo (F-03)", async () => {
    const prepared = prepareWeek(EMPTY_WEEK, texts.businessProfile);
    const provider = simulatedProvider(prepared.payload);
    const runs: RunRecord[] = [];
    const { result, save } = await runWeek(prepared, EMPTY_WEEK, {
      provider,
      skills,
      onRun: (run) => void runs.push(run),
    });
    expect(result).toMatchObject({ status: "sin_datos", note: NO_POSTS });
    expect(save.status).toBe("sin_datos");
    expect(provider.calls).toHaveLength(0);
    expect(runs).toEqual([
      {
        step: "resumen",
        model: AI_MODEL,
        input_tokens: 0,
        output_tokens: 0,
        cost_usd: 0,
        status: "omitido",
        note: NO_POSTS,
      },
    ]);
  });

  it("con datos personales en el tablero, el motivo dice dónde, nunca el dato", async () => {
    const week = { ...EMPTY_WEEK, posts: [boardPost(POST_ID, 12)] };
    const prepared = prepareWeek(week, texts.businessProfile);
    // El perfil con un correo: la carga lo detecta antes de mandar nada.
    const leaky = { ...prepared.payload, profile: { owner_email: "dueno@ejemplo.com" } };
    const runs: RunRecord[] = [];
    const provider = simulatedProvider(leaky);
    const result = await runWeeklyBrief({
      provider,
      budget: createBudget(1, 0),
      skills,
      payload: leaky,
      refs: refsFromPayload(leaky),
      onRun: (run) => void runs.push(run),
    });
    expect(result.status).toBe("fallido");
    expect(provider.calls).toHaveLength(0);
    expect(runs).toEqual([
      expect.objectContaining({ step: "resumen", status: "fallido", cost_usd: 0 }),
    ]);
    expect(runs[0].note).toBe(result.note);
    expect(runs[0].note).toMatch(/datos personales \(payload\.profile\.owner_email/);
    expect(runs[0].note).not.toContain("dueno@ejemplo.com");
  });

  it("si la base no deja anotar el motivo, la semana queda igual (sin publicaciones, «sin_datos») y la nota lo dice", async () => {
    const prepared = prepareWeek(EMPTY_WEEK, texts.businessProfile);
    const { result } = await runWeek(prepared, EMPTY_WEEK, {
      provider: simulatedProvider(prepared.payload),
      skills,
      onRun: () => {
        throw new Error("sin conexión");
      },
    });
    expect(result.status).toBe("sin_datos");
    expect(result.note).toBe(
      `${NO_POSTS} No se pudo anotar el gasto de la IA: sin conexión`
    );
  });
});

// D98 (docs/09, F-340): desde la mudanza, el formulario de la IA está en
// Configuración → IA (B8.5) y ya no lleva los días de la compra sugerida
// (purchase_lead_days y purchase_safety_days), que se editan en Configuración
// → Operación (compra-sugerida-en-operacion.test.ts). Antes estos casos los
// esperaban en el formulario y decían «Configuración → Marketing».
describe("el formulario de la IA en Configuración → IA (fila 1.8, B8.5)", () => {
  it("muestra y guarda solo lo que la base devolvió, sin los días de la compra sugerida", () => {
    expect(
      aiSettingsFrom({
        ai_weekly_budget_usd: 1,
        ai_monthly_budget_usd: 6,
        purchase_lead_days: 2,
        purchase_safety_days: 3,
        ai_notify_email: "",
      })
    ).toEqual({
      values: {
        ai_weekly_budget_usd: "1",
        ai_monthly_budget_usd: "6",
      },
      choices: {},
      notifyEmail: "",
    });
  });

  it("B8.5 (ahora en Configuración → IA): lee también los topes de los medios y las listas", () => {
    expect(
      aiSettingsFrom({
        ai_image_weekly_budget_usd: 0.5,
        ai_video_monthly_budget_usd: 0,
        ai_video_mode: "copiar_prompt",
        ai_image_size: "1K",
      })
    ).toEqual({
      values: { ai_image_weekly_budget_usd: "0.5", ai_video_monthly_budget_usd: "0" },
      choices: { ai_video_mode: "copiar_prompt", ai_image_size: "1K" },
      notifyEmail: null,
    });
  });

  it("con la web publicada antes que la migración del mensual, ese campo no aparece y lo demás se guarda", () => {
    const before = aiSettingsFrom({
      ai_weekly_budget_usd: 1.25,
      purchase_lead_days: 2,
      purchase_safety_days: 3,
      ai_notify_email: "avisos@ejemplo.com",
    });
    expect(Object.keys(before.values)).toEqual(["ai_weekly_budget_usd"]);
    expect(before.notifyEmail).toBe("avisos@ejemplo.com");
  });

  it("si la lectura falló no ofrece valores de fábrica que pisen los reales; un null es una clave vacía", () => {
    expect(aiSettingsFrom({})).toEqual({ values: {}, choices: {}, notifyEmail: null });
    expect(aiSettingsFrom({ ai_notify_email: null, ai_weekly_budget_usd: null })).toEqual(
      {
        values: { ai_weekly_budget_usd: "" },
        choices: {},
        notifyEmail: "",
      }
    );
  });
});
