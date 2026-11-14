import { expect, test } from "@playwright/test";
import {
  addDish,
  confirmOrder,
  fillContact,
  finalConsumer,
  openDish,
  payWith,
  pickTable,
  startOrder,
} from "./guided";
import {
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  HAS_ADMIN,
  loginAdmin,
  NO_ADMIN_REASON,
  serviceRoleToken,
} from "./helpers";

/**
 * Personalización por ingredientes (H28, docs/14): el admin le pone a un
 * plato de prueba una lechuga que se quita y un huevo que se agrega por
 * 1,00, enciende el módulo, y un invitado pide sin lechuga y con huevo: el
 * total sale del servidor y el seguimiento muestra los cambios. Al final se
 * apaga el módulo y se borra el plato. Solo en la CI (Supabase local).
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
const DISH = `Burger e2e ${Date.now()}`;
/** El invitado que pide el plato; su pedido se borra al final. */
const GUEST = "Prueba e2e personalización";
const PRICE = 8;
const EGG = 1;
/** $9,00 en español, $9.00 en inglés: la moneda sale de Intl. */
const PRICE_RE = /\$\s?9[.,]00/;
let adminToken = "";
/** Cómo estaba el módulo antes de la prueba: se deja igual (F-73). */
let personalizacionBefore = false;

async function api(path: string, body: unknown) {
  return fetch(`${URL}${path}`, {
    method: "POST",
    headers: {
      apikey: KEY,
      Authorization: `Bearer ${adminToken}`,
      "Content-Type": "application/json",
      Prefer: "return=representation",
    },
    body: JSON.stringify(body),
  });
}

async function loginByApi() {
  const res = await fetch(`${URL}/auth/v1/token?grant_type=password`, {
    method: "POST",
    headers: { apikey: KEY, "Content-Type": "application/json" },
    body: JSON.stringify({ email: ADMIN_EMAIL, password: ADMIN_PASSWORD }),
  });
  adminToken = (await res.json()).access_token ?? "";
  const switches = await fetch(`${URL}/rest/v1/rpc/get_module_switches`, {
    method: "POST",
    headers: { apikey: KEY, "Content-Type": "application/json" },
    body: "{}",
  });
  personalizacionBefore =
    ((await switches.json()) as { data?: Record<string, boolean> }).data
      ?.module_personalizacion === true;
}

async function cleanupByApi() {
  if (!adminToken) return;
  await api("/rest/v1/rpc/set_module_switch", {
    p_key: "module_personalizacion",
    p_enabled: personalizacionBefore,
  });
  // R6b: el dueño ya no borra platos por la API; la limpieza va con service_role.
  // Primero el pedido del invitado, que si no quedaba en la base local (F-105).
  const service = serviceRoleToken();
  if (!service) return;
  const headers = { apikey: KEY, Authorization: `Bearer ${service}` };
  await fetch(`${URL}/rest/v1/orders?customer_name=eq.${encodeURIComponent(GUEST)}`, {
    method: "DELETE",
    headers,
  });
  await fetch(`${URL}/rest/v1/menu_items?name=eq.${encodeURIComponent(DISH)}`, {
    method: "DELETE",
    headers,
  });
}

test.afterAll(async () => {
  if (HAS_ADMIN && URL && KEY) await cleanupByApi();
});

test("sin lechuga y con huevo: el precio sale del servidor y cocina ve los cambios", async ({
  page,
  browser,
}) => {
  test.skip(!HAS_ADMIN || !URL || !KEY, NO_ADMIN_REASON);
  test.setTimeout(150_000);
  await loginByApi();
  expect(adminToken).not.toBe("");

  // 1) El admin crea el plato con sus ingredientes desde el editor.
  await loginAdmin(page);
  await page.goto("/admin/menu");
  await page.getByRole("button", { name: /Nuevo plato/ }).click();
  await page.getByPlaceholder("Ej: Piña Lamb").fill(DISH);
  await page.getByPlaceholder("0.00").fill(String(PRICE));
  const editor = page.getByTestId("components-editor");
  await editor.getByRole("button", { name: "Agregar ingrediente" }).click();
  const rows = editor.getByTestId("component-row");
  await rows
    .nth(0)
    .getByRole("textbox", { name: "Nombre del ingrediente" })
    .fill("Lechuga");
  await editor.getByRole("button", { name: "Agregar ingrediente" }).click();
  await rows
    .nth(1)
    .getByRole("textbox", { name: "Nombre del ingrediente" })
    .fill("Huevo");
  await rows.nth(1).getByLabel("Viene incluido").uncheck();
  await rows.nth(1).getByLabel("Se puede agregar").check();
  await rows.nth(1).getByLabel("Precio extra").fill(String(EGG));
  await page.getByRole("button", { name: "Crear plato" }).click();
  await expect(page.getByText("Plato creado")).toBeVisible({ timeout: 20_000 });

  // 2) El módulo se enciende por la API del dueño (Configuración → Módulos lo hace igual).
  const switched = await api("/rest/v1/rpc/set_module_switch", {
    p_key: "module_personalizacion",
    p_enabled: true,
  });
  expect(switched.ok).toBe(true);

  // 3) Un invitado pide sin lechuga y con huevo, por el pedido guiado (6.1).
  const context = await browser.newContext({ locale: "es-EC" });
  const guest = await context.newPage();
  await startOrder(guest, "restaurante");
  await pickTable(guest, 3);
  await openDish(guest, DISH);
  const ingredients = guest.getByTestId("guided-ingredients");
  await expect(ingredients).toBeVisible();
  await ingredients
    .locator('[data-component="Lechuga"]')
    .getByRole("button", { name: "Menos Lechuga" })
    .click();
  await ingredients
    .locator('[data-component="Huevo"]')
    .getByRole("button", { name: "Agregar" })
    .click();
  await expect(guest.getByText(PRICE_RE).first()).toBeVisible();
  await addDish(guest);
  await expect(guest.getByTestId("cart-modifiers").first()).toContainText(
    "sin Lechuga · + Huevo"
  );
  await payWith(guest, "Efectivo");
  await finalConsumer(guest);
  await fillContact(guest, GUEST, `09${String(Date.now()).slice(-8)}`);
  await confirmOrder(guest);
  // El seguimiento trae el total del servidor y los cambios guardados por la base.
  await expect(guest.getByText("sin Lechuga · + Huevo")).toBeVisible({ timeout: 20_000 });
  await expect(guest.getByText(PRICE_RE).first()).toBeVisible();
  await context.close();

  // 4) Cocina ve los cambios en la tarjeta del pedido.
  await page.goto("/admin/ordenes");
  await expect(page.getByText("sin Lechuga · + Huevo").first()).toBeVisible({
    timeout: 20_000,
  });
});
