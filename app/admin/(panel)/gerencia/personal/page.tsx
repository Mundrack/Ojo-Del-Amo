import { loadHasConfidentiality, loadStaffMembers } from "@/lib/staff";
import { loadRolesData } from "@/lib/roles";
import { loadPanelAccess } from "@/lib/panel-access";
import { can } from "@/lib/panel-sections-pure";
import { toEcuadorDateKey } from "@/lib/utils";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import GerenciaTabGate from "@/components/admin/GerenciaTabGate";
import StaffPanel from "@/components/admin/staff/StaffPanel";
import RrhhNotice from "@/components/admin/rrhh/RrhhNotice";

export const dynamic = "force-dynamic";

/**
 * Gerencia → Personal (G04): las cuentas del panel. La abren quien tiene
 * `staff.manage` (alta, suspensión y baja) y quien tiene
 * `staff.reset_password` (contabilidad restablece a los cajeros). Las
 * cuentas las crea la Edge Function `staff-accounts`.
 */
export default function PersonalPage() {
  return (
    <GerenciaTabGate slug="personal">
      <Personal />
    </GerenciaTabGate>
  );
}

async function Personal() {
  const access = await loadPanelAccess();
  const manage = can(access, "staff.manage");
  const [staff, roles, confidential] = await Promise.all([
    loadStaffMembers(),
    // Roles y alcances solo para quien da de alta; contabilidad no los necesita.
    manage ? loadRolesData() : null,
    loadHasConfidentiality(),
  ]);
  // Sin el acuerdo (LOPDP art. 47.10) la base no muestra cédulas ni correos.
  if (!confidential) return <RrhhNotice error="confidentiality_required" />;
  return (
    <div className="space-y-6" data-testid="staff-page">
      {(staff.degraded || roles?.degraded) && <LoadErrorAlert />}
      <StaffPanel
        members={staff.members}
        roles={roles?.roles ?? []}
        assignments={roles?.assignments ?? []}
        branches={roles?.branches ?? []}
        orgUnits={roles?.orgUnits ?? []}
        todayKey={toEcuadorDateKey(new Date())}
      />
    </div>
  );
}
