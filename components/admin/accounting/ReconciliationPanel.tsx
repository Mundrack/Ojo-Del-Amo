import Link from "next/link";
import { useLocale, useTranslations } from "next-intl";
import { formatDate, formatMoney } from "@/lib/utils";
import { formatPeriod } from "@/lib/payroll-pure";
import type { ReconciliationData } from "@/lib/accounting-reports-pure";
import { CARD, TD_NUM, TH } from "@/components/admin/accounting/ui";
import TableScroll from "@/components/admin/TableScroll";

/** Una fila de una conciliación: qué dicen los libros, qué pasó y la diferencia. */
type Row = [label: string, books: number, actual: number];

/**
 * Las conciliaciones de un mes (G16b): los libros frente a lo que pasó en
 * ventas, caja, IVA, nómina, motorizados y Finanzas (gestión), con las
 * razones de cada diferencia. Nada se corrige aquí: se clasifica, se
 * aprueba o se ajusta con un asiento.
 */
export default function ReconciliationPanel({
  data,
  entityName,
}: {
  data: ReconciliationData;
  entityName: string;
}) {
  const t = useTranslations("admin.accounting.reconciliation");
  const locale = useLocale();
  const money = (n: number) => formatMoney(Number(n), locale);
  const s = data.sales;
  const f = data.finance;
  return (
    <section className={`${CARD} space-y-6`} data-testid="accounting-reconciliation">
      <div>
        <h2 className="font-display text-2xl text-ojo-cream">
          {t("title", { month: formatPeriod(`${data.month}-01`, locale) })}
        </h2>
        <p className="text-sm text-ojo-cream/70">{entityName}</p>
        <p className="text-xs text-ojo-cream/70">{t("hint")}</p>
        {(data.drafts > 0 || data.sync_errors > 0) && (
          <p className="mt-2 text-xs text-ojo-gold" data-testid="reconciliation-pending">
            {data.drafts > 0 && t("drafts", { count: data.drafts })}{" "}
            {data.sync_errors > 0 && t("sync_errors", { count: data.sync_errors })}
          </p>
        )}
      </div>

      <Block
        title={t("sales_title")}
        rows={[
          [t("sales_paid"), Number(s.books), Number(s.paid)],
          [
            t("sales_revenue_vat"),
            Number(s.revenue) + Number(s.vat),
            Number(s.paid) - Number(s.cancelled_paid),
          ],
        ]}
        notes={[
          t("sales_orders", { count: s.orders }),
          Number(s.cancelled_paid) > 0
            ? t("sales_cancelled", { amount: money(s.cancelled_paid) })
            : null,
          Number(s.refund_movements) > 0
            ? t("sales_refund_movements", { amount: money(s.refund_movements) })
            : null,
        ]}
        testId="reconciliation-sales"
      />

      <div className="space-y-2" data-testid="reconciliation-cash">
        <h3 className="font-display text-xl text-ojo-cream">{t("cash_title")}</h3>
        <Table
          rows={[
            [t("cash_books"), Number(data.cash.books), Number(data.cash.counted_total)],
          ]}
          label={t("cash_books")}
        />
        {data.cash.registers.length > 0 && (
          <TableScroll label={t("cash_title")}>
            <table className="w-full text-xs">
              <caption className="sr-only">{t("cash_register")}</caption>
              <thead className="text-ojo-cream/70">
                <tr>
                  <th scope="col" className={TH}>
                    {t("cash_register")}
                  </th>
                  <th scope="col" className={`${TH} text-right`}>
                    {t("cash_register_books")}
                  </th>
                  <th scope="col" className={`${TH} text-right`}>
                    {t("cash_register_counted")}
                  </th>
                  <th scope="col" className={TH}>
                    {t("cash_counted_at")}
                  </th>
                </tr>
              </thead>
              <tbody>
                {data.cash.registers.map((r) => (
                  <tr key={r.register_id} className="border-t border-ojo-line/40">
                    <th scope="row" className="py-1 pr-2 text-left font-normal">
                      {r.branch} · {r.register}
                    </th>
                    <td className={TD_NUM}>{money(r.books)}</td>
                    <td className={TD_NUM}>
                      {r.counted === null ? "—" : money(r.counted)}
                    </td>
                    <td className="py-1 pr-2">
                      {r.counted_at ? formatDate(r.counted_at, locale) : "—"}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </TableScroll>
        )}
        <p className="text-xs text-ojo-cream/70">{t("cash_hint")}</p>
      </div>

      <Block
        title={t("vat_title")}
        rows={[[t("vat_books"), Number(data.vat.books), Number(data.vat.invoiced)]]}
        notes={[
          t("vat_docs", { invoices: data.vat.invoices, notes: data.vat.credit_notes }),
        ]}
        testId="reconciliation-vat"
      />
      <Block
        title={t("payroll_title")}
        rows={[
          [
            t("payroll_books"),
            Number(data.payroll.books),
            Number(data.payroll.employer_cost),
          ],
        ]}
        notes={[
          t("payroll_runs", { count: data.payroll.runs }),
          Number(data.payroll.other_books) !== 0
            ? t("payroll_other", { amount: money(data.payroll.other_books) })
            : null,
        ]}
        testId="reconciliation-payroll"
      />
      <Block
        title={t("drivers_title")}
        rows={[
          [
            t("drivers_payable"),
            Number(data.drivers.payable),
            Number(data.drivers.unpaid),
          ],
        ]}
        notes={[t("drivers_hint")]}
        testId="reconciliation-drivers"
      />
      <Block
        title={t("finance_title")}
        rows={[
          [
            t("finance_revenue"),
            Number(f.books_revenue) + Number(f.books_vat) - Number(f.books_returns),
            Number(f.revenue),
          ],
        ]}
        notes={[
          t("finance_hint"),
          t("finance_detail", {
            unpaid: money(f.unpaid),
            vat: money(f.books_vat),
            delivery: money(f.delivery_fees),
          }),
        ]}
        testId="reconciliation-finance"
      />

      <div className="space-y-2" data-testid="reconciliation-suspense">
        <h3 className="font-display text-xl text-ojo-cream">{t("suspense_title")}</h3>
        <dl className="grid gap-x-6 gap-y-1 text-sm sm:grid-cols-3">
          {(
            [
              ["suspense_cash", data.suspense.cash_unclassified],
              ["suspense_expense", data.suspense.expense_unclassified],
              ["suspense_receipts", data.suspense.unidentified_receipts],
            ] as const
          ).map(([key, value]) => (
            <div
              key={key}
              className="flex justify-between gap-3 border-t border-ojo-line/40 py-1"
            >
              <dt className="text-ojo-cream/80">{t(key)}</dt>
              <dd
                className={`tabular-nums ${Number(value) === 0 ? "text-ojo-cream" : "text-ojo-ember"}`}
              >
                {money(value)}
              </dd>
            </div>
          ))}
        </dl>
        <Link
          href="/admin/contabilidad/plan-de-cuentas"
          className="text-xs text-ojo-gold underline"
        >
          {t("go_classify")}
        </Link>
      </div>
    </section>
  );
}

function Block({
  title,
  rows,
  notes,
  testId,
}: {
  title: string;
  rows: Row[];
  notes: (string | null)[];
  testId: string;
}) {
  return (
    <div className="space-y-2" data-testid={testId}>
      <h3 className="font-display text-xl text-ojo-cream">{title}</h3>
      <Table rows={rows} label={title} />
      {notes.filter(Boolean).map((n) => (
        <p key={n} className="text-xs text-ojo-cream/70">
          {n}
        </p>
      ))}
    </div>
  );
}

function Table({ rows, label }: { rows: Row[]; label: string }) {
  const t = useTranslations("admin.accounting.reconciliation");
  const locale = useLocale();
  const money = (n: number) => formatMoney(Number(n), locale);
  return (
    <TableScroll label={label}>
      <table className="w-full text-xs">
        <thead className="text-ojo-cream/70">
          <tr>
            <th scope="col" className={TH}></th>
            <th scope="col" className={`${TH} text-right`}>
              {t("books")}
            </th>
            <th scope="col" className={`${TH} text-right`}>
              {t("actual")}
            </th>
            <th scope="col" className={`${TH} text-right`}>
              {t("diff")}
            </th>
          </tr>
        </thead>
        <tbody>
          {rows.map(([label, books, actual]) => {
            const diff = Number((books - actual).toFixed(2));
            return (
              <tr key={label} className="border-t border-ojo-line/40">
                <th scope="row" className="py-1 pr-2 text-left font-normal">
                  {label}
                </th>
                <td className={TD_NUM}>{money(books)}</td>
                <td className={TD_NUM}>{money(actual)}</td>
                <td
                  className={`${TD_NUM} ${diff === 0 ? "text-ojo-cream/70" : "text-ojo-gold"}`}
                >
                  {diff === 0 ? t("ok") : money(diff)}
                </td>
              </tr>
            );
          })}
        </tbody>
      </table>
    </TableScroll>
  );
}
