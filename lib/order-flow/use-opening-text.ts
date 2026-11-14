"use client";

import { useCallback } from "react";
import { useLocale, useTranslations } from "next-intl";
import { openingDay } from "@/lib/order-hours-pure";
import { formatDayKey, formatTime, toEcuadorDateKey } from "@/lib/utils";

/**
 * Cuándo abre el local, para los avisos del horario (D123), en el idioma de
 * la pantalla y en hora de Ecuador: «hoy a las 18:00», «mañana a las 12:00» o
 * «el sábado, 7 de noviembre a las 12:00».
 */
export function useOpeningText() {
  const t = useTranslations("order_hours");
  const locale = useLocale();
  return useCallback(
    (nextOpenAt: string, now: Date = new Date()): string => {
      const time = formatTime(nextOpenAt, locale);
      const day = openingDay(nextOpenAt, now);
      if (day === "today") return t("today", { time });
      if (day === "tomorrow") return t("tomorrow", { time });
      return t("on_date", {
        date: formatDayKey(toEcuadorDateKey(nextOpenAt), locale),
        time,
      });
    },
    [locale, t]
  );
}
