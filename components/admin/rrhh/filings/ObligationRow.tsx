import Link from "next/link";
import { useLocale, useTranslations } from "next-intl";
import { cn, formatDateKey } from "@/lib/utils";
import {
  EVENT_KINDS,
  provisionalDate,
  urgencyOf,
  type Obligation,
} from "@/lib/compliance-pure";
import { ANNUAL_FILING_KINDS, filingHref } from "@/lib/tax-filings-pure";
import ObligationActions from "@/components/admin/rrhh/filings/ObligationActions";
import ReceiptLinks from "@/components/admin/rrhh/filings/ReceiptLinks";

const FILING_VIEW: Record<string, string> = {
  sri_withholding: "retenciones",
  iess_contributions: "iess",
  sri_rdep: "rdep",
  mdt_d13_registration: "salarios",
  mdt_d14_registration: "salarios",
  mdt_profit_sharing_registration: "salarios",
};

/**
 * El enlace a la declaración de una obligación: lo anual se lista por el año
 * en que termina su periodo, con su registro y su región (revisión de G14b,
 * critic-2).
 */
function obligationHref(o: Obligation, view: string): string {
  const year = (
    ANNUAL_FILING_KINDS.includes(o.kind) ? o.period_end : o.period_start
  ).slice(0, 4);
  return (
    `${filingHref(view, year, o.kind)}&periodo=${o.period_start.slice(0, 7)}` +
    `&ruc=${o.legal_entity_id}${o.region ? `&region=${o.region}` : ""}`
  );
}

/**
 * Una obligación del calendario: qué es, de quién (el RUC o la persona de
 * un evento), hasta cuándo (o la ventana del ministerio), cómo salió la
 * fecha, su estado y lo que se puede hacer con ella.
 */
export default function ObligationRow({
  o,
  today,
  showEntity,
  isOwner,
}: {
  o: Obligation;
  today: string;
  showEntity: boolean;
  isOwner: boolean;
}) {
  const t = useTranslations("admin.hr.filings");
  const locale = useLocale();
  const date = (d: string) => formatDateKey(d, locale);
  const urgency = urgencyOf(o);
  const filingView = FILING_VIEW[o.kind];
  return (
    <li
      className={cn(
        "rounded-2xl border p-3 space-y-2",
        urgency === "overdue"
          ? "border-ojo-ember/60"
          : urgency === "soon"
            ? "border-ojo-gold/50"
            : "border-ojo-line/50"
      )}
      data-testid="obligation"
      data-kind={o.kind}
      data-status={o.status}
    >
      <div className="flex flex-wrap items-baseline justify-between gap-2">
        <div>
          <p className="text-sm text-ojo-cream">
            {t(`kinds.${o.kind}`)}
            {o.employee_name && (
              <span className="text-ojo-cream/80"> · {o.employee_name}</span>
            )}
            {o.region && (
              <span className="text-ojo-cream/70"> · {t(`regions.${o.region}`)}</span>
            )}
          </p>
          <p className="text-xs text-ojo-cream/70">
            {t(`authority.${o.authority}`)}
            {showEntity && ` · ${o.legal_name}`}
            {" · "}
            {o.employee_id
              ? t("event_on", { date: date(o.period_start) })
              : t("period", { from: date(o.period_start), to: date(o.period_end) })}
          </p>
        </div>
        <div className="text-right">
          <p className="text-sm tabular-nums text-ojo-cream">
            {o.opens_on
              ? t("window", { from: date(o.opens_on), to: date(o.due_on) })
              : t("due", { date: date(o.due_on) })}
          </p>
          <p className="text-xs text-ojo-cream/70">
            {o.status === "done" && o.done_on
              ? t("done_on", { date: date(o.done_on) })
              : o.status === "not_applicable"
                ? t("status.not_applicable")
                : urgency === "overdue"
                  ? t("overdue_days", { days: -o.days_left })
                  : o.days_left === 0
                    ? t("due_today")
                    : t("days_left", { days: o.days_left })}
          </p>
        </div>
      </div>
      {(o.rule.shifted || provisionalDate(o.rule)) && o.status === "pending" && (
        <p className="text-xs text-ojo-cream/70">
          {o.rule.shifted && t("shifted", { date: date(o.nominal_due_on) })}{" "}
          {provisionalDate(o.rule) && (
            <span className="text-ojo-ember">{t("provisional")}</span>
          )}
        </p>
      )}
      {(o.reference || o.note) && (
        <p className="text-xs text-ojo-cream/80">
          {o.reference && `${t("reference")}: ${o.reference}`}
          {o.reference && o.note && " · "}
          {o.note}
        </p>
      )}
      <div className="flex flex-wrap items-center gap-3 text-xs">
        {filingView && (
          <Link href={obligationHref(o, filingView)} className="text-ojo-gold underline">
            {o.filing
              ? t("open_filing", { version: o.filing.version })
              : t("prepare_filing")}
          </Link>
        )}
        {EVENT_KINDS.includes(o.kind) && (
          <Link
            href={`/admin/rrhh/declaraciones/hoja?obligacion=${o.id}`}
            className="text-ojo-gold underline"
          >
            {t("data_sheet")}
          </Link>
        )}
        <ReceiptLinks receipts={o.receipts} isOwner={isOwner} />
      </div>
      <ObligationActions o={o} today={today} />
    </li>
  );
}
