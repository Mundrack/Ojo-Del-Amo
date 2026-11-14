import { getLocale, getTranslations } from "next-intl/server";
import type { CoverageRow } from "@/lib/competition-pure";
import { formatNumber, formatQuantity } from "@/lib/utils";

/** Decimales de los días de cobertura (las cantidades van como el stock). */
const DAYS_DIGITS = 1;

/**
 * Cobertura de inventario y compra sugerida (H21): todo lo calcula la base
 * con lo que cada pedido descontó de verdad. El porqué en palabras llega con
 * el lote semanal (H22); aquí solo los números.
 */
export default async function CoverageTable({ rows }: { rows: CoverageRow[] }) {
  const [t, locale] = await Promise.all([getTranslations("admin.coverage"), getLocale()]);
  // B7.6: los números con el formato del idioma del panel.
  const qty = (n: number) => formatQuantity(n, locale);
  const days = (n: number) => formatNumber(n, locale, DAYS_DIGITS);
  if (rows.length === 0) {
    return (
      <p className="card-elevated rounded-3xl p-6 text-sm text-ojo-cream/70">
        {t("empty")}
      </p>
    );
  }
  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 overflow-x-auto"
      data-testid="coverage-table"
    >
      <table className="w-full text-sm">
        <thead>
          <tr className="text-left text-[10px] tracking-widest uppercase text-ojo-muted">
            <th className="py-2 pr-3">{t("item")}</th>
            <th className="py-2 pr-3 text-right">{t("stock")}</th>
            <th className="py-2 pr-3 text-right">{t("daily")}</th>
            <th className="py-2 pr-3 text-right">{t("coverage")}</th>
            <th className="py-2 pr-3 text-right">{t("suggested")}</th>
            <th className="py-2 pr-3">{t("trend")}</th>
            <th className="py-2">{t("dishes")}</th>
          </tr>
        </thead>
        <tbody className="divide-y divide-ojo-line/50">
          {rows.map((r) => (
            <tr key={r.inventory_item_id} className="text-ojo-cream/85">
              <td className="py-2 pr-3">
                {r.name}
                <span className="block text-[11px] text-ojo-muted">
                  {t(`confidence.${r.forecast_confidence}`)}
                </span>
              </td>
              <td className="py-2 pr-3 text-right whitespace-nowrap">
                {formatQuantity(Number(r.stock_now), locale, r.unit)}
              </td>
              <td className="py-2 pr-3 text-right">{qty(Number(r.daily_demand))}</td>
              <td className="py-2 pr-3 text-right">
                {r.coverage_days == null
                  ? "—"
                  : t("days", { days: days(Number(r.coverage_days)) })}
              </td>
              <td
                className={
                  Number(r.suggested_qty) > 0
                    ? "py-2 pr-3 text-right text-ojo-warn font-medium whitespace-nowrap"
                    : "py-2 pr-3 text-right text-ojo-cream/65"
                }
              >
                {formatQuantity(Number(r.suggested_qty), locale, r.unit)}
              </td>
              <td className="py-2 pr-3">{t(`trends.${r.trend}`)}</td>
              <td className="py-2 text-xs text-ojo-cream/70">
                {r.dishes.join(", ") || "—"}
              </td>
            </tr>
          ))}
        </tbody>
      </table>
    </section>
  );
}
