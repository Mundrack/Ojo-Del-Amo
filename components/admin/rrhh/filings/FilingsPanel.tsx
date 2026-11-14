import Link from "next/link";
import { useLocale, useTranslations } from "next-intl";
import { ChevronLeft, ChevronRight } from "lucide-react";
import { formatMoney } from "@/lib/utils";
import { formatPeriod } from "@/lib/payroll-pure";
import {
  type ComplianceOverview,
  type FilingDetail,
  type FilingKind,
  type FilingsList,
  type FilingsView,
} from "@/lib/compliance-pure";
import { ANNUAL_FILING_KINDS, filingHref } from "@/lib/tax-filings-pure";
import FilingCalculateForm from "@/components/admin/rrhh/filings/FilingCalculateForm";
import FilingDetailView from "@/components/admin/rrhh/filings/FilingDetailView";

/** La suma principal de cada declaración en la lista. */
const MAIN_TOTAL: Record<FilingKind, string> = {
  sri_withholding: "income_tax",
  iess_contributions: "contributions",
  sri_rdep: "withheld",
  mdt_d13_registration: "amount",
  mdt_d14_registration: "amount",
  mdt_profit_sharing_registration: "amount",
};

/**
 * El 103 o la planilla del IESS (G14a): calcular un periodo, la lista del
 * año con su estado y versión, y la declaración elegida con sus filas, sus
 * cuatro ojos y su comprobante.
 */
export default function FilingsPanel({
  overview,
  kind,
  view,
  list,
  detail,
  year,
  presetMonth,
  presetMonthFromUrl,
  presetEntity,
  presetRegion,
}: {
  overview: ComplianceOverview;
  kind: FilingKind;
  view: FilingsView;
  list: FilingsList;
  detail: FilingDetail | null;
  year: number;
  presetMonth: string;
  /** D110: el mes vino en la dirección (`periodo`) y no es el mes anterior al de hoy. */
  presetMonthFromUrl: boolean;
  presetEntity: string | null;
  /** El D14 que llega del calendario trae su región. */
  presetRegion: string | null;
}) {
  const t = useTranslations("admin.hr.filings");
  const locale = useLocale();
  const href = (y: number) => filingHref(view, y, kind);
  return (
    <div className="space-y-6" data-testid="filings-panel" data-kind={kind}>
      <section className="card-elevated rounded-3xl p-5 md:p-6 space-y-4">
        <div className="flex flex-wrap items-center gap-3">
          <h2 className="font-display text-2xl text-ojo-cream">{t(`kinds.${kind}`)}</h2>
          <Link
            href={href(year - 1)}
            aria-label={t("prev_year")}
            className="rounded-full border border-ojo-line p-2 text-ojo-cream/80"
          >
            <ChevronLeft className="h-4 w-4" aria-hidden />
          </Link>
          <span className="tabular-nums text-ojo-cream">{year}</span>
          <Link
            href={href(year + 1)}
            aria-label={t("next_year")}
            className="rounded-full border border-ojo-line p-2 text-ojo-cream/80"
          >
            <ChevronRight className="h-4 w-4" aria-hidden />
          </Link>
        </div>
        <p className="text-sm text-ojo-cream/70">{t(`help.${kind}`)}</p>
        {list.can_review && (
          <FilingCalculateForm
            kind={kind}
            view={view}
            year={year}
            entities={overview.entities}
            presetMonth={presetMonth}
            presetMonthFromUrl={presetMonthFromUrl}
            presetEntity={presetEntity}
            presetRegion={presetRegion}
          />
        )}
        {list.filings.length === 0 ? (
          <p className="text-sm text-ojo-cream/70">{t("no_filings")}</p>
        ) : (
          <ul className="divide-y divide-ojo-line/50 text-sm" data-testid="filings-list">
            {list.filings.map((f) => (
              <li
                key={f.id}
                className="flex flex-wrap items-center justify-between gap-2 py-2"
              >
                <Link
                  href={filingHref(view, year, kind, f.id)}
                  aria-current={detail?.filing.id === f.id ? "page" : undefined}
                  className="text-ojo-gold underline"
                >
                  {ANNUAL_FILING_KINDS.includes(kind)
                    ? f.period_end.slice(0, 4)
                    : formatPeriod(f.period_start, locale)}
                  {!ANNUAL_FILING_KINDS.includes(kind) &&
                    f.period_end.slice(0, 7) !== f.period_start.slice(0, 7) &&
                    ` – ${formatPeriod(f.period_end, locale)}`}
                  {f.region && ` · ${t(`regions.${f.region}`)}`}
                  {overview.entities.length > 1 && ` · ${f.legal_name}`}
                  {f.version > 1 && ` · ${t("version", { version: f.version })}`}
                </Link>
                <span className="text-xs text-ojo-cream/80">
                  {t(`filing_status.${f.status}`)}
                  {f.superseded && ` · ${t("superseded")}`}
                  {f.correction_in_progress && ` · ${t("correction_in_progress")}`}
                  {" · "}
                  {formatMoney(Number(f.totals[MAIN_TOTAL[kind]] ?? 0), locale)}
                </span>
              </li>
            ))}
          </ul>
        )}
      </section>
      {detail && (
        <FilingDetailView
          key={detail.filing.id}
          data={detail}
          today={overview.today}
          isOwner={overview.is_owner}
          view={view}
        />
      )}
    </div>
  );
}
