/**
 * Clases compartidas de Gerencia → Sucursales (G02b): botones táctiles de
 * 44 px (`min-h-11`, regla de docs/00) para las ventanas y el tablero. Los
 * campos de texto usan `FIELD` de `components/admin/accounting/ui`. Solo
 * tokens del tema (regla F1): nunca colores fijos ni `text-white`.
 */
const PILL =
  "inline-flex items-center justify-center gap-2 min-h-11 rounded-full px-4 text-xs disabled:opacity-50";
/** Botón secundario: borde fino que se dora al pasar. */
export const BUTTON = `${PILL} border border-ojo-line text-ojo-cream/80 hover:border-ojo-gold hover:text-ojo-gold`;
/** Botón dorado en línea: la acción principal dentro de una tarjeta. */
export const GOLD = `${PILL} border border-ojo-gold/50 text-ojo-gold hover:bg-ojo-gold/10`;
/** Botón de peligro: borra o no se deshace. */
export const DANGER = `${PILL} border border-ojo-danger/60 text-ojo-danger hover:bg-ojo-danger/10`;
/** Botón primario de una ventana (guardar). */
export const PRIMARY =
  "inline-flex items-center justify-center gap-2 min-h-11 rounded-full bg-ojo-gold px-5 text-sm font-medium text-ojo-black hover:bg-ojo-gold-soft disabled:opacity-50";
/** Botón solo con icono, cuadrado de 44 px; lleva `aria-label`. */
export const ICON_BUTTON =
  "grid place-items-center min-h-11 min-w-11 shrink-0 rounded-full text-ojo-cream/70 hover:text-ojo-gold hover:bg-ojo-gold/10 disabled:opacity-40";
