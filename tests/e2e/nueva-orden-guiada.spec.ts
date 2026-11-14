import { expect, test, type Page } from "@playwright/test";
import {
  HAS_ADMIN,
  loginAdmin,
  NO_ADMIN_REASON,
  NO_SERVICE_REASON,
  deleteTestOrders,
  deleteTestReservation,
  serviceGet,
  serviceRoleToken,
} from "./helpers";
import { expectFits } from "./overflow";
import { undoList } from "./undo";

/**
 * «Nueva orden» del panel con el pedido guiado (6.1, parte C, docs/42): una
 * orden para llevar con la pantalla del plato que se guarda sin cobrar, y una
 * reserva por teléfono con dos cuentas y la mitad pagada con tarjeta, que
 * abre su detalle. Crea datos reales en el Supabase local y los borra al
 * terminar (lote 6, r4: en afterEach, que corre aunque la prueba se pase de
 * tiempo).
 */
const DAY_MS = 86_400_000;
/** Lo que se revisa: la ventana de «Nueva orden» y la pantalla del plato. */
const DIALOG_SCOPE = "[role='dialog'] *";

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

function reservationInput(): string {
  const day = new Intl.DateTimeFormat("en-CA", {
    timeZone: "America/Guayaquil",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(new Date(Date.now() + 3 * DAY_MS));
  return `${day}T13:00`;
}

/** Abre «Nueva orden» desde Órdenes. */
async function openNewOrder(page: Page) {
  await page.goto("/admin/ordenes");
  await page.getByRole("button", { name: "Nueva orden" }).first().click();
  const dialog = page.getByRole("dialog", { name: "Nueva orden" });
  await expect(dialog).toBeVisible();
  return dialog;
}

/** Busca un plato, lo abre y lo agrega desde la pantalla del plato. */
async function addFromSearch(page: Page, dish: string) {
  await page.getByTestId("panel-order-search").fill(dish);
  await page
    .getByTestId("panel-order-found")
    .getByTestId("guided-dish-card")
    .filter({ hasText: dish })
    .first()
    .click();
  await expect(page.getByTestId("guided-dish")).toBeVisible();
  await page.getByTestId("guided-add").click();
  await expect(page.getByTestId("guided-dish")).toBeHidden();
}

test("Nueva orden: para llevar con la pantalla del plato, guardada sin cobrar", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  test.skip(!serviceRoleToken(), NO_SERVICE_REASON);
  const name = `Prueba Panel guiada ${Date.now()}`;
  undo.push((r) => deleteTestOrders(r, `customer_name=eq.${encodeURIComponent(name)}`));
  await loginAdmin(page);
  const dialog = await openNewOrder(page);
  await dialog.getByTestId("guided-type-para_llevar").click();
  await dialog.getByTestId("panel-order-name").fill(name);
  await dialog.getByTestId("panel-order-next").click(); // datos → carta
  await addFromSearch(page, "Rack de Cordero");
  await expect(dialog.getByTestId("panel-order-next")).toContainText("Ver el pedido (1)");
  await dialog.getByTestId("panel-order-next").click(); // carta → pedido
  await expect(dialog.getByTestId("guided-review")).toContainText("Rack de Cordero");
  await dialog.getByTestId("panel-order-next").click(); // pedido → cobro
  await dialog.getByTestId("panel-order-method-efectivo").click();
  await dialog.getByRole("button", { name: "Guardar sin cobrar (a la cocina)" }).click();
  await expect(page.getByText("Orden creada, preparando…")).toBeVisible({
    timeout: 20_000,
  });
  await expect(page.getByText(name).first()).toBeVisible({ timeout: 20_000 });
  // Lo que guardó la base: para llevar, en la cocina (F-246) y sin cobrar.
  const [order] = await serviceGet(
    request,
    `orders?customer_name=eq.${encodeURIComponent(name)}&select=order_type,status,payment_status,payment_method`
  );
  expect(order).toEqual({
    order_type: "para_llevar",
    status: "preparando",
    payment_status: "pendiente",
    payment_method: "efectivo",
  });
});

test("Nueva orden: reserva por teléfono con dos cuentas y la mitad pagada", async ({
  page,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  const holder = `Prueba Panel reserva ${Date.now()}`;
  let orderId: string | null = null;
  undo.push(async (r) => {
    if (orderId) await deleteTestReservation(r, orderId);
  });
  await loginAdmin(page);
  const dialog = await openNewOrder(page);
  await dialog.getByTestId("guided-type-reserva").click();
  await dialog.getByTestId("panel-order-name").fill(holder);
  await dialog.getByTestId("panel-order-phone").fill("0991234567");
  await dialog.getByTestId("guided-reservation-at").fill(reservationInput());
  await dialog.getByRole("button", { name: "6", exact: true }).click();
  await expectFits(page, "los datos de la reserva", DIALOG_SCOPE);
  await dialog.getByTestId("panel-order-next").click(); // datos → cuentas

  await dialog.getByTestId("guided-accounts-split").click();
  await dialog.getByTestId("guided-account-name").nth(1).fill("Luis");
  await dialog.getByTestId("panel-order-next").click(); // cuentas → carta
  await addFromSearch(page, "Rack de Cordero"); // para el titular
  await dialog
    .getByTestId("guided-ordering-for")
    .getByRole("button", { name: "Luis" })
    .click();
  await addFromSearch(page, "Limonada");
  await expectFits(page, "la carta con «Pidiendo para»", DIALOG_SCOPE);
  await dialog.getByTestId("panel-order-next").click(); // carta → pedido
  await expect(dialog.getByTestId("guided-review-account")).toHaveCount(2);
  await dialog.getByTestId("panel-order-next").click(); // pedido → cobro

  await dialog.getByTestId("panel-order-advance-mitad").click();
  await expect(dialog.getByTestId("panel-order-advance-mitad")).toContainText(/9[.,]25/);
  await dialog.getByTestId("panel-order-paid-yes").click();
  await dialog.getByTestId("panel-order-method-tarjeta").click();
  await expectFits(page, "el cobro de la reserva", DIALOG_SCOPE);
  await dialog.getByRole("button", { name: "Guardar la reserva" }).click();

  // Se abre su detalle: dos cuentas y la mitad ya pagada con tarjeta.
  await expect(page.getByTestId("reservation-detail")).toContainText(
    `Reserva de ${holder}`,
    { timeout: 20_000 }
  );
  const href = await page
    .getByRole("link", { name: /Abrir la cuenta/ })
    .first()
    .getAttribute("href");
  orderId = href?.match(/pedido=([0-9a-f-]{36})/)?.[1] ?? null;
  await expect(page.getByTestId("reservation-account")).toHaveCount(2);
  await expect(page.getByTestId("reservation-payment")).toContainText("Verificado");
  await expect(page.getByTestId("reservation-payment")).toContainText("Tarjeta");
  await expect(
    page.getByTestId("reservation-account").first().getByTestId("reservation-account-due")
  ).toHaveText(/8[.,]25/);
});
