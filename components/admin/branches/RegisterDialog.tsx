"use client";

import { useId } from "react";
import { useTranslations } from "next-intl";
import { Loader2, Power, Save, Trash2 } from "lucide-react";
import Dialog from "@/components/ui/Dialog";
import { deleteCashRegister, saveCashRegister } from "@/lib/services/branches";
import type { CashRegister } from "@/lib/branches-pure";
import { useConfirm } from "@/lib/use-confirm";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { FIELD } from "@/components/admin/accounting/ui";
import { BUTTON, DANGER, PRIMARY } from "@/components/admin/branches/ui";

/**
 * Ventana de una caja (G02b): cambiar el nombre, activarla o desactivarla
 * (con pregunta) y borrarla si nunca se usó (pregunta de peligro). La base
 * decide: la web no se desactiva, la única caja activa de una sucursal
 * abierta no se apaga ni se borra, y una caja con historial no se borra; su
 * `message` se muestra tal cual. El padre la monta con `key` para que el
 * formulario arranque limpio con cada caja.
 */
export default function RegisterDialog({
  register,
  open,
  onClose,
}: {
  register: CashRegister | null;
  open: boolean;
  onClose: () => void;
}) {
  const t = useTranslations("admin.management.branches");
  const ask = useConfirm();
  const { busy, run } = useRpcRunner();
  const titleId = useId();
  if (!register) return null;
  const { id, name, active } = register;

  async function rename(form: FormData) {
    const saved = await run(
      saveCashRegister({ id, name: String(form.get("name") ?? ""), active }),
      t("saved")
    );
    if (saved) onClose();
  }

  async function toggleActive() {
    if (
      active &&
      !(await ask({
        message: t("confirm_deactivate_register", { name }),
        okLabel: t("deactivate"),
      }))
    )
      return;
    const saved = await run(saveCashRegister({ id, name, active: !active }), t("saved"));
    if (saved) onClose();
  }

  async function remove() {
    if (!(await ask({ message: t("confirm_delete_register", { name }), danger: true })))
      return;
    const deleted = await run(deleteCashRegister(id), t("saved"));
    if (deleted) onClose();
  }

  return (
    <Dialog
      open={open}
      onClose={onClose}
      labelledBy={titleId}
      variant="dialog"
      panelClassName="w-full max-w-md bg-ojo-charcoal border border-ojo-line rounded-3xl p-5 md:p-6"
    >
      <h2 id={titleId} className="font-display text-xl text-ojo-cream">
        {t("register_title", { name })}
      </h2>
      <p className="mt-1 text-xs text-ojo-cream/70">{t("register_hint")}</p>
      <form
        className="mt-4 space-y-4"
        onSubmit={(ev) => {
          ev.preventDefault();
          void rename(new FormData(ev.currentTarget));
        }}
      >
        <input
          name="name"
          required
          maxLength={60}
          defaultValue={name}
          className={FIELD}
          aria-label={t("name")}
        />
        <div className="flex flex-wrap gap-2">
          <button
            type="button"
            disabled={busy}
            onClick={() => void toggleActive()}
            className={BUTTON}
          >
            <Power className="w-3.5 h-3.5" aria-hidden />
            {t(active ? "deactivate" : "activate")}
          </button>
          <button
            type="button"
            disabled={busy}
            onClick={() => void remove()}
            data-testid="register-delete"
            className={DANGER}
          >
            <Trash2 className="w-3.5 h-3.5" aria-hidden />
            {t("delete_register")}
          </button>
        </div>
        <div className="flex flex-wrap justify-end gap-2 border-t border-ojo-line/60 pt-4">
          <button type="button" onClick={onClose} className={BUTTON}>
            {t("cancel")}
          </button>
          <button type="submit" disabled={busy} className={PRIMARY}>
            {busy ? (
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
