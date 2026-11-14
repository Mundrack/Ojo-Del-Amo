import { expect, test, type APIRequestContext } from "@playwright/test";
import {
  addDish,
  confirmOrder,
  fillContact,
  finalConsumer,
  openDish,
  payWith,
  pickTable,
  startOrder,
} from "./guided";
import {
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  deleteTestOrders,
  HAS_ADMIN,
  invoicingOff,
  loginAdmin,
  NO_ADMIN_REASON,
  NO_SERVICE_REASON,
  rpcAs,
  serviceGet,
  serviceRoleToken,
  session,
} from "./helpers";
import { undoList } from "./undo";

/**
 * Pruebas del flujo del dinero (H04, docs/21): un pedido de invitado completo
 * desde la web y uno desde el panel. Corren contra el Supabase local (en la
 * CI y en `npm run ci:local`), nunca contra producción. Cada una borra su
 * pedido al terminar (F-105): en la base local que el dueño revisa, el Rack
 * de Cordero tiene receta y el pedido que quedaba se llevaba su stock. Usan
 * un plato de la carta y no uno de prueba porque la carta va en caché un
 * minuto (`lib/menu-loader.ts`) y uno recién creado no saldría.
 *
 * Lote 6 (r4): cada una lee lo que guardó la base (tipo, mesa, estado, cobro,
 * forma de pago y total: el precio de la carta más el servicio que calculó
 * la base) y no solo lo que dice la pantalla. La del panel es una orden de
 * mesa con «Cobrar y guardar», que ninguna e2e recorría. La limpieza va en
 * afterEach (undo.ts), que corre aunque la prueba se pase de tiempo.
 */
const DISH = "Rack de Cordero";
const CENTS = 100;

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

/** Teléfono distinto en cada corrida, para no chocar con los límites por teléfono. */
function testPhone(): string {
  return `09${String(Date.now()).slice(-8)}`;
}

const cents = (n: unknown) => Math.round(Number(n ?? 0) * CENTS);

/** El precio de la carta del plato, en centavos. */
async function dishPriceCents(request: APIRequestContext): Promise<number> {
  const [dish] = await serviceGet(
    request,
    `menu_items?name=eq.${encodeURIComponent(DISH)}&is_active=eq.true&select=price&limit=1`
  );
  expect(dish, `«${DISH}» está en la carta`).toBeTruthy();
  return cents(dish.price);
}

/** Lo que guardó la base de un pedido: lo que la cocina y la caja ven. */
const ORDER_FIELDS =
  "order_type,table_number,status,payment_status,payment_method,subtotal,service_charge,total";

test("pedido de invitado completo: en el restaurante, mesa 3, efectivo y consumidor final", async ({
  page,
  request,
}) => {
  test.skip(!serviceRoleToken(), NO_SERVICE_REASON);
  // El efectivo solo se ofrece para comer en el local: por eso la mesa. Desde
  // 6.1 el pedido es guiado: una decisión por pantalla (docs/42).
  await startOrder(page, "restaurante");
  await pickTable(page, 3);
  await openDish(page, DISH);
  await addDish(page);
  await payWith(page, "Efectivo");
  await finalConsumer(page);
  const phone = testPhone();
  undo.push((r) => deleteTestOrders(r, `customer_phone=eq.${phone}`));
  await fillContact(page, "Prueba e2e invitado", phone);
  await confirmOrder(page);

  // El servidor crea el pedido y la web lleva al seguimiento, que muestra el
  // plato (track_orders_v2) y no solo cambia la URL (hallazgo pruebas-1, docs/26).
  await expect(page.getByText(DISH).first()).toBeVisible({ timeout: 20_000 });
  // El código corto del pedido (últimos 6 del uuid, lib/order-tracking) también
  // sale de track_orders_v2 (hallazgo pruebas-1, docs/26).
  const id = page.url().match(/\/pedido\/([0-9a-f-]{36})/)?.[1] ?? "";
  await expect(page.getByText(`Pedido #${id.slice(-6).toUpperCase()}`)).toBeVisible();

  // Lo que guardó la base: la mesa 3, sin cobrar, en efectivo, con el precio
  // de la carta y el servicio del local.
  const [order] = await serviceGet(request, `orders?id=eq.${id}&select=${ORDER_FIELDS}`);
  expect({
    type: order.order_type,
    table: order.table_number,
    payment: order.payment_status,
    method: order.payment_method,
    subtotal: cents(order.subtotal),
  }).toEqual({
    type: "restaurante",
    table: 3,
    payment: "pendiente",
    method: "efectivo",
    subtotal: await dishPriceCents(request),
  });
  expect(cents(order.total)).toBe(cents(order.subtotal) + cents(order.service_charge));
});

