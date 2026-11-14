"use client";

import {
  AreaChart,
  Area,
  XAxis,
  YAxis,
  Tooltip,
  ResponsiveContainer,
  CartesianGrid,
  Legend,
} from "recharts";
import { useLocale, useTranslations } from "next-intl";
import { formatMoney, formatMoneyShort, formatShortDate } from "@/lib/utils";
import type { DayPoint } from "@/lib/finance";
import { BRAND_COLORS } from "@/lib/brand";
import {
  CHART_AXIS_STROKE,
  CHART_GRID_STROKE,
  CHART_LEGEND_STYLE,
  CHART_TOOLTIP_STYLE,
} from "./chart-theme";

export default function AreaRevExp({ data }: { data: DayPoint[] }) {
  const t = useTranslations("admin.finance.chart");
  const locale = useLocale();
  return (
    <div className="w-full h-72 md:h-96">
      <ResponsiveContainer>
        <AreaChart data={data} margin={{ top: 10, right: 10, left: 0, bottom: 0 }}>
          <defs>
            <linearGradient id="rev" x1="0" y1="0" x2="0" y2="1">
              <stop offset="0%" stopColor={BRAND_COLORS.gold} stopOpacity={0.7} />
              <stop offset="100%" stopColor={BRAND_COLORS.gold} stopOpacity={0} />
            </linearGradient>
            <linearGradient id="exp" x1="0" y1="0" x2="0" y2="1">
              <stop offset="0%" stopColor={BRAND_COLORS.expense} stopOpacity={0.6} />
              <stop offset="100%" stopColor={BRAND_COLORS.expense} stopOpacity={0} />
            </linearGradient>
          </defs>
          <CartesianGrid
            stroke={CHART_GRID_STROKE}
            strokeDasharray="3 3"
            vertical={false}
          />
          <XAxis
            dataKey="date"
            stroke={CHART_AXIS_STROKE}
            tickFormatter={(d) => formatShortDate(d, locale)}
            tick={{ fontSize: 11 }}
          />
          <YAxis
            stroke={CHART_AXIS_STROKE}
            tick={{ fontSize: 11 }}
            tickFormatter={(v) => formatMoneyShort(Number(v), locale)}
          />
          <Tooltip
            contentStyle={CHART_TOOLTIP_STYLE}
            labelFormatter={(l) => formatShortDate(l as string, locale)}
            formatter={(v) => formatMoney(Number(v), locale)}
          />
          <Legend wrapperStyle={CHART_LEGEND_STYLE} iconType="circle" />
          <Area
            type="monotone"
            dataKey="revenue"
            name={t("revenue")}
            stroke={BRAND_COLORS.gold}
            fill="url(#rev)"
            strokeWidth={2}
          />
          <Area
            type="monotone"
            dataKey="expenses"
            name={t("expenses")}
            stroke={BRAND_COLORS.expense}
            fill="url(#exp)"
            strokeWidth={2}
          />
        </AreaChart>
      </ResponsiveContainer>
    </div>
  );
}
