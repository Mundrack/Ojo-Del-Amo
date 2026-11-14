import { describe, expect, it } from "vitest";
import { runWeeklyBrief } from "@/lib/ai/brief";
import { createBudget } from "@/lib/ai/budget";
import { decide, evidenceProblems } from "@/lib/ai/critic";
import { buildPayload, refsFromPayload, type BoardPost } from "@/lib/ai/payload";
import { fakeProvider, type AiRequest } from "@/lib/ai/provider";
import { purchaseReason } from "@/lib/ai/purchases";
import {
  BRIEF_TOOL,
  DB_TEXT_LENGTHS,
  fitText,
  parseWeeklyBrief,
  REWRITE_TOOL,
  type Proposal,
} from "@/lib/ai/schemas";
import { CRITIC_TOOL, parseVerdicts } from "@/lib/ai/verdict-schema";
import { STEP_SETTINGS } from "@/lib/ai/models";
import { parseScript } from "@/lib/ai/script-schema";
import { judge } from "@/lib/ai/step-reply";
import { simulatedProvider } from "@/lib/ai/simulated";
import { loadSkills } from "@/lib/ai/skills";
import { TOOL_DELIVERY_RULE } from "@/lib/ai/skills-pure";
import type { RunRecord } from "@/lib/ai/run-step";

/**
 * Lote semanal de IA (H22): la salida se valida (B7), la evidencia se
 * comprueba en código (B1), el crítico decide qué se muestra y el porqué de
 * las compras sale de una plantilla. Todo con proveedores simulados: sin red
 * ni costo. La privacidad del payload está en `ia-privacidad.test.ts`; los
 * precios y los topes, en `ia-costos.test.ts`.
 */
const post = (
  id: string,
  comments: number,
  extra: Partial<BoardPost> = {}
): BoardPost => ({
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
  engagement: 100 + 3 * comments + 100,
  is_outlier: false,
  caption_public: "¿Con o sin ají?",
  ...extra,
});
const { payload, refs } = buildPayload({
  weekStart: "2026-10-12",
  profile: "Perfil de prueba",
  posts: [post("a", 120, { is_outlier: true }), post("b", 10), post("c", 8)],
  dishes: [{ menu_item_id: "m1", name: "Rack de cordero", units: 40, revenue: 1000 }],
  coverage: [],
});
const proposal = (ref: string, value: number, title = `Idea ${ref}`): Proposal => ({
  title,
  format: "video_corto",
  pillar: "proceso",
  hook: "Pregunta",
  script_outline: ["a", "b"],
  cta: "¿Con o sin ají?",
  best_time: "viernes 19h",
  effort: "bajo",
  menu_item: "Rack de cordero",
  business_reason: "Plato con margen",
  why: ["porque sí"],
  evidence: [{ post_ref: ref, metric: "comments", value }],
  success_metric: "comentarios",
  // D85 (docs/09): el esquema estricto exige la red y el texto listo para pegar.
  platforms: ["instagram"],
  post_text: "¿Con o sin ají? Cuéntanos en comentarios. #quito",
});
const SKILLS = { strategist: "estratega", critic: "crítico", scripts: "guiones" };
/** El best_time de la propuesta «Buena 1» de `ai/examples.md`: 85 caracteres (la base guarda 60). */
const EXAMPLE_BEST_TIME =
  "probar martes 19h y sábado 12h; los tres outliers de proceso salieron entre 18h y 20h";

