import {
  expect,
  test,
  type APIRequestContext,
  type Browser,
  type Page,
} from "@playwright/test";
import { openDish, pickTable, startOrder } from "./guided";
import {
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  HAS_ADMIN,
  loginAdmin,
  moduleIsOn,
  NO_ADMIN_REASON,
  deleteTestRows,
} from "./helpers";

/**
 * Visor 3D (H29, docs/14) en la pantalla del plato del pedido guiado (6.2).
 * Cada plato de prueba se crea por la API del dueño y su modelo se sube desde
 * el editor del plato (el camino real, que además lee el GLB y renueva la
 * carta en caché):
 * - una hamburguesa por capas (`scripts/crear-glb-de-prueba.mjs`): el visor
 *   carga, «Separar ingredientes» despieza, quitar un ingrediente esconde su
 *   capa, con movimiento reducido la vista despiezada sale estática y el
 *   decodificador Draco carga con la CSP pública;
 * - un plato servido (5.2, `--servido`): la opción elegida muestra su parte,
 *   lo agregado con «Agrégale» va a una ranura con el kit de porciones, y
 *   la foto y el 3D se alternan;
 * - una hamburguesa sin modelo: las capas en 2D (5.3) se separan y se juntan.
 * Solo en la CI o con `pruebas@local.test` (Supabase local); deja los
 * módulos como estaban (F-73) y borra sus platos y modelos al final.
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
const STAMP = Date.now();
const BURGER = `Burger 3D e2e ${STAMP}`;
const SERVED = `Plato servido 3D e2e ${STAMP}`;
const FLAT = `Burger 2D e2e ${STAMP}`;
const KIT = "/modelos/kit-porciones.glb";
/** Ingredientes con capa: el pan de arriba hace que el plato se dibuje por capas (5.3). */
const BURGER_PARTS = [
  {
    name: "Pan de arriba",
    layer_key: "pan_arriba",
    default_included: true,
    removable: true,
  },
  { name: "Carne", layer_key: "carne", default_included: true, removable: false },
];
let token = "";
const dishIds: string[] = [];
/** Cómo estaba el módulo antes de la prueba: se deja igual (F-73). */
let personalizacionBefore: boolean | null = null;

function headers() {
  return {
    apikey: KEY,
    Authorization: `Bearer ${token}`,
    "Content-Type": "application/json",
  };
}

/** La sesión del dueño de las pruebas por la API y el módulo encendido (se devuelve al final). */
async function prepare(request: APIRequestContext) {
  if (token) return;
  const login = await request.post(`${URL}/auth/v1/token?grant_type=password`, {
    headers: { apikey: KEY, "Content-Type": "application/json" },
    data: { email: ADMIN_EMAIL, password: ADMIN_PASSWORD },
  });
  token = (await login.json()).access_token ?? "";
  personalizacionBefore = await moduleIsOn(request, "module_personalizacion");
  await request.post(`${URL}/rest/v1/rpc/set_module_switch`, {
    headers: headers(),
    data: { p_key: "module_personalizacion", p_enabled: true },
  });
}

/** Un plato de la carta normal con sus ingredientes; devuelve su id. */
async function createDish(
  request: APIRequestContext,
  fields: Record<string, unknown>,
  components: typeof BURGER_PARTS = []
): Promise<string> {
  // Una categoría de la carta normal (6.1: ni de «Agrégale» ni solo para reservas).
  const cat = await request.get(
    `${URL}/rest/v1/menu_categories?select=key&is_addon=eq.false&reservation_only=eq.false&order=sort_order&limit=1`,
    { headers: headers() }
  );
  const category = (await cat.json())[0]?.key ?? "especialidades";
  const dish = await request.post(`${URL}/rest/v1/menu_items`, {
    headers: { ...headers(), Prefer: "return=representation" },
    data: { category, price: 9, is_active: true, sort_order: 997, ...fields },
  });
  const id: string = (await dish.json())[0]?.id ?? "";
  expect(id).not.toBe("");
  dishIds.push(id);
  if (components.length > 0) {
    const comps = await request.post(`${URL}/rest/v1/rpc/save_menu_item_components`, {
      headers: headers(),
      data: { p: { menu_item_id: id, components } },
    });
    expect((await comps.json()).ok).toBe(true);
  }
  return id;
}

