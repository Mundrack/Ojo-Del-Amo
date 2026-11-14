"use client";

import { useMemo, useState } from "react";
import type { CartLine } from "@/lib/cart-store";
import { addonItems } from "@/lib/guided-menu-pure";
import {
  dishSoldOut,
  unitsLeft as portionsLeft,
  type MenuPortions,
} from "@/lib/menu-portions-pure";
import type { MenuItem } from "@/lib/types";

/**
 * La pantalla del plato de la carta del panel (6.1 C; platos agotados al
 * elegir, 28-oct): el plato abierto, lo que se ofrece en «Agrégale» y los
 * topes de lo que queda, ya restado lo que va en `lines`. Abrir un plato
 * vuelve a leer las porciones (`refresh`). `limits` son las porciones cuando
 * los topes valen; null = sin tope (una reserva, o la base no respondió).
 * La comparten «Nueva orden» y, desde F-247, «Agregar platos» de la tarjeta;
 * antes vivía dentro de `PanelOrderPanel`. Solo informa: la base decide.
 */
export function usePanelDish(
  items: MenuItem[],
  lines: CartLine[],
  limits: MenuPortions | null,
  refresh: () => Promise<void>
) {
  const [dish, setDish] = useState<MenuItem | null>(null);
  const addonOptions = useMemo(() => addonItems(items), [items]);

  return {
    dish,
    addonOptions,
    open(item: MenuItem) {
      setDish(item);
      void refresh();
    },
    close() {
      setDish(null);
    },
    /** Para la carta: el plato ya no da para una unidad más (sin tope, undefined). */
    soldOut: limits ? (item: MenuItem) => dishSoldOut(limits, lines, item) : undefined,
    /** Para el plato abierto: cuántas unidades más alcanzan de una opción. */
    unitsLeft:
      limits && dish
        ? (key: string | null, combo: boolean) =>
            portionsLeft(limits, lines, dish.id, key, combo)
        : undefined,
  };
}
