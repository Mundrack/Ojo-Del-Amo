/**
 * D90 (F-326): el motivo de lo que baja el stock, que el editor de la cantidad
 * de Inventario repite para avisar en su campo antes de llamar (el espejo de
 * B12). La base lo vuelve a validar y manda: `adjust_stock` v2 (migración
 * 20261030040000).
 */

/** El motivo va de 3 a 300 caracteres, como en `adjust_stock`. */
export const STOCK_REASON_MIN = 3;
export const STOCK_REASON_MAX = 300;

/**
 * ¿Falta el motivo? Lo lleva toda merma y todo ajuste que baja la cantidad
 * (cuenta como costo de ventas); subirla o dejarla igual, no.
 */
export function stockReasonMissing(
  kind: "ajuste" | "merma",
  value: number,
  current: number,
  reason: string
): boolean {
  const lowers = kind === "merma" || value < current;
  return lowers && reason.trim().length < STOCK_REASON_MIN;
}
