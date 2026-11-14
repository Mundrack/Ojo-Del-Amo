import { getTranslations } from "next-intl/server";
import { loadRolesData } from "@/lib/roles";
import { groupPermissions } from "@/lib/roles-pure";
import { toEcuadorDateKey } from "@/lib/utils";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import GerenciaTabGate from "@/components/admin/GerenciaTabGate";
import RolesPanel from "@/components/admin/roles/RolesPanel";
import StaffRolesPanel from "@/components/admin/roles/StaffRolesPanel";

export const dynamic = "force-dynamic";

/**
 * Gerencia → Roles (G03): los roles con sus permisos y quién tiene cada uno.
 * La abren el dueño y quien tiene `staff.manage`; la base valida cada
 * escritura y no deja dar permisos de más.
 */
export default function RolesPage() {
  return (
    <GerenciaTabGate slug="roles">
      <Roles />
    </GerenciaTabGate>
  );
}

async function Roles() {
  const [t, data] = await Promise.all([
    getTranslations("admin.management.roles"),
    loadRolesData(),
  ]);
  const groups = groupPermissions(data.permissions);
  return (
    <div className="space-y-6" data-testid="roles-page">
      {data.degraded && <LoadErrorAlert />}
      <p className="text-sm text-ojo-cream/70">{t("hint")}</p>
      <RolesPanel roles={data.roles} groups={groups} />
      <StaffRolesPanel
        assignments={data.assignments}
        roles={data.roles}
        branches={data.branches}
        orgUnits={data.orgUnits}
        groups={groups}
        todayKey={toEcuadorDateKey(new Date())}
      />
    </div>
  );
}