/** El dueño sube el GLB desde «Modelo 3D» del editor del plato; el panel lo revisa y no avisa nada. */
async function uploadModel(browser: Browser, dish: string, glb: string) {
  const page = await browser.newPage();
  await loginAdmin(page);
  await page.goto("/admin/menu");
  await page
    .getByTestId("menu-item-row")
    .filter({ hasText: dish })
    .first()
    .getByRole("button", { name: "Editar" })
    .click();
  const upload = page.getByTestId("model-upload");
  await expect(upload).toBeVisible();
  await upload.locator('input[type="file"]').setInputFiles(glb);
  await expect(page.getByText("Modelo subido.")).toBeVisible({ timeout: 20_000 });
  // 5.2: el GLB se leyó antes de subirlo; los dos de prueba traen sus partes.
  await expect(upload.getByTestId("model-warnings")).toHaveCount(0);
  await page.close();
}

async function cleanup(request: APIRequestContext) {
  if (!token) return;
  if (personalizacionBefore !== null) {
    await request.post(`${URL}/rest/v1/rpc/set_module_switch`, {
      headers: headers(),
      data: { p_key: "module_personalizacion", p_enabled: personalizacionBefore },
    });
  }
  for (const id of dishIds.splice(0)) {
    const row = await request.get(
      `${URL}/rest/v1/menu_item_models?menu_item_id=eq.${id}&select=path`,
      { headers: headers() }
    );
    const path: string | undefined = (await row.json())[0]?.path;
    await deleteTestRows(request, "menu_items", `id=eq.${id}`);
    if (path)
      await request.delete(`${URL}/storage/v1/object/menu-models/${path}`, {
        headers: headers(),
      });
  }
}

/** Abre un plato como invitado (pedido guiado, 6.1) y devuelve el visor (o la vista 2D). */
/**
 * Lote 6 (r4): sin WebGL el visor cae a su respaldo en HTML; la prueba lo
 * comprueba y sale como saltada, no como pasada (antes hacía `return` y
 * quedaba en verde sin probar el 3D).
 */
const NO_WEBGL_REASON =
  "Sin WebGL en este navegador: el visor cayó a su respaldo en HTML (comprobado); el 3D no se probó.";

async function openTestDish(page: Page, dish: string) {
  await startOrder(page, "restaurante");
  await pickTable(page, 3);
  await openDish(page, dish);
  const viewer = page.getByTestId("dish-viewer");
  const fallback = page.getByTestId("viewer-fallback");
  await expect(viewer.or(fallback)).toBeVisible({ timeout: 20_000 });
  return { viewer, fallback };
}

test.describe.configure({ mode: "serial" });

test.beforeAll(async ({ browser, request }) => {
  test.skip(!HAS_ADMIN || !URL || !KEY, NO_ADMIN_REASON);
  test.setTimeout(180_000);
  await prepare(request);
  await createDish(request, { name: BURGER }, BURGER_PARTS);
  await createDish(request, {
    name: SERVED,
    variant_title: "Papas",
    variants: [
      { key: "cocinadas", label: "Papas cocinadas", price: 9 },
      { key: "fritas", label: "Papas fritas", price: 9 },
    ],
    // Una foto que no existe: basta con que el plato tenga una para ofrecer «Ver la foto».
    image_url: `${URL}/storage/v1/object/public/menu-images/e2e/sin-foto-${STAMP}.webp`,
  });
  await createDish(request, { name: FLAT }, BURGER_PARTS);
  await uploadModel(browser, BURGER, "tests/fixtures/hamburguesa.glb");
  await uploadModel(browser, SERVED, "tests/fixtures/plato-servido.glb");
});

test.afterAll(async ({ request }) => {
  await cleanup(request);
});

