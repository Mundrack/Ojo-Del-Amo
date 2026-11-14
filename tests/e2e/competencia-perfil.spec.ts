import { expect, test } from "@playwright/test";
import {
  deleteTestRows,
  HAS_ADMIN,
  loginAdmin,
  NO_ADMIN_REASON,
  settle,
} from "./helpers";
import { undoList } from "./undo";

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

/**
 * Las fichas de la competencia (D87): en Marketing → Competencia el dueño
 * agrega una cuenta, llena su ficha (sector, cocina, rango, rating con su
 * fuente) y la guarda por la RPC; el navegador avisa una fecha futura antes
 * de mandar; el informe para imprimir muestra la ficha, el tablero del
 * rango y el botón de imprimir, sin la cabecera del módulo. Solo en la CI
 * (Supabase local). Limpieza con service_role: borrar la cuenta borra su
 * ficha (on delete cascade).
 */
test("ficha de un competidor: guardar, aviso de fecha futura e informe imprimible", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  test.setTimeout(90_000);
  const stamp = Date.now();
  const name = `Ficha e2e ${stamp}`;
  await loginAdmin(page);
  await page.goto("/admin/marketing/competencia");
  await settle(page);
  await page.getByLabel("Nombre").fill(name);
  await page.getByLabel("Usuario").fill(`ficha_e2e_${stamp}`);
  await page.getByRole("button", { name: "Agregar cuenta" }).click();
  await expect(page.getByText(`${name} quedó guardada`)).toBeVisible();

  undo.push(async () => {
    await deleteTestRows(request, "competitors", `name=eq.${encodeURIComponent(name)}`);
  });

  const row = page.getByTestId("competitor-profile-row").filter({ hasText: name });
  await expect(row).toContainText("Sin ficha todavía");
  await row.getByTestId("competitor-profile-open").click();
  const form = row.getByTestId("competitor-profile-form");
  await form.getByLabel("Sector o barrio").fill("La Carolina e2e");
  await form.getByLabel("Tipo de cocina").fill("Parrilla");
  await form.getByTestId("competitor-price-range").selectOption("medio");
  // ConfigField (H07) deja la pista dentro de la etiqueta: el nombre del
  // campo es «Rating De 1 a 5, con un decimal.», y getByLabel lee el texto
  // de la etiqueta pegado («RatingDe 1 a 5…»), así que con `exact: true`
  // nunca aparecía (la prueba se colgaba hasta su tiempo límite). Por su
  // nombre accesible, que empieza por «Rating»; «Fuente del rating» es una
  // lista, no un cuadro de texto.
  await form.getByRole("textbox", { name: /^Rating\b/ }).fill("4.6");
  await form.getByTestId("competitor-rating-source").selectOption("google");

  // Una fecha futura: el aviso del navegador, sin mandar nada.
  const tomorrow = new Date(Date.now() + 2 * 24 * 60 * 60 * 1000)
    .toISOString()
    .slice(0, 10);
  await form.getByLabel("Día en que lo viste").fill(tomorrow);
  await form.getByTestId("competitor-profile-save").click();
  await expect(form.getByTestId("field-error")).toContainText("no sea futuro");

  // Con la fecha de hoy se guarda por la RPC.
  await form
    .getByLabel("Día en que lo viste")
    .fill(new Date().toLocaleDateString("en-CA", { timeZone: "America/Guayaquil" }));
  await form.getByTestId("competitor-profile-save").click();
  await expect(page.getByText(`Ficha de ${name} guardada.`)).toBeVisible();
  await expect(row).toContainText("Ficha del");

  // El informe con el mismo rango del tablero.
  const href = await page.getByTestId("competition-report-link").getAttribute("href");
  expect(href).toMatch(
    /^\/admin\/marketing\/competencia\/imprimir\?from=\d{4}-\d{2}-\d{2}&to=/
  );
  await page.goto(href ?? "/admin/marketing/competencia/imprimir");
  await settle(page);
  await expect(
    page.getByRole("button", { name: "Imprimir o guardar en PDF" })
  ).toBeVisible();
  const report = page.getByTestId("competition-report");
  await expect(
    report.getByTestId("competition-report-profile").filter({ hasText: name })
  ).toContainText("La Carolina e2e");
  await expect(page.getByTestId("competition-report-posts")).toBeVisible();
  // La cabecera y las pestañas del módulo no salen en papel.
  await expect(
    page
      .locator("header")
      .filter({ has: page.getByRole("heading", { name: "Marketing" }) })
  ).toHaveClass(/print:hidden/);
  await expect(page.getByTestId("marketing-tabs")).toHaveClass(/print:hidden/);
});
