import Link from "next/link";
import { getLocale, getTranslations } from "next-intl/server";
import { formatDate, formatDateKey, formatMoney, formatNumber } from "@/lib/utils";
import {
  assetYearCloseState,
  openingIsSystemStart,
  type AssetReportsData,
} from "@/lib/assets-reports-pure";
import { formatPeriod } from "@/lib/payroll-pure";
import CloseYearButton from "@/components/admin/assets/CloseYearButton";
import { CARD, TD_NUM, TH } from "@/components/admin/accounting/ui";
import TableScroll from "@/components/admin/TableScroll";

/**
 * Los reportes del ejercicio (G15b): el movimiento por clase fiscal, la
 * conciliación tributaria (contable, deducible, permanente y temporaria),
 * las bajas, el impuesto diferido del cierre y la base municipal. Lote 4
 * (p3): el ejercicio se cierra con diciembre cerrado (`year_ready`, la regla
 * de la base) y no con doce meses, porque el primero puede tener menos; en
 * ese ejercicio la depreciación inicial es la del día antes del primer mes
 * del sistema y una nota lo dice.
 */
export default async function ReportsView({
  data,
  canClose,
}: {
  data: AssetReportsData;
  canClose: boolean;
}) {
  const t = await getTranslations("admin.assets.reports");
  const tc = await getTranslations("admin.assets.classes");
  const tk = await getTranslations("admin.assets.dispose.kinds");
  const locale = await getLocale();
  const money = (n: number) => formatMoney(Number(n), locale);
  const r = data.reconciliation;
  const m = data.municipal;
  const closeState = assetYearCloseState(data, canClose);
  const systemStart = openingIsSystemStart(data);
  const openingDate = formatDateKey(data.opening_at, locale);
  return (
    <div className="space-y-6" data-testid="assets-reports">
      <section className={`${CARD} space-y-3`}>
        <h2 className="font-display text-xl text-ojo-cream">
          {t("movement_title", { year: data.fiscal_year })}
        </h2>
        <p className="text-xs text-ojo-cream/70">
          {data.months_expected > 0
            ? t("months_closed", { n: data.months_closed, m: data.months_expected })
            : t("months_none", { year: data.fiscal_year })}
        </p>
        {data.movement.length === 0 ? (
          <p className="text-sm text-ojo-cream/70">{t("empty")}</p>
        ) : (
          <div className="overflow-x-auto">
            <table className="w-full text-xs">
              <thead className="text-ojo-cream/70">
                <tr>
                  <th className={TH}>{t("col_class")}</th>
                  <th className={`${TH} text-right`}>{t("col_cost_open")}</th>
                  <th className={`${TH} text-right`}>{t("col_additions")}</th>
                  <th className={`${TH} text-right`}>{t("col_disposals")}</th>
                  <th className={`${TH} text-right`}>{t("col_cost_close")}</th>
                  <th className={`${TH} text-right`}>
                    {systemStart
                      ? t("col_dep_open_at", { date: openingDate })
                      : t("col_dep_open")}
                  </th>
                  <th className={`${TH} text-right`}>{t("col_dep_charge")}</th>
                  <th className={`${TH} text-right`}>{t("col_dep_disposed")}</th>
                  <th className={`${TH} text-right`}>{t("col_dep_close")}</th>
                  <th className={`${TH} text-right`}>{t("col_net")}</th>
                </tr>
              </thead>
              <tbody>
                {data.movement.map((x) => (
                  <tr key={x.fiscal_class} className="border-t border-ojo-line/30">
                    <td className="py-1 pr-2">
                      {tc(x.fiscal_class)} ({x.assets_close})
                    </td>
                    <td className={TD_NUM}>{money(x.cost_open)}</td>
                    <td className={TD_NUM}>{money(x.additions)}</td>
                    <td className={TD_NUM}>{money(x.disposals_cost)}</td>
                    <td className={TD_NUM}>{money(x.cost_close)}</td>
                    <td className={TD_NUM}>{money(x.dep_open)}</td>
                    <td className={TD_NUM}>{money(x.dep_charge)}</td>
                    <td className={TD_NUM}>{money(x.dep_disposed)}</td>
                    <td className={TD_NUM}>{money(x.dep_close)}</td>
                    <td className={TD_NUM}>{money(x.net_close)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
        {systemStart && data.first_period && (
          <p className="text-xs text-ojo-cream/70" data-testid="assets-opening-note">
            {t("opening_note", {
              month: formatPeriod(data.first_period, locale),
              date: openingDate,
            })}
          </p>
        )}
      </section>
      <section className={`${CARD} space-y-2`} data-testid="assets-reconciliation">
        <h2 className="font-display text-xl text-ojo-cream">
          {t("reconciliation_title")}
        </h2>
        <dl className="grid gap-x-6 gap-y-2 text-sm sm:grid-cols-2 lg:grid-cols-3">
          {(
            [
              ["book_depreciation", r.book_depreciation],
              ["deductible_depreciation", r.deductible_depreciation],
              ["permanent_difference", r.permanent_difference],
              ["temporary_generated", r.temporary_generated],
              ["temporary_reversed", r.temporary_reversed],
            ] as const
          ).map(([k, v]) => (
            <div key={k}>
              <dt className="text-xs text-ojo-cream/70">{t(k)}</dt>
              <dd className="text-ojo-cream">{money(v)}</dd>
            </div>
          ))}
          {r.catch_up_lines > 0 && (
            <div>
              <dt className="text-xs text-ojo-cream/70">{t("catch_up_lines")}</dt>
              <dd className="text-ojo-cream">{r.catch_up_lines}</dd>
            </div>
          )}
        </dl>
        <p className="text-xs text-ojo-cream/70">{t("reconciliation_note")}</p>
      </section>
      <section className={`${CARD} space-y-2`}>
        <h2 className="font-display text-xl text-ojo-cream">{t("disposals_title")}</h2>
        {data.disposals.length === 0 ? (
          <p className="text-sm text-ojo-cream/70">{t("no_disposals")}</p>
        ) : (
          <TableScroll label={t("disposals_title")}>
            <table className="w-full text-sm">
              <thead className="text-xs text-ojo-cream/70">
                <tr>
                  <th className={TH}>{t("col_asset")}</th>
                  <th className={TH}>{t("col_kind")}</th>
                  <th className={TH}>{t("col_date")}</th>
                  <th className={`${TH} text-right`}>{t("col_price")}</th>
                  <th className={`${TH} text-right`}>{t("col_book_value")}</th>
                  <th className={`${TH} text-right`}>{t("col_book_result")}</th>
                  <th className={`${TH} text-right`}>{t("col_fiscal_result")}</th>
                </tr>
              </thead>
              <tbody>
                {data.disposals.map((d) => (
                  <tr key={d.asset_id} className="border-t border-ojo-line/30">
                    <td className="py-1 pr-2">
                      <Link
                        href={`/admin/activos/bienes/${d.asset_id}`}
                        className="text-ojo-gold hover:underline"
                      >
                        {d.code}
                      </Link>{" "}
                      {d.name}
                    </td>
                    <td className="py-1 pr-2">{tk(d.kind)}</td>
                    <td className="py-1 pr-2">{formatDateKey(d.disposed_on, locale)}</td>
                    <td className={TD_NUM}>{money(d.sale_price)}</td>
                    <td className={TD_NUM}>{money(d.book_value)}</td>
                    <td className={TD_NUM}>{money(d.book_gain_loss)}</td>
                    <td className={TD_NUM}>{money(d.fiscal_gain_loss)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </TableScroll>
        )}
      </section>
      <section className={`${CARD} space-y-3`} data-testid="assets-year-close">
        <h2 className="font-display text-xl text-ojo-cream">
          {t("year_close_title", { year: data.fiscal_year })}
        </h2>
        {data.year_close ? (
          <>
            <p className="text-sm text-ojo-cream/80">
              {t("year_closed", {
                date: formatDate(data.year_close.closed_at, locale),
                rate: formatNumber(data.year_close.rate, locale),
                generated: money(data.year_close.tax_generated),
                reversed: money(data.year_close.tax_reversed),
              })}
            </p>
            {data.year_close.ledger.length > 0 && (
              <TableScroll label={t("year_close_title", { year: data.fiscal_year })}>
                <table className="w-full text-xs">
                  <thead className="text-ojo-cream/70">
                    <tr>
                      <th className={TH}>{t("col_asset")}</th>
                      <th className={`${TH} text-right`}>{t("col_generated")}</th>
                      <th className={`${TH} text-right`}>{t("col_reversed")}</th>
                      <th className={`${TH} text-right`}>{t("col_tax_generated")}</th>
                      <th className={`${TH} text-right`}>{t("col_tax_reversed")}</th>
                      <th className={TH}>{t("col_source")}</th>
                    </tr>
                  </thead>
                  <tbody>
                    {data.year_close.ledger.map((l) => (
                      <tr key={l.asset_id} className="border-t border-ojo-line/30">
                        <td className="py-1 pr-2">
                          {l.code} {l.name}
                        </td>
                        <td className={TD_NUM}>{money(l.generated)}</td>
                        <td className={TD_NUM}>{money(l.reversed)}</td>
                        <td className={TD_NUM}>{money(l.tax_generated)}</td>
                        <td className={TD_NUM}>{money(l.tax_reversed)}</td>
                        <td className="py-1 pr-2">{t(`sources.${l.source}`)}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </TableScroll>
            )}
          </>
        ) : (
          <>
            <p className="text-sm text-ojo-cream/80">
              {t("year_open", { rate: formatNumber(data.deferred_rate, locale) })}
            </p>
            {closeState === "ready" ? (
              <CloseYearButton year={data.fiscal_year} />
            ) : (
              <p className="text-xs text-ojo-cream/70">
                {closeState === "no_permission"
                  ? t("no_close_permission")
                  : t("year_incomplete")}
              </p>
            )}
          </>
        )}
      </section>
      <section className={`${CARD} space-y-2`} data-testid="assets-municipal">
        <h2 className="font-display text-xl text-ojo-cream">{t("municipal_title")}</h2>
        <dl className="grid gap-x-6 gap-y-2 text-sm sm:grid-cols-3">
          <div>
            <dt className="text-xs text-ojo-cream/70">{t("net_fixed_assets")}</dt>
            <dd className="text-ojo-cream">{money(m.net_fixed_assets)}</dd>
          </div>
          {m.books && (
            <>
              <div>
                <dt className="text-xs text-ojo-cream/70">{t("total_assets")}</dt>
                <dd className="text-ojo-cream">{money(m.total_assets)}</dd>
              </div>
              <div>
                <dt className="text-xs text-ojo-cream/70">{t("current_liabilities")}</dt>
                <dd className="text-ojo-cream">{money(m.current_liabilities)}</dd>
              </div>
              <div>
                <dt className="text-xs text-ojo-cream/70">{t("base_estimate")}</dt>
                <dd className="text-ojo-cream">
                  {money(m.total_assets - m.current_liabilities)}
                </dd>
              </div>
            </>
          )}
        </dl>
        <p className="text-xs text-ojo-cream/70">{t("municipal_note")}</p>
      </section>
    </div>
  );
}
