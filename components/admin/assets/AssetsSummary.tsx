import Link from "next/link";
import { getLocale, getTranslations } from "next-intl/server";
import { formatDate, formatMoney } from "@/lib/utils";
import { type AssetsOverview } from "@/lib/assets-pure";
import { formatMonth } from "@/lib/assets-calc-pure";
import CloseMonthButton from "@/components/admin/assets/CloseMonthButton";
import { CARD, TD_NUM, TH } from "@/components/admin/accounting/ui";
import TableScroll from "@/components/admin/TableScroll";

/**
 * El resumen de Activos fijos (G15a): el primer mes del sistema (si falta),
 * cuántos bienes hay, el mes que sigue por cerrar (y el botón para
 * cerrarlo), los bienes por clase fiscal y los últimos meses cerrados.
 */
export default async function AssetsSummary({ data }: { data: AssetsOverview }) {
  const t = await getTranslations("admin.assets.summary");
  const tc = await getTranslations("admin.assets.classes");
  const locale = await getLocale();
  const money = (n: number) => formatMoney(Number(n), locale);
  const month = (d: string) => formatMonth(d, locale);
  return (
    <div className="space-y-6" data-testid="assets-summary">
      {!data.settings.start_period && (
        <p className="rounded-2xl border border-ojo-gold/40 bg-ojo-gold/5 p-4 text-sm text-ojo-cream">
          {t("no_start")}{" "}
          <Link href="/admin/activos/ajustes" className="text-ojo-gold underline">
            {t("go_settings")}
          </Link>
        </p>
      )}
      <div className="grid gap-4 sm:grid-cols-3">
        {(["active", "disposed", "pending"] as const).map((k) => (
          <div key={k} className={CARD}>
            <p className="text-xs text-ojo-cream/70">{t(`counts.${k}`)}</p>
            <p className="mt-1 font-display text-3xl text-ojo-cream">{data.counts[k]}</p>
          </div>
        ))}
      </div>
      <section className={`${CARD} space-y-3`} data-testid="assets-next-period">
        <h2 className="font-display text-xl text-ojo-cream">{t("close_title")}</h2>
        {data.next_period ? (
          <>
            <p className="text-sm text-ojo-cream/80">
              {t("next_period", { month: month(data.next_period) })}
            </p>
            {data.counts.pending > 0 && (
              <p className="text-xs text-ojo-gold">
                {t("pending", { n: data.counts.pending })}
              </p>
            )}
            {data.next_period_ready && data.can_close ? (
              <CloseMonthButton
                period={data.next_period}
                label={month(data.next_period)}
              />
            ) : (
              <p className="text-xs text-ojo-cream/70">
                {data.next_period_ready ? t("no_close_permission") : t("not_ended")}
              </p>
            )}
          </>
        ) : (
          <p className="text-sm text-ojo-cream/70">{t("no_start_short")}</p>
        )}
      </section>
      <section className={`${CARD} space-y-3`}>
        <h2 className="font-display text-xl text-ojo-cream">{t("by_class")}</h2>
        {data.by_class.length === 0 ? (
          <p className="text-sm text-ojo-cream/70">
            {t("no_assets")}{" "}
            {data.can_manage && (
              <Link
                href="/admin/activos/bienes?nuevo=1"
                className="text-ojo-gold underline"
              >
                {t("add_first")}
              </Link>
            )}
          </p>
        ) : (
          <TableScroll label={t("by_class")}>
            <table className="w-full text-sm">
              <thead className="text-xs text-ojo-cream/70">
                <tr>
                  <th className={TH}>{t("col_class")}</th>
                  <th className={`${TH} text-right`}>{t("col_assets")}</th>
                  <th className={`${TH} text-right`}>{t("col_cost")}</th>
                  <th className={`${TH} text-right`}>{t("col_accumulated")}</th>
                  <th className={`${TH} text-right`}>{t("col_net")}</th>
                </tr>
              </thead>
              <tbody>
                {data.by_class.map((r) => (
                  <tr key={r.fiscal_class} className="border-t border-ojo-line/30">
                    <td className="py-1 pr-2">{tc(r.fiscal_class)}</td>
                    <td className={TD_NUM}>{r.assets}</td>
                    <td className={TD_NUM}>{money(r.cost)}</td>
                    <td className={TD_NUM}>{money(r.book_accumulated)}</td>
                    <td className={TD_NUM}>{money(r.net_value)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </TableScroll>
        )}
      </section>
      <section className={`${CARD} space-y-3`}>
        <h2 className="font-display text-xl text-ojo-cream">{t("periods_title")}</h2>
        {data.periods.length === 0 ? (
          <p className="text-sm text-ojo-cream/70">{t("no_periods")}</p>
        ) : (
          <TableScroll label={t("periods_title")}>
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
                {data.periods.map((p) => (
                  <tr key={p.period} className="border-t border-ojo-line/30">
                    <td className="py-1 pr-2">
                      <Link
                        href={`/admin/activos/depreciacion?mes=${p.period.slice(0, 7)}`}
                        className="text-ojo-gold hover:underline"
                      >
                        {month(p.period)}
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
    </div>
  );
}
