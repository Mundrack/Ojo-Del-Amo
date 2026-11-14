"use client";

import { useTranslations } from "next-intl";
import type { TranslatorStatus } from "@/lib/translate/use-translator";

/**
 * Texto de estado del motor de traducción (H10): qué modelo se descarga y
 * cuántos textos van. Lo comparten el botón del editor de platos y
 * Configuración → Idiomas.
 */
export default function TranslatorStatusText({ status }: { status: TranslatorStatus }) {
  const t = useTranslations("admin.translate");
  if (status.phase === "loading") {
    return (
      <span>
        {t("loading", { model: status.model ?? "", percent: status.percent ?? 0 })}
      </span>
    );
  }
  if (status.phase === "translating") {
    return (
      <span>{t("working", { done: status.done ?? 0, total: status.total ?? 0 })}</span>
    );
  }
  return null;
}
