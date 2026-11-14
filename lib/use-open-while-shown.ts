"use client";

import { useCallback, useEffect, useRef, useSyncExternalStore } from "react";
import {
  hiddenFromQuery,
  mustCloseOnResize,
  shownWhileOpen,
  type Breakpoint,
} from "@/lib/breakpoints-pure";

/** true mientras se cumple la media query (en el servidor, false). */
export function useMediaQuery(query: string): boolean {
  const subscribe = useCallback(
    (notify: () => void) => {
      const list = window.matchMedia(query);
      list.addEventListener("change", notify);
      return () => list.removeEventListener("change", notify);
    },
    [query]
  );
  return useSyncExternalStore(
    subscribe,
    () => window.matchMedia(query).matches,
    () => false
  );
}

/**
 * Para una ventana propia que el CSS esconde desde un ancho (`md:hidden`,
 * `lg:hidden`; fila 2.1, docs/07): devuelve true solo mientras está abierta
 * y se ve, y es lo que se pasa a `useScrollLock`. Si la pantalla cruza el
 * corte con la ventana abierta (el iPhone se gira, la ventana de la PC se
 * agranda), el fondo se libera en ese mismo render y `onHidden` la cierra.
 */
export function useOpenWhileShown(
  open: boolean,
  hiddenFrom: Breakpoint,
  onHidden: () => void
): boolean {
  const hidden = useMediaQuery(hiddenFromQuery(hiddenFrom));
  // En una ref: el efecto no se repite porque el padre pase otra función.
  const onHiddenRef = useRef(onHidden);
  useEffect(() => {
    onHiddenRef.current = onHidden;
  });
  useEffect(() => {
    if (mustCloseOnResize(open, hidden)) onHiddenRef.current();
  }, [open, hidden]);
  return shownWhileOpen(open, hidden);
}
