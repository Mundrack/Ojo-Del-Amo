import { expect, test, type APIRequestContext } from "@playwright/test";
import {
  addDish,
  confirmOrder,
  fillContact,
  finalConsumer,
  nextStep,
  openDish,
  startOrder,
} from "./guided";
import {
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  deleteTestOrders,
  deleteTestRows,
  HAS_ADMIN,
  loginAdmin,
  moduleIsOn,
  NO_ADMIN_REASON,
  serviceGet,
  serviceRoleToken,
} from "./helpers";
import { undoList } from "./undo";

/**
 * Tarifa de envío por distancia (DR22): el dueño edita los tramos en
 * Configuración → Envíos y el cliente ve la tarifa y el total antes de
 * confirmar. El pin del local se pone 250 m al sur del GPS simulado, así que
 * cae en el tramo de $1. Sin mosaicos (estilo vacío). Solo en la CI (Supabase
 * local); deja el pin y el mapa como estaban (F-73).
 *
 * Lote 6 (r4): el pedido a domicilio se confirma y se lee lo que guardó
 * create_order (el envío, el total, la dirección y el punto de entrega); los
 * tramos se leen antes y se devuelven como estaban, y toda la limpieza va en
 * afterEach (undo.ts), que corre aunque la prueba se pase de tiempo.
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
const CUSTOMER = { latitude: -0.1855, longitude: -78.4853 };
/** 250 m al sur del cliente (1° de latitud ≈ 111 320 m). */
const STORE = { lat: -0.187746, lng: -78.4853 };
/** La distancia del cliente al pin del local, en km, y la tarifa de su tramo. */
const STORE_DISTANCE_KM = 0.25;
const STORE_FEE = 1;
const OWNER_TIERS = [
  { up_to_m: 100, fee: 0 },
  { up_to_m: 300, fee: STORE_FEE },
  { up_to_m: 400, fee: 2 },
];
const EMPTY_STYLE = { version: 8, sources: {}, layers: [] };
const DISH = "Rack de Cordero";
const ADDRESS = "Av. de los Shyris N35-1";
const CENTS = 100;
/** Decimales con que se compara la distancia guardada (0,25 km ± 5 m). */
const DISTANCE_DIGITS = 2;

test.use({ geolocation: CUSTOMER, permissions: ["geolocation"] });

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

async function adminApi(request: APIRequestContext) {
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
  return {
    rpc: async (fn: string, data: object) =>
      (await request.post(`${URL}/rest/v1/rpc/${fn}`, { headers, data })).json(),
    get: async (path: string) =>
      (await request.get(`${URL}/rest/v1/${path}`, { headers })).json(),
  };
}

type Api = Awaited<ReturnType<typeof adminApi>>;

/** La ficha del negocio como la pide `update_business_profile`, con otro pin. */
async function businessPayload(
  api: Api,
  pin: { lat: number | string; lng: number | string }
) {
  const [row] = await api.get("business_profile?select=*");
  const hours = await api.get(
    "business_hours?select=weekday,opens_at,closes_at,closed&order=weekday"
  );
  return {
    ...row,
    founded_year: row.founded_year ?? "",
    lat: pin.lat,
    lng: pin.lng,
    hours: hours.map((h: Record<string, unknown>) => ({
      weekday: h.weekday,
      closed: h.closed,
      opens: h.opens_at ? String(h.opens_at).slice(0, 5) : "",
      closes: h.closes_at ? String(h.closes_at).slice(0, 5) : "",
    })),
  };
}

/**
 * Pone los tramos de prueba y anota cómo devolver los que había: los mismos
 * valores, o ninguna fila si no había (antes se dejaban los de prueba).
 */
async function useOwnerTiers(api: Api) {
  const [saved] = (await api.get(
    "app_settings?key=eq.delivery_fee_tiers&select=value"
  )) as { value: unknown }[];
  undo.push((r) =>
    saved
      ? api.rpc("set_app_setting", { p_key: "delivery_fee_tiers", p_value: saved.value })
      : deleteTestRows(r, "app_settings", "key=eq.delivery_fee_tiers")
  );
  await api.rpc("set_app_setting", { p_key: "delivery_fee_tiers", p_value: OWNER_TIERS });
}

