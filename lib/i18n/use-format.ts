"use client";

import { useLocale } from "next-intl";
import { formatDate, formatMoney, formatQuantity } from "@/lib/utils";

/** Formateador de dinero ligado al idioma activo (es-EC / en-US, siempre USD). */
export function useMoney() {
  const locale = useLocale();
  return (value: number | null | undefined) => formatMoney(value, locale);
}

/** Una cantidad con su unidad en el idioma activo: «350 g» (D109). */
export function useQuantity() {
  const locale = useLocale();
  return (value: number | null | undefined, unit?: string) =>
    formatQuantity(value, locale, unit);
}

/** Fecha y hora en zona Ecuador, escritas en el idioma activo. */
export function useDate() {
  const locale = useLocale();
  return (iso: string) => formatDate(iso, locale);
}
