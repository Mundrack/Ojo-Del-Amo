import { expect, test, type Page } from "@playwright/test";
import {
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  createTestDishes,
  deleteTestDishes,
  deleteTestOrders,
  deleteTestRows,
  HAS_ADMIN,
  insertTestRow,
  loginAdmin,
  NO_ADMIN_REASON,
  NO_SERVICE_REASON,
  ownerRpc,
  serviceGet,
  serviceRoleToken,
} from "./helpers";
import { undoList } from "./undo";

/**
 * Lote 6 (r4): el stock de punta a punta. Las demás e2e que cobran o cancelan
 * usan platos sin receta a propósito (F-105); aquí un plato de prueba lleva
 * una receta de prueba (2 unidades de un insumo de prueba con 10), la orden
 * descuenta 2 y su venta queda en los movimientos con el pedido, y cancelarla
 * desde la tarjeta, con motivo y contraseña, los devuelve. Las reglas las
 * prueban scripts/sql/verificar-inventario.sql y verificar-reserva-stock.sql;
 * aquí, que el recorrido del panel las cumple. Todo lo de prueba se borra en
 * afterEach (undo.ts).
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
/** El stock inicial del insumo y lo que lleva cada plato. */
const START_STOCK = 10;
const PER_DISH = 2;
const DISH_PRICE = 9;

type Json = Record<string, unknown>;

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

/** «Más» → «Cancelar pedido», el motivo y la contraseña del dueño (cancelar.spec). */
async function cancelFromCard(page: Page, id: string) {
  await page.goto(`/admin/ordenes?pedido=${id}`);
  const view = page.locator('[data-testid="single-order"]:visible');
  await expect(view).toBeVisible();
  await view.getByTestId("order-more").getByRole("button").first().click();
  await page.getByRole("menuitem", { name: "Cancelar pedido" }).click();
  await expect(page.getByRole("heading", { name: "Cancelar el pedido" })).toBeVisible();
  const form = page.getByTestId("order-adjust-form");
  await form
    .getByRole("combobox", { name: "Motivo" })
    .selectOption({ label: "El cliente lo pidió" });
  await form.getByLabel("Correo de quien autoriza").fill(ADMIN_EMAIL ?? "");
  await form.getByLabel("Contraseña", { exact: true }).fill(ADMIN_PASSWORD ?? "");
  await form.getByTestId("order-adjust-submit").click();
  await expect(form).toBeHidden({ timeout: 20_000 });
  await expect(view.getByTestId("order-cancel-note")).toHaveText(
    "Cancelado: El cliente lo pidió"
  );
}

test("vender un plato con receta descuenta su insumo y cancelar la orden desde la tarjeta lo repone", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  test.skip(!serviceRoleToken(), NO_SERVICE_REASON);
  test.setTimeout(120_000);
  const rpc = await ownerRpc(request);
  const stamp = Date.now();
  const tag = `inventario venta ${stamp}`;
  const itemName = `zz e2e insumo ${stamp}`;
  const orderName = `zz e2e venta ${stamp}`;

  // El insumo nace con su movimiento de apertura (inventory_item_lifecycle).
  await insertTestRow(request, "inventory_items", {
    name: itemName,
    unit: "unidad",
    quantity: START_STOCK,
  });
  undo.push((r) =>
    deleteTestRows(r, "inventory_items", `name=eq.${encodeURIComponent(itemName)}`)
  );
  const [item] = await serviceGet(
    request,
    `inventory_items?name=eq.${encodeURIComponent(itemName)}&select=id`
  );
  const stock = async () =>
    Number(
      (await serviceGet(request, `inventory_items?id=eq.${item.id}&select=quantity`))[0]
        ?.quantity
    );
  expect(await stock()).toBe(START_STOCK);

  const [dish] = await createTestDishes(request, tag, [DISH_PRICE]);
  expect(dish, NO_SERVICE_REASON).toBeTruthy();
  undo.push((r) => deleteTestDishes(r, tag));
  const recipe = (await rpc("set_recipe", {
    p_menu_item_id: dish.id,
    p_target_batch: 0,
    p_rows: [
      {
        inventory_item_id: item.id,
        quantity_needed: PER_DISH,
        variant_key: null,
        combo: false,
      },
    ],
  })) as Json;
  expect(recipe.ok, JSON.stringify(recipe)).toBe(true);

  // La orden (create_order, la misma RPC de «Nueva orden») descuenta la receta.
  undo.push((r) =>
    deleteTestOrders(r, `customer_name=eq.${encodeURIComponent(orderName)}`)
  );
  const created = (await rpc("create_order", {
    p_order: {
      customer_name: orderName,
      order_type: "para_llevar",
      payment_method: "efectivo",
    },
    p_items: [{ menu_item_id: dish.id, quantity: 1 }],
  })) as Json;
  expect(created.ok, JSON.stringify(created)).toBe(true);
  const orderId = created.order_id as string;
  await expect.poll(stock).toBe(START_STOCK - PER_DISH);
  const moves = async () =>
    (
      await serviceGet(
        request,
        `inventory_movements?inventory_item_id=eq.${item.id}&order_id=eq.${orderId}&select=kind,quantity&order=id`
      )
    ).map((m) => ({ kind: m.kind, quantity: Number(m.quantity) }));
  expect(await moves()).toEqual([{ kind: "venta", quantity: -PER_DISH }]);

  // Cancelada desde la tarjeta, el stock vuelve (cancel_order, R35).
  await loginAdmin(page);
  await cancelFromCard(page, orderId);
  await expect.poll(stock).toBe(START_STOCK);
  const after = await moves();
  expect(after[0]).toEqual({ kind: "venta", quantity: -PER_DISH });
  expect(after.slice(1).reduce((s, m) => s + m.quantity, 0)).toBe(PER_DISH);
});
