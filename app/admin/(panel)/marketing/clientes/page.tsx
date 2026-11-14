import { getTranslations } from "next-intl/server";
import { loadModuleSwitches } from "@/lib/settings";
import {
  parseMarketingFilters,
  personOption,
  type SearchParams,
} from "@/lib/marketing-pure";
import {
  countActiveLoyaltyMembers,
  fetchCustomerInsights,
  fetchMenuCategories,
  fetchTopCustomersByItem,
  fetchWeekdayRegularity,
} from "@/lib/marketing";
import { fetchMenuItemOptions } from "@/lib/marketing-options";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import LoyaltyLookup from "@/components/admin/loyalty/LoyaltyLookup";
import LoyaltyRegisterForm from "@/components/admin/loyalty/LoyaltyRegisterForm";
import CustomersTable from "@/components/admin/marketing/CustomersTable";
import FiltersBar from "@/components/admin/marketing/FiltersBar";
import MarketingDegraded from "@/components/admin/marketing/MarketingDegraded";
import RegularityList from "@/components/admin/marketing/RegularityList";
import TopBuyersTable from "@/components/admin/marketing/TopBuyersTable";

export const dynamic = "force-dynamic";
const PATH = "/admin/marketing/clientes";

/**
 * Marketing → Clientes (H16 + H19): registrar en el local a quien firmó el
 * formulario, buscar por cédula y retirar consentimientos; y, con el
 * programa encendido, el análisis por persona (solo con consentimiento y
 * solo los pedidos posteriores a darlo): quién pide qué, cada cuánto y qué
 * día, quién compra cada plato y quién viene casi siempre el mismo día.
 */
export default async function MarketingClientesPage({
  searchParams,
}: {
  searchParams: Promise<SearchParams>;
}) {
  const params = await searchParams;
  const filters = parseMarketingFilters(params);
  const [t, modules, members] = await Promise.all([
    getTranslations("admin.loyalty"),
    loadModuleSwitches("marketing.clientes"),
    countActiveLoyaltyMembers(),
  ]);
  const enabled = modules.switches.module_clientes;
  const degraded = modules.degraded || members.degraded;
  return (
    <div className="space-y-6">
      {degraded && <LoadErrorAlert />}
      <div className="rounded-2xl border border-ojo-line/70 p-4 text-sm text-ojo-cream/75">
        <p>{t("total", { count: members.count })}</p>
        {!enabled && (
          <p className="mt-1 text-xs text-ojo-cream/70" data-testid="loyalty-disabled">
            {t("module_off")}
          </p>
        )}
      </div>
      {enabled && <LoyaltyRegisterForm />}
      <LoyaltyLookup />
      {enabled && <Analisis filters={filters} />}
    </div>
  );
}

/**
 * El análisis de H19, con los mismos filtros de las otras pestañas; el plato
 * y la persona elegidos se ven en la barra.
 */
async function Analisis({
  filters,
}: {
  filters: ReturnType<typeof parseMarketingFilters>;
}) {
  const [categories, items, insights, buyers, regular] = await Promise.all([
    fetchMenuCategories(),
    fetchMenuItemOptions(),
    fetchCustomerInsights(filters),
    fetchTopCustomersByItem(filters),
    fetchWeekdayRegularity(filters),
  ]);
  const degraded =
    insights.degraded || buyers.degraded || regular.degraded || items.degraded;
  return (
    <div className="space-y-6" data-testid="customers-analysis">
      <FiltersBar
        filters={filters}
        action={PATH}
        categories={categories}
        items={items.rows}
        persons={insights.data.map(personOption)}
      />
      {degraded && (
        <MarketingDegraded
          message={insights.message ?? buyers.message ?? regular.message}
        />
      )}
      <CustomersTable rows={insights.data} sample={insights.sample} filters={filters} />
      <TopBuyersTable rows={buyers.data} />
      <RegularityList rows={regular.data} />
    </div>
  );
}
