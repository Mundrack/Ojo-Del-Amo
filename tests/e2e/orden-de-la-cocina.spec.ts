import { expect, test, type APIRequestContext } from "@playwright/test";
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
 * El orden de la cocina en la base (D52, F-263; migración 20261030110000):
 * por la API la cocina avanza solo al paso siguiente de su tipo, la misma
 * tabla de la tarjeta. Una mesa en «Nueva» no salta a «Entregada»: la base
 * responde con un texto para el personal (P0001) y el pedido no cambia;
 * paso a paso, sí. Las 160 combinaciones de tipo, estado y destino las
 * prueba scripts/sql/verificar-columnas-protegidas.sql §8.
 *
 * Y la revisión de los platos (D95, F-267, la misma migración): una pantalla
 * que vio la mesa antes de que otra le agregara un plato no la marca
 * «Entregada»; avisa «cambió en otra pantalla» y, con la lista al día, sí.
 * La pantalla vieja va sin conexión en vivo (el WebSocket de Realtime
 * simulado y mudo), para que no se ponga al día sola antes del toque. Lo
 * demás de la revisión lo prueba la §9 de esa suite.
 *
 * Solo en la CI (Supabase local); lo que crea se borra al terminar.
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
/** Precio del plato de prueba (sin receta: no toca el stock, F-105). */
const DISH_PRICE = 9;
/** HTTP con el que PostgREST devuelve un error de negocio de un disparador (P0001). */
const HTTP_BAD_REQUEST = 400;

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

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

test("por la API una mesa en «Nueva» no salta a «Entregada»; paso a paso, sí (D52, F-263)", async ({
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  const owner = await ownerApi(request);
  const tag = `cocina en orden ${Date.now()}`;
  const [dish] = await createTestDishes(request, tag, [DISH_PRICE]);
  test.skip(!dish, NO_SERVICE_REASON);
  const created = await owner.rpc("create_order", {
    p_order: {
      customer_name: `zz e2e ${tag}`,
      order_type: "restaurante",
      table_number: 1,
      payment_method: "efectivo",
    },
    p_items: [{ menu_item_id: dish.id, quantity: 1 }],
  });
  expect(created.ok).toBe(true);
  const id = created.order_id as string;
  const status = async () =>
    ((await owner.get(`orders?id=eq.${id}&select=status`)) as Json[])[0]?.status;
  undo.push(async () => {
    await deleteTestOrders(request, `id=eq.${id}`);
    await deleteTestDishes(request, tag);
  });

  expect(await status()).toBe("nueva");
  const jump = await owner.patch(`orders?id=eq.${id}`, { status: "entregado" });
  expect(jump.status()).toBe(HTTP_BAD_REQUEST);
  const body = (await jump.json()) as Json;
  expect(body.code).toBe("P0001");
  expect(String(body.message)).toContain(
    "La cocina va en orden: un pedido en mesa pasa de «Nueva» a «Preparando», no a «Entregada»."
  );
  expect(await status()).toBe("nueva");

  for (const step of ["preparando", "entregado"]) {
    expect((await owner.patch(`orders?id=eq.${id}`, { status: step })).ok()).toBe(true);
    expect(await status()).toBe(step);
  }
});

test("una pantalla vieja no marca «Entregada» la mesa a la que otra le agregó un plato (D95, F-267)", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  test.setTimeout(120_000);
  const owner = await ownerApi(request);
  const tag = `cocina con revision ${Date.now()}`;
  const [dish] = await createTestDishes(request, tag, [DISH_PRICE]);
  test.skip(!dish, NO_SERVICE_REASON);
  // La mesa de «Nueva orden» guardada sin cobrar: en la cocina, con un plato.
  const created = await owner.rpc("create_order", {
    p_order: {
      customer_name: `zz e2e ${tag}`,
      order_type: "restaurante",
      table_number: 1,
      payment_method: "efectivo",
      status: "preparando",
    },
    p_items: [{ menu_item_id: dish.id, quantity: 1 }],
  });
  expect(created.ok).toBe(true);
  const id = created.order_id as string;
  const row = async () =>
    (
      (await owner.get(
        `orders?id=eq.${id}&select=status,items:order_items(id)`
      )) as Json[]
    )[0];
  const openOrder = async () => {
    await page.goto(`/admin/ordenes?pedido=${id}`);
    const view = page.locator('[data-testid="single-order"]:visible');
    await expect(view).toBeVisible();
    return view;
  };
  undo.push(async () => {
    await deleteTestOrders(request, `id=eq.${id}`);
    await deleteTestDishes(request, tag);
  });

  // La pantalla A, sin conexión en vivo: el WebSocket de Realtime queda
  // simulado y no recibe nada (no se conecta al servidor).
  await page.routeWebSocket(/\/realtime\/v1\//, () => {});
  await loginAdmin(page);
  let view = await openOrder();
  const step = () => view.getByRole("button", { name: "Marcar como entregada" });
  await expect(step()).toBeVisible();

  // La pantalla B (como «Agregar platos»): un plato más; la mesa sigue en la cocina.
  const appended = await owner.rpc("append_order_items", {
    p: { order_id: id, items: [{ menu_item_id: dish.id, quantity: 1 }] },
  });
  expect(appended.ok).toBe(true);

  // A toca el paso con lo que vio: la base no cambia nada y la tarjeta avisa.
  await step().click();
  await expect(
    page.getByText("Este pedido cambió en otra pantalla. Se actualizó la lista.")
  ).toBeVisible();
  const after = await row();
  expect(after.status).toBe("preparando");
  expect((after.items as Json[]).length).toBe(2);

  // Con la orden al día (los dos platos y la revisión nueva), el toque sí marca.
  view = await openOrder();
  await step().click();
  await expect(page.getByText("Estado actualizado")).toBeVisible();
  await expect.poll(async () => (await row()).status).toBe("entregado");
});
