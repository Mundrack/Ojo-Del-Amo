"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import dynamic from "next/dynamic";
import { useTranslations } from "next-intl";
import { AlertTriangle, HelpCircle } from "lucide-react";
import { cn } from "@/lib/utils";
import { confirmOptions, type Ask, type ConfirmOptions } from "@/lib/confirm-pure";
import { ConfirmContext } from "@/lib/use-confirm";
import { preloadWhenIdle } from "@/lib/preload-when-idle";
// El oyente de toques de `useModalFocus` (Safari no enfoca el botón que se
// toca) tiene que estar puesto antes del primer toque, y el cuadro se descarga
// después de ese toque: este módulo pequeño se carga de entrada.
import "@/lib/use-modal-focus";

/**
 * El cuadro (con las animaciones de `Dialog`) se descarga la primera vez que se
 * pregunta algo, no en la carga inicial de cada página del panel (presupuesto
 * de JavaScript de H33; con él montado desde el inicio, Órdenes pasaba su tope).
 */
const loadDialog = () => import("@/components/ui/Dialog");
const Dialog = dynamic(loadDialog);

/**
 * Confirmación antes de eliminar o cambiar algo importante (G02b, pedido del
 * dueño el 2026-10-14): un solo cuadro accesible para todo el panel, sobre el
 * `Dialog` base (foco atrapado, Esc cancela, el foco vuelve al botón).
 * `useConfirm()` devuelve una promesa: `if (!(await ask("¿Borrar X?"))) return;`.
 * «No, volver» es el primer botón y recibe el foco: Enter sin leer no borra nada.
 * El botón que confirma dice lo que hace («Sí, eliminar», «Quitar la app»…).
 */
export default function ConfirmProvider({ children }: { children: React.ReactNode }) {
  const t = useTranslations("admin.confirm");
  const [pending, setPending] = useState<ConfirmOptions | null>(null);
  // Se monta con la primera pregunta y se queda (así anima también al cerrarse).
  const [asked, setAsked] = useState(false);
  // Ya descargado cuando llegue la primera pregunta (después de la carga inicial).
  useEffect(() => preloadWhenIdle(loadDialog), []);
  // Se escribe solo en los manejadores (ask y settle), nunca durante el render.
  const resolver = useRef<((ok: boolean) => void) | null>(null);

  const ask = useCallback<Ask>(
    (input) =>
      new Promise((resolve) => {
        // Una pregunta nueva cancela la anterior si quedó abierta.
        resolver.current?.(false);
        resolver.current = resolve;
        setAsked(true);
        setPending(confirmOptions(input));
      }),
    []
  );

  const settle = (ok: boolean) => {
    resolver.current?.(ok);
    resolver.current = null;
    setPending(null);
  };

  const danger = pending?.danger === true;
  return (
    <ConfirmContext.Provider value={ask}>
      {children}
      {asked && (
        <Dialog
          open={pending !== null}
          onClose={() => settle(false)}
          labelledBy="confirm-title"
          describedBy="confirm-message"
          role="alertdialog"
          variant="dialog"
          panelClassName="w-full max-w-md bg-ojo-charcoal border border-ojo-line rounded-3xl p-6"
        >
          <div data-testid="confirm-dialog" className="text-center">
            <div
              className={cn(
                "w-12 h-12 mx-auto rounded-2xl border grid place-items-center",
                danger
                  ? "bg-ojo-danger/10 border-ojo-danger/40 text-ojo-danger"
                  : "bg-ojo-gold/10 border-ojo-gold/30 text-ojo-gold"
              )}
            >
              {danger ? (
                <AlertTriangle className="w-5 h-5" aria-hidden />
              ) : (
                <HelpCircle className="w-5 h-5" aria-hidden />
              )}
            </div>
            <h2 id="confirm-title" className="mt-4 font-display text-2xl text-ojo-cream">
              {pending?.title ?? t("title")}
            </h2>
            <p
              id="confirm-message"
              className="mt-2 text-sm text-ojo-cream/75 whitespace-pre-line"
            >
              {pending?.message}
            </p>
            <div className="mt-6 flex flex-wrap justify-center gap-2">
              <button
                type="button"
                onClick={() => settle(false)}
                data-testid="confirm-cancel"
                className="min-h-11 px-5 rounded-full border border-ojo-line text-sm text-ojo-cream/80 hover:border-ojo-gold hover:text-ojo-gold"
              >
                {t("cancel")}
              </button>
              <button
                type="button"
                onClick={() => settle(true)}
                data-testid="confirm-ok"
                className={cn(
                  "min-h-11 px-5 rounded-full text-sm font-medium",
                  danger
                    ? "border border-ojo-danger/60 text-ojo-danger hover:bg-ojo-danger/10"
                    : "bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black"
                )}
              >
                {pending?.okLabel ?? t(danger ? "ok_delete" : "ok")}
              </button>
            </div>
          </div>
        </Dialog>
      )}
    </ConfirmContext.Provider>
  );
}
