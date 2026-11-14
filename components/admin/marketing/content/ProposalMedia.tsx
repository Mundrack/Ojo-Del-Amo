"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { ImagePlus, Loader2 } from "lucide-react";
import { toast } from "sonner";
import { friendlyError } from "@/lib/errors";
import type { ContentProposal, ContentScript } from "@/lib/content-pure";
import {
  activeImages,
  activeVideos,
  IMAGE_QUOTA,
  labelLineFor,
  publishMissing,
  readyMedia,
  VIDEO_QUOTA,
  type ProposalMediaItem,
} from "@/lib/content-media-pure";
import { confirmAiLabel, requestImage } from "@/lib/services/content";
import type { ServiceResult } from "@/lib/services/rpc";
import MediaDiscardForm from "./MediaDiscardForm";
import MediaTile from "./MediaTile";
import VideoTile from "./VideoTile";
import VideoUpload from "./VideoUpload";

const BUTTON =
  "inline-flex items-center gap-1.5 rounded-full border border-ojo-line hover:border-ojo-gold px-3 py-1.5 text-xs text-ojo-cream/85 disabled:opacity-50";
/** Lo que todavía se toca: una propuesta elegida sin publicar (como `ai_request_media`). */
const OPEN = new Set(["aprobada", "enviada"]);

/** El aviso de lo que falta para publicar, según lo listo (imágenes, video o los dos). */
function missingKey(media: readonly ProposalMediaItem[]): string {
  const ready = readyMedia(media);
  const images = ready.some((m) => m.kind === "imagen");
  const video = ready.some((m) => m.kind === "video");
  if (images && video) return "video.before_publish_both";
  return video ? "video.before_publish" : "before_publish";
}

/**
 * Las imágenes con IA y el video subido de una propuesta (B8.6 y D88,
 * docs/16 §8 y §14): pedir una imagen por escena con prompt (Google la
 * genera a partir de la foto real del plato), subir el video hecho (D88:
 * grabado por el equipo o hecho con IA a partir de «Copiar prompt»), las
 * miniaturas y el reproductor con su casilla, el descarte con motivo
 * (`MediaDiscardForm`, a todo el ancho) y la etiqueta «Hecho con IA» antes de
 * publicar, que se pide solo si algo listo es IA. Lo publicado se ve sin
 * botones. La base decide (el cupo, el plato con foto, el archivo, los
 * estados); su mensaje se muestra tal cual.
 */