describe("validación de la salida (B7) y evidencia (B1)", () => {
  it("el resumen necesita tres líneas y descarta propuestas incompletas", () => {
    expect(
      parseWeeklyBrief({ summary_3_lines: ["a", "b"], patterns: [], proposals: [] }).ok
    ).toBe(false);
    const parsed = parseWeeklyBrief({
      summary_3_lines: ["a", "b", "c"],
      patterns: [],
      proposals: [proposal("p01", 120), { title: "incompleta" }],
      data_quality_note: "",
    });
    expect(parsed.ok && parsed.brief.proposals).toHaveLength(1);
    // La que no entra queda anotada con su motivo, no se pierde en silencio, y
    // con lo que mandó la IA tal cual (B8.2: el historial la guarda).
    expect(parsed.ok && parsed.dropped).toEqual([
      {
        title: "incompleta",
        reason: expect.stringMatching(/^formato: falta propuesta\./),
        proposal: { title: "incompleta" },
      },
    ]);
  });

  it("el lector y el juicio de la respuesta son un solo contrato (IA-API-03)", () => {
    const brief = (lines: string[], proposals: unknown[]) => ({
      summary_3_lines: lines,
      patterns: [],
      proposals,
      data_quality_note: "",
    });
    const call = { system: "", prompt: "", tool: BRIEF_TOOL, ...STEP_SETTINGS.brief };
    const three = [proposal("p01", 120), proposal("p02", 10), proposal("p03", 8)];
    const passesBoth = (input: unknown) =>
      judge({ kind: "tool", input }, call).ok && parseWeeklyBrief(input).ok;
    // Los largos de texto no rechazan la respuesta (el modo estricto no los
    // hace cumplir y el reintento cuesta la respuesta entera): una línea de
    // 181 caracteres, un título de 250 y el best_time de 85 del ejemplo
    // «Buena 1» pasan los dos; se recortan al guardar (`proposalRow`).
    expect(passesBoth(brief([`${"a".repeat(178)}🍖🔥x`, "b", "c"], three))).toBe(true);
    const long = { ...three[0], title: "t".repeat(250), best_time: EXAMPLE_BEST_TIME };
    expect(passesBoth(brief(["a", "b", "c"], [long, three[1], three[2]]))).toBe(true);
    // Lo estructural sí: dos líneas no son un resumen.
    expect(judge({ kind: "tool", input: brief(["a", "b"], three) }, call).ok).toBe(false);
    expect(parseWeeklyBrief(brief(["a", "b"], three)).ok).toBe(false);
    // Lo que el esquema deja vacío (cta, el plato) entra; menu_item "" es «sin plato».
    const loose = { ...proposal("p01", 120), cta: "", menu_item: "" };
    const withLoose = brief(["a", "b", "c"], [loose, three[1], three[2]]);
    expect(judge({ kind: "tool", input: withLoose }, call).ok).toBe(true);
    const parsed = parseWeeklyBrief(withLoose);
    expect(parsed.ok && parsed.brief.proposals[0]).toMatchObject({
      cta: "",
      menu_item: null,
    });
    // Un título vacío (o solo espacios) no lo guarda la base: esa propuesta se
    // descarta sola, con su motivo, sin pedir de nuevo la respuesta entera.
    const untitled = brief(
      ["a", "b", "c"],
      [{ ...three[0], title: "  " }, three[1], three[2]]
    );
    expect(judge({ kind: "tool", input: untitled }, call).ok).toBe(true);
    const kept = parseWeeklyBrief(untitled);
    expect(kept).toMatchObject({
      ok: true,
      dropped: [{ title: "(sin título)", reason: "formato: el título está vacío" }],
    });
    expect(kept.ok && kept.brief.proposals).toHaveLength(2);
  });

  it("un texto largo se recorta al largo de la base, contado como char_length", () => {
    // El best_time de «Buena 1» (85 caracteres) en los 60 de la base: corta en una palabra.
    expect(fitText(EXAMPLE_BEST_TIME, DB_TEXT_LENGTHS.best_time)).toBe(
      "probar martes 19h y sábado 12h; los tres outliers de…"
    );
    expect(fitText("viernes 19h", DB_TEXT_LENGTHS.best_time)).toBe("viernes 19h");
    // Por punto de código: 60 emojis caben (120 unidades UTF-16); 61, no.
    const emojis = "🔥".repeat(60);
    expect(fitText(emojis, 60)).toBe(emojis);
    const cut = fitText(`${emojis}🔥`, 60);
    expect([...cut]).toHaveLength(60);
    expect(cut.endsWith("🔥…")).toBe(true);
    // Sin un espacio cerca, corta en el límite (no tira más de la mitad).
    expect(fitText(`a ${"b".repeat(70)}`, 10)).toBe(`a ${"b".repeat(7)}…`);
    // Las líneas juntas también cortan en un salto de línea.
    expect(fitText("uno dos\ntres cuatro", 12)).toBe("uno dos…");
  });

  /** Los prompts que desde B8.4 trae todo guion (tres de imagen y uno de video). */
  const PROMPTS = {
    image_prompts: [0, 0, 0].map((scene_index, i) => ({
      scene_index,
      prompt: `Foto ${i + 1}`,
    })),
    video_prompt: "Video vertical",
  };

  it("el guion con un texto de publicación más largo que la base no se pierde: se recorta", () => {
    const scene = { from_s: 0, to_s: 2, shot: "Plato", on_screen: "", voice: "" };
    const caption = `${"palabra ".repeat(300)}fin`;
    const parsed = parseScript({
      scenes: [scene],
      caption,
      hashtags: [],
      duration_s: 15,
      ...PROMPTS,
    });
    expect(parsed.ok).toBe(true);
    if (parsed.ok) {
      expect([...parsed.script.caption].length).toBeLessThanOrEqual(2200);
      expect(parsed.script.caption.endsWith("palabra…")).toBe(true);
    }
  });

  it("el guion se lee con su esquema: una escena sin plano entra; sin escenas, no", () => {
    const scene = { from_s: 0, to_s: 2, shot: "", on_screen: "", voice: "" };
    const script = {
      scenes: [scene],
      caption: "",
      hashtags: [],
      duration_s: 15,
      ...PROMPTS,
    };
    expect(parseScript(script)).toEqual({ ok: true, script });
    expect(parseScript({ ...script, scenes: [] })).toMatchObject({
      ok: false,
      reasons: ["entrada.scenes tiene 0 elementos y deben ser al menos 1"],
    });
    expect(parseScript({ ...script, duration_s: 601 }).ok).toBe(false);
  });

  it("la evidencia debe existir en el tablero y coincidir con lo guardado", () => {
    expect(evidenceProblems(proposal("p01", 120), refs)).toEqual([]);
    expect(evidenceProblems(proposal("p99", 120), refs)).toEqual([
      "p99 no está en el tablero",
    ]);
    expect(evidenceProblems(proposal("p01", 999), refs)[0]).toMatch(/es 120, no 999/);
  });

  it("el crítico decide mostrar, reescribir o descartar según la rúbrica", () => {
    const ok = { B2: true, B3: true, B4: true, B5: true, B6: true };
    const v = parseVerdicts(
      {
        verdicts: [
          { index: 0, blockers: ok, total: 8, fixes: [], verdict: "mostrar" },
          {
            index: 1,
            blockers: { ...ok, B3: false },
            total: 7,
            fixes: ["no copiar"],
            verdict: "mostrar",
          },
          { index: 2, blockers: ok, total: 3, fixes: [], verdict: "descartar" },
          { index: 9, blockers: ok, total: 9, fixes: [], verdict: "mostrar" },
        ],
      },
      3
    );
    expect(decide(v.get(0))).toEqual({ action: "show", score: 8 });
    expect(decide(v.get(1))).toEqual({ action: "rewrite", fixes: ["no copiar"] });
    expect(decide(v.get(2)).action).toBe("drop");
    expect(decide(undefined).action).toBe("drop");
    expect(v.has(9)).toBe(false);
  });
});

