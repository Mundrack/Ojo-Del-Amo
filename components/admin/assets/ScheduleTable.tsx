import { getLocale, getTranslations } from "next-intl/server";
import { formatMoney } from "@/lib/utils";
import { type ScheduleRow } from "@/lib/assets-pure";
import { formatMonth } from "@/lib/assets-calc-pure";
import { CARD, TD_NUM, TH } from "@/components/admin/accounting/ui";

/**
 * El calendario completo de un bien (G15a): mes a mes, lo contable, lo
 * deducible y las diferencias; marca lo que es saldo de apertura y lo ya
 * cerrado. Plegado por defecto (una vida útil son muchos meses).
 */
export default async function ScheduleTable({ rows }: { rows: ScheduleRow[] }) {
  const t = await getTranslations("admin.assets.schedule");
  const locale = await getLocale();
  const money = (n: number) => formatMoney(Number(n), locale);
  if (rows.length === 0) return null;
  const closed = rows.filter((r) => r.closed).length;
  const opening = rows.filter((r) => r.opening).length;
  return (
    <details className={CARD} data-testid="asset-schedule">
      <summary className="cursor-pointer font-display text-xl text-ojo-cream">
        {t("title", { months: rows.length, closed, opening })}
      </summary>
      <div className="mt-3 overflow-x-auto">
        <table className="w-full text-xs">
          <thead className="text-ojo-cream/70">
            <tr>
              <th className={TH}>#</th>
              <th className={TH}>{t("col_month")}</th>
              <th className={`${TH} text-right`}>{t("col_book")}</th>
              <th className={`${TH} text-right`}>{t("col_deductible")}</th>
              <th className={`${TH} text-right`}>{t("col_temporary")}</th>
              <th className={`${TH} text-right`}>{t("col_permanent")}</th>
              <th className={`${TH} text-right`}>{t("col_book_acc")}</th>
              <th className={`${TH} text-right`}>{t("col_deductible_acc")}</th>
              <th className={TH}>{t("col_state")}</th>
            </tr>
          </thead>
          <tbody>
            {rows.map((r) => (
              <tr
                key={r.month_index}
                className={`border-t border-ojo-line/30 ${r.opening ? "text-ojo-cream/65" : r.closed ? "" : "text-ojo-cream/80"}`}
              >
                <td className="py-1 pr-2">{r.month_index}</td>
                <td className="py-1 pr-2">{formatMonth(r.period, locale)}</td>
                <td className={TD_NUM}>{money(r.book_amount)}</td>
                <td className={TD_NUM}>{money(r.deductible_amount)}</td>
                <td className={TD_NUM}>{money(r.temporary_difference)}</td>
                <td className={TD_NUM}>{money(r.permanent_difference)}</td>
                <td className={TD_NUM}>{money(r.book_accumulated)}</td>
                <td className={TD_NUM}>{money(r.deductible_accumulated)}</td>
                <td className="py-1 pr-2">
                  {r.opening
                    ? t("state_opening")
                    : r.closed
                      ? t("state_closed")
                      : t("state_pending")}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </details>
  );
}
