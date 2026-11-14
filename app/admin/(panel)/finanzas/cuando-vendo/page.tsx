import { getLocale, getTranslations } from "next-intl/server";
import { fetchSalesHeatmap } from "@/lib/finance-heatmap";
import {
  defaultHeatmapRange,
  heatmapCsv,
  metricValue,
  parseHeatmapFilters,
  type HeatmapMetric,
  type SalesHeatCell,
} from "@/lib/finance-heatmap-pure";
import { buildHeatGrid, hourText } from "@/lib/heat-grid-pure";
import { parseDateRange } from "@/lib/validation";
import { formatDateKey, formatMoney, toEcuadorDateKey } from "@/lib/utils";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import CsvButton from "@/components/admin/CsvButton";
import HeatGrid from "@/components/admin/charts/HeatGrid";
import HeatmapFilters from "@/components/admin/finance/heatmap/HeatmapFilters";
import HeatmapSummary from "@/components/admin/finance/heatmap/HeatmapSummary";
import HeatmapViews from "@/components/admin/finance/heatmap/HeatmapViews";
import MetricSwitch from "@/components/admin/finance/heatmap/MetricSwitch";

export const dynamic = "force-dynamic";

/** Las columnas del CSV, en el orden de `heatmapCsv`. */
const CSV_COLUMNS = [
  "csv.weekday",
  "csv.hour",
  "metric.revenue",
  "metric.orders",
  "metric.avg_ticket",
  "csv.weeks",
  "metric.per_week",
] as const;

/**
 * Finanzas → Cuándo vendo (D49, pedido 5b): los ingresos (con IVA y sin el
 * 10 %) por día de la semana y hora de Quito (`finance_sales_heatmap`, la
 * cifra de «Ingresos» del Resumen y del Diario; D72), con el rango y los
 * filtros en la dirección, la métrica que pinta el color, las cifras del
 * rango y el CSV. Por omisión, las últimas 8 semanas.
 */
export default async function CuandoVendoPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const params = await searchParams;
  const one = (k: string) =>
    typeof params[k] === "string" ? (params[k] as string) : null;
  const range =
    parseDateRange(one("desde"), one("hasta")) ??
    defaultHeatmapRange(toEcuadorDateKey(new Date()));
  const filters = parseHeatmapFilters(one);
  const [t, tw, locale, heat] = await Promise.all([
    getTranslations("admin.finance.heatmap"),
    getTranslations("admin.marketing.weekdays"),
    getLocale(),
    fetchSalesHeatmap(range.from, range.to, filters),
  ]);
  const data = heat.data;
  const day = (d: number) => tw(`d${d}`);
  const money = (n: number | null) => formatMoney(n ?? 0, locale);
  const short = (c: SalesHeatCell, m: HeatmapMetric) =>
    m === "orders" ? String(c.orders) : money(metricValue(c, m));
  const grid = data
    ? buildHeatGrid(data.cells, {
        hours: data.hours,
        weekdayLabel: day,
        value: (c) => metricValue(c, filters.metric),
        describe: (c) =>
          t("cell", {
            revenue: money(c.revenue),
            orders: c.orders,
            per_week: money(c.per_week),
          }),
        text: (c) => short(c, filters.metric),
      })
    : null;
  return (
    <div className="space-y-6" data-testid="heatmap-page">
      <div>
        <h2 className="font-display text-2xl text-ojo-cream">{t("title")}</h2>
        <p className="mt-1 max-w-3xl text-sm text-ojo-cream/70">{t("hint")}</p>
      </div>
      <HeatmapViews active="hours" />
      <HeatmapFilters
        from={range.from}
        to={range.to}
        filters={filters}
        branches={data?.branches ?? []}
      >
        <CsvButton
          csv={
            data?.cells.length
              ? heatmapCsv(
                  data.cells,
                  CSV_COLUMNS.map((k) => t(k)),
                  day
                )
              : ""
          }
          filename={`cuando-vendo-${range.from}-${range.to}.csv`}
        />
      </HeatmapFilters>
      {heat.degraded && <LoadErrorAlert />}
      {heat.message && (
        <p role="alert" className="text-sm text-ojo-ember">
          {heat.message}
        </p>
      )}
      {data && grid && (
        <>
          <HeatmapSummary data={data} />
          <section
            className="card-elevated rounded-3xl p-5 md:p-6"
            data-testid="finance-heatmap"
          >
            <p className="text-xs text-ojo-muted">
              {t("sample", {
                days: data.days,
                from: formatDateKey(data.from, locale),
                to: formatDateKey(data.to, locale),
              })}
              {data.hours.source === "business_hours" &&
                ` ${t("hours_note", { from: hourText(data.hours.from), to: hourText(data.hours.to) })}`}
            </p>
            <div className="mt-3">
              <MetricSwitch range={range} filters={filters} />
            </div>
            {data.cells.length === 0 ? (
              <p className="mt-4 text-sm text-ojo-cream/70">{t("empty")}</p>
            ) : (
              <HeatGrid grid={grid} caption={t("title")} />
            )}
          </section>
        </>
      )}
    </div>
  );
}
