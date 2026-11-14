import Link from "next/link";
import { getLocale, getTranslations } from "next-intl/server";
import { formatDate, formatMoney } from "@/lib/utils";
import { type AssetsOverview } from "@/lib/assets-pure";
import { formatMonth } from "@/lib/assets-calc-pure";
import type { AssetPeriodLinesData } from "@/lib/assets-reports-pure";
import CloseMonthButton from "@/components/admin/assets/CloseMonthButton";
import { CARD, TD_NUM, TH } from "@/components/admin/accounting/ui";
import TableScroll from "@/components/admin/TableScroll";

/**
 * Depreciación (G15a): el mes que sigue (y el botón para cerrarlo), los
 * meses cerrados y las líneas del mes elegido (qué bien aportó cuánto).
 */
export default async function DepreciationPanel({
  overview,
  month,
  lines,
}: {
  overview: AssetsOverview;
  month: string | null;
  lines: AssetPeriodLinesData | null;
}) {
  const t = await getTranslations("admin.assets.depreciation");
  const locale = await getLocale();
  const money = (n: number) => formatMoney(Number(n), locale);
  return (
    <div className="space-y-6" data-testid="assets-depreciation">
      <section className={`${CARD} space-y-3`}>
        <h2 className="font-display text-xl text-ojo-cream">{t("next_title")}</h2>
        <p className="text-xs text-ojo-cream/70">{t("hint")}</p>
        {overview.next_period ? (
          overview.next_period_ready && overview.can_close ? (
            <CloseMonthButton
              period={overview.next_period}
              label={formatMonth(overview.next_period, locale)}
            />
          ) : (
            <p className="text-sm text-ojo-cream/80">
              {t("next_period", { month: formatMonth(overview.next_period, locale) })}{" "}
              {!overview.next_period_ready && t("not_ended")}
            </p>
          )
        ) : (
          <p className="text-sm text-ojo-cream/70">
            {t("no_start")}{" "}
            <Link href="/admin/activos/ajustes" className="text-ojo-gold underline">
              {t("go_settings")}
            </Link>
          </p>
        )}
      </section>
      <section className={`${CARD} space-y-3`}>
        <h2 className="font-display text-xl text-ojo-cream">{t("closed_title")}</h2>
        {overview.periods.length === 0 ? (
          <p className="text-sm text-ojo-cream/70">{t("none")}</p>
        ) : (
          <TableScroll label={t("closed_title")}>
            <table className="w-full text-sm">
              <thead className="text-xs text-ojo-cream/70">
                <tr>
                  <th className={TH}>{t("col_month")}</th>
                  <th className={`${TH} text-right`}>{t("col_lines")}</th>
                  <th className={`${TH} text-right`}>{t("col_book")}</th>
                  <th className={`${TH} text-right`}>{t("col_deductible")}</th>
                  <th className={TH}>{t("col_closed_at")}</th>
                </tr>
              </thead>
              <tbody>
                {overview.periods.map((p) => (
                  <tr
                    key={p.period}
                    className={`border-t border-ojo-line/30 ${month === p.period.slice(0, 7) ? "text-ojo-gold" : ""}`}
                  >
                    <td className="py-1 pr-2">
                      <Link
                        href={`/admin/activos/depreciacion?mes=${p.period.slice(0, 7)}`}
                        className="hover:underline"
                      >
                        {formatMonth(p.period, locale)}
                      </Link>
                    </td>
                    <td className={TD_NUM}>{p.lines}</td>
                    <td className={TD_NUM}>{money(p.book_total)}</td>
                    <td className={TD_NUM}>{money(p.deductible_total)}</td>
                    <td className="py-1 pr-2 text-xs text-ojo-cream/70">
                      {formatDate(p.closed_at, locale)}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </TableScroll>
        )}
      </section>
      {month && lines && (
        <section className={`${CARD} space-y-3`} data-testid="assets-period-lines">
          <h2 className="font-display text-xl text-ojo-cream">
            {t("lines_title", { month: formatMonth(`${month}-01`, locale) })}
          </h2>
          {lines.lines.length === 0 ? (
            <p className="text-sm text-ojo-cream/70">{t("no_lines")}</p>
          ) : (
            <div className="overflow-x-auto">
              <table className="w-full text-sm">
                <thead className="text-xs text-ojo-cream/70">
                  <tr>
                    <th className={TH}>{t("col_asset")}</th>
                    <th className={TH}>{t("col_branch")}</th>
                    <th className={TH}>{t("col_schedule_month")}</th>
                    <th className={`${TH} text-right`}>{t("col_book")}</th>
                    <th className={`${TH} text-right`}>{t("col_deductible")}</th>
                    <th className={`${TH} text-right`}>{t("col_temporary")}</th>
                    <th className={`${TH} text-right`}>{t("col_permanent")}</th>
                  </tr>
                </thead>
                <tbody>
                  {lines.lines.map((l) => (
                    <tr
                      key={`${l.asset_id}-${l.month_index}`}
                      className="border-t border-ojo-line/30"
                    >
                      <td className="py-1 pr-2">
                        <Link
                          href={`/admin/activos/bienes/${l.asset_id}`}
                          className="text-ojo-gold hover:underline"
                        >
                          {l.code}
                        </Link>{" "}
                        {l.name}
                      </td>
                      <td className="py-1 pr-2">{l.branch}</td>
                      <td className="py-1 pr-2">
                        {formatMonth(l.schedule_period, locale)} · #{l.month_index}
                        {l.catch_up && (
                          <span className="ml-1 text-xs text-ojo-gold">
                            {t("catch_up")}
                          </span>
                        )}
                      </td>
                      <td className={TD_NUM}>{money(l.book_amount)}</td>
                      <td className={TD_NUM}>{money(l.deductible_amount)}</td>
                      <td className={TD_NUM}>{money(l.temporary_difference)}</td>
                      <td className={TD_NUM}>{money(l.permanent_difference)}</td>
                    </tr>
                  ))}
                </tbody>
                <tfoot className="text-ojo-cream">
                  <tr className="border-t border-ojo-line/60">
                    <td className="py-1 pr-2" colSpan={3}>
                      {t("totals", { lines: lines.totals.lines })}
                    </td>
                    <td className={TD_NUM}>{money(lines.totals.book)}</td>
                    <td className={TD_NUM}>{money(lines.totals.deductible)}</td>
                    <td colSpan={2}></td>
                  </tr>
                </tfoot>
              </table>
            </div>
          )}
        </section>
      )}
    </div>
  );
}
