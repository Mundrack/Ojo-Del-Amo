"use client";

import { useEffect, useRef } from "react";
import { AnimatePresence, m, type Variants } from "framer-motion";
import { cn } from "@/lib/utils";
import { useModalFocus } from "@/lib/use-modal-focus";
import { useScrollLock } from "@/lib/use-scroll-lock";

/**
 * Ventana modal base y accesible (H04, A11Y-03; regla F2 de docs/00 desde
 * H33). Todo modal nuevo la usa:
 *
 * - `role="dialog"`, `aria-modal` y título enlazado con `labelledBy`;
 * - el foco entra al abrir, queda atrapado con Tab y vuelve al botón que la
 *   abrió al cerrar;
 * - Esc y el clic en el fondo cierran;
 * - desde la fila 2.1 (celular y tableta), el fondo no se desplaza mientras
 *   está abierta (`useScrollLock`) y el panel nunca pasa del alto visible
 *   (`--ojo-dialog-max-h`): si su contenido es más largo, se desplaza dentro.
 *   Un panel con cabecera y pie fijos pasa `max-h-…` y `flex flex-col` y
 *   desplaza solo su parte del medio.
 *
 * `variant="sheet"` sube desde abajo en el celular (hoja) y queda centrada en
 * pantallas grandes; `variant="dialog"` aparece centrada con un leve zoom;
 * `variant="drawer"` entra desde la izquierda a todo el alto (el menú del
 * panel bajo `lg`, fila 2.1): el panel pone su ancho y su relleno.
 *
 * El foco (entrar, atrapar Tab, Esc y volver) vive en `useModalFocus` desde
 * B6.8, para que lo usen también las capas que no se montan sobre `Dialog`.
 */

const SHEET_OFFSET_PX = 80;
const DIALOG_START_SCALE = 0.96;
/** El cajón entra desde fuera de la pantalla, por la izquierda. */
const DRAWER_HIDDEN_X = "-100%";
/** El resorte con el que el cajón del panel ya entraba antes de pasar a Dialog. */
const DRAWER_SPRING = { type: "spring", damping: 26, stiffness: 240 } as const;

type Variant = "dialog" | "sheet" | "drawer";

/** Cómo entra (`shown`) y sale (`hidden`) el panel de cada variante (framer-motion). */
const MOTION: Record<Variant, Variants> = {
  sheet: { hidden: { y: SHEET_OFFSET_PX, opacity: 0 }, shown: { y: 0, opacity: 1 } },
  dialog: {
    hidden: { scale: DIALOG_START_SCALE, opacity: 0 },
    shown: { scale: 1, opacity: 1 },
  },
  drawer: { hidden: { x: DRAWER_HIDDEN_X }, shown: { x: 0 } },
};

/** Dónde queda el panel dentro del velo. */
const LAYOUT: Record<Variant, string> = {
  sheet: "justify-center items-end md:items-center p-0 md:p-6",
  dialog: "justify-center items-center p-4 md:p-6",
  drawer: "justify-start items-stretch p-0",
};

export interface DialogProps {
  open: boolean;
  onClose: () => void;
  /** Id del elemento que hace de título. */
  labelledBy: string;
  children: React.ReactNode;
  variant?: Variant;
  /** Clases del panel (ancho, fondo, bordes, relleno). */
  panelClassName?: string;
  /** `alertdialog` para una confirmación que interrumpe (G02b). */
  role?: "dialog" | "alertdialog";
  /** Id del elemento que describe la ventana (el mensaje de una confirmación). */
  describedBy?: string;
}

export default function Dialog({
  open,
  onClose,
  labelledBy,
  children,
  variant = "sheet",
  panelClassName,
  role = "dialog",
  describedBy,
}: DialogProps) {
  const panelRef = useRef<HTMLDivElement>(null);
  // El clic en el fondo cierra con el `onClose` de ahora (el de este render).
  const onCloseRef = useRef(onClose);
  useEffect(() => {
    onCloseRef.current = onClose;
  });
  useScrollLock(open);
  useModalFocus(panelRef, open, onClose);

  const sheet = variant === "sheet";
  const drawer = variant === "drawer";

  return (
    <AnimatePresence>
      {open && (
        <m.div
          initial={{ opacity: 0 }}
          animate={{ opacity: 1 }}
          exit={{ opacity: 0 }}
          onClick={() => onCloseRef.current()}
          className={cn(
            "fixed inset-0 z-[70] bg-black/70 backdrop-blur-sm flex overscroll-contain",
            LAYOUT[variant]
          )}
        >
          <m.div
            ref={panelRef}
            role={role}
            aria-modal="true"
            aria-labelledby={labelledBy}
            aria-describedby={describedBy}
            tabIndex={-1}
            variants={MOTION[variant]}
            initial="hidden"
            animate="shown"
            exit="hidden"
            transition={drawer ? DRAWER_SPRING : undefined}
            onClick={(e) => e.stopPropagation()}
            className={cn(
              "focus:outline-none max-h-[var(--ojo-dialog-max-h)] overflow-y-auto overscroll-contain",
              // El cajón va de arriba abajo; su botón de cerrar se ubica dentro.
              drawer && "relative h-full max-h-none",
              panelClassName
            )}
          >
            {children}
            {/* La hoja llega al borde de abajo del celular: deja libre la barra de inicio del iPhone. */}
            {sheet && (
              <div
                aria-hidden
                className="h-[var(--ojo-safe-bottom)] flex-none md:hidden"
              />
            )}
          </m.div>
        </m.div>
      )}
    </AnimatePresence>
  );
}
