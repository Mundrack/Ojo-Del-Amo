import { describe, expect, it } from "vitest";
import { fakeProvider, type AiRequest } from "@/lib/ai/provider";
import { proposalRow, rejectedRow } from "@/lib/ai/proposal-rows";
import { buildPayload, type BoardPost } from "@/lib/ai/payload";
import {
  BRIEF_TOOL,
  DB_TEXT_LENGTHS,
  FORMATS,
  parseWeeklyBrief,
  PLATFORMS,
  PROPOSAL_SCHEMA,
  REWRITE_TOOL,
  type Proposal,
} from "@/lib/ai/schemas";
import { simulatedProvider } from "@/lib/ai/simulated";
import { strictSchema, toolDefinition } from "@/lib/ai/tool-schema";
import { CRITIC_TOOL } from "@/lib/ai/verdict-schema";
import type { ScoredProposal } from "@/lib/ai/week-result";
import { prepareWeek, runWeek, type WeekInput } from "@/lib/ai/weekly";
import { PLATFORMS as EDGE_PLATFORMS } from "../../supabase/functions/_shared/ai/schemas";
import { latestFunctionBody, migrationText } from "./migraciones";

/**
 * Cada propuesta dice su red y trae el texto listo para pegar, y nada de lo
 * que escribe la IA se pierde (D85; F-343; docs/16 §7): el esquema estricto
 * exige `platforms` (al menos una de la lista) y `post_text`; «historia» es
 * un formato; lo que se guarda (`proposalRow`, `rejectedRow`) lleva el
 * pilar, el CTA, la razón, la métrica, las redes y el texto recortados al
 * largo de la base, y la semana guarda la nota de calidad. Las listas son
 * las mismas que acepta la base (migración 20261030020000). Sin red ni base.
 */
const ID = "11111111-1111-4111-8111-111111111111";
const proposal = (over: Partial<Proposal> = {}): Proposal => ({
  title: "Rack en la parrilla",
  format: "video_corto",
  pillar: "proceso",
  hook: "¿Con o sin ají?",
  script_outline: ["Plano", "Proceso", "Pregunta"],
  cta: "Cuéntanos en comentarios",
  best_time: "viernes 19h",
  effort: "bajo",
  menu_item: null,
  business_reason: "El plato con más margen",
  why: ["p01 tuvo 12 comentarios"],
  evidence: [{ post_ref: "p01", metric: "comments", value: 12 }],
  success_metric: "Más de 25 comentarios en 72 horas",
  platforms: ["instagram"],
  post_text: "Así sale el rack. ¿Con o sin ají? #quito #comidaecuatoriana",
  ...over,
});
const brief = (proposals: unknown[], note = "") => ({
  summary_3_lines: ["a", "b", "c"],
  patterns: [],
  proposals,
  data_quality_note: note,
});

