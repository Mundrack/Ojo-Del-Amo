import { getTranslations } from "next-intl/server";
import TableScroll from "@/components/admin/TableScroll";
import HeatLegend from "@/components/admin/charts/HeatLegend";
import {
  heatAlpha,
  heatFill,
  hourText,
  type HeatGridCell,
  type HeatGridModel,
} from "@/lib/heat-grid-pure";
import { cn } from "@/lib/utils";

/** Las últimas columnas abren su valor hacia la izquierda, para no salirse de la caja. */
const EDGE_COLUMNS = 3;
const HOUR_DIGITS = 2;
const BOX = "block h-6 rounded-sm border border-ojo-line/40";

/**
 * Mapa de calor día × hora (D49), compartido por Finanzas → Cuándo vendo y
 * Marketing → Días y horas: una tabla (días en filas con `th scope="row"`,
 * horas en columnas), la leyenda de menos a más y, en cada celda con valor,
 * el valor a la vista al enfocarla o pasar el ratón; el lector de pantalla
 * lee la celda completa. Se desliza de lado en el celular (`TableScroll`).
 * Se pinta en el servidor; el modelo lo arma `buildHeatGrid`.
 */
export default async function HeatGrid({
  grid,
  caption,
}: {
  grid: HeatGridModel;
  /** El nombre de la tabla (el título del mapa). */
  caption: string;
}) {
  const t = await getTranslations("admin.heat_grid");
  const edge = grid.hours.length - EDGE_COLUMNS;
  return (
    <div className="mt-4">
      <TableScroll label={caption}>
        <table
          className="w-full border-separate border-spacing-px text-[10px] text-ojo-muted"
          data-testid="heat-grid"
        >
          <caption className="sr-only">{caption}</caption>
          <thead>
            <tr>
              <th scope="col" className="w-20 min-w-20">
                <span className="sr-only">{t("corner")}</span>
              </th>
              {grid.hours.map((h) => (
                <th
                  key={h}
                  scope="col"
                  className="min-w-[1.4rem] text-center font-normal"
                >
                  {String(h).padStart(HOUR_DIGITS, "0")}
                </th>
              ))}
            </tr>
          </thead>
          <tbody>
            {grid.rows.map((row, r) => (
              <tr key={row.weekday}>
                <th
                  scope="row"
                  className="whitespace-nowrap pr-2 text-right font-normal capitalize text-ojo-cream/80"
                >
                  {row.label}
                </th>
                {row.cells.map((cell, i) => (
                  <HeatCell
                    key={cell.hour}
                    cell={cell}
                    label={t("cell", {
                      weekday: row.label,
                      hour: hourText(cell.hour),
                      value: cell.description || t("none"),
                    })}
                    below={r === 0}
                    end={i >= edge}
                  />
                ))}
              </tr>
            ))}
          </tbody>
        </table>
      </TableScroll>
      <HeatLegend />
    </div>
  );
}

/**
 * Una celda: sin valor, un cuadro vacío; con valor, el color y un foco de
 * teclado que deja ver el valor (en la primera fila, abajo; en las últimas
 * columnas, hacia la izquierda, para no salirse de la caja).
 */
function HeatCell({
  cell,
  label,
  below,
  end,
}: {
  cell: HeatGridCell;
  label: string;
  below: boolean;
  end: boolean;
}) {
  const key = `${cell.weekday}-${cell.hour}`;
  if (cell.value <= 0)
    return (
      <td className="p-0" data-cell={key}>
        <span aria-hidden className={BOX} />
        <span className="sr-only">{label}</span>
      </td>
    );
  return (
    <td className="p-0" data-cell={key}>
      <span
        tabIndex={0}
        className={cn(
          "group relative focus:outline-none focus-visible:ring-2 focus-visible:ring-ojo-gold",
          BOX
        )}
        style={heatFill(heatAlpha(cell.intensity))}
      >
        <span className="sr-only">{label}</span>
        <span
          aria-hidden
          data-heat-value=""
          className={cn(
            "pointer-events-none absolute z-10 hidden whitespace-nowrap rounded-md border border-ojo-line bg-ojo-charcoal px-2 py-1 text-ojo-cream shadow group-hover:block group-focus:block",
            below ? "top-full mt-1" : "bottom-full mb-1",
            end ? "right-0" : "left-1/2 -translate-x-1/2"
          )}
        >
          {cell.text}
        </span>
      </span>
    </td>
  );
}
