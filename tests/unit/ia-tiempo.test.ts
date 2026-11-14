import { afterEach, describe, expect, it, vi } from "vitest";
import { runWeeklyBrief } from "@/lib/ai/brief";
import { buildPayload, type BoardPost } from "@/lib/ai/payload";
import type { AiOutcome, AiRequest } from "@/lib/ai/provider";
import { runStep } from "@/lib/ai/run-step";
import { BRIEF_TOOL, REWRITE_TOOL, type Proposal } from "@/lib/ai/schemas";
import { EDGE_RUN_BUDGET_MS } from "@/lib/ai/weekly";
import { STEP_SETTINGS } from "@/lib/ai/models";
import { requestVariant } from "@/lib/ai/variant";
import { CALL, GOOD, NO_TOOL, refusal, setup, tool, verdict } from "./ia-proveedor-falso";

/**
 * El tiempo de la Edge Function (docs/16 §8, arreglo del 2026-10-15): se
 * corta a los 150 s, así que con hora límite no se empieza una llamada sin el
 * mínimo de su paso (la primera de cada paso y el respaldo incluidos) ni un
 * paso sin tiempo para el crítico que lo sigue, la llamada sabe cuánto le
 * queda y la reescritura es opcional (también si llega a un tope o falla).
 * Reloj simulado; sin red ni costo.
 */
const T0 = Date.UTC(2026, 9, 19, 11, 0, 0);

afterEach(() => {
  vi.useRealTimers();
});

