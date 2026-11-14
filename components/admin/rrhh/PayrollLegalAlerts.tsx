import { useLocale, useTranslations } from "next-intl";
import { formatDateKey } from "@/lib/utils";
import type { PayrollLegalAlert } from "@/lib/payroll-pure";

/**
 * Lo que el vigilante normativo (G08) avisa que falta para la nómina (el SBU
 * del año siguiente, la tabla del IR…): en cada negocio, aunque nadie mire
 * los avisos de GitHub. El valor lo carga el desarrollador en su consola.
 */
export default function PayrollLegalAlerts({ alerts }: { alerts: PayrollLegalAlert[] }) {
  const t = useTranslations("admin.hr.payroll");
  const locale = useLocale();
  if (alerts.length === 0) return null;
  return (
    <div
      role="alert"
      className="rounded-2xl border border-ojo-ember/60 p-4 space-y-2 text-sm"
      data-testid="payroll-legal-alerts"
    >
      <p className="text-ojo-ember">{t("legal_alerts_title")}</p>
      <ul className="space-y-1 text-ojo-cream/85">
        {alerts.map((a, i) => (
          <li key={`${a.title}-${i}`}>
            {a.title}
            {a.applies_from
              ? ` · ${t("legal_alerts_since", { date: formatDateKey(a.applies_from, locale) })}`
              : ""}
          </li>
        ))}
      </ul>
      <p className="text-xs text-ojo-cream/70">{t("legal_alerts_hint")}</p>
    </div>
  );
}
