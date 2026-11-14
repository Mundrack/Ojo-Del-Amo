import {
  expect,
  test,
  type APIRequestContext,
  type Locator,
  type Page,
} from "@playwright/test";
import { formatMoney } from "@/lib/utils";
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
  invoicingOff,
} from "./helpers";
import { undoList } from "./undo";

/**
 * Quitar un plato con su devolución, en dos pasos (fila 3.5 f, P6a; R1 a R3
 * del dueño). Un pedido cobrado de 2 platos iguales: «Más» → «Quitar un
 * plato» lo pide (antes de la cocina, «El cliente lo pidió» vale, R2); la
 * tarjeta muestra lo pedido y «Revisar devolución»; quien autoriza escribe su
 * contraseña y la línea baja a 1, con «Quitado: 1», y el total baja. El
 * stock, la caja, R1 y la contabilidad los prueba
 * scripts/sql/verificar-quitar.sql. Lote 6 (r4): Finanzas → Pérdidas, que
 * ninguna e2e abría con datos, lo cuenta en la fila del plato con lo
 * devuelto que guardó la base.
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
/** El precio del plato de prueba; el pedido lleva dos. */
const DISH_PRICE = 7;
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
  };
}

async function moreAction(page: Page, view: Locator, name: string) {
  await view.getByTestId("order-more").getByRole("button").first().click();
  await page.getByRole("menuitem", { name }).click();
}

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

test("quitar un plato de un pedido cobrado va en dos pasos y baja la cuenta (P6a)", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  test.setTimeout(120_000);
  const owner = await ownerApi(request);
  // Un plato de prueba sin receta: no toca el stock de la base (F-105).
  const tag = `quitar ${Date.now()}`;
  const [dish] = await createTestDishes(request, tag, [DISH_PRICE]);
  test.skip(!dish, NO_SERVICE_REASON);
  // Sin factura: con la facturación encendida (la base sembrada) el cobro
  // emitiría la suya y quitar esperaría a que el SRI la autorice (F-106).
  const restoreInvoicing = await invoicingOff(owner.rpc);
  let id = "";
  undo.push(async () => {
    if (id) await deleteTestOrders(request, `id=eq.${id}`);
    await deleteTestDishes(request, tag);
    await restoreInvoicing();
  });

  const created = await owner.rpc("create_order", {
    p_order: {
      customer_name: `zz e2e ${tag}`,
      order_type: "para_llevar",
      payment_method: "transferencia",
    },
    p_items: [{ menu_item_id: dish.id, quantity: 2 }],
  });
  expect(created.ok).toBe(true);
  id = created.order_id as string;
  const paid = await owner.rpc("confirm_payment", {
    p: { order_id: id, payment_method: "transferencia" },
  });
  expect(paid.ok).toBe(true);
  const [before] = (await owner.get(`orders?id=eq.${id}&select=total`)) as {
    total: number;
  }[];
  await loginAdmin(page);
  await page.goto(`/admin/ordenes?pedido=${id}`);
  const view = page.locator('[data-testid="single-order"]:visible');
  await expect(view).toBeVisible();

  // Paso 1: la caja lo pide (la línea es la única: ya viene elegida).
  await moreAction(page, view, "Quitar un plato");
  const form = page.getByTestId("remove-request-form");
  await form
    .getByRole("combobox", { name: "Motivo" })
    .selectOption({ label: "El cliente lo pidió" });
  await form.getByTestId("remove-request-submit").click();
  await expect(form).toBeHidden({ timeout: 20_000 });
  await expect(view.getByTestId("order-refund-pending")).toBeVisible();

  // Paso 2: quien autoriza, con su contraseña.
  await view.getByTestId("refund-review").click();
  const decide = page.getByTestId("refund-decide");
  await expect(page.getByText(`quitar 1 × ${dish.name}`)).toBeVisible();
  await decide.getByLabel("Correo de quien autoriza").fill(ADMIN_EMAIL ?? "");
  await decide.getByLabel("Contraseña", { exact: true }).fill(ADMIN_PASSWORD ?? "");
  await decide.getByTestId("refund-approve").click();
  await expect(decide).toBeHidden({ timeout: 20_000 });
  await expect(view.getByTestId("order-removed")).toHaveText("Quitado: 1");
  await expect(view.getByTestId("order-refund-pending")).toHaveCount(0);

  const [after] = (await owner.get(`orders?id=eq.${id}&select=total,payment_status`)) as {
    total: number;
    payment_status: string;
  }[];
  expect(after.payment_status).toBe("pagada");
  expect(Number(after.total)).toBeLessThan(Number(before.total));

  // Finanzas → Pérdidas (P5b): la fila del plato, con un quitado y lo
  // devuelto (order_adjustments, lo que suma finance_losses).
  const [adjustment] = (await owner.get(
    `order_adjustments?order_id=eq.${id}&select=kind,quantity,amount`
  )) as Json[];
  expect({ kind: adjustment?.kind, quantity: Number(adjustment?.quantity) }).toEqual({
    kind: "removal",
    quantity: 1,
  });
  await page.goto("/admin/finanzas/perdidas");
  const cells = page
    .getByTestId("losses-report")
    .filter({ visible: true })
    .locator("tbody tr")
    .filter({ hasText: dish.name })
    .locator("td");
  // Plato, rehechos, cortesías, quitados, costo y devuelto.
  await expect(cells.nth(3)).toHaveText("1");
  await expect(cells.nth(5)).toHaveText(formatMoney(Number(adjustment.amount), "es"));
});
