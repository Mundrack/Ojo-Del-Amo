"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useLocale, useTranslations } from "next-intl";
import { KeyRound, Loader2, Pencil, PauseCircle, PlayCircle, UserX } from "lucide-react";
import { toast } from "sonner";
import { cn, formatDateKey } from "@/lib/utils";
import { saveStaffMember, staffAccount } from "@/lib/services/staff-accounts";
import { maskCedula, staffActions, type StaffMember } from "@/lib/staff-pure";
import type { StaffAccountAction } from "@/lib/staff-pure";
import { useConfirm } from "@/lib/use-confirm";
import { usePanelAccess } from "@/components/admin/PanelAccessProvider";
import { staffFailure } from "./staff-failure";

const FIELD =
  "w-full h-9 px-3 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm focus:outline-none focus:border-ojo-gold";
const STATUS_TONE: Record<StaffMember["status"], string> = {
  active: "text-ojo-ok border-ojo-ok/40",
  pending: "text-ojo-gold border-ojo-gold/40",
  suspended: "text-ojo-warn border-ojo-warn/40",
  terminated: "text-ojo-muted border-ojo-line",
};

/**
 * Una persona del personal (G04): ficha, roles y acciones. Restablecer pide
 * `staff.reset_password`; suspender, reactivar, dar de baja y editar,
 * `staff.manage`. La base vuelve a decidir cada una.
 */
export default function StaffRow({
  member,
  roles,
  onPassword,
}: {
  member: StaffMember;
  roles: string;
  onPassword: (name: string, password: string) => void;
}) {
  const t = useTranslations("admin.management.staff_accounts");
  const locale = useLocale();
  const router = useRouter();
  const { can } = usePanelAccess();
  const ask = useConfirm();
  const [busy, setBusy] = useState(false);
  const [editing, setEditing] = useState(false);
  const actions = staffActions(member.status);
  const manage = can("staff.manage");

  async function run(
    action: StaffAccountAction,
    confirmKey?: "confirm_suspend" | "confirm_terminate"
  ) {
    if (
      confirmKey &&
      !(await ask({
        message: t(confirmKey, { name: member.full_name }),
        // Dar de baja no se deshace; suspender sí (reactivar).
        danger: action === "terminate",
        okLabel: t(action),
      }))
    )
      return;
    setBusy(true);
    const result = await staffAccount(action, { member_id: member.id });
    setBusy(false);
    if (!result.ok) return toast.error(staffFailure(result, t));
    if (result.temporary_password)
      onPassword(member.full_name, result.temporary_password);
    else toast.success(t(`done_${action}`));
    router.refresh();
  }

  async function save(form: HTMLFormElement) {
    const d = new FormData(form);
    setBusy(true);
    const result = await saveStaffMember({
      id: member.id,
      full_name: String(d.get("full_name") ?? ""),
      cedula: String(d.get("cedula") ?? ""),
      phone: String(d.get("phone") ?? "") || null,
    });
    setBusy(false);
    if (!result.ok) return toast.error(staffFailure(result, t));
    toast.success(t("saved"));
    setEditing(false);
    router.refresh();
  }

  const button =
    "inline-flex items-center gap-1.5 rounded-full border border-ojo-line px-3 py-1.5 text-xs text-ojo-cream/80 hover:border-ojo-gold hover:text-ojo-gold disabled:opacity-50";
  return (
    <li className="py-4 space-y-3" data-staff={member.email}>
      <div className="flex flex-wrap items-start gap-3">
        <div className="flex-1 min-w-0">
          <p className="text-sm text-ojo-cream">
            {member.full_name}
            <span
              className={cn(
                "ml-2 rounded-full border px-2 py-0.5 text-[10px] uppercase tracking-[0.15em]",
                STATUS_TONE[member.status]
              )}
              data-testid="staff-status"
            >
              {t(`status.${member.status}`)}
            </span>
            {member.status === "active" && member.must_change_password && (
              <span className="ml-2 text-[11px] text-ojo-gold">
                {t("pending_change")}
              </span>
            )}
          </p>
          <p className="mt-1 text-xs text-ojo-cream/70 break-all">
            {member.email}
            {member.phone && ` · ${member.phone}`}
            {member.cedula && ` · ${maskCedula(member.cedula)}`}
          </p>
          <p className="mt-1 text-xs text-ojo-cream/70">
            {roles || t("no_roles")} ·{" "}
            {t("hired", {
              date: formatDateKey(member.hired_on, locale),
            })}
          </p>
        </div>
        <div className="flex flex-wrap gap-1.5">
          {busy && <Loader2 className="w-4 h-4 animate-spin text-ojo-gold self-center" />}
          {actions.reset && can("staff.reset_password") && (
            <button
              type="button"
              disabled={busy}
              onClick={() => void run("reset_password")}
              className={button}
            >
              <KeyRound className="w-3.5 h-3.5" /> {t("reset")}
            </button>
          )}
          {manage && actions.suspend && (
            <button
              type="button"
              disabled={busy}
              onClick={() => void run("suspend", "confirm_suspend")}
              className={button}
            >
              <PauseCircle className="w-3.5 h-3.5" /> {t("suspend")}
            </button>
          )}
          {manage && actions.reactivate && (
            <button
              type="button"
              disabled={busy}
              onClick={() => void run("reactivate")}
              className={button}
            >
              <PlayCircle className="w-3.5 h-3.5" /> {t("reactivate")}
            </button>
          )}
          {manage && actions.terminate && (
            <button
              type="button"
              disabled={busy}
              onClick={() => void run("terminate", "confirm_terminate")}
              className={button}
            >
              <UserX className="w-3.5 h-3.5" /> {t("terminate")}
            </button>
          )}
          {manage && member.status !== "terminated" && (
            <button
              type="button"
              disabled={busy}
              onClick={() => setEditing((e) => !e)}
              className={button}
              aria-expanded={editing}
            >
              <Pencil className="w-3.5 h-3.5" /> {t("edit")}
            </button>
          )}
        </div>
      </div>
      {editing && (
        <form
          className="grid gap-2 sm:grid-cols-4"
          onSubmit={(ev) => {
            ev.preventDefault();
            void save(ev.currentTarget);
          }}
        >
          <input
            name="full_name"
            defaultValue={member.full_name}
            required
            maxLength={120}
            aria-label={t("full_name")}
            className={FIELD}
          />
          <input
            name="cedula"
            defaultValue={member.cedula ?? ""}
            required
            pattern="[0-9]{10}"
            maxLength={10}
            aria-label={t("cedula")}
            className={FIELD}
          />
          <input
            name="phone"
            defaultValue={member.phone ?? ""}
            maxLength={20}
            aria-label={t("phone")}
            className={FIELD}
          />
          <button
            type="submit"
            disabled={busy}
            className="h-9 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black text-sm font-medium disabled:opacity-50"
          >
            {t("save")}
          </button>
        </form>
      )}
    </li>
  );
}