export default function ProposalMedia({
  proposal,
  script,
  media,
}: {
  proposal: ContentProposal;
  script: ContentScript | null;
  media: ProposalMediaItem[];
}) {
  const t = useTranslations("admin.content.media");
  const router = useRouter();
  const [busy, setBusy] = useState<string | null>(null);
  const [discarding, setDiscarding] = useState<ProposalMediaItem | null>(null);
  const open = OPEN.has(proposal.status);
  const prompts = script?.image_prompts ?? [];
  // Sin nada pedido, solo se muestra si se puede pedir una imagen o subir el video (con guion).
  if (media.length === 0 && (!open || !script)) return null;

  const full = activeImages(media).length >= IMAGE_QUOTA;
  const videoFull = activeVideos(media).length >= VIDEO_QUOTA;
  const shown = media.filter((m) => !m.discarded_at);
  const discarded = media.filter((m) => m.discarded_at);
  // La que se está descartando, si sigue a la vista (otra pantalla pudo cambiarla).
  const toDiscard = shown.find((m) => m.id === discarding?.id) ?? null;
  const missing = publishMissing(media, proposal.ai_label_confirmed);
  const line = labelLineFor(media);

  async function run(key: string, call: () => Promise<ServiceResult>, done: string) {
    setBusy(key);
    const { result, error } = await call();
    setBusy(null);
    // Aunque falle, pudo gastar (Google cobra una imagen que no sirvió): se vuelve a leer siempre.
    router.refresh();
    if (error) return toast.error(friendlyError(error));
    if (!result?.ok) return toast.error(result?.message ?? t("failed"));
    toast.success(done);
  }

  return (
    <div
      className="rounded-2xl border border-ojo-line/70 p-3 space-y-2 text-xs"
      data-testid="proposal-media"
    >
      <p className="text-[10px] tracking-widest uppercase text-ojo-gold">{t("title")}</p>
      {open && prompts.length > 0 && (
        <p className="text-ojo-muted">{t("hint", { quota: IMAGE_QUOTA })}</p>
      )}
      {open &&
        prompts.map((ip) => {
          const key = `scene-${ip.scene_index}`;
          return (
            <div key={key} className="flex flex-wrap items-center gap-2">
              <p className="flex-1 min-w-[10rem] text-ojo-cream/75 break-words">
                <span className="text-ojo-cream">
                  {t("scene", { scene: ip.scene_index + 1 })}:
                </span>{" "}
                {ip.prompt}
              </p>
              <button
                type="button"
                disabled={busy !== null || full}
                onClick={() =>
                  void run(
                    key,
                    () => requestImage(proposal.id, ip.scene_index),
                    t("requested")
                  )
                }
                className={BUTTON}
                data-testid="request-image"
              >
                {busy === key ? (
                  <Loader2 className="w-3.5 h-3.5 animate-spin" aria-hidden />
                ) : (
                  <ImagePlus className="w-3.5 h-3.5" aria-hidden />
                )}
                {t(busy === key ? "requesting" : "request")}
              </button>
            </div>
          );
        })}
      {open && full && (
        <p className="text-ojo-muted" data-testid="media-quota">
          {t("quota", { quota: IMAGE_QUOTA })}
        </p>
      )}
      {open && script && (
        <VideoUpload
          proposalId={proposal.id}
          full={videoFull}
          busy={busy !== null}
          onBusy={setBusy}
        />
      )}
      {shown.length > 0 && (
        <div className="grid grid-cols-2 sm:grid-cols-3 gap-2">
          {shown.map((m) =>
            m.kind === "video" ? (
              <VideoTile
                key={m.id}
                item={m}
                editable={open}
                busy={busy !== null}
                onBusy={setBusy}
                onDiscard={() => setDiscarding(m)}
              />
            ) : (
              <MediaTile
                key={m.id}
                item={m}
                proposalStatus={proposal.status}
                editable={open}
                busy={busy !== null}
                onBusy={setBusy}
                onDiscard={() => setDiscarding(m)}
              />
            )
          )}
        </div>
      )}
      {open && toDiscard && (
        <MediaDiscardForm
          key={toDiscard.id}
          item={toDiscard}
          busy={busy !== null}
          onBusy={setBusy}
          onClose={() => setDiscarding(null)}
        />
      )}
      {open && line && (
        <div className="space-y-1">
          <label className="flex items-start gap-2 text-ojo-cream/85">
            <input
              type="checkbox"
              checked={proposal.ai_label_confirmed}
              disabled={proposal.ai_label_confirmed || busy !== null}
              onChange={() =>
                void run("label", () => confirmAiLabel(proposal.id), t("label_confirmed"))
              }
              className="mt-0.5"
              data-testid="confirm-label"
            />
            <span>{t("label_confirm")}</span>
          </label>
          <p className="text-ojo-muted">{t("label_note", { line })}</p>
        </div>
      )}
      {open && (missing.unconfirmed > 0 || missing.label) && (
        <p className="text-ojo-warn" data-testid="media-missing">
          {t(missingKey(media))}
        </p>
      )}
      {discarded.length > 0 && (
        <details data-testid="media-discarded">
          <summary className="cursor-pointer text-ojo-muted">
            {t("discarded_list", { count: discarded.length })}
          </summary>
          <ul className="mt-1 space-y-0.5 text-ojo-cream/70">
            {discarded.map((m) => (
              <li key={m.id}>
                {m.kind === "video"
                  ? t("video.discarded_item", { reason: m.discard_reason ?? "" })
                  : t("discarded_item", {
                      scene: (m.scene_index ?? 0) + 1,
                      reason: m.discard_reason ?? "",
                    })}
              </li>
            ))}
          </ul>
        </details>
      )}
    </div>
  );
}
