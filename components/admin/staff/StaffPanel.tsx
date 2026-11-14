"use client";

import { useState } from "react";
import { useTranslations } from "next-intl";
import type { Role, ScopeOption, StaffAssignment } from "@/lib/roles-pure";
import type { StaffMember } from "@/lib/staff-pure";
import { usePanelAccess } from "@/components/admin/PanelAccessProvider";
import NewStaffForm from "./NewStaffForm";
import StaffRow from "./StaffRow";
import TemporaryPasswordDialog from "./TemporaryPasswordDialog";

/**
 * Gerencia → Personal (G04): quién tiene cuenta del panel, con alta,
 * restablecer, suspender, reactivar y dar de baja. La contraseña temporal se
 * ve una sola vez, en el cuadro que abre el alta o el restablecimiento.
 */
export default function StaffPanel({
  members,
  roles,
  assignments,
  branches,
  orgUnits,
  todayKey,
}: {
  members: StaffMember[];
  roles: Role[];
  assignments: StaffAssignment[];
  branches: ScopeOption[];
  orgUnits: ScopeOption[];
  todayKey: string;
}) {
  const t = useTranslations("admin.management.staff_accounts");
  const tr = useTranslations("admin.management.roles");
  const { can } = usePanelAccess();
  const [shown, setShown] = useState<{ name: string; password: string } | null>(null);
  const roleLabel = (r: Role) =>
    r.system_key ? tr(`system_roles.${r.system_key}`) : r.name;
  const rolesOf = (userId: string | null) =>
    assignments
      .filter(
        (a) => a.user_id === userId && (a.ends_on === null || a.ends_on >= todayKey)
      )
      .map((a) => {
        const role = roles.find((r) => r.id === a.role_id);
        return role ? roleLabel(role) : "";
      })
      .filter(Boolean)
      .join(", ");

  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-2"
      data-testid="staff-panel"
    >
      <h2 className="font-display text-xl text-ojo-cream">{t("title")}</h2>
      <p className="text-xs text-ojo-cream/70">{t("hint")}</p>
      {members.length === 0 ? (
        <p className="py-4 text-sm text-ojo-cream/70">{t("empty")}</p>
      ) : (
        <ul className="divide-y divide-ojo-line/60">
          {members.map((m) => (
            <StaffRow
              key={m.id}
              member={m}
              roles={rolesOf(m.user_id)}
              onPassword={(name, password) => setShown({ name, password })}
            />
          ))}
        </ul>
      )}
      {can("staff.manage") && (
        <NewStaffForm
          roles={roles.map((r) => ({ id: r.id, name: roleLabel(r) }))}
          branches={branches}
          orgUnits={orgUnits}
          onCreated={(name, password) => setShown({ name, password })}
        />
      )}
      {shown && (
        <TemporaryPasswordDialog
          name={shown.name}
          password={shown.password}
          onClose={() => setShown(null)}
        />
      )}
    </section>
  );
}
