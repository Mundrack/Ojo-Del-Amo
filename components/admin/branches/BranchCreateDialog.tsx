"use client";

import { useId } from "react";
import { useTranslations } from "next-intl";
import { Loader2, Plus } from "lucide-react";
import Dialog from "@/components/ui/Dialog";
import { saveBranch } from "@/lib/services/branches";
import type { OrgTreeNode } from "@/lib/branches-pure";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { FIELD, LABEL } from "@/components/admin/accounting/ui";
import { BUTTON, PRIMARY } from "@/components/admin/branches/ui";

/**
 * Ventana para una sucursal nueva (G02b): nace «por abrir» y, si se pidió
 * desde un nivel del tablero, ya cuelga de él. La base la crea con sus dos
 * cajas (principal y web) y la registra en la bitácora. El padre la monta
 * con `key` para que arranque limpia cada vez. Desde D116 avisa que todas las
 * sucursales comparten un solo inventario y las mismas recetas mientras el
 * dueño no decida D-2 (docs/29 §9.2).
 */
export default function BranchCreateDialog({
  open,
  onClose,
  tree,
  unitId,
}: {
  open: boolean;
  onClose: () => void;
  tree: OrgTreeNode[];
  unitId: string | null;
}) {
  const t = useTranslations("admin.management.branches");
  const { busy, run } = useRpcRunner();
  const titleId = useId();

  async function submit(d: FormData) {
    const saved = await run(
      saveBranch({
        name: String(d.get("name") ?? ""),
        address: String(d.get("address") ?? ""),
        city: String(d.get("city") ?? ""),
        status: "planned",
        org_unit_id: String(d.get("org_unit_id") ?? "") || null,
      }),
      t("saved")
    );
    if (saved) onClose();
  }

  return (
    <Dialog
      open={open}
      onClose={onClose}
      labelledBy={titleId}
      variant="dialog"
      panelClassName="w-full max-w-lg bg-ojo-charcoal border border-ojo-line rounded-3xl p-5 md:p-6"
    >
      <h2 id={titleId} className="font-display text-xl text-ojo-cream">
        {t("add_branch")}
      </h2>
      <p
        role="note"
        className="mt-3 rounded-2xl border border-ojo-warn/50 p-3 text-sm text-ojo-warn"
        data-testid="branch-shared-stock-notice"
      >
        {t("own_stock_notice")}
      </p>
      <form
        className="mt-4 grid gap-3 sm:grid-cols-2"
        onSubmit={(ev) => {
          ev.preventDefault();
          void submit(new FormData(ev.currentTarget));
        }}
      >
        <input
          name="name"
          required
          maxLength={120}
          placeholder={t("new_branch_name")}
          className={FIELD}
          aria-label={t("new_branch_name")}
        />
        <input
          name="city"
          maxLength={80}
          placeholder={t("city")}
          className={FIELD}
          aria-label={t("city")}
        />
        <input
          name="address"
          maxLength={200}
          placeholder={t("address")}
          className={`${FIELD} sm:col-span-2`}
          aria-label={t("address")}
        />
        <label className="block space-y-1 sm:col-span-2">
          <span className={LABEL}>{t("org_unit")}</span>
          <select name="org_unit_id" defaultValue={unitId ?? ""} className={FIELD}>
            <option value="">{t("no_unit")}</option>
            {tree.map((u) => (
              <option key={u.id} value={u.id}>
                {"— ".repeat(u.depth)}
                {u.name}
              </option>
            ))}
          </select>
        </label>
        <div className="flex flex-wrap justify-end gap-2 border-t border-ojo-line/60 pt-4 sm:col-span-2">
          <button type="button" onClick={onClose} className={BUTTON}>
            {t("cancel")}
          </button>
          <button type="submit" disabled={busy} className={PRIMARY}>
            {busy ? (
              <Loader2 className="w-4 h-4 animate-spin" aria-hidden />
            ) : (
              <Plus className="w-4 h-4" aria-hidden />
            )}
            {t("save")}
          </button>
        </div>
      </form>
    </Dialog>
  );
}
