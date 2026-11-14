import { getLocale, getTranslations } from "next-intl/server";
import { Mini } from "@/components/admin/finance/summary/FinanceAtoms";
import { bestCell, hourText } from "@/lib/heat-grid-pure";
import type { SalesHeatmap } from "@/lib/finance-heatmap-pure";
import { formatMoney } from "@/lib/utils";

/**
 * Las cifras del rango de Cuándo vendo (D49): las ventas y los pedidos (los
 * de la base, iguales al Resumen), el ticket promedio del rango y el mejor
 * momento (la celda con más ventas y lo que deja por semana).
 */
export default async function HeatmapSummary({ data }: { data: SalesHeatmap }) {
  const [t, tw, locale] = await Promise.all([
    getTranslations("admin.finance.heatmap"),
    getTranslations("admin.marketing.weekdays"),
    getLocale(),
  ]);
  const money = (n: number) => formatMoney(n, locale);
  const best = bestCell(data.cells, (c) => c.revenue);
  // El ticket del rango es presentación: las ventas y los pedidos vienen de la base.
  const ticket = data.total_orders > 0 ? data.total_revenue / data.total_orders : null;
  return (
    <div
      className="grid gap-3 sm:grid-cols-2 lg:grid-cols-4"
      data-testid="heatmap-summary"
    >
      <Mini
        label={t("totals.revenue")}
        value={money(data.total_revenue)}
        color="text-ojo-gold"
      />
      <Mini label={t("metric.orders")} value={String(data.total_orders)} />
      <Mini
        label={t("metric.avg_ticket")}
        value={ticket === null ? "—" : money(ticket)}
      />
      <div className="rounded-2xl border border-ojo-line p-4">
        <p className="text-[10px] tracking-[0.3em] uppercase text-ojo-muted">
          {t("totals.best")}
        </p>
        <p className="mt-2 font-display text-xl text-ojo-cream first-letter:uppercase">
          {best
            ? t("totals.best_value", {
                weekday: tw(`d${best.weekday}`),
                hour: hourText(best.hour),
              })
            : "—"}
        </p>
        {best && best.per_week !== null && (
          <p className="mt-0.5 text-xs text-ojo-cream/70">
            {t("totals.best_per_week", { amount: money(best.per_week) })}
          </p>
        )}
      </div>
    </div>
  );
}
