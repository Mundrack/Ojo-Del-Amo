import { expect, test, type APIRequestContext } from "@playwright/test";
import { PRIVACY_VERSION } from "@/lib/legal";
import { DAY_MS } from "@/lib/time-pure";
import {
  ALL_CLOSED_HOURS,
  ALL_DAY_HOURS,
  businessPayload,
  type HoursEntry,
  type HoursRow,
} from "./estado-global";
import {
  acceptNotice,
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  createTestDishes,
  deleteTestDishes,
  deleteTestOrders,
  HAS_ADMIN,
  NO_ADMIN_REASON,
  NO_SERVICE_REASON,
  rpcAs,
  session,
  settle,
} from "./helpers";
import { undoList } from "./undo";

/**
 * D123 (docs/09): el público pide solo dentro del horario de Configuración →
 * Negocio. Con los siete días cerrados, la carta y el pedido guiado lo dicen,
 * la reserva para cualquier día avisa debajo de la hora, y la base rechaza el
 * pedido también por la API con la clave publicable (aunque alguien se salte
 * la pantalla) con `closed_now`. Con el local abierto todo el día, el mismo
 * pedido entra. El horario vuelve a como estaba en el `afterEach`. Lo fino
 * (la medianoche, los feriados, el personal, sin horario) lo prueba
 * `scripts/sql/verificar-horario-de-pedidos.sql`.
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
const DISH_PRICE = 5;
/** El nombre de los pedidos de prueba (para borrarlos al final). */
const CUSTOMER = "zz e2e horario";
/** Una mesa que tiene la sucursal principal de la semilla. */
const TABLE = 3;
/** La reserva: dentro de la ventana de la web (de 1 hora a 90 días). */
const RESERVATION_DAYS_AHEAD = 3;

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

/** Una fecha y hora para el campo de la reserva, en hora de Ecuador. */
function reservationInput(): string {
  const day = new Intl.DateTimeFormat("en-CA", {
    timeZone: "America/Guayaquil",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(new Date(Date.now() + RESERVATION_DAYS_AHEAD * DAY_MS));
  return `${day}T19:00`;
}

/**
 * Con la sesión del dueño: anota en el undo cómo devolver la ficha con su
 * horario y devuelve con qué cambiar el horario.
 */
async function hoursSetter(request: APIRequestContext) {
  const token = await session(request, ADMIN_EMAIL ?? "", ADMIN_PASSWORD ?? "");
  const headers = { apikey: KEY, Authorization: `Bearer ${token}` };
  const get = async (path: string) =>
    (await (
      await request.get(`${URL}/rest/v1/${path}`, { headers })
    ).json()) as unknown[];
  const [row] = (await get("business_profile?select=*")) as Record<string, unknown>[];
  const hours = (await get(
    "business_hours?select=weekday,opens_at,closes_at,closed&order=weekday"
  )) as HoursRow[];
  const before = businessPayload(row, hours);
  const rpc = rpcAs(request, token);
  undo.push(async () => {
    const res = (await rpc("update_business_profile", { p: before })) as { ok?: boolean };
    expect(res.ok, JSON.stringify(res)).toBe(true);
  });
  return async (next: readonly HoursEntry[]) => {
    const res = (await rpc("update_business_profile", {
      p: { ...before, hours: next },
    })) as { ok?: boolean };
    expect(res.ok, JSON.stringify(res)).toBe(true);
  };
}

/** Un pedido del público en la mesa, por la API con la clave publicable (anon). */
function webOrder(request: APIRequestContext, dishId: string, phone: string) {
  return rpcAs(request, KEY)("create_order", {
    p_order: {
      customer_name: CUSTOMER,
      customer_phone: phone,
      order_type: "restaurante",
      table_number: TABLE,
      payment_method: "efectivo",
      billing_type: "consumidor_final",
      consent_version: PRIVACY_VERSION,
    },
    p_items: [{ menu_item_id: dishId, quantity: 1 }],
  }) as Promise<{ ok?: boolean; error?: string; message?: string; order_id?: string }>;
}

test("fuera del horario la web lo dice y la base no recibe el pedido, tampoco por la API; abierto, entra", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  test.setTimeout(90_000);
  const tag = `horario ${Date.now()}`;
  const [dish] = await createTestDishes(request, tag, [DISH_PRICE]);
  test.skip(!dish, NO_SERVICE_REASON);
  undo.push(async () => {
    await deleteTestOrders(request, `customer_name=eq.${encodeURIComponent(CUSTOMER)}`);
    await deleteTestDishes(request, tag);
  });
  const setHours = await hoursSetter(request);
  await setHours(ALL_CLOSED_HOURS);

  // La base: closed_now con su mensaje, sin crear nada.
  const closed = await webOrder(request, dish.id, "0990001231");
  expect(closed.ok, JSON.stringify(closed)).toBe(false);
  expect(closed.error).toBe("closed_now");
  expect(closed.message).toBeTruthy();

  // El pedido guiado y la carta lo dicen.
  await page.goto("/pedido");
  await acceptNotice(page);
  await expect(page.getByTestId("order-hours-notice")).toContainText("Cerrado ahora");
  await page.goto("/menu");
  await expect(page.getByTestId("order-hours-notice")).toContainText("Cerrado ahora");

  // La reserva se juzga por su hora: ese día no abre y lo avisa bajo la hora.
  await page.goto("/pedido?tipo=reserva");
  await settle(page);
  await page.getByTestId("guided-reservation-at").fill(reservationInput());
  await expect(page.getByTestId("guided-reservation-closed")).toContainText(
    "Ese día no abrimos"
  );

  // Abierto todo el día: el mismo pedido entra y la carta ya no avisa.
  await setHours(ALL_DAY_HOURS);
  const open = await webOrder(request, dish.id, "0990001232");
  expect(open.ok, JSON.stringify(open)).toBe(true);
  await page.goto("/menu");
  await settle(page);
  await expect(page.getByTestId("order-hours-notice")).toHaveCount(0);
});
