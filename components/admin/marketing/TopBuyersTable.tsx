import { getTranslations } from "next-intl/server";
import type { TopBuyersItem } from "@/lib/marketing-pure";
import TableScroll from "@/components/admin/TableScroll";

const TH = "py-1 pr-2 font-normal text-left text-xs text-ojo-muted";

/**
 * Los clientes que más compran cada plato (H19): los diez platos más
 * pedidos entre quienes dieron el consentimiento (o el plato o la categoría
 * de los filtros) con sus tres compradores.
 */
export default async function TopBuyersTable({ rows }: { rows: TopBuyersItem[] }) {
  const t = await getTranslations("admin.marketing.customers");
  return (
    <section className="card-elevated rounded-3xl p-5 md:p-6" data-testid="top-buyers">
      <h2 className="font-display text-xl text-ojo-cream">{t("buyers_title")}</h2>
      <p className="mt-1 text-xs text-ojo-muted">{t("buyers_hint")}</p>
      {rows.length === 0 ? (
        <p className="mt-4 text-sm text-ojo-cream/70">{t("empty")}</p>
      ) : (
        <TableScroll label={t("buyers_title")}>
          <table className="mt-4 w-full text-sm">
            <thead>
              <tr>
                <th className={TH}>{t("col_item")}</th>
                <th className={`${TH} text-right`}>{t("col_units")}</th>
                <th className={`${TH} text-right`}>{t("col_buyers")}</th>
                <th className={TH}>{t("col_top")}</th>
              </tr>
            </thead>
            <tbody>
              {rows.map((r) => (
                <tr
                  key={r.menu_item_id ?? r.item}
                  className="border-t border-ojo-line/30 align-top"
                >
                  <td className="py-1 pr-2 text-ojo-cream">{r.item}</td>
                  <td className="py-1 pr-2 text-right tabular-nums">{r.units}</td>
                  <td className="py-1 pr-2 text-right tabular-nums">{r.buyers}</td>
                  <td className="py-1 pr-2 text-xs text-ojo-cream/80">
                    {r.top
                      .map((b) => `${b.name}${b.tag ? ` (…${b.tag})` : ""} ×${b.units}`)
                      .join(" · ")}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </TableScroll>
      )}
    </section>
  );
}
