"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { Loader2, Plus, Trash2 } from "lucide-react";
import { toast } from "sonner";
import { failureMessage } from "@/lib/services/settings";
import { deleteBranchPermit, saveBranchPermit } from "@/lib/services/branches";
import {
  PERMIT_KINDS,
  permitState,
  type Branch,
  type BranchPermit,
  type PermitKind,
} from "@/lib/branches-pure";
import { cn } from "@/lib/utils";
import { useConfirm } from "@/lib/use-confirm";
import { FIELD } from "@/components/admin/accounting/ui";

const STATE_CLASS = {
  expired: "text-ojo-danger",
  soon: "text-ojo-warn",
  ok: "text-ojo-ok",
  no_date: "text-ojo-cream/70",
} as const;

/**
 * Permisos de funcionamiento por sucursal (G02, docs/25 §5.2): LUAE,
 * turismo, bomberos, sanitario u otro, con su vencimiento y el aviso de los
 * que vencen en 30 días. La patente va por entidad legal, no por local.
 * Borrar un permiso pregunta antes (G02b).
 */
export default function PermitsPanel({
  permits,
  branches,
  todayKey,
}: {
  permits: BranchPermit[];
  branches: Branch[];
  todayKey: string;
}) {
  const t = useTranslations("admin.management.branches");
  const router = useRouter();
  const ask = useConfirm();
  const [busy, setBusy] = useState(false);
  const [kind, setKind] = useState<PermitKind>("luae");
  const branchName = (id: string) => branches.find((b) => b.id === id)?.name ?? "";

  async function run(
    action: Promise<Parameters<typeof failureMessage>[0]>,
    form?: HTMLFormElement
  ) {
    setBusy(true);
    const failure = failureMessage(await action);
    setBusy(false);
    if (failure) return toast.error(failure);
    toast.success(t("saved"));
    form?.reset();
    router.refresh();
  }

  async function removePermit(id: string) {
    if (!(await ask({ message: t("confirm_delete_permit"), danger: true }))) return;
    await run(deleteBranchPermit(id));
  }

  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-4"
      data-testid="branch-permits"
    >
      <div>
        <h2 className="font-display text-xl text-ojo-cream">{t("permits_title")}</h2>
        <p className="mt-1 text-xs text-ojo-cream/70">{t("permits_hint")}</p>
      </div>
      {permits.length === 0 ? (
        <p className="text-sm text-ojo-cream/70">{t("no_permits")}</p>
      ) : (
        <ul className="divide-y divide-ojo-line/60 text-sm">
          {permits.map((p) => {
            const { state, days } = permitState(p.expires_on, todayKey);
            return (
              <li
                key={p.id}
                className="flex flex-wrap items-center justify-between gap-2 py-2"
              >
                <span className="text-ojo-cream/85">
                  {p.kind === "otro" ? p.label : t(`permit_kinds.${p.kind}`)}
                  {p.number && <span className="text-ojo-cream/70"> · {p.number}</span>}
                  <span className="text-ojo-cream/70"> · {branchName(p.branch_id)}</span>
                </span>
                <span className="flex items-center gap-3">
                  <span
                    className={cn("text-xs", STATE_CLASS[state])}
                    data-testid="permit-state"
                  >
                    {state === "no_date"
                      ? t("permit_no_date")
                      : t(`permit_${state}`, {
                          date: p.expires_on ?? "",
                          days: Math.abs(days ?? 0),
                        })}
                  </span>
                  <button
                    type="button"
                    disabled={busy}
                    onClick={() => void removePermit(p.id)}
                    className="text-ojo-cream/65 hover:text-ojo-ember"
                    aria-label={t("delete_permit")}
                  >
                    <Trash2 className="w-4 h-4" />
                  </button>
                </span>
              </li>
            );
          })}
        </ul>
      )}
      <form
        className="grid gap-3 sm:grid-cols-2"
        onSubmit={(ev) => {
          ev.preventDefault();
          const form = ev.currentTarget;
          const d = new FormData(form);
          void run(
            saveBranchPermit({
              branch_id: String(d.get("branch_id") ?? ""),
              kind,
              label: String(d.get("label") ?? ""),
              number: String(d.get("number") ?? ""),
              expires_on: String(d.get("expires_on") ?? ""),
              notes: "",
            }),
            form
          );
        }}
      >
        <select
          name="branch_id"
          defaultValue={branches[0]?.id}
          className={FIELD}
          aria-label={t("branch")}
        >
          {branches.map((b) => (
            <option key={b.id} value={b.id}>
              {b.name}
            </option>
          ))}
        </select>
        <select
          value={kind}
          onChange={(ev) => setKind(ev.target.value as PermitKind)}
          className={FIELD}
          aria-label={t("permit_kind")}
        >
          {PERMIT_KINDS.map((k) => (
            <option key={k} value={k}>
              {t(`permit_kinds.${k}`)}
            </option>
          ))}
        </select>
        {kind === "otro" && (
          <input
            name="label"
            required
            maxLength={80}
            placeholder={t("permit_label")}
            className={FIELD}
            aria-label={t("permit_label")}
          />
        )}
        <input
          name="number"
          maxLength={60}
          placeholder={t("permit_number")}
          className={FIELD}
          aria-label={t("permit_number")}
        />
        <label className="block">
          <span className="text-[10px] tracking-[0.2em] uppercase text-ojo-muted mb-1 block">
            {t("expires_on")}
          </span>
          <input type="date" name="expires_on" className={FIELD} />
        </label>
        <button
          type="submit"
          disabled={busy}
          className="sm:col-span-2 inline-flex items-center justify-center gap-2 h-10 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black text-sm font-medium disabled:opacity-50"
        >
          {busy ? (
            <Loader2 className="w-4 h-4 animate-spin" />
          ) : (
            <Plus className="w-4 h-4" />
          )}
          {t("add_permit")}
        </button>
      </form>
    </section>
  );
}
