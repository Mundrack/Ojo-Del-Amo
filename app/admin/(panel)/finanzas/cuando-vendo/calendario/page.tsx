import { getLocale, getTranslations } from "next-intl/server";
import { fetchMonthSales } from "@/lib/finance-heatmap";
import { CALENDAR_PATH } from "@/lib/finance-heatmap-pure";
import { parseMonthKey } from "@/lib/finance-advanced-pure";
import { WEEKDAYS_MONDAY_FIRST } from "@/lib/heat-grid-pure";
import { salesCalendar, type CalendarCell } from "@/lib/sales-calendar-pure";
import { formatDayKey, formatMoney, toEcuadorDateKey } from "@/lib/utils";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import MonthNav from "@/components/admin/finance/advanced/MonthNav";
import { Mini } from "@/components/admin/finance/summary/FinanceAtoms";
import HeatLegend from "@/components/admin/charts/HeatLegend";
import HeatmapViews from "@/components/admin/finance/heatmap/HeatmapViews";
import SalesCalendar from "@/components/admin/finance/heatmap/SalesCalendar";

export const dynamic = "force-dynamic";

/**
 * Finanzas → Cuándo vendo → Calendario del mes (D49): los ingresos de cada
 * día del mes (`daily_points`: con el IVA incluido y sin el 10 %, por el día
 * de la venta, los del Diario), de menos a más; al tocar un día se abre su
 * detalle. `?mes=YYYY-MM`; un mes raro es el de hoy (S11).
 */
export default async function CalendarioPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const params = await searchParams;
  const month = parseMonthKey(
    typeof params.mes === "string" ? params.mes : null,
    toEcuadorDateKey(new Date())
  );
  const [t, tw, locale, read] = await Promise.all([
    getTranslations("admin.finance.heatmap"),
    getTranslations("admin.marketing.weekdays"),
    getLocale(),
    fetchMonthSales(month),
  ]);
  const model = salesCalendar(read.days, month);
  const money = (n: number) => formatMoney(n, locale);
  const weeks = model.weeks.map((week) =>
    week.map(
      (d): CalendarCell | null =>
        d && {
          date: d.date,
          day: d.day,
          intensity: d.intensity,
          label: t("calendar.day_label", {
            date: formatDayKey(d.date, locale),
            amount: money(d.revenue),
            orders: d.orders,
          }),
          text: d.revenue > 0 ? money(d.revenue) : "",
        }
    )
  );
  const sold = model.total > 0 || model.orders > 0;
  return (
    <div className="space-y-6" data-testid="heatmap-calendar-page">
      <div>
        <h2 className="font-display text-2xl text-ojo-cream">{t("calendar.title")}</h2>
        <p className="mt-1 max-w-3xl text-sm text-ojo-cream/70">{t("calendar.hint")}</p>
      </div>
      <HeatmapViews active="calendar" />
      <MonthNav month={month} basePath={CALENDAR_PATH} />
      {read.degraded ? (
        <LoadErrorAlert />
      ) : (
        <>
          <div className="grid gap-3 sm:grid-cols-3" data-testid="calendar-summary">
            <Mini
              label={t("calendar.total")}
              value={money(model.total)}
              color="text-ojo-gold"
            />
            <Mini label={t("metric.orders")} value={String(model.orders)} />
            <Mini
              label={t("calendar.best")}
              value={
                model.best
                  ? t("calendar.best_value", {
                      date: formatDayKey(model.best.date, locale),
                      amount: money(model.best.revenue),
                    })
                  : "—"
              }
            />
          </div>
          <section
            className="card-elevated rounded-3xl p-5 md:p-6"
            data-testid="sales-calendar"
          >
            {sold ? (
              <>
                <SalesCalendar
                  weeks={weeks}
                  weekdays={WEEKDAYS_MONDAY_FIRST.map((d) => tw(`d${d}`))}
                  caption={t("calendar.title")}
                />
                <HeatLegend />
              </>
            ) : (
              <p className="text-sm text-ojo-cream/70">{t("calendar.empty")}</p>
            )}
          </section>
        </>
      )}
    </div>
  );
}
