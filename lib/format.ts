/**
 * Cómo se escriben las cifras y las fechas en la pantalla (D109): un solo
 * juego de formateadores para el panel y la web, con la etiqueta del idioma
 * (`i18n/config.ts`) y la hora de Ecuador. Aquí, las cifras y el dinero; las
 * fechas, en `lib/format-dates.ts`. `lib/utils.ts` los reexporta, así que las
 * pantallas los siguen pidiendo a `@/lib/utils`. Puro: lo usan el servidor, el
 * navegador y las pruebas.
 */
import { localeTag } from "@/i18n/config";

/** Zona horaria oficial del restaurante: Ecuador continental (UTC-5). */
export const EC_TZ = "America/Guayaquil";

/**
 * Locale de `Intl` por idioma de la interfaz (docs/20): la etiqueta BCP 47
 * de `i18n/config.ts`. Cambia cómo se escriben números y fechas; la moneda
 * (USD) y la zona horaria no cambian.
 *
 * Todos los formateadores de este módulo piden el idioma (D109): el panel
 * también se sirve en inglés, y uno que lo olvidaba salía en español.
 */
function intlLocale(locale: string) {
  return localeTag(locale);
}

/**
 * Espacio que no se corta entre la cifra y lo que la acompaña («350 g»,
 * «94,0 %»): la cifra no queda al final de una línea y su unidad en la
 * siguiente.
 */
const NBSP = "\u00a0";

/** Decimales por omisión de un número suelto (días, horas, minutos). */
const MAX_NUMBER_DECIMALS = 2;

/** Decimales de una cantidad de stock: los insumos se cuentan hasta el gramo. */
const MAX_STOCK_DECIMALS = 3;

/** Decimales por omisión de un porcentaje («94,0 %»). */
const PERCENT_DECIMALS = 1;

/** Un porcentaje llega en puntos (94 = 94 %) e `Intl` lo quiere en fracción. */
const PERCENT_BASE = 100;

/** Centavos de un monto. */
const MONEY_DECIMALS = 2;

/** Lo que no es un número finito se muestra como cero. */
function finite(value: number | null | undefined): number {
  return typeof value === "number" && Number.isFinite(value) ? value : 0;
}

function isSpanish(locale: string) {
  return intlLocale(locale).startsWith("es");
}

/**
 * Un número suelto (días, horas, minutos, veces) con el formato del idioma:
 * «22,5» en español, «22.5» en inglés. `maxDigits` y `minDigits` acotan los
 * decimales (por omisión, hasta dos y sin ceros de relleno).
 */
export function formatNumber(
  value: number | null | undefined,
  locale: string,
  maxDigits = MAX_NUMBER_DECIMALS,
  minDigits = 0
) {
  return new Intl.NumberFormat(intlLocale(locale), {
    minimumFractionDigits: minDigits,
    maximumFractionDigits: maxDigits,
  }).format(finite(value));
}

/**
 * Los límites de un campo como números del idioma, para la ayuda «De {min}
 * a {max}»: «De 0 a 1,5» y no «De 0 a 1.5» (un número suelto en una frase
 * ICU sale con punto, sin formato del idioma).
 */
export function formatBounds(bounds: { min: number; max: number }, locale: string) {
  return { min: formatNumber(bounds.min, locale), max: formatNumber(bounds.max, locale) };
}

/**
 * Una cantidad con su unidad: «0,381 kg», «350 g», «43,8 min»; con
 * `signed`, el signo también en las entradas («+0,03 litro»). Hasta tres
 * decimales, como el stock (`maxDigits` cambia el tope); con `digits`, justo
 * esos («3,2 km»). La unidad (la del insumo o un símbolo) va tal cual,
 * separada por un espacio que no se corta.
 */
export function formatQuantity(
  value: number | null | undefined,
  locale: string,
  unit?: string | null,
  {
    signed = false,
    digits,
    maxDigits = MAX_STOCK_DECIMALS,
  }: { signed?: boolean; digits?: number; maxDigits?: number } = {}
) {
  const text = new Intl.NumberFormat(intlLocale(locale), {
    minimumFractionDigits: digits ?? 0,
    maximumFractionDigits: digits ?? maxDigits,
    signDisplay: signed ? "exceptZero" : "auto",
  }).format(finite(value));
  return unit ? `${text}${NBSP}${unit}` : text;
}

/**
 * Un porcentaje que llega en puntos: 94 → «94,0 %» (en inglés, «94.0%»).
 * En español el signo va separado de la cifra, como pide la Ortografía de la
 * RAE (D109); CLDR lo pega en es-EC. Por omisión lleva un decimal fijo;
 * `maxDigits` y `minDigits` lo cambian (una tarifa: «15 %», «33,33 %»).
 */
export function formatPercent(
  value: number | null | undefined,
  locale: string,
  maxDigits = PERCENT_DECIMALS,
  minDigits = maxDigits
) {
  const text = new Intl.NumberFormat(intlLocale(locale), {
    style: "percent",
    minimumFractionDigits: minDigits,
    maximumFractionDigits: maxDigits,
  }).format(finite(value) / PERCENT_BASE);
  return isSpanish(locale) ? text.replace(/\s*%/u, `${NBSP}%`) : text;
}

/**
 * Dólares con el formato del idioma y el signo delante del símbolo
 * («-$15,00»), como el resto del español y el inglés (D109): CLDR de es-EC
 * lo pone detrás («$-15,00»). Un monto que al redondear da cero no lleva
 * signo.
 */
function money(
  value: number | null | undefined,
  locale: string,
  minDigits: number,
  maxDigits: number
) {
  const fmt = new Intl.NumberFormat(intlLocale(locale), {
    style: "currency",
    currency: "USD",
    minimumFractionDigits: minDigits,
    maximumFractionDigits: maxDigits,
  });
  const n = finite(value);
  const text = fmt.format(Math.abs(n));
  return n < 0 && text !== fmt.format(0) ? `-${text}` : text;
}

/**
 * Monto en dólares con el formato del idioma: «$1.234,50», «-$15,00». Con
 * `maxDigits`, hasta esos decimales (un gasto de milésimas: «$0,0034»).
 */
export function formatMoney(
  value: number | null | undefined,
  locale: string,
  maxDigits = MONEY_DECIMALS
) {
  return money(value, locale, MONEY_DECIMALS, maxDigits);
}

/** Monto sin centavos, para el eje de un gráfico: «$3.000», «-$1.500». */
export function formatMoneyShort(value: number | null | undefined, locale: string) {
  return money(value, locale, 0, 0);
}

/**
 * El formateador de fechas del idioma, en hora de Ecuador: el único
 * `Intl.DateTimeFormat` que se muestra. Lo usan los formateadores de fechas de
 * `lib/format-dates.ts`; las pantallas piden esos, con su nombre.
 */
export function dateFormat(locale: string, options: Intl.DateTimeFormatOptions) {
  return new Intl.DateTimeFormat(intlLocale(locale), { ...options, timeZone: EC_TZ });
}
