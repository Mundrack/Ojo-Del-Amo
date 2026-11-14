import { useLocale, useTranslations } from "next-intl";
import { formatDateKey, formatMoney } from "@/lib/utils";
import {
  groupBySection,
  statementSectionKey,
  statementsCsvRows,
  type StatementRow,
  type StatementsData,
} from "@/lib/accounting-reports-pure";
import PrintButton from "@/components/admin/PrintButton";
import CsvButton from "@/components/admin/CsvButton";
import { toCsv } from "@/lib/marketing-pure";
import { CARD, TD_NUM, TH } from "@/components/admin/accounting/ui";
import TableScroll from "@/components/admin/TableScroll";

/**
 * Los estados financieros (G16b): el estado de resultados del rango y la
 * situación financiera a su cierre, por sección del plan. Activo = Pasivo +
 * Patrimonio + el resultado que todavía no pasó al patrimonio; si no cuadra,
 * algo está mal en la base. Lote 4 (p3): el activo y el pasivo van con sus
 * categorías corriente y no corriente por separado y con nombre («Activo
 * corriente», «Pasivo corriente»; NIIF para las PYMES, Sección 4, párrafos
 * 4.4 a 4.8), en la pantalla y en el CSV (`statementSectionKey`).
 */
export default function StatementsReport({
  data,
  entityName,
}: {
  data: StatementsData;
  entityName: string;
}) {
  const t = useTranslations("admin.accounting.statements");
  const locale = useLocale();
  const money = (n: number) => formatMoney(Number(n), locale);
  const inc = data.income_statement;
  const pos = data.financial_position;
  // F-287: las cuentas y los totales de los dos estados, con la comprobación.
  const csvRows = statementsCsvRows(data, {
    section: (s, type) => t(statementSectionKey(type, s)),
    total: t("csv_total"),
    income: t("income"),
    expenses: t("expenses"),
    result: t("result"),
    ytdResult: t("ytd_result"),
    assets: t("assets"),
    liabilities: t("liabilities"),
    equity: t("equity"),
    openResult: t("open_result"),
    check: t("csv_check"),
  });
  const header = [t("csv_section"), t("csv_code"), t("csv_account"), t("csv_amount")];
  return (
    <section className={`${CARD} space-y-6`} data-testid="accounting-statements">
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
            filename={`estados-financieros-${data.from}-${data.to}.csv`}
            csv={toCsv(header, csvRows)}
            disabled={csvRows.length === 0}
          />
          <PrintButton label={t("print")} />
        </div>
      </div>

      <Statement
        title={t("income_title")}
        rows={inc.rows}
        totals={[
          [t("income"), inc.income],
          [t("expenses"), inc.expenses],
          [t("result"), inc.result],
          [t("ytd_result"), inc.ytd_result],
        ]}
        testId="income-statement"
      />
      <Statement
        title={t("position_title", { date: formatDateKey(data.to, locale) })}
        rows={pos.rows}
        totals={[
          [t("assets"), pos.assets],
          [t("liabilities"), pos.liabilities],
          [t("equity"), pos.equity],
          [t("open_result"), pos.open_result],
        ]}
        testId="financial-position"
      />
      <p
        className={`text-sm ${pos.balanced ? "text-ojo-cream/80" : "text-ojo-ember"}`}
        data-testid="statements-check"
      >
        {pos.balanced
          ? t("balanced", {
              assets: money(pos.assets),
              rest: money(pos.liabilities + pos.equity + pos.open_result),
            })
          : t("unbalanced")}
      </p>
    </section>
  );
}

/** Un estado: sus filas por sección y sus totales. */
function Statement({
  title,
  rows,
  totals,
  testId,
}: {
  title: string;
  rows: StatementRow[];
  totals: [string, number][];
  testId: string;
}) {
  const t = useTranslations("admin.accounting.statements");
  const locale = useLocale();
  const money = (n: number) => formatMoney(Number(n), locale);
  return (
    <div className="space-y-2" data-testid={testId}>
      <h3 className="font-display text-xl text-ojo-cream">{title}</h3>
      {rows.length === 0 ? (
        <p className="text-sm text-ojo-cream/70">{t("empty")}</p>
      ) : (
        <TableScroll label={title}>
          <table className="w-full text-xs">
            <caption className="sr-only">{title}</caption>
            <thead className="text-ojo-cream/70">
              <tr>
                <th scope="col" className={TH}>
                  {t("csv_account")}
                </th>
                <th scope="col" className={`${TH} text-right`}>
                  {t("csv_amount")}
                </th>
              </tr>
            </thead>
            <tbody>
              {groupBySection(rows).map((g) => (
                <SectionRows
                  key={`${g.type}-${g.section}`}
                  label={t(statementSectionKey(g.type, g.section))}
                  rows={g.rows}
                />
              ))}
            </tbody>
          </table>
        </TableScroll>
      )}
      <dl className="grid gap-x-6 gap-y-1 text-sm sm:grid-cols-2">
        {totals.map(([label, value]) => (
          <div
            key={label}
            className="flex justify-between gap-3 border-t border-ojo-line/40 py-1"
          >
            <dt className="text-ojo-cream/80">{label}</dt>
            <dd className="tabular-nums text-ojo-cream">{money(value)}</dd>
          </div>
        ))}
      </dl>
    </div>
  );
}

function SectionRows({ label, rows }: { label: string; rows: StatementRow[] }) {
  const t = useTranslations("admin.accounting.statements");
  const locale = useLocale();
  const sum = rows.reduce((s, r) => s + Number(r.amount), 0);
  return (
    <>
      <tr className="border-t border-ojo-line/60">
        <th scope="rowgroup" colSpan={2} className="py-1 pr-2 text-left text-ojo-gold">
          {label}
        </th>
      </tr>
      {rows.map((r) => (
        <tr key={r.account_id} className="border-t border-ojo-line/30">
          <th scope="row" className="py-1 pl-4 pr-2 text-left font-normal">
            {r.code} {r.name}
          </th>
          <td className={TD_NUM}>{formatMoney(Number(r.amount), locale)}</td>
        </tr>
      ))}
      <tr>
        <td className="py-1 pl-4 pr-2 text-ojo-cream/70">{t("totals")}</td>
        <td className={`${TD_NUM} text-ojo-cream/70`}>{formatMoney(sum, locale)}</td>
      </tr>
    </>
  );
}
