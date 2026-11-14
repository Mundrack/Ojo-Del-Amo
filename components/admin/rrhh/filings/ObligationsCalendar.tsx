import Link from "next/link";
import { useLocale, useTranslations } from "next-intl";
import { ChevronLeft, ChevronRight } from "lucide-react";
import { formatPeriod } from "@/lib/payroll-pure";
import {
  groupByDueMonth,
  type ComplianceCalendar,
  type ComplianceOverview,
} from "@/lib/compliance-pure";
import ObligationRow from "@/components/admin/rrhh/filings/ObligationRow";

/**
 * El calendario de un año (G14a, R39): lo atrasado arriba y después cada
 * mes con sus obligaciones, su fecha (y cómo salió), su urgencia y la
 * casilla «hecho». Las fechas y los umbrales vienen de la base.
 */
export default function ObligationsCalendar({
  overview,
  calendar,
  year,
  entityId,
}: {
  overview: ComplianceOverview;
  calendar: ComplianceCalendar;
  year: number;
  entityId: string | null;
}) {
  const t = useTranslations("admin.hr.filings");
  const locale = useLocale();
  const many = overview.entities.length > 1;
  const href = (y: number, e: string | null) =>
    `/admin/rrhh/declaraciones?vista=calendario&anio=${y}${e ? `&ruc=${e}` : ""}`;
  const groups = groupByDueMonth(calendar.items);
  return (
    <div className="space-y-6" data-testid="compliance-calendar">
      <div className="flex flex-wrap items-center gap-3">
        <Link
          href={href(year - 1, entityId)}
          aria-label={t("prev_year")}
          className="rounded-full border border-ojo-line p-2 text-ojo-cream/80"
        >
          <ChevronLeft className="h-4 w-4" aria-hidden />
        </Link>
        <h2 className="font-display text-2xl text-ojo-cream">{year}</h2>
        <Link
          href={href(year + 1, entityId)}
          aria-label={t("next_year")}
          className="rounded-full border border-ojo-line p-2 text-ojo-cream/80"
        >
          <ChevronRight className="h-4 w-4" aria-hidden />
        </Link>
        {many && (
          <nav className="flex flex-wrap gap-2" aria-label={t("entities")}>
            <Link href={href(year, null)} className="text-xs text-ojo-gold underline">
              {t("all_entities")}
            </Link>
            {overview.entities.map((e) => (
              <Link
                key={e.id}
                href={href(year, e.id)}
                aria-current={e.id === entityId ? "page" : undefined}
                className="text-xs text-ojo-gold underline"
              >
                {e.legal_name}
              </Link>
            ))}
          </nav>
        )}
      </div>
      {calendar.overdue.length > 0 && (
        <section
          className="card-elevated rounded-3xl border border-ojo-ember/40 p-5 space-y-3"
          aria-labelledby="overdue-title"
        >
          <h3 id="overdue-title" className="font-display text-xl text-ojo-ember">
            {t("overdue_title", { count: calendar.overdue.length })}
          </h3>
          <ul className="space-y-2">
            {calendar.overdue.map((o) => (
              <ObligationRow
                key={o.id}
                o={o}
                today={overview.today}
                showEntity={many}
                isOwner={overview.is_owner}
              />
            ))}
          </ul>
        </section>
      )}
      {groups.length === 0 && (
        <p className="text-sm text-ojo-cream/70">{t("empty_year")}</p>
      )}
      {groups.map(([month, items]) => (
        <section
          key={month}
          className="card-elevated rounded-3xl p-5 space-y-3"
          aria-labelledby={`m-${month}`}
        >
          <h3
            id={`m-${month}`}
            className="font-display text-xl text-ojo-cream first-letter:uppercase"
          >
            {formatPeriod(`${month}-01`, locale)}
          </h3>
          <ul className="space-y-2">
            {items.map((o) => (
              <ObligationRow
                key={o.id}
                o={o}
                today={overview.today}
                showEntity={many}
                isOwner={overview.is_owner}
              />
            ))}
          </ul>
        </section>
      ))}
    </div>
  );
}
