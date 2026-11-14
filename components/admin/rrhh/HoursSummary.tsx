"use client";

import { useLocale, useTranslations } from "next-intl";
import { formatNumber } from "@/lib/utils";
import type { HoursBreakdown } from "@/lib/rrhh-pure";

const KEYS = [
  "ordinary",
  "night",
  "supplementary",
  "late_supplementary",
  "extraordinary",
] as const;

/**
 * Las horas por categoría (G11): ordinarias, nocturnas (con recargo),
 * suplementarias, las de la madrugada y las de descanso o feriado, con los
 * recargos de los parámetros legales (G07). Las calcula la base; aquí solo
 * se muestran, con el formato del idioma.
 */
export default function HoursSummary({
  hours,
  compact = false,
}: {
  hours: HoursBreakdown;
  compact?: boolean;
}) {
  const t = useTranslations("admin.hr.schedule.kinds");
  const locale = useLocale();
  const hoursOf = (k: (typeof KEYS)[number]) => formatNumber(Number(hours[k]), locale);
  if (compact) {
    return (
      <span className="text-xs text-ojo-cream/70 tabular-nums">
        {KEYS.filter((k) => Number(hours[k]) > 0)
          .map((k) => `${t(k)} ${hoursOf(k)}`)
          .join(" · ") || "—"}
      </span>
    );
  }
  return (
    <dl className="grid grid-cols-2 sm:grid-cols-5 gap-3" data-testid="hours-summary">
      {KEYS.map((k) => (
        <div key={k} className="rounded-2xl border border-ojo-line/70 p-3">
          <dt className="text-xs text-ojo-cream/70">{t(k)}</dt>
          <dd className="mt-1 font-display text-2xl text-ojo-cream tabular-nums">
            {hoursOf(k)}
          </dd>
        </div>
      ))}
    </dl>
  );
}
