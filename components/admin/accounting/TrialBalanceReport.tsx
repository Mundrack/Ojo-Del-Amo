import { useLocale, useTranslations } from "next-intl";
import { formatDateKey, formatMoney } from "@/lib/utils";
import { csvAmount, type TrialBalanceData } from "@/lib/accounting-reports-pure";
import PrintButton from "@/components/admin/PrintButton";
import CsvButton from "@/components/admin/CsvButton";
import { toCsv } from "@/lib/marketing-pure";
import { CARD, TD_NUM, TH } from "@/components/admin/accounting/ui";

/**
 * El balance de comprobación (sumas y saldos, G16a): por cuenta, el debe y
 * el haber del rango y el saldo final deudor o acreedor. Las sumas del debe
 * y del haber son iguales siempre (si no, algo está mal en la base).
 */
export default function TrialBalanceReport({
  data,
  entityName,
}: {
  data: TrialBalanceData;
  entityName: string;
}) {
  const t = useTranslations("admin.accounting.trial");
  const locale = useLocale();
  const money = (n: number) => (Number(n) !== 0 ? formatMoney(Number(n), locale) : "");
  const balanced =
    Number(data.totals.debit) === Number(data.totals.credit) &&
    Number(data.totals.closing_debit) === Number(data.totals.closing_credit);
  const rows = data.accounts.map((a) => [
    a.code,
    a.name,
    csvAmount(Number(a.debit)),
    csvAmount(Number(a.credit)),
    csvAmount(Number(a.closing_debit)),
    csvAmount(Number(a.closing_credit)),
  ]);
  const header = [
    t("code"),
    t("account"),
    t("debit"),
    t("credit"),
    t("closing_debit"),
    t("closing_credit"),
  ];
  return (
    <section className={`${CARD} space-y-4`} data-testid="accounting-trial">
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div>
          <h2 className="font-display text-2xl text-ojo-cream">{t("title")}</h2>
          <p className="text-sm text-ojo-cream/70">
            {entityName} ·{" "}
            {t("range", {
              from: formatDateKey(data.from, locale),
              to: formatDateKey(data.to, locale),
            })}
          </p>
        </div>
        <div className="flex gap-2 print:hidden">
          <CsvButton
            filename={`balance-de-comprobacion-${data.from}-${data.to}.csv`}
            csv={toCsv(header, rows)}
            disabled={rows.length === 0}
          />
          <PrintButton label={t("print")} />
        </div>
      </div>
      <p
        className={`text-xs ${balanced ? "text-ojo-gold" : "text-ojo-ember"}`}
        data-testid="trial-check"
      >
        {balanced ? t("balanced") : t("unbalanced")}
      </p>
      {data.accounts.length === 0 ? (
        <p className="text-sm text-ojo-cream/70">{t("empty")}</p>
      ) : (
        <div className="overflow-x-auto">
          <table className="w-full min-w-[40rem] text-xs">
            <caption className="sr-only">{t("title")}</caption>
            <thead className="text-ojo-cream/70">
              <tr>
                {header.map((h, i) => (
                  <th
                    key={h}
                    scope="col"
                    className={`${TH} ${i > 1 ? "text-right" : ""}`}
                  >
                    {h}
                  </th>
                ))}
              </tr>
            </thead>
            <tbody>
              {data.accounts.map((a) => (
                <tr key={a.account_id} className="border-t border-ojo-line/40">
                  <td className="py-1 pr-2 tabular-nums">{a.code}</td>
                  <th scope="row" className="py-1 pr-2 text-left font-normal">
                    {a.name}
                  </th>
                  <td className={TD_NUM}>{money(a.debit)}</td>
                  <td className={TD_NUM}>{money(a.credit)}</td>
                  <td className={TD_NUM}>{money(a.closing_debit)}</td>
                  <td className={TD_NUM}>{money(a.closing_credit)}</td>
                </tr>
              ))}
              <tr className="border-t border-ojo-line font-medium">
                <th scope="row" colSpan={2} className="py-1 pr-2 text-left">
                  {t("totals")}
                </th>
                <td className={TD_NUM}>
                  {formatMoney(Number(data.totals.debit), locale)}
                </td>
                <td className={TD_NUM}>
                  {formatMoney(Number(data.totals.credit), locale)}
                </td>
                <td className={TD_NUM}>
                  {formatMoney(Number(data.totals.closing_debit), locale)}
                </td>
                <td className={TD_NUM}>
                  {formatMoney(Number(data.totals.closing_credit), locale)}
                </td>
              </tr>
            </tbody>
          </table>
        </div>
      )}
    </section>
  );
}
