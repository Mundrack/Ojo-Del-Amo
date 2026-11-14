"use client";

import { useEffect } from "react";
import { createScrollLock, type ScrollLock } from "@/lib/scroll-lock-pure";

/** El bloqueo del documento, uno solo para todas las ventanas (se crea al primer uso). */
let documentLock: ScrollLock | null = null;

function lockOfDocument(): ScrollLock {
  documentLock ??= createScrollLock({
    root: document.documentElement,
    body: document.body,
    scrollY: () => window.scrollY,
    // "instant": el <html> desplaza suave y la vuelta se vería como un salto animado.
    scrollTo: (y) => window.scrollTo({ top: y, left: 0, behavior: "instant" }),
    hasScrollbar: () => window.innerWidth > document.documentElement.clientWidth,
    route: () => window.location.pathname,
  });
  return documentLock;
}

/**
 * Mientras `active` es true, el fondo de la página no se desplaza (fila 2.1,
 * docs/07): lo usan `components/ui/Dialog` y las ventanas que todavía no
 * pasan por él (carrito, selector de plato, checkout, menús del celular).
 * Al cerrar (o desmontar) se libera y la página vuelve a donde estaba (si un
 * enlace de la ventana cambió de página, la nueva queda arriba); con
 * ventanas anidadas, el fondo se libera al cerrar la última. El contenido de
 * la ventana tiene que desplazarse solo (`overflow-y-auto`). Una ventana que
 * el CSS esconde desde un ancho (`md:hidden`, `lg:hidden`) pasa
 * `useOpenWhileShown(...)` en vez de `open`: así no deja el fondo bloqueado
 * al girar el teléfono o agrandar la ventana.
 */
export function useScrollLock(active: boolean): void {
  useEffect(() => {
    if (!active) return;
    return lockOfDocument().lock();
  }, [active]);
}

/**
 * Para un enlace que cierra su ventana al tocarlo y abre otra página: al
 * liberarse, el fondo no vuelve a la altura de la página vieja. Sin esto,
 * Next.js bajaba la página nueva hasta dejar su título bajo la barra fija
 * del panel (el cajón del celular, fila 2.1).
 */
export function forgetScrollPosition(): void {
  documentLock?.forget();
}
