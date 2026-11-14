import { getLocale, getTranslations } from "next-intl/server";
import {
  dishNetPrice,
  dishNetRevenue,
  type DishMarginReport,
} from "@/lib/finance-advanced-pure";
import { Mini } from "@/components/admin/finance/summary/FinanceAtoms";
import { cn, formatMoney, formatPercent } from "@/lib/utils";

const TH = "py-1 pr-3 font-normal text-left whitespace-nowrap";
const TD = "py-1 pr-3 text-right tabular-nums whitespace-nowrap";

/**
 * Margen por plato (H36, food cost): precio, costo de la receta al costo
 * promedio de H34, margen en dólares y %, unidades vendidas, ingreso y
 * contribución. Lo que no tiene receta queda marcado: su costo no se sabe.
 * D119 (D72): el precio, el ingreso, el margen y la contribución van sin IVA.
 */
export default async function DishMarginTable({ report }: { report: DishMarginReport }) {
  const [t, locale] = await Promise.all([
    getTranslations("admin.finance.dishes"),
    getLocale(),
  ]);
  const money = (n: number | null) => (n == null ? "—" : formatMoney(n, locale));
  return (
    <div className="space-y-4" data-testid="dish-margin">
      <div className="grid gap-3 sm:grid-cols-3">
        <Mini label={t("units_total")} value={String(report.units)} />
        <Mini
          label={t("revenue_total")}
          value={formatMoney(report.revenue_ex_vat, locale)}
        />
        <Mini
          label={t("contribution_total")}
          value={formatMoney(report.contribution, locale)}
          color={report.contribution >= 0 ? "text-ojo-ok" : "text-ojo-ember"}
        />
      </div>
      {report.without_recipe > 0 && (
        <p className="text-xs text-ojo-gold/80">
          {t("without_recipe", { count: report.without_recipe })}
        </p>
      )}
      {report.data.length === 0 ? (
        <p className="text-sm text-ojo-cream/70">{t("empty")}</p>
      ) : (
        <div className="overflow-x-auto card-elevated rounded-3xl p-4">
          <table className="w-full text-xs">
            <thead className="text-ojo-cream/65">
              <tr>
                <th className={TH}>{t("columns.name")}</th>
                <th className={cn(TH, "text-right")}>{t("columns.price")}</th>
                <th className={cn(TH, "text-right")}>{t("columns.cost")}</th>
                <th className={cn(TH, "text-right")}>{t("columns.margin")}</th>
                <th className={cn(TH, "text-right")}>{t("columns.margin_pct")}</th>
                <th className={cn(TH, "text-right")}>{t("columns.units")}</th>
                <th className={cn(TH, "text-right")}>{t("columns.revenue")}</th>
                <th className={cn(TH, "text-right")}>{t("columns.cogs")}</th>
                <th className={cn(TH, "text-right")}>{t("columns.contribution")}</th>
              </tr>
            </thead>
            <tbody className="text-ojo-cream/85">
              {report.data.map((d) => (
                <tr key={d.id} className="border-t border-ojo-line/40" data-dish={d.name}>
                  <td className="py-1 pr-3">
                    {d.name}
                    <span className="block text-ojo-cream/65">
                      {d.category}
                      {!d.active && ` · ${t("inactive")}`}
                      {!d.has_recipe && ` · ${t("no_recipe")}`}
                      {d.cost_incomplete && ` · ${t("cost_incomplete")}`}
                    </span>
                  </td>
                  <td className={TD}>{money(dishNetPrice(d))}</td>
                  <td className={TD}>{money(d.recipe_cost)}</td>
                  <td
                    className={cn(
                      TD,
                      d.margin != null && d.margin < 0 && "text-ojo-ember"
                    )}
                  >
                    {money(d.margin)}
                  </td>
                  <td className={TD}>
                    {d.margin_pct == null ? "—" : formatPercent(d.margin_pct, locale)}
                  </td>
                  <td className={TD}>{d.units}</td>
                  <td className={TD}>{money(dishNetRevenue(d))}</td>
                  <td className={TD}>{money(d.cogs)}</td>
                  <td className={cn(TD, "font-medium text-ojo-cream")}>
                    {money(d.contribution)}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </div>
  );
}
