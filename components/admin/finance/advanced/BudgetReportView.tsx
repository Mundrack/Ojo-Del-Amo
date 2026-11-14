import { getLocale, getTranslations } from "next-intl/server";
import { breakEvenGap, type BudgetReport } from "@/lib/finance-advanced-pure";
import { Mini } from "@/components/admin/finance/summary/FinanceAtoms";
import { cn, formatMoney, formatPercent } from "@/lib/utils";

const TH = "py-1 pr-3 font-normal text-left whitespace-nowrap";
const TD = "py-1 pr-3 text-right tabular-nums whitespace-nowrap";

/**
 * Presupuesto vs real y punto de equilibrio (H36): el desvío por rubro y
 * cuánto hay que vender (en dólares y en platos promedio) para no perder
 * ni ganar: costos fijos del mes ÷ margen bruto %.
 */
export default async function BudgetReportView({ report }: { report: BudgetReport }) {
  const [t, locale] = await Promise.all([
    getTranslations("admin.finance.budget"),
    getLocale(),
  ]);
  const money = (n: number | null) => (n == null ? "—" : formatMoney(n, locale));
  const b = report.break_even;
  const gap = breakEvenGap(b);
  // En ventas, vender de más es bueno; en costos, gastar de más es malo.
  const tone = (kind: string, diff: number | null) =>
    diff == null || diff === 0
      ? ""
      : (kind === "sales") === diff > 0
        ? "text-ojo-ok"
        : "text-ojo-ember";
  return (
    <div className="space-y-6" data-testid="budget-report">
      <div className="overflow-x-auto card-elevated rounded-3xl p-4">
        <table className="w-full text-xs">
          <thead className="text-ojo-cream/65">
            <tr>
              <th className={TH}>{t("columns.kind")}</th>
              <th className={cn(TH, "text-right")}>{t("columns.budget")}</th>
              <th className={cn(TH, "text-right")}>{t("columns.actual")}</th>
              <th className={cn(TH, "text-right")}>{t("columns.diff")}</th>
              <th className={cn(TH, "text-right")}>{t("columns.diff_pct")}</th>
            </tr>
          </thead>
          <tbody className="text-ojo-cream/85">
            {report.lines.map((l) => (
              <tr key={l.kind} className="border-t border-ojo-line/40" data-kind={l.kind}>
                <td className="py-1 pr-3">{t(`kinds.${l.kind}`)}</td>
                <td className={TD}>
                  {l.budget == null ? t("no_budget") : money(l.budget)}
                </td>
                <td className={TD}>{money(l.actual)}</td>
                <td className={cn(TD, tone(l.kind, l.diff))}>{money(l.diff)}</td>
                <td className={cn(TD, tone(l.kind, l.diff))}>
                  {l.diff_pct == null ? "—" : formatPercent(l.diff_pct, locale)}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      <section
        className="card-elevated rounded-3xl p-5 md:p-6 space-y-3"
        data-testid="break-even"
      >
        <h2 className="font-display text-xl text-ojo-cream">{t("break_even.title")}</h2>
        <p className="text-xs text-ojo-cream/70">{t("break_even.hint")}</p>
        {b.sales_needed == null ? (
          <p className="text-sm text-ojo-cream/70">{t("break_even.no_margin")}</p>
        ) : (
          <>
            <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
              <Mini label={t("break_even.fixed")} value={money(b.fixed_costs)} />
              <Mini
                label={t("break_even.margin")}
                value={
                  b.gross_margin_pct == null
                    ? "—"
                    : formatPercent(b.gross_margin_pct, locale)
                }
              />
              <Mini
                label={t("break_even.sales_needed")}
                value={money(b.sales_needed)}
                color="text-ojo-gold"
              />
              <Mini
                label={t("break_even.dishes_needed")}
                value={
                  b.dishes_needed == null
                    ? "—"
                    : t("break_even.dishes", {
                        count: b.dishes_needed,
                        price: money(b.avg_unit_price),
                      })
                }
              />
            </div>
            <p className={cn("text-sm", b.reached ? "text-ojo-ok" : "text-ojo-cream/80")}>
              {b.reached
                ? t("break_even.reached", { sales: money(b.net_sales) })
                : t("break_even.not_reached", {
                    sales: money(b.net_sales),
                    gap: money(gap),
                  })}
            </p>
          </>
        )}
      </section>
    </div>
  );
}
