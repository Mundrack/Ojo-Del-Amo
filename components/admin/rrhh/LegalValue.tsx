import { useLocale, useTranslations } from "next-intl";
import { formatDateKey, formatNumber } from "@/lib/utils";

const DATE_KEY = /^\d{4}-\d{2}-\d{2}$/;
/** Las columnas conocidas de las tablas legales (las demás, con su clave). */
const KNOWN_COLUMNS = new Set([
  "from",
  "to",
  "rate",
  "base_tax",
  "baskets",
  "dependents",
  "from_pct",
  "share_pct",
]);

/** Un valor suelto: número o fecha con el formato del idioma; lo demás, tal cual. */
function scalar(value: unknown, locale: string): string {
  if (value === null || value === undefined) return "—";
  if (typeof value === "number") return formatNumber(value, locale);
  if (typeof value === "string" && DATE_KEY.test(value))
    return formatDateKey(value, locale);
  return String(value);
}

/**
 * El valor de un parámetro legal para leerlo antes de confirmarlo (G07):
 * un número o una fecha con el formato del idioma; una lista de fechas (los
 * feriados), en una línea; una tabla (la del IR, los topes), plegada y con
 * sus columnas. Nunca el JSON crudo.
 */
export default function LegalValue({ value }: { value: unknown }) {
  const t = useTranslations("admin.hr.payroll");
  const locale = useLocale();
  if (!Array.isArray(value)) return <>{scalar(value, locale)}</>;
  if (value.every((v) => typeof v !== "object" || v === null)) {
    return <>{value.map((v) => scalar(v, locale)).join(", ")}</>;
  }
  const rows = value as Record<string, unknown>[];
  const columns = [...new Set(rows.flatMap((r) => Object.keys(r)))];
  return (
    <details className="inline-block align-top">
      <summary className="cursor-pointer text-ojo-gold">
        {t("notice_rows", { n: rows.length })}
      </summary>
      <table className="mt-1 text-xs tabular-nums">
        <thead>
          <tr>
            {columns.map((c) => (
              <th
                key={c}
                scope="col"
                className="pr-3 text-left font-normal text-ojo-cream/70"
              >
                {KNOWN_COLUMNS.has(c) ? t(`legal_columns.${c}`) : c}
              </th>
            ))}
          </tr>
        </thead>
        <tbody>
          {rows.map((r, i) => (
            <tr key={i}>
              {columns.map((c) => (
                <td key={c} className="pr-3">
                  {scalar(r[c], locale)}
                </td>
              ))}
            </tr>
          ))}
        </tbody>
      </table>
    </details>
  );
}
