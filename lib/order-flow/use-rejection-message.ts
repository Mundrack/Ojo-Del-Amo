"use client";

import { useCallback } from "react";
import { useLocale, useTranslations } from "next-intl";
import { DEFAULT_LOCALE } from "@/i18n/config";

/** Lo que trae un rechazo de `create_order` o `create_reservation` para mostrarlo. */
export interface Rejected {
  error: string;
  message: string;
  item?: string;
  ingredient?: string;
}

/**
 * Mensaje de un rechazo (docs/20): en español el del servidor, que es el más
 * preciso; en otros idiomas la traducción por código, con el texto del
 * servidor como respaldo.
 */
export function useRejectionMessage() {
  const te = useTranslations("errors");
  const locale = useLocale();
  return useCallback(
    (result: Rejected): string => {
      const key = `create_order.${result.error}`;
      if (locale !== DEFAULT_LOCALE && te.has(key)) {
        return te(key, { item: result.item ?? result.ingredient ?? "" });
      }
      return result.message;
    },
    [locale, te]
  );
}