/** Pone el pin del local y anota cómo devolver el que había. */
async function useStorePin(api: Api) {
  const [before] = await api.get("business_profile?select=lat,lng");
  undo.push(async () =>
    api.rpc("update_business_profile", {
      p: await businessPayload(api, { lat: before?.lat ?? "", lng: before?.lng ?? "" }),
    })
  );
  await api.rpc("update_business_profile", { p: await businessPayload(api, STORE) });
}

/** Enciende o apaga el mapa y anota cómo dejarlo como estaba. */
async function setMap(api: Api, request: APIRequestContext, enabled: boolean) {
  const before = await moduleIsOn(request, "module_mapa");
  undo.push(() =>
    api.rpc("set_module_switch", { p_key: "module_mapa", p_enabled: before })
  );
  await api.rpc("set_module_switch", { p_key: "module_mapa", p_enabled: enabled });
}

const cents = (n: unknown) => Math.round(Number(n ?? 0) * CENTS);

test("el cliente ve la tarifa de su distancia y el total con el envío, y el pedido se guarda con ellos", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL || !serviceRoleToken(), NO_ADMIN_REASON);
  test.setTimeout(90_000);
  const api = await adminApi(request);
  await useOwnerTiers(api);
  await useStorePin(api);
  await setMap(api, request, true);
  await page.route("https://tiles.openfreemap.org/**", (route) =>
    route.request().url().includes("/styles/")
      ? route.fulfill({ json: EMPTY_STYLE })
      : route.abort()
  );
  await startOrder(page, "domicilio", "?tipo=domicilio");
  const map = page.getByTestId("delivery-map");
  await expect(map).toBeVisible({ timeout: 20_000 });
  await map.getByRole("button", { name: "Usar mi ubicación" }).click();
  await expect(map.getByTestId("delivery-fee")).toHaveText(/1[.,]00.*250 m/, {
    timeout: 20_000,
  });
  // El repaso del pedido guiado (6.1) ya suma el envío al total.
  await page.getByTestId("guided-address").fill(ADDRESS);
  await fillContact(page, "Prueba e2e envío", `09${String(Date.now()).slice(-8)}`);
  await nextStep(page);
  await openDish(page, DISH);
  await addDish(page);
  await nextStep(page);
  await expect(page.getByTestId("guided-delivery-fee")).toContainText(/1[.,]00/);

  // Se confirma por transferencia a consumidor final.
  await nextStep(page); // tu pedido → pago
  await page.getByRole("button", { name: "Transferencia" }).first().click();
  await nextStep(page); // pago → comprobante
  await finalConsumer(page);
  await confirmOrder(page);
  const id = page.url().match(/\/pedido\/([0-9a-f-]{36})/)?.[1] ?? "";
  expect(id, "el pedido se creó").toBeTruthy();
  undo.push((r) => deleteTestOrders(r, `id=eq.${id}`));

  // La base cobra el envío del tramo y guarda la dirección para la cocina
  // (el público no lee su pedido: se lee con service_role).
  const [order] = await serviceGet(
    request,
    `orders?id=eq.${id}&select=order_type,subtotal,delivery_fee,delivery_fee_source,service_charge,total,address,payment_method`
  );
  expect({
    type: order.order_type,
    fee: cents(order.delivery_fee),
    source: order.delivery_fee_source,
    address: order.address,
    method: order.payment_method,
  }).toEqual({
    type: "domicilio",
    fee: cents(STORE_FEE),
    source: "tarifa",
    address: ADDRESS,
    method: "transferencia",
  });
  expect(cents(order.total)).toBe(
    cents(order.subtotal) + cents(order.delivery_fee) + cents(order.service_charge)
  );
  // El punto de entrega: el GPS del cliente y la distancia al local.
  const [delivery] = await serviceGet(
    request,
    `order_delivery?order_id=eq.${id}&select=lat,lng,source,distance_km`
  );
  expect(delivery).toMatchObject({
    lat: CUSTOMER.latitude,
    lng: CUSTOMER.longitude,
    source: "gps",
  });
  expect(Number(delivery.distance_km)).toBeCloseTo(STORE_DISTANCE_KM, DISTANCE_DIGITS);
});

/**
 * F-337: con el mapa apagado (la base del dueño) create_order ignora la
 * ubicación y no cobra envío. El paso «Dirección» lo dice como «Tu pedido»:
 * se acuerda por WhatsApp; antes prometía que se calculaba y se sumaba.
 */
