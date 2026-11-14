import { describe, expect, it } from "vitest";
import { loadSkillTexts } from "@/lib/ai/skills";
import { buildSkills } from "@/lib/ai/skills-pure";
import { simulatedProvider } from "@/lib/ai/simulated";
import { fakeProvider, type AiProvider } from "@/lib/ai/provider";
import { BRIEF_TOOL, DB_TEXT_LENGTHS } from "@/lib/ai/schemas";
import { writeScript } from "@/lib/ai/scripts";
import { requestVariant } from "@/lib/ai/variant";
import {
  edgeDeadline,
  EDGE_RUN_BUDGET_MS,
  isMonday,
  keepsReadyWeek,
  mondayOf,
  prepareWeek,
  profileOrFallback,
  proposalRow,
  runWeek,
  shiftDay,
  type WeekInput,
} from "@/lib/ai/weekly";
import { weekNoticeText } from "@/lib/ai/notice";

/**
 * H23b: la semana de punta a punta sin red (lo que comparten la Edge
 * Function `ai-weekly` y `npm run ai:week`): el calendario de la semana, el
 * perfil, el lote con el proveedor simulado, la variante y el aviso.
 */
const texts = loadSkillTexts(process.cwd());
const skills = buildSkills(texts, "perfil de prueba");
const SIMULATED_SCORE_DB = 70;
/** El best_time de la propuesta «Buena 1» de `ai/examples.md` (va en el prompt del estratega). */
const EXAMPLE_BEST_TIME =
  "probar martes 19h y sábado 12h; los tres outliers de proceso salieron entre 18h y 20h";

