import Link from "next/link";
import { getLocale, getTranslations } from "next-intl/server";
import { formatNumber, formatShortDate } from "@/lib/utils";
import type { PrepSuggestion } from "@/lib/marketing-pure";
import TableScroll from "@/components/admin/TableScroll";

/** Sugerencia de preparación (H11): promedio y percentil por plato para una fecha. */
export default async function PrepSuggestionCard({
  suggestion,
}: {
  suggestion: PrepSuggestion;
}) {
  const t = await getTranslations("admin.marketing");
  const locale = await getLocale();
  const rows = suggestion.data;
  const title = t("summary.prep_title", {
    weekday: t(`weekdays.d${suggestion.weekday}`),
    date: formatShortDate(suggestion.date, locale),
  });
  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6"
      data-testid="prep-suggestion"
    >
      <h2 className="font-display text-xl text-ojo-cream">{title}</h2>
      <p className="mt-1 text-xs text-ojo-muted">
        {t("summary.prep_hint", {
          percentile: suggestion.percentile,
          weeks: suggestion.window_weeks,
        })}{" "}
        <Link
          href="/admin/configuracion/operacion"
          className="text-ojo-gold hover:underline"
        >
          {t("summary.prep_link")}
        </Link>
      </p>
      {rows.length === 0 ? (
        <p className="mt-4 text-sm text-ojo-cream/70">{t("summary.prep_empty")}</p>
      ) : (
        <TableScroll label={title}>
          <table className="mt-4 w-full text-sm">
            <thead>
              <tr className="text-left text-[10px] tracking-[0.2em] uppercase text-ojo-muted">
                <th className="py-2 pr-3">{t("summary.prep_item")}</th>
                <th className="py-2 pr-3 text-right">{t("summary.prep_avg")}</th>
                <th className="py-2 text-right">{t("summary.prep_suggested")}</th>
              </tr>
            </thead>
            <tbody>
              {rows.map((r) => (
                <tr key={r.menu_item_id} className="border-t border-ojo-line/60">
                  <td className="py-2 pr-3 text-ojo-cream">{r.name}</td>
                  <td className="py-2 pr-3 text-right text-ojo-cream/70">
                    {formatNumber(r.avg_units, locale)}
                  </td>
                  <td className="py-2 text-right font-medium text-ojo-gold">
                    {r.suggested_units}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </TableScroll>
      )}
    </section>
  );
}
