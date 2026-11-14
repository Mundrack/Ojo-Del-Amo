import { describe, expect, it } from "vitest";
import { readFileSync } from "node:fs";
import {
  FIELD_MAX,
  groupProposals,
  latestVersions,
  parseHashtags,
  PROPOSAL_FIELDS,
  PROPOSAL_FORMATS,
  proposalEditPayload,
  proposalForm,
  proposalPrompt,
  SCRIPT_FIELDS,
  scriptEditPayload,
  scriptForm,
  versionChanges,
  type PromptLabels,
} from "@/lib/content-history-pure";
import type { ContentProposal, ContentScript } from "@/lib/content-pure";
import { MEDIA_RULES } from "@/lib/ai/media-rules";
import { latestFunctionBody } from "./migraciones";

/**
 * El historial en Marketing → Contenido (B8.3, docs/16 §4): qué va al panel
 * y qué a las secciones plegadas, la versión a la vista, qué cambió entre
 * versiones, lo que se manda al editar (solo lo que cambió, con la versión) y
 * el texto de «Copiar prompt». Las reglas son las de la migración de B8.2:
 * los campos de las fotos y los formatos que acepta `ai_edit_proposal`.
 */
/**
 * La foto de la propuesta y los formatos que acepta la edición, como están
 * hoy. D85 (docs/09, migración 20261030020000) cambió las dos funciones (el
 * texto de la publicación y el formato «historia»): se leen de la última
 * migración que las define, no de la de B8.2.
 */
const MIGRATION = [
  latestFunctionBody("ai_proposal_snapshot"),
  latestFunctionBody("ai_edit_proposal"),
].join("\n");
/** La foto del guion vigente (ai_script_snapshot v2, con los prompts de B8.4). */
const SCRIPT_MIGRATION = readFileSync(
  "supabase/migrations/20261026020000_ia_guion_prompts.sql",
  "utf8"
);

const proposal = (over: Partial<ContentProposal> = {}): ContentProposal => ({
  id: "p1",
  title: "El rack en la parrilla",
  format: "video_corto",
  hook: "¿Con o sin ají?",
  script_outline: "Prender la parrilla\nSellar el rack\n",
  best_time: "viernes 19h",
  effort: "bajo",
  why: "Lo más comentado de la semana",
  evidence: [],
  rubric_score: 80,
  status: "propuesta",
  decline_reason: null,
  dish: "Rack de cordero",
  variant_of: null,
  origin: "resumen",
  menu_item_id: "m1",
  edited: false,
  version: 1,
  ai_rejected_reason: null,
  superseded_at: null,
  ai_label_confirmed: false,
  // D85 (docs/09): la propuesta trae también lo que escribió la IA, la red y
  // el texto listo; vacíos, como las anteriores a D85, no cambian el prompt.
  pillar: null,
  cta: null,
  business_reason: null,
  success_metric: null,
  platforms: [],
  post_text: null,
  ...over,
});
const script: ContentScript = {
  proposal_id: "p1",
  scenes: [
    { from_s: 0, to_s: 3, shot: "Primer plano", on_screen: "¿Ají?", voice: "" },
    { from_s: 3, to_s: 9, shot: "La parrilla", on_screen: "", voice: "Así se sella" },
  ],
  caption: "Viernes de rack",
  hashtags: ["#quito", "#cordero"],
  duration_s: 15,
  image_prompts: [
    { scene_index: 0, prompt: "El rack servido, luz de ventana" },
    { scene_index: 1, prompt: "La parrilla con el fuego" },
  ],
  video_prompt: "Video vertical de 15 s: el rack, la parrilla y el corte",
  edited: false,
  version: 2,
};

