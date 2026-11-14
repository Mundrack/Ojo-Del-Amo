import { getTranslations } from "next-intl/server";
import { fetchDishMargin } from "@/lib/finance-advanced";
import { defaultDayRange, dishesCsv } from "@/lib/finance-advanced-pure";
import { parseDateRange } from "@/lib/validation";
import { toEcuadorDateKey } from "@/lib/utils";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import RangeForm from "@/components/admin/finance/advanced/RangeForm";
import CsvButton from "@/components/admin/CsvButton";
import DishMarginTable from "@/components/admin/finance/advanced/DishMarginTable";

export const dynamic = "force-dynamic";

const COLUMNS = [
  "name",
  "category",
  "price",
  "cost",
  "margin",
  "margin_pct",
  "units",
  "revenue",
  "cogs",
  "contribution",
] as const;

/**
 * Finanzas → Platos (H36): el margen por plato (`finance_dish_margin`) en
 * el rango elegido, con CSV. Alimenta las propuestas de marketing.
 */
export default async function PlatosPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const params = await searchParams;
  const one = (k: string) =>
    typeof params[k] === "string" ? (params[k] as string) : null;
  const range =
    parseDateRange(one("desde"), one("hasta")) ??
    defaultDayRange(toEcuadorDateKey(new Date()));
  const [t, report] = await Promise.all([
    getTranslations("admin.finance.dishes"),
    fetchDishMargin(range.from, range.to),
  ]);
  return (
    <div className="space-y-6" data-testid="dishes-page">
      <div>
        <h2 className="font-display text-2xl text-ojo-cream">{t("title")}</h2>
        <p className="mt-1 text-sm text-ojo-cream/70 max-w-3xl">{t("hint")}</p>
      </div>
      <RangeForm from={range.from} to={range.to}>
        <CsvButton
          csv={
            report.data
              ? dishesCsv(
                  report.data.data,
                  COLUMNS.map((c) => t(`columns.${c}`))
                )
              : ""
          }
          filename={`margen-platos-${range.from}-${range.to}.csv`}
        />
      </RangeForm>
      {report.degraded && <LoadErrorAlert />}
      {report.message && <p className="text-sm text-ojo-ember">{report.message}</p>}
      {report.data && <DishMarginTable report={report.data} />}
    </div>
  );
}
