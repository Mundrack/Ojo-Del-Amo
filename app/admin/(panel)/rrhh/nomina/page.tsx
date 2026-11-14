import { loadPayrollLegalAlerts, loadPayrollRun, loadPayrollRuns } from "@/lib/payroll";
import { toEcuadorDateKey } from "@/lib/utils";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import RrhhTabGate from "@/components/admin/rrhh/RrhhTabGate";
import RrhhNotice from "@/components/admin/rrhh/RrhhNotice";
import PayrollRunsList from "@/components/admin/rrhh/PayrollRunsList";
import PayrollRunActions from "@/components/admin/rrhh/PayrollRunActions";
import PayrollSlipsTable from "@/components/admin/rrhh/PayrollSlipsTable";
import PayrollAdjustmentsPanel from "@/components/admin/rrhh/PayrollAdjustmentsPanel";
import InternalRegulationCard from "@/components/admin/rrhh/InternalRegulationCard";
import PayrollLegalAlerts from "@/components/admin/rrhh/PayrollLegalAlerts";

export const dynamic = "force-dynamic";

/**
 * RRHH → Nómina (G12): las nóminas por mes y, al elegir una, sus roles, sus
 * ajustes y el flujo borrador → revisada → aprobada → cerrada. Todo el
 * cálculo lo hace la base con los parámetros legales vigentes; arriba, lo
 * que el vigilante normativo avisa que falta (G08).
 */
export default async function NominaPage({
  searchParams,
}: {
  searchParams: Promise<{ nomina?: string }>;
}) {
  const { nomina } = await searchParams;
  return (
    <RrhhTabGate slug="nomina">
      <Nomina runId={nomina ?? null} />
    </RrhhTabGate>
  );
}

async function Nomina({ runId }: { runId: string | null }) {
  const [runs, detail, legal] = await Promise.all([
    loadPayrollRuns(),
    runId ? loadPayrollRun(runId) : null,
    loadPayrollLegalAlerts(),
  ]);
  if (!runs.data)
    return runs.error ? (
      <RrhhNotice error={runs.error} message={runs.message} />
    ) : (
      <LoadErrorAlert />
    );
  const today = toEcuadorDateKey(new Date());
  return (
    <div className="space-y-6" data-testid="payroll-page">
      {(runs.degraded || detail?.degraded) && <LoadErrorAlert />}
      <PayrollLegalAlerts alerts={legal.data?.alerts ?? []} />
      <PayrollRunsList data={runs.data} selected={runId} thisMonth={today.slice(0, 7)} />
      {detail?.error && <RrhhNotice error={detail.error} message={detail.message} />}
      {detail?.data && (
        <>
          <PayrollRunActions key={detail.data.run.id} data={detail.data} today={today} />
          <PayrollAdjustmentsPanel data={detail.data} />
          <PayrollSlipsTable data={detail.data} />
        </>
      )}
      <InternalRegulationCard
        entities={runs.data.legal_entities}
        canManage={runs.data.can_manage}
        today={today}
      />
    </div>
  );
}
