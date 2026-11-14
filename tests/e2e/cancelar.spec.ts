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
 * Cancelar y anular (fila 3.5, P4; R35 del dueño). En «nueva» la tarjeta
 * ofrece «Cancelar» y no «Anular»; el cuadro pide el motivo de la lista y la
 * contraseña de quien autoriza (también al dueño), y la tarjeta dice por qué
 * se canceló. Desde la preparación solo «Anular con autorización», que
 * avisa de la merma, y un pedido anulado no ofrece «Reactivar». Lo demás
 * (devoluciones, merma por insumo, el PATCH bloqueado) lo prueba
 * verify:schema §8w.
 *
 * P4b (R3 del dueño): un pedido cobrado se devuelve en dos pasos. «Cancelar»
 * abre el cuadro de la devolución; pedida, el pedido queda en pausa (sin
 * cocina, con «Revisar devolución») y un gerente la autoriza con su
 * contraseña. Los turnos, quién no autoriza lo suyo y R1 los prueba
 * scripts/sql/verificar-cancelar.sql.
 *
 * B6.6: «Volver a la cocina» pide el motivo de la lista (F-46) y «No lo
 * retiraron» cierra un pedido para llevar cobrado como «No retirado» (R1);
 * las reglas de la base las prueba scripts/sql/verificar-decisiones-del-flujo.sql.
 *
 * Cada prueba crea su plato sin receta (no toca el stock; F-105).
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
    del: (path: string) => request.delete(`${URL}/rest/v1/${path}`, { headers }),
  };
}
type Api = Awaited<ReturnType<typeof ownerApi>>;

const DISH_PRICE = 8;

/** Un pedido del local sin cobrar, con un plato de prueba sin receta (no toca el stock). */
async function newOrder(owner: Api, dishId: string, name: string): Promise<string> {
  const res = await owner.rpc("create_order", {
    p_order: {
      customer_name: name,
      order_type: "para_llevar",
      payment_method: "efectivo",
    },
    p_items: [{ menu_item_id: dishId, quantity: 1 }],
  });
  expect(res.ok).toBe(true);
  return res.order_id as string;
}

/** Abre «Más» de la tarjeta y elige la acción (P4c). */
async function moreAction(page: Page, view: Locator, name: string) {
  await view.getByTestId("order-more").getByRole("button").first().click();
  await page.getByRole("menuitem", { name }).click();
}

async function openOrder(page: Page, id: string) {
  await page.goto(`/admin/ordenes?pedido=${id}`);
  const view = page.locator('[data-testid="single-order"]:visible');
  await expect(view).toBeVisible();
  return view;
}

/** Elige el motivo, escribe la contraseña del dueño y confirma. */
async function authorize(page: Page, reason: string) {
  const form = page.getByTestId("order-adjust-form");
  await form.getByRole("combobox", { name: "Motivo" }).selectOption({ label: reason });
  await form.getByLabel("Correo de quien autoriza").fill(ADMIN_EMAIL ?? "");
  await form.getByLabel("Contraseña", { exact: true }).fill(ADMIN_PASSWORD ?? "");
  await form.getByTestId("order-adjust-submit").click();
  await expect(form).toBeHidden({ timeout: 20_000 });
}

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

test("«Cancelar» en un pedido nuevo y «Anular con autorización» desde la preparación, con motivo y contraseña", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  test.setTimeout(120_000);
  const owner = await ownerApi(request);
  const stamp = Date.now();
  const tag = `cancelar ${stamp}`;
  const [dish] = await createTestDishes(request, tag, [DISH_PRICE]);
  test.skip(!dish, NO_SERVICE_REASON);
  const fresh = await newOrder(owner, dish.id, `zz e2e cancelar ${stamp}`);
  const cooking = await newOrder(owner, dish.id, `zz e2e anular ${stamp}`);
  expect(
    (await owner.patch(`orders?id=eq.${cooking}`, { status: "preparando" })).ok()
  ).toBe(true);
  undo.push(async () => {
    for (const id of [fresh, cooking]) await deleteTestOrders(request, `id=eq.${id}`);
    await deleteTestDishes(request, tag);
  });

  await loginAdmin(page);

  let view = await openOrder(page, fresh);
  // P4c: «Cancelar pedido» en «Más»; en «nueva» el cuadro es el de cancelar.
  await moreAction(page, view, "Cancelar pedido");
  await expect(page.getByRole("heading", { name: "Cancelar el pedido" })).toBeVisible();
  // Sin motivo, el aviso del cuadro; con motivo y contraseña, se cancela.
  await page.getByTestId("order-adjust-submit").click();
  await expect(page.getByTestId("order-adjust-error")).toContainText("Elige el motivo");
  await authorize(page, "El cliente lo pidió");
  await expect(view.getByTestId("order-cancel-note")).toHaveText(
    "Cancelado: El cliente lo pidió"
  );
  // P4c: los primeros 30 minutos se puede deshacer.
  await moreAction(page, view, "Deshacer cancelación");
  await expect(view.getByTestId("order-cancel-note")).toHaveCount(0);

  view = await openOrder(page, cooking);
  // Desde la preparación, el mismo «Cancelar pedido» abre el de anular.
  await moreAction(page, view, "Cancelar pedido");
  await expect(page.getByRole("heading", { name: "Anular el pedido" })).toBeVisible();
  await expect(page.getByTestId("order-adjust-form")).toContainText("merma");
  await authorize(page, "Error del local");
  await expect(view.getByTestId("order-cancel-note")).toHaveText(
    "Anulado: Error del local"
  );
  // Anulado: no se deshace (ni «Más» lo ofrece).
  await expect(view.getByTestId("order-more")).toHaveCount(0);
});

