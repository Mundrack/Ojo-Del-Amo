/**
 * Duraciones compartidas (C3 de docs/00: sin números mágicos ni copias; D107).
 * Un día en milisegundos, para medir la distancia entre dos instantes o sumar
 * días a uno. Es una duración, no un día del calendario de Quito: esos los
 * arman los formateadores de `format-dates.ts`. `lib/ai/weekly.ts` tiene su
 * propia copia porque se espeja en las Edge Functions (Deno).
 */
export const DAY_MS = 86_400_000;
