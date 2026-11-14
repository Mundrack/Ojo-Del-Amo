import { useLocale, useTranslations } from "next-intl";
import { formatDateKey, formatMoney } from "@/lib/utils";
import { sourceLabel, type EntrySource } from "@/lib/accounting-auto-pure";
import { TD_NUM, TH } from "@/components/admin/accounting/ui";

/**
 * Los orígenes de un asiento automático (G16b): qué pedido, movimiento de
 * caja, compra, gasto o nómina lo formó, con lo que cada uno aportó. Sin
 * datos personales: el pedido se nombra por su código corto.
 */
export default function EntrySourcesList({
  sources,
  total,
}: {
  sources: EntrySource[];
  total: number;
}) {
  const t = useTranslations("admin.accounting.detail");
  const tg = useTranslations("admin.accounting.generate");
  const locale = useLocale();
  const money = (n: number) => (Number(n) > 0 ? formatMoney(Number(n), locale) : "");
  if (sources.length === 0) return null;
  return (
    <div className="space-y-2" data-testid="accounting-sources">
      <h3 className="text-sm text-ojo-cream">
        {t("sources_title")}{" "}
        <span className="text-ojo-cream/70">
          {t("sources_count", { shown: sources.length, total })}
        </span>
      </h3>
      <div className="overflow-x-auto">
        <table className="w-full min-w-[32rem] text-xs">
          <thead className="text-ojo-cream/70">
            <tr>
              <th scope="col" className={TH}>
                {t("source_type")}
              </th>
              <th scope="col" className={TH}>
                {t("source_detail")}
              </th>
              <th scope="col" className={TH}>
                {t("source_date")}
              </th>
              <th scope="col" className={`${TH} text-right`}>
                {t("debit")}
              </th>
              <th scope="col" className={`${TH} text-right`}>
                {t("credit")}
              </th>
            </tr>
          </thead>
          <tbody>
            {sources.map((s) => (
              <tr
                key={`${s.source_type}-${s.source_id}-${s.revision}`}
                className="border-t border-ojo-line/40"
              >
                <td className="py-1 pr-2">{tg(`source_types.${s.source_type}`)}</td>
                <td className="py-1 pr-2 text-ojo-cream/80">
                  {sourceLabel(s, locale) || "—"}
                </td>
                <td className="py-1 pr-2">{formatDateKey(s.effective_date, locale)}</td>
                <td className={TD_NUM}>{money(s.debit)}</td>
                <td className={TD_NUM}>{money(s.credit)}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </div>
  );
}