test("un pedido cobrado se devuelve en dos pasos: se pide, queda en pausa y un gerente lo autoriza (P4b)", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  test.setTimeout(120_000);
  const owner = await ownerApi(request);
  const tag = `devolver ${Date.now()}`;
  const [dish] = await createTestDishes(request, tag, [DISH_PRICE]);
  test.skip(!dish, NO_SERVICE_REASON);
  const paid = await newOrder(owner, dish.id, `zz e2e ${tag}`);
  expect((await owner.rpc("confirm_payment", { p: { order_id: paid } })).ok).toBe(true);
  undo.push(async () => {
    await deleteTestOrders(request, `id=eq.${paid}`);
    await deleteTestDishes(request, tag);
  });

  await loginAdmin(page);
  const view = await openOrder(page, paid);
  await moreAction(page, view, "Cancelar pedido");
  const form = page.getByTestId("refund-request-form");
  await form.getByRole("combobox", { name: "Motivo" }).selectOption({
    label: "El cliente lo pidió",
  });
  await form.getByTestId("refund-request-submit").click();
  await expect(page.getByTestId("refund-requested")).toHaveText("Devolución pedida.");
  await page.getByRole("button", { name: "Dejar pendiente" }).click();

  // En pausa: la marca, sin el paso de cocina, y «Revisar devolución».
  await expect(view.getByTestId("order-refund-pending")).toBeVisible();
  await expect(view.getByRole("button", { name: "Confirmar → Preparando" })).toHaveCount(
    0
  );
  await view.getByTestId("refund-review").click();
  const decide = page.getByTestId("refund-decide");
  await expect(decide).toContainText("El cliente lo pidió");
  await decide.getByLabel("Correo de quien autoriza").fill(ADMIN_EMAIL ?? "");
  await decide.getByLabel("Contraseña", { exact: true }).fill(ADMIN_PASSWORD ?? "");
  await decide.getByTestId("refund-approve").click();
  await expect(decide).toBeHidden({ timeout: 20_000 });
  await expect(view.getByTestId("order-cancel-note")).toContainText(
    "Cancelado: El cliente lo pidió"
  );
  await expect(view.getByTestId("order-refund-pending")).toHaveCount(0);
});

test("«Volver a la cocina» pide el motivo y «No lo retiraron» cierra el pedido cobrado (B6.6)", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  test.setTimeout(120_000);
  const owner = await ownerApi(request);
  const tag = `no retirado ${Date.now()}`;
  const [dish] = await createTestDishes(request, tag, [DISH_PRICE]);
  test.skip(!dish, NO_SERVICE_REASON);
  const id = await newOrder(owner, dish.id, `zz e2e ${tag}`);
  expect((await owner.rpc("confirm_payment", { p: { order_id: id } })).ok).toBe(true);
  // D52 (F-263): por la API la cocina avanza un paso a la vez; un para llevar
  // pasa por «Preparando» y «Lista para retirar» antes de «Entregado».
  for (const status of ["preparando", "retirada", "entregado"])
    expect((await owner.patch(`orders?id=eq.${id}`, { status })).ok()).toBe(true);
  const row = async () =>
    ((await owner.get(`orders?id=eq.${id}&select=status,not_picked_up_at`)) as Json[])[0];
  undo.push(async () => {
    await deleteTestOrders(request, `id=eq.${id}`);
    await deleteTestDishes(request, tag);
  });

  await loginAdmin(page);
  const view = await openOrder(page, id);
  // Entregado por error: vuelve a la cocina solo con un motivo de la lista,
  // y el cuadro avisa que, cobrado, sigue contando como entregado (F-93).
  await moreAction(page, view, "Volver a la cocina");
  const form = page.getByTestId("kitchen-fix-form");
  await expect(page.getByTestId("kitchen-fix-paid-warning")).toBeVisible();
  await page.getByTestId("kitchen-fix-submit").click();
  await expect(page.getByTestId("kitchen-fix-error")).toContainText("Elige el motivo");
  await form.getByRole("combobox", { name: "Motivo" }).selectOption({
    label: "Se cambió el estado por error",
  });
  await page.getByTestId("kitchen-fix-submit").click();
  await expect(form).toBeHidden({ timeout: 20_000 });
  await expect.poll(async () => (await row()).status).toBe("preparando");
  // F-93 (Q-B6.10: no): cobrado y ya entregado una vez, se prepara y se
  // entrega; la tarjeta no ofrece «Cancelar pedido» (la base lo rechaza).
  await view.getByTestId("order-more").getByRole("button").first().click();
  await expect(page.getByRole("menuitem", { name: "No lo retiraron" })).toBeVisible();
  await expect(page.getByRole("menuitem", { name: "Cancelar pedido" })).toHaveCount(0);
  await page.keyboard.press("Escape");

  // Cobrado y en la cocina, nadie lo retira: se cierra como «No retirado».
  await moreAction(page, view, "No lo retiraron");
  await expect(
    page.getByRole("heading", { name: "El cliente no lo retiró" })
  ).toBeVisible();
  await page.getByTestId("kitchen-fix-submit").click();
  await expect(page.getByTestId("kitchen-fix-form")).toBeHidden({ timeout: 20_000 });
  await expect(view.getByTestId("order-not-picked-up")).toHaveText("No retirado");
  const closed = await row();
  expect(closed.status).toBe("entregado");
  expect(closed.not_picked_up_at).not.toBeNull();
  // Cerrado así, ya no vuelve a la cocina.
  await view.getByTestId("order-more").getByRole("button").first().click();
  await expect(page.getByRole("menuitem", { name: "Volver a la cocina" })).toHaveCount(0);
});
