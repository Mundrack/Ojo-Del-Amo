"use client";

import dynamic from "next/dynamic";
import { useTranslations } from "next-intl";
import type { ExplorerMetric } from "@/lib/explorer-pure";

const placeholder = () => <div className="mt-4 h-64" aria-hidden />;

// Recharts mide el contenedor en el navegador y pesa unos 130 kB (gzip): las
// barras se descargan después del primer pintado (H33) y hasta entonces queda
// el hueco del mismo alto.
const ExplorerPlot = dynamic(() => import("./ExplorerPlot"), {
  ssr: false,
  loading: placeholder,
});

/**
 * Gráfico del explorador (H12): barras de la primera métrica por fila. La
 * serie ya viene calculada en el servidor (`chartSeries`); aquí solo se pinta
 * y se formatea el dinero.
 */
export default function ExplorerChart({
  series,
  metric,
}: {
  series: { label: string; value: number }[];
  metric: ExplorerMetric;
}) {
  const te = useTranslations("admin.marketing.explorer");
  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6"
      data-testid="explorer-chart"
    >
      <h2 className="font-display text-xl text-ojo-cream">
        {te("chart_title", { metric: te(`metric.${metric}`) })}
      </h2>
      <p className="mt-1 text-xs text-ojo-muted">
        {te("chart_hint", { rows: series.length })}
      </p>
      {series.length === 0 ? (
        placeholder()
      ) : (
        <ExplorerPlot series={series} metric={metric} />
      )}
    </section>
  );
}
