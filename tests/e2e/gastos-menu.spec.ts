import { expect, test, type Page } from "@playwright/test";
import {
  acceptConfirms,
  HAS_ADMIN,
  loginAdmin,
  NO_ADMIN_REASON,
  deleteTestRows,
} from "./helpers";
import { undoList } from "./undo";

/**
 * Gastos y Menú (H31b): el admin registra un gasto del restaurante y lo
 * anula con su motivo (R6b-2: queda en «Anulados»); crea un plato, lo oculta
 * de la carta y lo archiva (R6b). La carta pública está en caché (H33): el
 * plato nuevo aparece en /menu enseguida y el oculto desaparece enseguida,
 * sin esperar el minuto de la caché. Lo creado se limpia con service_role.
 * Solo en la CI (Supabase local).
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";

/** El bloque más interno con el nombre del plato y su botón «Archivar». */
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

test("el admin registra y anula un gasto, y crea, oculta y archiva un plato", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  test.setTimeout(120_000);
  const stamp = Date.now();
  const expense = `e2e-gasto ${stamp}`;
  const dish = `e2e-plato ${stamp}`;
  await acceptConfirms(page);

  undo.push(async () => {
    await deleteTestRows(request, "expenses", `name=eq.${encodeURIComponent(expense)}`);
    await deleteTestRows(request, "menu_items", `name=eq.${encodeURIComponent(dish)}`);
  });

  await loginAdmin(page);

  // Gasto del restaurante: alta y anulación con motivo (R6b-2).
  await page.goto("/admin/gastos/restaurante");
  await page.getByRole("button", { name: /Nuevo gasto/ }).click();
  const form = page.getByRole("dialog");
  const name = form.getByPlaceholder("Ej: Renta del local, luz, agua, internet...");
  // F-212: un sueldo avisa que va en RRHH.
  await name.fill("Sueldo de prueba");
  await expect(form.getByTestId("expense-salary-warning")).toBeVisible();
  await name.fill(expense);
  await expect(form.getByTestId("expense-salary-warning")).toHaveCount(0);
  // F-214: el rubro y el día de pago (el 31 cae siempre de hoy a fin de mes).
  await form.getByTestId("expense-category").selectOption("arriendo");
  await form.getByPlaceholder("0.00").fill("12.5");
  await form.getByPlaceholder("Ej: 5, 15, 30...").fill("31");
  await page.getByRole("button", { name: "Guardar gasto" }).click();
  await expect(page.getByText("Gasto registrado")).toBeVisible();
  await expect(page.getByTestId("expense-agenda")).toContainText(expense);
  await expect(
    page.locator('[data-testid="expense-group"][data-category="arriendo"]')
  ).toContainText(expense);
  await page.getByRole("button", { name: `Terminar o anular «${expense}»` }).click();
  const endDialog = page.getByRole("dialog", { name: `¿Qué pasó con «${expense}»?` });
  await endDialog.getByTestId("expense-void").check();
  await endDialog.getByTestId("void-reason").fill("Prueba e2e: lo registré dos veces");
  await endDialog.getByTestId("expense-end-confirm").click();
  await expect(page.getByText(/^Gasto anulado: ya no cuenta en Finanzas/)).toBeVisible();
  await expect(page.getByTestId("expenses-voided")).toContainText(expense);

  // Plato: alta, ocultar y baja.
  await page.goto("/admin/menu");
  await page.getByRole("button", { name: /Nuevo plato/ }).click();
  await page.getByPlaceholder("Ej: Piña Lamb").fill(dish);
  await page.getByPlaceholder("0.00").first().fill("9.5");
  await page.getByRole("button", { name: "Crear plato" }).click();
  await expect(page.getByText("Plato creado")).toBeVisible();
  // Los platos de la carta viajan como datos en el HTML de /menu.
  const publicMenu = async () => (await page.request.get("/menu")).text();
  expect(await publicMenu()).toContain(dish);
  await rowOf(page, dish).getByRole("button", { name: "Ocultar" }).click();
  await expect(page.getByText("Oculto del menú")).toBeVisible();
  await expect(rowOf(page, dish).getByRole("button", { name: "Mostrar" })).toBeVisible();
  expect(await publicMenu()).not.toContain(dish);
  // R6b: el plato no se borra; se archiva y queda en «Archivados».
  await rowOf(page, dish).getByRole("button", { name: "Archivar" }).click();
  await expect(page.getByText("Plato archivado")).toBeVisible();
  await expect(page.getByTestId("menu-archived")).toContainText(dish);
});
