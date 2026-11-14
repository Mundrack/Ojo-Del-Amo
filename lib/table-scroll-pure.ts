/**
 * Cuándo la caja de una tabla del panel (`components/admin/TableScroll.tsx`,
 * fila 2.1) se desliza de lado. Sin DOM: lo prueban las unitarias.
 */

/** Redondeo del navegador al medir anchos, en px: un px de más no es desborde. */
export const SIDE_SCROLL_ROUNDING_PX = 1;

/**
 * true si la tabla no cabe en su caja (`scrollWidth` mayor que
 * `clientWidth`). Solo entonces la caja es una región con nombre que se
 * enfoca con Tab: si cabe, sería una parada de teclado que no mueve nada.
 */
export function overflowsSideways(scrollWidth: number, clientWidth: number): boolean {
  return scrollWidth - clientWidth > SIDE_SCROLL_ROUNDING_PX;
}
