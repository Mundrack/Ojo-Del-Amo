import { getTranslations } from "next-intl/server";
import type { HeatCell } from "@/lib/marketing-pure";
import { buildHeatGrid } from "@/lib/heat-grid-pure";
import HeatGrid from "@/components/admin/charts/HeatGrid";

/**
 * Mapa de calor día × hora (H11): las unidades vendidas por día de la
 * semana y hora, con la cuadrícula compartida de D49 (`HeatGrid`: tabla,
 * leyenda y el valor a la vista al enfocar). Se pinta en el servidor; las
 * cifras no cambian (las de `mkt_sales_heatmap`). Cuenta por la hora en que
 * se hizo el pedido (pregunta 47, D86), y lo dice.
 */
export default async function Heatmap({
  cells,
  days,
}: {
  cells: HeatCell[];
  days: number;
}) {
  const t = await getTranslations("admin.marketing");
  const grid = buildHeatGrid(cells, {
    hours: null,
    weekdayLabel: (d) => t(`weekdays.d${d}`),
    value: (c) => c.units,
    describe: (c) => t("heatmap.cell", { units: c.units, orders: c.orders }),
    text: (c) => String(c.units),
  });
  return (
    <section className="card-elevated rounded-3xl p-5 md:p-6" data-testid="heatmap">
      <h2 className="font-display text-xl text-ojo-cream">{t("heatmap.title")}</h2>
      <p className="mt-1 text-xs text-ojo-muted">
        {t("heatmap.hint")} {t("sample_days", { days })}
      </p>
      <p className="mt-1 text-xs text-ojo-muted" data-testid="heatmap-date-note">
        {t("heatmap.date_note")}
      </p>
      {cells.length === 0 ? (
        <p className="mt-4 text-sm text-ojo-cream/70">{t("heatmap.empty")}</p>
      ) : (
        <HeatGrid grid={grid} caption={t("heatmap.title")} />
      )}
    </section>
  );
}
