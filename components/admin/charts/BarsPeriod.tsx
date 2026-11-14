"use client";

import {
  BarChart,
  Bar,
  XAxis,
  YAxis,
  Tooltip,
  ResponsiveContainer,
  CartesianGrid,
  Legend,
} from "recharts";
import { useLocale, useTranslations } from "next-intl";
import {
  formatMoney,
  formatMoneyShort,
  formatMonthKey,
  formatShortDate,
} from "@/lib/utils";
import type { DayPoint } from "@/lib/finance";
import { BRAND_COLORS } from "@/lib/brand";
import {
  CHART_AXIS_STROKE,
  CHART_GRID_STROKE,
  CHART_LEGEND_STYLE,
  CHART_TOOLTIP_STYLE,
} from "./chart-theme";

type Mode = "day" | "week" | "month";

/** «Sem 12/8»: la semana por su primer día, en el idioma del panel. */
type WeekLabel = (day: number, month: number) => string;

/**
 * Formateo del label del eje X según el modo y el idioma del panel.
 * Se hace acá (en el cliente) para no romper la serialización Server → Client.
 */
function formatLabel(d: string, mode: Mode, locale: string, week: WeekLabel): string {
  if (!d) return "";
  try {
    if (mode === "month") {
      return formatMonthKey(d, locale);
    }
    if (mode === "week") {
      const dt = new Date(d + "T12:00:00-05:00");
      if (Number.isNaN(dt.getTime())) return d;
      return week(dt.getUTCDate(), dt.getUTCMonth() + 1);
    }
    return formatShortDate(d, locale);
  } catch {
    return d;
  }
}

/** Los nombres de las tres series en la leyenda y el detalle (ya traducidos). */
interface BarsPeriodLabels {
  revenue?: string;
  expenses?: string;
  net?: string;
}

export default function BarsPeriod({
  data,
  mode = "day",
  labels,
}: {
  data: DayPoint[];
  /** Etiqueta del eje X: día (por defecto), semana (Sem 12/8) o mes (Ago 25). */
  mode?: Mode;
  /**
   * Lote 4 (p3): otros nombres para las series (el Flujo de caja dice
   * «Entradas» y «Salidas», no «Ingresos» y «Gastos»); por omisión, los de
   * `admin.finance.chart`.
   */
  labels?: BarsPeriodLabels;
}) {
  const t = useTranslations("admin.finance.chart");
  const locale = useLocale();
  const week: WeekLabel = (day, month) => t("week", { day, month });
  return (
    <div className="w-full h-72 md:h-96">
      <ResponsiveContainer>
        <BarChart data={data} margin={{ top: 10, right: 10, left: 0, bottom: 0 }}>
          <CartesianGrid
            stroke={CHART_GRID_STROKE}
            strokeDasharray="3 3"
            vertical={false}
          />
          <XAxis
            dataKey="date"
            stroke={CHART_AXIS_STROKE}
            tickFormatter={(d) => formatLabel(String(d), mode, locale, week)}
            tick={{ fontSize: 11 }}
          />
          <YAxis
            stroke={CHART_AXIS_STROKE}
            tick={{ fontSize: 11 }}
            tickFormatter={(v) => formatMoneyShort(Number(v), locale)}
          />
          <Tooltip
            contentStyle={CHART_TOOLTIP_STYLE}
            labelFormatter={(l) => formatLabel(String(l), mode, locale, week)}
            formatter={(v) => formatMoney(Number(v), locale)}
          />
          <Legend wrapperStyle={CHART_LEGEND_STYLE} iconType="circle" />
          <Bar
            dataKey="revenue"
            name={labels?.revenue ?? t("revenue")}
            fill={BRAND_COLORS.gold}
            radius={[8, 8, 0, 0]}
          />
          <Bar
            dataKey="expenses"
            name={labels?.expenses ?? t("expenses")}
            fill={BRAND_COLORS.expense}
            radius={[8, 8, 0, 0]}
          />
          <Bar
            dataKey="net"
            name={labels?.net ?? t("net")}
            fill={BRAND_COLORS.positive}
            radius={[8, 8, 0, 0]}
          />
        </BarChart>
      </ResponsiveContainer>
    </div>
  );
}
