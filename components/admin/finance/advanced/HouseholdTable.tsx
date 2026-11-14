import Link from "next/link";
import { getLocale, getTranslations } from "next-intl/server";
import type { HouseholdMonth } from "@/lib/finance-advanced-pure";
import { cn, formatMoney, formatMonthKey } from "@/lib/utils";

const TH = "py-1 pr-3 font-normal text-left whitespace-nowrap";
const TD = "py-1 pr-3 text-right tabular-nums whitespace-nowrap";
const SIGN = (n: number) => (n >= 0 ? "text-ojo-ok" : "text-ojo-ember");

/**
 * El hogar del dueño mes a mes (H36, ETI-07): sus gastos y compras
 * personales frente al resultado operativo del restaurante. Nunca restan
 * de la utilidad del negocio; aquí se ve cuánto queda después de cubrirlos.
 */
export default async function HouseholdTable({ months }: { months: HouseholdMonth[] }) {
  const [t, locale] = await Promise.all([
    getTranslations("admin.finance.household"),
    getLocale(),
  ]);
  const money = (n: number) => formatMoney(n, locale);
  return (
    <div className="space-y-3" data-testid="household">
      <Link href="/admin/gastos/hogar" className="text-xs text-ojo-gold hover:underline">
        {t("edit")}
      </Link>
      {months.length === 0 ? (
        <p className="text-sm text-ojo-cream/70">{t("empty")}</p>
      ) : (
        <div className="overflow-x-auto card-elevated rounded-3xl p-4">
          <table className="w-full text-xs">
            <thead className="text-ojo-cream/65">
              <tr>
                <th className={TH}>{t("columns.month")}</th>
                <th className={cn(TH, "text-right")}>{t("columns.operating_result")}</th>
                <th className={cn(TH, "text-right")}>
                  {t("columns.household_expenses")}
                </th>
                <th className={cn(TH, "text-right")}>
                  {t("columns.household_purchases")}
                </th>
                <th className={cn(TH, "text-right")}>{t("columns.household_total")}</th>
                <th className={cn(TH, "text-right")}>{t("columns.after_household")}</th>
              </tr>
            </thead>
            <tbody className="text-ojo-cream/85">
              {months.map((m) => (
                <tr key={m.month} className="border-t border-ojo-line/40">
                  <td className="py-1 pr-3">{formatMonthKey(m.month, locale)}</td>
                  <td className={cn(TD, SIGN(m.operating_result))}>
                    {money(m.operating_result)}
                  </td>
                  <td className={TD}>{money(m.household_expenses)}</td>
                  <td className={TD}>{money(m.household_purchases)}</td>
                  <td className={TD}>{money(m.household_total)}</td>
                  <td className={cn(TD, "font-medium", SIGN(m.after_household))}>
                    {money(m.after_household)}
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
