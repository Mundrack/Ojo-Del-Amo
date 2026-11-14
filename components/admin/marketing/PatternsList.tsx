import { getLocale, getTranslations } from "next-intl/server";
import { formatNumber } from "@/lib/utils";
import { Lightbulb } from "lucide-react";
import {
  MIN_PATTERN_WEEKS,
  notablePatterns,
  type WeekdayPattern,
} from "@/lib/marketing-pure";
import type { Sample } from "@/lib/marketing";

/**
 * Hallazgos calculados en código (H11): «los viernes se vende un X % más de
 * …». Se redactan como sugerencias y nunca con menos de 3 semanas.
 */
export default async function PatternsList({
  rows,
  sample,
}: {
  rows: WeekdayPattern[];
  sample?: Sample;
}) {
  const [t, locale] = await Promise.all([
    getTranslations("admin.marketing"),
    getLocale(),
  ]);
  const weeks = sample?.weeks ?? 0;
  const findings = weeks >= MIN_PATTERN_WEEKS ? notablePatterns(rows) : [];
  return (
    <section className="card-elevated rounded-3xl p-5 md:p-6" data-testid="patterns">
      <h2 className="font-display text-xl text-ojo-cream">
        {t("summary.findings_title")}
      </h2>
      {weeks < MIN_PATTERN_WEEKS && (
        <p className="mt-2 text-xs text-ojo-warn">{t("summary.few_weeks", { weeks })}</p>
      )}
      {findings.length === 0 ? (
        <p className="mt-3 text-sm text-ojo-cream/70">{t("summary.no_findings")}</p>
      ) : (
        <ul className="mt-3 space-y-2">
          {findings.map((f) => (
            <li
              key={`${f.menu_item_id}-${f.weekday}`}
              className="flex items-start gap-2 text-sm text-ojo-cream/85"
            >
              <Lightbulb className="mt-0.5 w-4 h-4 flex-none text-ojo-gold" aria-hidden />
              <span>
                {t("summary.finding", {
                  // D110: «Los domingos», en plural; los números, con formatNumber (D109).
                  weekday: t(`weekdays_plural.d${f.weekday}`),
                  pct: formatNumber(f.pct_above, locale),
                  item: f.name,
                  weekday_avg: formatNumber(f.weekday_avg, locale),
                  overall_avg: formatNumber(f.overall_avg, locale),
                })}
              </span>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
