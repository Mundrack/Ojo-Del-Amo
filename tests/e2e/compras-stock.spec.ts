import { expect, test } from "@playwright/test";
import {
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
 * Lote 6 (r4): una compra al stock desde Gastos → Stock («Nueva compra»),
 * que ninguna e2e registraba (compras.spec prueba la del hogar). Un insumo de
 * prueba en 0 kg recibe 3 kg a 2,50: el stock sube a 3, la compra queda en
 * Inventario → Movimientos y suma 7,50 a lo comprado del día (daily_points,
 * lo que lee el modal del día de Finanzas). Anulada con su motivo, el stock
 * vuelve a 0 y deja de sumar. Las reglas las prueba
 * scripts/sql/verificar-gastos-y-compras.sql; aquí, el recorrido del panel.
 * Lo de prueba se borra en afterEach (undo.ts).
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const QUANTITY = 3;
const UNIT_PRICE = 2.5;
const CENTS = 100;

type Json = Record<string, unknown>;

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

const cents = (n: unknown) => Math.round(Number(n ?? 0) * CENTS);

/** El día de hoy en Quito (YYYY-MM-DD), como lo cuenta Finanzas. */
function quitoToday(): string {
  return new Intl.DateTimeFormat("en-CA", { timeZone: "America/Guayaquil" }).format(
    new Date()
  );
}

test("una compra al stock sube el insumo, queda en Movimientos y en lo comprado del día; anulada, vuelve todo", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  test.skip(!serviceRoleToken(), NO_SERVICE_REASON);
  test.setTimeout(120_000);
  const rpc = await ownerRpc(request);
  const item = `zz e2e compra stock ${Date.now()}`;
  await insertTestRow(request, "inventory_items", {
    name: item,
    unit: "kg",
    quantity: 0,
  });
  undo.push((r) =>
    deleteTestRows(r, "inventory_items", `name=eq.${encodeURIComponent(item)}`)
  );
  undo.push((r) =>
    deleteTestRows(r, "purchases", `item_name=eq.${encodeURIComponent(item)}`)
  );
  const [inv] = await serviceGet(
    request,
    `inventory_items?name=eq.${encodeURIComponent(item)}&select=id`
  );
  const stock = async () =>
    Number(
      (await serviceGet(request, `inventory_items?id=eq.${inv.id}&select=quantity`))[0]
        ?.quantity
    );
  const today = quitoToday();
  const purchasedToday = async () => {
    const rows = (await rpc("daily_points", { p_from: today, p_to: today })) as Json[];
    return cents(rows[0]?.purchases);
  };
  const before = await purchasedToday();

  // «Nueva compra» en Gastos → Stock: el insumo del inventario, 3 kg a 2,50.
  await loginAdmin(page);
  await page.goto("/admin/gastos/stock");
  await page.getByRole("button", { name: "Nueva compra" }).first().click();
  const dialog = page.getByRole("dialog", { name: "Nueva compra" });
  await expect(dialog.getByTestId("purchase-household")).not.toBeChecked();
  await dialog
    .getByLabel("Producto (elige del inventario o escribe uno nuevo)")
    .fill(item);
  await dialog.getByRole("button").filter({ hasText: item }).first().click();
  await expect(dialog.getByTestId("purchase-unit")).toHaveValue("kg");
  await dialog.getByLabel("Cantidad").fill(String(QUANTITY));
  await dialog.getByLabel("Precio unitario").fill(String(UNIT_PRICE));
  await expect(dialog.getByLabel("Sumar automáticamente al inventario")).toBeChecked();
  await dialog.getByRole("button", { name: "Guardar compra" }).click();
  await expect(page.getByText("Compra registrada")).toBeVisible();

  // La base: el stock subió, la compra quedó aplicada y suma en el día.
  await expect.poll(stock).toBe(QUANTITY);
  const [purchase] = await serviceGet(
    request,
    `purchases?item_name=eq.${encodeURIComponent(item)}&select=id,scope,total,stock_applied,inventory_item_id`
  );
  expect({
    scope: purchase.scope,
    total: cents(purchase.total),
    applied: purchase.stock_applied,
    item: purchase.inventory_item_id,
  }).toEqual({
    scope: "restaurante",
    total: cents(QUANTITY * UNIT_PRICE),
    applied: true,
    item: inv.id,
  });
  expect(await purchasedToday()).toBe(before + cents(QUANTITY * UNIT_PRICE));

  // Inventario → Movimientos del insumo: la compra, con su cantidad.
  await page.goto(`/admin/inventario/movimientos?insumo=${inv.id}`);
  const moves = page.getByTestId("movements").filter({ visible: true });
  await expect(moves.locator('tr[data-kind="compra"]')).toHaveCount(1);
  await expect(moves.locator('tr[data-kind="compra"]')).toContainText(item);

  // Anulada con su motivo (R6b-2): el stock vuelve y deja de sumar en el día.
  await page.goto("/admin/gastos/stock");
  await page.getByRole("button", { name: `Anular la compra de «${item}»` }).click();
  const voidDialog = page.getByRole("dialog", { name: `Anular la compra de «${item}»` });
  await voidDialog
    .getByTestId("void-reason")
    .fill("Prueba e2e: la compra era de otro día");
  await voidDialog.getByTestId("void-confirm").click();
  await expect(page.getByText("Compra anulada y stock devuelto.")).toBeVisible();
  await expect.poll(stock).toBe(0);
  expect(await purchasedToday()).toBe(before);
});
