"use client";

import { PieChart, Pie, Cell, Tooltip, ResponsiveContainer, Legend } from "recharts";
import { useLocale, useTranslations } from "next-intl";
import { formatMoney, formatPercent } from "@/lib/utils";
import { sharePct } from "@/lib/finance-modal-pure";
import { BRAND_COLORS } from "@/lib/brand";
import { CHART_LEGEND_STYLE, CHART_TOOLTIP_STYLE } from "./chart-theme";

interface Slice {
  name: string;
  value: number;
  color: string;
}

/**
 * Donut de desglose de gastos: stock (compras) vs restaurante (renta,
 * servicios, sueldos) vs hogar (personales del dueño).
 */
export default function ExpenseDonut({
  stock,
  restaurante,
  hogar,
}: {
  stock: number;
  restaurante: number;
  hogar: number;
}) {
  const t = useTranslations("admin.finance.donut");
  const locale = useLocale();
  const data: Slice[] = [
    { name: t("stock"), value: stock, color: BRAND_COLORS.gold },
    { name: t("restaurant"), value: restaurante, color: BRAND_COLORS.expense },
    { name: t("household"), value: hogar, color: BRAND_COLORS.positive },
  ].filter((s) => s.value > 0);

  const total = data.reduce((s, d) => s + d.value, 0);

  if (total === 0) {
    return (
      <div className="w-full h-64 md:h-72 grid place-items-center text-sm text-ojo-cream/65">
        {t("empty")}
      </div>
    );
  }

  return (
    <div className="w-full h-64 md:h-72">
      <ResponsiveContainer>
        <PieChart>
          <Pie
            data={data}
            dataKey="value"
            nameKey="name"
            innerRadius="55%"
            outerRadius="80%"
            paddingAngle={2}
            stroke={BRAND_COLORS.surface}
          >
            {data.map((s) => (
              <Cell key={s.name} fill={s.color} />
            ))}
          </Pie>
          <Tooltip
            contentStyle={CHART_TOOLTIP_STYLE}
            formatter={(v, n) => {
              const num = Number(v ?? 0);
              return [
                `${formatMoney(num, locale)} · ${formatPercent(sharePct(num, total), locale)}`,
                String(n ?? ""),
              ];
            }}
          />
          <Legend wrapperStyle={CHART_LEGEND_STYLE} iconType="circle" />
        </PieChart>
      </ResponsiveContainer>
    </div>
  );
}
