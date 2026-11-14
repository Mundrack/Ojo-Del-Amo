import Link from "next/link";
import { useLocale, useTranslations } from "next-intl";
import { formatDateKey, formatMoney } from "@/lib/utils";
import { formatPeriod } from "@/lib/payroll-pure";
import type { FilingDetail, FilingsView } from "@/lib/compliance-pure";
import { CERTIFICATE_STATUSES, FILING_TOTALS, filingHref } from "@/lib/tax-filings-pure";
import PrintButton from "@/components/admin/PrintButton";
import FilingActions from "@/components/admin/rrhh/filings/FilingActions";
import FilingRowsTable from "@/components/admin/rrhh/filings/FilingRowsTable";
import ReceiptLinks from "@/components/admin/rrhh/filings/ReceiptLinks";

/**
 * Una declaración (G14a): su periodo, su estado y versión, lo que impide
 * avanzar y los avisos (tal como los dice la base), las sumas que se copian
 * en el portal, lo que dijo el comprobante y la diferencia, las filas por
 * persona y lo que se puede hacer según el estado y el permiso.
 */
export default function FilingDetailView({
  data,
  today,
  isOwner,
  view,
}: {
  data: FilingDetail;
  today: string;
  isOwner: boolean;
  view: FilingsView;
}) {
  const t = useTranslations("admin.hr.filings");
  const locale = useLocale();
  const f = data.filing;
  const money = (n: number | undefined) => formatMoney(Number(n ?? 0), locale);
  const period =
    f.period_end.slice(0, 7) === f.period_start.slice(0, 7)
      ? formatPeriod(f.period_start, locale)
      : `${formatPeriod(f.period_start, locale)} – ${formatPeriod(f.period_end, locale)}`;
  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-4"
      data-testid="filing-detail"
    >
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div>
          <h2 className="font-display text-2xl text-ojo-cream">
            {t(`kinds.${f.kind}`)} · {period}
          </h2>
          <p className="text-sm text-ojo-cream/70">
            {f.legal_name}
            {f.ruc && ` · ${f.ruc}`} · {t("version", { version: f.version })} ·{" "}
            {t(`filing_status.${f.status}`)}
          </p>
          {f.correction_reason && (
            <p className="text-xs text-ojo-cream/70">
              {t("correction_of", { reason: f.correction_reason })}
            </p>
          )}
        </div>
        <PrintButton label={t("print")} />
      </div>
      {data.versions.length > 1 && (
        <p className="text-xs text-ojo-cream/70" data-testid="filing-versions">
          {data.versions.map((v, i) => (
            <span key={v.id}>
              {i > 0 && " · "}
              {v.id === f.id ? (
                <strong>{t("version", { version: v.version })}</strong>
              ) : (
                <Link
                  href={filingHref(view, f.period_end.slice(0, 4), f.kind, v.id)}
                  className="text-ojo-gold underline"
                >
                  {t("version", { version: v.version })}
                </Link>
              )}{" "}
              ({t(`filing_status.${v.status}`)})
            </span>
          ))}
        </p>
      )}
      {f.stale && (
        <p className="rounded-2xl border border-ojo-ember/50 p-3 text-xs text-ojo-ember">
          {t("stale")}
        </p>
      )}
      {f.blockers.length > 0 && (
        <ul className="space-y-1 text-xs text-ojo-ember" aria-label={t("blockers")}>
          {f.blockers.map((b, i) => (
            <li key={`${i}-${b}`}>{b}</li>
          ))}
        </ul>
      )}
      {f.warnings.length > 0 && (
        <ul className="space-y-1 text-xs text-ojo-gold" aria-label={t("warnings")}>
          {f.warnings.map((w, i) => (
            <li key={`${i}-${w}`}>{w}</li>
          ))}
        </ul>
      )}
      <dl
        className="grid grid-cols-2 gap-3 text-xs md:grid-cols-4"
        data-testid="filing-totals"
      >
        <div>
          <dt className="text-ojo-cream/70">{t("amounts.employees")}</dt>
          <dd className="tabular-nums">{f.totals.employees ?? 0}</dd>
        </div>
        {FILING_TOTALS[f.kind].map((k) => (
          <div key={k}>
            <dt className="text-ojo-cream/70">{t(`amounts.${k}`)}</dt>
            <dd className="tabular-nums">{money(f.totals[k])}</dd>
          </div>
        ))}
      </dl>
      {(f.status === "filed" || f.status === "closed") && (
        <div className="rounded-2xl border border-ojo-line/50 p-3 text-xs text-ojo-cream/80 space-y-1">
          <p>
            {t("filed_line", {
              date: f.filed_on ? formatDateKey(f.filed_on, locale) : "",
              reference: f.filed_reference ?? "",
            })}
          </p>
          {Object.keys(f.declared).length > 0 && (
            <p>
              {t("declared_line", {
                contributions: money(f.declared.contributions),
                funds: money(f.declared.reserve_funds),
                diff: money(f.differences.contributions),
                diff_funds: money(f.differences.reserve_funds),
              })}
            </p>
          )}
          {f.filed_note && <p>{f.filed_note}</p>}
        </div>
      )}
      <FilingRowsTable
        kind={f.kind}
        rows={data.rows}
        certificateYear={
          f.kind === "sri_rdep" && CERTIFICATE_STATUSES.includes(f.status)
            ? Number(f.period_end.slice(0, 4))
            : null
        }
      />
      <div className="text-xs">
        <ReceiptLinks receipts={data.receipts} isOwner={isOwner} />
      </div>
      <FilingActions data={data} today={today} view={view} />
    </section>
  );
}
