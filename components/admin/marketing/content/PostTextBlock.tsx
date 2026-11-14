"use client";

import { useTranslations } from "next-intl";
import CopyTextButton from "@/components/admin/CopyTextButton";
import {
  labelLineFor,
  postTextWithLabel,
  type ProposalMediaItem,
} from "@/lib/content-media-pure";

/**
 * El texto listo para pegar en la red de una propuesta (D85): como lo
 * escribió la IA (o lo corrigió el equipo) y el botón «Copiar texto». Si la
 * propuesta lleva algo listo hecho con IA (imágenes o un video declarado
 * así, D88), lo copiado termina con la línea «Hecho con IA» que nombra lo
 * que hay (D46), y se avisa.
 */
export default function PostTextBlock({
  text,
  media,
}: {
  text: string;
  media: ProposalMediaItem[];
}) {
  const t = useTranslations("admin.content");
  const labeled = labelLineFor(media) !== null;
  return (
    <div
      className="rounded-2xl border border-ojo-line/70 p-3 space-y-2 text-xs"
      data-testid="post-text"
    >
      <p className="text-[10px] tracking-widest uppercase text-ojo-gold">
        {t("post_text.title")}
      </p>
      <p className="text-ojo-cream/85 whitespace-pre-line break-words">{text}</p>
      {labeled && <p className="text-ojo-muted">{t("post_text.label_hint")}</p>}
      <CopyTextButton
        text={postTextWithLabel(text, media)}
        label={t("post_text.copy")}
        copied={t("post_text.copied")}
        failed={t("post_text.copy_failed")}
        testId="copy-post-text"
      />
    </div>
  );
}