describe("el lote completo con un proveedor simulado", () => {
  const ok = { B2: true, B3: true, B4: true, B5: true, B6: true };

  it("descarta la evidencia falsa, reescribe una vez y ordena por puntaje", async () => {
    let critic = 0;
    const provider = fakeProvider((req: AiRequest) => {
      if (req.tool.name === BRIEF_TOOL.name) {
        return {
          summary_3_lines: ["a", "b", "c"],
          patterns: [],
          proposals: [
            proposal("p01", 120, "Buena"),
            proposal("p02", 10, "Floja"),
            proposal("p99", 5, "Inventada"),
          ],
          data_quality_note: "",
        };
      }
      if (req.tool.name === CRITIC_TOOL.name) {
        critic += 1;
        return critic === 1
          ? {
              verdicts: [
                { index: 0, blockers: ok, total: 8, fixes: [], verdict: "mostrar" },
                {
                  index: 1,
                  blockers: ok,
                  total: 4,
                  fixes: ["más gancho"],
                  verdict: "reescribir",
                },
              ],
            }
          : {
              verdicts: [
                { index: 0, blockers: ok, total: 6, fixes: [], verdict: "mostrar" },
              ],
            };
      }
      if (req.tool.name === REWRITE_TOOL.name)
        return { proposals: [proposal("p02", 10, "Floja v2")] };
      return null;
    });
    const runs: RunRecord[] = [];
    const result = await runWeeklyBrief({
      provider,
      budget: createBudget(1, 0),
      onRun: (r) => {
        runs.push(r);
      },
      skills: SKILLS,
      payload,
      refs,
    });
    expect(result.status).toBe("listo");
    expect(result.proposals.map((p) => [p.title, p.rubric_score])).toEqual([
      ["Buena", 8],
      ["Floja v2", 6],
    ]);
    expect(result.dropped).toEqual([
      {
        title: "Inventada",
        reason: "B1: p99 no está en el tablero",
        proposal: expect.objectContaining({ title: "Inventada" }),
        origin: "resumen",
      },
    ]);
    // B8.2: cada propuesta dice de qué paso salió, y la original que se
    // reescribió va al historial con lo que pidió el crítico.
    expect(result.proposals.map((p) => p.origin)).toEqual(["resumen", "reescritura"]);
    expect(result.rewritten).toEqual([
      {
        title: "Floja",
        reason: "se reescribió: más gancho",
        proposal: expect.objectContaining({ title: "Floja" }),
        origin: "resumen",
      },
    ]);
    expect(runs.map((r) => r.step)).toEqual([
      "resumen",
      "critico",
      "reescritura",
      "critico_2",
    ]);
    expect(runs.every((r) => r.status === "ok" && r.cost_usd > 0)).toBe(true);
  });

  it("con el tope semanal agotado no llama al modelo y la semana queda fallida", async () => {
    const provider = fakeProvider(() => null);
    const runs: RunRecord[] = [];
    const result = await runWeeklyBrief({
      provider,
      budget: createBudget(0.01, 0.01),
      onRun: (r) => {
        runs.push(r);
      },
      skills: SKILLS,
      payload,
      refs,
    });
    expect(result.status).toBe("fallido");
    expect(provider.calls).toHaveLength(0);
    expect(runs).toEqual([
      expect.objectContaining({ step: "resumen", status: "tope", cost_usd: 0 }),
    ]);
  });

  it("si el tablero trae un dato personal, no se envía nada", async () => {
    const provider = fakeProvider(() => null);
    const leaky = { ...payload, profile: { owner_email: "a@b.com" } };
    const result = await runWeeklyBrief({
      provider,
      budget: createBudget(1, 0),
      skills: SKILLS,
      payload: leaky,
      refs: refsFromPayload(leaky),
    });
    expect(result.status).toBe("fallido");
    expect(result.note).toMatch(/datos personales/);
    expect(provider.calls).toHaveLength(0);
  });

  it("el modo simulado recorre todo sin costo y lo marca como simulado", async () => {
    const result = await runWeeklyBrief({
      provider: simulatedProvider(payload),
      budget: createBudget(1, 0),
      skills: SKILLS,
      payload,
      refs,
    });
    expect(result.status).toBe("listo");
    expect(result.proposals).toHaveLength(3);
    expect(result.summary[0]).toMatch(/^\(simulado\)/);
  });
});

