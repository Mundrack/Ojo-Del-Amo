import { describe, expect, it } from "vitest";
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { buildPayload, type BoardPost } from "@/lib/ai/payload";
import { personalDataIn, sanitizeText } from "@/lib/ai/privacy";

/**
 * Lote semanal de IA (H22): al proveedor solo van agregados y publicaciones
 * públicas de marcas, nunca datos personales. Antes vivía en
 * `ia-lote.test.ts`, que pasaba de 300 líneas.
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
const { payload } = buildPayload({
  weekStart: "2026-10-12",
  profile: "Perfil de prueba",
  posts: [post("a", 120, { is_outlier: true }), post("b", 10), post("c", 8)],
  dishes: [{ menu_item_id: "m1", name: "Rack de cordero", units: 40, revenue: 1000 }],
  coverage: [],
});

describe("privacidad del payload", () => {
  it("encuentra claves y valores con forma de dato personal", () => {
    expect(
      personalDataIn({
        a: { customer_phone: "x" },
        b: [{ billing_id: "1" }],
        c: "x@y.com",
      })
    ).toEqual([
      "payload.a.customer_phone (clave)",
      "payload.b[0].billing_id (clave)",
      "payload.c (correo)",
    ]);
    expect(personalDataIn({ c: "llama al 0991234567" })).toEqual([
      "payload.c (número de 7 o más dígitos)",
    ]);
  });

  it("el texto público se limpia y el payload armado queda sin datos personales", () => {
    expect(sanitizeText("Pedidos 099 123 4567 o pedidos@local.ec")).toBe(
      "Pedidos [número] o [correo]"
    );
    const dirty = buildPayload({
      weekStart: "2026-10-12",
      profile: "Perfil",
      posts: [
        post("d", 5, { caption_public: "Escríbenos a hola@marca.ec o al 0987654321" }),
      ],
      dishes: [],
      coverage: [],
    });
    expect(personalDataIn(dirty.payload)).toEqual([]);
    expect(personalDataIn(payload)).toEqual([]);
  });

  it("los casos de evaluación no tienen datos personales", () => {
    const dir = join("ai", "eval", "cases");
    const cases = readdirSync(dir);
    expect(cases.length).toBeGreaterThanOrEqual(3);
    for (const id of cases) {
      const input = JSON.parse(readFileSync(join(dir, id, "input.json"), "utf8"));
      expect(personalDataIn({ ...input, profile: null }), id).toEqual([]);
    }
  });
});
