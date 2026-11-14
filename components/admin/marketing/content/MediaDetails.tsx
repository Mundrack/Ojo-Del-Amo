"use client";

import { useLocale, useTranslations } from "next-intl";
import {
  mediaRemovalAt,
  mediaRetention,
  type ProposalMediaItem,
} from "@/lib/content-media-pure";
import { formatDate, formatMoney } from "@/lib/utils";

/**
 * Cómo se hizo una imagen con IA (D85; F-343, F-345): la foto del plato con
 * que se pidió (de la carta, pública), el prompt de la escena, el modelo, lo
 * que costó y hasta cuándo se conserva el archivo (la regla de
 * `ai_media_to_remove`: 7 días desde el descarte; 365 si está publicada o es
 * un video; 90 lo demás). Plegado bajo la miniatura.
 */
export default function MediaDetails({
  item,
  proposalStatus,
}: {
  item: ProposalMediaItem;
  proposalStatus: string;
}) {
  const t = useTranslations("admin.content.media");
  const locale = useLocale();
  const rule = mediaRetention(item, proposalStatus);
  const until = formatDate(mediaRemovalAt(item, proposalStatus), locale);
  return (
    <details className="text-ojo-cream/75" data-testid="media-details">
      <summary className="cursor-pointer text-ojo-muted">{t("details")}</summary>
      <div className="mt-1 space-y-1 break-words">
        <p className="text-ojo-muted">{t("input_photo")}</p>
        {item.source_photo_url ? (
          // La foto pública de la carta, tal como estaba al pedir la imagen.
          // eslint-disable-next-line @next/next/no-img-element
          <img
            src={item.source_photo_url}
            alt={t("input_photo")}
            className="aspect-[4/5] w-full rounded-lg border border-ojo-line/60 object-cover"
            data-testid="media-input-photo"
          />
        ) : (
          <p>{t("no_input_photo")}</p>
        )}
        <p>
          <span className="text-ojo-muted">{t("prompt")}: </span>
          <span data-testid="media-prompt">{item.prompt}</span>
        </p>
        {item.model && (
          <p>
            <span className="text-ojo-muted">{t("model")}: </span>
            {item.model}
          </p>
        )}
        <p>
          <span className="text-ojo-muted">{t("cost")}: </span>
          {formatMoney(item.cost_usd, locale)}
        </p>
        <p className="text-ojo-muted" data-testid="media-keep">
          {t(`keep_${rule}`, { until })}
        </p>
      </div>
    </details>
  );
}
