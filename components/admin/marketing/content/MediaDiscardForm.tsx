"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { X } from "lucide-react";
import { toast } from "sonner";
import { friendlyError } from "@/lib/errors";
import { useConfirm } from "@/lib/use-confirm";
import type { ProposalMediaItem } from "@/lib/content-media-pure";
import { discardMedia } from "@/lib/services/content";

const BUTTON =
  "inline-flex items-center gap-1.5 rounded-full border border-ojo-line hover:border-ojo-gold px-3 py-1.5 text-xs text-ojo-cream/85 disabled:opacity-50";
/** El largo del motivo de un descarte (`ai_discard_media`: de 3 a 300). */
const REASON_MAX = 300;

/**
 * Descartar una imagen con IA o el video subido con su motivo (B8.6 y D88):
 * a todo el ancho, debajo de las miniaturas, para que el motivo se lea
 * entero. Pregunta antes (F2); el motivo sirve para mejorar los prompts (R6:
 * se marca y el archivo se borra a los 7 días). La base valida el largo; su
 * mensaje se muestra tal cual.
 */
export default function MediaDiscardForm({
  item,
  busy,
  onBusy,
  onClose,
}: {
  item: ProposalMediaItem;
  busy: boolean;
  onBusy: (key: string | null) => void;
  onClose: () => void;
}) {
  const t = useTranslations("admin.content.media");
  const router = useRouter();
  const ask = useConfirm();
  const [reason, setReason] = useState("");
  // D88: el video tiene sus textos (no lleva escena).
  const key = (name: string) => (item.kind === "video" ? `video.${name}` : name);

  async function discard() {
    if (
      !(await ask({ message: t(key("discard_ask")), okLabel: t(key("discard_confirm")) }))
    )
      return;
    onBusy("discard");
    const { result, error } = await discardMedia(item.id, reason);
    onBusy(null);
    if (error) return toast.error(friendlyError(error));
    if (!result?.ok) {
      toast.error(result?.message ?? t("failed"));
      if (result?.error === "invalid_state") router.refresh();
      return;
    }
    toast.success(t(key("discarded")));
    onClose();
    router.refresh();
  }

  return (
    <div
      className="space-y-2 rounded-xl border border-ojo-line/70 p-2.5"
      data-testid="media-discard-form"
    >
      <p className="text-ojo-cream/85">
        {t(key("discard_title"), { scene: (item.scene_index ?? 0) + 1 })}
      </p>
      <input
        value={reason}
        onChange={(e) => setReason(e.target.value)}
        maxLength={REASON_MAX}
        placeholder={t(key("discard_reason"))}
        aria-label={t(key("discard_reason"))}
        className="h-9 w-full rounded-xl border border-ojo-line bg-transparent px-3 text-sm text-ojo-cream"
        data-testid="media-discard-reason"
      />
      <div className="flex flex-wrap gap-2">
        <button
          type="button"
          disabled={busy}
          onClick={() => void discard()}
          className={BUTTON}
          data-testid="media-discard-confirm"
        >
          <X className="w-3.5 h-3.5" aria-hidden />
          {t(key("discard_confirm"))}
        </button>
        <button
          type="button"
          disabled={busy}
          onClick={onClose}
          className={BUTTON}
          data-testid="media-discard-cancel"
        >
          {t("discard_cancel")}
        </button>
      </div>
    </div>
  );
}
