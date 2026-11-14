"use client";

import { useTranslations } from "next-intl";
import { toast } from "sonner";
import { Languages, Loader2 } from "lucide-react";
import {
  DEFAULT_LOCALE,
  HUMAN_LOCALES,
  LOCALE_NAMES,
  LOCALES,
  type Locale,
} from "@/i18n/config";
import { translatableLocales } from "@/lib/translate";
import { planMenuTranslations, type MenuSource } from "@/lib/translate/menu-batch";
import type { TranslationQueueStatus } from "@/lib/translation-queue-pure";
import { useDishTranslation } from "../DishTranslationProvider";
import LanguageRow, { type PendingCounts } from "./LanguageRow";
import ServerTranslationCard from "./ServerTranslationCard";

/**
 * Configuración → Idiomas (H10): qué idiomas existen, cómo va cada uno (web
 * y carta) y «Traducir lo pendiente». Desde la fila 2.4 los platos se
 * traducen solos al guardarlos en una computadora; este botón manda al mismo
 * traductor del panel (`DishTranslationProvider`, un solo Web Worker) los
 * platos que tengan algo por traducir, aunque el equipo no sea una
 * computadora: lo pide el dueño a propósito. Como es a pedido, también
 * reintenta lo que el modelo no pudo (`retryFailed`, revisión TR-07) y lo
 * cuenta como pendiente. Los nombres quedan en español.
 */
const ON_REQUEST = { retryFailed: true } as const;
export default function LanguagesPanel({
  items,
  pending,
  server,
}: {
  items: MenuSource[];
  pending: Record<string, PendingCounts>;
  /** B7.8: la traducción en el servidor; null si no se pudo leer. */
  server: TranslationQueueStatus | null;
}) {
  const t = useTranslations("admin.config.languages");
  const tt = useTranslations("admin.translate");
  const { translateNow, state } = useDishTranslation();
  const jobs = planMenuTranslations(items, translatableLocales(), ON_REQUEST);
  const busy = state.phase === "working";
  // B7.8: con la traducción en el servidor encendida, el navegador no traduce platos.
  const serverOn = server?.engine === "ai";
  const current = state.phase === "working" ? (state.locale as Locale | null) : null;

  function run() {
    if (jobs.length === 0) {
      toast.info(tt("none"));
      return;
    }
    translateNow([...new Set(jobs.map((j) => j.itemId))]);
  }

  return (
    <div className="space-y-6">
      <ServerTranslationCard status={server} />
      <div className="card-elevated rounded-3xl p-6 md:p-8 space-y-6">
        <div>
          <h2 className="font-display text-2xl text-ojo-cream">{t("title")}</h2>
          <p className="mt-2 text-sm text-ojo-cream/70">{t("hint")}</p>
          <p
            className="mt-2 text-sm text-ojo-cream/70"
            data-testid="panel-languages-note"
          >
            {t("panel_only")}
          </p>
        </div>
        <ul className="space-y-2">
          {LOCALES.map((locale) => (
            <LanguageRow
              key={locale}
              locale={locale}
              kind={
                locale === DEFAULT_LOCALE
                  ? "source"
                  : HUMAN_LOCALES.includes(locale)
                    ? "human"
                    : "auto"
              }
              pending={pending[locale]}
              dishesPending={
                new Set(
                  planMenuTranslations(items, [locale], ON_REQUEST).map((j) => j.itemId)
                ).size
              }
              active={current === locale}
            />
          ))}
        </ul>
        <div className="flex flex-wrap items-center gap-3">
          <button
            type="button"
            onClick={run}
            disabled={busy || serverOn}
            data-testid="translate-pending"
            className="inline-flex items-center gap-2 rounded-xl bg-ojo-gold px-5 py-2.5 text-sm font-medium text-ojo-charcoal hover:opacity-90 transition-opacity disabled:opacity-60"
          >
            {busy ? (
              <Loader2 className="w-4 h-4 animate-spin" aria-hidden />
            ) : (
              <Languages className="w-4 h-4" aria-hidden />
            )}
            {tt("pending_button")}
          </button>
          <p className="text-xs text-ojo-muted" aria-live="polite">
            {serverOn
              ? t("server.browser_off")
              : current
                ? t("translating_locale", { language: LOCALE_NAMES[current] })
                : tt("first_time")}
          </p>
        </div>
        <p className="text-xs text-ojo-muted">{tt("review_hint")}</p>
      </div>
    </div>
  );
}
