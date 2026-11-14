import { loadChart, loadClassification } from "@/lib/accounting";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import AccountingTabGate from "@/components/admin/accounting/AccountingTabGate";
import AccountingNotice from "@/components/admin/accounting/AccountingNotice";
import ChartOfAccountsPanel from "@/components/admin/accounting/ChartOfAccountsPanel";
import RoleAccountsPanel from "@/components/admin/accounting/RoleAccountsPanel";
import SourceClassificationPanel from "@/components/admin/accounting/SourceClassificationPanel";

export const dynamic = "force-dynamic";

/**
 * Contabilidad → Plan de cuentas (G16a y G16b): el árbol de cuentas, la
 * cuenta de cada rol del sistema y a qué cuenta va cada gasto fijo,
 * movimiento de caja y compra. El plan sembrado es provisional: lo valida
 * el contador (y el dueño lo marca validado en Periodos).
 */
export default async function PlanDeCuentasPage() {
  return (
    <AccountingTabGate slug="plan-de-cuentas">
      <Plan />
    </AccountingTabGate>
  );
}

async function Plan() {
  const [chart, classification] = await Promise.all([loadChart(), loadClassification()]);
  if (!chart.data)
    return chart.error ? (
      <AccountingNotice error={chart.error} message={chart.message} />
    ) : (
      <LoadErrorAlert />
    );
  return (
    <div className="space-y-6" data-testid="chart-page">
      {(chart.degraded || classification.degraded) && <LoadErrorAlert />}
      {/* Cada columna puede encogerse: lo largo se ajusta adentro (B6.5). */}
      <div className="grid gap-6 xl:grid-cols-2 [&>*]:min-w-0">
        <ChartOfAccountsPanel data={chart.data} />
        <RoleAccountsPanel data={chart.data} />
      </div>
      {classification.data ? (
        <SourceClassificationPanel data={classification.data} chart={chart.data} />
      ) : (
        classification.error && (
          <AccountingNotice
            error={classification.error}
            message={classification.message}
          />
        )
      )}
    </div>
  );
}
