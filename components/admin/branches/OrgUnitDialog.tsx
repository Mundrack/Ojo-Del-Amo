"use client";

import { useId, useState } from "react";
import { useTranslations } from "next-intl";
import { Loader2, Save, Store, Trash2 } from "lucide-react";
import { toast } from "sonner";
import Dialog from "@/components/ui/Dialog";
import { failureMessage } from "@/lib/services/settings";
import { createOrgUnitKind, deleteOrgUnit, saveOrgUnit } from "@/lib/services/branches";
import {
  canMoveUnit,
  type OrgTreeNode,
  type OrgUnit,
  type OrgUnitKind,
} from "@/lib/branches-pure";
import { useConfirm } from "@/lib/use-confirm";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { FIELD, LABEL } from "@/components/admin/accounting/ui";
import { BUTTON, DANGER, PRIMARY } from "@/components/admin/branches/ui";
import SelectWithCreate, { CREATE_OPTION } from "@/components/admin/SelectWithCreate";

/**
 * Ventana para crear o editar un nivel del árbol (G02b): nombre, tipo (con
 * «crear nueva opción», R30) y de qué cuelga (los destinos que harían un
 * ciclo van deshabilitados; la base lo vuelve a comprobar). Al editar, además,
 * «Agregar sucursal en este nivel» y «Borrar este nivel» con pregunta. El
 * padre la monta con `key` para que arranque limpia con cada nivel.
 */
export default function OrgUnitDialog({
  open,
  onClose,
  onAddBranch,
  kinds,
  tree,
  units,
  unit,
  parentId,
}: {
  open: boolean;
  onClose: () => void;
  onAddBranch: (unitId: string) => void;
  kinds: OrgUnitKind[];
  tree: OrgTreeNode[];
  units: OrgUnit[];
  unit?: OrgUnit;
  parentId: string | null;
}) {
  const t = useTranslations("admin.management.branches");
  const ask = useConfirm();
  const { busy, run } = useRpcRunner();
  const titleId = useId();
  const [kind, setKind] = useState(unit?.kind_id ?? kinds[0]?.id ?? "");
  // `busy` solo cubre la RPC del nivel; con «Crear nueva opción…» hay otra
  // antes (el tipo) y un doble toque en «Guardar» crearía dos niveles iguales.
  const [saving, setSaving] = useState(false);
  const working = busy || saving;

  async function submit(d: FormData) {
    if (saving) return;
    setSaving(true);
    try {
      let kindId = kind;
      if (kind === CREATE_OPTION) {
        // Dos RPC seguidas (el tipo y luego el nivel), como en G02.
        const created = await createOrgUnitKind(String(d.get("new_kind") ?? ""));
        const failure = failureMessage(created);
        if (failure) {
          toast.error(failure);
          return;
        }
        kindId = String((created.result as { id?: string } | null)?.id ?? "");
      }
      const saved = await run(
        saveOrgUnit({
          ...(unit ? { id: unit.id } : {}),
          name: String(d.get("name") ?? ""),
          kind_id: kindId,
          parent_id: String(d.get("parent_id") ?? "") || null,
        }),
        t("saved")
      );
      if (saved) onClose();
    } finally {
      setSaving(false);
    }
  }

  async function remove() {
    if (!unit) return;
    if (
      !(await ask({
        message: t("confirm_delete_unit", { name: unit.name }),
        danger: true,
      }))
    )
      return;
    const deleted = await run(deleteOrgUnit(unit.id), t("saved"));
    if (deleted) onClose();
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
        {t(unit ? "edit_unit" : "add_unit")}
      </h2>
      <form
        className="mt-4 grid gap-3"
        onSubmit={(ev) => {
          ev.preventDefault();
          void submit(new FormData(ev.currentTarget));
        }}
      >
        <input
          name="name"
          required
          maxLength={120}
          defaultValue={unit?.name ?? ""}
          placeholder={t("unit_name")}
          className={FIELD}
          aria-label={t("unit_name")}
        />
        <div className="space-y-1">
          <span className={LABEL}>{t("unit_kind")}</span>
          <SelectWithCreate
            options={kinds}
            value={kind}
            onChange={setKind}
            label={t("unit_kind")}
            createLabel={t("new_kind")}
            newNameLabel={t("new_kind_name")}
            newName="new_kind"
            className={FIELD}
          />
        </div>
        <label className="block space-y-1">
          <span className={LABEL}>{t("unit_parent")}</span>
          <select name="parent_id" defaultValue={parentId ?? ""} className={FIELD}>
            <option value="">{t("top_level")}</option>
            {tree.map((u) => (
              <option
                key={u.id}
                value={u.id}
                disabled={unit !== undefined && !canMoveUnit(units, unit.id, u.id)}
              >
                {"— ".repeat(u.depth)}
                {u.name}
              </option>
            ))}
          </select>
        </label>
        {unit && (
          <div className="flex flex-wrap gap-2 border-t border-ojo-line/60 pt-3">
            <button type="button" onClick={() => onAddBranch(unit.id)} className={BUTTON}>
              <Store className="w-3.5 h-3.5" aria-hidden />
              {t("add_branch_here")}
            </button>
            <button
              type="button"
              disabled={working}
              onClick={() => void remove()}
              data-testid="unit-delete"
              className={DANGER}
            >
              <Trash2 className="w-3.5 h-3.5" aria-hidden />
              {t("delete_unit_button")}
            </button>
          </div>
        )}
        <div className="flex flex-wrap justify-end gap-2 border-t border-ojo-line/60 pt-4">
          <button type="button" onClick={onClose} className={BUTTON}>
            {t("cancel")}
          </button>
          <button type="submit" disabled={working} className={PRIMARY}>
            {working ? (
              <Loader2 className="w-4 h-4 animate-spin" aria-hidden />
            ) : (
              <Save className="w-4 h-4" aria-hidden />
            )}
            {t("save")}
          </button>
        </div>
      </form>
    </Dialog>
  );
}
