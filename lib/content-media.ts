import type { createClient } from "@/lib/supabase/server";
import { logError } from "@/lib/log";
import {
  mediaByProposal,
  MEDIA_URL_SECONDS,
  signablePaths,
  VIDEO_URL_SECONDS,
  type MediaRow,
  type ProposalMediaItem,
} from "@/lib/content-media-pure";

/** El bucket privado de las imágenes con IA y del video subido (B8.6, D88): se lee con URL firmada. */
const MEDIA_BUCKET = "marketing-media";

type Client = Awaited<ReturnType<typeof createClient>>;

/** Firma esas rutas por ese tiempo y las suma al mapa; si falla, se registra y se ven sin archivo. */
async function signInto(
  supabase: Client,
  urls: Map<string, string>,
  paths: string[],
  seconds: number
): Promise<void> {
  if (paths.length === 0) return;
  const signed = await supabase.storage
    .from(MEDIA_BUCKET)
    .createSignedUrls(paths, seconds);
  if (signed.error) logError("marketing.contenido.miniaturas", signed.error);
  for (const s of signed.data ?? [])
    if (s.path && s.signedUrl) urls.set(s.path, s.signedUrl);
}

/**
 * Las imágenes con IA y el video subido de esas propuestas (B8.6 y D88,
 * solo servidor), con la URL firmada de cada miniatura y de cada video (la
 * policy deja firmar solo lo del negocio del dueño; el video, por más
 * tiempo, porque el reproductor pide sus partes mientras se mira). Nunca
 * lanza: si la lectura falla (la web publicada antes que su migración, o un
 * error pasajero), se registra y la página carga sin imágenes; si falla la
 * firma, se ven sin miniatura.
 */
export async function loadProposalMedia(
  supabase: Client,
  proposalIds: string[]
): Promise<Record<string, ProposalMediaItem[]>> {
  if (proposalIds.length === 0) return {};
  const res = await supabase
    .from("proposal_media")
    .select(
      "id, proposal_id, kind, scene_index, status, storage_path, error_note, looks_real, made_with_ai, discarded_at, discard_reason, file_removed_at, prompt, model, cost_usd, source_photo_url, created_at"
    )
    .in("proposal_id", proposalIds)
    .order("created_at");
  if (res.error) {
    logError("marketing.contenido.medios", res.error);
    return {};
  }
  const rows: MediaRow[] = res.data ?? [];
  const urls = new Map<string, string>();
  await signInto(
    supabase,
    urls,
    signablePaths(rows.filter((r) => r.kind !== "video")),
    MEDIA_URL_SECONDS
  );
  await signInto(
    supabase,
    urls,
    signablePaths(rows.filter((r) => r.kind === "video")),
    VIDEO_URL_SECONDS
  );
  return mediaByProposal(rows, urls);
}
