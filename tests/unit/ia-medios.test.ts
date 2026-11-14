import { describe, expect, it } from "vitest";
import { readFileSync } from "node:fs";
import {
  base64ToBytes,
  bytesToBase64,
  dishPhotoMime,
  GEMINI_IMAGE_MODEL,
  GEMINI_IMAGE_PRICE_PER_MTOK,
  GEMINI_INTERACTIONS_URL,
  httpFailureNote,
  IMAGE_ASPECT_RATIO,
  IMAGE_OUTPUT_TOKENS,
  imageCostUsd,
  imageExtension,
  imageRequest,
  imageWorstCaseUsd,
  IMAGE_STEP,
  MAX_MEDIA_BYTES,
  parseImageReply,
  SIMULATED_MODEL,
  simulatedImageReply,
} from "@/lib/ai/gemini";
import { MEDIA_RULES } from "@/lib/ai/media-rules";
import { PER_CALL_CAP_USD } from "@/lib/ai/models";
import {
  activeImages,
  AI_LABEL_LINE,
  IMAGE_QUOTA,
  mediaByProposal,
  publishMissing,
  readyImages,
  signablePaths,
  type MediaRow,
} from "@/lib/content-media-pure";
import { storagePathFromUrl } from "@/lib/menu-images";
import { detectMime } from "@/supabase/functions/_shared/files";

/**
 * Las imágenes con IA (B8.6, docs/16 §8 y §14): la petición a Google (solo
 * la foto del plato y el prompt con sus reglas), la lectura de la respuesta,
 * lo que cuesta y su peor caso, la respuesta simulada de la pila local y las
 * reglas puras del panel, con sus gemelas de la base.
 */
const MIGRATION = readFileSync(
  "supabase/migrations/20261026040000_ia_medios.sql",
  "utf8"
);
const EDGE = readFileSync("supabase/functions/ai-media/index.ts", "utf8");
const PHOTO = { mime: "image/webp", base64: "UklGRg==" };

/** Una respuesta completa de la API de interacciones, con la forma de la documentación. */
const reply = (over: Record<string, unknown> = {}) => ({
  id: "int-1",
  status: "completed",
  steps: [
    { type: "thought", content: [] },
    {
      type: "model_output",
      content: [
        { type: "text", text: "Aquí está la imagen." },
        { type: "image", mime_type: "image/png", data: "QUJD" },
        { type: "image", mime_type: "image/png", data: "REVG" },
      ],
    },
  ],
  usage: {
    total_input_tokens: 1400,
    total_output_tokens: 1180,
    total_thought_tokens: 200,
    output_tokens_by_modality: [
      { modality: "image", tokens: 1120 },
      { modality: "text", tokens: 60 },
    ],
  },
  ...over,
});

