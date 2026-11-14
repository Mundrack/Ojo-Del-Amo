/**
 * Clases compartidas de las pantallas de Contabilidad (G16a). Viven aquí,
 * sin «use client», para que las usen tanto las páginas del servidor como
 * los formularios.
 */
// `min-w-0`: una lista de cuentas con nombres largos no empuja su columna
// fuera de la pantalla del celular (B6.5: el plan de cuentas medía 429 px).
export const FIELD =
  "w-full min-w-0 h-10 px-3 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm focus:outline-none focus:border-ojo-gold";
export const LABEL = "block text-xs text-ojo-cream/70";
export const CARD = "card-elevated rounded-3xl p-5 md:p-6";
export const BUTTON =
  "h-9 px-4 rounded-full border text-xs disabled:opacity-50 border-ojo-gold/50 text-ojo-gold";
export const DANGER =
  "h-9 px-4 rounded-full border text-xs disabled:opacity-50 border-ojo-ember/60 text-ojo-ember";
export const PRIMARY =
  "h-10 rounded-full bg-ojo-gold px-5 text-sm font-medium text-ojo-black hover:bg-ojo-gold-soft disabled:opacity-50";
export const TH = "py-1 pr-2 font-normal text-left";
export const TD_NUM = "py-1 pr-2 text-right tabular-nums";
