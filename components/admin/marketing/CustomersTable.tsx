import Link from "next/link";
import { getLocale, getTranslations } from "next-intl/server";
import { formatDateKey, formatMoney, formatNumber, formatPercent } from "@/lib/utils";
import {
  toCsv,
  toSearchParams,
  type CustomerInsight,
  type MarketingFilters,
} from "@/lib/marketing-pure";
import type { Sample } from "@/lib/marketing";
import CsvButton from "@/components/admin/CsvButton";

const TH = "py-1 pr-2 font-normal text-left text-xs text-ojo-muted";
const TD_NUM = "py-1 pr-2 text-right tabular-nums";

/**
 * Quién pide qué, cada cuánto y qué día (H19): solo quienes dieron el
 * consentimiento de cliente frecuente. El CSV lleva el nombre, nunca la
 * cédula ni su fragmento; «solo esta persona» filtra toda la pestaña.
 */
export default async function CustomersTable({
  rows,
  sample,
  filters,
}: {
  rows: CustomerInsight[];
  sample?: Sample & { persons?: number };
  filters: MarketingFilters;
}) {
  const t = await getTranslations("admin.marketing");
  const locale = await getLocale();
  const money = (n: number) => formatMoney(Number(n), locale);
  const weekday = (d: number | null) => (d === null ? "—" : t(`weekdays.d${d}`));
  const link = (person: string | undefined) => {
    const p = toSearchParams({ ...filters, person });
    if (!person) p.delete("person");
    return `/admin/marketing/clientes?${p.toString()}`;
  };
  const headers = [
    t("customers.col_name"),
    t("customers.col_kind"),
    t("customers.col_orders"),
    t("customers.col_revenue"),
    t("customers.col_ticket"),
    t("customers.col_per_month"),
    t("customers.col_first"),
    t("customers.col_last"),
    t("customers.col_weekday"),
    t("customers.col_hour"),
    t("customers.col_items"),
  ];
  const csvRows = rows.map((r) => [
    r.name,
    t(`customers.kind.${r.kind}`),
    r.orders,
    r.revenue,
    r.avg_ticket,
    r.per_month,
    r.first_order,
    r.last_order,
    weekday(r.weekday),
    r.hour === null ? "" : `${r.hour}:00`,
    r.top_items.map((i) => `${i.item} ×${i.units}`).join("; "),
  ]);
  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6"
      data-testid="customers-table"
    >
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h2 className="font-display text-xl text-ojo-cream">{t("customers.title")}</h2>
          <p className="mt-1 text-xs text-ojo-muted">
            {sample
              ? t("customers.sample", {
                  orders: sample.orders ?? 0,
                  persons: sample.persons ?? 0,
                  days: sample.days ?? 0,
                })
              : t("customers.hint")}
            {filters.person && (
              <>
                {" · "}
                <Link href={link(undefined)} className="text-ojo-gold underline">
                  {t("customers.clear_person")}
                </Link>
              </>
            )}
          </p>
        </div>
        <CsvButton
          filename={`clientes-${filters.from}-${filters.to}.csv`}
          csv={toCsv(headers, csvRows)}
          disabled={csvRows.length === 0}
        />
      </div>
      {rows.length === 0 ? (
        <p className="mt-4 text-sm text-ojo-cream/70">{t("customers.empty")}</p>
      ) : (
        <div className="mt-4 overflow-x-auto">
          <table className="w-full text-sm">
            <thead>
              <tr>
                <th className={TH}>{t("customers.col_name")}</th>
                <th className={`${TH} text-right`}>{t("customers.col_orders")}</th>
                <th className={`${TH} text-right`}>{t("customers.col_revenue")}</th>
                <th className={`${TH} text-right`}>{t("customers.col_ticket")}</th>
                <th className={`${TH} text-right`}>{t("customers.col_per_month")}</th>
                <th className={TH}>{t("customers.col_last")}</th>
                <th className={TH}>{t("customers.col_weekday")}</th>
                <th className={TH}>{t("customers.col_items")}</th>
              </tr>
            </thead>
            <tbody>
              {rows.map((r) => (
                <tr key={r.person} className="border-t border-ojo-line/30 align-top">
                  <td className="py-1 pr-2">
                    <Link
                      href={link(r.person)}
                      className="text-ojo-cream hover:text-ojo-gold"
                    >
                      {r.name}
                    </Link>
                    {r.tag && (
                      <span className="ml-1 text-xs text-ojo-muted">(…{r.tag})</span>
                    )}
                    <span className="ml-2 rounded-full border border-ojo-line/60 px-2 text-[10px] uppercase text-ojo-muted">
                      {t(`customers.kind.${r.kind}`)}
                    </span>
                    {r.frequent && (
                      <span className="ml-2 text-[10px] uppercase text-ojo-gold">
                        {t("customers.frequent")}
                      </span>
                    )}
                  </td>
                  <td className={TD_NUM}>{r.orders}</td>
                  <td className={TD_NUM}>{money(r.revenue)}</td>
                  <td className={TD_NUM}>{money(r.avg_ticket)}</td>
                  <td className={TD_NUM}>{formatNumber(r.per_month, locale)}</td>
                  <td className="py-1 pr-2">{formatDateKey(r.last_order, locale)}</td>
                  <td className="py-1 pr-2">
                    {weekday(r.weekday)}
                    {r.weekday_share !== null && (
                      <span className="text-xs text-ojo-muted">
                        {" "}
                        · {formatPercent(r.weekday_share, locale, 2, 0)}
                      </span>
                    )}
                    {r.hour !== null && (
                      <span className="text-xs text-ojo-muted"> · {r.hour}:00</span>
                    )}
                  </td>
                  <td className="py-1 pr-2 text-xs text-ojo-cream/80">
                    {r.top_items.map((i) => `${i.item} ×${i.units}`).join(" · ")}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </section>
  );
}
