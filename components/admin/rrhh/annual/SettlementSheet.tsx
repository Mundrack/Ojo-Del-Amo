import { useLocale, useTranslations } from "next-intl";
import { formatDateKey, formatMoney, formatNumber } from "@/lib/utils";
import type { TerminationDetail } from "@/lib/annual-pure";
import TerminationLinesTable from "@/components/admin/rrhh/annual/TerminationLinesTable";

/**
 * La liquidación de haberes y el borrador del acta de finiquito (G13), para
 * imprimir o guardar en PDF y firmar. La copia firmada y el comprobante de
 * pago se suben como documentos de la persona (G10). Dice «Borrador» hasta
 * que contabilidad la aprueba.
 */
export default function SettlementSheet({ data }: { data: TerminationDetail }) {
  const t = useTranslations("admin.hr.annual");
  const locale = useLocale();
  const x = data.termination;
  const s = x.snapshot;
  const draft = x.status === "draft" || x.status === "reviewed";
  return (
    <article
      className="card-elevated rounded-3xl p-6 md:p-8 text-sm text-ojo-cream/85 print:rounded-none print:text-black print:p-0"
      data-testid="settlement"
    >
      <header className="flex flex-wrap justify-between gap-4 border-b border-ojo-line pb-4 print:border-black/30">
        <div>
          <p className="font-display text-2xl text-ojo-cream print:text-black">
            {String(s.employer ?? "—")}
          </p>
          {s.ruc && <p className="text-xs">{t("ruc", { ruc: String(s.ruc) })}</p>}
        </div>
        <div className="text-right">
          <h2 className="font-display text-xl text-ojo-cream print:text-black">
            {t("settlement_title")}
          </h2>
          {draft && <p className="text-xs text-ojo-ember">{t("settlement_draft")}</p>}
          {x.status === "cancelled" && (
            <p className="text-sm font-medium text-ojo-ember">
              {t("settlement_cancelled", { reason: x.cancel_reason ?? "" })}
            </p>
          )}
        </div>
      </header>
      <dl className="grid grid-cols-2 gap-3 py-4 text-xs md:grid-cols-4">
        <div>
          <dt className="opacity-80">{t("person")}</dt>
          <dd>
            {String(s.first_names ?? "")} {String(s.last_names ?? "")}
          </dd>
        </div>
        <div>
          <dt className="opacity-80">{t("id_number")}</dt>
          <dd>{String(s.id_number ?? "")}</dd>
        </div>
        <div>
          <dt className="opacity-80">{t("position")}</dt>
          <dd>
            {String(s.position ?? "—")} · {String(s.branch ?? "—")}
          </dd>
        </div>
        <div>
          <dt className="opacity-80">{t("cause")}</dt>
          <dd>
            {t(`causes.${x.cause}`)}
            {x.cause_note && ` · ${x.cause_note}`}
          </dd>
        </div>
        <div>
          <dt className="opacity-80">{t("hired_on")}</dt>
          <dd>{formatDateKey(String(s.hired_on ?? x.service.from), locale)}</dd>
        </div>
        <div>
          <dt className="opacity-80">{t("terminated_on")}</dt>
          <dd>{formatDateKey(x.terminated_on, locale)}</dd>
        </div>
        <div>
          <dt className="opacity-80">{t("service")}</dt>
          <dd>
            {t("service_value", {
              years: formatNumber(Number(x.service.years_decimal), locale),
              days: x.service.days_360,
            })}
          </dd>
        </div>
        <div>
          <dt className="opacity-80">{t("reference")}</dt>
          <dd>{formatMoney(Number(x.reference_remuneration ?? 0), locale)}</dd>
        </div>
      </dl>
      <TerminationLinesTable
        lines={data.lines}
        incomeTotal={x.income_total}
        deductionTotal={x.deduction_total}
        net={x.net}
        printable
      />
      <ul className="mt-4 list-disc space-y-1 pl-5 text-xs">
        <li>{t("settlement_note_last_month")}</li>
        <li>
          {t("settlement_note_profit", {
            date: formatDateKey(data.profit_sharing_due, locale),
          })}
        </li>
        <li>
          {t("settlement_note_sut", {
            date: formatDateKey(data.finiquito_due_on, locale),
          })}
        </li>
        <li>{t("settlement_note_unpaid")}</li>
      </ul>
      <div className="mt-16 grid grid-cols-2 gap-10 text-center text-xs">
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
