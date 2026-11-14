import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import { VIDEO_MIME } from "@/lib/content-media-pure";
import type { ServiceResult } from "@/lib/services/rpc";
import type { RpcResult } from "@/lib/types";

/**
 * El video hecho de una propuesta, subido desde Marketing → Contenido (D88,
 * docs/16 §8): la base reserva la subida y su ruta (`ai_request_media` con
 * `p_mode: "subido"`), el archivo sube al bucket privado solo a esa ruta (la
 * policy `marketing_media_admin_insert`) y la base cierra el pedido mirando
 * el archivo que quedó en el almacén (`ai_media_mark_uploaded`), no la
 * respuesta del navegador. Sin textos para la persona (F-362): quien llama revisa
 * `error` y `result.ok` y muestra el `message` de la base.
 */
const MEDIA_BUCKET = "marketing-media";

/** Lo que responde `ai_request_media` al reservar la subida: el pedido y su ruta. */
export type VideoSlot = RpcResult<{ id: string; path: string }>;

/** Reserva la subida del video hecho de una propuesta elegida (uno activo, con guion). */
export async function requestVideoUpload(
  proposalId: string
): Promise<{ result: VideoSlot | null; error: unknown }> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("ai_request_media", {
    p_proposal_id: proposalId,
    p_kind: "video",
    p_mode: "subido",
  });
  return { result: (data as VideoSlot | null) ?? null, error };
}

/** Sube el MP4 a la ruta que reservó la base (sin pisar nada: `upsert: false`). */
export async function uploadProposalVideo(
  path: string,
  file: File
): Promise<{ error: unknown }> {
  const supabase = await loadBrowserClient();
  const { error } = await supabase.storage.from(MEDIA_BUCKET).upload(path, file, {
    contentType: VIDEO_MIME,
    upsert: false,
  });
  return { error };
}

/**
 * Cierra el pedido: listo si el archivo llegó y es un MP4 de hasta 50 MB
 * (con lo que el dueño declaró en «se hizo con IA»); si no, fallido con su
 * motivo, y el cupo queda libre.
 */
export async function markVideoUploaded(
  id: string,
  madeWithAi: boolean
): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("ai_media_mark_uploaded", {
    p_id: id,
    p_made_with_ai: madeWithAi,
  });
  return { result: (data as RpcResult | null) ?? null, error };
}
