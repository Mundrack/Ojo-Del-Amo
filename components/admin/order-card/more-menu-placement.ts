/** Separación entre el botón «Más» y su menú, en px (`mt-2` / `mb-2` de Tailwind). */
export const MORE_MENU_GAP_PX = 8;
/** Lo que el menú deja libre hasta el borde de la pantalla, en px. */
export const MORE_MENU_EDGE_PX = 8;
/** El alto mínimo del menú cuando no cabe entero en ningún lado (unas dos opciones). */
export const MORE_MENU_MIN_PX = 96;

/**
 * Hacia dónde abre el menú, de qué lado del botón se alinea y, si no cabe
 * entero, hasta qué alto (entonces se desplaza por dentro).
 */
export interface MoreMenuPlacement {
  side: "down" | "up";
  align: "start" | "end";
  maxHeight: number | null;
}

/** Lo que mide el navegador al abrir el menú, en px de la pantalla. */
export interface MoreMenuBox {
  /** Del borde de arriba de la pantalla al botón. */
  spaceAbove: number;
  /** Del botón al borde de abajo de la pantalla. */
  spaceBelow: number;
  /** Del borde izquierdo del botón al borde derecho de la pantalla. */
  spaceRight: number;
  menuHeight: number;
  menuWidth: number;
}

/**
 * F-487 (5-nov): hacia dónde abre el menú «Más» de la tarjeta del pedido.
 * Abajo si cabe entero entre el botón y el borde de la pantalla; si no, arriba
 * si ahí cabe; si no cabe en ninguno, del lado con más espacio y con un alto
 * máximo, así la última opción («Cancelar pedido») siempre se alcanza. Si a la
 * derecha del botón no cabe su ancho, se alinea por el borde derecho del botón
 * (la página no se desliza de lado en el celular).
 *
 * @param box lo medido con getBoundingClientRect, en px
 * @returns el lado, la alineación y el alto máximo (null: cabe entero)
 */
export function moreMenuPlacement(box: MoreMenuBox): MoreMenuPlacement {
  const align = box.menuWidth + MORE_MENU_EDGE_PX <= box.spaceRight ? "start" : "end";
  const need = box.menuHeight + MORE_MENU_GAP_PX + MORE_MENU_EDGE_PX;
  if (need <= box.spaceBelow) return { side: "down", align, maxHeight: null };
  if (need <= box.spaceAbove) return { side: "up", align, maxHeight: null };
  const side = box.spaceAbove > box.spaceBelow ? "up" : "down";
  const room =
    (side === "up" ? box.spaceAbove : box.spaceBelow) -
    MORE_MENU_GAP_PX -
    MORE_MENU_EDGE_PX;
  return { side, align, maxHeight: Math.max(room, MORE_MENU_MIN_PX) };
}
