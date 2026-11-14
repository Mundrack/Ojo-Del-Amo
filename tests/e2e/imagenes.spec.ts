import { randomUUID } from "node:crypto";
import { expect, test, type APIRequestContext, type Page } from "@playwright/test";
import { HAS_ADMIN, loginAdmin, NO_ADMIN_REASON, serviceRoleToken } from "./helpers";
import { undoList } from "./undo";

/**
 * Fotos de platos (H05b, R17): cargar una imagen en un plato, verla en la
 * carta, reemplazarla y comprobar que la anterior se borró del bucket. Corre
 * contra el Supabase local de la CI. Al terminar deja el plato como estaba
 * (F-72): la foto de antes vuelve a subirse y la de la prueba se borra.
 */
const DISH = "Rack de Cordero";
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const PUBLIC_PREFIX = "/storage/v1/object/public/menu-images/";

type DishPhoto = { id: string; url: string | null; bytes: Buffer | null; type: string };

function serviceHeaders(): Record<string, string> {
  const token = serviceRoleToken() ?? "";
  return { apikey: token, Authorization: `Bearer ${token}` };
}

/** La foto del plato antes de la prueba (sus bytes: la prueba la borra del bucket). */
async function keepDishPhoto(request: APIRequestContext): Promise<DishPhoto> {
  const rows = (await (
    await request.get(
      `${URL}/rest/v1/menu_items?select=id,image_url&name=eq.${encodeURIComponent(DISH)}`,
      { headers: serviceHeaders() }
    )
  ).json()) as { id: string; image_url: string | null }[];
  const row = rows[0];
  expect(row, `el plato «${DISH}» de la semilla`).toBeTruthy();
  if (!row.image_url) return { id: row.id, url: null, bytes: null, type: "" };
  const photo = await request.get(row.image_url);
  if (!photo.ok()) return { id: row.id, url: null, bytes: null, type: "" };
  return {
    id: row.id,
    url: row.image_url,
    bytes: await photo.body(),
    type: photo.headers()["content-type"] ?? "image/webp",
  };
}

/** Borra la foto que dejó la prueba y vuelve a poner la de antes (o ninguna). */
async function restoreDishPhoto(request: APIRequestContext, before: DishPhoto) {
  const headers = serviceHeaders();
  const [now] = (await (
    await request.get(`${URL}/rest/v1/menu_items?select=image_url&id=eq.${before.id}`, {
      headers,
    })
  ).json()) as { image_url: string | null }[];
  const left = now?.image_url;
  if (left && left !== before.url && left.includes(PUBLIC_PREFIX)) {
    const path = left.slice(left.indexOf(PUBLIC_PREFIX) + PUBLIC_PREFIX.length);
    await request.delete(`${URL}/storage/v1/object/menu-images/${path}`, { headers });
  }
  let url: string | null = null;
  if (before.bytes) {
    const path = `platos/${randomUUID()}.webp`;
    const put = await request.post(`${URL}/storage/v1/object/menu-images/${path}`, {
      headers: { ...headers, "Content-Type": before.type },
      data: before.bytes,
    });
    if (put.ok()) url = `${URL}${PUBLIC_PREFIX}${path}`;
  }
  await request.patch(`${URL}/rest/v1/menu_items?id=eq.${before.id}`, {
    headers: { ...headers, "Content-Type": "application/json" },
    data: { image_url: url },
  });
}
// PNG de 1×1: el navegador lo achica y lo pasa a WebP antes de subirlo.
const PNG = Buffer.from(
  "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==",
  "base64"
);

/** Abre «Editar plato», carga una foto, guarda y devuelve la URL pública nueva. */
async function uploadDishPhoto(page: Page): Promise<string> {
  await page.goto("/admin/menu");
  const row = page
    .getByTestId("menu-item-row")
    .filter({ has: page.getByText(DISH, { exact: true }) })
    .first();
  await row.getByRole("button", { name: "Editar" }).first().click();
  await page.getByTestId("image-input").setInputFiles({
    name: "plato.png",
    mimeType: "image/png",
    buffer: PNG,
  });
  await expect(page.getByText(/Imagen cargada/).first()).toBeVisible({ timeout: 20_000 });
  const url = await page.getByLabel("URL manual (avanzado)").inputValue();
  expect(url).toContain("/storage/v1/object/public/menu-images/platos/");
  await page.getByRole("button", { name: "Guardar cambios" }).click();
  await expect(page.getByText("Plato actualizado").first()).toBeVisible({
    timeout: 20_000,
  });
  return url;
}

/**
 * D113: la foto de antes, para volver a ponerla también si la prueba se pasa
 * de tiempo (el finally no alcanza a correr; afterAll sí, como en
 * avisos-push.spec.ts, F-57). En la base del dueño quedó el cuadrito azul.
 */
let before: DishPhoto | null = null;

test.afterAll(async ({ request }) => {
  if (before) await restoreDishPhoto(request, before);
  before = null;
});

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

test("cargar, ver y reemplazar la foto de un plato", async ({ page, request }) => {
  test.skip(!HAS_ADMIN || !URL || !serviceRoleToken(), NO_ADMIN_REASON);
  before = await keepDishPhoto(request);
  undo.push(async () => {
    if (before) await restoreDishPhoto(request, before);
    before = null;
  });

  await loginAdmin(page);

  const first = await uploadDishPhoto(page);
  await page.goto("/menu");
  const img = page.getByRole("img", { name: DISH }).first();
  await expect(img).toHaveAttribute("src", /menu-images/);

  const second = await uploadDishPhoto(page);
  expect(second).not.toBe(first);
  // La foto anterior se borró del bucket al guardar.
  await expect
    .poll(async () => (await page.request.get(first)).status())
    .toBeGreaterThanOrEqual(400);
  expect((await page.request.get(second)).status()).toBe(200);
});
