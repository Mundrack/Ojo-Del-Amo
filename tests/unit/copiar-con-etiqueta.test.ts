import { describe, expect, it } from "vitest";
import {
  AI_LABEL_BOTH_LINE,
  AI_LABEL_LINE,
  AI_LABEL_VIDEO_LINE,
  mediaByProposal,
  postTextWithLabel,
  type MediaRow,
} from "@/lib/content-media-pure";

/**
 * «Copiar texto» (D85) y la etiqueta «Hecho con IA» que nombra lo que hay
 * (D88), juntas al integrar el lote 2a (3-nov, docs/09 D88): lo copiado
 * termina con la misma línea que `ai_decide_proposal` v4 agrega al publicar
 * (`labelLineFor`, gemela de `ai_label_line`): la de las imágenes, la del
 * video o la de los dos, y ninguna si nada listo se hizo con IA. Puro: sin
 * base ni red.
 */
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
  prompt: "El rack servido, luz de ventana",
  model: "gemini-imagen",
  cost_usd: "0.039",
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
    model: null,
    cost_usd: 0,
    ...over,
  });
const copied = (rows: MediaRow[]) =>
  postTextWithLabel("Así sale el rack #quito", mediaByProposal(rows, new Map()).p1 ?? []);

describe("lo que se copia lleva la línea «Hecho con IA» de lo que hay (D85 y D88)", () => {
  it("solo imágenes con IA: la línea de las imágenes", () => {
    expect(copied([row()])).toBe(`Así sale el rack #quito\n\n${AI_LABEL_LINE}`);
  });

  it("un video hecho con IA, solo: la línea del video", () => {
    expect(copied([video()])).toBe(`Así sale el rack #quito\n\n${AI_LABEL_VIDEO_LINE}`);
  });

  it("imágenes y un video con IA: la línea de los dos, una sola vez", () => {
    expect(copied([row(), video()])).toBe(
      `Así sale el rack #quito\n\n${AI_LABEL_BOTH_LINE}`
    );
    const already = mediaByProposal([row(), video()], new Map()).p1 ?? [];
    expect(postTextWithLabel(`Texto\n\n${AI_LABEL_BOTH_LINE}`, already)).toBe(
      `Texto\n\n${AI_LABEL_BOTH_LINE}`
    );
  });

  it("un video que el equipo grabó sin IA no pide la etiqueta; con imágenes, solo la de ellas", () => {
    expect(copied([video({ made_with_ai: false })])).toBe("Así sale el rack #quito");
    expect(copied([row(), video({ made_with_ai: false })])).toBe(
      `Así sale el rack #quito\n\n${AI_LABEL_LINE}`
    );
  });

  it("lo que no está listo o se descartó no cuenta", () => {
    expect(copied([video({ status: "pedido" })])).toBe("Así sale el rack #quito");
    expect(copied([video({ discarded_at: "2026-11-02T00:00:00Z" })])).toBe(
      "Así sale el rack #quito"
    );
  });
});
