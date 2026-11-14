/**
 * Un valor de un parámetro legal para leerlo en la consola de la plataforma
 * (G07), en el idioma del panel (D109). Vivía en `legal-params-pure.ts` con
 * «es-EC» fijo y las palabras «filas» y «fechas» escritas en el código.
 */
import { formatPercent, formatQuantity } from "@/lib/format";
import type { LegalValueKind } from "@/lib/legal-params-pure";

/** Decimales con los que se lee un parámetro legal («1,803», «9,45 %»). */
const LEGAL_DECIMALS = 4;

/**
 * Cómo se nombra el tamaño de una tabla o de una lista de fechas: lo pone la
 * pantalla con sus claves (`admin.platform.value_rows` y `value_dates`).
 */
type LegalCountLabel = (kind: "table" | "dates", n: number) => string;

/**
 * Un valor para leerlo en la tabla, en el idioma del panel (D109): números con
 * su unidad («15 días», «12.208 USD/año»), porcentajes con `formatPercent`
 * («9,45 %») y el resto resumido. La unidad es la que guarda la base.
 */
export function formatLegalValue(
  kind: LegalValueKind,
  value: unknown,
  unit: string | null,
  locale: string,
  count: LegalCountLabel
): string {
  if (kind === "table" || kind === "dates") {
    return Array.isArray(value) ? count(kind, value.length) : "—";
  }
  if (typeof value === "number") {
    return kind === "percent"
      ? formatPercent(value, locale, LEGAL_DECIMALS, 0)
      : formatQuantity(value, locale, unit, { maxDigits: LEGAL_DECIMALS });
  }
  return JSON.stringify(value);
}
