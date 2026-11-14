import { readFileSync } from "node:fs";
import { beforeEach, describe, expect, it, vi } from "vitest";

/**
 * El video hecho se sube a 0 USD y la etiqueta «Hecho con IA» dice lo que
 * hay (D88, migración 20261030035000; docs/16 §8). Lo que mira el panel
 * antes de llamar a la base (el tipo y el peso del archivo, el cupo, qué
 * falta para publicar) y las gemelas de la base (la línea de la etiqueta, el
 * cupo y el peso máximo). Los servicios, con un cliente de Supabase de
 * mentira (como `servicios-sin-textos.test.ts`): la llamada tiene la forma
 * que espera la función. La base lo vuelve a validar todo (la suite
 * `verificar-ia-video-subido.sql`).
 */
const calls = vi.hoisted(() => ({
  rpc: [] as { fn: string; args: unknown }[],
  upload: [] as { bucket: string; path: string; opts: unknown }[],
  rpcData: null as unknown,
}));

vi.mock("@/lib/supabase/lazy-client", () => ({
  loadBrowserClient: async () => ({
    rpc: async (fn: string, args: unknown) => {
      calls.rpc.push({ fn, args });
      return { data: calls.rpcData, error: null };
    },
    storage: {
      from: (bucket: string) => ({
        upload: async (path: string, _file: unknown, opts: unknown) => {
          calls.upload.push({ bucket, path, opts });
          return { error: null };
        },
      }),
    },
  }),
}));

import {
  activeImages,
  activeVideos,
  AI_LABEL_BOTH_LINE,
  AI_LABEL_LINE,
  AI_LABEL_VIDEO_LINE,
  aiLabelLine,
  labelLineFor,
  MAX_VIDEO_BYTES,
  mediaByProposal,
  MEDIA_URL_SECONDS,
  publishMissing,
  readyImages,
  readyMedia,
  signablePaths,
  VIDEO_MIME,
  VIDEO_QUOTA,
  VIDEO_URL_SECONDS,
  videoFileProblem,
  type MediaRow,
} from "@/lib/content-media-pure";
import {
  markVideoUploaded,
  requestVideoUpload,
  uploadProposalVideo,
} from "@/lib/services/content-video";

const MIGRATION = readFileSync(
  "supabase/migrations/20261030035000_video_subido.sql",
  "utf8"
);
const MEDIA_MIGRATION = readFileSync(
  "supabase/migrations/20261026040000_ia_medios.sql",
  "utf8"
);
const EDGE = readFileSync("supabase/functions/ai-media/index.ts", "utf8");
const WHITELIST = readFileSync("scripts/funciones-publicas.json", "utf8");
const MB = 1024 * 1024;

const row = (over: Partial<MediaRow> = {}): MediaRow => ({
  id: "m1",
  proposal_id: "p1",
  kind: "imagen",
  scene_index: 0,
  status: "listo",
  storage_path: "t/p1/m1.png",
  error_note: null,
  looks_real: false,
  made_with_ai: true,
  discarded_at: null,
  discard_reason: null,
  file_removed_at: null,
  // D85 (al integrar el lote 2a): la fila también trae cómo se hizo (el
  // prompt, el modelo, el costo, la foto de entrada y la fecha).
  prompt: "El rack servido, luz de ventana",
  model: null,
  cost_usd: 0,
  source_photo_url: null,
  created_at: "2026-11-01T12:00:00Z",
  ...over,
});
const video = (over: Partial<MediaRow> = {}): MediaRow =>
  row({
    id: "v1",
    kind: "video",
    scene_index: null,
    storage_path: "t/p1/v1.mp4",
    ...over,
  });
const itemsOf = (rows: MediaRow[]) => mediaByProposal(rows, new Map()).p1 ?? [];

beforeEach(() => {
  calls.rpc = [];
  calls.upload = [];
  calls.rpcData = null;
});