describe("la petición a Google", () => {
  it("lleva solo el modelo, el prompt con sus reglas, la foto del plato y el formato", () => {
    const body = imageRequest("El plato sobre la mesa", PHOTO, "1K");
    expect(Object.keys(body).sort()).toEqual(["input", "model", "response_format"]);
    expect(body.model).toBe(GEMINI_IMAGE_MODEL);
    expect(body.input).toHaveLength(2);
    expect(body.input[0].type).toBe("text");
    expect(body.input[0].text?.startsWith("El plato sobre la mesa\n\n")).toBe(true);
    for (const rule of MEDIA_RULES) expect(body.input[0].text).toContain(rule);
    expect(body.input[1]).toEqual({
      type: "image",
      mime_type: "image/webp",
      data: "UklGRg==",
    });
    expect(body.response_format).toEqual({
      type: "image",
      mime_type: "image/png",
      aspect_ratio: IMAGE_ASPECT_RATIO,
      image_size: "1K",
    });
  });

  it("un prompt que ya traía las reglas no las repite", () => {
    const once = imageRequest("El plato", PHOTO, "2K").input[0].text ?? "";
    const twice = imageRequest(once, PHOTO, "2K").input[0].text ?? "";
    expect(twice).toBe(once);
  });

  it("la foto va con su tipo por la extensión; lo que Google no acepta, no", () => {
    expect(dishPhotoMime("platos/a.webp")).toBe("image/webp");
    expect(dishPhotoMime("platos/a.jpg")).toBe("image/jpeg");
    expect(dishPhotoMime("platos/a.png")).toBe("image/png");
    expect(dishPhotoMime("platos/a.gif")).toBeNull();
    expect(dishPhotoMime("platos/sin-extension")).toBeNull();
  });

  it("la foto sale solo del bucket de la carta (nunca una URL de afuera)", () => {
    const id = "123e4567-e89b-12d3-a456-426614174000";
    expect(
      storagePathFromUrl(
        `http://127.0.0.1:54321/storage/v1/object/public/menu-images/platos/${id}.webp`
      )
    ).toBe(`platos/${id}.webp`);
    expect(storagePathFromUrl(`https://otro.example.com/platos/${id}.webp`)).toBeNull();
    expect(
      storagePathFromUrl(
        `http://127.0.0.1:54321/storage/v1/object/public/menu-images/../payment-receipts/${id}.png`
      )
    ).toBeNull();
    expect(EDGE).toContain("storagePathFromUrl(ctx.dish_photo_url)");
    expect(EDGE).toContain(".from(MENU_IMAGES_BUCKET)");
    expect(EDGE).not.toMatch(/fetch\(ctx\.dish_photo_url/);
  });
});

describe("las constantes de Google y su gemela en la base", () => {
  it("la API de interacciones, los precios de docs/16 §8 y lo que anota cada corrida", () => {
    expect(GEMINI_INTERACTIONS_URL).toBe(
      "https://generativelanguage.googleapis.com/v1beta/interactions"
    );
    expect(GEMINI_IMAGE_PRICE_PER_MTOK).toEqual({
      input: 1.5,
      outputText: 7.5,
      outputImage: 30,
    });
    // ai_reserve y ai_log_run solo aceptan a Google en los pasos de medios (B8.5).
    expect(IMAGE_STEP.split("_")[0]).toBe("imagen");
    expect(SIMULATED_MODEL).not.toBe(GEMINI_IMAGE_MODEL);
    expect(EDGE).toContain("const model = key ? GEMINI_IMAGE_MODEL : SIMULATED_MODEL;");
  });

  it("el peso máximo es el del bucket y de la tabla", () => {
    expect(MIGRATION).toContain(`false, ${MAX_MEDIA_BYTES},`);
    expect(MIGRATION).toContain(`bytes between 1 and ${MAX_MEDIA_BYTES}`);
  });
});

describe("lo que cuesta", () => {
  it("el peor caso de una imagen cabe en el tope por llamada y en el semanal de las imágenes", () => {
    expect(imageWorstCaseUsd("1K")).toBe(0.0621);
    expect(imageWorstCaseUsd("2K")).toBe(0.0789);
    for (const size of ["1K", "2K"] as const) {
      expect(imageWorstCaseUsd(size)).toBeLessThanOrEqual(PER_CALL_CAP_USD);
      // El tope semanal de las imágenes (B8.5) llega a 0,50: al menos 6 reservas.
      expect(Math.floor(0.5 / imageWorstCaseUsd(size))).toBeGreaterThanOrEqual(6);
    }
  });

  it("cobra la entrada, el texto y el pensamiento al precio del texto y la imagen al suyo", () => {
    const parsed = parseImageReply(reply());
    expect(parsed.usage).toEqual({
      inputTokens: 1400,
      outputTokens: 1180,
      thoughtTokens: 200,
      imageTokens: 1120,
    });
    // (1400 × 1,5 + (60 + 200) × 7,5 + 1120 × 30) / 1e6 = 0,03765 → 0,0377
    expect(imageCostUsd(parsed.usage!)).toBe(0.0377);
  });

  it("sin el detalle por modalidad, toda la salida se cobra como imagen (lo más caro)", () => {
    const parsed = parseImageReply(
      reply({ usage: { total_input_tokens: 1000, total_output_tokens: 1200 } })
    );
    expect(parsed.usage?.imageTokens).toBe(1200);
    expect(imageCostUsd(parsed.usage!)).toBe(0.0375);
  });

  it("una respuesta sin uso no trae costo: la Edge Function anota el peor caso", () => {
    expect(parseImageReply(reply({ usage: undefined })).usage).toBeNull();
    expect(EDGE).toContain("parsed.usage ? imageCostUsd(parsed.usage) : worst");
  });

  it("la imagen simulada cuesta lo de una imagen real, sin pasar el peor caso", () => {
    for (const size of ["1K", "2K"] as const) {
      const parsed = parseImageReply(simulatedImageReply(size));
      expect(parsed.ok).toBe(true);
      expect(parsed.usage?.imageTokens).toBe(IMAGE_OUTPUT_TOKENS[size]);
      expect(imageCostUsd(parsed.usage!)).toBeGreaterThan(0);
      expect(imageCostUsd(parsed.usage!)).toBeLessThanOrEqual(imageWorstCaseUsd(size));
    }
  });
});

describe("la respuesta de Google", () => {
  it("toma la última imagen de la salida del modelo", () => {
    const parsed = parseImageReply(reply());
    expect(parsed).toMatchObject({ ok: true, mime: "image/png", data: "REVG" });
  });

  it("sin imagen, el motivo lleva lo que dijo Google, recortado", () => {
    const said = "No puedo generar esa imagen. ".repeat(20);
    const parsed = parseImageReply(
      reply({
        steps: [{ type: "model_output", content: [{ type: "text", text: said }] }],
      })
    );
    expect(parsed.ok).toBe(false);
    if (parsed.ok) return;
    expect(
      parsed.note.startsWith("Google no devolvió una imagen: «No puedo generar")
    ).toBe(true);
    expect(parsed.note.length).toBeLessThanOrEqual(300);
    expect(parseImageReply(reply({ steps: [] }))).toMatchObject({
      ok: false,
      note: "Google no devolvió una imagen.",
    });
  });

  it("una interacción que no terminó dice su estado y el error de Google", () => {
    const parsed = parseImageReply(
      reply({ status: "failed", errors: [{ message: "Safety filter" }] })
    );
    expect(parsed).toMatchObject({
      ok: false,
      note: "Google respondió «failed»: Safety filter",
    });
    expect(parseImageReply(null)).toMatchObject({ ok: false });
  });

  it("un tipo de imagen que no se guarda no entra", () => {
    const parsed = parseImageReply(
      reply({
        steps: [
          {
            type: "model_output",
            content: [{ type: "image", mime_type: "image/gif", data: "R0lG" }],
          },
        ],
      })
    );
    expect(parsed.ok).toBe(false);
    expect(imageExtension("image/png")).toBe("png");
    expect(imageExtension("image/jpeg")).toBe("jpg");
    expect(imageExtension("image/gif")).toBeNull();
  });

  it("el HTTP de error dice qué hacer (Google no cobra esas llamadas)", () => {
    expect(httpFailureNote(401)).toContain("Configuración → IA");
    expect(httpFailureNote(403)).toContain("clave");
    expect(httpFailureNote(402)).toContain("prepago");
    expect(httpFailureNote(429)).toContain("esperar");
    expect(httpFailureNote(500)).toBe(
      "Google respondió HTTP 500: no se generó la imagen."
    );
    expect(EDGE).toMatch(
      /if \(!res\.ok\)\s+return \{ note: httpFailureNote\(res\.status\), cost: 0,/
    );
  });

  it("la imagen simulada es un PNG de verdad (por sus primeros bytes)", () => {
    const parsed = parseImageReply(simulatedImageReply("1K"));
    if (!parsed.ok) throw new Error(parsed.note);
    const bytes = base64ToBytes(parsed.data);
    expect(bytes && detectMime(bytes)).toBe("image/png");
  });

  it("base64 de ida y vuelta, también con archivos grandes", () => {
    const big = Uint8Array.from({ length: 200_000 }, (_, i) => i % 251);
    expect(base64ToBytes(bytesToBase64(big))).toEqual(big);
    expect(base64ToBytes("no es base64 ✗")).toBeNull();
  });
});

const row = (over: Partial<MediaRow> = {}): MediaRow => ({
  id: "m1",
  proposal_id: "p1",
  kind: "imagen",
  scene_index: 0,
  status: "listo",
  storage_path: "t/p1/m1.png",
  error_note: null,
  looks_real: false,
  // D88 (docs/09): la fila trae si se hizo con IA; una imagen generada, siempre.
  made_with_ai: true,
  discarded_at: null,
  discard_reason: null,
  file_removed_at: null,
  // D85 (docs/09): la fila trae también cómo se hizo (el panel lo muestra plegado).
  prompt: "El plato",
  model: "simulado",
  cost_usd: 0,
  source_photo_url: null,
  created_at: "2026-10-01T12:00:00Z",
  ...over,
});

describe("las imágenes en el panel", () => {
  it("se firma solo lo listo con archivo; lo borrado y lo que falló, no", () => {
    expect(
      signablePaths([
        row(),
        row({ id: "m2", status: "fallido", storage_path: null }),
        row({ id: "m3", storage_path: "t/p1/m3.png", file_removed_at: "2026-10-01" }),
        row({ id: "m4", kind: "video", storage_path: "t/p1/m4.mp4" }),
      ])
      // D88 (docs/09): desde el video subido, el video listo también se firma.
    ).toEqual(["t/p1/m1.png", "t/p1/m4.mp4"]);
  });

  it("se agrupan por propuesta con su miniatura; lo que no es una imagen conocida se salta", () => {
    const urls = new Map([["t/p1/m1.png", "https://firmada/m1"]]);
    const grouped = mediaByProposal(
      [
        row(),
        row({ id: "m2", proposal_id: "p2", status: "generando", storage_path: null }),
        row({ id: "m3", status: "rara" }),
        // D88 (docs/09): el video subido ya es un medio conocido (con su archivo);
        // un tipo que no existe sigue saltándose.
        row({ id: "m4", kind: "video", storage_path: "t/p1/m4.mp4" }),
        row({ id: "m6", kind: "audio" }),
        row({ id: "m5", storage_path: "t/p1/m5.png", file_removed_at: "2026-10-01" }),
      ],
      urls
    );
    expect(Object.keys(grouped).sort()).toEqual(["p1", "p2"]);
    expect(grouped.p1.map((m) => [m.id, m.url])).toEqual([
      ["m1", "https://firmada/m1"],
      ["m4", null],
      ["m5", null],
    ]);
    expect(grouped.p2[0]).toMatchObject({ status: "generando", url: null });
  });

  it("el cupo cuenta lo activo; publicar pide la casilla de cada lista y la etiqueta", () => {
    const media = mediaByProposal(
      [
        row(),
        row({ id: "m2", looks_real: true }),
        row({ id: "m3", status: "fallido", storage_path: null }),
        row({ id: "m4", discarded_at: "2026-10-24", discard_reason: "otro color" }),
        row({ id: "m5", status: "pedido", storage_path: null }),
      ],
      new Map()
    ).p1;
    expect(activeImages(media).map((m) => m.id)).toEqual(["m1", "m2", "m5"]);
    expect(readyImages(media).map((m) => m.id)).toEqual(["m1", "m2"]);
    expect(publishMissing(media, false)).toEqual({ unconfirmed: 1, label: true });
    expect(publishMissing(media, true)).toEqual({ unconfirmed: 1, label: false });
    expect(publishMissing([], false)).toEqual({ unconfirmed: 0, label: false });
  });

  it("la limpieza diaria borra los archivos con las funciones de la conservación (B8.8)", () => {
    const cleanup = readFileSync("supabase/functions/receipt-cleanup/index.ts", "utf8");
    expect(cleanup).toContain('const MEDIA = "marketing-media";');
    expect(cleanup).toMatch(
      /removeListed\(\s*MEDIA,\s*"ai_media_to_remove",\s*"ai_media_mark_removed"\s*\)/
    );
    for (const fn of ["ai_media_to_remove(int)", "ai_media_mark_removed(uuid[])"])
      expect(MIGRATION).toContain(
        `grant execute on function public.${fn} to service_role;`
      );
  });

  it("las gemelas del panel dicen lo mismo que la base", () => {
    expect(MIGRATION).toContain(`c_label      constant text := '${AI_LABEL_LINE}';`);
    expect(MIGRATION).toContain(`c_image_quota constant integer := ${IMAGE_QUOTA};`);
    expect(MIGRATION).toContain("insert into storage.buckets");
    expect(MIGRATION).toMatch(
      /values \('marketing-media', 'marketing-media', false, 52428800/
    );
  });
});
