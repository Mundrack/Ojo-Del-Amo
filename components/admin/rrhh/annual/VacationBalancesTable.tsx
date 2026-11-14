import { useLocale, useTranslations } from "next-intl";
import { formatDateKey, formatMoney, formatNumber } from "@/lib/utils";
import type { VacationBalancesOverview } from "@/lib/annual-pure";
import VacationYearsTable from "@/components/admin/rrhh/annual/VacationYearsTable";
import VacationSettlementForm from "@/components/admin/rrhh/annual/VacationSettlementForm";

/**
 * Los saldos de vacaciones de las fichas activas (G13, CT arts. 69-76):
 * días disponibles de los años completos y lo devengado del año en curso;
 * el valor en dinero, solo con permiso de nómina. Cada persona se abre para
 * ver sus años y, con hr.manage, fijar «al día hasta».
 */
export default function VacationBalancesTable({
  data,
  today,
}: {
  data: VacationBalancesOverview;
  today: string;
}) {
  const t = useTranslations("admin.hr.annual");
  const locale = useLocale();
  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-3"
      data-testid="vacation-balances"
    >
      <div>
        <h2 className="font-display text-xl text-ojo-cream">{t("vac_title")}</h2>
        <p className="text-xs text-ojo-cream/70">
          {t("vac_hint", { date: formatDateKey(data.on, locale) })}
        </p>
      </div>
      {data.balances.length === 0 ? (
        <p className="text-sm text-ojo-cream/70">{t("vac_empty")}</p>
      ) : (
        <ul className="divide-y divide-ojo-line/60 text-sm">
          {data.balances.map((b) => (
            <li key={b.employee_id}>
              <details className="py-3">
                <summary className="flex cursor-pointer flex-wrap items-center gap-x-4 gap-y-1 text-ojo-cream/85 hover:text-ojo-cream">
                  <span className="flex-1">
                    {b.last_names}, {b.first_names}
                    <span className="block text-xs text-ojo-cream/70">
                      {t("hired_on")} {formatDateKey(b.hired_on, locale)}
                    </span>
                  </span>
                  <span className="text-xs tabular-nums">
                    {t("vac_available", {
                      n: formatNumber(Number(b.balance.available_days ?? 0), locale),
                    })}
                    {" · "}
                    {t("vac_current", {
                      n: formatNumber(Number(b.balance.accrued_current ?? 0), locale),
                    })}
                    {data.can_pay &&
                      ` · ${formatMoney(
                        Number(b.balance.value_complete ?? 0) +
                          Number(b.balance.value_current ?? 0),
                        locale
                      )}`}
                  </span>
                  {b.balance.warnings.length > 0 && (
                    <span className="w-full text-xs text-ojo-ember">
                      {b.balance.warnings.join(" ")}
                    </span>
                  )}
                </summary>
                <div className="mt-3 space-y-3">
                  <VacationYearsTable balance={b.balance} />
                  {data.can_manage && (
                    <VacationSettlementForm
                      employeeId={b.employee_id}
                      settledUntil={b.balance.settled_until ?? null}
                      hiredOn={b.hired_on}
                      today={today}
                    />
                  )}
                </div>
              </details>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
