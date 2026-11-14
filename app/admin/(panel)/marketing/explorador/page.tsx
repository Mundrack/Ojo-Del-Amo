import { getLocale, getTranslations } from "next-intl/server";
import { loadModuleSwitches } from "@/lib/settings";
import { parseMarketingFilters, type SearchParams } from "@/lib/marketing-pure";
import { chartSeries, explorerDateLabels, parseExplorerQuery } from "@/lib/explorer-pure";
import { fetchExplore, fetchMenuCategories, fetchSavedQueries } from "@/lib/marketing";
import {
  fetchMenuItemOptions,
  fetchPersonOptions,
  fetchZoneOptions,
} from "@/lib/marketing-options";
import ExplorerChart from "@/components/admin/marketing/ExplorerChart";
import ExplorerPicker from "@/components/admin/marketing/ExplorerPicker";
import ExplorerTable from "@/components/admin/marketing/ExplorerTable";
import FiltersBar from "@/components/admin/marketing/FiltersBar";
import MarketingDegraded from "@/components/admin/marketing/MarketingDegraded";
import SavedQueries from "@/components/admin/marketing/SavedQueries";

export const dynamic = "force-dynamic";
const PATH = "/admin/marketing/explorador";

/**
 * Marketing → Explorador (H12): el dueño elige dimensiones y métricas de
 * una lista cerrada; `mkt_explore` arma la consulta en Postgres. Tabla,
 * gráfico, CSV y consultas guardadas. Todo viaja en la dirección. El plato,
 * el sector y, con el programa de clientes encendido, la persona se ven en
 * la barra (mapa por sectores, 2026-10-15): filtran estas cifras y no deben
 * hacerlo sin verse. Persona y sector no se cruzan (lo rechaza la base).
 */
export default async function MarketingExploradorPage({
  searchParams,
}: {
  searchParams: Promise<SearchParams>;
}) {
  const params = await searchParams;
  const filters = parseMarketingFilters(params);
  const query = parseExplorerQuery(params);
  const modulesLoad = loadModuleSwitches("marketing.explorador.modulos");
  const [t, categories, explore, saved, items, zones, modules, persons] =
    await Promise.all([
      getTranslations("admin.marketing"),
      fetchMenuCategories(),
      fetchExplore(filters, query),
      fetchSavedQueries(),
      fetchMenuItemOptions(),
      fetchZoneOptions(),
      modulesLoad,
      // «Persona» solo con el programa de clientes frecuentes encendido (H19).
      modulesLoad.then((m) =>
        m.switches.module_clientes ? fetchPersonOptions(filters.from, filters.to) : null
      ),
    ]);
  const degraded =
    explore.degraded ||
    saved.degraded ||
    items.degraded ||
    zones.degraded ||
    modules.degraded ||
    Boolean(persons?.degraded);
  // «Semana del …», la misma frase que Contenido.
  const [locale, tw] = await Promise.all([getLocale(), getTranslations("admin.content")]);
  const dates = explorerDateLabels(locale, (week) => tw("week_of", { week }));
  const series = chartSeries(explore.data, (d) => t(`weekdays.d${d}`), dates);
  return (
    <div className="space-y-6">
      <FiltersBar
        filters={filters}
        action={PATH}
        categories={categories}
        items={items.rows}
        persons={persons?.rows}
        zones={zones.rows}
      >
        <ExplorerPicker query={query} />
      </FiltersBar>
      {degraded && <MarketingDegraded message={explore.message ?? saved.message} />}
      <ExplorerTable
        result={explore.data}
        sample={explore.data.sample}
        from={filters.from}
        to={filters.to}
      />
      <ExplorerChart series={series} metric={explore.data.metrics[0]} />
      <SavedQueries saved={saved.data} filters={filters} query={query} />
    </div>
  );
}