test("pedido desde el panel: una orden de mesa con «Cobrar y guardar» en efectivo", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  test.skip(!serviceRoleToken(), NO_SERVICE_REASON);
  // Sin la factura del cobro (la base sembrada tiene Facturación encendida):
  // aquí se prueba la orden, no el comprobante (eso es cobro.spec).
  const token = await session(request, ADMIN_EMAIL ?? "", ADMIN_PASSWORD ?? "");
  const restoreInvoicing = await invoicingOff(rpcAs(request, token));
  undo.push(() => restoreInvoicing());
  const name = `Prueba e2e mesa ${Date.now()}`;
  undo.push((r) => deleteTestOrders(r, `customer_name=eq.${encodeURIComponent(name)}`));
  await loginAdmin(page);

  await page.goto("/admin/ordenes");
  await page.getByRole("button", { name: "Nueva orden" }).first().click();
  // Desde la fila 2.1 la ventana va sobre el Dialog base: se ubica por su título.
  const modal = page.getByRole("dialog", { name: "Nueva orden" });
  // 6.1 C: por los pasos guiados (tipo, datos, carta, pedido y cobro).
  await modal.getByTestId("guided-type-restaurante").click();
  await modal.getByTestId("panel-order-name").fill(name);
  await modal.getByTestId("guided-table-2").click();
  await modal.getByTestId("panel-order-next").click(); // datos → carta
  await modal.getByPlaceholder("Buscar en el menú...").fill(DISH);
  await modal.getByTestId("guided-dish-card").filter({ hasText: DISH }).first().click();
  await page.getByTestId("guided-add").click();
  await modal.getByTestId("panel-order-next").click(); // carta → pedido
  await modal.getByTestId("panel-order-next").click(); // pedido → cobro
  await modal.getByTestId("panel-order-method-efectivo").click();
  await modal.getByRole("button", { name: "Cobrar y guardar", exact: true }).click();
  // El cuadro «Cobrar»: consumidor final y en efectivo.
  const form = page.getByTestId("charge-form");
  await expect(form.getByRole("radio", { name: "Consumidor final" })).toBeChecked();
  await form.getByTestId("charge-submit").click();
  await expect(page.getByText("Orden pagada creada")).toBeVisible({ timeout: 20_000 });

  // Lo que guardó la base: la mesa 2, en la cocina (F-246), cobrada en
  // efectivo, con el precio de la carta y el servicio del local.
  const [order] = await serviceGet(
    request,
    `orders?customer_name=eq.${encodeURIComponent(name)}&select=${ORDER_FIELDS}`
  );
  expect({
    type: order.order_type,
    table: order.table_number,
    status: order.status,
    payment: order.payment_status,
    method: order.payment_method,
    subtotal: cents(order.subtotal),
  }).toEqual({
    type: "restaurante",
    table: 2,
    status: "preparando",
    payment: "pagada",
    method: "efectivo",
    subtotal: await dishPriceCents(request),
  });
  expect(cents(order.total)).toBe(cents(order.subtotal) + cents(order.service_charge));
});

test("el modal base es accesible: foco dentro, Esc cierra y el foco vuelve", async ({
  page,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  await loginAdmin(page);
  await page.goto("/admin/gastos/restaurante");
  const opener = page.getByRole("button", { name: "Nuevo gasto" });
  await opener.click();
  const dialog = page.getByRole("dialog", { name: "Nuevo gasto" });
  await expect(dialog).toBeVisible();
  await expect(dialog).toHaveAttribute("aria-modal", "true");
  // El foco entra al modal y Tab no lo deja salir.
  for (let i = 0; i < 12; i++) await page.keyboard.press("Tab");
  expect(await dialog.evaluate((el) => el.contains(document.activeElement))).toBe(true);
  await page.keyboard.press("Escape");
  await expect(dialog).toBeHidden();
  await expect(opener).toBeFocused();
});
