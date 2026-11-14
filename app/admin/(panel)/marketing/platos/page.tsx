import { parseMarketingFilters, type SearchParams } from "@/lib/marketing-pure";
import { fetchAffinity, fetchMenuCategories, fetchSalesByItem } from "@/lib/marketing";
import { fetchDishQuality } from "@/lib/marketing-quality";
import { fetchMenuItemOptions } from "@/lib/marketing-options";
import AffinityList from "@/components/admin/marketing/AffinityList";
import DishQualityCard from "@/components/admin/marketing/DishQualityCard";
import FiltersBar from "@/components/admin/marketing/FiltersBar";
import MarketingDegraded from "@/components/admin/marketing/MarketingDegraded";
import SalesTable from "@/components/admin/marketing/SalesTable";

export const dynamic = "force-dynamic";
const PATH = "/admin/marketing/platos";

/**
 * Marketing → Platos (H11): ranking con filtros, exportación y pares
 * frecuentes. El plato elegido (también desde Sectores) se ve en la barra.
 */
export default async function MarketingPlatosPage({
  searchParams,
}: {
  searchParams: Promise<SearchParams>;
}) {
  const filters = parseMarketingFilters(await searchParams);
  const [categories, items, sales, affinity, quality] = await Promise.all([
    fetchMenuCategories(),
    fetchMenuItemOptions(),
    fetchSalesByItem(filters),
    fetchAffinity(filters),
    fetchDishQuality(filters),
  ]);
  const degraded = sales.degraded || affinity.degraded || items.degraded;
  return (
    <div className="space-y-6">
      <FiltersBar
        filters={filters}
        action={PATH}
        categories={categories}
        items={items.rows}
      />
      {degraded && <MarketingDegraded message={sales.message ?? affinity.message} />}
      <SalesTable
        rows={sales.data}
        sample={sales.sample}
        from={filters.from}
        to={filters.to}
      />
      <AffinityList pairs={affinity.data} />
      <DishQualityCard rows={quality} />
    </div>
  );
}
