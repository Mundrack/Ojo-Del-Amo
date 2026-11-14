import Link from "next/link";
import { useLocale, useTranslations } from "next-intl";
import { Printer } from "lucide-react";
import { formatDateKey, formatMoney, formatNumber } from "@/lib/utils";
import { formatPeriod, provisionalKeys } from "@/lib/payroll-pure";
import type { TerminationDetail as Detail } from "@/lib/annual-pure";
import TerminationLinesTable from "@/components/admin/rrhh/annual/TerminationLinesTable";
import TerminationLinesPanel from "@/components/admin/rrhh/annual/TerminationLinesPanel";
import TerminationActions from "@/components/admin/rrhh/annual/TerminationActions";
import TerminationFacts from "@/components/admin/rrhh/annual/TerminationFacts";
import LegalNoticesBox from "@/components/admin/rrhh/LegalNoticesBox";

/**
 * Una salida con su liquidación (G13): la persona, el tiempo de servicio,
 * la remuneración de referencia, los rubros con su fórmula, los avisos, la
 * nómina del último mes, el acta y el comprobante (G10) y la cuenta del
 * panel. Las acciones van en TerminationActions.
 */
export default function TerminationDetail({
  data,
  today,
}: {
  data: Detail;
  today: string;
}) {
  const t = useTranslations("admin.hr.annual");
  const locale = useLocale();
  const x = data.termination;
  const s = x.snapshot;
  const provisional = provisionalKeys(x.params).map((k) => data.param_labels[k] ?? k);
  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-4"
      data-testid="termination-detail"
    >
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div>
          <h2 className="font-display text-2xl text-ojo-cream">
            {String(s.first_names ?? "")} {String(s.last_names ?? "")}
          </h2>
          <p className="text-sm text-ojo-cream/70">
            {t(`causes.${x.cause}`)} · {formatDateKey(x.terminated_on, locale)} ·{" "}
            {t(`status.${x.status}`)}
          </p>
        </div>
        {x.status !== "cancelled" && (
          <Link
            href={`/admin/rrhh/anual/finiquito?salida=${x.id}`}
            className="inline-flex items-center gap-1.5 text-xs text-ojo-gold"
          >
            <Printer className="w-4 h-4" /> {t("print")}
          </Link>
        )}
      </div>
      <dl className="grid grid-cols-2 gap-3 text-xs md:grid-cols-4">
        <div>
          <dt className="text-ojo-cream/70">{t("hired_on")}</dt>
          <dd>{formatDateKey(String(s.hired_on ?? x.service.from), locale)}</dd>
        </div>
        <div>
          <dt className="text-ojo-cream/70">{t("service")}</dt>
          <dd>
            {t("service_value", {
              years: formatNumber(Number(x.service.years_decimal), locale),
              days: x.service.days_360,
            })}
          </dd>
        </div>
        <div>
          <dt className="text-ojo-cream/70">{t("reference")}</dt>
          <dd>
            {formatMoney(Number(x.reference_remuneration ?? 0), locale)} ·{" "}
            {t(`reference_source.${x.reference_source ?? "record"}`)}
          </dd>
        </div>
        {x.cause === "disability_dismissal" && (
          <div>
            <dt className="text-ojo-cream/70">{t("best")}</dt>
            <dd>{formatMoney(Number(x.best_remuneration ?? 0), locale)}</dd>
          </div>
        )}
      </dl>
      <TerminationFacts termination={x} />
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
      {[...x.warnings, ...x.notes].length > 0 && (
        <ul className="space-y-1 text-xs text-ojo-ember">
          {[...x.warnings, ...x.notes].map((w, i) => (
            <li key={`${i}-${w}`}>{w}</li>
          ))}
        </ul>
      )}
      {provisional.length > 0 && (
        <p className="text-xs text-ojo-ember">
          {t("provisional", { keys: provisional.join(", ") })}
        </p>
      )}
      <TerminationLinesTable
        lines={data.lines}
        incomeTotal={x.income_total}
        deductionTotal={x.deduction_total}
        net={x.net}
      />
      {x.status === "draft" && data.can_review && (
        <TerminationLinesPanel terminationId={x.id} lines={data.lines} />
      )}
      <div className="grid gap-3 border-t border-ojo-line/60 pt-3 text-xs text-ojo-cream/80 md:grid-cols-3">
        <p>
          {data.last_payroll
            ? t("last_payroll", {
                period: formatPeriod(data.last_payroll.period, locale),
                status: t(`payroll_status.${data.last_payroll.status}`),
              })
            : t("last_payroll_missing")}{" "}
          {data.last_payroll && (
            <Link
              className="text-ojo-gold"
              href={`/admin/rrhh/nomina?nomina=${data.last_payroll.run_id}`}
            >
              {t("open")}
            </Link>
          )}
        </p>
        <p>
          {data.documents.length === 0
            ? t("documents_missing")
            : t("documents_count", { n: data.documents.length })}{" "}
          <Link
            className="text-ojo-gold"
            href={`/admin/rrhh/documentos?empleado=${x.employee_id}`}
          >
            {t("upload_documents")}
          </Link>
        </p>
        {data.account?.linked && data.account.status !== "terminated" && (
          <p>
            {t("account_active")}{" "}
            {data.account.can_terminate && (
              <Link className="text-ojo-gold" href="/admin/gerencia/personal">
                {t("account_close")}
              </Link>
            )}
          </p>
        )}
      </div>
      <TerminationActions data={data} today={today} />
    </section>
  );
}
