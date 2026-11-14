"use client";

import { useRouter } from "next/navigation";
import { useLocale, useTranslations } from "next-intl";
import { X } from "lucide-react";
import { toast } from "sonner";
import { cn, formatDateKey } from "@/lib/utils";
import { failureMessage } from "@/lib/services/settings";
import { revokeStaffRole } from "@/lib/services/roles";
import {
  assignmentExpired,
  type Role,
  type ScopeOption,
  type StaffAssignment,
} from "@/lib/roles-pure";
import { useConfirm } from "@/lib/use-confirm";
import AssignRoleForm from "./AssignRoleForm";

/**
 * Quién tiene qué rol, dónde y hasta cuándo (G03), con quitar y asignar.
 * Nadie se asigna ni se quita roles a sí mismo; la base lo impide.
 */
export default function StaffRolesPanel({
  assignments,
  roles,
  branches,
  orgUnits,
  groups,
  todayKey,
}: {
  assignments: StaffAssignment[];
  roles: Role[];
  branches: ScopeOption[];
  orgUnits: ScopeOption[];
  groups: { area: string; keys: string[] }[];
  todayKey: string;
}) {
  const t = useTranslations("admin.management.roles");
  const locale = useLocale();
  const router = useRouter();
  const ask = useConfirm();
  const roleLabel = (r: Role) =>
    r.system_key ? t(`system_roles.${r.system_key}`) : r.name;
  const roleName = (id: string) => {
    const r = roles.find((x) => x.id === id);
    return r ? roleLabel(r) : "";
  };
  const scopeName = (a: StaffAssignment) =>
    (a.branch_id && branches.find((b) => b.id === a.branch_id)?.name) ||
    (a.org_unit_id &&
      t("scope_unit", {
        name: orgUnits.find((u) => u.id === a.org_unit_id)?.name ?? "",
      })) ||
    t("scope_all");
  const day = (key: string) => formatDateKey(key, locale);

  async function revoke(a: StaffAssignment) {
    const email = a.email ?? "";
    const ok = await ask({
      message: t("confirm_revoke", { email }),
      danger: true,
      okLabel: t("revoke", { email }),
    });
    if (!ok) return;
    const failure = failureMessage(await revokeStaffRole(a.id));
    if (failure) return toast.error(failure);
    toast.success(t("revoked"));
    router.refresh();
  }

  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-4"
      data-testid="staff-roles"
    >
      <h2 className="font-display text-xl text-ojo-cream">{t("people_title")}</h2>
      {assignments.length === 0 ? (
        <p className="text-sm text-ojo-cream/70">{t("people_empty")}</p>
      ) : (
        <div className="overflow-x-auto">
          <table className="w-full text-sm">
            <thead className="text-left text-[10px] tracking-[0.2em] uppercase text-ojo-muted">
              <tr>
                <th className="px-3 py-2">{t("person")}</th>
                <th className="px-3 py-2">{t("role")}</th>
                <th className="px-3 py-2">{t("scope")}</th>
                <th className="px-3 py-2">{t("validity")}</th>
                <th className="px-3 py-2" />
              </tr>
            </thead>
            <tbody className="divide-y divide-ojo-line/60">
              {assignments.map((a) => {
                const expired = assignmentExpired(a, todayKey);
                return (
                  <tr
                    key={a.id}
                    className={cn("text-ojo-cream/85", expired && "opacity-60")}
                    data-assignment={a.email ?? ""}
                  >
                    <td className="px-3 py-2 break-all">
                      {a.full_name && <span className="block">{a.full_name}</span>}
                      <span className="text-xs text-ojo-cream/70">{a.email}</span>
                    </td>
                    <td className="px-3 py-2">{roleName(a.role_id)}</td>
                    <td className="px-3 py-2">{scopeName(a)}</td>
                    <td className="px-3 py-2 whitespace-nowrap">
                      {a.ends_on
                        ? t("validity_range", {
                            from: day(a.starts_on),
                            to: day(a.ends_on),
                          })
                        : t("validity_open", { from: day(a.starts_on) })}
                      {expired && (
                        <span className="ml-2 text-ojo-ember">{t("expired")}</span>
                      )}
                    </td>
                    <td className="px-3 py-2 text-right">
                      <button
                        type="button"
                        onClick={() => void revoke(a)}
                        className="p-1.5 text-ojo-cream/65 hover:text-ojo-ember"
                        aria-label={t("revoke", { email: a.email ?? "" })}
                      >
                        <X className="w-4 h-4" />
                      </button>
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      )}
      <AssignRoleForm
        roles={roles.map((r) => ({ id: r.id, name: roleLabel(r) }))}
        branches={branches}
        orgUnits={orgUnits}
        groups={groups}
        todayKey={todayKey}
      />
    </section>
  );
}
