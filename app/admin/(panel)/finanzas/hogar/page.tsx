import { getLocale, getTranslations } from "next-intl/server";
import { fetchHousehold } from "@/lib/finance-advanced";
import {
  defaultMonthRange,
  householdCsv,
  wholeMonthRange,
} from "@/lib/finance-advanced-pure";
import { parseDateRange } from "@/lib/validation";
import { formatDateKey, toEcuadorDateKey } from "@/lib/utils";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import NoPermission from "@/components/admin/NoPermission";
import { loadPanelAccess } from "@/lib/panel-access";
import RangeForm from "@/components/admin/finance/advanced/RangeForm";
import CsvButton from "@/components/admin/CsvButton";
import HouseholdTable from "@/components/admin/finance/advanced/HouseholdTable";

export const dynamic = "force-dynamic";

const MAX_DAYS = 400;
const COLUMNS = [
  "month",
  "operating_result",
  "household_expenses",
  "household_purchases",
  "household_total",
  "after_household",
] as const;

/**
 * Finanzas → Hogar (H36, ETI-07): el hogar del dueño mes a mes frente al
 * resultado del restaurante (`finance_household`). Solo el dueño lo ve: la
 * base tampoco se lo da a nadie más, aunque vea Finanzas (DR34, F-149).
 * D119: por meses completos, como Resultados (y lo avisa si los ajustó).
 */
export default async function HogarPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const access = await loadPanelAccess();
  if (!access.admin) return <NoPermission />;
  const params = await searchParams;
  const one = (k: string) =>
    typeof params[k] === "string" ? (params[k] as string) : null;
  const range = wholeMonthRange(
    parseDateRange(one("desde"), one("hasta"), MAX_DAYS) ??
      defaultMonthRange(toEcuadorDateKey(new Date()))
  );
  const [t, tAdv, locale, report] = await Promise.all([
    getTranslations("admin.finance.household"),
    getTranslations("admin.finance.advanced"),
    getLocale(),
    fetchHousehold(range.from, range.to),
  ]);
  const months = report.data ?? [];
  return (
    <div className="space-y-6" data-testid="household-page">
      <div>
        <h2 className="font-display text-2xl text-ojo-cream">{t("title")}</h2>
        <p className="mt-1 text-sm text-ojo-cream/70 max-w-3xl">{t("hint")}</p>
      </div>
      <RangeForm from={range.from} to={range.to}>
        <CsvButton
          csv={
            months.length
              ? householdCsv(
                  months,
                  COLUMNS.map((c) => t(`columns.${c}`))
                )
              : ""
          }
          filename={`hogar-${range.from}-${range.to}.csv`}
        />
      </RangeForm>
      {range.adjusted && (
        <p className="text-xs text-ojo-cream/65" data-testid="whole-months">
          {tAdv("whole_months", {
            from: formatDateKey(range.from, locale),
            to: formatDateKey(range.to, locale),
          })}
        </p>
      )}
      {report.degraded && <LoadErrorAlert />}
      {report.message && <p className="text-sm text-ojo-ember">{report.message}</p>}
      <HouseholdTable months={months} />
    </div>
  );
}
