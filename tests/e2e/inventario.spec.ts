import { expect, test, type Page } from "@playwright/test";
import {
  acceptConfirms,
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  HAS_ADMIN,
  loginAdmin,
  NO_ADMIN_REASON,
  NO_SERVICE_REASON,
  createTestDishes,
  deleteTestDishes,
  deleteTestRows,
  insertTestRow,
  ownerRpc,
  serviceGet,
  serviceRoleToken,
} from "./helpers";
import { undoList } from "./undo";

/**
 * Inventario (H31b): el admin crea un insumo, corrige su cantidad, le pone
 * una alerta manual, lo usa en la receta de un plato con un objetivo y ve el
 * stock necesario; al final lo elimina. La receta y el objetivo del plato se
 * restauran como estaban. Solo en la CI (Supabase local).
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
const TARGET = 3;
const PER_UNIT = 2;

/** La tarjeta del insumo: el bloque más interno con su nombre, «Eliminar» y la alerta manual. */
function inventoryCard(page: Page, name: string) {
  return page
    .locator("div")
    .filter({ has: page.getByText(name, { exact: true }) })
    .filter({ has: page.getByRole("button", { name: "Archivar", exact: true }) })
    .filter({ has: page.getByText("Alerta manual desde:") })
    .last();
}

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

test("el admin gestiona un insumo, su alerta y la receta de un plato", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  test.setTimeout(120_000);
  const login = await request.post(`${URL}/auth/v1/token?grant_type=password`, {
    headers: { apikey: KEY, "Content-Type": "application/json" },
    data: { email: ADMIN_EMAIL, password: ADMIN_PASSWORD },
  });
  const token = (await login.json()).access_token as string;
  const headers = {
    apikey: KEY,
    Authorization: `Bearer ${token}`,
    "Content-Type": "application/json",
  };
  const dish = (
    await (
      await request.get(
        `${URL}/rest/v1/menu_items?is_active=eq.true&select=id,name,target_batch&order=sort_order&limit=1`,
        { headers }
      )
    ).json()
  )[0] as { id: string; name: string; target_batch: number | null };
  const originalRecipe = (await (
    await request.get(
      `${URL}/rest/v1/recipes?menu_item_id=eq.${dish.id}&select=inventory_item_id,quantity_needed,variant_key,is_combo`,
      { headers }
    )
  ).json()) as {
    inventory_item_id: string;
    quantity_needed: number;
    variant_key: string | null;
    is_combo: boolean;
  }[];
  const restoreRecipe = () =>
    request.post(`${URL}/rest/v1/rpc/set_recipe`, {
      headers,
      data: {
        p_menu_item_id: dish.id,
        p_target_batch: dish.target_batch ?? 0,
        // F-133: cada fila vuelve con su variante y su combo.
        p_rows: originalRecipe.map(({ is_combo, ...r }) => ({ ...r, combo: is_combo })),
      },
    });
  const name = `e2e-inv ${Date.now()}`;

  undo.push(async () => {
    await restoreRecipe();
    await deleteTestRows(
      request,
      "inventory_items",
      `name=eq.${encodeURIComponent(name)}`
    );
  });

  await loginAdmin(page);
  await page.goto("/admin/inventario");

  // 1. Alta del insumo.
  // D110: el botón pasó de «Nuevo item» a «Nuevo insumo».
  await page.getByRole("button", { name: /Nuevo insumo/ }).click();
  await page.getByPlaceholder("Ej: Salsa de la casa").fill(name);
  const quantityField = page.getByRole("dialog").locator('input[type="number"]').first();
  await quantityField.fill("5");
  await page.getByRole("button", { name: "Agregar", exact: true }).click();
  await expect(page.getByText("Item agregado al inventario")).toBeVisible();
  const card = inventoryCard(page, name);
  await expect(card).toBeVisible();

  // 2. Cantidad a 0: «sin stock». Cambia por D90 (F-326, docs/09): bajar la
  // cantidad con un ajuste lleva su motivo, como la merma.
  await card
    .getByRole("button")
    .filter({ hasText: /^\s*5\s*kg/ })
    .click();
  await card.locator('input[type="number"]').fill("0");
  await card.getByRole("textbox", { name: "Motivo" }).fill("Conteo de la prueba");
  await card.getByRole("button", { name: "Guardar", exact: true }).click();
  await expect(page.getByText("Cantidad actualizada")).toBeVisible();
  await expect(card).toContainText(/sin stock/i);

  // 3. Cantidad 2 y alerta manual desde 10: crítico (2/10 < 30 %).
  await card
    .getByRole("button")
    .filter({ hasText: /^\s*0\s*kg/ })
    .click();
  await card.locator('input[type="number"]').fill("2");
  await card.getByRole("button", { name: "Guardar", exact: true }).click();
  await expect(card).not.toContainText(/sin stock/i);
  await card.getByRole("button").filter({ hasText: "sin configurar" }).click();
  await card.locator('input[type="number"]').fill("10");
  await card.getByRole("button", { name: "Guardar mínimo" }).click();
  await expect(page.getByText("Alerta guardada")).toBeVisible();
  await expect(card).toContainText(/crítico/i);

  // 4. Receta y objetivo del plato: el insumo aparece en «stock necesario».
  await page.getByRole("button", { name: /Objetivos y recetas/ }).click();
  await page.getByPlaceholder("Buscar plato...").fill(dish.name);
  const dishRow = page
    .locator("div")
    .filter({ has: page.getByText(dish.name, { exact: true }) })
    .filter({ has: page.getByRole("button", { name: "Receta" }) })
    .last();
  await dishRow.getByRole("button", { name: "Receta" }).click();
  // Solo un plato tiene la receta abierta; el insumo va a la receta del
  // plato (F-133: si tiene variantes o combo, cada uno tiene la suya).
  const base = page.getByTestId("recipe-base");
  await base.getByRole("button", { name: /Agregar ingrediente/ }).click();
  await base
    .locator("select")
    .last()
    .selectOption({ label: `${name} (kg)` });
  await base.getByPlaceholder("cant.").last().fill(String(PER_UNIT));
  await dishRow.locator('input[type="number"]').first().fill(String(TARGET));
  await dishRow.getByRole("button", { name: "Guardar", exact: true }).click();
  await expect(page.getByText("Guardado", { exact: true })).toBeVisible();
  // D109: la cantidad con la coma decimal del español (antes «6.00 kg»).
  await expect(page.getByRole("row").filter({ hasText: name })).toContainText(
    `${TARGET * PER_UNIT},00 kg`
  );
  await page.mouse.click(5, 5);

  // 5. Receta como estaba y baja del insumo desde la pantalla.
  expect((await restoreRecipe()).ok()).toBe(true);
  await page.reload();
  await acceptConfirms(page);
  // R6b: el insumo no se borra (su historial se guarda); se archiva. Cambia
  // por D90 (F-327, docs/09): se archiva en 0, así que antes la cantidad
  // baja a 0 con su motivo (F-326).
  const lastCard = inventoryCard(page, name);
  await lastCard
    .getByRole("button")
    .filter({ hasText: /^\s*2\s*kg/ })
    .click();
  await lastCard.locator('input[type="number"]').fill("0");
  await lastCard.getByRole("textbox", { name: "Motivo" }).fill("Se usó en la prueba");
  await lastCard.getByRole("button", { name: "Guardar", exact: true }).click();
  await expect(page.getByText("Cantidad actualizada")).toBeVisible();
  await lastCard.getByRole("button", { name: "Archivar" }).click();
  await expect(page.getByText("Insumo archivado", { exact: true })).toBeVisible();
  await expect(page.getByTestId("inventory-archived")).toContainText(name);
});