describe("el tiempo de la función", () => {
  it("la IA usa 130 s de los 150 de la función y deja 20 para guardar", () => {
    expect(EDGE_RUN_BUDGET_MS).toBe(130_000);
  });

  it("sin tiempo no se empieza la llamada; con tiempo, la llamada sabe cuánto le queda", async () => {
    vi.useFakeTimers({ toFake: ["Date"] });
    vi.setSystemTime(T0);
    const late = setup(() => tool(GOOD), T0 - 1);
    await expect(runStep(late.deps, "critico", CALL)).rejects.toThrow(
      /No quedó tiempo para el paso «critico»/
    );
    expect(late.provider.calls).toHaveLength(0);
    expect(late.runs).toEqual([
      expect.objectContaining({ status: "fallido", cost_usd: 0 }),
    ]);
    const onTime = setup(() => tool(GOOD), T0 + 60_000);
    await runStep(onTime.deps, "critico", CALL);
    expect(onTime.provider.calls[0].timeoutMs).toBe(60_000);
    // Con un límite por llamada menor, manda el menor.
    const capped = setup(() => tool(GOOD), T0 + 60_000, { callTimeoutMs: 45_000 });
    await runStep(capped.deps, "critico", CALL);
    expect(capped.provider.calls[0].timeoutMs).toBe(45_000);
  });

  it("la primera llamada de un paso no empieza sin su mínimo: ni reserva ni gasto", async () => {
    vi.useFakeTimers({ toFake: ["Date"] });
    vi.setSystemTime(T0);
    const holds: string[] = [];
    const { runs, provider, deps } = setup(() => tool(GOOD), T0 + 5_000, {
      reserve: async (hold) => {
        holds.push(hold.step);
        return { id: "reserva" };
      },
    });
    expect(STEP_SETTINGS.critic.minStartMs).toBeGreaterThan(5_000);
    await expect(runStep(deps, "critico", CALL)).rejects.toThrow(
      /No quedó tiempo para el paso «critico»/
    );
    expect(provider.calls).toHaveLength(0);
    expect(holds).toEqual([]);
    // El paso que no empieza por tiempo deja su motivo para el panel (fila 1.8).
    expect(runs).toEqual([
      expect.objectContaining({
        step: "critico",
        status: "fallido",
        cost_usd: 0,
        note: "No quedó tiempo para el paso «critico» (límite de tiempo de la función).",
      }),
    ]);
  });

  it("el respaldo tras una negativa rápida usa el mínimo del paso, no lo que tardó la negativa", async () => {
    vi.useFakeTimers({ toFake: ["Date"] });
    vi.setSystemTime(T0);
    const { runs, provider, deps } = setup((_r, n) => {
      vi.setSystemTime(T0 + 15_000); // la negativa volvió en 15 s; quedan 25
      return n === 1 ? refusal("bio") : tool(GOOD);
    }, T0 + 40_000);
    const err = await runStep(deps, "critico", CALL).catch((e: unknown) => e);
    expect((err as Error).message).toMatch(
      /No quedó tiempo para reintentar el paso «critico»/
    );
    // El motivo real queda en la nota: no se lee como un problema de tiempo.
    expect((err as Error).message).toContain(
      "El intento anterior falló: La IA no quiso responder (categoría bio)."
    );
    expect(provider.calls).toHaveLength(1);
    expect(runs.map((r) => `${r.step}:${r.status}`)).toEqual([
      "critico:fallido",
      "critico_respaldo:fallido",
    ]);
  });

  it("un reintento que ya no cabe no se hace, y el motivo dice por qué falló el intento", async () => {
    vi.useFakeTimers({ toFake: ["Date"] });
    vi.setSystemTime(T0);
    const { runs, provider, deps } = setup(() => {
      vi.setSystemTime(T0 + 60_000); // el primer intento tardó 60 s
      return NO_TOOL;
    }, T0 + 100_000);
    const err = await runStep(deps, "critico", CALL).catch((e: unknown) => e);
    expect((err as Error).message).toBe(
      "No quedó tiempo para reintentar el paso «critico» (límite de tiempo de la función). " +
        "El intento anterior falló: La IA respondió sin la herramienta entregar_veredictos."
    );
    expect(provider.calls).toHaveLength(1);
    expect(runs.map((r) => `${r.step}:${r.status}`)).toEqual([
      "critico:fallido",
      "critico_reintento:fallido",
    ]);
    // La nota también va con el intento (a los registros de la función).
    expect(runs[0].note).toBe("La IA respondió sin la herramienta entregar_veredictos");
  });

  it("si el resumen no cumplió el esquema y el reintento no cabe, la nota dice qué faltó", async () => {
    vi.useFakeTimers({ toFake: ["Date"] });
    vi.setSystemTime(T0);
    const { deps } = setup(() => {
      vi.setSystemTime(T0 + 50_000); // con 130 s, después de 50 s el reintento ya no cabe
      return tool({ summary_3_lines: ["a", "b"], patterns: [] });
    }, T0 + EDGE_RUN_BUDGET_MS);
    const call = {
      system: "estratega",
      prompt: "Tablero",
      tool: BRIEF_TOOL,
      ...STEP_SETTINGS.brief,
      followUp: { ms: STEP_SETTINGS.critic.minStartMs },
    };
    const err = await runStep(deps, "resumen", call).catch((e: unknown) => e);
    expect((err as Error).message).toMatch(
      /No quedó tiempo para reintentar el paso «resumen»/
    );
    expect((err as Error).message).toMatch(
      /El intento anterior falló: La respuesta no cumplió el esquema \(.*summary_3_lines tiene 2 elementos/
    );
  });
});

describe("la ronda de reescritura es opcional", () => {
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
    posts: [post("a", 120), post("b", 10), post("c", 8)],
    dishes: [],
    coverage: [],
  });
  const proposal = (ref: string, value: number, title: string): Proposal => ({
    title,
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
    evidence: [{ post_ref: ref, metric: "comments", value }],
    success_metric: "comentarios",
    // D85 (docs/09): el esquema estricto exige la red y el texto listo para pegar.
    platforms: ["instagram"],
    post_text: "¿Con o sin ají? Cuéntanos en comentarios. #quito",
  });
  const SKILLS = { strategist: "estratega", critic: "crítico", scripts: "guiones" };
  /** Resumen con tres propuestas; el primer crítico manda a reescribir la segunda. */
  function week(onCritic: (n: number) => AiOutcome) {
    let critics = 0;
    return (request: AiRequest): AiOutcome => {
      if (request.tool.name === BRIEF_TOOL.name)
        return tool({
          summary_3_lines: ["a", "b", "c"],
          patterns: [],
          proposals: [
            proposal("p01", 120, "Buena"),
            proposal("p02", 10, "Floja"),
            proposal("p03", 8, "Otra"),
          ],
          data_quality_note: "",
        });
      if (request.tool.name === REWRITE_TOOL.name)
        return tool({ proposals: [proposal("p02", 10, "Floja v2")] });
      critics += 1;
      return onCritic(critics);
    };
  }
  const FIRST_CRITIC = tool({
    verdicts: [
      verdict(0, 8),
      verdict(1, 4, { verdict: "reescribir", fixes: ["más gancho"] }),
      verdict(2, 6),
    ],
  });

  it("si no alcanza el tiempo, la semana queda lista con las que ya pasaron", async () => {
    vi.useFakeTimers({ toFake: ["Date"] });
    vi.setSystemTime(T0);
    const answer = week(() => {
      vi.setSystemTime(T0 + 100_000); // resumen y crítico tomaron 100 s; quedan 50
      return FIRST_CRITIC;
    });
    const { runs, deps } = setup(answer, T0 + 150_000);
    const result = await runWeeklyBrief({ ...deps, skills: SKILLS, payload, refs });
    expect(result.status).toBe("listo");
    expect(result.proposals.map((p) => [p.title, p.rubric_score])).toEqual([
      ["Buena", 8],
      ["Otra", 6],
    ]);
    expect(result.dropped).toEqual([
      expect.objectContaining({
        title: "Floja",
        reason: "sin tiempo para reescribirla",
        proposal: expect.objectContaining({ title: "Floja" }),
        origin: "resumen",
      }),
    ]);
    expect(result.rewritten).toEqual([]);
    expect(result.note).toContain("no alcanzaba el tiempo de la función");
    // La reescritura que no empieza queda anotada con su motivo y sin costo
    // (fila 1.8): el panel dice por qué la semana trae menos propuestas.
    expect(runs.map((r) => `${r.step}:${r.status}`)).toEqual([
      "resumen:ok",
      "critico:ok",
      "reescritura:fallido",
    ]);
    expect(runs[2]).toMatchObject({
      cost_usd: 0,
      note: "La reescritura quedó fuera: no alcanzaba el tiempo de la función.",
    });
  });

  it("si la reescritura sin tiempo no se puede anotar, la semana igual queda lista", async () => {
    vi.useFakeTimers({ toFake: ["Date"] });
    vi.setSystemTime(T0);
    const answer = week(() => {
      vi.setSystemTime(T0 + 100_000);
      return FIRST_CRITIC;
    });
    const { deps } = setup(answer, T0 + 150_000, {
      // La base deja de responder justo al anotar la reescritura (no hay gasto que perder).
      onRun: (run) => {
        if (run.step === "reescritura") throw new Error("sin conexión");
      },
    });
    const result = await runWeeklyBrief({ ...deps, skills: SKILLS, payload, refs });
    expect(result.status).toBe("listo");
    expect(result.proposals.map((p) => p.title)).toEqual(["Buena", "Otra"]);
    expect(result.note).toContain("No se pudo anotar el gasto de la IA: sin conexión");
  });

  it("el resumen no empieza si después no queda tiempo para su crítico", async () => {
    vi.useFakeTimers({ toFake: ["Date"] });
    vi.setSystemTime(T0);
    const needed = STEP_SETTINGS.brief.minStartMs + STEP_SETTINGS.critic.minStartMs;
    const { provider, deps } = setup(
      week(() => FIRST_CRITIC),
      T0 + needed - 1
    );
    const result = await runWeeklyBrief({ ...deps, skills: SKILLS, payload, refs });
    expect(result.status).toBe("fallido");
    expect(result.note).toMatch(/No quedó tiempo para el paso «resumen»/);
    expect(provider.calls).toHaveLength(0);
  });

  it("la variante no empieza si no caben ella y su crítico en el tiempo", async () => {
    vi.useFakeTimers({ toFake: ["Date"] });
    vi.setSystemTime(T0);
    const needed = STEP_SETTINGS.variant.minStartMs + STEP_SETTINGS.critic.minStartMs;
    const { provider, deps } = setup(() => tool(GOOD), T0 + needed - 1);
    const result = await requestVariant({
      ...deps,
      skills: SKILLS,
      payload,
      refs,
      proposal: proposal("p01", 120, "Original"),
    });
    expect(result).toMatchObject({ ok: false, reason: "fallo" });
    expect(!result.ok && result.message).toMatch(
      /No quedó tiempo para el paso «variante»/
    );
    expect(provider.calls).toHaveLength(0);
  });

  it("si la reescritura no se puede terminar, también se guardan las que pasaron", async () => {
    const refusal: AiOutcome = { kind: "refusal", category: "cyber" };
    const { runs, deps } = setup(week((n) => (n === 1 ? FIRST_CRITIC : refusal)));
    const result = await runWeeklyBrief({ ...deps, skills: SKILLS, payload, refs });
    expect(result.status).toBe("listo");
    expect(result.proposals.map((p) => p.title)).toEqual(["Buena", "Otra"]);
    // B8.2: la original se reescribió (va al historial con lo que pidió el
    // crítico) y su reescritura, que el crítico no llegó a revisar, también.
    expect(result.rewritten).toEqual([
      expect.objectContaining({ title: "Floja", reason: "se reescribió: más gancho" }),
    ]);
    expect(result.dropped).toEqual([
      expect.objectContaining({
        title: "Floja v2",
        reason: expect.stringMatching(
          /^el crítico no llegó a revisarla: La IA no quiso responder \(categoría cyber\)/
        ),
        origin: "reescritura",
      }),
    ]);
    expect(result.note).toContain("La IA no quiso responder (categoría cyber)");
    // La negativa se repitió una vez en el modelo de respaldo, que también se negó.
    expect(runs.map((r) => r.step)).toEqual([
      "resumen",
      "critico",
      "reescritura",
      "critico_2",
      "critico_2_respaldo",
    ]);
  });
});
