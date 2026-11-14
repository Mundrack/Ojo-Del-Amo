import { expect, type Locator, type Page } from "@playwright/test";

/*
 * F-487 (5-nov): el menú «Más» de la tarjeta del pedido. La tarjeta lo
 * recortaba (`overflow-hidden`) y, con los platos agregados, «Cancelar pedido»
 * quedaba tapado. Playwright no lo veía solo: antes de hacer clic desplaza
 * por dentro la caja que recorta (una con `overflow: hidden` también se
 * desplaza por código), cosa que la persona no puede hacer. Por eso aquí se
 * mira sin tocar nada, con `elementFromPoint`, como lo vería el ojo.
 */

/** El nombre accesible del menú (messages/es.json, admin.orders.more.label). */
export const MORE_MENU_NAME = "Más acciones del pedido";

/**
 * Abre «Más» de la tarjeta `view` y devuelve el menú. Con `stay`, sin el
 * desplazamiento previo de Playwright: el botón queda donde la prueba lo
 * puso (al pie de la pantalla); si no, el clic lo podría llevar al centro.
 */
export async function openMoreMenu(
  page: Page,
  view: Locator,
  { stay = false }: { stay?: boolean } = {}
): Promise<Locator> {
  const button = view.getByTestId("order-more").getByRole("button").first();
  if (stay) await button.dispatchEvent("click");
  else await button.click();
  const menu = page.getByRole("menu", { name: MORE_MENU_NAME });
  await expect(menu).toBeVisible();
  return menu;
}

/**
 * Cada opción del menú se ve entera en la pantalla y es lo que hay en su
 * centro: nada la recorta ni la tapa. Falla con las que no.
 */
export async function expectMoreMenuInView(menu: Locator) {
  const hidden = await menu.evaluate((el) => {
    const out: string[] = [];
    const width = document.documentElement.clientWidth;
    for (const item of el.querySelectorAll('[role="menuitem"]')) {
      const r = item.getBoundingClientRect();
      const inView =
        r.top >= 0 && r.bottom <= window.innerHeight && r.left >= 0 && r.right <= width;
      const hit = document.elementFromPoint(r.left + r.width / 2, r.top + r.height / 2);
      if (!inView || !hit || !item.contains(hit))
        out.push(item.textContent?.trim() ?? "");
    }
    return out;
  });
  expect(hidden, "opciones de «Más» recortadas, tapadas o fuera de la pantalla").toEqual(
    []
  );
}