describe("el video subido en el panel (D88)", () => {
  it("se firma y se agrupa con su tipo y lo que declaró el dueño", () => {
    expect(signablePaths([video(), video({ id: "v2", status: "pedido" })])).toEqual([
      "t/p1/v1.mp4",
    ]);
    const urls = new Map([["t/p1/v1.mp4", "https://firmada/v1"]]);
    expect(mediaByProposal([video({ made_with_ai: false })], urls).p1).toEqual([
      expect.objectContaining({
        id: "v1",
        kind: "video",
        made_with_ai: false,
        url: "https://firmada/v1",
      }),
    ]);
  });

  it("el video firma por más tiempo que la miniatura: se mira minutos después", () => {
    expect(VIDEO_URL_SECONDS).toBeGreaterThan(MEDIA_URL_SECONDS);
  });

  it("los cupos son por tipo: el video no gasta el de las imágenes", () => {
    const media = itemsOf([
      row(),
      video(),
      video({ id: "v2", status: "fallido", storage_path: null }),
      video({ id: "v3", discarded_at: "2026-11-01", discard_reason: "no sirve" }),
    ]);
    expect(activeImages(media).map((m) => m.id)).toEqual(["m1"]);
    expect(activeVideos(media).map((m) => m.id)).toEqual(["v1"]);
    expect(readyImages(media).map((m) => m.id)).toEqual(["m1"]);
    expect(readyMedia(media).map((m) => m.id)).toEqual(["m1", "v1"]);
    expect(VIDEO_QUOTA).toBe(1);
    expect(MIGRATION).toContain(`c_video_quota constant integer := ${VIDEO_QUOTA};`);
  });

  it("publicar pide la casilla del video y la etiqueta solo si algo listo es IA", () => {
    const team = itemsOf([video({ made_with_ai: false })]);
    expect(publishMissing(team, false)).toEqual({ unconfirmed: 1, label: false });
    expect(
      publishMissing(itemsOf([video({ made_with_ai: false, looks_real: true })]), false)
    ).toEqual({ unconfirmed: 0, label: false });
    const ai = itemsOf([video({ looks_real: true })]);
    expect(publishMissing(ai, false)).toEqual({ unconfirmed: 0, label: true });
    expect(publishMissing(ai, true)).toEqual({ unconfirmed: 0, label: false });
    // Lo que no está listo o se descartó no pide nada.
    expect(
      publishMissing(
        itemsOf([video({ status: "pedido" }), video({ id: "v2", discarded_at: "x" })]),
        false
      )
    ).toEqual({ unconfirmed: 0, label: false });
  });

  it("la línea de la etiqueta dice lo que hay de IA entre lo listo", () => {
    expect(labelLineFor(itemsOf([row()]))).toBe(AI_LABEL_LINE);
    expect(labelLineFor(itemsOf([video()]))).toBe(AI_LABEL_VIDEO_LINE);
    expect(labelLineFor(itemsOf([row(), video()]))).toBe(AI_LABEL_BOTH_LINE);
    expect(labelLineFor(itemsOf([row(), video({ made_with_ai: false })]))).toBe(
      AI_LABEL_LINE
    );
    expect(labelLineFor(itemsOf([video({ made_with_ai: false })]))).toBeNull();
    expect(labelLineFor(itemsOf([video({ status: "pedido" })]))).toBeNull();
  });

  it("el navegador rechaza lo que no es un MP4 de 1 byte a 50 MB antes de pedir nada", () => {
    expect(videoFileProblem({ type: "video/quicktime", size: MB })).toBe("only_mp4");
    expect(videoFileProblem({ type: "", size: MB })).toBe("only_mp4");
    expect(videoFileProblem({ type: VIDEO_MIME, size: 0 })).toBe("empty");
    expect(videoFileProblem({ type: VIDEO_MIME, size: MAX_VIDEO_BYTES + 1 })).toBe(
      "too_large"
    );
    expect(videoFileProblem({ type: VIDEO_MIME, size: MAX_VIDEO_BYTES })).toBeNull();
    expect(videoFileProblem({ type: VIDEO_MIME, size: 1 })).toBeNull();
  });
});

