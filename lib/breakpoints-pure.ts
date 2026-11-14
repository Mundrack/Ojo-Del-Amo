/**
 * Cortes de ancho de Tailwind 4 que usan las ventanas propias del celular y
 * la tableta (fila 2.1, docs/07): el menú del celular se esconde desde `md`
 * (`md:hidden`) y el cajón del panel y la hoja del carrito desde `lg`
 * (`lg:hidden`). Sin DOM: lo usa `useOpenWhileShown` y lo prueban las
 * unitarias, que también comparan estos cortes con los de `globals.css`
 * (con su propia `belowQuery`, D107.2).
 */

/** Los cortes de Tailwind 4 (sin cambiar en `@theme`), en rem. */
export const BREAKPOINT_REM = { md: 48, lg: 64 } as const;

/** Un corte de Tailwind: desde él, `md:hidden` o `lg:hidden` esconde la ventana. */
export type Breakpoint = keyof typeof BREAKPOINT_REM;

/**
 * La media query que se cumple justo cuando la clase `md:hidden` o
 * `lg:hidden` esconde la ventana (Tailwind usa `min-width` en rem).
 */
export function hiddenFromQuery(breakpoint: Breakpoint): string {
  return `(min-width: ${BREAKPOINT_REM[breakpoint]}rem)`;
}

/**
 * Una ventana bloquea el fondo solo si está abierta y además se ve: abierta
 * pero escondida por el ancho (el teléfono girado, la ventana agrandada), la
 * página no puede quedar congelada sin un botón para cerrarla.
 */
export function shownWhileOpen(open: boolean, hiddenByWidth: boolean): boolean {
  return open && !hiddenByWidth;
}

/**
 * Hay que cerrar la ventana: sigue abierta y el ancho ya la escondió. Al
 * volver a angostar la pantalla no reaparece sola.
 */
export function mustCloseOnResize(open: boolean, hiddenByWidth: boolean): boolean {
  return open && hiddenByWidth;
}