/**
 * D48 (F-307, pedido 5a): «Producción posible» es una pestaña de Inventario
 * (la cifra la prueba `verificar-produccion-posible.sql`). Se abre desde la
 * barra y muestra la nota de cómo leerla y la tabla. Lote 6 (r4): en una base
 * nueva ningún plato tiene receta y solo salía el aviso (la tabla nunca se
 * probaba); la prueba siembra un plato de prueba con una receta de prueba (2
 * de un insumo con 10, solo para él) y su fila dice 5 «si solo».
 */
const POSSIBLE_STOCK = 10;
const POSSIBLE_PER_DISH = 2;

test("la pestaña «Producción posible» abre con su nota y la tabla", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  test.skip(!serviceRoleToken(), NO_SERVICE_REASON);
  const stamp = Date.now();
  const tag = `produccion ${stamp}`;
  const itemName = `zz e2e insumo produccion ${stamp}`;
  await insertTestRow(request, "inventory_items", {
    name: itemName,
    unit: "unidad",
    quantity: POSSIBLE_STOCK,
  });
  undo.push((r) =>
    deleteTestRows(r, "inventory_items", `name=eq.${encodeURIComponent(itemName)}`)
  );
  const [item] = await serviceGet(
    request,
    `inventory_items?name=eq.${encodeURIComponent(itemName)}&select=id`
  );
  const [dish] = await createTestDishes(request, tag, [9]);
  expect(dish, NO_SERVICE_REASON).toBeTruthy();
  undo.push((r) => deleteTestDishes(r, tag));
  const recipe = (await (
    await ownerRpc(request)
  )("set_recipe", {
    p_menu_item_id: dish.id,
    p_target_batch: 0,
    p_rows: [
      {
        inventory_item_id: item.id,
        quantity_needed: POSSIBLE_PER_DISH,
        variant_key: null,
        combo: false,
      },
    ],
  })) as { ok?: boolean };
  expect(recipe.ok, JSON.stringify(recipe)).toBe(true);

  await loginAdmin(page);
  await page.goto("/admin/inventario");
  await page
    .getByTestId("inventory-tabs")
    .getByRole("link", { name: "Producción posible" })
    .click();
  await expect(page).toHaveURL(/\/admin\/inventario\/produccion$/);
  await expect(
    page.getByRole("heading", { level: 1, name: "Producción posible" })
  ).toBeVisible();
  await expect(page.getByTestId("production-possible")).toBeVisible();
  await expect(page.getByTestId("production-note")).toContainText("no se suma");
  // La fila del plato de prueba: 10 / 2 = 5 platos «si solo».
  const row = page
    .getByTestId("production-table")
    .locator("tbody tr")
    .filter({ hasText: dish.name });
  await expect(row.locator("td").nth(1)).toHaveText(
    String(POSSIBLE_STOCK / POSSIBLE_PER_DISH)
  );
});
