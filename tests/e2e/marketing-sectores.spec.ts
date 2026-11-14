import { expect, test, type APIRequestContext, type Page } from "@playwright/test";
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
  patchOrdersAsService,
} from "./helpers";
import { undoList } from "./undo";

/**
 * Marketing → Sectores (H20 y mapa por sectores, 2026-10-15). Con datos: el
 * mapa con su leyenda, los filtros a la vista como chips, el detalle de un
 * sector desde la comparativa (pedidos, plato más pedido y clientes del
 * programa) que se abre y se cierra devolviendo el foco, y un filtro que
 * deja el mapa sin cifras: el aviso ocupa su lugar y «Quitar filtros» lo
 * devuelve. Sin datos: el aviso que dice por qué y cómo se llena (con el
 * mapa de entregas apagado, el enlace a Configuración → Módulos) y el caso de
 * producción, domicilios sin pin, aunque haya un filtro puesto. Los filtros
 * entre pestañas: el plato viaja y se ve; la persona y el sector no filtran
 * el mapa y la página lo dice. Las cifras exactas y la regla k las prueba
 * `verify:schema`. El mapa se dibuja sin mosaicos (la CI no tiene red hacia
 * los tiles): se comprueban la leyenda, los chips, la tabla y el detalle, no
 * los píxeles. Solo en la CI (admin del Supabase local); borra lo que crea y
 * deja los módulos como estaban.
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
const PATH = "/admin/marketing/sectores";
const DAY_MS = 86_400_000;
/** Una semana al azar de 2022: no se cruza con lo que siembran las otras pruebas. */
const WINDOW_SPREAD_DAYS = 300;
const WINDOW_DAYS = 7;
/** Un punto de Carcelén (el primero de la demostración, `lib/demo/locations.ts`). */
const CARCELEN = { lat: -0.085, lng: -78.475 };
const ORDERS = 3;
/** El precio del plato de prueba (cualquiera: aquí cuentan los pedidos). */
const DISH_PRICE = 9;
/** Un rango sin pedidos de nadie. */
const EMPTY_RANGE = "from=2001-01-01&to=2001-01-31";
const ZERO = "00000000-0000-0000-0000-000000000000";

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
    del: (path: string) => request.delete(`${URL}/rest/v1/${path}`, { headers }),
  };
}
type Api = Awaited<ReturnType<typeof adminApi>>;

/** Lo que se ve con ese data-testid (el streaming puede dejar una copia oculta). */
const vis = (page: Page, id: string) => page.locator(`[data-testid="${id}"]:visible`);

/** Un plato activo con precio, sin variantes y sin receta (el stock no lo rechaza). */
async function simpleDish(api: Api): Promise<{ id: string; name: string }> {
  const withRecipe = new Set(
    ((await api.get("recipes?select=menu_item_id")) as { menu_item_id: string }[]).map(
      (r) => r.menu_item_id
    )
  );
  const dishes = (await api.get(
    "menu_items?select=id,name&is_active=eq.true&price=not.is.null&variants=is.null&order=name"
  )) as { id: string; name: string }[];
  return dishes.find((d) => !withRecipe.has(d.id)) ?? dishes[0];
}

/** Los interruptores que tocan estas pruebas, para dejarlos como estaban. */
async function switches(api: Api): Promise<{ mapa: boolean; clientes: boolean }> {
  const data = (await api.rpc("get_module_switches", {}))?.data ?? {};
  return { mapa: data.module_mapa === true, clientes: data.module_clientes === true };
}

const setModule = (api: Api, key: string, enabled: boolean) =>
  api.rpc("set_module_switch", { p_key: key, p_enabled: enabled });

/** Una semana al azar de 2022, en días (YYYY-MM-DD) y como rango de la dirección. */
function randomWeek() {
  const startMs =
    Date.UTC(2022, 0, 3) + Math.floor(Math.random() * WINDOW_SPREAD_DAYS) * DAY_MS;
  const day = (i: number) => new Date(startMs + i * DAY_MS).toISOString().slice(0, 10);
  return { day, range: `from=${day(0)}&to=${day(WINDOW_DAYS - 1)}` };
}

