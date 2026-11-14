"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { Pencil, Plus, Trash2 } from "lucide-react";
import { toast } from "sonner";
import { failureMessage } from "@/lib/services/settings";
import { deleteRole } from "@/lib/services/roles";
import type { Role } from "@/lib/roles-pure";
import { useConfirm } from "@/lib/use-confirm";
import RoleEditor from "./RoleEditor";

const NEW_ROLE = "new";

/**
 * Los roles del negocio (G03): los del sistema vienen listos y no se editan;
 * los propios se crean, se editan y se borran si nadie los tiene. Cada rol es
 * una lista de permisos.
 */
export default function RolesPanel({
  roles,
  groups,
}: {
  roles: Role[];
  groups: { area: string; keys: string[] }[];
}) {
  const t = useTranslations("admin.management.roles");
  const tp = useTranslations("admin.permissions");
  const router = useRouter();
  const ask = useConfirm();
  const [editing, setEditing] = useState<string | null>(null);

  async function remove(role: Role) {
    if (!(await ask({ message: t("confirm_delete", { name: role.name }), danger: true })))
      return;
    const failure = failureMessage(await deleteRole(role.id));
    if (failure) return toast.error(failure);
    toast.success(t("deleted"));
    router.refresh();
  }

  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-4"
      data-testid="roles-list"
    >
      <div className="flex items-start justify-between gap-3 flex-wrap">
        <div>
          <h2 className="font-display text-xl text-ojo-cream">{t("roles_title")}</h2>
          <p className="mt-1 text-xs text-ojo-cream/70">{t("owner_note")}</p>
        </div>
        {editing !== NEW_ROLE && (
          <button
            type="button"
            onClick={() => setEditing(NEW_ROLE)}
            className="inline-flex items-center gap-2 h-10 px-4 rounded-full border border-ojo-gold/50 text-xs text-ojo-gold hover:bg-ojo-gold/10"
          >
            <Plus className="w-3.5 h-3.5" /> {t("new_role")}
          </button>
        )}
      </div>
      {editing === NEW_ROLE && (
        <RoleEditor role={null} groups={groups} onDone={() => setEditing(null)} />
      )}
      <ul className="divide-y divide-ojo-line/60">
        {roles.map((role) =>
          editing === role.id ? (
            <li key={role.id} className="py-3">
              <RoleEditor role={role} groups={groups} onDone={() => setEditing(null)} />
            </li>
          ) : (
            <li
              key={role.id}
              className="py-3 flex items-start gap-3"
              data-role={role.name}
            >
              <div className="flex-1 min-w-0">
                <p className="text-sm text-ojo-cream">
                  {role.system_key ? t(`system_roles.${role.system_key}`) : role.name}
                  {role.system_key && (
                    <span className="ml-2 rounded-full border border-ojo-line px-2 py-0.5 text-[10px] uppercase tracking-[0.15em] text-ojo-muted">
                      {t("system")}
                    </span>
                  )}
                </p>
                <p className="mt-1 text-xs text-ojo-cream/70">
                  {role.permissions.length === 0
                    ? t("no_permissions")
                    : role.permissions.map((k) => tp(`keys.${k}`)).join(" · ")}
                </p>
              </div>
              {!role.system_key && (
                <div className="flex gap-1">
                  <button
                    type="button"
                    onClick={() => setEditing(role.id)}
                    className="p-2 text-ojo-cream/65 hover:text-ojo-gold"
                    aria-label={t("edit_role", { name: role.name })}
                  >
                    <Pencil className="w-4 h-4" />
                  </button>
                  <button
                    type="button"
                    onClick={() => void remove(role)}
                    className="p-2 text-ojo-cream/65 hover:text-ojo-ember"
                    aria-label={t("delete_role", { name: role.name })}
                  >
                    <Trash2 className="w-4 h-4" />
                  </button>
                </div>
              )}
            </li>
          )
        )}
      </ul>
    </section>
  );
}
