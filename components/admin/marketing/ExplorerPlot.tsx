"use client";

import { useLocale } from "next-intl";
import {
  Bar,
  BarChart,
  CartesianGrid,
  ResponsiveContainer,
  Tooltip,
  XAxis,
  YAxis,
} from "recharts";
import { formatMoney, formatMoneyShort, formatNumber } from "@/lib/utils";
import { MONEY_METRICS, type ExplorerMetric } from "@/lib/explorer-pure";
import { BRAND_COLORS } from "@/lib/brand";
import {
  CHART_AXIS_STROKE,
  CHART_GRID_STROKE,
  CHART_TOOLTIP_STYLE,
} from "@/components/admin/charts/chart-theme";

const TICK_FONT = 10;
const LABEL_MAX = 18;
const GOLD = BRAND_COLORS.gold;

/**
 * Las barras del explorador (H12). Va aparte de `ExplorerChart` para que
 * Recharts se descargue después del primer pintado (H33, `next/dynamic`).
 */
export default function ExplorerPlot({
  series,
  metric,
}: {
  series: { label: string; value: number }[];
  metric: ExplorerMetric;
}) {
  const locale = useLocale();
  const money = (MONEY_METRICS as readonly string[]).includes(metric);
  const format = (v: number) =>
    money ? formatMoney(v, locale) : formatNumber(v, locale);
  const tick = (v: number) =>
    money ? formatMoneyShort(v, locale) : formatNumber(v, locale);
  const short = (s: string) =>
    s.length > LABEL_MAX ? `${s.slice(0, LABEL_MAX - 1)}…` : s;
  return (
    <div className="mt-4 h-64 w-full">
      <ResponsiveContainer>
        <BarChart data={series} margin={{ top: 10, right: 10, left: 0, bottom: 0 }}>
          {/* Los colores del tema, como los demás gráficos: se leen en claro y en oscuro. */}
          <CartesianGrid strokeDasharray="3 3" stroke={CHART_GRID_STROKE} />
          <XAxis
            dataKey="label"
            stroke={CHART_AXIS_STROKE}
            tickFormatter={short}
            tick={{ fontSize: TICK_FONT }}
            interval="preserveStartEnd"
          />
          <YAxis
            stroke={CHART_AXIS_STROKE}
            tickFormatter={tick}
            tick={{ fontSize: TICK_FONT }}
            width={money ? 72 : 40}
          />
          <Tooltip
            formatter={(value) => format(Number(value))}
            contentStyle={CHART_TOOLTIP_STYLE}
          />
          <Bar dataKey="value" fill={GOLD} radius={[6, 6, 0, 0]} />
        </BarChart>
      </ResponsiveContainer>
    </div>
  );
}
