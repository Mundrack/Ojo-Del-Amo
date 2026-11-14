import { expect, test } from "@playwright/test";
import { LOCALE_COOKIE } from "../../i18n/config";
import {
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  deleteTestRows,
  HAS_ADMIN,
  loginAdmin,
  NO_ADMIN_REASON,
  serviceRoleToken,
} from "./helpers";
import { undoList } from "./undo";

/**
 * La traducción en el servidor (B7.8, docs/20): el dueño la enciende en
 * Configuración → Idiomas (con confirmación), guarda un plato y el editor
 * avisa que lo traduce el servidor; «Traducir ahora» llama a la Edge Function
 * `translate` (en la pila local, con el traductor simulado: «(fr) …») y la
 * carta en francés muestra la descripción traducida. Al final el motor
 * vuelve a como estaba y lo creado se borra por la API. Solo en la CI o en
 * `npm run ci:local` (Supabase local, con las funciones servidas).
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

test("con la traducción en el servidor, guardar un plato y «Traducir ahora» dejan la carta en francés traducida", async ({
  page,
  request,
  baseURL,
}) => {
  test.skip(!HAS_ADMIN || !URL || !KEY || !serviceRoleToken(), NO_ADMIN_REASON);
  test.setTimeout(180_000);
  const login = await request.post(`${URL}/auth/v1/token?grant_type=password`, {
    headers: { apikey: KEY, "Content-Type": "application/json" },
    data: { email: ADMIN_EMAIL, password: ADMIN_PASSWORD },
  });
  const token = (await login.json()).access_token as string;
  const owner = { apikey: KEY, Authorization: `Bearer ${token}` };
  const service = { apikey: KEY, Authorization: `Bearer ${serviceRoleToken()}` };
  const before = await request.get(
    `${URL}/rest/v1/app_settings?key=eq.translation_engine&select=value`,
    { headers: owner }
  );
  const engineBefore = ((await before.json()) as { value: string }[])[0]?.value;
  const since = new Date(Date.now() - 5000).toISOString();
  const dish = `e2e-servidor ${Date.now()}`;
  const description = "Seco de chivo con maduro y aguacate";

  undo.push(async () => {
    await page
      .context()
      .addCookies([
        { name: LOCALE_COOKIE, value: "es", url: baseURL ?? "http://localhost:3000" },
      ]);
    await request.post(`${URL}/rest/v1/rpc/set_app_setting`, {
      headers: { ...owner, "Content-Type": "application/json" },
      data: { p_key: "translation_engine", p_value: engineBefore ?? "browser_free" },
    });
    if (engineBefore === undefined)
      await deleteTestRows(request, "app_settings", "key=eq.translation_engine");
    await deleteTestRows(
      request,
      "translation_jobs",
      `created_at=gte.${encodeURIComponent(since)}`
    );
    await deleteTestRows(request, "menu_items", `name=eq.${encodeURIComponent(dish)}`);
  });

  await loginAdmin(page);
  await page.goto("/admin/configuracion/idiomas");
  const card = page.getByTestId("server-translation");
  await expect(card.getByTestId("server-translation-state")).toContainText("Apagada");
  await card.getByTestId("server-translation-toggle").click();
  await page.getByRole("alertdialog").getByRole("button", { name: "Encender" }).click();
  await expect(card.getByTestId("server-translation-state")).toContainText("Encendida");
  // Lo que el encendido encoló de la carta del dueño no se traduce en la prueba.
  await request.patch(`${URL}/rest/v1/translation_jobs?status=eq.pending`, {
    headers: { ...service, "Content-Type": "application/json" },
    data: { status: "skipped" },
  });

  await page.goto("/admin/menu");
  await page.getByRole("button", { name: /Nuevo plato/ }).click();
  await page.getByPlaceholder("Ej: Piña Lamb").fill(dish);
  await page
    .getByPlaceholder("Ingredientes principales, particularidades...")
    .fill(description);
  await page.getByPlaceholder("0.00").first().fill("9.5");
  await page.getByRole("button", { name: "Crear plato" }).click();
  await expect(page.getByText("Plato creado")).toBeVisible();
  await expect(page.getByText(/se traduce en el servidor/)).toBeVisible();

  await page.goto("/admin/configuracion/idiomas");
  await expect(card.getByTestId("server-translation-queue")).toContainText(
    "En la cola: 1"
  );
  await card.getByTestId("server-translation-now").click();
  await expect(page.getByText("1 texto traducido.")).toBeVisible();

  const saved = await request.get(
    `${URL}/rest/v1/menu_items?name=eq.${encodeURIComponent(dish)}&select=translation_pending,translations`,
    { headers: owner }
  );
  const [row] = (await saved.json()) as {
    translation_pending: boolean;
    translations: Record<string, { description?: string }>;
  }[];
  expect(row.translation_pending).toBe(false);
  expect(row.translations.fr?.description).toBe(`(fr) ${description}`);

  await page
    .context()
    .addCookies([
      { name: LOCALE_COOKIE, value: "fr", url: baseURL ?? "http://localhost:3000" },
    ]);
  await page.goto("/menu");
  // La copia oculta del streaming de React también trae el texto: la que se ve.
  await expect(
    page.getByText(`(fr) ${description}`).filter({ visible: true }).first()
  ).toBeVisible();
});
