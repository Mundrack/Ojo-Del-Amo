import { useLocale, useTranslations } from "next-intl";
import { formatDateKey, formatMoney } from "@/lib/utils";
import { csvAmount, type JournalData } from "@/lib/accounting-reports-pure";
import PrintButton from "@/components/admin/PrintButton";
import CsvButton from "@/components/admin/CsvButton";
import { toCsv } from "@/lib/marketing-pure";
import { CARD, TD_NUM, TH } from "@/components/admin/accounting/ui";

/**
 * El libro diario (G16a): lo aprobado de un RUC en un rango, en orden de
 * fecha. Numerado en los meses cerrados; en los abiertos, «provisional».
 */
export default function JournalReport({
  data,
  entityName,
}: {
  data: JournalData;
  entityName: string;
}) {
  const t = useTranslations("admin.accounting.journal");
  const locale = useLocale();
  const money = (n: number) => (Number(n) > 0 ? formatMoney(Number(n), locale) : "");
  const rows = data.entries.flatMap((e) =>
    e.lines.map((l) => [
      e.entry_date,
      e.number ?? t("provisional"),
      e.memo,
      l.code,
      l.name,
      l.branch ?? "",
      csvAmount(Number(l.debit)),
      csvAmount(Number(l.credit)),
    ])
  );
  return (
    <section className={`${CARD} space-y-4`} data-testid="accounting-journal">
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
            filename={`libro-diario-${data.from}-${data.to}.csv`}
            csv={toCsv(
              [
                t("date"),
                t("number"),
                t("memo"),
                t("code"),
                t("account"),
                t("branch"),
                t("debit"),
                t("credit"),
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
      {data.entries.length === 0 ? (
        <p className="text-sm text-ojo-cream/70">{t("empty")}</p>
      ) : (
        <div className="overflow-x-auto">
          <table className="w-full min-w-[40rem] text-xs">
            <caption className="sr-only">{t("title")}</caption>
            <thead className="text-ojo-cream/70">
              <tr>
                <th scope="col" className={TH}>
                  {t("account")}
                </th>
                <th scope="col" className={TH}>
                  {t("branch")}
                </th>
                <th scope="col" className={`${TH} text-right`}>
                  {t("debit")}
                </th>
                <th scope="col" className={`${TH} text-right`}>
                  {t("credit")}
                </th>
              </tr>
            </thead>
            {data.entries.map((e) => (
              <tbody key={e.id} className="border-t border-ojo-line">
                <tr>
                  <th
                    scope="rowgroup"
                    colSpan={4}
                    className="pt-3 pb-1 text-left font-medium text-ojo-cream"
                  >
                    {formatDateKey(e.entry_date, locale)} ·{" "}
                    {e.provisional
                      ? t("provisional")
                      : t("number_short", { number: e.number ?? 0 })}{" "}
                    · {e.memo}
                  </th>
                </tr>
                {e.lines.map((l, i) => (
                  <tr key={`${e.id}-${i}`}>
                    <td className={`py-1 pr-2 ${Number(l.credit) > 0 ? "pl-6" : ""}`}>
                      {l.code} {l.name}
                      {l.memo && (
                        <span className="block text-ojo-cream/70">{l.memo}</span>
                      )}
                    </td>
                    <td className="py-1 pr-2">{l.branch ?? ""}</td>
                    <td className={TD_NUM}>{money(l.debit)}</td>
                    <td className={TD_NUM}>{money(l.credit)}</td>
                  </tr>
                ))}
              </tbody>
            ))}
          </table>
        </div>
      )}
    </section>
  );
}
