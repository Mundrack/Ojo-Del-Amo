"use client";

import { useTranslations } from "next-intl";
import { businessMessage, errorKey } from "@/lib/errors";

/**
 * Igual que `friendlyError`, pero en el idioma activo (docs/20): clasifica
 * el error técnico y devuelve el texto de `errors.*`. Los mensajes de negocio
 * que redacta el servidor (triggers P0001) se muestran tal cual.
 */
export function useFriendlyError() {
  const t = useTranslations("errors");
  return (err: unknown, fallback?: string): string => {
    const key = errorKey(err);
    if (key === null) return businessMessage(err) ?? fallback ?? t("default");
    if (key === "default") return fallback ?? t("default");
    return t(key);
  };
}
