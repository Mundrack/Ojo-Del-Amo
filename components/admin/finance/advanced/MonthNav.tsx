import Link from "next/link";
import { getLocale, getTranslations } from "next-intl/server";
import { ChevronLeft, ChevronRight } from "lucide-react";
import { neighbourMonths } from "@/lib/finance-advanced-pure";
import { formatMonthKey } from "@/lib/utils";

/**
 * Mes anterior y siguiente (`?mes=YYYY-MM`) para presupuesto, proyección y el
 * calendario (H36). Los meses se leen como fecha («noviembre de 2026», D109);
 * la clave sigue en la dirección y en `data-month`.
 */
export default async function MonthNav({
  month,
  basePath,
}: {
  month: string;
  basePath: string;
}) {
  const [t, locale] = await Promise.all([
    getTranslations("admin.finance.advanced"),
    getLocale(),
  ]);
  const { prev, next } = neighbourMonths(month);
  const link =
    "inline-flex items-center gap-1 rounded-full border border-ojo-line px-3 py-1 text-xs text-ojo-cream/80 hover:border-ojo-gold hover:text-ojo-gold";
  return (
    <div className="flex items-center gap-3" data-testid="month-nav">
      <Link
        href={`${basePath}?mes=${prev}`}
        className={link}
        aria-label={t("prev_month")}
      >
        <ChevronLeft className="h-3.5 w-3.5" /> {formatMonthKey(prev, locale)}
      </Link>
      <span
        className="font-display text-xl text-ojo-cream first-letter:uppercase"
        data-testid="month-label"
        data-month={month}
      >
        {formatMonthKey(month, locale, "long")}
      </span>
      <Link
        href={`${basePath}?mes=${next}`}
        className={link}
        aria-label={t("next_month")}
      >
        {formatMonthKey(next, locale)} <ChevronRight className="h-3.5 w-3.5" />
      </Link>
    </div>
  );
}
