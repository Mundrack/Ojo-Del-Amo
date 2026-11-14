import { getTranslations } from "next-intl/server";
import { fetchLosses } from "@/lib/finance-advanced";
import { defaultDayRange } from "@/lib/finance-advanced-pure";
import { lossesCsv } from "@/lib/finance-losses-pure";
import { parseDateRange } from "@/lib/validation";
import { toEcuadorDateKey } from "@/lib/utils";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import RangeForm from "@/components/admin/finance/advanced/RangeForm";
import CsvButton from "@/components/admin/CsvButton";
import LossesReport from "@/components/admin/finance/advanced/LossesReport";

export const dynamic = "force-dynamic";

const COLUMNS = [
  "name",
  "remakes",
  "courtesies",
  "removals",
  "cost",
  "refunded",
] as const;

/**
 * Finanzas → Pérdidas (P5b): los platos rehechos, las cortesías, los platos
 * quitados con devolución y la merma de los pedidos anulados, por plato,
 * motivo y turno (`finance_losses`), con CSV por plato.
 */
export default async function PerdidasPage({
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
    getTranslations("admin.finance.losses"),
    fetchLosses(range.from, range.to),
  ]);
  return (
    <div className="space-y-6" data-testid="losses-page">
      <div>
        <h2 className="font-display text-2xl text-ojo-cream">{t("title")}</h2>
        <p className="mt-1 text-sm text-ojo-cream/70 max-w-3xl">{t("hint")}</p>
      </div>
      <RangeForm from={range.from} to={range.to}>
        <CsvButton
          csv={
            report.data
              ? lossesCsv(
                  report.data.dishes,
                  COLUMNS.map((c) => t(`columns.${c}`))
                )
              : ""
          }
          filename={`perdidas-${range.from}-${range.to}.csv`}
        />
      </RangeForm>
      {report.degraded && <LoadErrorAlert />}
      {report.message && <p className="text-sm text-ojo-ember">{report.message}</p>}
      {report.data && <LossesReport report={report.data} />}
    </div>
  );
}
