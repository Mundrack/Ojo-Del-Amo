/**
 * Los colores de la cuadrícula, los ejes, el cuadro flotante y la leyenda de
 * los gráficos del panel (Recharts), en un solo lugar. Son variables del
 * tema (`app/globals.css`), no colores fijos: así se leen en claro y en
 * oscuro. `--ojo-muted` tiene contraste de texto ≥ 4,5:1 sobre las dos
 * superficies de los dos temas (`tests/unit/theme-contrast.test.ts`). Con
 * `stroke` en el eje, Recharts pinta también sus marcas de ese color.
 *
 * Revisión visual del 3-nov (Marketing → Explorador): el gráfico tenía las
 * marcas en crema al 60 %, pensadas para el tema oscuro, y en el tema claro
 * no se leía ningún valor.
 */

/** Las líneas de la cuadrícula. */
export const CHART_GRID_STROKE = "var(--ojo-line)";

/** Los ejes y sus marcas (valores y fechas). */
export const CHART_AXIS_STROKE = "var(--ojo-muted)";

/** Radio de las esquinas del cuadro flotante, el de las tarjetas chicas. */
const TOOLTIP_RADIUS = 12;

/** El cuadro que aparece al pasar sobre una barra o un punto. */
export const CHART_TOOLTIP_STYLE = {
  background: "var(--ojo-charcoal)",
  border: "1px solid var(--ojo-line)",
  borderRadius: TOOLTIP_RADIUS,
  color: "var(--ojo-cream)",
} as const;

/** Tamaño de letra de la leyenda. */
const LEGEND_FONT = 12;

/** La leyenda bajo el gráfico. */
export const CHART_LEGEND_STYLE = {
  fontSize: LEGEND_FONT,
  color: "var(--ojo-cream)",
} as const;