describe("compras y skills", () => {
  it("el porqué de una compra son tres líneas con los números de SQL", () => {
    const text = purchaseReason({
      name: "Rack de cordero",
      unit: "unidad",
      suggested_qty: 12,
      coverage_days: 4.5,
      lead_time_days: 2,
      safety_margin_days: 3,
      trend: "sube",
      forecast_confidence: "baja",
    });
    const lines = text.split("\n");
    expect(lines).toHaveLength(3);
    expect(lines[0]).toBe("Comprar 12 unidad de Rack de cordero.");
    expect(lines[1]).toContain("4,5 días");
    expect(lines[2]).toMatch(/sube.*poco historial/);
  });

  it("las skills cargan la rúbrica y el perfil, y cada prompt cierra pidiendo la herramienta", () => {
    const skills = loadSkills(process.cwd(), "PERFIL-DE-PRUEBA");
    expect(skills.critic).toContain("Rúbrica de calidad");
    expect(skills.strategist).toContain("PERFIL-DE-PRUEBA");
    expect(skills.scripts).toContain("PERFIL-DE-PRUEBA");
    // Las skills dicen «responde solo con JSON»: la regla final manda la herramienta (docs/16 §8).
    for (const prompt of Object.values(skills))
      expect(prompt.endsWith(TOOL_DELIVERY_RULE)).toBe(true);
  });
});
