import { expect, test } from "@playwright/test";
import { deleteTestRows, HAS_ADMIN, loginAdmin, NO_ADMIN_REASON } from "./helpers";

/**
 * Finanzas avanzadas (H36): las cinco pantallas y el hogar cargan con sus
 * cifras; el presupuesto del mes se guarda y aparece en el informe; el
 * rango se cambia desde el formulario. Solo en la CI (Supabase local). Al
 * terminar borra el presupuesto que guardó (D113).
 */
/**
 * D113 (B13): el presupuesto de junio de 2025 que guarda la prueba, por sus
 * cifras exactas (en la base del dueño quedaba en Finanzas → Presupuesto).
 */
const BUDGET_FILTER =
  "month=eq.2025-06-01&notes=is.null&or=(and(kind.eq.sales,amount.eq.1234.50),and(kind.eq.expenses,amount.eq.300.00))";

test.afterAll(async ({ request }) => {
  await deleteTestRows(request, "finance_budgets", BUDGET_FILTER);
});

test("resultados, platos, flujo, presupuesto, proyección y hogar", async ({ page }) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  test.setTimeout(120_000);
  await loginAdmin(page);
  // Solo lo visible: el streaming de React puede dejar un momento una copia
  // oculta de cada bloque, y el modo estricto falla con las dos (docs/10).
  const vis = (id: string) => page.getByTestId(id).filter({ visible: true });

  await page.goto("/admin/finanzas/resultados");
  await expect(vis("pnl-page")).toBeVisible();
  const table = vis("pnl-table");
  await expect(table).toBeVisible();
  await expect(table.locator('tr[data-line="operating_result"]')).toBeVisible();
  // El rango se cambia desde la dirección: dos meses, dos columnas.
  await page.goto("/admin/finanzas/resultados?desde=2025-01-01&hasta=2025-02-28");
  await expect(vis("pnl-table").locator("thead th")).toHaveCount(3);
  await expect(page.getByRole("button", { name: "Descargar CSV" })).toBeEnabled();
  await expect(vis("whole-months")).toHaveCount(0);
  // D119: un rango que empieza o termina dentro de un mes se toma por meses
  // completos (la base suma el mes entero), el formulario lo muestra así y la
  // pantalla lo dice.
  await page.goto("/admin/finanzas/resultados?desde=2025-01-15&hasta=2025-02-10");
  await expect(vis("pnl-table").locator("thead th")).toHaveCount(3);
  await expect(vis("whole-months")).toContainText("Se toman los meses completos");
  const rangeForm = vis("range-form");
  await expect(rangeForm.locator('input[name="desde"]')).toHaveValue("2025-01-01");
  await expect(rangeForm.locator('input[name="hasta"]')).toHaveValue("2025-02-28");

  await page.goto("/admin/finanzas/platos");
  await expect(vis("dish-margin")).toBeVisible();
  // D119 (D72): Platos va sin IVA, como toda utilidad.
  // La tarjeta del total (y, con platos, también la columna): basta la primera.
  await expect(
    vis("dish-margin").getByText("Ingreso sin IVA", { exact: true }).first()
  ).toBeVisible();

  await page.goto("/admin/finanzas/flujo");
  await expect(vis("cashflow")).toBeVisible();
  await expect(
    page
      .getByText("Saldo proyectado a 30 días", { exact: true })
      .filter({ visible: true })
  ).toBeVisible();
  // D119: el ritmo va sin los gastos (ya están en «Por pagar») y dice los
  // días que promedia: con el rango de 30 días por omisión, 28.
  await expect(
    page
      .getByText("Ritmo diario sin gastos (28 días)", { exact: true })
      .filter({ visible: true })
  ).toBeVisible();

  // El presupuesto del mes: se guarda y el informe lo muestra.
  const month = "2025-06";
  await page.goto(`/admin/finanzas/presupuesto?mes=${month}`);
  // D109: el mes se lee como fecha; la clave queda en data-month.
  await expect(vis("month-label")).toHaveAttribute("data-month", month);
  const form = vis("budget-form");
  await form.locator('input[name="sales"]').fill("1234.5");
  await form.locator('input[name="expenses"]').fill("300");
  await form.getByRole("button", { name: "Guardar presupuesto" }).click();
  await expect(page.getByText("Presupuesto guardado.")).toBeVisible();
  const report = vis("budget-report");
  await expect(report.locator('tr[data-kind="sales"]')).toContainText(
    /1[.,]?234[.,]50?/,
    {
      timeout: 20_000,
    }
  );
  await expect(vis("break-even")).toBeVisible();

  await page.goto("/admin/finanzas/proyeccion");
  await expect(vis("projection")).toBeVisible();
  await expect(
    page.getByText("Proyección al cierre", { exact: true }).filter({ visible: true })
  ).toBeVisible();

  await page.goto("/admin/finanzas/hogar");
  await expect(vis("household")).toBeVisible();
});
