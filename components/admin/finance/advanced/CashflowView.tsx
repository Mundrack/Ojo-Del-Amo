import { getLocale, getTranslations } from "next-intl/server";
import {
  cashflowMethod,
  cashflowPoints,
  type CashflowReport,
} from "@/lib/finance-advanced-pure";
import { Mini } from "@/components/admin/finance/summary/FinanceAtoms";
import BarsPeriodLazy from "@/components/admin/charts/BarsPeriodLazy";
import { cn, formatDateKey, formatMoney } from "@/lib/utils";

const TH = "py-1 pr-3 font-normal text-left whitespace-nowrap";
const TD = "py-1 pr-3 text-right tabular-nums whitespace-nowrap";
const SIGN = (n: number) => (n >= 0 ? "text-ojo-ok" : "text-ojo-ember");

/**
 * Flujo de caja (H36): entradas por fecha de cobro y salidas por compras,
 * gastos, motorizados, la nómina cerrada (estimada, D73) y las devoluciones
 * el día que salen, día a día con el saldo acumulado; por cobrar, por pagar a
 * 30 días y el saldo proyectado con el ritmo de las últimas 4 semanas. El
 * gráfico se descarga después del primer pintado. D119: el ritmo va sin los
 * gastos del restaurante (ya están en el por pagar) y dice los días que
 * promedia; las formas de pago de cada día, con su texto.
 */
export default async function CashflowView({ report }: { report: CashflowReport }) {
  const [t, locale] = await Promise.all([
    getTranslations("admin.finance.cashflow"),
    getLocale(),
  ]);
  const money = (n: number) => formatMoney(n, locale);
  return (
    <div className="space-y-6" data-testid="cashflow">
      <div className="grid gap-3 sm:grid-cols-3 lg:grid-cols-4">
        <Mini
          label={t("cards.inflow")}
          value={money(report.inflow)}
          color="text-ojo-ok"
        />
        <Mini
          label={t("cards.outflow")}
          value={money(report.outflow)}
          color="text-ojo-ember"
        />
        <Mini label={t("cards.net")} value={money(report.net)} color={SIGN(report.net)} />
        <Mini
          label={t("cards.trend", { days: report.trend_days })}
          value={money(report.daily_trend)}
          color={SIGN(report.daily_trend)}
        />
        <Mini label={t("cards.receivable")} value={money(report.receivable)} />
        <Mini label={t("cards.payable")} value={money(report.payable_30)} />
        <Mini
          label={t("cards.projected")}
          value={money(report.projected_30)}
          color={SIGN(report.projected_30)}
        />
      </div>
      <p className="text-xs text-ojo-cream/65">{t("projected_hint")}</p>
      {report.data.length > 0 && (
        <section className="card-elevated rounded-3xl p-4 md:p-6">
          <h2 className="font-display text-xl text-ojo-cream mb-3">{t("chart_title")}</h2>
          {/* Lote 4 (p3): la leyenda con los nombres de la tabla (la barra roja
              suma compras, gastos, motorizados, nómina y devoluciones). */}
          <BarsPeriodLazy
            data={cashflowPoints(report.data)}
            mode="day"
            labels={{
              revenue: t("columns.inflow"),
              expenses: t("columns.outflow"),
              net: t("columns.net"),
            }}
          />
        </section>
      )}
      <div className="overflow-x-auto card-elevated rounded-3xl p-4">
        <table className="w-full text-xs">
          <thead className="text-ojo-cream/65">
            <tr>
              <th className={TH}>{t("columns.day")}</th>
              <th className={cn(TH, "text-right")}>{t("columns.inflow")}</th>
              <th className={cn(TH, "text-right")}>{t("columns.purchases")}</th>
              <th className={cn(TH, "text-right")}>{t("columns.expenses")}</th>
              <th className={cn(TH, "text-right")}>{t("columns.drivers")}</th>
              <th className={cn(TH, "text-right")}>{t("columns.payroll")}</th>
              <th className={cn(TH, "text-right")}>{t("columns.refunds")}</th>
              <th className={cn(TH, "text-right")}>{t("columns.net")}</th>
              <th className={cn(TH, "text-right")}>{t("columns.balance")}</th>
            </tr>
          </thead>
          <tbody className="text-ojo-cream/85">
            {report.data.map((d) => (
              <tr key={d.day} className="border-t border-ojo-line/40">
                <td className="py-1 pr-3 whitespace-nowrap">
                  {formatDateKey(d.day, locale)}
                </td>
                <td className={TD}>
                  {money(d.inflow)}
                  {Object.keys(d.by_method).length > 1 && (
                    <span className="block text-ojo-cream/65">
                      {Object.entries(d.by_method)
                        .map(
                          ([k, v]) => `${t(`methods.${cashflowMethod(k)}`)} ${money(v)}`
                        )
                        .join(" · ")}
                    </span>
                  )}
                </td>
                <td className={TD}>{money(d.purchases)}</td>
                <td className={TD}>{money(d.expenses)}</td>
                <td className={TD}>{money(d.drivers)}</td>
                <td className={TD}>{money(d.payroll ?? 0)}</td>
                <td className={TD}>{money(d.refunds ?? 0)}</td>
                <td className={cn(TD, SIGN(d.net))}>{money(d.net)}</td>
                <td className={cn(TD, "font-medium", SIGN(d.balance))}>
                  {money(d.balance)}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </div>
  );
}