/** Un domicilio del panel (canal «local») en ese día, con o sin pin. */
async function delivery(
  request: APIRequestContext,
  api: Api,
  dish: { id: string },
  day: string,
  i: number,
  withPin: boolean
): Promise<string> {
  const res = await api.rpc("create_order", {
    p_order: {
      customer_name: `zz e2e sectores ${i}`,
      customer_phone: `09${String(Date.now() + i).slice(-8)}`,
      order_type: "domicilio",
      address: "Av. de prueba e2e 789",
      payment_method: "efectivo",
      ...(withPin ? { location: { ...CARCELEN, source: "pin" } } : {}),
    },
    p_items: [{ menu_item_id: dish.id, quantity: 1 }],
  });
  expect(res.ok, JSON.stringify(res)).toBe(true);
  // D51: por la API solo cambia el estado; la fecha, con service_role.
  await patchOrdersAsService(request, `id=eq.${res.order_id}`, {
    created_at: `${day}T19:30:00-05:00`,
  });
  return res.order_id as string;
}

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

test("Marketing → Sectores con datos: chips, detalle del sector y un filtro que cambia el mapa", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  test.setTimeout(120_000);
  const api = await adminApi(request);
  const was = await switches(api);
  const { day, range } = randomWeek();
  // Un plato de prueba sin receta: con la carta sembrada, el stock lo rechazaba (F-105).
  const tag = `sectores ${Date.now()}`;
  const [dish] = await createTestDishes(request, tag, [DISH_PRICE]);
  test.skip(!dish, NO_SERVICE_REASON);
  const ids: string[] = [];
  await setModule(api, "module_mapa", true);
  // Sin el programa de clientes, el detalle lo dice (los invitados nunca cuentan).
  await setModule(api, "module_clientes", false);
  undo.push(async () => {
    for (const id of ids) await deleteTestOrders(request, `id=eq.${id}`);
    await deleteTestDishes(request, tag);
    await api.rpc("mkt_refresh_zone_stats", {});
    await setModule(api, "module_mapa", was.mapa);
    await setModule(api, "module_clientes", was.clientes);
  });

  // Tres domicilios del panel (canal «local») en Carcelén, de tres clientes.
  for (let i = 0; i < ORDERS; i++)
    ids.push(await delivery(request, api, dish, day(i), i, true));
  expect((await api.rpc("mkt_refresh_zone_stats", {})).ok).toBe(true);

  await loginAdmin(page);
  await page.goto(`${PATH}?${range}&metric=orders`);
  await expect(vis(page, "sectors-page")).toBeVisible();
  await expect(vis(page, "zone-map")).toBeVisible();
  await expect(vis(page, "zone-legend")).toContainText("Pedidos");
  await expect(vis(page, "zone-totals")).toContainText(`${ORDERS} pedidos`);
  await expect(vis(page, "sectors-notice")).toHaveCount(0);
  // Los filtros a la vista: el rango y la métrica, sin «Quitar filtros».
  await expect(vis(page, "chip-range")).toBeVisible();
  await expect(vis(page, "chip-metric")).toContainText("Pedidos");
  await expect(vis(page, "chips-clear")).toHaveCount(0);

  // El detalle del sector, al tocarlo en la comparativa.
  const row = vis(page, "zone-table").getByRole("button", { name: /Carcelén/ });
  await expect(row).toHaveAttribute("aria-expanded", "false");
  await row.click();
  const detail = vis(page, "zone-detail");
  await expect(detail).toBeVisible();
  await expect(row).toHaveAttribute("aria-expanded", "true");
  await expect(row).toHaveAttribute("aria-controls", "zone-detail");
  await expect(detail).toContainText("Carcelén");
  await expect(detail.getByTestId("zone-detail-orders")).toHaveText(String(ORDERS));
  await expect(detail.getByTestId("zone-detail-top-item")).toContainText(dish.name);
  await expect(detail.getByTestId("zone-detail-customers")).toHaveAttribute(
    "data-state",
    "off"
  );
  // «Cerrar» devuelve el foco a la fila que lo abrió; la fila también alterna.
  await detail.getByTestId("zone-detail-close").click();
  await expect(vis(page, "zone-detail")).toHaveCount(0);
  await expect(row).toBeFocused();
  await row.click();
  await expect(vis(page, "zone-detail")).toBeVisible();
  await row.click();
  await expect(vis(page, "zone-detail")).toHaveCount(0);
  await expect(row).toHaveAttribute("aria-expanded", "false");

  // Un filtro cambia el mapa: estos domicilios son del panel, no de la web.
  await page.goto(`${PATH}?${range}&metric=orders&channel=web`);
  await expect(vis(page, "chip-channel")).toContainText("Web");
  await expect(vis(page, "sectors-notice")).toHaveAttribute(
    "data-kind",
    "filtered_empty"
  );
  await expect(vis(page, "zone-map")).toHaveCount(0);
  await expect(vis(page, "zone-totals")).toContainText("0 pedidos");
  // «Quitar filtros» vuelve al mismo rango y la misma métrica, con el mapa.
  await vis(page, "chips-clear").click();
  await expect(page).not.toHaveURL(/channel=/);
  await expect(page).toHaveURL(/metric=orders/);
  await expect(vis(page, "zone-map")).toBeVisible();
  await expect(vis(page, "zone-totals")).toContainText(`${ORDERS} pedidos`);

  // El detalle sigue los filtros: el día del primer pedido deja a Carcelén
  // con uno solo, bajo la regla k; la comparativa (solo el rango) lo trae
  // igual, pero su detalle no da cifras.
  const firstWeekday = new Date(`${day(0)}T12:00:00Z`).getUTCDay();
  await page.goto(`${PATH}?${range}&metric=orders&weekday=${firstWeekday}`);
  await expect(vis(page, "sectors-notice")).toHaveAttribute("data-kind", "all_hidden");
  await vis(page, "zone-table")
    .getByRole("button", { name: /Carcelén/ })
    .click();
  await expect(vis(page, "zone-detail-hidden")).toBeVisible();
  await expect(vis(page, "zone-detail-orders")).toHaveCount(0);

  // Otra métrica desde la dirección: la leyenda cambia; una inválida se ignora.
  await page.goto(`${PATH}?${range}&metric=avg_ticket`);
  await expect(vis(page, "zone-legend")).toContainText("Ticket promedio");
  await expect(page.getByTestId("zone-metric").filter({ visible: true })).toHaveValue(
    "avg_ticket"
  );
  await page.goto(`${PATH}?${range}&metric=billing_id`);
  await expect(vis(page, "zone-legend")).toContainText("Ingreso");
  await expect(page.getByText(/error de nuestro lado/i)).toHaveCount(0);
});