describe("las gemelas del panel dicen lo mismo que la base (D88)", () => {
  it("la línea «Hecho con IA» de cada caso es la de ai_label_line", () => {
    expect(aiLabelLine(true, false)).toBe(AI_LABEL_LINE);
    expect(aiLabelLine(false, true)).toBe(AI_LABEL_VIDEO_LINE);
    expect(aiLabelLine(true, true)).toBe(AI_LABEL_BOTH_LINE);
    expect(aiLabelLine(false, false)).toBeNull();
    for (const line of [AI_LABEL_LINE, AI_LABEL_VIDEO_LINE, AI_LABEL_BOTH_LINE])
      expect(MIGRATION).toContain(`then '${line}'`);
    // La de las imágenes sigue siendo la de la v3 (lo publicado antes no cambia).
    expect(MEDIA_MIGRATION).toContain(
      `c_label      constant text := '${AI_LABEL_LINE}';`
    );
  });

  it("el tope del archivo es el del bucket, el de la tabla y el del cierre", () => {
    expect(MAX_VIDEO_BYTES).toBe(52_428_800);
    expect(MEDIA_MIGRATION).toMatch(
      /values \('marketing-media', 'marketing-media', false, 52428800/
    );
    expect(MIGRATION).toContain(`c_max_bytes constant bigint := ${MAX_VIDEO_BYTES};`);
    expect(MIGRATION).toContain(`c_mime      constant text := '${VIDEO_MIME}';`);
  });

  it("la firma vieja se quita y la lista blanca nombra la nueva", () => {
    expect(MIGRATION).toContain(
      "drop function if exists public.ai_request_media(uuid, text, integer);"
    );
    expect(WHITELIST).toContain(
      '"ai_request_media(p_proposal_id uuid, p_kind text, p_scene_index integer, p_mode text)"'
    );
    expect(WHITELIST).not.toContain(
      '"ai_request_media(p_proposal_id uuid, p_kind text, p_scene_index integer)"'
    );
    // La escena y el modo tienen valor por omisión: la llamada de la imagen no cambia.
    expect(MIGRATION).toContain(
      "p_proposal_id uuid, p_kind text, p_scene_index integer default null, p_mode text default 'generado')"
    );
  });

  it("la Edge Function ai-media sigue pidiendo imágenes con tres argumentos con nombre", () => {
    const call = EDGE.slice(EDGE.indexOf('asCaller.rpc("ai_request_media"'));
    const args = call.slice(0, call.indexOf("});"));
    expect(args).toContain('p_kind: "imagen"');
    expect(args).toContain("p_scene_index: scene");
    expect(args).not.toContain("p_mode");
  });
});

describe("los servicios del video (D88)", () => {
  it("reservar pide el modo subido sin escena; cerrar manda lo que declaró el dueño", async () => {
    calls.rpcData = { ok: true, id: "v1", path: "t/p1/v1.mp4" };
    const reserved = await requestVideoUpload("p1");
    expect(reserved.result).toEqual({ ok: true, id: "v1", path: "t/p1/v1.mp4" });
    await markVideoUploaded("v1", false);
    expect(calls.rpc).toEqual([
      {
        fn: "ai_request_media",
        args: { p_proposal_id: "p1", p_kind: "video", p_mode: "subido" },
      },
      { fn: "ai_media_mark_uploaded", args: { p_id: "v1", p_made_with_ai: false } },
    ]);
  });

  it("sube al bucket privado, como MP4 y sin pisar nada, a la ruta que dio la base", async () => {
    const file = new File([new Uint8Array([0, 0, 0, 24])], "plato.mp4", {
      type: VIDEO_MIME,
    });
    const { error } = await uploadProposalVideo("t/p1/v1.mp4", file);
    expect(error).toBeNull();
    expect(calls.upload).toEqual([
      {
        bucket: "marketing-media",
        path: "t/p1/v1.mp4",
        opts: { contentType: VIDEO_MIME, upsert: false },
      },
    ]);
  });
});
