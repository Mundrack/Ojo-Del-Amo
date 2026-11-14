import { useLocale, useTranslations } from "next-intl";
import { formatDateKey, formatMoney, formatNumber } from "@/lib/utils";
import { formatPeriod, type PayrollSlip } from "@/lib/payroll-pure";
import { lineHours } from "@/lib/payroll-view-pure";

/**
 * El rol de pagos de una persona para imprimir o guardar en PDF (G12), con
 * los rubros como los nombra la ley y, junto a cada rubro de horas, cuántas
 * se pagaron (F-301, D99: las mismas del rol general). En pantalla se ve como
 * el resto del panel; al imprimir, en blanco y una hoja por persona (la
 * tarjeta pierde fondo, borde y sombra en `app/globals.css`).
 */
export default function PayslipSheet({
  slip,
  period,
  draft,
}: {
  slip: PayrollSlip;
  period: string;
  draft: boolean;
}) {
  const t = useTranslations("admin.hr.payroll");
  const locale = useLocale();
  const s = slip.snapshot;
  const money = (n: number) => formatMoney(Number(n), locale);
  const lines = (side: "income" | "deduction") =>
    slip.lines.filter((l) => l.side === side);

  return (
    <article
      className="card-elevated rounded-3xl p-6 md:p-8 text-sm text-ojo-cream/85 break-after-page print:rounded-none print:text-black print:p-0"
      data-testid="payslip"
    >
      <header className="flex flex-wrap justify-between gap-4 border-b border-ojo-line pb-4 print:border-black/30">
        <div>
          <p className="font-display text-2xl text-ojo-cream print:text-black">
            {s.employer ?? "—"}
          </p>
          {s.ruc && <p className="text-xs">{t("ruc", { ruc: s.ruc })}</p>}
        </div>
        <div className="text-right">
          <h2 className="font-display text-xl text-ojo-cream print:text-black">
            {t("payslip_title")}
          </h2>
          <p className="first-letter:uppercase">{formatPeriod(period, locale)}</p>
          {draft && <p className="text-xs text-ojo-ember">{t("payslip_draft")}</p>}
        </div>
      </header>
      <dl className="grid grid-cols-2 md:grid-cols-4 gap-3 py-4 text-xs">
        <div>
          <dt className="opacity-80">{t("person")}</dt>
          <dd>
            {s.first_names} {s.last_names}
          </dd>
        </div>
        <div>
          <dt className="opacity-80">{t("id_number")}</dt>
          <dd>{s.id_number}</dd>
        </div>
        <div>
          <dt className="opacity-80">{t("position")}</dt>
          <dd>
            {s.position ?? "—"} · {s.branch ?? "—"}
          </dd>
        </div>
        <div>
          <dt className="opacity-80">{t("hired_on")}</dt>
          <dd>{formatDateKey(s.hired_on, locale)}</dd>
        </div>
        <div>
          <dt className="opacity-80">{t("base_salary")}</dt>
          <dd>{money(s.base_salary)}</dd>
        </div>
        <div>
          <dt className="opacity-80">{t("days")}</dt>
          <dd>{formatNumber(Number(slip.paid_days), locale)}</dd>
        </div>
      </dl>
      <div className="grid gap-6 md:grid-cols-2 print:grid-cols-2">
        {(["income", "deduction"] as const).map((side) => (
          <table key={side} className="w-full text-xs self-start">
            <caption className="text-left pb-1 opacity-80">{t(`sides.${side}`)}</caption>
            <tbody>
              {lines(side).map((l) => {
                const hours = lineHours(l);
                return (
                  <tr
                    key={l.concept}
                    className="border-b border-ojo-line/40 print:border-black/15"
                  >
                    <td className="py-1 pr-2">
                      {t(`concepts.${l.concept}`)}
                      {hours !== null && (
                        <span className="ml-1 opacity-80">
                          · {t("hours", { n: formatNumber(hours, locale) })}
                        </span>
                      )}
                    </td>
                    <td className="py-1 text-right tabular-nums">{money(l.amount)}</td>
                  </tr>
                );
              })}
              <tr className="font-medium">
                <td className="py-1 pr-2">
                  {t(side === "income" ? "income_total" : "deduction_total")}
                </td>
                <td className="py-1 text-right tabular-nums">
                  {money(side === "income" ? slip.income_total : slip.deduction_total)}
                </td>
              </tr>
            </tbody>
          </table>
        ))}
      </div>
      <p className="mt-4 text-right font-display text-xl text-ojo-cream print:text-black">
        {t("net_to_pay")}: {money(slip.net)}
      </p>
      <div className="mt-16 grid grid-cols-2 gap-10 text-xs text-center">
        <p className="border-t border-ojo-line pt-2 print:border-black/50">
          {t("sign_employer")}
        </p>
        <p className="border-t border-ojo-line pt-2 print:border-black/50">
          {t("sign_employee")}
        </p>
      </div>
    </article>
  );
}
