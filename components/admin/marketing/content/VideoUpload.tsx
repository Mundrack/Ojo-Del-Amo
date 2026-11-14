"use client";

import { useId, useRef, useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { Loader2, Upload } from "lucide-react";
import { toast } from "sonner";
import { friendlyError } from "@/lib/errors";
import { MAX_VIDEO_BYTES, VIDEO_MIME, videoFileProblem } from "@/lib/content-media-pure";
import {
  markVideoUploaded,
  requestVideoUpload,
  uploadProposalVideo,
} from "@/lib/services/content-video";

const BUTTON =
  "inline-flex items-center gap-1.5 rounded-full border border-ojo-line hover:border-ojo-gold px-3 py-1.5 text-xs text-ojo-cream/85 disabled:opacity-50";
/** Los bytes de un MB, para decir el tope del archivo en el texto. */
const BYTES_PER_MB = 1024 * 1024;

/**
 * Subir el video hecho de una propuesta elegida (D88, docs/16 §8): grabado
 * por el equipo o hecho con IA en otra herramienta a partir de «Copiar
 * prompt». Sin costo. El navegador mira el tipo y el peso antes de pedir
 * nada; después la base reserva la subida (un video activo, con guion), el
 * MP4 sube a la ruta que dio la base y la base cierra el pedido mirando el
 * archivo que quedó (también si la subida falló: así lo deja fallido y el
 * cupo libre). La casilla «se hizo con IA» decide si al publicar se pide la
 * etiqueta. Los mensajes de la base se muestran tal cual.
 */
export default function VideoUpload({
  proposalId,
  full,
  busy,
  onBusy,
}: {
  proposalId: string;
  /** Ya hay un video activo: la base admite uno por propuesta. */
  full: boolean;
  busy: boolean;
  onBusy: (key: string | null) => void;
}) {
  const t = useTranslations("admin.content.media.video");
  const router = useRouter();
  const input = useRef<HTMLInputElement>(null);
  const aiId = useId();
  const [madeWithAi, setMadeWithAi] = useState(true);
  const [uploading, setUploading] = useState(false);
  const maxMb = Math.round(MAX_VIDEO_BYTES / BYTES_PER_MB);

  async function send(file: File) {
    const reserved = await requestVideoUpload(proposalId);
    if (reserved.error) return toast.error(friendlyError(reserved.error));
    const slot = reserved.result;
    if (!slot?.ok) {
      router.refresh();
      return toast.error(slot?.message ?? t("failed"));
    }
    const sent = await uploadProposalVideo(slot.path, file);
    // Siempre se cierra: la base mira el archivo que quedó en el almacén.
    const closed = await markVideoUploaded(slot.id, madeWithAi);
    router.refresh();
    if (closed.error) return toast.error(friendlyError(closed.error));
    if (!closed.result?.ok)
      return toast.error(
        closed.result?.message ?? friendlyError(sent.error, t("failed"))
      );
    toast.success(t("uploaded"));
  }

  async function pick(file: File | undefined) {
    if (!file) return;
    const problem = videoFileProblem(file);
    if (problem) {
      if (input.current) input.current.value = "";
      return toast.error(t(problem, { max: maxMb }));
    }
    onBusy("video");
    setUploading(true);
    try {
      await send(file);
    } finally {
      setUploading(false);
      onBusy(null);
      if (input.current) input.current.value = "";
    }
  }

  return (
    <div className="space-y-1.5" data-testid="video-upload">
      <p className="text-ojo-cream/85">{t("title")}</p>
      <p className="text-ojo-muted">{t("hint", { max: maxMb })}</p>
      {full ? (
        <p className="text-ojo-muted" data-testid="video-quota">
          {t("quota")}
        </p>
      ) : (
        <>
          <label htmlFor={aiId} className="flex items-start gap-2 text-ojo-cream/85">
            <input
              id={aiId}
              type="checkbox"
              checked={madeWithAi}
              disabled={busy}
              onChange={(e) => setMadeWithAi(e.target.checked)}
              className="mt-0.5"
              data-testid="video-made-with-ai"
            />
            <span>{t("made_with_ai")}</span>
          </label>
          <input
            ref={input}
            type="file"
            accept={VIDEO_MIME}
            className="sr-only"
            tabIndex={-1}
            aria-label={t("choose")}
            onChange={(e) => void pick(e.target.files?.[0])}
            data-testid="video-file"
          />
          <button
            type="button"
            disabled={busy}
            onClick={() => input.current?.click()}
            className={BUTTON}
            data-testid="video-choose"
          >
            {uploading ? (
              <Loader2 className="w-3.5 h-3.5 animate-spin" aria-hidden />
            ) : (
              <Upload className="w-3.5 h-3.5" aria-hidden />
            )}
            {t(uploading ? "uploading" : "choose")}
          </button>
        </>
      )}
    </div>
  );
}