describe("las listas del panel (B8.3)", () => {
  it("lo reemplazado al rehacer, lo rechazado por la rúbrica y lo vigente van separados", () => {
    const groups = groupProposals([
      proposal({ id: "a" }),
      proposal({
        id: "b",
        status: "descartada",
        ai_rejected_reason: "B1: sin evidencia",
      }),
      proposal({ id: "c", superseded_at: "2026-10-19T12:00:00Z" }),
      // Una rechazada que después reemplazó otra corrida va con las reemplazadas.
      proposal({
        id: "d",
        status: "descartada",
        ai_rejected_reason: "B5",
        superseded_at: "2026-10-19T12:00:00Z",
      }),
      proposal({ id: "e", status: "descartada", decline_reason: "no va" }),
    ]);
    expect(groups.current.map((p) => p.id)).toEqual(["a", "e"]);
    expect(groups.rejected.map((p) => p.id)).toEqual(["b"]);
    expect(groups.superseded.map((p) => p.id)).toEqual(["c", "d"]);
  });

  it("la versión a la vista es la última de cada clase, y la 1 si no hay", () => {
    expect(
      latestVersions([
        { kind: "proposal", version: 1 },
        { kind: "proposal", version: 3 },
        { kind: "script", version: 2 },
      ])
    ).toEqual({ proposal: 3, script: 2 });
    expect(latestVersions([])).toEqual({ proposal: 1, script: 1 });
    expect(latestVersions(null)).toEqual({ proposal: 1, script: 1 });
  });

  it("los campos del editor y de las versiones son los de las fotos de la base", () => {
    for (const field of PROPOSAL_FIELDS)
      expect(MIGRATION).toContain(`'${field}', p.${field}`);
    for (const field of SCRIPT_FIELDS)
      expect(SCRIPT_MIGRATION).toContain(`'${field}', s.${field}`);
    expect(MIGRATION).toContain(
      `c_formats constant text[] := array[${PROPOSAL_FORMATS.map((f) => `'${f}'`).join(", ")}]`
    );
    expect(FIELD_MAX).toMatchObject({ title: 200, hook: 300, why: 1200, caption: 2200 });
  });
});

describe("las versiones (B8.3)", () => {
  it("dice qué cambió de una a la siguiente, en el orden del editor", () => {
    const v1 = { title: "A", hook: "h", why: null };
    expect(versionChanges(null, v1, PROPOSAL_FIELDS)).toEqual([]);
    expect(
      versionChanges(v1, { ...v1, why: "porque", title: "B" }, PROPOSAL_FIELDS)
    ).toEqual(["title", "why"]);
    expect(
      versionChanges(
        { scenes: [{ shot: "a" }], hashtags: ["#x"] },
        { scenes: [{ shot: "b" }], hashtags: ["#x"] },
        SCRIPT_FIELDS
      )
    ).toEqual(["scenes"]);
  });
});

describe("lo que se manda al editar (B8.3)", () => {
  it("la propuesta: solo lo que cambió, vacío como null, con la versión a la vista", () => {
    const before = proposalForm(proposal({ version: 2 }));
    expect(proposalEditPayload(before, before, 2)).toEqual({
      fields: [],
      p: { version: 2 },
    });
    const after = { ...before, title: "  Nuevo título ", hook: "", effort: "medio" };
    expect(proposalEditPayload(before, after, 2)).toEqual({
      fields: ["title", "hook", "effort"],
      p: { version: 2, title: "Nuevo título", hook: null, effort: "medio" },
    });
    // Solo espacios de más no es un cambio.
    expect(
      proposalEditPayload(before, { ...before, why: `${before.why}  ` }, 2).fields
    ).toEqual([]);
  });

  it("el guion: las escenas, el texto, los hashtags con su «#» y la duración", () => {
    const before = scriptForm(script);
    expect(scriptEditPayload(before, before, 2)).toEqual({
      fields: [],
      p: { version: 2 },
    });
    const scenes = before.scenes.map((s, i) =>
      i === 1 ? { ...s, voice: " Así se sella bien " } : s
    );
    const after = {
      ...before,
      scenes,
      hashtags: "quito, #cordero  parrilla",
      duration_s: "20",
    };
    const { fields, p } = scriptEditPayload(before, after, 2);
    expect(fields).toEqual(["scenes", "hashtags", "duration_s"]);
    expect(p).toMatchObject({
      version: 2,
      hashtags: ["#quito", "#cordero", "#parrilla"],
      duration_s: 20,
    });
    expect((p.scenes as ContentScript["scenes"])[1].voice).toBe("Así se sella bien");
    expect(scriptEditPayload(before, { ...before, duration_s: "" }, 2).p).toMatchObject({
      duration_s: null,
    });
    expect(parseHashtags(" #a,,b  # ")).toEqual(["#a", "#b"]);
  });

  it("los prompts (B8.4): sin espacios de más, sin los vacíos y el de video vacío como null", () => {
    const before = scriptForm(script);
    const after = {
      ...before,
      image_prompts: [
        { scene_index: 0, prompt: "  El rack servido de cerca " },
        { scene_index: 1, prompt: "   " },
      ],
      video_prompt: "  ",
    };
    const { fields, p } = scriptEditPayload(before, after, 2);
    expect(fields).toEqual(["image_prompts", "video_prompt"]);
    expect(p).toEqual({
      version: 2,
      image_prompts: [{ scene_index: 0, prompt: "El rack servido de cerca" }],
      video_prompt: null,
    });
  });
});

