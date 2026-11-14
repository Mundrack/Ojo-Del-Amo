import { getTranslations } from "next-intl/server";
import { fetchBudgetReport } from "@/lib/finance-advanced";
import { parseMonthKey } from "@/lib/finance-advanced-pure";
import { loadPanelAccess } from "@/lib/panel-access";
import { can } from "@/lib/panel-sections-pure";
import { toEcuadorDateKey } from "@/lib/utils";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import MonthNav from "@/components/admin/finance/advanced/MonthNav";
import BudgetForm from "@/components/admin/finance/advanced/BudgetForm";
import BudgetReportView from "@/components/admin/finance/advanced/BudgetReportView";

export const dynamic = "force-dynamic";

/**
 * Finanzas → Presupuesto (H36): el presupuesto del mes por rubro (lo guarda
 * el dueño o quien administra los gastos), el desvío frente a lo real y el
 * punto de equilibrio (`finance_budget_report`).
 */
export default async function PresupuestoPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const params = await searchParams;
  const month = parseMonthKey(
    typeof params.mes === "string" ? params.mes : null,
    toEcuadorDateKey(new Date())
  );
  const [t, access, report] = await Promise.all([
    getTranslations("admin.finance.budget"),
    loadPanelAccess(),
    fetchBudgetReport(month),
  ]);
  const canEdit = access.admin || can(access, "expenses.manage");
  return (
    <div className="space-y-6" data-testid="budget-page">
      <div>
        <h2 className="font-display text-2xl text-ojo-cream">{t("title")}</h2>
        <p className="mt-1 text-sm text-ojo-cream/70 max-w-3xl">{t("hint")}</p>
      </div>
      <MonthNav month={month} basePath="/admin/finanzas/presupuesto" />
      {report.degraded && <LoadErrorAlert />}
      {report.message && <p className="text-sm text-ojo-ember">{report.message}</p>}
      {canEdit && <BudgetForm month={month} budget={report.data?.budget ?? {}} />}
      {report.data && <BudgetReportView report={report.data} />}
    </div>
  );
}
