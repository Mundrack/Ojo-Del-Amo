import { getTranslations } from "next-intl/server";
import { heatFill, legendAlphas } from "@/lib/heat-grid-pure";

const SWATCH = "inline-block h-3 w-4 rounded-sm border border-ojo-line/40";

/**
 * La leyenda de un mapa de calor (D49): «sin ventas» y de menos a más, con
 * la misma regla de opacidad que los cuadros (`legendAlphas`). La comparten
 * la cuadrícula día × hora y el calendario del mes. Se pinta en el servidor.
 */
export default async function HeatLegend() {
  const t = await getTranslations("admin.heat_grid");
  return (
    <p
      className="mt-3 flex flex-wrap items-center gap-1.5 text-[10px] text-ojo-muted"
      data-testid="heat-legend"
    >
      <span className={SWATCH} aria-hidden />
      <span className="mr-3">{t("none")}</span>
      <span>{t("low")}</span>
      {legendAlphas().map((a) => (
        <span key={a} className={SWATCH} style={heatFill(a)} aria-hidden />
      ))}
      <span>{t("high")}</span>
    </p>
  );
}
