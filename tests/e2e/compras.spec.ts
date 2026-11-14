import { expect, test } from "@playwright/test";
import { deleteTestRows, HAS_ADMIN, loginAdmin, NO_ADMIN_REASON } from "./helpers";
import { undoList } from "./undo";

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

/**
 * Compras del hogar (H05, R16): la parte de la casa de una compra mixta va a
 * Gastos → Hogar y no aparece en Stock. R6b-2: se anula con su motivo (no se
 * borra) y queda tachada. Corre contra el Supabase local de la CI y limpia lo
 * que crea con service_role.
 */
test("una compra del hogar aparece en Hogar y no en Stock, y se anula con su motivo", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  await loginAdmin(page);

  const item = `Compra hogar e2e ${Date.now()}`;
  await page.goto("/admin/gastos/hogar");
  const section = page.getByTestId("household-purchases");
  await section.getByRole("button", { name: "Nueva compra" }).click();

  const dialog = page.getByRole("dialog", { name: "Nueva compra" });
  await expect(dialog.getByTestId("purchase-household")).toBeChecked();
  await dialog.getByPlaceholder("Qué compraste para la casa").fill(item);
  await dialog.getByPlaceholder("0.00").fill("4.5");
  await dialog.getByRole("button", { name: "Guardar compra" }).click();
  await expect(page.getByText("Compra del hogar registrada")).toBeVisible();
  await expect(section.getByText(item)).toBeVisible();

  await page.goto("/admin/gastos/stock");
  await expect(page.getByText(item)).toHaveCount(0);

  // R6b-2: se anula desde Hogar con su motivo y queda tachada en la lista.
  undo.push(async () => {
    await deleteTestRows(
      request,
      "purchases",
      `item_name=eq.${encodeURIComponent(item)}`
    );
  });

  await page.goto("/admin/gastos/hogar");
  const row = page
    .getByTestId("household-purchases")
    .getByTestId("purchase-row")
    .filter({ hasText: item });
  await row.getByRole("button", { name: `Anular la compra de «${item}»` }).click();
  const voidDialog = page.getByRole("dialog", {
    name: `Anular la compra de «${item}»`,
  });
  await expect(voidDialog.getByTestId("void-confirm")).toBeDisabled();
  await voidDialog.getByTestId("void-reason").fill("Prueba e2e: era de otra compra");
  await voidDialog.getByTestId("void-confirm").click();
  await expect(page.getByText("Compra anulada.")).toBeVisible();
  await expect(row.getByTestId("purchase-voided")).toContainText(
    "Prueba e2e: era de otra compra"
  );
});
