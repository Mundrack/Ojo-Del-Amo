import Link from "next/link";
import { getTranslations } from "next-intl/server";
import { ArrowRight } from "lucide-react";
import {
  parseMarketingFilters,
  toSearchParams,
  type SearchParams,
} from "@/lib/marketing-pure";
import {
  fetchPrepSuggestion,
  fetchSalesByItem,
  fetchWeekdayPatterns,
} from "@/lib/marketing";
import MarketingDegraded from "@/components/admin/marketing/MarketingDegraded";
import PatternsList from "@/components/admin/marketing/PatternsList";
import PrepSuggestionCard from "@/components/admin/marketing/PrepSuggestionCard";

export const dynamic = "force-dynamic";
const TOP_ITEMS = 5;

/**
 * Marketing → Resumen (H11): la sugerencia de preparación para mañana, los
 * hallazgos calculados en código y lo más vendido del rango (90 días por
 * defecto). Los filtros de la dirección también valen aquí.
 */
export default async function MarketingResumenPage({
  searchParams,
}: {
  searchParams: Promise<SearchParams>;
}) {
  const filters = parseMarketingFilters(await searchParams);
  const [t, prep, patterns, sales] = await Promise.all([
    getTranslations("admin.marketing"),
    fetchPrepSuggestion(),
    fetchWeekdayPatterns(filters),
    fetchSalesByItem(filters),
  ]);
  const degraded = prep.degraded || patterns.degraded || sales.degraded;
  const message = prep.message ?? patterns.message ?? sales.message;
  const top = sales.data.slice(0, TOP_ITEMS);
  const query = toSearchParams(filters).toString();
  return (
    <div className="space-y-6">
      {degraded && <MarketingDegraded message={message} />}
      {prep.data && <PrepSuggestionCard suggestion={prep.data} />}
      <PatternsList rows={patterns.data} sample={patterns.sample} />
      <section className="card-elevated rounded-3xl p-5 md:p-6" data-testid="top-items">
        <h2 className="font-display text-xl text-ojo-cream">{t("summary.top_title")}</h2>
        {sales.sample && (
          <p className="mt-1 text-xs text-ojo-muted">
            {t("sample", {
              orders: sales.sample.orders ?? 0,
              days: sales.sample.days ?? 0,
            })}
          </p>
        )}
        {top.length === 0 ? (
          <p className="mt-4 text-sm text-ojo-cream/70">{t("items.empty")}</p>
        ) : (
          <ol className="mt-4 space-y-2 text-sm">
            {top.map((r, i) => (
              <li
                key={r.menu_item_id ?? `${r.name}-${i}`}
                className="flex flex-wrap items-baseline justify-between gap-x-3 gap-y-0.5"
              >
                <span className="min-w-0 text-ojo-cream">
                  <span className="mr-2 text-ojo-gold">{i + 1}.</span>
                  {r.name}
                </span>
                {/* Cada número con su nombre; si no cabe al lado (celular), baja a la derecha. */}
                <span className="ml-auto whitespace-nowrap tabular-nums text-ojo-cream/70">
                  {t("summary.top_line", { units: r.units, orders: r.orders })}
                </span>
              </li>
            ))}
          </ol>
        )}
        <Link
          href={`/admin/marketing/platos?${query}`}
          className="mt-4 inline-flex items-center gap-1 text-sm text-ojo-gold hover:underline"
        >
          {t("summary.see_items")} <ArrowRight className="w-4 h-4" aria-hidden />
        </Link>
      </section>
    </div>
  );
}
