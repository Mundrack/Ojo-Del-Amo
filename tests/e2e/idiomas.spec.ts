import { expect, test, type Page } from "@playwright/test";
import { LOCALE_NAMES, LOCALE_TAGS, LOCALES, type Locale } from "../../i18n/config";
import de from "../../messages/de.json";
import en from "../../messages/en.json";
import es from "../../messages/es.json";
import fr from "../../messages/fr.json";
import it from "../../messages/it.json";
import pt from "../../messages/pt.json";
import zh from "../../messages/zh.json";
import { deleteTestRows, HAS_ADMIN, loginAdmin, NO_ADMIN_REASON } from "./helpers";
import { undoList } from "./undo";

/** Lo que la carta muestra de cada idioma: el nombre de la lista de avisos y los alérgenos. */
type MenuTexts = { notices: string; allergens: Record<string, string> };
const menuTexts = (m: {
  menu: { notices: string };
  allergens: Record<string, string>;
}): MenuTexts => ({ notices: m.menu.notices, allergens: m.allergens });
const MENU_TEXTS: Record<Locale, MenuTexts> = {
  es: menuTexts(es),
  en: menuTexts(en),
  fr: menuTexts(fr),
  it: menuTexts(it),
  de: menuTexts(de),
  pt: menuTexts(pt),
  zh: menuTexts(zh),
};

/**
 * Traducción automática (H10, docs/20): ocho idiomas en la bolita, la CSP
 * del panel con lo que necesita el motor (la pública, sin Hugging Face), el
 * aviso de traducción automática en las páginas legales y la pantalla
 * Configuración → Idiomas. El modelo real no se descarga en la CI: el
 * motor se prueba con dobles en las unitarias.
 */
async function chooseLanguage(page: Page, name: string) {
  await page.getByRole("button", { name: "Idioma / Language" }).first().click();
  await page.getByRole("menuitemradio", { name }).click();
}

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

test("la CSP del panel admite WASM, workers y Hugging Face; la pública suma el mapa y Draco", async ({
  request,
}) => {
  const pub = (await request.get("/")).headers()["content-security-policy"] ?? "";
  // H29: la pública admite WASM para el decodificador Draco del visor 3D;
  // el motor de traducción (Hugging Face) sigue solo en el panel.
  expect(pub).toContain("'wasm-unsafe-eval'");
  expect(pub).not.toContain("huggingface");
  // H15b: la pública admite el mapa (OpenFreeMap y los workers de MapLibre).
  expect(pub).toContain("worker-src 'self' blob:");
  expect(pub).toContain("https://tiles.openfreemap.org");
  const admin =
    (await request.get("/admin/login", { maxRedirects: 0 })).headers()[
      "content-security-policy"
    ] ?? "";
  expect(admin).toContain("'wasm-unsafe-eval'");
  expect(admin).toContain("worker-src 'self' blob:");
  expect(admin).toContain("https://huggingface.co");
  expect(admin).toContain("frame-ancestors 'none'");
  // El runtime ONNX se sirve desde el mismo origen, en sus cuatro variantes
  // (transformers.js elige la asyncify dentro del worker).
  for (const variant of ["asyncify", "jsep", "jspi", ""]) {
    const name = `ort-wasm-simd-threaded${variant ? `.${variant}` : ""}`;
    expect((await request.get(`/ort/${name}.mjs`)).status(), name).toBe(200);
    expect((await request.head(`/ort/${name}.wasm`)).status(), name).toBe(200);
  }
  // El arranque del worker lleva la CSP del panel en las dos carpetas desde
  // las que puede servirse: `next start` usa `chunks/` y el adaptador de
  // Vercel `immutable/chunks/` (ahí se vio fallar en producción el
  // 2026-10-10). La regla de cabeceras aplica aunque el archivo no exista,
  // así que basta un nombre inventado; un chunk normal no la lleva.
  for (const dir of ["/_next/static/chunks", "/_next/static/immutable/chunks"]) {
    const worker = await request.head(`${dir}/turbopack-worker-prueba.js`);
    expect(worker.headers()["content-security-policy"], dir).toContain(
      "https://huggingface.co"
    );
    const normal = await request.head(`${dir}/prueba.js`);
    expect(normal.headers()["content-security-policy"], dir).not.toContain("huggingface");
  }
});

