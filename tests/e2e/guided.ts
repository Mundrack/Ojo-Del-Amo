import { expect, type Page } from "@playwright/test";
import type { OrderType } from "@/lib/types";
import { acceptNotice } from "./helpers";

/**
 * Los pasos del pedido guiado (6.1, docs/42) que repiten las e2e: una
 * decisión por pantalla y el botón de seguir siempre abajo
 * (`guided-next`). El pedido lo crea `create_order`, como siempre.
 */
export const ORDER_URL = /\/pedido\/[0-9a-f-]{36}\?nuevo=1$/;

/** Abre /pedido (con `query`, p. ej. `?tipo=domicilio`), cierra el aviso y elige el tipo. */
export async function startOrder(page: Page, type: OrderType, query = "") {
  await page.goto(`/pedido${query}`);
  await acceptNotice(page);
  if (!query.includes("tipo=")) await page.getByTestId(`guided-type-${type}`).click();
}

/** El botón de seguir de cada paso. */
export async function nextStep(page: Page) {
  await page.getByTestId("guided-next").click();
}

/** La mesa y a la carta. */
export async function pickTable(page: Page, table: number) {
  await page.getByTestId(`guided-table-${table}`).click();
  await nextStep(page);
}

/** Nombre y teléfono de quien pide (en el paso donde se piden). */
export async function fillContact(page: Page, name: string, phone: string) {
  await page.getByTestId("guided-name").fill(name);
  await page.getByTestId("guided-phone").fill(phone);
}

/**
 * Abre un plato de la carta: primero su categoría si se da (la carta muestra
 * una por vez; sin categoría, la primera) y después su tarjeta.
 */
export async function openDish(page: Page, name: string, category?: string) {
  if (category) {
    await page.locator(`[data-testid="guided-category-${category}"]:visible`).click();
  }
  await page.getByTestId("guided-dish-card").filter({ hasText: name }).first().click();
  await expect(page.getByTestId("guided-dish")).toBeVisible();
}

/** «Agregar al pedido» en la pantalla del plato. */
export async function addDish(page: Page) {
  await page.getByTestId("guided-add").click();
  await expect(page.getByTestId("guided-dish")).toBeHidden();
}

/** Desde la carta: el repaso, la forma de pago (por su nombre) y el comprobante. */
export async function payWith(page: Page, method: string | RegExp) {
  await nextStep(page); // carta → tu pedido
  await nextStep(page); // tu pedido → pago
  await page.getByRole("button", { name: method }).first().click();
  await nextStep(page); // pago → comprobante
}

/** Consumidor final y a confirmar. */
export async function finalConsumer(page: Page) {
  await page.getByTestId("guided-billing-cf").click();
  await nextStep(page);
}

/** El paso de confirmar ya bajó (los pasos se cargan al llegar a ellos). */
export async function atConfirm(page: Page) {
  await expect(page.getByTestId("guided-confirm")).toBeVisible();
}

/** Acepta la política si la pide y confirma; espera el seguimiento. */
export async function confirmOrder(page: Page) {
  await atConfirm(page);
  const consent = page.getByTestId("consent-checkbox");
  if (await consent.isVisible().catch(() => false)) await consent.check();
  await nextStep(page);
  await expect(page).toHaveURL(ORDER_URL, { timeout: 20_000 });
}