describe("el esquema de la propuesta (D85)", () => {
  it("sin la red o sin el texto listo, la propuesta no entra, con su motivo", () => {
    const { platforms: _p, ...noPlatforms } = proposal();
    const { post_text: _t, ...noText } = proposal();
    const parsed = parseWeeklyBrief(
      brief([proposal(), noPlatforms, noText, proposal({ platforms: [] })])
    );
    expect(parsed.ok).toBe(true);
    if (!parsed.ok) return;
    expect(parsed.brief.proposals).toHaveLength(1);
    expect(parsed.dropped.map((d) => d.reason)).toEqual([
      "formato: falta propuesta.platforms",
      "formato: falta propuesta.post_text",
      "formato: propuesta.platforms tiene 0 elementos y deben ser al menos 1",
    ]);
  });

  it("solo las redes de la lista; «historia» es un formato", () => {
    const parsed = parseWeeklyBrief(
      brief([
        proposal({ format: "historia", platforms: ["instagram", "facebook"] }),
        proposal({ platforms: ["whatsapp"] as unknown as Proposal["platforms"] }),
      ])
    );
    if (!parsed.ok) throw new Error("el resumen debía pasar");
    expect(parsed.brief.proposals.map((p) => p.format)).toEqual(["historia"]);
    expect(parsed.dropped[0].reason).toBe(
      "formato: propuesta.platforms[0] no es un valor permitido"
    );
    expect(FORMATS).toContain("historia");
  });

  it("el modo estricto lleva la red como lista cerrada con al menos una, y el texto con su largo anunciado", () => {
    const strict = strictSchema(PROPOSAL_SCHEMA);
    expect(strict.required).toEqual(expect.arrayContaining(["platforms", "post_text"]));
    expect(strict.properties?.platforms).toMatchObject({
      type: "array",
      minItems: 1,
      items: { type: "string", enum: [...PLATFORMS] },
    });
    expect(strict.properties?.post_text?.description).toContain(
      `hasta ${DB_TEXT_LENGTHS.post_text} caracteres`
    );
    for (const key of ["pillar", "cta", "business_reason", "success_metric"] as const)
      expect(strict.properties?.[key]?.description).toContain(
        `hasta ${DB_TEXT_LENGTHS[key]} caracteres`
      );
    expect(
      toolDefinition(BRIEF_TOOL).input_schema.properties?.data_quality_note?.description
    ).toContain(`hasta ${DB_TEXT_LENGTHS.data_quality_note} caracteres`);
  });

  it("las listas son las que acepta la base, aquí y en el espejo de Deno", () => {
    const sql = migrationText("20261030020000_ia_nada_se_pierde.sql");
    const list = PLATFORMS.map((p) => `'${p}'`).join(", ");
    expect(sql).toContain(`check (platforms <@ array[${list}]::text[]`);
    expect(latestFunctionBody("ai_insert_proposal")).toContain(`e.x in (${list})`);
    expect(latestFunctionBody("ai_edit_proposal")).toContain(
      `c_formats constant text[] := array[${FORMATS.map((f) => `'${f}'`).join(", ")}]`
    );
    expect(EDGE_PLATFORMS).toEqual(PLATFORMS);
    for (const [key, max] of Object.entries({
      pillar: DB_TEXT_LENGTHS.pillar,
      cta: DB_TEXT_LENGTHS.cta,
      business_reason: DB_TEXT_LENGTHS.business_reason,
      success_metric: DB_TEXT_LENGTHS.success_metric,
      post_text: DB_TEXT_LENGTHS.post_text,
      data_quality_note: DB_TEXT_LENGTHS.data_quality_note,
    }))
      expect(sql).toContain(`char_length(${key}) <= ${max})`);
  });
});

describe("lo que se guarda (proposalRow, rejectedRow)", () => {
  const scored = (over: Partial<Proposal> = {}): ScoredProposal => ({
    ...proposal(over),
    rubric_score: 8,
    origin: "resumen",
    runId: "r1",
  });

  it("la propuesta guarda los seis campos, recortados al largo de la base y sin redes repetidas", () => {
    const long = (n: number) => `${"palabra ".repeat(n)}fin`;
    const row = proposalRow(
      scored({
        pillar: long(30),
        cta: long(60),
        business_reason: long(100),
        success_metric: long(60),
        post_text: long(400),
        platforms: ["tiktok", "instagram", "tiktok"],
      }),
      new Map(),
      []
    );
    for (const key of [
      "pillar",
      "cta",
      "business_reason",
      "success_metric",
      "post_text",
    ] as const) {
      const text = row[key] as string;
      expect([...text].length, key).toBeLessThanOrEqual(DB_TEXT_LENGTHS[key]);
      expect(text.endsWith("…"), key).toBe(true);
    }
    expect(row.platforms).toEqual(["tiktok", "instagram"]);
    expect(proposalRow(scored(), new Map(), [])).toMatchObject({
      pillar: "proceso",
      cta: "Cuéntanos en comentarios",
      business_reason: "El plato con más margen",
      success_metric: "Más de 25 comentarios en 72 horas",
      platforms: ["instagram"],
      post_text: "Así sale el rack. ¿Con o sin ají? #quito #comidaecuatoriana",
    });
  });

  it("la rechazada guarda lo legible y solo las redes de la lista", () => {
    const row = rejectedRow(
      {
        title: "Sin evidencia",
        reason: "B1: sin evidencia",
        proposal: {
          ...proposal(),
          pillar: "   ",
          cta: 42,
          platforms: ["whatsapp", "facebook", 7, "facebook"],
        },
      },
      new Map(),
      []
    );
    expect(row).toMatchObject({
      pillar: null,
      cta: null,
      business_reason: "El plato con más margen",
      success_metric: "Más de 25 comentarios en 72 horas",
      platforms: ["facebook"],
      post_text: "Así sale el rack. ¿Con o sin ají? #quito #comidaecuatoriana",
    });
    expect(
      rejectedRow(
        { title: "x", reason: "y", proposal: { platforms: "instagram" } },
        new Map(),
        []
      ).platforms
    ).toEqual([]);
  });
});

