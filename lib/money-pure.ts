/**
 * Los montos que viajan a la base (dólares con centavos). Sin React ni
 * Supabase. Desde F-257 (D74) la usan el cobro de la tarjeta, el de «Nueva
 * orden» y la cotización del servicio, para mandar y comparar lo mismo que
 * redondea la base (`round(…, 2)`).
 */

/** Centavos por dólar: los montos van con dos decimales. */
const MONEY_DECIMALS = 2;
const CENTS = 10 ** MONEY_DECIMALS;

/** Un monto redondeado a centavos (quita el ruido de los decimales binarios). */
export function roundMoney(amount: number): number {
  return Math.round(amount * CENTS) / CENTS;
}

/**
 * Un monto en texto con sus dos decimales («23.00»), como lo manda el panel:
 * la base lo valida antes de castear (`try_numeric`) y compara con dos
 * decimales.
 */
export function moneyText(amount: number): string {
  return roundMoney(amount).toFixed(MONEY_DECIMALS);
}
