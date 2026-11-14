import { getLocale, getTranslations } from "next-intl/server";
import { EXPENSE_CATEGORIES } from "@/lib/expense-categories-pure";
import {
  depreciationPendingMonths,
  PNL_LINES,
  PNL_TOTALS,
  pnlCategoryTotal,
  pnlExpenseAmount,
  pnlExpenseGroups,
  type PnlMonth,
} from "@/lib/finance-pnl-pure";
import {
  cn,
  formatMoney,
  formatMonthKey,
  formatPercent,
  toEcuadorDateKey,
} from "@/lib/utils";

const CHANNELS = ["restaurante", "para_llevar", "domicilio", "reserva"] as const;
/** «YYYY-MM» de una fecha «YYYY-MM-DD». */
const MONTH_KEY_LENGTH = 7;
const TH = "py-1 pr-3 font-normal text-left whitespace-nowrap";
const TD = "py-1 pr-3 text-right tabular-nums whitespace-nowrap";

/**
 * El estado de resultados de gestión (H36): una columna por mes, las
 * ventas por canal, el IVA incluido, el costo de ventas de H34, el margen
 * bruto, los gastos prorrateados y el resultado operativo. Desde F-212, la
 * nómina, la depreciación y aparte los otros ingresos; desde F-214, el detalle
 * de los gastos por rubro. Lote 4 (p3): un mes terminado cuya depreciación no
 * se cerró en Activos lleva una marca y una nota (su depreciación sale en 0).
 * D119: la fila de un nombre suma todos los gastos con ese nombre en su rubro,
 * y el mes en curso dice que resta el mes entero de gastos y cuenta las
 * reservas de los días que faltan (el Resumen y la Proyección van hasta hoy).
 */
export default async function PnlTable({ months }: { months: PnlMonth[] }) {
  const [t, tc, locale] = await Promise.all([
    getTranslations("admin.finance.pnl"),
    getTranslations("admin.expenses.form.categories"),
    getLocale(),
  ]);
  if (months.length === 0) {
    return <p className="text-sm text-ojo-cream/70">{t("empty")}</p>;
  }
  const money = (n: number | null | undefined) =>
    n == null ? "—" : formatMoney(n, locale);
  // F-214: los gastos por rubro, en el orden de la lista; cada uno con sus nombres.
  const groups = pnlExpenseGroups(months, EXPENSE_CATEGORIES);
  const pending = depreciationPendingMonths(months);
  const currentMonth = toEcuadorDateKey(new Date()).slice(0, MONTH_KEY_LENGTH);
  const showsCurrent = months.some((m) => m.month === currentMonth);
  return (
    <div
      className="overflow-x-auto card-elevated rounded-3xl p-4"
      data-testid="pnl-table"
    >
      <table className="w-full text-xs">
        <thead className="text-ojo-cream/65">
          <tr>
            <th className={TH}>{t("line")}</th>
            {months.map((m) => (
              <th key={m.month} className={cn(TH, "text-right")}>
                {formatMonthKey(m.month, locale)}
              </th>
            ))}
          </tr>
        </thead>
        <tbody className="text-ojo-cream/85">
          <tr className="border-t border-ojo-line/40 text-ojo-cream/65">
            <td className="py-1 pr-3">{t("orders")}</td>
            {months.map((m) => (
              <td key={m.month} className={TD}>
                {m.orders}
              </td>
            ))}
          </tr>
          {CHANNELS.map((c) => (
            <tr key={c} className="border-t border-ojo-line/40">
              <td className="py-1 pr-3 pl-3 text-ojo-cream/70">{t(`channels.${c}`)}</td>
              {months.map((m) => (
                <td key={m.month} className={TD}>
                  {money(m.by_channel[c] ?? 0)}
                </td>
              ))}
            </tr>
          ))}
          {PNL_LINES.map((line) => (
            <tr
              key={line}
              className={cn(
                "border-t border-ojo-line/40",
                PNL_TOTALS.includes(line) && "font-medium text-ojo-cream"
              )}
              data-line={line}
            >
              <td className="py-1 pr-3">{t(`lines.${line}`)}</td>
              {months.map((m) => (
                <td key={m.month} className={TD}>
                  {money(m[line])}
                  {line === "depreciation" && m.depreciation_pending && (
                    <span className="ml-1 text-ojo-warn" aria-hidden>
                      *
                    </span>
                  )}
                  {line === "gross_margin" && m.gross_margin_pct != null && (
                    <span className="ml-1 text-ojo-cream/65">
                      ({formatPercent(m.gross_margin_pct, locale)})
                    </span>
                  )}
                </td>
              ))}
            </tr>
          ))}
          {groups.length > 0 && (
            <tr className="border-t border-ojo-line/40 text-ojo-cream/65">
              <td className="py-2 pr-3" colSpan={months.length + 1}>
                {t("expenses_detail")}
              </td>
            </tr>
          )}
          {groups.map((g) => [
            <tr key={g.category} className="border-t border-ojo-line/40 text-ojo-cream">
              <td className="py-1 pr-3 pl-3">{tc(g.category)}</td>
              {months.map((m) => (
                <td key={m.month} className={TD}>
                  {money(pnlCategoryTotal(m, g.category))}
                </td>
              ))}
            </tr>,
            ...g.names.map((name) => (
              <tr key={`${g.category}-${name}`} className="border-t border-ojo-line/20">
                <td className="py-1 pr-3 pl-6 text-ojo-cream/70">{name}</td>
                {months.map((m) => (
                  <td key={m.month} className={TD}>
                    {money(pnlExpenseAmount(m, g.category, name))}
                  </td>
                ))}
              </tr>
            )),
          ])}
        </tbody>
      </table>
      {showsCurrent && (
        <p className="mt-3 text-xs text-ojo-cream/65" data-testid="pnl-current-month">
          {t("current_month_note", {
            month: formatMonthKey(currentMonth, locale, "long"),
          })}
        </p>
      )}
      {pending.length > 0 && (
        <p className="mt-3 text-xs text-ojo-warn" data-testid="pnl-depreciation-pending">
          {t("depreciation_pending", {
            months: pending.join(", "),
            count: pending.length,
          })}
        </p>
      )}
    </div>
  );
}