describe("la semana guarda la nota de calidad (runWeek)", () => {
  const post: BoardPost = {
    id: ID,
    competitor: "Marca",
    platform: "instagram",
    is_own: false,
    post_type: "video_corto",
    published_at: "2026-10-07T18:00:00+00:00",
    views: 1000,
    likes: 50,
    comments: 12,
    shares: null,
    saves: null,
    topic: "producto",
    hook_type: "pregunta",
    tone: "cercano",
    engagement: 112,
    is_outlier: false,
    caption_public: "Una publicación pública",
  };
  const WEEK: WeekInput = {
    week_start: "2026-10-12",
    posts: [post],
    sales: [],
    coverage: [],
    profile: null,
    cap: 1,
    spent: 0,
  };
  const OK = { B2: true, B3: true, B4: true, B5: true, B6: true };
  /** El resumen pide de 3 a 5 propuestas; el crítico muestra las tres. */
  const three = [proposal(), proposal({ title: "Otra" }), proposal({ title: "Tercera" })];
  const shown = {
    verdicts: [0, 1, 2].map((index) => ({
      index,
      blockers: OK,
      total: 8,
      fixes: [],
      verdict: "mostrar",
    })),
  };

  it("tal cual cuando cabe, recortada a 600 si no, y aparte de la nota de la corrida", async () => {
    for (const [note, expected] of [
      [
        "Pocas publicaciones: tomar con cautela.",
        "Pocas publicaciones: tomar con cautela.",
      ],
      ["", ""],
    ] as const) {
      const provider = fakeProvider((request: AiRequest) => {
        if (request.tool.name === BRIEF_TOOL.name) return brief(three, note);
        if (request.tool.name === REWRITE_TOOL.name) return { proposals: [] };
        if (request.tool.name === CRITIC_TOOL.name) return shown;
        return null;
      });
      const { result, save } = await runWeek(prepareWeek(WEEK, "perfil"), WEEK, {
        provider,
        skills: { strategist: "e", critic: "c", scripts: "g" },
      });
      expect(result.status).toBe("listo");
      expect(result.data_quality_note).toBe(expected);
      expect(save.data_quality_note).toBe(expected);
      // Las propuestas guardadas llevan la red y el texto que escribió la IA.
      expect(save.proposals[0]).toMatchObject({
        platforms: ["instagram"],
        pillar: "proceso",
      });
    }
    const long = `${"dato ".repeat(200)}fin`;
    const provider = fakeProvider((request: AiRequest) =>
      request.tool.name === BRIEF_TOOL.name ? brief(three, long) : shown
    );
    const { save } = await runWeek(prepareWeek(WEEK, "perfil"), WEEK, {
      provider,
      skills: { strategist: "e", critic: "c", scripts: "g" },
    });
    expect([...save.data_quality_note].length).toBeLessThanOrEqual(
      DB_TEXT_LENGTHS.data_quality_note
    );
    expect(save.data_quality_note.endsWith("…")).toBe(true);
  });
});

describe("el proveedor simulado (npm run ai:week -- --simulado)", () => {
  it("escribe propuestas que cumplen el esquema nuevo: con red y texto listo", async () => {
    const { payload } = buildPayload({
      weekStart: "2026-10-12",
      profile: "perfil",
      posts: [
        {
          id: ID,
          competitor: "Marca",
          platform: "instagram",
          is_own: false,
          post_type: "video_corto",
          published_at: "2026-10-07T18:00:00+00:00",
          views: 1000,
          likes: 50,
          comments: 12,
          shares: null,
          saves: null,
          topic: "producto",
          hook_type: "pregunta",
          tone: "cercano",
          engagement: 112,
          is_outlier: false,
          caption_public: "Una publicación pública",
        },
      ],
      dishes: [],
      coverage: [],
    });
    const res = await simulatedProvider(payload).complete({
      model: "simulado",
      system: "",
      prompt: "",
      maxTokens: 1,
      effort: "low",
      tool: BRIEF_TOOL,
    });
    if (res.outcome.kind !== "tool") throw new Error("debía usar la herramienta");
    const parsed = parseWeeklyBrief(res.outcome.input);
    if (!parsed.ok) throw new Error(parsed.reasons.join("; "));
    expect(parsed.dropped).toEqual([]);
    expect(parsed.brief.proposals.length).toBeGreaterThanOrEqual(3);
    for (const p of parsed.brief.proposals) {
      expect(p.platforms.length).toBeGreaterThan(0);
      expect(p.post_text.trim()).not.toBe("");
    }
  });
});
