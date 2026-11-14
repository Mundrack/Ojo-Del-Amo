import Link from "next/link";
import { getTranslations } from "next-intl/server";
import {
  HEATMAP_METRICS,
  heatmapHref,
  type HeatmapFilters,
} from "@/lib/finance-heatmap-pure";
import { cn } from "@/lib/utils";

/**
 * Qué pinta el color en Cuándo vendo (D49): ventas, pedidos, ticket promedio
 * o ventas por semana. Enlaces que conservan el rango y los filtros; la
 * activa lleva `aria-current`.
 */
export default async function MetricSwitch({
  range,
  filters,
}: {
  range: { from: string; to: string };
  filters: HeatmapFilters;
}) {
  const t = await getTranslations("admin.finance.heatmap.metric");
  return (
    <nav
      aria-label={t("label")}
      className="flex flex-wrap gap-2"
      data-testid="heatmap-metric"
    >
      {HEATMAP_METRICS.map((metric) => {
        const active = metric === filters.metric;
        return (
          <Link
            key={metric}
            href={heatmapHref(range, { ...filters, metric })}
            aria-current={active ? "page" : undefined}
            className={cn(
              "rounded-full border px-3 py-1 text-xs",
              active
                ? "border-ojo-gold text-ojo-gold"
                : "border-ojo-line text-ojo-cream/80"
            )}
          >
            {t(metric)}
          </Link>
        );
      })}
    </nav>
  );
}
