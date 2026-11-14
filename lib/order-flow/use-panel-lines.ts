"use client";

import { useCallback, useState } from "react";
import type { CartLine } from "@/lib/cart-store";

/** Tope de líneas de una orden (el de la base y del carrito). */
const MAX_LINES = 50;
/** Cuánto se ve el aviso al guardar; el de out_of_stock dura más, para leer qué se acabó. */
export const SAVE_TOAST_MS = 5000;
export const OUT_OF_STOCK_TOAST_MS = 9000;

let lineSeq = 0;

/**
 * Las líneas de una orden del panel (6.1 C): de esa orden, nunca del carrito
 * del cliente. `addLine` recibe el plato de la pantalla del plato (false si
 * ya no cabe) y `actions` cambia la cantidad (0 la quita) o quita la línea.
 * Las comparten «Nueva orden» (`usePanelOrder`) y, desde F-247, «Agregar
 * platos» de la tarjeta del pedido; antes vivían dentro de `usePanelOrder`.
 */
export function usePanelLines() {
  const [lines, setLines] = useState<CartLine[]>([]);

  /** Un plato desde la pantalla del plato: a las líneas de esta orden. */
  const addLine = useCallback(
    (line: Omit<CartLine, "id" | "quantity"> & { quantity?: number }): boolean => {
      if (lines.length >= MAX_LINES) return false;
      lineSeq += 1;
      setLines((l) => [
        ...l,
        { ...line, quantity: line.quantity ?? 1, id: `p${lineSeq}` },
      ]);
      return true;
    },
    [lines.length]
  );
  const actions = {
    onQuantity: (id: string, quantity: number) =>
      setLines((l) =>
        quantity <= 0
          ? l.filter((x) => x.id !== id)
          : l.map((x) => (x.id === id ? { ...x, quantity } : x))
      ),
    onRemove: (id: string) => setLines((l) => l.filter((x) => x.id !== id)),
  };

  return { lines, setLines, addLine, actions };
}
