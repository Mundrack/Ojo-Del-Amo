import { getLocale, getTranslations } from "next-intl/server";
import { inventoryCategoryLabel } from "@/lib/inventory-categories-pure";
import { loadInventoryPage } from "@/lib/inventory";
import { loadPanelAccess } from "@/lib/panel-access";
import { can } from "@/lib/panel-sections-pure";
import {
  computedMinimums,
  groupByCategory,
  levelCounts,
  recipesByDish,
  stockValue,
} from "@/lib/inventory-pure";
import { formatMoney } from "@/lib/utils";
import { transferTargets } from "@/lib/inventory-branches-pure";
import BranchPicker from "@/components/admin/inventory/BranchPicker";
import InventoryForm from "@/components/admin/inventory/InventoryForm";
import InventoryRow from "@/components/admin/inventory/InventoryRow";
import ProductionPanel from "@/components/admin/inventory/ProductionPanel";
import {
  InventoryEmpty,
  InventoryHelp,
  InventoryStats,
} from "@/components/admin/inventory/InventoryOverview";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";

export const dynamic = "force-dynamic";

/**
 * Inventario (H31b): stock con alertas por rangos. Las consultas viven en
 * `lib/inventory.ts` y las reglas (niveles, mínimos, requerimientos) en
 * `lib/inventory-pure.ts`; los textos, en `admin.inventory`. Desde DR34 la
 * abre también quien ve el inventario (Contabilidad): sin `inventory.manage`
 * no ve los botones que cambian algo (la base los rechaza igual). Desde D117,
 * con dos o más sucursales, muestra la elegida (`?sucursal=`).
 */
export default async function InventarioPage({
  searchParams,
}: {
  searchParams: Promise<{ sucursal?: string }>;
}) {
  const { sucursal } = await searchParams;
  const [t, tc, locale, data, access] = await Promise.all([
    getTranslations("admin.inventory.page"),
    getTranslations("admin.inventory.categories"),
    getLocale(),
    loadInventoryPage(sucursal),
    loadPanelAccess(),
  ]);
  const { items, archived, dishes, recipes, degraded, branches, branch } = data;
  // D117: con una sucursal elegida, «cambiar» es llevar el inventario de esa.
  const canManage = can(access, "inventory.manage") && (!branch || branch.canManage);
  const targets = transferTargets(branches, branch);
  const computed = computedMinimums(recipes, dishes);
  const grouped = groupByCategory(items);
  const counts = levelCounts(items, computed);

  return (
    <div>
      <div className="flex items-start justify-between gap-4 flex-wrap">
        <div>
          <p className="text-xs tracking-[0.4em] uppercase text-ojo-gold">
            {t("kicker")}
          </p>
          <h1 className="mt-2 font-display text-4xl md:text-5xl text-ojo-cream">
            {t("title")}
          </h1>
          <p className="mt-2 text-ojo-cream/70">{t("subtitle")}</p>
        </div>
        {/* D48: Movimientos y Producción posible son pestañas (InventoryNav). */}
        {canManage && (
          <div className="flex gap-2 flex-wrap">
            <ProductionPanel
              dishes={dishes}
              inventory={items}
              recipesByDish={recipesByDish(recipes)}
            />
            <InventoryForm existingCategories={Array.from(grouped.keys())} />
          </div>
        )}
      </div>
      {degraded && <LoadErrorAlert />}
      <BranchPicker list={branches} current={branch} />

      <InventoryStats
        total={items.length}
        {...counts}
        value={formatMoney(stockValue(items), locale)}
      />
      {items.length === 0 && !degraded && <InventoryEmpty />}

      <div className="mt-8 space-y-8">
        {Array.from(grouped, ([cat, list]) => (
          <section key={cat}>
            <h2 className="font-display text-2xl text-ojo-cream capitalize mb-3">
              {inventoryCategoryLabel(cat, tc)}
            </h2>
            <div className="grid grid-cols-1 gap-3 md:grid-cols-2">
              {list.map((it) => (
                <InventoryRow
                  key={it.id}
                  item={it}
                  computedMin={computed.get(it.id) ?? 0}
                  canManage={canManage}
                  branch={branch}
                  targets={targets}
                />
              ))}
            </div>
          </section>
        ))}
      </div>

      {archived.length > 0 && (
        <details
          className="mt-10 card-elevated rounded-3xl p-5"
          data-testid="inventory-archived"
        >
          <summary className="cursor-pointer font-display text-xl text-ojo-cream">
            {t("archived_title", { count: archived.length })}
          </summary>
          <p className="mt-2 text-xs text-ojo-cream/70">{t("archived_hint")}</p>
          <div className="mt-3 grid grid-cols-1 gap-2 md:grid-cols-2">
            {archived.map((it) => (
              <InventoryRow key={it.id} item={it} canManage={canManage} />
            ))}
          </div>
        </details>
      )}

      <InventoryHelp />
    </div>
  );
}
