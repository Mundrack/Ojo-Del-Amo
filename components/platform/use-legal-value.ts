"use client";

import { useLocale, useTranslations } from "next-intl";
import type { LegalValueKind } from "@/lib/legal-params-pure";
import { formatLegalValue } from "@/lib/legal-value-pure";

/**
 * Un valor de un parámetro legal para leerlo en la consola, en el idioma del
 * panel (D109): las cifras con `lib/format.ts` y el tamaño de una tabla o de
 * una lista de fechas con sus claves («4 filas», «4 rows»).
 */
export function useLegalValue() {
  const t = useTranslations("admin.platform");
  const locale = useLocale();
  return (kind: LegalValueKind, value: unknown, unit: string | null) =>
    formatLegalValue(kind, value, unit, locale, (k, n) =>
      t(k === "table" ? "value_rows" : "value_dates", { n })
    );
}
