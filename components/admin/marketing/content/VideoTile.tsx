"use client";

import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { Loader2, X } from "lucide-react";
import { toast } from "sonner";
import { friendlyError } from "@/lib/errors";
import type { ProposalMediaItem } from "@/lib/content-media-pure";
import { markMediaReal } from "@/lib/services/content";

const BUTTON =
  "inline-flex items-center gap-1.5 rounded-full border border-ojo-line hover:border-ojo-gold px-3 py-1.5 text-xs text-ojo-cream/85 disabled:opacity-50";

/**
 * El video subido de una propuesta (D88): el reproductor (URL firmada del
 * bucket privado) o su estado, si se hizo con IA o lo grabó el equipo (lo
 * que declaró el dueño al subirlo), la casilla «El plato se ve igual al
 * real» y el botón que abre el descarte con motivo (`MediaDiscardForm`). La
 * base valida todo; su mensaje se muestra tal cual.
 */
export default function VideoTile({
  item,
  editable,
  busy,
  onBusy,
  onDiscard,
}: {
  item: ProposalMediaItem;
  /** La propuesta sigue elegida y sin publicar. */
  editable: boolean;
  busy: boolean;
  onBusy: (key: string | null) => void;
  onDiscard: () => void;
}) {
  const t = useTranslations("admin.content.media");
  const router = useRouter();
  const waiting = item.status === "pedido" || item.status === "generando";

  async function markReal(value: boolean) {
    onBusy(item.id);
    const { result, error } = await markMediaReal(item.id, value);
    onBusy(null);
    if (error) return toast.error(friendlyError(error));
    if (!result?.ok) {
      toast.error(result?.message ?? t("failed"));
      if (result?.error === "invalid_state") router.refresh();
      return;
    }
    toast.success(t(value ? "video.real_marked" : "real_unmarked"));
    router.refresh();
  }

  return (
    <figure
      className="col-span-2 sm:col-span-1 space-y-1.5"
      data-testid="video-tile"
      data-status={item.status}
    >
      {item.status === "listo" && item.url ? (
        <video
          src={item.url}
          controls
          playsInline
          preload="metadata"
          aria-label={t("video.player")}
          className="aspect-[9/16] w-full max-h-96 rounded-xl border border-ojo-line/60 bg-black object-contain"
          data-testid="video-player"
        />
      ) : (
        <div className="aspect-[9/16] w-full max-h-96 rounded-xl border border-dashed border-ojo-line/70 flex flex-col items-center justify-center gap-1 p-2 text-center text-ojo-muted">
          {waiting && <Loader2 className="w-4 h-4 animate-spin" aria-hidden />}
          <span>{t(`video.status.${item.status}`)}</span>
          {item.status === "listo" && <span>{t("no_file")}</span>}
          {item.error_note && (
            <span className="text-ojo-ember break-words">{item.error_note}</span>
          )}
        </div>
      )}
      <figcaption className="text-ojo-cream/70" data-testid="video-origin">
        {t(item.made_with_ai ? "video.made_ai" : "video.made_team")}
      </figcaption>
      {editable && item.status === "listo" && (
        <label className="flex items-start gap-1.5 text-ojo-cream/85">
          <input
            type="checkbox"
            checked={item.looks_real}
            disabled={busy}
            onChange={(e) => void markReal(e.target.checked)}
            className="mt-0.5"
            data-testid="video-real"
          />
          <span>{t("looks_real")}</span>
        </label>
      )}
      {editable && (item.status === "listo" || item.status === "fallido") && (
        <button
          type="button"
          disabled={busy}
          onClick={onDiscard}
          className={BUTTON}
          data-testid="video-discard"
        >
          <X className="w-3.5 h-3.5" aria-hidden />
          {t("discard")}
        </button>
      )}
    </figure>
  );
}
