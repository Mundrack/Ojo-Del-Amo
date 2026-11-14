import { useLocale, useTranslations } from "next-intl";
import { formatDateKey, formatMoney, formatNumber } from "@/lib/utils";
import type { VacationBalance } from "@/lib/annual-pure";

/**
 * El saldo de vacaciones por año de servicio (G13): días a los que tiene
 * derecho, devengados, gozados y sin gozar, y su valor solo si la base lo
 * devolvió (permiso de nómina o la propia persona).
 */
export default function VacationYearsTable({ balance }: { balance: VacationBalance }) {
  const t = useTranslations("admin.hr.annual");
  const locale = useLocale();
  const withValue = balance.years.some((y) => y.value !== undefined);
  if (balance.unavailable)
    return <p className="text-xs text-ojo-ember">{t("vac_unavailable")}</p>;
  if (balance.years.length === 0)
    return <p className="text-xs text-ojo-cream/70">{t("vac_none")}</p>;
  return (
    <div className="overflow-x-auto">
      <table className="w-full min-w-[32rem] text-xs">
        <thead className="text-left text-ojo-cream/70">
          <tr>
            <th scope="col" className="py-1 pr-2 font-normal">
              {t("vac_year")}
            </th>
            <th scope="col" className="py-1 pr-2 font-normal">
              {t("vac_entitled")}
            </th>
            <th scope="col" className="py-1 pr-2 font-normal">
              {t("vac_accrued")}
            </th>
            <th scope="col" className="py-1 pr-2 font-normal">
              {t("vac_taken")}
            </th>
            <th scope="col" className="py-1 pr-2 font-normal">
              {t("vac_unused")}
            </th>
            {withValue && (
              <th scope="col" className="py-1 text-right font-normal">
                {t("vac_value")}
              </th>
            )}
          </tr>
        </thead>
        <tbody>
          {balance.years.map((y) => (
            <tr key={y.year} className="border-t border-ojo-line/40">
              <td className="py-1 pr-2">
                {t("vac_year_label", { n: y.year })}
                <span className="block text-ojo-cream/70">
                  {formatDateKey(y.from, locale)} – {formatDateKey(y.to, locale)}
                  {!y.complete && ` · ${t("vac_in_progress")}`}
                  {y.settled && ` · ${t("vac_settled")}`}
                  {y.minor && ` · ${t("vac_minor")}`}
                </span>
              </td>
              <td className="py-1 pr-2 tabular-nums">
                {formatNumber(Number(y.entitled), locale)}
              </td>
              <td className="py-1 pr-2 tabular-nums">
                {formatNumber(Number(y.accrued), locale)}
              </td>
              <td className="py-1 pr-2 tabular-nums">
                {formatNumber(Number(y.taken), locale)}
              </td>
              <td className="py-1 pr-2 tabular-nums">
                {formatNumber(Number(y.unused), locale)}
              </td>
              {withValue && (
                <td className="py-1 text-right tabular-nums">
                  {formatMoney(Number(y.value ?? 0), locale)}
                </td>
              )}
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}
