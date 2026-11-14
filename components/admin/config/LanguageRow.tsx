"use client";

import { useTranslations } from "next-intl";
import { LOCALE_NAMES, LOCALE_TAGS, type Locale } from "@/i18n/config";
import { cn } from "@/lib/utils";

/** Conteo de `messages/pendientes/<idioma>.json`: automáticas y para traducir a mano. */
export interface PendingCounts {
  auto: number;
  manual: number;
}

export type LanguageKind = "source" | "human" | "auto";

/** Una fila de Configuración → Idiomas (H10): estado de la web y de la carta. */
export default function LanguageRow({
  locale,
  kind,
  pending,
  dishesPending,
  active,
}: {
  locale: Locale;
  kind: LanguageKind;
  pending?: PendingCounts;
  dishesPending: number;
  active: boolean;
}) {
  const t = useTranslations("admin.config.languages");
  const web =
    kind === "source"
      ? t("source")
      : kind === "human"
        ? t("human")
        : t("auto", { auto: pending?.auto ?? 0, manual: pending?.manual ?? 0 });
  return (
    <li
      data-testid="language-row"
      className={cn(
        "flex flex-col gap-1 rounded-2xl border px-4 py-3 md:flex-row md:items-center md:justify-between",
        active ? "border-ojo-gold/60 bg-ojo-gold/5" : "border-ojo-line/60"
      )}
    >
      <div>
        <p className="text-sm text-ojo-cream" lang={LOCALE_TAGS[locale]}>
          {LOCALE_NAMES[locale]}{" "}
          <span className="text-xs text-ojo-muted">({LOCALE_TAGS[locale]})</span>
        </p>
        <p className="text-xs text-ojo-cream/70">{web}</p>
      </div>
      {kind !== "source" && (
        <p className="text-xs text-ojo-cream/70 md:text-right">
          {dishesPending > 0
            ? t("dishes_pending", { count: dishesPending })
            : t("dishes_done")}
        </p>
      )}
    </li>
  );
}