describe("Copiar prompt (B8.3)", () => {
  const labels: PromptLabels = {
    intro: "Produce esta publicación:",
    title: "Título",
    format: "Formato",
    hook: "Gancho",
    outline: "Pasos",
    best_time: "Horario",
    dish: "Plato",
    // D85 (docs/09): la red y el texto listo; las propuestas de aquí no los traen.
    platforms: "Redes",
    platform: (key) => key,
    post_text: "Texto listo para pegar",
    script: "Guion",
    scene: (s) => `${s.from_s}–${s.to_s} s: ${s.shot}`,
    caption: "Texto",
    hashtags: "Hashtags",
    duration: (seconds) => `Duración: ${seconds} s`,
    video_prompt: "Prompt del video",
    image_prompt: (scene) => `Imagen de la escena ${scene}`,
  };

  it("lleva lo que hay que producir, sin el porqué ni la evidencia", () => {
    const text = proposalPrompt(proposal(), null, labels);
    expect(text).toBe(
      [
        "Produce esta publicación:",
        "",
        "Título: El rack en la parrilla",
        "Formato: video_corto",
        "Gancho: ¿Con o sin ají?",
        "Pasos:",
        "1. Prender la parrilla",
        "2. Sellar el rack",
        "Horario: viernes 19h",
        "Plato: Rack de cordero",
      ].join("\n")
    );
    expect(text).not.toContain("Lo más comentado");
  });

  it("con guion, suma las escenas, el texto, los hashtags y la duración", () => {
    const text = proposalPrompt(proposal({ hook: null, dish: null }), script, labels);
    expect(text).toContain("Guion:\n0–3 s: Primer plano\n3–9 s: La parrilla");
    expect(text).toContain("Texto: Viernes de rack");
    expect(text).toContain("Hashtags: #quito #cordero");
    expect(text).toContain("Duración: 15 s");
    expect(text).not.toContain("Gancho");
    expect(text).not.toContain("Plato");
  });

  it("los prompts del guion van con las reglas fijas una sola vez, al final (B8.4)", () => {
    const text = proposalPrompt(proposal(), script, labels);
    expect(text).toContain(
      "Prompt del video: Video vertical de 15 s: el rack, la parrilla y el corte\n" +
        "Imagen de la escena 1: El rack servido, luz de ventana\n" +
        "Imagen de la escena 2: La parrilla con el fuego"
    );
    expect(text.match(/Reglas que no se cambian:/g)).toHaveLength(1);
    expect(text.trimEnd().endsWith(`- ${MEDIA_RULES.at(-1)}`)).toBe(true);
    // Sin prompts (un guion de antes de B8.4), sin reglas.
    const old = { ...script, image_prompts: [], video_prompt: null };
    expect(proposalPrompt(proposal(), old, labels)).not.toContain("Reglas");
  });
});
