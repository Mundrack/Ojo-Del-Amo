import {
  daysBetween,
  parseMarketingFilters,
  type SearchParams,
} from "@/lib/marketing-pure";
import { fetchHeatmap, fetchMenuCategories } from "@/lib/marketing";
import { fetchMenuItemOptions } from "@/lib/marketing-options";
import FiltersBar from "@/components/admin/marketing/FiltersBar";
import Heatmap from "@/components/admin/marketing/Heatmap";
import MarketingDegraded from "@/components/admin/marketing/MarketingDegraded";

export const dynamic = "force-dynamic";
const PATH = "/admin/marketing/dias-horas";

/**
 * Marketing → Días y horas (H11): mapa de calor día × hora con filtros. El
 * plato elegido (también desde Sectores) se ve en la barra.
 */
export default async function MarketingDiasHorasPage({
  searchParams,
}: {
  searchParams: Promise<SearchParams>;
}) {
  const filters = parseMarketingFilters(await searchParams);
  const [categories, items, heat] = await Promise.all([
    fetchMenuCategories(),
    fetchMenuItemOptions(),
    fetchHeatmap(filters),
  ]);
  return (
    <div className="space-y-6">
      <FiltersBar
        filters={filters}
        action={PATH}
        categories={categories}
        items={items.rows}
      />
      {(heat.degraded || items.degraded) && <MarketingDegraded message={heat.message} />}
      <Heatmap cells={heat.data} days={daysBetween(filters.from, filters.to)} />
    </div>
  );
}
