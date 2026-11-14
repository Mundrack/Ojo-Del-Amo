import { expect, test } from "@playwright/test";
import {
  acceptConfirms,
  deleteTestRows,
  HAS_ADMIN,
  loginAdmin,
  NO_ADMIN_REASON,
} from "./helpers";
import { undoList } from "./undo";

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

/**
 * Módulo de IA, parte de datos (H21): el admin agrega una cuenta vigilada,
 * registra una publicación con la captura asistida (con etiquetas sugeridas
 * por reglas) y la ve en el tablero; Compras muestra la cobertura. Solo en la
 * CI (Supabase local). R6b-2: la cuenta se archiva (no se borra) y queda en
 * «Archivadas»; la limpieza va con service_role (con su publicación).
 */
test("captura asistida: cuenta, publicación con etiquetas sugeridas y tablero", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  test.setTimeout(60_000);
  const stamp = Date.now();
  const name = `Competencia e2e ${stamp}`;
  await loginAdmin(page);
  await page.goto("/admin/marketing/competencia");
  await page.getByLabel("Nombre").fill(name);
  await page.getByLabel("Usuario").fill(`e2e_${stamp}`);
  await page.getByRole("button", { name: "Agregar cuenta" }).click();
  await expect(page.getByText(`${name} quedó guardada`)).toBeVisible();

  undo.push(async () => {
    await deleteTestRows(request, "competitors", `name=eq.${encodeURIComponent(name)}`);
  });

  const form = page.getByTestId("post-capture");
  await form
    .locator("select")
    .first()
    .selectOption({ label: `${name} · Instagram` });
  await form.getByLabel("Publicada").fill("2026-10-10T19:30");
  await form.getByLabel("Enlace (https)").fill(`https://example.com/e2e/${stamp}`);
  await form.getByLabel("Me gusta").fill("120");
  await form.getByLabel("Comentarios").fill("14");
  await form.getByLabel("Texto público").fill("¿Con o sin cebolla? 2x1 solo hoy");
  await form.getByRole("button", { name: "Sugerir" }).click();
  await expect(form.locator("select").nth(2)).toHaveValue("promocion");
  await form.getByRole("button", { name: "Guardar publicación" }).click();
  await expect(page.getByText("Publicación registrada")).toBeVisible();

  await page.goto("/admin/marketing/competencia?from=2026-10-01&to=2026-10-11");
  const row = page.getByTestId("board-row").filter({ hasText: name });
  await expect(row).toBeVisible();
  await expect(row).toContainText("Promoción");

  await page.goto("/admin/marketing/compras");
  await expect(page.getByTestId("coverage-table")).toBeVisible();

  // R6b-2: archivar pregunta, la saca de la lista y la deja en «Archivadas».
  await page.goto("/admin/marketing/competencia");
  await acceptConfirms(page);
  await page.getByRole("button", { name: `Archivar ${name}` }).click();
  await expect(page.getByText("Cuenta archivada")).toBeVisible();
  await expect(page.getByTestId("competitors-archived")).toContainText(name);
});
