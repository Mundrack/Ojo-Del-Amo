"use client";

import { useRef } from "react";
import { useTranslations } from "next-intl";
import { Copy, KeyRound } from "lucide-react";
import { toast } from "sonner";
import { useModalFocus } from "@/lib/use-modal-focus";
import { useScrollLock } from "@/lib/use-scroll-lock";

/** Esc no cierra este cuadro: la contraseña se ve una sola vez y se cierra con «Listo». */
const KEEP_OPEN = () => {};

/**
 * La contraseña temporal, una sola vez (G04): no se guarda en ningún lado,
 * así que al cerrar este cuadro ya no se puede volver a ver. La persona la
 * cambia en su primer ingreso. B9.4: el foco entra en «Copiar», queda
 * atrapado adentro y, al cerrar, vuelve a lo que lo abrió (regla F2).
 */
export default function TemporaryPasswordDialog({
  name,
  password,
  onClose,
}: {
  name: string;
  password: string;
  onClose: () => void;
}) {
  const t = useTranslations("admin.management.staff_accounts");
  const panelRef = useRef<HTMLDivElement>(null);
  // Fila 2.1: el fondo queda quieto mientras se muestra la contraseña.
  useScrollLock(true);
  useModalFocus(panelRef, true, KEEP_OPEN);

  async function copy() {
    try {
      await navigator.clipboard.writeText(password);
      toast.success(t("copied"));
    } catch {
      toast.error(t("copy_failed"));
    }
  }

  return (
    <div className="fixed inset-0 z-50 grid place-items-center bg-black/70 backdrop-blur-sm px-5 overscroll-contain">
      <div
        ref={panelRef}
        role="dialog"
        aria-modal="true"
        aria-labelledby="temp-password-title"
        className="card-elevated rounded-3xl p-6 md:p-8 w-full max-w-md max-h-[var(--ojo-dialog-max-h)] overflow-y-auto overscroll-contain text-center"
        data-testid="temporary-password"
      >
        <div className="w-12 h-12 mx-auto rounded-2xl bg-ojo-gold/10 border border-ojo-gold/30 grid place-items-center text-ojo-gold">
          <KeyRound className="w-5 h-5" aria-hidden />
        </div>
        <h2
          id="temp-password-title"
          className="mt-4 font-display text-2xl text-ojo-cream"
        >
          {t("temp_title", { name })}
        </h2>
        <p className="mt-2 text-sm text-ojo-cream/70">{t("temp_hint")}</p>
        <p
          className="mt-5 rounded-xl border border-ojo-gold/40 px-4 py-3 font-mono text-lg tracking-wider text-ojo-cream select-all"
          data-testid="temporary-password-value"
        >
          {password}
        </p>
        <div className="mt-5 flex flex-wrap justify-center gap-2">
          <button
            type="button"
            onClick={() => void copy()}
            className="inline-flex items-center gap-2 h-10 px-5 rounded-full border border-ojo-gold/50 text-sm text-ojo-gold hover:bg-ojo-gold/10"
          >
            <Copy className="w-4 h-4" /> {t("copy")}
          </button>
          <button
            type="button"
            onClick={onClose}
            className="h-10 px-5 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black text-sm font-medium"
          >
            {t("temp_done")}
          </button>
        </div>
      </div>
    </div>
  );
}
