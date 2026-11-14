import { getTranslations } from "next-intl/server";
import { loadModuleSwitches } from "@/lib/settings";
import { parseMarketingFilters, type SearchParams } from "@/lib/marketing-pure";
import {
  clearSectorFiltersHref,
  hasSectorFilters,
  ignoredOnMap,
  mapFilters,
  sectorsNotice,
} from "@/lib/sectors-pure";
import { parseZoneMetric, ZONE_METRICS } from "@/lib/zones-pure";
import { fetchMenuCategories } from "@/lib/marketing";
import { fetchMenuItemOptions } from "@/lib/marketing-options";
import { fetchSalesByZone, fetchZoneStats } from "@/lib/zones";
import FiltersBar from "@/components/admin/marketing/FiltersBar";
import MarketingDegraded from "@/components/admin/marketing/MarketingDegraded";
import SectorFilterChips from "@/components/admin/marketing/SectorFilterChips";
import SectorsNotice from "@/components/admin/marketing/SectorsNotice";
import ZoneDetail from "@/components/admin/marketing/ZoneDetail";
import ZoneMap from "@/components/admin/marketing/ZoneMap";
import ZoneSelectionProvider from "@/components/admin/marketing/ZoneSelectionProvider";
import ZoneTable from "@/components/admin/marketing/ZoneTable";
import { FILTER_FIELD, FILTER_LABEL } from "@/components/admin/marketing/filter-styles";

export const dynamic = "force-dynamic";
const PATH = "/admin/marketing/sectores";

/**
 * Marketing → Sectores (H20 y mapa por sectores, docs/15): el mapa de Quito
 * coloreado por la métrica elegida con los filtros de arriba (plato,
 * categoría, día, hora, tipo y canal), que se ven como chips sobre el mapa;
 * el detalle de cada sector al tocarlo en el mapa o en la comparativa; y,
 * cuando no hay nada que pintar, un aviso que dice por qué y cómo se llena,
 * en vez de un mapa mudo. La persona y el sector de la dirección no filtran
 * el mapa (dirían dónde vive alguien o darían las cifras de un solo sector;
 * docs/31): la página lo dice. Nunca puntos individuales; un sector sin k
 * pedidos de k clientes distintos no muestra cifras.
 */
export default async function MarketingSectoresPage({
  searchParams,
}: {
  searchParams: Promise<SearchParams>;
}) {
  const params = await searchParams;
  const fromUrl = parseMarketingFilters(params);
  const filters = mapFilters(fromUrl);
  const metric = parseZoneMetric(params.metric);
  const [t, tc, categories, modules, items, zones, stats] = await Promise.all([
    getTranslations("admin.marketing.sectors"),
    getTranslations("categories"),
    fetchMenuCategories(),
    loadModuleSwitches("marketing.sectores.modulos"),
    fetchMenuItemOptions(),
    fetchSalesByZone(filters),
    fetchZoneStats(filters.from, filters.to),
  ]);
  const zoneProps = zones.data.data.features.map((f) => f.properties);
  const degraded = zones.degraded || stats.degraded || modules.degraded || items.degraded;
  // Si la base no respondió, ni el aviso ni el mapa: solo el aviso de error (C11).
  const notice = zones.degraded
    ? null
    : sectorsNotice({
        moduleOn: modules.degraded || modules.switches.module_mapa,
        filters,
        deliveryOrders: zones.data.delivery_orders,
        zonesShown: zones.data.totals.zones_shown,
        hiddenZones: zones.data.hidden,
      });
  const showMap = !zones.degraded && (!notice || notice.showMap);
  const category = categories.find((c) => c.key === filters.category);
  const labels = {
    item: items.rows.find((i) => i.value === filters.menuItemId)?.label,
    category: category && (tc.has(category.key) ? tc(category.key) : category.label),
  };
  return (
    <div className="space-y-6" data-testid="sectors-page">
      <FiltersBar
        filters={filters}
        action={PATH}
        categories={categories}
        items={items.rows}
      >
        <label className="block">
          <span className={FILTER_LABEL}>{t("metric_label")}</span>
          <select
            name="metric"
            defaultValue={metric}
            className={FILTER_FIELD}
            data-testid="zone-metric"
          >
            {ZONE_METRICS.map((m) => (
              <option key={m} value={m}>
                {t(`metric.${m}`)}
              </option>
            ))}
          </select>
        </label>
      </FiltersBar>
      <SectorFilterChips
        path={PATH}
        filters={filters}
        metric={metric}
        labels={labels}
        ignored={ignoredOnMap(fromUrl)}
      />
      {degraded && <MarketingDegraded message={zones.message ?? stats.message} />}
      {notice && (
        <SectorsNotice
          notice={notice}
          k={zones.data.k}
          clearHref={
            hasSectorFilters(filters)
              ? clearSectorFiltersHref(PATH, filters, metric)
              : null
          }
        />
      )}
      <p className="text-xs text-ojo-muted" data-testid="zone-totals">
        {t("totals", {
          orders: zones.data.totals.orders,
          zones: zones.data.totals.zones_shown,
          hidden: zones.data.hidden,
          k: zones.data.k,
        })}
      </p>
      <ZoneSelectionProvider>
        {showMap && (
          <ZoneMap collection={zones.data.data} metric={metric} k={zones.data.k} />
        )}
        <ZoneDetail
          zones={zoneProps}
          k={zones.data.k}
          frequentMin={zones.data.frequent_min}
          programOn={zones.data.program_on}
        />
        <ZoneTable stats={stats.data} from={filters.from} to={filters.to} />
      </ZoneSelectionProvider>
    </div>
  );
}