test("Marketing → Sectores sin datos: un aviso que dice por qué y cómo se llena, no un mapa mudo", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  test.setTimeout(90_000);
  const api = await adminApi(request);
  const was = await switches(api);
  const ids: string[] = [];
  const tag = `sectores vacio ${Date.now()}`;
  undo.push(async () => {
    for (const id of ids) await deleteTestOrders(request, `id=eq.${id}`);
    await deleteTestDishes(request, tag);
    await setModule(api, "module_mapa", was.mapa);
  });

  await setModule(api, "module_mapa", false);
  await loginAdmin(page);
  await page.goto(`${PATH}?${EMPTY_RANGE}`);
  const notice = vis(page, "sectors-notice");
  await expect(notice).toHaveAttribute("data-kind", "module_off");
  await expect(notice).toContainText("El mapa de entregas está apagado");
  await expect(notice.getByTestId("notice-modules")).toHaveAttribute(
    "href",
    "/admin/configuracion/modulos"
  );
  await expect(vis(page, "zone-map")).toHaveCount(0);

  await setModule(api, "module_mapa", true);
  await page.goto(`${PATH}?${EMPTY_RANGE}`);
  await expect(vis(page, "sectors-notice")).toHaveAttribute("data-kind", "no_delivery");
  await expect(vis(page, "sectors-notice")).toContainText("Cómo se llena");
  await expect(vis(page, "zone-map")).toHaveCount(0);

  // Lo que pasaba en producción: domicilios sin pin. Con un filtro que el
  // domicilio cumple, la culpa sigue siendo la ubicación, no el filtro.
  const { day, range } = randomWeek();
  const [dish] = await createTestDishes(request, tag, [DISH_PRICE]);
  expect(dish, NO_SERVICE_REASON).toBeTruthy();
  ids.push(await delivery(request, api, dish, day(0), 0, false));
  await page.goto(`${PATH}?${range}`);
  await expect(vis(page, "sectors-notice")).toHaveAttribute("data-kind", "no_location");
  await page.goto(`${PATH}?${range}&channel=local`);
  await expect(vis(page, "sectors-notice")).toHaveAttribute("data-kind", "no_location");
  await expect(vis(page, "sectors-notice")).toContainText("ninguno con ubicación");
});

