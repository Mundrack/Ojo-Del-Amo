"use client";

import { useState } from "react";
import { useTranslations } from "next-intl";
import { Loader2, Plus } from "lucide-react";
import { saveCashRegister } from "@/lib/services/branches";
import type { CashRegister } from "@/lib/branches-pure";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { FIELD } from "@/components/admin/accounting/ui";
import { BUTTON } from "@/components/admin/branches/ui";
import RegisterDialog from "@/components/admin/branches/RegisterDialog";
import { cn } from "@/lib/utils";

/**
 * Las cajas de una sucursal (G02b): un chip por caja que abre su ventana
 * (nombre, activar o desactivar, borrar) y el formulario de agregar. Tocar
 * un chip ya no cambia nada al instante: abre la ventana, igual que en el
 * tablero. La web no se toca desde aquí: recibe los pedidos de la página.
 */
export default function RegisterChips({
  branchId,
  registers,
}: {
  branchId: string;
  registers: CashRegister[];
}) {
  const t = useTranslations("admin.management.branches");
  const { busy, run } = useRpcRunner();
  const [editing, setEditing] = useState<CashRegister | null>(null);
  const [newName, setNewName] = useState("");

  async function add() {
    const saved = await run(
      saveCashRegister({ branch_id: branchId, name: newName, active: true }),
      t("saved")
    );
    if (saved) setNewName("");
  }

  return (
    <div>
      <p className="text-[10px] tracking-[0.2em] uppercase text-ojo-muted mb-2">
        {t("registers")}
      </p>
      <ul className="flex flex-wrap gap-2">
        {registers.map((r) => (
          <li key={r.id} data-testid="register-chip">
            <button
              type="button"
              disabled={busy || r.kind === "web"}
              onClick={() => setEditing(r)}
              title={r.kind === "web" ? t("web_register_hint") : t("register_chip_hint")}
              className={cn(
                "min-h-11 rounded-full border px-3 text-xs disabled:opacity-60",
                r.active
                  ? "border-ojo-gold/50 text-ojo-cream hover:bg-ojo-gold/10"
                  : "border-ojo-line text-ojo-cream/65 line-through"
              )}
            >
              {r.name} · {t(`register_kinds.${r.kind}`)}
            </button>
          </li>
        ))}
      </ul>
      <form
        className="mt-3 flex items-center gap-2"
        onSubmit={(ev) => {
          ev.preventDefault();
          void add();
        }}
      >
        <input
          required
          maxLength={60}
          value={newName}
          onChange={(ev) => setNewName(ev.target.value)}
          placeholder={t("register_name")}
          className={FIELD}
          aria-label={t("register_name")}
        />
        <button type="submit" disabled={busy} className={cn(BUTTON, "shrink-0")}>
          {busy ? (
            <Loader2 className="w-3.5 h-3.5 animate-spin" aria-hidden />
          ) : (
            <Plus className="w-3.5 h-3.5" aria-hidden />
          )}
          {t("add_register")}
        </button>
      </form>
      <RegisterDialog
        key={editing?.id ?? "none"}
        register={editing}
        open={editing !== null}
        onClose={() => setEditing(null)}
      />
    </div>
  );
}
