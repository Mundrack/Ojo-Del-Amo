import { getTranslations } from "next-intl/server";
import { fetchCashflow } from "@/lib/finance-advanced";
import { cashflowCsv, defaultDayRange } from "@/lib/finance-advanced-pure";
import { parseDateRange } from "@/lib/validation";
import { toEcuadorDateKey } from "@/lib/utils";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import RangeForm from "@/components/admin/finance/advanced/RangeForm";
import CsvButton from "@/components/admin/CsvButton";
import CashflowView from "@/components/admin/finance/advanced/CashflowView";

export const dynamic = "force-dynamic";

const COLUMNS = [
  "day",
  "inflow",
  "purchases",
  "expenses",
  "drivers",
  "payroll",
  "refunds",
  "outflow",
  "net",
  "balance",
] as const;

/**
 * Finanzas → Flujo de caja (H36): entradas por fecha de cobro, salidas por
 * compras, gastos, motorizados, la nómina cerrada (estimada, D73) y las
 * devoluciones el día que salen (F-198, D73), saldo acumulado, por cobrar,
 * por pagar a 30 días y el saldo proyectado (`finance_cashflow`).
 */
export default async function FlujoPage({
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
    getTranslations("admin.finance.cashflow"),
    fetchCashflow(range.from, range.to),
  ]);
  return (
    <div className="space-y-6" data-testid="cashflow-page">
      <div>
        <h2 className="font-display text-2xl text-ojo-cream">{t("title")}</h2>
        <p className="mt-1 text-sm text-ojo-cream/70 max-w-3xl">{t("hint")}</p>
      </div>
      <RangeForm from={range.from} to={range.to}>
        <CsvButton
          csv={
            report.data
              ? cashflowCsv(
                  report.data.data,
                  COLUMNS.map((c) => t(`columns.${c}`))
                )
              : ""
          }
          filename={`flujo-de-caja-${range.from}-${range.to}.csv`}
        />
      </RangeForm>
      {report.degraded && <LoadErrorAlert />}
      {report.message && <p className="text-sm text-ojo-ember">{report.message}</p>}
      {report.data && <CashflowView report={report.data} />}
    </div>
  );
}