test("Marketing → Sectores: el plato viaja entre pestañas y se ve; la persona y el sector no filtran el mapa", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  test.setTimeout(90_000);
  const api = await adminApi(request);
  const dish = await simpleDish(api);
  const { range } = randomWeek();
  await loginAdmin(page);
  await page.goto(`${PATH}?${range}&item=${dish.id}&person=p:${ZERO}&zone=${ZERO}`);
  // El plato se ve en el chip y en la barra; la persona y el sector, en un aviso.
  await expect(vis(page, "chip-item")).toContainText(dish.name);
  const form = page.getByTestId("marketing-filters").filter({ visible: true });
  await expect(form.locator("#item")).toHaveValue(dish.id);
  await expect(form.locator("#person")).toHaveCount(0);
  await expect(form.locator("#zone")).toHaveCount(0);
  const ignored = vis(page, "chips-ignored");
  await expect(ignored).toContainText("no se filtra por persona");
  await expect(ignored).toContainText("no se filtra por sector");
  await expect(page.getByText(/error de nuestro lado/i)).toHaveCount(0);

  // Aplicar con otra fecha conserva el plato y suelta lo que el mapa no usa.
  await form.locator("#from").fill("2022-01-01");
  await form.getByRole("button", { name: "Aplicar" }).click();
  await expect(page).toHaveURL(/from=2022-01-01/);
  await expect(page).toHaveURL(new RegExp(`item=${dish.id}`));
  await expect(page).not.toHaveURL(/person=|zone=/);
  await expect(vis(page, "chips-ignored")).toHaveCount(0);

  // Un plato que la lista no trae (borrado, o la consulta falló) queda como
  // «Plato elegido» y aplicar no lo pierde sin avisar.
  await page.goto(`${PATH}?${range}&item=${ZERO}`);
  await expect(vis(page, "chip-item")).toContainText("ya no existe");
  const gone = page.getByTestId("marketing-filters").filter({ visible: true });
  await expect(gone.locator("#item")).toHaveValue(ZERO);
  await expect(gone.locator("#item option:checked")).toHaveText("Plato elegido");
  await gone.getByRole("button", { name: "Aplicar" }).click();
  await expect(page).toHaveURL(new RegExp(`item=${ZERO}`));
  await page.goto(`${PATH}?from=2022-01-01&to=2022-12-31&item=${dish.id}`);

  // En Platos el mismo plato filtra el ranking y se ve en la barra; aplicar lo conserva.
  await page.getByRole("link", { name: "Platos", exact: true }).click();
  await expect(page).toHaveURL(/\/admin\/marketing\/platos\?/);
  const platos = page.getByTestId("marketing-filters").filter({ visible: true });
  await expect(platos.locator("#item")).toHaveValue(dish.id);
  await platos.getByRole("button", { name: "Aplicar" }).click();
  await expect(page).toHaveURL(new RegExp(`/admin/marketing/platos\\?.*item=${dish.id}`));
  await expect(
    page.getByTestId("marketing-filters").filter({ visible: true }).locator("#item")
  ).toHaveValue(dish.id);
});
