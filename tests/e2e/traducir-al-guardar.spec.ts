import { expect, test, type Page } from "@playwright/test";
import {
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  HAS_ADMIN,
  loginAdmin,
  NO_ADMIN_REASON,
  deleteTestRows,
  settle,
} from "./helpers";
import { undoList } from "./undo";

/**
 * Traducción al guardar el plato (fila 2.4, docs/20). El editor ya no
 * muestra los 24 campos de idioma: quedan plegados en «Ver o corregir
 * traducciones». En un equipo que no traduce guardar deja el plato
 * «traducción pendiente» en la base, avisa que se traducirá en una
 * computadora y no levanta el Web Worker: el modelo nunca se descarga.
 *
 * El equipo chico se simula de verdad (revisión TR-11): Playwright es un
 * navegador automatizado y eso solo ya bastaría para no traducir, así que la
 * prueba oculta `navigator.webdriver` y deja que decidan un núcleo y 1 GB de
 * memoria (`lib/translate/device.ts`). Si el criterio de núcleos o memoria
 * se rompiera, el panel levantaría el worker y la prueba fallaría.
 * Lo que quede si algo falla se borra por la API. Solo en la CI o en
 * `npm run ci:local` (Supabase local).
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
/** 6 idiomas distintos del español × nombre, descripción, combo y aviso. */
const TRANSLATION_FIELDS = 24;

/** El bloque más interno con el nombre y el botón «Eliminar». */
function rowOf(page: Page, name: string) {
  return page
    .locator("div")
    .filter({ has: page.getByText(name, { exact: true }) })
    .filter({ has: page.getByRole("button", { name: "Archivar" }) })
    .last();
}

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

test("los idiomas van plegados y, sin capacidad de traducir, el plato queda pendiente sin descargar el modelo", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL || !KEY, NO_ADMIN_REASON);
  test.setTimeout(120_000);
  // Un equipo chico que no parece automatizado: decide la capacidad, no
  // `navigator.webdriver` (lo que mira lib/translate/device.ts).
  await page.addInitScript(() => {
    Object.defineProperty(Navigator.prototype, "webdriver", { get: () => false });
    Object.defineProperty(Navigator.prototype, "hardwareConcurrency", { get: () => 1 });
    Object.defineProperty(Navigator.prototype, "deviceMemory", { get: () => 1 });
  });
  let workers = 0;
  page.on("worker", () => {
    workers += 1;
  });
  const login = await request.post(`${URL}/auth/v1/token?grant_type=password`, {
    headers: { apikey: KEY, "Content-Type": "application/json" },
    data: { email: ADMIN_EMAIL, password: ADMIN_PASSWORD },
  });
  const token = (await login.json()).access_token as string;
  const headers = { apikey: KEY, Authorization: `Bearer ${token}` };
  const dish = `e2e-traducir ${Date.now()}`;

  undo.push(async () => {
    await deleteTestRows(request, "menu_items", `name=eq.${encodeURIComponent(dish)}`);
  });

  await loginAdmin(page);
  await page.goto("/admin/menu");
  await page.getByRole("button", { name: /Nuevo plato/ }).click();
  await page.getByPlaceholder("Ej: Piña Lamb").fill(dish);
  await page
    .getByPlaceholder("Ingredientes principales, particularidades...")
    .fill("Cordero con piña a la parrilla");
  await page.getByPlaceholder("0.00").first().fill("9.5");

  // Los campos de idioma no se ven; el plegable sí, y al abrirlo están los 24.
  const panel = page.getByTestId("translations-panel");
  const summary = panel.getByText("Ver o corregir traducciones");
  const fields = page.getByTestId("translation-field");
  await expect(summary).toBeVisible();
  await expect(fields.first()).toBeHidden();
  await summary.click();
  await expect(fields).toHaveCount(TRANSLATION_FIELDS);
  await expect(fields.first()).toBeVisible();
  await summary.click();
  await expect(fields.first()).toBeHidden();

  await page.getByRole("button", { name: "Crear plato" }).click();
  await expect(page.getByText("Plato creado")).toBeVisible();
  await expect(
    page.getByText(/se traducirá cuando abras el panel en una computadora/)
  ).toBeVisible();

  // La base lo dejó pendiente y sin traducciones; la lista lo marca.
  const saved = await request.get(
    `${URL}/rest/v1/menu_items?name=eq.${encodeURIComponent(dish)}&select=translation_pending,translations,translations_auto`,
    { headers }
  );
  expect(await saved.json()).toEqual([
    { translation_pending: true, translations: {}, translations_auto: {} },
  ]);
  await expect(rowOf(page, dish).getByTestId("translation-pending")).toBeVisible();

  // Volver a abrir el panel en este equipo tampoco traduce: sin aviso y sin worker.
  await page.goto("/admin/menu");
  // Se espera a la red quieta a propósito (docs/43 §5): lo que se comprueba es
  // que algo *no* pasa. La pasada de pendientes arranca en un
  // requestIdleCallback después de hidratar y lo primero que hace es bajar su
  // módulo; no hay un estado que esperar.
  await settle(page);
  await page.waitForLoadState("networkidle");
  await expect(rowOf(page, dish).getByTestId("translation-pending")).toBeVisible();
  await expect(page.getByTestId("dish-translation-status")).toHaveCount(0);
  expect(workers).toBe(0);
});
