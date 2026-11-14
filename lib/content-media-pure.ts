/**
 * Las imágenes con IA y el video subido de una propuesta en Marketing →
 * Contenido (B8.6 y D88, docs/16 §8 y §14): tipos y reglas puras del panel.
 * La base decide (el cupo, los estados, el archivo, la casilla «se ve igual
 * al real» y la etiqueta); aquí solo se agrupa lo que llega y se dice qué
 * mostrar.
 */
import { MAX_MEDIA_BYTES } from "@/lib/ai/gemini";
import { DAY_MS } from "@/lib/time-pure";

export type MediaStatus = "pedido" | "generando" | "listo" | "fallido";
/** D88: la imagen la genera Google; el video se sube hecho. */
export type MediaKind = "imagen" | "video";

export interface ProposalMediaItem {
  id: string;
  proposal_id: string;
  /** D85: imagen o video (la conservación del video es de 365 días); D88: el video se sube hecho. */
  kind: MediaKind;
  scene_index: number | null;
  status: MediaStatus;
  /** Por qué falló, tal como lo dejó la Edge Function o la base (se muestra sin reescribir). */
  error_note: string | null;
  looks_real: boolean;
  /** D88: si se hizo con IA (las imágenes generadas, siempre; el video, lo que declaró el dueño). */
  made_with_ai: boolean;
  discarded_at: string | null;
  discard_reason: string | null;
  /** URL firmada de vida corta para la miniatura o el video (lo listo con archivo); null si no hay. */
  url: string | null;
  /** D85: cómo se hizo: el prompt de la escena, el modelo, lo que costó y la foto del plato con que se pidió. */
  prompt: string;
  model: string | null;
  cost_usd: number;
  source_photo_url: string | null;
  created_at: string;
}

/** Las imágenes activas por propuesta: lo mismo que `ai_request_media` (docs/16 §8). */
export const IMAGE_QUOTA = 3;
/** D88: los videos activos por propuesta (`c_video_quota` de `ai_request_media` v2). */
export const VIDEO_QUOTA = 1;
/** D88: el único tipo de video que se sube (el que acepta `ai_media_mark_uploaded`). */
export const VIDEO_MIME = "video/mp4";
/** D88: el peso máximo del video subido: el del bucket `marketing-media`. */
export const MAX_VIDEO_BYTES = MAX_MEDIA_BYTES;
/** La vida de la URL firmada de una miniatura: la página la carga al abrirse. */
export const MEDIA_URL_SECONDS = 300;
/**
 * D88: la del video, una hora: el reproductor pide sus partes con la misma
 * URL mientras se mira, minutos después de abrir la página.
 */
export const VIDEO_URL_SECONDS = 3600;
/**
 * La línea que `ai_decide_proposal` v3 agrega al texto al publicar con
 * imágenes (gemela de su `c_label`; `ia-medios.test.ts` las compara).
 */
export const AI_LABEL_LINE =
  "Hecho con IA: imágenes generadas a partir de la foto real del plato.";
/** D88: la línea con un video hecho con IA (gemela de `ai_label_line`; `ia-video.test.ts`). */
export const AI_LABEL_VIDEO_LINE =
  "Hecho con IA: video generado con inteligencia artificial.";
/** D88: la línea con imágenes y un video hechos con IA. */
export const AI_LABEL_BOTH_LINE =
  "Hecho con IA: imágenes generadas a partir de la foto real del plato y video generado con inteligencia artificial.";

/** D88: la línea «Hecho con IA» según lo listo que es IA (gemela de `ai_label_line`); null si nada. */
export function aiLabelLine(images: boolean, video: boolean): string | null {
  if (images && video) return AI_LABEL_BOTH_LINE;
  if (images) return AI_LABEL_LINE;
  if (video) return AI_LABEL_VIDEO_LINE;
  return null;
}

const STATUSES: ReadonlySet<string> = new Set([
  "pedido",
  "generando",
  "listo",
  "fallido",
]);
const KINDS: ReadonlySet<string> = new Set(["imagen", "video"]);

/** Una fila de `proposal_media` como la lee el panel (sin la URL todavía). */
export interface MediaRow {
  id: string;
  proposal_id: string;
  kind: string;
  scene_index: number | null;
  status: string;
  storage_path: string | null;
  error_note: string | null;
  looks_real: boolean;
  /** D88 (migración 20261030035000). */
  made_with_ai: boolean;
  discarded_at: string | null;
  discard_reason: string | null;
  file_removed_at: string | null;
  prompt: string;
  model: string | null;
  /** Un numeric de Postgres llega como número o como texto. */
  cost_usd: number | string;
  source_photo_url: string | null;
  created_at: string;
}

/**
 * Las rutas que se firman: lo listo, con archivo y sin borrar (lo descartado
 * también se ve hasta que se borra). Desde D88, también el video subido.
 */
export function signablePaths(rows: readonly MediaRow[]): string[] {
  return rows.flatMap((r) =>
    KINDS.has(r.kind) && r.status === "listo" && r.storage_path && !r.file_removed_at
      ? [r.storage_path]
      : []
  );
}

