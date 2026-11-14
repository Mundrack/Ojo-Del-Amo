import Link from "next/link";
import { getLocale, getTranslations } from "next-intl/server";
import { formatMoney, formatNumber } from "@/lib/utils";
import type { ProductionPossibleResult } from "@/lib/inventory";
import {
  PRODUCTION_DEFAULT_WEEKS,
  productionCoverage,
} from "@/lib/production-possible-pure";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import { Mini, SectionHeader } from "./FinanceAtoms";

/** Decimales de la cobertura («0,05×»). */
const COVERAGE_DECIMALS = 2;

/**
 * D48 (F-307): la producción posible en Finanzas → Resumen. La cifra es la
 * de Inventario → Producción posible (`inventory_production_possible`, sin
 * IVA y con la mezcla de ventas); aquí se compara con los gastos fijos del
 * restaurante y la nómina del mes. El hogar va aparte y solo al dueño.
 */
export default async function ProductionSection({
  production,
  fixedMonthly,
  payrollMonthly,
  householdMonthly,
  inventoryHref,
}: {
  production: ProductionPossibleResult;
  fixedMonthly: number;
  payrollMonthly: number;
  /** Los fijos del hogar; `null` para quien no es el dueño (no se muestran). */
  householdMonthly: number | null;
  /** Enlace a Inventario → Producción posible; `null` si la persona no abre Inventario. */
  inventoryHref: string | null;
}) {
  const [t, locale] = await Promise.all([
    getTranslations("admin.finance.summary.production"),
    getLocale(),
  ]);
  const data = production.data;
  const coverage = data
    ? productionCoverage(data.achievable.net, fixedMonthly, payrollMonthly)
    : null;
  return (
    <section
      className="card-elevated rounded-3xl p-4 md:p-6"
      data-testid="finance-production"
    >
      <SectionHeader
        title={t("title")}
        hint={t("hint", { weeks: data?.weeks ?? PRODUCTION_DEFAULT_WEEKS })}
      >
        {data && (
          <p className="font-display text-3xl md:text-4xl gradient-text-gold">
            {formatMoney(data.achievable.net, locale)}
          </p>
        )}
      </SectionHeader>
      {production.degraded && <LoadErrorAlert />}
      {production.message && (
        <p className="text-sm text-ojo-ember">{production.message}</p>
      )}
      {data && data.dishes.length === 0 && (
        <p className="text-sm text-ojo-cream/70">
          {t.rich("empty", {
            link: (chunks) =>
              inventoryHref ? (
                <Link href="/admin/inventario" className="text-ojo-gold hover:underline">
                  {chunks}
                </Link>
              ) : (
                chunks
              ),
          })}
        </p>
      )}
      {data && data.dishes.length > 0 && (
        <>
          <div className="grid gap-3 sm:grid-cols-3">
            <Mini label={t("fixed")} value={formatMoney(fixedMonthly, locale)} />
            <Mini label={t("payroll")} value={formatMoney(payrollMonthly, locale)} />
            <Mini
              label={t("coverage")}
              value={
                coverage === null
                  ? t("no_costs")
                  : t("coverage_value", {
                      times: formatNumber(
                        coverage,
                        locale,
                        COVERAGE_DECIMALS,
                        COVERAGE_DECIMALS
                      ),
                    })
              }
              color={
                coverage !== null && coverage >= 1 ? "text-ojo-ok" : "text-ojo-ember"
              }
            />
          </div>
          {householdMonthly !== null && (
            <p className="mt-3 text-xs text-ojo-cream/70">
              {t("household", { amount: formatMoney(householdMonthly, locale) })}
            </p>
          )}
          <p className="mt-3 text-sm text-ojo-cream/80">
            {t("portions", { count: data.achievable.portions })}
          </p>
          {data.firstToRunOut && (
            <p className="mt-1 text-sm text-ojo-cream/80">
              {data.daysCovered === null
                ? t("first", { name: data.firstToRunOut.name })
                : t("first_days", {
                    name: data.firstToRunOut.name,
                    days: formatNumber(data.daysCovered, locale),
                  })}
            </p>
          )}
          {inventoryHref && (
            <Link
              href={inventoryHref}
              className="mt-3 inline-block text-sm text-ojo-gold hover:underline"
            >
              {t("detail")}
            </Link>
          )}
        </>
      )}
    </section>
  );
}
