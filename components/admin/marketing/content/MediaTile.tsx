"use client";

import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { Loader2, X } from "lucide-react";
import { toast } from "sonner";
import { friendlyError } from "@/lib/errors";
import type { ProposalMediaItem } from "@/lib/content-media-pure";
import { markMediaReal } from "@/lib/services/content";
import MediaDetails from "./MediaDetails";

const BUTTON =
  "inline-flex items-center gap-1.5 rounded-full border border-ojo-line hover:border-ojo-gold px-3 py-1.5 text-xs text-ojo-cream/85 disabled:opacity-50";

/**
 * Una imagen con IA de una propuesta (B8.6): la miniatura (URL firmada de
 * vida corta) o su estado, la casilla «El plato se ve igual al real» y el
 * botón que abre el descarte con motivo (`MediaDiscardForm`, debajo de las
 * miniaturas). Desde D85, plegado, cómo se hizo y hasta cuándo se conserva
 * (`MediaDetails`). La base valida todo; su mensaje se muestra tal cual.
 */
export default function MediaTile({
  item,
  proposalStatus,
  editable,
  busy,
  onBusy,
  onDiscard,
}: {
  item: ProposalMediaItem;
  /** El estado de la propuesta: lo publicado se conserva 365 días (D85). */
  proposalStatus: string;
  /** La propuesta sigue elegida y sin publicar. */
  editable: boolean;
  busy: boolean;
  onBusy: (key: string | null) => void;
  onDiscard: () => void;
}) {
  const t = useTranslations("admin.content.media");
  const router = useRouter();
  const scene = (item.scene_index ?? 0) + 1;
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
    toast.success(t(value ? "real_marked" : "real_unmarked"));
    router.refresh();
  }

  return (
    <figure className="space-y-1.5" data-testid="media-tile" data-status={item.status}>
      {item.status === "listo" && item.url ? (
        // URL firmada de un bucket privado y de vida corta: next/image no la optimiza.
        // eslint-disable-next-line @next/next/no-img-element
        <img
          src={item.url}
          alt={t("alt", { scene })}
          className="aspect-[4/5] w-full rounded-xl border border-ojo-line/60 object-cover"
          data-testid="media-image"
        />
      ) : (
        <div className="aspect-[4/5] w-full rounded-xl border border-dashed border-ojo-line/70 flex flex-col items-center justify-center gap-1 p-2 text-center text-ojo-muted">
          {waiting && <Loader2 className="w-4 h-4 animate-spin" aria-hidden />}
          <span>{t(`status.${item.status}`)}</span>
          {item.status === "listo" && <span>{t("no_file")}</span>}
          {item.error_note && (
            <span className="text-ojo-ember break-words">{item.error_note}</span>
          )}
        </div>
      )}
      <figcaption className="text-ojo-cream/70">{t("scene", { scene })}</figcaption>
      {(item.status === "listo" || item.status === "fallido") && (
        <MediaDetails item={item} proposalStatus={proposalStatus} />
      )}
      {editable && item.status === "listo" && (
        <label className="flex items-start gap-1.5 text-ojo-cream/85">
          <input
            type="checkbox"
            checked={item.looks_real}
            disabled={busy}
            onChange={(e) => void markReal(e.target.checked)}
            className="mt-0.5"
            data-testid="media-real"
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
          data-testid="media-discard"
        >
          <X className="w-3.5 h-3.5" aria-hidden />
          {t("discard")}
        </button>
      )}
    </figure>
  );
}
