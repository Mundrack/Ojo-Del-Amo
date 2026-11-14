import { getLocale, getTranslations } from "next-intl/server";
import { loadProductionPossible } from "@/lib/inventory";
import { loadPanelAccess } from "@/lib/panel-access";
import { canOpen, sectionOf } from "@/lib/panel-sections-pure";
import { PRODUCTION_DEFAULT_WEEKS } from "@/lib/production-possible-pure";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import ProductionPossibleView from "@/components/admin/inventory/ProductionPossibleView";

export const dynamic = "force-dynamic";

const PURCHASES = "/admin/marketing/compras";

/**
 * Inventario → Producción posible (D48; F-307, pedido 5a del dueño): lo que
 * se vendería con el stock de hoy siguiendo la mezcla de ventas, plato por
 * plato. La cifra la calcula la base (`inventory_production_possible`); si no
 * responde, el aviso de siempre (C11) y ninguna cifra en cero.
 */
export default async function ProduccionPosiblePage() {
  const [t, locale, result, access] = await Promise.all([
    getTranslations("admin.inventory.possible"),
    getLocale(),
    loadProductionPossible(),
    loadPanelAccess(),
  ]);
  const marketing = sectionOf("/admin/marketing");
  return (
    <div>
      <p className="text-xs tracking-[0.4em] uppercase text-ojo-gold">{t("kicker")}</p>
      <h1 className="mt-2 font-display text-4xl md:text-5xl text-ojo-cream">
        {t("title")}
      </h1>
      <p className="mt-2 text-ojo-cream/70">
        {t("subtitle", { weeks: result.data?.weeks ?? PRODUCTION_DEFAULT_WEEKS })}
      </p>
      {result.degraded && <LoadErrorAlert />}
      {result.message && <p className="mt-4 text-sm text-ojo-ember">{result.message}</p>}
      {result.data && (
        <ProductionPossibleView
          data={result.data}
          locale={locale}
          purchasesHref={marketing && canOpen(access, marketing) ? PURCHASES : null}
        />
      )}
    </div>
  );
}