test("la bolita ofrece siete idiomas; en francés cambia la portada y lo legal avisa que es automático", async ({
  page,
}) => {
  await page.goto("/");
  await page.getByRole("button", { name: "Idioma / Language" }).first().click();
  await expect(page.getByRole("menuitemradio")).toHaveCount(7);
  await page.getByRole("menuitemradio", { name: "Français" }).click();
  await expect(page.locator("html")).toHaveAttribute("lang", "fr-FR");
  await expect(page.getByRole("heading", { level: 1 })).toContainText(
    fr.home.hero.title_1
  );

  await page.goto("/privacidad");
  await expect(page.getByTestId("auto-translated")).toBeVisible();

  await chooseLanguage(page, "Español");
  await expect(page.locator("html")).toHaveAttribute("lang", "es-EC");
  await page.goto("/privacidad");
  await expect(page.getByTestId("auto-translated")).toHaveCount(0);
});

test("Configuración → Idiomas lista los idiomas con su estado y ofrece traducir lo pendiente", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  await loginAdmin(page);
  await page.goto("/admin/configuracion/idiomas");
  const rows = page.getByTestId("language-row");
  await expect(rows).toHaveCount(7);
  await expect(rows.filter({ hasText: "Español" })).toContainText(/fuente/i);
  await expect(rows.filter({ hasText: "Français" })).toContainText(/automática/i);
  await expect(page.getByTestId("translate-pending")).toBeVisible();

  // El worker de traducción usa la CSP de su propio script (no la de la
  // página): sin la regla de next.config, en producción no podía descargar
  // los modelos (2026-10-10). Se comprueba el script y una petición real.
  const workerPromise = page.waitForEvent("worker", { timeout: 20_000 });
  await page.getByTestId("translate-pending").click();
  const worker = await workerPromise;
  const script = await request.get(worker.url().split("#")[0]);
  expect(script.headers()["content-security-policy"]).toContain("https://huggingface.co");
  const status = await worker.evaluate(() =>
    fetch("https://huggingface.co/Xenova/opus-mt-es-en/resolve/main/config.json").then(
      (r) => r.status,
      (e) => "ERR " + String(e)
    )
  );
  expect(status).toBe(200);
});

test("los doce alérgenos salen en la carta con su nombre revisado en los siete idiomas (F-48)", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  test.setTimeout(150_000);
  const dish = `Alérgenos e2e ${Date.now()}`;
  undo.push(async () => {
    await deleteTestRows(request, "menu_items", `name=eq.${encodeURIComponent(dish)}`);
  });

  // El dueño crea el plato con los doce desde el editor: guardar refresca la carta.
  await loginAdmin(page);
  await page.goto("/admin/menu");
  await page.getByRole("button", { name: /Nuevo plato/ }).click();
  await page.getByPlaceholder("Ej: Piña Lamb").fill(dish);
  await page.getByPlaceholder("0.00").fill("5");
  for (const name of Object.values(es.allergens))
    await page.getByRole("checkbox", { name, exact: true }).check();
  await page.getByRole("button", { name: "Crear plato" }).click();
  await expect(page.getByText("Plato creado")).toBeVisible({ timeout: 20_000 });

  for (const locale of LOCALES) {
    await page.goto("/menu");
    await chooseLanguage(page, LOCALE_NAMES[locale]);
    await expect(page.locator("html")).toHaveAttribute("lang", LOCALE_TAGS[locale]);
    await page.getByRole("searchbox").fill(dish);
    const card = page
      .locator("article")
      .filter({ has: page.getByRole("heading", { name: dish }) });
    const chips = card
      .getByRole("list", { name: MENU_TEXTS[locale].notices })
      .getByRole("listitem");
    await expect(chips).toHaveCount(Object.keys(es.allergens).length);
    const shown = (await chips.allTextContents()).map((text) => text.trim()).sort();
    expect(shown, locale).toEqual(
      Object.values(MENU_TEXTS[locale].allergens)
        .map((text) => text.trim())
        .sort()
    );
  }
});
