import { expect, type Page } from "@playwright/test";

/*
 * Ningún texto se sale de su caja ni la página se desliza de lado (pedido del
 * dueño del 21-oct). Lo usan el pedido guiado y las pantallas de reservas del
 * panel en sus 4 anchos.
 */

/**
 * Los elementos con texto que se salen de su caja o de la pantalla. No cuenta
 * lo que vive en una fila que se desliza de lado a propósito (las categorías
 * en el teléfono) ni lo que corta con «…».
 */
async function overflows(page: Page, scope: string): Promise<string[]> {
  return page.evaluate((selector) => {
    const out: string[] = [];
    const root = document.documentElement;
    if (root.scrollWidth > root.clientWidth + 1)
      out.push(`página: ${root.scrollWidth} > ${root.clientWidth}`);
    const scrolls = (el: Element) =>
      ["auto", "scroll"].includes(getComputedStyle(el).overflowX);
    for (const el of document.querySelectorAll(selector)) {
      const style = getComputedStyle(el);
      if (style.display === "none" || style.visibility === "hidden") continue;
      if (scrolls(el) || style.textOverflow === "ellipsis") continue;
      const hasText = [...el.childNodes].some(
        (n) => n.nodeType === Node.TEXT_NODE && n.textContent?.trim()
      );
      if (!hasText) continue;
      let inScroller = false;
      for (let a = el.parentElement; a; a = a.parentElement)
        if (scrolls(a)) {
          inScroller = true;
          break;
        }
      if (inScroller) continue;
      const label = `${el.tagName.toLowerCase()} «${el.textContent?.trim().slice(0, 40)}»`;
      if (el.scrollWidth > el.clientWidth + 1 && style.overflowX !== "visible")
        out.push(label);
      const r = el.getBoundingClientRect();
      if (r.width > 0 && (r.right > window.innerWidth + 1 || r.left < -1))
        out.push(`${label} fuera de la pantalla`);
    }
    return [...new Set(out)];
  }, scope);
}

/** Dónde se busca: la web (cabecera, contenido y ventanas) y, en el panel, lo que se pida. */
const PUBLIC_SCOPE = "header *, main *, [role='dialog'] *";

/**
 * Falla con la lista de lo que se sale en este paso. `scope` (CSS) elige
 * dónde mirar: el panel no tiene `<main>` y pasa sus propias zonas.
 */
export async function expectFits(page: Page, step: string, scope = PUBLIC_SCOPE) {
  expect(await overflows(page, scope), `${step}: textos que se salen`).toEqual([]);
}
