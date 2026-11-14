import { expect, test, type APIRequestContext, type Page } from "@playwright/test";
import {
  acceptNotice,
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  HAS_ADMIN,
  loginAdmin,
  moduleIsOn,
  NO_ADMIN_REASON,
  deleteTestOrders,
} from "./helpers";
import { undoList } from "./undo";

/**
 * Mapa de entregas (H15b, docs/21): con `module_mapa` apagado no aparece;
 * encendido, «Usar mi ubicación» (GPS simulado) pone el pin, la base dice la
 * zona y la orden del panel guarda la entrega. Sin descargar mosaicos: el
 * estilo de OpenFreeMap se reemplaza por uno vacío y el resto se corta. Solo
 * en la CI (Supabase local con las parroquias de H15a); deja el módulo como
 * estaba (F-73: la base local del dueño puede tenerlo encendido) y borra lo
 * que crea.
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
const CAROLINA = { latitude: -0.1855, longitude: -78.4853 };
const EMPTY_STYLE = { version: 8, sources: {}, layers: [] };

test.use({ geolocation: CAROLINA, permissions: ["geolocation"] });

async function adminToken(request: APIRequestContext): Promise<string> {
  const r = await request.post(`${URL}/auth/v1/token?grant_type=password`, {
    headers: { apikey: KEY, "Content-Type": "application/json" },
    data: { email: ADMIN_EMAIL, password: ADMIN_PASSWORD },
  });
  return (await r.json()).access_token as string;
}

function rest(request: APIRequestContext, token: string) {
  const headers = {
    apikey: KEY,
    Authorization: `Bearer ${token}`,
    "Content-Type": "application/json",
  };
  return {
    rpc: (fn: string, data: object) =>
      request.post(`${URL}/rest/v1/rpc/${fn}`, { headers, data }),
    get: (path: string) => request.get(`${URL}/rest/v1/${path}`, { headers }),
    del: (path: string) => request.delete(`${URL}/rest/v1/${path}`, { headers }),
  };
}

async function noTiles(page: Page) {
  await page.route("https://tiles.openfreemap.org/**", (route) =>
    route.request().url().includes("/styles/")
      ? route.fulfill({ json: EMPTY_STYLE })
      : route.abort()
  );
}

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

test("con module_mapa apagado, el pedido a domicilio no muestra el mapa", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  const api = rest(request, await adminToken(request));
  const before = await moduleIsOn(request, "module_mapa");
  await api.rpc("set_module_switch", { p_key: "module_mapa", p_enabled: false });
  undo.push(async () => {
    await api.rpc("set_module_switch", { p_key: "module_mapa", p_enabled: before });
  });

  await noTiles(page);
  await page.goto("/pedido?tipo=domicilio");
  await acceptNotice(page);
  await expect(page.getByPlaceholder(/dirección|calle/i).first()).toBeVisible();
  await expect(page.getByTestId("delivery-map")).toHaveCount(0);
});

test("encendido: «Usar mi ubicación» marca la zona y la orden del panel guarda la entrega", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  const api = rest(request, await adminToken(request));
  const name = `Prueba mapa ${Date.now()}`;
  const before = await moduleIsOn(request, "module_mapa");
  await api.rpc("set_module_switch", { p_key: "module_mapa", p_enabled: true });
  undo.push(async () => {
    await api.rpc("set_module_switch", { p_key: "module_mapa", p_enabled: before });
    await deleteTestOrders(request, `customer_name=eq.${encodeURIComponent(name)}`);
  });

  await noTiles(page);
  // El worker de MapLibre se carga desde /maplibre/ (fase 2): antes salía
  // con la dirección vacía y el mapa quedaba sin calles.
  const workers: string[] = [];
  const workerErrors: string[] = [];
  page.on("worker", (w) => workers.push(w.url()));
  page.on("console", (msg) => {
    if (/Worker failed to load/.test(msg.text())) workerErrors.push(msg.text());
  });
  // La web pública lo muestra.
  await page.goto("/pedido?tipo=domicilio");
  await acceptNotice(page);
  await expect(page.getByTestId("delivery-map")).toBeVisible({ timeout: 20_000 });
  await expect
    .poll(() => workers.some((u) => u.endsWith("/maplibre/maplibre-gl-worker.mjs")), {
      timeout: 20_000,
    })
    .toBe(true);
  expect(workerErrors).toEqual([]);

  // El panel: orden a domicilio con la ubicación del GPS.
  await loginAdmin(page);
  await page.goto("/admin/ordenes");
  await page.getByRole("button", { name: "Nueva orden" }).first().click();
  // Sobre el Dialog base desde la fila 2.1: se ubica por su título.
  const modal = page.getByRole("dialog", { name: "Nueva orden" });
  // 6.1 C: por los pasos guiados; a domicilio, el contacto va con la dirección.
  await modal.getByTestId("guided-type-domicilio").click();
  await modal.getByTestId("guided-name").fill(name);
  await modal
    .getByPlaceholder(/dirección|calle/i)
    .first()
    .fill("Av. de los Shyris N35-1");
  const map = modal.getByTestId("delivery-map");
  await expect(map).toBeVisible({ timeout: 20_000 });
  await map.getByRole("button", { name: "Usar mi ubicación" }).click();
  await expect(map.getByTestId("delivery-zone")).toHaveText(/Iñaquito/, {
    timeout: 20_000,
  });
  await modal.getByTestId("panel-order-next").click();
  await modal.getByPlaceholder("Buscar en el menú...").fill("Papas fritas");
  await modal
    .getByTestId("guided-dish-card")
    .filter({ hasText: "Papas fritas" })
    .first()
    .click();
  await page.getByTestId("guided-add").click();
  await modal.getByTestId("panel-order-next").click();
  await modal.getByTestId("panel-order-next").click();
  await modal.getByRole("button", { name: "Guardar sin cobrar (a la cocina)" }).click();
  await expect(page.getByText("Orden creada, preparando…")).toBeVisible({
    timeout: 20_000,
  });

  const orders = await (
    await api.get(`orders?select=id&customer_name=eq.${encodeURIComponent(name)}`)
  ).json();
  const id = orders[0]?.id as string;
  const delivery = await (
    await api.get(`order_delivery?select=lat,lng,source,zone_id&order_id=eq.${id}`)
  ).json();
  expect(delivery[0]).toMatchObject({ lat: -0.1855, lng: -78.4853, source: "gps" });
  expect(delivery[0].zone_id).toBeTruthy();
});
