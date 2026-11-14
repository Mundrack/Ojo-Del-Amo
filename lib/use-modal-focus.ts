"use client";

import { useEffect, useRef, type RefObject } from "react";

/**
 * El foco de una ventana modal (H04, A11Y-03; B6.8): al abrir entra al
 * primer control, Tab y Shift+Tab quedan atrapados dentro, Esc cierra y, al
 * cerrar, el foco vuelve a lo que la abrió. Lo usan `Dialog` y las capas que
 * no pueden montarse sobre él por su forma (el menú del celular, la hoja del
 * plato del pedido guiado; i18n-a11y-perf-12 de docs/26).
 *
 * Solo la ventana de más arriba atiende Esc y atrapa Tab: desde G02b una
 * confirmación se abre encima de otra ventana y Esc cierra solo la de arriba.
 */
const FOCUSABLE =
  'a[href], button:not([disabled]), input:not([disabled]), select:not([disabled]), textarea:not([disabled]), [tabindex]:not([tabindex="-1"])';

/** Ventanas abiertas, de abajo arriba. */
const openModals: symbol[] = [];

/** Lo que pudo abrir una ventana con el dedo o el ratón. */
const CONTROL = 'button, a[href], summary, [role="button"], input, select, textarea';

/**
 * T3 (B9.4): Safari (WebKit) no enfoca un botón al tocarlo ni al hacer clic,
 * así que al abrir el foco está en <body> y al cerrar no había a dónde
 * volver. Se recuerda el último control tocado como respaldo; con el teclado
 * el foco ya está en el control. El oyente se pone una vez, al cargar el
 * módulo en el navegador: antes del primer toque que abre una ventana.
 */
let lastPointerControl: HTMLElement | null = null;
if (typeof document !== "undefined") {
  document.addEventListener(
    "pointerdown",
    (e) => {
      lastPointerControl =
        e.target instanceof Element ? e.target.closest<HTMLElement>(CONTROL) : null;
    },
    { capture: true, passive: true }
  );
}

/** A dónde vuelve el foco al cerrar: lo enfocado al abrir o, en Safari, lo último tocado. */
function opener(): HTMLElement | null {
  const active = document.activeElement as HTMLElement | null;
  if (active && active !== document.body) return active;
  return lastPointerControl?.isConnected ? lastPointerControl : null;
}

/** Atrapa el foco en `panelRef` mientras `open` (Esc llama a `onClose`). */
export function useModalFocus(
  panelRef: RefObject<HTMLElement | null>,
  open: boolean,
  onClose: () => void
): void {
  // En una ref para que el efecto no se repita en cada render: si dependiera
  // de `onClose`, el foco saltaría al primer campo mientras se escribe.
  const onCloseRef = useRef(onClose);
  useEffect(() => {
    onCloseRef.current = onClose;
  });

  useEffect(() => {
    if (!open) return;
    const previous = opener();
    const panel = panelRef.current;
    (panel?.querySelector<HTMLElement>(FOCUSABLE) ?? panel)?.focus();
    const token = Symbol("modal");
    openModals.push(token);
    const isTop = () => openModals[openModals.length - 1] === token;

    function onKeyDown(e: KeyboardEvent) {
      if (!isTop()) return;
      if (e.key === "Escape") {
        e.preventDefault();
        onCloseRef.current();
        return;
      }
      if (e.key !== "Tab" || !panel) return;
      const items = Array.from(panel.querySelectorAll<HTMLElement>(FOCUSABLE));
      if (items.length === 0) {
        e.preventDefault();
        return;
      }
      const first = items[0];
      const last = items[items.length - 1];
      const inside = panel.contains(document.activeElement);
      if (e.shiftKey && (document.activeElement === first || !inside)) {
        e.preventDefault();
        last.focus();
      } else if (!e.shiftKey && (document.activeElement === last || !inside)) {
        e.preventDefault();
        first.focus();
      }
    }

    document.addEventListener("keydown", onKeyDown);
    return () => {
      document.removeEventListener("keydown", onKeyDown);
      const at = openModals.lastIndexOf(token);
      if (at >= 0) openModals.splice(at, 1);
      previous?.focus?.();
    };
  }, [open, panelRef]);
}
