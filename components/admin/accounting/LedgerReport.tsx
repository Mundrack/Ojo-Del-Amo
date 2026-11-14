import { useLocale, useTranslations } from "next-intl";
import { formatDateKey, formatMoney } from "@/lib/utils";
import { csvAmount, type LedgerData } from "@/lib/accounting-reports-pure";
import PrintButton from "@/components/admin/PrintButton";
import CsvButton from "@/components/admin/CsvButton";
import { toCsv } from "@/lib/marketing-pure";
import { CARD, TD_NUM, TH } from "@/components/admin/accounting/ui";

/**
 * El mayor de una cuenta (G16a): el saldo inicial, cada movimiento con el
 * saldo que va quedando (en el sentido de la cuenta) y el saldo final.
 */
export default function LedgerReport({ data }: { data: LedgerData }) {
  const t = useTranslations("admin.accounting.ledger");
  const locale = useLocale();
  const money = (n: number) => formatMoney(Number(n), locale);
  const rows = data.movements.map((m) => [
    m.entry_date,
    m.number ?? t("provisional"),
    m.memo,
    m.branch ?? "",
    csvAmount(Number(m.debit)),
    csvAmount(Number(m.credit)),
    csvAmount(Number(m.balance)),
  ]);
  return (
    <section className={`${CARD} space-y-4`} data-testid="accounting-ledger">
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div>
          <h2 className="font-display text-2xl text-ojo-cream">
            {data.account.code} {data.account.name}
          </h2>
          <p className="text-sm text-ojo-cream/70">
            {t("range", {
              from: formatDateKey(data.from, locale),
              to: formatDateKey(data.to, locale),
            })}
          </p>
        </div>
        <div className="flex gap-2 print:hidden">
          <CsvButton
            filename={`mayor-${data.account.code}-${data.from}-${data.to}.csv`}
            csv={toCsv(
              [
                t("date"),
                t("number"),
                t("memo"),
                t("branch"),
                t("debit"),
                t("credit"),
                t("balance"),
              ],
              rows
            )}
            disabled={rows.length === 0}
          />
          <PrintButton label={t("print")} />
        </div>
      </div>
      {data.truncated && (
        <p className="text-xs text-ojo-ember">{t("truncated", { count: data.count })}</p>
      )}
      <div className="overflow-x-auto">
        <table className="w-full min-w-[40rem] text-xs">
          <caption className="sr-only">{t("caption")}</caption>
          <thead className="text-ojo-cream/70">
            <tr>
              <th scope="col" className={TH}>
                {t("date")}
              </th>
              <th scope="col" className={TH}>
                {t("number")}
              </th>
              <th scope="col" className={TH}>
                {t("memo")}
              </th>
              <th scope="col" className={`${TH} text-right`}>
                {t("debit")}
              </th>
              <th scope="col" className={`${TH} text-right`}>
                {t("credit")}
              </th>
              <th scope="col" className={`${TH} text-right`}>
                {t("balance")}
              </th>
            </tr>
          </thead>
          <tbody>
            <tr className="border-t border-ojo-line/40">
              <th
                scope="row"
                colSpan={5}
                className="py-1 pr-2 text-left font-normal text-ojo-cream/70"
              >
                {t("opening")}
              </th>
              <td className={TD_NUM}>{money(data.opening)}</td>
            </tr>
            {data.movements.map((m, i) => (
              <tr key={`${m.entry_id}-${i}`} className="border-t border-ojo-line/40">
                <td className="py-1 pr-2 tabular-nums">
                  {formatDateKey(m.entry_date, locale)}
                </td>
                <td className="py-1 pr-2 tabular-nums">{m.number ?? t("provisional")}</td>
                <td className="py-1 pr-2">
                  {m.memo}
                  {(m.line_memo || m.branch) && (
                    <span className="block text-ojo-cream/70">
                      {[m.branch, m.line_memo].filter(Boolean).join(" · ")}
                    </span>
                  )}
                </td>
                <td className={TD_NUM}>{Number(m.debit) > 0 ? money(m.debit) : ""}</td>
                <td className={TD_NUM}>{Number(m.credit) > 0 ? money(m.credit) : ""}</td>
                <td className={TD_NUM}>{money(m.balance)}</td>
              </tr>
            ))}
            <tr className="border-t border-ojo-line font-medium">
              <th scope="row" colSpan={5} className="py-1 pr-2 text-left">
                {t("closing")}
              </th>
              <td className={TD_NUM}>{money(data.closing)}</td>
            </tr>
          </tbody>
        </table>
      </div>
    </section>
  );
}