const post = (id: string, comments: number) => ({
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

function input(cap = 1): WeekInput {
  return {
    week_start: "2026-10-12",
    posts: [
      post("11111111-1111-4111-8111-111111111111", 12),
      post("22222222-2222-4222-8222-222222222222", 3),
    ],
    sales: [
      {
        menu_item_id: "33333333-3333-4333-8333-333333333333",
        name: "Oveja Negra",
        units: 9,
        revenue: 81,
      },
    ],
    coverage: [
      {
        inventory_item_id: "44444444-4444-4444-8444-444444444444",
        name: "Pan",
        unit: "u",
        stock_now: 2,
        daily_demand: 3,
        coverage_days: 0.7,
        suggested_qty: 30,
        trend: "sube",
        lead_time_days: 2,
        safety_margin_days: 3,
        forecast_confidence: "alta",
      },
    ],
    profile: null,
    cap,
    spent: 0,
  };
}

describe("el calendario de la semana (Ecuador)", () => {
  it("el lunes de la semana sale del calendario de Ecuador, no del UTC", () => {
    // Martes 13 a las 22:00 en Quito (miércoles 03:00 UTC) → lunes 12.
    expect(mondayOf(new Date("2026-10-14T03:00:00Z"))).toBe("2026-10-12");
    // Domingo 11 a las 23:30 en Quito (lunes 04:30 UTC) → lunes 5.
    expect(mondayOf(new Date("2026-10-12T04:30:00Z"))).toBe("2026-10-05");
  });
  it("mueve días y reconoce lunes", () => {
    expect(shiftDay("2026-10-12", -7)).toBe("2026-10-05");
    expect(shiftDay("2026-10-12", -1)).toBe("2026-10-11");
    expect(isMonday("2026-10-12")).toBe(true);
    expect(isMonday("2026-10-13")).toBe(false);
    expect(isMonday("lunes")).toBe(false);
  });
});

describe("el perfil del negocio", () => {
  it("el de la base manda si tiene voz o pilares; si no, el de ai/business-profile.md", () => {
    expect(profileOrFallback(null, "respaldo")).toBe("respaldo");
    expect(profileOrFallback({ voice: {}, pillars: [] }, "respaldo")).toBe("respaldo");
    const filled = { voice: { tono: "cercano" }, pillars: [] };
    expect(profileOrFallback(filled, "respaldo")).toBe(filled);
  });
});

describe("la semana con el proveedor simulado", () => {
  it("queda lista con propuestas calificadas, evidencia enlazada y compras con su porqué", async () => {
    const week = input();
    const prepared = prepareWeek(week, texts.businessProfile);
    const runs: string[] = [];
    const { result, save } = await runWeek(prepared, week, {
      provider: simulatedProvider(prepared.payload),
      skills,
      onRun: (run) => {
        runs.push(`${run.step}:${run.status}`);
      },
    });
    expect(result.status).toBe("listo");
    expect(save.week_start).toBe("2026-10-12");
    // El esquema pide de 3 a 5 propuestas: con dos publicaciones, el simulado repite una.
    expect(save.proposals).toHaveLength(3);
    expect(save.proposals[0]).toMatchObject({
      rubric_score: SIMULATED_SCORE_DB,
      menu_item_id: "33333333-3333-4333-8333-333333333333",
    });
    const evidence = save.proposals[0].evidence as { post_id: string | null }[];
    expect(evidence[0].post_id).toBe("11111111-1111-4111-8111-111111111111");
    expect(save.purchases).toEqual([
      expect.objectContaining({
        inventory_item_id: "44444444-4444-4444-8444-444444444444",
        suggested_qty: 30,
      }),
    ]);
    expect(runs).toEqual(["resumen:ok", "critico:ok"]);
    expect(prepared.budget.spent).toBe(0);
  });

  it("una propuesta con el best_time del ejemplo «Buena 1» (85 caracteres) no tumba el lunes: entra recortada, sin reintento", async () => {
    const week = input();
    const prepared = prepareWeek(week, texts.businessProfile);
    const simulated = simulatedProvider(prepared.payload);
    // El simulado, pero la primera propuesta copia el estilo del ejemplo.
    const provider: AiProvider = {
      async complete(request) {
        const res = await simulated.complete(request);
        if (request.tool.name !== BRIEF_TOOL.name || res.outcome.kind !== "tool")
          return res;
        const brief = res.outcome.input as { proposals: Record<string, unknown>[] };
        brief.proposals[0] = {
          ...brief.proposals[0],
          title: `${"Título largo ".repeat(20)}fin`,
          best_time: EXAMPLE_BEST_TIME,
        };
        return res;
      },
    };
    const runs: string[] = [];
    const { result, save } = await runWeek(prepared, week, {
      provider,
      skills,
      onRun: (run) => {
        runs.push(`${run.step}:${run.status}`);
      },
    });
    expect(result.status).toBe("listo");
    expect(runs).toEqual(["resumen:ok", "critico:ok"]);
    expect(save.proposals).toHaveLength(3);
    const lengths = save.proposals.map((p) => [
      [...String(p.title)].length,
      [...String(p.best_time)].length,
    ]);
    for (const [title, bestTime] of lengths) {
      expect(title).toBeLessThanOrEqual(DB_TEXT_LENGTHS.title);
      expect(bestTime).toBeLessThanOrEqual(DB_TEXT_LENGTHS.best_time);
    }
    expect(save.proposals.map((p) => p.best_time)).toContain(
      "probar martes 19h y sábado 12h; los tres outliers de…"
    );
  });

  it("con el tope semanal en cero no llama a la IA y la semana queda fallida", async () => {
    const week = input(0);
    const prepared = prepareWeek(week, texts.businessProfile);
    const { result, save } = await runWeek(prepared, week, {
      provider: simulatedProvider(prepared.payload),
      skills,
    });
    expect(result.status).toBe("fallido");
    expect(result.note).toContain("tope");
    expect(save.proposals).toEqual([]);
  });

  it("la variante vuelve calificada y enlazada a la original", async () => {
    const week = input();
    const prepared = prepareWeek(week, texts.businessProfile);
    const variant = await requestVariant({
      provider: simulatedProvider(prepared.payload),
      budget: prepared.budget,
      skills,
      payload: prepared.payload,
      refs: prepared.refs,
      proposal: { title: "Original" },
    });
    if (!variant.ok) throw new Error(variant.message);
    expect(variant.proposal.title).toMatch(/^Variante de /);
    expect(variant.proposal.rubric_score).toBe(7);
    const row = proposalRow(variant.proposal, prepared.refs, []);
    expect(row.rubric_score).toBe(SIMULATED_SCORE_DB);
    expect((row.evidence as { post_id: string }[])[0].post_id).toBe(
      "11111111-1111-4111-8111-111111111111"
    );
  });

  it("si no caben la variante y su crítico, no se gasta y el motivo es el tope", async () => {
    const week = { ...input(), spent: 0.7 };
    const prepared = prepareWeek(week, texts.businessProfile);
    const provider = simulatedProvider(prepared.payload);
    const runs: string[] = [];
    const variant = await requestVariant({
      provider,
      budget: prepared.budget,
      onRun: (run) => {
        runs.push(`${run.step}:${run.status}`);
      },
      skills,
      payload: prepared.payload,
      refs: prepared.refs,
      proposal: { title: "Original" },
    });
    expect(variant).toMatchObject({ ok: false, reason: "tope" });
    expect(!variant.ok && variant.message).toMatch(/tope semanal/);
    expect(provider.calls).toHaveLength(0);
    expect(runs).toEqual(["variante:tope"]);
  });
});

describe("rehacer una semana lista que falla (EF-1)", () => {
  it("no se guarda encima: la semana lista se conserva", () => {
    expect(keepsReadyWeek({ status: "fallido" }, { status: "listo" })).toBe(true);
    expect(keepsReadyWeek({ status: "listo" }, { status: "listo" })).toBe(false);
    expect(keepsReadyWeek({ status: "fallido" }, { status: "fallido" })).toBe(false);
    expect(keepsReadyWeek({ status: "fallido" }, null)).toBe(false);
  });

  it("una corrida frenada por el tope dice que fue el tope", async () => {
    const week = input(0);
    const prepared = prepareWeek(week, texts.businessProfile);
    const { result } = await runWeek(prepared, week, {
      provider: simulatedProvider(prepared.payload),
      skills,
    });
    expect(result).toMatchObject({ status: "fallido", stopKind: "tope" });
    expect(keepsReadyWeek(result, { status: "listo" })).toBe(true);
  });
});

describe("la hora límite de la función (EF-4)", () => {
  const BOOT = Date.UTC(2026, 9, 19, 11, 0, 0);
  it("se cuenta desde que arrancó el worker: una segunda petición no tiene 130 s nuevos", () => {
    expect(edgeDeadline(BOOT, BOOT, false)).toBe(BOOT + EDGE_RUN_BUDGET_MS);
    expect(edgeDeadline(BOOT, BOOT + 70_000, false)).toBe(BOOT + EDGE_RUN_BUDGET_MS);
  });
  it("en la pila local (que corta a los 400 s) se cuenta por petición", () => {
    expect(edgeDeadline(BOOT, BOOT + 70_000, true)).toBe(
      BOOT + 70_000 + EDGE_RUN_BUDGET_MS
    );
  });
});

describe("el guion dice por qué no hubo (EF-2)", () => {
  const proposal = {
    title: "Original",
    format: "video_corto" as const,
    pillar: "producto",
    hook: "Pregunta",
    script_outline: ["a"],
    cta: "¿Con o sin ají?",
    best_time: "viernes 19h",
    effort: "bajo" as const,
    menu_item: null,
    business_reason: "Margen",
    why: ["porque sí"],
    evidence: [{ post_ref: "p01", metric: "comments" as const, value: 12 }],
    success_metric: "comentarios",
    // D85 (docs/09): el esquema estricto exige la red y el texto listo para pegar.
    platforms: ["instagram" as const],
    post_text: "¿Con o sin ají? Cuéntanos en comentarios. #quito",
  };
  it("el tope, el formato y el registro del gasto llegan con su motivo y su mensaje", async () => {
    const week = input();
    const prepared = prepareWeek(week, texts.businessProfile);
    const capped = await writeScript({
      provider: simulatedProvider(prepared.payload),
      budget: prepareWeek(input(0), texts.businessProfile).budget,
      skills,
      proposal,
    });
    expect(capped).toMatchObject({ ok: false, reason: "tope" });
    expect(!capped.ok && capped.message).toMatch(/tope semanal/);
    // Un guion sin escenas no pasa el juicio: se reintenta y, si vuelve igual,
    // se detiene con la nota del esquema.
    const empty = await writeScript({
      provider: fakeProvider(() => ({
        scenes: [],
        caption: "",
        hashtags: [],
        duration_s: 15,
      })),
      budget: prepared.budget,
      skills,
      proposal,
    });
    expect(empty).toMatchObject({ ok: false, reason: "fallo" });
    expect(!empty.ok && empty.message).toMatch(/no cumplió el esquema/);
    const unlogged = await writeScript({
      provider: simulatedProvider(prepared.payload),
      budget: prepared.budget,
      onRun: () => {
        throw new Error("sin conexión");
      },
      skills,
      proposal,
    });
    expect(unlogged).toMatchObject({
      ok: false,
      reason: "registro",
      message: "No se pudo anotar el gasto de la IA: sin conexión",
    });
  });
});

describe("el aviso por correo", () => {
  const ready = {
    status: "listo" as const,
    summary: ["(simulado) 2 publicaciones", "La más comentada", "Tres videos"],
    patterns: [],
    proposals: [],
    note: "",
    // D85 (docs/09): la nota de calidad de la IA también viaja como dato propio.
    data_quality_note: "",
    dropped: [],
    rewritten: [],
  };
  it("resume la semana sin datos personales, con el gasto de la semana y del mes", () => {
    const notice = weekNoticeText(
      "El Ojo del Amo",
      "2026-10-12",
      ready,
      { proposals: 2, purchases: 1 },
      { spent: 0.42, weeklyCap: 1, monthSpent: 2.5, monthlyCap: 6 }
    );
    expect(notice.subject).toBe(
      "El Ojo del Amo · propuestas de la semana del 2026-10-12"
    );
    expect(notice.text).toContain("Propuestas para revisar: 2. Compras sugeridas: 1.");
    expect(notice.text).toContain("Gasto de la semana: 0.42 USD de 1.00 USD.");
    expect(notice.text).toContain("Gasto del mes: 2.50 USD de 6.00 USD.");
  });

  it("sin publicaciones no dice que falló ni repite la nota (F-03)", () => {
    const notice = weekNoticeText(
      "El Ojo del Amo",
      "2026-10-19",
      {
        ...ready,
        status: "sin_datos",
        summary: [],
        note: "No hay publicaciones registradas en la semana: se omitió la IA.",
      },
      { proposals: 0, purchases: 0 },
      { spent: 0, weeklyCap: 1, monthSpent: 0, monthlyCap: 6 }
    );
    expect(notice.subject).toBe(
      "El Ojo del Amo · la semana del 2026-10-19 no tuvo publicaciones"
    );
    expect(notice.text).toContain("no tiene publicaciones registradas: no se usó la IA");
    expect(notice.text).not.toMatch(/fallid|no se pudo/);
    expect(notice.text).not.toContain("Nota:");
  });

  it("sin el mes (una base sin la migración de la fila 1.8), solo la semana", () => {
    const notice = weekNoticeText(
      "El Ojo del Amo",
      "2026-10-12",
      ready,
      { proposals: 0, purchases: 0 },
      { spent: 0.42, weeklyCap: 1, monthSpent: null, monthlyCap: null }
    );
    expect(notice.text).toContain("Gasto de la semana: 0.42 USD de 1.00 USD.");
    expect(notice.text).not.toContain("Gasto del mes");
  });
});
