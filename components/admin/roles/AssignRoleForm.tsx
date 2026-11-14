"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { Loader2, UserPlus } from "lucide-react";
import { toast } from "sonner";
import { failureMessage } from "@/lib/services/settings";
import { assignStaffRole, saveRole } from "@/lib/services/roles";
import { scopeFromValue, type ScopeOption } from "@/lib/roles-pure";
import SelectWithCreate, { CREATE_OPTION } from "@/components/admin/SelectWithCreate";
import PermissionChecklist from "./PermissionChecklist";

const FIELD =
  "w-full h-10 px-3 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm focus:outline-none focus:border-ojo-gold";

/**
 * Asignar un rol a una cuenta que ya existe, por su correo (G03), con
 * alcance (todas, una sucursal o un nivel del árbol) y vigencia. El rol se
 * elige con «crear nueva opción»: uno nuevo se crea con sus permisos antes de
 * asignarlo. Las cuentas del personal con contraseña temporal llegan en G04.
 */
export default function AssignRoleForm({
  roles,
  branches,
  orgUnits,
  groups,
  todayKey,
}: {
  roles: { id: string; name: string }[];
  branches: ScopeOption[];
  orgUnits: ScopeOption[];
  groups: { area: string; keys: string[] }[];
  todayKey: string;
}) {
  const t = useTranslations("admin.management.roles");
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [role, setRole] = useState(roles[0]?.id ?? CREATE_OPTION);
  const [perms, setPerms] = useState<Set<string>>(new Set());

  function toggle(key: string) {
    setPerms((prev) => {
      const next = new Set(prev);
      if (next.has(key)) next.delete(key);
      else next.add(key);
      return next;
    });
  }

  async function assign(form: HTMLFormElement) {
    const d = new FormData(form);
    setBusy(true);
    let roleId = role;
    if (role === CREATE_OPTION) {
      const created = await saveRole({
        name: String(d.get("new_role") ?? ""),
        permissions: [...perms],
      });
      const failure = failureMessage(created);
      if (failure) {
        setBusy(false);
        return toast.error(failure);
      }
      roleId = String((created.result as { id?: string } | null)?.id ?? "");
    }
    const failure = failureMessage(
      await assignStaffRole({
        email: String(d.get("email") ?? ""),
        role_id: roleId,
        ...scopeFromValue(String(d.get("scope") ?? "all")),
        starts_on: String(d.get("starts_on") ?? "") || null,
        ends_on: String(d.get("ends_on") ?? "") || null,
      })
    );
    setBusy(false);
    if (failure) {
      if (roleId !== role) router.refresh();
      return toast.error(failure);
    }
    toast.success(t("assigned"));
    form.reset();
    setPerms(new Set());
    if (role === CREATE_OPTION) setRole(roleId);
    router.refresh();
  }

  return (
    <form
      className="space-y-3 border-t border-ojo-line/60 pt-4"
      data-testid="assign-role"
      onSubmit={(ev) => {
        ev.preventDefault();
        void assign(ev.currentTarget);
      }}
    >
      <div>
        <h3 className="text-sm text-ojo-cream">{t("assign_title")}</h3>
        <p className="mt-1 text-xs text-ojo-cream/70">{t("assign_hint")}</p>
      </div>
      <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-3">
        <input
          name="email"
          type="email"
          required
          maxLength={254}
          placeholder={t("email")}
          aria-label={t("email")}
          className={FIELD}
        />
        <SelectWithCreate
          options={roles}
          value={role}
          onChange={setRole}
          label={t("role")}
          createLabel={t("new_role_option")}
          newNameLabel={t("new_role_name")}
          newName="new_role"
          className={FIELD}
        />
        <select name="scope" defaultValue="all" aria-label={t("scope")} className={FIELD}>
          <option value="all">{t("scope_all")}</option>
          {branches.map((b) => (
            <option key={b.id} value={`branch:${b.id}`}>
              {b.name}
            </option>
          ))}
          {orgUnits.map((u) => (
            <option key={u.id} value={`unit:${u.id}`}>
              {t("scope_unit", { name: u.name })}
            </option>
          ))}
        </select>
        <label className="text-xs text-ojo-cream/70">
          {t("starts_on")}
          <input name="starts_on" type="date" defaultValue={todayKey} className={FIELD} />
        </label>
        <label className="text-xs text-ojo-cream/70">
          {t("ends_on")}
          <input name="ends_on" type="date" min={todayKey} className={FIELD} />
        </label>
      </div>
      {role === CREATE_OPTION && (
        <PermissionChecklist groups={groups} selected={perms} onToggle={toggle} />
      )}
      <button
        type="submit"
        disabled={busy}
        className="inline-flex items-center gap-2 h-10 px-5 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black text-sm font-medium disabled:opacity-50"
      >
        {busy ? (
          <Loader2 className="w-3.5 h-3.5 animate-spin" />
        ) : (
          <UserPlus className="w-4 h-4" />
        )}
        {t("assign")}
      </button>
    </form>
  );
}
