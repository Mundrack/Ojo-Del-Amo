import { loadEmployeesOverview } from "@/lib/rrhh";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import RrhhTabGate from "@/components/admin/rrhh/RrhhTabGate";
import RrhhNotice from "@/components/admin/rrhh/RrhhNotice";
import EmployeesPanel from "@/components/admin/rrhh/EmployeesPanel";
import StaffSidePanels from "@/components/admin/rrhh/StaffSidePanels";

export const dynamic = "force-dynamic";

/**
 * RRHH → Personal (G09): las fichas del personal en tres niveles. La base
 * decide qué ve cada quien (el sueldo con permiso de nómina; la salud solo
 * con hr.sensitive y con huella) y pide antes el acuerdo de confidencialidad.
 */
export default function RrhhPage() {
  return (
    <RrhhTabGate slug="">
      <Personal />
    </RrhhTabGate>
  );
}

async function Personal() {
  const read = await loadEmployeesOverview();
  return (
    <div className="space-y-6" data-testid="hr-page">
      {read.degraded && <LoadErrorAlert />}
      {read.data ? (
        <>
          <EmployeesPanel data={read.data} />
          <StaffSidePanels data={read.data} />
        </>
      ) : (
        read.error && <RrhhNotice error={read.error} />
      )}
    </div>
  );
}
