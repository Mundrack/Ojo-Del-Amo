import { useLocale, useTranslations } from "next-intl";
import { formatNumber } from "@/lib/utils";
import type { VacationBalance } from "@/lib/annual-pure";
import VacationYearsTable from "@/components/admin/rrhh/annual/VacationYearsTable";

/** Mi ficha (G13): mi saldo de vacaciones por año de servicio. */
export default function MyVacationCard({ balance }: { balance: VacationBalance }) {
  const t = useTranslations("admin.hr.annual");
  const locale = useLocale();
  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-3"
      data-testid="my-vacations"
    >
      <h2 className="font-display text-xl text-ojo-cream">{t("my_vacations")}</h2>
      {!balance.unavailable && (
        <p className="text-sm text-ojo-cream/85">
          {t("vac_available", {
            n: formatNumber(Number(balance.available_days ?? 0), locale),
          })}
          {" · "}
          {t("vac_current", {
            n: formatNumber(Number(balance.accrued_current ?? 0), locale),
          })}
        </p>
      )}
      {balance.warnings.length > 0 && (
        <ul className="space-y-1 text-xs text-ojo-ember">
          {balance.warnings.map((w) => (
            <li key={w}>{w}</li>
          ))}
        </ul>
      )}
      <VacationYearsTable balance={balance} />
    </section>
  );
}
