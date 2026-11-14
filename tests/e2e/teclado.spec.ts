import { expect, test, type Locator, type Page } from "@playwright/test";
import { openDish, pickTable, startOrder } from "./guided";
import { settle } from "./helpers";

/**
 * Con el teclado (B6.8; i18n-a11y-perf-12 y -15 de docs/26): el menú del
 * celular y la hoja del plato son ventanas (el foco entra, Tab no sale, Esc
 * cierra y el foco vuelve a lo que la abrió); un campo que falta en el
 * pedido guiado queda marcado, dice por qué y recibe el foco; y el buscador
 * de la carta tiene nombre. No crea datos. Lote 6 (r4): antes de tocar se
 * espera a que React tome la página (`settle`), no a que la red quede quieta.
 */
const TABS = 25;

/** Tab muchas veces: el foco nunca sale de `box`. */
async function tabStaysInside(page: Page, box: Locator) {
  for (let i = 0; i < TABS; i++) {
    await page.keyboard.press(i % 5 === 4 ? "Shift+Tab" : "Tab");
    expect(await box.evaluate((el) => el.contains(document.activeElement))).toBe(true);
  }
}

test.describe("con el teclado (B6.8)", () => {
  test.use({ viewport: { width: 390, height: 844 } });

  test("el menú del celular es una ventana: Tab no sale, Esc lo cierra y el foco vuelve al botón", async ({
    page,
  }) => {
    await page.goto("/");
    await settle(page);
    const toggle = page.getByRole("button", { name: "Abrir menú" });
    await expect(toggle).toHaveAttribute("aria-expanded", "false");
    await toggle.click();
    const menu = page.getByRole("dialog", { name: "Menú" });
    await expect(menu).toBeVisible();
    await tabStaysInside(page, menu);
    await page.keyboard.press("Escape");
    await expect(menu).toBeHidden();
    await expect(toggle).toBeFocused();
    await expect(toggle).toHaveAttribute("aria-expanded", "false");
  });

  test("la hoja del plato: Tab no sale y Esc la cierra", async ({ page }) => {
    await startOrder(page, "restaurante");
    await pickTable(page, 3);
    await openDish(page, "Rack de Cordero");
    const sheet = page.getByTestId("guided-dish");
    await expect(sheet).toBeVisible();
    await tabStaysInside(page, sheet);
    await page.keyboard.press("Escape");
    await expect(sheet).toBeHidden();
  });

  test("un campo que falta se marca, dice por qué y recibe el foco", async ({ page }) => {
    await page.goto("/pedido?tipo=para_llevar");
    await settle(page);
    const name = page.getByTestId("guided-name");
    await expect(name).toBeVisible();
    await page.getByTestId("guided-next").click();
    await expect(name).toHaveAttribute("aria-invalid", "true");
    await expect(name).toBeFocused();
    const error = page.getByTestId("guided-field-error");
    await expect(error).toBeVisible();
    expect(await name.getAttribute("aria-describedby")).toContain(
      (await error.getAttribute("id")) ?? "sin-id"
    );
    // Al escribir, el aviso se va.
    await name.fill("Ana");
    await expect(error).toBeHidden();
    await expect(name).not.toHaveAttribute("aria-invalid", "true");
  });

  test("el buscador de la carta tiene nombre", async ({ page }) => {
    await page.goto("/menu");
    await expect(page.getByRole("searchbox", { name: /Busca/ })).toBeVisible();
  });
});
