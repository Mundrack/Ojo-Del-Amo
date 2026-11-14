import { useLocale, useTranslations } from "next-intl";
import { formatMoney, formatNumber } from "@/lib/utils";
import type { ProfitSharingDetail as Detail } from "@/lib/annual-pure";
import { provisionalKeys } from "@/lib/payroll-pure";
import ProfitSharingActions from "@/components/admin/rrhh/annual/ProfitSharingActions";
import LegalNoticesBox from "@/components/admin/rrhh/LegalNoticesBox";

/**
 * Unas utilidades con su reparto (G13): la utilidad líquida y su fuente, el
 * 15 % (10 % por días y 5 % por cargas), el salario digno con su tope y, por
 * persona, los días, las cargas, lo que le toca y la compensación.
 */
export default function ProfitSharingDetail({
  data,
  today,
}: {
  data: Detail;
  today: string;
}) {
  const t = useTranslations("admin.hr.annual");
  const locale = useLocale();
  const r = data.run;
  const money = (n: number | null) => formatMoney(Number(n ?? 0), locale);
  const provisional = provisionalKeys(r.params).map((k) => data.param_labels[k] ?? k);
  const head = "py-1 pr-2 font-normal";
  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-4"
      data-testid="profit-detail"
    >
      <div>
        <h2 className="font-display text-2xl text-ojo-cream">
          {data.legal_name} · {r.fiscal_year}
        </h2>
        <p className="text-sm text-ojo-cream/70">
          {t(`status.${r.status}`)} · {t("ps_base")} {money(r.profit_base)} ·{" "}
          {r.profit_source_note}
        </p>
      </div>
      <dl className="grid grid-cols-2 gap-3 text-xs md:grid-cols-4">
        <div>
          <dt className="text-ojo-cream/70">{t("ps_participation")}</dt>
          <dd>{money(r.participation_total)}</dd>
        </div>
        <div>
          <dt className="text-ojo-cream/70">{t("ps_pool_days")}</dt>
          <dd>{money(r.pool_days)}</dd>
        </div>
        <div>
          <dt className="text-ojo-cream/70">{t("ps_pool_dependents")}</dt>
          <dd>{money(r.pool_dependents)}</dd>
        </div>
        <div>
          <dt className="text-ojo-cream/70">{t("ps_dignified")}</dt>
          <dd>
            {r.dignified_wage === null
              ? t("ps_dignified_missing")
              : `${money(r.dignified_total)} · ${t("ps_cap", { cap: money(r.dignified_cap) })}`}
          </dd>
        </div>
      </dl>
      {r.fiscal_year >= Number(today.slice(0, 4)) && (
        <p className="rounded-2xl border border-ojo-gold/50 p-3 text-xs text-ojo-gold">
          {t("ps_simulation")}
        </p>
      )}
      <LegalNoticesBox
        notices={data.pending_notices}
        canReview={data.can_review}
        canApprove={data.can_approve}
      />
      {data.stale && (
        <p className="rounded-2xl border border-ojo-ember/50 p-3 text-xs text-ojo-ember">
          {t("stale")}
        </p>
      )}
      {[...r.warnings, ...r.notes].length > 0 && (
        <ul className="space-y-1 text-xs text-ojo-ember">
          {[...r.warnings, ...r.notes].map((w, i) => (
            <li key={`${i}-${w}`}>{w}</li>
          ))}
        </ul>
      )}
      {provisional.length > 0 && (
        <p className="text-xs text-ojo-ember">
          {t("provisional", { keys: provisional.join(", ") })}
        </p>
      )}
      {data.lines.length > 0 && (
        <div className="overflow-x-auto">
          <table className="w-full min-w-[48rem] text-xs" data-testid="profit-lines">
            <thead className="text-left text-ojo-cream/70">
              <tr>
                <th scope="col" className={head}>
                  {t("person")}
                </th>
                <th scope="col" className={head}>
                  {t("ps_days")}
                </th>
                <th scope="col" className={head}>
                  {t("ps_dependents")}
                </th>
                <th scope="col" className={head}>
                  {t("ps_share_days")}
                </th>
                <th scope="col" className={head}>
                  {t("ps_share_dependents")}
                </th>
                <th scope="col" className={head}>
                  {t("ps_sd_target")}
                </th>
                <th scope="col" className={head}>
                  {t("ps_sd_income")}
                </th>
                <th scope="col" className={head}>
                  {t("ps_sd_compensation")}
                </th>
                <th scope="col" className="py-1 text-right font-normal">
                  {t("net")}
                </th>
              </tr>
            </thead>
            <tbody>
              {data.lines.map((l) => (
                <tr key={l.id} className="border-t border-ojo-line/40">
                  <td className="py-1 pr-2">
                    {String(l.snapshot.last_names ?? "")},{" "}
                    {String(l.snapshot.first_names ?? "")}
                  </td>
                  <td className="py-1 pr-2 tabular-nums">
                    {formatNumber(Number(l.days_worked), locale)}
                    {Number(l.days_effective) !== Number(l.days_worked) &&
                      ` (${formatNumber(Number(l.days_effective), locale)})`}
                  </td>
                  <td className="py-1 pr-2 tabular-nums">{l.dependents}</td>
                  <td className="py-1 pr-2 tabular-nums">{money(l.share_days)}</td>
                  <td className="py-1 pr-2 tabular-nums">{money(l.share_dependents)}</td>
                  <td className="py-1 pr-2 tabular-nums">{money(l.sd_target)}</td>
                  <td className="py-1 pr-2 tabular-nums">{money(l.sd_income)}</td>
                  <td className="py-1 pr-2 tabular-nums">{money(l.sd_compensation)}</td>
                  <td className="py-1 text-right tabular-nums">{money(l.net_to_pay)}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
      <ProfitSharingActions data={data} today={today} />
    </section>
  );
}
