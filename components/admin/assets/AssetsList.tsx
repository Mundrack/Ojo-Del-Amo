import Link from "next/link";
import { getLocale, getTranslations } from "next-intl/server";
import { formatDateKey, formatMoney } from "@/lib/utils";
import type { AssetListData } from "@/lib/assets-pure";
import { BUTTON, CARD, TD_NUM, TH } from "@/components/admin/accounting/ui";

/** La lista de bienes (G15a): código, nombre, categoría, sucursal, costo, acumulado y valor neto. */
export default async function AssetsList({
  data,
  canManage,
}: {
  data: AssetListData;
  canManage: boolean;
}) {
  const t = await getTranslations("admin.assets.list");
  const locale = await getLocale();
  const money = (n: number) => formatMoney(Number(n), locale);
  return (
    <section className={`${CARD} space-y-3`} data-testid="assets-list">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h2 className="font-display text-xl text-ojo-cream">
          {t("title", { n: data.total })}
        </h2>
        {canManage && (
          <Link
            href="/admin/activos/bienes?nuevo=1"
            className={`${BUTTON} inline-flex items-center`}
          >
            {t("new")}
          </Link>
        )}
      </div>
      {data.truncated && <p className="text-xs text-ojo-gold">{t("truncated")}</p>}
      {data.assets.length === 0 ? (
        <p className="text-sm text-ojo-cream/70">{t("empty")}</p>
      ) : (
        <div className="overflow-x-auto">
          <table className="w-full text-sm">
            <thead className="text-xs text-ojo-cream/70">
              <tr>
                {/* El código («AF-0003») no se parte en el guion. */}
                <th className={`${TH} whitespace-nowrap`}>{t("col_code")}</th>
                <th className={TH}>{t("col_name")}</th>
                <th className={TH}>{t("col_category")}</th>
                <th className={TH}>{t("col_branch")}</th>
                <th className={TH}>{t("col_available")}</th>
                <th className={`${TH} text-right`}>{t("col_cost")}</th>
                <th className={`${TH} text-right`}>{t("col_accumulated")}</th>
                <th className={`${TH} text-right`}>{t("col_net")}</th>
              </tr>
            </thead>
            <tbody>
              {data.assets.map((a) => (
                <tr key={a.id} className="border-t border-ojo-line/30">
                  <td className="py-1 pr-2 whitespace-nowrap">
                    <Link
                      href={`/admin/activos/bienes/${a.id}`}
                      className="text-ojo-gold hover:underline"
                    >
                      {a.code}
                    </Link>
                  </td>
                  <td className="py-1 pr-2 text-ojo-cream">
                    {a.name}
                    {a.status === "disposed" && (
                      <span className="ml-2 rounded-full border border-ojo-line/60 px-2 text-xs text-ojo-cream/70">
                        {t("disposed_badge")}
                      </span>
                    )}
                    {a.parent_asset_id && (
                      <span className="ml-2 text-xs text-ojo-cream/70">
                        {t("component")}
                      </span>
                    )}
                  </td>
                  <td className="py-1 pr-2">{a.category}</td>
                  <td className="py-1 pr-2">{a.branch}</td>
                  <td className="py-1 pr-2">
                    {formatDateKey(a.available_for_use_on, locale)}
                  </td>
                  <td className={TD_NUM}>{money(a.cost)}</td>
                  <td className={TD_NUM}>{money(a.book_accumulated)}</td>
                  <td className={TD_NUM}>{money(a.net_value)}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </section>
  );
}