/** Las imágenes y los videos por propuesta, en orden de pedido, con su URL firmada (si la hay). */
export function mediaByProposal(
  rows: readonly MediaRow[],
  urls: ReadonlyMap<string, string>
): Record<string, ProposalMediaItem[]> {
  const out: Record<string, ProposalMediaItem[]> = {};
  for (const r of rows) {
    if (!KINDS.has(r.kind) || !STATUSES.has(r.status)) continue;
    (out[r.proposal_id] ??= []).push({
      id: r.id,
      proposal_id: r.proposal_id,
      kind: r.kind as MediaKind,
      scene_index: r.scene_index,
      status: r.status as MediaStatus,
      error_note: r.error_note,
      looks_real: r.looks_real,
      made_with_ai: r.made_with_ai,
      discarded_at: r.discarded_at,
      discard_reason: r.discard_reason,
      url: (r.storage_path && !r.file_removed_at && urls.get(r.storage_path)) || null,
      prompt: r.prompt,
      model: r.model,
      cost_usd: Number(r.cost_usd),
      source_photo_url: r.source_photo_url,
      created_at: r.created_at,
    });
  }
  return out;
}

/** Lo que ocupa el cupo de ese tipo: ni fallido ni descartado (como `ai_request_media`). */
function active(
  media: readonly ProposalMediaItem[],
  kind: MediaKind
): ProposalMediaItem[] {
  return media.filter(
    (m) => m.kind === kind && m.status !== "fallido" && !m.discarded_at
  );
}

/** Las imágenes que ocupan el cupo. */
export function activeImages(media: readonly ProposalMediaItem[]): ProposalMediaItem[] {
  return active(media, "imagen");
}

/** D88: el video que ocupa el cupo (uno por propuesta). */
export function activeVideos(media: readonly ProposalMediaItem[]): ProposalMediaItem[] {
  return active(media, "video");
}

/** Lo listo sin descartar, imagen o video: lo que pide la casilla antes de publicar. */
export function readyMedia(media: readonly ProposalMediaItem[]): ProposalMediaItem[] {
  return media.filter((m) => m.status === "listo" && !m.discarded_at);
}

/** Las imágenes listas sin descartar. */
export function readyImages(media: readonly ProposalMediaItem[]): ProposalMediaItem[] {
  return readyMedia(media).filter((m) => m.kind === "imagen");
}

/**
 * D88: la línea que la base agrega al publicar con lo listo de ahora
 * (imágenes con IA, un video con IA o los dos); null si nada listo es IA.
 */
export function labelLineFor(media: readonly ProposalMediaItem[]): string | null {
  const ai = readyMedia(media).filter((m) => m.made_with_ai);
  return aiLabelLine(
    ai.some((m) => m.kind === "imagen"),
    ai.some((m) => m.kind === "video")
  );
}

/**
 * Lo que falta para publicar con imágenes o un video (lo mismo que mira
 * `ai_decide_proposal` v4): cuántos listos no tienen la casilla y si falta
 * la etiqueta, que se pide solo si algo listo es IA (D88). Sin nada listo no
 * falta nada.
 */
export function publishMissing(
  media: readonly ProposalMediaItem[],
  labelConfirmed: boolean
): { unconfirmed: number; label: boolean } {
  return {
    unconfirmed: readyMedia(media).filter((m) => !m.looks_real).length,
    label: labelLineFor(media) !== null && !labelConfirmed,
  };
}

/**
 * D85: el texto listo para pegar en la red, con la línea «Hecho con IA» al
 * final (una sola vez) si algo listo sin descartar se hizo con IA: así lo
 * que se copia ya trae la etiqueta que pide D46. Desde D88 es la línea que
 * nombra lo que hay (imágenes, video o los dos), la misma que
 * `ai_decide_proposal` v4 agrega al publicar (`labelLineFor`); un video
 * que no se hizo con IA no la pide.
 */
export function postTextWithLabel(
  text: string,
  media: readonly ProposalMediaItem[]
): string {
  const clean = text.trim();
  const line = labelLineFor(media);
  if (line === null || clean.includes(line)) return clean;
  return clean ? `${clean}\n\n${line}` : line;
}

/**
 * D85 (F-345, pregunta 52): cuántos días se conserva el archivo de una
 * imagen o video con IA. Gemela de `ai_media_to_remove` v2 (migración
 * 20261030020000; `contenido-io.test.ts` las compara): lo descartado, 7
 * días desde el descarte; lo publicado y todo video, 365; lo demás, 90.
 */
export const MEDIA_KEEP_DAYS = {
  discarded: 7,
  published_or_video: 365,
  default: 90,
} as const;
export type MediaRetention = keyof typeof MEDIA_KEEP_DAYS;

/** Qué regla de conservación le toca a un medio según su descarte, su tipo y el estado de su propuesta. */
export function mediaRetention(
  item: Pick<ProposalMediaItem, "discarded_at" | "kind">,
  proposalStatus: string
): MediaRetention {
  if (item.discarded_at) return "discarded";
  if (item.kind === "video" || proposalStatus === "publicada")
    return "published_or_video";
  return "default";
}

/** Cuándo se borra el archivo (ISO), con la misma regla que la base: desde el descarte o desde que se pidió. */
export function mediaRemovalAt(
  item: Pick<ProposalMediaItem, "discarded_at" | "kind" | "created_at">,
  proposalStatus: string
): string {
  const rule = mediaRetention(item, proposalStatus);
  const from = Date.parse(
    (rule === "discarded" ? item.discarded_at : null) ?? item.created_at
  );
  return new Date(from + MEDIA_KEEP_DAYS[rule] * DAY_MS).toISOString();
}

/** D88: por qué el navegador no deja subir ese archivo (la base lo vuelve a mirar). */
export type VideoFileProblem = "only_mp4" | "empty" | "too_large";

/** D88: el archivo elegido es un MP4 de 1 byte a 50 MB; si no, qué le pasa. */
export function videoFileProblem(file: {
  type: string;
  size: number;
}): VideoFileProblem | null {
  if (file.type !== VIDEO_MIME) return "only_mp4";
  if (file.size < 1) return "empty";
  if (file.size > MAX_VIDEO_BYTES) return "too_large";
  return null;
}
