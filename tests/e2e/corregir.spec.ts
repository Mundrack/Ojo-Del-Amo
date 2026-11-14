import {
  expect,
  test,
  type APIRequestContext,
  type Locator,
  type Page,
} from "@playwright/test";
import {
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  HAS_ADMIN,
  loginAdmin,
  NO_ADMIN_REASON,
  NO_SERVICE_REASON,
  createTestDishes,
  deleteTestDishes,
  deleteTestOrders,
} from "./helpers";
import { undoList } from "./undo";

/**
 * Corregir un plato y dar una cortesía (fila 3.5 d y e, P5; R35 del dueño).
 * Un pedido entregado: «Más» → «Corregir un plato» rehace uno con el motivo
 * de la lista y la contraseña de quien autoriza; el pedido vuelve a la
 * cocina con «Rehacer: 1». «Dar cortesía» agrega un plato a $0 con la
 * etiqueta «Cortesía». Al salir el pedido, el rehacer se cierra. La merma,
 * el stock, la factura y Finanzas los prueba scripts/sql/verificar-ajustes.sql.
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";

type Json = Record<string, unknown>;

async function ownerApi(request: APIRequestContext) {
  const login = await request.post(`${URL}/auth/v1/token?grant_type=password`, {
    headers: { apikey: KEY, "Content-Type": "application/json" },
    data: { email: ADMIN_EMAIL, password: ADMIN_PASSWORD },
  });
  const headers = {
    apikey: KEY,
    Authorization: `Bearer ${(await login.json()).access_token as string}`,
    "Content-Type": "application/json",
  };
  return {
    rpc: async (fn: string, data: object) =>
      (
        await request.post(`${URL}/rest/v1/rpc/${fn}`, { headers, data })
      ).json() as Promise<Json>,
    get: async (path: string) =>
      (await request.get(`${URL}/rest/v1/${path}`, { headers })).json(),
    patch: (path: string, data: object) =>
      request.patch(`${URL}/rest/v1/${path}`, { headers, data }),
  };
}

/** El plato que se corrige y el de la cortesía: de prueba, sin receta ni opciones (F-105). */
const DISH_PRICES = [8, 6];

async function moreAction(page: Page, view: Locator, name: string) {
  await view.getByTestId("order-more").getByRole("button").first().click();
  await page.getByRole("menuitem", { name }).click();
}

/** Elige el motivo, escribe la contraseña del dueño y confirma. */
async function authorize(page: Page, form: string, reason: string) {
  const box = page.getByTestId(`${form}-form`);
  await box.getByRole("combobox", { name: "Motivo" }).selectOption({ label: reason });
  await box.getByLabel("Correo de quien autoriza").fill(ADMIN_EMAIL ?? "");
  await box.getByLabel("Contraseña", { exact: true }).fill(ADMIN_PASSWORD ?? "");
  await box.getByTestId(`${form}-submit`).click();
  await expect(box).toBeHidden({ timeout: 20_000 });
}

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

test("corregir un plato entregado lo devuelve a la cocina y una cortesía va a $0 (P5)", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  test.setTimeout(120_000);
  const owner = await ownerApi(request);
  const tag = `corregir ${Date.now()}`;
  const [dish, gift] = await createTestDishes(request, tag, DISH_PRICES);
  test.skip(!dish, NO_SERVICE_REASON);
  const created = await owner.rpc("create_order", {
    p_order: {
      customer_name: `zz e2e ${tag}`,
      order_type: "para_llevar",
      payment_method: "efectivo",
    },
    p_items: [{ menu_item_id: dish.id, quantity: 2 }],
  });
  expect(created.ok).toBe(true);
  const id = created.order_id as string;
  for (const status of ["preparando", "retirada", "entregado"])
    expect((await owner.patch(`orders?id=eq.${id}`, { status })).ok()).toBe(true);
  undo.push(async () => {
    await deleteTestOrders(request, `id=eq.${id}`);
    await deleteTestDishes(request, tag);
  });

  await loginAdmin(page);
  await page.goto(`/admin/ordenes?pedido=${id}`);
  const view = page.locator('[data-testid="single-order"]:visible');
  await expect(view).toBeVisible();

  // Rehacer 1 de los 2: el pedido vuelve a la cocina con «Rehacer: 1».
  await moreAction(page, view, "Corregir un plato");
  await expect(page.getByRole("heading", { name: "Corregir un plato" })).toBeVisible();
  await page.getByTestId("order-correct-submit").click();
  await expect(page.getByTestId("order-correct-error")).toContainText("Elige el motivo");
  await authorize(page, "order-correct", "Salió mal hecho");
  await expect(view.getByText("Rehacer: 1")).toBeVisible();
  const [row] = (await owner.get(`orders?id=eq.${id}&select=status`)) as {
    status: string;
  }[];
  expect(row.status).toBe("preparando");

  // Una cortesía: otro plato a $0 con su etiqueta.
  await moreAction(page, view, "Dar cortesía");
  const form = page.getByTestId("order-courtesy-form");
  await form.getByRole("combobox", { name: "Plato" }).selectOption({ label: gift.name });
  await authorize(page, "order-courtesy", "Cliente frecuente");
  await expect(view.getByText("Cortesía", { exact: true })).toBeVisible();

  // Al salir el pedido, el rehacer se cierra.
  expect((await owner.patch(`orders?id=eq.${id}`, { status: "retirada" })).ok()).toBe(
    true
  );
  await page.reload();
  await expect(page.locator('[data-testid="single-order"]:visible')).toBeVisible();
  await expect(page.getByText("Rehacer: 1")).toHaveCount(0);
});