test("hamburguesa: carga el modelo, separa, esconde la capa del ingrediente quitado y Draco pasa la CSP", async ({
  page,
}) => {
  const violations: string[] = [];
  page.on("console", (m) => {
    if (m.text().includes("Content Security Policy")) violations.push(m.text());
  });
  const { viewer, fallback } = await openTestDish(page, BURGER);
  if (await fallback.isVisible()) {
    // Sin WebGL: la información está en HTML y nada se rompe.
    await expect(page.getByTestId("guided-ingredients")).toBeVisible();
    test.skip(true, NO_WEBGL_REASON);
  }
  await expect(viewer.locator("canvas")).toBeVisible({ timeout: 20_000 });
  await expect(viewer).toHaveAttribute("data-exploded", "false");
  await page.getByRole("button", { name: "Separar ingredientes" }).click();
  await expect(viewer).toHaveAttribute("data-exploded", "true");
  await expect(page.getByRole("button", { name: "Juntar" })).toBeVisible();
  await page
    .getByTestId("guided-ingredients")
    .locator('[data-component="Pan de arriba"]')
    .getByRole("button", { name: "Menos Pan de arriba" })
    .click();
  await expect(viewer).toHaveAttribute("data-hidden-layers", "pan_arriba");
  expect(violations).toEqual([]);
});

test("hamburguesa: con movimiento reducido la vista despiezada es estática", async ({
  browser,
}) => {
  const context = await browser.newContext({
    reducedMotion: "reduce",
    locale: "es-EC",
  });
  const page = await context.newPage();
  const { viewer, fallback } = await openTestDish(page, BURGER);
  if (await fallback.isVisible()) {
    await context.close();
    test.skip(true, NO_WEBGL_REASON);
  }
  await expect(viewer).toHaveAttribute("data-reduced-motion", "true");
  await expect(viewer).toHaveAttribute("data-exploded", "true");
  await expect(page.getByRole("button", { name: "Separar ingredientes" })).toHaveCount(0);
  await context.close();
});

test("plato servido: la opción muestra su parte, «Agrégale» va a una ranura y la foto se alterna con el 3D", async ({
  page,
}) => {
  const { viewer, fallback } = await openTestDish(page, SERVED);
  if (await fallback.isVisible()) {
    await expect(page.getByTestId("guided-variant").first()).toBeVisible();
    test.skip(true, NO_WEBGL_REASON);
  }
  // La primera opción viene elegida; elegir otra cambia la parte que se ve.
  await expect(viewer).toHaveAttribute("data-variant", "cocinadas");
  await page.getByTestId("guided-variant").filter({ hasText: "Papas fritas" }).click();
  await expect(viewer).toHaveAttribute("data-variant", "fritas");

  // Lo agregado baja el kit de porciones (mismo origen) y ocupa una ranura.
  await expect(viewer).toHaveAttribute("data-portions", "");
  const kit = page.waitForResponse((r) => new globalThis.URL(r.url()).pathname === KIT);
  await page.getByTestId("guided-addon").filter({ hasText: "Arroz" }).first().click();
  await expect(viewer).toHaveAttribute("data-portions", "arroz");
  expect((await kit).status()).toBe(200);

  // Con foto, se alterna: «Ver la foto» quita el 3D y «Ver en 3D» lo devuelve.
  await page.getByTestId("guided-show-photo").click();
  await expect(viewer).toBeHidden();
  await expect(page.getByTestId("guided-explode")).toHaveCount(0);
  await page.getByTestId("guided-show-3d").click();
  await expect(page.getByTestId("dish-viewer")).toBeVisible();
  await expect(page.getByTestId("dish-viewer")).toHaveAttribute("data-portions", "arroz");
});

test("sin modelo: las capas en 2D se separan y se juntan (5.3)", async ({ page }) => {
  await startOrder(page, "restaurante");
  await pickTable(page, 3);
  await openDish(page, FLAT);
  await expect(page.getByTestId("dish-viewer")).toHaveCount(0);
  const toggle = page.getByTestId("guided-explode");
  await expect(toggle).toHaveText("Separar ingredientes");
  await expect(toggle).toHaveAttribute("aria-pressed", "false");
  await toggle.click();
  await expect(toggle).toHaveText("Juntar");
  await expect(toggle).toHaveAttribute("aria-pressed", "true");
});