test("con el mapa apagado, «Dirección» dice que el envío se acuerda por WhatsApp, como «Tu pedido»", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  const api = await adminApi(request);
  await setMap(api, request, false);
  await startOrder(page, "domicilio", "?tipo=domicilio");
  await expect(page.getByTestId("guided-address")).toBeVisible();
  await expect(page.getByTestId("delivery-map")).toHaveCount(0);
  const note = page.getByTestId("guided-delivery-note");
  await expect(note).toContainText("se acuerda por WhatsApp");
  await expect(note).not.toContainText("se suma al total");
  await page.getByTestId("guided-address").fill(ADDRESS);
  await fillContact(page, "Prueba e2e envío", `09${String(Date.now()).slice(-8)}`);
  await nextStep(page);
  await openDish(page, DISH);
  await addDish(page);
  await nextStep(page);
  // «Tu pedido» dice lo mismo y el total no suma envío.
  await expect(page.getByTestId("delivery-fee-note")).toContainText(
    "se acuerda por WhatsApp"
  );
  await expect(page.getByTestId("guided-delivery-fee")).toHaveCount(0);
});

/** Un segundo local de prueba, 80 m al norte del cliente (más cerca que el pin del negocio). */
const NEAR_BRANCH = { name: "Prueba e2e Norte", lat: -0.184781, lng: -78.4853 };

test("con dos locales, el domicilio sale del más cercano y se cotiza desde él", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL || !serviceRoleToken(), NO_ADMIN_REASON);
  const api = await adminApi(request);
  const service = {
    apikey: KEY,
    Authorization: `Bearer ${serviceRoleToken()}`,
    "Content-Type": "application/json",
    Prefer: "return=representation",
  };
  const [main] = await api.get("branches?select=legal_entity_id&is_default=is.true");
  const created = (await (
    await request.post(`${URL}/rest/v1/branches`, {
      headers: service,
      data: { legal_entity_id: main.legal_entity_id, web_orders: true, ...NEAR_BRANCH },
    })
  ).json()) as { id: string }[];
  const branchId = created[0]?.id;
  expect(branchId, "el local de prueba se crea").toBeTruthy();
  undo.push((r) => deleteTestRows(r, "branches", `id=eq.${branchId}`));
  await useOwnerTiers(api);
  await useStorePin(api);
  await setMap(api, request, true);
  await page.route("https://tiles.openfreemap.org/**", (route) =>
    route.request().url().includes("/styles/")
      ? route.fulfill({ json: EMPTY_STYLE })
      : route.abort()
  );
  await startOrder(page, "domicilio", "?tipo=domicilio");
  const map = page.getByTestId("delivery-map");
  await expect(map).toBeVisible({ timeout: 20_000 });
  await map.getByRole("button", { name: "Usar mi ubicación" }).click();
  // A 80 m del local de prueba (y a 250 del principal): el tramo gratis.
  await expect(map.getByTestId("delivery-branch")).toHaveText(
    `Te lo lleva nuestro local ${NEAR_BRANCH.name}.`,
    { timeout: 20_000 }
  );
  await expect(map.getByTestId("delivery-fee")).toContainText("80 m");
});

test("el dueño agrega un tramo en Configuración → Envíos y queda guardado", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  const api = await adminApi(request);
  await useOwnerTiers(api);
  await loginAdmin(page);
  await page.goto("/admin/configuracion/envios");
  const form = page.getByTestId("fee-tiers");
  await expect(form.getByRole("spinbutton", { name: "Hasta, tramo 3" })).toHaveValue(
    "400"
  );
  await form.getByRole("button", { name: "Agregar tramo" }).click();
  await form.getByRole("spinbutton", { name: "Hasta, tramo 4" }).fill("600");
  await form.getByRole("spinbutton", { name: "Precio, tramo 4" }).fill("3.5");
  await form.getByRole("button", { name: "Guardar tarifa" }).click();
  await expect(page.getByText("Configuración guardada")).toBeVisible({
    timeout: 15_000,
  });
  const [saved] = await api.get("app_settings?key=eq.delivery_fee_tiers&select=value");
  expect(saved.value).toEqual([...OWNER_TIERS, { up_to_m: 600, fee: 3.5 }]);
});
