import { describe, expect, it } from "vitest";
import { readFileSync } from "node:fs";
import { createBudget } from "@/lib/ai/budget";
import { MEDIA_RULES, withMediaRules } from "@/lib/ai/media-rules";
import { buildPayload } from "@/lib/ai/payload";
import { fakeProvider } from "@/lib/ai/provider";
import {
  IMAGE_PROMPTS,
  MAX_IMAGE_PROMPT,
  MAX_VIDEO_PROMPT,
  parseScript,
  SCRIPT_TOOL,
} from "@/lib/ai/script-schema";
import { writeScript } from "@/lib/ai/scripts";
import { simulatedProvider } from "@/lib/ai/simulated";

/**
 * El guion con sus prompts (B8.4, docs/16 §8): tres prompts de imagen (cada
 * uno con su escena) y uno de video, recortados a los largos de la base, y
 * las reglas fijas que pone el código al usarlos (nunca la IA ni el equipo).
 * Proveedores simulados: sin red ni costo.
 */
const MIGRATION = readFileSync(
  "supabase/migrations/20261026020000_ia_guion_prompts.sql",
  "utf8"
);
const scene = (from_s: number, to_s: number) => ({
  from_s,
  to_s,
  shot: "Plano",
  on_screen: "",
  voice: "",
});
const script = (over: Record<string, unknown> = {}) => ({
  scenes: [scene(0, 2), scene(2, 8)],
  caption: "Texto",
  hashtags: ["#quito"],
  duration_s: 8,
  image_prompts: [
    { scene_index: 0, prompt: " El plato de cerca " },
    { scene_index: 1, prompt: "La parrilla" },
    { scene_index: 1, prompt: "El corte" },
  ],
  video_prompt: " Video vertical de 8 s ",
  ...over,
});

describe("los prompts del guion (B8.4)", () => {
  it("el esquema pide tres de imagen y uno de video; los largos son los de la base", () => {
    const schema = SCRIPT_TOOL.inputSchema as {
      required: string[];
      properties: Record<string, { minItems?: number; maxItems?: number }>;
    };
    expect(schema.required).toEqual(
      expect.arrayContaining(["image_prompts", "video_prompt"])
    );
    expect(schema.properties.image_prompts).toMatchObject({
      minItems: IMAGE_PROMPTS,
      maxItems: IMAGE_PROMPTS,
    });
    expect(MIGRATION).toContain(`c_images_max constant integer := ${IMAGE_PROMPTS};`);
    expect(MIGRATION).toContain(`c_image_max  constant integer := ${MAX_IMAGE_PROMPT};`);
    expect(MIGRATION).toContain(`c_video_max  constant integer := ${MAX_VIDEO_PROMPT};`);
  });

  it("los recorta, lleva una escena que no existe a la más cercana y quita los vacíos", () => {
    const parsed = parseScript(
      script({
        image_prompts: [
          { scene_index: 7, prompt: "x".repeat(MAX_IMAGE_PROMPT + 50) },
          { scene_index: 0, prompt: "   " },
          { scene_index: 0, prompt: " El plato " },
        ],
        video_prompt: "v".repeat(MAX_VIDEO_PROMPT + 10),
      })
    );
    expect(parsed.ok).toBe(true);
    if (!parsed.ok) return;
    expect(parsed.script.image_prompts.map((p) => p.scene_index)).toEqual([1, 0]);
    expect([...parsed.script.image_prompts[0].prompt]).toHaveLength(MAX_IMAGE_PROMPT);
    expect(parsed.script.image_prompts[1].prompt).toBe("El plato");
    expect([...(parsed.script.video_prompt ?? "")]).toHaveLength(MAX_VIDEO_PROMPT);
    // Sin texto, el de video queda null (la base no guarda uno vacío).
    const empty = parseScript(script({ video_prompt: "  " }));
    expect(empty.ok && empty.script.video_prompt).toBeNull();
  });

  it("un guion sin los prompts no cumple el esquema (se reintenta, como cualquier formato)", () => {
    const { image_prompts: _images, ...without } = script();
    expect(parseScript(without).ok).toBe(false);
    expect(parseScript(script({ image_prompts: [] })).ok).toBe(false);
  });
});

describe("las reglas fijas (B8.4)", () => {
  it("van al final, una sola vez, aunque el prompt ya las trajera", () => {
    const once = withMediaRules("Foto del rack");
    expect(once.startsWith("Foto del rack\n\nReglas que no se cambian:\n")).toBe(true);
    for (const rule of MEDIA_RULES) expect(once).toContain(`- ${rule}`);
    expect(withMediaRules(once)).toBe(once);
    expect(withMediaRules(`${once}\n`)).toBe(once);
  });

  it("dicen lo que el plan exige: personas inventadas y adultas, sin testimonios, el plato real, sin marcas ni texto", () => {
    const text = MEDIA_RULES.join(" ");
    for (const must of [
      "inventadas y adultas",
      "testimonios",
      "plato es el de la foto",
      "marcas",
      "texto",
    ])
      expect(text).toContain(must);
  });
});

describe("el guion de punta a punta con el proveedor simulado", () => {
  it("vuelve con tres prompts de imagen y el de video", async () => {
    const { payload, refs } = buildPayload({
      weekStart: "2026-10-12",
      profile: "Perfil",
      posts: [],
      dishes: [],
      coverage: [],
    });
    void refs;
    const written = await writeScript({
      provider: simulatedProvider(payload),
      budget: createBudget(1, 0),
      skills: { strategist: "e", critic: "c", scripts: "g" },
      proposal: {
        title: "Rack",
        format: "video_corto",
        pillar: "proceso",
        hook: "¿Ají?",
        script_outline: ["a"],
        cta: "¿Sí?",
        best_time: "viernes",
        effort: "bajo",
        menu_item: null,
        business_reason: "margen",
        why: ["porque"],
        evidence: [{ post_ref: "p01", metric: "comments", value: 1 }],
        success_metric: "comentarios",
        // D85 (docs/09): el esquema estricto exige la red y el texto listo para pegar.
        platforms: ["instagram"],
        post_text: "¿Con o sin ají? Cuéntanos en comentarios. #quito",
      },
    });
    expect(written.ok).toBe(true);
    if (!written.ok) return;
    expect(written.script.image_prompts).toHaveLength(IMAGE_PROMPTS);
    expect(written.script.video_prompt).toContain("(simulado)");
  });

  it("un guion vacío de la IA no rompe nada: se reintenta y el resultado dice por qué", async () => {
    const provider = fakeProvider(() => ({ scenes: [] }));
    const written = await writeScript({
      provider,
      budget: createBudget(1, 0),
      skills: { strategist: "e", critic: "c", scripts: "g" },
      proposal: {} as never,
    });
    expect(written.ok).toBe(false);
  });
});
