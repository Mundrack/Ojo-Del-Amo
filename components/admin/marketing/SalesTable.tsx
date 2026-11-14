import { getLocale, getTranslations } from "next-intl/server";
import { formatMoney } from "@/lib/utils";
import { toCsv, type ItemSales } from "@/lib/marketing-pure";
import type { Sample } from "@/lib/marketing";
import CsvButton from "@/components/admin/CsvButton";

/**
 * Ranking de platos (H11): unidades, ingreso y pedidos; exporta a CSV. Desde
 * D86 cuenta por la fecha de venta (una reserva, el día de la reserva), como
 * Finanzas → Platos, y lo dice debajo del título.
 */
export default async function SalesTable({
  rows,
  sample,
  from,
  to,
}: {
  rows: ItemSales[];
  sample?: Sample;
  from: string;
  to: string;
}) {
  const t = await getTranslations("admin.marketing");
  const tc = await getTranslations("categories");
  const locale = await getLocale();
  const category = (key: string | null) => (key && tc.has(key) ? tc(key) : (key ?? "—"));
  const headers = [
    t("items.item"),
    t("items.category"),
    t("items.units"),
    t("items.revenue"),
    t("items.orders"),
  ];
  const csvRows = rows.map((r) => [
    r.name,
    category(r.category),
    r.units,
    r.revenue,
    r.orders,
  ]);
  return (
    <section className="card-elevated rounded-3xl p-5 md:p-6" data-testid="sales-table">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h2 className="font-display text-xl text-ojo-cream">{t("items.title")}</h2>
          {sample && (
            <p className="mt-1 text-xs text-ojo-muted">
              {t("sample", { orders: sample.orders ?? 0, days: sample.days ?? 0 })}
            </p>
          )}
          <p className="mt-1 text-xs text-ojo-muted" data-testid="items-date-note">
            {t("items.date_note")}
          </p>
        </div>
        <CsvButton
          filename={`platos-${from}-${to}.csv`}
          csv={toCsv(headers, csvRows)}
          disabled={csvRows.length === 0}
        />
      </div>
      {rows.length === 0 ? (
        <p className="mt-4 text-sm text-ojo-cream/70">{t("items.empty")}</p>
      ) : (
        <div className="mt-4 overflow-x-auto">
          <table className="w-full text-sm">
            <thead>
              <tr className="text-left text-[10px] tracking-[0.2em] uppercase text-ojo-muted">
                <th className="py-2 pr-3">{t("items.item")}</th>
                <th className="py-2 pr-3">{t("items.category")}</th>
                <th className="py-2 pr-3 text-right">{t("items.units")}</th>
                <th className="py-2 pr-3 text-right">{t("items.revenue")}</th>
                <th className="py-2 text-right">{t("items.orders")}</th>
              </tr>
            </thead>
            <tbody>
              {rows.map((r, i) => (
                <tr
                  key={r.menu_item_id ?? `${r.name}-${i}`}
                  className="border-t border-ojo-line/60"
                >
                  <td className="py-2 pr-3 text-ojo-cream">{r.name}</td>
                  <td className="py-2 pr-3 text-ojo-cream/70">{category(r.category)}</td>
                  <td className="py-2 pr-3 text-right text-ojo-cream">{r.units}</td>
                  <td className="py-2 pr-3 text-right text-ojo-cream">
                    {formatMoney(r.revenue, locale)}
                  </td>
                  <td className="py-2 text-right text-ojo-cream/70">{r.orders}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </section>
  );
}
